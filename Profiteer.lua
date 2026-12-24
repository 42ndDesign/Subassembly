-- Forever Profiteer: a price source and a shopping list target. No frames here.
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
