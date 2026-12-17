-- What you have: this character's bags (live) and bank (live when open, else last seen), plus
-- other characters from BagBrother/Bagnon or Syndicator when installed (opt-in). Builds the
-- inventory pool the planner allocates from. No frames here.
-- The BagBrother/Syndicator readers follow CrateShopper's Inventory.lua (42nd Design, MIT).
local _, ns = ...

local GetContainerNumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local GetContainerItemInfo = C_Container and C_Container.GetContainerItemInfo

-- ---------------------------------------------------------------------------------------------
-- Bag IDs (Forever uses the modern layout: bags 0-4 + reagent bag, bank -1 + bank tabs)
-- ---------------------------------------------------------------------------------------------
function ns.InventoryBagIDs()
  local ids = {}
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
  for i = 0, last do ids[#ids + 1] = i end
  return ids
end

function ns.BankBagIDs()
  local ids, seen = {}, {}
  local function add(id) if id and not seen[id] then seen[id] = true; ids[#ids + 1] = id end end
  add(Enum and Enum.BagIndex and Enum.BagIndex.Bank or -1)
  if Enum and Enum.BagIndex then
    for k, v in pairs(Enum.BagIndex) do
      if type(k) == "string" and k:find("^CharacterBankTab") then add(v) end
    end
    add(Enum.BagIndex.Reagentbank)
  end
  local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
  for i = first, first + (NUM_BANKBAGSLOTS or 7) - 1 do add(i) end
  local out = {}
  for _, id in ipairs(ids) do
    if (GetContainerNumSlots(id) or 0) > 0 then out[#out + 1] = id end
  end
  return out
end

-- Calls fn(bag, slot, itemID, count) for every item in the given bags.
function ns.EachSlot(bagIDs, fn)
  for _, bag in ipairs(bagIDs) do
    for slot = 1, GetContainerNumSlots(bag) or 0 do
      local info = GetContainerItemInfo and GetContainerItemInfo(bag, slot)
      if info then
        local id, count = ns.plain(info.itemID), ns.plain(info.stackCount)
        if id and count and fn(bag, slot, id, count, info) == false then return end
      end
    end
  end
end

-- Returns counts, bound: every item, and how many of those are soulbound (they can be crafted
-- with here, but not sold or mailed).
local function countBags(bagIDs)
  local counts, bound = {}, {}
  ns.EachSlot(bagIDs, function(_, _, id, count, info)
    counts[id] = (counts[id] or 0) + count
    if info.isBound then bound[id] = (bound[id] or 0) + count end
  end)
  return counts, bound
end

function ns.BagCounts() return countBags(ns.InventoryBagIDs()) end

-- Bags for Gather.Plan: counts, slots each item fills, and empty slots.
function ns.BagSpace()
  local counts, stacks, free = {}, {}, 0
  for _, bag in ipairs(ns.InventoryBagIDs()) do
    for slot = 1, GetContainerNumSlots(bag) or 0 do
      local info = GetContainerItemInfo and GetContainerItemInfo(bag, slot)
      local id, count = info and ns.plain(info.itemID), info and ns.plain(info.stackCount)
      if id and count then
        counts[id], stacks[id] = (counts[id] or 0) + count, (stacks[id] or 0) + 1
      elseif not info then
        free = free + 1
      end
    end
  end
  return counts, stacks, free
end

-- How many of an item fit in one bag slot (20 when the client hasn't loaded the item yet).
function ns.MaxStack(id)
  -- GetItemInfo's 8th return is the stack size. (C_Item.GetItemMaxStackSize takes an item
  -- location, not an ID, on Forever.)
  local info = C_Item and C_Item.GetItemInfo or GetItemInfo
  local n = info and select(8, info(id))
  if not n and C_Item and C_Item.GetItemMaxStackSizeByID then n = C_Item.GetItemMaxStackSizeByID(id) end
  n = ns.plain(n)
  return (n and n > 0) and n or 20
end

-- This character's steps as Gather.Plan wants them: reagents per craft, plus tools not carried.
function ns.GatherSteps(model)
  local list = {}
  for _, step in ipairs(model and model.steps or {}) do
    if step.mine then
      local per, fixed = {}, {}
      for _, r in ipairs(step.recipe.reagents or {}) do per[r[1]] = (per[r[1]] or 0) + r[2] end
      for _, name in ipairs(step.recipe.tools or {}) do
        local id = ns.ToolItemID and ns.ToolItemID(name)
        if id and not ns.HasTool(id) then fixed[id] = 1 end
      end
      list[#list + 1] = { name = step.recipe.name or "?", crafts = step.crafts, perCraft = per, fixed = fixed }
    end
  end
  return list
end

-- The bank is only readable while it's open; remember what was in it.
local bankOpen = false
local function snapshotBank()
  if not bankOpen then return end
  ns.char.bank, ns.char.bankBound = countBags(ns.BankBagIDs())
  ns.char.bankSeen = time()
end
ns.On("BANKFRAME_OPENED", function() bankOpen = true; snapshotBank(); ns.Fire("SUB_INVENTORY_CHANGED") end)
ns.On("BANKFRAME_CLOSED", function() snapshotBank(); bankOpen = false; ns.Fire("SUB_INVENTORY_CHANGED") end)
ns.On("PLAYERBANKSLOTS_CHANGED", function() snapshotBank() end)
function ns.BankIsOpen() return bankOpen end

function ns.BankCounts()
  if bankOpen then snapshotBank() end
  return ns.char.bank or {}, ns.char.bankBound or {}
end

-- Items whose bag count can change the model or a view: everything the plans' trees use, the
-- tools their steps need, and the items on Lists.
function ns.WatchedItems(model)
  local ids = {}
  for id in pairs(model and model.wanted or {}) do ids[id] = true end
  for _, step in ipairs(model and model.steps or {}) do
    for _, name in ipairs(step.recipe.tools or {}) do
      local id = ns.ToolItemID and ns.ToolItemID(name)
      if id then ids[id] = true end
    end
  end
  for _, list in ipairs(ns.db and ns.db.lists or {}) do
    for _, item in ipairs(list.items or {}) do ids[item.itemID] = true end
  end
  return ids
end

-- Did the bag count of a watched item change since the model was built?
local function watchedChanged()
  local m = ns.model
  if not (m and m.bags) then return true end
  local now = ns.BagCounts()
  for id in pairs(ns.WatchedItems(m)) do
    if (now[id] or 0) ~= (m.bags[id] or 0) then return true end
  end
  return false
end

-- Bag changes come in bursts: act once they've been quiet for 0.3 s (1 s at most). Loot no plan
-- or list uses changes nothing, so it doesn't recalculate. SUB_BAGS_SETTLED fires either way.
-- At the bank, the mailbox or a vendor every change counts: free slots decide the errands there.
local bagsSettled = ns.Debounce(0.3, 1, function()
  if bankOpen then snapshotBank() end
  local errand = bankOpen or (ns.MailIsOpen and ns.MailIsOpen()) or (MerchantFrame and MerchantFrame:IsShown())
  if errand or watchedChanged() then ns.Fire("SUB_INVENTORY_CHANGED") end
  ns.Fire("SUB_BAGS_SETTLED")
end)
ns.On("BAG_UPDATE_DELAYED", bagsSettled)

-- ---------------------------------------------------------------------------------------------
-- Other characters
-- ---------------------------------------------------------------------------------------------
local BAGBROTHER_HOSTS = { "Bagnon", "Bagnonium", "Combuctor", "BagBrother" }

function ns.FindBagBrother()
  for _, name in ipairs(BAGBROTHER_HOSTS) do
    local bb = _G[name]
    if type(bb) == "table" and type(bb.Owners) == "table" and type(bb.Owners.Iterate) == "function"
      and bb.player ~= nil and type(bb.InventoryBags) == "table" and type(bb.BankBags) == "table" then
      return bb, name
    end
  end
end

-- BagBrother stores "itemID" or "itemID:link fields;count" per slot.
local function tally(counts, bag, wanted)
  local list = type(bag) == "table" and (bag.items or bag)
  if type(list) ~= "table" then return end
  for slot, data in pairs(list) do
    if tonumber(slot) then
      local id = tonumber(data) or (type(data) == "string" and tonumber(data:match("^(%d+)")))
      if id and wanted[id] then
        local count = type(data) == "string" and tonumber(data:match(";(%d+)$")) or 1
        counts[id] = (counts[id] or 0) + count
      end
    end
  end
end

-- Returns { [itemID] = { {owner=, n=}, ... } } for characters other than this one.
local function altsFromBagBrother(wanted)
  local bb, result = ns.FindBagBrother(), {}
  for _, owner in bb.Owners:Iterate() do
    if not owner.isguild and owner ~= bb.player then
      local cache, counts = owner.cache or {}, {}
      for _, b in ipairs(bb.InventoryBags) do tally(counts, cache[b], wanted) end
      for _, b in ipairs(bb.BankBags) do tally(counts, cache[b], wanted) end
      tally(counts, cache.mail, wanted)
      for id, n in pairs(counts) do
        result[id] = result[id] or {}
        table.insert(result[id], { owner = owner.name, n = n })
      end
    end
  end
  return result
end

local function altsFromSyndicator(wanted)
  local api, result = Syndicator.API, {}
  -- Syndicator's own key for this character ("Name-Realm"); else match on the name.
  local meKey = type(api.GetCurrentCharacter) == "function" and api.GetCurrentCharacter() or nil
  local myName, myFirst = ns.PlayerName(), (UnitName("player"))
  local function isMe(c)
    if meKey then return (tostring(c.character) .. "-" .. tostring(c.realmNormalized or "")) == meKey end
    return c.character == myName or c.character == myFirst
  end
  for id in pairs(wanted) do
    local ok, info = pcall(api.GetInventoryInfoByItemID, id, false, false)
    if ok and type(info) == "table" then
      for _, c in ipairs(info.characters or {}) do
        if not isMe(c) then
          local n = (c.bags or 0) + (c.bank or 0) + (c.mail or 0)
          if n > 0 then
            result[id] = result[id] or {}
            table.insert(result[id], { owner = c.character, n = n })
          end
        end
      end
    end
  end
  return result
end

function ns.AltSourceName()
  if ns.FindBagBrother() then return "BagBrother" end
  if type(Syndicator) == "table" and type(Syndicator.API) == "table"
    and type(Syndicator.API.GetInventoryInfoByItemID) == "function" then return "Syndicator" end
end

function ns.AltCounts(wanted)
  local src = ns.AltSourceName()
  local ok, result
  if src == "BagBrother" then ok, result = pcall(altsFromBagBrother, wanted)
  elseif src == "Syndicator" then ok, result = pcall(altsFromSyndicator, wanted) end
  if ok and type(result) == "table" then return result end
  return {}
end

-- ---------------------------------------------------------------------------------------------
-- The planner's pool: { [itemID] = { bags=, bank=, bound=, alts={ {owner, n} } } } for wanted
-- items. bound is how many of bags+bank are soulbound (still fine as materials here).
-- ---------------------------------------------------------------------------------------------
-- The charKey of one of your characters named `name` (as BagBrother or Syndicator give it:
-- "Name" or "Name-Realm"), or nil.
function ns.CharKeyByName(name)
  if type(name) ~= "string" then return end
  local first = name:match("^([^%-%s]+)")
  first = first and first:lower()
  for key, c in pairs(ns.db.characters) do
    if c.name == name then return key end
  end
  for key, c in pairs(ns.db.characters) do
    local cf = type(c.name) == "string" and c.name:match("^(%S+)")
    if cf and first and cf:lower() == first then return key end
  end
end

-- withAlts: count other characters' items (default: the useAltInventory setting).
function ns.BuildPool(wanted, withAlts)
  if withAlts == nil then withAlts = ns.settings.useAltInventory end
  local bags, bagsBound = ns.BagCounts()
  local bank, bankBound = ns.BankCounts()
  local mail = ns.MailCounts and ns.MailCounts(true) or {}
  local incoming = ns.IncomingCounts and ns.IncomingCounts() or {}
  local alts = withAlts and ns.AltCounts(wanted) or {}
  -- mail you've sent your other characters, not yet seen by them
  local sent = ns.AltIncomingCounts and ns.AltIncomingCounts() or {}
  local pool = {}
  for id in pairs(wanted) do
    local entry = { bags = bags[id] or 0, mail = mail[id] or 0, incoming = incoming[id] or 0,
      bank = bank[id] or 0, bound = (bagsBound[id] or 0) + (bankBound[id] or 0), alts = {} }
    local byKey = {}
    for _, a in ipairs(alts[id] or {}) do
      local owner = ns.CharKeyByName(a.owner) or a.owner
      local e = { owner = owner, n = a.n }
      byKey[owner] = e
      entry.alts[#entry.alts + 1] = e
    end
    for key, counts in pairs(sent) do
      local n = counts[id]
      if n and n > 0 then
        -- an inventory add-on may already count it in their mailbox: don't count it twice
        local e = byKey[key]
        if e then e.n = math.max(e.n, n)
        else entry.alts[#entry.alts + 1] = { owner = key, n = n } end
      end
    end
    pool[id] = entry
  end
  return pool
end
