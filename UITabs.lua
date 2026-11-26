-- The Shopping, Queue and Opportunities tabs.
local _, ns = ...
local W = ns.W

-- ---------------------------------------------------------------------------------------------
-- Shopping: AH list, vendor list, bank grab, mail from alts
-- ---------------------------------------------------------------------------------------------
local SOURCE_LABEL = { AH = "last scan", quote = "live quote", vendor = "vendor" }

function ns.BuildShoppingPage(page)
  local bx = 4
  local function button(text, width, fn, tip)
    local b = W.Button(page, text, width, 22)
    b:SetPoint("TOPLEFT", bx, -2)
    bx = bx + width + 6
    b:SetScript("OnClick", fn)
    if tip then
      b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM"); GameTooltip:SetText(text, 1, 1, 1)
        GameTooltip:AddLine(tip, nil, nil, nil, true); GameTooltip:Show()
      end)
      b:SetScript("OnLeave", GameTooltip_Hide)
    end
    return b
  end
  local send = button("Send to Auctionator", 150, ns.ExportShoppingList,
    "Creates the Auctionator shopping list \"Subassembly\" with every AH item and quantity. Buy from Auctionator's Shopping tab.")
  local quote = button("Quote at AH", 110, ns.QuoteShoppingList,
    "Walks the real listings for each item and quantity (AH open). Quotes replace the scan price for 10 minutes.")
  local grab = button("Grab from bank", 120, ns.GrabFromBank, "Moves the planned materials from your bank into your bags (bank open).")
  local vendor = button("Buy from vendor", 120, function() ns.BuyFromVendor(false) end,
    "Buys the planned reagents this vendor sells (vendor open).")

  local total = W.Text(page, "GameFontHighlight", "RIGHT")
  total:SetPoint("TOPRIGHT", -8, -6)
  total:SetWidth(260)

  W.Header(page, { { "Item", 340 }, { "Qty", 60, "RIGHT" }, { "Each", 100, "RIGHT" }, { "Total", 110, "RIGHT" },
    { "  Price from", 180 } }, 4, -30)

  local list = W.List(page, 18, 21, 816, function(row)
    row.icon, row.name = W.ItemCell(row, 4, 330)
    row.section = W.Text(row, "GameFontNormal")
    row.section:SetPoint("LEFT", 4, 0)
    row.qty = W.Text(row, nil, "RIGHT"); row.qty:SetPoint("LEFT", 340, 0); row.qty:SetWidth(60)
    row.each = W.Text(row, nil, "RIGHT"); row.each:SetPoint("LEFT", 400, 0); row.each:SetWidth(100)
    row.total = W.Text(row, nil, "RIGHT"); row.total:SetPoint("LEFT", 500, 0); row.total:SetWidth(110)
    row.src = W.Text(row); row.src:SetPoint("LEFT", 620, 0); row.src:SetWidth(170)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, item)
    local isSection = item.section ~= nil
    row.section:SetShown(isSection)
    row.icon:SetShown(not isSection)
    row.name:SetShown(not isSection)
    if isSection then
      row.section:SetText(item.section)
      row.qty:SetText(""); row.each:SetText(""); row.total:SetText(""); row.src:SetText("")
      row:SetScript("OnEnter", nil)
      return
    end
    row.icon:SetTexture(ns.ItemIcon(item.itemID))
    row.name:SetText(ns.ItemName(item.itemID) .. (item.owner and ("  |cffaaaaaa(" .. item.owner .. ")|r") or ""))
    row.qty:SetText(item.qty)
    row.each:SetText(item.unit and ns.Money(item.unit) or "")
    row.total:SetText(item.unit and ns.Money(item.unit * item.qty) or (item.kind == "buy" and ns.Money(nil) or ""))
    local src = item.source and SOURCE_LABEL[item.source] or (item.kind == "buy" and "|cffff8040no price|r" or "")
    local q = item.kind == "buy" and ns.quotes[item.itemID]
    if q and item.source ~= "quote" and q.available and q.available < item.qty then
      src = "|cffff8040only " .. q.available .. " listed|r"
    end
    row.src:SetText(src)
    row:SetScript("OnEnter", function(self) W.ItemTooltip(self, item.itemID) end)
  end)
  list:SetPoint("TOPLEFT", 0, -48)

  local hint = W.Text(page, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 4, 2)
  hint:SetWidth(800)

  function page:Refresh()
    local m = ns.model
    local data = {}
    if m then
      if #m.ahRows > 0 then
        data[#data + 1] = { section = "Buy at the Auction House" }
        for _, r in ipairs(m.ahRows) do data[#data + 1] = { kind = "buy", itemID = r.itemID, qty = r.qty, unit = r.unit, source = r.source } end
      end
      if #m.vendorRows > 0 then
        data[#data + 1] = { section = "Buy from a vendor" }
        for _, r in ipairs(m.vendorRows) do data[#data + 1] = { kind = "buy", itemID = r.itemID, qty = r.qty, unit = r.unit, source = r.source } end
      end
      local grabs = {}
      for id, n in pairs(m.alloc.grab) do grabs[#grabs + 1] = { kind = "grab", itemID = id, qty = n } end
      if #grabs > 0 then
        data[#data + 1] = { section = "Take from your bank" }
        for _, g in ipairs(grabs) do data[#data + 1] = g end
      end
      local mails = {}
      for owner, box in pairs(m.alloc.mail) do
        for id, n in pairs(box) do mails[#mails + 1] = { kind = "mail", itemID = id, qty = n, owner = owner } end
      end
      if #mails > 0 then
        data[#data + 1] = { section = "Mail to this character from your alts" }
        for _, g in ipairs(mails) do data[#data + 1] = g end
      end
      total:SetText(("To buy: %s%s"):format(ns.Money(m.buyTotal),
        m.unpriced > 0 and ("  |cffff8040+" .. m.unpriced .. " unpriced|r") or ""))
    end
    if #data == 0 then data[1] = { section = "|cff888888Nothing to buy: you have everything.|r" } end
    list:SetData(data)
    send:SetEnabled(ns.HasAuctionatorLists() and m and #m.ahRows > 0 or false)
    quote:SetEnabled(AuctionHouseFrame and AuctionHouseFrame:IsShown() or false)
    grab:SetEnabled(ns.BankIsOpen() and m and next(m.alloc.grab) ~= nil or false)
    vendor:SetEnabled(MerchantFrame and MerchantFrame:IsShown() or false)
    local tips = {}
    if not ns.HasAuctionatorLists() then tips[#tips + 1] = "Install Auctionator to send this list to its Shopping tab." end
    tips[#tips + 1] = "Your bags count first, then your bank" .. (ns.settings.useAltInventory and ", then your alts." or ".")
    tips[#tips + 1] = "Crafting only uses what's in your bags."
    hint:SetText(table.concat(tips, "  "))
  end

  for _, ev in ipairs({ "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED",
    "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
    ns.On(ev, function() if page:IsVisible() then page:Refresh() end end)
  end
end

-- ---------------------------------------------------------------------------------------------
-- Queue: the craft order
-- ---------------------------------------------------------------------------------------------
function ns.BuildQueuePage(page)
  local auto = W.Check(page, "Auto-continue",
    "When a batch finishes, start the next one in the same profession without a key press. "
    .. "Turns itself off if the game doesn't allow it.")
  auto:SetPoint("TOPLEFT", 4, -2)
  auto:SetScript("OnClick", function(self)
    ns.settings.autoContinue = self:GetChecked() and true or false
    ns.Fire("SUB_SETTINGS_CHANGED")
  end)
  local keyText = W.Text(page, "GameFontHighlightSmall")
  keyText:SetPoint("LEFT", auto.label, "RIGHT", 24, 0)
  keyText:SetWidth(520)

  W.Header(page, { { "#", 28, "RIGHT" }, { "  Profession", 130 }, { "Recipe", 300 }, { "Crafts", 60, "RIGHT" },
    { "Ready", 60, "RIGHT" }, { "  Status", 220 } }, 4, -30)

  local list = W.List(page, 20, 19, 816, function(row)
    row.num = W.Text(row, nil, "RIGHT"); row.num:SetPoint("LEFT", 0, 0); row.num:SetWidth(28)
    row.prof = W.Text(row); row.prof:SetPoint("LEFT", 36, 0); row.prof:SetWidth(122)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 158, 0)
    row.name = W.Text(row); row.name:SetPoint("LEFT", 178, 0); row.name:SetWidth(278)
    row.crafts = W.Text(row, nil, "RIGHT"); row.crafts:SetPoint("LEFT", 458, 0); row.crafts:SetWidth(60)
    row.ready = W.Text(row, nil, "RIGHT"); row.ready:SetPoint("LEFT", 518, 0); row.ready:SetWidth(60)
    row.status = W.Text(row); row.status:SetPoint("LEFT", 586, 0); row.status:SetWidth(210)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, step, i)
    row.num:SetText(i)
    row.prof:SetText(step.prof or "?")
    row.icon:SetTexture(step.recipe.output and ns.ItemIcon(step.recipe.output) or step.recipe.icon)
    row.name:SetText(step.recipe.name or "?")
    row.crafts:SetText(step.crafts)
    row.ready:SetText(step.mine and step.ready or "-")
    local status
    if not step.mine then status = "|cffccaa66made by " .. ns.CharName(step.crafter) .. "|r"
    elseif step.ready >= step.crafts then status = "|cff40ff40ready|r"
    elseif step.ready > 0 then status = "|cffffd060" .. step.ready .. " now, rest needs materials|r"
    else status = "|cff999999waiting for materials|r" end
    row.status:SetText(status)
    row:SetScript("OnEnter", function(self)
      local lines = {}
      for _, g in ipairs(step.recipe.reagents) do
        lines[#lines + 1] = { ns.ItemName(g[1]), g[2] * step.crafts }
      end
      W.ItemTooltip(self, step.recipe.output, lines)
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -48)

  local hint = W.Text(page, "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 4, 2)
  hint:SetWidth(800)
  hint:SetText("Steps run in this order: parts before what uses them, one profession at a time. "
    .. "The queue updates from your bags, so it carries on after a reload or logout.")

  function page:Refresh()
    auto:SetChecked(ns.settings.autoContinue)
    local key = GetBindingKey("CLICK SubassemblyCraftButton:LeftButton")
    keyText:SetText(key and ("Craft Next key: |cffffffff" .. key .. "|r")
      or "Bind a key: Esc > Options > Keybindings > AddOns > Subassembly > Craft next step")
    list:SetData(ns.model and ns.model.steps or {})
  end
end

-- ---------------------------------------------------------------------------------------------
-- Opportunities: what your known recipes earn right now
-- ---------------------------------------------------------------------------------------------
function ns.BuildOpportunitiesPage(page)
  local filter = W.EditBox(page, 180)
  filter:SetPoint("TOPLEFT", 8, -2)
  local fl = W.Text(filter, "GameFontDisableSmall")
  fl:SetPoint("LEFT", 2, 0)
  fl:SetText("filter by name or profession")
  local showAll = W.Check(page, "Show unpriced")
  showAll:SetPoint("LEFT", filter, "RIGHT", 12, 0)
  local info = W.Text(page, "GameFontHighlightSmall")
  info:SetPoint("LEFT", showAll.label, "RIGHT", 16, 0)
  info:SetWidth(380)

  W.Header(page, { { "Recipe", 300 }, { "  Profession", 120 }, { "Cost", 90, "RIGHT" }, { "Sells", 90, "RIGHT" },
    { "Profit", 90, "RIGHT" }, { "Margin", 60, "RIGHT" } }, 4, -30)

  local rows = {}
  local list = W.List(page, 20, 19, 816, function(row)
    row.icon, row.name = W.ItemCell(row, 4, 290)
    row.prof = W.Text(row); row.prof:SetPoint("LEFT", 304, 0); row.prof:SetWidth(116)
    row.cost = W.Text(row, nil, "RIGHT"); row.cost:SetPoint("LEFT", 420, 0); row.cost:SetWidth(90)
    row.sell = W.Text(row, nil, "RIGHT"); row.sell:SetPoint("LEFT", 510, 0); row.sell:SetWidth(90)
    row.profit = W.Text(row, nil, "RIGHT"); row.profit:SetPoint("LEFT", 600, 0); row.profit:SetWidth(90)
    row.margin = W.Text(row, nil, "RIGHT"); row.margin:SetPoint("LEFT", 690, 0); row.margin:SetWidth(60)
    row.plan = W.Button(row, "Plan", 44, 18)
    row.plan:SetPoint("RIGHT", 0, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, r)
    row.icon:SetTexture(ns.ItemIcon(r.itemID))
    local yield = r.recipe.yield and r.recipe.yield ~= 1 and ("  |cffaaaaaax" .. r.recipe.yield .. "|r") or ""
    row.name:SetText(ns.ItemName(r.itemID) .. yield)
    row.prof:SetText(r.recipe.prof or "")
    row.cost:SetText(ns.Money(r.cost))
    row.sell:SetText(ns.Money(r.sell))
    row.profit:SetText(r.profit and ns.SignedMoney(r.profit) or "")
    row.margin:SetText(r.margin and (math.floor(r.margin * 100 + 0.5) .. "%") or "")
    row.plan:SetScript("OnClick", function()
      ns.AddPlan(r.itemID, math.max(1, math.floor(r.recipe.yield or 1)))
      ns.SelectTab("Plan")
    end)
    row:SetScript("OnEnter", function(self)
      W.ItemTooltip(self, r.itemID, { "Per craft, using the cheapest mix of buying and making each part.",
        "Click Plan to open the full tree." })
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -48)

  local function apply()
    local text = (filter:GetText() or ""):lower()
    local data = {}
    for _, r in ipairs(rows) do
      if (showAll:GetChecked() or r.profit) then
        local name = (ns.ItemName(r.itemID) or ""):lower()
        if text == "" or name:find(text, 1, true) or (r.recipe.prof or ""):lower():find(text, 1, true) then
          data[#data + 1] = r
        end
      end
    end
    list:SetData(data)
    local n = 0
    for _, r in ipairs(data) do if r.profit and r.profit > 0 then n = n + 1 end end
    info:SetText(("%d recipes, %d profitable at today's lowest listings"):format(#data, n))
  end
  filter:SetScript("OnTextChanged", function(self) fl:SetShown(self:GetText() == ""); apply() end)
  showAll:SetScript("OnClick", apply)

  function page:Refresh()
    rows = ns.Planner.Opportunities(ns.PlannerContext(), ns.KnownRecipes())
    apply()
  end
end
