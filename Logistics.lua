-- Getting materials where crafting needs them: the bank grab, vendor buying, the shopping
-- list (to Auctionator or Forever Profiteer) and live quotes for it. No frames here.
local _, ns = ...

local CALLER = "Subassembly"
local LIST_NAME = "Subassembly"
ns.SHOPPING_LIST_NAME = LIST_NAME -- Profiteer.lua knows our list there by it, after a reload too

local PickupContainerItem = C_Container and C_Container.PickupContainerItem or PickupContainerItem
local SplitContainerItem = C_Container and C_Container.SplitContainerItem or SplitContainerItem
local GetContainerItemInfo = C_Container and C_Container.GetContainerItemInfo
local GetContainerNumSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots

-- ---------------------------------------------------------------------------------------------
-- Shopping list, to Auctionator or Forever Profiteer
-- ---------------------------------------------------------------------------------------------
local function auctionator()
  local api = type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1
  if type(api) == "table" and type(api.CreateShoppingList) == "function"
    and type(api.ConvertToSearchString) == "function" then return api end
end

-- Where the shopping list goes: "Auctionator", "Profiteer" or nil. With both installed, the one
-- that comes first in the price source order.
function ns.ListTarget()
  for _, name in ipairs(ns.settings.priceSources) do
    if name == "Auctionator" and auctionator() then return name end
    if name == "Profiteer" and ns.HasProfiteerLists() then return name end
  end
end

local function atAuctionHouse()
  return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown()
end

local function exportToProfiteer()
  local rows = ns.model.ahRows
  if #rows == 0 then ns.Print("nothing to buy at the AH.") return end
  local ok, err = ns.SendProfiteerList(LIST_NAME, rows)
  if not ok then ns.Print("Profiteer didn't take the list: " .. err) return end
  local searched = atAuctionHouse() and ns.SearchProfiteerList()
  ns.Print(("shopping list \"%s\" sent to Profiteer (%d items)%s"):format(LIST_NAME, #rows,
    searched and ", searching it now." or ". Open the Auction House and press Search all in Profiteer's shopping lists."))
end

-- Auctionator rejects ; ^ and " in search strings.
local function searchable(name)
  return type(name) == "string" and name ~= "" and not name:find("^item:") and not name:find('[;%^"]')
end

function ns.ExportShoppingList()
  local target = ns.ListTarget()
  if not target then
    ns.Print("sending the list needs Auctionator or Profiteer; use the Shopping tab's list to buy by hand.")
    return
  end
  if not ns.model then ns.Recalc() end
  if target == "Profiteer" then exportToProfiteer() return end
  local api = auctionator()
  if not api then return end
  local strings, terms, names, skipped = {}, {}, {}, 0
  for _, row in ipairs(ns.model.ahRows) do
    local name = ns.ItemName(row.itemID)
    local term = { searchString = name, isExact = true, quantity = row.qty }
    if searchable(name) then
      local ok, s = pcall(api.ConvertToSearchString, CALLER, term)
      if ok and s then
        strings[#strings + 1], terms[#terms + 1], names[#names + 1] = s, term, name
      else
        skipped = skipped + 1
      end
    else
      skipped = skipped + 1
    end
  end
  if #strings == 0 then
    ns.Print(skipped > 0 and "item names are still loading; try again in a moment." or "nothing to buy at the AH.")
    return
  end
  local ok, err = pcall(api.CreateShoppingList, CALLER, LIST_NAME, strings)
  if not ok then ns.Print("Auctionator refused the list: " .. tostring(err)) return end
  -- With the AH open, Auctionator's own search API switches to its Shopping tab and searches the
  -- list (as SkillUpForever's Search does). MultiSearchAdvanced keeps quantities; older versions
  -- only have MultiSearchExact.
  local searched = false
  if atAuctionHouse() then
    if api.MultiSearchAdvanced then searched = pcall(api.MultiSearchAdvanced, CALLER, terms)
    elseif api.MultiSearchExact then searched = pcall(api.MultiSearchExact, CALLER, names) end
  end
  ns.Print(("shopping list \"%s\" sent to Auctionator (%d items)%s%s"):format(LIST_NAME, #strings,
    skipped > 0 and (", " .. skipped .. " skipped while their names load") or "",
    searched and ", searching it now." or ". Open the Auction House and find it in Auctionator's Shopping tab."))
end

function ns.QuoteShoppingList()
  if not ns.model then ns.Recalc() end
  -- each item once, for as many as the trees use (the quantity it's priced for), at least the
  -- shopping quantity
  local items, at = {}, {}
  local total = ns.PriceQuantities(ns.model.plans, true)
  local function add(id, qty)
    qty = math.max(qty, total[id] or 0)
    if at[id] then at[id].qty = math.max(at[id].qty, qty) return end
    at[id] = { itemID = id, qty = qty }
    items[#items + 1] = at[id]
  end
  for _, row in ipairs(ns.model.ahRows) do add(row.itemID, row.qty) end
  -- also quote what you plan to make, so Buy vs Make compares real prices
  for _, step in ipairs(ns.model.steps) do
    local out = step.recipe.output
    if out then add(out, math.ceil(step.crafts * (step.recipe.yield or 1))) end
  end
  if #items == 0 then ns.Print("nothing to quote.") return end
  if ns.QuoteItems(items) then ns.Print(("quoting %d items..."):format(#items)) end
end

ns.On("SUB_QUOTES_DONE", function() ns.Print("live quotes updated.") end)

ns.On("AUCTION_HOUSE_SHOW", function()
  if ns.settings.autoQuote and ns.char and #ns.Plans() > 0 then
    C_Timer.After(1, function()
      if ns.model and (#ns.model.ahRows > 0 or #ns.model.steps > 0) then ns.QuoteShoppingList() end
    end)
  end
end)

-- ---------------------------------------------------------------------------------------------
-- Bank grab: planned materials from the bank into the bags, in craft order while they fit
-- (Gather.lua), topping up stacks you already carry before using an empty slot
-- ---------------------------------------------------------------------------------------------
local REAGENT_BAG = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
-- An empty bag slot itemID can go in (the reagent bag only takes crafting reagents), not one in
-- exclude ({ ["bag:slot"] = true }): bag, slot, or nil when the bags are full.
local function freeBagSlot(exclude, itemID)
  local reagentOK = C_Item and C_Item.IsCraftingReagentItem and itemID and C_Item.IsCraftingReagentItem(itemID)
  for _, bag in ipairs(ns.InventoryBagIDs()) do
    if bag == REAGENT_BAG and not reagentOK then bag = nil end
    for slot = 1, bag and GetContainerNumSlots(bag) or 0 do
      if not GetContainerItemInfo(bag, slot) and not (exclude and exclude[bag .. ":" .. slot]) then
        return bag, slot
      end
    end
  end
end

ns.FreeBagSlot = freeBagSlot -- Mail.lua splits partial stacks into one

-- A stack of itemID in the bags with room left: bag, slot, room.
local function partialStack(itemID)
  local max, bag, slot, room = ns.MaxStack(itemID)
  ns.EachSlot(ns.InventoryBagIDs(), function(b, s, id, count, info)
    if id == itemID and count < max and not info.isLocked then
      bag, slot, room = b, s, max - count
      return false
    end
  end)
  return bag, slot, room
end

function ns.BankGrabPlan()
  if not ns.model then ns.Recalc() end
  local bags, stacks, free = ns.BagSpace()
  return ns.Gather.Plan({ steps = ns.GatherSteps(ns.model), want = ns.model.alloc.grab, bags = bags,
    stacks = stacks, free = free, maxStack = ns.MaxStack })
end

local grabbing = false
function ns.GrabFromBank(quiet)
  if grabbing then return end
  if not ns.BankIsOpen() then if not quiet then ns.Print("open your bank first.") end return end
  if InCombatLockdown() then return end
  ns.Recalc()
  if not next(ns.model.alloc.grab) then if not quiet then ns.Print("nothing to take from the bank.") end return end
  local plan = ns.BankGrabPlan()
  local want = {}
  for id, n in pairs(plan.take) do want[id] = n end
  if not next(want) then
    ns.Print("your bags are nearly full: craft what you can first, then take the rest from the bank.")
    return
  end
  local note = ns.Gather.StopNote(plan, "in the bank")

  -- one move per tick: part or all of a bank stack onto a bag stack with room, or an empty slot
  local moves = {}
  ns.EachSlot(ns.BankBagIDs(), function(bag, slot, id, count)
    local need = want[id]
    if need and need > 0 then
      local n = math.min(count, need)
      moves[#moves + 1] = { bag = bag, slot = slot, id = id, n = n }
      want[id] = need - n
    end
  end)
  if #moves == 0 then if not quiet then ns.Print("those items aren't in the bank any more.") end return end

  grabbing = true
  ns.HoldRecalc(true)
  local i, moved, reserved, last = 1, 0, {}, nil
  local function finish(msg)
    grabbing = false
    ns.HoldRecalc(false)
    ClearCursor()
    ns.Print(msg)
    C_Timer.After(0.6, ns.Invalidate) -- after the last bag update
  end
  local function step()
    -- did the previous move land?
    if last then
      if GetContainerItemInfo(last.bag, last.slot) then moved = moved + 1 else ClearCursor() end
      last = nil
    end
    if i > #moves or not ns.BankIsOpen() then
      return finish(("took %d stack%s from the bank.%s"):format(moved, moved == 1 and "" or "s",
        note and (" " .. note) or ""))
    end
    local m = moves[i]
    local info = GetContainerItemInfo(m.bag, m.slot)
    if not info or ns.plain(info.itemID) ~= m.id then i = i + 1; C_Timer.After(0, step) return end
    if info.isLocked then C_Timer.After(0.2, step) return end
    local have = ns.plain(info.stackCount) or m.n
    local n = math.min(m.n, have)
    local bag, slot, room = partialStack(m.id)
    if bag then
      n = math.min(n, room)
    else
      bag, slot = freeBagSlot(reserved, m.id)
      if not bag then return finish("your bags are full; the rest stays in the bank.") end
      reserved[bag .. ":" .. slot] = true
    end
    ClearCursor()
    if n >= have then PickupContainerItem(m.bag, m.slot) else SplitContainerItem(m.bag, m.slot, n) end
    PickupContainerItem(bag, slot)
    last = { bag = bag, slot = slot }
    m.n = m.n - n
    if m.n <= 0 then i = i + 1 end
    C_Timer.After(0.3, step)
  end
  step()
end

-- ---------------------------------------------------------------------------------------------
-- Vendor buying: planned reagents this merchant sells (no key press needed)
-- ---------------------------------------------------------------------------------------------
-- Purchases land over several bag updates. Recalculation holds until the bags hold what was
-- bought (VENDOR_WAIT seconds at most), so the shopping list doesn't count half a purchase.
local VENDOR_WAIT = 3
local vendorHold -- { expect = { [itemID] = bag count once landed } } while purchases are landing

local function releaseVendorHold()
  if not vendorHold then return end
  vendorHold = nil
  ns.HoldRecalc(false, 0)
end

local function holdForPurchases(expect)
  if vendorHold then releaseVendorHold() end
  local hold = { expect = expect }
  vendorHold = hold
  ns.HoldRecalc(true)
  C_Timer.After(VENDOR_WAIT, function() if vendorHold == hold then releaseVendorHold() end end)
end

ns.On("SUB_BAGS_SETTLED", function()
  if not vendorHold then return end
  local bags = ns.BagCounts()
  for id, n in pairs(vendorHold.expect) do
    if (bags[id] or 0) < n then return end
  end
  releaseVendorHold()
end)

function ns.BuyFromVendor(quiet)
  if not MerchantFrame or not MerchantFrame:IsShown() then
    if not quiet then ns.Print("open a vendor first.") end
    return
  end
  local sells = ns.ScanMerchant()
  ns.Recalc()
  local before, expect = ns.BagCounts(), {}
  local bought, spent, money = 0, 0, GetMoney()
  for _, row in ipairs(ns.model.shopping) do
    local offer = sells[row.itemID]
    -- buy here when it's the planned source, or cheaper than the planned unit price
    if offer and (row.source == "vendor" or not row.unit or offer.unit <= row.unit) then
      -- BuyMerchantItem counts single items; vendors sell in whole bundles of offer.stack
      local count = math.ceil(row.qty / offer.stack) * offer.stack
      if offer.available and offer.available >= 0 then count = math.min(count, offer.available * offer.stack) end
      local maxStack = math.max(1, (GetMerchantItemMaxStack and GetMerchantItemMaxStack(offer.index)) or 1)
      maxStack = math.max(offer.stack, maxStack - maxStack % offer.stack)
      while count > 0 do
        local n = math.min(count, maxStack)
        local cost = offer.unit * n
        if money < cost then break end
        BuyMerchantItem(offer.index, n)
        count, bought, spent, money = count - n, bought + n, spent + cost, money - cost
        expect[row.itemID] = (expect[row.itemID] or before[row.itemID] or 0) + n
      end
    end
  end
  if bought > 0 then
    holdForPurchases(expect)
    ns.Print(("bought %d item%s from the vendor for %s."):format(bought, bought == 1 and "" or "s", ns.Money(spent)))
  elseif not quiet then
    ns.Print("this vendor sells nothing on your shopping list.")
  end
end

-- Opening the bank: auto-grab when that option is on (after Inventory.lua has read it).
ns.On("BANKFRAME_OPENED", function()
  if not ns.settings.bankAutoGrab then return end
  C_Timer.After(0.5, function()
    if ns.BankIsOpen() and not InCombatLockdown() then ns.GrabFromBank(true) end
  end)
end)

ns.On("MERCHANT_SHOW", function()
  C_Timer.After(0.3, function()
    ns.ScanMerchant() -- learn vendor prices every visit
    ns.Invalidate()
    if ns.settings.vendorAutoBuy then C_Timer.After(0.3, function() ns.BuyFromVendor(true) end) end
  end)
end)
