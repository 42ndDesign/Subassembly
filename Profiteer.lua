-- Forever Profiteer: a price source, a shopping list target and a window to dock beside.
-- It has no API of its own for other add-ons (only stand-ins for Auctionator's and TSM's price
-- calls, off by default), so this calls its namespace, which any of its updates can change. All
-- of that stays in this file: every function is looked for before it's used and every call is
-- protected, so a change over there turns a feature off here instead of raising errors.
local _, ns = ...

-- One of its modules when it has every function named, or nil.
local function module(name, ...)
  local fp = ForeverProfiteer
  if type(fp) ~= "table" or type(fp.db) ~= "table" then return nil end -- db: set once it has loaded
  local m = fp[name]
  if type(m) ~= "table" then return nil end
  for i = 1, select("#", ...) do
    if type(m[select(i, ...)]) ~= "function" then return nil end
  end
  return m
end

-- ---------------------------------------------------------------------------------------------
-- Prices: the newest of its own scan, its desktop app's hourly prices and Auctionator's scan
-- ---------------------------------------------------------------------------------------------
-- Copper and age in seconds. An item sold out since keeps its last price, as with Auctionator;
-- the age says how old it is.
local function current(itemID)
  local market = module("Market", "Current")
  if not market then return nil end
  local ok, price, _, age = pcall(market.Current, itemID, false) -- false: not the Blackwater AH
  if ok and type(price) == "number" and price > 0 then return price, age end
end

ns.PriceProviders.Profiteer = {
  Available = function() return module("Market", "Current") ~= nil end,
  Price = function(itemID) return (current(itemID)) end,
  Age = function(itemID)
    local _, age = current(itemID)
    return type(age) == "number" and age / 86400 or nil
  end,
}

ns.On("SUB_LOGIN", function()
  local fp = ForeverProfiteer
  if type(fp) == "table" and type(fp.On) == "function" then
    pcall(fp.On, fp, "SCAN_DONE", function() ns.Invalidate() end)
  end
end)

-- ---------------------------------------------------------------------------------------------
-- Shopping list
-- ---------------------------------------------------------------------------------------------
local function buyList()
  return module("BuyList", "Lists", "Current", "Select", "NewList", "Clear", "Add")
end

function ns.HasProfiteerLists() return buyList() ~= nil end

-- Replaces its list called `name` with rows = { { itemID, qty } } and leaves that list selected.
-- Returns true, or false and why not.
function ns.SendProfiteerList(name, rows)
  local lists = buyList()
  if not lists then return false, "its shopping lists weren't found" end
  local ok, err = pcall(function()
    local at
    for i, l in ipairs(lists:Lists()) do if l.name == name then at = i break end end
    if at then lists:Select(at) else lists:NewList(name) end
    -- Clear empties whichever list is selected: be sure it's ours, not one the player made
    if lists:Current().name ~= name then error("its list couldn't be selected", 0) end
    lists:Clear()
    for _, row in ipairs(rows) do lists:Add(row.itemID, row.qty, nil, true) end -- true: no chat line each
  end)
  if ok then return true end
  return false, tostring(err)
end

-- Searches the selected list in its own window. False when its AH side isn't open.
function ns.SearchProfiteerList()
  local lists, scan = module("BuyList", "SearchAll"), module("Scan")
  if not (lists and scan and scan.open) then return false end
  return (pcall(lists.SearchAll, lists))
end

-- ---------------------------------------------------------------------------------------------
-- Buy quantity
-- ---------------------------------------------------------------------------------------------
-- Searching a list there passes the items without their quantities, and its Buy box starts at 1 (or
-- at everything at that price). Auctionator starts at the list's quantity, so for a search of our
-- list this puts that in the box. It only fills the box in: the player still presses Buy.
local panel        -- its Buy panel, once seen
local filledFor    -- the row (a price tier) the box was last filled in for
local filledWith   -- and the number put there; nil when it was left alone

-- How many of an item our list still needs, when that list is what was searched; or nil. Known by
-- its name, not by having sent it this session: it stays in Profiteer's saved data across a reload.
local function needed(itemID)
  local lists, search = module("BuyList", "Current", "Need"), module("AHSearch")
  local name = ns.SHOPPING_LIST_NAME
  if not (name and lists and search and search.listIds) then return nil end
  if search.queryLabel ~= '"' .. name .. '"' or lists:Current().name ~= name then return nil end
  for _, e in ipairs(lists:Current().items) do
    if e.id == itemID and not e.vendor then return (lists:Need(e)) end
  end
end

-- No more than is listed, and than its own buy limits (gold, bag space) allow.
local function affordable(itemID, qty)
  local search = module("AHSearch", "CommodityCost")
  if not search then return nil end
  local total, listed = search.CommodityCost(itemID, qty)
  if not total or listed < 1 then return nil end
  qty = math.min(qty, listed)
  if type(search.LimitQty) == "function" then
    qty = search.LimitQty(itemID, qty, { { each = total / listed, qty = listed } })
  end
  return math.max(1, qty)
end

local function fillQuantity()
  local detail, row = panel:GetParent(), panel.row
  local box = detail and detail.buyQty
  -- buyFor differs from the row's key while price tiers are marked: that number is the player's
  if not box or not row or not row.key or detail.buyFor ~= row.key then return end
  local want = needed(row.itemID)
  local qty = want and want > 0 and affordable(row.itemID, want) or nil
  if filledFor ~= row.key then
    filledFor, filledWith = row.key, qty
  else
    -- same row: follow the list as items are bought, unless the player typed another number
    if not filledWith or tonumber(box:GetText()) ~= filledWith then return end
    if not qty and want and want > 0 then return end -- its listings are loading again
    qty = qty or 1
    if qty == filledWith then return end
    filledWith = qty
  end
  if qty then box:SetText(tostring(qty)) end
end

-- ---------------------------------------------------------------------------------------------
-- Its window
-- ---------------------------------------------------------------------------------------------
-- Its main window while it's open, or nil. At the AH it stands in for Blizzard's, which it moves far
-- off the screen without closing.
function ns.ProfiteerWindow()
  local f = ForeverProfiteerFrame
  if type(f) == "table" and f.IsShown and f:IsShown() then return f end
end

local watched
local function watchWindow()
  local f = ForeverProfiteerFrame
  if watched or type(f) ~= "table" then return end
  watched = true
  for _, script in ipairs({ "OnShow", "OnHide", "OnDragStop", "OnSizeChanged" }) do
    f:HookScript(script, function() ns.Dock() end)
  end
end

ns.On("SUB_LOGIN", function()
  local window = module("MainWindow", "Create")
  if window then hooksecurefunc(window, "Create", watchWindow) end -- it's built when first opened
  watchWindow()
  -- FitNote is the last step each time the Buy panel is drawn, and is handed that panel
  if module("MainWindow", "FitNote") then
    hooksecurefunc(ForeverProfiteer.MainWindow, "FitNote", function(p)
      if type(p) ~= "table" or not p.row then return end
      panel = p
      pcall(fillQuantity)
    end)
    if type(ForeverProfiteer.On) == "function" then
      pcall(ForeverProfiteer.On, ForeverProfiteer, "BUYLIST_CHANGED", function() if panel then pcall(fillQuantity) end end)
    end
  end
end)
