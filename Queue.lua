-- The craft queue driver. "Craft Next" (a secure button with a key binding) works through
-- ns.model.steps in order (the planner's, or one the player set): if the step's profession
-- window isn't open, the press opens it; otherwise the press crafts the whole batch you can make
-- right now. Forever needs a press per batch, because CraftRecipe only works from a key or button
-- press. Also counts finished items toward their plans.
local _, ns = ...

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

-- ---------------------------------------------------------------------------------------------
-- An order the player set: a ready step picked to craft next, or a step dragged to a new place.
-- Kept with the plans (recipeIDs, first to last) until they change; Model.lua applies it to
-- model.steps. A part's step always stays above the steps that use it.
-- ---------------------------------------------------------------------------------------------
function ns.QueueOrder()
  local book = ns.char and ns.PlanBook()
  return book and book.queueOrder
end

-- Casts of each recipe since the model was built. Recalculation waits until a batch is over (so
-- the counts don't jump about); meanwhile the Queue counts the batch down from these.
local castsSince = {}
ns.On("SUB_MODEL_UPDATED", function() wipe(castsSince) end)

-- A step's crafts left and how many of them are ready, less the casts since the last recalculation.
function ns.StepLeft(step)
  local done = castsSince[step.recipeID] or 0
  return math.max(0, step.crafts - done), math.max(0, (step.ready or 0) - done)
end

-- Only a step with its materials in the bags can be picked to craft next.
function ns.CanPickStep(step)
  if not (step and step.mine) then return false end
  local _, ready = ns.StepLeft(step)
  return ready > 0
end

local function setOrder(steps)
  local ids = {}
  for i, s in ipairs(steps) do ids[i] = s.recipeID end
  ns.PlanBook().queueOrder = ids
  ns.Fire("SUB_QUEUE_ORDER")
end

local function indexOf(recipeID)
  for i, s in ipairs(ns.model and ns.model.steps or {}) do
    if s.recipeID == recipeID then return i, s end
  end
end

-- Where a step may go: below the steps that make its parts, above the steps that use what it
-- makes. Positions in the queue once it's moved (1 = first). nil while a batch runs.
function ns.StepDropRange(recipeID)
  local i, step = indexOf(recipeID)
  if not step or ns.batch then return nil end
  local lo, hi, pos = 1, #ns.model.steps, 0
  for j, other in ipairs(ns.model.steps) do
    if j ~= i then
      pos = pos + 1
      if ns.Planner.Makes(other, step) then lo = math.max(lo, pos + 1) end
      if ns.Planner.Makes(step, other) then hi = math.min(hi, pos) end
    end
  end
  return lo, math.max(lo, hi), i
end

-- Move a step to position `to`, or as near as its parts allow. True if it moved.
function ns.MoveStepTo(recipeID, to)
  local lo, hi, i = ns.StepDropRange(recipeID)
  if not lo then return false end
  to = math.min(math.max(to, lo), hi)
  if to == i then return false end
  local steps = ns.model.steps
  local step = table.remove(steps, i)
  table.insert(steps, to, step)
  setOrder(steps)
  return true
end

-- Make a ready step the next one Craft Next crafts: as high as its parts allow.
function ns.PickStep(recipeID)
  local _, step = indexOf(recipeID)
  if not ns.CanPickStep(step) then return false end
  return ns.MoveStepTo(recipeID, 1)
end

-- Back to the planner's order.
function ns.ResetQueueOrder()
  local book = ns.PlanBook()
  if not book.queueOrder then return end
  book.queueOrder = nil
  ns.Invalidate()
end

-- Is this spell one of the recipes we know about?
local function isRecipe(spellID) return spellID and ns.db and ns.db.recipes[spellID] ~= nil end

-- The recipe being cast now and how far into the cast it is (seconds), or nil.
function ns.CastInProgress()
  if not UnitCastingInfo then return nil end
  local _, _, _, startMS, endMS, _, _, _, spellID = UnitCastingInfo("player")
  spellID, startMS, endMS = ns.plain(spellID), ns.plain(startMS), ns.plain(endMS)
  if not (spellID and startMS and endMS) or not isRecipe(spellID) then return nil end
  return spellID, math.max(0, math.min(endMS - startMS, GetTime() * 1000 - startMS)) / 1000
end

-- Seconds of crafting a step has left: its crafts left, less the part of the cast under way.
function ns.StepSeconds(step)
  local cast = ns.CastSeconds(step.recipeID)
  if not cast then return nil end
  local left, ready = ns.StepLeft(step)
  local all, now = cast * left, cast * math.min(ready, left)
  local casting, elapsed = ns.CastInProgress()
  if casting == step.recipeID and left > 0 then
    all = math.max(0, all - elapsed)
    if ready > 0 then now = math.max(0, now - elapsed) end
  end
  return all, step.mine and now or 0
end

-- Craft time for the queue: every step's crafts left, and what's ready now (yours), counting
-- down through the cast under way. unknown: steps with no cast time, left out of the sums.
function ns.QueueTimes(steps)
  local all, ready, unknown = 0, 0, 0
  for _, s in ipairs(steps or {}) do
    local a, r = ns.StepSeconds(s)
    if a then all, ready = all + a, ready + r else unknown = unknown + 1 end
  end
  return all, ready, unknown
end

-- The next action: { kind = "craft"|"open"|"wait"|"done", step=, n=, reason= }
function ns.NextAction()
  local model = ns.model
  if not model or #model.steps == 0 then return { kind = "done", reason = "Nothing queued." } end
  if InCombatLockdown() then return { kind = "wait", reason = "In combat." } end
  -- A batch we started stays "crafting" between its casts, so the card doesn't flicker.
  local b = ns.batch
  if b then
    return { kind = "busy", step = b.step, batch = b,
      reason = ("Crafting %d of %d × %s. Press again when the batch finishes."):format(
        math.min(b.done + 1, b.total), b.total, b.name) }
  end
  if UnitCastingInfo and UnitCastingInfo("player") then return { kind = "wait", reason = "Crafting..." } end

  -- An order you set: the first ready step in it, opening its profession first if needed.
  if ns.QueueOrder() then
    for _, step in ipairs(model.steps) do
      if ns.CanPickStep(step) then
        if not ns.IsProfessionOpen(step.prof) then return { kind = "open", step = step, reason = "Open " .. step.prof } end
        local station = ns.MissingStation(step.recipeID)
        if station then
          return { kind = "wait", step = step, station = station,
            reason = step.recipe.name .. " is made at " .. ns.Article(station) .. "." }
        end
        local left, ready = ns.StepLeft(step)
        return { kind = "craft", step = step, n = math.min(ready, left) }
      end
    end
  end

  -- Anything ready in the open profession first, so we don't switch windows needlessly.
  -- A step whose station (Anvil, Forge) you're not at waits; the client only says while it's open.
  local awayFrom
  for _, step in ipairs(model.steps) do
    if ns.CanPickStep(step) and ns.IsProfessionOpen(step.prof) then
      local station = ns.MissingStation(step.recipeID)
      if not station then
        local left, ready = ns.StepLeft(step)
        return { kind = "craft", step = step, n = math.min(ready, left) }
      end
      awayFrom = awayFrom or { step = step, station = station }
    end
  end
  local firstBlocked
  for _, step in ipairs(model.steps) do
    if awayFrom and step.prof == awayFrom.step.prof then
      -- its window is already open; Craft Next would only close it
    elseif ns.CanPickStep(step) then
      return { kind = "open", step = step, reason = "Open " .. step.prof }
    end
    firstBlocked = firstBlocked or step
  end
  if awayFrom then
    return { kind = "wait", step = awayFrom.step, station = awayFrom.station,
      reason = awayFrom.step.recipe.name .. " is made at " .. ns.Article(awayFrom.station) .. "." }
  end
  local s = firstBlocked
  if s and s.missingTool then
    return { kind = "wait", step = s, tool = s.missingTool, reason = "Needs " .. ns.Article(s.missingTool) .. " in your bags." }
  end
  if s and not s.mine then
    return { kind = "wait", step = s, reason = s.recipe.name .. " is made by " .. ns.CharName(s.crafter) }
  end
  return { kind = "wait", step = s, reason = "Missing materials: see Shopping." }
end

-- ---------------------------------------------------------------------------------------------
-- Doing it
-- ---------------------------------------------------------------------------------------------

local started = {} -- [recipeID] = true while a batch we started is running

-- A craft changes the plan's count (on its cast or result event) and the bags (a moment later,
-- in their own event). Recalculating between the two shows half a craft, so recalculation is
-- held from the cast's start until the bags have settled after its last cast: once for a single
-- craft, once for a whole batch (ours, or the profession window's Create All).
local NEXT_CAST, SETTLE = 6, 2 -- seconds: the longest gap between casts; the longest wait after the last
-- on: holding. settling: the last cast is done. bagsIn: the bags have settled since the last cast.
local crafting = { on = false, token = 0, settling = false, bagsIn = false }
-- [itemID] = casts waiting for their result event (counted from the cast if it doesn't come)
local awaiting = {}
local function awaitingAny()
  for _, n in pairs(awaiting) do if n > 0 then return true end end
  return false
end

local function releaseCrafting()
  if not crafting.on then return end
  crafting.on, crafting.settling = false, false
  crafting.token = crafting.token + 1
  ns.HoldRecalc(false, 0) -- the bags are in (or we gave up waiting): recalculate now
  if next(castsSince) then ns.Invalidate() end -- the Queue's countdown ends with a fresh model
end

-- Hold recalculation for up to `seconds` (a later call moves the limit).
local function holdCrafting(seconds)
  if not crafting.on then crafting.on = true; ns.HoldRecalc(true) end
  crafting.settling = false
  crafting.token = crafting.token + 1
  local mine = crafting.token
  C_Timer.After(seconds, function() if crafting.token == mine then releaseCrafting() end end)
end

-- Release when the last cast is done, its bag update has settled and its count is in.
local function releaseIfSettled()
  if crafting.settling and crafting.bagsIn and not awaitingAny() then releaseCrafting() end
end

-- The last cast is done: release once everything has landed (SETTLE seconds at most).
local function settleCrafting()
  if not crafting.on then return end
  holdCrafting(SETTLE)
  crafting.settling = true
  releaseIfSettled()
end
ns.On("SUB_BAGS_SETTLED", function()
  if crafting.on then crafting.bagsIn = true; releaseIfSettled() end
end)
function ns.CraftHoldActive() return crafting.on end -- for tests


local function craft(step, n)
  if not C or not C.CraftRecipe then
    ns.Print("this client has no C_TradeSkillUI.CraftRecipe.")
    return false
  end
  started[step.recipeID] = true
  ns.lastCraft = { recipeID = step.recipeID, n = n, t = GetTime() }
  ns.batch = { recipeID = step.recipeID, step = step, name = step.recipe.name or "?", total = n, done = 0,
    t = GetTime() }
  holdCrafting(NEXT_CAST)
  C.CraftRecipe(step.recipeID, n)
  ns.Fire("SUB_BATCH_CHANGED")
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

-- Insecure path (slash command, macro): crafts, or opens via the API.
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
-- Watching crafts: plan progress, batch end
-- ---------------------------------------------------------------------------------------------

local function planFor(itemID)
  for _, p in ipairs(ns.Plans()) do
    if p.itemID == itemID and (p.made or 0) < p.qty then return p end
  end
end

local function rootRecipe(spellID)
  local r = ns.db.recipes[spellID]
  return r and r.output and planFor(r.output) and r
end

-- Finished items count toward their plan. TRADE_SKILL_ITEM_CRAFTED_RESULT has the real quantity;
-- if it doesn't arrive, the cast itself counts the recipe's yield.
local sawResult = false

local function credit(itemID, qty)
  local p = planFor(itemID)
  if not p then return end
  p.made = math.min(p.qty, (p.made or 0) + qty)
  if p.made >= p.qty then
    local cleared = ns.settings.autoClearFinished
    ns.Print(("finished %d x %s%s."):format(p.qty, ns.ItemName(itemID), cleared and " (plan cleared)" or ""))
    if cleared then ns.RemovePlan(p.id, true) return end -- fires SUB_PLAN_CHANGED
  end
  ns.Fire("SUB_PLAN_CHANGED")
end

-- Plans count crafts where results are partly chance (Master Chef's extra results on cooking):
-- each cast counts the recipe's own yield, and the bonus results are extras in your bags.
local function countsCasts(itemID)
  local me = ns.CharKey()
  for _, r in ipairs(ns.RecipesFor(itemID)) do
    if r.crafter == me and r.expectedYield and r.expectedYield > (r.recipe.yield or 1) then return true end
  end
  return false
end

ns.On("TRADE_SKILL_ITEM_CRAFTED_RESULT", function(data)
  if type(data) ~= "table" then return end
  local itemID, qty = ns.plain(data.itemID), ns.plain(data.quantity)
  if not itemID then return end
  sawResult = true
  if countsCasts(itemID) then return end -- counted by the cast
  if awaiting[itemID] and awaiting[itemID] > 0 then awaiting[itemID] = awaiting[itemID] - 1 end
  credit(itemID, qty or 1)
  releaseIfSettled()
end)

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = ns.plain(spellID)
  if not spellID then return end
  local r = rootRecipe(spellID)
  if r and countsCasts(r.output) then
    credit(r.output, math.max(1, math.floor(r.yield or 1)))
  elseif r and not sawResult then
    -- fallback count when the result event doesn't fire on this client
    local out = r.output
    awaiting[out] = (awaiting[out] or 0) + 1
    C_Timer.After(1.5, function()
      if awaiting[out] and awaiting[out] > 0 then
        awaiting[out] = awaiting[out] - 1
        credit(out, math.max(1, math.floor(r.yield or 1)))
        releaseIfSettled()
      end
    end)
  end
  local remaining = C and C.GetRemainingRecasts and ns.plain(C.GetRemainingRecasts()) or 0
  if started[spellID] then
    local b = ns.batch
    if b and b.recipeID == spellID then b.done, b.t = b.done + 1, GetTime() end
    if remaining == 0 or (b and b.done >= b.total) then
      started[spellID] = nil
      ns.batch = nil
      remaining = 0
      ns.Invalidate()
      ns.Fire("SUB_BATCH_DONE", spellID)
    end
    ns.Fire("SUB_BATCH_CHANGED")
  end
  if isRecipe(spellID) then
    castsSince[spellID] = (castsSince[spellID] or 0) + 1
    ns.Fire("SUB_QUEUE_PROGRESS")
    crafting.bagsIn = false -- wait for this cast's bag update
    -- more casts to come (our batch, or Create All): keep holding until the next one
    if remaining > 0 then holdCrafting(NEXT_CAST) else settleCrafting() end
  end
end)

local function stopBatch(unit, _, spellID)
  spellID = ns.plain(spellID)
  if unit ~= "player" or not spellID then return end
  if started[spellID] then
    started[spellID] = nil
    ns.batch = nil
    ns.Invalidate()
    ns.Fire("SUB_BATCH_CHANGED")
  end
  -- nothing was used up by the stopped cast; anything already made settles as usual
  if isRecipe(spellID) then settleCrafting() end
end
-- Safety net: a batch that stopped without telling us (no cast for a while) ends.
local function watchBatch()
  local b = ns.batch
  if b and GetTime() - b.t > NEXT_CAST and not (UnitCastingInfo and UnitCastingInfo("player")) then
    started[b.recipeID] = nil
    ns.batch = nil
    ns.Invalidate()
    ns.Fire("SUB_BATCH_CHANGED")
    settleCrafting()
  end
  C_Timer.After(2, watchBatch)
end
ns.On("SUB_LOGIN", function() C_Timer.After(2, watchBatch) end)
ns.On("UNIT_SPELLCAST_START", function(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = ns.plain(spellID)
  local b = ns.batch
  if b and spellID == b.recipeID then b.t = GetTime() end
  -- hold from the start of every craft: its events may come in any order
  if isRecipe(spellID) then holdCrafting((ns.CastSeconds(spellID) or 3) + NEXT_CAST) end
end)
ns.On("UNIT_SPELLCAST_INTERRUPTED", stopBatch)
ns.On("UNIT_SPELLCAST_FAILED", stopBatch)

-- A profession just opened by Craft Next: refresh so the next press crafts.
ns.On("TRADE_SKILL_SHOW", function() C_Timer.After(0.5, ns.Invalidate) end)

-- ---------------------------------------------------------------------------------------------
-- /sub status
-- ---------------------------------------------------------------------------------------------
function ns.StatusLines()
  local lines = {}
  local src = ns.ActivePriceSource()
  lines[#lines + 1] = "price source: " .. (src or "none installed (Auctionator, TSM, Countinghouse or Profiteer)")
  local me = ns.db.characters[ns.CharKey()]
  lines[#lines + 1] = ("recipes cached: %d (this character knows %d)"):format(ns.Count(ns.db.recipes),
    me and ns.Count(me.recipes) or 0)
  local profs = {}
  for k in pairs(me and me.profs or {}) do profs[#profs + 1] = k end
  lines[#lines + 1] = "professions seen: " .. (#profs > 0 and table.concat(profs, ", ") or "none - open each profession window once")
  lines[#lines + 1] = "SkillUpForever: " .. (ns.SkillUpAPI() and "found" or "not installed")
  lines[#lines + 1] = ("craft log: %d crafts recorded"):format(ns.CraftLogCount())
  lines[#lines + 1] = "alt inventory: " .. (ns.AltSourceName() or "none (BagBrother/Bagnon or Syndicator)")
  if ns.lastScan then
    lines[#lines + 1] = ("last scan: %s, %d recipes%s"):format(ns.lastScan.prof, ns.lastScan.count,
      ns.lastScan.full and "" or " (filtered list: clear the window's search/filters for a full scan)")
  end
  return lines
end
