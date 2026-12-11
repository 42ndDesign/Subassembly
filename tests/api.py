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

print()
if failures:
    print(f"{failures} failure(s)")
    sys.exit(1)
print("api passed")
