-- The main window: a narrow panel that docks beside the profession window or the AH.
-- Top to bottom: plan picker + quantity, Cost/Sells/Profit tiles, the "Next" card (the one
-- bright button: Craft Next, or the errand for the window you have open), view tabs (Tree,
-- Shopping, Queue, Opportunities, Lists) and a footer. Also the Tree view itself.
local _, ns = ...
local W = ns.W
-- table.unpack: for the offline tests' Lua 5.4; LuaLS checks against 5.1, where it doesn't exist.
---@diagnostic disable-next-line: undefined-field
local unpack = unpack or table.unpack

local WIDTH, HEIGHT = 464, 640
local PAD = 10
local INNER = WIDTH - 2 * PAD
local frame ---@type table set by build(); everything below runs after it
local tabs, pages, current = {}, {}, nil
local autoOpened, hiddenForCombat = false, false
local VIEWS = { "Tree", "Shopping", "Queue", "Opportunities", "Lists" }

-- ---------------------------------------------------------------------------------------------
-- Window position and docking
-- ---------------------------------------------------------------------------------------------
local function savePosition()
  local point, _, rel, x, y = frame:GetPoint()
  ns.db.window = { point = point, rel = rel, x = x, y = y }
end

local function restorePosition()
  frame:ClearAllPoints()
  local w = ns.db.window
  if w and w.point then frame:SetPoint(w.point, UIParent, w.rel or w.point, w.x or 0, w.y or 0)
  else frame:SetPoint("CENTER") end
end

local function dockTarget()
  if not ns.settings.dock then return end
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
    return ns.ProfiteerWindow() or AuctionHouseFrame
  end
  if ProfessionsFrame and ProfessionsFrame:IsShown() then return ProfessionsFrame end
  if BankFrame and BankFrame:IsShown() and ns.BankIsOpen() then return BankFrame end
  if MailFrame and MailFrame:IsShown() and ns.MailIsOpen() then return MailFrame end
end

-- Which side of Profiteer's window has room for ours, or nil. It's wide and opens mid-screen, and
-- the player can move it anywhere.
local function sideWithRoom(target, gap)
  local left, right = target:GetLeft(), target:GetRight()
  if not left or not right then return "RIGHT" end
  local scale = target:GetEffectiveScale()
  local need = (frame:GetWidth() + gap) * frame:GetEffectiveScale()
  if right * scale + need <= UIParent:GetRight() * UIParent:GetEffectiveScale() then return "RIGHT" end
  if left * scale >= need then return "LEFT" end
end

-- Profiteer (and TSM) hide Blizzard's AH window by moving it far off the screen, still shown.
local function offScreen(target)
  local left = target:GetLeft()
  return left ~= nil and left * target:GetEffectiveScale() >= UIParent:GetRight() * UIParent:GetEffectiveScale()
end

function ns.Dock()
  if not frame or InCombatLockdown() then return end
  local target = dockTarget()
  local profiteer = target ~= nil and target == ns.ProfiteerWindow()
  -- Forever's profession window has a column of profession tabs past its right edge
  local gap = (target == ProfessionsFrame) and 66 or 4
  local side = target and "RIGHT"
  if profiteer then side = sideWithRoom(target, gap)
  elseif target and target == AuctionHouseFrame and offScreen(target) then side = nil end
  frame.docked = side ~= nil
  -- Profiteer's window is a layer above ours: with no room beside it, ours has to sit on top of it
  frame:SetFrameStrata(profiteer and "HIGH" or "MEDIUM")
  if side then
    frame:ClearAllPoints()
    if side == "RIGHT" then frame:SetPoint("TOPLEFT", target, "TOPRIGHT", gap, 0)
    else frame:SetPoint("TOPRIGHT", target, "TOPLEFT", -gap, 0) end
  elseif profiteer and not (ns.db.window and ns.db.window.point) then
    frame:ClearAllPoints()
    frame:SetPoint("RIGHT", UIParent, "RIGHT", -4, 0) -- until it's dragged somewhere
    frame:Raise()
  else
    restorePosition()
    if profiteer then frame:Raise() end
  end
end

-- ---------------------------------------------------------------------------------------------
-- Selected plan
-- ---------------------------------------------------------------------------------------------
-- The picker sets the model's scope: one plan, or All plans (nil, the default).
local collapsed = {} -- [planID .. ":" .. path] = true

-- The one selected plan's entry; nil when All plans is selected.
local function selectedEntry()
  local m, id = ns.model, ns.Scope()
  if not m or not id then return end
  for _, e in ipairs(m.plans) do
    if e.plan.id == id then return e end
  end
end

-- The entries in scope: the selected plan, or every plan.
local function scopedEntries()
  local m = ns.model
  if not m then return {} end
  local one = selectedEntry()
  return one and { one } or m.plans
end

-- id = a plan's ID, or nil for All plans.
function ns.SelectPlan(id)
  ns.SetScope(id)
end

-- ---------------------------------------------------------------------------------------------
-- The Next card: what to do now, and the button that does it
-- ---------------------------------------------------------------------------------------------
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

local function countGrab(m)
  local n = 0
  for _ in pairs(m.alloc.grab) do n = n + 1 end
  return n
end

-- Item rows to mail: from = this character (sends), to = this character (from alts), or nil
-- for all of them.
local function countMail(m, from, to)
  local n = 0
  for f, byTo in pairs(m.alloc.mail) do
    if from == nil or f == from then
      for t, box in pairs(byTo) do
        if to == nil or t == to then for _ in pairs(box) do n = n + 1 end end
      end
    end
  end
  return n
end

-- The alts this character has to send things to: { {to=, items=n} } by name.
local function sendsFromMe(m)
  local out = {}
  for to, box in pairs(m.alloc.mail[ns.CharKey()] or {}) do
    out[#out + 1] = { to = to, items = ns.Count(box) }
  end
  table.sort(out, function(a, b) return ns.CharName(a.to) < ns.CharName(b.to) end)
  return out
end

local function ahTotal(m)
  local t = 0
  for _, r in ipairs(m.ahRows) do t = t + (r.total or 0) end
  return t
end

-- What the card shows: { label, headline, reason, craft = true (Craft Next is the primary) or
-- action = { text, fn, enabled }, secondary = { text, fn, tip } }.
function ns.NextCard()
  local m = ns.model
  local unread = ns.UnreadProfessions()
  if (not m or #m.plans == 0) and #unread > 0 then
    local names = {}
    for _, p in ipairs(unread) do names[#names + 1] = p.name end
    return { label = "NEXT · SETUP", headline = #unread == 1 and ("Read your " .. unread[1].name .. " recipes")
        or ("Read " .. #unread .. " professions"),
      reason = "Subassembly only sees a profession's recipes once its window has opened. This opens "
        .. table.concat(names, ", ") .. " and closes " .. (#unread == 1 and "it" or "each") .. " again.",
      action = { text = ns.IsReadingProfessions() and "Reading…" or (#unread == 1 and ("Read " .. unread[1].name) or "Read them"),
        enabled = not ns.IsReadingProfessions(), fn = function() ns.ReadProfessions() end } }
  end
  if not m or #m.plans == 0 then
    return { label = "NEXT", headline = "Nothing planned",
      reason = "Select a recipe in a profession window and press Add to Subassembly.",
      action = { text = "+ Selected recipe", enabled = ns.SelectedRecipeOutput() ~= nil,
        fn = function() local p = ns.AddSelectedRecipe(ns.CreateBoxQty()); if p then ns.SelectPlan(p.id) end end } }
  end

  -- An errand window is open and there's something to do there.
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() and #m.ahRows > 0 then
    local target = ns.ListTarget()
    return { label = "NEXT · AT THE AUCTION HOUSE",
      headline = ("Buy %s for %s"):format(plural(#m.ahRows, "item"), ns.Money(ahTotal(m))),
      reason = target == "Auctionator" and "Searches them all in Auctionator's Shopping tab. You click Buy there."
        or target and ("Searches them all in " .. target .. "'s window. You click Buy there.")
        or "Install Auctionator or Profiteer to search them all at once. The Shopping tab lists them.",
      action = { text = "Search in " .. (target or "Auctionator"), enabled = target ~= nil, fn = ns.ExportShoppingList },
      secondary = { text = "Live prices", fn = ns.QuoteShoppingList,
        tip = "Walks the real listings for each item and quantity. Quotes replace the scan price for 10 minutes." } }
  end
  -- At the bank or a mailbox: take the next materials, unless the bags have no room for them
  -- (then the craft card below says what to do).
  local grabPlan = ns.BankIsOpen() and next(m.alloc.grab) and ns.BankGrabPlan()
  if grabPlan and next(grabPlan.take) then
    local sends = countMail(m, ns.CharKey())
    return { label = "NEXT · AT THE BANK", headline = "Take " .. plural(ns.Count(grabPlan.take), "item") .. " from your bank",
      reason = (sends > 0 and "Crafting and mail both go from your bags, so these move there. Some are for your alts: send them at a mailbox."
        or "Crafting only uses your bags, so these move there.") .. (grabPlan.left and " Only what fits for now: the next steps' materials, in craft order." or ""),
      action = { text = "Grab from bank", enabled = true, fn = ns.GrabFromBank } }
  end
  local mailPlan = ns.MailIsOpen() and next(m.alloc.collect) and ns.MailTakePlan()
  if mailPlan and next(mailPlan.take) then
    return { label = "NEXT · AT THE MAILBOX", headline = "Take " .. plural(ns.Count(mailPlan.take), "item") .. " from the mail",
      reason = "Only what your plans need. COD letters, gold and everything else stay put."
        .. (mailPlan.left and " Only what fits for now: the next steps' materials, in craft order." or ""),
      action = { text = "Take from mail", enabled = true, fn = function() ns.TakeFromMail(false) end } }
  end
  if ns.MailIsOpen() then
    local sends, later = ns.PendingSends()
    if #sends > 0 then
      local items, names = 0, {}
      for _, e in ipairs(sends) do items = items + ns.Count(e.items); names[#names + 1] = e.name end
      return { label = "NEXT · AT THE MAILBOX",
        headline = ("Send %s to %s"):format(plural(items, "item"), #names == 1 and names[1] or (#names .. " alts")),
        reason = "What " .. table.concat(names, ", ") .. " craft" .. (#names == 1 and "s" or "") .. " with, from your bags."
          .. (later > 0 and (" " .. plural(later, "more item") .. " to send once made or taken from the bank.") or ""),
        action = { text = ns.IsSendingMail() and "Sending…" or "Send mail", enabled = not ns.IsSendingMail(),
          fn = function() ns.SendToAlts(false) end } }
    end
  end
  if MerchantFrame and MerchantFrame:IsShown() and #m.vendorRows > 0 then
    return { label = "NEXT · AT THE VENDOR", headline = "Buy " .. plural(#m.vendorRows, "reagent") .. " here",
      reason = "Buys what this vendor sells from your list, in whole bundles.",
      action = { text = "Buy from vendor", enabled = true, fn = function() ns.BuyFromVendor(false) end } }
  end

  local action = ns.NextAction()
  local card = { label = "NEXT", craft = true }
  local idx
  for i, s in ipairs(m.steps) do if s == action.step then idx = i end end
  if idx then card.label = ("NEXT · STEP %d OF %d"):format(idx, #m.steps) end

  if action.kind == "craft" then
    card.headline = ("Craft %d × %s"):format(action.n, action.step.recipe.name or "?")
    card.reason = action.step.prof .. " is open and the materials are in your bags."
    card.ready = true
  elseif action.kind == "open" then
    card.headline = "Open " .. action.step.prof
    card.reason = ("Next: %s ×%d. Craft Next opens %s first."):format(action.step.recipe.name or "?",
      math.min(action.step.ready, action.step.crafts), action.step.prof)
    card.ready = true
  elseif action.kind == "done" and #m.steps == 0 then
    card.headline = "All done"
    card.reason = "Everything planned is made. Clear finished plans from the plan menu."
  elseif action.step and not action.step.mine and #sendsFromMe(m) > 0 then
    -- an alt crafts next, and it needs things from this character first
    local sends = sendsFromMe(m)
    local s = sends[1]
    card.headline = "Mail " .. plural(s.items, "item") .. " to " .. ns.CharName(s.to)
    local names = {}
    for i = 2, #sends do names[#names + 1] = ns.CharName(sends[i].to) end
    card.reason = ("%s crafts %s with them. %sSend Mail at any mailbox sends them."):format(ns.CharName(action.step.crafter),
      action.step.recipe.name or "?", #names > 0 and ("Also mail " .. table.concat(names, ", ") .. ". ") or "")
    -- the card's button is about mail, not Craft Next (at a mailbox the mailbox card takes over)
    card.craft = false
    card.action = { text = ns.MailIsOpen() and "Send mail" or "Send mail at a mailbox",
      enabled = ns.MailIsOpen() and not ns.IsSendingMail(), fn = function() ns.SendToAlts(false) end }
  elseif action.step and not action.step.mine then
    card.headline = "Waiting on " .. ns.CharName(action.step.crafter)
    card.reason = action.reason
    local buys = m.alloc.altBuy[action.step.crafter]
    if buys and next(buys) then
      local names = {}
      for id, n in pairs(buys) do names[#names + 1] = n .. " " .. ns.ItemName(id) end
      table.sort(names)
      card.reason = card.reason .. ". They buy " .. table.concat(names, ", ") .. " from a vendor."
    end
  elseif action.kind == "busy" then
    local b = action.batch
    card.label = ("NEXT · CRAFTING %d OF %d"):format(math.min(b.done + 1, b.total), b.total)
    card.headline = ("Crafting %d × %s"):format(b.total, b.name)
    card.reason = b.done > 0 and (b.done .. " made so far. Craft Next works again when the batch finishes.")
      or "Craft Next works again when the batch finishes."
  elseif action.reason == "In combat." or action.reason == "Crafting..." then
    card.headline = action.reason == "In combat." and "In combat" or "Crafting…"
    card.reason = action.reason == "In combat." and "Craft Next works again after combat." or "Press again when this batch finishes."
  elseif action.station then
    card.headline = "Go to " .. ns.Article(action.station)
    card.reason = ("%s ×%d is made at %s. Craft Next works once you're there."):format(
      action.step.recipe.name or "?", action.step.crafts, ns.Article(action.station))
  elseif action.tool then
    card.headline = "Get " .. ns.Article(action.tool)
    local where
    for _, t in ipairs(m.tools or {}) do if t.name == action.tool then where = t.where end end
    card.reason = (action.step.recipe.name or "?") .. " needs it in your bags; it isn't used up. "
      .. (where == "bank" and "It's in your bank." or where == "mail" and "It's in your mailbox."
        or where == "incoming" and "It's on the way by mail." or where == "buy" and "It's on the shopping list."
        or "Subassembly can't tell which item it is.")
  else
    -- with nothing left to buy, say where the rest is
    local bought = #m.shopping == 0
    local inMail, inBank = bought and next(m.alloc.collect) ~= nil, bought and next(m.alloc.grab) ~= nil
    card.headline = (grabPlan or mailPlan) and "Make room in your bags"
      or inMail and "Take the next materials from the mail"
      or inBank and "Take the next materials from your bank"
      or "Get the materials"
    local bits = {}
    if #m.shopping > 0 then bits[#bits + 1] = ("%s to buy (%s)"):format(plural(#m.shopping, "item"), ns.Money(m.buyTotal)) end
    local g, mail, send = countGrab(m), countMail(m, nil, ns.CharKey()), countMail(m, ns.CharKey())
    if g > 0 then bits[#bits + 1] = g .. " in your bank" end
    local inMail, onWay = ns.Count(m.alloc.collect), ns.Count(m.alloc.incoming)
    if inMail > 0 then bits[#bits + 1] = inMail .. " in the mail" end
    if onWay > 0 then bits[#bits + 1] = onWay .. " on the way by mail" end
    if mail > 0 then bits[#bits + 1] = mail .. " to mail from alts" end
    if send > 0 then bits[#bits + 1] = send .. " to send to alts" end
    local between = countMail(m) - mail - send
    if between > 0 then bits[#bits + 1] = between .. " to mail between alts" end
    if #(m.tools or {}) > 0 then bits[#bits + 1] = plural(#m.tools, "tool") .. " to carry" end
    card.reason = (#bits > 0 and table.concat(bits, ", ") .. ". " or "") .. "See Shopping."
    if grabPlan or mailPlan then
      card.reason = "The next materials don't fit and nothing can be crafted yet. Free a few bag slots, then take them."
    end
  end
  return card
end

local function keyHint()
  local key = GetBindingKey and GetBindingKey("CLICK SubassemblyCraftButton:LeftButton")
  return key and (" |cffaaaaaa[" .. key .. "]|r") or ""
end

local function craftLabel()
  local action = ns.NextAction()
  if action.kind == "craft" then return ("Craft %d × %s"):format(action.n, action.step.recipe.name or "?") end
  if action.kind == "open" then return "Open " .. action.step.prof end
  if action.kind == "busy" then return ("Crafting %d of %d…"):format(math.min(action.batch.done + 1, action.batch.total), action.batch.total) end
  return "Craft Next"
end

-- Craft Next lives in the card when crafting is the next thing, else in the footer.
-- It's a secure button: only move it out of combat.
-- Craft Next lives only in the Next card. When the card is about something else (an errand
-- window is open), it's hidden; the key binding still works through SubassemblyCraftButton.
local function placeCraft(inCard, bright)
  local craft = frame.craft
  if InCombatLockdown() then return end
  if not inCard then craft:Hide() return end
  craft:ClearAllPoints()
  craft:SetSize(INNER - 20, 32)
  craft:SetPoint("BOTTOMLEFT", frame.card, "BOTTOMLEFT", 10, 10)
  W.StyleButton(craft, bright and "primary" or "quiet")
  craft:Show()
end

local function refreshCard()
  local card = frame.card
  local c = ns.NextCard()
  card.label:SetText(c.label .. ((ns.Scope() and #ns.model.plans > 1) and " · THIS PLAN ONLY" or ""))
  card.headline:SetText(c.headline)
  card.reason:SetText(c.reason or "")
  card.action:Hide(); card.secondary:Hide()
  if c.craft then
    placeCraft(true, c.ready)
  else
    placeCraft(false)
    local a = card.action
    a:SetText(c.action.text)
    a:SetEnabled(c.action.enabled and true or false)
    a:SetScript("OnClick", function() c.action.fn(); ns.Invalidate() end)
    a:ClearAllPoints()
    a:SetPoint("BOTTOMLEFT", 10, 10)
    a:SetSize(c.secondary and (INNER - 20 - 104) or (INNER - 20), 32)
    a:Show()
    if c.secondary then
      local s = card.secondary
      s:SetText(c.secondary.text)
      s:SetScript("OnClick", c.secondary.fn)
      W.Tip(s, c.secondary.text, c.secondary.tip)
      s:Show()
    end
  end
  frame.craft:SetText(craftLabel() .. keyHint())
end

-- ---------------------------------------------------------------------------------------------
-- Header: plan picker, tiles
-- ---------------------------------------------------------------------------------------------
local function refreshHeader()
  local m = ns.model
  local e = selectedEntry()
  local sel, tiles = frame.selector, frame.tiles
  if not m or #m.plans == 0 then
    sel.icon:SetTexture(134400) -- question mark
    sel.name:SetText("No plans yet")
    sel.sub:SetText("Add one from a profession window")
    for _, t in ipairs(tiles) do t.value:SetText("|cff888888-|r"); if t.sub then t.sub:SetText("") end end
    frame.profitTip = nil
    return
  end
  -- cost, revenue, profit and time turn nil once any plan's value is unknown
  local cost, revenue, profit, time = 0, 0, 0, 0 ---@type number?, number?, number?, number?
  local open, losers = 0, 0
  for _, entry in ipairs(scopedEntries()) do
    local r = entry.root
    if r then
      open = open + 1
      if r.craftProfit and r.craftProfit < 0 then losers = losers + 1 end
      if r.cost and cost then cost = cost + r.cost else cost = nil end
      if r.revenue and revenue then revenue = revenue + r.revenue else revenue = nil end
      if r.profit and profit then profit = profit + r.profit else profit = nil end
      if r.time and time then time = time + r.time else time = nil end
    end
  end
  if e then
    local plan = e.plan
    sel.icon:SetTexture(ns.ItemIcon(plan.itemID))
    sel.name:SetText(ns.ItemName(plan.itemID))
    sel.sub:SetText(("%d of %d made · this plan only"):format(plan.made or 0, plan.qty))
  else
    sel.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
    sel.name:SetText("All plans")
    local done = #m.plans - open
    sel.sub:SetText(plural(#m.plans, "plan") .. (done > 0 and (" · " .. done .. " finished") or ""))
  end
  if open == 0 then
    for _, t in ipairs(tiles) do t.value:SetText("|cff888888-|r") end
    tiles[3].value:SetText("|cff40ff40made|r"); tiles[3].sub:SetText("")
    frame.profitTip = nil
    return
  end
  tiles[1].value:SetText(cost and ns.Money(cost) or "|cffff8040incomplete|r")
  tiles[2].value:SetText(revenue and ns.Money(revenue) or "|cffff8040incomplete|r")
  if profit and cost then
    tiles[3].value:SetText(ns.SignedMoney(profit))
    if losers > 0 then
      -- the total hides it: the last step loses, so selling the parts would earn more
      tiles[3].sub:SetText("|cffff8040" .. (losers == 1 and "last craft loses" or (losers .. " last crafts lose")) .. "|r")
    else
      tiles[3].sub:SetText(ns.GoldPerHour(ns.Planner.Rate(profit, time)))
    end
  else
    tiles[3].value:SetText("|cffff8040incomplete|r")
    tiles[3].sub:SetText("")
  end
  frame.profitTip = {
    { "Craft time", ns.Duration(time, true) .. " (crafts left, current choices)" },
    { "Margin", (profit and cost and cost > 0) and (math.floor(profit / cost * 100 + 0.5) .. "%") or "?" },
  }
  for _, l in ipairs(ns.PriceSummary(scopedEntries())) do frame.profitTip[#frame.profitTip + 1] = l end
end

-- Where the plans' prices came from, for the Profit tile: how many bought parts are priced by
-- each source and the oldest of them, then the sale price's source.
function ns.PriceSummary(entries)
  local quote, scan, vendor, none = { n = 0 }, { n = 0 }, 0, 0
  local short = 0
  local sales = {}
  for _, entry in ipairs(entries) do
    local r = entry.root
    if r then
      ns.Planner.Walk(r, function(n)
        if n.isRoot or n.choice ~= "buy" then return end
        local m = n.buyMeta or {}
        if m.short then short = short + 1 end
        if n.buySource == "quote" then
          quote.n = quote.n + 1
          if m.t and (not quote.t or m.t < quote.t) then quote.t = m.t end
        elseif n.buySource == "AH" then
          scan.n = scan.n + 1
          if m.days and (not scan.days or m.days > scan.days) then scan.days = m.days end
        elseif n.buySource == "vendor" then vendor = vendor + 1
        elseif m.none then none = none + 1 end
      end)
      if r.sellUnit then sales[#sales + 1] = ns.PriceOrigin(r.sellSource, r.sellMeta) end
    end
  end
  local function parts(k) return k .. (k == 1 and " part" or " parts") end
  local lines = {}
  if quote.n > 0 then
    lines[#lines + 1] = { "Live quotes", parts(quote.n) .. ", oldest " .. ns.Ago(time() - quote.t) }
  end
  if scan.n > 0 then
    local ago = ns.DaysAgo(scan.days)
    lines[#lines + 1] = { "Last scan", parts(scan.n) .. (ago and (", oldest " .. ago) or "") }
  end
  if vendor > 0 then lines[#lines + 1] = { "Vendor", parts(vendor) } end
  if none > 0 then lines[#lines + 1] = { "|cffff8040None listed|r", parts(none) } end
  if short > 0 then lines[#lines + 1] = { "|cffff8040AH short|r", parts(short) .. " (fewer listed than needed)" } end
  if #sales == 1 then lines[#lines + 1] = { "Sale price", sales[1] }
  elseif #sales > 1 then
    local same = true
    for i = 2, #sales do if sales[i] ~= sales[1] then same = false end end
    lines[#lines + 1] = { "Sale prices", same and sales[1] or "several sources (hover each plan)" }
  end
  return lines
end

local function refreshTabs()
  local m = ns.model
  local counts = {
    Shopping = m and (#m.shopping + countGrab(m) + countMail(m) + ns.Count(m.alloc.collect) + ns.Count(m.alloc.incoming)) or 0,
    Queue = m and #m.steps or 0,
  }
  for _, name in ipairs(VIEWS) do
    local n = counts[name]
    tabs[name]:SetText(name .. ((n and n > 0) and (" |cffaaaaaa" .. n .. "|r") or ""))
    W.StyleButton(tabs[name], name == current and "tabOn" or "tabOff")
  end
end

function ns.RefreshWindow()
  if not frame or not frame:IsShown() then return end
  refreshHeader()
  refreshCard()
  refreshTabs()
  if frame.menu:IsShown() then frame.menu:Refresh() end
  if pages[current] and pages[current].Refresh then pages[current]:Refresh() end
  frame.hint:SetText(pages[current] and pages[current].hint or "")
end

function ns.SelectTab(name)
  if not pages[name] then name = "Tree" end
  current = name
  for n, page in pairs(pages) do page:SetShown(n == name) end
  ns.RefreshWindow()
end

-- ---------------------------------------------------------------------------------------------
-- Plan menu (drops down from the picker)
-- ---------------------------------------------------------------------------------------------
local MENU_ROWS = 15 -- All plans + 14; more scroll with the mouse wheel

local function buildMenu()
  local menu = W.Menu(frame)
  menu:SetWidth(INNER)
  menu:SetPoint("TOPLEFT", frame.selector, "BOTTOMLEFT", 0, -2)
  menu:EnableMouse(true)
  menu:Hide()
  menu.rows = {}
  for i = 1, MENU_ROWS do
    local row = CreateFrame("Button", nil, menu)
    row:SetSize(INNER - 12, 22)
    row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 22)
    local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.07)
    row.sel = row:CreateTexture(nil, "BACKGROUND"); row.sel:SetAllPoints(); row.sel:SetColorTexture(1, 0.82, 0, 0.12)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 2, 0)
    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.remove:SetSize(20, 20); row.remove:SetPoint("RIGHT", 0, 0)
    row.count = W.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.count:SetPoint("RIGHT", row.remove, "LEFT", -4, 0); row.count:SetWidth(50)
    row.name = W.Text(row, "GameFontHighlight")
    row.time = W.Text(row, "GameFontDisableSmall", "RIGHT")
    row.time:SetPoint("RIGHT", row.count, "LEFT", -4, 0); row.time:SetWidth(56)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0); row.name:SetPoint("RIGHT", row.time, "LEFT", -4, 0)
    menu.rows[i] = row
  end
  -- past MENU_ROWS - 1 plans, the wheel scrolls the plans (All plans stays on top)
  local offset = 0
  local more = W.Text(menu, "GameFontDisableSmall")
  menu:EnableMouseWheel(true)
  menu:SetScript("OnMouseWheel", function(self, delta)
    local plans = ns.model and ns.model.plans or {}
    local maxOffset = math.max(0, #plans - (MENU_ROWS - 1))
    offset = math.max(0, math.min(maxOffset, offset - delta * 3))
    self:Refresh()
  end)
  local add = W.FlatButton(menu, "+ Selected recipe", 112, 20, "quiet")
  local clear = W.FlatButton(menu, "Clear finished", 94, 20, "quiet")
  local reset = W.FlatButton(menu, "Reset choices", 94, 20, "quiet")
  local clearAll = W.FlatButton(menu, "Clear all", 64, 20, "quiet")
  local armed = false -- Clear all asks for a second click
  clearAll:SetScript("OnClick", function(self)
    if armed then
      armed = false
      self:SetText("Clear all")
      ns.ClearAllPlans()
      return
    end
    armed = true
    self:SetText("Sure?")
    C_Timer.After(3, function() if armed then armed = false; self:SetText("Clear all") end end)
  end)
  W.Tip(clearAll, "Clear all", "Remove every plan. Click twice. Your lists are kept, so Restock can plan them again.")
  add:SetScript("OnClick", function()
    ns.AddSelectedRecipe(ns.CreateBoxQty())
  end)
  clear:SetScript("OnClick", ns.ClearFinishedPlans)
  reset:SetScript("OnClick", function()
    for _, e in ipairs(scopedEntries()) do wipe(e.plan.overrides) end
    ns.PlansEdited()
  end)
  W.Tip(add, "+ Selected recipe", "Plan the recipe selected in the profession window, using the quantity in its Create box.")
  W.Tip(reset, "Reset choices", "Undo your Make/Buy switches for the selected plan (or every plan, with All plans selected).")

  function menu:Refresh()
    local plans = ns.model and ns.model.plans or {}
    local scope = ns.Scope()
    local shown = math.min(#plans + 1, MENU_ROWS)
    offset = math.max(0, math.min(offset, #plans - (MENU_ROWS - 1)))
    local allTime, anyLeft = 0, false ---@type number?, boolean
    for _, e in ipairs(plans) do
      if e.root then
        anyLeft = true
        if e.root.time and allTime then allTime = allTime + e.root.time else allTime = nil end
      end
    end
    for i, row in ipairs(self.rows) do
      local e = i > 1 and plans[offset + i - 1]
      if i == 1 then
        row.icon:SetTexture("Interface\\Icons\\INV_Misc_Note_01")
        row.name:SetText("All plans")
        row.count:SetText(#plans > 0 and tostring(#plans) or "")
        row.time:SetText(anyLeft and (ns.Duration(allTime, true) .. " left") or "")
        row.sel:SetShown(scope == nil)
        row:SetScript("OnClick", function() menu:Hide(); ns.SelectPlan(nil) end)
        row.remove:Hide()
        row:SetScript("OnEnter", nil)
        row:Show()
      elseif e then
        row.remove:Show()
        local plan = e.plan
        row.icon:SetTexture(ns.ItemIcon(plan.itemID))
        row.name:SetText(ns.ItemName(plan.itemID))
        local done = (plan.made or 0) >= plan.qty
        row.count:SetText(done and "|cff40ff40done|r" or ((plan.made or 0) .. "/" .. plan.qty))
        row.time:SetText((not done and e.root) and (ns.Duration(e.root.time, true) .. " left") or "")
        row.sel:SetShown(plan.id == scope)
        row:SetScript("OnClick", function() menu:Hide(); ns.SelectPlan(plan.id) end)
        row.remove:SetScript("OnClick", function() ns.RemovePlan(plan.id) end)
        row._addedByPlanRow = true -- marks plan rows for the offline tests
        row:SetScript("OnEnter", function(self)
          W.ItemTooltip(self, plan.itemID, plan.addedBy and { "Added by " .. plan.addedBy } or nil)
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        row:Show()
      else
        row:Hide()
      end
    end
    local y = -6 - shown * 22 - 6
    if #plans > MENU_ROWS - 1 then
      local last = math.min(#plans, offset + MENU_ROWS - 1)
      more:SetText(("Plans %d-%d of %d · scroll for more"):format(offset + 1, last, #plans))
      more:ClearAllPoints(); more:SetPoint("TOPLEFT", 10, y + 2)
      more:Show()
      y = y - 14
    else
      more:Hide()
    end
    add:ClearAllPoints(); add:SetPoint("TOPLEFT", 6, y)
    clear:ClearAllPoints(); clear:SetPoint("LEFT", add, "RIGHT", 6, 0)
    reset:ClearAllPoints(); reset:SetPoint("LEFT", clear, "RIGHT", 6, 0)
    clearAll:ClearAllPoints(); clearAll:SetPoint("LEFT", reset, "RIGHT", 6, 0)
    clearAll:SetEnabled(#plans > 0)
    add:SetEnabled(ns.SelectedRecipeOutput() ~= nil)
    self:SetHeight(-y + 26)
  end
  frame.menu = menu
end

-- ---------------------------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------------------------
-- A plan's quantity box with - / + beside it, on each plan's top row in the Tree. Applies by
-- itself: a moment after typing, on clicking away or Enter; Escape puts it back. Counts whole
-- crafts: an item made 200 at a time rounds up to a multiple of 200. The buttons and the mouse
-- wheel step it a craft at a time (Shift: 10 crafts). getEntry() gives the plan's model entry
-- at the moment of use. Returns minus, box, plus; place them.
local function qtyStepper(parent, getEntry)
  local minus = W.FlatButton(parent, "-", 16, 16, "quiet")
  local qty = W.EditBox(parent, 30, true)
  qty:SetHeight(16)
  qty:SetJustifyH("CENTER")
  local plus = W.FlatButton(parent, "+", 16, 16, "quiet")

  local function apply(n)
    local e = getEntry()
    if not e then return end
    n = tonumber(n)
    if not n or n < 1 then return end
    n = ns.Planner.RoundToCrafts(math.floor(n), e.unit)
    if n ~= e.plan.qty then ns.SetPlanQty(e.plan.id, n) end
  end
  local function step(d)
    local e = getEntry()
    if not e then return end
    if IsShiftKeyDown and IsShiftKeyDown() then d = d * 10 end
    local unit = e.unit or 1
    local cur = tonumber(qty:GetText()) or e.plan.qty
    -- off-grid values (from before) step to the neighbouring whole craft
    local crafts = d > 0 and math.floor(cur / unit) + d or math.ceil(cur / unit) + d
    local n = math.max(1, crafts) * unit
    qty:SetText(n)
    apply(n)
  end
  local function revert()
    local e = getEntry()
    if e then qty:SetText(e.plan.qty) end -- shows the real value if the entry was invalid
  end
  local typed -- token for the pause-after-typing apply
  qty:SetScript("OnTextChanged", function(self, userInput)
    if not userInput then return end
    local t = {}
    typed = t
    C_Timer.After(0.8, function() if typed == t then typed = nil; apply(self:GetText()) end end)
  end)
  qty:SetScript("OnEditFocusLost", function(self)
    typed = nil
    apply(self:GetText())
    revert()
  end)
  qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  qty:SetScript("OnEscapePressed", function(self)
    typed = nil
    revert()
    self:ClearFocus()
  end)
  qty:EnableMouseWheel(true)
  qty:SetScript("OnMouseWheel", function(_, delta) step(delta > 0 and 1 or -1) end)
  minus:SetScript("OnClick", function() step(-1) end)
  plus:SetScript("OnClick", function() step(1) end)
  W.Tip(qty, "Quantity", "How many to make, in whole crafts: an item made several at a time rounds up. "
    .. "Type a number, or use - / + or the mouse wheel (Shift: 10 crafts at a time).")
  W.Tip(minus, "One craft fewer", "Shift-click: 10 crafts fewer.")
  W.Tip(plus, "One craft more", "Shift-click: 10 crafts more.")
  -- the steppers come and go with the box
  qty:HookScript("OnShow", function() minus:Show(); plus:Show() end)
  qty:HookScript("OnHide", function() minus:Hide(); plus:Hide() end)
  return minus, qty, plus
end

local function build()
  frame = CreateFrame("Frame", "SubassemblyFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(WIDTH, HEIGHT)
  frame:SetFrameStrata("MEDIUM")
  frame:SetToplevel(true)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) if not self.docked then self:StartMoving() end end)
  frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); if not self.docked then savePosition() end end)
  frame:Hide()
  tinsert(UISpecialFrames, "SubassemblyFrame")

  local title = type(frame.TitleText) == "table" and frame.TitleText
  if not title then
    title = W.Text(frame, "GameFontNormal")
    title:SetPoint("TOP", 0, -5)
  end
  title:SetText("Subassembly")

  -- plan picker
  local sel = CreateFrame("Button", nil, frame, W.BACKDROP_TEMPLATE)
  W.SetBackdrop(sel, W.COLOR.panel, W.COLOR.dimTrim)
  sel:SetSize(INNER, 40)
  sel:SetPoint("TOPLEFT", PAD, -30)
  local selHl = sel:CreateTexture(nil, "HIGHLIGHT"); selHl:SetAllPoints(); selHl:SetColorTexture(1, 0.85, 0.4, 0.06)
  sel.icon = sel:CreateTexture(nil, "ARTWORK"); sel.icon:SetSize(30, 30); sel.icon:SetPoint("LEFT", 5, 0)
  -- (Friz Quadrata has no arrow glyphs: use the game's arrow texture)
  sel.arrow = sel:CreateTexture(nil, "ARTWORK")
  sel.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  sel.arrow:SetSize(14, 14)
  sel.arrow:SetPoint("RIGHT", -8, -2)
  sel.name = W.Text(sel, "GameFontNormal")
  sel.name:SetPoint("TOPLEFT", sel.icon, "TOPRIGHT", 8, -1); sel.name:SetPoint("RIGHT", sel.arrow, "LEFT", -6, 0)
  sel.sub = W.Text(sel, "GameFontDisableSmall")
  sel.sub:SetPoint("BOTTOMLEFT", sel.icon, "BOTTOMRIGHT", 8, 1); sel.sub:SetPoint("RIGHT", sel.arrow, "LEFT", -6, 0)
  sel:SetScript("OnClick", function()
    if frame.menu:IsShown() then frame.menu:Hide() else frame.menu:Refresh(); frame.menu:Show() end
  end)
  W.Tip(sel, "Plans", "All plans: the tree shows every plan, and Shopping, the queue and the Next card cover them all. "
    .. "Pick one plan to see and shop for just that one.")
  frame.selector = sel

  -- tiles
  frame.tiles = {}
  local tileW = (INNER - 12) / 3
  for i, label in ipairs({ "Cost", "Sells for", "Profit" }) do
    local t = W.Panel(frame, W.COLOR.panel, W.COLOR.none)
    t:SetSize(tileW, 36)
    t:SetPoint("TOPLEFT", PAD + (i - 1) * (tileW + 6), -76)
    t.label = W.Text(t, "GameFontDisableSmall"); t.label:SetPoint("TOPLEFT", 6, -4); t.label:SetText(label)
    t.value = W.Text(t, "GameFontHighlight"); t.value:SetPoint("BOTTOMLEFT", 6, 4); t.value:SetPoint("RIGHT", -4, 0)
    t.sub = W.Text(t, "GameFontDisableSmall", "RIGHT"); t.sub:SetPoint("TOPRIGHT", -6, -4)
    frame.tiles[i] = t
    if i == 3 then
      t:EnableMouse(true)
      t:SetScript("OnEnter", function(self)
        if not frame.profitTip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Profit", 1, 1, 1)
        for _, l in ipairs(frame.profitTip) do GameTooltip:AddDoubleLine(l[1], l[2], 1, 0.82, 0, 1, 1, 1) end
        GameTooltip:Show()
      end)
      t:SetScript("OnLeave", GameTooltip_Hide)
    end
  end
  frame.profitText = frame.tiles[3].value

  -- next card
  local card = W.Panel(frame, W.COLOR.card, W.COLOR.bright)
  card:SetSize(INNER, 112)
  card:SetPoint("TOPLEFT", PAD, -118)
  card.label = W.Text(card, "GameFontDisableSmall"); card.label:SetPoint("TOPLEFT", 10, -8)
  card.headline = W.Text(card, "GameFontNormalLarge"); card.headline:SetPoint("TOPLEFT", 10, -22); card.headline:SetWidth(INNER - 20)
  card.reason = W.Text(card, "GameFontHighlightSmall")
  card.reason:SetPoint("TOPLEFT", 10, -44); card.reason:SetWidth(INNER - 20); card.reason:SetHeight(24)
  card.reason:SetWordWrap(true); card.reason:SetJustifyV("TOP")
  card.action = W.FlatButton(card, "", INNER - 20, 32, "primary")
  card.secondary = W.FlatButton(card, "", 98, 32, "quiet")
  card.secondary:SetPoint("BOTTOMRIGHT", -10, 10)
  frame.card = card

  local craft = ns.CreateCraftButton("SubassemblyWindowCraftButton", frame, W.BACKDROP_TEMPLATE)
  W.StyleButton(craft, "primary")
  craft:SetText("Craft Next")
  craft:SetFrameLevel((card:GetFrameLevel() or 0) + 5)
  craft:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Craft Next", 1, 1, 1)
    GameTooltip:AddLine("Crafts the next step you have materials for, or opens its profession first. One press per batch.", nil, nil, nil, true)
    local key = GetBindingKey("CLICK SubassemblyCraftButton:LeftButton")
    GameTooltip:AddLine(key and ("Key: " .. key) or "Bind a key: Esc > Options > Keybindings > AddOns > Subassembly.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  craft:HookScript("OnLeave", GameTooltip_Hide)
  frame.craft = craft

  -- view tabs
  local tx = PAD
  local TAB_W = { Tree = 54, Shopping = 92, Queue = 72, Opportunities = 112, Lists = 56 }
  local sum = 0
  for _, name in ipairs(VIEWS) do sum = sum + TAB_W[name] end
  local scale = (INNER - 2 * (#VIEWS - 1)) / sum
  for _, name in ipairs(VIEWS) do
    local w = math.floor(TAB_W[name] * scale)
    local tab = W.FlatButton(frame, name, w, 24, "tabOff")
    tab:SetPoint("TOPLEFT", tx, -238)
    tab:SetScript("OnClick", function() ns.SelectTab(name) end)
    tabs[name] = tab
    tx = tx + w + 2
  end
  local line = frame:CreateTexture(nil, "ARTWORK")
  line:SetColorTexture(unpack(W.COLOR.trim))
  line:SetHeight(1)
  line:SetPoint("TOPLEFT", PAD, -262)
  line:SetPoint("TOPRIGHT", -PAD, -262)

  for _, name in ipairs(VIEWS) do
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", PAD, -266)
    page:SetPoint("BOTTOMRIGHT", -PAD, 34)
    page:Hide()
    pages[name] = page
    local builder = ns["Build" .. name .. "Page"]
    if builder then builder(page, INNER) end
  end

  -- footer
  local opts = W.FlatButton(frame, "Options", 86, 22, "quiet")
  opts:SetPoint("BOTTOMLEFT", PAD, 8)
  opts.gear = opts:CreateTexture(nil, "ARTWORK")
  opts.gear:SetSize(16, 16)
  opts.gear:SetPoint("LEFT", 6, 0)
  opts.gear:SetTexture("Interface\\Buttons\\UI-OptionsButton")
  local ofs = opts:GetFontString()
  if ofs then ofs:ClearAllPoints(); ofs:SetPoint("LEFT", opts.gear, "RIGHT", 4, 0) end
  opts:SetScript("OnClick", function() ns.OpenOptions() end)
  W.Tip(opts, "Options", "Subassembly settings (also /sub options).")
  frame.opts = opts
  local log = W.FlatButton(frame, "", 26, 22, "quiet")
  log:SetPoint("BOTTOMRIGHT", -PAD, 8)
  log.icon = log:CreateTexture(nil, "ARTWORK")
  log.icon:SetSize(16, 16)
  log.icon:SetPoint("CENTER")
  log.icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  log.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  log:SetScript("OnClick", function() ns.ToggleCraftLog() end)
  W.Tip(log, "Craft log", "What you've crafted: cost each over time against the AH, and every batch "
    .. "with its reagents priced when you made it (also /sub crafts).")
  frame.logButton = log
  frame.hint = W.Text(frame, "GameFontDisableSmall")
  frame.hint:SetPoint("LEFT", opts, "RIGHT", 8, 0)
  frame.hint:SetPoint("RIGHT", log, "LEFT", -8, 0)

  buildMenu()

  frame:SetScript("OnShow", function()
    ns.Dock()
    ns.Invalidate()
    ns.SelectTab(current or "Tree")
  end)
  frame:SetScript("OnHide", function() autoOpened = false; frame.menu:Hide() end)
  current = "Tree"
  frame:Hide()
end

function ns.ShowWindow()
  if InCombatLockdown() then ns.Print("the planner opens after combat.") return end
  if not frame then build() end
  frame:Show()
end

function ns.ToggleWindow()
  if frame and frame:IsShown() then
    if not InCombatLockdown() then frame:Hide() end
  else
    ns.ShowWindow()
  end
end

-- Several events can land in one frame (a cast, its batch, the model): redraw once, on the next
-- frame. Code that needs the window drawn now calls ns.RefreshWindow itself.
local redrawQueued = false
function ns.RequestRedraw()
  if redrawQueued or not (frame and frame:IsShown()) then return end
  redrawQueued = true
  C_Timer.After(0, function() redrawQueued = false; ns.RefreshWindow() end)
end

for _, ev in ipairs({ "SUB_MODEL_UPDATED", "SUB_BATCH_CHANGED", "SUB_QUEUE_ORDER", "SUB_QUEUE_PROGRESS", "SUB_READ_DONE", "SUB_SCAN_DONE", "SUB_ITEM_LOADED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
  "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "UPDATE_BINDINGS" }) do
  ns.On(ev, function() ns.RequestRedraw() end)
end
ns.On("UNIT_SPELLCAST_STOP", function(unit) if unit == "player" then ns.RequestRedraw() end end)

-- The window holds a secure button, so it can't be shown or hidden in combat: hide it as
-- combat starts and bring it back after.
ns.On("PLAYER_REGEN_DISABLED", function()
  if frame and frame:IsShown() then hiddenForCombat = true; frame:Hide() end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
  if hiddenForCombat then hiddenForCombat = false; ns.ShowWindow() end
end)

-- Dock / auto-open with the profession window and AH (both load on demand).
local hooked = {}
local function hookFrame(f)
  if not f or hooked[f] then return end
  hooked[f] = true
  f:HookScript("OnShow", function()
    if InCombatLockdown() then return end
    if ns.settings.autoOpen and ns.char and #ns.Plans() > 0 and not (frame and frame:IsShown()) then
      ns.ShowWindow()
      autoOpened = true
    end
    ns.Dock()
    -- an add-on that hides Blizzard's AH window moves it away just after it opens
    if f == AuctionHouseFrame then C_Timer.After(0.1, ns.Dock) end
  end)
  f:HookScript("OnHide", function()
    if InCombatLockdown() then return end
    if autoOpened and frame and frame:IsShown() and not dockTarget() then frame:Hide() end
    ns.Dock()
  end)
end

-- ---------------------------------------------------------------------------------------------
-- The profession window: its selected recipe, and our two buttons on it
-- ---------------------------------------------------------------------------------------------
-- The item the profession window's selected recipe makes (nil if none), and how many one craft
-- makes (1 when it varies).
function ns.SelectedRecipeOutput()
  local page = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame.CraftingPage
  local form = page and page.SchematicForm
  local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
  if not info then return end
  local recipe = ns.db.recipes[info.recipeID]
  local output, yield = recipe and recipe.output, recipe and recipe.yield
  if not output and C_TradeSkillUI.GetRecipeSchematic then
    local s = C_TradeSkillUI.GetRecipeSchematic(info.recipeID, false)
    output = s and ns.plain(s.outputItemID)
    local qmin, qmax = s and ns.plain(s.quantityMin), s and ns.plain(s.quantityMax)
    if qmin and qmin == qmax then yield = qmin end
  end
  yield = tonumber(yield) or 1
  if yield <= 1 or yield ~= math.floor(yield) then yield = 1 end
  return output, yield
end

-- The crafts in the profession window's Create box (1 when it's empty or 0).
function ns.CreateBoxQty()
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  local box = page and page.CreateMultipleInputBox
  local n = box and box.GetValue and tonumber(box:GetValue())
  return (n and n >= 1) and math.floor(n) or 1
end

-- Add the selected recipe's item as a plan, `crafts` crafts' worth; returns the plan.
function ns.AddSelectedRecipe(crafts)
  local output, yield = ns.SelectedRecipeOutput()
  if not output then ns.Print("open a profession window and select a recipe that makes an item.") return end
  local qty = (crafts or 1) * yield
  local plan = ns.AddPlan(output, qty)
  if plan then
    ns.Print(("planned %d x %s."):format(qty, ns.ItemName(output)))
  end
  return plan
end

-- Show a recipe in the profession window: the window's own search box filters its list to the
-- recipe, for the player to click. Nothing else selects cleanly on this client (SkillUpForever
-- found both): C_TradeSkillUI.OpenRecipe closes an open window, and selecting from add-on code
-- taints the craft path. A window that's closed or on another profession shows the recipe when
-- that profession opens, if that's within SHOW_WAIT seconds.
local SHOW_WAIT = 120
local pendingShow -- { name=, prof=, t= }

local function fillSearch(name)
  local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
  local list = type(page) == "table" and page.RecipeList
  local box = type(list) == "table" and list.SearchBox
  if not (type(box) == "table" and box.SetText) then return false end
  -- another add-on's page (SkillUp's Route) may cover the crafting page: hand the window back
  local tabs = type(ForeverCore) == "table" and ForeverCore.ProfessionTabs
  if type(tabs) == "table" and type(tabs.ShowNative) == "function"
      and not (type(tabs.Selected) == "function" and tabs.Selected() == nil) then
    pcall(tabs.ShowNative)
  end
  box:SetText(name)
  return true
end

function ns.ShowRecipe(recipeID)
  local recipe = ns.db.recipes[recipeID]
  if not (recipe and recipe.name) or InCombatLockdown() then return false end
  local crafter = ns.CrafterFor(recipeID)
  if crafter and crafter ~= ns.CharKey() then
    pendingShow = nil
    ns.Print(recipe.name .. " is made by " .. ns.CharName(crafter) .. ".")
    return false
  end
  if ns.IsProfessionOpen(recipe.prof) then
    pendingShow = nil
    return fillSearch(recipe.name)
  end
  pendingShow = { name = recipe.name, prof = recipe.prof, t = GetTime() }
  ns.Print(("open %s to see %s."):format(recipe.prof or "its profession", recipe.name))
  return false
end

-- The window fills its list (and its search box) as it opens or switches profession: search
-- once it has settled.
local function showPending()
  C_Timer.After(0.5, function()
    local p = pendingShow
    if not p then return end
    if GetTime() - p.t > SHOW_WAIT then pendingShow = nil return end
    if InCombatLockdown() or not ns.IsProfessionOpen(p.prof) then return end
    pendingShow = nil
    fillSearch(p.name)
  end)
end
ns.On("TRADE_SKILL_SHOW", showPending)
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", showPending)

-- A small planner toggle in the profession window's title bar, left of its minimize and close
-- buttons, and "Add to Subassembly" at the bottom-left of the recipe details.
-- A frame's rect in screen pixels (frames can have different scales), or nil before it's laid out.
local function screenRect(f)
  local l, r, t, b = f:GetLeft(), f:GetRight(), f:GetTop(), f:GetBottom()
  if not (l and r and t and b) then return end
  local s = f:GetEffectiveScale() or 1
  return l * s, r * s, t * s, b * s
end

-- Unit frames (nameplates: Plater parents its own to UIParent) are never title bar buttons, and
-- the client won't let add-ons measure them: each try logs a taint error. Told apart by the
-- fields unit frames carry, which reading doesn't measure.
local function isUnitFrame(c)
  return rawget(c, "unit") ~= nil or rawget(c, "displayedUnit") ~= nil
    or rawget(c, "namePlateUnitToken") ~= nil or rawget(c, "UnitFrame") ~= nil
end

-- Another add-on's small button over ours in the title bar (TSM puts one there), and its left
-- edge in screen pixels, or nil. Forbidden frames and unit frames can't be read; large frames
-- are panels.
local function titleButtonOver(b, parents)
  local l, r, t, bot = screenRect(b)
  if not l then return end
  for _, parent in ipairs(parents) do
    for _, c in ipairs({ parent:GetChildren() }) do
      if c ~= b and not (c.IsForbidden and c:IsForbidden()) and not isUnitFrame(c) and c:IsVisible() then
        local cl, cr, ct, cb = screenRect(c)
        if cl and cr - cl <= 120 * (c:GetEffectiveScale() or 1) and ct - cb <= 40 * (c:GetEffectiveScale() or 1)
          and cl < r and l < cr and cb < t and bot < ct then
          return c, cl
        end
      end
    end
  end
end

-- Puts the title bar button left of Blizzard's buttons, then further left past any add-on button
-- in the way.
local function placeTitleButton(b, f)
  local neighbour = f.MaximizeMinimize or f.CloseButton
  local x = 0
  for _ = 1, 5 do
    b:ClearAllPoints()
    if neighbour then b:SetPoint("RIGHT", neighbour, "LEFT", -2 - x, 0)
    else b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -50 - x, -3) end
    local other, left = titleButtonOver(b, { f, UIParent })
    if not other then return end
    local _, r = screenRect(b)
    x = x + (r - left) / (b:GetEffectiveScale() or 1) + 2
  end
end

local function addProfessionsButtons(f)
  if not f or SubassemblyProfessionsButton then return end
  local b = CreateFrame("Button", "SubassemblyProfessionsButton", f)
  b:SetSize(18, 18)
  placeTitleButton(b, f)
  -- other add-ons add theirs when the window opens: look again once they have
  f:HookScript("OnShow", function()
    C_Timer.After(0, function() placeTitleButton(b, f) end)
    C_Timer.After(1, function() if f:IsShown() then placeTitleButton(b, f) end end)
  end)
  b:SetFrameLevel((f:GetFrameLevel() or 0) + 510) -- above the title bar art
  b:SetNormalTexture("Interface\\AddOns\\Subassembly\\media\\icon")
  b:SetPushedTexture("Interface\\AddOns\\Subassembly\\media\\icon")
  local pushed = b.GetPushedTexture and b:GetPushedTexture()
  if pushed then pushed:SetVertexColor(0.7, 0.7, 0.7) end
  b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
  b:SetScript("OnClick", function() ns.ToggleWindow() end)
  W.Tip(b, "Subassembly", "Open or close the crafting planner.")

  local page = f.CraftingPage
  if not page then return end
  local add = CreateFrame("Button", "SubassemblyAddRecipeButton", page, "UIPanelButtonTemplate")
  add:SetSize(130, 22)
  add:SetText("Add to Subassembly")
  -- bottom-left of the recipe details, level with Track Recipe (left of Create All it covers the list)
  add:SetPoint("BOTTOMLEFT", page.SchematicForm or page, "BOTTOMLEFT", 10, 10)
  add:SetFrameStrata("HIGH")
  add:SetScript("OnClick", function()
    if ns.AddSelectedRecipe(ns.CreateBoxQty()) and not InCombatLockdown() then ns.ShowWindow() end
  end)
  W.Tip(add, "Add to Subassembly", "Plan this recipe's item (the quantity in the box next to Create), "
    .. "with every part it needs, and queue the crafts.")
  add:SetScript("OnUpdate", function(self) self:SetEnabled(ns.SelectedRecipeOutput() ~= nil) end)
end

-- /sub ui: where the profession window and our buttons are (for placement problems).
function ns.UIDiagnostics()
  local function describe(name, f)
    if not f then return name .. ": missing" end
    local l, t = f.GetLeft and f:GetLeft(), f.GetTop and f:GetTop()
    return ("%s: shown=%s visible=%s at %s,%s"):format(name, tostring(f:IsShown()), tostring(f:IsVisible()),
      l and math.floor(l) or "?", t and math.floor(t) or "?")
  end
  local pf = ProfessionsFrame
  local page = pf and pf.CraftingPage
  return {
    describe("ProfessionsFrame", pf),
    describe("TradeSkillFrame", TradeSkillFrame),
    describe("CraftingPage", page),
    describe("CreateAllButton", page and page.CreateAllButton),
    describe("CreateMultipleInputBox", page and page.CreateMultipleInputBox),
    describe("our toggle", SubassemblyProfessionsButton),
    describe("our add button", SubassemblyAddRecipeButton),
  }
end

-- Opening the bank or a mailbox with planned materials there opens the window (its Next card
-- offers Grab from bank / Take from mail); closing it closes the window again if that's what
-- opened it. Inventory.lua and Mail.lua read the bank and inbox first (load order).
local function openForErrand(isOpen, field)
  if InCombatLockdown() or not ns.settings.autoOpen or not ns.char or #ns.Plans() == 0 then return end
  if frame and frame:IsShown() then return end
  local m = ns.Recalc()
  -- at a mailbox, something to send counts too
  if m and (next(m.alloc[field]) or (field == "collect" and #ns.PendingSends() > 0)) then
    -- next frame, so the bank or mail window is up to dock against
    C_Timer.After(0, function()
      if InCombatLockdown() or not isOpen() then return end
      ns.ShowWindow()
      autoOpened = true
      ns.Dock()
    end)
  end
end
local function closeErrand()
  C_Timer.After(0, function()
    if InCombatLockdown() then return end
    if autoOpened and frame and frame:IsShown() and not dockTarget() then frame:Hide() end
    ns.Dock()
  end)
end
ns.On("BANKFRAME_OPENED", function() openForErrand(ns.BankIsOpen, "grab") end)
ns.On("BANKFRAME_CLOSED", closeErrand)
-- the inbox arrives a moment after MAIL_SHOW; act on the first update
local mailJustOpened = false
ns.On("MAIL_SHOW", function() mailJustOpened = true end)
ns.On("MAIL_INBOX_UPDATE", function()
  if not mailJustOpened then return end
  mailJustOpened = false
  openForErrand(ns.MailIsOpen, "collect")
end)
ns.On("MAIL_CLOSED", function() mailJustOpened = false; closeErrand() end)

ns.On("ADDON_LOADED", function(name)
  if name == "Blizzard_Professions" then hookFrame(ProfessionsFrame); addProfessionsButtons(ProfessionsFrame) end
  if name == "Blizzard_AuctionHouseUI" then hookFrame(AuctionHouseFrame) end
end)
ns.On("SUB_LOGIN", function()
  hookFrame(ProfessionsFrame)
  addProfessionsButtons(ProfessionsFrame)
  hookFrame(AuctionHouseFrame)
end)

-- ---------------------------------------------------------------------------------------------
-- Tree view: the selected plan's component tree, one compact row per part
-- ---------------------------------------------------------------------------------------------
-- Visible tree rows in display order, respecting collapsed nodes.
local function flatten(entry)
  local rows = {}
  local function visit(node, path)
    local key = entry.plan.id .. ":" .. path
    rows[#rows + 1] = { node = node, key = key, entry = entry }
    if (node.choice == "make" or node.isRoot) and #node.children > 0 and not collapsed[key] then
      for i, child in ipairs(node.children) do visit(child, path .. "." .. i) end
    end
  end
  if entry.root then visit(entry.root, "r") end
  return rows
end

local function nodeTooltip(row)
  local n = row.node
  local lines = {}
  local meta = n.buyMeta or {}
  if n.canBuy then
    lines[#lines + 1] = { "Buy " .. n.qty, ns.Money(n.buyTotal) }
    lines[#lines + 1] = { "  per unit", ns.Money(n.buyUnit) }
    lines[#lines + 1] = { "  price from", ns.PriceOrigin(n.buySource, meta) or "?" }
    if meta.short then
      lines[#lines + 1] = ("|cffff8040Only %d listed at the AH: the other %d are priced at the most expensive listing.|r")
        :format(meta.listed or 0, meta.short)
    end
  elseif meta.none then
    lines[#lines + 1] = "|cffff8040None listed at the AH|r (" .. ns.PriceOrigin(nil, meta) .. "), and no vendor sells it."
  else
    lines[#lines + 1] = "No AH or vendor price."
  end
  if n.canMake then
    local m = n.make
    lines[#lines + 1] = { "Make: " .. (n.recipe.name or "?") .. " x" .. n.crafts, ns.Money(n.makeTotal) }
    if n.yield and n.yield ~= 1 then lines[#lines + 1] = { "  yield per craft", n.yield } end
    if n.bonus then
      lines[#lines + 1] = { "  Master Chef: expect", ("~%d results (~%g each)"):format(
        math.floor(n.crafts * n.yield + n.bonus + 0.5), n.expectedYield) }
      if not n.isRoot then lines[#lines + 1] = "  |cffaaaaaaExtras count once they're in your bags.|r" end
    end
    if m.leftoverCredit then lines[#lines + 1] = { "  " .. m.leftover .. " spare, credited", ns.Money(m.leftoverCredit) } end
    if n.crafter and n.crafter ~= ns.CharKey() then lines[#lines + 1] = { "  made by", ns.CharName(n.crafter) } end
    if m.incomplete then lines[#lines + 1] = "Some materials have no price." end
  end
  if n.saving then
    lines[#lines + 1] = { n.saving >= 0 and "Making saves" or "Making costs extra", ns.Money(math.abs(n.saving)) }
  end
  if n.canMake and not n.isRoot then
    local own = n.cast and n.crafts * n.cast
    local text = own and ("%s (%d x %gs)"):format(ns.Duration(own, true), n.crafts, n.cast) or "?"
    if own and n.makeTime and n.makeTime > own then
      text = text .. " + parts " .. ns.Duration(n.makeTime - own, true)
    elseif own and n.makeTime == nil and n.children and #n.children > 0 then
      text = text .. " + parts ?"
    end
    lines[#lines + 1] = { n.choice == "make" and "Adds craft time" or "Making would add", text }
    if n.saving then
      lines[#lines + 1] = { "Making earns", ns.GoldPerHour(ns.Planner.Rate(n.saving, n.makeTime)) }
    end
    local without = ns.Planner.RateWithout(row.entry and row.entry.root, n)
    if without then lines[#lines + 1] = { "Plan without it", ns.GoldPerHour(without) } end
  end
  local r = n.canMake and n.choice == "make" and n.recipe
  if r and r.stations then lines[#lines + 1] = { "Made at", table.concat(r.stations, ", ") } end
  for _, tool in ipairs(r and r.tools or {}) do
    local have = ns.HasTool(ns.ToolItemID(tool))
    lines[#lines + 1] = { "Tool (not used up)", (have and "|cff40ff40" or "|cffff6060") .. tool .. "|r" }
  end
  if n.isRoot then
    local sells = n.expectedQty and n.expectedQty ~= n.qty
      and ("Sells for (~%d expected, after 5%% cut)"):format(math.floor(n.expectedQty + 0.5))
      or "Sells for (after 5% cut)"
    lines[#lines + 1] = { sells, ns.Money(n.revenue) }
    if n.sellUnit then
      lines[#lines + 1] = { "  price from", ns.PriceOrigin(n.sellSource, n.sellMeta) or "?" }
      if n.sellMeta and n.sellMeta.none then
        lines[#lines + 1] = "  |cffff8040None listed at the AH now: priced at the last scan.|r"
      end
    end
    if n.craftProfit then
      lines[#lines + 1] = { "Final craft", ns.SignedMoney(n.craftProfit) }
      lines[#lines + 1] = { "  vs. its parts at market price", ns.Money(n.craftCost) }
      if n.partsProfit and n.partsProfit ~= 0 then
        lines[#lines + 1] = { "Making the parts", ns.SignedMoney(n.partsProfit) }
      end
    end
    lines[#lines + 1] = { "Craft time", ns.Duration(n.time, true) .. " · " .. ns.GoldPerHour(ns.Planner.Rate(n.profit, n.time)) }
    lines[#lines + 1] = { "Profit", n.profit and ns.SignedMoney(n.profit) or "?" }
    if n.craftProfit and n.craftProfit < 0 then
      lines[#lines + 1] = "|cffff8040The final craft loses money: making the parts and selling them would earn "
        .. ns.Money(-n.craftProfit) .. " more.|r"
    end
  elseif n.canMake and n.canBuy then
    lines[#lines + 1] = "Click Make/Buy to switch this part."
  end
  return lines
end

function ns.BuildTreePage(page, width)
  page.hint = "Click Buy or Make to switch a part. Hover for prices. Top row: the plan's profit, ! if its last craft loses."
  local tree = W.List(page, 20, 17, width, function(row)
    row.toggle = CreateFrame("Button", nil, row)
    row.toggle:SetSize(12, 14)
    row.toggleText = W.Text(row.toggle, "GameFontNormalSmall", "CENTER")
    row.toggleText:SetAllPoints()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.saving = W.Text(row, nil, "RIGHT"); row.saving:SetPoint("RIGHT", 0, 0); row.saving:SetWidth(68)
    -- craft time: made parts, the plan's total on its top row, (+what making would add) when bought
    row.time = W.Text(row, "GameFontHighlightSmall", "RIGHT"); row.time:SetPoint("RIGHT", row.saving, "LEFT", -6, 0); row.time:SetWidth(38)
    -- Buy | Make toggle: both choices visible, the current one lit
    row.make = W.FlatButton(row, "Make", 42, 16, "chipOff")
    row.make:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
    row.buy = W.FlatButton(row, "Buy", 36, 16, "chipOff")
    row.buy:SetPoint("RIGHT", row.make, "LEFT", 1, 0)
    row.need = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.need:SetPoint("RIGHT", row.buy, "LEFT", -6, 0); row.need:SetWidth(30)
    -- a plan's top row: its quantity in place of Buy | Make
    row.minus, row.qtyBox, row.plus = qtyStepper(row, function() return row.item and row.item.entry end)
    row.plus:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
    row.qtyBox:SetPoint("RIGHT", row.plus, "LEFT", -2, 0)
    row.minus:SetPoint("RIGHT", row.qtyBox, "LEFT", -6, 0) -- the box's frame art overhangs on the left
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.need, "LEFT", -4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, item)
    local n = item.node
    row.item = item
    local indent = n.depth * 12
    row.toggle:ClearAllPoints(); row.toggle:SetPoint("LEFT", indent, 0)
    local expandable = (n.choice == "make" or n.isRoot) and #n.children > 0
    row.toggleText:SetText(expandable and (collapsed[item.key] and "+" or "–") or "")
    row.toggle:SetScript("OnClick", function()
      if expandable then collapsed[item.key] = not collapsed[item.key] or nil; page:Refresh() end
    end)
    row.icon:ClearAllPoints(); row.icon:SetPoint("LEFT", indent + 14, 0)
    row.icon:SetTexture(ns.ItemIcon(n.itemID))
    local expect = n.isRoot and n.bonus and n.choice == "make"
      and ("  |cffaaaaaa~%d expected|r"):format(math.floor(n.expectedQty + 0.5)) or ""
    row.name:SetText(ns.ItemName(n.itemID) .. expect)
    if n.choice == "buy" and not n.isRoot then row.name:SetTextColor(0.78, 0.76, 0.7) else row.name:SetTextColor(1, 1, 1) end
    row.need:SetText("×" .. n.qty)

    local function seg(b, choice, possible)
      local on = n.choice == choice
      W.StyleButton(b, on and "chipOn" or "chipOff")
      b:SetText((choice == "make" and "Make" or "Buy") .. ((on and n.overridden) and "*" or ""))
      b:SetEnabled((on or possible) and true or false)
      b:SetScript("OnClick", function()
        local entry = item.entry
        if not entry or on or not possible then return end
        ns.SetOverride(entry.plan.id, n.itemID, choice ~= n.auto and choice or nil)
      end)
      local tip
      if on then
        tip = (choice == "make" and "Making this." or "Buying this.") .. (n.overridden and " * means you chose it." or "")
        if choice == "make" and n.held and not n.overridden then
          tip = tip .. " Buying it is cheaper, but you hold its materials, so it's on Make."
        elseif n.steady and not n.overridden then
          tip = tip .. " The other way is now slightly cheaper, but by too little to switch."
        end
      elseif possible then tip = "Click to " .. choice .. " it instead."
      else tip = choice == "make" and "No character of yours knows a recipe for it." or "Not on the Auction House or a vendor." end
      W.Tip(b, choice == "make" and "Make" or "Buy", tip)
    end
    if n.isRoot then
      row.buy:Hide(); row.make:Hide(); row.need:Hide()
      row.qtyBox:Show()
      if not row.qtyBox:HasFocus() then row.qtyBox:SetText(item.entry.plan.qty) end
    else
      row.qtyBox:Hide(); row.need:Show()
      row.buy:Show(); row.make:Show()
      seg(row.buy, "buy", n.canBuy)
      seg(row.make, "make", n.canMake)
    end

    if n.isRoot or n.choice == "make" then
      row.time:SetText(n.canMake and ns.Duration(n.time) or "")
    elseif n.canMake then
      row.time:SetText("|cff888888(+" .. ns.Duration(n.makeTime, true) .. ")|r")
    else
      row.time:SetText("")
    end
    if n.isRoot then
      -- the whole plan's profit, parts included; ! when the final craft on its own loses
      local flag = n.craftProfit and n.craftProfit < 0 and "|cffff8040!|r " or ""
      row.saving:SetText(n.profit and (flag .. ns.SignedMoney(n.profit)) or "")
    else
      row.saving:SetText(n.saving and n.choice == "make" and ns.SignedMoney(n.saving) or "")
    end
    row:SetScript("OnEnter", function(self) W.ItemTooltip(self, n.itemID, nodeTooltip(item)) end)
  end)
  tree:SetPoint("TOPLEFT", 0, 0)

  local empty = W.Text(page, "GameFontDisable", "CENTER")
  empty:SetPoint("TOP", 0, -40)
  empty:SetWidth(width - 20)
  empty:SetWordWrap(true)

  function page:Refresh()
    local entries = scopedEntries()
    if #entries == 0 then
      tree:SetData({})
      empty:SetText("Subassembly plans recipes your characters know. Open each profession window once so it can read them.")
      return
    end
    local rows = {}
    for _, e in ipairs(entries) do
      for _, r in ipairs(flatten(e)) do rows[#rows + 1] = r end
    end
    if #rows == 0 then
      tree:SetData({})
      empty:SetText(#entries == 1 and ("All " .. entries[1].plan.qty .. " made.") or "Everything planned is made.")
      return
    end
    empty:SetText("")
    tree:SetData(rows)
  end
end
