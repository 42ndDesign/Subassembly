"""The Queue is yours: picking the next step, moving steps, the order kept until the plans
change, and craft time.

Run: python3 tests/queue.py   (needs `pip install lupa`)
"""
import sys

from mock import new_session

lua = new_session("none")
L = lua.eval

failures = 0
def check(label, cond, detail=""):
    global failures
    print(("  ok   " if cond else "  FAIL ") + label + ("" if cond else f"  [{detail}]"))
    if not cond:
        failures += 1

L("""function()
  FireEvent('ADDON_LOADED', 'Subassembly'); FireEvent('PLAYER_LOGIN'); FlushTimers()
  OPEN_PROF = 'Engineering'; ProfessionsFrame:Show(); FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
  OPEN_PROF = 'Mining'; FireEvent('TRADE_SKILL_LIST_UPDATE'); FlushTimers()
  NS.AddPlan(7506, 2)
  BAGS[0] = { {2841, 2}, {2770, 20}, {2771, 20}, {2592, 5}, {814, 5}, {818, 2}, {774, 2} }
  FireEvent('BAG_UPDATE_DELAYED'); FlushTimers()
end""")()
def order():
    return L("(function() local t = {} for i, s in ipairs(NS.model.steps) do t[i] = s.recipeID end return table.concat(t, ',') end)()")

print("The planner's order")
check("parts first, the open profession first", order() == "2657,3304,2659,3942,9269", order())
check("no order set", L("NS.QueueOrder()") is None)
check("Craft Next crafts in the open window (Mining)", L("NS.NextAction().kind") == "craft" and L("NS.NextAction().step.recipeID") == 2657)

print("Pick the step to craft")
check("a step without its materials can't be picked", L("NS.PickStep(2659)") is False and L("NS.QueueOrder()") is None)
check("an alt's step or no step: refused", L("NS.PickStep(999999)") is False)
check("a ready step can", L("NS.PickStep(3942)") is True)
check("it's first now, the rest in their order", order() == "3942,2657,3304,2659,9269", order())
check("the order is kept with the plans", L("table.concat(NS.char.queueOrder, ',')") == "3942,2657,3304,2659,9269")
check("Craft Next opens its profession (Engineering), not the open Mining",
      L("NS.NextAction().kind") == "open" and L("NS.NextAction().step.recipeID") == 3942, L("NS.NextAction().reason"))
L("function() secureLog = {}; SubassemblyCraftButton:Click('LeftButton', true) end")()
log = L("table.concat(secureLog or {}, ',')")
check("the key press casts Engineering", "spell=Engineering" in log, log)
L("function() OPEN_PROF = 'Engineering'; FlushTimers() end")()
check("with Engineering open it crafts the pick", L("NS.NextAction().kind") == "craft" and L("NS.NextAction().step.recipeID") == 3942
      and L("NS.NextAction().n") == 1, (L("NS.NextAction().kind"), L("NS.NextAction().n")))
L("function() NS.Recalc() end")()
check("a recalculation keeps the order", order() == "3942,2657,3304,2659,9269", order())
L("""function()
  REQS = REQS or {}
  REQS[3942] = { { name = "Anvil", type = Enum.RecipeRequirementType.SpellFocus, met = false } }
end""")()
check("away from its station: waits there, doesn't skip it", L("NS.NextAction().kind") == "wait" and L("NS.NextAction().station") == "Anvil",
      L("NS.NextAction().reason"))
L("function() REQS[3942] = nil end")()

print("Move steps up and down")
check("up from the top: nothing", L("NS.MoveStep(3942, -1)") is False)
check("a step without its materials doesn't move", L("NS.MoveStep(2659, -1)") is False)
check("down one", L("NS.MoveStep(3942, 1)") is True and order() == "2657,3942,3304,2659,9269", order())
check("down past a step that isn't ready", L("NS.MoveStep(3942, 1)") and L("NS.MoveStep(3942, 1)") and order() == "2657,3304,2659,3942,9269", order())
check("down from the bottom: nothing", L("NS.MoveStep(3942, 1)") and L("NS.MoveStep(3942, 1)") is False and order() == "2657,3304,2659,9269,3942", order())
check("Craft Next follows: the first ready step (Smelt Copper), opening Mining",
      L("NS.NextAction().kind") == "open" and L("NS.NextAction().step.recipeID") == 2657, L("NS.NextAction().reason"))
L("function() NS.batch = { recipeID = 2657, step = NS.model.steps[1], name = 'x', total = 1, done = 0, t = GetTime() } end")()
check("no picking during a batch", L("NS.PickStep(3304)") is False and L("NS.MoveStep(3304, -1)") is False)
L("function() NS.batch = nil end")()

print("A step the order doesn't name")
L("""function()
  local function s(id) return { recipeID = id } end
  local out = NS.Planner.ApplyOrder({ s(1), s(2), s(3), s(4) }, { 3, 1, 99 })
  local t = {} for i, x in ipairs(out) do t[i] = x.recipeID end
  NEWORDER = table.concat(t, ',')
end""")()
check("goes before the named step that followed it; gone steps are dropped", L("NEWORDER") == "2,3,1,4", L("NEWORDER"))

print("Kept until the plans change")
L("function() COPPER = NS.AddPlan(2840, 1); FlushTimers() end")()
check("adding a plan drops the order", L("NS.QueueOrder()") is None)
L("function() NS.PickStep(3304); NS.RemovePlan(COPPER.id, true); FlushTimers() end")()
check("a finished plan cleared: the order stays", L("NS.QueueOrder()") is not None and order().startswith("3304,"), order())
L("function() NS.SetPlanQty(NS.char.plans[1].id, 3); FlushTimers() end")()
check("a quantity change drops it", L("NS.QueueOrder()") is None)
L("function() NS.SetPlanQty(NS.char.plans[1].id, 2); NS.PickStep(3304); NS.SetOverride(NS.char.plans[1].id, 2841, 'buy'); FlushTimers() end")()
check("a Buy/Make change drops it", L("NS.QueueOrder()") is None)
L("function() NS.SetOverride(NS.char.plans[1].id, 2841, nil); FlushTimers(); OPEN_PROF = 'Mining'; NS.PickStep(3304); NS.ResetQueueOrder(); FlushTimers() end")()
check("Planner order puts it back", L("NS.QueueOrder()") is None and order() == "2657,3304,2659,3942,9269", order())

print("Craft time")
L("""function()
  ALL, READY, UNKNOWN = NS.QueueTimes(NS.model.steps)
  local a, r, u = 0, 0, 0
  for _, s in ipairs(NS.model.steps) do
    local c = NS.CastSeconds(s.recipeID)
    if c then a = a + c * s.crafts; r = r + c * math.min(s.ready, s.crafts) else u = u + 1 end
  end
  WANT_ALL, WANT_READY, WANT_UNKNOWN = a, r, u
end""")()
check("whole queue: crafts x cast time", L("ALL") == L("WANT_ALL") and L("ALL") > 0, (L("ALL"), L("WANT_ALL")))
check("ready now: what the bags make", L("READY") == L("WANT_READY") and 0 < L("READY") < L("ALL"), (L("READY"), L("WANT_READY")))
check("steps with no cast time are counted apart", L("UNKNOWN") == L("WANT_UNKNOWN"), (L("UNKNOWN"), L("WANT_UNKNOWN")))
L("""function()
  NS.ShowWindow(); NS.SelectTab('Queue'); NS.RefreshWindow()
  QLIST = nil
  for _, f in ipairs(ALLFRAMES()) do
    if type(f.data) == "table" and f.data[1] and f.data[1].recipeID and f.data[1].crafts then QLIST = f end
  end
end""")()
check("the Queue tab shows the times", L("QLIST and QLIST:GetParent().times:GetText()") ==
      L("NS.Duration(ALL, true)") + (" +?" if L("UNKNOWN") > 0 else "").replace(" ", "") + " |cffaaaaaaleft ·|r " + L("NS.Duration(READY, true)") + " |cffaaaaaaready|r",
      L("QLIST and QLIST:GetParent().times:GetText()"))
check("each row shows its step's time", L("QLIST.rows[1].time:GetText()") == L("NS.Duration(NS.CastSeconds(NS.model.steps[1].recipeID) * NS.model.steps[1].crafts)"),
      L("QLIST.rows[1].time:GetText()"))
check("ready rows have arrows, others don't", L("QLIST.rows[1].up:IsShown()") and not L("QLIST.rows[3].up:IsShown()"))
check("Planner order button hidden with no order", not L("QLIST:GetParent().reset:IsShown()"))
L("function() QLIST.rows[2]:Click() ; NS.RefreshWindow() end")()
check("clicking a ready row picks it", order().startswith("3304,") and L("QLIST:GetParent().reset:IsShown()"), order())
L("function() RunScript_(QLIST.rows[2].up, 'OnClick'); NS.RefreshWindow() end")()
check("its up arrow moves it", order().startswith("2657,3304"), order())
L("function() QLIST.rows[3]:Click(); NS.RefreshWindow() end")()
check("clicking a row that isn't ready does nothing", order().startswith("2657,3304"), order())
L("function() QLIST:GetParent().reset:Click(); FlushTimers(); NS.RefreshWindow() end")()
check("the button puts the planner's order back", L("NS.QueueOrder()") is None)

print()
if failures:
    print(f"{failures} failure(s)"); sys.exit(1)
print("queue passed")
