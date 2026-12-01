-- The planning engine: cost tree with buy/make choices, inventory allocation, shopping list,
-- craft order and the profit ranking. Pure logic: no frames, no WoW API. Everything it needs
-- about the game comes in through a context table, so it runs in the offline tests too.
--
-- ctx = {
--   recipesFor(itemID)       -> { { recipeID=, recipe=, crafter= }, ... } recipes you may use
--   buyUnit(itemID, qty)     -> copper per unit, source ("AH"|"quote"|"vendor") or nil
--   sellUnit(itemID)         -> copper per unit after the AH cut, or nil
-- }
-- recipe = { name=, output=itemID, yield=n, reagents={ {itemID, qty}, ... }, prof=key }
local _, ns = ...
ns = ns or {}

local Planner = {}
ns.Planner = Planner

local ceil, floor, huge = math.ceil, math.floor, math.huge

local function mul(a, b) if a == nil or b == nil then return nil end return a * b end

-- ---------------------------------------------------------------------------------------------
-- Cost tree
-- ---------------------------------------------------------------------------------------------

-- Builds the node for `qty` of itemID. `ancestors` holds the itemIDs above this node (cycle cut).
local function buildNode(ctx, itemID, qty, overrides, ancestors, depth, isRoot)
  local node = {
    itemID = itemID, qty = qty, depth = depth, isRoot = isRoot,
    children = {}, options = {},
  }

  local unit, source = ctx.buyUnit(itemID, qty)
  node.buyUnit, node.buySource = unit, source
  node.buyTotal = mul(unit, qty)

  -- Every usable recipe that doesn't loop back to an ancestor; keep the cheapest to make.
  ancestors[itemID] = true
  local best
  for _, r in ipairs(ctx.recipesFor(itemID) or {}) do
    local recipe = r.recipe
    local loops = false
    for _, reagent in ipairs(recipe.reagents) do
      if ancestors[reagent[1]] then loops = true break end
    end
    if not loops then
      local yield = (recipe.yield and recipe.yield > 0) and recipe.yield or 1
      local crafts = ceil(qty / yield)
      local option = { recipeID = r.recipeID, recipe = recipe, crafter = r.crafter,
        yield = yield, crafts = crafts, children = {} }
      local total, complete = 0, true
      for _, reagent in ipairs(recipe.reagents) do
        local child = buildNode(ctx, reagent[1], reagent[2] * crafts, overrides, ancestors, depth + 1, false)
        option.children[#option.children + 1] = child
        if child.cost == nil then complete = false else total = total + child.cost end
      end
      option.leftover = crafts * yield - qty
      if option.leftover > 0 and unit then
        option.leftoverCredit = floor(option.leftover * unit)
        total = total - option.leftoverCredit
      end
      option.makeTotal = complete and total or nil
      option.incomplete = not complete
      node.options[#node.options + 1] = option
      if not best
        or (option.makeTotal and (best.makeTotal == nil or option.makeTotal < best.makeTotal)) then
        best = option
      end
    end
  end
  ancestors[itemID] = nil

  node.make = best
  node.canMake = best ~= nil
  node.canBuy = unit ~= nil
  node.makeTotal = best and best.makeTotal
  if best then
    node.recipeID, node.recipe, node.crafter = best.recipeID, best.recipe, best.crafter
    node.crafts, node.yield, node.children = best.crafts, best.yield, best.children
  end
  if node.buyTotal and node.makeTotal then node.saving = node.buyTotal - node.makeTotal end

  -- The choice: root always makes; then the plan's override; then whichever is cheaper.
  local auto
  if node.canMake and node.canBuy then
    if node.makeTotal and node.makeTotal < node.buyTotal then auto = "make" else auto = "buy" end
  elseif node.canMake then auto = "make"
  else auto = "buy" end
  node.auto = auto

  local choice = auto
  local override = overrides and overrides[itemID]
  if isRoot then
    choice = node.canMake and "make" or "buy"
  elseif override == "buy" or (override == "make" and node.canMake) then
    choice = override
    node.overridden = override ~= auto
  end
  node.choice = choice

  if choice == "make" then node.cost = node.makeTotal else node.cost = node.buyTotal end
  node.incomplete = node.cost == nil
  return node
end

-- The tree for one plan: plan = { itemID=, qty=, made=, overrides={ [itemID]="buy"|"make" } }.
-- Returns the root node with .profit fields, or nil when nothing is left to make.
function Planner.BuildTree(ctx, plan)
  local remaining = (plan.qty or 0) - (plan.made or 0)
  if remaining <= 0 then return nil end
  local root = buildNode(ctx, plan.itemID, remaining, plan.overrides or {}, {}, 0, true)
  local sell = ctx.sellUnit(plan.itemID)
  root.sellUnit = sell
  root.revenue = mul(sell, remaining)
  if root.revenue and root.cost then
    root.profit = root.revenue - root.cost
    root.margin = root.cost > 0 and root.profit / root.cost or nil
  end
  -- The final craft on its own: its parts at what they'd fetch on the market (make cost when
  -- they have no price). A chain can profit overall while the last step loses: then you'd do
  -- better selling the parts. profit = craftProfit + partsProfit.
  if root.choice == "make" then
    local value = 0
    for _, child in ipairs(root.children) do
      local v = child.buyTotal or child.cost
      if v == nil then value = nil break end
      value = value + v
    end
    if value then
      root.craftCost = value - (root.make.leftoverCredit or 0)
      if root.revenue then root.craftProfit = root.revenue - root.craftCost end
      if root.cost then root.partsProfit = root.craftCost - root.cost end
    end
  end
  return root
end

-- How many one craft of a plan's item makes: the chosen recipe's yield (the first usable recipe's
-- when nothing is left to make). Variable yields (an average like 1.5) step by one.
function Planner.CraftUnit(ctx, itemID, root)
  local y = root and root.yield
  if not y then
    local r = (ctx.recipesFor(itemID) or {})[1]
    y = r and r.recipe.yield
  end
  y = tonumber(y) or 1
  if y > 1 and y == floor(y) then return y end
  return 1
end

-- qty rounded up to whole crafts of `unit`, at least one craft.
function Planner.RoundToCrafts(qty, unit)
  unit = unit or 1
  return math.max(1, ceil((tonumber(qty) or 1) / unit)) * unit
end

-- Calls fn(node) for every node in display order (parents before children).
function Planner.Walk(node, fn)
  if not node then return end
  fn(node)
  if node.choice == "make" or node.isRoot then
    for _, child in ipairs(node.children) do Planner.Walk(child, fn) end
  end
end

-- What each item resolves to in this tree: { [itemID] = { choice=, recipeID=, recipe=,
-- crafter=, yield=, depth= } }. Allocation uses these, so it agrees with what the tree shows.
function Planner.Choices(root, into)
  into = into or {}
  Planner.Walk(root, function(node)
    local c = into[node.itemID]
    if not c then
      into[node.itemID] = { choice = node.choice, recipeID = node.recipeID, recipe = node.recipe,
        crafter = node.crafter, yield = node.yield, depth = node.depth,
        source = node.buySource, buyUnit = node.buyUnit }
    elseif node.depth > c.depth then
      c.depth = node.depth
    end
  end)
  return into
end

-- ---------------------------------------------------------------------------------------------
-- Allocation: turn choices + inventory into grab / mail / buy / craft lists
-- ---------------------------------------------------------------------------------------------

-- pool = { [itemID] = { bags=n, mail=n, incoming=n, bank=n, alts={ {owner=, n=}, ... } } }
--   (consumed in place). mail: in this character's mailbox; incoming: bought or sent, not seen yet.
-- opts = { useBank=bool, useAlts=bool }
-- Returns an allocation: { grab={[id]=n}, collect={[id]=n} (from the mailbox),
--   incoming={[id]=n}, mail={[owner]={[id]=n}}, buy={[id]={qty=,source=,unit=}},
--   steps={[recipeID]={crafts=,recipe=,crafter=,depth=}}, used={[id]=n} }
function Planner.NewAllocation()
  return { grab = {}, collect = {}, incoming = {}, mail = {}, buy = {}, steps = {}, used = {} }
end

local function take(pool, itemID, need, opts, alloc)
  local have = pool[itemID]
  if not have or need <= 0 then return need end
  local n = math.min(have.bags or 0, need)
  if n > 0 then
    have.bags = have.bags - n; need = need - n
    alloc.used[itemID] = (alloc.used[itemID] or 0) + n
  end
  -- already yours, waiting at the mailbox (or on its way there)
  for _, field in ipairs({ "mail", "incoming" }) do
    n = need > 0 and math.min(have[field] or 0, need) or 0
    if n > 0 then
      have[field] = have[field] - n; need = need - n
      local into = field == "mail" and alloc.collect or alloc.incoming
      into[itemID] = (into[itemID] or 0) + n
      alloc.used[itemID] = (alloc.used[itemID] or 0) + n
    end
  end
  if need > 0 and opts.useBank then
    n = math.min(have.bank or 0, need)
    if n > 0 then
      have.bank = have.bank - n; need = need - n
      alloc.grab[itemID] = (alloc.grab[itemID] or 0) + n
      alloc.used[itemID] = (alloc.used[itemID] or 0) + n
    end
  end
  if need > 0 and opts.useAlts and have.alts then
    for _, alt in ipairs(have.alts) do
      n = math.min(alt.n or 0, need)
      if n > 0 then
        alt.n = alt.n - n; need = need - n
        local box = alloc.mail[alt.owner]
        if not box then box = {}; alloc.mail[alt.owner] = box end
        box[itemID] = (box[itemID] or 0) + n
        alloc.used[itemID] = (alloc.used[itemID] or 0) + n
      end
      if need <= 0 then break end
    end
  end
  return need
end

local function addStep(alloc, c, crafts, depth)
  local s = alloc.steps[c.recipeID]
  if not s then
    s = { recipeID = c.recipeID, recipe = c.recipe, crafter = c.crafter, crafts = 0, depth = depth }
    alloc.steps[c.recipeID] = s
  end
  s.crafts = s.crafts + crafts
  if depth > s.depth then s.depth = depth end
end

local function allocate(choices, itemID, need, pool, opts, alloc, depth, isRoot, guard)
  if need <= 0 then return end
  if not isRoot then need = take(pool, itemID, need, opts, alloc) end
  if need <= 0 then return end
  local c = choices[itemID]
  if c and c.choice == "make" and c.recipe and not guard[itemID] then
    local crafts = ceil(need / c.yield)
    addStep(alloc, c, crafts, depth)
    local extra = crafts * c.yield - need
    if extra > 0 and not isRoot then -- spare output goes back to the pool for other branches
      local p = pool[itemID] or { bags = 0, bank = 0 }
      pool[itemID] = p
      p.bags = (p.bags or 0) + extra
    end
    guard[itemID] = true
    for _, reagent in ipairs(c.recipe.reagents) do
      allocate(choices, reagent[1], reagent[2] * crafts, pool, opts, alloc, depth + 1, false, guard)
    end
    guard[itemID] = nil
  else
    local b = alloc.buy[itemID]
    if not b then
      b = { qty = 0, source = c and c.source, unit = c and c.buyUnit }
      alloc.buy[itemID] = b
    end
    b.qty = b.qty + need
  end
end

-- Allocates one plan's remaining quantity into alloc (shared across plans).
function Planner.Allocate(root, plan, pool, opts, alloc)
  if not root then return alloc end
  local choices = Planner.Choices(root)
  allocate(choices, plan.itemID, root.qty, pool, opts or {}, alloc, 0, true, {})
  return alloc
end

-- Steps in craft order: deepest first (reagents before what uses them), then by profession,
-- then by name, so one profession's steps run together.
function Planner.OrderedSteps(alloc)
  local list = {}
  for _, s in pairs(alloc.steps) do list[#list + 1] = s end
  table.sort(list, function(a, b)
    if a.depth ~= b.depth then return a.depth > b.depth end
    local pa, pb = a.recipe.prof or "", b.recipe.prof or ""
    if pa ~= pb then return pa < pb end
    return (a.recipe.name or "") < (b.recipe.name or "")
  end)
  return list
end

-- Shopping rows sorted by total cost (unpriced last): { {itemID=, qty=, unit=, total=, source=} }
function Planner.ShoppingRows(alloc)
  local rows = {}
  for itemID, b in pairs(alloc.buy) do
    rows[#rows + 1] = { itemID = itemID, qty = b.qty, unit = b.unit, source = b.source, tool = b.tool,
      total = b.unit and b.unit * b.qty or nil }
  end
  table.sort(rows, function(a, b)
    if (a.total == nil) ~= (b.total == nil) then return a.total ~= nil end
    if a.total and b.total and a.total ~= b.total then return a.total > b.total end
    return a.itemID < b.itemID
  end)
  return rows
end

-- ---------------------------------------------------------------------------------------------
-- Opportunities: what the final craft of every recipe you know earns per craft. Its parts count
-- at market price, so a recipe only ranks if the last step itself pays: a chain whose profit
-- all comes from making the parts would earn as much selling those parts.
-- ---------------------------------------------------------------------------------------------

-- Cheapest cost per unit of itemID (memoised): min(buy, make per unit). nil when unknown.
local function unitCost(ctx, itemID, memo, visiting)
  if memo[itemID] ~= nil then return memo[itemID] or nil end
  if visiting[itemID] then return nil end
  visiting[itemID] = true
  local best = ctx.buyUnit(itemID, 1)
  for _, r in ipairs(ctx.recipesFor(itemID) or {}) do
    local total, ok = 0, true
    for _, reagent in ipairs(r.recipe.reagents) do
      local c = unitCost(ctx, reagent[1], memo, visiting)
      if not c then ok = false break end
      total = total + c * reagent[2]
    end
    if ok then
      local per = total / ((r.recipe.yield and r.recipe.yield > 0) and r.recipe.yield or 1)
      if not best or per < best then best = per end
    end
  end
  visiting[itemID] = nil
  memo[itemID] = best or false
  return best
end
Planner.UnitCost = function(ctx, itemID) return unitCost(ctx, itemID, {}, {}) end

-- recipes = { [recipeID] = recipe } (the ones to rank). Returns rows sorted by profit per craft:
-- { recipeID=, recipe=, itemID=, cost=, sell=, profit=, margin=, chainCost=, chainProfit= }
-- (per craft = per yield). cost/profit: the final craft, parts at market price (cheapest make
-- when unpriced). chainCost/chainProfit: making whatever parts are cheaper to make.
function Planner.Opportunities(ctx, recipes)
  local rows = {}
  for recipeID, recipe in pairs(recipes) do
    -- a fresh memo per recipe: costs found while this output is cut out of the search would be
    -- wrong for other recipes (transmute loops)
    local memo = {}
    if recipe.output then
      local total, chain, ok = 0, 0, true
      for _, reagent in ipairs(recipe.reagents) do
        local c = unitCost(ctx, reagent[1], memo, { [recipe.output] = true })
        if not c then ok = false break end
        total = total + (ctx.buyUnit(reagent[1], 1) or c) * reagent[2]
        chain = chain + c * reagent[2]
      end
      local yield = (recipe.yield and recipe.yield > 0) and recipe.yield or 1
      local sell = ctx.sellUnit(recipe.output)
      local row = { recipeID = recipeID, recipe = recipe, itemID = recipe.output,
        cost = ok and floor(total + 0.5) or nil, chainCost = ok and floor(chain + 0.5) or nil,
        sell = sell and floor(sell * yield) or nil }
      if row.cost and row.sell then
        row.profit = row.sell - row.cost
        row.margin = row.cost > 0 and row.profit / row.cost or nil
        row.chainProfit = row.sell - row.chainCost
      end
      rows[#rows + 1] = row
    end
  end
  table.sort(rows, function(a, b)
    local pa, pb = a.profit or -huge, b.profit or -huge
    if pa ~= pb then return pa > pb end
    return (a.recipe.name or "") < (b.recipe.name or "")
  end)
  return rows
end

return Planner
