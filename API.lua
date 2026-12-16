-- Public API for other add-ons: Subassembly.API.v1. The contract (shapes, units, reason codes,
-- events, stability rules) is docs/API.md; change it only by adding, and raise MINOR when you
-- do. This file is a thin adapter over ns.*: argument checks, copies, attribution, the chat
-- notice and event forwarding. No planning logic lives here.
--
-- Errors: a caller's mistake raises error(msg, level) at the caller's line. Validators below
-- raise at level 3 (validator -> API function -> caller); API functions raise at level 2.
-- Never `return f()` where f can raise: a tail call drops a frame and blames the wrong line.
local _, ns = ...

local CallbackHandler = LibStub("CallbackHandler-1.0")

---@class SubassemblyAPIv1
local api = { MINOR = 1 }

Subassembly = Subassembly or {}
Subassembly.API = Subassembly.API or {}
Subassembly.API.v1 = api

local PREFIX = "Subassembly API: "
local floor = math.floor

-- ---------------------------------------------------------------------------------------------
-- Readiness and callbacks
-- ---------------------------------------------------------------------------------------------
local callbacks = CallbackHandler:New(api)
local ready = false

---True once saved variables are loaded and the character is known (after PLAYER_LOGIN).
---@return boolean
function api.IsReady() return ready end

ns.On("SUB_LOGIN", function()
  ready = true
  callbacks:Fire("READY")
end)

local function forward(event, ...)
  if ready then callbacks:Fire(event, ...) end
end
ns.On("SUB_PLAN_CHANGED", function() forward("PLANS_CHANGED") end)
ns.On("SUB_LISTS_CHANGED", function() forward("LISTS_CHANGED") end)
ns.On("SUB_CRAFT_LOGGED", function(entry) forward("CRAFT_LOG_UPDATED", entry and entry.o or nil) end)

-- Recipes, Master Chef and the alt-recipes setting: at most one RECIPES_CHANGED per frame.
local recipesQueued = false
local function recipesChanged()
  if recipesQueued then return end
  recipesQueued = true
  C_Timer.After(0, function()
    recipesQueued = false
    forward("RECIPES_CHANGED")
  end)
end
ns.On("SUB_RECIPES_CHANGED", recipesChanged)
ns.On("SUB_SETTINGS_CHANGED", recipesChanged)

-- ---------------------------------------------------------------------------------------------
-- Argument checks (each raises at level 3: the API function's caller)
-- ---------------------------------------------------------------------------------------------
local function checkCaller(caller)
  if type(caller) ~= "string" or #caller < 1 or #caller > 64 or caller:find("|", 1, true) then
    error(PREFIX .. "the first argument must be your add-on's name (a string of 1 to 64 characters, no \"|\")", 3)
  end
end

-- itemID, plain-digit string, item link or "item:N..." -> positive integer itemID, else nil.
-- Strings go through digit patterns only (no hex, no exponent, so "1e999" cannot become inf);
-- numbers must be finite integers below 2^31 (this also rejects inf and nan).
local function toItemID(item)
  local id
  if type(item) == "number" then
    id = item
  elseif type(item) == "string" then
    id = tonumber(item:match("^%d+$") or item:match("item:(%d+)"))
  end
  if not id or not (id > 0 and id < 2 ^ 31 and id == floor(id)) then return nil end
  return id
end

local function checkItem(item)
  local id = toItemID(item)
  if not id then
    error(PREFIX .. "item must be an itemID, an item link or an \"item:N\" string (got " .. tostring(item) .. ")", 3)
  end
  return id
end

-- nil -> default; a number is floored, then clamped to 1..max; anything else raises.
local function checkLimit(v, default, max, name)
  if v == nil then return default end
  if type(v) ~= "number" then error(PREFIX .. name .. " must be a number", 3) end
  return math.max(1, math.min(max, floor(v)))
end

local function checkWriteReady()
  if not ready then
    error(PREFIX .. "not ready yet: wait for IsReady() or the READY callback", 3)
  end
end

-- ---------------------------------------------------------------------------------------------
-- Reads. Every read returns nil before ready (after checking its arguments).
-- ---------------------------------------------------------------------------------------------
local function round(x) return x and floor(x + 0.5) or nil end

local function charName(key)
  local n = key and ns.CharName(key)
  if n == "?" then return nil end
  return n
end

-- Unrounded costs per unit, one small function per basis so GetBreakEven pays only for the
-- basis it was asked for. GetItemCost rounds a copy of all five. makeNow walks the recipe tree,
-- so it is the heaviest.
local function lastCrafted(id)
  local each, t, how = ns.LastCrafted(id)
  if t then return { each = each, time = t, how = each and how or nil } end
end

local function avgCrafted(id)
  local avg, window = ns.AvgCrafted(id)
  if avg then return { each = avg, window = window } end
end

local function makeNow(id)
  local make, recipeID = ns.Planner.MakeCost(ns.Prices(), id)
  if make then return { each = make, recipeID = recipeID } end
end

local function buyNow(id)
  local buy, src = ns.Prices().buyUnit(id, 1)
  if buy then return { each = buy, source = src } end
end

local function sellNow(id)
  local sell, src = ns.Prices().sellUnit(id)
  if sell then return { each = sell, source = src } end
end

local COST_OF = { lastCrafted = lastCrafted, avgCrafted = avgCrafted, makeNow = makeNow, buyNow = buyNow }

---@class SubassemblyItemCost
---@field itemID number
---@field lastCrafted {each: number|nil, time: number, how: "then"|"now"|nil}|nil
---@field avgCrafted {each: number, window: "30 days"|"all time"}|nil
---@field makeNow {each: number, recipeID: number}|nil
---@field buyNow {each: number, source: "AH"|"vendor"|"quote"}|nil
---@field sellNow {each: number, source: "AH"|"vendor"|"quote"}|nil

---Every cost Subassembly knows for one unit of an item. Fields are nil when unknown.
---@param caller string your add-on's name
---@param item number|string itemID, item link or "item:N"
---@return SubassemblyItemCost|nil
function api.GetItemCost(caller, item)
  checkCaller(caller)
  local id = checkItem(item)
  if not ready then return nil end
  local c = { itemID = id, lastCrafted = lastCrafted(id), avgCrafted = avgCrafted(id), makeNow = makeNow(id),
    buyNow = buyNow(id), sellNow = sellNow(id) }
  for _, k in ipairs({ "lastCrafted", "avgCrafted", "makeNow", "buyNow", "sellNow" }) do
    if c[k] then c[k].each = round(c[k].each) end
  end
  return c
end

---The lowest listing price whose proceeds after the AH cut cover the chosen cost (rounded up to
---whole copper). Deposit not included.
---@param caller string
---@param item number|string
---@param basis "lastCrafted"|"avgCrafted"|"makeNow"|"buyNow"
---@return number|nil copper
function api.GetBreakEven(caller, item, basis)
  checkCaller(caller)
  local id = checkItem(item)
  if not COST_OF[basis] then
    error(PREFIX .. "basis must be \"lastCrafted\", \"avgCrafted\", \"makeNow\" or \"buyNow\" (got " .. tostring(basis) .. ")", 2)
  end
  if not ready then return nil end
  local b = COST_OF[basis](id)
  if not (b and b.each) then return nil end
  return math.ceil(math.ceil(b.each - 1e-6) / ns.AH_CUT - 1e-6)
end

---One item's craft history from the account-wide craft log. nil when never crafted.
---@param caller string
---@param item number|string
---@param maxBatches number|nil newest batches to return, default 20, clamped to 1..500
---@return table|nil
function api.GetCraftHistory(caller, item, maxBatches)
  checkCaller(caller)
  local id = checkItem(item)
  local limit = checkLimit(maxBatches, 20, 500, "maxBatches")
  if not ready then return nil end
  local h = ns.CraftHistory(id)
  if h.made == 0 then return nil end
  local out = { itemID = id, made = h.made, recent = h.recent, avgEach = round(h.avgEach),
    avgWindow = h.avgWindow, batches = {}, days = {} }
  for i = 1, math.min(#h.batches, limit) do
    local b = h.batches[i]
    local reagents = {}
    for j, g in ipairs(b.reagents) do
      reagents[j] = { itemID = g.itemID, qty = g.qty, cost = round(g.cost), priced = g.priced, now = g.now and true or false }
    end
    out.batches[i] = { time = b.t, last = b.last, characterKey = b.char, character = charName(b.char),
      recipeID = b.recipe, crafts = b.crafts, made = b.made, cost = round(b.cost), each = round(b.each),
      how = b.how, reagents = reagents }
  end
  for i, d in ipairs(h.days) do
    out.days[i] = { day = d.day, time = d.t, made = d.made, cost = round(d.cost), each = round(d.each), how = d.how }
  end
  return out
end

---Every item in the craft log, most recently crafted first.
---@param caller string
---@return {itemID: number, made: number, recent: number, last: number}[]|nil
function api.GetCraftedItems(caller)
  checkCaller(caller)
  if not ready then return nil end
  local out = {}
  for i, it in ipairs(ns.CraftLogItems()) do
    out[i] = { itemID = it.itemID, made = it.made, recent = it.recent, last = it.last }
  end
  return out
end

---Usable recipes that make the item (this character's, plus alts' with "use alt recipes" on).
---@param caller string
---@param item number|string
---@return {recipeID: number, crafter: string|nil, crafterKey: string, prof: string|nil}[]|nil
function api.CanCraft(caller, item)
  checkCaller(caller)
  local id = checkItem(item)
  if not ready then return nil end
  local rs = ns.RecipesFor(id)
  if #rs == 0 then return nil end
  local out = {}
  for i, r in ipairs(rs) do
    out[i] = { recipeID = r.recipeID, crafterKey = r.crafter, crafter = charName(r.crafter),
      prof = r.recipe and r.recipe.prof }
  end
  return out
end

---The current plan book. Plan ids are only valid within it: key on itemID.
---@param caller string
---@return {id: number, itemID: number, qty: number, made: number, addedBy: string|nil, created: number|nil}[]|nil
function api.GetPlans(caller)
  checkCaller(caller)
  if not ready then return nil end
  local out = {}
  for i, p in ipairs(ns.Plans()) do
    out[i] = { id = p.id, itemID = p.itemID, qty = p.qty, made = p.made or 0, addedBy = p.addedBy, created = p.created }
  end
  return out
end

---Every list (account-wide), with its items' targets.
---@param caller string
---@return {id: number, name: string, items: {itemID: number, target: number, addedBy: string|nil}[]}[]|nil
function api.GetLists(caller)
  checkCaller(caller)
  if not ready then return nil end
  local out = {}
  for i, l in ipairs(ns.Lists()) do
    local items = {}
    for j, it in ipairs(l.items) do items[j] = { itemID = it.itemID, target = it.target, addedBy = it.addedBy } end
    out[i] = { id = l.id, name = l.name, items = items }
  end
  return out
end

---The most profitable recipes you can use, best profit first. Money is PER CRAFT. Expensive:
---ranks every known recipe; don't call it per frame or per tooltip.
---@param caller string
---@param limit number|nil default 50, clamped to 1..500
---@return table[]|nil
function api.GetOpportunities(caller, limit)
  checkCaller(caller)
  local n = checkLimit(limit, 50, 500, "limit")
  if not ready then return nil end
  local out = {}
  for _, r in ipairs(ns.Planner.Opportunities(ns.Prices(), ns.KnownRecipes())) do
    if r.profit then
      out[#out + 1] = { itemID = r.itemID, recipeID = r.recipeID, yield = r.yield, cost = round(r.cost),
        sell = round(r.sell), profit = round(r.profit), margin = r.margin, chainCost = round(r.chainCost),
        chainProfit = round(r.chainProfit) }
      if #out >= n then break end
    end
  end
  return out
end

-- ---------------------------------------------------------------------------------------------
-- Chat notice: writes in one frame are announced on the next, one line per caller per kind.
-- ---------------------------------------------------------------------------------------------
local KINDS = { "created", "plans", "raised", "listAdd", "listSet" }
local pending, flushQueued = {}, false

local function joinFew(list)
  local shown = {}
  for i = 1, math.min(#list, 5) do shown[i] = list[i] end
  local s = table.concat(shown, ", ")
  if #list > 5 then s = s .. ", …and " .. (#list - 5) .. " more" end
  return s
end

local function lineFor(caller, kind, list)
  local n = #list
  if kind == "created" then
    return ("%s created %s %s"):format(caller, n == 1 and "list" or "lists", joinFew(list))
  elseif kind == "plans" then
    return n == 1 and ("%s added a plan (%s)"):format(caller, list[1])
      or ("%s added %d plans (%s)"):format(caller, n, joinFew(list))
  elseif kind == "raised" then
    return n == 1 and ("%s raised a plan (%s)"):format(caller, list[1])
      or ("%s raised %d plans (%s)"):format(caller, n, joinFew(list))
  elseif kind == "listAdd" then
    return n == 1 and ("%s added %s"):format(caller, list[1])
      or ("%s added %d list items (%s)"):format(caller, n, joinFew(list))
  else -- listSet
    return n == 1 and ("%s set %s"):format(caller, list[1])
      or ("%s changed %d list targets (%s)"):format(caller, n, joinFew(list))
  end
end

local function flush()
  flushQueued = false
  local p = pending
  pending = {}
  local callers = {}
  for caller in pairs(p) do callers[#callers + 1] = caller end
  table.sort(callers)
  for _, caller in ipairs(callers) do
    for _, kind in ipairs(KINDS) do
      local list = p[caller][kind]
      if list then ns.Print(lineFor(caller, kind, list)) end
    end
  end
end

local function note(caller, kind, text)
  local p = pending[caller] or {}
  pending[caller] = p
  p[kind] = p[kind] or {}
  table.insert(p[kind], text)
  if not flushQueued then
    flushQueued = true
    C_Timer.After(0, flush)
  end
end

-- ---------------------------------------------------------------------------------------------
-- Writes. They raise before ready (dropping a write quietly is worse than failing loudly).
-- ---------------------------------------------------------------------------------------------
local MAX_QTY, MAX_TARGET = 10000, 100000

local function isWhole(v, max) return type(v) == "number" and v == floor(v) and v >= 1 and v <= max end

---Plan `qty` of an item (rounded up to whole crafts). An existing plan for it is raised.
---@param caller string
---@param item number|string
---@param qty number whole number, 1..10000 items
---@return number|nil planID only valid in the current plan book (key on itemID)
---@return number|string total qty in items, or the reason: "not_craftable"
function api.AddPlan(caller, item, qty)
  checkCaller(caller)
  checkWriteReady()
  local id = checkItem(item)
  if not isWhole(qty, MAX_QTY) then
    error(PREFIX .. "qty must be a whole number from 1 to " .. MAX_QTY .. " (got " .. tostring(qty) .. ")", 2)
  end
  if #ns.RecipesFor(id) == 0 then return nil, "not_craftable" end
  local unit = ns.Planner.CraftUnit(ns.PlannerContext(), id)
  local add = math.ceil(qty / unit) * unit
  local plan, created = ns.AddPlan(id, add, caller)
  if created then
    note(caller, "plans", ("%s ×%d"):format(ns.ItemName(id), add))
  else
    note(caller, "raised", ("%s +%d, now ×%d"):format(ns.ItemName(id), add, plan.qty))
  end
  return plan.id, plan.qty
end

---Put an item on a list (by id, or by name: a new name creates the list, without selecting it).
---@param caller string
---@param item number|string
---@param target number|nil 1..100000; nil: a new item gets one craft's worth, an existing one keeps its target
---@param list number|string list id, or a name (surrounding whitespace is trimmed; empty raises)
---@return number|nil listID
---@return number|string the item's target, or the reason: "not_craftable" | "no_list"
function api.AddToList(caller, item, target, list)
  checkCaller(caller)
  checkWriteReady()
  local id = checkItem(item)
  if target ~= nil and not isWhole(target, MAX_TARGET) then
    error(PREFIX .. "target must be nil or a whole number from 1 to " .. MAX_TARGET .. " (got " .. tostring(target) .. ")", 2)
  end
  if type(list) == "string" then list = list:match("^%s*(.-)%s*$") end
  local l
  if type(list) == "number" then
    l = ns.GetList(list)
    if not l then return nil, "no_list" end
  elseif type(list) == "string" and list ~= "" then
    for _, x in ipairs(ns.Lists()) do
      if x.name == list then l = x break end
    end
  else
    error(PREFIX .. "list must be a list id or a non-empty list name", 2)
  end
  if #ns.RecipesFor(id) == 0 then return nil, "not_craftable" end
  if not l then
    l = ns.CreateList(list, nil, true)
    note(caller, "created", ("\"%s\""):format(l.name))
  end
  for _, it in ipairs(l.items) do
    if it.itemID == id then
      if target and target ~= it.target then
        ns.SetListTarget(l.id, id, target)
        note(caller, "listSet", ("%s's target to %d in \"%s\""):format(ns.ItemName(id), target, l.name))
      end
      return l.id, it.target
    end
  end
  local t = target or ns.DefaultTarget(id)
  ns.SetListTarget(l.id, id, t, caller)
  note(caller, "listAdd", ("%s to list \"%s\""):format(ns.ItemName(id), l.name))
  return l.id, t
end

---Open the planner. In combat it prints a notice and does nothing.
---@param caller string
function api.ShowWindow(caller)
  checkCaller(caller)
  checkWriteReady()
  ns.ShowWindow()
end

---Open the Craft Log on an item.
---@param caller string
---@param item number|string
function api.ShowCraftLog(caller, item)
  checkCaller(caller)
  checkWriteReady()
  local id = checkItem(item)
  ns.ShowCraftLog(id)
end
