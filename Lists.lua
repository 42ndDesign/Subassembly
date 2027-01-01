-- Lists: saved sets of end products, each with a target stock. "Plan full amounts" plans every
-- item at its target; "Restock" plans only what's short. Stock is bags, bank, mail (and what's
-- on its way), your other characters (BagBrother/Bagnon or Syndicator) and every character's
-- own auctions, as last seen at the Auction House. Plans are only ever raised, in whole crafts.
-- No frames here (the Lists view is in UITabs.lua).
local _, ns = ...

local Planner = ns.Planner
local DURATION_HOURS = { [1] = 12, [2] = 24, [3] = 48 }
local DEFAULT_AUCTION_LIFE = 48 * 3600

local function myRecord()
  local key = ns.CharKey()
  local c = ns.db.characters[key]
  if not c then
    c = { name = ns.PlayerName(), recipes = {}, profs = {} }
    ns.db.characters[key] = c
  end
  return c
end

-- "5 min", "2 h", "3 days".
function ns.Ago(seconds)
  seconds = math.max(0, seconds or 0)
  if seconds < 90 then return "just now" end
  if seconds < 5400 then return math.floor(seconds / 60 + 0.5) .. " min ago" end
  if seconds < 129600 then return math.floor(seconds / 3600 + 0.5) .. " h ago" end
  return math.floor(seconds / 86400 + 0.5) .. " days ago"
end

-- ---------------------------------------------------------------------------------------------
-- Your auctions. The owned-auctions list is only readable at the Auction House: read it there
-- and remember it per character (characters[key].auctions = { seen=, items={ {id,n,expires} } }).
-- Posting adds to it straight away. Whether something sold is only known at the next visit,
-- so until then it still counts; an auction past its end time has come back by mail and
-- stops counting here.
-- ---------------------------------------------------------------------------------------------
local ahOpen = false

local function pruneAuctions(rec)
  local a = rec and rec.auctions
  if not a or not a.items then return end
  local now, keep = time(), {}
  for _, e in ipairs(a.items) do
    if (e.expires or 0) > now and (e.n or 0) > 0 then keep[#keep + 1] = e end
  end
  a.items = keep
end

local function readOwnedAuctions()
  local AH = C_AuctionHouse
  if not (AH and AH.GetNumOwnedAuctions and AH.GetOwnedAuctionInfo) then return end
  local sold = Enum and Enum.AuctionStatus and Enum.AuctionStatus.Sold or 1
  local now, items = time(), {}
  for i = 1, AH.GetNumOwnedAuctions() or 0 do
    local ok, info = pcall(AH.GetOwnedAuctionInfo, i)
    if ok and type(info) == "table" and info.status ~= sold then
      local id = info.itemKey and ns.plain(info.itemKey.itemID)
      local n = ns.plain(info.quantity) or 1
      if id and n > 0 then
        local left = ns.plain(info.timeLeftSeconds)
        items[#items + 1] = { id = id, n = n, expires = now + (left and left > 0 and left or DEFAULT_AUCTION_LIFE) }
      end
    end
  end
  myRecord().auctions = { seen = now, items = items }
  ns.Fire("SUB_INVENTORY_CHANGED")
end

-- Any addon's QueryOwnedAuctions answers everyone (one OWNED_AUCTIONS_UPDATED), so ask only
-- when nobody has since the list went stale (another addon, e.g. FirstListing, often has).
-- Counted through a hook, not timed: a request and a post can land in the same frame. The
-- list goes stale when a post or cancel is sent (by any addon), not when it completes: the
-- AH answers in order, and another addon may ask in the same "created" event before we see it.
local asks, staleAsks, answeredAsks = 0, 0, 0
local OWNED_WAIT = 5 -- someone else asked: seconds to wait for the answer before asking ourselves

local function queryOwned(tries)
  local AH = C_AuctionHouse
  if not ahOpen or not (AH and AH.QueryOwnedAuctions) then return end
  if answeredAsks > staleAsks then return end -- already answered
  if asks > staleAsks then
    -- someone asked: if no answer comes, the request was lost; ask ourselves
    local waitingOn = asks
    C_Timer.After(OWNED_WAIT, function()
      if answeredAsks <= staleAsks and asks == waitingOn then staleAsks = asks; queryOwned() end
    end)
    return
  end
  tries = tries or 0
  if AH.IsThrottledMessageSystemReady and not AH.IsThrottledMessageSystemReady() and tries < 10 then
    C_Timer.After(0.5, function() queryOwned(tries + 1) end)
    return
  end
  local order = Enum and Enum.AuctionHouseSortOrder and Enum.AuctionHouseSortOrder.Price or 0
  pcall(AH.QueryOwnedAuctions, { { sortOrder = order, reverseSort = false } })
end

-- the owned list changed (or the AH just opened): only a request from now on will do
local function ownedStale() staleAsks = asks end

local function noteposted(itemLocation, duration, quantity)
  local id = C_Item and C_Item.GetItemID and itemLocation and select(2, pcall(C_Item.GetItemID, itemLocation))
  id = tonumber(ns.plain(id))
  quantity = ns.plain(quantity) or 1
  if not id or quantity <= 0 then return end
  local rec = myRecord()
  rec.auctions = rec.auctions or { seen = time(), items = {} }
  rec.auctions.items = rec.auctions.items or {}
  local hours = DURATION_HOURS[ns.plain(duration)] or 48
  table.insert(rec.auctions.items, { id = id, n = quantity, expires = time() + hours * 3600, posted = true })
  ns.Fire("SUB_INVENTORY_CHANGED")
end

local hookedAH
local function hookPosting()
  if not C_AuctionHouse or hookedAH == C_AuctionHouse then return end
  hookedAH = C_AuctionHouse
  if C_AuctionHouse.PostCommodity then
    hooksecurefunc(C_AuctionHouse, "PostCommodity", function(item, duration, quantity) noteposted(item, duration, quantity) end)
  end
  if C_AuctionHouse.PostItem then
    hooksecurefunc(C_AuctionHouse, "PostItem", function(item, duration, quantity) noteposted(item, duration, quantity) end)
  end
  if C_AuctionHouse.QueryOwnedAuctions then
    hooksecurefunc(C_AuctionHouse, "QueryOwnedAuctions", function() asks = asks + 1 end)
  end
  for _, name in ipairs({ "PostItem", "PostCommodity", "CancelAuction" }) do
    if C_AuctionHouse[name] then hooksecurefunc(C_AuctionHouse, name, function() ownedStale() end) end
  end
end

ns.On("AUCTION_HOUSE_SHOW", function()
  ahOpen = true
  hookPosting()
  ownedStale()
  C_Timer.After(0.3, function() queryOwned() end)
end)
ns.On("AUCTION_HOUSE_CLOSED", function() ahOpen = false end)
ns.On("OWNED_AUCTIONS_UPDATED", function()
  answeredAsks = asks
  if ahOpen then readOwnedAuctions() end
end)
-- a post or cancel: the server's list is the truth once it answers (stale since it was sent)
local function afterChange()
  C_Timer.After(1, function() queryOwned() end)
end
ns.On("AUCTION_HOUSE_AUCTION_CREATED", afterChange)
ns.On("AUCTION_CANCELED", afterChange)

-- { [itemID] = { n=, by = { {owner=charKey, n=} } } } for wanted items, every character; plus
-- the oldest "seen" among characters with a record (nil when no character has one).
function ns.AuctionCounts(wanted)
  local out, oldest = {}, nil
  for key, rec in pairs(ns.db.characters) do
    if rec.auctions then
      pruneAuctions(rec)
      local seen = rec.auctions.seen
      if seen and (not oldest or seen < oldest) then oldest = seen end
      local byItem = {}
      for _, e in ipairs(rec.auctions.items or {}) do
        if not wanted or wanted[e.id] then byItem[e.id] = (byItem[e.id] or 0) + e.n end
      end
      for id, n in pairs(byItem) do
        local o = out[id] or { n = 0, by = {} }
        o.n = o.n + n
        o.by[#o.by + 1] = { owner = key, n = n }
        out[id] = o
      end
    end
  end
  return out, oldest
end

-- ---------------------------------------------------------------------------------------------
-- Stock: { [itemID] = { bags=, bank=, mail=, alts=n, altBy={ {owner,n} }, ah=n, ahBy=,
-- have=(all but the AH), total=, bound=(soulbound on this character, not counted) } }
-- ---------------------------------------------------------------------------------------------
function ns.Stock(wanted)
  local pool = ns.BuildPool(wanted, true)
  local auctions = ns.AuctionCounts(wanted)
  local out = {}
  for id in pairs(wanted) do
    local p = pool[id] or { alts = {} }
    -- a soulbound copy is yours to use, not stock to sell: leave it out (bags first, then bank)
    local bound = p.bound or 0
    local bagsBound = math.min(bound, p.bags or 0)
    local bankBound = math.min(bound - bagsBound, p.bank or 0)
    local s = { bags = (p.bags or 0) - bagsBound, bank = (p.bank or 0) - bankBound, bound = bagsBound + bankBound,
      mail = (p.mail or 0) + (p.incoming or 0), alts = 0, altBy = {} }
    for _, a in ipairs(p.alts or {}) do
      if (a.n or 0) > 0 then s.alts = s.alts + a.n; s.altBy[#s.altBy + 1] = a end
    end
    local ah = auctions[id]
    s.ah, s.ahBy = ah and ah.n or 0, ah and ah.by or {}
    s.have = s.bags + s.bank + s.mail + s.alts
    s.total = s.have + s.ah
    out[id] = s
  end
  return out
end

-- ---------------------------------------------------------------------------------------------
-- Lists
-- ---------------------------------------------------------------------------------------------
function ns.Lists() return ns.db.lists end

function ns.GetList(id)
  for _, l in ipairs(ns.db.lists) do if l.id == id then return l end end
end

-- The list the Lists view shows: the remembered one, else the first.
function ns.SelectedList()
  return ns.GetList(ns.db.selectedList) or ns.db.lists[1]
end

function ns.SelectList(id)
  ns.db.selectedList = id
  ns.Fire("SUB_LISTS_CHANGED")
end

function ns.CreateList(name, items, noSelect)
  local id = ns.db.nextListID or 1
  ns.db.nextListID = id + 1
  local list = { id = id, name = name or ("List " .. id), items = items or {} }
  table.insert(ns.db.lists, list)
  if not noSelect then ns.db.selectedList = id end
  ns.Fire("SUB_LISTS_CHANGED")
  return list
end

function ns.RenameList(id, name)
  local l = ns.GetList(id)
  name = name and strtrim(name)
  if l and name and name ~= "" then l.name = name; ns.Fire("SUB_LISTS_CHANGED") end
end

function ns.DeleteList(id)
  for i, l in ipairs(ns.db.lists) do
    if l.id == id then table.remove(ns.db.lists, i) break end
  end
  if ns.db.selectedList == id then ns.db.selectedList = nil end
  ns.Fire("SUB_LISTS_CHANGED")
end

-- Sets an item's target (adds the item if it isn't on the list). target <= 0 removes it.
function ns.SetListTarget(listID, itemID, target, addedBy)
  local l = ns.GetList(listID)
  itemID, target = tonumber(itemID), math.floor(tonumber(target) or 0)
  if not (l and itemID) then return end
  for i, it in ipairs(l.items) do
    if it.itemID == itemID then
      if target > 0 then it.target = target else table.remove(l.items, i) end
      ns.Fire("SUB_LISTS_CHANGED")
      return
    end
  end
  if target > 0 then
    -- addedBy (optional): the add-on that added a new item, through the public API.
    table.insert(l.items, { itemID = itemID, target = target, addedBy = addedBy })
    ns.Fire("SUB_LISTS_CHANGED")
  end
end

-- A list's Restock minimum, as typed (see Planner.ParseMinimum). Empty clears it. Returns true,
-- or nil and "bad" when the text can't be read (the list keeps its minimum).
function ns.SetListMinimum(listID, text)
  local l = ns.GetList(listID)
  if not l then return end
  local min, err = Planner.ParseMinimum(text)
  if err then return nil, err end
  local new = min and strtrim(text) or nil
  if new ~= l.minimum then l.minimum = new; ns.Fire("SUB_LISTS_CHANGED") end
  return true
end

-- A new item's starting target: one craft's worth (at least 1).
function ns.DefaultTarget(itemID)
  return Planner.CraftUnit(ns.PlannerContext(), itemID)
end

-- Adds an item to a list (no change if it's already there). Returns true if added.
function ns.AddToList(listID, itemID, addedBy)
  local l = ns.GetList(listID)
  itemID = tonumber(itemID)
  if not (l and itemID) then return end
  for _, it in ipairs(l.items) do if it.itemID == itemID then return end end
  ns.SetListTarget(listID, itemID, ns.DefaultTarget(itemID), addedBy)
  return true
end

-- Items your characters can craft whose name contains `text` (case ignored), names that start
-- with it first: { { itemID=, name=, prof=, onList= }, ... }, at most `limit`. Lists are for
-- things you make, so only craftable items are offered; an item whose name the client hasn't
-- loaded yet is found by its recipe's name.
function ns.SearchCraftable(text, limit, list)
  text = strtrim(text or ""):lower()
  if text == "" then return {} end
  local onList = {}
  for _, it in ipairs(list and list.items or {}) do onList[it.itemID] = true end
  local seen, hits = {}, {}
  for _, r in pairs(ns.KnownRecipes()) do
    local id = r.output
    if id and not seen[id] then
      local name = ns.ItemName(id)
      if name:find("^item:") then name = r.name or name end
      local lower = name:lower()
      local at = lower:find(text, 1, true)
      if not at and r.name then at = r.name:lower():find(text, 1, true) and 1000 end
      if at then
        seen[id] = true
        hits[#hits + 1] = { itemID = id, name = name, prof = r.profName or r.prof, at = at, onList = onList[id] }
      end
    end
  end
  table.sort(hits, function(a, b)
    if (a.at == 1) ~= (b.at == 1) then return a.at == 1 end
    if a.name ~= b.name then return a.name < b.name end
    return a.itemID < b.itemID
  end)
  local out = {}
  for i = 1, math.min(#hits, limit or 8) do out[i] = hits[i] end
  return out, #hits
end

-- Adds every planned item that isn't on the list yet, its planned amount as the target.
-- Returns how many were added.
function ns.AddPlansToList(listID)
  local l = ns.GetList(listID)
  if not l then return 0 end
  local have, n = {}, 0
  for _, it in ipairs(l.items) do have[it.itemID] = true end
  for _, p in ipairs(ns.Plans()) do
    if not have[p.itemID] then
      have[p.itemID] = true
      table.insert(l.items, { itemID = p.itemID, target = p.qty })
      n = n + 1
    end
  end
  if n > 0 then ns.Fire("SUB_LISTS_CHANGED") end
  return n
end

-- A new list from the current plans: each planned item with its planned amount as the target.
function ns.SaveListFromPlans(name)
  local items, seen = {}, {}
  for _, p in ipairs(ns.Plans()) do
    if not seen[p.itemID] then
      seen[p.itemID] = true
      items[#items + 1] = { itemID = p.itemID, target = p.qty }
    end
  end
  if #items == 0 then ns.Print("there are no plans to save.") return end
  return ns.CreateList(name, items)
end

local function planFor(itemID)
  for _, p in ipairs(ns.Plans()) do if p.itemID == itemID then return p end end
end

-- One craft's step and expected output for itemID, or nil when no character of yours can make it.
local function craftOf(itemID, ctx)
  local r = (ns.RecipesFor(itemID) or {})[1]
  if not r then return end
  local unit = Planner.CraftUnit(ctx, itemID)
  local base = (r.recipe.yield and r.recipe.yield > 0) and r.recipe.yield or 1
  local mult = (r.expectedYield and r.expectedYield > base) and r.expectedYield / base or 1
  return unit, unit * mult, r
end

-- What Restock counts as on hand: the stock less what plans take from it as parts for other
-- crafts. Soulbound copies aren't stock, so the parts come out of them first.
local function onHand(s, used)
  local taken = math.max(0, (used or 0) - (s.bound or 0))
  return math.max(0, s.have - taken) + s.ah
end

-- The plans as they'd be after Restock adds rows' line.add: copies, so nothing is saved.
local function plansAfter(rows)
  local out, copies = {}, {}
  for _, p in ipairs(ns.Plans()) do
    local c = {}
    for k, v in pairs(p) do c[k] = v end
    out[#out + 1], copies[p] = c, c
  end
  for _, row in ipairs(rows) do
    local add = (not row.skip and row.line) and row.line.add or 0
    if add > 0 then
      local c = row.plan and copies[row.plan]
      if c then c.qty = c.qty + add else out[#out + 1] = { itemID = row.itemID, qty = add } end
    end
  end
  return out
end

-- The view's rows: { itemID, target, stock, recipe, unit, expected, plan, used, line } per item,
-- line being Planner.RestockLine against the stock (full: against nothing). used: how many the
-- plans would take as parts once Restock has run, so an item that's a part of another list item
-- isn't read as stocked while that item's crafts use it up. Restock's additions change what's
-- used, so this runs until they settle (a few rounds at most).
-- skip: why Restock leaves a short item out under the list's minimum (Planner.BelowMinimum), or
-- nil; a skipped row keeps its line, to show what's short, but adds nothing. Full amounts skip none.
local cache = {}
function ns.ListRows(list, full)
  local rows = {}
  if not list then return rows end
  local wanted, key = {}, {}
  for _, it in ipairs(list.items) do
    wanted[it.itemID] = true
    key[#key + 1] = it.itemID .. "=" .. it.target
  end
  key = table.concat(key, ",") .. (full and "!" or "") .. "|" .. (list.minimum or "")
  local min = not full and Planner.ParseMinimum(list.minimum) or nil
  local stock = ns.Stock(wanted)
  local ctx = ns.Prices()
  local recipes = {}
  for _, it in ipairs(list.items) do
    local unit, expected, r = craftOf(it.itemID, ctx)
    rows[#rows + 1] = { itemID = it.itemID, target = it.target, addedBy = it.addedBy, stock = stock[it.itemID],
      recipe = r, unit = unit, expected = expected, plan = planFor(it.itemID) }
    if r then recipes[r.recipeID] = r.recipe end
  end
  -- what one craft earns, as Opportunities counts it, from the same price snapshot
  local opps = Planner.OpportunitiesByRecipe(ctx, recipes)
  for _, row in ipairs(rows) do row.opp = row.recipe and opps[row.recipe.recipeID] or nil end
  local function lines(used)
    for _, row in ipairs(rows) do
      local have = full and 0 or onHand(row.stock, used[row.itemID])
      row.used = not full and used[row.itemID] or nil
      if row.recipe then
        row.line = Planner.RestockLine(row.target, have, row.unit, row.expected, row.plan)
        row.skip = row.line.add > 0 and Planner.BelowMinimum(row.opp, min) or nil
      else row.short = math.max(0, row.target - have) end
    end
  end
  -- the stock, plans and prices are the model's: one answer per model and list
  if full then lines({}) return rows end
  if ns.model and cache.model == ns.model and cache.key == key then lines(cache.used) return rows end
  local used = {}
  for _ = 1, 5 do
    lines(used)
    local all, nextUsed, same = ns.PartsUsed(plansAfter(rows)), {}, true
    for id in pairs(wanted) do
      nextUsed[id] = all[id]
      if (all[id] or 0) ~= (used[id] or 0) then same = false end
    end
    used = nextUsed
    if same then break end
  end
  lines(used)
  cache.model, cache.key, cache.used = ns.model, key, used
  return rows
end

-- Plans the list: full = every item at its target, else only what's short of it. Existing plans
-- are raised to cover it, never lowered; Restock leaves out what's under the list's minimum.
-- Returns a summary { new=, raised=, covered=, stocked=, noRecipe=, under=, unpriced= }.
function ns.PlanList(listID, full)
  local list = ns.GetList(listID)
  local sum = { new = 0, raised = 0, covered = 0, stocked = 0, noRecipe = 0, under = 0, unpriced = 0 }
  if not list then return sum end
  for _, row in ipairs(ns.ListRows(list, full)) do
    local line = row.line
    if not line then
      if (row.short or 0) > 0 then sum.noRecipe = sum.noRecipe + 1 else sum.stocked = sum.stocked + 1 end
    elseif line.short <= 0 then sum.stocked = sum.stocked + 1
    elseif line.add <= 0 then sum.covered = sum.covered + 1
    elseif row.skip == "unpriced" then sum.unpriced = sum.unpriced + 1
    elseif row.skip then sum.under = sum.under + 1
    elseif row.plan then
      row.plan.qty = row.plan.qty + line.add
      sum.raised = sum.raised + 1
    else
      ns.AddPlan(row.itemID, line.add)
      sum.new = sum.new + 1
    end
  end
  if sum.raised > 0 then ns.PlansEdited() end
  local parts = {}
  local function add(n, one, many) if n > 0 then parts[#parts + 1] = n .. " " .. (n == 1 and one or many) end end
  add(sum.new, "new plan", "new plans")
  add(sum.raised, "plan raised", "plans raised")
  add(sum.covered, "already planned", "already planned")
  if not full then add(sum.stocked, "stocked", "stocked") end
  add(sum.noRecipe, "with no recipe you know", "with no recipe you know")
  add(sum.under, "skipped under " .. (list.minimum or ""), "skipped under " .. (list.minimum or ""))
  add(sum.unpriced, "skipped with no price", "skipped with no price")
  ns.Print(("%s \"%s\": %s."):format(full and "Planned" or "Restocked", list.name,
    #parts > 0 and table.concat(parts, ", ") or "nothing to do"))
  return sum
end

ns.On("SUB_LISTS_CHANGED", function() if ns.RequestRedraw then ns.RequestRedraw() end end)
