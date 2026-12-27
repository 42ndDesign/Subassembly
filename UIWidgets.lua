-- Small UI building blocks shared by the tabs: a virtual scrolling list, column headers,
-- text buttons. Frames only; no game logic.
local _, ns = ...

local W = {}
-- table.unpack: for the offline tests' Lua 5.4; LuaLS checks against 5.1, where it doesn't exist.
---@diagnostic disable-next-line: undefined-field
local unpack = unpack or table.unpack
ns.W = W

function W.Text(parent, font, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

function W.Button(parent, text, width, height)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width or 100, height or 22)
  b:SetText(text)
  return b
end

-- ---------------------------------------------------------------------------------------------
-- Flat look (dark panels, thin gold trim, one bright button), built from a 1-px white texture.
-- ---------------------------------------------------------------------------------------------
W.BACKDROP_TEMPLATE = BackdropTemplateMixin and "BackdropTemplate" or nil
local FLAT = { bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }

W.COLOR = {
  panel = { 0.07, 0.06, 0.045, 0.92 },
  card = { 0.13, 0.11, 0.07, 1 },
  trim = { 0.43, 0.35, 0.17, 1 },
  dimTrim = { 0.23, 0.19, 0.13, 1 },
  bright = { 0.79, 0.64, 0.15, 1 },
  none = { 0, 0, 0, 0 },
}

function W.SetBackdrop(f, bg, border)
  if not f.SetBackdrop then return end
  f:SetBackdrop(FLAT)
  f:SetBackdropColor(unpack(bg))
  f:SetBackdropBorderColor(unpack(border))
end

function W.Panel(parent, bg, border)
  local f = CreateFrame("Frame", nil, parent, W.BACKDROP_TEMPLATE)
  W.SetBackdrop(f, bg or W.COLOR.panel, border or W.COLOR.dimTrim)
  return f
end

-- A menu that opens over the window. Its layer is fixed: the client passes a window's layer to its
-- children when it changes (ns.Dock does that), and the window's text would show through the menu.
function W.Menu(parent)
  local f = W.Panel(parent, { 0.05, 0.045, 0.035, 0.98 }, W.COLOR.trim)
  f:SetFrameStrata("DIALOG")
  f:SetFixedFrameStrata(true)
  return f
end

-- primary: the one red, gold-trimmed action. quiet: secondary. chipOn/chipOff: Make/Buy state.
-- tabOn/tabOff: view tabs. plain: no frame (text links).
local STYLES = {
  primary = { bg = { 0.35, 0.10, 0.07, 1 }, border = W.COLOR.bright, font = "GameFontNormal" },
  quiet = { bg = { 0, 0, 0, 0.25 }, border = W.COLOR.trim, font = "GameFontNormalSmall" },
  chipOn = { bg = { 0.23, 0.19, 0.09, 1 }, border = W.COLOR.trim, font = "GameFontHighlightSmall" },
  chipOff = { bg = W.COLOR.none, border = W.COLOR.dimTrim, font = "GameFontDisableSmall" },
  tabOn = { bg = { 0.13, 0.11, 0.07, 1 }, border = W.COLOR.trim, font = "GameFontNormal" },
  tabOff = { bg = W.COLOR.none, border = W.COLOR.none, font = "GameFontDisable" },
  plain = { bg = W.COLOR.none, border = W.COLOR.none, font = "GameFontNormalSmall" },
}

function W.StyleButton(b, style)
  local s = STYLES[style] or STYLES.quiet
  b.style = style
  W.SetBackdrop(b, s.bg, s.border)
  b:SetNormalFontObject(s.font)
  b:SetHighlightFontObject(s.font)
  b:SetDisabledFontObject("GameFontDisableSmall")
  if not b.hl then
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.hl:SetAllPoints()
    b.hl:SetColorTexture(1, 0.85, 0.4, 0.08)
  end
  if not b.styledEnable then
    b.styledEnable = true
    b:HookScript("OnDisable", function(self)
      if self.SetBackdropBorderColor then self:SetBackdropBorderColor(unpack(W.COLOR.dimTrim)) end
    end)
    b:HookScript("OnEnable", function(self)
      local st = STYLES[self.style] or STYLES.quiet
      if self.SetBackdropBorderColor then self:SetBackdropBorderColor(unpack(st.border)) end
    end)
  end
end

function W.FlatButton(parent, text, width, height, style)
  local b = CreateFrame("Button", nil, parent, W.BACKDROP_TEMPLATE)
  b:SetSize(width or 100, height or 22)
  W.StyleButton(b, style or "quiet")
  b:SetText(text or "")
  return b
end

-- Simple tooltip on any frame.
function W.Tip(f, title, text)
  f:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText(title, 1, 1, 1)
    if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
    GameTooltip:Show()
  end)
  f:SetScript("OnLeave", GameTooltip_Hide)
end

function W.Check(parent, label, tooltip)
  local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  c:SetSize(24, 24)
  local t = W.Text(c, "GameFontHighlight")
  t:SetPoint("LEFT", c, "RIGHT", 2, 0)
  t:SetText(label)
  c.label = t
  if tooltip then
    c:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(label, 1, 1, 1)
      GameTooltip:AddLine(tooltip, nil, nil, nil, true)
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", GameTooltip_Hide)
  end
  return c
end

function W.EditBox(parent, width, numeric)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(width, 20)
  e:SetAutoFocus(false)
  if numeric then e:SetNumeric(true) end
  e:SetScript("OnEscapePressed", e.ClearFocus)
  return e
end

-- Column headers: cols = { {label, width, justify}, ... } laid out left to right.
function W.Header(parent, cols, x, y)
  local h = CreateFrame("Frame", nil, parent)
  h:SetPoint("TOPLEFT", x, y)
  h:SetSize(10, 16)
  local cx = 0
  for _, c in ipairs(cols) do
    local fs = W.Text(h, "GameFontNormalSmall", c[3])
    fs:SetPoint("LEFT", cx, 0)
    fs:SetWidth(c[2])
    fs:SetText(c[1])
    cx = cx + c[2]
  end
  h:SetWidth(cx)
  return h
end

-- A virtual list: only `visible` row frames exist; update(row, data, index) fills them.
-- list:SetData(array) redraws.
local listCount = 0
function W.List(parent, rowHeight, visible, width, createRow, updateRow)
  listCount = listCount + 1
  local holder = CreateFrame("Frame", nil, parent)
  holder:SetSize(width, rowHeight * visible)
  local scroll = CreateFrame("ScrollFrame", "SubassemblyList" .. listCount, holder, "FauxScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -24, 0)
  holder.rows, holder.data = {}, {}

  local function update()
    local data = holder.data
    FauxScrollFrame_Update(scroll, #data, visible, rowHeight)
    local offset = FauxScrollFrame_GetOffset(scroll)
    for i = 1, visible do
      local row, item = holder.rows[i], data[offset + i]
      if item then
        row:Show()
        updateRow(row, item, offset + i)
      else
        row:Hide()
      end
    end
  end
  holder.Update = update
  holder.rowHeight, holder.visible = rowHeight, visible
  function holder:Offset() return FauxScrollFrame_GetOffset(scroll) end

  for i = 1, visible do
    local row = CreateFrame("Button", nil, holder)
    row:SetSize(width - 24, rowHeight)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.07)
    if i % 2 == 0 then
      local bg = row:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      bg:SetColorTexture(1, 1, 1, 0.025)
    end
    createRow(row)
    holder.rows[i] = row
  end

  scroll:SetScript("OnVerticalScroll", function(self, offset)
    FauxScrollFrame_OnVerticalScroll(self, offset, rowHeight, update)
  end)

  function holder:SetData(data)
    self.data = data or {}
    update()
  end
  return holder
end

-- Item icon + name cell on a row.
function W.ItemCell(row, x, width)
  local icon = row:CreateTexture(nil, "ARTWORK")
  icon:SetSize(16, 16)
  icon:SetPoint("LEFT", x, 0)
  local name = W.Text(row, "GameFontHighlightSmall")
  name:SetPoint("LEFT", icon, "RIGHT", 4, 0)
  name:SetWidth(width - 20)
  return icon, name
end

-- Tooltip for an item, plus extra lines { {left, right}, ... } or strings.
function W.ItemTooltip(owner, itemID, lines)
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if itemID then GameTooltip:SetItemByID(itemID) end
  if lines and #lines > 0 then
    GameTooltip:AddLine(" ")
    for _, l in ipairs(lines) do
      if type(l) == "table" then GameTooltip:AddDoubleLine(l[1], l[2], 1, 0.82, 0, 1, 1, 1)
      else GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
    end
  end
  GameTooltip:Show()
end
