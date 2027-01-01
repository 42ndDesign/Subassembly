"""Smoke test: loads every addon file against a mock WoW client and plays a session.

Run: python3 tests/smoke.py   (needs `pip install lupa`)
Not a WoW emulator: frames are permissive stubs. It catches nil calls, typos and broken event
paths across the modules, and checks the end-to-end numbers for Gnomish Universal Remote.
"""
import re
import sys

from mock import new_session

lua = new_session("none")

failures = 0
def check(label, cond, detail=""):
    global failures
    print(("  ok   " if cond else "  FAIL ") + label + ("" if cond else f"  [{detail}]"))
    if not cond:
        failures += 1

L = lua.eval
L("function() FireEvent('ADDON_LOADED', 'Subassembly'); FireEvent('PLAYER_LOGIN'); FlushTimers() end")()
check("saved variables created", L("SubassemblyDB ~= nil and SubassemblyCharDB ~= nil"))

print("Scan professions")
L("""function()
  OPEN_PROF = 'Engineering'; ProfessionsFrame:Show(); FireEvent('TRADE_SKILL_SHOW'); FlushTimers()
  OPEN_PROF = 'Mining'; FireEvent('TRADE_SKILL_LIST_UPDATE'); FlushTimers()
end""")()
check("5 recipes cached", L("NS.Count(SubassemblyDB.recipes)") == 5, L("NS.Count(SubassemblyDB.recipes)"))
check("character knows 5", L("NS.Count(SubassemblyDB.characters['Player-1-0000AAAA'].recipes)") == 5)
check("smelt bronze yield 2", L("SubassemblyDB.recipes[2659].yield") == 2)

print("Plan 2 remotes")
L("function() FireEvent('BANKFRAME_OPENED'); FireEvent('BANKFRAME_CLOSED'); NS.AddPlan(7506, 2); FlushTimers() end")()
m = L("NS.model")
check("model built", m is not None)
root = L("NS.model.plans[1].root")
check("root cost known", root.cost is not None, root.cost)
check("profit = revenue - cost", root.profit == root.revenue - root.cost)
check("grab 3 bronze from bank", L("NS.model.alloc.grab[2841]") == 3, L("NS.model.alloc.grab[2841]"))
check("oil comes from the bank (5 there)", L("NS.model.alloc.grab[814]") == 4, L("NS.model.alloc.grab[814]"))
steps = L("#NS.model.steps")
check("5 steps queued", steps == 5, steps)
check("first step is mining", L("NS.model.steps[1].prof") == "Mining")

print("Craft time")
check("cast seconds from the spell API", L("NS.CastSeconds(2659)") == 3, L("NS.CastSeconds(2659)"))
check("unknown spell has no cast time", L("NS.CastSeconds(12345)") is None)
check("context carries castOf", L("NS.PlannerContext().castOf(9269)") == 10)
for sec, text in ((0, "0:00"), (59, "0:59"), (60, "1:00"), (3599, "59:59"), (3600, "1:00:00"), (3725, "1:02:05")):
    check(f"duration {sec} -> {text}", L(f"NS.Duration({sec}, true)") == text, L(f"NS.Duration({sec}, true)"))
check("unknown duration is ?", L("NS.Duration(nil, true)") == "?")
check("gold per hour", L("NS.GoldPerHour(4870000, true)") == "487 g/hr", L("NS.GoldPerHour(4870000, true)"))
check("gold per hour, short", L("NS.GoldPerHour(4870000, true, true)") == "487g/h", L("NS.GoldPerHour(4870000, true, true)"))
check("negative gold per hour", L("NS.GoldPerHour(-1200000, true)") == "-120 g/hr", L("NS.GoldPerHour(-1200000, true)"))
check("tiny loss rounds to 0 g/hr, not -0", L("NS.GoldPerHour(-3000, true)") == "0 g/hr", L("NS.GoldPerHour(-3000, true)"))
check("unknown gold per hour", L("NS.GoldPerHour(nil, true)") == "? g/hr")

print("Window")
L("function() NS.ShowWindow(); FlushTimers() end")()
check("window exists", L("SubassemblyFrame ~= nil"))
for tab in ("Tree", "Shopping", "Queue", "Opportunities", "Lists"):
    L(f"function() NS.SelectTab('{tab}') end")()
check("tabs render without errors", True)
L("function() NS.SelectTab('Tree'); NS.RefreshWindow() end")()
root_time = L("NS.Duration(NS.model.plans[1].root.time, true)")
check("root time known in the smoke session", root_time != "?", root_time)
L("""function()
  TREE_TIMES = {}
  for _, f in ipairs(ALLFRAMES()) do
    if f._kind == "FontString" and f._parent and f._parent.time == f then TREE_TIMES[#TREE_TIMES + 1] = f:GetText() end
  end
end""")()
check("tree rows have a time cell", L("#TREE_TIMES") > 0)
check("the plan's row shows its craft time", L(f"""(function() for _, t in ipairs(TREE_TIMES) do if t == "{root_time}" then return true end end return false end)()"""))
check("profit tile set", "+" in str(L("SubassemblyFrame.profitText:GetText()")), L("SubassemblyFrame.profitText:GetText()"))
check("card: get materials when nothing is ready", L("NS.NextCard().headline") == "Get the materials", L("NS.NextCard().headline"))
check("next card has a headline", L("SubassemblyFrame.card.headline:GetText()") not in (None, ""), L("SubassemblyFrame.card.headline:GetText()"))
check("profit tile corner shows g/hr", "g/hr" in str(L("SubassemblyFrame.tiles[3].sub:GetText()")), L("SubassemblyFrame.tiles[3].sub:GetText()"))

print("Where prices came from")
check("scan price: last scan, today", L("NS.PriceOrigin('AH', { days = 0 })") == "last scan, today")
check("scan price two days old", L("NS.PriceOrigin('AH', { days = 2 })") == "last scan, 2 days ago")
check("live quote with its age", L("NS.PriceOrigin('quote', { t = time() - 240 })") == "live quote, 4 min ago", L("NS.PriceOrigin('quote', { t = time() - 240 })"))
check("vendor", L("NS.PriceOrigin('vendor', {})") == "vendor")
check("none listed", L("NS.PriceOrigin(nil, { none = true, t = time() })") == "none listed (live quote, just now)")
L("""function()
  SUMMARY = {}
  for _, l in ipairs(NS.PriceSummary(NS.model.plans)) do SUMMARY[l[1]] = l[2] end
end""")()
check("profit tile lists the scan-priced parts", "part" in str(L("SUMMARY['Last scan']")), L("SUMMARY['Last scan']"))
check("profit tile names the sale price's source", L("SUMMARY['Sale price']") == "last scan, today", L("SUMMARY['Sale price']"))
check("profit tile tooltip carries the summary", L("""(function()
  for _, l in ipairs(SubassemblyFrame.profitTip) do if l[1] == "Sale price" then return true end end
  return false end)()"""))
L("""function()
  HOVERED = 0
  for _, f in ipairs(ALLFRAMES()) do
    if f._kind == "FontString" and f._parent and f._parent.time == f and f._parent._scripts.OnEnter and f._parent:IsShown() then
      f._parent._scripts.OnEnter(f._parent); HOVERED = HOVERED + 1
    end
  end
end""")()
check("hovering every tree row works", L("HOVERED") > 0, L("HOVERED"))
L("function() SubassemblyFrame.menu:Refresh() end")()
plan_left = L("SubassemblyFrame.menu.rows[2].time:GetText()")
check("menu: plan shows time left", plan_left == L("NS.Duration(NS.model.plans[1].root.time, true)") + " left", plan_left)
check("menu: All plans shows the sum", L("SubassemblyFrame.menu.rows[1].time:GetText()") == plan_left, L("SubassemblyFrame.menu.rows[1].time:GetText()"))

print("Profession window button")
check("button on the profession window", L("SubassemblyProfessionsButton ~= nil and SubassemblyProfessionsButton._parent == ProfessionsFrame"))
L("function() SubassemblyProfessionsButton:Click() end")()
check("button closes the window", not L("SubassemblyFrame:IsShown()"))
L("function() SubassemblyProfessionsButton:Click() end")()
check("button opens the window", L("SubassemblyFrame:IsShown()"))

print("Add to Subassembly from the recipe page")
check("add button on the recipe page", L("SubassemblyAddRecipeButton ~= nil and SubassemblyAddRecipeButton._parent == ProfessionsFrame.CraftingPage"))
before = L("#NS.char.plans")
L("function() SELECTED_RECIPE, CREATE_QTY = 2659, 4; SubassemblyAddRecipeButton:Click(); FlushTimers() end")()
check("recipe page adds a plan", L("#NS.char.plans") == before + 1, L("#NS.char.plans"))
check("plan is the Create box crafts times the yield (4 x 2)", L("NS.char.plans[#NS.char.plans].qty") == 8, L("NS.char.plans[#NS.char.plans].qty"))
L("function() NS.RemovePlan(NS.char.plans[#NS.char.plans].id); SELECTED_RECIPE = nil; FlushTimers() end")()
check("plan removed again", L("#NS.char.plans") == before)

print("Bank opens the window")
L("function() ProfessionsFrame:Hide(); SubassemblyFrame:Hide(); FireEvent('BANKFRAME_OPENED'); FlushTimers() end")()
check("opening the bank opens the window", L("SubassemblyFrame:IsShown()"))
check("card offers the bank grab", L("NS.NextCard().action and NS.NextCard().action.text") == "Grab from bank", L("NS.NextCard().headline"))
L("function() FireEvent('BANKFRAME_CLOSED'); FlushTimers() end")()
check("closing the bank closes it again", not L("SubassemblyFrame:IsShown()"))
L("function() ProfessionsFrame:Show(); NS.ShowWindow(); FlushTimers() end")()

print("Override bronze -> buy")
L("function() NS.SetOverride(NS.char.plans[1].id, 2841, 'buy'); FlushTimers() end")()
check("bronze no longer crafted", L("NS.model.alloc.steps[2659]") is None)
check("bronze on the shopping list", L("NS.model.alloc.buy[2841] ~= nil"))
L("function() NS.SetOverride(NS.char.plans[1].id, 2841, nil); FlushTimers() end")()

print("Shopping list to Auctionator")
L("function() NS.ExportShoppingList() end")()
check("list created", L("lists.Subassembly ~= nil and #lists.Subassembly > 0"), L("printed[#printed]"))
check("no search with the AH closed", L("searched == nil"))
L("function() AuctionHouseFrame = CreateFrame('Frame', 'AuctionHouseFrame'); NS.ExportShoppingList() end")()
check("AH open: Auctionator searches the list", L("searched ~= nil and #searched == #lists.Subassembly"), L("printed[#printed]"))
check("search keeps quantities", L("searched[1].quantity ~= nil and searched[1].isExact == true"))
check("AH open: Next card is the AH errand", str(L("NS.NextCard().headline")).startswith("Buy "), L("NS.NextCard().headline"))
check("AH open: card button searches Auctionator", L("NS.NextCard().action.text") == "Search in Auctionator")
L("function() SubassemblyFrame:Show(); NS.RefreshWindow() end")()
check("AH open: no second Craft Next in the footer", not L("SubassemblyWindowCraftButton:IsShown()"))
L("function() AuctionHouseFrame:Hide(); AuctionHouseFrame = nil end")()

print("Craft Next")
# Mining is the open window. Bags have no ore: nothing ready -> wait.
action = L("NS.NextAction()")
check("waits for materials", action.kind == "wait", action.kind)
L("""function()
  BAGS[0] = { {2841, 2}, {2770, 20}, {2771, 20}, {2592, 5}, {814, 5}, {818, 2}, {774, 2} }
  FireEvent('BAG_UPDATE_DELAYED'); FlushTimers()
end""")()
action = L("NS.NextAction()")
check("crafts a smelt", action.kind == "craft" and L("NS.NextAction().step.prof") == "Mining", (action.kind,))
check("card: craft headline", str(L("NS.NextCard().headline")).startswith("Craft "), L("NS.NextCard().headline"))
check("card: Craft Next is the card's button", L("NS.NextCard().craft") == True)
L("function() SubassemblyCraftButton:Click('LeftButton', true) end")()
check("CraftRecipe called", L("#crafted") == 1, L("#crafted"))
check("during the batch the card stays on Crafting", L("NS.NextAction().kind") == "busy" and str(L("NS.NextCard().label")).startswith("NEXT · CRAFTING 1 OF"), L("NS.NextCard().label"))
L("function() REMAINING = 2; FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, crafted[1][1]) end")()
check("between casts it's still crafting, one made", L("NS.NextAction().kind") == "busy" and L("NS.batch.done") == 1)
L("function() REMAINING = 0; FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, crafted[1][1]); FlushTimers() end")()
check("batch ends with its last cast", L("NS.batch") is None and L("NS.NextAction().kind") != "busy")

print("Profession switch")
L("""function()
  BAGS[0] = { {2841, 20}, {2592, 5}, {814, 5}, {818, 2}, {774, 2}, {4375, 0} }
  FireEvent('BAG_UPDATE_DELAYED'); FlushTimers()
end""")()
action = L("NS.NextAction()")
check("needs Engineering opened", action.kind == "open", (action.kind, L("NS.NextAction().reason")))
check("card: open headline", L("NS.NextCard().headline") == "Open Engineering", L("NS.NextCard().headline"))
L("function() SubassemblyCraftButton:Click('LeftButton', true) end")()
log = L("table.concat(secureLog or {}, ',')")
check("secure button cast the profession spell", "type=spell" in log and "spell=Engineering" in log, log)
L("function() OPEN_PROF = 'Engineering'; FlushTimers() end")()
action = L("NS.NextAction()")
check("then crafts in Engineering", action.kind == "craft", action.kind)

print("Stations and tools")
L("""function()
  TOOLSTEP = NS.NextAction().step.recipeID
  REQS[TOOLSTEP] = { { name = "Anvil", type = Enum.RecipeRequirementType.SpellFocus, met = false } }
end""")()
check("away from the station: waits for it", L("NS.NextAction().station") == "Anvil", L("NS.NextAction().reason"))
check("card: Go to an Anvil", L("NS.NextCard().headline") == "Go to an Anvil", L("NS.NextCard().headline"))
L("""function()
  REQS[TOOLSTEP] = nil
  NS.db.recipes[TOOLSTEP].tools = { "Arclight Spanner" }
  NS.Recalc()
end""")()
check("missing tool blocks the step", L("NS.NextAction().tool") == "Arclight Spanner", L("NS.NextAction().reason"))
check("card: Get an Arclight Spanner", L("NS.NextCard().headline") == "Get an Arclight Spanner", L("NS.NextCard().headline"))
check("the tool is on the shopping list once", L("NS.model.alloc.buy[6219] and NS.model.alloc.buy[6219].qty == 1 and NS.model.alloc.buy[6219].tool"))
L("function() table.insert(BAGS[0], {6219, 1}); NS.Recalc() end")()
check("carrying it: crafts again", L("NS.NextAction().kind") == "craft" and not L("NS.model.alloc.buy[6219]"), L("NS.NextAction().reason"))
L("function() NS.db.recipes[TOOLSTEP].tools = nil; table.remove(BAGS[0]); NS.Recalc() end")()

print("Finished items count")
L("function() FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 7506, quantity = 1 }); FlushTimers() end")()
check("made = 1", L("NS.char.plans[1].made") == 1)
L("function() NS.AddPlan(2841, 2); FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 }); FlushTimers() end")()
check("finished plan stays by default", L("#NS.char.plans") == 2 and L("NS.char.plans[2].made") == 2)
L("function() NS.ClearFinishedPlans(); NS.settings.autoClearFinished = true; NS.AddPlan(2841, 2); FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 }); FlushTimers() end")()
check("auto clear removes the finished plan", L("#NS.char.plans") == 1, L("#NS.char.plans"))
L("function() NS.settings.autoClearFinished = false end")()

print("Craft log")
# Results from earlier sections are older than the match window.
L("function() CLOCK0 = GetTime; GetTime = function() return CLOCK0() + 100 end; CL0 = NS.CraftLogCount() end")()
# Smelt Bronze (yield 2): the cast, then its result event.
L("""function()
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 2659)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 }); FlushTimers()
  CLE = NS.db.craftLog[#NS.db.craftLog]
end""")()
check("a craft is logged", L("NS.CraftLogCount()") == L("CL0") + 1, L("NS.CraftLogCount()"))
check("entry has recipe, output, character", L("CLE.r == 2659 and CLE.o == 2841 and CLE.c == NS.CharKey() and CLE.t ~= nil"))
check("reagents copied from the recipe", L("#CLE.g == 2 and CLE.g[1][1] == 2840 and CLE.g[1][2] == 1"))
check("count from the result event", L("CLE.n == 2 and CLE.y == 'result'"), (L("CLE.n"), L("CLE.y")))
# A second result for the same cast (Master Chef's extra).
L("""function()
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-2', 2659)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 2 })
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 2841, quantity = 1 }); FlushTimers()
  CLE = NS.db.craftLog[#NS.db.craftLog]
end""")()
check("an extra result adds to its cast", L("CLE.n == 3 and CLE.y == 'result'"), (L("CLE.n"), L("CLE.y")))
# No result event: the recipe's yield.
L("""function()
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-3', 2657); FlushTimers()
  CLE = NS.db.craftLog[#NS.db.craftLog]
end""")()
check("no result event: recipe yield", L("CLE.r == 2657 and CLE.n == 1 and CLE.y == 'yield'"), (L("CLE.n"), L("CLE.y")))
L("function() FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-4', 999999); FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'target', 'cast-5', 2659) end")()
check("other spells and other units aren't logged", L("NS.CraftLogCount()") == L("CL0") + 3)
check("reagent prices recorded", L("NS.db.craftLog[CL0 + 1].g[1][3]") == 160 and L("NS.db.craftLog[CL0 + 1].g[2][3]") == 140,
      (L("NS.db.craftLog[CL0 + 1].g[1][3]"), L("NS.db.craftLog[CL0 + 1].g[2][3]")))
check("last crafted: the last batch's cost each", L("(NS.LastCrafted(2841))") == 120 and L("select(3, NS.LastCrafted(2841))") == "then")
# A batch of 10 smelts buys 10 copper bars: 4 listed at 100, the rest at 300. Each cast is priced
# for the batch (2200 / 10 = 220 each), not for its own one bar (the cheapest, 100).
L("""function()
  NS.quotes[2840] = { listings = { {unit=100, quantity=4}, {unit=300, quantity=100} }, available = 104, t = time() }
  SAVEDPRICES = NS.Prices; NS.Prices = function() return NS.PlannerContext() end
  NS.batch = { recipeID = 2659, total = 10, done = 0, t = GetTime() }
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-6', 2659); FlushTimers()
  CLE = NS.db.craftLog[#NS.db.craftLog]
  NS.batch = nil
  REMAINING = 4 -- Create All: 5 casts
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-7', 2659); FlushTimers()
  CLE2 = NS.db.craftLog[#NS.db.craftLog]
  REMAINING = 3
  FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-8', 2659); FlushTimers()
  CLE3 = NS.db.craftLog[#NS.db.craftLog]
  REMAINING = nil
  NS.Prices = SAVEDPRICES; NS.quotes[2840] = nil
end""")()
check("a batch's reagents are priced for the whole batch", L("CLE.g[1][3]") == 220, L("CLE.g[1][3]"))
check("Create All: priced for its 5 casts (4 x 100 + 300) / 5", L("CLE2.g[1][3]") == 140, L("CLE2.g[1][3]"))
check("its later casts keep the run's size", L("CLE3.g[1][3]") == 140, L("CLE3.g[1][3]"))
L("function() for i = 1, 3 do table.remove(NS.db.craftLog) end end")()
L("""function()
  TTL = {}
  GameTooltip.GetItem = function() return "Bronze Bar", "|cffffffff|Hitem:2841::::|h[Bronze Bar]|h|r" end
  GameTooltip.AddDoubleLine = function(_, l, r) table.insert(TTL, l .. " = " .. r) end
  RunScript_(GameTooltip, 'OnTooltipSetItem')
  NS.settings.tooltipLastCrafted = false; RunScript_(GameTooltip, 'OnTooltipSetItem'); NS.settings.tooltipLastCrafted = true
  GameTooltip.GetItem, GameTooltip.AddDoubleLine = nil, nil
end""")()
check("tooltip shows last crafted (once: the option turns it off)", L("#TTL") == 1 and "Last crafted" in L("TTL[1]") and "each" in L("TTL[1]"), L("TTL[1]"))
L("function() CH = NS.CraftHistory(2841) end")()
check("history: two casts are one batch", L("#CH.batches") == 1 and L("CH.batches[1].crafts") == 2 and L("CH.made") == 5,
      (L("#CH.batches"), L("CH.made")))
check("history: cost each from prices then", L("CH.batches[1].cost") == 600 and L("CH.batches[1].each") == 120 and L("CH.batches[1].how") == "then",
      (L("CH.batches[1].cost"), L("CH.batches[1].each")))
check("history: avg each, AH now, saves", L("CH.avgEach") == 120 and L("CH.ahNow") == 195 and L("CH.saves") == 75,
      (L("CH.avgEach"), L("CH.ahNow"), L("CH.saves")))
# An entry from before prices were recorded, two days ago: priced at today's prices.
L("""function()
  table.insert(NS.db.craftLog, 1, { t = time() - 2 * 86400, c = NS.CharKey(), r = 2659, o = 2841, n = 2, y = 'yield',
    g = { {2840, 1}, {3576, 1} } })
  CH = NS.CraftHistory(2841)
end""")()
check("history: old entry is its own batch, priced now", L("#CH.batches") == 2 and L("CH.batches[2].how") == "now" and L("#CH.days") == 2,
      (L("#CH.batches"), L("CH.batches[2].how"), L("#CH.days")))
check("history: newest batch first", L("CH.batches[1].t > CH.batches[2].t"))
# Backfill from Auctionator's history: 2840 was scanned the day before and the day after the old
# craft (the earlier day wins a tie); 3576 never was, so it stays priced now.
L("""function()
  Auctionator.Constants = { SCAN_DAY_0 = time({ year = 2020, month = 1, day = 1, hour = 0 }) }
  local want = math.floor((NS.db.craftLog[1].t - Auctionator.Constants.SCAN_DAY_0) / 86400)
  Auctionator.Database = { db = { ["2840"] = { h = { [tostring(want - 1)] = 200, [tostring(want + 1)] = 300 },
                                                l = { [tostring(want - 1)] = 100, [tostring(want + 1)] = 300 } } } }
  BF = NS.BackfillCraftPrices()
  CH = NS.CraftHistory(2841)
end""")()
check("backfill prices the old entry from history", L("BF") == 1 and L("NS.db.craftLog[1].g[1][3]") == 150 and L("NS.db.craftLog[1].p") == "history",
      (L("BF"), L("NS.db.craftLog[1].g[1][3]")))
check("backfill leaves unscanned reagents alone", L("NS.db.craftLog[1].g[2][3]") is None and L("CH.batches[2].how") == "now" and L("CH.batches[2].history") == True)
check("backfill skips priced entries", L("NS.BackfillCraftPrices()") == 0)
L("function() Auctionator.Database = nil; Auctionator.Constants = nil end")()
check("items list has the bar", L("""(function() for _, it in ipairs(NS.CraftLogItems()) do if it.itemID == 2841 then return it.made end end end)()""") == 7)
L("function() NS.ShowCraftLog(2841); FlushTimers() end")()
check("craft log window opens", L("SubassemblyCraftLogFrame:IsShown()"))
L("function() SubassemblyCraftLogFrame.search:SetText('bron'); RunScript_(SubassemblyCraftLogFrame.search, 'OnTextChanged', true) end")()
L("function() SlashCmdList.SUBASSEMBLY('crafts'); FlushTimers() end")()
check("/sub crafts toggles it", not L("SubassemblyCraftLogFrame:IsShown()"))
L("function() table.remove(NS.db.craftLog, 1) end")()
L("function() GetTime = CLOCK0; CLOCK0 = nil; FlushTimers() end")()

print("Slash commands")
for cmd in ("", "status", "list", "help", "add 2840 3", "options"):
    L(f"function() SlashCmdList.SUBASSEMBLY('{cmd}'); FlushTimers() end")()
check("slash commands run", True)
check("copper bar plan added", L("#NS.char.plans") == 2)

print("Live quotes")
L("""function()
  NS.quotes[818] = { listings = { {unit=200, quantity=1}, {unit=400, quantity=5} }, available = 6, t = time() }
end""")()
u, s, _ = L("NS.BuyUnit(818, 3)")
check("quote walks listings: 3 tigerseye = (200+400+400)/3", s == "quote" and abs(u - 1000/3) < 0.01, (u, s))
u, s, meta = L("NS.BuyUnit(818, 10)")
# 6 listed: 200 + 5 x 400, and the 4 missing at the most expensive listing (400)
check("quote too thin for 10 prices what's listed, the rest at the most expensive listing", s == "quote" and u == 380, (u, s))
check("  and says the AH is short by 4 (6 listed)", meta.short == 4 and meta.listed == 6, (meta.short, meta.listed))

print("Prices you can trust")
L("""function()
  NS.db.seen = {}
  local now = time()
  -- a quote taken 20 minutes ago: its depth has expired, its lowest listing hasn't
  NS.quotes[2592] = { listings = { {unit=45, quantity=10} }, available = 10, t = now - 1200 }
  NS.db.seen[2592] = { p = 45, t = now - 1200, scan = PRICES[2592] }
end""")()
u, s, meta = L("NS.BuyUnit(2592, 5)")
check("expired quote: its lowest listing still beats an older scan", s == "quote" and u == 45, (u, s))
check("  and says when it was seen", meta.t is not None and meta.t <= L("time()") - 1200, meta.t)
u, s, _ = L("NS.SellUnit(2592)")
check("sale value uses the AH look too (45 after the cut)", s == "quote" and u == 42, (u, s))
L("function() PRICES[2592] = 70 end")()
u, s, _ = L("NS.BuyUnit(2592, 5)")
check("the scan moved since: the scan is newer and wins", s == "AH" and u == 70, (u, s))
L("function() PRICES[2592] = 60 end")()
L("""function()
  local now = time()
  NS.db.seen[2592] = { p = 45, t = now - 3 * 86400, scan = PRICES[2592] }
end""")()
u, s, _ = L("NS.BuyUnit(2592, 5)")
check("a look older than the scan's age (today) loses to the scan", s == "AH" and u == 60, (u, s))
L("""function()
  NS.quotes[774] = { listings = {}, available = 0, t = time() }
  NS.db.seen[774] = { t = time(), scan = PRICES[774] }
end""")()
u, s, meta = L("NS.BuyUnit(774, 1)")
check("none listed: no buy price, and it says so", u is None and meta.none is True, (u, s))
u, s, meta = L("NS.SellUnit(774)")
check("none listed: the sale value falls back to the scan", s == "AH" and u == 190 and meta.none is True, (u, s))
L("function() NS.quotes[774] = nil end")()
u, s, meta = L("NS.BuyUnit(774, 1)")
check("none listed is kept after the depth expires, until the scan moves", u is None and meta.none is True, (u, s))
L("function() NS.db.seen[774] = nil; NS.quotes[818] = nil; NS.quotes[2592] = nil end")()

print("One price snapshot")
L("""function()
  SNAP = NS.PriceSnapshot()
  A = SNAP.buyUnit(2770, 1)
  PRICES[2770] = 999
  B = SNAP.buyUnit(2770, 1)
  C = NS.PriceSnapshot().buyUnit(2770, 1)
  PRICES[2770] = 150
end""")()
check("a snapshot answers the same until the next recalculation", L("A") == L("B") == 150, (L("A"), L("B")))
check("a new snapshot sees the new price", L("C") == 999, L("C"))
L("function() FlushTimers() end")()
check("the model keeps its snapshot for the other views", L("NS.Prices() == NS.model.ctx"))
L("""function()
  local function gizmoCost()
    for _, r in ipairs(NS.Planner.Opportunities(NS.Prices(), NS.KnownRecipes())) do
      if r.recipeID == 3942 then return r.cost end
    end
  end
  OPP_BEFORE = gizmoCost()
  PRICES[2592] = 600 -- the scan changes between two redraws, with no recalculation between
  OPP_AFTER = gizmoCost()
  PRICES[2592] = 60
end""")()
check("Opportunities redraws price from the model's snapshot, as the Tree does",
      L("OPP_BEFORE") is not None and L("OPP_BEFORE") == L("OPP_AFTER"), (L("OPP_BEFORE"), L("OPP_AFTER")))

print("Quoted items priced once for the total")
L("""function()
  NS.AddPlan(7506, 2); FlushTimers()
  NS.quotes[2841] = { listings = { {unit=100, quantity=4}, {unit=300, quantity=100} }, available = 104, t = time() }
  NS.Recalc()
  local total, units, n = 0, {}, 0
  for _, e in ipairs(NS.model.plans) do
    NS.Planner.Walk(e.root, function(node)
      if node.itemID == 2841 and not node.isRoot then total = total + node.qty; units[node.buyUnit] = true; n = n + 1 end
    end)
  end
  BRONZE_NODES, BRONZE_TOTAL, BRONZE_Q = n, total, NS.model.priceQty[2841]
  BRONZE_UNITS = 0; for _ in pairs(units) do BRONZE_UNITS = BRONZE_UNITS + 1 end
  NS.quotes[2841] = nil
end""")()
check("bronze sits in more than one branch", L("BRONZE_NODES") > 1, L("BRONZE_NODES"))
check("its quote is walked for the plans' total", L("BRONZE_Q") == L("BRONZE_TOTAL"), (L("BRONZE_Q"), L("BRONZE_TOTAL")))
check("every branch shows the same unit price", L("BRONZE_UNITS") == 1, L("BRONZE_UNITS"))

print("Live quotes: no gap between searches")
L("""function()
  AuctionHouseFrame = CreateFrame('Frame', 'AuctionHouseFrame')
  Enum.AuctionHouseSortOrder = Enum.AuctionHouseSortOrder or { Price = 0 }
  READY, SENT = true, {}
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return READY end,
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) READY = false; SENT[#SENT + 1] = key.itemID end,
    GetNumCommoditySearchResults = function() return 1 end,
    GetCommoditySearchResultInfo = function() return { unitPrice = 100, quantity = 50 } end,
    HasFullCommoditySearchResults = function() return true end,
  }
  NS.QuoteItems({ { itemID = 2770, qty = 5 }, { itemID = 2771, qty = 5 } })
  FIRST = #SENT
  -- the answer arrives before the throttle frees, then the throttle frees: no timer runs between
  FireEvent('COMMODITY_SEARCH_RESULTS_UPDATED', 2770)
  BEFORE_READY = #SENT
  READY = true; FireEvent('AUCTION_HOUSE_THROTTLED_SYSTEM_READY')
  AT_READY = #SENT
  -- here the throttle is already free when the answer comes: next search in the same event
  FireEvent('COMMODITY_SEARCH_RESULTS_UPDATED', 2771)
  READY = true
  FlushTimers()
end""")()
check("first search goes out at once", L("FIRST") == 1, L("FIRST"))
check("throttle busy after the answer: waits", L("BEFORE_READY") == 1, L("BEFORE_READY"))
check("throttle frees: next search in the same event, no timer", L("AT_READY") == 2, L("AT_READY"))
check("run finishes", L("NS.quoting") is False and L("NS.QuoteAvailable(2771)") == 50)
check("the quote's lowest listing is remembered", L("NS.db.seen[2771].p") == 100, L("NS.db.seen[2771] and NS.db.seen[2771].p"))

print("Live quotes: item keys, retry, one search per item")
L("""function()
  AuctionHouseFrame:Show()
  READY, SENT, KEYS = true, {}, {}
  C_AuctionHouse.GetItemKeyInfo = function(key) return KEYS[key.itemID] end
  NS.QuoteItems({ { itemID = 2840, qty = 3 }, { itemID = 2840, qty = 8 } })
  WAITED = #SENT
  KEYS[2840] = { itemName = "Copper Bar" }
  FireEvent('ITEM_KEY_ITEM_INFO_RECEIVED', 2840)
  AFTER_KEY = #SENT
  QUEUED_QTY = 8
end""")()
check("an unloaded item key waits before searching", L("WAITED") == 0, L("WAITED"))
check("the key loads: the search goes out", L("AFTER_KEY") == 1, L("AFTER_KEY"))
L("""function()
  -- no answer: the timeout retries once, then gives up
  READY = true
  FlushTimers()
end""")()
check("a search with no answer is sent again once", L("#SENT") == 2, L("#SENT"))
check("an item asked twice is searched once (for the larger qty)", L("SENT[1] == 2840 and SENT[2] == 2840"))
check("then the run ends", L("NS.quoting") is False)
L("function() AuctionHouseFrame:Hide(); AuctionHouseFrame = nil; C_AuctionHouse = nil end")()

print("Vendor bundles")
L("""function()
  bought = {}
  MerchantFrame = CreateFrame("Frame", "MerchantFrame"); MerchantFrame._shown = true
  GetMerchantNumItems = function() return 1 end
  GetMerchantItemID = function() return 814 end
  C_MerchantFrame = { GetItemInfo = function() return { price = 500, stackCount = 5, numAvailable = -1, hasExtendedCost = false } end }
  GetMerchantItemMaxStack = function() return 20 end
  BuyMerchantItem = function(i, n) table.insert(bought, n) end
  NS.char.plans = {}; NS.AddPlan(814, 0)
  NS.char.plans[1].qty = 12
  BAGS[0] = {}; BAGS[-1] = {}; FireEvent('BANKFRAME_OPENED'); FireEvent('BANKFRAME_CLOSED')
  NS.BuyFromVendor(false)
end""")()
n = L("(function() local t = 0 for _, v in ipairs(bought) do t = t + v end return t end)()")
# Flask of Oil isn't craftable, so a plan for it is a pure buy of 12 -> 3 bundles of 5 = 15 items
check("bought whole bundles covering 12 (15 items)", n == 15, (n, list(L("bought").values())))

print("Mailbox")
L("""function()
  NS.char.plans = {}; NS.AddPlan(7506, 1) -- needs 2 Flasks of Oil
  BAGS[0] = {}; BAGS[-1] = {}; FireEvent('BANKFRAME_OPENED'); FireEvent('BANKFRAME_CLOSED')
  if MerchantFrame then MerchantFrame:Hide() end
  NS.settings.mailAutoTake = false
  MailFrame = CreateFrame('Frame', 'MailFrame')
  if ProfessionsFrame then ProfessionsFrame:Hide() end
  SubassemblyFrame:Hide()
  INBOX = { { cod = 0, items = { {814, 1}, {9999, 2} } }, { cod = 500, items = { {814, 3} } } }
  FireEvent('MAIL_SHOW'); FireEvent('MAIL_INBOX_UPDATE'); FlushTimers()
end""")()
check("opening a mailbox with planned items opens the window", L("SubassemblyFrame:IsShown()"))
check("COD mail doesn't count", L("NS.model.alloc.collect[814]") == 1, L("NS.model.alloc.collect[814]"))
check("the rest is still to buy", L("NS.model.alloc.buy[814] and NS.model.alloc.buy[814].qty") == 1)
check("card offers Take from mail", L("NS.NextCard().action and NS.NextCard().action.text") == "Take from mail", L("NS.NextCard().headline"))
L("function() NS.TakeFromMail(false); FlushTimers() end")()
check("took the planned attachment", L("BAGS[0][1] and BAGS[0][1][1] == 814 and BAGS[0][1][2] == 1"))
check("left the unplanned item and the COD letter", L("#INBOX == 2 and INBOX[1].items[1][1] == 9999 and INBOX[2].cod == 500"))
L("""function()
  SAVEDBAG = BAGS[0]
  BAGS[0] = {}
  for i = 1, 15 do BAGS[0][i] = { 9999, 1 } end -- one free slot: inside the reserve
  INBOX = { { cod = 0, items = { {814, 1} } } }
  FireEvent('MAIL_INBOX_UPDATE'); NS.Recalc()
  NS.TakeFromMail(false); FlushTimers()
end""")()
check("nearly full bags: nothing taken", L("#INBOX == 1 and #INBOX[1].items == 1"))
check("...and it says why", "nearly full" in list(L("printed").values())[-1], list(L("printed").values())[-1])
check("card doesn't offer Take from mail", L("NS.NextCard().action == nil or NS.NextCard().action.text ~= 'Take from mail'"), L("NS.NextCard().headline"))
L("function() BAGS[0] = SAVEDBAG; INBOX = { { cod = 0, items = { {9999, 2} } }, { cod = 500, items = { {814, 3} } } }; FireEvent('MAIL_INBOX_UPDATE') end")()

L("""function()
  C_AuctionHouse = { StartCommoditiesPurchase = function() end, PlaceBid = function() end }
  FireEvent('AUCTION_HOUSE_SHOW'); FireEvent('AUCTION_HOUSE_CLOSED'); FlushTimers()
  C_AuctionHouse.StartCommoditiesPurchase(814, 1)
  FireEvent('COMMODITY_PURCHASE_SUCCEEDED'); NS.Recalc()
end""")()
check("an AH purchase counts as on the way", L("NS.model.alloc.incoming[814]") == 1, L("NS.model.alloc.incoming[814]"))
check("nothing left to buy after it", L("NS.model.alloc.buy[814] == nil"))
L("""function()
  table.insert(INBOX, { cod = 0, items = { {814, 1} } })
  FireEvent('MAIL_INBOX_UPDATE'); NS.Recalc()
end""")()
check("once it arrives it's in the mailbox, not double-counted",
  L("NS.model.alloc.collect[814] == 1 and NS.model.alloc.incoming[814] == nil"), (L("NS.model.alloc.collect[814]"), L("NS.model.alloc.incoming[814]")))

L("""function()
  NS.db.characters['Player-1-0000BBBB'] = { name = 'Banker', recipes = {}, profs = {} }
  SENDING = { {2592, 4} }
  SendMail('Banker', 'mats', ''); FireEvent('MAIL_SEND_SUCCESS')
end""")()
check("mail to your own alt is on its way to them",
  L("(function() local e = NS.db.characters['Player-1-0000BBBB'].incoming; return e and e[1].id == 2592 and e[1].n == 4 end)()"))
L("""function()
  NS.db.characters['Player-1-0000CCCC'] = { name = 'Jaygee Smith', recipes = {}, profs = {} }
  NS.db.characters['Player-1-0000DDDD'] = { name = 'Jaygee Stone', recipes = {}, profs = {} }
  SENDING = { {2592, 2} }
  SendMail('Jaygee Stone', 'mats', ''); FireEvent('MAIL_SEND_SUCCESS')
  SENDING = {}
end""")()
check("full first-and-last name finds the right alt (not another Jaygee)",
  L("NS.db.characters['Player-1-0000DDDD'].incoming ~= nil and NS.db.characters['Player-1-0000CCCC'].incoming == nil"))
L("function() NS.db.characters['Player-1-0000CCCC'] = nil; NS.db.characters['Player-1-0000DDDD'] = nil end")()

L("function() NS.settings.mailAutoTake = true; FireEvent('MAIL_CLOSED'); FlushTimers(); BAGS[0] = {}; FireEvent('MAIL_SHOW'); FireEvent('MAIL_INBOX_UPDATE'); FlushTimers() end")()
check("auto-take takes it when the mailbox opens", L("BAGS[0][1] and BAGS[0][1][1] == 814 and BAGS[0][1][2] == 1"))
L("function() FireEvent('MAIL_CLOSED'); FlushTimers() end")()
check("closing the mailbox closes the window", not L("SubassemblyFrame:IsShown()"))
L("function() NS.settings.mailAutoTake = false; INBOX = {}; MailFrame = nil end")()

L("function() HOLDM = NS.model; NS.HoldRecalc(true); FireEvent('MAIL_INBOX_UPDATE'); FireEvent('BAG_UPDATE_DELAYED'); FlushTimers() end")()
check("no recalculation while items are moving", L("NS.model == HOLDM"))
L("function() NS.HoldRecalc(false); FlushTimers() end")()
check("recalculates once they've moved", L("NS.model ~= HOLDM"))

print("Bank auto-grab")
L("""function()
  NS.settings.bankAutoGrab = true
  BAGS[0] = {}; BAGS[-1] = { {814, 5} }
  FireEvent('BANKFRAME_OPENED'); FlushTimers()
  FireEvent('BANKFRAME_CLOSED'); FlushTimers()
  NS.settings.bankAutoGrab = false
end""")()
check("auto-grab runs when the bank opens", any("from the bank" in l for l in list(L("printed").values())[-2:]))

print("All plans vs one plan")
L("""function()
  NS.char.plans = {}; BAGS[0] = {}; BAGS[-1] = {}
  NS.SelectPlan(nil)
  REMOTE = NS.AddPlan(7506, 1); BOLTS = NS.AddPlan(4375, 3)
  NS.Recalc(); SubassemblyFrame:Show(); NS.SelectTab("Tree"); NS.RefreshWindow()
end""")()
check("defaults to All plans", L("NS.Scope()") is None)
check("header says All plans", L("SubassemblyFrame.selector.name:GetText()") == "All plans", L("SubassemblyFrame.selector.name:GetText()"))
roots = L("(function() local n = 0 for _, e in ipairs(NS.model.plans) do if e.root then n = n + 1 end end return n end)()")
check("both plans have trees", roots == 2, roots)
allGizmoSteps = L("(function() for _, s in ipairs(NS.model.steps) do if s.recipe.output == 4375 then return s.crafts end end end)()")
check("queue covers both plans (1 gizmo for the remote + 3)", allGizmoSteps == 4, allGizmoSteps)
allBuy = L("NS.model.buyTotal")
L("function() NS.SelectPlan(BOLTS.id); NS.RefreshWindow() end")()
oneGizmo = L("(function() for _, s in ipairs(NS.model.steps) do if s.recipe.output == 4375 then return s.crafts end end end)()")
check("one plan selected: queue covers only it", oneGizmo == 3, oneGizmo)
check("one plan selected: no remote step", not L("(function() for _, s in ipairs(NS.model.steps) do if s.recipe.output == 7506 then return true end end end)()"))
check("one plan selected: shopping is smaller", L("NS.model.buyTotal") < allBuy, (L("NS.model.buyTotal"), allBuy))
check("card says this plan only", "THIS PLAN ONLY" in str(L("SubassemblyFrame.card.label:GetText()")), L("SubassemblyFrame.card.label:GetText()"))
L("function() NS.RemovePlan(BOLTS.id); NS.Recalc() end")()
check("removing the selected plan goes back to All", L("NS.Scope()") is None)
L("function() NS.char.plans = {}; NS.Recalc() end")()

print("Tree: quantity on each plan's top row")
L("""function()
  NS.char.plans = {}; NS.SelectPlan(nil)
  REMOTE = NS.AddPlan(7506, 1); BARS = NS.AddPlan(2841, 4)
  NS.Recalc(); SubassemblyFrame:Show(); NS.SelectTab("Tree"); NS.RefreshWindow()
  TREELIST = nil
  for _, f in ipairs(ALLFRAMES()) do
    if type(f.data) == "table" and f.data[1] and f.data[1].node and f.data[1].node.isRoot then TREELIST = f end
  end
  -- the visible row showing a plan's top row
  function ROOTROW(plan)
    for i, row in ipairs(TREELIST.rows) do
      local item = TREELIST.data[i]
      if item and item.node.isRoot and item.entry.plan.id == plan.id and row:IsShown() then return row end
    end
  end
end""")()
check("tree list found", L("TREELIST ~= nil"))
check("a top row has - / box / +", L("(function() local r = ROOTROW(REMOTE) return r and r.qtyBox:IsShown() and r.minus:IsShown() and r.plus:IsShown() end)()"))
check("the box shows the plan's quantity", str(L("ROOTROW(BARS).qtyBox:GetText()")) == "4", L("ROOTROW(BARS).qtyBox:GetText()"))
check("a part's row has no box", L("(function() for i, row in ipairs(TREELIST.rows) do local it = TREELIST.data[i] if it and not it.node.isRoot and row:IsShown() then return not row.qtyBox:IsShown() and row.buy:IsShown() end end end)()"))
L("function() RunScript_(ROOTROW(REMOTE).plus, 'OnClick'); NS.Recalc(); NS.RefreshWindow() end")()
check("+ adds a craft to that plan only", L("REMOTE.qty") == 2 and L("BARS.qty") == 4, (L("REMOTE.qty"), L("BARS.qty")))
L("function() RunScript_(ROOTROW(BARS).plus, 'OnClick'); NS.Recalc(); NS.RefreshWindow() end")()
check("+ steps a whole craft (bronze: 2 a craft)", L("BARS.qty") == 6, L("BARS.qty"))
L("function() IsShiftKeyDown = function() return true end; RunScript_(ROOTROW(BARS).plus, 'OnClick'); IsShiftKeyDown = nil; NS.Recalc(); NS.RefreshWindow() end")()
check("Shift-+ adds 10 crafts", L("BARS.qty") == 26, L("BARS.qty"))
L("function() RunScript_(ROOTROW(BARS).minus, 'OnClick'); NS.Recalc(); NS.RefreshWindow() end")()
check("- takes a craft off", L("BARS.qty") == 24, L("BARS.qty"))
L("""function()
  local q = ROOTROW(BARS).qtyBox
  q.HasFocus = function() return true end
  q:SetText("7"); q._scripts.OnTextChanged(q, true); FlushTimers()
  q.HasFocus = nil; NS.Recalc(); NS.RefreshWindow()
end""")()
check("a typed number rounds up to whole crafts", L("BARS.qty") == 8, L("BARS.qty"))
L("function() BARS.made = 6; local q = ROOTROW(BARS).qtyBox; q:SetText('2'); q._scripts.OnEditFocusLost(q); NS.Recalc(); NS.RefreshWindow() end")()
check("can't go below what's made", L("BARS.qty") == 6, L("BARS.qty"))
L("function() BARS.made = nil; RunScript_(ROOTROW(REMOTE).minus, 'OnClick'); RunScript_(ROOTROW(REMOTE).minus, 'OnClick'); NS.Recalc(); NS.RefreshWindow() end")()
check("- stops at one craft", L("REMOTE.qty") == 1, L("REMOTE.qty"))
L("""function()
  local q = ROOTROW(REMOTE).qtyBox
  q.HasFocus = function() return true end
  q:SetText("3"); q._scripts.OnTextChanged(q, true)
  NS.RefreshWindow() -- a refresh while typing
  TYPED = q:GetText()
  q._scripts.OnEscapePressed(q); q.HasFocus = nil; FlushTimers(); NS.Recalc(); NS.RefreshWindow()
end""")()
check("a refresh doesn't overwrite what you're typing", str(L("TYPED")) == "3", L("TYPED"))
check("Escape puts it back", L("REMOTE.qty") == 1 and str(L("ROOTROW(REMOTE).qtyBox:GetText()")) == "1", (L("REMOTE.qty"), L("ROOTROW(REMOTE).qtyBox:GetText()")))

print("Tree: the top row shows the whole plan's profit")
L("""function()
  function ENTRYOF(plan) for _, e in ipairs(NS.model.plans) do if e.plan.id == plan.id then return e end end end
  function ROOTPROFIT(plan) return ROOTROW(plan).saving:GetText() end
end""")()
remote_root = "ENTRYOF(REMOTE).root"
check("top row: the plan's profit, parts included",
      str(L("ROOTPROFIT(REMOTE)")) == str(L(f"NS.SignedMoney({remote_root}.profit)")),
      (L("ROOTPROFIT(REMOTE)"), L(f"NS.SignedMoney({remote_root}.profit)"), L(f"{remote_root}.craftProfit")))
check("top row: no ! while the final craft pays", L(f"{remote_root}.craftProfit") >= 0 and "!" not in str(L("ROOTPROFIT(REMOTE)")),
      (L(f"{remote_root}.craftProfit"), L("ROOTPROFIT(REMOTE)")))
# a final craft that loses while the plan as a whole still earns (the Ultrasafe Transporter case)
L(f"""function()
  local r = {remote_root}
  r.craftProfit = -500; r.partsProfit = r.profit + 500
  TREELIST:SetData(TREELIST.data)
end""")()
check("top row: ! when the final craft loses, still the plan's profit",
      str(L("ROOTPROFIT(REMOTE)")).startswith("|cffff8040!|r ") and str(L("ROOTPROFIT(REMOTE)")).endswith(str(L(f"NS.SignedMoney({remote_root}.profit)"))),
      L("ROOTPROFIT(REMOTE)"))
L("function() NS.char.plans = {}; NS.Recalc() end")()

print("Minimap button")
check("broker launcher registered", L("LibStub('LibDataBroker-1.1'):GetDataObjectByName('Subassembly') ~= nil"))
check("LibDBIcon button registered", L("LibStub('LibDBIcon-1.0'):IsRegistered('Subassembly')"))
L("function() NS.SetMinimapButtonShown(false) end")()
check("hiding it is remembered", L("NS.db.minimap.hide == true and NS.settings.minimapButton == false"))
L("function() NS.SetMinimapButtonShown(true) end")()
check("showing it again", L("NS.db.minimap.hide == false and LibStub('LibDBIcon-1.0'):GetMinimapButton('Subassembly'):IsShown()"))
L("function() WIN = SubassemblyFrame:IsShown(); LibStub('LibDataBroker-1.1'):GetDataObjectByName('Subassembly').OnClick(nil, 'LeftButton') end")()
check("click toggles the planner", L("SubassemblyFrame:IsShown() ~= WIN"))

print("Reading unread professions")
L("""function()
  RECIPES.Cooking = { [2538] = { name = "Charred Wolf Meat", out = 2679, r = { {2672, 1} } } }
  ITEMS[2679] = "Charred Wolf Meat"; ITEMS[2672] = "Stringy Wolf Meat"
  GetProfessions = function() return 1, nil, nil, nil, 2, nil end
  GetProfessionInfo = function(i)
    if i == 1 then return "Engineering", 1, 100, 300, 0, 0, 202 end
    if i == 2 then return "Cooking", 1, 50, 75, 0, 0, 185 end
  end
  OPENED = {}
  C_TradeSkillUI.OpenTradeSkill = function(id)
    table.insert(OPENED, id); OPEN_PROF = "Cooking"; ProfessionsFrame:Show(); FireEvent('TRADE_SKILL_SHOW')
  end
  C_TradeSkillUI.CloseTradeSkill = function() ProfessionsFrame:Hide(); FireEvent('TRADE_SKILL_CLOSE') end
  NS.char.plans = {}; NS.Recalc()
end""")()
unread = L("(function() local t = {} for _, p in ipairs(NS.UnreadProfessions()) do t[#t+1] = p.name end return table.concat(t, ',') end)()")
check("Cooking is known but unread; gathering skills aren't listed", unread == "Cooking", unread)
check("card offers to read it", L("NS.NextCard().headline") == "Read your Cooking recipes", L("NS.NextCard().headline"))
L("function() NS.NextCard().action.fn(); FlushTimers() end")()
check("opened Cooking by its skill line", L("OPENED[1]") == 185, L("OPENED[1]"))
check("read its recipes", L("NS.db.recipes[2538] ~= nil"))
check("closed the window again", not L("ProfessionsFrame:IsShown()"))
check("nothing left unread", L("#NS.UnreadProfessions()") == 0)
check("card back to normal", L("NS.NextCard().headline") == "Nothing planned", L("NS.NextCard().headline"))
L("function() GetProfessions = nil; GetProfessionInfo = nil end")()

print("Shared plans while alts may craft")
L("""function()
  NS.char.plans = {}; NS.db.shared = { plans = {}, nextPlanID = 1 }
  NS.AddPlan(7506, 2); NS.AddPlan(2840, 3)
  NS.settings.useAltRecipes = true; NS.SetPlansShared(true)
end""")()
check("sharing on: plans move to the account", L("#NS.db.shared.plans") == 2 and L("#NS.char.plans") == 0)
check("the model reads the shared plans", L("#NS.Plans()") == 2)
L("function() NS.AddPlan(2841, 4) end")()
check("new plans go to the shared list", L("#NS.db.shared.plans") == 3 and L("#NS.char.plans") == 0)
# another character logs in with plans of its own: they join, the same item folds in
L("""function()
  NS.char.plans = { { id = 1, itemID = 7506, qty = 1, made = 0, overrides = { [2841] = 'buy' } },
                    { id = 2, itemID = 4375, qty = 2, made = 0, overrides = {} } }
  NS.SyncPlanBook()
end""")()
check("alt's plans join at login", L("#NS.db.shared.plans") == 4 and L("#NS.char.plans") == 0, L("#NS.db.shared.plans"))
check("same item folds into one plan (2 + 1)", L("NS.db.shared.plans[1].qty") == 3 and L("NS.db.shared.plans[1].overrides[2841]") == "buy")
check("joined plans get fresh ids", L("NS.db.shared.plans[4].id") == 4, L("NS.db.shared.plans[4].id"))
# The Banker makes the remote; this character holds the materials: they go to the Banker.
L("""function()
  ME, BANKER = 'Player-1-0000AAAA', 'Player-1-0000BBBB'
  NS.db.characters[BANKER].name = 'Banker Vault' -- Forever: first and last name
  NS.db.characters[ME].recipes[9269] = nil
  NS.db.characters[BANKER].recipes[9269] = true
  NS.db.characters[BANKER].incoming = nil
  SAVEDPLANS, SAVEDNEXT = NS.db.shared.plans, NS.db.shared.nextPlanID
  NS.db.shared.plans = {}; NS.AddPlan(7506, 1)
  SAVEDBAGS = BAGS[0]
  BAGS[0] = { {2841, 6}, {4375, 1}, {814, 2}, {818, 1}, {774, 1} }
  NS.Recalc()
end""")()
check("the remote is the Banker's step", L("NS.model.steps[1].crafter") == L("BANKER") and not L("NS.model.steps[1].mine"))
check("materials are sent to the Banker", L("NS.model.alloc.mail[ME] and NS.model.alloc.mail[ME][BANKER][2841]") == 6)
check("nothing is mailed to this character", L("(function() for _, byTo in pairs(NS.model.alloc.mail) do if byTo[ME] then return false end end return true end)()"))
check("card: mail them to the Banker", L("NS.NextCard().headline") == "Mail 5 items to Banker Vault", L("NS.NextCard().headline"))
check("its button is about mail, not Craft Next",
  not L("NS.NextCard().craft") and L("NS.NextCard().action.text") == "Send mail at a mailbox" and not L("NS.NextCard().action.enabled"))
L("function() NS.RefreshWindow() end")()
L("function() NS.SelectTab('Shopping'); NS.RefreshWindow(); NS.SelectTab('Tree') end")()
# Send mail at a mailbox: attach from the bags (a split for a partial stack) and send.
L("""function()
  BAGS[0] = { {2841, 10}, {4375, 1}, {814, 2}, {818, 1} } -- 4 bars more than the Banker needs
  INBOX = { { cod = 0, items = { {774, 1} } } } -- an AH purchase for the Banker, still in the mail
  CURSOR, SENDING, MAILED = nil, {}, {}
  -- holding something over an empty slot drops it there; otherwise picks the slot up
  C_Container.PickupContainerItem = function(bag, slot)
    if CURSOR and not BAGS[bag][slot] then BAGS[bag][slot] = CURSOR; CURSOR = nil
    else CURSOR = BAGS[bag][slot]; BAGS[bag][slot] = nil end
  end
  C_Container.SplitContainerItem = function(bag, slot, n) local e = BAGS[bag][slot]; e[2] = e[2] - n; CURSOR = { e[1], n } end
  ClickSendMailItemButton = function(i) SENDING[i] = CURSOR; CURSOR = nil end
  local hooked = SendMail
  SendMail = function(to, ...) local copy = {} for i, a in pairs(SENDING) do copy[i] = a end; MAILED[#MAILED + 1] = { to = to, items = copy }; hooked(to, ...) end
  FireEvent('MAIL_SHOW'); FlushTimers(); NS.Recalc()
end""")()
check("card at the mailbox: take the purchase first", L("NS.NextCard().headline") == "Take 1 item from the mail", L("NS.NextCard().headline"))
L("function() NS.model.alloc.keep[2841] = 8 end")()
check("Send mail leaves bag items this character crafts with",
  L("(function() local s = NS.PendingSends(); return s[1].items[2841] end)()") == 2, L("(function() local s = NS.PendingSends(); return s[1].items[2841] end)()"))
L("function() NS.model.alloc.keep[2841] = nil end")()
L("function() NS.SendToAlts(false); FlushTimers() end")()  # takes the purchase out, then sends
check("one letter to Banker", L("#MAILED") == 1 and L("MAILED[1].to") == "Banker Vault", L("MAILED[1].to"))
check("5 attachments, 6 bars split off the stack of 10",
  L("(function() local n, bars = 0, 0 for _, a in pairs(MAILED[1].items) do n = n + 1; if a[1] == 2841 then bars = bars + a[2] end end return n == 5 and bars == 6 end)()"))
check("4 bars stay in the bags", L("(function() for _, e in pairs(BAGS[0]) do if e[1] == 2841 then return e[2] end end end)()") == 4)
check("the 6 were split into an empty slot, then attached as their own stack",
  L("(function() for _, a in pairs(MAILED[1].items) do if a[1] == 2841 then return a[2] end end end)()") == 6)
L("function() FireEvent('MAIL_SEND_SUCCESS'); SENDING = {}; FlushTimers(); FireEvent('MAIL_CLOSED'); FlushTimers() end")()
check("not sending any more", not L("NS.IsSendingMail()"))
L("function() BAGS[0] = {}; NS.Recalc() end")()
check("once sent: counted as the Banker's, nothing to buy or send",
  L("next(NS.model.alloc.mail) == nil and #NS.model.shopping == 0"), (L("#NS.model.shopping"), L("NS.Count(NS.model.alloc.mail)")))
check("card: waiting on the Banker", L("NS.NextCard().headline") == "Waiting on Banker Vault", L("NS.NextCard().headline"))
# A letter the server never answers, or a mailbox that's gone without MAIL_CLOSED, mustn't leave
# Send mail (and the model, held while it sends) stuck.
L("""function()
  NS.db.characters[BANKER].incoming = nil
  BAGS[0] = { {2841, 10}, {4375, 1}, {814, 2}, {818, 1}, {774, 1} }
  INBOX, SENDING, MAILED = {}, {}, {}
  FireEvent('MAIL_SHOW'); FlushTimers(); NS.Recalc()
  NS.SendToAlts(false); Advance(5) -- SendMail called; no MAIL_SEND_SUCCESS or MAIL_FAILED
end""")()
check("no answer yet: still sending", L("NS.IsSendingMail()") and L("#MAILED") == 1)
L("function() Advance(30) end")()
check("no answer for 30 s: sending gives up", not L("NS.IsSendingMail()"))
check("and the model recalculates again", not L("NS.RecalcHeld and NS.RecalcHeld()"))
L("function() SENDING, MAILED = {}, {}; NS.SendToAlts(false); FlushTimers() end")()
check("sending again", L("NS.IsSendingMail()"))
L("function() FireEvent('MAIL_CLOSED'); FlushTimers() end")()
check("closing the mailbox mid-letter stops sending", not L("NS.IsSendingMail()"))
L("""function()
  SENDING, MAILED = {}, {}
  BAGS[0] = { {2841, 10}, {4375, 1}, {814, 2}, {818, 1}, {774, 1} }
  MailFrame = CreateFrame('Frame', 'MailFrame')
  FireEvent('MAIL_SHOW'); FlushTimers()
  MailFrame:Hide() -- walked away, and the client sent no MAIL_CLOSED
  NS.Recalc()
end""")()
check("mail window gone: not at the mailbox", not L("NS.MailIsOpen()"))
check("card: Send mail button is off away from a mailbox",
  L("NS.NextCard().action and NS.NextCard().action.text") == "Send mail at a mailbox" and not L("NS.NextCard().action.enabled"), L("NS.NextCard().headline"))
L("function() NS.SendToAlts(true); FlushTimers() end")()
check("Send mail away from a mailbox doesn't start", not L("NS.IsSendingMail()") and L("#MAILED") == 0)
L("function() FireEvent('MAIL_CLOSED'); MailFrame = nil; BAGS[0] = {}; NS.Recalc() end")()
L("""function()
  BAGS[0] = SAVEDBAGS; NS.db.characters[BANKER].incoming = nil
  NS.db.characters[ME].recipes[9269] = true; NS.db.characters[BANKER].recipes[9269] = nil
  NS.db.shared.plans, NS.db.shared.nextPlanID = SAVEDPLANS, SAVEDNEXT
end""")()
L("function() NS.settings.useAltRecipes = false; NS.SetPlansShared(false) end")()
check("sharing off: this character keeps the plans", L("#NS.char.plans") == 4 and L("#NS.db.shared.plans") == 0)
L("function() NS.char.plans = {}; NS.Recalc() end")()

print("Keep an alt's items: buy instead of mail")
L("""function()
  SAVEDALTS, SAVEDBAGS = NS.AltCounts, BAGS[0]
  NS.AltCounts = function() return { [818] = { { owner = BANKER, n = 5 } } } end
  NS.settings.useAltInventory = true
  BAGS[0] = {}; NS.char.plans = {}; NS.AddPlan(7506, 1); NS.Recalc()
end""")()
check("the Banker's Tigerseye is mailed here", (L("NS.model.alloc.mail[BANKER] and NS.model.alloc.mail[BANKER][ME][818]") or 0) >= 1
      and not L("NS.model.alloc.buy[818]"))
L("function() NS.SelectTab('Shopping'); NS.RefreshWindow() end")()
L("function() NS.SetKeepOnAlt(BANKER, 818, true); FlushTimers() end")()
check("Buy: kept on the Banker, bought instead", L("NS.model.alloc.buy[818] ~= nil") and not L("NS.model.alloc.mail[BANKER]")
      and L("NS.model.keptOnAlt[818][1].owner") == L("BANKER") and L("NS.model.keptOnAlt[818][1].n") == 5)
L("function() NS.RefreshWindow() end")()
check("Lists still count it as stock", L("NS.Stock({ [818] = true })[818].alts") == 5)
L("function() NS.SetKeepOnAlt(BANKER, 818, false); FlushTimers() end")()
check("Mail: back to mailing it", L("NS.model.alloc.mail[BANKER] ~= nil") and not L("NS.model.alloc.buy[818]") and L("NS.char.plans[1].keepOnAlt") is None)
L("function() NS.SetKeepOnAlt(BANKER, 818, true); FlushTimers(); NS.char.plans = {}; NS.AddPlan(7506, 1); NS.Recalc() end")()
check("one-off: a new plan mails it again", L("NS.model.alloc.mail[BANKER] ~= nil") and not L("NS.model.alloc.buy[818]"))
# An item on a list is stock to keep: an alt's copies, up to its target, aren't mailed as parts.
L("function() KEEP = NS.CreateList('Keep'); NS.SetListTarget(KEEP.id, 818, 5); FlushTimers() end")()
check("on a list: the Banker's 5 kept, bought instead", L("NS.model.alloc.buy[818] ~= nil") and not L("NS.model.alloc.mail[BANKER]"))
L("function() KEEPROWS = NS.ListRows(KEEP) end")()
check("and they count for its target, none used as parts", (L("KEEPROWS[1].used") or 0) == 0 and L("KEEPROWS[1].short") == 0,
      (L("KEEPROWS[1].used"), L("KEEPROWS[1].short")))
L("function() NS.SetListTarget(KEEP.id, 818, 4); FlushTimers() end")()
check("more than the target: the rest is mailed", (L("NS.model.alloc.mail[BANKER] and NS.model.alloc.mail[BANKER][ME][818]") or 0) == 1
      and not L("NS.model.alloc.buy[818]"))
L("function() NS.DeleteList(KEEP.id); FlushTimers() end")()
check("off the list: mailed again", L("NS.model.alloc.mail[BANKER] ~= nil") and not L("NS.model.alloc.buy[818]"))
L("""function()
  NS.AltCounts, BAGS[0] = SAVEDALTS, SAVEDBAGS
  NS.settings.useAltInventory = false; NS.char.plans = {}; NS.SelectTab('Tree'); NS.Recalc()
end""")()

print("Master Chef")
L("""function()
  -- what the client gave in-game: Legacy config 207797 owns tree 1118; node 110289 at rank 5
  C_Traits = {
    GetConfigIDByTreeID = function(tree) if tree == 1118 or tree == 1187 then return 207797 end end,
    GetConfigInfo = function(id) if id == 207797 then return { treeIDs = { 1118, 1187 } } end end,
    GetTreeNodes = function(tree) if tree == 1187 then return { 110288, 110289 } end return {} end,
    GetNodeInfo = function(_, node) return { entryIDs = { node + 26561 }, activeRank = MC_RANK } end,
    GetEntryInfo = function(_, entry) return { definitionID = entry == 136850 and 141613 or 1 } end,
  }
  MC_RANK, MC_KNOWN = 5, true
  IsPlayerSpell = function(id) return id == 1225457 and MC_KNOWN end
end""")()
check("rank 5 reads as 50%", L("NS.ReadMasterChef()") == 0.5, L("NS.ReadMasterChef()"))
L("function() MC_RANK = 2 end")()
check("rank 2 reads as 20%", abs(L("NS.ReadMasterChef()") - 0.2) < 1e-9, L("NS.ReadMasterChef()"))
L("function() MC_KNOWN = false end")()
check("not known: 0", L("NS.ReadMasterChef()") == 0)
L("function() MC_KNOWN = true; C_Traits.GetConfigIDByTreeID = function() end end")()
check("known, trees silent: the tooltip's 30%", L("NS.ReadMasterChef()") == 0.3)
L("""function()
  local me = NS.db.characters[NS.CharKey()]
  me.masterChef = 0.5
  NS.db.professions.Cooking = NS.db.professions.Cooking or { skillLineID = 185 }
end""")()
check("cooking yield 1 -> 1.5 expected", L("NS.ExpectedYield({ yield = 1, prof = 'Cooking' }, NS.CharKey())") == 1.5)
check("other professions unchanged", L("NS.ExpectedYield({ yield = 2, prof = 'Mining' }, NS.CharKey())") == 2)
L("""function()
  NS.db.recipes[818001] = { name = "Fried Fish", output = 818002, yield = 1, prof = "Cooking", reagents = { { 814, 1 } } }
  NS.db.characters[NS.CharKey()].recipes[818001] = true
  NS.RecipesChanged()
  FISHPLAN = NS.AddPlan(818002, 4)
  FireEvent('TRADE_SKILL_ITEM_CRAFTED_RESULT', { itemID = 818002, quantity = 2 }); FlushTimers()
end""")()
check("a proc's result doesn't count toward the plan", (L("FISHPLAN.made") or 0) == 0, L("FISHPLAN.made"))
L("function() FireEvent('UNIT_SPELLCAST_SUCCEEDED', 'player', nil, 818001); FlushTimers() end")()
check("each cast counts one craft", L("FISHPLAN.made") == 1, L("FISHPLAN.made"))
L("""function()
  NS.RemovePlan(FISHPLAN.id); NS.db.recipes[818001] = nil
  NS.db.characters[NS.CharKey()].recipes[818001] = nil; NS.RecipesChanged()
end""")()
L("function() NS.db.characters[NS.CharKey()].masterChef = nil; C_Traits = nil; IsPlayerSpell = nil end")()

print("Lists")
L("""function()
  BAGS[0] = { {2841, 7} }; NS.char.bank = { [2841] = 3 }; NS.char.inbox = {}
  NS.settings.useAltInventory = false
  C_Item.GetItemID = function(loc) return loc.itemID end
  OWNED = { { itemKey = { itemID = 2841 }, quantity = 4, status = 0, timeLeftSeconds = 3600 },
            { itemKey = { itemID = 2841 }, quantity = 9, status = 1, timeLeftSeconds = 3600 },
            { itemKey = { itemID = 7506 }, quantity = 1, status = 0, timeLeftSeconds = 7200 } }
  C_AuctionHouse = {
    QueryOwnedAuctions = function() QUERIED = (QUERIED or 0) + 1 end,
    GetNumOwnedAuctions = function() return #OWNED end,
    GetOwnedAuctionInfo = function(i) return OWNED[i] end,
    PostCommodity = function() end, PostItem = function() end, CancelAuction = function() end,
  }
  FireEvent('AUCTION_HOUSE_SHOW'); FlushTimers(); FireEvent('OWNED_AUCTIONS_UPDATED'); FlushTimers()
end""")()
check("owned auctions queried at the AH", (L("QUERIED") or 0) >= 1)
L("""function()
  local q = QUERIED
  C_AuctionHouse.PostCommodity({ itemID = 2841 }, 1, 1, 100)
  FireEvent('AUCTION_HOUSE_AUCTION_CREATED'); FlushTimers()
  ALONE = QUERIED - q
  q = QUERIED
  C_AuctionHouse.PostCommodity({ itemID = 2841 }, 1, 1, 100)
  C_AuctionHouse.QueryOwnedAuctions({}) -- another addon asks first, in the same "created" event
  FireEvent('AUCTION_HOUSE_AUCTION_CREATED')
  FireEvent('OWNED_AUCTIONS_UPDATED'); FlushTimers()
  SHARED = QUERIED - q
  q = QUERIED
  C_AuctionHouse.CancelAuction(1)
  FireEvent('AUCTION_CANCELED')
  C_AuctionHouse.QueryOwnedAuctions({}) -- another addon asks, but the answer is lost
  FlushTimers()
  LOST = QUERIED - q
end""")()
check("after a post, alone: asks for the owned list", L("ALONE") == 1, L("ALONE"))
check("after a post, another addon asked first: no second request", L("SHARED") == 1, L("SHARED"))
check("another addon's request went unanswered: asks itself", L("LOST") == 2, L("LOST"))
check("active auctions recorded, sold ones not", L("NS.AuctionCounts()[2841].n") == 4, L("NS.AuctionCounts()[2841] and NS.AuctionCounts()[2841].n"))
L("function() C_AuctionHouse.PostCommodity({ itemID = 2841 }, 2, 5, 100) end")()
check("posting adds to it straight away", L("NS.AuctionCounts()[2841].n") == 9, L("NS.AuctionCounts()[2841].n"))
L("function() FireEvent('AUCTION_HOUSE_CLOSED') end")()
check("expired auctions stop counting", (lambda: (L("function() local a = NS.db.characters[NS.CharKey()].auctions; a.items[1].expires = time() - 1 end")(), L("NS.AuctionCounts()[2841].n"))[1])() == 5)
L("""function()
  LIST = NS.CreateList("Weekly")
  NS.AddToList(LIST.id, 2841)
  NS.SetListTarget(LIST.id, 2841, 30)
  NS.SetListTarget(LIST.id, 7506, 3)
  NS.SetListTarget(LIST.id, 9999, 5)
  ROWS = NS.ListRows(LIST)
end""")()
check("list keeps 3 items", L("#LIST.items") == 3)
check("bronze stock: 7 bags + 3 bank, 5 on the AH", L("ROWS[1].stock.have") == 10 and L("ROWS[1].stock.ah") == 5, (L("ROWS[1].stock.have"), L("ROWS[1].stock.ah")))
L("function() BAGS[0][2] = {7506, 1, true}; BAGS[0][3] = {7506, 1}; BOUNDROWS = NS.ListRows(LIST); BAGS[0][2] = nil; BAGS[0][3] = nil end")()
check("a soulbound copy isn't stock", L("BOUNDROWS[2].stock.have") == 1 and L("BOUNDROWS[2].stock.bound") == 1, (L("BOUNDROWS[2].stock.have"), L("BOUNDROWS[2].stock.bound")))
# Restock plans 2 remotes (6 bars each): they take the 10 bars on hand, so those don't count for
# the bars' own target. 30 - 5 on the AH = 25 short, not 15 (v0.11.1).
check("remotes' crafts use the 10 bars on hand", L("ROWS[1].used") == 10, L("ROWS[1].used"))
check("bronze short 25: 13 crafts of 2", L("ROWS[1].line.short") == 25 and L("ROWS[1].line.crafts") == 13 and L("ROWS[1].line.add") == 26,
      (L("ROWS[1].line.short"), L("ROWS[1].line.crafts")))
L("function() FULLROWS = NS.ListRows(LIST, true) end")()
check("full amounts count nothing used", L("FULLROWS[1].used == nil") and L("FULLROWS[1].line.short") == 30)
check("unknown recipe has no line", L("ROWS[3].line == nil and ROWS[3].short == 5"))
L("""function()
  OPPS = {}
  for _, r in ipairs(NS.Planner.Opportunities(NS.Prices(), NS.KnownRecipes())) do OPPS[r.itemID] = r end
end""")()
for i, item in ((1, 2841), (2, 7506)):
    check(f"list row {i} profit matches Opportunities", L(f"ROWS[{i}].opp ~= nil and ROWS[{i}].opp.profit == OPPS[{item}].profit"
      f" and ROWS[{i}].opp.margin == OPPS[{item}].margin and ROWS[{i}].opp.rate == OPPS[{item}].rate"),
      (L(f"ROWS[{i}].opp and ROWS[{i}].opp.profit"), L(f"OPPS[{item}] and OPPS[{item}].profit")))
check("list rows are priced", L("ROWS[1].opp.profit ~= nil and ROWS[2].opp.profit ~= nil"), (L("ROWS[1].opp.profit"), L("ROWS[2].opp.profit")))
check("unknown recipe has no profit", L("ROWS[3].opp == nil"))
check("list profit counts Restock's crafts", L("NS.Planner.ListProfit(ROWS).crafts") >= 13, L("NS.Planner.ListProfit(ROWS).crafts"))
print("Lists: Restock minimum")
check("a bad minimum is refused and the list keeps none", L("select(2, NS.SetListMinimum(LIST.id, '5x'))") == "bad" and L("LIST.minimum == nil"))
L("function() NS.SetListMinimum(LIST.id, ' 1s '); MROWS = NS.ListRows(LIST) end")()
check("minimum saved as typed, trimmed", L("LIST.minimum") == "1s", L("LIST.minimum"))
check("1s: bronze bars (70c a craft) skipped", L("MROWS[1].skip") == "profit" and L("MROWS[1].line.add") > 0, L("MROWS[1].skip"))
check("1s: remotes (~69s a craft) kept", L("MROWS[2].skip == nil") and L("MROWS[2].line.add") == 2)
check("1s: skipped items left out of what Restock earns", L("NS.Planner.ListProfit(MROWS).crafts") == 2, L("NS.Planner.ListProfit(MROWS).crafts"))
L("function() NS.SetListMinimum(LIST.id, '50%'); MROWS = NS.ListRows(LIST) end")()
check("50%: bronze's 23% margin skipped, remotes kept", L("MROWS[1].skip") == "margin" and L("MROWS[2].skip == nil"))
L("function() NS.SetListMinimum(LIST.id, '1g'); MROWS = NS.ListRows(LIST) end")()
check("1g: both skipped", L("MROWS[1].skip") == "profit" and L("MROWS[2].skip") == "profit")
check("1g: skipped remotes take no bars, so 15 on hand count", (L("MROWS[1].used") or 0) == 0 and L("MROWS[1].line.short") == 15,
      (L("MROWS[1].used"), L("MROWS[1].line.short")))
check("a recipe-less item isn't skipped, it has no line", L("MROWS[3].skip == nil"))
L("function() FULLM = NS.ListRows(LIST, true) end")()
check("full amounts ignore the minimum", L("FULLM[1].skip == nil and FULLM[2].skip == nil"))
L("""function()
  NS.SetListMinimum(LIST.id, '1s')
  MSUM = NS.PlanList(LIST.id, false); FlushTimers()
end""")()
check("restock under 1s: remotes planned, bars skipped", L("MSUM.new") == 1 and L("MSUM.under") == 1, (L("MSUM.new"), L("MSUM.under")))
check("no bronze plan made", L("(function() for _, p in ipairs(NS.Plans()) do if p.itemID == 2841 then return p end end end)() == nil"))
L("function() MSUM = NS.PlanList(LIST.id, false); FlushTimers() end")()
check("restocking again still skips the bars", L("MSUM.new") == 0 and L("MSUM.under") == 1 and L("MSUM.covered") == 1, (L("MSUM.new"), L("MSUM.under"), L("MSUM.covered")))
L("function() NS.ShowWindow(); NS.SelectList(LIST.id); NS.SelectTab('Lists'); NS.RefreshWindow() end")()
check("Lists tab renders with a minimum", True)
L("function() NS.SetListMinimum(LIST.id, ''); NS.char.plans = {}; FlushTimers(); ROWS = NS.ListRows(LIST) end")()
check("empty clears the minimum", L("LIST.minimum == nil") and L("ROWS[1].skip == nil"))
L("""function()
  NS.AddPlan(7506, 1); FlushTimers()
  SUM = NS.PlanList(LIST.id, false); FlushTimers()
end""")()
check("restock: bronze is a new plan of 26", L("(function() for _, p in ipairs(NS.Plans()) do if p.itemID == 2841 then return p.qty end end end)()") == 26)
check("restock: remote plan raised from 1 to 2", L("(function() for _, p in ipairs(NS.Plans()) do if p.itemID == 7506 then return p.qty end end end)()") == 2)
check("restock summary", L("SUM.new") == 1 and L("SUM.raised") == 1 and L("SUM.noRecipe") == 1, (L("SUM.new"), L("SUM.raised"), L("SUM.noRecipe")))
L("function() SUM = NS.PlanList(LIST.id, false); FlushTimers() end")()
check("restocking again changes nothing", L("SUM.new") == 0 and L("SUM.raised") == 0 and L("SUM.covered") == 2)
L("function() SUM = NS.PlanList(LIST.id, true); FlushTimers() end")()
check("full amounts: bronze raised to 30", L("(function() for _, p in ipairs(NS.Plans()) do if p.itemID == 2841 then return p.qty end end end)()") == 30)
L("function() NS.ShowWindow(); NS.SelectTab('Lists'); NS.RefreshWindow() end")()
check("Lists tab renders", True)
L("function() NS.char.plans = {}; SAVED = NS.SaveListFromPlans() end")()
check("no plans: nothing saved", L("SAVED == nil"))
L("function() NS.AddPlan(7506, 2); SAVED = NS.SaveListFromPlans(); FlushTimers() end")()
check("plans saved as a list", L("SAVED and #SAVED.items == 1 and SAVED.items[1].target == 2"))
L("function() NS.DeleteList(SAVED.id); NS.DeleteList(LIST.id); NS.char.plans = {}; C_AuctionHouse = nil; FlushTimers() end")()
check("lists deleted", L("#NS.db.lists") == 0)

print("Plan menu past 14 plans")
L("""function()
  NS.char.plans = {}
  for i = 1, 20 do NS.AddPlan(100000 + i, 1) end
  NS.Recalc(); NS.ShowWindow(); SubassemblyFrame.menu:Refresh()
end""")()
check("menu shows the first 14 plans", L("SubassemblyFrame.menu.rows[15]:IsShown()"))
L("function() SubassemblyFrame.menu:GetScript('OnMouseWheel')(SubassemblyFrame.menu, -1) end")()
L("function() SubassemblyFrame.menu:GetScript('OnMouseWheel')(SubassemblyFrame.menu, -5) end")()
check("scrolling reaches plan 20", L("SubassemblyFrame.menu.rows[15].name:GetText()") == L("NS.ItemName(NS.model.plans[20].plan.itemID)"),
      L("SubassemblyFrame.menu.rows[15].name:GetText()"))

L("""function()
  CLEARALL = nil
  for _, f in ipairs(ALLFRAMES()) do if f._text == "Clear all" then CLEARALL = f end end
  CLEARALL:Click()
end""")()
check("Clear all asks first", L("#NS.Plans()") == 20)
L("function() CLEARALL:Click(); FlushTimers() end")()
check("second click clears every plan", L("#NS.Plans()") == 0)

print("Opportunities sort")
L("""function()
  NS.ShowWindow(); NS.SelectTab('Opportunities')
  local holder
  NS.settings.opportunitySort = "margin"; NS.RefreshWindow()
end""")()
rows = L("NS.Planner.Opportunities(NS.PlannerContext(), NS.KnownRecipes())")
check("opportunities ranked (profit order from the planner)", rows is not None)
check("margin is the default sort", L("NS.settings.opportunitySort") == "margin")
L("""function()
  OPPLIST = nil
  for _, f in ipairs(ALLFRAMES()) do
    if type(f.data) == "table" and f.data[1] and f.data[1].recipeID and f.data[1].margin ~= nil then OPPLIST = f end
  end
end""")()
def ordered(key):
    return L(f"""(function() local d = OPPLIST.data
      for i = 2, #d do if (d[i].{key} or -1e18) > (d[i-1].{key} or -1e18) then return false end end
      return #d > 1 end)()""")
check("listed by margin, highest first", ordered("margin"))
L("function() NS.settings.opportunitySort = 'profit'; NS.RefreshWindow() end")()
check("Profit sorts by profit per craft", ordered("profit"))
L("function() NS.settings.opportunitySort = 'rate'; NS.RefreshWindow() end")()
check("Gold/hr sorts by rate", ordered("rate"))
check("rows carry a rate", L("OPPLIST.data[1].rate") is not None, L("OPPLIST.data[1].rate"))
L("function() NS.settings.opportunitySort = 'margin' end")()

print("Opportunities: hide planned")
def opp_has(item):
    return L(f"(function() for _, r in ipairs(OPPLIST.data) do if r.itemID == {item} then return true end end return false end)()")
check("hides planned items by default", L("NS.settings.opportunityShowPlanned") is False, L("NS.settings.opportunityShowPlanned"))
L("""function()
  NS.char.plans = {}; NS.SelectPlan(nil)
  NS.settings.opportunityShowPlanned = true
  NS.RefreshWindow()
  HIDEITEM = OPPLIST.data[1].itemID
  NS.AddPlan(HIDEITEM, 1); NS.Recalc(); NS.SelectTab('Opportunities'); NS.RefreshWindow()
end""")()
item = L("HIDEITEM")
check("off: a planned item is still listed", opp_has(item))
L("function() NS.settings.opportunityShowPlanned = false; NS.RefreshWindow() end")()
check("on: the planned item is hidden", not opp_has(item))
L("function() NS.settings.opportunityShowPlanned = true; NS.RefreshWindow() end")()
check("off again: it's back", opp_has(item))
L("function() NS.char.plans = {}; NS.Recalc() end")()

print("Adding to a list by search")
L("""function()
  SLIST = NS.CreateList("Search")
  HITS = NS.SearchCraftable("bron", 8, SLIST)
  NONE = NS.SearchCraftable("zzz", 8, SLIST)
  NS.ShowWindow(); NS.SelectTab('Lists'); NS.RefreshWindow()
end""")()
names = [h.name for h in L("HITS").values()]
check("'bron' finds the bronze bar and the gizmo, starts-with first", names[:1] == ["Bronze Bar"] and "Whirring Bronze Gizmo" in names, names)
check("no match: empty", L("#NONE") == 0)
L("""function()
  for _, f in ipairs(ALLFRAMES()) do
    if f._kind == "EditBox" and f._scripts.OnArrowPressed then SEARCH = f end
  end
  SEARCH:SetText("whirr"); SEARCH._scripts.OnTextChanged(SEARCH, true)
  SEARCH._scripts.OnEnterPressed(SEARCH)
end""")()
check("Enter adds the top suggestion", L("#SLIST.items") == 1 and L("SLIST.items[1].itemID") == 4375, L("#SLIST.items"))
check("an item on the list is marked", L("NS.SearchCraftable('whirr', 8, SLIST)[1].onList") == True)
L("function() NS.char.plans = {}; NS.AddPlan(7506, 3); NS.AddPlan(4375, 2); N = NS.AddPlansToList(SLIST.id) end")()
check("current plans: only the new item is added, at its planned amount",
      L("N") == 1 and L("#SLIST.items") == 2 and L("SLIST.items[2].target") == 3, (L("N"), L("#SLIST.items")))
L("function() NS.DeleteList(SLIST.id); NS.char.plans = {}; FlushTimers() end")()

print("Leaked globals")
allowed = {"MerchantFrame", "SubassemblyDB", "SubassemblyCharDB", "SubassemblyFrame", "SubassemblyCraftButton",
           "SubassemblyWindowCraftButton", "LibDBIcon10_Subassembly", "SubassemblyProfessionsButton", "SubassemblyAddRecipeButton", "SLASH_SUBASSEMBLY1", "SLASH_SUBASSEMBLY2",
           "Subassembly_OnAddonCompartmentClick", "Subassembly_Toggle", "BINDING_HEADER_SUBASSEMBLY",
           "BINDING_NAME_CLICK SubassemblyCraftButton:LeftButton", "BINDING_NAME_SUBASSEMBLY_TOGGLE",
           "SubassemblyCraftLogFrame", "BINDING_NAME_SUBASSEMBLY_CRAFTLOG", "Subassembly_ToggleCraftLog", "Subassembly"}
names = L("function() local t = {} for k in pairs(_G) do if type(k) == 'string' and (k:find('^Sub') or k:find('SUBASSEMBLY') or k:find('Subassembly')) then t[#t+1] = k end end return t end")()
extra = [n for n in names.values() if n not in allowed and not n.startswith("SubassemblyList")]
check("no unexpected globals", not extra, extra)

print("Title bar button steps past another add-on's (TSM)")
L("""function()
  local f, B = ProfessionsFrame, SubassemblyProfessionsButton
  -- geometry: our button's right edge follows its anchor offset (-2 = right next to Blizzard's)
  B.ClearAllPoints = function() end
  B.SetPoint = function(self, _, _, _, x) self._x = x end
  B.GetRight = function(self) return 502 + self._x end
  B.GetLeft = function(self) return self:GetRight() - 18 end
  B.GetTop = function() return 700 end
  B.GetBottom = function() return 682 end
  local function box(l, r, t, b) local o = CreateFrame("Button", nil, f)
    o.GetLeft = function() return l end; o.GetRight = function() return r end
    o.GetTop = function() return t end; o.GetBottom = function() return b end
    return o end
  TSMBUTTON = box(466, 498, 702, 680)  -- 32 wide, over where ours goes
  local panel = box(100, 520, 710, 300) -- a big panel under the title bar is not a button
  f.GetChildren = function() return B, TSMBUTTON, panel end
  f:Hide(); f:Show(); FlushTimers()
end""")()
check("moved left of the other button", L("SubassemblyProfessionsButton._x") == -38, L("SubassemblyProfessionsButton._x"))
check("clear of it, 2 px apart", L("TSMBUTTON:GetLeft()") - L("SubassemblyProfessionsButton:GetRight()") == 2)
L("function() TSMBUTTON:Hide(); ProfessionsFrame:Hide(); ProfessionsFrame:Show(); FlushTimers() end")()
check("back beside Blizzard's buttons when it's gone", L("SubassemblyProfessionsButton._x") == -2, L("SubassemblyProfessionsButton._x"))
# Frames the client pins to the world (nameplates, PingPin) are children of UIParent and can't be
# measured: each try logs a taint error. Nothing outside the profession window is looked at.
L("""function()
  MEASURED = nil
  local plate = CreateFrame("Button", "NamePlate2PlaterUnitFrame", UIParent)
  plate.unit = "nameplate1"
  local pin = CreateFrame("Frame", "PingPin", UIParent)
  for _, o in ipairs({ plate, pin }) do
    for _, k in ipairs({ "GetLeft", "GetRight", "GetTop", "GetBottom", "GetEffectiveScale" }) do
      o[k] = function(self) MEASURED = self:GetName() end
    end
  end
  local before = rawget(UIParent, "GetChildren")
  UIParent.GetChildren = function() return plate, pin end
  ProfessionsFrame:Hide(); ProfessionsFrame:Show(); FlushTimers()
  UIParent.GetChildren = before
end""")()
check("nameplates and ping markers aren't measured", L("MEASURED") is None, L("MEASURED"))

print()
for line in list(L("printed").values())[-8:]:
    print("   chat:", re.sub(r"\|c\w{8}|\|r", "", line))
print()
if failures:
    print(f"{failures} failure(s)"); sys.exit(1)
print("smoke passed")
