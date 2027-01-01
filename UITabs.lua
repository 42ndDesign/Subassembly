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
  local function labelSend(target)
    send:SetText("Send to " .. target)
    W.Tip(send, "Send to " .. target, ("Creates the %s shopping list \"Subassembly\" with every AH item "
      .. "and quantity. With the Auction House open, %s searches it too."):format(target, target))
  end

  local list = W.List(page, 20, 15, width, function(row)
    row.section = W.Text(row, "GameFontNormal")
    row.section:SetPoint("LEFT", 4, 0)
    row.section:SetPoint("RIGHT", 0, 0)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", 4, 0)
    row.src = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.src:SetPoint("RIGHT", 0, 0); row.src:SetWidth(64)
    row.total = W.Text(row, nil, "RIGHT"); row.total:SetPoint("RIGHT", row.src, "LEFT", -4, 0); row.total:SetWidth(78)
    row.qty = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.qty:SetPoint("RIGHT", row.total, "LEFT", -4, 0); row.qty:SetWidth(32)
    -- Buy on an alt's mail row (keep it there, buy instead); Mail on a row bought that way
    row.swap = W.FlatButton(row, "", 34, 16, "quiet")
    row.swap:SetPoint("RIGHT", row.qty, "LEFT", -2, 0)
    row.swap:SetScript("OnLeave", GameTooltip_Hide)
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.qty, "LEFT", -4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, item)
    local isSection = item.section ~= nil
    row.section:SetShown(isSection)
    for _, k in ipairs({ "icon", "name", "qty", "total", "src" }) do row[k]:SetShown(not isSection) end
    local me = ns.CharKey()
    local kept = item.kind == "buy" and ns.model and ns.model.keptOnAlt and ns.model.keptOnAlt[item.itemID]
    local swap = not isSection and ((item.kind == "mail" and item.from ~= me) and "Buy" or (kept and "Mail")) or nil
    row.swap:SetShown(swap ~= nil)
    row.name:SetPoint("RIGHT", swap and row.swap or row.qty, "LEFT", -4, 0)
    if swap == "Buy" then
      row.swap:SetText("Buy")
      row.swap:SetScript("OnClick", function() ns.SetKeepOnAlt(item.from, item.itemID, true) end)
      row.swap:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Buy instead", 1, 1, 1)
        GameTooltip:AddLine(("Leave %s's %s where they are and buy what's needed instead. Just for the "
          .. "current plans: once they're done, new plans mail it as usual. Mail on the bought row undoes it.")
          :format(ns.CharName(item.from), ns.ItemName(item.itemID)), nil, nil, nil, true)
        GameTooltip:Show()
      end)
    elseif swap == "Mail" then
      ---@cast kept -false swap is "Mail" only when kept is set
      local who = {}
      for _, a in ipairs(kept) do who[#who + 1] = ns.CharName(a.owner) end
      row.swap:SetText("Mail")
      row.swap:SetScript("OnClick", function()
        for _, a in ipairs(kept) do ns.SetKeepOnAlt(a.owner, item.itemID, false) end
      end)
      row.swap:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Mail instead", 1, 1, 1)
        GameTooltip:AddLine(("Use what %s holds again: mail it rather than buy it."):format(table.concat(who, ", ")), nil, nil, nil, true)
        GameTooltip:Show()
      end)
    end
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
      local meta = item.meta or {}
      src = item.source and SOURCE_LABEL[item.source] or "|cffff8040no price|r"
      if meta.short then src = "|cffff8040only " .. (meta.listed or 0) .. " listed|r"
      elseif meta.none and not item.unit then src = "|cffff8040none listed|r" end
    end
    row.src:SetText(src or "")
    local lines
    if item.unit then lines = { { "Each", ns.Money(item.unit) }, { "Total", ns.Money(item.unit * item.qty) } } end
    if item.kind == "buy" then
      local meta = item.meta or {}
      local origin = ns.PriceOrigin(item.source, meta)
      if origin then
        lines = lines or {}
        table.insert(lines, { "Price from", origin })
      end
      if meta.short then
        table.insert(lines, ("|cffff8040Only %d listed at the AH: the rest is priced at the most expensive listing.|r"):format(meta.listed or 0))
      end
    end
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
    if kept then
      lines = lines or {}
      for _, a in ipairs(kept) do
        table.insert(lines, ("Buying instead of mailing %d from %s (Mail to undo)."):format(a.n, ns.CharName(a.owner)))
      end
    end
    row:SetScript("OnEnter", function(self) W.ItemTooltip(self, item.itemID, lines) end)
  end)
  list:SetPoint("TOPLEFT", 0, -26)

  function page:Refresh()
    local m = ns.model
    local data = {}
    if m then
      if #m.ahRows > 0 then
        data[#data + 1] = { section = "Auction House" }
        for _, r in ipairs(m.ahRows) do data[#data + 1] = { kind = "buy", itemID = r.itemID, qty = r.qty, unit = r.unit, source = r.source, meta = r.meta, tool = r.tool } end
      end
      if #m.vendorRows > 0 then
        data[#data + 1] = { section = "Vendor" }
        for _, r in ipairs(m.vendorRows) do data[#data + 1] = { kind = "buy", itemID = r.itemID, qty = r.qty, unit = r.unit, source = r.source, meta = r.meta, tool = r.tool } end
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
    local target = ns.ListTarget()
    labelSend(target or "Auctionator")
    send:SetEnabled(target and m and #m.ahRows > 0 or false)
    page.hint = "Bags count first, then mail, then bank" .. (ns.settings.useAltInventory and ", then alts." or ".")
  end
end

-- ---------------------------------------------------------------------------------------------
-- Queue: the craft order
-- ---------------------------------------------------------------------------------------------
-- A grab tab: two columns of three dots, gold under the mouse.
local GRIP_DIM, GRIP_LIT = { 0.55, 0.55, 0.55, 0.9 }, { 1, 0.82, 0, 1 }
local function gripDots(parent, color)
  local dots = {}
  for k = 0, 5 do
    local d = parent:CreateTexture(nil, "ARTWORK")
    d:SetSize(2, 2)
    d:SetPoint("CENTER", (k % 2 == 0) and -2 or 2, (1 - math.floor(k / 2)) * 4)
    d:SetColorTexture(color[1], color[2], color[3], color[4])
    dots[#dots + 1] = d
  end
  return dots
end

local function gripButton(row)
  local b = CreateFrame("Button", nil, row)
  b:SetSize(14, 18)
  b.dots = gripDots(b, GRIP_DIM)
  b:SetScript("OnEnter", function(self)
    for _, d in ipairs(self.dots) do d:SetColorTexture(GRIP_LIT[1], GRIP_LIT[2], GRIP_LIT[3], GRIP_LIT[4]) end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Drag to reorder", 1, 1, 1)
    GameTooltip:AddLine("A step stays below the steps that make its parts, and above the steps that use what it makes.",
      nil, nil, nil, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function(self)
    for _, d in ipairs(self.dots) do d:SetColorTexture(GRIP_DIM[1], GRIP_DIM[2], GRIP_DIM[3], GRIP_DIM[4]) end
    GameTooltip_Hide()
  end)
  b:RegisterForDrag("LeftButton")
  return b
end

function ns.BuildQueuePage(page, width)
  local keyText = W.Text(page, "GameFontHighlightSmall")
  keyText:SetPoint("TOPLEFT", 4, -6)
  local reset = W.FlatButton(page, "Planner order", 96, 20, "quiet")
  reset:SetPoint("TOPRIGHT", 0, -1)
  reset:SetScript("OnClick", ns.ResetQueueOrder)
  W.Tip(reset, "Planner order", "Forget the order you set: parts first, one profession at a time.")
  page.reset = reset
  local times = W.Text(page, "GameFontHighlightSmall", "RIGHT")
  times:SetWidth(150)
  page.times = times
  local timesTip = CreateFrame("Frame", nil, page)
  timesTip:SetAllPoints(times)
  timesTip:SetScript("OnLeave", GameTooltip_Hide)

  -- Dragging: a copy of the row (the ghost) follows the cursor, and the list makes room where
  -- the step will land, as far as its parts allow. The step itself is dimmed in its new place.
  local drag -- { recipeID, lo, hi, to }
  local list

  -- The steps as they'd be with the dragged one at drag.to.
  local function preview()
    local steps = ns.model and ns.model.steps or {}
    if not drag then return steps end
    local out, moved = {}, nil
    for _, st in ipairs(steps) do
      if st.recipeID == drag.recipeID then moved = st else out[#out + 1] = st end
    end
    if moved then table.insert(out, math.min(drag.to, #out + 1), moved) end
    return out
  end

  local ghost = W.Panel(page, { 0.16, 0.13, 0.08, 0.95 }, W.COLOR.bright)
  ghost:SetSize(width - 24, 20)
  ghost:SetFrameLevel((page:GetFrameLevel() or 0) + 30)
  ghost:Hide()
  local ghostGrip = CreateFrame("Frame", nil, ghost)
  ghostGrip:SetSize(14, 18); ghostGrip:SetPoint("LEFT", 0, 0)
  gripDots(ghostGrip, GRIP_LIT)
  ghost.num = W.Text(ghost, "GameFontNormalSmall", "RIGHT"); ghost.num:SetPoint("LEFT", ghostGrip, "RIGHT", 0, 0); ghost.num:SetWidth(14)
  ghost.icon = ghost:CreateTexture(nil, "ARTWORK"); ghost.icon:SetSize(14, 14); ghost.icon:SetPoint("LEFT", ghost.num, "RIGHT", 6, 0)
  ghost.name = W.Text(ghost, "GameFontHighlight"); ghost.name:SetPoint("LEFT", ghost.icon, "RIGHT", 4, 0)
  ghost.name:SetPoint("RIGHT", -8, 0)
  page.ghost = ghost

  local function dragUpdate()
    if not drag then return end
    local _, cy = GetCursorPosition()
    cy = cy / list:GetEffectiveScale()
    local top, h = list:GetTop(), list.rowHeight
    if not top then return end
    local n = #preview()
    local shown = math.min(list.visible, n - list:Offset())
    -- the ghost is centred on the cursor, kept over the list's rows
    local gy = math.max(0, math.min((shown - 1) * h, top - cy - h / 2))
    ghost:ClearAllPoints()
    ghost:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -gy)
    -- the row under the cursor is where it lands, as near as its parts allow
    local under = list:Offset() + math.floor((top - cy) / h) + 1
    local to = math.min(math.max(under, drag.lo), drag.hi)
    ghost.num:SetText(to)
    if to ~= drag.to then
      drag.to = to
      list:SetData(preview())
    end
  end

  local function endDrag()
    if not drag then return end
    local d = drag
    drag = nil
    page:SetScript("OnUpdate", nil)
    ghost:Hide()
    ns.MoveStepTo(d.recipeID, d.to)
    list:SetData(ns.model and ns.model.steps or {})
  end
  page.EndDrag = endDrag
  page:HookScript("OnHide", endDrag)

  local function startDrag(row, step)
    local lo, hi, from = ns.StepDropRange(step.recipeID)
    if not lo then return end
    GameTooltip_Hide()
    drag = { recipeID = step.recipeID, lo = lo, hi = hi, to = from }
    ghost.icon:SetTexture(row.icon:GetTexture())
    ghost.name:SetText(row.name:GetText())
    ghost.num:SetText(from)
    ghost:Show()
    page:SetScript("OnUpdate", dragUpdate)
    list:SetData(preview())
    dragUpdate()
  end

  list = W.List(page, 20, 15, width, function(row)
    row.grip = gripButton(row); row.grip:SetPoint("LEFT", 0, 0)
    row.num = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.num:SetPoint("LEFT", row.grip, "RIGHT", 0, 0); row.num:SetWidth(14)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", row.num, "RIGHT", 6, 0)
    row.status = W.Text(row, nil, "RIGHT"); row.status:SetPoint("RIGHT", 0, 0); row.status:SetWidth(120)
    row.crafts = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.crafts:SetPoint("RIGHT", row.status, "LEFT", -4, 0); row.crafts:SetWidth(32)
    row.time = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.time:SetPoint("RIGHT", row.crafts, "LEFT", -4, 0); row.time:SetWidth(44)
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row.time, "LEFT", -4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row.grip:SetScript("OnDragStart", function(self) if self.step then startDrag(row, self.step) end end)
    row.grip:SetScript("OnDragStop", endDrag)
  end, function(row, step, i)
    local left, ready = ns.StepLeft(step)
    local pickable = ns.CanPickStep(step) and not ns.batch
    row.grip.step = step
    row.grip:SetShown(not ns.batch)
    row:SetAlpha(drag and drag.recipeID == step.recipeID and 0.35 or 1)
    row.num:SetText(i)
    row:SetScript("OnClick", function()
      if pickable then ns.PickStep(step.recipeID) end
      ns.ShowRecipe(step.recipeID)
    end)
    local cast = ns.CastSeconds(step.recipeID)
    row.time:SetText(ns.Duration((ns.StepSeconds(step))))
    row.icon:SetTexture(step.recipe.output and ns.ItemIcon(step.recipe.output) or step.recipe.icon)
    row.name:SetText(step.recipe.name or "?")
    row.crafts:SetText("×" .. left)
    local status
    if left == 0 then status = "|cff40ff40done|r"
    elseif not step.mine then status = "|cffccaa66on " .. ns.CharName(step.crafter) .. "|r"
    elseif ready >= left then status = "|cff40ff40ready|r"
    elseif step.missingTool then status = "|cffff8040needs " .. step.missingTool .. "|r"
    elseif ready > 0 and ns.IsProfessionOpen(step.prof) and ns.MissingStation(step.recipeID) then
      status = "|cffff8040at " .. ns.Article(ns.MissingStation(step.recipeID)) .. "|r"
    elseif ready > 0 then status = "|cffffd060" .. ready .. " ready now|r"
    else status = "|cff999999needs materials|r" end
    row.status:SetText(status)
    row:SetScript("OnEnter", function(self)
      local lines = { { "Profession", step.prof or "?" },
        { "Craft time", cast and ("%s (%d x %gs)"):format(ns.Duration(cast * left, true), left, cast) or "?" } }
      for _, g in ipairs(step.recipe.reagents) do
        lines[#lines + 1] = { ns.ItemName(g[1]), g[2] * left }
      end
      lines[#lines + 1] = pickable and "|cff88bbffClick to craft it next and show it in the profession window.|r"
        or "|cff88bbffClick to show it in the profession window.|r"
      W.ItemTooltip(self, step.recipe.output, lines)
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -26)

  function page:UpdateTimes()
    local steps = ns.model and ns.model.steps or {}
    local all, ready, unknown = ns.QueueTimes(steps)
    local more = unknown > 0 and "+?" or ""
    times:SetText(#steps > 0 and ("%s%s |cffaaaaaaleft ·|r %s |cffaaaaaaready|r"):format(
      ns.Duration(all, true), more, ns.Duration(ready, true)) or "")
    return unknown
  end

  -- While a recipe is being cast, the times count down with it (a few times a second).
  local ticker = CreateFrame("Frame", nil, page)
  local since = 0
  ticker:SetScript("OnUpdate", function(_, elapsed)
    since = since + elapsed
    if since < 0.2 then return end
    since = 0
    if not ns.CastInProgress() then return end
    page:UpdateTimes()
    if not drag then list:Update() end
  end)
  page.ticker = ticker

  function page:Refresh()
    local key = GetBindingKey("CLICK SubassemblyCraftButton:LeftButton")
    keyText:SetText(key and ("Craft Next key: |cffffffff" .. key .. "|r")
      or "Bind Craft Next: Keybindings > AddOns")
    local ordered = ns.QueueOrder() ~= nil
    reset:SetShown(ordered)
    times:ClearAllPoints()
    if ordered then times:SetPoint("RIGHT", reset, "LEFT", -8, 0) else times:SetPoint("TOPRIGHT", -4, -6) end
    keyText:SetWidth(width - 8 - 150 - (ordered and 104 or 0))
    local unknown = page:UpdateTimes()
    timesTip:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText("Craft time", 1, 1, 1)
      GameTooltip:AddLine("Crafts x cast time for every step, and for what you can craft now with what's in your bags.",
        nil, nil, nil, true)
      if unknown > 0 then
        GameTooltip:AddLine(("%d step%s with no cast time %s left out (+?)."):format(unknown,
          unknown == 1 and "" or "s", unknown == 1 and "is" or "are"), 1, 0.5, 0.25, true)
      end
      GameTooltip:Show()
    end)
    page.hint = ordered and "Your order: Craft Next follows it. Planner order puts it back."
      or "Parts first, one profession at a time. Click a ready step to craft it next, or drag its tab."
    list:SetData(preview())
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
  -- sort: margin (profit over cost), profit per craft, or gold per hour of crafting
  local sortRate = W.FlatButton(page, "Gold/hr", 56, 18, "chipOff")
  sortRate:SetPoint("TOPRIGHT", 0, -3)
  local sortProfit = W.FlatButton(page, "Profit", 50, 18, "chipOff")
  sortProfit:SetPoint("RIGHT", sortRate, "LEFT", -4, 0)
  local sortMargin = W.FlatButton(page, "Margin", 50, 18, "chipOff")
  sortMargin:SetPoint("RIGHT", sortProfit, "LEFT", -4, 0)
  local sortLabel = W.Text(page, "GameFontDisableSmall", "RIGHT")
  sortLabel:SetPoint("RIGHT", sortMargin, "LEFT", -6, 0)
  sortLabel:SetText("Sort")
  W.Tip(sortMargin, "Sort by margin", "Highest profit relative to the parts' cost first.")
  W.Tip(sortProfit, "Sort by profit", "Highest profit per craft first.")
  W.Tip(sortRate, "Sort by gold per hour", "Highest profit per hour of crafting first: the final craft's profit over its cast time.")
  -- second row: the count line, Read (when a profession isn't read), Hide planned
  local hidePlanned = W.Check(page, "Hide planned", "Leave out items you already have a plan for (any plan, finished ones too until you clear them).")
  hidePlanned:SetSize(20, 20)
  -- the label hangs off the box's right: leave room for it and a margin before the edge
  hidePlanned:SetPoint("TOPRIGHT", -((hidePlanned.label:GetStringWidth() or 70) + 2 + 12), -24)
  local info = W.Text(page, "GameFontDisableSmall")
  info:SetPoint("TOPLEFT", 4, -28)
  info:SetWidth(width - 8 - 172) -- clear of Read and Hide planned
  local read = W.FlatButton(page, "Read", 46, 16, "quiet")
  read:SetPoint("RIGHT", hidePlanned, "LEFT", -6, 0)
  read:SetScript("OnClick", function() ns.ReadProfessions() end)
  W.Tip(read, "Read professions", "Opens each profession Subassembly hasn't seen yet, reads its recipes and closes it again.")

  local rows = {}
  local list = W.List(page, 20, 14, width, function(row)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", 4, 0)
    row.plan = W.FlatButton(row, "Plan", 38, 16, "quiet")
    row.plan:SetPoint("RIGHT", 0, 0)
    row.margin = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.margin:SetPoint("RIGHT", row.plan, "LEFT", -4, 0); row.margin:SetWidth(40)
    row.rate = W.Text(row, "GameFontHighlightSmall", "RIGHT"); row.rate:SetPoint("RIGHT", row.margin, "LEFT", -4, 0); row.rate:SetWidth(50)
    row.profit = W.Text(row, nil, "RIGHT"); row.profit:SetPoint("RIGHT", row.rate, "LEFT", -4, 0); row.profit:SetWidth(80)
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
    row.rate:SetText(r.rate and ns.GoldPerHour(r.rate, false, true) or "")
    row:SetScript("OnClick", function() ns.ShowRecipe(r.recipeID) end)
    row.plan:SetScript("OnClick", function()
      local plan = ns.AddPlan(r.itemID, math.max(1, math.floor(r.recipe.yield or 1)))
      -- show it alongside the rest (a single-plan view would hide it)
      if plan and ns.Scope() then ns.SelectPlan(nil) end
      ns.SelectTab("Tree")
    end)
    row:SetScript("OnEnter", function(self)
      local lines = { ---@type (string|table)[]
        { "Profession", r.recipe.prof or "?" },
        { "Parts at market price", ns.Money(r.cost) },
        { "Sells for", ns.Money(r.sell) },
        { "Final craft profit", r.profit and ns.SignedMoney(r.profit) or "?" },
        { "Craft time", ns.Duration(r.time, true) .. " · " .. ns.GoldPerHour(r.rate) },
      }
      if r.chainProfit and r.chainProfit ~= r.profit then
        lines[#lines + 1] = { "Making the parts too", ns.SignedMoney(r.chainProfit) }
        lines[#lines + 1] = { "  craft time", ns.Duration(r.chainTime, true) .. " · " .. ns.GoldPerHour(r.chainRate) }
      end
      lines[#lines + 1] = "Per craft. Ranked by the final craft alone: profit from making the parts you could also take by selling them."
      lines[#lines + 1] = "|cff88bbffClick to show it in the profession window.|r"
      W.ItemTooltip(self, r.itemID, lines)
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -44)

  local function byMargin(a, b)
    local ma, mb = a.margin or -math.huge, b.margin or -math.huge
    if ma ~= mb then return ma > mb end
    local pa, pb = a.profit or -math.huge, b.profit or -math.huge
    if pa ~= pb then return pa > pb end
    return (a.recipe.name or "") < (b.recipe.name or "")
  end

  local function byRate(a, b)
    local ra, rb = a.rate or -math.huge, b.rate or -math.huge
    if ra ~= rb then return ra > rb end
    return byMargin(a, b)
  end

  local function apply()
    local text = (filter:GetText() or ""):lower()
    local planned = {}
    if not ns.settings.opportunityShowPlanned then
      for _, p in ipairs(ns.Plans()) do planned[p.itemID] = true end
    end
    hidePlanned:SetChecked(not ns.settings.opportunityShowPlanned)
    local data = {}
    for _, r in ipairs(rows) do
      if (showAll:GetChecked() or r.profit) and not planned[r.itemID] then
        local name = (ns.ItemName(r.itemID) or ""):lower()
        if text == "" or name:find(text, 1, true) or (r.recipe.prof or ""):lower():find(text, 1, true) then
          data[#data + 1] = r
        end
      end
    end
    local s = ns.settings.opportunitySort
    local sortBy = (s == "profit" or s == "rate") and s or "margin"
    if sortBy == "margin" then table.sort(data, byMargin) -- the planner ranks by profit
    elseif sortBy == "rate" then table.sort(data, byRate) end
    W.StyleButton(sortMargin, sortBy == "margin" and "chipOn" or "chipOff")
    W.StyleButton(sortProfit, sortBy == "profit" and "chipOn" or "chipOff")
    W.StyleButton(sortRate, sortBy == "rate" and "chipOn" or "chipOff")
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
  hidePlanned:SetScript("OnClick", function(self)
    ns.settings.opportunityShowPlanned = not self:GetChecked()
    apply()
  end)
  sortMargin:SetScript("OnClick", function() ns.settings.opportunitySort = "margin"; apply() end)
  sortProfit:SetScript("OnClick", function() ns.settings.opportunitySort = "profit"; apply() end)
  sortRate:SetScript("OnClick", function() ns.settings.opportunitySort = "rate"; apply() end)

  function page:Refresh()
    rows = ns.Planner.Opportunities(ns.Prices(), ns.KnownRecipes())
    apply()
  end
end

-- ---------------------------------------------------------------------------------------------
-- Lists: saved end products with a target stock; plan them in full or restock what's short
-- ---------------------------------------------------------------------------------------------
local LIST_MENU_ROWS = 12 -- more scroll with the mouse wheel

function ns.BuildListsPage(page, width)
  page.hint = "Targets are what you want in stock, counting your auctions."
  local rowW = width - 24

  -- list picker, Rename, Delete
  local sel = CreateFrame("Button", nil, page, W.BACKDROP_TEMPLATE)
  W.SetBackdrop(sel, W.COLOR.panel, W.COLOR.dimTrim)
  sel:SetSize(width - 132, 22)
  sel:SetPoint("TOPLEFT", 0, -1)
  local selHl = sel:CreateTexture(nil, "HIGHLIGHT"); selHl:SetAllPoints(); selHl:SetColorTexture(1, 0.85, 0.4, 0.06)
  sel.arrow = sel:CreateTexture(nil, "ARTWORK")
  sel.arrow:SetTexture("Interface\\Buttons\\Arrow-Down-Up")
  sel.arrow:SetSize(12, 12)
  sel.arrow:SetPoint("RIGHT", -6, -2)
  sel.name = W.Text(sel, "GameFontNormal")
  sel.name:SetPoint("LEFT", 6, 0)
  sel.sub = W.Text(sel, "GameFontDisableSmall", "RIGHT")
  sel.sub:SetPoint("RIGHT", sel.arrow, "LEFT", -6, 0)
  sel.name:SetPoint("RIGHT", sel.sub, "LEFT", -6, 0)
  W.Tip(sel, "Lists", "Switch list, save your current plans as a list, or start an empty one.")

  local rename = W.FlatButton(page, "Rename", 60, 22, "quiet")
  rename:SetPoint("LEFT", sel, "RIGHT", 6, 0)
  local delete = W.FlatButton(page, "Delete", 60, 22, "quiet")
  delete:SetPoint("LEFT", rename, "RIGHT", 6, 0)
  W.Tip(delete, "Delete list", "Click twice to delete this list. Your plans stay as they are.")

  local nameBox = W.EditBox(page, width - 140)
  nameBox:SetPoint("TOPLEFT", 6, -2)
  nameBox:Hide()
  nameBox:SetScript("OnEnterPressed", function(self)
    local l = ns.SelectedList()
    if l then ns.RenameList(l.id, self:GetText()) end
    self:ClearFocus()
  end)
  nameBox:SetScript("OnEditFocusLost", function(self) self:Hide(); sel:Show() end)
  rename:SetScript("OnClick", function()
    local l = ns.SelectedList()
    if not l then return end
    sel:Hide()
    nameBox:SetText(l.name)
    nameBox:Show()
    nameBox:SetFocus()
    nameBox:HighlightText()
  end)

  local armed -- Delete asks for a second click
  delete:SetScript("OnClick", function(self)
    local l = ns.SelectedList()
    if not l then return end
    if armed == l.id then
      armed = nil
      ns.DeleteList(l.id)
      return
    end
    armed = l.id
    self:SetText("Sure?")
    C_Timer.After(3, function() if armed == l.id then armed = nil; self:SetText("Delete") end end)
  end)

  -- the picker's menu
  local menu = W.Menu(page)
  menu:SetWidth(width)
  menu:SetPoint("TOPLEFT", sel, "BOTTOMLEFT", 0, -2)
  menu:EnableMouse(true)
  menu:Hide()
  menu.rows = {}
  for i = 1, LIST_MENU_ROWS do
    local row = CreateFrame("Button", nil, menu)
    row:SetSize(width - 12, 20)
    row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 20)
    local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.07)
    row.sel = row:CreateTexture(nil, "BACKGROUND"); row.sel:SetAllPoints(); row.sel:SetColorTexture(1, 0.82, 0, 0.12)
    row.sub = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.sub:SetPoint("RIGHT", -4, 0); row.sub:SetWidth(120)
    row.name = W.Text(row, "GameFontHighlight"); row.name:SetPoint("LEFT", 4, 0); row.name:SetPoint("RIGHT", row.sub, "LEFT", -4, 0)
    menu.rows[i] = row
  end
  local offset = 0
  local more = W.Text(menu, "GameFontDisableSmall")
  menu:EnableMouseWheel(true)
  menu:SetScript("OnMouseWheel", function(self, delta)
    offset = math.max(0, math.min(#ns.Lists() - LIST_MENU_ROWS, offset - delta * 3))
    self:Refresh()
  end)
  local fromPlans = W.FlatButton(menu, "Save current plans as a list", 190, 20, "quiet")
  local newList = W.FlatButton(menu, "+ New empty list", 120, 20, "quiet")
  fromPlans:SetScript("OnClick", function() menu:Hide(); ns.SaveListFromPlans() end)
  newList:SetScript("OnClick", function() menu:Hide(); ns.CreateList() end)
  W.Tip(fromPlans, "Save current plans as a list", "A new list with every item you have planned, its planned amount as the target.")
  function menu:Refresh()
    local lists = ns.Lists()
    local cur = ns.SelectedList()
    local shown = math.min(#lists, LIST_MENU_ROWS)
    offset = math.max(0, math.min(offset, #lists - LIST_MENU_ROWS))
    for i, row in ipairs(self.rows) do
      local l = lists[offset + i]
      if l and i <= shown then
        row.name:SetText(l.name)
        row.sub:SetText(#l.items .. (#l.items == 1 and " item" or " items"))
        row.sel:SetShown(cur and cur.id == l.id)
        row:SetScript("OnClick", function() menu:Hide(); ns.SelectList(l.id) end)
        row:Show()
      else
        row:Hide()
      end
    end
    local y = -6 - shown * 20 - (shown > 0 and 6 or 0)
    if #lists > LIST_MENU_ROWS then
      more:SetText(("Lists %d-%d of %d · scroll for more"):format(offset + 1, offset + LIST_MENU_ROWS, #lists))
      more:ClearAllPoints(); more:SetPoint("TOPLEFT", 10, y + 2)
      more:Show()
      y = y - 14
    else
      more:Hide()
    end
    fromPlans:ClearAllPoints(); fromPlans:SetPoint("TOPLEFT", 6, y)
    newList:ClearAllPoints(); newList:SetPoint("LEFT", fromPlans, "RIGHT", 6, 0)
    fromPlans:SetEnabled(#ns.Plans() > 0)
    self:SetHeight(-y + 26)
  end
  sel:SetScript("OnClick", function()
    if menu:IsShown() then menu:Hide() else menu:Refresh(); menu:Show() end
  end)
  page:HookScript("OnHide", function() menu:Hide() end)

  -- what's counted
  local counted = W.Text(page, "GameFontDisableSmall")
  counted:SetPoint("TOPLEFT", 4, -30)
  counted:SetWidth(width - 8)

  -- columns, right to left: remove, to make, have (your auctions included), target, profit per craft
  local COLS = { { "make", 54 }, { "have", 44 }, { "target", 50 }, { "profit", 100 } }
  local function placeColumns(parent, cells, removeW)
    local x = -removeW - 2
    for _, c in ipairs(COLS) do
      cells[c[1]]:SetPoint("RIGHT", parent, "RIGHT", x, 0)
      cells[c[1]]:SetWidth(c[2] - 4)
      x = x - c[2]
    end
    return x
  end
  local header = CreateFrame("Frame", nil, page)
  header:SetSize(rowW, 16)
  header:SetPoint("TOPLEFT", 0, -46)
  local hcells = {}
  for _, c in ipairs(COLS) do hcells[c[1]] = W.Text(header, "GameFontNormalSmall", "RIGHT") end
  hcells.make:SetText("To make"); hcells.have:SetText("Have"); hcells.target:SetText("Target")
  hcells.profit:SetText("Profit")
  local hname = W.Text(header, "GameFontNormalSmall")
  hname:SetPoint("LEFT", 4, 0)
  hname:SetText("Item")
  placeColumns(header, hcells, 18)

  local function addCursorItem()
    local kind, itemID = GetCursorInfo()
    if kind ~= "item" or not itemID then return end
    ClearCursor()
    local l = ns.SelectedList() or ns.CreateList()
    if not ns.AddToList(l.id, itemID) then ns.Print(ns.ItemName(itemID) .. " is already on the list.") end
  end

  local list
  list = W.List(page, 20, 10, width, function(row)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(14, 14); row.icon:SetPoint("LEFT", 4, 0)
    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.remove:SetSize(18, 18); row.remove:SetPoint("RIGHT", 0, 0)
    row.make = W.Text(row, nil, "RIGHT")
    row.have = W.Text(row, nil, "RIGHT")
    row.profit = W.Text(row, nil, "RIGHT")
    row.target = W.EditBox(row, 40, true)
    row.target:SetJustifyH("RIGHT")
    row.target:SetHeight(18)
    local left = placeColumns(row, row, 18)
    -- narrower than its column (InputBoxTemplate's border reaches past the frame), so it keeps clear of Profit
    row.target:SetWidth(34)
    row.name = W.Text(row)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", left - 4, 0)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnReceiveDrag", addCursorItem)
    row:SetScript("OnMouseUp", function() if GetCursorInfo() == "item" then addCursorItem() end end)
    local function applyTarget(self)
      local l, item = ns.SelectedList(), row.item
      local n = tonumber(self:GetText())
      if l and item and n and n > 0 and n ~= item.target then ns.SetListTarget(l.id, item.itemID, n)
      elseif item then self:SetText(item.target) end
    end
    row.target:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    row.target:SetScript("OnEditFocusLost", applyTarget)
    row.target:SetScript("OnEscapePressed", function(self)
      if row.item then self:SetText(row.item.target) end
      self:ClearFocus()
    end)
  end, function(row, r)
    row.item = r
    row.icon:SetTexture(ns.ItemIcon(r.itemID))
    local opp = r.opp
    local loses = opp and opp.profit and opp.profit < 0
    row.name:SetText((loses and "|cffff8040!|r " or "") .. ns.ItemName(r.itemID))
    row.profit:SetText(opp and opp.profit and ns.SignedMoney(opp.profit) or "")
    if not row.target:HasFocus() then row.target:SetText(r.target) end
    local s = r.stock
    row.have:SetText(s.have + s.ah) -- what's on the AH counts toward the target like the rest
    local line = r.line
    local make
    if not line then
      make = (r.short or 0) > 0 and "|cffff8040no recipe|r" or "|cff9d968astocked|r"
    elseif line.short <= 0 then make = "|cff9d968astocked|r"
    elseif line.add <= 0 then make = "|cff88bbffplanned|r"
    elseif r.skip then make = "|cff9d968askipped|r"
    else make = "|cffffd100" .. line.short .. "|r" end
    row.make:SetText(make)
    row.remove:SetScript("OnClick", function()
      local l = ns.SelectedList()
      if l then ns.SetListTarget(l.id, r.itemID, 0) end
    end)
    row:SetScript("OnEnter", function(self)
      local lines = { { "Target", r.target } } ---@type (string|table)[]
      if s.bags > 0 then lines[#lines + 1] = { "Bags", s.bags } end
      if s.bank > 0 then lines[#lines + 1] = { "Bank", s.bank } end
      if s.mail > 0 then lines[#lines + 1] = { "Mail", s.mail } end
      for _, a in ipairs(s.altBy) do lines[#lines + 1] = { ns.CharName(a.owner), a.n } end
      for _, a in ipairs(s.ahBy) do lines[#lines + 1] = { "On AH (" .. ns.CharName(a.owner) .. ")", a.n } end
      if (s.bound or 0) > 0 then lines[#lines + 1] = { "Soulbound (not counted)", s.bound } end
      if (r.used or 0) > 0 then lines[#lines + 1] = { "Parts for your plans (not counted)", r.used } end
      if line and line.short > 0 then
        local made = line.crafts * r.unit
        local more = ""
        if r.expected > r.unit then
          more = (" (~%d with Master Chef)"):format(math.floor(line.crafts * r.expected + 0.5))
        end
        lines[#lines + 1] = ("Short %d: %d craft%s, making %d%s."):format(line.short, line.crafts,
          line.crafts == 1 and "" or "s", made, more)
        if line.planned > 0 then
          lines[#lines + 1] = ("Your plan already has %d craft%s left."):format(line.planned, line.planned == 1 and "" or "s")
        end
      elseif not line and (r.short or 0) > 0 then
        lines[#lines + 1] = "None of your characters knows a recipe for it, so Restock skips it."
      end
      if r.skip then
        local l, why = ns.SelectedList()
        local minText = l and l.minimum or "?"
        if r.skip == "unpriced" then why = "it has no price, so it can't be checked against the minimum (" .. minText .. ")"
        elseif r.skip == "margin" then why = ("its %d%% margin is under the minimum (%s)"):format(math.floor(opp.margin * 100 + 0.5), minText)
        else why = ns.Money(opp.profit, true) .. " a craft is under the minimum (" .. minText .. ")" end
        lines[#lines + 1] = "|cffff8040Restock skips it: " .. why .. ".|r"
      end
      if opp and opp.profit then
        -- the figures Opportunities shows for the same recipe
        lines[#lines + 1] = { "Parts at market price", ns.Money(opp.cost) }
        lines[#lines + 1] = { "Sells for", ns.Money(opp.sell) }
        lines[#lines + 1] = { "Profit per craft", ns.SignedMoney(opp.profit) }
        if opp.margin then lines[#lines + 1] = { "Margin", math.floor(opp.margin * 100 + 0.5) .. "%" } end
        lines[#lines + 1] = { "Craft time", ns.Duration(opp.time, true) .. " · " .. ns.GoldPerHour(opp.rate) }
        if opp.chainProfit and opp.chainProfit ~= opp.profit then
          lines[#lines + 1] = { "Making the parts too", ns.SignedMoney(opp.chainProfit) }
        end
        if loses then
          lines[#lines + 1] = "|cffff8040One craft loses money at today's prices.|r"
        end
      elseif r.recipe then
        lines[#lines + 1] = "|cff9d968aNo price for it or one of its parts, so its profit is unknown.|r"
      end
      if r.addedBy then lines[#lines + 1] = "Added by " .. r.addedBy end
      W.ItemTooltip(self, r.itemID, lines)
    end)
  end)
  list:SetPoint("TOPLEFT", 0, -64)
  list:EnableMouse(true)
  list:SetScript("OnReceiveDrag", addCursorItem)
  list:SetScript("OnMouseUp", function() if GetCursorInfo() == "item" then addCursorItem() end end)

  -- adding: search your craftable items by name, add your plans, or drop an item on the list
  local SEARCH_ROWS = 8
  local search = W.EditBox(page, width - 150)
  search:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 6, -4)
  local placeholder = W.Text(search, "GameFontDisableSmall")
  placeholder:SetPoint("LEFT", 2, 0)
  placeholder:SetText("Add an item you craft: type part of its name")
  local addPlans = W.FlatButton(page, "+ Current plans", 128, 20, "quiet")
  addPlans:SetPoint("LEFT", search, "RIGHT", 8, 0)
  W.Tip(addPlans, "Add current plans", "Adds every item you have planned that isn't on this list yet, "
    .. "its planned amount as the target.")
  addPlans:SetScript("OnClick", function()
    local l = ns.SelectedList() or ns.CreateList()
    local n = ns.AddPlansToList(l.id)
    ns.Print(n > 0 and ("added %d planned item%s to \"%s\"."):format(n, n == 1 and "" or "s", l.name)
      or "every planned item is already on the list.")
  end)

  -- the suggestions open upward, over the list
  local drop = W.Menu(page)
  drop:SetWidth(width - 20)
  drop:SetPoint("BOTTOMLEFT", search, "TOPLEFT", -6, 2)
  drop:Hide()
  drop.rows = {}
  local results, picked = {}, 1
  local function addResult(r)
    if not r then return end
    local l = ns.SelectedList() or ns.CreateList()
    if not ns.AddToList(l.id, r.itemID) then ns.Print(r.name .. " is already on the list.") end
    search:SetText("")
    drop:Hide()
  end
  for i = 1, SEARCH_ROWS do
    local row = CreateFrame("Button", nil, drop)
    row:SetSize(width - 32, 20)
    row:SetPoint("TOPLEFT", 6, -6 - (i - 1) * 20)
    local hl = row:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(1, 1, 1, 0.07)
    row.sel = row:CreateTexture(nil, "BACKGROUND"); row.sel:SetAllPoints(); row.sel:SetColorTexture(1, 0.82, 0, 0.12)
    row.icon = row:CreateTexture(nil, "ARTWORK"); row.icon:SetSize(16, 16); row.icon:SetPoint("LEFT", 2, 0)
    row.prof = W.Text(row, "GameFontDisableSmall", "RIGHT"); row.prof:SetPoint("RIGHT", -4, 0); row.prof:SetWidth(110)
    row.name = W.Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0); row.name:SetPoint("RIGHT", row.prof, "LEFT", -4, 0)
    row:SetScript("OnClick", function(self) addResult(self.result) end)
    row:SetScript("OnEnter", function(self) if self.result then W.ItemTooltip(self, self.result.itemID) end end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    drop.rows[i] = row
  end
  drop.more = W.Text(drop, "GameFontDisableSmall")
  local function showResults()
    local total
    results, total = ns.SearchCraftable(search:GetText(), SEARCH_ROWS, ns.SelectedList())
    picked = math.max(1, math.min(picked, #results))
    local text = strtrim(search:GetText() or "")
    if text == "" then drop:Hide() return end
    local n = math.max(1, #results)
    for i, row in ipairs(drop.rows) do
      local r = results[i]
      row.result = r
      if r then
        row.icon:SetTexture(ns.ItemIcon(r.itemID))
        row.name:SetText(r.onList and ("|cff9d968a" .. r.name .. "|r") or r.name)
        row.prof:SetText(r.onList and "on the list" or (r.prof or ""))
        row.sel:SetShown(i == picked)
        row:Show()
      elseif i == 1 then
        row.icon:SetTexture(nil)
        row.name:SetText("|cff9d968aNothing you can craft matches.|r")
        row.prof:SetText("")
        row.sel:Hide()
        row:Show()
      else
        row:Hide()
      end
    end
    local h = 12 + n * 20
    if (total or 0) > #results then
      drop.more:SetText(("%d more: keep typing to narrow it down"):format(total - #results))
      drop.more:ClearAllPoints(); drop.more:SetPoint("TOPLEFT", 10, -6 - n * 20 - 2)
      drop.more:Show()
      h = h + 14
    else
      drop.more:Hide()
    end
    drop:SetHeight(h)
    drop:Show()
  end
  search:SetScript("OnTextChanged", function(self)
    placeholder:SetShown(self:GetText() == "")
    picked = 1
    showResults()
  end)
  search:SetScript("OnEnterPressed", function(self)
    if #results > 0 then addResult(results[picked]) else self:ClearFocus() end
  end)
  search:SetScript("OnEscapePressed", function(self) self:SetText(""); drop:Hide(); self:ClearFocus() end)
  -- Up / Down pick a suggestion, Tab moves down
  search:SetScript("OnArrowPressed", function(_, key)
    if key == "UP" then picked = math.max(1, picked - 1) elseif key == "DOWN" then picked = math.min(#results, picked + 1) end
    if drop:IsShown() then showResults() end
  end)
  search:SetScript("OnTabPressed", function()
    picked = picked >= #results and 1 or picked + 1
    if drop:IsShown() then showResults() end
  end)
  search:SetScript("OnEditFocusLost", function()
    -- a click on a suggestion lands before the box loses focus; hide afterwards
    C_Timer.After(0.2, function() if not search:HasFocus() then drop:Hide() end end)
  end)
  page:HookScript("OnHide", function() drop:Hide() end)
  W.Tip(search, "Add an item", "Type part of the name of anything your characters can craft and pick it "
    .. "(Up/Down and Enter work too). You can also drag an item from your bags onto the list.")

  local empty = W.Text(page, "GameFontDisable", "CENTER")
  empty:SetPoint("TOP", list, "TOP", -12, -50)
  empty:SetWidth(width - 60)
  empty:SetWordWrap(true)
  empty:SetText("Nothing on this list yet.\n\nType below to find something you craft, add your current plans, "
    .. "or drag an item from your bags onto the list.")

  -- actions
  local full = W.FlatButton(page, "Plan full amounts", 124, 24, "quiet")
  full:SetPoint("BOTTOMLEFT", 0, 0)
  local restock = W.FlatButton(page, "Restock", 92, 24, "quiet")
  restock:SetPoint("BOTTOMRIGHT", 0, 0)
  -- Restock's minimum for this list: a profit per craft ("5g") or a margin ("15%")
  local minBox = W.EditBox(page, 50)
  minBox:SetHeight(20)
  minBox:SetJustifyH("RIGHT")
  minBox:SetPoint("RIGHT", restock, "LEFT", -8, 0)
  local minHint = W.Text(minBox, "GameFontDisableSmall", "RIGHT")
  minHint:SetPoint("RIGHT", -2, 0)
  minHint:SetText("Min")
  local function showMinimum()
    local l = ns.SelectedList()
    if not minBox:HasFocus() then minBox:SetText(l and l.minimum or "") end
    minHint:SetShown(minBox:GetText() == "")
    minBox:SetEnabled(l ~= nil)
  end
  minBox:SetScript("OnTextChanged", function(self) minHint:SetShown(self:GetText() == "") end)
  minBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  minBox:SetScript("OnEscapePressed", function(self)
    local l = ns.SelectedList()
    self:SetText(l and l.minimum or "")
    self:ClearFocus()
  end)
  minBox:SetScript("OnEditFocusLost", function(self)
    local l = ns.SelectedList()
    if not l then return end
    if not ns.SetListMinimum(l.id, self:GetText()) then
      ns.Print(("can't read \"%s\" as a minimum: type a profit per craft like 5g or 50s, or a margin like 15%%."):format(self:GetText()))
    end
    self:SetText(l.minimum or "")
  end)
  W.Tip(minBox, "Restock minimum", "Restock skips items that earn less than this per craft, and lists them as skipped. "
    .. "Type a profit per craft (5g, 1g 50s, 75s) or a margin (15%). 0 skips only what loses money; empty plans everything. "
    .. "Saved with this list. Plan full amounts ignores it.")
  local summary = W.Text(page, "GameFontHighlightSmall", "CENTER")
  summary:SetWordWrap(true)
  summary:SetPoint("LEFT", full, "RIGHT", 6, 0)
  summary:SetPoint("RIGHT", minBox, "LEFT", -10, 0)
  full:SetScript("OnClick", function() local l = ns.SelectedList(); if l then ns.PlanList(l.id, true) end end)
  restock:SetScript("OnClick", function() local l = ns.SelectedList(); if l then ns.PlanList(l.id, false) end end)
  W.Tip(full, "Plan full amounts", "Plan every item at its target, in whole crafts, whatever you have. "
    .. "A plan you already have for an item is raised to cover it, never lowered.")
  W.Tip(restock, "Restock", "Plan what's short of each target: target minus bags, bank, mail, alts and your auctions, "
    .. "in whole crafts. Cooking counts on your Master Chef extras. A plan you already have is raised to cover it, never lowered. "
    .. "What your alts hold of a list's items, up to the target, stays there: it's never mailed over as parts for other crafts. "
    .. "Profit is the final craft at today's prices, the same as Opportunities. "
    .. "With a minimum set (the box to the left), items that earn less are skipped.")

  function page:Refresh()
    local l = ns.SelectedList()
    local rows = ns.ListRows(l)
    local short, stocked, planned, skipped = 0, 0, 0, 0
    for _, r in ipairs(rows) do
      if r.skip then skipped = skipped + 1
      elseif r.line and r.line.short > 0 and r.line.add > 0 then short = short + 1
      elseif r.line and r.line.short > 0 then planned = planned + 1
      elseif (r.line and r.line.short <= 0) or (not r.line and (r.short or 0) <= 0) then stocked = stocked + 1 end
    end
    if l then
      sel.name:SetText(l.name)
      sel.sub:SetText(#l.items .. (#l.items == 1 and " item" or " items"))
    else
      sel.name:SetText("|cff9d968aNo lists yet|r")
      sel.sub:SetText("")
    end
    rename:SetEnabled(l ~= nil)
    delete:SetEnabled(l ~= nil)
    if armed ~= (l and l.id) then armed = nil; delete:SetText("Delete") end

    local where = { "bags", "bank", "mail" }
    if ns.AltSourceName() then where[#where + 1] = "alts" end
    local _, oldest = ns.AuctionCounts({})
    where[#where + 1] = oldest and ("your auctions (seen " .. ns.Ago(time() - oldest) .. ")")
      or "your auctions (open the AH to read them)"
    counted:SetText("Counted: " .. table.concat(where, ", "))

    list:SetData(rows)
    empty:SetShown(#rows == 0)
    addPlans:SetEnabled(#ns.Plans() > 0)
    local parts = {}
    if short > 0 then parts[#parts + 1] = short .. " short" end
    if planned > 0 then parts[#parts + 1] = planned .. " planned" end
    if skipped > 0 then parts[#parts + 1] = "|cff9d968a" .. skipped .. " skipped|r" end
    if stocked > 0 then parts[#parts + 1] = stocked .. " stocked" end
    local text = table.concat(parts, ", ")
    local earn = ns.Planner.ListProfit(rows)
    if earn.crafts > 0 or earn.unpriced > 0 then
      local notes = {}
      if earn.losing > 0 then notes[#notes + 1] = ("|cffff8040%d lose%s money|r"):format(earn.losing, earn.losing == 1 and "s" or "") end
      if earn.unpriced > 0 then notes[#notes + 1] = ("|cff9d968a%d unpriced|r"):format(earn.unpriced) end
      text = text .. "\nRestock earns " .. ns.SignedMoney(earn.total)
        .. (#notes > 0 and (" (" .. table.concat(notes, ", ") .. ")") or "")
    end
    summary:SetText(l and (#rows == 0 and "|cff9d968aEmpty list|r" or text) or "")
    full:SetEnabled(l ~= nil and #rows > 0)
    restock:SetEnabled(short > 0)
    showMinimum()
    if menu:IsShown() then menu:Refresh() end
  end
end
