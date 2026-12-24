-- Craft log: every craft any of your characters makes, with when, what and the reagents it used,
-- so tools outside the game (craft-ledger) can tie each sale back to the craft and its cost.
-- Only recipes in the recipe cache are logged (opening a profession window caches its recipes).
-- No frames here.
--
-- SubassemblyDB.craftLog = { { t = unix time, c = charKey, r = recipeID, o = output itemID,
--                              n = units made, y = "result" | "yield",
--                              g = { {itemID, qty, unit price then}, ... } } }
-- y says where n came from: the client's crafted-result event, or the recipe's yield when that
-- event didn't arrive. The price is what one unit of the reagent cost to buy at that moment, for
-- the whole batch (a live quote walked for that many, last scan or vendor, as the planner prices
-- it); missing when nothing priced it,
-- and in entries logged before prices were recorded. p = "history": those were filled in later
-- from Auctionator's price history for the craft's day (see Backfill below).
--
-- Also the queries behind the Craft Log window (CraftLogUI.lua).
local _, ns = ...

local MAX_ENTRIES = 20000 -- oldest entries drop off past this (about 2 MB of saved variables)
local MATCH_WINDOW = 2    -- seconds between a cast and its result event (results follow casts)

local function log()
  ns.db.craftLog = ns.db.craftLog or {}
  return ns.db.craftLog
end

-- The newest cast of each output, for its result event(s): [itemID] = { entry, at }
local open = {}

-- [itemID] = { entries in log order } for the tooltip; built on first use, kept up to date.
local byOutput
-- Costs from base materials (see Base materials below); built on first use, kept up to date.
local trace

local function append(entry)
  local l = log()
  l[#l + 1] = entry
  if #l > MAX_ENTRIES then table.remove(l, 1)
    byOutput = nil
    if trace then trace.upTo = trace.upTo - 1 end
  end
  if byOutput then
    local list = byOutput[entry.o] or {}
    byOutput[entry.o] = list
    list[#list + 1] = entry
  end
end

-- How many casts the run this cast belongs to has: our batch's size, else (Create All, a single
-- craft) the casts left when the run's first cast landed. [recipeID] = size while a run lasts.
local runs = {}
local function runSize(spellID)
  local b = ns.batch
  if b and b.recipeID == spellID then return b.total end
  local C = C_TradeSkillUI
  local left = C and C.GetRemainingRecasts and ns.plain(C.GetRemainingRecasts()) or 0
  local size = runs[spellID] or (1 + left)
  runs[spellID] = left > 0 and size or nil
  return size
end

-- What one unit of a reagent cost: the price of buying everything the batch uses, not just one
-- cast's worth (a quote walks the listings deeper for more). The planner's own price wins when
-- it has one: it prices each quoted item for the total the plans need, as Shopping shows it.
local function endRun(unit, _, spellID)
  if unit == "player" then runs[ns.plain(spellID) or 0] = nil end
end
ns.On("UNIT_SPELLCAST_INTERRUPTED", endRun)
ns.On("UNIT_SPELLCAST_FAILED", endRun)

local function reagentUnit(itemID, qty)
  local prices = ns.Prices and ns.Prices()
  local unit = prices and prices.buyUnit and prices.buyUnit(itemID, qty)
  if not unit and ns.BuyUnit then unit = ns.BuyUnit(itemID, qty) end
  return unit
end

ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" or not ns.db then return end
  spellID = ns.plain(spellID)
  local r = spellID and ns.db.recipes[spellID]
  if not r or not r.output then return end -- not a craft (or an enchant with no item)
  local casts = runSize(spellID)
  local reagents = {}
  for i, g in ipairs(r.reagents or {}) do
    local unit = reagentUnit(g[1], g[2] * casts)
    reagents[i] = { g[1], g[2], unit and math.floor(unit + 0.5) or nil }
  end
  local entry = { t = time(), c = ns.CharKey(), r = spellID, o = r.output,
                  n = math.max(1, math.floor(r.yield or 1)), y = "yield", g = reagents }
  open[r.output] = { entry = entry, at = GetTime() }
  append(entry)
  ns.Fire("SUB_CRAFT_LOGGED", entry)
end)

ns.On("TRADE_SKILL_ITEM_CRAFTED_RESULT", function(data)
  if type(data) ~= "table" then return end
  local itemID, qty = ns.plain(data.itemID), ns.plain(data.quantity)
  if not itemID or not qty then return end
  local o = open[itemID]
  if o and GetTime() - o.at <= MATCH_WINDOW then
    local was = o.entry.n
    if o.entry.y == "result" then
      o.entry.n = o.entry.n + qty -- a second result for the same cast (an extra from Master Chef)
    else
      o.entry.n, o.entry.y = qty, "result"
    end
    -- the trace has this many of them to use as parts; start over if some were used already
    local lot = trace and trace.lots[o.entry]
    if lot then
      if lot.left == was then lot.left = o.entry.n else trace = nil end
    end
    ns.Fire("SUB_CRAFT_LOGGED", o.entry) -- the count changed: listeners refresh
  end
end)

function ns.CraftLogCount() return #log() end

-- ---------------------------------------------------------------------------------------------
-- Backfill: crafts logged before prices were recorded get the reagent prices of their day from
-- Auctionator's price history (midpoint of that day's lowest and highest low; the nearest day
-- scanned within a week when that day wasn't), or the vendor price when it's lower. Such
-- entries get p = "history". Reagents with neither stay unpriced and are tried again next time.
-- ---------------------------------------------------------------------------------------------
local HISTORY_REACH = 7 -- days

local function historyPrice(itemID, t)
  local A = Auctionator
  local db = A and A.Database and A.Database.db
  local day0 = A and A.Constants and A.Constants.SCAN_DAY_0
  if type(db) ~= "table" or not day0 then return end
  local d = db[tostring(itemID)]
  if type(d) ~= "table" or type(d.h) ~= "table" then return end
  local want = math.floor((t - day0) / 86400)
  local best, bestDist
  for k in pairs(d.h) do
    local day = tonumber(k)
    if day then
      -- earlier days win ties: the price you could have bought at before crafting
      local dist = math.abs(day - want) + (day > want and 0.5 or 0)
      if dist <= HISTORY_REACH + 0.5 and (not bestDist or dist < bestDist) then best, bestDist = k, dist end
    end
  end
  if not best then return end
  local hi = tonumber(d.h[best])
  local lo = tonumber(d.l and d.l[best]) or hi
  if hi and lo and hi > 0 then return (hi + lo) / 2 end
end

local function pastPrice(itemID, t)
  local unit = historyPrice(itemID, t)
  local v = ns.VendorPrice and ns.VendorPrice(itemID)
  if v and v > 0 and (not unit or v < unit) then unit = v end
  return unit and math.floor(unit + 0.5) or nil
end

-- Returns how many entries got prices.
function ns.BackfillCraftPrices()
  local fixed = 0
  for _, e in ipairs(log()) do
    local changed = false
    for _, g in ipairs(e.g or {}) do
      if not g[3] then
        local unit = pastPrice(g[1], e.t)
        if unit then g[3], changed = unit, true end
      end
    end
    if changed then e.p, fixed = "history", fixed + 1 end
  end
  if fixed > 0 then
    ns.CraftLogChanged()
    ns.Fire("SUB_CRAFT_LOGGED")
  end
  return fixed
end

ns.On("SUB_LOGIN", function() C_Timer.After(5, ns.BackfillCraftPrices) end)

-- ---------------------------------------------------------------------------------------------
-- Queries
-- ---------------------------------------------------------------------------------------------
local BATCH_GAP = 60   -- seconds: casts of one recipe closer than this are one batch
local RECENT = 30 * 86400

-- Base materials: what a craft cost when the parts you crafted yourself count at what *they*
-- cost to make, through every tier, instead of at their price. Found by replaying the log in
-- order: each craft's reagents come from the newest earlier crafts of them that aren't used up
-- (any character's: parts get mailed), and the rest were bought, at the recorded price. Newest
-- first because the log can't see sales: oldest first would keep using parts sold long ago.
-- A crafted part whose own cost is unknown counts as bought.
-- Kept apart from the log entries, whose format is saved and read by craft-ledger.
--
-- trace = { upTo = log entries replayed, last = the newest of them, t = when it was built,
--           now = true when a missing price was looked up today (so it goes stale),
--           stock = { [itemID] = { lots, oldest first } },
--           lots = { [entry] = { entry, left = units not used yet } },
--           of = { [entry] = { cost = or nil, how = "then"|"now",
--                              parts = { [reagent index] = { cost = or nil, crafted = units, now = } } } } }
local STALE = 60 -- seconds a trace with prices looked up today is kept

local function traceEntry(e)
  local cost, how, parts = 0, "then", {}
  for i, g in ipairs(e.g or {}) do
    local need, part = g[2], { cost = 0, crafted = 0 }
    local stock = trace.stock[g[1]]
    while need > 0 and stock and #stock > 0 do
      local lot = stock[#stock]
      local n = math.min(need, lot.left)
      local made = trace.of[lot.entry]
      if n > 0 and made.cost then
        part.cost, part.crafted = part.cost + made.cost / lot.entry.n * n, part.crafted + n
        if made.how == "now" then part.now = true end
        need = need - n
      elseif n > 0 then
        part.unknown = (part.unknown or 0) + n
        need = need - n
      end
      lot.left = lot.left - n
      if lot.left <= 0 then stock[#stock] = nil end
    end
    need = need + (part.unknown or 0)
    if need > 0 then
      local unit = g[3]
      if not unit then
        unit = ns.BuyUnit and ns.BuyUnit(g[1], g[2])
        part.now, trace.now = true, true
      end
      part.cost = unit and part.cost + unit * need or nil
    end
    parts[i] = part
    cost = cost and part.cost and cost + part.cost or nil
    if part.now then how = "now" end
  end
  trace.of[e] = { cost = cost, how = how, parts = parts }
  if e.o and (e.n or 0) > 0 then
    local lot = { entry = e, left = e.n }
    trace.lots[e] = lot
    local stock = trace.stock[e.o] or {}
    trace.stock[e.o] = stock
    stock[#stock + 1] = lot
  end
end

local function traced(e)
  local l = log()
  if trace and ((trace.upTo > 0 and l[trace.upTo] ~= trace.last) or (trace.now and time() - trace.t > STALE)) then
    trace = nil
  end
  trace = trace or { upTo = 0, t = time(), stock = {}, lots = {}, of = {} }
  for i = trace.upTo + 1, #l do
    traceEntry(l[i])
    trace.upTo, trace.last = i, l[i]
  end
  return trace.of[e]
end

-- Entries were changed in place (new prices): what's worked out from them starts over.
function ns.CraftLogChanged() byOutput, trace = nil, nil end

-- One craft's reagent cost: total, and how it was priced: "then" (every reagent priced when
-- crafted), "now" (some priced at today's prices), or nil when a reagent has no price at all.
-- base: from base materials, as above.
local function entryCost(e, base)
  if base then
    local b = traced(e)
    return b.cost, b.cost and b.how or nil
  end
  local total, how = 0, "then"
  for _, g in ipairs(e.g or {}) do
    local unit = g[3]
    if not unit then
      unit = ns.BuyUnit and ns.BuyUnit(g[1], g[2])
      how = "now"
    end
    if not unit then return nil, nil end
    total = total + unit * g[2]
  end
  return total, how
end

-- byOutput, built on first use (append keeps it current; trimming the log resets it).
local function outputIndex()
  if not byOutput then
    byOutput = {}
    for _, e in ipairs(log()) do
      if e.o then
        local list = byOutput[e.o] or {}
        byOutput[e.o] = list
        list[#list + 1] = e
      end
    end
  end
  return byOutput
end

-- The last batch of itemID: cost each, when, and how it was priced ("then"/"now"), or nil.
-- base: the cost from base materials rather than the last craft's reagents at their prices.
function ns.LastCrafted(itemID, base)
  local list = outputIndex()[itemID]
  local last = list and list[#list]
  if not last then return nil end
  local cost, made, how, t = 0, 0, "then", last.t
  for i = #list, 1, -1 do
    local e = list[i]
    if e.c ~= last.c or e.r ~= last.r or t - e.t > BATCH_GAP then break end
    local c, h = entryCost(e, base)
    if not c then return nil, last.t end
    cost, made, t = cost + c, made + (e.n or 1), e.t
    if h == "now" then how = "now" end
  end
  return made > 0 and cost / made or nil, last.t, how
end

-- Average cost each of itemID: over the last 30 days of crafts, else all time. Crafts that
-- can't be priced are left out. Walks the item's entries on every call (no cache): costs use
-- today's prices for unrecorded reagents, the window moves, and result counts get corrected.
-- Returns each, "30 days" | "all time"; nil when nothing could be priced.
function ns.AvgCrafted(itemID)
  local list = outputIndex()[itemID]
  if not list then return nil end
  local cutoff = time() - RECENT
  local sumAll, nAll, sumRecent, nRecent = 0, 0, 0, 0
  for _, e in ipairs(list) do
    local cost = entryCost(e)
    if cost then
      local n = e.n or 1
      sumAll, nAll = sumAll + cost, nAll + n
      if e.t >= cutoff then sumRecent, nRecent = sumRecent + cost, nRecent + n end
    end
  end
  if nRecent > 0 then return sumRecent / nRecent, "30 days" end
  if nAll > 0 then return sumAll / nAll, "all time" end
end

-- Crafted items, most recently made first: { {itemID=, made=, recent=, last=}, ... }
function ns.CraftLogItems()
  local byItem, out = {}, {}
  local cutoff = time() - RECENT
  for _, e in ipairs(log()) do
    if e.o then
      local it = byItem[e.o]
      if not it then
        it = { itemID = e.o, made = 0, recent = 0, last = 0 }
        byItem[e.o] = it
        out[#out + 1] = it
      end
      it.made = it.made + (e.n or 1)
      if e.t >= cutoff then it.recent = it.recent + (e.n or 1) end
      if e.t > it.last then it.last = e.t end
    end
  end
  table.sort(out, function(a, b) return a.last > b.last end)
  return out
end

local function addReagents(into, e, base)
  local parts = base and traced(e).parts
  for i, g in ipairs(e.g or {}) do
    local r = into.byID[g[1]]
    if not r then
      r = { itemID = g[1], qty = 0, cost = 0, crafted = 0, priced = true }
      into.byID[g[1]] = r
      into.list[#into.list + 1] = r
    end
    r.qty = r.qty + g[2]
    if parts then
      local p = parts[i]
      if p.cost then r.cost = r.cost + p.cost else r.priced = false end
      r.crafted = r.crafted + p.crafted
      if p.now then r.now = true end
    else
      local unit = g[3] or (ns.BuyUnit and ns.BuyUnit(g[1], g[2]))
      if unit then r.cost = r.cost + unit * g[2] else r.priced = false end
      if not g[3] then r.now = true end
    end
  end
end

-- One item's history:
--   batches: newest first { t=, last=, char=, recipe=, crafts=, made=, cost=, each=, how=, reagents={...} }
--   days:    oldest first { day="YYYY-MM-DD", t=, made=, cost=, each=, how= } (days with a price)
--   made, recent (units in the last 30 days), avgEach (30 days, else all time), ahNow, saves,
--   profs = { profKey = true }, chars = { charKey = true }
-- base: costs from base materials; a batch's reagents then say how many were crafted.
function ns.CraftHistory(itemID, base)
  local h = { batches = {}, days = {}, made = 0, recent = 0, profs = {}, chars = {} }
  local cutoff = time() - RECENT
  local entries = {}
  for _, e in ipairs(log()) do
    if e.o == itemID then entries[#entries + 1] = e end
  end
  table.sort(entries, function(a, b) return a.t < b.t end)

  local batch, dayByKey = nil, {}
  local sumAll, nAll, sumRecent, nRecent = 0, 0, 0, 0
  for _, e in ipairs(entries) do
    local n = e.n or 1
    local cost, how = entryCost(e, base)
    h.made = h.made + n
    if e.t >= cutoff then h.recent = h.recent + n end
    h.chars[e.c or "?"] = true
    local r = ns.db.recipes[e.r]
    if r and r.prof then h.profs[r.prof] = true end

    if not (batch and batch.char == e.c and batch.recipe == e.r and e.t - batch.last <= BATCH_GAP) then
      batch = { t = e.t, last = e.t, char = e.c, recipe = e.r, crafts = 0, made = 0, cost = 0, how = "then",
                reagents = { list = {}, byID = {} } }
      table.insert(h.batches, 1, batch)
    end
    batch.last, batch.crafts, batch.made = e.t, batch.crafts + 1, batch.made + n
    addReagents(batch.reagents, e, base)
    if e.p == "history" then batch.history = true end
    if cost and batch.cost then
      batch.cost = batch.cost + cost
      if how == "now" then batch.how = "now" end
    else
      batch.cost, batch.how = nil, nil
    end

    if cost then
      local key = date("%Y-%m-%d", e.t)
      local d = dayByKey[key]
      if not d then
        d = { day = key, t = e.t, made = 0, cost = 0, how = "then" }
        dayByKey[key] = d
        h.days[#h.days + 1] = d
      end
      d.made, d.cost = d.made + n, d.cost + cost
      if how == "now" then d.how = "now" end
      sumAll, nAll = sumAll + cost, nAll + n
      if e.t >= cutoff then sumRecent, nRecent = sumRecent + cost, nRecent + n end
    end
  end
  for _, b in ipairs(h.batches) do
    b.reagents = b.reagents.list
    b.each = b.cost and b.made > 0 and b.cost / b.made or nil
  end
  for _, d in ipairs(h.days) do d.each = d.cost / d.made end
  if nRecent > 0 then h.avgEach, h.avgWindow = sumRecent / nRecent, "30 days"
  elseif nAll > 0 then h.avgEach, h.avgWindow = sumAll / nAll, "all time" end
  h.ahNow = ns.ScanPrice and ns.ScanPrice(itemID)
  if h.ahNow and h.avgEach then h.saves = h.ahNow - h.avgEach end
  return h
end

-- ---------------------------------------------------------------------------------------------
-- Item tooltips: "Last crafted Dec 4   1g 2s each"; with costs from base materials, also
-- "Break-even on the AH   1g 8s each"
-- ---------------------------------------------------------------------------------------------
local function addTooltipLine(tooltip, itemID)
  if not ns.settings or not ns.settings.tooltipLastCrafted or not itemID then return end
  local base = ns.settings.baseMaterialCost
  local each, t, how = ns.LastCrafted(itemID, base)
  if not t then return end
  local right = each and (ns.Money(each) .. (how == "now" and "~" or "") .. " each") or "|cff888888no price|r"
  tooltip:AddDoubleLine("Last crafted " .. date("%b %d", t) .. (base and " (base materials)" or ""), right, 1, 0.82, 0, 1, 1, 1)
  if base and each then
    tooltip:AddDoubleLine("Break-even on the AH", ns.Money(ns.BreakEven(each)) .. (how == "now" and "~" or "") .. " each",
      1, 0.82, 0, 1, 1, 1)
  end
  tooltip:Show()
end

local function itemIDFromLink(link)
  return link and tonumber(link:match("item:(%d+)"))
end

if TooltipDataProcessor and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if tooltip.IsForbidden and tooltip:IsForbidden() then return end
    local id = data and ns.plain(data.id)
    if not id and tooltip.GetItem then id = itemIDFromLink(select(2, tooltip:GetItem())) end
    addTooltipLine(tooltip, id)
  end)
elseif GameTooltip and GameTooltip.HookScript then
  for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
    if tip then
      tip:HookScript("OnTooltipSetItem", function(self)
        addTooltipLine(self, itemIDFromLink(select(2, self:GetItem())))
      end)
    end
  end
end
