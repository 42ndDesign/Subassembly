-- The mailbox: what's waiting for this character, taking planned materials out of it, and
-- sending your alts what they craft with.
--
-- Same approach as Bagnon/BagBrother: the inbox is only readable at a mailbox, so read it on
-- MAIL_INBOX_UPDATE and remember it; hook SendMail so mail to your own characters is known
-- before they log in. On top of that, AH purchases (which arrive by mail) are noted as
-- "on the way" until a mailbox shows them. No frames here.
local _, ns = ...

local ATTACH = ATTACHMENTS_MAX_RECEIVE or 12
local INCOMING_MAX_AGE = 2 * 3600 -- forget a purchase no mailbox has shown after this
local SENT_MAX_AGE = 30 * 86400   -- mail to your own characters: kept as long as the game keeps mail

local mailOpen = false
-- MAIL_SHOW and MAIL_CLOSED, checked against the mail window: if MAIL_CLOSED is ever missed,
-- the flag alone would say you're at a mailbox anywhere (and Send mail would wait forever).
local function isOpen()
  if mailOpen and MailFrame and not MailFrame:IsShown() then mailOpen = false end
  return mailOpen
end
function ns.MailIsOpen() return isOpen() end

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
    -- AH mail arrives within the hour; mail to your own characters waits until they log in
    local maxAge = e.from == "Auction House" and INCOMING_MAX_AGE or SENT_MAX_AGE
    if e.n > 0 and now - (e.t or 0) < maxAge then keep[#keep + 1] = e end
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
  if isOpen() then ns.char.inbox = readInbox() end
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

-- { [charKey] = { [itemID] = n } }: what's on its way to your other characters.
function ns.AltIncomingCounts()
  local out = {}
  for key, rec in pairs(ns.db.characters) do
    if key ~= ns.CharKey() and rec.incoming then
      pruneIncoming(rec)
      for _, e in ipairs(rec.incoming or {}) do
        out[key] = out[key] or {}
        out[key][e.id] = (out[key][e.id] or 0) + e.n
      end
    end
  end
  return out
end

ns.On("MAIL_SHOW", function() mailOpen = true; ns.Fire("SUB_INVENTORY_CHANGED") end)
ns.On("MAIL_INBOX_UPDATE", function() snapshot(); ns.Fire("SUB_INVENTORY_CHANGED") end)
ns.On("MAIL_CLOSED", snapshot)

-- ---------------------------------------------------------------------------------------------
-- Things on the way: AH purchases and mail sent to your own characters
-- ---------------------------------------------------------------------------------------------
local pendingCommodity, pendingBids = nil, {}

local function auctionItem(auctionID)
  if not (C_AuctionHouse and C_AuctionHouse.GetAuctionInfoByID) then return end
  local ok, info = pcall(C_AuctionHouse.GetAuctionInfoByID, auctionID)
  if ok and type(info) == "table" and info.itemKey then
    -- quantity: not in the retail AuctionInfo annotations; read defensively, 1 when absent.
    ---@diagnostic disable-next-line: undefined-field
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
-- recipient: "First Last" (Forever's surnames), or just "First", with an optional "-Realm".
local function ownCharacter(recipient)
  local name = type(recipient) == "string" and strtrim(recipient):match("^([^%-]+)")
  if not name then return end
  name = strtrim(name):lower()
  local myRealm = realmID(ns.CharKey())
  local byFirst
  for key, c in pairs(ns.db.characters) do
    if key ~= ns.CharKey() and type(c.name) == "string" and realmID(key) == myRealm then
      if c.name:lower() == name then return c end
      local first = c.name:match("^(%S+)")
      if first and first:lower() == name then byFirst = byFirst or c end
    end
  end
  return byFirst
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
local sendWaiter -- Send to alts waits on the result of each letter
ns.On("MAIL_SEND_SUCCESS", function()
  if pendingSend then
    for _, it in ipairs(pendingSend.items) do addIncoming(pendingSend.rec, it.id, it.n, ns.PlayerName()) end
    pendingSend = nil
    ns.Fire("SUB_INVENTORY_CHANGED") -- the alt now has it: stop asking to send it
  end
  if sendWaiter then local f = sendWaiter; sendWaiter = nil; f(true) end
end)
ns.On("MAIL_FAILED", function()
  pendingSend = nil
  if sendWaiter then local f = sendWaiter; sendWaiter = nil; f(false) end
end)
-- Its own handler, so a failed snapshot can't leave the mailbox "open". A letter still waiting
-- for its answer won't get one now. The mail window hiding counts too, in case MAIL_CLOSED is missed.
local function closed()
  if not mailOpen and not sendWaiter then return end
  mailOpen = false
  if sendWaiter then local f = sendWaiter; sendWaiter = nil; f(false, "closed") end
  ns.Fire("SUB_INVENTORY_CHANGED")
end
ns.On("MAIL_CLOSED", closed)
if MailFrame then MailFrame:HookScript("OnHide", closed) end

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

-- What to take now: planned attachments in craft order, while they fit (Gather.lua). Only
-- readable at a mailbox.
function ns.MailTakePlan()
  if not isOpen() then return end
  if not ns.model then ns.Recalc() end
  local chunks = {}
  for i = 1, GetInboxNumItems() do
    local items, cod = letter(i)
    if not cod then
      for _, a in ipairs(items) do
        chunks[a.id] = chunks[a.id] or {}
        table.insert(chunks[a.id], a.count)
      end
    end
  end
  local bags, stacks, free = ns.BagSpace()
  return ns.Gather.Plan({ steps = ns.GatherSteps(ns.model), want = ns.model.alloc.collect, bags = bags,
    stacks = stacks, free = free, maxStack = ns.MaxStack, chunks = chunks })
end

local taking = false
-- done (optional) runs when it has finished, whatever happened.
function ns.TakeFromMail(quiet, done)
  local function bail(msg)
    if msg and not quiet then ns.Print(msg) end
    if done then done() end
  end
  if taking then return end
  if not isOpen() then return bail("open a mailbox first.") end
  if InCombatLockdown() then return bail() end
  ns.Recalc()
  if not next(ns.model.alloc.collect or {}) then return bail("nothing planned is in the mail.") end
  local plan = ns.MailTakePlan() ---@type table nil only when the mailbox is closed, checked above
  local want = plan.take
  if not next(want) then
    return bail("your bags are nearly full: craft what you can first, then take the rest from the mail.")
  end
  local note = ns.Gather.StopNote(plan, "in the mail")

  taking = true
  ns.HoldRecalc(true)
  local took, tries = 0, 0
  local function finish(msg)
    taking = false
    ns.HoldRecalc(false)
    if took > 0 or not quiet then
      ns.Print(msg or ("took %d item%s from the mail.%s"):format(took, took == 1 and "" or "s",
        note and (" " .. note) or ""))
    end
    C_Timer.After(0.6, ns.Invalidate) -- after the last bag update
    if done then C_Timer.After(0.7, done) end
  end
  local function step()
    if not isOpen() then return finish() end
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

-- ---------------------------------------------------------------------------------------------
-- Send to alts: what an alt crafts with and this character holds, attached from the bags and
-- mailed, up to 12 stacks a letter. Bank items come out with Grab from bank first.
-- ---------------------------------------------------------------------------------------------
local ATTACH_SEND = ATTACHMENTS_MAX_SEND or 12
local SEND_TIMEOUT = 30 -- seconds to wait for MAIL_SEND_SUCCESS or MAIL_FAILED
local SUBJECT = "Subassembly: materials"

-- Mail goes to the full name: Forever characters have a first and last name ("Jaygee Smith").
local function recipientName(key)
  local c = ns.db.characters[key]
  local name = c and c.name or key
  return type(name) == "string" and name ~= "" and name or nil
end

-- What to send now: { { to=charKey, name=, items={ [itemID]=n } } }, only what's in the bags.
-- later = item rows still to be made or fetched from the bank first.
function ns.PendingSends()
  local m, out, later = ns.model, {}, 0
  local box = m and m.alloc.mail[ns.CharKey()]
  if not box then return out, 0 end
  -- bag items this character's own steps use stay put
  local left = ns.BagCounts()
  for id, n in pairs(m.alloc.keep or {}) do left[id] = math.max(0, (left[id] or 0) - n) end
  for to, items in pairs(box) do
    local e = { to = to, name = recipientName(to), items = {} }
    for id, n in pairs(items) do
      local k = math.min(n, left[id] or 0)
      if k > 0 then e.items[id] = k; left[id] = left[id] - k end
      if k < n then later = later + 1 end
    end
    if e.name and next(e.items) then out[#out + 1] = e end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out, later
end

local function attachedCount()
  local n = 0
  for i = 1, ATTACH_SEND do if GetSendMailItem(i) then n = n + 1 end end
  return n
end

local sending = false
function ns.IsSendingMail() return sending end

-- afterTake: planned mail has just been taken (don't take again).
function ns.SendToAlts(quiet, done, afterTake)
  local function bail(msg)
    if msg and not quiet then ns.Print(msg) end
    if done then done() end
  end
  if sending or taking then return end
  if not isOpen() then return bail("open a mailbox first.") end
  if InCombatLockdown() then return bail() end
  ns.Recalc()
  -- planned items still in the mailbox (AH purchases, say) come out first, so they go in the
  -- same letter instead of a second one
  if not afterTake and next(ns.model.alloc.collect) then
    return ns.TakeFromMail(true, function() ns.SendToAlts(quiet, done, true) end)
  end
  local queue = ns.PendingSends()
  if #queue == 0 then return bail("nothing to send to your alts.") end
  -- never touch a letter you're writing yourself
  if attachedCount() > 0 then return bail("the Send Mail tab already has attachments; send or clear them first.") end
  if MailFrameTab2 and not (SendMailFrame and SendMailFrame:IsShown()) then MailFrameTab2:Click() end

  -- the attachments, in order: { to=, name=, id=, n= } per item
  local parts = {}
  for _, e in ipairs(queue) do
    local ids = {}
    for id in pairs(e.items) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do parts[#parts + 1] = { to = e.to, name = e.name, id = id, n = e.items[id] } end
  end

  sending = true
  ns.HoldRecalc(true)
  local p, slot, letters, tries, used = 1, 0, 0, 0, {}
  local heldBack = {} -- partial stacks there was no free bag slot to split into
  local letter -- the part whose recipient the letter being filled is for
  local names = {}
  local function finish(msg)
    sending, sendWaiter = false, nil
    ns.HoldRecalc(false)
    ClearCursor()
    if letters > 0 or msg or not quiet then
      local list = {}
      for name in pairs(names) do list[#list + 1] = name end
      table.sort(list)
      ns.Print(msg or ("sent %d letter%s to %s."):format(letters, letters == 1 and "" or "s", table.concat(list, ", ")))
    end
    if #heldBack > 0 then
      ns.Print(("not sent: %s. Splitting a stack needs an empty bag slot; free one and press Send mail again.")
        :format(table.concat(heldBack, ", ")))
    end
    C_Timer.After(0.6, ns.Invalidate)
    if done then C_Timer.After(0.7, done) end
  end

  local step
  local function send(name)
    local waiter
    waiter = function(ok, why)
      if why == "closed" then return finish(("the mailbox closed before the mail to %s was sent."):format(name)) end
      if why == "timeout" then return finish(("no answer from the server for the mail to %s; check your Sent mail, then press Send mail again."):format(name)) end
      if not ok then return finish(("couldn't send the mail to %s (not enough gold for postage?)."):format(name)) end
      letters, names[name] = letters + 1, true
      slot, used = 0, {}
      C_Timer.After(0.5, step)
    end
    sendWaiter = waiter
    local sentAt = GetTime()
    C_Timer.After(SEND_TIMEOUT, function()
      if sendWaiter == waiter and GetTime() - sentAt >= SEND_TIMEOUT then sendWaiter = nil; waiter(false, "timeout") end
    end)
    SendMail(name, SUBJECT, "")
  end

  step = function()
    if not isOpen() then return finish(letters > 0 and nil or "the mailbox closed.") end
    local part = parts[p]
    -- a letter is full, or the next attachment is for someone else: send what's attached
    if slot > 0 and (not part or slot >= ATTACH_SEND or part.to ~= letter.to) then
      return send(letter.name)
    end
    if not part then return finish() end
    if part.n <= 0 then p = p + 1; return step() end
    -- the next stack of it in the bags (not one already attached)
    local found
    ns.EachSlot(ns.InventoryBagIDs(), function(bag, s, id, count, info)
      if id == part.id and not info.isLocked and not used[bag .. ":" .. s] then
        found = { bag = bag, slot = s, count = count }
        return false
      end
    end)
    if not found then p = p + 1; return step() end -- fewer than planned: send what there is
    local n = math.min(found.count, part.n)
    local C = C_Container or _G

    -- attach the whole stack at bag, s (n items), then wait for it to show on the letter
    local function attach(bag, s)
      ClearCursor()
      C.PickupContainerItem(bag, s)
      slot = slot + 1
      if slot == 1 then
        letter = part
        -- fill the form too: shows who it's for, and the game's Send button works if ours can't
        if SendMailNameEditBox then SendMailNameEditBox:SetText(part.name) end
        if SendMailSubjectEditBox then SendMailSubjectEditBox:SetText(SUBJECT) end
      end
      ClickSendMailItemButton(slot)
      used[bag .. ":" .. s] = true
      part.n = part.n - n
      local function check()
        if not GetSendMailItem(slot) and tries < 10 then
          tries = tries + 1
          C_Timer.After(0.2, check)
          return
        end
        tries = 0
        if not GetSendMailItem(slot) then return finish("couldn't attach the items; try again.") end
        C_Timer.After(0.2, step)
      end
      C_Timer.After(0.2, check)
    end

    if n == found.count then return attach(found.bag, found.slot) end
    -- Part of a stack. A split stack attached straight from the cursor takes the whole stack it
    -- came from with it, so split it into an empty bag slot first and attach that stack.
    used[found.bag .. ":" .. found.slot] = true -- the rest of it stays
    local bag, s = ns.FreeBagSlot(used, part.id)
    if not bag then
      heldBack[#heldBack + 1] = n .. " " .. ns.ItemName(part.id)
      part.n = 0
      return step()
    end
    used[bag .. ":" .. s] = true -- not a stack to take from while it lands
    ClearCursor()
    C.SplitContainerItem(found.bag, found.slot, n)
    C.PickupContainerItem(bag, s)
    local function landed()
      local info = C.GetContainerItemInfo(bag, s)
      local ok = info and ns.plain(info.itemID) == part.id and ns.plain(info.stackCount) == n and not info.isLocked
      if not ok and tries < 10 then
        tries = tries + 1
        C_Timer.After(0.2, landed)
        return
      end
      tries = 0
      if not ok then ClearCursor(); return finish("couldn't split the stack to send; try again.") end
      attach(bag, s)
    end
    C_Timer.After(0.2, landed)
  end
  step()
end

-- Opening the mailbox: auto-take, then auto-send, when those options are on. They wait for
-- the inbox (it arrives a moment after MAIL_SHOW), or what's in it would be missed.
local autoPending = false
local function autoErrands()
  if not autoPending or not isOpen() then return end
  autoPending = false
  snapshot()
  ns.Invalidate()
  local function autoSend()
    if isOpen() and ns.settings.mailAutoSend then ns.SendToAlts(true) end
  end
  C_Timer.After(0.3, function()
    if ns.settings.mailAutoTake then ns.TakeFromMail(true, autoSend) else autoSend() end
  end)
end
ns.On("MAIL_SHOW", function()
  autoPending = true
  C_Timer.After(3, autoErrands) -- in case the inbox never reports
end)
ns.On("MAIL_INBOX_UPDATE", function() if autoPending then C_Timer.After(0.3, autoErrands) end end)
ns.On("MAIL_CLOSED", function() autoPending = false end)
