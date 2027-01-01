"""Offline tests for Subassembly's pure modules (Planner.lua, Gather.lua, Util.lua money formatting).

Runs on lupa's Lua (5.4+), not WoW's 5.1: -0 and integer/float formatting differ; check those in game.

Run: python3 tests/run.py   (needs `pip install lupa`)
Uses the real Gnomish Universal Remote tree and the user's Auctionator prices from 2026-11-26.
"""
import pathlib
import sys

from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent
lua = LuaRuntime(unpack_returned_tuples=True)

# Load a file the way WoW does: (addonName, ns) as varargs.
lua.execute("NS = {}")
loader = lua.eval("function(src, name) local f = assert(load(src, name)); return f('Subassembly', NS) end")
for name in ("Planner.lua", "Gather.lua"):
    loader((ROOT / name).read_text(), "@" + name)

# --- fixture: recipes (from SkillUpForever data, matches the in-game scan) and prices ---------
lua.execute(r"""
COPPER_BAR, TIN_BAR, BRONZE_BAR, GIZMO, GUR = 2840, 3576, 2841, 4375, 7506
COPPER_ORE, TIN_ORE, WOOL, OIL, TIGER, MALA = 2770, 2771, 2592, 814, 818, 774

R = {
  [2657] = { name="Smelt Copper", output=COPPER_BAR, yield=1, prof="mining", reagents={{COPPER_ORE,1}} },
  [3304] = { name="Smelt Tin", output=TIN_BAR, yield=1, prof="mining", reagents={{TIN_ORE,1}} },
  [2659] = { name="Smelt Bronze", output=BRONZE_BAR, yield=2, prof="mining", reagents={{COPPER_BAR,1},{TIN_BAR,1}} },
  [3942] = { name="Whirring Bronze Gizmo", output=GIZMO, yield=1, prof="eng", reagents={{BRONZE_BAR,2},{WOOL,1}} },
  [9269] = { name="Gnomish Universal Remote", output=GUR, yield=1, prof="eng",
             reagents={{BRONZE_BAR,6},{GIZMO,1},{OIL,2},{TIGER,1},{MALA,1}} },
}
BY_OUTPUT = {}
for id, r in pairs(R) do BY_OUTPUT[r.output] = BY_OUTPUT[r.output] or {}; table.insert(BY_OUTPUT[r.output], {recipeID=id, recipe=r, crafter="me"}) end

PRICES = { [COPPER_BAR]=160, [BRONZE_BAR]=195, [GIZMO]=487, [GUR]=9700,
           [COPPER_ORE]=150, [TIN_ORE]=120, [TIN_BAR]=140, [WOOL]=60, [OIL]=300, [TIGER]=250, [MALA]=200 }
CASTS = { [2657] = 3, [3304] = 3, [2659] = 3, [3942] = 5, [9269] = 10 }

function makeCtx(prices)
  prices = prices or PRICES
  return {
    recipesFor = function(id) return BY_OUTPUT[id] or {} end,
    buyUnit = function(id) local p = prices[id]; if p then return p, "AH" end end,
    sellUnit = function(id) local p = prices[id]; if p then return math.floor(p * 0.95) end end,
    castOf = function(id) return CASTS[id] end,
  }
end
""")

failures = 0
def check(label, cond, detail=""):
    global failures
    if cond:
        print("  ok  ", label)
    else:
        failures += 1
        print("  FAIL", label, detail)

P = lua.eval("NS.Planner")

print("Cost tree")
lua.execute("ctx = makeCtx(); plan = { itemID = GUR, qty = 1, overrides = {} }; root = NS.Planner.BuildTree(ctx, plan)")
root = lua.eval("root")
# Bronze bar: buy 195 vs make (160+140)/2 = 150 -> make. 6 bars = 3 smelts = 900 vs buy 1170.
bronze = lua.eval("(function() for _, c in ipairs(root.children) do if c.itemID == BRONZE_BAR then return c end end end)()")
check("bronze buy total 1170", bronze.buyTotal == 1170, bronze.buyTotal)
check("bronze make 810 (3 smelts; copper 450 + tin 360 from ore)", bronze.makeTotal == 810, bronze.makeTotal)
check("bronze auto = make", bronze.choice == "make", bronze.choice)
check("bronze saving 360", bronze.saving == 360, bronze.saving)
copper = lua.eval("(function() for _, c in ipairs(root.children) do if c.itemID == BRONZE_BAR then for _, g in ipairs(c.children) do if g.itemID == COPPER_BAR then return g end end end end end)()")
# copper bar: buy 160 x3 = 480; make = 3 ore x150 = 450 -> make saves 30
check("copper bar make via ore saves 30", copper.saving == 30 and copper.choice == "make", (copper.saving, copper.choice))
gizmo = lua.eval("(function() for _, c in ipairs(root.children) do if c.itemID == GIZMO then return c end end end)()")
# gizmo make: 2 bronze -> 1 smelt (yield 2) = 300 (copper 150 + tin 120 ore... ) let Lua decide; check it's <= buy
check("gizmo has make and buy", gizmo.canMake and gizmo.canBuy)
check("root is make", root.choice == "make")
check("root profit = revenue - cost", root.profit == root.revenue - root.cost, (root.revenue, root.cost, root.profit))
check("root revenue 9215", root.revenue == 9215, root.revenue)

print("Overrides")
lua.execute("plan2 = { itemID = GUR, qty = 1, overrides = { [COPPER_BAR] = 'buy' } }; root2 = NS.Planner.BuildTree(ctx, plan2)")
c2 = lua.eval("(function() for _, c in ipairs(root2.children) do if c.itemID == BRONZE_BAR then for _, g in ipairs(c.children) do if g.itemID == COPPER_BAR then return g end end end end end)()")
check("override buy copper respected", c2.choice == "buy" and c2.overridden, (c2.choice, c2.overridden))
check("root cost rises 40c (30 in bars branch + 10 in gizmo branch)", lua.eval("root2.cost - root.cost") == 40, lua.eval("root2.cost - root.cost"))

print("Leftovers (yield 2)")
lua.execute("plan3 = { itemID = BRONZE_BAR, qty = 3 }; root3 = NS.Planner.BuildTree(ctx, plan3)")
r3 = lua.eval("root3")
# 3 bars -> 2 smelts -> 4 bars, 1 spare credited at 195
check("2 crafts for 3 bars", r3.crafts == 2, r3.crafts)
check("leftover credit 195", lua.eval("root3.make.leftoverCredit") == 195, lua.eval("root3.make.leftoverCredit"))

print("Unpriced")
lua.execute("p = {}; for k, v in pairs(PRICES) do p[k] = v end; p[OIL] = nil; ctxU = makeCtx(p); rootU = NS.Planner.BuildTree(ctxU, { itemID = GUR, qty = 1 })")
check("missing oil price makes root incomplete", lua.eval("rootU.cost") is None)

print("Craft time")
# GUR 10s; bronze: 3 smelts (9) + copper 3 smelts (9) + tin 3 smelts (9) = 27;
# gizmo: 5 + bronze 1 smelt (3) + copper 3 + tin 3 = 14; oil/tiger/mala bought (0)
lua.execute("""
function child(node, id) for _, c in ipairs(node.children) do if c.itemID == id then return c end end end
rootT = NS.Planner.BuildTree(ctx, { itemID = GUR, qty = 1, overrides = {} })
""")
check("root craft time 51s", lua.eval("rootT.time") == 51, lua.eval("rootT.time"))
check("bronze branch 27s", lua.eval("child(rootT, BRONZE_BAR).time") == 27, lua.eval("child(rootT, BRONZE_BAR).time"))
check("gizmo branch 14s", lua.eval("child(rootT, GIZMO).time") == 14, lua.eval("child(rootT, GIZMO).time"))
check("bought oil takes no time", lua.eval("child(rootT, OIL).time") == 0)
check("oil can't be made: no make time", lua.eval("child(rootT, OIL).makeTime") is None)
check("bronze cast recorded", lua.eval("child(rootT, BRONZE_BAR).cast") == 3)
lua.execute("rootB = NS.Planner.BuildTree(ctx, { itemID = GUR, qty = 1, overrides = { [COPPER_BAR] = 'buy' } })")
check("bought copper: time 0", lua.eval("child(child(rootB, BRONZE_BAR), COPPER_BAR).time") == 0)
check("bought copper: make time still 9", lua.eval("child(child(rootB, BRONZE_BAR), COPPER_BAR).makeTime") == 9)
check("buying copper saves 12s (9 + 3)", lua.eval("rootB.time") == 39, lua.eval("rootB.time"))
lua.execute("""
CASTS_NO_TIN = {}; for k, v in pairs(CASTS) do CASTS_NO_TIN[k] = v end; CASTS_NO_TIN[3304] = nil
ctxN = makeCtx(); ctxN.castOf = function(id) return CASTS_NO_TIN[id] end
rootN = NS.Planner.BuildTree(ctxN, { itemID = GUR, qty = 1, overrides = {} })
rootN2 = NS.Planner.BuildTree(ctxN, { itemID = GUR, qty = 1, overrides = { [TIN_BAR] = 'buy' } })
""")
check("unknown tin cast: root time unknown", lua.eval("rootN.time") is None)
check("unknown tin cast: bronze time unknown", lua.eval("child(rootN, BRONZE_BAR).time") is None)
check("tin bought: root time known again (39)", lua.eval("rootN2.time") == 39, lua.eval("rootN2.time"))
lua.execute("ctxX = makeCtx(); ctxX.castOf = nil; rootX = NS.Planner.BuildTree(ctxX, { itemID = GUR, qty = 1 })")
check("no castOf: tree still builds, time unknown", lua.eval("rootX.cost") is not None and lua.eval("rootX.time") is None)

print("Gold per hour")
check("rate = copper * 3600 / seconds", lua.eval("NS.Planner.Rate(rootT.profit, rootT.time)") == lua.eval("rootT.profit * 3600 / 51"))
check("rate of unknown time is nil", lua.eval("NS.Planner.Rate(100, nil)") is None)
check("rate of zero time is nil", lua.eval("NS.Planner.Rate(100, 0)") is None)
check("rate of unknown gold is nil", lua.eval("NS.Planner.Rate(nil, 10)") is None)
check("plan without bronze making",
  lua.eval("NS.Planner.RateWithout(rootT, child(rootT, BRONZE_BAR))")
  == lua.eval("NS.Planner.Rate(rootT.profit - child(rootT, BRONZE_BAR).saving, rootT.time - 27)"))
check("no 'without' for the root", lua.eval("NS.Planner.RateWithout(rootT, rootT)") is None)
check("no 'without' for a bought part", lua.eval("NS.Planner.RateWithout(rootT, child(rootT, OIL))") is None)

print("Allocation")
lua.execute("""
pool = { [BRONZE_BAR] = { bags = 2, bank = 3 }, [OIL] = { bags = 0, bank = 0, alts = { { owner = 'Aurless Banker', n = 5 } } } }
alloc = NS.Planner.NewAllocation()
NS.Planner.Allocate(NS.Planner.BuildTree(ctx, { itemID = GUR, qty = 2 }), { itemID = GUR, qty = 2 }, pool, { useBank = true, useAlts = true }, alloc)
steps = NS.Planner.OrderedSteps(alloc)
shop = NS.Planner.ShoppingRows(alloc)
""")
# GUR x2 needs 12 bronze + 2 gizmo (each 2 bronze) = 16 bronze; have 2 bags + 3 bank = 5 -> make 11 -> 6 smelts (1 spare)
check("grab 3 bronze from bank", lua.eval("alloc.grab[BRONZE_BAR]") == 3, lua.eval("alloc.grab[BRONZE_BAR]"))
check("mail 4 oil from banker", lua.eval("alloc.mail['Aurless Banker']['me'][OIL]") == 4, lua.eval("alloc.mail['Aurless Banker'] and alloc.mail['Aurless Banker']['me']"))
check("GUR step 2 crafts", lua.eval("alloc.steps[9269].crafts") == 2)
check("gizmo step 2 crafts", lua.eval("alloc.steps[3942].crafts") == 2)
bronze_crafts = lua.eval("alloc.steps[2659] and alloc.steps[2659].crafts")
check("bronze smelts = 6 (11 bars, yield 2)", bronze_crafts == 6, bronze_crafts)
check("first step is a smelt (deepest)", lua.eval("steps[1].recipe.prof") == "mining", lua.eval("steps[1].recipe.name"))
check("last step is GUR", lua.eval("steps[#steps].recipeID") == 9269, lua.eval("steps[#steps].recipe.name"))
check("buys copper ore 6", lua.eval("alloc.buy[COPPER_ORE] and alloc.buy[COPPER_ORE].qty") == 6, lua.eval("alloc.buy[COPPER_ORE] and alloc.buy[COPPER_ORE].qty"))
check("buys tigerseye 2", lua.eval("alloc.buy[TIGER].qty") == 2)
check("no bronze bars on shopping list", lua.eval("alloc.buy[BRONZE_BAR]") is None)

print("Materials go to the step's crafter")
# The remote is made by an alt ("smith"); bars and gizmos by this character ("me").
lua.execute("""
ctxA = makeCtx()
ctxA.recipesFor = function(id)
  local list = {}
  for _, r in ipairs(BY_OUTPUT[id] or {}) do
    list[#list + 1] = { recipeID = r.recipeID, recipe = r.recipe, crafter = (id == GUR) and 'smith' or 'me' }
  end
  return list
end
poolA = { [OIL] = { bags = 0, bank = 0, alts = { { owner = 'smith', n = 2 } } },
          [TIGER] = { bags = 1, bank = 0, alts = {} },
          [MALA] = { bags = 0, bank = 0, alts = { { owner = 'banker', n = 1 } } } }
allocA = NS.Planner.NewAllocation()
NS.Planner.Allocate(NS.Planner.BuildTree(ctxA, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, poolA,
  { useBank = true, useAlts = true, me = 'me' }, allocA)
function moved(from, to, id) local f = allocA.mail[from]; local t = f and f[to]; return t and t[id] end
""")
check("oil the smith holds isn't mailed anywhere", lua.eval("moved('smith', 'me', OIL)") is None and lua.eval("allocA.buy[OIL]") is None)
check("tigerseye in my bags is sent to the smith", lua.eval("moved('me', 'smith', TIGER)") == 1)
check("bars I smelt are sent to the smith (6)", lua.eval("moved('me', 'smith', BRONZE_BAR)") == 6, lua.eval("moved('me', 'smith', BRONZE_BAR)"))
check("the gizmo I make is sent to the smith", lua.eval("moved('me', 'smith', GIZMO)") == 1)
check("the banker mails the mala straight to the smith", lua.eval("moved('banker', 'smith', MALA)") == 1 and lua.eval("moved('banker', 'me', MALA)") is None)
check("my own smelting materials stay with me", lua.eval("allocA.mail['me']['smith'][COPPER_BAR]") is None and lua.eval("allocA.mail['me']['smith'][COPPER_ORE]") is None)
check("nothing is mailed to me", lua.eval("(function() for from, byTo in pairs(allocA.mail) do if byTo['me'] then return true end end return false end)()") == False)
lua.execute("""
poolB = {}
allocB = NS.Planner.NewAllocation()
NS.Planner.Allocate(NS.Planner.BuildTree(ctxA, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, poolB,
  { useBank = true, useAlts = true, me = 'me' }, allocB)
""")
lua.execute("""
poolC = { [BRONZE_BAR] = { bags = 6, bank = 0, alts = {} } }
allocC = NS.Planner.NewAllocation()
NS.Planner.Allocate(NS.Planner.BuildTree(ctxA, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, poolC,
  { useBank = true, useAlts = true, me = 'me' }, allocC)
""")
# 6 bars in my bags; the smith needs 6, my own gizmo 2: the gizmo keeps 2, the smith gets 4 + 2 smelted
check("my own gizmo keeps 2 of my bars", lua.eval("allocC.keep[BRONZE_BAR]") == 2, lua.eval("allocC.keep[BRONZE_BAR]"))
check("the smith still gets 6 bars", lua.eval("allocC.mail['me']['smith'][BRONZE_BAR]") == 6, lua.eval("allocC.mail['me']['smith'][BRONZE_BAR]"))
check("one smelt (2 bars) makes up the difference", lua.eval("allocC.steps[2659].crafts") == 1, lua.eval("allocC.steps[2659].crafts"))
lua.execute("""
poolD = { [BRONZE_BAR] = { bags = 2, bank = 0, alts = {} } }
allocD = NS.Planner.NewAllocation()
local o = { useBank = true, useAlts = true, me = 'me', hold = true }
NS.Planner.Allocate(NS.Planner.BuildTree(ctxA, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, poolD, o, allocD)
NS.Planner.Allocate(NS.Planner.BuildTree(ctx, { itemID = GIZMO, qty = 1 }), { itemID = GIZMO, qty = 1 }, poolD, o, allocD)
NS.Planner.Settle(poolD, o, allocD)
""")
check("a later plan's own crafting is served before an earlier plan's alt",
  lua.eval("allocD.keep[BRONZE_BAR]") == 2 and lua.eval("allocD.mail['me']['smith'][BRONZE_BAR]") == 6,
  (lua.eval("allocD.keep[BRONZE_BAR]"), lua.eval("allocD.mail['me']['smith'][BRONZE_BAR]")))
# The smith holds the 6 bars its remote takes; my two gizmos (an earlier plan's, and the one the
# remote takes) need 2 each and I have none.
# The smith's bars stay for its remote: none come to me only for me to smelt more and send back.
lua.execute("""
poolP = { [BRONZE_BAR] = { bags = 0, bank = 0, alts = { { owner = 'smith', n = 6 } } } }
allocP = NS.Planner.NewAllocation()
local o = { useBank = true, useAlts = true, me = 'me', hold = true }
NS.Planner.Allocate(NS.Planner.BuildTree(ctx, { itemID = GIZMO, qty = 1 }), { itemID = GIZMO, qty = 1 }, poolP, o, allocP)
NS.Planner.Allocate(NS.Planner.BuildTree(ctxA, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, poolP, o, allocP)
NS.Planner.Settle(poolP, o, allocP)
function movedP(from, to, id) local f = allocP.mail[from]; local t = f and f[to]; return t and t[id] end
""")
check("no ping-pong: the smith's bars aren't mailed to me", lua.eval("movedP('smith', 'me', BRONZE_BAR)") is None,
      lua.eval("movedP('smith', 'me', BRONZE_BAR)"))
check("no ping-pong: none mailed back to the smith", lua.eval("movedP('me', 'smith', BRONZE_BAR)") is None,
      lua.eval("movedP('me', 'smith', BRONZE_BAR)"))
check("I smelt the 4 bars my gizmos take", lua.eval("allocP.steps[2659] and allocP.steps[2659].crafts") == 2,
      lua.eval("allocP.steps[2659] and allocP.steps[2659].crafts"))
# What an alt holds beyond its own needs still comes to me.
lua.execute("""
poolQ = { [BRONZE_BAR] = { bags = 0, bank = 0, alts = { { owner = 'smith', n = 8 } } } }
allocQ = NS.Planner.NewAllocation()
local o = { useBank = true, useAlts = true, me = 'me', hold = true }
NS.Planner.Allocate(NS.Planner.BuildTree(ctx, { itemID = GIZMO, qty = 1 }), { itemID = GIZMO, qty = 1 }, poolQ, o, allocQ)
NS.Planner.Allocate(NS.Planner.BuildTree(ctxA, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, poolQ, o, allocQ)
NS.Planner.Settle(poolQ, o, allocQ)
""")
check("the smith's 2 spare bars are mailed to me", lua.eval("allocQ.mail.smith and allocQ.mail.smith.me[BRONZE_BAR]") == 2)
check("...and one smelt makes the other gizmo's 2", lua.eval("allocQ.steps[2659] and allocQ.steps[2659].crafts") == 1,
      lua.eval("allocQ.steps[2659] and allocQ.steps[2659].crafts"))
check("...still nothing back to the smith", lua.eval("allocQ.mail.me and allocQ.mail.me.smith and allocQ.mail.me.smith[BRONZE_BAR]") is None)
lua.execute("""
local smelt = { recipeID = 1, recipe = { name = 'Smelt Mithril', prof = 'Mining', output = 3860, reagents = { {3858, 1} } }, depth = 2 }
local cyl = { recipeID = 2, recipe = { name = 'Inlaid Mithril Cylinder', prof = 'Blacksmithing', output = 9060, reagents = { {3860, 5} } }, depth = 2 }
local other = { recipeID = 3, recipe = { name = 'Anything', prof = 'Alchemy', output = 1, reagents = {} }, depth = 2 }
ORDERED = NS.Planner.OrderedSteps({ steps = { [1] = smelt, [2] = cyl, [3] = other } })
""")
check("a part's step comes before the step using it at the same depth",
  lua.eval("ORDERED[1].recipeID == 3 and ORDERED[2].recipeID == 1 and ORDERED[3].recipeID == 2"),
  [lua.eval("ORDERED[%d].recipe.name" % i) for i in (1, 2, 3)])
lua.execute("""
ctxV = makeCtx()
ctxV.recipesFor = ctxA.recipesFor
ctxV.buyUnit = function(id) local p = PRICES[id]; if p then return p, (id == OIL) and "vendor" or "AH" end end
allocV = NS.Planner.NewAllocation()
NS.Planner.Allocate(NS.Planner.BuildTree(ctxV, { itemID = GUR, qty = 1 }), { itemID = GUR, qty = 1 }, {},
  { useBank = true, useAlts = true, me = 'me' }, allocV)
""")
check("a vendor reagent for the smith's step: the smith buys it", lua.eval("allocV.altBuy.smith and allocV.altBuy.smith[OIL]") == 2)
check("...not on my shopping list or in the mail", lua.eval("allocV.buy[OIL]") is None and lua.eval("allocV.mail['me']['smith'][OIL]") is None)
check("what I buy for the smith's craft is sent on", lua.eval("allocB.mail['me']['smith'][OIL]") == 2 and lua.eval("allocB.buy[OIL].qty") == 2)

print("Made counter")
check("fully made plan returns nil", lua.eval("NS.Planner.BuildTree(ctx, { itemID = GUR, qty = 2, made = 2 })") is None)

print("Craft units")
lua.execute("ctx = makeCtx()")
check("bronze unit is its yield (2)", lua.eval("NS.Planner.CraftUnit(ctx, BRONZE_BAR, NS.Planner.BuildTree(ctx, { itemID = BRONZE_BAR, qty = 4 }))") == 2)
check("unit without a tree uses the recipe", lua.eval("NS.Planner.CraftUnit(ctx, BRONZE_BAR, nil)") == 2)
check("single-yield unit is 1", lua.eval("NS.Planner.CraftUnit(ctx, GUR, nil)") == 1)
check("no recipe -> unit 1", lua.eval("NS.Planner.CraftUnit(ctx, OIL, nil)") == 1)
lua.execute("BY_OUTPUT[99] = { { recipeID = 1, recipe = { yield = 1.5, reagents = {} } } }")
check("variable yield -> unit 1", lua.eval("NS.Planner.CraftUnit(ctx, 99, nil)") == 1)
check("300 at 200/craft rounds to 400", lua.eval("NS.Planner.RoundToCrafts(300, 200)") == 400)
check("500 at 200/craft rounds to 600", lua.eval("NS.Planner.RoundToCrafts(500, 200)") == 600)
check("400 at 200/craft stays 400", lua.eval("NS.Planner.RoundToCrafts(400, 200)") == 400)
check("1 at 200/craft is one craft", lua.eval("NS.Planner.RoundToCrafts(1, 200)") == 200)
check("unit 1 leaves qty alone", lua.eval("NS.Planner.RoundToCrafts(7, 1)") == 7)

print("Opportunities")
lua.execute("ops = NS.Planner.Opportunities(ctx, R)")
check("top opportunity is GUR", lua.eval("ops[1].itemID") == 7506, lua.eval("ops[1].recipe.name"))
check("GUR opp chain cost equals tree cost", lua.eval("ops[1].chainCost") == root.cost, (lua.eval("ops[1].chainCost"), root.cost))
check("GUR opp cost equals the tree's final-craft cost", lua.eval("ops[1].cost") == root.craftCost, (lua.eval("ops[1].cost"), root.craftCost))
check("tree: profit = final craft + parts", root.profit == root.craftProfit + root.partsProfit, (root.profit, root.craftProfit, root.partsProfit))

lua.execute("""
function opp(list, id) for _, r in ipairs(list) do if r.recipeID == id then return r end end end
opsT = NS.Planner.Opportunities(ctx, R)
ctxX2 = makeCtx(); ctxX2.castOf = nil
opsX = NS.Planner.Opportunities(ctxX2, R)
""")
check("GUR opp time is its own cast (parts bought)", lua.eval("opp(opsT, 9269).time") == 10, lua.eval("opp(opsT, 9269).time"))
check("GUR opp rate", lua.eval("opp(opsT, 9269).rate") == lua.eval("NS.Planner.Rate(opp(opsT, 9269).profit, 10)"))
check("GUR chain time matches the tree (51)", lua.eval("opp(opsT, 9269).chainTime") == 51, lua.eval("opp(opsT, 9269).chainTime"))
check("GUR chain rate", lua.eval("opp(opsT, 9269).chainRate") == lua.eval("NS.Planner.Rate(opp(opsT, 9269).chainProfit, 51)"))
check("bronze opp: 3s, chain 9s", lua.eval("opp(opsT, 2659).time") == 3 and lua.eval("opp(opsT, 2659).chainTime") == 9,
  (lua.eval("opp(opsT, 2659).time"), lua.eval("opp(opsT, 2659).chainTime")))
check("no castOf: opp still priced, no time", lua.eval("opp(opsX, 9269).profit") is not None
  and lua.eval("opp(opsX, 9269).time") is None and lua.eval("opp(opsX, 9269).rate") is None
  and lua.eval("opp(opsX, 9269).chainTime") is None)
check("UnitCost still one number", lua.eval("select('#', NS.Planner.UnitCost(ctx, BRONZE_BAR))") == 1)

lua.execute("""
local function without(...)
  local p = {}
  for k, v in pairs(PRICES) do p[k] = v end
  for _, k in ipairs({...}) do p[k] = nil end
  return p
end
opsU1 = NS.Planner.Opportunities(makeCtx(without(BRONZE_BAR)), R)
opsU2 = NS.Planner.Opportunities(makeCtx(without(BRONZE_BAR, COPPER_BAR, TIN_BAR)), R)
""")
check("unpriced bronze: GUR time adds the bars' smelt (copper and tin bars are cheaper smelted from ore, 10 + 6 x 4.5 = 37)", lua.eval("opp(opsU1, 9269).time") == 37, lua.eval("opp(opsU1, 9269).time"))
check("unpriced bronze, copper and tin bars: GUR time 10 + 6 x 4.5 = 37", lua.eval("opp(opsU2, 9269).time") == 37, lua.eval("opp(opsU2, 9269).time"))
check("unpriced bars: GUR rate uses that time", lua.eval("opp(opsU2, 9269).rate") is not None
  and lua.eval("opp(opsU2, 9269).rate") == lua.eval("NS.Planner.Rate(opp(opsU2, 9269).profit, 37)"))

print("Final craft at a loss (Salt Shaker case)")
# Shaker = 2 gizmos. Gizmos sell for 487 but cost ~360 to make, so the chain profits while the
# last step (2 x 487 = 974 of parts -> sells 855) loses 119.
lua.execute("""
SHAKER = 9001
RS = { [9002] = { name="Shaker", output=SHAKER, yield=1, prof="eng", reagents={{GIZMO,2}} } }
BY_OUTPUT[SHAKER] = { { recipeID=9002, recipe=RS[9002], crafter="me" } }
PS = {}; for k, v in pairs(PRICES) do PS[k] = v end; PS[SHAKER] = 900
ctxS = makeCtx(PS)
opsS = NS.Planner.Opportunities(ctxS, RS)
rootS = NS.Planner.BuildTree(ctxS, { itemID = SHAKER, qty = 1 })
""")
check("opportunity profit is the final craft's (-119)", lua.eval("opsS[1].profit") == 855 - 974, lua.eval("opsS[1].profit"))
check("chain profit still positive", lua.eval("opsS[1].chainProfit") > 0, lua.eval("opsS[1].chainProfit"))
check("tree total profit positive", lua.eval("rootS.profit") > 0, lua.eval("rootS.profit"))
check("tree final craft loses 119", lua.eval("rootS.craftProfit") == -119, lua.eval("rootS.craftProfit"))
check("tree parts profit makes up the rest", lua.eval("rootS.craftProfit + rootS.partsProfit") == lua.eval("rootS.profit"))
lua.execute("BY_OUTPUT[SHAKER] = nil")

print("Make choice sticks once you hold its materials (truesilver case)")
# Tin bars start on Make (ore 120 < bar 140). Buying the cheap ore raises the next ore quote to
# 200: on price alone the bar would flip to Buy and strand the ore you just bought.
lua.execute("""
planT = { itemID = BRONZE_BAR, qty = 2, overrides = {} }
rootT = NS.Planner.BuildTree(ctx, planT)
NS.Planner.RememberChoices(planT, rootT)
PT = {}; for k, v in pairs(PRICES) do PT[k] = v end; PT[TIN_ORE] = 200
ctxT = makeCtx(PT)
""")
check("tin bar starts on make", lua.eval("planT.auto[TIN_BAR]") == "make", lua.eval("planT.auto[TIN_BAR]"))
lua.execute("""
local function find(node, id)
  if node.itemID == id then return node end
  for _, c in ipairs(node.children or {}) do local f = find(c, id); if f then return f end end
end
FIND = find
rootNoOre = NS.Planner.BuildTree(ctxT, planT)
ctxT.held = function(id) return id == TIN_ORE and 1 or 0 end
rootOre = NS.Planner.BuildTree(ctxT, planT)
planFresh = { itemID = BRONZE_BAR, qty = 2, overrides = {} }
rootFresh = NS.Planner.BuildTree(ctxT, planFresh)
""")
check("without the ore, higher ore price flips it to buy", lua.eval("FIND(rootNoOre, TIN_BAR).choice") == "buy")
check("holding the ore keeps it on make", lua.eval("FIND(rootOre, TIN_BAR).choice") == "make")
check("kept node is marked held", lua.eval("FIND(rootOre, TIN_BAR).held") is True)
check("a plan that never chose make, holding all the ore, makes it", lua.eval("FIND(rootFresh, TIN_BAR).choice") == "make")
lua.execute("""
planBig = { itemID = BRONZE_BAR, qty = 8, overrides = {} }  -- 4 tin bars, 4 tin ore
ctxT.held = function(id) return id == TIN_ORE and 1 or 0 end
rootLittle = NS.Planner.BuildTree(ctxT, planBig)
ctxT.held = function(id) return id == TIN_ORE and 2 or 0 end
rootHalf = NS.Planner.BuildTree(ctxT, planBig)
ctxT.held = function(id) return id == TIN_ORE and 1 or 0 end
""")
check("a fresh plan holding under half the ore follows price", lua.eval("FIND(rootLittle, TIN_BAR).choice") == "buy")
check("a fresh plan holding half the ore makes it", lua.eval("FIND(rootHalf, TIN_BAR).choice") == "make"
      and lua.eval("FIND(rootHalf, TIN_BAR).held") is True)
lua.execute("""
poolT = { [TIN_ORE] = { bags = 1, bank = 0, alts = {} } }
allocT = NS.Planner.Allocate(rootOre, planT, poolT, { me = "me" }, NS.Planner.NewAllocation())
""")
check("held ore is used, no tin bar bought", lua.eval("allocT.buy[TIN_BAR] == nil and allocT.used[TIN_ORE] == 1"))
lua.execute("planT.overrides[TIN_BAR] = 'buy'; rootOv = NS.Planner.BuildTree(ctxT, planT)")
check("choosing Buy still wins", lua.eval("FIND(rootOv, TIN_BAR).choice") == "buy")

print("Near-tie choices don't flip on noise")
lua.execute("""
planN = { itemID = BRONZE_BAR, qty = 2, overrides = {} }
NS.Planner.RememberChoices(planN, NS.Planner.BuildTree(ctx, planN))  -- tin bar: make (120 vs 140)
PN = {}; for k, v in pairs(PRICES) do PN[k] = v end
PN[TIN_ORE] = 145                      -- making now 145 vs buying 140: 3.6% worse
rootN1 = NS.Planner.BuildTree(makeCtx(PN), planN)
PN[TIN_ORE] = 150                      -- 150 vs 140: 7% worse
rootN2 = NS.Planner.BuildTree(makeCtx(PN), planN)
PN[TIN_ORE] = 145
rootN3 = NS.Planner.BuildTree(makeCtx(PN), { itemID = BRONZE_BAR, qty = 2, overrides = {} })
""")
check("within 5%: stays on make", lua.eval("FIND(rootN1, TIN_BAR).choice") == "make")
check("marked steady", lua.eval("FIND(rootN1, TIN_BAR).steady") is True)
check("beyond 5%: switches to buy", lua.eval("FIND(rootN2, TIN_BAR).choice") == "buy")
check("a new plan just takes the cheaper", lua.eval("FIND(rootN3, TIN_BAR).choice") == "buy")

print("Master Chef (plans count crafts; 1.5 expected results is a forecast)")
lua.execute(r"""
FISH, MEAT, FEAST = 9001, 9002, 9003
RC = {
  [8001] = { name="Fried Fish", output=FISH, yield=1, prof="Cooking", reagents={{OIL,1}} },
  [8002] = { name="Feast", output=FEAST, yield=1, prof="Cooking", reagents={{FISH,3}} },
}
ctxC = {
  recipesFor = function(id)
    for rid, r in pairs(RC) do if r.output == id then return { { recipeID=rid, recipe=r, crafter="me", expectedYield=1.5 } } end end
    return {}
  end,
  buyUnit = function(id) local p = ({ [OIL]=300, [FISH]=1000 })[id]; if p then return p, "AH" end end,
  sellUnit = function(id) local p = ({ [FISH]=1000, [FEAST]=5000 })[id]; if p then return math.floor(p * 0.95) end end,
  yieldFor = function() return 1.5 end,
}
rootC = NS.Planner.BuildTree(ctxC, { itemID = FISH, qty = 30 })
rootF = NS.Planner.BuildTree(ctxC, { itemID = FEAST, qty = 2 })
poolC, allocC = {}, NS.Planner.NewAllocation()
NS.Planner.Allocate(rootF, { itemID = FEAST, qty = 2 }, poolC, { me = "me" }, allocC)
opsC = NS.Planner.Opportunities(ctxC, { [8001] = RC[8001] })
""")
check("30 fish = 30 crafts", lua.eval("rootC.crafts") == 30, lua.eval("rootC.crafts"))
check("oil for 30 crafts", lua.eval("rootC.children[1].qty") == 30)
check("bonus forecast: 15 extra, 45 expected", lua.eval("rootC.bonus") == 15 and lua.eval("rootC.expectedQty") == 45)
check("revenue on 45 expected", lua.eval("rootC.revenue") == 950 * 45, lua.eval("rootC.revenue"))
check("craft unit stays 1", lua.eval("NS.Planner.CraftUnit(ctxC, FISH, rootC)") == 1)
check("2 feasts: 2 crafts, 6 fish crafts (extras not planned on)", lua.eval("allocC.steps[8002].crafts") == 2 and lua.eval("allocC.steps[8001].crafts") == 6,
      (lua.eval("allocC.steps[8002].crafts"), lua.eval("allocC.steps[8001].crafts")))
check("opportunity sells 1.5 fish per craft", lua.eval("opsC[1].sell") == 1425, lua.eval("opsC[1].sell"))

print("Lists: restock math")
lua.execute("""
RL = NS.Planner.RestockLine
r1 = RL(40, 12, 1, 1, nil)
r2 = RL(40, 12, 1, 1.5, nil)
r3 = RL(4000, 2000, 200, 200, nil)
r4 = RL(4000, 2001, 200, 200, nil)
r5 = RL(40, 12, 1, 1, { qty = 30, made = 10 })
r6 = RL(40, 12, 1, 1, { qty = 40, made = 0 })
r7 = RL(20, 30, 1, 1, nil)
r8 = RL(40, 0, 1, 1.5, nil)
""")
check("28 short, 28 crafts", lua.eval("r1.short") == 28 and lua.eval("r1.add") == 28)
check("Master Chef: 28 short at 1.5 = 19 crafts", lua.eval("r2.crafts") == 19 and lua.eval("r2.add") == 19, lua.eval("r2.crafts"))
check("shells: 2000 short = 10 crafts of 200", lua.eval("r3.crafts") == 10 and lua.eval("r3.add") == 2000)
check("1999 short still 10 whole crafts", lua.eval("r4.crafts") == 10 and lua.eval("r4.add") == 2000)
check("existing plan with 20 left: raised by 8", lua.eval("r5.add") == 8, lua.eval("r5.add"))
check("existing plan already covers it: not raised", lua.eval("r6.add") == 0)
check("over target: nothing", lua.eval("r7.short") == 0 and lua.eval("r7.add") == 0)
check("full amount 40 at 1.5 = 27 crafts", lua.eval("r8.crafts") == 27)

print("Lists: profit")
lua.execute("""
-- the list's recipes only (GUR, bronze smelt and the loss-making shaker), from one context
LR = { [9269] = R[9269], [2659] = R[2659], [9002] = RS[9002] }
byR = NS.Planner.OpportunitiesByRecipe(ctxS, LR)
allS = {}; for id, r in pairs(R) do allS[id] = r end; allS[9002] = RS[9002]
full = NS.Planner.Opportunities(ctxS, allS)
-- rows as ListRows builds them: opp, unit (items per craft), line.add (items Restock adds)
LP = NS.Planner.ListProfit({
  { opp = byR[9269], unit = 1, line = { add = 3 } },   -- 3 crafts of GUR
  { opp = byR[2659], unit = 2, line = { add = 8 } },   -- 4 smelts of 2 bars
  { opp = byR[9002], unit = 1, line = { add = 2 } },   -- 2 shakers at a loss
  { opp = byR[9269], unit = 1, line = { add = 0 } },   -- covered: not counted
  { unit = 1, line = { add = 5 } },                    -- unpriced: not in the total
  { opp = byR[9269], unit = 1 },                       -- no recipe line: not counted
})
LP0 = NS.Planner.ListProfit({})
""")
for rid in (9269, 2659, 9002):
    same = all(lua.eval(f"byR[{rid}].{k}") == lua.eval(f"opp(full, {rid}).{k}")
               for k in ("cost", "sell", "profit", "margin", "rate", "chainProfit"))
    check(f"list figures for {rid} match Opportunities over every recipe", same)
check("only the list's recipes are ranked", lua.eval("byR[3304]") is None)
want = 3 * lua.eval("byR[9269].profit") + 4 * lua.eval("byR[2659].profit") + 2 * lua.eval("byR[9002].profit")
check("Restock total = profit per craft x crafts added", lua.eval("LP.total") == want, (lua.eval("LP.total"), want))
check("crafts counted: 3 + 4 + 2", lua.eval("LP.crafts") == 9, lua.eval("LP.crafts"))
check("one item loses money", lua.eval("LP.losing") == 1, lua.eval("LP.losing"))
check("one item unpriced, left out", lua.eval("LP.unpriced") == 1, lua.eval("LP.unpriced"))
check("nothing to restock: total 0, no crafts", lua.eval("LP0.total") == 0 and lua.eval("LP0.crafts") == 0)

print("Lists: Restock minimum")
lua.execute("""
PM = NS.Planner.ParseMinimum
function pm(text)
  local m, err = PM(text)
  if err then return "err" end
  if not m then return "none" end
  if m.margin then return "m" .. m.margin end
  return "p" .. m.profit
end
BM = NS.Planner.BelowMinimum
""")
for text, want in [
    ("", "none"), ("   ", "none"), (None, "none"),
    ("5g", "p50000"), ("5", "p50000"), ("1g 50s", "p15000"), ("1g50s", "p15000"),
    ("75s", "p7500"), ("30c", "p30"), ("2g 3s 4c", "p20304"), (" 5G ", "p50000"), ("1.5g", "p15000"),
    ("0", "p0"), ("15%", "m0.15"), ("15 %", "m0.15"), ("0%", "m0.0"),
    ("abc", "err"), ("5x", "err"), ("-5g", "err"), ("5g 5g", "err"), ("%", "err"), ("5%g", "err"),
]:
    got = lua.eval("pm")(text)
    check(f"parse {text!r} -> {want}", got == want or (want == "m0.0" and got in ("m0", "m0.0")), got)
lua.execute("""
win = { profit = 30000, margin = 0.25 }   -- 3g a craft at 25%
thin = { profit = 200, margin = 0.02 }    -- 2s at 2%
lose = { profit = -500, margin = -0.1 }
""")
def bm(opp, mn):
    return lua.eval(f"BM({opp}, {mn})")
check("no minimum: nothing skipped, not even losers or unpriced", bm("lose", "nil") is None and bm("nil", "nil") is None)
check("5g: 3g a craft is under", bm("win", "{ profit = 50000 }") == "profit")
check("2g: 3g a craft passes", bm("win", "{ profit = 20000 }") is None)
check("exactly the minimum passes", bm("win", "{ profit = 30000 }") is None)
check("0: a loser is skipped", bm("lose", "{ profit = 0 }") == "profit")
check("0: a thin winner passes", bm("thin", "{ profit = 0 }") is None)
check("15%: 2% margin is under", bm("thin", "{ margin = 0.15 }") == "margin")
check("15%: 25% passes", bm("win", "{ margin = 0.15 }") is None)
check("a minimum set: unpriced is skipped", bm("nil", "{ profit = 0 }") == "unpriced" and bm("{}", "{ margin = 0.1 }") == "unpriced")
check("free parts (no margin) pass a margin minimum", bm("{ profit = 100 }", "{ margin = 0.5 }") is None)
lua.execute("LPS = NS.Planner.ListProfit({ { opp = byR[9269], unit = 1, line = { add = 3 } }, { opp = byR[9002], unit = 1, line = { add = 2 }, skip = 'profit' } })")
check("a skipped item isn't in what Restock earns", lua.eval("LPS.crafts") == 3 and lua.eval("LPS.losing") == 0, (lua.eval("LPS.crafts"), lua.eval("LPS.losing")))

print("Gather: taking materials in craft order while they fit")
lua.execute(r"""
STONE, ORE, BAR, PART, SPANNER, ALTCLOTH = 7912, 2776, 3577, 4400, 6219, 2592
function gather(t)
  t.maxStack = t.maxStack or function(id) return id == SPANNER and 1 or 20 end
  t.bags, t.stacks = t.bags or {}, t.stacks or {}
  return NS.Gather.Plan(t)
end
SMELT = { name = "Smelt Gold", crafts = 40, perCraft = { [ORE] = 1 } }
CORE  = { name = "Gold Power Core", crafts = 5, perCraft = { [BAR] = 1, [PART] = 2 } }
-- everything fits
g1 = gather({ steps = { SMELT, CORE }, want = { [ORE] = 40, [PART] = 10 }, free = 10 })
-- room for the smelt's ore (2 slots) but not the core's parts: stop before the core
g2 = gather({ steps = { SMELT, CORE }, want = { [ORE] = 40, [PART] = 10 }, free = 4 })
-- 68 blasting powders at 2 stone each from the bank: 3 slots of room = 60 stone = 30 crafts
g3 = gather({ steps = { { name = "Powder", crafts = 68, perCraft = { [STONE] = 2 } } }, want = { [STONE] = 136 }, free = 5 })
-- mail attachments are whole: 25 needed from 20s takes two
g4 = gather({ steps = { { name = "S", crafts = 25, perCraft = { [ORE] = 1 } } }, want = { [ORE] = 40 }, free = 10,
  chunks = { [ORE] = { 20, 20 } } })
-- ...and when only one fits, whole crafts that one attachment covers
g4b = gather({ steps = { { name = "S", crafts = 25, perCraft = { [ORE] = 1 } } }, want = { [ORE] = 40 }, free = 3,
  chunks = { [ORE] = { 20, 20 } } })
-- topping up a stack you carry needs no new slot
g5 = gather({ steps = { { name = "S", crafts = 15, perCraft = { [ORE] = 1 } } }, want = { [ORE] = 10 }, free = 2,
  bags = { [ORE] = 5 }, stacks = { [ORE] = 1 } })
-- the reserve: 2 free slots take nothing new
g6 = gather({ steps = { SMELT }, want = { [ORE] = 40 }, free = 2 })
-- bags already cover the first step: on to the next
g7 = gather({ steps = { { name = "S", crafts = 10, perCraft = { [ORE] = 1 } }, CORE }, want = { [PART] = 10 }, free = 3,
  bags = { [ORE] = 10 }, stacks = { [ORE] = 1 } })
-- two steps share an item: the second only gets what the first leaves
g8 = gather({ steps = { { name = "A", crafts = 10, perCraft = { [ORE] = 1 } }, { name = "B", crafts = 10, perCraft = { [ORE] = 1 } } },
  want = { [ORE] = 15 }, free = 10, bags = { [ORE] = 5 }, stacks = { [ORE] = 1 } })
-- a tool, once
g9 = gather({ steps = { { name = "T", crafts = 3, perCraft = {}, fixed = { [SPANNER] = 1 } } }, want = { [SPANNER] = 1 }, free = 3 })
-- materials for alts come after your own steps, while they fit
g10 = gather({ steps = { SMELT }, want = { [ORE] = 40, [ALTCLOTH] = 30 }, free = 5 })
""")
g = lambda name, expr: lua.eval(name + "." + expr)
check("everything fits: all taken", g("g1", "take[ORE]") == 40 and g("g1", "take[PART]") == 10 and not g("g1", "left"))
check("everything fits: 2 steps covered", g("g1", "steps") == 2)
check("deepest step's ore first", g("g2", "take[ORE]") == 40, g("g2", "take[ORE]"))
check("core's parts wait in the source", g("g2", "take[PART]") is None and g("g2", "left"))
check("stopped at the core", g("g2", "stoppedAt") == "Gold Power Core", g("g2", "stoppedAt"))
check("whole crafts that fit: 60 stone for 30 powders", g("g3", "take[STONE]") == 60 and g("g3", "partial") == "Powder", g("g3", "take[STONE]"))
check("whole attachments: 25 needed takes 40", g("g4", "take[ORE]") == 40, g("g4", "take[ORE]"))
check("one attachment's room takes one", g("g4b", "take[ORE]") == 20 and g("g4b", "partial") == "S", g("g4b", "take[ORE]"))
check("topping up a stack needs no slot", g("g5", "take[ORE]") == 10, g("g5", "take[ORE]"))
check("reserve: 2 free slots take nothing", lua.eval("next(g6.take)") is None and g("g6", "left"))
check("bags cover a step: next step's parts taken", g("g7", "take[PART]") == 10 and g("g7", "take[ORE]") is None)
check("shared item: 15 more for 20 needed with 5 held", g("g8", "take[ORE]") == 15, g("g8", "take[ORE]"))
check("a tool is taken once", g("g9", "take[SPANNER]") == 1)
check("alt materials after your steps, while they fit", g("g10", "take[ORE]") == 40 and g("g10", "take[ALTCLOTH]") == 20 and g("g10", "left"),
  (g("g10", "take[ORE]"), g("g10", "take[ALTCLOTH]")))
check("stop note names where it stopped", "from Gold Power Core on" in lua.eval('NS.Gather.StopNote(g2, "in the mail")'))
check("no note when nothing's left", lua.eval('NS.Gather.StopNote(g1, "in the mail")') is None)

print("Make cost")
mk = lua.eval("function(ctx, id) local e, r = NS.Planner.MakeCost(ctx, id); return e, r end")
each, rid = mk(lua.eval("makeCtx()"), lua.eval("BRONZE_BAR"))
check("bronze make cost 135 each (270 per craft / 2)", each == 135 and rid == 2659, (each, rid))
lua.execute("pc = {}; for k, v in pairs(PRICES) do pc[k] = v end; pc[BRONZE_BAR] = 100; ctxCheap = makeCtx(pc)")
check("buying cheaper: UnitCost picks buy", lua.eval("NS.Planner.UnitCost(ctxCheap, BRONZE_BAR)") == 100)
each, _ = mk(lua.eval("ctxCheap"), lua.eval("BRONZE_BAR"))
check("buying cheaper: MakeCost still makes", each == 135, each)
check("no recipe: nil", mk(lua.eval("makeCtx()"), lua.eval("WOOL"))[0] is None)
lua.execute("pn = {}; for k, v in pairs(PRICES) do pn[k] = v end; pn[COPPER_BAR] = nil; pn[COPPER_ORE] = nil; ctxNo = makeCtx(pn)")
check("unpriceable reagent on the only recipe: nil", mk(lua.eval("ctxNo"), lua.eval("BRONZE_BAR"))[0] is None)
lua.execute("opp = {}; for _, row in ipairs(NS.Planner.Opportunities(makeCtx(), R)) do opp[row.recipeID] = row end")
check("opportunity rows carry yield", lua.eval("opp[2659].yield") == 2, lua.eval("opp[2659].yield"))
each, _ = mk(lua.eval("makeCtx()"), lua.eval("GUR"))
chain = lua.eval("opp[9269].chainCost / opp[9269].yield")
check("MakeCost agrees with Opportunities' chain cost", abs(each - chain) <= 1, (each, chain))

print()
if failures:
    print(f"{failures} failure(s)")
    sys.exit(1)
print("all passed")
