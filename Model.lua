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

-- What the errands cover: one plan's ID, or nil for all plans (the default). The trees are built
-- for every plan either way; allocation, shopping, the queue and the totals follow the scope.
local scope
function ns.Scope() return scope end
function ns.SetScope(id)
  scope = id
  ns.Recalc()
end

-- Builds a tree for each plan and allocates the ones inScope(entry) accepts (all when nil) into
-- one allocation, as the model does. Returns entries { plan=, root=, unit= }, the allocation, the
-- pool it drew on, what was kept on alts, the wanted set and the quantities priced. Sets
-- plan.auto (Planner.RememberChoices) on the plans it's given.
local function allocatePlans(ctx, plans, inScope)
  local entries, wanted = {}, {}
  local function build(plan)
    local ok, root = pcall(Planner.BuildTree, ctx, plan)
    if not ok then geterrorhandler()(root); root = nil end
    return root
  end
  for _, plan in ipairs(plans) do
    entries[#entries + 1] = { plan = plan, root = build(plan) }
  end
  -- A quoted item's price depends on how many you buy. Price it once, for the total the plans
  -- need across every branch, so each branch and the shopping list agree on one unit price.
  local priceQty = ns.PriceQuantities(entries)
  if next(priceQty) then
    ctx.snap.priceQty = priceQty
    for _, entry in ipairs(entries) do entry.root = build(entry.plan) end
  end
  for _, entry in ipairs(entries) do
    entry.unit = Planner.CraftUnit(ctx, entry.plan.itemID, entry.root)
    wantedFromTree(entry.root, wanted)
  end

  local pool = ns.BuildPool(wanted)
  local keptOnAlt = ns.DropKeptOnAlts(pool)
  ns.KeepListStockOnAlts(pool)
  -- What you own anywhere: a part whose materials you hold goes on Make (Planner buildNode).
  -- Rebuild the trees now that holdings are known.
  ctx.held = function(id)
    local p = pool[id]
    if not p then return 0 end
    local n = (p.bags or 0) + (p.mail or 0) + (p.incoming or 0) + (p.bank or 0)
    for _, a in ipairs(p.alts or {}) do n = n + (a.n or 0) end
    return n
  end
  for _, entry in ipairs(entries) do
    local ok, root = pcall(Planner.BuildTree, ctx, entry.plan)
    if ok then entry.root = root else geterrorhandler()(root) end
    Planner.RememberChoices(entry.plan, entry.root)
  end
  local alloc = Planner.NewAllocation()
  local opts = { useBank = ns.settings.useBank, useAlts = ns.settings.useAltInventory, me = ns.CharKey(), hold = true }
  for _, entry in ipairs(entries) do
    if entry.root and (not inScope or inScope(entry)) then Planner.Allocate(entry.root, entry.plan, pool, opts, alloc) end
  end
  Planner.Settle(pool, opts, alloc) -- alts' needs, once this character's steps are served
  return entries, alloc, pool, keptOnAlt, wanted, priceQty
end

-- How many of each item the plans would take from what you hold, as parts for other crafts
-- ({ [itemID] = n }). plans: plan tables, as ns.Plans() holds them (copies: plan.auto is set).
-- Nothing is saved and no event fires: Restock uses it to try plans before adding them.
function ns.PartsUsed(plans)
  local _, alloc = allocatePlans(ns.PlannerContext(), plans)
  return alloc.used
end

function ns.Recalc()
  local ctx = ns.PlannerContext()
  local found = false
  for _, plan in ipairs(ns.Plans()) do if plan.id == scope then found = true end end
  if not found then scope = nil end
  local function inScope(entry) return scope == nil or entry.plan.id == scope end
  -- ctx carries the one price snapshot every view reads (Opportunities, Lists, the API too)
  local model = { ctx = ctx, scope = scope }
  model.plans, model.alloc, _, model.keptOnAlt, model.wanted, model.priceQty =
    allocatePlans(ctx, ns.Plans(), inScope)

  local bags = ns.BagCounts()
  model.bags = bags -- what the bags held for this model: Inventory.lua compares new counts to it
  local me = ns.CharKey()
  model.steps = Planner.ApplyOrder(Planner.OrderedSteps(model.alloc), ns.QueueOrder())
  for _, step in ipairs(model.steps) do
    step.prof = step.recipe.prof
    step.mine = step.crafter == me
    step.ready = step.mine and craftableNow(step, bags) or 0
  end
  ns.PlanTools(model, bags)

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
    local r = inScope(entry) and entry.root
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

-- Tools: a step of yours that needs one you aren't carrying can't be crafted. Each missing tool
-- is fetched once (mailbox, then bank, then on its way) or bought, never multiplied by crafts.
function ns.PlanTools(model, _bags)
  local alloc, seen = model.alloc, {}
  model.tools = {}
  local mail, incoming = ns.MailCounts and ns.MailCounts(true) or {}, ns.IncomingCounts and ns.IncomingCounts() or {}
  local bank = ns.settings.useBank and ns.BankCounts() or {}
  for _, step in ipairs(model.steps) do
    for _, name in ipairs(step.mine and step.recipe.tools or {}) do
      local id = ns.ToolItemID(name)
      local have = ns.HasTool(id) or ns.RequirementMet(step.recipeID, name) == true
      if not have then
        step.missingTool = step.missingTool or name
        step.ready = 0
        if not seen[name] then
          seen[name] = true
          local t = { name = name, itemID = id, recipe = step.recipe.name, where = "buy" }
          if id and (mail[id] or 0) > 0 then t.where = "mail"; alloc.collect[id] = (alloc.collect[id] or 0) + 1
          elseif id and (bank[id] or 0) > 0 then t.where = "bank"; alloc.grab[id] = (alloc.grab[id] or 0) + 1
          elseif id and (incoming[id] or 0) > 0 then t.where = "incoming"; alloc.incoming[id] = (alloc.incoming[id] or 0) + 1
          elseif id then
            local unit, source, meta = model.ctx.buyUnit(id, 1)
            local b = alloc.buy[id] or { qty = 0, unit = unit, source = source, meta = meta }
            b.qty, b.tool = b.qty + 1, true
            alloc.buy[id] = b
          else t.where = "unknown" end
          model.tools[#model.tools + 1] = t
        end
      end
    end
  end
end

-- Debounced recalculation. While items are moving (Take from mail, Grab from bank, a craft) an
-- item can be briefly in neither place or both, so recalculation holds until the moves are done.
local held, dirty = 0, false
-- Alts' items you chose to keep (the Shopping tab's Buy on a mail row) leave the pool, so the
-- planner buys instead. The choice lives on the plans it was made for (plan.keepOnAlt =
-- { [charKey] = { [itemID] = true } }), so it ends with them: a new plan mails as usual.
-- Returns { [itemID] = { {owner=, n=}, ... } } of what was left out.
function ns.DropKeptOnAlts(pool)
  local out = {}
  local function kept(owner, id)
    for _, plan in ipairs(ns.Plans()) do
      local k = plan.keepOnAlt and plan.keepOnAlt[owner]
      if k and k[id] then return true end
    end
  end
  for id, p in pairs(pool) do
    for i = #(p.alts or {}), 1, -1 do
      local a = p.alts[i]
      if kept(a.owner, id) then
        table.remove(p.alts, i)
        out[id] = out[id] or {}
        table.insert(out[id], { owner = a.owner, n = a.n or 0 })
      end
    end
  end
  return out
end

-- An item on one of your lists is stock you mean to keep: your alts' copies of it, up to its
-- target (the highest, on more than one list), leave the pool, so they're never mailed over as
-- parts for other crafts. Restock then counts them toward that target. This character's own
-- bags and bank still serve as parts.
function ns.KeepListStockOnAlts(pool)
  local targets = {}
  for _, l in ipairs(ns.db.lists or {}) do
    for _, it in ipairs(l.items or {}) do
      if pool[it.itemID] then targets[it.itemID] = math.max(targets[it.itemID] or 0, it.target or 0) end
    end
  end
  for id, keep in pairs(targets) do
    for _, a in ipairs(pool[id].alts or {}) do
      if keep <= 0 then break end
      local n = math.min(keep, a.n or 0)
      a.n, keep = (a.n or 0) - n, keep - n
    end
  end
end

-- on: for the current plans (the selected one, or all), buy itemID rather than mail it from
-- `owner`. off: mail it again, for every plan.
function ns.SetKeepOnAlt(owner, itemID, on)
  local scope = ns.Scope()
  for _, plan in ipairs(ns.Plans()) do
    if on and (scope == nil or plan.id == scope) then
      plan.keepOnAlt = plan.keepOnAlt or {}
      plan.keepOnAlt[owner] = plan.keepOnAlt[owner] or {}
      plan.keepOnAlt[owner][itemID] = true
    elseif not on and plan.keepOnAlt and plan.keepOnAlt[owner] then
      plan.keepOnAlt[owner][itemID] = nil
      if not next(plan.keepOnAlt[owner]) then plan.keepOnAlt[owner] = nil end
      if not next(plan.keepOnAlt) then plan.keepOnAlt = nil end
    end
  end
  ns.Invalidate()
end

-- settle: seconds to wait before recalculating, for the last bag update to land (default 0.6;
-- 0 when the caller has already seen it land).
function ns.HoldRecalc(on, settle)
  held = math.max(0, held + (on and 1 or -1))
  if held == 0 and dirty then
    dirty = false
    if settle == 0 then ns.Invalidate() else C_Timer.After(settle or 0.6, ns.Invalidate) end
  end
end

function ns.RecalcHeld() return held > 0 end

-- Recalculate once things go quiet: 0.15 s after the last change, 0.5 s after the first at most.
local recalcSoon = ns.Debounce(0.15, 0.5, function()
  if held > 0 then dirty = true return end
  if ns.char then ns.Recalc() end
end)

function ns.Invalidate()
  if held > 0 then dirty = true return end
  recalcSoon()
end

for _, ev in ipairs({ "SUB_PLAN_CHANGED", "SUB_INVENTORY_CHANGED", "SUB_RECIPES_CHANGED",
  "SUB_QUOTE_UPDATED", "SUB_SETTINGS_CHANGED", "SUB_LISTS_CHANGED" }) do -- lists: their stock is kept on alts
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

-- How many of each quoted item the plans' trees use (every plan, current choices): the
-- quantity its live quote is walked for. Only items with a fresh quote's depth are listed;
-- every other price is per unit whatever the quantity.
-- every = true counts every item (what a quote should be asked for).
function ns.PriceQuantities(entries, every)
  local q = {}
  for _, entry in ipairs(entries) do
    Planner.Walk(entry.root, function(n)
      if not n.isRoot and (every or ns.HasQuoteDepth(n.itemID)) then q[n.itemID] = (q[n.itemID] or 0) + n.qty end
    end)
  end
  return q
end

-- Find the tree node for itemID in a plan's root (first match, display order).
function ns.FindNode(root, itemID)
  local found
  Planner.Walk(root, function(n) if not found and n.itemID == itemID then found = n end end)
  return found
end
