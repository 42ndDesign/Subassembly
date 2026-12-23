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
check("a ready step can't go above the step making its part (gizmo under bronze)", L("NS.PickStep(3942)") is False
      and order() == "2657,3304,2659,3942,9269", order())
L("function() OPEN_PROF = 'Engineering'; FlushTimers() end")()
check("with Engineering open, the planner's order crafts there first (the gizmo)", L("NS.NextAction().kind") == "craft"
      and L("NS.NextAction().step.recipeID") == 3942)
check("a ready step with nothing above it it needs goes first", L("NS.PickStep(3304)") is True)
check("it's first now, the rest in their order", order() == "3304,2657,2659,3942,9269", order())
check("the order is kept with the plans", L("table.concat(NS.char.queueOrder, ',')") == "3304,2657,2659,3942,9269")
check("Craft Next opens its profession (Mining)",
      L("NS.NextAction().kind") == "open" and L("NS.NextAction().step.recipeID") == 3304, L("NS.NextAction().reason"))
L("function() secureLog = {}; SubassemblyCraftButton:Click('LeftButton', true) end")()
log = L("table.concat(secureLog or {}, ',')")
check("the key press opens Mining (Smelting)", "spell=Smelting" in log, log)
L("function() OPEN_PROF = 'Mining'; FlushTimers() end")()
check("with Mining open it crafts the pick", L("NS.NextAction().kind") == "craft" and L("NS.NextAction().step.recipeID") == 3304
      and L("NS.NextAction().n") == 7, (L("NS.NextAction().kind"), L("NS.NextAction().n")))
L("function() NS.Recalc() end")()
check("a recalculation keeps the order", order() == "3304,2657,2659,3942,9269", order())
L("""function()
  REQS = REQS or {}
  REQS[3304] = { { name = "Anvil", type = Enum.RecipeRequirementType.SpellFocus, met = false } }
end""")()
check("away from its station: waits there, doesn't skip it", L("NS.NextAction().kind") == "wait" and L("NS.NextAction().station") == "Anvil",
      L("NS.NextAction().reason"))
L("function() REQS[3304] = nil end")()

print("Parts stay above what uses them")
def rng(rid):
    return tuple(L(f"(function() local lo, hi = NS.StepDropRange({rid}) return lo .. '-' .. hi end)()").split("-"))
check("Smelt Copper: anywhere above Smelt Bronze (1-2)", rng(2657) == ("1", "2"), rng(2657))
check("Smelt Bronze: between the bars and the gizmo (3)", rng(2659) == ("3", "3"), rng(2659))
check("the remote: below the gizmo (5)", rng(9269) == ("5", "5"), rng(9269))
check("moving to the end stops above its first user", L("NS.MoveStepTo(3304, 5)") is True and order() == "2657,3304,2659,3942,9269", order())
check("the remote can't move up", L("NS.MoveStepTo(9269, 1)") is False and order() == "2657,3304,2659,3942,9269")
check("a step that isn't ready can still be dragged (bronze can't move here, copper can)", L("NS.MoveStepTo(2657, 2)") is True
      and order() == "3304,2657,2659,3942,9269", order())
L("function() NS.batch = { recipeID = 2657, step = NS.model.steps[1], name = 'x', total = 1, done = 0, t = GetTime() } end")()
check("no reordering during a batch", L("NS.PickStep(2657)") is False and L("NS.MoveStepTo(2657, 1)") is False)
L("function() NS.batch = nil end")()
L("""function()
  local function s(id, out, uses) return { recipeID = id, recipe = { output = out, reagents = uses and { { uses, 1 } } or {} } } end
  local list = { s(1, 10), s(2, 20, 10) }
  BADORDER = NS.Planner.ApplyOrder(list, { 2, 1 })[1].recipeID
end""")()
check("a saved order that breaks a dependency is ignored", L("BADORDER") == 1, L("BADORDER"))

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
check("every row has a grab tab", L("QLIST.rows[1].grip:IsShown()") and L("QLIST.rows[5].grip:IsShown()"))
check("Planner order button hidden with no order", not L("QLIST:GetParent().reset:IsShown()"))
L("function() QLIST.rows[2]:Click() ; NS.RefreshWindow() end")()
check("clicking a ready row picks it", order().startswith("3304,") and L("QLIST:GetParent().reset:IsShown()"), order())
SEARCH = "ProfessionsFrame.CraftingPage.RecipeList.SearchBox:GetText()"
check("  and shows it in the profession window's search box", L(SEARCH) == "Smelt Tin", L(SEARCH))
L("""function()
  QLIST.GetTop = function() return 500 end
  QLIST.GetEffectiveScale = function() return 1 end
  GetCursorPosition = function() return 0, CURSOR_Y end
  CURSOR_Y = 500 - 5 * 20 -- below the fifth row
  RunScript_(QLIST.rows[2].grip, 'OnDragStart')
  RunScript_(QLIST.rows[2].grip, 'OnDragStop')
  NS.RefreshWindow()
end""")()
check("dragging Smelt Copper to the end stops above Smelt Bronze", order() == "3304,2657,2659,3942,9269", order())
L("""function()
  CURSOR_Y = 500 - 5 -- over the first row
  RunScript_(QLIST.rows[2].grip, 'OnDragStart')
  GHOST = QLIST:GetParent().ghost
  MID = { shown = GHOST:IsShown(), num = GHOST.num:GetText(), first = QLIST.data[1].recipeID, saved = NS.char.queueOrder[1] }
  RunScript_(QLIST.rows[2].grip, 'OnDragStop')
  NS.RefreshWindow()
end""")()
check("while dragging, a ghost of the row follows the cursor, numbered where it lands", L("MID.shown") and str(L("MID.num")) == "1")
check("  the list makes room for it there", L("MID.first") == 2657, L("MID.first"))
check("  and nothing is saved until it's dropped", L("MID.saved") == 3304, L("MID.saved"))
check("dropped: it's at the top", order().startswith("2657,3304") and not L("GHOST:IsShown()"), order())
L("""function()
  RunScript_(QLIST.rows[5].grip, 'OnDragStart'); RunScript_(QLIST.rows[5].grip, 'OnDragStop')
  NS.RefreshWindow()
end""")()
check("the remote dragged to the top stays put", order() == "2657,3304,2659,3942,9269", order())
L("function() QLIST.rows[3]:Click(); NS.RefreshWindow() end")()
check("clicking a row that isn't ready does nothing", order() == "2657,3304,2659,3942,9269", order())
L("function() QLIST:GetParent().reset:Click(); FlushTimers(); NS.RefreshWindow() end")()
check("the button puts the planner's order back", L("NS.QueueOrder()") is None)

print("Counts during a batch")
L("""function()
  NS.ResetQueueOrder(); FlushTimers(); OPEN_PROF = 'Mining'; NS.RefreshWindow()
  M0 = NS.model; C0 = NS.model.steps[1].crafts; R0 = NS.model.steps[1].ready; T0 = select(1, NS.QueueTimes(NS.model.steps))
  REMAINING = 4
  FireEvent('UNIT_SPELLCAST_START', 'player', nil, 2657)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, 2657)
  FireEvent('UNIT_SPELLCAST_START', 'player', nil, 2657)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, 2657)
  Advance(0.5) -- one frame's redraw, the hold still on
  L1, R1 = NS.StepLeft(NS.model.steps[1])
  T1 = select(1, NS.QueueTimes(NS.model.steps))
end""")()
check("the model is held during the batch", L("NS.model == M0"))
check("its step counts down: crafts left", L("L1") == L("C0") - 2, (L("L1"), L("C0")))
check("  and ready", L("R1") == L("R0") - 2, (L("R1"), L("R0")))
check("time left drops by two casts (3 s each)", L("T0 - T1") == 6, (L("T0"), L("T1")))
check("the row shows it", L("QLIST.rows[1].crafts:GetText()") == "×" + str(int(L("C0")) - 2), L("QLIST.rows[1].crafts:GetText()"))
L("""function()
  -- the third cast is a second into its 3 s
  local startMS = (GetTime() - 1) * 1000
  UnitCastingInfo = function() return "Smelt Copper", nil, nil, startMS, startMS + 3000, true, nil, nil, 2657 end
  T2 = select(1, NS.QueueTimes(NS.model.steps)); R2 = select(2, NS.QueueTimes(NS.model.steps))
  ROWTIME = NS.Duration((NS.StepSeconds(NS.model.steps[1])))
  local page = QLIST:GetParent()
  page.times:SetText("stale")
  RunScript_(page.ticker, 'OnUpdate', 0.3)
  TICKED = page.times:GetText()
  ROWSHOWN = QLIST.rows[1].time:GetText()
  UnitCastingInfo = function() return nil end
  T3 = select(1, NS.QueueTimes(NS.model.steps))
end""")()
check("mid-cast, time left counts down with the cast (1 s in)", abs(L("T1 - T2") - 1) < 1e-6, (L("T1"), L("T2")))
check("  and so does ready", abs(L("select(2, NS.QueueTimes(NS.model.steps)) - R2") - 1) < 1e-6)
check("  the ticker redraws the header", L("TICKED") != "stale", L("TICKED"))
check("  and the casting step's row", L("ROWSHOWN") == L("ROWTIME"), (L("ROWSHOWN"), L("ROWTIME")))
check("no cast under way: the whole cast counts again", L("T3") == L("T1"), (L("T3"), L("T1")))
L("""function()
  REMAINING = 0
  FireEvent('UNIT_SPELLCAST_START', 'player', nil, 2657)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, 2657)
  FireEvent('BAG_UPDATE_DELAYED'); FlushTimers()
end""")()
check("after the batch the model is rebuilt and the count starts afresh", L("NS.model ~= M0") and L("(NS.StepLeft(NS.model.steps[1]))") == L("NS.model.steps[1].crafts"))

print("Show a recipe in the profession window")
L("""function()
  ProfessionsFrame.CraftingPage.RecipeList.SearchBox:SetText("")
  OPEN_PROF = 'Mining'; FireEvent('TRADE_SKILL_LIST_UPDATE'); FlushTimers()
  SHOWN_OPEN = NS.ShowRecipe(9269)
  FlushTimers()
  SEARCH_OTHER = ProfessionsFrame.CraftingPage.RecipeList.SearchBox:GetText()
  OPEN_PROF = 'Engineering'; FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
end""")()
check("a recipe of another profession isn't searched for in this one", L("SHOWN_OPEN") is False and L("SEARCH_OTHER") == "", L("SEARCH_OTHER"))
check("  it's searched for when its profession opens", L(SEARCH) == L("NS.db.recipes[9269].name"), L(SEARCH))
L("""function()
  ProfessionsFrame.CraftingPage.RecipeList.SearchBox:SetText("")
  FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
end""")()
check("  once: opening it again leaves the search alone", L(SEARCH) == "", L(SEARCH))
check("an open profession's recipe is searched for at once", L("NS.ShowRecipe(3942)") is True and L(SEARCH) == L("NS.db.recipes[3942].name"), L(SEARCH))
OPP = "(function() for _, f in ipairs(ALLFRAMES()) do if type(f.data) == 'table' and f.data[1] and f.data[1].margin ~= nil and f.data[1].recipeID then return f end end end)()"
L("""function()
  NS.SelectTab('Opportunities'); NS.RefreshWindow()
  OPPLIST = """ + OPP + """
  ProfessionsFrame.CraftingPage.RecipeList.SearchBox:SetText("")
  OPPID = OPPLIST and OPPLIST.rows[1] and OPPLIST.data[1].recipeID
  if OPPID then OPPLIST.rows[1]:Click(); FlushTimers() end
end""")()
check("clicking an Opportunities row shows its recipe", L("OPPID") is not None and
      (L(SEARCH) == L("NS.db.recipes[OPPID].name") or L("not NS.IsProfessionOpen(NS.db.recipes[OPPID].prof)")),
      (L("OPPID"), L(SEARCH)))

print()
if failures:
    print(f"{failures} failure(s)"); sys.exit(1)
print("queue passed")
