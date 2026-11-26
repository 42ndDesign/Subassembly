-- The main window: tabs (Plan, Shopping, Queue, Opportunities), footer with totals and the
-- Craft Next button, docking beside the profession window / AH, and the Plan tab itself.
local _, ns = ...
local W = ns.W

local WIDTH, HEIGHT = 840, 540
local frame, tabs, pages, current = nil, {}, {}, nil
local autoOpened, hiddenForCombat = false, false

-- ---------------------------------------------------------------------------------------------
-- Window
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
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then return AuctionHouseFrame end
  if ProfessionsFrame and ProfessionsFrame:IsShown() then return ProfessionsFrame end
end

function ns.Dock()
  if not frame or InCombatLockdown() then return end
  local target = dockTarget()
  frame.docked = target ~= nil
  if target then
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", target, "TOPRIGHT", 4, 0)
  else
    restorePosition()
  end
end

function ns.SelectTab(name)
  current = name
  for n, page in pairs(pages) do page:SetShown(n == name) end
  for n, tab in pairs(tabs) do
    if n == name then tab:LockHighlight() else tab:UnlockHighlight() end
  end
  if pages[name] and pages[name].Refresh then pages[name]:Refresh() end
end

local function refreshFooter()
  if not frame then return end
  local m = ns.model
  if not m then frame.summary:SetText("") return end
  local parts = {}
  if #m.plans > 0 then
    parts[#parts + 1] = ("Cost %s"):format(ns.Money(m.cost))
    parts[#parts + 1] = ("Sells for %s"):format(ns.Money(m.revenue))
    parts[#parts + 1] = ("Profit %s"):format(m.profit and ns.SignedMoney(m.profit) or "|cff888888incomplete|r")
    parts[#parts + 1] = ("To buy %s"):format(ns.Money(m.buyTotal))
  else
    parts[#parts + 1] = "Add something to make on the Plan tab."
  end
  frame.summary:SetText(table.concat(parts, "    "))
  local action = ns.NextAction()
  local label = "Craft Next"
  if action.kind == "craft" then
    label = ("Craft %d x %s"):format(action.n, action.step.recipe.name or "?")
  elseif action.kind == "open" then
    label = "Open " .. action.step.prof
  end
  frame.craft:SetText(label)
  frame.nextText:SetText(action.kind == "wait" and action.reason or "")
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

  local x = 12
  for _, name in ipairs({ "Plan", "Shopping", "Queue", "Opportunities" }) do
    local tab = W.Button(frame, name, 110, 22)
    tab:SetPoint("TOPLEFT", x, -28)
    tab:SetScript("OnClick", function() ns.SelectTab(name) end)
    tabs[name] = tab
    x = x + 114
  end
  local opts = W.Button(frame, "Options", 80, 22)
  opts:SetPoint("TOPRIGHT", -12, -28)
  opts:SetScript("OnClick", function() ns.OpenOptions() end)

  -- footer
  frame.summary = W.Text(frame, "GameFontHighlight")
  frame.summary:SetPoint("BOTTOMLEFT", 14, 30)
  frame.summary:SetWidth(WIDTH - 220)
  frame.nextText = W.Text(frame, "GameFontDisableSmall")
  frame.nextText:SetPoint("BOTTOMLEFT", 14, 12)
  frame.nextText:SetWidth(WIDTH - 220)

  local craft = ns.CreateCraftButton("SubassemblyWindowCraftButton", frame, "UIPanelButtonTemplate")
  craft:SetSize(190, 30)
  craft:SetPoint("BOTTOMRIGHT", -12, 10)
  craft:SetText("Craft Next")
  craft:HookScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Craft Next", 1, 1, 1)
    GameTooltip:AddLine("Crafts the next step you have materials for, or opens its profession first.", nil, nil, nil, true)
    local key = GetBindingKey("CLICK SubassemblyCraftButton:LeftButton")
    GameTooltip:AddLine(key and ("Key: " .. key) or "Bind a key: Esc > Options > Keybindings > AddOns > Subassembly.", 0.6, 0.8, 1, true)
    GameTooltip:Show()
  end)
  craft:HookScript("OnLeave", GameTooltip_Hide)
  frame.craft = craft

  for _, name in ipairs({ "Plan", "Shopping", "Queue", "Opportunities" }) do
    local page = CreateFrame("Frame", nil, frame)
    page:SetPoint("TOPLEFT", 10, -56)
    page:SetPoint("BOTTOMRIGHT", -10, 48)
    page:Hide()
    pages[name] = page
    local builder = ns["Build" .. name .. "Page"]
    if builder then builder(page) end
  end

  frame:SetScript("OnShow", function()
    ns.Dock()
    ns.Invalidate()
    ns.SelectTab(current or "Plan")
  end)
  frame:SetScript("OnHide", function() autoOpened = false end)
  ns.SelectTab("Plan")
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

ns.On("SUB_MODEL_UPDATED", function()
  if not frame or not frame:IsShown() then return end
  refreshFooter()
  if pages[current] and pages[current].Refresh then pages[current]:Refresh() end
end)
ns.On("SUB_ITEM_LOADED", function()
  if frame and frame:IsShown() and pages[current] and pages[current].Refresh then pages[current]:Refresh() end
end)
ns.On("UNIT_SPELLCAST_STOP", function(unit) if unit == "player" then refreshFooter() end end)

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
    if ns.settings.autoOpen and ns.char and #ns.char.plans > 0 and not (frame and frame:IsShown()) then
      ns.ShowWindow()
      autoOpened = true
    end
    ns.Dock()
  end)
  f:HookScript("OnHide", function()
    if InCombatLockdown() then return end
    if autoOpened and frame and frame:IsShown() and not dockTarget() then frame:Hide() end
    ns.Dock()
  end)
end
ns.On("ADDON_LOADED", function(name)
  if name == "Blizzard_Professions" then hookFrame(ProfessionsFrame) end
  if name == "Blizzard_AuctionHouseUI" then hookFrame(AuctionHouseFrame) end
end)
ns.On("SUB_LOGIN", function()
  hookFrame(ProfessionsFrame)
  hookFrame(AuctionHouseFrame)
end)

-- ---------------------------------------------------------------------------------------------
-- Plan tab: plans on the left, the selected plan's tree on the right
-- ---------------------------------------------------------------------------------------------
local selectedPlan
local collapsed = {} -- [planID .. ":" .. path] = true

local function selectedEntry()
  local m = ns.model
  if not m then return end
  for _, e in ipairs(m.plans) do
    if e.plan.id == selectedPlan then return e end
  end
  local first = m.plans[1]
  if first then selectedPlan = first.plan.id end
  return first
end

-- Item link, ID, or the name of something you can make.
local function resolveItem(text)
  text = strtrim(text or "")
  local id = tonumber(text:match("item:(%d+)")) or tonumber(text:match("^(%d+)$"))
  if id then return id end
  if text == "" then return end
  local lower = text:lower()
  local best
  for _, r in pairs(ns.KnownRecipes()) do
    local name = ns.ItemName(r.output)
    local n = (name or ""):lower()
    if n == lower then return r.output end
    if not best and (n:find(lower, 1, true) or (r.name or ""):lower():find(lower, 1, true)) then best = r.output end
  end
  return best
end

-- Visible tree rows in display order, respecting collapsed nodes.
local function flatten(entry)
  local rows = {}
  local function visit(node, path)
    local key = entry.plan.id .. ":" .. path
    rows[#rows + 1] = { node = node, key = key }
    if (node.choice == "make" or node.isRoot) and #node.children > 0 and not collapsed[key] then
      for i, child in ipairs(node.children) do visit(child, path .. "." .. i) end
    end
  end
  if entry.root then visit(entry.root, "r") end
  return rows
end

local function sourceTag(node)
  if node.buySource == "quote" then return " |cff66ccffq|r" end
  if node.buySource == "vendor" then return " |cffccaa66v|r" end
  return ""
end

local function nodeTooltip(row)
  local n = row.node
  local lines = {}
  if n.canBuy then
    lines[#lines + 1] = { "Buy " .. n.qty, ns.Money(n.buyTotal) }
    lines[#lines + 1] = { "  per unit (" .. (n.buySource == "quote" and "live quote" or n.buySource or "?") .. ")", ns.Money(n.buyUnit) }
    local age = ns.ScanAge(n.itemID)
    if n.buySource == "AH" and age then lines[#lines + 1] = { "  scan age", age .. " day" .. (age == 1 and "" or "s") } end
  else
    lines[#lines + 1] = "No AH or vendor price."
  end
  if n.canMake then
    local m = n.make
    lines[#lines + 1] = { "Make: " .. (n.recipe.name or "?") .. " x" .. n.crafts, ns.Money(n.makeTotal) }
    if n.yield and n.yield ~= 1 then lines[#lines + 1] = { "  yield per craft", n.yield } end
    if m.leftoverCredit then lines[#lines + 1] = { "  " .. m.leftover .. " spare, credited", ns.Money(m.leftoverCredit) } end
    if n.crafter and n.crafter ~= ns.CharKey() then lines[#lines + 1] = { "  made by", ns.CharName(n.crafter) } end
    if m.incomplete then lines[#lines + 1] = "Some materials have no price." end
  end
  if n.saving then
    lines[#lines + 1] = { n.saving >= 0 and "Making saves" or "Making costs extra", ns.Money(math.abs(n.saving)) }
  end
  if n.isRoot then
    lines[#lines + 1] = { "Sells for (after 5% cut)", ns.Money(n.revenue) }
    lines[#lines + 1] = { "Profit", n.profit and ns.SignedMoney(n.profit) or "?" }
  elseif n.canMake and n.canBuy then
    lines[#lines + 1] = "Click Make/Buy to switch this step."
  end
  return lines
end

function ns.BuildPlanPage(page)
  -- left: add + plans
  local addBox = W.EditBox(page, 150)
  addBox:SetPoint("TOPLEFT", 8, -4)
  addBox.Instructions = W.Text(addBox, "GameFontDisableSmall")
  addBox.Instructions:SetPoint("LEFT", 2, 0)
  addBox.Instructions:SetText("item link, ID or name")
  addBox:SetScript("OnTextChanged", function(self) self.Instructions:SetShown(self:GetText() == "") end)
  local qtyBox = W.EditBox(page, 34, true)
  qtyBox:SetPoint("LEFT", addBox, "RIGHT", 8, 0)
  qtyBox:SetText("1")
  local function add()
    local id = resolveItem(addBox:GetText())
    if not id then ns.Print("no known recipe makes that. Open the profession window once so I can read your recipes.") return end
    local plan = ns.AddPlan(id, tonumber(qtyBox:GetText()) or 1)
    if plan then selectedPlan = plan.id end
    addBox:SetText("")
    addBox:ClearFocus()
  end
  addBox:SetScript("OnEnterPressed", add)
  qtyBox:SetScript("OnEnterPressed", add)
  local addBtn = W.Button(page, "Add", 40, 22)
  addBtn:SetPoint("LEFT", qtyBox, "RIGHT", 2, 0)
  addBtn:SetScript("OnClick", add)
  -- shift-click an item while the box has focus
  local function onLink(link)
    if addBox:HasFocus() and type(link) == "string" then addBox:SetText(link) end
  end
  if type(ChatEdit_InsertLink) == "function" then hooksecurefunc("ChatEdit_InsertLink", onLink) end
  if type(ChatFrameUtil) == "table" and type(ChatFrameUtil.InsertLink) == "function" then
    hooksecurefunc(ChatFrameUtil, "InsertLink", onLink)
  end

  local fromWindow = W.Button(page, "+ Selected recipe", 236, 22)
  fromWindow:SetPoint("TOPLEFT", 4, -28)
  fromWindow:SetScript("OnClick", function()
    local form = ProfessionsFrame and ProfessionsFrame:IsShown() and ProfessionsFrame.CraftingPage
      and ProfessionsFrame.CraftingPage.SchematicForm
    local info = form and form.GetRecipeInfo and form:GetRecipeInfo()
    local recipe = info and ns.db.recipes[info.recipeID]
    local output = recipe and recipe.output
    if not output and info then
      local s = C_TradeSkillUI.GetRecipeSchematic(info.recipeID, false)
      output = s and ns.plain(s.outputItemID)
    end
    if not output then ns.Print("open a profession window and select a recipe that makes an item.") return end
    local plan = ns.AddPlan(output, tonumber(qtyBox:GetText()) or 1)
    if plan then selectedPlan = plan.id end
  end)
  fromWindow:SetScript("OnUpdate", function(self)
    self:SetEnabled(ProfessionsFrame and ProfessionsFrame:IsShown() or false)
  end)

  local planList = W.List(page, 24, 15, 250, function(row)
    row.icon, row.name = W.ItemCell(row, 4, 150)
    row.count = W.Text(row, "GameFontHighlightSmall", "RIGHT")
    row.count:SetPoint("RIGHT", -24, 0)
    row.count:SetWidth(60)
    row.remove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
    row.remove:SetSize(20, 20)
    row.remove:SetPoint("RIGHT", 0, 0)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.2, 0.5, 1, 0.18)
  end, function(row, entry)
    local plan = entry.plan
    row.icon:SetTexture(ns.ItemIcon(plan.itemID))
    row.name:SetText(ns.ItemName(plan.itemID))
    local profit = entry.root and entry.root.profit
    local done = (plan.made or 0) >= plan.qty
    row.count:SetText(done and "|cff40ff40done|r" or (((plan.made or 0) > 0 and (plan.made .. "/") or "x") .. plan.qty))
    row.name:SetTextColor(1, 1, 1)
    if profit and profit < 0 then row.name:SetTextColor(1, 0.45, 0.45) end
    row.sel:SetShown(plan.id == selectedPlan)
    row:SetScript("OnClick", function() selectedPlan = plan.id; page:Refresh() end)
    row.remove:SetScript("OnClick", function() ns.RemovePlan(plan.id) end)
  end)
  planList:SetPoint("TOPLEFT", 0, -56)

  local clear = W.Button(page, "Clear finished", 120, 20)
  clear:SetPoint("BOTTOMLEFT", 4, 2)
  clear:SetScript("OnClick", ns.ClearFinishedPlans)

  -- right: tree
  local right = CreateFrame("Frame", nil, page)
  right:SetPoint("TOPLEFT", 262, 0)
  right:SetPoint("BOTTOMRIGHT", 0, 0)
  local head = W.Text(right, "GameFontNormalLarge")
  head:SetPoint("TOPLEFT", 4, -4)
  head:SetWidth(330)
  local qtyLabel = W.Text(right, "GameFontHighlight")
  qtyLabel:SetPoint("TOPLEFT", 350, -6)
  qtyLabel:SetText("Make")
  local planQty = W.EditBox(right, 40, true)
  planQty:SetPoint("LEFT", qtyLabel, "RIGHT", 8, 0)
  planQty:SetScript("OnEnterPressed", function(self)
    local e = selectedEntry()
    if e then ns.SetPlanQty(e.plan.id, tonumber(self:GetText()) or e.plan.qty) end
    self:ClearFocus()
  end)
  local reset = W.Button(right, "Reset choices", 104, 20)
  reset:SetPoint("TOPRIGHT", -4, -3)
  reset:SetScript("OnClick", function()
    local e = selectedEntry()
    if e then wipe(e.plan.overrides); ns.Fire("SUB_PLAN_CHANGED") end
  end)

  local COLS = { { "Item", 200 }, { "Need", 44, "RIGHT" }, { "", 8 }, { "Step", 56, "CENTER" },
    { "Buy", 72, "RIGHT" }, { "Make", 72, "RIGHT" }, { "Saving", 72, "RIGHT" } }
  W.Header(right, COLS, 4, -30)

  local tree = W.List(right, 18, 18, 558, function(row)
    row.toggle = CreateFrame("Button", nil, row)
    row.toggle:SetSize(14, 14)
    row.toggleText = W.Text(row.toggle, "GameFontNormal", "CENTER")
    row.toggleText:SetAllPoints()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.name = W.Text(row)
    row.need = W.Text(row, nil, "RIGHT"); row.need:SetPoint("LEFT", 200, 0); row.need:SetWidth(44)
    row.choice = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.choice:SetSize(54, 16); row.choice:SetPoint("LEFT", 253, 0)
    row.buy = W.Text(row, nil, "RIGHT"); row.buy:SetPoint("LEFT", 308, 0); row.buy:SetWidth(72)
    row.make = W.Text(row, nil, "RIGHT"); row.make:SetPoint("LEFT", 380, 0); row.make:SetWidth(72)
    row.saving = W.Text(row, nil, "RIGHT"); row.saving:SetPoint("LEFT", 452, 0); row.saving:SetWidth(72)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, item)
    local n = item.node
    local indent = n.depth * 14
    row.toggle:SetPoint("LEFT", indent, 0)
    local expandable = (n.choice == "make" or n.isRoot) and #n.children > 0
    row.toggleText:SetText(expandable and (collapsed[item.key] and "+" or "-") or "")
    row.toggle:SetScript("OnClick", function()
      if expandable then collapsed[item.key] = not collapsed[item.key] or nil; page:Refresh() end
    end)
    row.icon:SetPoint("LEFT", indent + 16, 0)
    row.icon:SetTexture(ns.ItemIcon(n.itemID))
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
    row.name:SetWidth(math.max(40, 200 - indent - 36))
    row.name:SetText(ns.ItemName(n.itemID))
    if n.choice == "buy" and not n.isRoot then row.name:SetTextColor(0.75, 0.75, 0.75) else row.name:SetTextColor(1, 1, 1) end
    row.need:SetText(n.qty)

    if n.isRoot then
      row.choice:SetText("Make")
      row.choice:Disable()
    else
      row.choice:SetText(n.choice == "make" and "|cff80ff80Make|r" or "|cffffd060Buy|r")
      row.choice:SetEnabled(n.canMake and n.canBuy or (n.choice == "buy" and n.canMake) or false)
      if n.overridden then row.choice:SetText(row.choice:GetText() .. "*") end
    end
    row.choice:SetScript("OnClick", function()
      local entry = selectedEntry()
      if not entry or n.isRoot then return end
      local new = n.choice == "make" and "buy" or "make"
      ns.SetOverride(entry.plan.id, n.itemID, new ~= n.auto and new or nil)
    end)

    row.buy:SetText(n.canBuy and (ns.Money(n.buyTotal) .. sourceTag(n)) or "|cff666666-|r")
    row.make:SetText(n.canMake and ns.Money(n.makeTotal) or "|cff666666-|r")
    if n.isRoot then
      row.saving:SetText(n.profit and ns.SignedMoney(n.profit) or "")
    else
      row.saving:SetText(n.saving and ns.SignedMoney(n.saving) or "")
    end
    row:SetScript("OnEnter", function(self) W.ItemTooltip(self, n.itemID, nodeTooltip(item)) end)
  end)
  tree:SetPoint("TOPLEFT", 0, -48)

  local summary = W.Text(right, "GameFontHighlight")
  summary:SetPoint("BOTTOMLEFT", 4, 22)
  summary:SetWidth(550)
  local note = W.Text(right, "GameFontDisableSmall")
  note:SetPoint("BOTTOMLEFT", 4, 4)
  note:SetWidth(550)

  function page:Refresh()
    local m = ns.model
    planList:SetData(m and m.plans or {})
    local e = selectedEntry()
    if not e then
      head:SetText("No plans yet")
      tree:SetData({})
      summary:SetText("Type an item name above, shift-click an item link, or use '+ Selected recipe' in a profession window.")
      note:SetText("Subassembly only plans recipes your characters know: open each profession window once.")
      planQty:SetText("")
      return
    end
    head:SetText(ns.ItemName(e.plan.itemID))
    if not planQty:HasFocus() then planQty:SetText(e.plan.qty) end
    tree:SetData(flatten(e))
    local r = e.root
    if not r then
      summary:SetText("|cff40ff40All " .. e.plan.qty .. " made.|r")
      note:SetText("")
      return
    end
    local per = r.cost and r.qty > 0 and (" (" .. ns.Money(r.cost / r.qty) .. " each)") or ""
    summary:SetText(("Cost %s%s    Sells for %s    Profit %s%s"):format(ns.Money(r.cost), per, ns.Money(r.revenue),
      r.profit and ns.SignedMoney(r.profit) or "|cff888888?|r",
      r.margin and (" (" .. math.floor(r.margin * 100 + 0.5) .. "%)") or ""))
    local src = ns.ActivePriceSource()
    local age = ns.ScanAge(e.plan.itemID)
    local bits = { "Prices: " .. (src or "|cffff5050no price addon|r") }
    if age then bits[#bits + 1] = "scan " .. (age == 0 and "today" or (age .. "d old")) end
    local nq = ns.Count(ns.quotes)
    if nq > 0 then bits[#bits + 1] = nq .. " live quotes (q)" end
    bits[#bits + 1] = "v = vendor, * = your choice"
    if not r.cost then bits[#bits + 1] = "|cffff8040some items have no price|r" end
    note:SetText(table.concat(bits, "  ·  "))
  end
end
