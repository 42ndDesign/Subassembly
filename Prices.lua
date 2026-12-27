-- Prices. Each provider answers "lowest listing per unit" from your last scan; the first one
-- installed (order in settings) is used. Vendor prices are learned at merchants. While the AH is
-- open, a live quote walks the real listings for the exact quantity you need. No frames here.
local _, ns = ...

local CALLER = "Subassembly"
local AH_CUT = 0.95
ns.AH_CUT = AH_CUT

-- The lowest listing price whose proceeds after the AH cut cover a cost, in whole copper.
-- Deposits not included.
function ns.BreakEven(cost)
  return math.ceil(math.ceil(cost - 1e-6) / AH_CUT - 1e-6)
end

-- ---------------------------------------------------------------------------------------------
-- Providers: { name, Available(), Price(itemID) -> copper|nil, Age(itemID) -> days|nil }
-- ---------------------------------------------------------------------------------------------
local PROVIDERS

-- Forever Profiteer can answer Auctionator's and TSM's price calls in their place. Its own
-- provider (Profiteer.lua) names it rightly, so its stand-ins only count when that one can't read it.
local function standIn(addon)
  return rawget(addon, "ForeverProfiteer") == true and PROVIDERS.Profiteer ~= nil and PROVIDERS.Profiteer.Available()
end

local function auctionatorAPI()
  if type(Auctionator) ~= "table" or standIn(Auctionator) then return nil end
  local api = Auctionator.API and Auctionator.API.v1
  if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
end

PROVIDERS = {
  Auctionator = {
    Available = function() return auctionatorAPI() ~= nil end,
    Price = function(itemID)
      local ok, p = pcall(auctionatorAPI().GetAuctionPriceByItemID, CALLER, itemID)
      return ok and p or nil
    end,
    Age = function(itemID)
      local api = auctionatorAPI()
      if not api or type(api.GetAuctionAgeByItemID) ~= "function" then return nil end
      local ok, d = pcall(api.GetAuctionAgeByItemID, CALLER, itemID)
      return ok and d or nil
    end,
  },
  TSM = {
    Available = function()
      return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function" and not standIn(TSM_API)
    end,
    Price = function(itemID)
      local ok, p = pcall(TSM_API.GetCustomPriceValue, "dbminbuyout", "i:" .. itemID)
      return ok and p or nil
    end,
  },
  Countinghouse = {
    Available = function()
      return type(Countinghouse) == "table" and type(Countinghouse.GetPrice) == "function"
    end,
    Price = function(itemID)
      local ok, p = pcall(Countinghouse.GetPrice, itemID)
      return ok and p or nil
    end,
    Age = function()
      if type(Countinghouse.LastScanAge) ~= "function" then return nil end
      local ok, s = pcall(Countinghouse.LastScanAge)
      return ok and s and s / 86400 or nil
    end,
  },
}
ns.PriceProviders = PROVIDERS

function ns.ActivePriceSource()
  for _, name in ipairs(ns.settings.priceSources) do
    local p = PROVIDERS[name]
    if p then
      local ok, available = pcall(p.Available)
      if ok and available then return name, p end
    end
  end
end

-- Lowest listing per unit from the scan, or nil.
function ns.ScanPrice(itemID)
  local _, p = ns.ActivePriceSource()
  if not p then return nil end
  local price = p.Price(itemID)
  if type(price) == "number" and price > 0 then return price end
end

function ns.ScanAge(itemID)
  local _, p = ns.ActivePriceSource()
  if p and p.Age then return p.Age(itemID) end
end

-- ---------------------------------------------------------------------------------------------
-- Vendor prices, learned whenever a merchant window opens (unlimited stock, gold only)
-- ---------------------------------------------------------------------------------------------
local function merchantItemID(index)
  if GetMerchantItemID then return GetMerchantItemID(index) end
  local link = GetMerchantItemLink(index)
  return link and tonumber(link:match("item:(%d+)"))
end

function ns.ScanMerchant()
  local n = GetMerchantNumItems() or 0
  local found = {}
  for i = 1, n do
    local id = merchantItemID(i)
    local price, stack, available, extended
    if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
      local info = C_MerchantFrame.GetItemInfo(i)
      if info then price, stack, available, extended = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost end
    else
      local _
      -- The fallback for clients without C_MerchantFrame.GetItemInfo.
      ---@diagnostic disable-next-line: deprecated
      _, _, price, stack, available, _, _, extended = GetMerchantItemInfo(i)
    end
    if id and price and price > 0 and not extended then
      local unit = price / math.max(1, stack or 1)
      if available == -1 then ns.db.vendor[id] = { price = unit, t = time() } end
      found[id] = { index = i, unit = unit, stack = math.max(1, stack or 1), available = available }
    end
  end
  return found
end

function ns.VendorPrice(itemID)
  local v = ns.db.vendor[itemID]
  return v and v.price
end

-- ---------------------------------------------------------------------------------------------
-- Live quotes: what `qty` units actually cost right now, walking the cheapest listings
-- ---------------------------------------------------------------------------------------------
-- A quote's depth (how many at what price) is trusted for settings.quoteMaxAge. Its lowest
-- price by someone else is kept longer, in ns.db.seen, with when it was seen and what the scan
-- said then: it stays the market price until the scan moves (Auctionator's age is in whole
-- days, so a changed scan price is how we know the scan is newer).
local quotes = {} -- [itemID] = { listings = { {unit, quantity} sorted }, available=, t= }
ns.quotes = quotes

local SEEN_KEEP = 14 * 86400 -- forget a seen price after this long

-- Cost of the cheapest `need` units in a sorted list of { unit=, quantity= }.
local function walk(listings, need)
  local total, got = 0, 0
  for _, l in ipairs(listings) do
    local take = math.min(l.quantity, need - got)
    if take > 0 then total, got = total + take * l.unit, got + take end
    if got >= need then break end
  end
  return total, got
end
ns.WalkListings = walk -- for tests

local function freshQuote(itemID)
  local q = quotes[itemID]
  if q and time() - q.t <= ns.settings.quoteMaxAge then return q end
end

-- A fresh quote for qty units: { unit=, total=, available=, t=, short= }, or nil when there's no
-- fresh quote or nothing is listed. When the AH lists fewer than qty, what's listed is priced as
-- listed and the rest at the most expensive listing; short says how many are missing.
function ns.QuoteFor(itemID, qty)
  local q = freshQuote(itemID)
  if not q or q.available <= 0 then return nil end
  qty = math.max(1, qty or 1)
  local total, got = walk(q.listings, qty)
  local short = qty - got
  if short > 0 then total = total + short * q.listings[#q.listings].unit end
  return { unit = total / qty, total = total, available = q.available, t = q.t, short = short > 0 and short or nil }
end

function ns.QuoteAvailable(itemID)
  local q = freshQuote(itemID)
  if q then return q.available end
end

-- The lowest price by someone else, and where it came from: the last AH look (live quote,
-- kept while it's newer than the scan) or the scan. Returns unit|nil, source, meta where
-- source is "quote" or "AH" and meta = { t = when seen (quotes), days = scan age, none = true
-- when the AH listed none }. unit is nil with meta.none when the newest look found none.
function ns.MarketUnit(itemID)
  local scan = ns.ScanPrice(itemID)
  local s = ns.db and ns.db.seen and ns.db.seen[itemID]
  if s then
    local days = scan and ns.ScanAge(itemID)
    local scanNewer = scan ~= nil and (scan ~= s.scan
      or (type(days) == "number" and time() - s.t > (days + 1) * 86400))
    if not scanNewer then
      if s.p then return s.p, "quote", { t = s.t } end
      return nil, nil, { t = s.t, none = true }
    end
  end
  if scan then return scan, "AH", { days = ns.ScanAge(itemID) } end
end

local function remember(itemID, listings)
  if not (ns.db and ns.db.seen) then return end
  local low = listings[1] and listings[1].unit
  local rec = { p = low, t = time(), scan = ns.ScanPrice(itemID) }
  ns.db.seen[itemID] = rec
  -- Auctionator may file the same search results into its own prices, after us: take the scan
  -- as it stands a moment later, so that doesn't count as a newer scan
  C_Timer.After(1, function() if ns.db.seen[itemID] == rec then rec.scan = ns.ScanPrice(itemID) end end)
end

-- Old seen prices go at login.
local function pruneSeen()
  local now = time()
  for id, s in pairs(ns.db.seen or {}) do
    if type(s) ~= "table" or not s.t or now - s.t > SEEN_KEEP then ns.db.seen[id] = nil end
  end
end
ns.On("SUB_LOGIN", pruneSeen)

local function AH() return C_AuctionHouse end

local queue, busy, current = {}, false, nil
local SEARCH_TIMEOUT, KEY_WAIT = 8, 2

-- listings = nil means the lookup timed out: keep whatever quote we had.
local function finish(itemID, listings)
  if listings then
    local available = 0
    for _, l in ipairs(listings) do available = available + l.quantity end
    local q = { listings = listings, available = available, t = time() }
    quotes[itemID] = q
    remember(itemID, listings)
    -- the depth stops counting at quoteMaxAge: recalculate then, not at some later event
    C_Timer.After(ns.settings.quoteMaxAge + 1, function() if quotes[itemID] == q then ns.Fire("SUB_QUOTE_UPDATED", itemID) end end)
  end
  current, busy = nil, false
  ns.Fire("SUB_QUOTE_UPDATED", itemID)
  ns.ProcessQuoteQueue()
end

-- Sends current's search once the throttle is free. A search for an item key the client hasn't
-- loaded is dropped without an answer, so wait for the key first (as Auctionator does).
local function send()
  local api, token = AH(), current
  if not token or token.sent then return end
  token.waiting = nil -- from here the throttle event (below) may send it
  if api.IsThrottledMessageSystemReady and not api.IsThrottledMessageSystemReady() then
    C_Timer.After(0.5, function() if current == token then send() end end)
    return
  end
  token.sent = true
  local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  api.SendSearchQuery(token.key, sorts, true)
  -- give up on one item after a while rather than stalling the queue; retry it once first
  C_Timer.After(SEARCH_TIMEOUT, function()
    if current ~= token then return end
    if not token.retried then
      current, busy = nil, false
      table.insert(queue, 1, { itemID = token.itemID, qty = token.qty, retried = true })
      ns.ProcessQuoteQueue()
    else
      finish(token.itemID, nil)
    end
  end)
end

function ns.ProcessQuoteQueue()
  if busy or #queue == 0 then
    if not busy and #queue == 0 and ns.quoting then
      ns.quoting = false
      ns.Fire("SUB_QUOTES_DONE")
    end
    return
  end
  local api = AH()
  if not api or not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then
    wipe(queue); busy = false; ns.quoting = false
    return
  end
  -- the next search goes out the moment the throttle frees (AUCTION_HOUSE_THROTTLED_SYSTEM_READY,
  -- below), in the same frame: a gap between searches flickers every Post button that follows
  -- the throttle (Blizzard's, Auctionator's, FirstListing's). The timer is a fallback.
  if api.IsThrottledMessageSystemReady and not api.IsThrottledMessageSystemReady() then
    C_Timer.After(0.5, ns.ProcessQuoteQueue)
    return
  end
  current = table.remove(queue, 1)
  busy = true
  current.key = api.MakeItemKey(current.itemID)
  if api.GetItemKeyInfo and not api.GetItemKeyInfo(current.key) then
    -- asking loads it: ITEM_KEY_ITEM_INFO_RECEIVED (below) sends, or the timer after KEY_WAIT
    local token = current
    token.waiting = true
    C_Timer.After(KEY_WAIT, function() if current == token then send() end end)
    return
  end
  send()
end

ns.On("ITEM_KEY_ITEM_INFO_RECEIVED", function(itemID)
  if current and current.waiting and current.itemID == itemID then send() end
end)

-- Units on a result row that someone else is selling.
local function othersQuantity(r)
  local own = (r.numOwnerItems or 0)
  if own == 0 and (r.containsOwnerItem or r.containsAccountItem) and not r.numOwnerItems then own = r.quantity end
  return math.max(0, (r.quantity or 0) - own)
end

ns.On("COMMODITY_SEARCH_RESULTS_UPDATED", function(itemID)
  if not current or current.itemID ~= itemID then return end
  local api, listings, got = AH(), {}, 0
  for i = 1, api.GetNumCommoditySearchResults(itemID) do
    local r = api.GetCommoditySearchResultInfo(itemID, i)
    local n = r and othersQuantity(r) or 0
    if r and n > 0 then
      listings[#listings + 1] = { unit = r.unitPrice, quantity = n }
      got = got + n
    end
  end
  -- not enough loaded yet: ask for more rows (a few times) before settling
  if got < (current.qty or 1) and api.HasFullCommoditySearchResults and not api.HasFullCommoditySearchResults(itemID)
    and (current.more or 0) < 3 and api.RequestMoreCommoditySearchResults then
    current.more = (current.more or 0) + 1
    api.RequestMoreCommoditySearchResults(itemID)
    return
  end
  finish(itemID, listings)
end)

ns.On("ITEM_SEARCH_RESULTS_UPDATED", function(itemKey)
  if not current or not itemKey or itemKey.itemID ~= current.itemID then return end
  local api, listings = AH(), {}
  for i = 1, api.GetNumItemSearchResults(itemKey) do
    local r = api.GetItemSearchResultInfo(itemKey, i)
    if r and r.buyoutAmount and not (r.containsOwnerItem or r.containsAccountItem) then
      -- identical auctions come grouped in one row: buyoutAmount is each one's price, quantity
      -- how many (a 14.40g transporter row with quantity 7 is seven at 14.40g, not 2.06g each)
      local n = math.max(1, r.quantity or 1)
      listings[#listings + 1] = { unit = r.buyoutAmount, quantity = n }
    end
  end
  table.sort(listings, function(a, b) return a.unit < b.unit end)
  finish(current.itemID, listings)
end)

-- items = { {itemID=, qty=}, ... }; an item listed twice is searched once, for the larger qty.
function ns.QuoteItems(items)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or not AH() then
    ns.Print("open the Auction House to get live quotes.")
    return false
  end
  wipe(queue)
  local at = {}
  for _, it in ipairs(items) do
    local i = at[it.itemID]
    if i then
      queue[i].qty = math.max(queue[i].qty or 1, it.qty or 1)
    else
      queue[#queue + 1] = { itemID = it.itemID, qty = it.qty }
      at[it.itemID] = #queue
    end
  end
  ns.quoting = #queue > 0
  ns.ProcessQuoteQueue()
  return true
end

ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  if current and not current.sent and not current.waiting then send()
  elseif not busy and #queue > 0 then ns.ProcessQuoteQueue() end
end)
ns.On("AUCTION_HOUSE_CLOSED", function() wipe(queue); busy, current, ns.quoting = false, nil, false end)

-- ---------------------------------------------------------------------------------------------
-- What the planner asks for
-- ---------------------------------------------------------------------------------------------

-- Cheapest way to buy `qty`: a fresh live quote walked for qty (what's listed, see QuoteFor),
-- else the market price (the last AH look or the scan, whichever is newer), else a vendor; the
-- vendor wins when it's cheaper. Returns unit, source ("quote"|"AH"|"vendor"), meta = { t=, days=,
-- short=, listed=, none= }. unit is nil with meta.none when the AH has none listed.
function ns.BuyUnit(itemID, qty)
  local unit, source, meta
  local q = ns.QuoteFor(itemID, qty)
  if q then
    unit, source, meta = q.unit, "quote", { t = q.t, short = q.short, listed = q.short and q.available or nil }
  else
    local fresh = freshQuote(itemID)
    if fresh then -- a fresh look that found nothing listed
      meta = { t = fresh.t, none = true }
    else
      unit, source, meta = ns.MarketUnit(itemID)
    end
  end
  local v = ns.VendorPrice(itemID)
  if v and (not unit or v < unit) then unit, source, meta = v, "vendor", {} end
  return unit, source, meta or {}
end

-- What one unit sells for: max(lowest listing by someone else after the 5% cut, vendor sell
-- price). The lowest listing is the market price (BuyUnit's, without depth). When the AH lists
-- none, the scan is the best guess at what it would sell for. Returns unit, source, meta.
function ns.SellUnit(itemID)
  local p, source, meta = ns.MarketUnit(itemID)
  if not p and meta and meta.none then
    p = ns.ScanPrice(itemID)
    if p then source, meta = "AH", { days = ns.ScanAge(itemID), none = true, t = meta.t } end
  end
  local ah = p and math.floor(p * AH_CUT)
  local vendor = ns.VendorSellPrice(itemID)
  if vendor and vendor > 0 and (not ah or vendor > ah) then return vendor, "vendor", {} end
  return ah, ah and source or nil, meta or {}
end

-- One price snapshot: buyUnit and sellUnit answer once per item (and quantity) and keep the
-- answer, so every view built from it agrees. priceQty[itemID], when set, is the quantity each
-- quoted item is priced for, whatever quantity a node asks (the total the plans need).
function ns.PriceSnapshot()
  local buys, sells = {}, {}
  local snap = { priceQty = nil }
  function snap.buyUnit(itemID, qty)
    qty = (snap.priceQty and snap.priceQty[itemID]) or qty or 1
    local byQty = buys[itemID]
    if not byQty then byQty = {}; buys[itemID] = byQty end
    local r = byQty[qty]
    if not r then r = { ns.BuyUnit(itemID, qty) }; byQty[qty] = r end
    return r[1], r[2], r[3]
  end
  function snap.sellUnit(itemID)
    local r = sells[itemID]
    if not r then r = { ns.SellUnit(itemID) }; sells[itemID] = r end
    return r[1], r[2], r[3]
  end
  return snap
end

-- Whether a fresh quote's depth prices this item (so the quantity asked changes the price).
function ns.HasQuoteDepth(itemID) return freshQuote(itemID) ~= nil end

-- The planner context, priced from one snapshot (a new one unless given).
function ns.PlannerContext(snap)
  snap = snap or ns.PriceSnapshot()
  return {
    recipesFor = ns.RecipesFor,
    yieldFor = function(recipeID, recipe) return ns.ExpectedYield(recipe, ns.CrafterFor(recipeID)) end,
    buyUnit = snap.buyUnit,
    sellUnit = snap.sellUnit,
    castOf = ns.CastSeconds,
    snap = snap,
  }
end

-- The prices every view uses: the last recalculation's snapshot, or a fresh one before the first.
function ns.Prices()
  return ns.model and ns.model.ctx or ns.PlannerContext()
end

-- ---------------------------------------------------------------------------------------------
-- Where a price came from, for tooltips: "live quote, 4 min ago", "last scan, today", "vendor"
-- ---------------------------------------------------------------------------------------------
-- How long ago epoch time t was ("4 min ago"; ns.Ago, in Lists.lua, takes seconds).
local function since(t) return t and ns.Ago(time() - t) or "?" end

-- A scan's age in whole days (all Auctionator keeps): "today", "yesterday", "3 days ago".
function ns.DaysAgo(days)
  if type(days) ~= "number" then return nil end
  days = math.floor(days)
  if days <= 0 then return "today" end
  if days == 1 then return "yesterday" end
  return days .. " days ago"
end

local function scanAge(days)
  local ago = ns.DaysAgo(days)
  return ago and ("last scan, " .. ago) or "last scan"
end

-- source, meta as BuyUnit / SellUnit return them. nil when there's no price and no look.
function ns.PriceOrigin(source, meta)
  meta = meta or {}
  if source == "vendor" then return "vendor" end
  if source == "quote" then return "live quote, " .. since(meta.t) end
  if source == "AH" then return scanAge(meta.days) end
  if meta.none then return "none listed (live quote, " .. since(meta.t) .. ")" end
end
