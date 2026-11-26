-- The live model: every plan's cost tree, the shared allocation (grab / mail / buy / craft),
-- the craft order and totals. Recomputed (debounced) whenever plans, inventory, recipes or
-- prices change; the UI and the craft queue read ns.model. No frames here.
local _, ns = ...

local Planner = ns.Planner

local function wantedFromTree(root, wanted)
  if not root then return end
  local function visit(node)
    wanted[node.itemID] = true
    for _, opt in ipairs(node.options or {}) do
      for _, child in ipairs(opt.children) do visit(child) end
    end
  end
  visit(root)
end

-- How many crafts of a step the bags allow right now.
local function craftableNow(step, bags)
  local n = math.huge
  for _, reagent in ipairs(step.recipe.reagents) do
    n = math.min(n, math.floor((bags[reagent[1]] or 0) / reagent[2]))
  end
  if n == math.huge then n = step.crafts end
  return math.max(0, n)
end

function ns.Recalc()
  local ctx = ns.PlannerContext()
  local model = { plans = {}, alloc = Planner.NewAllocation(), wanted = {} }

  for _, plan in ipairs(ns.char.plans) do
    local ok, root = pcall(Planner.BuildTree, ctx, plan)
    if not ok then geterrorhandler()(root); root = nil end
    model.plans[#model.plans + 1] = { plan = plan, root = root }
    wantedFromTree(root, model.wanted)
  end

  local pool = ns.BuildPool(model.wanted)
  local opts = { useBank = ns.settings.useBank, useAlts = ns.settings.useAltInventory }
  for _, entry in ipairs(model.plans) do
    if entry.root then Planner.Allocate(entry.root, entry.plan, pool, opts, model.alloc) end
  end

  local bags = ns.BagCounts()
  local me = ns.CharKey()
  model.steps = Planner.OrderedSteps(model.alloc)
  for _, step in ipairs(model.steps) do
    step.prof = step.recipe.prof
    step.mine = step.crafter == me
    step.ready = step.mine and craftableNow(step, bags) or 0
  end

  model.shopping, model.vendorRows, model.ahRows = Planner.ShoppingRows(model.alloc), {}, {}
  local buyTotal, unpriced = 0, 0
  for _, row in ipairs(model.shopping) do
    if row.source == "vendor" then
      table.insert(model.vendorRows, row)
    else
      table.insert(model.ahRows, row)
    end
    if row.total then buyTotal = buyTotal + row.total else unpriced = unpriced + 1 end
  end
  model.buyTotal, model.unpriced = buyTotal, unpriced

  local cost, revenue, complete = 0, 0, true
  for _, entry in ipairs(model.plans) do
    local r = entry.root
    if r then
      if r.cost and r.revenue then cost, revenue = cost + r.cost, revenue + r.revenue else complete = false end
    end
  end
  model.cost, model.revenue = cost, revenue
  model.profit = complete and (revenue - cost) or nil
  model.complete = complete
  model.t = GetTime()

  ns.model = model
  ns.Fire("SUB_MODEL_UPDATED", model)
  return model
end

-- Debounced recalculation.
local pending = false
function ns.Invalidate()
  if pending then return end
  pending = true
  C_Timer.After(0.15, function()
    pending = false
    if ns.char then ns.Recalc() end
  end)
end

for _, ev in ipairs({ "SUB_PLAN_CHANGED", "SUB_INVENTORY_CHANGED", "SUB_RECIPES_CHANGED",
  "SUB_QUOTE_UPDATED", "SUB_SETTINGS_CHANGED" }) do
  ns.On(ev, ns.Invalidate)
end

ns.On("SUB_LOGIN", function()
  -- Auctionator tells us when new scan data lands.
  local api = type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1
  if api and type(api.RegisterForDBUpdate) == "function" then
    pcall(api.RegisterForDBUpdate, "Subassembly", ns.Invalidate)
  end
  C_Timer.After(1, ns.Invalidate)
end)

-- Find the tree node for itemID in a plan's root (first match, display order).
function ns.FindNode(root, itemID)
  local found
  Planner.Walk(root, function(n) if not found and n.itemID == itemID then found = n end end)
  return found
end
