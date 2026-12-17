"""Steady counts (v0.10.4): what recalculates when, during crafts, loot and vendor buying.

Run: python3 tests/counts.py   (needs `pip install lupa`)
Uses the mock client's virtual clock: Advance(dt) moves time and runs the timers that fall due.
Counts recalculations (SUB_MODEL_UPDATED) and window redraws, and checks that a craft's plan
count and bag change land in one recalculation, whatever order the client sends them in.
"""
import sys

from mock import new_session

failures = 0
def check(label, cond, detail=""):
    global failures
    print(("  ok   " if cond else "  FAIL ") + label + ("" if cond else f"  [{detail}]"))
    if not cond:
        failures += 1


def session():
    lua = new_session("login")
    L = lua.eval
    L("""function()
      OPEN_PROF = 'Engineering'; ProfessionsFrame:Show(); FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
      OPEN_PROF = 'Mining'; FireEvent('TRADE_SKILL_LIST_UPDATE'); FlushTimers()
      RECALCS = 0
      NS.On('SUB_MODEL_UPDATED', function() RECALCS = RECALCS + 1 end)
      -- 4 Bronze Bars (Smelt Bronze makes 2 a cast): copper and tin bars for both casts in the bags
      BAGS[0] = { {2840, 2}, {3576, 2} }; BAGS[-1] = {}
      FireEvent('BANKFRAME_OPENED'); FireEvent('BANKFRAME_CLOSED')
      NS.AddPlan(2841, 4); FlushTimers()
      RECALCS = 0
      function CAST_BAGS() BAGS[0] = { {2840, 1}, {3576, 1}, {2841, 2} } end
    end""")()
    return lua, L


def recalcs(L):
    return L("RECALCS")


# A cast of Smelt Bronze: uses a copper and a tin bar, makes 2 Bronze Bars.


print("A craft by hand: cast, result, then bags")
lua, L = session()
L("function() M0 = NS.model; FireEvent('UNIT_SPELLCAST_START', 'player', 'c1', 2659); Advance(1) end")()
check("holding from the cast's start", L("NS.CraftHoldActive()") is True)
L("""function()
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'c1', 2659)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 })
  Advance(0.2)
end""")()
check("the plan counts 2 made", L("NS.char.plans[1].made") == 2, L("NS.char.plans[1].made"))
check("no recalculation before the bags change", recalcs(L) == 0 and L("NS.model == M0"), recalcs(L))
L("function() CAST_BAGS(); FireEvent('BAG_UPDATE_DELAYED'); Advance(0.2) end")()
check("not while the bags are settling", recalcs(L) == 0, recalcs(L))
L("function() Advance(1) end")()
check("one recalculation once they have", recalcs(L) == 1, recalcs(L))
check("it has both: 2 made and the bars used", L("NS.model.bags[2841]") == 2 and L("NS.model.bags[2840]") == 1)
check("the hold is over", L("NS.CraftHoldActive()") is False)
L("function() Advance(5) end")()
check("and nothing after", recalcs(L) == 1, recalcs(L))

print("A craft by hand: bags before the cast ends")
lua, L = session()
L("""function()
  FireEvent('UNIT_SPELLCAST_START', 'player', 'c1', 2659); Advance(1)
  CAST_BAGS(); FireEvent('BAG_UPDATE_DELAYED'); Advance(0.05)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'c1', 2659); Advance(0.05)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 }); Advance(0.1)
end""")()
check("nothing yet", recalcs(L) == 0, recalcs(L))
L("function() Advance(3) end")()
check("one recalculation, with both", recalcs(L) == 1 and L("NS.model.bags[2841]") == 2 and L("NS.char.plans[1].made") == 2,
      (recalcs(L), L("NS.model.bags[2841]"), L("NS.char.plans[1].made")))

print("A craft by hand: result after the bags")
lua, L = session()
L("""function()
  FireEvent('UNIT_SPELLCAST_START', 'player', 'c1', 2659); Advance(1)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'c1', 2659)
  CAST_BAGS(); FireEvent('BAG_UPDATE_DELAYED'); Advance(0.5)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 }); Advance(3)
end""")()
check("one recalculation, with both", recalcs(L) == 1 and L("NS.model.bags[2841]") == 2 and L("NS.char.plans[1].made") == 2,
      (recalcs(L), L("NS.model.bags[2841]"), L("NS.char.plans[1].made")))

print("A Craft Next batch of 2")
lua, L = session()
L("function() SubassemblyCraftButton:Click('LeftButton', true) end")()
check("Craft Next crafted a batch of 2", L("#crafted") == 1 and L("crafted[1][2]") == 2, (L("#crafted"), L("crafted[1] and crafted[1][2]")))
L("""function()
  REMAINING = 1
  FireEvent('UNIT_SPELLCAST_START', 'player', 'c1', 2659); Advance(3)
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'c1', 2659)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 })
  BAGS[0] = { {2840, 1}, {3576, 1}, {2841, 2} }; FireEvent('BAG_UPDATE_DELAYED'); Advance(0.1)
  FireEvent('UNIT_SPELLCAST_START', 'player', 'c2', 2659); Advance(3)
end""")()
check("between casts: the batch shows its progress", L("NS.batch and NS.batch.done") == 1)
check("between casts: no recalculation", recalcs(L) == 0, recalcs(L))
L("""function()
  REMAINING = 0
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'c2', 2659)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 })
  Advance(0.1)
end""")()
check("the batch has ended", L("NS.batch") is None)
check("still waiting for the last bags", recalcs(L) == 0, recalcs(L))
L("function() BAGS[0] = { {2841, 4} }; FireEvent('BAG_UPDATE_DELAYED'); Advance(3) end")()
check("one recalculation for the whole batch", recalcs(L) == 1, recalcs(L))
check("4 made, nothing left to craft", L("NS.char.plans[1].made") == 4 and L("#NS.model.steps") == 0,
      (L("NS.char.plans[1].made"), L("#NS.model.steps")))

print("A batch that stops without a word")
lua, L = session()
L("""function()
  SubassemblyCraftButton:Click('LeftButton', true)
  FireEvent('UNIT_SPELLCAST_START', 'player', 'c1', 2659); Advance(20)
end""")()
check("the hold ends by itself", L("NS.CraftHoldActive()") is False and L("NS.batch") is None)
check("and recalculates", recalcs(L) >= 1, recalcs(L))

print("Loot")
lua, L = session()
L("function() table.insert(BAGS[0], {818, 1}); FireEvent('BAG_UPDATE_DELAYED'); Advance(2) end")()
check("loot no plan uses: no recalculation", recalcs(L) == 0, recalcs(L))
L("function() table.insert(BAGS[0], {2840, 1}); FireEvent('BAG_UPDATE_DELAYED'); Advance(2) end")()
check("loot a plan uses: one recalculation", recalcs(L) == 1, recalcs(L))
L("function() NS.CreateList('Gems', { { itemID = 818, target = 5 } }); FlushTimers(); RECALCS = 0 end")()
L("function() table.insert(BAGS[0], {818, 1}); FireEvent('BAG_UPDATE_DELAYED'); Advance(2) end")()
check("loot on a list: one recalculation", recalcs(L) == 1, recalcs(L))

print("Waiting for quiet")
lua, L = session()
L("function() table.insert(BAGS[0], {2840, 1}); FireEvent('BAG_UPDATE_DELAYED'); Advance(0.2); FireEvent('BAG_UPDATE_DELAYED'); Advance(0.2) end")()
check("a second update moves the wait", recalcs(L) == 0, recalcs(L))
L("function() Advance(0.5) end")()
check("then one recalculation", recalcs(L) == 1, recalcs(L))
L("""function()
  RECALCS = 0
  for i = 1, 15 do table.insert(BAGS[0], {2840, 1}); FireEvent('BAG_UPDATE_DELAYED'); Advance(0.2) end
end""")()
check("a 3 s burst still recalculates during it (longest wait)", recalcs(L) >= 2, recalcs(L))

print("Vendor buying")
lua, L = session()
L("""function()
  bought = {}
  MerchantFrame = CreateFrame("Frame", "MerchantFrame"); MerchantFrame._shown = true
  GetMerchantNumItems = function() return 1 end
  GetMerchantItemID = function() return 814 end
  C_MerchantFrame = { GetItemInfo = function() return { price = 100, stackCount = 1, numAvailable = -1, hasExtendedCost = false } end }
  GetMerchantItemMaxStack = function() return 1 end
  BuyMerchantItem = function(i, n) table.insert(bought, n) end
  NS.char.plans = {}; NS.AddPlan(814, 3); FlushTimers()
  RECALCS = 0
  NS.BuyFromVendor(true)
  RECALCS = 0
end""")()
check("bought 3, one at a time", L("#bought") == 3, L("#bought"))
L("function() BAGS[0] = { {814, 1} }; FireEvent('BAG_UPDATE_DELAYED'); Advance(1.5) end")()
check("one of 3 in: no recalculation", recalcs(L) == 0, recalcs(L))
L("function() BAGS[0] = { {814, 3} }; FireEvent('BAG_UPDATE_DELAYED'); Advance(1.5) end")()
check("all in: one recalculation", recalcs(L) == 1, recalcs(L))
check("the model has all 3", L("NS.model.bags[814]") == 3, L("NS.model.bags[814]"))

print("One redraw per frame")
lua, L = session()
L("""function()
  NS.ShowWindow(); FlushTimers()
  REDRAWS = 0
  local real = NS.RefreshWindow
  NS.RefreshWindow = function(...) REDRAWS = REDRAWS + 1; return real(...) end
  NS.Fire('SUB_MODEL_UPDATED', NS.model); NS.Fire('SUB_BATCH_CHANGED'); FireEvent('UNIT_SPELLCAST_STOP', 'player')
  Advance(0)
end""")()
check("three events, one redraw", L("REDRAWS") == 1, L("REDRAWS"))

print()
if failures:
    print(f"{failures} failed")
    sys.exit(1)
print("counts passed")
