-- The planning engine: cost tree with buy/make choices, inventory allocation, shopping list,
-- craft order and the profit ranking. Pure logic: no frames, no WoW API. Everything it needs
-- about the game comes in through a context table, so it runs in the offline tests too.
--
-- ctx = {
--   recipesFor(itemID)       -> { { recipeID=, recipe=, crafter=, expectedYield= }, ... } recipes
--                               you may use. expectedYield (optional) forecasts chance extras
--                               (Master Chef): crafts and materials use the recipe's yield,
--                               only predicted results and profit use the expected one
--   yieldFor(recipeID, recipe) -> expected yield for Opportunities (optional)
--   buyUnit(itemID, qty)     -> copper per unit, source ("AH"|"quote"|"vendor") or nil, and
--                               optionally meta: where the price came from ({ t=, days=, short=,
--                               listed=, none= }, see Prices.lua; kept on the node as buyMeta)
--   sellUnit(itemID)         -> copper per unit after the AH cut, or nil; source, meta as above
--   castOf(recipeID)         -> seconds one craft takes, or nil when unknown (optional)
-- }
-- recipe = { name=, output=itemID, yield=n, reagents={ {itemID, qty}, ... }, prof=key }
local _, ns = ...
ns = ns or {}

local Planner = {}
ns.Planner = Planner

local ceil, floor, huge = math.ceil, math.floor, math.huge

local function mul(a, b) if a == nil or b == nil then return nil end return a * b end

-- One usable recipe's guaranteed yield, and what one craft makes on average for its crafter.
local function yieldOf(r)
  local y = r.recipe.yield
  return (y and y > 0) and y or 1
end
local function expectedOf(r)
  local y = yieldOf(r)
  return (r.expectedYield and r.expectedYield > y) and r.expectedYield or y
end

-- ---------------------------------------------------------------------------------------------
-- Cost tree
-- ---------------------------------------------------------------------------------------------

-- A part's automatic Buy | Make choice only switches once the other way is this much cheaper
-- (a fraction of the buy price).
Planner.SWITCH_MARGIN = 0.05

-- Builds the node for `qty` of itemID. `ancestors` holds the itemIDs above this node (cycle cut).
local function buildNode(ctx, itemID, qty, overrides, ancestors, depth, isRoot, pins)
  local node = {
    itemID = itemID, qty = qty, depth = depth, isRoot = isRoot,
    children = {}, options = {},
  }

  local unit, source, meta = ctx.buyUnit(itemID, qty)
  node.buyUnit, node.buySource, node.buyMeta = unit, source, meta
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
      local yield = yieldOf(r)
      local crafts = ceil(qty / yield)
      local option = { recipeID = r.recipeID, recipe = recipe, crafter = r.crafter,
        yield = yield, expectedYield = expectedOf(r), crafts = crafts, children = {} }
      local total, complete = 0, true
      local partsTime = 0 ---@type number? nil once a part's time is unknown
      for _, reagent in ipairs(recipe.reagents) do
        local child = buildNode(ctx, reagent[1], reagent[2] * crafts, overrides, ancestors, depth + 1, false, pins)
        option.children[#option.children + 1] = child
        if child.cost == nil then complete = false else total = total + child.cost end
        if partsTime and child.time then partsTime = partsTime + child.time else partsTime = nil end
      end
      -- craft time: this recipe's casts plus the parts made for it (bought parts take none)
      local cast = ctx.castOf and ctx.castOf(r.recipeID)
      option.cast = cast
      option.time = (cast and partsTime) and (crafts * cast + partsTime) or nil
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
  node.makeTime = best and best.time
  node.cast = best and best.cast
  if best then
    node.recipeID, node.recipe, node.crafter = best.recipeID, best.recipe, best.crafter
    node.crafts, node.yield, node.children = best.crafts, best.yield, best.children
    node.expectedYield = best.expectedYield
    -- chance extras on top of the planned crafts (Master Chef); never planned on
    if best.expectedYield > best.yield then node.bonus = best.crafts * (best.expectedYield - best.yield) end
  end
  if node.buyTotal and node.makeTotal then node.saving = node.buyTotal - node.makeTotal end

  -- The choice: root always makes; then the plan's override; then whichever is cheaper.
  local auto
  if node.canMake and node.canBuy then
    if node.makeTotal and node.makeTotal < node.buyTotal then auto = "make" else auto = "buy" end
    local was = pins and pins[itemID]
    -- Near a tie, keep the plan's last choice: it only switches once the other way is clearly
    -- cheaper (SWITCH_MARGIN of the buy price), so price noise doesn't flip it back and forth.
    if was and was ~= auto and node.makeTotal
      and math.abs(node.buyTotal - node.makeTotal) < node.buyTotal * Planner.SWITCH_MARGIN then
      auto = was; node.steady = true
    end
    -- You hold its materials: make it. Buying the cheap listings raises the next quote, and that
    -- mustn't strand what you just bought; nor should a quote walked for the whole amount, as if
    -- none of it were in your bags. Kept on Make when it was there and you hold any of them; put
    -- on Make when you hold at least half of every material its crafts take.
    if auto == "buy" and ctx.held then
      local any, most = false, true
      for _, reagent in ipairs(best.recipe.reagents) do
        local held = ctx.held(reagent[1]) or 0
        if held > 0 then any = true end
        if held * 2 < reagent[2] * best.crafts then most = false end
      end
      if (was == "make" and any) or most then auto = "make"; node.held = true end
    end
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
  -- craft time this choice takes: nil when a cast time is unknown, 0 when bought
  if choice == "make" then node.time = node.makeTime else node.time = 0 end
  return node
end

-- The tree for one plan: plan = { itemID=, qty=, made=, overrides={ [itemID]="buy"|"make" },
--   auto={ [itemID]="buy"|"make" } (the last automatic choices, see Planner.RememberChoices) }.
-- ctx.held(itemID), when given, is how many you own anywhere: a part that was on Make stays on
-- Make while you hold any of its materials.
-- Returns the root node with .profit fields, or nil when nothing is left to make.
function Planner.BuildTree(ctx, plan)
  local remaining = (plan.qty or 0) - (plan.made or 0)
  if remaining <= 0 then return nil end
  local root = buildNode(ctx, plan.itemID, remaining, plan.overrides or {}, {}, 0, true, plan.auto)
  local sell, sellSource, sellMeta = ctx.sellUnit(plan.itemID)
  root.sellUnit, root.sellSource, root.sellMeta = sell, sellSource, sellMeta
  -- revenue counts the expected extra results: a forecast, like every price here
  root.expectedQty = remaining + (root.choice == "make" and root.bonus or 0)
  root.revenue = sell and floor(sell * root.expectedQty) or nil
  if root.revenue and root.cost then
    root.profit = root.revenue - root.cost
    root.margin = root.cost > 0 and root.profit / root.cost or nil
  end
  -- The final craft on its own: its parts at what they'd fetch on the market (make cost when
  -- they have no price). A chain can profit overall while the last step loses: then you'd do
  -- better selling the parts. profit = craftProfit + partsProfit.
  if root.choice == "make" then
    local value = 0 ---@type number?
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

-- Copper per hour for `copper` earned over `seconds` of crafting. nil when either is unknown
-- or there's no crafting time.
function Planner.Rate(copper, seconds)
  if copper == nil or seconds == nil or seconds <= 0 then return nil end
  return copper * 3600 / seconds
end

-- The plan's rate if this part were bought instead of made: its saving comes off the profit and
-- its craft time off the plan's. nil for the root, bought parts and unknowns.
function Planner.RateWithout(root, node)
  if not root or node.isRoot or node.choice ~= "make" then return nil end
  if root.profit == nil or node.saving == nil or root.time == nil or node.time == nil then return nil end
  return Planner.Rate(root.profit - node.saving, root.time - node.time)
end

-- Saves the tree's automatic choices in plan.auto, for the next BuildTree. Only parts that can
-- be both bought and made have a choice to remember.
function Planner.RememberChoices(plan, root)
  if not root then return end
  local auto = {}
  local function visit(node)
    if node.canMake and node.canBuy and not node.isRoot then auto[node.itemID] = node.auto end
    for _, opt in ipairs(node.options or {}) do
      for _, child in ipairs(opt.children) do visit(child) end
    end
  end
  visit(root)
  plan.auto = auto
end

-- How many one craft of a plan's item makes: the chosen recipe's yield (the first usable recipe's
-- when nothing is left to make). Variable yields (an average like 1.5) step by one.
function Planner.CraftUnit(ctx, itemID, root)
  local y = root and root.yield
  if not y then
    local r = (ctx.recipesFor(itemID) or {})[1]
    y = r and yieldOf(r)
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
        source = node.buySource, buyUnit = node.buyUnit, buyMeta = node.buyMeta }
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
--   (consumed in place). bags/mail/incoming/bank are this character's; mail: in its mailbox;
--   incoming: bought or sent, not seen yet. alts: what each other character holds (owner = its
--   charKey, the same key steps use for crafter).
-- opts = { useBank=bool, useAlts=bool, me=charKey (this character; default "me") }
-- Materials are gathered where they're used: a step's reagents at its crafter. What has to
-- change hands goes into alloc.mail, so a step an alt does gets its materials sent to the alt,
-- not to whoever is logged in.
-- Returns an allocation: { grab={[id]=n}, collect={[id]=n} (from the mailbox),
--   incoming={[id]=n}, mail={[from]={[to]={[id]=n}}}, buy={[id]={qty=,source=,unit=}},
--   steps={[recipeID]={crafts=,recipe=,crafter=,depth=}}, used={[id]=n},
--   keep={[id]=n} (bag items this character's own steps use: not to be mailed),
--   altBuy={[charKey]={[id]=n}} (vendor reagents an alt buys for its own steps) }
-- This character's steps come first: an alt only gets this character's stock once every plan
-- has had what it can craft here (Planner.Settle), so nothing you could craft now is mailed.
function Planner.NewAllocation()
  return { grab = {}, collect = {}, incoming = {}, mail = {}, buy = {}, steps = {}, used = {},
    keep = {}, deferred = {}, altBuy = {} }
end

-- n of itemID has to go from one character to another by mail.
local function addMove(alloc, from, to, itemID, n)
  if n <= 0 or from == to then return end
  local byTo = alloc.mail[from]
  if not byTo then byTo = {}; alloc.mail[from] = byTo end
  local box = byTo[to]
  if not box then box = {}; byTo[to] = box end
  box[itemID] = (box[itemID] or 0) + n
end

local function altEntry(have, owner, create)
  for _, a in ipairs(have.alts) do if a.owner == owner then return a end end
  if create then
    local a = { owner = owner, n = 0 }
    have.alts[#have.alts + 1] = a
    return a
  end
end

local function poolEntry(pool, itemID)
  local p = pool[itemID]
  if not p then p = { bags = 0, bank = 0, alts = {} }; pool[itemID] = p end
  p.alts = p.alts or {}
  return p
end

-- Takes up to `need` of itemID for use by character `at`; returns what's still missing.
-- part = "own": only what `at` already holds; "rest": everything else (this character's
-- stock, mailed on, then other alts'); "mine": this character's stock only, no alts'; nil: all.
local function take(pool, itemID, need, opts, alloc, at, part)
  local have = pool[itemID]
  if not have or need <= 0 then return need end
  have.alts = have.alts or {}
  local here = opts.me or "me"
  local away = at ~= here
  local function use(n) alloc.used[itemID] = (alloc.used[itemID] or 0) + n end
  local n
  -- already with the character who needs it
  if away and part ~= "rest" then
    local a = altEntry(have, at)
    n = a and math.min(a.n or 0, need) or 0
    if n > 0 then a.n = a.n - n; need = need - n; use(n) end
  end
  if away and part == "own" then return need end
  -- this character's: bags, mailbox, bank (and then mailed on when an alt needs it)
  n = math.min(have.bags or 0, need)
  if n > 0 then
    have.bags = have.bags - n; need = need - n; use(n)
    if away then addMove(alloc, here, at, itemID, n)
    else alloc.keep[itemID] = (alloc.keep[itemID] or 0) + n end -- this character crafts with these
  end
  for _, field in ipairs({ "mail", "incoming" }) do
    n = need > 0 and math.min(have[field] or 0, need) or 0
    if n > 0 then
      have[field] = have[field] - n; need = need - n; use(n)
      local into = field == "mail" and alloc.collect or alloc.incoming
      into[itemID] = (into[itemID] or 0) + n
      if away then addMove(alloc, here, at, itemID, n) end
    end
  end
  if need > 0 and opts.useBank then
    n = math.min(have.bank or 0, need)
    if n > 0 then
      have.bank = have.bank - n; need = need - n; use(n)
      alloc.grab[itemID] = (alloc.grab[itemID] or 0) + n
      if away then addMove(alloc, here, at, itemID, n) end
    end
  end
  -- other characters mail it to whoever needs it
  if need > 0 and opts.useAlts and part ~= "mine" then
    for _, alt in ipairs(have.alts) do
      n = alt.owner ~= at and math.min(alt.n or 0, need) or 0
      if n > 0 then
        alt.n = alt.n - n; need = need - n; use(n)
        addMove(alloc, alt.owner, at, itemID, n)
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

local function copy(t) local o = {} for k, v in pairs(t) do o[k] = v end return o end

-- Does another character hold any of itemID?
local function altsHold(pool, itemID)
  for _, a in ipairs(pool[itemID] and pool[itemID].alts or {}) do
    if (a.n or 0) > 0 then return true end
  end
  return false
end

-- `need` of itemID, wanted by character `at`. settling: a deferred alt need being finished.
local function allocate(choices, itemID, need, pool, opts, alloc, depth, isRoot, guard, at, settling)
  if need <= 0 then return end
  local here = opts.me or "me"
  if not isRoot then
    if at == here and settling then
      need = take(pool, itemID, need, opts, alloc, at)
    elseif at == here then
      -- this character's own stock now; alts' stock only once their own steps have had theirs,
      -- or an alt's materials come here while this character makes more and mails them back
      need = take(pool, itemID, need, opts, alloc, at, "mine")
      if need > 0 and opts.useAlts and altsHold(pool, itemID) then
        alloc.deferred[#alloc.deferred + 1] = { choices = choices, itemID = itemID, need = need,
          at = at, depth = depth, guard = copy(guard) }
        return
      end
    elseif settling then
      need = take(pool, itemID, need, opts, alloc, at, "rest")
    else
      -- an alt's need: what it holds now, the rest once this character's steps have had theirs
      need = take(pool, itemID, need, opts, alloc, at, "own")
      if need > 0 then
        alloc.deferred[#alloc.deferred + 1] = { choices = choices, itemID = itemID, need = need,
          at = at, depth = depth, guard = copy(guard) }
      end
      return
    end
  end
  if need <= 0 then return end
  local c = choices[itemID]
  if c and c.choice == "make" and c.recipe and not guard[itemID] then
    local crafts = ceil(need / c.yield)
    addStep(alloc, c, crafts, depth)
    local by = c.crafter or here
    if not isRoot then addMove(alloc, by, at, itemID, need) end -- made by one, used by another
    local extra = crafts * c.yield - need
    if extra > 0 and not isRoot then -- spare output stays with its crafter for other branches
      local p = poolEntry(pool, itemID)
      if by == here then p.bags = (p.bags or 0) + extra
      else local a = altEntry(p, by, true); a.n = a.n + extra end
    end
    guard[itemID] = true
    for _, reagent in ipairs(c.recipe.reagents) do
      allocate(choices, reagent[1], reagent[2] * crafts, pool, opts, alloc, depth + 1, false, guard, by)
    end
    guard[itemID] = nil
  else
    if at ~= here and c and c.source == "vendor" then
      -- any vendor sells it: the alt buys its own rather than this character buying and mailing
      local list = alloc.altBuy[at]
      if not list then list = {}; alloc.altBuy[at] = list end
      list[itemID] = (list[itemID] or 0) + need
      return
    end
    local b = alloc.buy[itemID]
    if not b then
      b = { qty = 0, source = c and c.source, unit = c and c.buyUnit, meta = c and c.buyMeta }
      alloc.buy[itemID] = b
    end
    b.qty = b.qty + need
    addMove(alloc, here, at, itemID, need) -- bought here, sent on to an alt that needs it
  end
end

-- Allocates one plan's remaining quantity into alloc (shared across plans). With opts.hold,
-- alts' needs wait for Planner.Settle, so several plans all serve this character first.
function Planner.Allocate(root, plan, pool, opts, alloc)
  if not root then return alloc end
  opts = opts or {}
  local choices = Planner.Choices(root)
  allocate(choices, plan.itemID, root.qty, pool, opts, alloc, 0, true, {}, opts.me or "me")
  if not opts.hold then Planner.Settle(pool, opts, alloc) end
  return alloc
end

-- Finishes what waited for the alts: their needs (from this character's leftover stock, other
-- alts, then make or buy), and this character's needs that alts can cover (what the alts don't
-- use themselves, then make or buy).
-- Higher-level items go first (by their deepest place in the tree): making a gizmo here claims
-- this character's bars before bars wanted as they are get mailed off. Making them can add
-- steps whose own alt needs queue up again: run in rounds until none are left.
function Planner.Settle(pool, opts, alloc)
  opts = opts or {}
  while #alloc.deferred > 0 do
    local round = alloc.deferred
    alloc.deferred = {}
    for i, d in ipairs(round) do
      local c = d.choices[d.itemID]
      d.order, d.level = i, c and c.depth or d.depth
    end
    table.sort(round, function(a, b)
      if a.level ~= b.level then return a.level < b.level end
      return a.order < b.order
    end)
    for _, d in ipairs(round) do
      allocate(d.choices, d.itemID, d.need, pool, opts, alloc, d.depth, false, d.guard, d.at, true)
    end
  end
  return alloc
end

-- Steps in craft order: deepest first (reagents before what uses them), then by profession,
-- then by name, so one profession's steps run together. A step's depth is the deepest place it
-- was allocated, so a part whose deepest use came out of stock can share a depth with the step
-- that uses it: those are moved so every part's step comes first.
function Planner.OrderedSteps(alloc)
  local list = {}
  for _, s in pairs(alloc.steps) do list[#list + 1] = s end
  table.sort(list, function(a, b)
    if a.depth ~= b.depth then return a.depth > b.depth end
    local pa, pb = a.recipe.prof or "", b.recipe.prof or ""
    if pa ~= pb then return pa < pb end
    return (a.recipe.name or "") < (b.recipe.name or "")
  end)
  for _ = 1, #list * #list do -- each move fixes one pair; parts can't loop (the tree guards that)
    local moved = false
    for i = 1, #list do
      for j = i + 1, #list do
        if Planner.Makes(list[j], list[i]) then
          table.insert(list, i, table.remove(list, j))
          moved = true
          break
        end
      end
      if moved then break end
    end
    if not moved then break end
  end
  return list
end

-- Does step a make a part step b uses? Then a has to come first.
function Planner.Makes(a, b)
  local out = a.recipe and a.recipe.output
  if not out or a == b then return false end
  for _, g in ipairs(b.recipe and b.recipe.reagents or {}) do
    if g[1] == out then return true end
  end
  return false
end

-- True when every step comes after the steps that make its parts.
function Planner.PartsFirst(list)
  for i, a in ipairs(list) do
    for j = 1, i - 1 do
      if Planner.Makes(a, list[j]) then return false end
    end
  end
  return true
end

-- The steps in an order the player set (ids: recipeIDs, first to last). A step the order doesn't
-- name (new since it was set) goes just before the first named step that followed it in `list`.
-- An order that would put a step above the steps making its parts is ignored.
function Planner.ApplyOrder(list, ids)
  if not ids or #ids == 0 then return list end
  local byID, placed, out = {}, {}, {}
  for _, s in ipairs(list) do byID[s.recipeID] = s end
  for _, id in ipairs(ids) do
    local s = byID[id]
    if s and not placed[s] then out[#out + 1] = s; placed[s] = true end
  end
  for i, s in ipairs(list) do
    if not placed[s] then
      local at = #out + 1
      for j = i + 1, #list do
        if placed[list[j]] then
          for k, o in ipairs(out) do if o == list[j] then at = k break end end
          break
        end
      end
      table.insert(out, at, s)
      placed[s] = true
    end
  end
  return Planner.PartsFirst(out) and out or list
end

-- Shopping rows sorted by total cost (unpriced last): { {itemID=, qty=, unit=, total=, source=, meta=} }
function Planner.ShoppingRows(alloc)
  local rows = {}
  for itemID, b in pairs(alloc.buy) do
    rows[#rows + 1] = { itemID = itemID, qty = b.qty, unit = b.unit, source = b.source, meta = b.meta, tool = b.tool,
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

-- Cheapest cost per unit of itemID (memoised): min(buy, make per unit), and the craft time per
-- unit that choice takes (0 when bought, nil when a cast time is unknown). nil when unpriced.
local function unitCost(ctx, itemID, memo, visiting)
  local m = memo[itemID]
  if m ~= nil then
    if m then return m[1], m[2] end
    return nil
  end
  if visiting[itemID] then return nil end
  visiting[itemID] = true
  local best = ctx.buyUnit(itemID, 1)
  local bestTime = best and 0 or nil ---@type number?
  for _, r in ipairs(ctx.recipesFor(itemID) or {}) do
    local total, time, ok = 0, 0, true ---@type number, number?, boolean
    for _, reagent in ipairs(r.recipe.reagents) do
      local c, t = unitCost(ctx, reagent[1], memo, visiting)
      if not c then ok = false break end
      total = total + c * reagent[2]
      if time and t then time = time + t * reagent[2] else time = nil end
    end
    if ok then
      local per = total / expectedOf(r)
      if not best or per < best then
        best = per
        local cast = ctx.castOf and ctx.castOf(r.recipeID)
        bestTime = (cast and time) and (cast + time) / expectedOf(r) or nil
      end
    end
  end
  visiting[itemID] = nil
  memo[itemID] = best and { best, bestTime } or false
  return best, bestTime
end
Planner.UnitCost = function(ctx, itemID) return (unitCost(ctx, itemID, {}, {})) end

-- One recipe's reagent cost per craft: `total` with each part at market price (its cheapest
-- make when unpriced) and `chain` with each part at its cheapest of buy or make. nil when a
-- part can't be priced. The output is cut out of the search (transmute loops), with a fresh
-- memo per recipe: costs found while this output is cut out would be wrong for others.
-- Also returns the craft time of the parts with no buy price (costed as made) and of every part
-- cheaper to make, each nil when a time is unknown.
local function recipeCosts(ctx, recipe)
  local memo, cut = {}, { [recipe.output] = true }
  local total, chain = 0, 0
  local ownParts, chainParts = 0, 0 ---@type number?, number?
  for _, reagent in ipairs(recipe.reagents) do
    local c, t = unitCost(ctx, reagent[1], memo, cut)
    if not c then return nil end
    local buy = ctx.buyUnit(reagent[1], 1)
    total = total + (buy or c) * reagent[2]
    if not buy then
      if ownParts and t then ownParts = ownParts + t * reagent[2] else ownParts = nil end
    end
    chain = chain + c * reagent[2]
    if chainParts and t then chainParts = chainParts + t * reagent[2] else chainParts = nil end
  end
  return total, chain, ownParts, chainParts
end

-- Cheapest cost per unit to make itemID now (it must be made; its parts at their cheapest of
-- buy or make), by expected yield, and that recipe. nil when no usable recipe can be priced.
function Planner.MakeCost(ctx, itemID)
  local best, bestID
  for _, r in ipairs(ctx.recipesFor(itemID) or {}) do
    local _, chain = recipeCosts(ctx, r.recipe)
    if chain then
      local per = chain / expectedOf(r)
      if not best or per < best then best, bestID = per, r.recipeID end
    end
  end
  return best, bestID
end


-- recipes = { [recipeID] = recipe } (the ones to rank). Returns rows sorted by profit per craft:
-- { recipeID=, recipe=, itemID=, yield=, cost=, sell=, profit=, margin=, chainCost=, chainProfit=,
--   time=, rate=, chainTime=, chainRate= } (per craft = per yield; times in seconds, rates in
-- copper per hour, nil when a cast time is unknown).
-- cost/profit: the final craft, parts at market price (cheapest make when unpriced).
-- chainCost/chainProfit: making whatever parts are cheaper to make.
function Planner.Opportunities(ctx, recipes)
  local rows = {}
  for recipeID, recipe in pairs(recipes) do
    if recipe.output then
      local total, chain, ownParts, chainParts = recipeCosts(ctx, recipe)
      local ok = total ~= nil
      local yield = ctx.yieldFor and ctx.yieldFor(recipeID, recipe)
        or ((recipe.yield and recipe.yield > 0) and recipe.yield or 1)
      local sell = ctx.sellUnit(recipe.output)
      -- time per craft: the final craft plus the craft time of parts with no buy price (the
      -- Profit column costs those as made); chainTime adds every part cheaper to make
      local cast = ctx.castOf and ctx.castOf(recipeID)
      local row = { recipeID = recipeID, recipe = recipe, itemID = recipe.output, yield = yield,
        cost = ok and floor(total + 0.5) or nil, chainCost = ok and floor(chain + 0.5) or nil,
        sell = sell and floor(sell * yield) or nil,
        time = (ok and cast and ownParts) and (cast + ownParts) or nil, chainTime = (ok and cast and chainParts) and (cast + chainParts) or nil }
      if row.cost and row.sell then
        row.profit = row.sell - row.cost
        row.margin = row.cost > 0 and row.profit / row.cost or nil
        row.chainProfit = row.sell - row.chainCost
        row.rate = Planner.Rate(row.profit, row.time)
        row.chainRate = Planner.Rate(row.chainProfit, row.chainTime)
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

-- Planner.Opportunities for these recipes only, keyed by recipeID. Each recipe is priced on its
-- own, so a row here matches the Opportunities row for the same recipe and context.
function Planner.OpportunitiesByRecipe(ctx, recipes)
  local out = {}
  for _, row in ipairs(Planner.Opportunities(ctx, recipes)) do out[row.recipeID] = row end
  return out
end

-- What Restock would earn on a list. rows: { opp=, unit=, line=, skip= } as ListRows gives them
-- (opp: the item's Opportunities row, unit: items per craft, line.add: items Restock adds, skip:
-- set when Restock leaves the item out). Returns
-- { total=, crafts=, losing=, unpriced= }: the final craft's profit (as Opportunities counts it)
-- times the crafts added, how many crafts that is, and how many of those items lose money or
-- have no price (left out of the total).
function Planner.ListProfit(rows)
  local sum = { total = 0, crafts = 0, losing = 0, unpriced = 0 }
  for _, row in ipairs(rows) do
    local add = (not row.skip and row.line) and row.line.add or 0
    if add > 0 then
      local profit = row.opp and row.opp.profit
      if profit then
        local crafts = ceil(add / ((row.unit and row.unit > 0) and row.unit or 1) - 1e-9)
        sum.total = sum.total + profit * crafts
        sum.crafts = sum.crafts + crafts
        if profit < 0 then sum.losing = sum.losing + 1 end
      else
        sum.unpriced = sum.unpriced + 1
      end
    end
  end
  return sum
end

-- A list's Restock minimum, as typed: "5g", "1g 50s", "75s", "30c" or a plain "5" (gold) is a
-- profit per craft in copper; "15%" a margin. "0" skips only what loses money. Returns
-- { profit= } or { margin= }; nil when empty (no minimum); nil, "bad" when it can't be read.
function Planner.ParseMinimum(text)
  if type(text) ~= "string" then return nil end
  local t = (text:lower():gsub("^%s+", ""):gsub("%s+$", ""))
  if t == "" then return nil end
  local pct = t:match("^(%d+%.?%d*)%s*%%$")
  if pct then return { margin = tonumber(pct) / 100 } end
  local total, seen, rest = 0, {}, t
  while rest ~= "" do
    local num, unit, after = rest:match("^(%d+%.?%d*)%s*([gsc]?)%s*(.*)$")
    if not num then return nil, "bad" end
    if unit == "" then unit = "g" end
    if seen[unit] then return nil, "bad" end
    seen[unit] = true
    total = total + tonumber(num) * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    rest = after
  end
  return { profit = floor(total + 0.5) }
end

-- Why Restock skips an item under a list's minimum (min as ParseMinimum gives it), or nil when
-- it's planned: "unpriced" (no profit to judge), "profit" or "margin" (under the minimum).
-- opp: the item's Opportunities row. Without a minimum nothing is skipped.
function Planner.BelowMinimum(opp, min)
  if not min then return nil end
  if not (opp and opp.profit) then return "unpriced" end
  if min.profit and opp.profit < min.profit then return "profit" end
  if min.margin and opp.margin and opp.margin < min.margin then return "margin" end
  return nil
end

-- ---------------------------------------------------------------------------------------------
-- Lists: target stock
-- ---------------------------------------------------------------------------------------------
-- Whole crafts that cover `short` items when one craft makes `unit` items (the plan's step) and
-- `expected` on average (Master Chef extras included). Restock plans on the forecast, so a
-- cooking list may come out a little under or over: that's accepted.
function Planner.CraftsToCover(short, unit, expected)
  unit = (unit and unit > 0) and unit or 1
  expected = (expected and expected >= unit) and expected or unit
  if not short or short <= 0 then return 0 end
  return ceil(short / expected - 1e-9)
end

-- What a list item asks of its plan. target: the list's number; have: stock counted (0 for
-- "Plan full amounts"); plan: the existing plan for the item or nil. Returns
-- { short=, crafts=, add= } where add is how many items to raise the plan's qty by (0 when the
-- plan's remaining crafts already cover it; plans are raised, never lowered).
function Planner.RestockLine(target, have, unit, expected, plan)
  unit = (unit and unit > 0) and unit or 1
  local short = math.max(0, (target or 0) - (have or 0))
  local crafts = Planner.CraftsToCover(short, unit, expected)
  local planned = 0
  if plan then planned = ceil(math.max(0, plan.qty - (plan.made or 0)) / unit - 1e-9) end
  local more = math.max(0, crafts - planned)
  return { short = short, crafts = crafts, planned = planned, add = more * unit }
end

return Planner
