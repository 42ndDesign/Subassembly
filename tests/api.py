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

print()
if failures:
    print(f"{failures} failure(s)")
    sys.exit(1)
print("api passed")
