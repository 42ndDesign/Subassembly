-- Subassembly core: namespace, saved variables and defaults, event dispatch, slash commands.
-- No frames here except the single event frame.
local ADDON, ns = ...

ns.ADDON = ADDON
ns.VERSION = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata(ADDON, "Version")
  or (GetAddOnMetadata and GetAddOnMetadata(ADDON, "Version")) or "dev"

-- Account-wide settings and caches.
local DEFAULTS = {
  version = 1,
  settings = {
    priceSources = { "Auctionator", "TSM", "Countinghouse", "Profiteer" }, -- first available wins
    useBank = true,          -- plan with items in your bank (and offer to grab them)
    useAltRecipes = false,   -- let alts craft steps they know
    useAltInventory = false, -- count items on alts (and list what to mail)
    vendorAutoBuy = false,   -- buy planned vendor reagents when a vendor opens
    bankAutoGrab = false,    -- move planned materials from the bank when it opens
    mailAutoTake = false,    -- take planned materials from the mail when a mailbox opens
    mailAutoSend = false,    -- mail alts the materials they craft with when a mailbox opens
    autoQuote = true,        -- live-quote the shopping list when the AH opens
    dock = true,             -- dock the window beside the profession window / AH
    autoOpen = true,         -- open with the profession window / AH when you have plans
    useSkillUp = true,       -- fill missing recipes from SkillUpForever when installed
    quoteMaxAge = 600,       -- seconds a live quote is trusted
    minimapButton = true,    -- show the minimap button (LibDBIcon)
    autoClearFinished = false, -- remove a plan as soon as its last item is made
    opportunitySort = "margin", -- Opportunities order: "margin", "profit" (per craft) or "rate" (gold per hour)
    opportunityShowPlanned = false, -- Opportunities lists items that already have a plan too
    tooltipLastCrafted = true, -- item tooltips show what the last batch you crafted cost each
    baseMaterialCost = false, -- crafting costs count the parts you crafted at what they cost to make, not their price
  },
  recipes = {},      -- [recipeID] = { name, output, yield, reagents={{id,qty}}, prof, profName, icon, src, seen }
  professions = {},  -- [profKey] = { name, skillLineID, spell }
  characters = {},   -- [charKey] = { name, recipes = { [recipeID] = true }, profs = { [profKey] = true }, seen }
  vendor = {},       -- [itemID] = { price, t }
  seen = {},         -- [itemID] = { p = lowest listing by others (nil: none listed), t, scan = scan price then } (Prices.lua)
  window = {},       -- position
  minimap = { minimapPos = 225 }, -- LibDBIcon's record: { minimapPos (degrees), hide }
  shared = { plans = {}, nextPlanID = 1 }, -- the account's plans while alts may craft (useAltRecipes)
  lists = {},        -- { { id, name, items = { { itemID, target, addedBy } } } }: target stock (Lists.lua)
  nextListID = 1,
  craftLog = {},     -- { { t, c = charKey, r = recipeID, o = output, n = made, y, g = { {itemID, qty, price then} } } } (CraftLog.lua)
}

-- Per character: plans (unless they're shared, see ns.PlanBook) and craft bookkeeping.
local CHAR_DEFAULTS = {
  version = 1,
  plans = {},   -- { id, itemID, qty, made, overrides = { [itemID] = "buy"|"make" }, created, addedBy }
  nextPlanID = 1,
}

local function merge(dst, src)
  for k, v in pairs(src) do
    if type(v) == "table" then
      if type(dst[k]) ~= "table" then dst[k] = {} end
      -- lists (priceSources) are kept as the user left them once set
      if #v == 0 then merge(dst[k], v) elseif #dst[k] == 0 then for i, x in ipairs(v) do dst[k][i] = x end end
    elseif dst[k] == nil then
      dst[k] = v
    end
  end
end

-- Price sources added since the order was saved go to its end.
local function addNewPriceSources(order)
  local have = {}
  for _, name in ipairs(order) do have[name] = true end
  for _, name in ipairs(DEFAULTS.settings.priceSources) do
    if not have[name] then order[#order + 1] = name end
  end
end

function ns.Print(msg)
  print("|cff33ff99Subassembly:|r " .. tostring(msg))
end

-- ---------------------------------------------------------------------------------------------
-- Events: modules call ns.On("EVENT", fn); several handlers per event are fine.
-- ---------------------------------------------------------------------------------------------
local events = CreateFrame("Frame")
local handlers = {}
ns.events = events

function ns.On(event, fn)
  if not handlers[event] then
    handlers[event] = {}
    if not event:find("^SUB_") then events:RegisterEvent(event) end
  end
  table.insert(handlers[event], fn)
end

-- Internal messages ("SUB_PLAN_CHANGED" etc.) go through the same dispatch.
function ns.Fire(event, ...)
  local list = handlers[event]
  if not list then return end
  for _, fn in ipairs(list) do
    local ok, err = pcall(fn, ...)
    if not ok then geterrorhandler()(err) end
  end
end

events:SetScript("OnEvent", function(_, event, ...) ns.Fire(event, ...) end)

ns.On("ADDON_LOADED", function(name)
  if name ~= ADDON then return end
  SubassemblyDB = SubassemblyDB or {}
  SubassemblyCharDB = SubassemblyCharDB or {}
  merge(SubassemblyDB, DEFAULTS)
  if SubassemblyDB.settings then SubassemblyDB.settings.opportunityHidePlanned = nil end -- v0.9.0's, off by default
  addNewPriceSources(SubassemblyDB.settings.priceSources)
  merge(SubassemblyCharDB, CHAR_DEFAULTS)
  ns.db, ns.char = SubassemblyDB, SubassemblyCharDB
  ns.settings = ns.db.settings
  ns.SyncPlanBook()
  ns.Fire("SUB_LOADED")
end)

ns.On("PLAYER_LOGIN", function()
  ns.Fire("SUB_LOGIN")
end)

-- ---------------------------------------------------------------------------------------------
-- Plans
-- ---------------------------------------------------------------------------------------------
-- Where plans live: per character, or one list for the account while alts may craft steps
-- (useAltRecipes), so a plan an alt helps with is the same plan on every character.
function ns.PlanBook()
  return ns.settings.useAltRecipes and ns.db.shared or ns.char
end

function ns.Plans() return ns.PlanBook().plans end

-- Moves every plan in `from` into `to`. A plan for an item `to` already plans is folded into it.
local function movePlans(from, to)
  for _, p in ipairs(from.plans) do
    local into
    for _, q in ipairs(to.plans) do if q.itemID == p.itemID then into = q break end end
    if into then
      into.qty = into.qty + p.qty
      into.made = (into.made or 0) + (p.made or 0)
      for itemID, choice in pairs(p.overrides or {}) do
        if into.overrides[itemID] == nil then into.overrides[itemID] = choice end
      end
    else
      p.id, to.nextPlanID = to.nextPlanID, to.nextPlanID + 1
      table.insert(to.plans, p)
    end
  end
  from.plans = {}
end

-- A change to the plans drops the order set in the Queue: it was for the steps they had.
function ns.PlansEdited()
  ns.char.queueOrder, ns.db.shared.queueOrder = nil, nil
  ns.Fire("SUB_PLAN_CHANGED")
end

-- At login with sharing on, this character's own plans join the shared list.
function ns.SyncPlanBook()
  if ns.settings.useAltRecipes and #ns.char.plans > 0 then movePlans(ns.char, ns.db.shared) end
end

-- Sharing switched on: this character's plans join the shared list. Off: the shared plans come
-- back to this character (the others start empty), so nothing planned is lost.
function ns.SetPlansShared(on)
  if on then movePlans(ns.char, ns.db.shared) else movePlans(ns.db.shared, ns.char) end
  ns.PlansEdited()
end

-- Returns the plan and whether it was created (false: an existing plan was raised).
-- addedBy (optional): the add-on that created it, through the public API.
function ns.AddPlan(itemID, qty, addedBy)
  itemID, qty = tonumber(itemID), math.max(1, math.floor(tonumber(qty) or 1))
  if not itemID then return end
  -- one plan per item: adding again raises its quantity
  for _, p in ipairs(ns.Plans()) do
    if p.itemID == itemID then
      p.qty = p.qty + qty
      ns.PlansEdited()
      return p, false
    end
  end
  local book = ns.PlanBook()
  local plan = { id = book.nextPlanID, itemID = itemID, qty = qty, made = 0, overrides = {}, created = time(),
    addedBy = addedBy }
  book.nextPlanID = book.nextPlanID + 1
  table.insert(book.plans, plan)
  ns.PlansEdited()
  return plan, true
end

-- finished: the plan was cleared because it's done, which keeps the Queue's order.
function ns.RemovePlan(id, finished)
  for i, p in ipairs(ns.Plans()) do
    if p.id == id then table.remove(ns.Plans(), i) break end
  end
  if finished then ns.Fire("SUB_PLAN_CHANGED") else ns.PlansEdited() end
end

function ns.SetPlanQty(id, qty)
  for _, p in ipairs(ns.Plans()) do
    if p.id == id then p.qty = math.max(p.made or 0, math.floor(qty)) end
  end
  ns.PlansEdited()
end

-- choice = "buy" | "make" | nil (back to automatic)
function ns.SetOverride(planID, itemID, choice)
  for _, p in ipairs(ns.Plans()) do
    if p.id == planID then p.overrides[itemID] = choice end
  end
  ns.PlansEdited()
end

function ns.ClearAllPlans()
  wipe(ns.Plans())
  ns.PlansEdited()
end

function ns.ClearFinishedPlans()
  local plans = ns.Plans()
  for i = #plans, 1, -1 do
    local p = plans[i]
    if (p.made or 0) >= p.qty then table.remove(plans, i) end
  end
  ns.PlansEdited()
end

-- ---------------------------------------------------------------------------------------------
-- Slash commands
-- ---------------------------------------------------------------------------------------------
local HELP = {
  "/sub - open or close the planner",
  "/sub add <item link or ID> [qty] - plan a craft",
  "/sub next - craft the next step (or bind a key: Key Bindings > AddOns > Subassembly)",
  "/sub list - send the shopping list to Auctionator or Profiteer",
  "/sub quote - live-quote the shopping list (AH open)",
  "/sub grab - move planned materials from the bank to your bags (bank open)",
  "/sub crafts - the craft log: what you've made and what it cost",
  "/sub options - settings",
  "/sub minimap - show or hide the minimap button",
  "/sub read - open and read each profession Subassembly hasn't seen yet",
  "/sub status - what Subassembly can see (price source, recipes, crafting mode)",
  "/sub ui - where the profession window and Subassembly's buttons are",
}

SLASH_SUBASSEMBLY1 = "/subassembly"
SLASH_SUBASSEMBLY2 = "/sub"
SlashCmdList.SUBASSEMBLY = function(msg)
  msg = strtrim(msg or "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    ns.ToggleWindow()
  elseif cmd == "add" then
    local id = rest:match("item:(%d+)") or rest:match("^(%d+)")
    local qty = rest:match("%]|h|r%s*(%d+)%s*$") or rest:match("^%d+%s+(%d+)") or 1
    if not id then ns.Print("usage: /sub add <item link or ID> [qty]") return end
    ns.AddPlan(id, qty)
    ns.ShowWindow()
  elseif cmd == "next" then
    ns.CraftNext() -- typed or from a macro: crafts, or opens the profession through the API
  elseif cmd == "list" then
    ns.ExportShoppingList()
  elseif cmd == "quote" then
    ns.QuoteShoppingList()
  elseif cmd == "grab" then
    ns.GrabFromBank()
  elseif cmd == "crafts" or cmd == "log" then
    ns.ToggleCraftLog()
  elseif cmd == "options" or cmd == "config" then
    ns.OpenOptions()
  elseif cmd == "read" then
    ns.ReadProfessions()
  elseif cmd == "minimap" then
    if not ns.HasMinimapButton() then ns.Print("the minimap button library didn't load.") return end
    ns.SetMinimapButtonShown(not ns.settings.minimapButton)
    ns.Print("minimap button " .. (ns.settings.minimapButton and "shown." or "hidden. /sub minimap brings it back."))
  elseif cmd == "status" then
    for _, line in ipairs(ns.StatusLines()) do ns.Print(line) end
  elseif cmd == "ui" then
    for _, line in ipairs(ns.UIDiagnostics()) do ns.Print(line) end
  else
    for _, line in ipairs(HELP) do ns.Print(line) end
  end
end

-- Addon compartment (minimap addon menu)
function Subassembly_OnAddonCompartmentClick(_, button)
  if button == "RightButton" then ns.OpenOptions() else ns.ToggleWindow() end
end

-- Key binding labels (Bindings.xml)
BINDING_HEADER_SUBASSEMBLY = "Subassembly"
_G["BINDING_NAME_CLICK SubassemblyCraftButton:LeftButton"] = "Craft next step"
BINDING_NAME_SUBASSEMBLY_TOGGLE = "Open / close the planner"
function Subassembly_Toggle() ns.ToggleWindow() end
BINDING_NAME_SUBASSEMBLY_CRAFTLOG = "Open / close the craft log"
function Subassembly_ToggleCraftLog() ns.ToggleCraftLog() end
