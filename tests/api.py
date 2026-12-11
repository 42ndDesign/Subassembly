"""Public API tests: Subassembly.API.v1 against the mock client (tests/mock.py).

Run: uv run --with lupa python3 tests/api.py
"""
import sys

from mock import new_session

failures = 0


def check(label, cond, detail=""):
    global failures
    print(("  ok   " if cond else "  FAIL ") + label + ("" if cond else f"  [{detail}]"))
    if not cond:
        failures += 1


def scanned_session():
    """A logged-in session with both professions read (5 recipes), like smoke.py's start."""
    lua = new_session("login")
    lua.eval("""function()
      OPEN_PROF = 'Engineering'; ProfessionsFrame:Show(); FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
      OPEN_PROF = 'Mining'; FireEvent('TRADE_SKILL_LIST_UPDATE'); FlushTimers()
    end""")()
    return lua


lua = scanned_session()
L = lua.eval
check("mock session scanned 5 recipes", L("NS.Count(SubassemblyDB.recipes)") == 5)

print("Craft log internals")
L("""function()
  LOGGED = {}
  NS.On('SUB_CRAFT_LOGGED', function(e) table.insert(LOGGED, e or false) end)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, 2659)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 })
  FlushTimers()
end""")()
check("cast and result each fire SUB_CRAFT_LOGGED", L("#LOGGED") == 2, L("#LOGGED"))
check("the result event passes the entry", L("LOGGED[2] and LOGGED[2].o") == 2841)
avg = L("function() local e, w = NS.AvgCrafted(2841); return e, w end")()
check("average 150 each over 30 days", avg == (150, "30 days"), avg)
check("matches CraftHistory", L("NS.CraftHistory(2841).avgEach") == avg[0])
L("function() for _, e in ipairs(SubassemblyDB.craftLog) do if e.o == 2841 then e.t = e.t - 40 * 86400 end end end")()
avg = L("function() local e, w = NS.AvgCrafted(2841); return e, w end")()
check("older crafts: all time", avg == (150, "all time"), avg)
check("all time matches CraftHistory", L("NS.CraftHistory(2841).avgWindow") == "all time")
L("function() for _, e in ipairs(SubassemblyDB.craftLog) do if e.o == 2841 then e.t = e.t + 40 * 86400 end end end")()
check("never crafted: nil", L("NS.AvgCrafted(7506)") is None)
check("AH cut exported", L("NS.AH_CUT") == 0.95)

print("addedBy and CreateList")
L("function() NS.ClearAllPlans(); P1, C1 = NS.AddPlan(4375, 1, 'X'); P2, C2 = NS.AddPlan(4375, 1, 'Y') end")()
check("new plan: created, attributed", L("C1") is True and L("P1.addedBy") == "X")
check("raised plan: not created, keeps addedBy", L("C2") is False and L("P2.addedBy") == "X" and L("P2.qty") == 2)
L("function() NS.ClearAllPlans() end")()
L("function() SEL0 = SubassemblyDB.selectedList; LQ = NS.CreateList('Quiet', nil, true) end")()
check("CreateList with noSelect keeps the selection", L("SubassemblyDB.selectedList") == L("SEL0"))
L("""function()
  NS.SetListTarget(LQ.id, 4375, 3, 'X'); NS.SetListTarget(LQ.id, 4375, 5, 'Y'); NS.AddToList(LQ.id, 2841, 'Z')
end""")()
check("list item attributed on add only", L("LQ.items[1].addedBy") == "X" and L("LQ.items[1].target") == 5)
check("AddToList passes addedBy", L("LQ.items[2].addedBy") == "Z")
check("ListRows carry addedBy", L("NS.ListRows(LQ)[1].addedBy") == "X")
L("function() LS = NS.CreateList('Loud') end")()
check("CreateList without the flag selects", L("SubassemblyDB.selectedList") == L("LS.id"))
L("function() NS.DeleteList(LQ.id); NS.DeleteList(LS.id); FlushTimers() end")()

print("Foundation: table, readiness, events")
early = new_session("loaded")
E = early.eval
check("v1 table with MINOR 1", E("Subassembly.API.v1.MINOR") == 1)
for fn in ("RegisterCallback", "UnregisterCallback", "UnregisterAllCallbacks", "IsReady"):
    check(f"{fn} is a function", E(f"type(Subassembly.API.v1.{fn})") == "function")
check("not ready before PLAYER_LOGIN", E("Subassembly.API.v1.IsReady()") is False)
E("""function()
  local api = Subassembly.API.v1
  CONS = {}; READYS = {}; SEEN = {}
  api.RegisterCallback(CONS, 'READY', function(ev) table.insert(READYS, { ev, api.IsReady() }) end)
  api.RegisterCallback(CONS, 'PLANS_CHANGED', function(ev) table.insert(SEEN, ev) end)
  NS.AddPlan(4375, 1)
end""")()
check("no events before ready", E("#SEEN") == 0, E("#SEEN"))
E("function() FireEvent('PLAYER_LOGIN'); FlushTimers() end")()
check("READY fires once", E("#READYS") == 1, E("#READYS"))
check("READY handler gets the event name and sees IsReady", E("READYS[1][1]") == "READY" and E("READYS[1][2]") is True)

E("""function()
  local api = Subassembly.API.v1
  GOT = {}
  local function rec(ev, ...) table.insert(GOT, { ev, ... }) end
  for _, ev in ipairs({ 'PLANS_CHANGED', 'LISTS_CHANGED', 'CRAFT_LOG_UPDATED', 'RECIPES_CHANGED' }) do
    api.RegisterCallback(GOT, ev, rec)
  end
end""")()
E("function() NS.AddPlan(4375, 1) end")()
check("PLANS_CHANGED forwarded", E("GOT[#GOT][1]") == "PLANS_CHANGED")
E("function() NS.CreateList('E', nil, true); FlushTimers() end")()
check("LISTS_CHANGED forwarded", E("GOT[#GOT][1]") == "LISTS_CHANGED")
E("function() NS.Fire('SUB_CRAFT_LOGGED', { o = 2841 }) end")()
check("CRAFT_LOG_UPDATED with the itemID", E("GOT[#GOT][1]") == "CRAFT_LOG_UPDATED" and E("GOT[#GOT][2]") == 2841)
E("function() NS.Fire('SUB_CRAFT_LOGGED') end")()
check("CRAFT_LOG_UPDATED nil for many", E("GOT[#GOT][1]") == "CRAFT_LOG_UPDATED" and E("GOT[#GOT][2]") is None)
E("""function()
  N0 = #GOT
  NS.Fire('SUB_RECIPES_CHANGED'); NS.Fire('SUB_RECIPES_CHANGED'); NS.Fire('SUB_SETTINGS_CHANGED')
  NBEFORE = #GOT
  FlushTimers()
end""")()
check("RECIPES_CHANGED waits for the next frame", E("NBEFORE") == E("N0"))
recipes_events = E("function() local n = 0 for i = N0 + 1, #GOT do if GOT[i][1] == 'RECIPES_CHANGED' then n = n + 1 end end return n end")()
check("RECIPES_CHANGED coalesced to one", recipes_events == 1, recipes_events)
E("""function()
  local api = Subassembly.API.v1
  BAD, GOOD = {}, {}; HANDLER_ERRORS = {}; OKRAN = false
  api.RegisterCallback(BAD, 'LISTS_CHANGED', function() error('boom') end)
  api.RegisterCallback(GOOD, 'LISTS_CHANGED', function() OKRAN = true end)
  NS.Fire('SUB_LISTS_CHANGED')
end""")()
check("a failing handler doesn't stop the others", E("OKRAN") is True and E("#HANDLER_ERRORS") == 1)

print("Reads")
A = "Subassembly.API.v1"
L(f"function() API = {A} end")()
fresh = new_session("loaded")
check("GetItemCost before ready: nil", fresh.eval("Subassembly.API.v1.GetItemCost('T', 2841)") is None)
check("GetPlans before ready: nil", fresh.eval("Subassembly.API.v1.GetPlans('T')") is None)

c = L("API.GetItemCost('T', 2841)")
check("lastCrafted 150 'then'", c.lastCrafted.each == 150 and c.lastCrafted.how == "then" and c.lastCrafted.time is not None)
check("avgCrafted 150 over 30 days", c.avgCrafted.each == 150 and c.avgCrafted.window == "30 days")
check("makeNow 135 by Smelt Bronze", c.makeNow.each == 135 and c.makeNow.recipeID == 2659, (c.makeNow.each, c.makeNow.recipeID))
check("buyNow 195 AH", c.buyNow.each == 195 and c.buyNow.source == "AH")
check("sellNow 185 AH", c.sellNow.each == 185 and c.sellNow.source == "AH", c.sellNow.each)
for arg in ('"2841"', '"|cff1eff00|Hitem:2841::::|h[Bronze Bar]|h|r"', '"item:2841:0"'):
    check(f"item argument {arg[:18]}…", L(f"API.GetItemCost('T', {arg}).itemID") == 2841)
w = L("API.GetItemCost('T', 2592)")
check("no craft data: itemID, no craft-based costs", w.itemID == 2592 and w.lastCrafted is None and w.makeNow is None)

check("break-even on last crafted 158", L("API.GetBreakEven('T', 2841, 'lastCrafted')") == 158)
check("break-even covers the cost", L("""function()
  local be, each = API.GetBreakEven('T', 2841, 'lastCrafted'), API.GetItemCost('T', 2841).lastCrafted.each
  return math.floor(be * NS.AH_CUT) >= math.ceil(each) and math.floor((be - 1) * NS.AH_CUT) < math.ceil(each)
end""")())
check("break-even with a fractional cost", L("""function()
  local orig = NS.AvgCrafted
  NS.AvgCrafted = function() return 100.5, '30 days' end
  local be = API.GetBreakEven('T', 2841, 'avgCrafted')
  NS.AvgCrafted = orig
  return be == 107 and math.floor(be * NS.AH_CUT) >= 101 and math.floor((be - 1) * NS.AH_CUT) < 101
end""")())
check("break-even on lastCrafted never runs MakeCost", L("""function()
  local orig, calls = NS.Planner.MakeCost, 0
  NS.Planner.MakeCost = function(...) calls = calls + 1; return orig(...) end
  local ok, be = pcall(API.GetBreakEven, 'T', 2841, 'lastCrafted')
  NS.Planner.MakeCost = orig
  return ok and be == 158 and calls == 0
end""")())
check("break-even nil without a value", L("API.GetBreakEven('T', 2592, 'makeNow')") is None)

# caller errors, blamed on the calling chunk
blame = L("""function(src)
  local f = assert(load(src, '@caller.lua'))
  local ok, err = pcall(f)
  return ok, err
end""")
for src, label in (("Subassembly.API.v1.GetItemCost('', 2841)", "empty caller"),
                   ("Subassembly.API.v1.GetItemCost('T', 0)", "item 0"),
                   ("Subassembly.API.v1.GetItemCost('T', 2841.5)", "non-integer item"),
                   ("Subassembly.API.v1.GetItemCost('T', {})", "table item"),
                   ("Subassembly.API.v1.GetBreakEven('T', 2841, 'cheapest')", "unknown basis"),
                   ("Subassembly.API.v1.GetCraftHistory('T', 2841, 'ten')", "non-number limit"),
                   ("Subassembly.API.v1.GetItemCost('T', math.huge)", "infinite item"),
                   ("Subassembly.API.v1.GetItemCost('T', '1e999')", "overflowing exponent string"),
                   ("Subassembly.API.v1.GetItemCost('T', '0x10')", "hex string item"),
                   ("Subassembly.API.v1.GetItemCost('T', '1e3')", "exponent string item"),
                   ("Subassembly.API.v1.GetItemCost('T', 0/0)", "nan item"),
                   ("Subassembly.API.v1.GetItemCost(string.rep('a', 65), 2841)", "65-character caller"),
                   ("Subassembly.API.v1.GetItemCost('a|cffff0000b', 2841)", "caller with a pipe"),
                   ("Subassembly.API.v1.AddToList('T', 4375, nil, '   ')", "whitespace-only list name")):
    ok, err = blame(src)
    check(f"caller error: {label}", ok is False and "Subassembly API: " in str(err) and "caller.lua:" in str(err), err)

h = L("API.GetCraftHistory('T', 2841)")
check("history made 2", h.made == 2, h.made)
b = h.batches[1]
check("batch shape", b.characterKey == "Player-1-0000AAAA" and b.character and b.recipeID == 2659 and b.time and b.reagents[1].itemID)
check("history of never-crafted: nil", L("API.GetCraftHistory('T', 7506)") is None)
check("maxBatches 0 clamps to 1", L("#API.GetCraftHistory('T', 2841, 0).batches") == 1)
check("crafted items list bronze", L("API.GetCraftedItems('T')[1].itemID") == 2841)

cc = L("API.CanCraft('T', 2841)")
check("CanCraft bronze", cc[1].recipeID == 2659 and cc[1].crafterKey == "Player-1-0000AAAA" and cc[1].crafter and cc[1].prof)
check("CanCraft wool: nil", L("API.CanCraft('T', 2592)") is None)

L("function() NS.ClearAllPlans(); NS.AddPlan(4375, 1, 'X'); LR = NS.CreateList('R', nil, true); NS.SetListTarget(LR.id, 4375, 3) end")()
check("GetPlans shape", L("API.GetPlans('T')[1].itemID") == 4375 and L("API.GetPlans('T')[1].addedBy") == "X")
L("function() API.GetPlans('T')[1].qty = 999; local ls = API.GetLists('T'); ls[#ls].items[1].target = 999 end")()
check("GetPlans is a copy", L("NS.Plans()[1].qty") == 1)
check("GetLists is a copy", L("LR.items[1].target") == 3)

ops = L("API.GetOpportunities('T', 2)")
check("opportunities limited to 2", L("#API.GetOpportunities('T', 2)") == 2)
check("opportunity rows have yield and profit", ops[1]["yield"] and ops[1].profit is not None and ops[2].profit is not None)
check("sorted by profit", ops[1].profit >= ops[2].profit)
L("function() NS.ClearAllPlans(); NS.DeleteList(LR.id); FlushTimers() end")()

print("Writes")
check("write before ready raises", fresh.eval("function() return pcall(Subassembly.API.v1.AddPlan, 'T', 2841, 1) end")()[0] is False)
for args, label in (("'T', 2841, 0", "qty 0"), ("'T', 2841, 10001", "qty 10001"), ("'T', 2841, 2.5", "qty 2.5"),
                    ("'T', 2841, '3'", "qty string")):
    check(f"AddPlan raises on {label}", L(f"function() return pcall(API.AddPlan, {args}) end")()[0] is False)
for args, label in (("'T', 4375, 0, 'L'", "target 0"), ("'T', 4375, 100001, 'L'", "target 100001"),
                    ("'T', 4375, 1.5, 'L'", "target 1.5"), ("'T', 4375, nil, nil", "nil list"), ("'T', 4375, nil, ''", "empty list")):
    check(f"AddToList raises on {label}", L(f"function() return pcall(API.AddToList, {args}) end")()[0] is False)

L("function() NS.ClearAllPlans(); FlushTimers(); printed = {} end")()
r1 = L("function() return API.AddPlan('Tester', 2841, 3) end")()
check("AddPlan rounds up to whole crafts", r1[1] == 4, r1)
check("new plan attributed", L("NS.Plans()[1].addedBy") == "Tester")
r2 = L("function() return API.AddPlan('Other', 2841, 1) end")()
check("raise returns the same plan and the total", r2[0] == r1[0] and r2[1] == 6, r2)
check("raise doesn't re-attribute", L("NS.Plans()[1].addedBy") == "Tester")
r3 = L("function() return API.AddPlan('Tester', 2592, 1) end")()
check("not craftable", r3 == (None, "not_craftable") and L("#NS.Plans()") == 1, r3)

L("function() SEL1 = SubassemblyDB.selectedList; NLISTS = #NS.Lists() end")()
a1 = L("function() return API.AddToList('Tester', 4375, nil, 'Gizmos') end")()
check("list created by name, item added at a craft's worth",
      a1[0] is not None and a1[1] == L("NS.DefaultTarget(4375)") and L("#NS.Lists()") == L("NLISTS") + 1, a1)
check("created list not selected", L("SubassemblyDB.selectedList") == L("SEL1"))
check("list item attributed", L(f"NS.GetList({a1[0]}).items[1].addedBy") == "Tester")
a2 = L("function() return API.AddToList('Tester', 4375, 7, 'Gizmos') end")()
check("target set", a2 == (a1[0], 7), a2)
L("function() FlushTimers(); printed = {} end")()
a3 = L(f"function() return API.AddToList('Tester', 4375, nil, {a1[0]}) end")()
L("function() FlushTimers() end")()
check("existing item, nil target: unchanged and silent", a3 == (a1[0], 7) and L("#printed") == 0, (a3, L("#printed")))
check("unknown list id", L("function() return API.AddToList('Tester', 4375, nil, 9999) end")() == (None, "no_list"))
L("function() NLISTS = #NS.Lists() end")()
check("not craftable creates no list",
      L("function() return API.AddToList('Tester', 2592, nil, 'New') end")() == (None, "not_craftable") and L("#NS.Lists()") == L("NLISTS"))

L("function() NLISTS = #NS.Lists() end")()
tr = L("function() return API.AddToList('Tester', 4375, nil, '  Trimmed  ') end")()
check("list name is trimmed on create", L(f"NS.GetList({tr[0]}).name") == "Trimmed")
tr2 = L("function() return API.AddToList('Tester', 4375, nil, ' Trimmed') end")()
check("trimmed name matches the existing list", tr2[0] == tr[0] and L("#NS.Lists()") == L("NLISTS") + 1, tr2)
L("function() NS.DeleteList(%d); FlushTimers() end" % tr[0])()

L("function() NS.ClearAllPlans(); FlushTimers(); printed = {} end")()
L("""function()
  API.AddPlan('A1', 2841, 2); API.AddPlan('A1', 4375, 1); API.AddPlan('A2', 7506, 1)
  NPRINT0 = #printed
  FlushTimers()
end""")()
check("nothing printed until the next frame", L("NPRINT0") == 0)
lines = list(L("printed").values())
check("one line per caller per kind", len(lines) == 2, lines)
check("lines name the caller", any("A1 added 2 plans" in l for l in lines) and any("A2 added a plan" in l for l in lines), lines)
check("lines carry the Subassembly prefix", all("Subassembly:" in l for l in lines), lines)

# The 5-item cap. The session has too few craftable items, so one item goes on 7 lists.
L("function() NS.ClearAllPlans(); FlushTimers(); printed = {}; NLISTS = #NS.Lists() end")()
L("""function()
  for i = 1, 7 do API.AddToList('Capper', 4375, nil, 'Cap' .. i) end
  FlushTimers()
end""")()
cap_lines = [l for l in L("printed").values() if "Capper added 7 list items" in l]
check("notice caps a line at 5 items", len(cap_lines) == 1 and "…and 2 more)" in cap_lines[0], list(L("printed").values()))
L("function() for _, l in ipairs(NS.Lists()) do if l.name:find('^Cap%d$') then NS.DeleteList(l.id) end end; FlushTimers() end")()

L("function() API.ShowWindow('T'); API.ShowCraftLog('T', 2841); FlushTimers() end")()
check("ShowWindow shows the planner", L("SubassemblyFrame:IsShown()") is True)
check("ShowCraftLog shows the craft log", L("SubassemblyCraftLogFrame:IsShown()") is True)
check("Show before ready raises", fresh.eval("function() return pcall(Subassembly.API.v1.ShowWindow, 'T') end")()[0] is False)
L("function() NS.ClearAllPlans(); for _, l in ipairs(NS.Lists()) do if l.name == 'Gizmos' then NS.DeleteList(l.id) end end; FlushTimers() end")()

print("v1 contract (frozen: removing or renaming anything here breaks consumers)")
V1_FUNCTIONS = ["IsReady", "RegisterCallback", "UnregisterCallback", "UnregisterAllCallbacks",
                "GetItemCost", "GetBreakEven", "GetCraftHistory", "GetCraftedItems", "CanCraft",
                "GetPlans", "GetLists", "GetOpportunities", "AddPlan", "AddToList", "ShowWindow", "ShowCraftLog"]
for fn in V1_FUNCTIONS:
    check(f"v1.{fn}", L(f"type(Subassembly.API.v1.{fn})") == "function")
check("v1.MINOR is a number", L("type(Subassembly.API.v1.MINOR)") == "number")

def has(t, fields, label):
    missing = [f for f in fields if t[f] is None]
    check(f"{label} fields", not missing, missing)

L("""function()
  NS.ClearAllPlans(); NS.AddPlan(2841, 2, 'C')
  LC = NS.CreateList('Contract', nil, true); NS.SetListTarget(LC.id, 2841, 4, 'C')
end""")()
c = L("API.GetItemCost('T', 2841)")
has(c, ["itemID", "lastCrafted", "avgCrafted", "makeNow", "buyNow", "sellNow"], "GetItemCost")
has(c.lastCrafted, ["each", "time", "how"], "lastCrafted")
has(c.avgCrafted, ["each", "window"], "avgCrafted")
has(c.makeNow, ["each", "recipeID"], "makeNow")
has(c.buyNow, ["each", "source"], "buyNow")
has(c.sellNow, ["each", "source"], "sellNow")
h = L("API.GetCraftHistory('T', 2841)")
has(h, ["itemID", "made", "recent", "avgEach", "avgWindow", "batches", "days"], "GetCraftHistory")
has(h.batches[1], ["time", "last", "character", "characterKey", "recipeID", "crafts", "made", "cost", "each", "how", "reagents"], "batch")
has(h.batches[1].reagents[1], ["itemID", "qty", "cost", "priced", "now"], "reagent")
has(h.days[1], ["day", "time", "made", "cost", "each", "how"], "day")
has(L("API.GetCraftedItems('T')[1]"), ["itemID", "made", "recent", "last"], "GetCraftedItems row")
has(L("API.CanCraft('T', 2841)[1]"), ["recipeID", "crafter", "crafterKey", "prof"], "CanCraft row")
has(L("API.GetPlans('T')[1]"), ["id", "itemID", "qty", "made", "addedBy", "created"], "GetPlans row")
lists = L("API.GetLists('T')")
contract_list = [l for l in lists.values() if l.name == "Contract"][0]
has(contract_list, ["id", "name", "items"], "GetLists row")
has(contract_list["items"][1], ["itemID", "target", "addedBy"], "list item")
has(L("API.GetOpportunities('T', 1)[1]"), ["itemID", "recipeID", "yield", "cost", "sell", "profit", "margin", "chainCost", "chainProfit"], "opportunity row")
L("function() NS.ClearAllPlans(); NS.DeleteList(LC.id); FlushTimers() end")()

print("Added by in tooltips")
L("""function()
  TIP = {}
  GameTooltip.AddLine = function(_, text) table.insert(TIP, tostring(text)) end
  GameTooltip.AddDoubleLine = function(_, a, b) table.insert(TIP, tostring(a) .. "=" .. tostring(b)) end
  NS.ClearAllPlans(); NS.AddPlan(2841, 2, 'Tipper'); NS.Recalc(); NS.ShowWindow(); FlushTimers()
  SubassemblyFrame.menu:Refresh() -- builds the plan menu's rows, as clicking the picker does
end""")()
tip = L("""function()
  TIP = {}
  for _, f in ipairs(ALLFRAMES()) do
    if rawget(f, '_addedByPlanRow') then local s = f:GetScript('OnEnter'); if s then s(f) end end
  end
  for _, t in ipairs(TIP) do if t:find('Added by Tipper') then return true end end
  return false
end""")()
check("plan menu row tooltip names who added it", tip is True)
L("function() NS.ClearAllPlans(); FlushTimers() end")()

# Negative and stale cases for the plan menu, and the Lists view row tooltip.
CAPTURE = """function()
  SAVED_AL, SAVED_ADL = GameTooltip.AddLine, GameTooltip.AddDoubleLine
  TIP = {}
  GameTooltip.AddLine = function(_, text) table.insert(TIP, tostring(text)) end
  GameTooltip.AddDoubleLine = function(_, a, b) table.insert(TIP, tostring(a) .. "=" .. tostring(b)) end
end"""
RESTORE = "function() GameTooltip.AddLine, GameTooltip.AddDoubleLine = SAVED_AL, SAVED_ADL end"
HOVER_PLAN_ROWS = """function()
  TIP = {}
  for _, f in ipairs(ALLFRAMES()) do
    if rawget(f, '_addedByPlanRow') then local s = f:GetScript('OnEnter'); if s then s(f) end end
  end
  for _, t in ipairs(TIP) do if tostring(t):find('Added by') then return true end end
  return false
end"""
L(CAPTURE)()
L("function() NS.ClearAllPlans(); NS.AddPlan(2841, 2); NS.Recalc(); NS.ShowWindow(); FlushTimers(); SubassemblyFrame.menu:Refresh() end")()
check("plan menu has a plan row to hover", L("function() local n = 0; for _, f in ipairs(ALLFRAMES()) do if rawget(f, '_addedByPlanRow') and f:GetScript('OnEnter') then n = n + 1 end end; return n end")() >= 1)
check("plan without addedBy: menu row tooltip has no Added by line", L(HOVER_PLAN_ROWS)() is False)
check("All plans row has no OnEnter script", L("SubassemblyFrame.menu.rows[1]:GetScript('OnEnter')") is None)
L(RESTORE)()
L("function() NS.ClearAllPlans(); FlushTimers() end")()

L(CAPTURE)()
L("""function()
  LT = NS.CreateList('ListTip', nil, true); NS.SetListTarget(LT.id, 4375, 2, 'ListTipper')
  NS.SelectList(LT.id); NS.ShowWindow(); NS.SelectTab('Lists'); NS.RefreshWindow(); FlushTimers()
end""")()
list_tip = L("""function()
  TIP = {}
  local hovered = 0
  for _, f in ipairs(ALLFRAMES()) do
    local item = rawget(f, 'item')
    if type(item) == 'table' and item.itemID == 4375 then
      local s = f:GetScript('OnEnter'); if s then hovered = hovered + 1; s(f) end
    end
  end
  for _, t in ipairs(TIP) do if t == 'Added by ListTipper' then return hovered end end
  return -hovered
end""")()
check("list row tooltip names who added the item", list_tip > 0, list_tip)
L(RESTORE)()
L("function() NS.DeleteList(LT.id); FlushTimers() end")()

print()
if failures:
    print(f"{failures} failure(s)")
    sys.exit(1)
print("api passed")
