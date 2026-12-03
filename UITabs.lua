-- The Shopping, Queue and Opportunities views of the main window (Tree is in UI.lua).
-- Each builder gets its page frame and the usable width.
local _, ns = ...
local W = ns.W

-- ---------------------------------------------------------------------------------------------
-- Shopping: what to buy at the AH or a vendor, take from the bank, or mail from alts.
-- The errand buttons live in the Next card; this view is the list.
-- ---------------------------------------------------------------------------------------------
local SOURCE_LABEL = { AH = "last scan", quote = "live quote", vendor = "vendor" }

function ns.BuildShoppingPage(page, width)
  local total = W.Text(page, "GameFontHighlight")
  total:SetPoint("TOPLEFT", 4, -5)
  total:SetWidth(width - 150)
  local send = W.FlatButton(page, "Send to Auctionator", 136, 20, "quiet")
  send:SetPoint("TOPRIGHT", 0, -1)
  send:SetScript("OnClick", ns.ExportShoppingList)
  W.Tip(send, "Send to Auctionator", "Creates the Auctionator shopping list \"Subassembly\" with every AH item "
    .. "and quantity. With the Auction House open, Auctionator searches it too.")

  local list = W.List(page, 20, 15, width, function(row)
    row.section = W.Text(row, "GameFontNormal")
    row.section:SetPoint("LEFT", 4, 0)
    row.section:SetPoint("RIGHT", 0, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", 4, 0)
    row.src = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.src:SetPoint("RIGHT", 0, 0); row.src:SetWidth(64)
    row.total = W.Text(row, nil, "RIGHT"); row.total:SetPoint("RIGHT", row.src, "LEFT", -4, 0); row.total:SetWidth(78)
    row.qty = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.qty:SetPoint("RIGHT", row.total, "LEFT", -4, 0); row.qty:SetWidth(32)
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.qty, "LEFT", -4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, item)
    local isSection = item.section ~= nil
    row.section:SetShown(isSection)
    for _, k in ipairs({ "icon", "name", "qty", "total", "src" }) do row[k]:SetShown(not isSection) end
    if isSection then
      row.section:SetText(item.section)
      row:SetScript("OnEnter", nil)
      return
    end
    row.icon:SetTexture(ns.ItemIcon(item.itemID))
    row.name:SetText(ns.ItemName(item.itemID))
    row.qty:SetText("×" .. item.qty)
    row.total:SetText(item.unit and ns.Money(item.unit * item.qty) or (item.kind == "buy" and ns.Money(nil) or ""))
    local src
    if item.kind == "grab" then src = "bank"
    elseif item.kind == "collect" then src = "mailbox"
    elseif item.kind == "incoming" then src = "|cff88bbffon the way|r"
    elseif item.kind == "mail" then src = ns.CharName(item.from == ns.CharKey() and item.to or item.from)
    elseif item.kind == "altbuy" then src = "vendor"
    else
      src = item.source and SOURCE_LABEL[item.source] or "|cffff8040no price|r"
      local q = ns.quotes[item.itemID]
      if q and item.source ~= "quote" and q.available and q.available < item.qty then
        src = "|cffff8040only " .. q.available .. " listed|r"
      end
    end
    row.src:SetText(src or "")
    local lines
    if item.unit then lines = { { "Each", ns.Money(item.unit) }, { "Total", ns.Money(item.unit * item.qty) } } end
    if item.kind == "mail" then
      local me = ns.CharKey()
      if item.from == me then
        lines = { ("Mail it to %s, who crafts with it. Once it's sent, Subassembly counts it as theirs."):format(ns.CharName(item.to)) }
      elseif item.to == me then
        lines = { "On " .. ns.CharName(item.from) .. ": mail it to this character." }
      else
        lines = { ("On %s: mail it to %s, who crafts with it."):format(ns.CharName(item.from), ns.CharName(item.to)) }
      end
    end
    if item.kind == "collect" then lines = { "In your mailbox. Take from mail at any mailbox." } end
    if item.kind == "altbuy" then
      lines = { ("Sold by vendors: %s buys it there for their own crafting, no mail needed."):format(ns.CharName(item.owner)) }
    end
    if item.tool then
      lines = lines or {}
      table.insert(lines, "A tool: one in your bags is enough, and crafting doesn't use it up.")
      src = (src or "") .. " |cff88bbff· tool|r"
    end
    if item.kind == "incoming" then lines = { "Bought or mailed to you; no mailbox has shown it yet." } end
    row:SetScript("OnEnter", function(self) W.ItemTooltip(self, item.itemID, lines) end)
  end)
  list:SetPoint("TOPLEFT", 0, -26)

  function page:Refresh()
    local m = ns.model
    local data = {}
    if m then
      if #m.ahRows > 0 then
        data[#data + 1] = { section = "Auction House" }
        for _, r in ipairs(m.ahRows) do data[#data + 1] = { kind = "buy", itemID = r.itemID, qty = r.qty, unit = r.unit, source = r.source, tool = r.tool } end
      end
      if #m.vendorRows > 0 then
        data[#data + 1] = { section = "Vendor" }
        for _, r in ipairs(m.vendorRows) do data[#data + 1] = { kind = "buy", itemID = r.itemID, qty = r.qty, unit = r.unit, source = r.source, tool = r.tool } end
      end
      local grabs = {}
      for id, n in pairs(m.alloc.grab) do grabs[#grabs + 1] = { kind = "grab", itemID = id, qty = n } end
      if #grabs > 0 then
        data[#data + 1] = { section = "Your bank" }
        for _, g in ipairs(grabs) do data[#data + 1] = g end
      end
      local box = {}
      for id, n in pairs(m.alloc.collect) do box[#box + 1] = { kind = "collect", itemID = id, qty = n } end
      for id, n in pairs(m.alloc.incoming) do box[#box + 1] = { kind = "incoming", itemID = id, qty = n } end
      if #box > 0 then
        data[#data + 1] = { section = "Your mailbox" }
        for _, g in ipairs(box) do data[#data + 1] = g end
      end
      -- mail: one section per sender and recipient; this character's own sends first
      local me, groups = ns.CharKey(), {}
      for from, byTo in pairs(m.alloc.mail) do
        for to, box in pairs(byTo) do
          local g = { from = from, to = to, rows = {} }
          for id, n in pairs(box) do g.rows[#g.rows + 1] = { kind = "mail", itemID = id, qty = n, from = from, to = to } end
          table.sort(g.rows, function(a, b) return a.itemID < b.itemID end)
          if from == me then g.title, g.order = "Send to " .. ns.CharName(to), 0
          elseif to == me then g.title, g.order = "Mail from " .. ns.CharName(from), 1
          else g.title, g.order = ns.CharName(from) .. " mails " .. ns.CharName(to), 2 end
          groups[#groups + 1] = g
        end
      end
      table.sort(groups, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.title < b.title
      end)
      for _, g in ipairs(groups) do
        data[#data + 1] = { section = g.title }
        for _, r in ipairs(g.rows) do data[#data + 1] = r end
      end
      -- vendor reagents an alt buys itself (on that character, at any vendor)
      for who, items in pairs(m.alloc.altBuy or {}) do
        data[#data + 1] = { section = ns.CharName(who) .. " buys from a vendor" }
        for id, n in pairs(items) do data[#data + 1] = { kind = "altbuy", itemID = id, qty = n, owner = who } end
      end
      local scopeName = m.scope and ns.ItemName((function()
        for _, e in ipairs(m.plans) do if e.plan.id == m.scope then return e.plan.itemID end end
      end)()) or ("All " .. #m.plans .. " plans")
      total:SetText(("%s · to buy %s%s"):format(scopeName, ns.Money(m.buyTotal),
        m.unpriced > 0 and ("  |cffff8040+" .. m.unpriced .. " unpriced|r") or ""))
    end
    if #data == 0 then data[1] = { section = "|cff888888Nothing to get: you have everything.|r" }; total:SetText("") end
    list:SetData(data)
    send:SetEnabled(ns.HasAuctionatorLists() and m and #m.ahRows > 0 or false)
    page.hint = "Bags count first, then mail, then bank" .. (ns.settings.useAltInventory and ", then alts." or ".")
  end
end

-- ---------------------------------------------------------------------------------------------
-- Queue: the craft order
-- ---------------------------------------------------------------------------------------------
function ns.BuildQueuePage(page, width)
  page.hint = "Parts first, one profession at a time."
  local keyText = W.Text(page, "GameFontHighlightSmall")
  keyText:SetPoint("TOPLEFT", 4, -6)
  keyText:SetWidth(width - 8)

  local list = W.List(page, 20, 15, width, function(row)
    row.num = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.num:SetPoint("LEFT", 0, 0); row.num:SetWidth(16)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", 22, 0)
    row.status = W.Text(row, nil, "RIGHT"); row.status:SetPoint("RIGHT", 0, 0); row.status:SetWidth(132)
    row.crafts = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.crafts:SetPoint("RIGHT", row.status, "LEFT", -4, 0); row.crafts:SetWidth(32)
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.crafts, "LEFT", -4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, step, i)
    row.num:SetText(i)
    row.icon:SetTexture(step.recipe.output and ns.ItemIcon(step.recipe.output) or step.recipe.icon)
    row.name:SetText(step.recipe.name or "?")
    row.crafts:SetText("×" .. step.crafts)
    local status
    if not step.mine then status = "|cffccaa66on " .. ns.CharName(step.crafter) .. "|r"
    elseif step.ready >= step.crafts then status = "|cff40ff40ready|r"
    elseif step.missingTool then status = "|cffff8040needs " .. step.missingTool .. "|r"
    elseif step.ready > 0 and ns.IsProfessionOpen(step.prof) and ns.MissingStation(step.recipeID) then
      status = "|cffff8040at " .. ns.Article(ns.MissingStation(step.recipeID)) .. "|r"
    elseif step.ready > 0 then status = "|cffffd060" .. step.ready .. " ready now|r"
    else status = "|cff999999needs materials|r" end
    row.status:SetText(status)
    row:SetScript("OnEnter", function(self)
      local lines = { { "Profession", step.prof or "?" } }
      for _, g in ipairs(step.recipe.reagents) do
        lines[#lines + 1] = { ns.ItemName(g[1]), g[2] * step.crafts }
      end
      W.ItemTooltip(self, step.recipe.output, lines)
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -26)

  function page:Refresh()
    local key = GetBindingKey("CLICK SubassemblyCraftButton:LeftButton")
    keyText:SetText(key and ("Craft Next key: |cffffffff" .. key .. "|r")
      or "Bind Craft Next: Esc > Options > Keybindings > AddOns")
    list:SetData(ns.model and ns.model.steps or {})
  end
end

-- ---------------------------------------------------------------------------------------------
-- Opportunities: what your known recipes earn right now
-- ---------------------------------------------------------------------------------------------
function ns.BuildOpportunitiesPage(page, width)
  page.hint = "Profit of the final craft, parts at market price."
  local filter = W.EditBox(page, 150)
  filter:SetPoint("TOPLEFT", 6, -2)
  local fl = W.Text(filter, "GameFontDisableSmall")
  fl:SetPoint("LEFT", 2, 0)
  fl:SetText("filter by name or profession")
  local showAll = W.Check(page, "Unpriced", "Also list recipes with an unpriced part.")
  showAll:SetPoint("LEFT", filter, "RIGHT", 10, 0)
  local info = W.Text(page, "GameFontDisableSmall")
  info:SetPoint("TOPLEFT", 4, -28)
  info:SetWidth(width - 8)
  local read = W.FlatButton(page, "Read", 46, 16, "quiet")
  read:SetPoint("TOPRIGHT", 0, -26)
  read:SetScript("OnClick", function() ns.ReadProfessions() end)
  W.Tip(read, "Read professions", "Opens each profession Subassembly hasn't seen yet, reads its recipes and closes it again.")

  local rows = {}
  local list = W.List(page, 20, 14, width, function(row)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", 4, 0)
    row.plan = W.FlatButton(row, "Plan", 38, 16, "quiet")
    row.plan:SetPoint("RIGHT", 0, 0)
    row.margin = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.margin:SetPoint("RIGHT", row.plan, "LEFT", -4, 0); row.margin:SetWidth(40)
    row.profit = W.Text(row, nil, "RIGHT"); row.profit:SetPoint("RIGHT", row.margin, "LEFT", -4, 0); row.profit:SetWidth(80)
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.profit, "LEFT", -4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, r)
    row.icon:SetTexture(ns.ItemIcon(r.itemID))
    local y = ns.ExpectedYield(r.recipe, ns.CrafterFor(r.recipeID))
    local yield = y ~= 1 and ("  |cffaaaaaa%sx%g|r"):format(y ~= (r.recipe.yield or 1) and "~" or "", y) or ""
    row.name:SetText(ns.ItemName(r.itemID) .. yield)
    row.profit:SetText(r.profit and ns.SignedMoney(r.profit) or "")
    row.margin:SetText(r.margin and (math.floor(r.margin * 100 + 0.5) .. "%") or "")
    row.plan:SetScript("OnClick", function()
      local plan = ns.AddPlan(r.itemID, math.max(1, math.floor(r.recipe.yield or 1)))
      -- show it alongside the rest (a single-plan view would hide it)
      if plan and ns.Scope() then ns.SelectPlan(nil) end
      ns.SelectTab("Tree")
    end)
    row:SetScript("OnEnter", function(self)
      local lines = {
        { "Profession", r.recipe.prof or "?" },
        { "Parts at market price", ns.Money(r.cost) },
        { "Sells for", ns.Money(r.sell) },
        { "Final craft profit", r.profit and ns.SignedMoney(r.profit) or "?" },
      }
      if r.chainProfit and r.chainProfit ~= r.profit then
        lines[#lines + 1] = { "Making the parts too", ns.SignedMoney(r.chainProfit) }
      end
      lines[#lines + 1] = "Per craft. Ranked by the final craft alone: profit from making the parts you could also take by selling them."
      W.ItemTooltip(self, r.itemID, lines)
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -44)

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
    local unread = ns.UnreadProfessions()
    if #unread > 0 then
      local names = {}
      for _, p in ipairs(unread) do names[#names + 1] = p.name end
      info:SetText("|cffff8040Not read yet: " .. table.concat(names, ", ") .. "|r")
      read:Show()
    else
      info:SetText(("%d recipes, %d profitable at today's lowest listings"):format(#data, n))
      read:Hide()
    end
  end
  filter:SetScript("OnTextChanged", function(self) fl:SetShown(self:GetText() == ""); apply() end)
  showAll:SetScript("OnClick", apply)

  function page:Refresh()
    rows = ns.Planner.Opportunities(ns.PlannerContext(), ns.KnownRecipes())
    apply()
  end
end
