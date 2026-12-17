-- Small helpers: money text, Forever secret-value guards, item names/icons, character keys.
-- No frames here.
local _, ns = ...
ns = ns or {}

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemIcon = (C_Item and C_Item.GetItemIconByID) or GetItemIcon

-- Forever marks some values (item counts, tooltip text) as secret: they can't be compared or
-- used in arithmetic by addons. plain(v) returns v, or nil when it's secret.
local isSecret = issecretvalue or function() return false end
function ns.plain(v)
  if v ~= nil and isSecret(v) then return nil end
  return v
end

-- 12345 -> "1g 23s 45c" (coloured), negative values keep their sign. nil -> "?"
local GOLD, SILVER, COPPER = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
function ns.Money(copper, plainText)
  if copper == nil then return "|cff888888?|r" end
  local sign = copper < 0 and "-" or ""
  copper = math.floor(math.abs(copper) + 0.5)
  local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
  local gs, ss, cs = GOLD, SILVER, COPPER
  if plainText then gs, ss, cs = "g", "s", "c" end
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. gs end
  if s > 0 or (g > 0 and c > 0) then parts[#parts + 1] = s .. ss end
  if c > 0 or #parts == 0 then parts[#parts + 1] = c .. cs end
  return sign .. table.concat(parts, " ")
end

-- Green for gains, red for losses.
function ns.SignedMoney(copper)
  if copper == nil then return ns.Money(nil) end
  if copper > 0 then return "|cff40ff40+" .. ns.Money(copper, true) .. "|r" end
  if copper < 0 then return "|cffff5050" .. ns.Money(copper, true) .. "|r" end
  return "|cffaaaaaa0c|r"
end

-- Seconds as a clock: 25 -> "0:25", 310 -> "5:10", 3725 -> "1:02:05". nil -> "?" (grey unless
-- plainText).
function ns.Duration(sec, plainText)
  if sec == nil then return plainText and "?" or "|cff888888?|r" end
  sec = math.floor(sec + 0.5)
  local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
  if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
  return ("%d:%02d"):format(m, s)
end

-- Copper per hour as whole gold: "487 g/hr" (short: "487g/h"), gold coloured, red when
-- negative. nil -> "? g/hr".
function ns.GoldPerHour(copperPerHour, plainText, short)
  local unit = short and "g/h" or " g/hr"
  if copperPerHour == nil then return (plainText and "?" or "|cff888888?|r") .. unit end
  local g = copperPerHour >= 0 and math.floor(copperPerHour / 10000 + 0.5) or -math.floor(-copperPerHour / 10000 + 0.5)
  if g == 0 then g = 0 end -- no "-0" on Lua 5.1
  local text = g .. unit
  if plainText then return text end
  return (g < 0 and "|cffff5050" or "|cffffd100") .. text .. "|r"
end

-- Item name and icon; requests the item from the server when it isn't cached yet and fires
-- SUB_ITEM_LOADED when it arrives so the UI can redraw.
local pending = {}
function ns.ItemName(itemID)
  local name = GetItemInfo and GetItemInfo(itemID)
  if name then return name end
  if not pending[itemID] and C_Item and C_Item.RequestLoadItemDataByID then
    pending[itemID] = true
    C_Item.RequestLoadItemDataByID(itemID)
  end
  return "item:" .. itemID
end

function ns.ItemIcon(itemID)
  return (GetItemIcon and GetItemIcon(itemID)) or 134400 -- question mark
end

function ns.ItemLink(itemID)
  local _, link = GetItemInfo(itemID)
  return link
end

-- Vendor sell price (11th return of GetItemInfo).
function ns.VendorSellPrice(itemID)
  local sell = select(11, GetItemInfo(itemID))
  return ns.plain(sell)
end

-- Returns trigger(), which runs fn once things go quiet: `quiet` seconds after the last trigger,
-- but no later than `longest` seconds after the first one of the burst, so a long burst can't
-- hold it off for ever. Also returns cancel(), which drops a pending run. (Plain functions:
-- C_Timer.After and event handlers take them.)
function ns.Debounce(quiet, longest, fn)
  local first, gen = nil, 0
  local function trigger()
    local now = GetTime()
    first = first or now
    gen = gen + 1
    local mine = gen
    C_Timer.After(math.max(0, math.min(quiet, first + longest - now)), function()
      if mine ~= gen then return end -- a later trigger moved the run
      first = nil
      fn()
    end)
  end
  local function cancel() gen = gen + 1; first = nil end
  return trigger, cancel
end

if ns.On then
    -- names arrive in bursts: one redraw per burst
  local queued = false
  ns.On("GET_ITEM_INFO_RECEIVED", function(itemID)
    if itemID and pending[itemID] then
      pending[itemID] = nil
      if not queued then
        queued = true
        C_Timer.After(0.5, function() queued = false; ns.Fire("SUB_ITEM_LOADED") end)
      end
    end
  end)
end

-- GetRealmName() is "" on Forever (build 71037+), so characters are keyed by GUID.
function ns.CharKey()
  return UnitGUID("player")
end

function ns.PlayerName()
  local name, surname = UnitName("player")
  if surname and surname ~= "" then
    return name .. (CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
  end
  return name or "?"
end

function ns.CharName(charKey)
  local c = ns.db and ns.db.characters[charKey]
  -- an alt only an inventory add-on knows is keyed by its name
  return c and c.name or (type(charKey) == "string" and not charKey:find("^Player%-") and charKey) or "?"
end

-- "an Anvil", "a Blacksmith Hammer".
function ns.Article(name)
  name = tostring(name or "?")
  return (name:match("^[AEIOUaeiou]") and "an " or "a ") .. name
end

-- Count of a table's keys.
function ns.Count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

return ns
