"""Crafting costs from base materials (CraftLog.lua's trace), in the queries, tooltip and window.

Run: python3 tests/basecost.py   (needs `pip install lupa`)
"""
import sys

from mock import new_session

failures = 0
def check(label, cond, detail=""):
    global failures
    print(("  ok   " if cond else "  FAIL ") + label + ("" if cond else f"  [{detail}]"))
    if not cond:
        failures += 1


lua = new_session("login")
L = lua.eval

# Made-up items: 11 ore -> 21 bar -> 31 gizmo (2 bars + 1 bolt 41) -> 51 remote (1 gizmo).
L("""function()
  OPEN_PROF = 'Mining'; ProfessionsFrame:Show(); FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
  function LOG(t, o, n, g, c) table.insert(NS.db.craftLog, { t = T0 + t, c = c or 'me', r = 900000 + o, o = o, n = n, y = 'result', g = g }) end
  function RESET() NS.db.craftLog = {}; T0 = time() - 5000; NS.CraftLogChanged() end
  function LAST(id, base) return (NS.LastCrafted(id, base)) end
end""")()


def near(a, b):
    return a is not None and abs(a - b) < 1e-6


print("Tracing parts to the crafts that made them")
L("""function() RESET()
  LOG(0, 21, 2, { {11, 2, 60} })              -- 2 bars, 60 each
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} })
  LOG(200, 51, 1, { {31, 1, 310} })
end""")()
check("without the option: the last tier only", L("LAST(31)") == 300 and L("LAST(51)") == 310)
check("from base materials: bars at what they cost to make", L("LAST(31, true)") == 220, L("LAST(31, true)"))
check("...through every tier", L("LAST(51, true)") == 220, L("LAST(51, true)"))
check("nothing is written to the saved log",
      L("(function() for _, e in ipairs(NS.db.craftLog) do for k in pairs(e) do if not ('tcrony g'):find(k, 1, true) then return k end end for _, g in ipairs(e.g) do if #g ~= 3 then return 'g' end end end end)()") is None)

print("Parts bought, or partly bought")
L("""function() RESET()
  LOG(0, 21, 1, { {11, 1, 60} })
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} })
  LOG(200, 31, 1, { {21, 2, 100}, {41, 1, 100} })
end""")()
check("the last gizmo's bars were all bought: a part isn't used twice", near(L("NS.CraftHistory(31, true).batches[2].each"), 260) and
      near(L("NS.CraftHistory(31, true).batches[1].each"), 300))
check("a batch says how many of a part were crafted",
      L("NS.CraftHistory(31, true).batches[2].reagents[1].crafted") == 1 and L("NS.CraftHistory(31).batches[2].reagents[1].crafted") == 0)

print("Which crafts")
L("""function() RESET()
  LOG(0, 21, 5, { {11, 5, 10} })
  LOG(100, 21, 2, { {11, 2, 60} }, 'alt')
  LOG(200, 31, 1, { {21, 2, 100}, {41, 1, 100} })
end""")()
check("newest crafts first, any character's", L("LAST(31, true)") == 220, L("LAST(31, true)"))
L("""function() RESET()
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} })
  LOG(200, 21, 2, { {11, 2, 60} })
end""")()
check("parts made afterwards don't count", L("LAST(31, true)") == 300, L("LAST(31, true)"))
L("""function() RESET()
  LOG(0, 21, 2, { {11, 2, 150} })
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} })
end""")()
check("parts that cost more to make than buy show it", L("LAST(31, true)") == 400, L("LAST(31, true)"))

print("Missing prices")
L("""function() RESET()
  LOG(0, 21, 2, { {11, 2} })                 -- ore with no price at all
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} })
end""")()
check("a part whose own cost is unknown keeps its price", L("LAST(31, true)") == 300, L("LAST(31, true)"))
L("""function() RESET()
  LOG(0, 21, 2, { {11, 2, 60} })
  LOG(100, 31, 1, { {21, 2}, {41, 1, 100} })  -- the bar had no price; we made it
end""")()
check("a crafted part needs no price of its own", L("LAST(31)") is None and L("LAST(31, true)") == 220, L("LAST(31, true)"))

print("Kept up to date")
L("""function() RESET()
  LOG(0, 21, 2, { {11, 2, 60} }); LAST(21, true)
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} }); NS.CraftLogChanged()
end""")()
check("a rebuild sees new crafts", L("LAST(31, true)") == 220)
# Through the real cast events: Smelt Bronze yields 2 by the recipe, then the result says 3.
L("""function() RESET()
  NS.LastCrafted(2841, true)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'bc-1', 2659)
  B1 = NS.LastCrafted(2841, true)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 3 })
  B2 = NS.LastCrafted(2841, true)
  LOG(6000, 31, 1, { {2841, 3, 999} })
  B3 = NS.CraftHistory(31, true).avgEach -- reads the log itself: the tooltip's index missed the insert
end""")()
check("a corrected count spreads the cost over what was made", near(L("B2") * 3, L("B1") * 2), (L("B1"), L("B2")))
check("...and all 3 are parts to use", near(L("B3"), L("B1") * 2), L("B3"))

print("Tooltip")
L("""function() RESET()
  LOG(0, 21, 2, { {11, 2, 60} })
  LOG(100, 31, 1, { {21, 2, 100}, {41, 1, 100} })
  function TIP()
    TTL = {}
    GameTooltip.GetItem = function() return "Gizmo", "|cffffffff|Hitem:31::::|h[Gizmo]|h|r" end
    GameTooltip.AddDoubleLine = function(_, l, r) table.insert(TTL, l .. " = " .. r) end
    RunScript_(GameTooltip, 'OnTooltipSetItem')
    GameTooltip.GetItem, GameTooltip.AddDoubleLine = nil, nil
  end
  TIP()
end""")()
check("off by default: one line, the last tier's cost", L("#TTL") == 1 and L("TTL[1]").endswith(L("NS.Money(300)") + " each"), L("TTL[1]"))
L("function() NS.settings.baseMaterialCost = true; TIP() end")()
check("on: the cost from base materials", L("#TTL") == 2 and L("NS.Money(220) .. ' each'") in L("TTL[1]"), L("TTL[1]"))
check("on: break-even after the AH cut, rounded up", "Break-even" in L("TTL[2]") and L("NS.Money(232)") in L("TTL[2]"), L("TTL[2]"))
check("the public API's lastCrafted doesn't change", L("(NS.LastCrafted(31))") == 300)

print("Craft Log window")
L("function() NS.ShowCraftLog(31); FlushTimers() end")()
check("the window uses it and says so", L("SubassemblyCraftLogFrame.history.avgEach") == 220 and
      "base materials" in L("SubassemblyCraftLogFrame.chart.label:GetText()"))
L("function() NS.settings.baseMaterialCost = false; NS.Fire('SUB_SETTINGS_CHANGED'); FlushTimers() end")()
check("switching the option updates an open window", L("SubassemblyCraftLogFrame.history.avgEach") == 300 and
      "base materials" not in L("SubassemblyCraftLogFrame.chart.label:GetText()"))

print()
if failures:
    print(f"{failures} failed")
    sys.exit(1)
print("basecost passed")
