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

print()
if failures:
    print(f"{failures} failure(s)")
    sys.exit(1)
print("api passed")
