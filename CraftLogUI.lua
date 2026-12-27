-- The Craft Log window: a second window for what you've crafted. Left: the items you've made,
-- with a search box. Right: the selected item's history: how many you made, what each cost on
-- average against the AH today, cost each per day you crafted it, and every batch with its
-- reagents priced as they were when you crafted. Opened with /sub crafts or the main window's
-- "Craft log" button. Data comes from CraftLog.lua.
local _, ns = ...
local W = ns.W
-- table.unpack: for the offline tests' Lua 5.4; LuaLS checks against 5.1, where it doesn't exist.
---@diagnostic disable-next-line: undefined-field
local unpack = unpack or table.unpack

local WIDTH, HEIGHT = 840, 580
local PAD = 10
local LEFT_W = 230
local RX = PAD + LEFT_W + 10          -- right column's x
local RW = WIDTH - RX - PAD           -- right column's width
local MAX_BARS = 14
local BAR_MAX_H = 64

local frame
local selected -- itemID
local filter = ""

-- Short money for tight spaces: 1g 31s, 99s, 5s 30c.
local function shortMoney(copper)
  if not copper then return ns.Money(nil) end
  if math.abs(copper) >= 1000 then copper = math.floor(copper / 100 + 0.5) * 100 end
  return ns.Money(copper)
end

local function shortSigned(copper)
  if not copper then return ns.Money(nil) end
  if math.abs(copper) >= 1000 then copper = math.floor(copper / 100 + 0.5) * 100 end
  return ns.SignedMoney(copper)
end

local function keys(t, fn)
  local out = {}
  for k in pairs(t) do out[#out + 1] = fn and fn(k) or k end
  table.sort(out)
  return out
end

local NOW_NOTE = "~ Some reagents are priced at today's prices: no price was recorded for them "
  .. "when crafted, and Auctionator has no scan within a week of that day."
local HISTORY_NOTE = "Reagent prices from Auctionator's history for that day (midpoint of its low and high): "
  .. "this craft was logged before Subassembly recorded prices."

-- ---------------------------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------------------------
local function visibleItems()
  local all = ns.CraftLogItems()
  if filter == "" then return all end
  local out, f = {}, filter:lower()
  for _, it in ipairs(all) do
    if ns.ItemName(it.itemID):lower():find(f, 1, true) then out[#out + 1] = it end
  end
  return out
end

local function refreshChart(h)
  local chart = frame.chart
  local days = {}
  for i = math.max(1, #h.days - MAX_BARS + 1), #h.days do days[#days + 1] = h.days[i] end
  local top = 0
  for _, d in ipairs(days) do top = math.max(top, d.each) end
  local slot = (RW - 20) / MAX_BARS
  local barW = math.min(36, slot - 8)
  for i, bar in ipairs(chart.bars) do
    local d = days[i]
    if d then
      local hgt = top > 0 and math.max(2, d.each / top * BAR_MAX_H) or 2
      bar:SetHeight(hgt)
      bar:SetWidth(barW)
      if d.how == "now" then bar.tex:SetColorTexture(0.55, 0.47, 0.25, 0.8) else bar.tex:SetColorTexture(unpack(W.COLOR.bright)) end
      bar.value:SetText(shortMoney(d.each) .. (d.how == "now" and "~" or ""))
      local y, m, dd = d.day:match("(%d+)-(%d+)-(%d+)")
      bar.label:SetText(date("%b %d", time({ year = tonumber(y), month = tonumber(m), day = tonumber(dd), hour = 12 })))
      bar.data = d
      bar:Show()
    else
      bar:Hide()
    end
  end
  chart.empty:SetShown(#days == 0)
end

local function refreshDetail()
  local base = ns.settings.baseMaterialCost
  local h = selected and ns.CraftHistory(selected, base)
  local empty = not h or h.made == 0
  frame.detail:SetShown(not empty)
  frame.emptyDetail:SetShown(empty)
  if empty then return end

  frame.icon:SetTexture(ns.ItemIcon(selected))
  frame.name:SetText(ns.ItemName(selected))
  local profs = table.concat(keys(h.profs), ", ")
  local chars = table.concat(keys(h.chars, ns.CharName), ", ")
  frame.sub:SetText((profs ~= "" and profs .. " · " or "") .. "made by " .. chars)

  local t = frame.tiles
  t[1].value:SetText(h.recent)
  t[1].sub:SetText(h.made .. " all time")
  t[2].label:SetText("Avg cost each" .. (h.avgWindow == "all time" and " (all time)" or ""))
  t[2].value:SetText(shortMoney(h.avgEach))
  t[3].value:SetText(shortMoney(h.ahNow))
  t[4].value:SetText(h.saves and shortSigned(h.saves) or "|cff888888-|r")
  frame.history = h

  frame.chart.label:SetText(base and "Cost each from base materials, per day you crafted it" or "Cost each, per day you crafted it")
  refreshChart(h)
  frame.batches:SetData(h.batches)
  frame.note:SetShown(false)
  for _, b in ipairs(h.batches) do
    if b.how == "now" then frame.note:SetShown(true) break end
  end
end

local function refreshList()
  local items = visibleItems()
  frame.items:SetData(items)
  local found = false
  for _, it in ipairs(items) do if it.itemID == selected then found = true break end end
  if not found and filter == "" then selected = items[1] and items[1].itemID end
  frame.noItems:SetText(ns.CraftLogCount() == 0
    and "No crafts logged yet.\n\nEvery craft is recorded from here on, for recipes Subassembly has seen: open each profession window once."
    or (#items == 0 and "Nothing you've crafted matches." or ""))
end

function ns.RefreshCraftLog()
  if not frame or not frame:IsShown() then return end
  refreshList()
  frame.items:Update()
  refreshDetail()
end

local queued = false
local function refreshSoon()
  if queued or not frame or not frame:IsShown() then return end
  queued = true
  C_Timer.After(0.5, function() queued = false; ns.RefreshCraftLog() end)
end
ns.On("SUB_CRAFT_LOGGED", refreshSoon)
ns.On("SUB_ITEM_LOADED", refreshSoon)
ns.On("SUB_SCAN_DONE", refreshSoon)
ns.On("SUB_SETTINGS_CHANGED", refreshSoon)

-- ---------------------------------------------------------------------------------------------
-- Build
-- ---------------------------------------------------------------------------------------------
local function tile(parent, label, x, w)
  local t = W.Panel(parent, W.COLOR.panel, W.COLOR.none)
  t:SetSize(w, 40)
  t:SetPoint("TOPLEFT", x, -52)
  t.label = W.Text(t, "GameFontDisableSmall"); t.label:SetPoint("TOPLEFT", 6, -5); t.label:SetText(label)
  t.value = W.Text(t, "GameFontHighlight"); t.value:SetPoint("BOTTOMLEFT", 6, 5); t.value:SetPoint("RIGHT", -4, 0)
  t.sub = W.Text(t, "GameFontDisableSmall", "RIGHT"); t.sub:SetPoint("BOTTOMRIGHT", -6, 6)
  return t
end

local function buildItems()
  local search = W.EditBox(frame, LEFT_W - 8, false)
  search:SetPoint("TOPLEFT", PAD + 6, -32)
  local hint = W.Text(search, "GameFontDisableSmall")
  hint:SetPoint("LEFT", 2, 0)
  hint:SetText("Find an item")
  search:SetScript("OnTextChanged", function(self)
    filter = strtrim(self:GetText() or "")
    hint:SetShown(filter == "" and not self:HasFocus())
    ns.RefreshCraftLog()
  end)
  search:SetScript("OnEditFocusGained", function() hint:Hide() end)
  search:SetScript("OnEditFocusLost", function() hint:SetShown(filter == "") end)
  search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  frame.search = search

  local ROW = 24
  local visible = math.floor((HEIGHT - 66 - PAD) / ROW)
  local list = W.List(frame, ROW, visible, LEFT_W, function(row)
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.79, 0.64, 0.15, 0.16)
    row.icon, row.name = W.ItemCell(row, 4, LEFT_W - 24 - 46)
    row.count = W.Text(row, "GameFontDisableSmall", "RIGHT")
    row.count:SetPoint("RIGHT", -4, 0)
    row.count:SetWidth(44)
    row:SetScript("OnClick", function(self)
      selected = self.item.itemID
      ns.RefreshCraftLog()
    end)
    row:SetScript("OnEnter", function(self)
      local it = self.item
      W.ItemTooltip(self, it.itemID, {
        { "Made", it.made },
        { "Last 30 days", it.recent },
        { "Last made", date("%b %d, %H:%M", it.last) },
      })
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, it)
    row.item = it
    row.icon:SetTexture(ns.ItemIcon(it.itemID))
    local on = it.itemID == selected
    row.sel:SetShown(on)
    row.name:SetText((on and "|cffffd100" or "") .. ns.ItemName(it.itemID) .. (on and "|r" or ""))
    row.count:SetText(it.made)
  end)
  list:SetPoint("TOPLEFT", PAD, -60)
  frame.items = list

  frame.noItems = W.Text(frame, "GameFontDisableSmall")
  frame.noItems:SetPoint("TOPLEFT", PAD + 6, -68)
  frame.noItems:SetWidth(LEFT_W - 12)
  frame.noItems:SetWordWrap(true)
  frame.noItems:SetJustifyV("TOP")

  local divider = frame:CreateTexture(nil, "ARTWORK")
  divider:SetColorTexture(unpack(W.COLOR.dimTrim))
  divider:SetWidth(1)
  divider:SetPoint("TOPLEFT", PAD + LEFT_W + 4, -30)
  divider:SetPoint("BOTTOMLEFT", PAD + LEFT_W + 4, PAD)
end

local function buildChart(d)
  local label = W.Text(d, "GameFontNormalSmall")
  label:SetPoint("TOPLEFT", 0, -104)

  local chart = W.Panel(d, W.COLOR.panel, W.COLOR.dimTrim)
  chart:SetSize(RW, 110)
  chart:SetPoint("TOPLEFT", 0, -120)
  chart.label = label
  chart.bars = {}
  local slot = (RW - 20) / MAX_BARS
  for i = 1, MAX_BARS do
    local bar = CreateFrame("Frame", nil, chart)
    bar:SetSize(20, 2)
    bar:SetPoint("BOTTOM", chart, "BOTTOMLEFT", 10 + (i - 0.5) * slot, 22)
    bar.tex = bar:CreateTexture(nil, "ARTWORK")
    bar.tex:SetAllPoints()
    bar.value = W.Text(chart, "GameFontHighlightSmall", "CENTER")
    bar.value:SetPoint("BOTTOM", bar, "TOP", 0, 2)
    bar.label = W.Text(chart, "GameFontDisableSmall", "CENTER")
    bar.label:SetPoint("TOP", bar, "BOTTOM", 0, -5)
    bar:EnableMouse(true)
    bar:SetScript("OnEnter", function(self)
      local day = self.data
      if not day then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.label:GetText(), 1, 1, 1)
      GameTooltip:AddDoubleLine("Made", day.made, 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddDoubleLine("Reagents", ns.Money(day.cost), 1, 0.82, 0, 1, 1, 1)
      GameTooltip:AddDoubleLine("Each", ns.Money(day.each), 1, 0.82, 0, 1, 1, 1)
      if day.how == "now" then GameTooltip:AddLine(NOW_NOTE, 0.8, 0.8, 0.8, true) end
      GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", GameTooltip_Hide)
    -- a taller hit area than the bar itself
    bar:SetHitRectInsets(-4, -4, -BAR_MAX_H, -18)
    bar.value:Hide(); bar.label:Hide()
    bar:HookScript("OnShow", function(self) self.value:Show(); self.label:Show() end)
    bar:HookScript("OnHide", function(self) self.value:Hide(); self.label:Hide() end)
    chart.bars[i] = bar
  end
  chart.empty = W.Text(chart, "GameFontDisableSmall", "CENTER")
  chart.empty:SetPoint("CENTER")
  chart.empty:SetText("No priced crafts yet: a reagent had no AH or vendor price.")
  frame.chart = chart
end

local COLS = { { "When", 110, "LEFT" }, { "Qty", 40, "RIGHT" }, { "   Reagents (priced then)", 330, "LEFT" }, { "Each", 76, "RIGHT" } }

local function reagentText(b)
  local parts = {}
  for _, r in ipairs(b.reagents) do
    parts[#parts + 1] = r.qty .. " " .. ns.ItemName(r.itemID) .. " "
      .. (r.priced and shortMoney(r.cost) or ns.Money(nil)) .. (r.now and "~" or "")
  end
  return table.concat(parts, "  ·  ")
end

local function batchTooltip(row)
  local b = row.batch
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  local r = ns.db.recipes[b.recipe]
  GameTooltip:SetText((r and r.name) or ns.ItemName(selected), 1, 1, 1)
  local when = date("%b %d, %H:%M", b.t)
  if b.last - b.t >= 60 then when = when .. " - " .. date("%H:%M", b.last) end
  GameTooltip:AddLine(when .. " by " .. ns.CharName(b.char), 0.8, 0.8, 0.8)
  GameTooltip:AddLine(b.crafts .. (b.crafts == 1 and " craft" or " crafts") .. ", " .. b.made .. " made", 0.8, 0.8, 0.8)
  GameTooltip:AddLine(" ")
  for _, rg in ipairs(b.reagents) do
    local unit = rg.priced and rg.qty > 0 and rg.cost / rg.qty or nil
    GameTooltip:AddDoubleLine(rg.qty .. " " .. ns.ItemName(rg.itemID) .. (unit and (" at " .. ns.Money(unit)) or ""),
      (rg.priced and ns.Money(rg.cost) or ns.Money(nil)) .. (rg.now and "~" or ""), 1, 1, 1, 1, 1, 1)
    if rg.crafted > 0 then
      GameTooltip:AddLine("   " .. (rg.crafted < rg.qty and rg.crafted .. " of them" or "all") .. " crafted, at what they cost to make",
        0.8, 0.8, 0.8)
    end
  end
  GameTooltip:AddDoubleLine("Total", ns.Money(b.cost), 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine("Each", ns.Money(b.each), 1, 0.82, 0, 1, 1, 1)
  if b.history then GameTooltip:AddLine(HISTORY_NOTE, 0.8, 0.8, 0.8, true) end
  if b.how == "now" then GameTooltip:AddLine(NOW_NOTE, 0.8, 0.8, 0.8, true) end
  if not b.cost then GameTooltip:AddLine("A reagent has no AH or vendor price, so this batch has no cost.", 0.8, 0.8, 0.8, true) end
  GameTooltip:Show()
end

local function buildBatches(d)
  W.Header(d, COLS, 4, -240)
  local ROW = 20
  local visible = math.floor((HEIGHT - 30 - 260 - PAD - 18) / ROW)
  local list = W.List(d, ROW, visible, RW, function(row)
    local x = 4
    row.cells = {}
    for i, c in ipairs(COLS) do
      local fs = W.Text(row, "GameFontHighlightSmall", c[3])
      fs:SetPoint("LEFT", x + (i == 3 and 12 or 0), 0)
      fs:SetWidth(c[2] - (i == 3 and 12 or 4))
      row.cells[i] = fs
      x = x + c[2]
    end
    row.cells[1]:SetFontObject("GameFontDisableSmall")
    row:SetScript("OnEnter", batchTooltip)
    row:SetScript("OnLeave", GameTooltip_Hide)
  end, function(row, b)
    row.batch = b
    row.cells[1]:SetText(date("%b %d, %H:%M", b.t))
    row.cells[2]:SetText(b.made)
    row.cells[3]:SetText(reagentText(b))
    row.cells[4]:SetText(shortMoney(b.each) .. (b.how == "now" and "~" or ""))
  end)
  list:SetPoint("TOPLEFT", 0, -258)
  frame.batches = list

  frame.note = W.Text(d, "GameFontDisableSmall")
  frame.note:SetPoint("BOTTOMLEFT", 0, -2)
  frame.note:SetWidth(RW)
  frame.note:SetText("~ some reagents priced at today's prices (no price recorded for that day)")
end

local function build()
  frame = CreateFrame("Frame", "SubassemblyCraftLogFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(WIDTH, HEIGHT)
  frame:SetFrameStrata("MEDIUM")
  frame:SetToplevel(true)
  frame:SetMovable(true)
  frame:SetClampedToScreen(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    ns.db.craftLogWindow = { point = point, rel = rel, x = x, y = y }
  end)
  tinsert(UISpecialFrames, "SubassemblyCraftLogFrame")
  local pos = ns.db.craftLogWindow
  if pos and pos.point then frame:SetPoint(pos.point, UIParent, pos.rel or pos.point, pos.x or 0, pos.y or 0)
  else frame:SetPoint("CENTER") end

  local title = type(frame.TitleText) == "table" and frame.TitleText
  if not title then
    title = W.Text(frame, "GameFontNormal")
    title:SetPoint("TOP", 0, -5)
  end
  title:SetText("Craft Log")

  buildItems()

  -- right column: the selected item
  local d = CreateFrame("Frame", nil, frame)
  d:SetPoint("TOPLEFT", RX, -30)
  d:SetPoint("BOTTOMRIGHT", -PAD, PAD + 12)
  frame.detail = d

  frame.icon = d:CreateTexture(nil, "ARTWORK")
  frame.icon:SetSize(36, 36)
  frame.icon:SetPoint("TOPLEFT", 0, -2)
  frame.name = W.Text(d, "GameFontNormalLarge")
  frame.name:SetPoint("TOPLEFT", frame.icon, "TOPRIGHT", 10, -2)
  frame.name:SetWidth(RW - 50)
  frame.sub = W.Text(d, "GameFontDisableSmall")
  frame.sub:SetPoint("BOTTOMLEFT", frame.icon, "BOTTOMRIGHT", 10, 2)
  frame.sub:SetWidth(RW - 50)
  local iconHit = CreateFrame("Frame", nil, d)
  iconHit:SetAllPoints(frame.icon)
  iconHit:EnableMouse(true)
  iconHit:SetScript("OnEnter", function(self) if selected then W.ItemTooltip(self, selected) end end)
  iconHit:SetScript("OnLeave", GameTooltip_Hide)

  local tileW = (RW - 18) / 4
  frame.tiles = {}
  for i, label in ipairs({ "Made, 30 days", "Avg cost each", "AH now, each", "Making saves" }) do
    frame.tiles[i] = tile(d, label, (i - 1) * (tileW + 6), tileW)
  end
  W.Tip(frame.tiles[2], "Average cost each", "Reagents for the crafts of the last 30 days (all time if none), "
    .. "priced at what they cost to buy when you crafted, divided by the units made. With \"Show crafting costs from "
    .. "base materials\" on (Options), parts you crafted count at what their own materials cost.")
  W.Tip(frame.tiles[3], "AH now", "The lowest listing in your last AH scan.")
  W.Tip(frame.tiles[4], "Making saves", "AH now minus the average cost each: what making one saved over buying it. "
    .. "Before the AH's 5% cut, so it isn't sale profit.")

  buildChart(d)
  buildBatches(d)

  frame.emptyDetail = W.Text(frame, "GameFontDisable", "CENTER")
  frame.emptyDetail:SetPoint("CENTER", frame, "CENTER", (LEFT_W + 10) / 2, 0)
  frame.emptyDetail:SetText("Pick an item on the left.")

  frame:SetScript("OnShow", function() ns.RefreshCraftLog() end)
  frame:Hide()
end

-- Opens the window; itemID selects that item.
function ns.ShowCraftLog(itemID)
  if not frame then build() end
  ns.BackfillCraftPrices()
  if itemID then selected = itemID end
  frame:Show()
  ns.RefreshCraftLog()
end

function ns.ToggleCraftLog()
  if frame and frame:IsShown() then frame:Hide() else ns.ShowCraftLog() end
end
