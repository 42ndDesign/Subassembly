-- Small UI building blocks shared by the tabs: a virtual scrolling list, column headers,
-- text buttons. Frames only; no game logic.
local _, ns = ...

local W = {}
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
