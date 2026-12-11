-- Prices. Each provider answers "lowest listing per unit" from your last scan; the first one
-- installed (order in settings) is used. Vendor prices are learned at merchants. While the AH is
-- open, a live quote walks the real listings for the exact quantity you need. No frames here.
local _, ns = ...

local CALLER = "Subassembly"
local AH_CUT = 0.95
ns.AH_CUT = AH_CUT -- the public API's break-even uses the same cut

-- ---------------------------------------------------------------------------------------------
-- Providers: { name, Available(), Price(itemID) -> copper|nil, Age(itemID) -> days|nil }
-- ---------------------------------------------------------------------------------------------
local function auctionatorAPI()
  local api = type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1
  if type(api) == "table" and type(api.GetAuctionPriceByItemID) == "function" then return api end
end

local PROVIDERS = {
  Auctionator = {
    Available = function() return auctionatorAPI() ~= nil end,
    Price = function(itemID)
      local ok, p = pcall(auctionatorAPI().GetAuctionPriceByItemID, CALLER, itemID)
      return ok and p or nil
    end,
    Age = function(itemID)
      local api = auctionatorAPI()
      if type(api.GetAuctionAgeByItemID) ~= "function" then return nil end
      local ok, d = pcall(api.GetAuctionAgeByItemID, CALLER, itemID)
      return ok and d or nil
    end,
  },
  TSM = {
    Available = function()
      return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function"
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
local quotes = {} -- [itemID] = { listings = { {unit, quantity} sorted }, available=, t= }
ns.quotes = quotes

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

-- A fresh quote for qty units: { unit=, total=, available=, t= }, or nil when there's no
-- quote or the AH doesn't have qty units listed.
function ns.QuoteFor(itemID, qty)
  local q = quotes[itemID]
  if not q or time() - q.t > ns.settings.quoteMaxAge then return nil end
  qty = qty or 1
  if q.available < qty then return nil end
  local total = walk(q.listings, qty)
  return { unit = total / qty, total = total, available = q.available, t = q.t }
end

function ns.QuoteAvailable(itemID)
  local q = quotes[itemID]
  if q and time() - q.t <= ns.settings.quoteMaxAge then return q.available end
end

local function AH() return C_AuctionHouse end

local queue, busy, current = {}, false, nil

-- listings = nil means the lookup timed out: keep whatever quote we had.
local function finish(itemID, listings)
  if listings then
    local available = 0
    for _, l in ipairs(listings) do available = available + l.quantity end
    quotes[itemID] = { listings = listings, available = available, t = time() }
  end
  current, busy = nil, false
  ns.Fire("SUB_QUOTE_UPDATED", itemID)
  ns.ProcessQuoteQueue()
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
  local key = api.MakeItemKey(current.itemID)
  current.key = key
  local sorts = { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
  api.SendSearchQuery(key, sorts, true)
  -- give up on one item after a while rather than stalling the queue
  local token = current
  C_Timer.After(8, function() if current == token then finish(token.itemID, nil) end end)
end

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
    if n > 0 then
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

-- items = { {itemID=, qty=}, ... }
function ns.QuoteItems(items)
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) or not AH() then
    ns.Print("open the Auction House to get live quotes.")
    return false
  end
  wipe(queue)
  for _, it in ipairs(items) do queue[#queue + 1] = { itemID = it.itemID, qty = it.qty } end
  ns.quoting = #queue > 0
  ns.ProcessQuoteQueue()
  return true
end

ns.On("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function() if not busy and #queue > 0 then ns.ProcessQuoteQueue() end end)
ns.On("AUCTION_HOUSE_CLOSED", function() wipe(queue); busy, current, ns.quoting = false, nil, false end)

-- ---------------------------------------------------------------------------------------------
-- What the planner asks for
-- ---------------------------------------------------------------------------------------------

-- Cheapest way to buy `qty`: a fresh live quote (if it covers the qty), else the scan's lowest
-- listing, else a vendor; the vendor wins when it's cheaper. Returns unit, source.
function ns.BuyUnit(itemID, qty)
  local unit, source
  local q = ns.QuoteFor(itemID, qty)
  if q then
    unit, source = q.unit, "quote"
  else
    local p = ns.ScanPrice(itemID)
    if p then unit, source = p, "AH" end
  end
  local v = ns.VendorPrice(itemID)
  if v and (not unit or v < unit) then unit, source = v, "vendor" end
  return unit, source
end

-- What one unit sells for: max(lowest listing after the 5% cut, vendor sell price).
function ns.SellUnit(itemID)
  local p = ns.ScanPrice(itemID)
  local ah = p and math.floor(p * AH_CUT)
  local vendor = ns.VendorSellPrice(itemID)
  if vendor and vendor > 0 and (not ah or vendor > ah) then return vendor, "vendor" end
  return ah, ah and "AH" or nil
end

-- The planner context.
function ns.PlannerContext()
  return {
    recipesFor = ns.RecipesFor,
    yieldFor = function(recipeID, recipe) return ns.ExpectedYield(recipe, ns.CrafterFor(recipeID)) end,
    buyUnit = ns.BuyUnit,
    sellUnit = ns.SellUnit,
    castOf = ns.CastSeconds,
  }
end
