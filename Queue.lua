-- The craft queue driver. "Craft Next" (a secure button with a key binding) works through
-- ns.model.steps in order: if the step's profession window isn't open, the press opens it;
-- otherwise the press crafts the whole batch you can make right now. Forever needs a press per
-- batch; optional auto-continue starts the next batch itself and turns off the first time the
-- game blocks it. Also counts finished items toward their plans.
local ADDON, ns = ...

local C = C_TradeSkillUI

-- ---------------------------------------------------------------------------------------------
-- Choosing the next action
-- ---------------------------------------------------------------------------------------------

local function professionWindowOpen()
  return ProfessionsFrame and ProfessionsFrame:IsShown()
end

-- Is the step's profession the one in the open window?
function ns.IsProfessionOpen(profKey)
  if not professionWindowOpen() then return false end
  local current, _, windowName = ns.CurrentProfession()
  return ns.SameProfession(current, profKey) or ns.SameProfession(windowName, profKey)
end

-- The next action: { kind = "craft"|"open"|"wait"|"done", step=, n=, reason= }
function ns.NextAction()
  local model = ns.model
  if not model or #model.steps == 0 then return { kind = "done", reason = "Nothing queued." } end
  if InCombatLockdown() then return { kind = "wait", reason = "In combat." } end
  if UnitCastingInfo and UnitCastingInfo("player") then return { kind = "wait", reason = "Crafting..." } end

  -- Anything ready in the open profession first, so we don't switch windows needlessly.
  for _, step in ipairs(model.steps) do
    if step.mine and step.ready > 0 and ns.IsProfessionOpen(step.prof) then
      return { kind = "craft", step = step, n = math.min(step.ready, step.crafts) }
    end
  end
  local firstBlocked
  for _, step in ipairs(model.steps) do
    if step.mine and step.ready > 0 then
      return { kind = "open", step = step, reason = "Open " .. step.prof }
    end
    firstBlocked = firstBlocked or step
  end
  local s = firstBlocked
  if s and not s.mine then
    return { kind = "wait", step = s, reason = s.recipe.name .. " is made by " .. ns.CharName(s.crafter) }
  end
  return { kind = "wait", step = s, reason = "Missing materials: see Shopping." }
end

-- ---------------------------------------------------------------------------------------------
-- Doing it
-- ---------------------------------------------------------------------------------------------

local started = {} -- [recipeID] = true while a batch we started is running
local assist
local lastAuto = { t = 0, failures = 0 }

-- Assist mode (if direct crafting taints on this client): find the recipe in Blizzard's window
-- and let you press its own Create All.
function assist(step, n)
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  local box = page and page.RecipeList and page.RecipeList.SearchBox
  if box and step.recipe.name then
    box:SetText(step.recipe.name)
    if box.GetScript and box:GetScript("OnTextChanged") then box:GetScript("OnTextChanged")(box, true) end
  end
  started[step.recipeID] = true
  ns.Print(("select %s and press Create All (%d)."):format(step.recipe.name or "?", n))
  return true
end

local function craft(step, n)
  if ns.settings.craftMode == "assist" then return assist(step, n) end
  if not C or not C.CraftRecipe then
    ns.Print("this client has no C_TradeSkillUI.CraftRecipe.")
    return false
  end
  started[step.recipeID] = true
  ns.lastCraft = { recipeID = step.recipeID, n = n, t = GetTime() }
  C.CraftRecipe(step.recipeID, n)
  return true
end

-- Open a profession without the secure button (slash command / macro path).
local function openByAPI(step)
  local prof = ns.Profession(step.prof)
  if C and C.OpenTradeSkill and prof and prof.skillLineID then
    C.OpenTradeSkill(prof.skillLineID)
    return true
  end
  ns.Print("open " .. step.prof .. " yourself, then press Craft Next again.")
  return false
end

-- Insecure path (slash command, macro, auto-continue): crafts, or opens via the API.
function ns.CraftNext()
  local action = ns.NextAction()
  if action.kind == "craft" then
    return craft(action.step, action.n)
  elseif action.kind == "open" then
    return openByAPI(action.step)
  elseif action.reason then
    ns.Print(action.reason)
  end
end

-- ---------------------------------------------------------------------------------------------
-- The secure button. PreClick sets it up: a profession spell cast to open a window, or no
-- secure action and PostClick crafts. Registered for down and up because Forever's
-- ActionButtonUseKeyDown is on; only the matching edge does anything.
-- ---------------------------------------------------------------------------------------------
local craftButtons = {}

local function activeEdge(down)
  local useDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
  return (down and true or false) == (useDown and true or false)
end

local function preClick(self, _, down)
  if InCombatLockdown() then return end
  self:SetAttribute("type", nil)
  self:SetAttribute("spell", nil)
  self.pending = nil
  if not activeEdge(down) then return end
  local action = ns.NextAction()
  self.pending = action
  if action.kind == "open" then
    if ns.settings.openMode == "api" then return end -- PostClick calls OpenTradeSkill
    self:SetAttribute("type", "spell")
    self:SetAttribute("spell", ns.OpenSpellFor(action.step.prof))
  end
end

local function postClick(self, _, down)
  if not activeEdge(down) then return end
  local action = self.pending
  self.pending = nil
  if not action then return end
  if action.kind == "craft" then
    craft(action.step, action.n)
  elseif action.kind == "open" then
    if ns.settings.openMode == "api" then openByAPI(action.step) end
    ns.openedFor = { prof = action.step.prof, t = GetTime() }
  elseif action.reason then
    ns.Print(action.reason)
  end
  if not InCombatLockdown() then self:SetAttribute("type", nil); self:SetAttribute("spell", nil) end
  ns.Fire("SUB_QUEUE_PRESSED", action)
end

-- name = global name (the key binding clicks "SubassemblyCraftButton").
function ns.CreateCraftButton(name, parent, template)
  local b = CreateFrame("Button", name, parent or UIParent, "SecureActionButtonTemplate" .. (template and ("," .. template) or ""))
  b:RegisterForClicks("AnyUp", "AnyDown")
  b:SetScript("PreClick", preClick)
  b:SetScript("PostClick", postClick)
  craftButtons[#craftButtons + 1] = b
  return b
end

-- The hidden one the key binding uses; the window has its own visible one.
ns.On("SUB_LOADED", function()
  local hidden = ns.CreateCraftButton("SubassemblyCraftButton", UIParent)
  hidden:Hide()
end)

-- ---------------------------------------------------------------------------------------------
-- Watching crafts: plan progress, batch end, auto-continue
-- ---------------------------------------------------------------------------------------------

local function planFor(itemID)
  for _, p in ipairs(ns.char.plans) do
    if p.itemID == itemID and (p.made or 0) < p.qty then return p end
  end
end

local function rootRecipe(spellID)
  local r = ns.db.recipes[spellID]
  return r and r.output and planFor(r.output) and r
end

-- Finished items count toward their plan. TRADE_SKILL_ITEM_CRAFTED_RESULT has the real quantity;
-- if it doesn't arrive, the cast itself counts the recipe's yield.
local awaiting = {}
local sawResult = false

local function credit(itemID, qty)
  local p = planFor(itemID)
  if not p then return end
  p.made = math.min(p.qty, (p.made or 0) + qty)
  if p.made >= p.qty then ns.Print(("finished %d x %s."):format(p.qty, ns.ItemName(itemID))) end
  ns.Fire("SUB_PLAN_CHANGED")
end

ns.On("TRADE_SKILL_ITEM_CRAFTED_RESULT", function(data)
  if type(data) ~= "table" then return end
  local itemID, qty = ns.plain(data.itemID), ns.plain(data.quantity)
  if not itemID then return end
  sawResult = true
  if awaiting[itemID] and awaiting[itemID] > 0 then awaiting[itemID] = awaiting[itemID] - 1 end
  credit(itemID, qty or 1)
end)

local function tryAutoContinue()
  if not ns.settings.autoContinue or ns.settings.craftMode == "assist" or InCombatLockdown() then return end
  ns.Recalc()
  local action = ns.NextAction()
  if action.kind ~= "craft" then return end
  lastAuto.t, lastAuto.recipeID, lastAuto.pendingStart = GetTime(), action.step.recipeID, true
  craft(action.step, action.n)
  -- If nothing starts casting, the client ignored us: after two misses, stop trying.
  C_Timer.After(1.5, function()
    if lastAuto.pendingStart then
      lastAuto.pendingStart = false
      lastAuto.failures = lastAuto.failures + 1
      if lastAuto.failures >= 2 then
        ns.settings.autoContinue = false
        ns.Print("auto-continue doesn't work on this client, so it's now off. Press Craft Next for each batch.")
        ns.Fire("SUB_SETTINGS_CHANGED")
      else
        ns.Print("press Craft Next to continue.")
      end
    end
  end)
end

ns.On("UNIT_SPELLCAST_START", function(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = ns.plain(spellID)
  if lastAuto.pendingStart and spellID == lastAuto.recipeID then
    lastAuto.pendingStart, lastAuto.failures = false, 0
  end
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = ns.plain(spellID)
  if not spellID then return end
  local r = rootRecipe(spellID)
  if r and not sawResult then
    -- fallback count when the result event doesn't fire on this client
    local out = r.output
    awaiting[out] = (awaiting[out] or 0) + 1
    C_Timer.After(1.5, function()
      if awaiting[out] and awaiting[out] > 0 then
        awaiting[out] = awaiting[out] - 1
        credit(out, math.max(1, math.floor(r.yield or 1)))
      end
    end)
  end
  if started[spellID] then
    local remaining = C and C.GetRemainingRecasts and ns.plain(C.GetRemainingRecasts()) or 0
    if remaining == 0 then
      started[spellID] = nil
      ns.Invalidate()
      ns.Fire("SUB_BATCH_DONE", spellID)
      if ns.settings.autoContinue then ns.continueAfterBags = GetTime() end
    end
  end
end)

-- Continue only once the bags reflect the finished batch (or after 2 s if no update comes).
ns.On("BAG_UPDATE_DELAYED", function()
  if ns.continueAfterBags and GetTime() - ns.continueAfterBags < 3 then
    ns.continueAfterBags = nil
    C_Timer.After(0.2, tryAutoContinue)
  end
end)
ns.On("SUB_BATCH_DONE", function()
  C_Timer.After(2, function()
    if ns.continueAfterBags then ns.continueAfterBags = nil; tryAutoContinue() end
  end)
end)

local function stopBatch(unit, _, spellID)
  spellID = ns.plain(spellID)
  if unit == "player" and spellID and started[spellID] then
    started[spellID] = nil
    ns.Invalidate()
  end
end
ns.On("UNIT_SPELLCAST_INTERRUPTED", stopBatch)
ns.On("UNIT_SPELLCAST_FAILED", stopBatch)

-- A blocked action blamed on us turns auto-continue off.
local function blocked(addon)
  if addon == ADDON and ns.settings.autoContinue then
    ns.settings.autoContinue = false
    ns.Print("the game blocked an automatic craft, so auto-continue is now off.")
    ns.Fire("SUB_SETTINGS_CHANGED")
  end
end
ns.On("ADDON_ACTION_BLOCKED", blocked)
ns.On("ADDON_ACTION_FORBIDDEN", blocked)

-- A profession just opened by Craft Next: refresh so the next press crafts.
ns.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.5, ns.Invalidate) end)

-- ---------------------------------------------------------------------------------------------
-- /sub test and /sub status
-- ---------------------------------------------------------------------------------------------
function ns.StatusLines()
  local lines = {}
  local src = ns.ActivePriceSource()
  lines[#lines + 1] = "price source: " .. (src or "none installed (Auctionator, TSM or Countinghouse)")
  local me = ns.db.characters[ns.CharKey()]
  lines[#lines + 1] = ("recipes cached: %d (this character knows %d)"):format(ns.Count(ns.db.recipes),
    me and ns.Count(me.recipes) or 0)
  local profs = {}
  for k in pairs(me and me.profs or {}) do profs[#profs + 1] = k end
  lines[#lines + 1] = "professions seen: " .. (#profs > 0 and table.concat(profs, ", ") or "none - open each profession window once")
  lines[#lines + 1] = "SkillUpForever: " .. (ns.SkillUpAPI() and "found" or "not installed")
  lines[#lines + 1] = "alt inventory: " .. (ns.AltSourceName() or "none (BagBrother/Bagnon or Syndicator)")
  lines[#lines + 1] = ("craft mode: %s, profession opening by %s, auto-continue %s"):format(
    ns.settings.craftMode == "assist" and "assist (you press Create All)" or "one press per batch",
    ns.settings.openMode == "api" and "OpenTradeSkill" or "spell", ns.settings.autoContinue and "on" or "off")
  if ns.lastScan then
    lines[#lines + 1] = ("last scan: %s, %d recipes%s"):format(ns.lastScan.prof, ns.lastScan.count,
      ns.lastScan.full and "" or " (filtered list: clear the window's search/filters for a full scan)")
  end
  return lines
end

function ns.RunDiagnostics()
  local function yes(v) return v and "|cff40ff40yes|r" or "|cffff5050no|r" end
  ns.Print("client checks:")
  ns.Print("  C_TradeSkillUI.CraftRecipe: " .. yes(C and C.CraftRecipe))
  ns.Print("  C_TradeSkillUI.OpenTradeSkill: " .. yes(C and C.OpenTradeSkill))
  ns.Print("  GetAllRecipeIDs: " .. yes(C and C.GetAllRecipeIDs) .. "  GetFilteredRecipeIDs: " .. yes(C and C.GetFilteredRecipeIDs))
  ns.Print("  GetRemainingRecasts: " .. yes(C and C.GetRemainingRecasts))
  ns.Print("  result event seen this session: " .. yes(sawResult))
  ns.Print("  AH quote API: " .. yes(C_AuctionHouse and C_AuctionHouse.SendSearchQuery))
  for _, line in ipairs(ns.StatusLines()) do ns.Print("  " .. line) end
  ns.Print("To test crafting: plan something cheap (e.g. 2 Copper Bars), open its profession, press Craft Next. "
    .. "Then close the window and press it again to test opening. If opening fails, try /sub options > open professions with the API.")
end
