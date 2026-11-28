-- The mailbox: what's waiting for this character, and taking planned materials out of it.
--
-- Same approach as Bagnon/BagBrother: the inbox is only readable at a mailbox, so read it on
-- MAIL_INBOX_UPDATE and remember it; hook SendMail so mail to your own characters is known
-- before they log in. On top of that, AH purchases (which arrive by mail) are noted as
-- "on the way" until a mailbox shows them. No frames here.
local _, ns = ...

local ATTACH = ATTACHMENTS_MAX_RECEIVE or 12
local INCOMING_MAX_AGE = 2 * 3600 -- forget a purchase or send no mailbox has shown after this

local mailOpen = false
function ns.MailIsOpen() return mailOpen end

local function myRecord()
  local c = ns.db.characters[ns.CharKey()]
  if not c then
    c = { name = ns.PlayerName(), recipes = {}, profs = {} }
    ns.db.characters[ns.CharKey()] = c
  end
  return c
end

-- incoming = { { id=, n=, t=, from= }, ... } on a character's account-wide record, so an alt
-- can write to it.
local function addIncoming(rec, id, n, from)
  if not (rec and id and n and n > 0) then return end
  rec.incoming = rec.incoming or {}
  table.insert(rec.incoming, { id = id, n = n, t = time(), from = from })
end

local function pruneIncoming(rec)
  local list, now, keep = rec.incoming, time(), {}
  if not list then return end
  for _, e in ipairs(list) do
    if e.n > 0 and now - (e.t or 0) < INCOMING_MAX_AGE then keep[#keep + 1] = e end
  end
  rec.incoming = #keep > 0 and keep or nil
end

-- One letter's attachments: { {index=j, id=, count=} }, plus whether it's COD.
local function letter(i)
  local cod = select(6, GetInboxHeaderInfo(i))
  local items = {}
  for j = 1, ATTACH do
    local _, id, _, count = GetInboxItem(i, j)
    id = ns.plain(id)
    if not id and GetInboxItemLink then
      local link = GetInboxItemLink(i, j)
      id = link and tonumber(link:match("item:(%d+)"))
    end
    if id then items[#items + 1] = { index = j, id = id, count = ns.plain(count) or 1 } end
  end
  return items, (cod or 0) > 0
end

local function readInbox()
  local counts = {}
  for i = 1, GetInboxNumItems() do
    local items, cod = letter(i)
    if not cod then
      for _, a in ipairs(items) do counts[a.id] = (counts[a.id] or 0) + a.count end
    end
  end
  return counts
end

local function snapshot()
  if not mailOpen then return end
  local counts = readInbox()
  ns.char.inbox, ns.char.inboxSeen = counts, time()
  -- what has arrived is no longer on the way (partly arrived: the rest still is)
  local rec = myRecord()
  if rec.incoming then
    local left = {}
    for id, n in pairs(counts) do left[id] = n end
    for _, e in ipairs(rec.incoming) do
      local got = math.min(left[e.id] or 0, e.n)
      e.n, left[e.id] = e.n - got, (left[e.id] or 0) - got
    end
    pruneIncoming(rec)
  end
end

-- { [itemID] = n } in this character's mailbox (last look) plus what's on the way.
-- inboxOnly: just what a mailbox showed, i.e. what Take from mail can actually take.
function ns.MailCounts(inboxOnly)
  local counts = {}
  if mailOpen then ns.char.inbox = readInbox() end
  for id, n in pairs(ns.char.inbox or {}) do counts[id] = n end
  if not inboxOnly then
    local rec = myRecord()
    pruneIncoming(rec)
    for _, e in ipairs(rec.incoming or {}) do counts[e.id] = (counts[e.id] or 0) + e.n end
  end
  return counts
end

function ns.IncomingCounts()
  local rec, counts = myRecord(), {}
  pruneIncoming(rec)
  for _, e in ipairs(rec.incoming or {}) do counts[e.id] = (counts[e.id] or 0) + e.n end
  return counts
end

ns.On("MAIL_SHOW", function() mailOpen = true; ns.Fire("SUB_INVENTORY_CHANGED") end)
ns.On("MAIL_INBOX_UPDATE", function() snapshot(); ns.Fire("SUB_INVENTORY_CHANGED") end)
ns.On("MAIL_CLOSED", function() snapshot(); mailOpen = false; ns.Fire("SUB_INVENTORY_CHANGED") end)

-- ---------------------------------------------------------------------------------------------
-- Things on the way: AH purchases and mail sent to your own characters
-- ---------------------------------------------------------------------------------------------
local pendingCommodity, pendingBids = nil, {}

local function auctionItem(auctionID)
  if not (C_AuctionHouse and C_AuctionHouse.GetAuctionInfoByID) then return end
  local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
  if ok and type(info) == "table" and info.itemKey then
    return ns.plain(info.itemKey.itemID), ns.plain(info.quantity) or 1, ns.plain(info.buyoutAmount)
  end
end

local ahHooked = false
local function hookAH()
  if not C_AuctionHouse or ahHooked then return end
  ahHooked = true
  if C_AuctionHouse.StartCommoditiesPurchase then
    hooksecurefunc(C_AuctionHouse, "StartCommoditiesPurchase", function(itemID, quantity)
      pendingCommodity = { id = itemID, n = quantity }
    end)
  end
  if C_AuctionHouse.PlaceBid then
    hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, bid)
      local id, n, buyout = auctionItem(auctionID)
      -- only a buyout wins straight away; a bid may never arrive
      if id and buyout and bid and bid >= buyout then pendingBids[auctionID] = { id = id, n = n } end
    end)
  end
end
ns.On("AUCTION_HOUSE_SHOW", hookAH)
ns.On("SUB_LOGIN", hookAH)

ns.On("COMMODITY_PURCHASE_SUCCEEDED", function()
  if pendingCommodity then
    addIncoming(myRecord(), pendingCommodity.id, pendingCommodity.n, "Auction House")
    pendingCommodity = nil
    ns.Fire("SUB_INVENTORY_CHANGED")
  end
end)
ns.On("COMMODITY_PURCHASE_FAILED", function() pendingCommodity = nil end)
ns.On("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
  local p = pendingBids[auctionID]
  if p then
    pendingBids[auctionID] = nil
    addIncoming(myRecord(), p.id, p.n, "Auction House")
    ns.Fire("SUB_INVENTORY_CHANGED")
  end
end)

-- Like BagBrother: note the attachments on SendMail, credit them on MAIL_SEND_SUCCESS.
local pendingSend
local function realmID(key) return type(key) == "string" and key:match("^Player%-(%d+)%-") end
local function ownCharacter(recipient)
  local name = type(recipient) == "string" and strtrim(recipient):match("^([^%-]+)")
  if not name then return end
  name = name:lower()
  local myRealm = realmID(ns.CharKey())
  for key, c in pairs(ns.db.characters) do
    local first = type(c.name) == "string" and c.name:match("^(%S+)")
    if key ~= ns.CharKey() and first and first:lower() == name and realmID(key) == myRealm then return c end
  end
end
if SendMail then
  hooksecurefunc("SendMail", function(recipient)
    local rec = ownCharacter(recipient)
    pendingSend = nil
    if not rec then return end
    local items = {}
    for i = 1, ATTACH do
      local _, id, _, count = GetSendMailItem(i)
      id = ns.plain(id)
      if id then items[#items + 1] = { id = id, n = ns.plain(count) or 1 } end
    end
    pendingSend = { rec = rec, items = items }
  end)
end
ns.On("MAIL_SEND_SUCCESS", function()
  if not pendingSend then return end
  for _, it in ipairs(pendingSend.items) do addIncoming(pendingSend.rec, it.id, it.n, ns.PlayerName()) end
  pendingSend = nil
end)
ns.On("MAIL_FAILED", function() pendingSend = nil end)

-- ---------------------------------------------------------------------------------------------
-- Take from mail: planned materials only, one attachment at a time, never COD or money
-- ---------------------------------------------------------------------------------------------
local function freeSlots()
  local n = 0
  for _, bag in ipairs(ns.InventoryBagIDs()) do
    local free = C_Container and C_Container.GetContainerNumFreeSlots and C_Container.GetContainerNumFreeSlots(bag)
      or (GetContainerNumFreeSlots and GetContainerNumFreeSlots(bag))
    n = n + (ns.plain(free) or 0)
  end
  return n
end

local taking = false
function ns.TakeFromMail(quiet)
  if taking then return end
  if not mailOpen then if not quiet then ns.Print("open a mailbox first.") end return end
  if InCombatLockdown() then return end
  ns.Recalc()
  local want = {}
  for id, n in pairs(ns.model.alloc.collect or {}) do want[id] = n end
  if not next(want) then if not quiet then ns.Print("nothing planned is in the mail.") end return end

  taking = true
  ns.HoldRecalc(true)
  local took, tries = 0, 0
  local function finish(msg)
    taking = false
    ns.HoldRecalc(false)
    if took > 0 or not quiet then
      ns.Print(msg or ("took %d item%s from the mail."):format(took, took == 1 and "" or "s"))
    end
    C_Timer.After(0.6, ns.Invalidate) -- after the last bag update
  end
  local function step()
    if not mailOpen then return finish() end
    -- find the next wanted attachment; indexes shift as emptied letters disappear, so rescan
    local found
    for i = 1, GetInboxNumItems() do
      local items, cod = letter(i)
      if not cod then
        for _, a in ipairs(items) do
          if (want[a.id] or 0) > 0 then found = { i = i, a = a } break end
        end
      end
      if found then break end
    end
    if not found then return finish() end
    if freeSlots() == 0 then
      return finish(("your bags are full; took %d item%s, the rest stays in the mail."):format(took, took == 1 and "" or "s"))
    end
    local before = select(4, GetInboxItem(found.i, found.a.index))
    TakeInboxItem(found.i, found.a.index)
    -- wait for it to leave the letter (the server is slow and errors if rushed)
    local function check()
      local _, id = GetInboxItem(found.i, found.a.index)
      if ns.plain(id) == found.a.id and select(4, GetInboxItem(found.i, found.a.index)) == before and tries < 10 then
        tries = tries + 1
        C_Timer.After(0.2, check)
        return
      end
      tries = 0
      want[found.a.id] = want[found.a.id] - found.a.count
      took = took + found.a.count
      C_Timer.After(0.5, step)
    end
    C_Timer.After(0.3, check)
  end
  step()
end

-- Opening the mailbox: auto-take when that option is on.
ns.On("MAIL_SHOW", function()
  C_Timer.After(0.5, function()
    if not mailOpen then return end
    snapshot()
    ns.Invalidate()
    if ns.settings.mailAutoTake then C_Timer.After(0.3, function() ns.TakeFromMail(true) end) end
  end)
end)
