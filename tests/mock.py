"""Mock WoW client shared by the offline tests (smoke.py, api.py).

new_session(stage) returns a fresh LuaRuntime with the mock installed and every file in
Subassembly.toc loaded as WoW loads them. stage: "none" (files only), "loaded" (+ ADDON_LOADED,
saved variables exist but no PLAYER_LOGIN yet) or "login" (+ PLAYER_LOGIN, timers flushed).
"""
import pathlib
import re

from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent

MOCK = r"""
-- ---------- generic frame stub ----------
local Frame = {}
Frame.__index = function(t, k)
  local v = rawget(Frame, k)
  if v then return v end
  return function() end      -- any other method: no-op
end
local allFrames, eventFrames = {}, {}
function ALLFRAMES() return allFrames end
local function newFrame(kind, name, parent)
  local f = setmetatable({ _kind = kind, _shown = true, _scripts = {}, _hooks = {}, _attr = {}, _text = "", _name = name,
    _parent = parent }, Frame)
  allFrames[#allFrames + 1] = f
  if name then _G[name] = f end
  return f
end
function Frame:CreateFontString() return newFrame("FontString", nil, self) end
function Frame:CreateTexture() return newFrame("Texture", nil, self) end
function Frame:GetParent() return self._parent end
-- As in the client: a frame's layer passes to its children when it changes, except to frames whose
-- layer is fixed (those ignore SetFrameStrata too).
function Frame:GetFrameStrata()
  local parent = rawget(self, "_parent")
  return rawget(self, "_strata") or (parent and parent:GetFrameStrata()) or "MEDIUM"
end
function Frame:SetFrameStrata(strata)
  if rawget(self, "_fixedStrata") or self:GetFrameStrata() == strata then return end
  self._strata = strata
  for _, f in ipairs(allFrames) do
    if rawget(f, "_parent") == self then f:SetFrameStrata(strata) end
  end
end
function Frame:SetFixedFrameStrata(fixed) self._fixedStrata = fixed end
function Frame:CreateAnimationGroup() return newFrame("AnimationGroup") end
function Frame:CreateAnimation() return newFrame("Animation") end
function Frame:SetScript(k, fn) self._scripts[k] = fn end
function Frame:GetScript(k) return self._scripts[k] end
function Frame:HookScript(k, fn) self._hooks[k] = self._hooks[k] or {}; table.insert(self._hooks[k], fn) end
local function run(f, k, ...)
  if f._scripts[k] then f._scripts[k](f, ...) end
  for _, h in ipairs(f._hooks[k] or {}) do h(f, ...) end
end
_G.RunScript_ = run
function Frame:Show() if not self._shown then self._shown = true; run(self, "OnShow") end end
function Frame:Hide() if self._shown then self._shown = false; run(self, "OnHide") end end
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:IsShown() return self._shown end
function Frame:IsVisible()
  local f = self
  while f do if not f._shown then return false end f = rawget(f, "_parent") end
  return true
end
function Frame:SetText(t) self._text = t end
function Frame:GetText() return self._text end
function Frame:SetAttribute(k, v) self._attr[k] = v; if v ~= nil then secureLog = secureLog or {}; table.insert(secureLog, k .. "=" .. tostring(v)) end end
function Frame:GetAttribute(k) return self._attr[k] end
function Frame:GetPoint() return "CENTER", nil, "CENTER", 0, 0 end
function Frame:GetChecked() return self._checked end
function Frame:SetChecked(v) self._checked = v end
function Frame:HasFocus() return false end
function Frame:RegisterEvent(e) eventFrames[e] = eventFrames[e] or {}; table.insert(eventFrames[e], self) end
function Frame:GetName() return self._name end
function Frame:Click(button, down)
  run(self, "PreClick", button, down)
  run(self, "OnClick", button, down)
  run(self, "PostClick", button, down)
end

function CreateFrame(kind, name, parent, template)
  local f = newFrame(kind, name, parent)
  f._shown = (kind ~= "Frame" or name == nil) -- named frames default hidden-ish? keep simple
  f._shown = true
  return f
end

function FireEvent(e, ...)
  for _, f in ipairs(eventFrames[e] or {}) do
    if f._scripts.OnEvent then f._scripts.OnEvent(f, e, ...) end
  end
end

-- ---------- timers and the clock ----------
-- GetTime is a virtual clock that only moves with Advance. FlushTimers runs every timer at once,
-- whatever its delay, without moving the clock (most tests only need "eventually").
-- Advance(dt) moves the clock dt seconds and runs the timers that fall due, in order: for tests
-- of what happens when.
NOW = 1000
local timers, seq = {}, 0
C_Timer = { After = function(delay, fn) seq = seq + 1; table.insert(timers, { due = NOW + (delay or 0), seq = seq, fn = fn }) end }
function FlushTimers(max)
  for _ = 1, (max or 200) do
    if #timers == 0 then return end
    local list = timers; timers = {}
    for _, t in ipairs(list) do t.fn() end
  end
end
function Advance(dt)
  local target = NOW + dt
  while true do
    local best
    for i, t in ipairs(timers) do
      if t.due <= target + 1e-9 and (not best or t.due < timers[best].due
        or (t.due == timers[best].due and t.seq < timers[best].seq)) then best = i end
    end
    if not best then break end
    local t = table.remove(timers, best)
    NOW = math.max(NOW, t.due)
    t.fn()
  end
  NOW = target
end
function PendingTimers() return #timers end

-- ---------- misc globals ----------
UISpecialFrames = {}
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
hooksecurefunc = function(t, name, fn)
  if type(t) == "string" then t, name, fn = _G, t, name end
  local orig = t[name]
  t[name] = function(...) local r = { orig(...) }; fn(...); return table.unpack(r) end
end
geterrorhandler = function() return function(e) error(e, 0) end end
HANDLER_ERRORS = {}
-- WoW's securecallfunction calls fn and reports an error without stopping the caller.
securecallfunction = function(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then table.insert(HANDLER_ERRORS, err) end
end
GetTime = function() return NOW end
time = os.time
date = os.date
InCombatLockdown = function() return false end
UnitGUID = function() return "Player-1-0000AAAA" end
UnitName = function() return "Aurless", "Rockbottom" end
CHARACTERNAME_SURNAME_SEPARATOR = " "
GetCVarBool = function() return true end
GetBindingKey = function() return nil end
GetMoney = function() return 1000000 end
ClearCursor = function() end
GameTooltip = newFrame("GameTooltip")
GameTooltip_Hide = function() end
UIParent = newFrame("Frame", "UIParent")
Minimap = newFrame("Frame", "Minimap")
function Minimap:GetWidth() return 140 end
function Minimap:GetHeight() return 140 end
FauxScrollFrame_Update = function() end
FauxScrollFrame_GetOffset = function() return 0 end
FauxScrollFrame_OnVerticalScroll = function() end
NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
NUM_BANKBAGSLOTS = 7
Enum = { CraftingReagentType = { Basic = 1 }, BagIndex = { Bank = -1, CharacterBankTab_1 = 6 },
  AuctionHouseSortOrder = { Price = 0 }, RecipeRequirementType = { SpellFocus = 0, Totem = 1, Area = 2 }, ItemCommodityStatus = { Commodity = 2 } }
Settings = { RegisterCanvasLayoutCategory = function(p, n) return { GetID = function() return n end } end,
  RegisterAddOnCategory = function() end, OpenToCategory = function() end }
SlashCmdList = {}
printed = {}
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring(select(i, ...)) end
  table.insert(printed, table.concat(t, " ")) end

-- ---------- items ----------
ITEMS = { [2840]="Copper Bar", [3576]="Tin Bar", [2841]="Bronze Bar", [4375]="Whirring Bronze Gizmo",
  [7506]="Gnomish Universal Remote", [2770]="Copper Ore", [2771]="Tin Ore", [2592]="Wool Cloth",
  [814]="Flask of Oil", [818]="Tigerseye", [774]="Malachite", [6219]="Arclight Spanner" }
C_Item = {
  GetItemInfo = function(id) local n = ITEMS[id]; if n then return n, "|Hitem:"..id.."|h["..n.."]|h", 1,1,1,"","",1,"",1, 5 end end,
  GetItemIconByID = function() return 134400 end,
  -- Forever's takes an ItemLocation, not an ID
  GetItemMaxStackSize = function(loc) if type(loc) ~= "table" then error("Usage: local stackSize = C_Item.GetItemMaxStackSize(itemLocation)") end return 20 end,
  RequestLoadItemDataByID = function() end,
}

-- ---------- bags ----------
BAGS = { [0] = { {2841, 2} }, [-1] = { {2841, 3}, {814, 5} } } -- bag -> list of {itemID, count}
C_Container = {
  GetContainerNumSlots = function(bag) if bag == 0 then return 16 elseif bag == -1 then return 28 elseif bag >= 1 and bag <= 4 then return 0 else return 0 end end,
  GetContainerItemInfo = function(bag, slot) local b = BAGS[bag]; local e = b and b[slot]; if e then return { itemID = e[1], stackCount = e[2], isBound = e[3] } end end,
  PickupContainerItem = function() end, SplitContainerItem = function() end,
  GetContainerNumFreeSlots = function(bag) if bag == 0 then return 16 - #(BAGS[0] or {}) end return 0 end,
}

-- ---------- mail ----------
INBOX = {} -- { { cod = copper, items = { {itemID, count}, ... } } }
ATTACHMENTS_MAX_RECEIVE = 12
GetInboxNumItems = function() return #INBOX end
GetInboxHeaderInfo = function(i) local l = INBOX[i]; return nil, nil, "Auction House", "Auction won", 0, l and l.cod or 0 end
GetInboxItem = function(i, j) local l = INBOX[i]; local a = l and l.items[j]; if a then return "x", a[1], 134400, a[2] end end
TakeInboxItem = function(i, j)
  local l = INBOX[i]; local a = l and table.remove(l.items, j)
  if a then table.insert(BAGS[0], { a[1], a[2] }) end
  if l and #l.items == 0 then table.remove(INBOX, i) end
  FireEvent('MAIL_INBOX_UPDATE')
end
SENDING = {}
GetSendMailItem = function(i) local a = SENDING[i]; if a then return "x", a[1], 134400, a[2] end end
SendMail = function() end

-- ---------- professions ----------
RECIPES = {
  Engineering = {
    [3942] = { name="Whirring Bronze Gizmo", out=4375, r={{2841,2},{2592,1}} },
    [9269] = { name="Gnomish Universal Remote", out=7506, r={{2841,6},{4375,1},{814,2},{818,1},{774,1}} },
  },
  Mining = {
    [2657] = { name="Smelt Copper", out=2840, r={{2770,1}} },
    [3304] = { name="Smelt Tin", out=3576, r={{2771,1}} },
    [2659] = { name="Smelt Bronze", out=2841, r={{2840,1},{3576,1}}, qty=2 },
  },
}
CASTS_MS = { [9269] = 10000, [3942] = 5000, [2657] = 3000, [3304] = 3000, [2659] = 3000 }
C_Spell = { GetSpellInfo = function(id) local ms = CASTS_MS[id]; if ms then return { castTime = ms } end end }
OPEN_PROF = nil
crafted = {}
C_TradeSkillUI = {
  GetBaseProfessionInfo = function() return { professionID = 99, professionName = OPEN_PROF } end,
  GetAllRecipeIDs = function() local ids = {} for id in pairs(RECIPES[OPEN_PROF] or {}) do ids[#ids+1] = id end return ids end,
  GetRecipeInfo = function(id) for _, list in pairs(RECIPES) do if list[id] then return { learned = true, name = list[id].name, icon = 1 } end end end,
  GetRecipeSchematic = function(id)
    for _, list in pairs(RECIPES) do local r = list[id]; if r then
      local slots = {}
      for _, g in ipairs(r.r) do slots[#slots+1] = { reagentType = 1, quantityRequired = g[2], reagents = { { itemID = g[1] } } } end
      return { outputItemID = r.out, quantityMin = r.qty or 1, quantityMax = r.qty or 1, reagentSlotSchematics = slots }
    end end
  end,
  IsDataSourceChanging = function() return false end,
  CraftRecipe = function(id, n) table.insert(crafted, { id, n }) end,
  GetRemainingRecasts = function() return REMAINING or 0 end,
  OpenTradeSkill = function() end,
  GetRecipeRequirements = function(id) return REQS[id] end,
}
REQS = {}
ProfessionsFrame = newFrame("Frame", "ProfessionsFrame")
ProfessionsFrame._shown = false
ProfessionsFrame.CraftingPage = newFrame("Frame", nil, ProfessionsFrame)
ProfessionsFrame.CraftingPage.SchematicForm = newFrame("Frame", nil, ProfessionsFrame.CraftingPage)
ProfessionsFrame.CraftingPage.CreateAllButton = newFrame("Button", nil, ProfessionsFrame.CraftingPage)
ProfessionsFrame.CraftingPage.CreateMultipleInputBox = newFrame("Frame", nil, ProfessionsFrame.CraftingPage)
ProfessionsFrame.CraftingPage.RecipeList = newFrame("Frame", nil, ProfessionsFrame.CraftingPage)
ProfessionsFrame.CraftingPage.RecipeList.SearchBox = newFrame("EditBox", nil, ProfessionsFrame.CraftingPage.RecipeList)
SELECTED_RECIPE, CREATE_QTY = nil, 1
function ProfessionsFrame.CraftingPage.SchematicForm:GetRecipeInfo() return SELECTED_RECIPE and { recipeID = SELECTED_RECIPE } end
function ProfessionsFrame.CraftingPage.CreateMultipleInputBox:GetValue() return CREATE_QTY end
UnitCastingInfo = function() return nil end

-- ---------- Auctionator ----------
PRICES = { [2840]=160, [2841]=195, [4375]=487, [7506]=9700, [2770]=150, [2771]=120, [3576]=140,
  [2592]=60, [814]=300, [818]=250, [774]=200 }
lists = {}
Auctionator = { API = { v1 = {
  GetAuctionPriceByItemID = function(_, id) return PRICES[id] end,
  GetAuctionAgeByItemID = function() return 0 end,
  ConvertToSearchString = function(_, t) return '"' .. t.searchString .. '";;;;;;;;;;;;;' .. tostring(t.quantity) end,
  CreateShoppingList = function(_, name, strings) lists[name] = strings end,
  MultiSearchAdvanced = function(_, terms) searched = terms end,
  RegisterForDBUpdate = function() end,
} } }
"""


def toc_files():
    toc = (ROOT / "Subassembly.toc").read_text()
    files = []
    for l in toc.splitlines():
        l = l.strip().replace("\\", "/")
        if l.endswith(".lua"):
            files.append(l)
        elif l.endswith(".xml"):  # library embeds: <Script file="..."/> relative to the xml
            base = (ROOT / l).parent
            for f in re.findall(r'<Script file="([^"]+)"', (ROOT / l).read_text()):
                files.append(str((base / f.replace("\\", "/")).relative_to(ROOT)))
    return files


def new_session(stage="login"):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(MOCK)
    lua.execute("NS = {}")
    loader = lua.eval("function(src, name) local f = assert(load(src, name)); return f('Subassembly', NS) end")
    files = toc_files()
    for name in files:
        loader((ROOT / name).read_text(), "@" + name)
    print("loaded", len(files), "files")
    if stage in ("loaded", "login"):
        lua.eval("function() FireEvent('ADDON_LOADED', 'Subassembly') end")()
    if stage == "login":
        lua.eval("function() FireEvent('PLAYER_LOGIN'); FlushTimers() end")()
    return lua
