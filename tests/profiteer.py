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
  local fp = { db = { shopping = shopping }, Scan = { open = false }, Market = {}, BuyList = {} }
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
