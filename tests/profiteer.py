#!/usr/bin/env python3
"""Forever Profiteer as a price source and shopping list target, against a fake of the parts of
its namespace Subassembly calls (behaviour checked against Forever Profiteer 0.9.1).

    python3 tests/profiteer.py
"""
import sys

from mock import new_session

failures = 0


def check(name, ok, got=None):
    global failures
    print(("  ok    " if ok else "  FAIL  ") + name + ("" if ok else f"   got {got!r}"))
    if not ok:
        failures += 1


FAKE = r"""function()
  FP_LISTENERS, FP_SEARCHED = {}, nil
  local shopping = { lists = { { name = "Buy List", items = { { id = 999, qty = 3 } } } }, current = 1 }
  local fp = { db = { shopping = shopping }, Scan = { open = false }, Market = {}, BuyList = {},
    MainWindow = { FitNote = function() end, Create = function() return true end, Show = function() end } }
  function fp:On(message, fn) FP_LISTENERS[message] = fn end
  function fp.Market.Current(id, neutral)
    assert(neutral == false, "the faction's market")
    if PRICES[id] then return PRICES[id] + 1000, 5, 43200, "Your scan", false end
  end
  local BL = fp.BuyList
  function BL:Lists() return shopping.lists end
  function BL:Current() return shopping.lists[shopping.current] end
  function BL:Select(i) shopping.current = i end
  function BL:NewList(name)
    shopping.lists[#shopping.lists + 1] = { name = name, items = {} }
    self:Select(#shopping.lists)
  end
  function BL:Clear() wipe(self:Current().items) end
  function BL:Add(id, qty, maxPrice, quiet)
    assert(quiet == true, "no chat line per item")
    for _, e in ipairs(self:Current().items) do if e.id == id then e.qty = e.qty + qty return end end
    table.insert(self:Current().items, { id = id, qty = qty, max = maxPrice })
  end
  function BL:Need(e) return e.qty end
  function BL:SearchAll() FP_SEARCHED = self:Current().name end
  ForeverProfiteer = fp
end"""

STAND_INS = r"""function()
  Auctionator = { ForeverProfiteer = true, Database = {}, API = { v1 = {
    GetAuctionPriceByItemID = function(_, id) return PRICES[id] end,
    GetAuctionAgeByItemID = function() return 0 end,
    RegisterForDBUpdate = function() end,
    MultiSearchAdvanced = function() end,
  } } }
  TSM_API = { ForeverProfiteer = true, GetCustomPriceValue = function() return 7 end }
end"""


def session(before="", auctionator=False):
    lua = new_session("none")
    L = lua.eval
    L(FAKE)()
    if not auctionator:
        L("function() Auctionator = nil end")()
    if before:
        L("function() " + before + " end")()
    L("function() FireEvent('ADDON_LOADED', 'Subassembly'); FireEvent('PLAYER_LOGIN'); FlushTimers() end")()
    L("function() NS.AddPlan(7506, 1); FlushTimers() end")()
    return L


# A shopping list without needing recipes: one row per item to buy.
ROWS = "NS.model.ahRows = { { itemID = 2840, qty = 12 }, { itemID = 2841, qty = 4 } }"
OPEN_AH = "AuctionHouseFrame = CreateFrame('Frame', 'AuctionHouseFrame'); ForeverProfiteer.Scan.open = true"

print("Prices from Profiteer alone")
L = session()
check("it's the source", L("(NS.ActivePriceSource())") == "Profiteer", L("(NS.ActivePriceSource())"))
check("lowest listing", L("NS.ScanPrice(2840)") == 1160, L("NS.ScanPrice(2840)"))
check("age in days, from its seconds", L("NS.ScanAge(2840)") == 0.5, L("NS.ScanAge(2840)"))
check("an item it doesn't know has no price or age", L("NS.ScanPrice(1) == nil and NS.ScanAge(1) == nil"))
L("function() M0 = NS.model; FP_LISTENERS.SCAN_DONE('SCAN_DONE', true, 10); FlushTimers() end")()
check("its finished scan recalculates", L("NS.model ~= M0"))

print("Choosing between sources")
L = session(auctionator=True)
check("Auctionator still comes first", L("(NS.ActivePriceSource())") == "Auctionator")
check("and gets the list", L("NS.ListTarget()") == "Auctionator", L("NS.ListTarget()"))
L("function() NS.settings.priceSources = { 'Profiteer', 'Auctionator', 'TSM', 'Countinghouse' } end")()
check("Profiteer when picked", L("(NS.ActivePriceSource())") == "Profiteer")
check("the list follows the pick", L("NS.ListTarget()") == "Profiteer", L("NS.ListTarget()"))
L = session("SubassemblyDB = { settings = { priceSources = { 'TSM', 'Auctionator', 'Countinghouse' } } }")
check("an order saved before gains it, last", L("table.concat(NS.settings.priceSources, ' ')")
      == "TSM Auctionator Countinghouse Profiteer", L("table.concat(NS.settings.priceSources, ' ')"))

print("Its stand-ins for Auctionator and TSM")
L = session("(" + STAND_INS + ")()")
check("shown as Profiteer, not Auctionator or TSM", L("(NS.ActivePriceSource())") == "Profiteer", L("(NS.ActivePriceSource())"))
check("neither counts as installed", not L("NS.PriceProviders.Auctionator.Available()") and not L("NS.PriceProviders.TSM.Available()"))
L = session("(" + STAND_INS + ")(); ForeverProfiteer.Market = nil")
check("used when its own prices can't be read", L("(NS.ActivePriceSource())") == "Auctionator", L("(NS.ActivePriceSource())"))
check("price through the stand-in", L("NS.ScanPrice(2840)") == 160, L("NS.ScanPrice(2840)"))

print("Shopping list")
L = session()
L("function() " + ROWS + "; NS.ExportShoppingList() end")()
LISTS = "ForeverProfiteer.db.shopping.lists"
check("a Subassembly list, shown", L("#" + LISTS) == 2 and L("ForeverProfiteer.BuyList:Current().name") == "Subassembly")
check("every item with its quantity", L(f"#{LISTS}[2].items == 2 and {LISTS}[2].items[1].id == 2840 and {LISTS}[2].items[1].qty == 12"))
check("your own list untouched", L(f"#{LISTS}[1].items == 1 and {LISTS}[1].items[1].qty == 3"))
check("no search with the AH closed", L("FP_SEARCHED == nil"))
check("chat names Profiteer", "sent to Profiteer (2 items)" in L("printed[#printed]"), L("printed[#printed]"))
L("function() ForeverProfiteer.BuyList:Select(1); " + ROWS + "; NS.ExportShoppingList() end")()
check("sent again: replaced, not doubled", L(f"#{LISTS} == 2 and #{LISTS}[2].items == 2 and {LISTS}[2].items[1].qty == 12"))
L("function() " + OPEN_AH + "; NS.ExportShoppingList() end")()
check("AH open: Profiteer searches the list", L("FP_SEARCHED") == "Subassembly", L("FP_SEARCHED"))
check("Next card says so", L("NS.NextCard().action.text") == "Search in Profiteer", L("NS.NextCard().action.text"))
check("and its button works", L("NS.NextCard().action.enabled") is True)
L("function() NS.model.ahRows = {}; NS.ExportShoppingList() end")()
check("nothing to buy leaves the list alone", L(f"#{LISTS}[2].items") == 2)

def menus_on_top(L):
    """The plan menu, the Lists menu and the item search: anything lower and the window shows through."""
    return L("""(function() for _, f in ipairs(MENUS) do
      if f:GetFrameStrata() ~= 'DIALOG' or (f.rows and f.rows[1]:GetFrameStrata() ~= 'DIALOG') then return false end
    end return #MENUS end)()""")


print("Docking at the Auction House")
# Profiteer hides Blizzard's window by moving it far off the screen: it still counts as shown.
BUILT_LATER = r"""
  function ForeverProfiteer.MainWindow:Create()
    if not ForeverProfiteerFrame then CreateFrame('Frame', 'ForeverProfiteerFrame'):Hide() end
    return true
  end
  function ForeverProfiteer.MainWindow:Show() self:Create(); PLACE(ForeverProfiteerFrame, 526, 1606); ForeverProfiteerFrame:Show() end
"""
WINDOWS = r"""function()
  local function place(f, left, right) f.L, f.R = left, right
    function f:GetLeft() return self.L end function f:GetRight() return self.R end
    function f:GetEffectiveScale() return 1 end return f end
  PLACE = place
  place(UIParent, 0, 2133); function UIParent:GetWidth() return 2133 end
  AuctionHouseFrame = CreateFrame('Frame', 'AuctionHouseFrame'); AuctionHouseFrame:Hide()
  function OPEN_AH()
    ForeverProfiteer.Scan.open = true; place(AuctionHouseFrame, 16, 816); AuctionHouseFrame:Show()
    ForeverProfiteer.MainWindow:Show(); place(AuctionHouseFrame, 100000, 100800); FlushTimers()
  end
  FireEvent('ADDON_LOADED', 'Blizzard_AuctionHouseUI')
  NS.ShowWindow()
  function SubassemblyFrame:GetWidth() return 464 end
  function SubassemblyFrame:GetEffectiveScale() return 1 end
  function SubassemblyFrame:SetPoint(...) DOCK = { ... } end
  MENUS = {}
  for _, f in ipairs(ALLFRAMES()) do
    local parent = rawget(f, '_parent')
    if parent and f:GetFrameStrata() == 'DIALOG' and parent:GetFrameStrata() ~= 'DIALOG' then MENUS[#MENUS + 1] = f end
  end
end"""


def at_ah(extra=""):
    L = session(BUILT_LATER)
    L(WINDOWS)()
    L("function() " + extra + " OPEN_AH() end")()
    return L


L = at_ah()
check("beside Profiteer's window, not the parked one", L("DOCK[2] == ForeverProfiteerFrame"), L("DOCK[2] and DOCK[2]:GetName()"))
check("on its right", L("DOCK[1] == 'TOPLEFT' and DOCK[3] == 'TOPRIGHT'"))
check("not behind it", L("SubassemblyFrame:GetFrameStrata()") == "HIGH", L("SubassemblyFrame:GetFrameStrata()"))
check("menus stay above the window", menus_on_top(L) == 3, menus_on_top(L))
L("function() ForeverProfiteerFrame.L, ForeverProfiteerFrame.R = 1000, 2080; RunScript_(ForeverProfiteerFrame, 'OnDragStop') end")()
check("dragged to the right edge: on its left", L("DOCK[1] == 'TOPRIGHT' and DOCK[3] == 'TOPLEFT'"), L("DOCK[1]"))
L("function() ForeverProfiteerFrame.L, ForeverProfiteerFrame.R = 100, 2033; RunScript_(ForeverProfiteerFrame, 'OnDragStop') end")()
check("no room either side: free to drag, on the screen", L("DOCK[2] == UIParent and not SubassemblyFrame.docked"))
L("function() AuctionHouseFrame.L, AuctionHouseFrame.R = 16, 816; ForeverProfiteerFrame:Hide() end")()
check("switched to Blizzard's window: beside that", L("DOCK[2] == AuctionHouseFrame") and L("SubassemblyFrame:GetFrameStrata()") == "MEDIUM", L("SubassemblyFrame:GetFrameStrata()"))
check("and the menus still above it", menus_on_top(L) == 3, menus_on_top(L))
L("function() ForeverProfiteerFrame:Show(); AuctionHouseFrame:Hide() end")()
check("Profiteer open away from the AH: not docked to it", L("DOCK[2] ~= ForeverProfiteerFrame"))
L = at_ah("ForeverProfiteer.MainWindow.Show = function() end;")
check("Blizzard's window off the screen, nothing else found: never follows it", L("DOCK[2] == nil or DOCK[2] == UIParent") and not L("SubassemblyFrame.docked"))

print("Buy quantity")
# Its Buy panel: `detail` holds the number box, `buyFor` the row the box was last started for.
PANEL = r"""function()
  LISTED, LIMIT = 500, nil
  local fp, detail = ForeverProfiteer, CreateFrame('Frame')
  local bp = CreateFrame('Frame', nil, detail)
  BOX = CreateFrame('EditBox'); detail.buyQty, detail.buyPanel = BOX, bp
  fp.AHSearch = { listIds = { 2840 }, queryLabel = '"Subassembly"',
    CommodityCost = function(_, qty) local n = math.min(qty, LISTED); return n * 100, n end,
    LimitQty = function(_, qty) return math.min(qty, LIMIT or qty) end }
  local function update() if bp.row then fp.MainWindow.FitNote(bp, {}, 66, 96) end end
  function BOX:SetText(t) self._text = t; update() end
  function PICK(id, key)
    if detail.buyFor ~= key then detail.buyFor = key; BOX:SetText('1') end
    bp.row = { itemID = id, key = key }; update()
  end
  function MARK() detail.buyFor = 'a:2:30'; BOX:SetText('30'); update() end
  NS.model.ahRows = { { itemID = 2840, qty = 12 }, { itemID = 2841, qty = 4 } }
  NS.ExportShoppingList()
end"""


def buying(extra=""):
    L = session()
    L(PANEL)()
    L("function() " + extra + " PICK(2840, 'a') end")()
    return L


L = buying()
check("starts at what the list needs", L("BOX:GetText()") == "12", L("BOX:GetText()"))
L("function() BOX:SetText('5'); PICK(2840, 'a') end")()
check("a number you type stays", L("BOX:GetText()") == "5", L("BOX:GetText()"))
L("function() PICK(2841, 'b') end")()
check("the next item gets its own", L("BOX:GetText()") == "4", L("BOX:GetText()"))
L("function() PICK(2840, 'a'); local e = ForeverProfiteer.BuyList:Current().items[1]; e.qty = 2; FP_LISTENERS.BUYLIST_CHANGED() end")()
check("after buying 10 of 12: the 2 left", L("BOX:GetText()") == "2", L("BOX:GetText()"))
L("function() table.remove(ForeverProfiteer.BuyList:Current().items, 1); FP_LISTENERS.BUYLIST_CHANGED() end")()
check("all bought: back to 1", L("BOX:GetText()") == "1", L("BOX:GetText()"))
L = buying(); L("function() MARK() end")()
check("price tiers you marked keep their number", L("BOX:GetText()") == "30", L("BOX:GetText()"))
check("fewer listed: that many", buying("LISTED = 7;")("BOX:GetText()") == "7")
check("Profiteer's buy limits hold", buying("LIMIT = 3;")("BOX:GetText()") == "3")
check("a search of your own is left alone", buying("ForeverProfiteer.AHSearch.listIds = nil;")("BOX:GetText()") == "1")
check("another list is left alone", buying("ForeverProfiteer.BuyList:Select(1); ForeverProfiteer.BuyList:Add(2840, 9, nil, true);")("BOX:GetText()") == "1")
check("no error when its insides change", buying("ForeverProfiteer.AHSearch.CommodityCost = nil;")("BOX:GetText()") == "1")
# Sent, then /reload or a restart: the list is in Profiteer's saved data and searched from there.
L = session("ForeverProfiteer.BuyList:NewList('Subassembly'); ForeverProfiteer.BuyList:Add(2840, 12, nil, true)")
L(PANEL.replace("NS.ExportShoppingList()", ""))()
L("function() PICK(2840, 'a') end")()
check("a list sent before a reload still fills it", L("BOX:GetText()") == "12", L("BOX:GetText()"))

print("When a Profiteer update changes its insides")
L = session("ForeverProfiteer.BuyList.Select = function() end")
L("function() ForeverProfiteer.BuyList:NewList('Subassembly'); ForeverProfiteer.db.shopping.current = 1 end")()
L("function() " + ROWS + "; NS.ExportShoppingList() end")()
check("never clears a list that isn't ours", L(f"#{LISTS}[1].items") == 1, L(f"#{LISTS}[1].items"))
check("says it didn't work", "didn't take the list" in L("printed[#printed]"), L("printed[#printed]"))
L = session("ForeverProfiteer.BuyList.Add = nil; ForeverProfiteer.Market.Current = function() error('x') end; ForeverProfiteer.On = nil")
check("no list target without its list functions", L("NS.ListTarget() == nil"))
check("a price call that fails is no price, not an error", L("NS.ScanPrice(2840) == nil"))
L = session("ForeverProfiteer = nil")
check("not installed: nothing found", L("NS.ActivePriceSource() == nil and NS.ListTarget() == nil"))
L("function() NS.ExportShoppingList() end")()
check("and says what to install", "Auctionator or Profiteer" in L("printed[#printed]"), L("printed[#printed]"))

print()
if failures:
    print(f"{failures} failure(s)"); sys.exit(1)
print("profiteer passed")
