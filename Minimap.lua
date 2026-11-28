-- The minimap button, the usual way: a LibDataBroker launcher shown by LibDBIcon. Button
-- collectors (MinimapButtonButton, MBB, SexyMap...) gather LibDBIcon buttons, and broker
-- displays (Titan Panel, Bazooka, ChocolateBar...) can show the same launcher instead.
-- Its position lives in SubassemblyDB.minimap; Options has a toggle to hide it.
local ADDON, ns = ...

local NAME = "Subassembly"
local ICON_PATH = "Interface\\AddOns\\" .. ADDON .. "\\media\\icon"

local function libs()
  if type(LibStub) ~= "table" then return end
  return LibStub("LibDataBroker-1.1", true), LibStub("LibDBIcon-1.0", true)
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

local function tooltip(tt)
  tt:AddLine("Subassembly")
  local m = ns.model
  if m and #m.plans > 0 then
    tt:AddLine(plural(#m.plans, "plan") .. ", " .. plural(#m.steps, "craft step") .. " queued", 1, 1, 1)
    if #m.shopping > 0 then tt:AddLine("To buy: " .. ns.Money(m.buyTotal), 1, 1, 1) end
  else
    tt:AddLine("No plans yet. Add one from a profession window.", 0.8, 0.8, 0.8, true)
  end
  tt:AddLine(" ")
  tt:AddLine("|cffffd100Click|r to open or close the planner.", 0.8, 0.8, 0.8)
  tt:AddLine("|cffffd100Right-click|r for options.", 0.8, 0.8, 0.8)
end

local launcher
local function register()
  local LDB, Icon = libs()
  if not LDB or launcher then return end
  launcher = LDB:NewDataObject(NAME, {
    type = "launcher",
    label = NAME,
    icon = ICON_PATH,
    OnClick = function(_, button)
      if button == "RightButton" then ns.OpenOptions() else ns.ToggleWindow() end
    end,
    OnTooltipShow = tooltip,
  })
  if Icon and launcher then
    local db = ns.db.minimap
    db.hide = not ns.settings.minimapButton
    Icon:Register(NAME, launcher, db)
  end
end

-- show = true/false; also what the Options toggle and /sub minimap call.
function ns.SetMinimapButtonShown(show)
  ns.settings.minimapButton = show and true or false
  local _, Icon = libs()
  if not Icon or not Icon:IsRegistered(NAME) then return end
  ns.db.minimap.hide = not show
  if show then Icon:Show(NAME) else Icon:Hide(NAME) end
end

function ns.HasMinimapButton()
  local _, Icon = libs()
  return Icon ~= nil
end

ns.On("SUB_LOGIN", register)
