# Craft time and gold per hour Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers-extended-cc:subagent-driven-development (recommended) or superpowers-extended-cc:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Show the craft time each Make/Buy choice costs and the gold per hour of a plan, each part, and each Opportunities recipe.

**Architecture:** `Recipes.lua` reads each recipe's cast time from the spell API (`ns.CastSeconds`). `Prices.lua` hands it to the pure planner as `ctx.castOf`. `Planner.lua` adds `time` / `makeTime` to every tree node and `time` / `rate` to Opportunities rows, plus `Planner.Rate` / `Planner.RateWithout`. The UI (`UI.lua`, `UITabs.lua`) only formats these fields, using `ns.Duration` / `ns.GoldPerHour` from `Util.lua`.

**Tech Stack:** Lua 5.1 (WoW: Forever add-on API), offline tests in Python with `lupa` (`tests/run.py` for pure modules, `tests/smoke.py` for every file against a mock client).

**Spec:** `docs/superpowers/specs/2026-12-12-craft-time-gold-per-hour-design.md`

## Global Constraints

- **Unknown time is `nil`, never 0.** Any time that depends on a missing cast time is `nil`, and every rate built from it is `nil`. The UI shows `?` for it. A bought node's `time` is `0` (buying takes no craft time), and that 0 is a real value, not a stand-in for "unknown".
- **`Planner.lua` stays pure.** No WoW API calls. Everything comes in through `ctx`.
- **Rates are in copper per hour**: `Planner.Rate(copper, seconds) = copper * 3600 / seconds`, and `nil` when either input is `nil` or seconds ≤ 0.
- **Time follows the cost tree** for the plan's remaining quantity, never the allocation or queue.
- **Text formats**: `ns.Duration` gives `m:ss` under an hour and `h:mm:ss` from an hour up (`0:25`, `5:10`, `1:02:30`). `ns.GoldPerHour` gives whole gold, e.g. `487 g/hr`. Unknown values show as a grey `?`.
- **Layout**: `WIDTH` is 464. The Tree's Time column is 38 px, with a 6 px gap on each side. The plans menu's time text is 56 px. The Opportunities rate column is 50 px.
- **No em dashes** in user-facing strings, comments or docs (project style).
- Run both test files after every task: `python3 tests/run.py && python3 tests/smoke.py`. Each must end with `all passed` / `smoke passed`.

**User decisions (already made):**
- Time = cast time only (crafts × the recipe's cast time). No AH trips, window switches or key-press pace.
- Cast time source: spell API only. Never measured from real casts, never saved.
- Cooldown recipes are treated like any other craft (no detection, no exclusion).
- Tree: option A. One Time column; each part's gold/hr only in its tooltip; bought parts show a grey `(+m:ss)`.
- Window widens to 464 px to make room.
- The plan's gold/hr goes in the Profit tile's corner text (tile option 1). "Last craft loses" takes precedence.
- The plans menu shows time left per plan, and the sum on "All plans".
- Opportunities gets a gold/hr column and a "Gold/hr" sort chip.
- "Time left" uses the tree's time, not the queue's remaining crafts.

**Refinements made while planning (follow-ups to the spec; the spec is updated in Task 7):**
1. "Time unknown" is `time == nil`, not a separate `timeIncomplete` flag.
2. The Opportunities Profit column counts parts at market price (bought). The matching time is therefore the recipe's own cast, and that drives the g/hr column. The "making the parts too" line in the tooltip gets its own time and rate.
3. Cast-time misses aren't cached, so a spell whose info loads late still gets a time later.
4. The Profit tile's corner showed the margin until now. The margin moves into a new tooltip on that tile.
5. The Opportunities column reads `487g/h`, because that list has no column headers and `487 g/hr` doesn't fit in 50 px.

---

### Task 0: Probe cast times on the Forever client

**Goal:** Confirm in game that `C_Spell.GetSpellInfo(id).castTime` or `GetSpellInfo(id)`'s 4th return gives a cast time in milliseconds for profession recipes.

> **USER-ORDERED GATE — NON-SKIPPABLE.** This task was requested by the user in the current conversation. It MUST NOT be closed by walking around it, by declaring it "verified inline", or by substituting a cheaper check. Close only after every item in `acceptanceCriteria` has been re-validated independently, with output captured.

**Files:**
- Create (temporary, outside the repo): `/mnt/e/World of Warcraft/_forever_/Interface/AddOns/SubProbe/SubProbe.toc`
- Create (temporary): `/mnt/e/World of Warcraft/_forever_/Interface/AddOns/SubProbe/SubProbe.lua`
- Read: `/mnt/e/World of Warcraft/_forever_/WTF/Account/DIRTBALL/SavedVariables/SubProbe.lua`

**Acceptance Criteria:**
- [ ] `SubProbeDB` in the SavedVariables file has an entry for each probed recipe ID
- [ ] At least one of `cspell` / `legacy` is a number > 0 for Smelt Copper (2657), and is the same kind of value for the other recipes the character knows
- [ ] The probe addon folder is deleted afterwards
- [ ] If neither API gives a number: STOP, report to the user, and don't start Task 1

**Verify:** `grep -A6 "\[2657\]" "/mnt/e/World of Warcraft/_forever_/WTF/Account/DIRTBALL/SavedVariables/SubProbe.lua"` → shows `cspell = <number>` or `legacy = <number>`

**Steps:**

- [ ] **Step 1: Write the probe addon**

`SubProbe.toc`:
```
## Interface: 16001
## Title: SubProbe
## SavedVariables: SubProbeDB
SubProbe.lua
```

`SubProbe.lua`:
```lua
-- Throwaway: logs what the client says about recipe cast times. Delete after use.
local IDS = { 2657, 3304, 2659, 3942, 9269, 2538, 2540 } -- smelts, engineering, cooking
SLASH_SUBPROBE1 = "/subprobe"
SlashCmdList.SUBPROBE = function()
  SubProbeDB = {}
  for _, id in ipairs(IDS) do
    local e = {}
    if C_Spell and C_Spell.GetSpellInfo then
      local ok, info = pcall(C_Spell.GetSpellInfo, id)
      e.cspellOk = ok
      if ok and type(info) == "table" then
        e.cspell = info.castTime
        e.name = info.name
        e.cspellType = type(info.castTime)
      end
    end
    if GetSpellInfo then
      local ok, name, _, _, castTime = pcall(GetSpellInfo, id)
      e.legacyOk = ok
      if ok then e.legacy = castTime; e.legacyName = name end
    end
    e.secret = issecretvalue and e.cspell ~= nil and issecretvalue(e.cspell) or false
    SubProbeDB[id] = e
  end
  print("SubProbe: logged " .. #IDS .. " spells. /reload to save.")
end
```

- [ ] **Step 2: Ask the user to run it**

Ask the user to log in on the crafting character, type `/subprobe`, then `/reload`.

- [ ] **Step 3: Read the result**

Run: `cat "/mnt/e/World of Warcraft/_forever_/WTF/Account/DIRTBALL/SavedVariables/SubProbe.lua"`
Expected: `castTime` values in milliseconds (a smelt's cast is a few thousand ms). Note which API returned it, and whether any value was secret.

- [ ] **Step 4: Remove the probe**

Run: `rm -r "/mnt/e/World of Warcraft/_forever_/Interface/AddOns/SubProbe"`

- [ ] **Step 5: Record the finding**

Update the existing memory `/home/jwilliams/.claude/projects/-home-jwilliams-projects-Subassembly/memory/wow-forever-client-quirks.md` with one line: which call returns cast time on Forever, in ms, and whether it's secret. No commit (nothing in the repo changed).

```json:metadata
{"files": [], "verifyCommand": "grep -A6 \"\\[2657\\]\" \"/mnt/e/World of Warcraft/_forever_/WTF/Account/DIRTBALL/SavedVariables/SubProbe.lua\"", "acceptanceCriteria": ["SubProbeDB has an entry per probed recipe ID", "cspell or legacy is a number > 0 for 2657", "probe addon folder deleted", "if no API returns a number: stop and report, Task 1 not started"], "modelTier": "standard", "userGate": true, "tags": ["user-gate"], "gateScope": "before-implementation", "failurePolicy": "stop-and-report"}
```

---

### Task 1: Cast seconds, duration and rate formatting, context hookup

**Goal:** `ns.CastSeconds(recipeID)` reads the spell API, `ns.Duration` / `ns.GoldPerHour` format time and rate, and the planner context carries `castOf`.

**Files:**
- Modify: `Util.lua` (after `ns.SignedMoney`, ~line 40)
- Modify: `Recipes.lua` (after `spellName`, ~line 418)
- Modify: `Prices.lua:285-292` (`ns.PlannerContext`)
- Test: `tests/smoke.py` (mock + new checks)

**Acceptance Criteria:**
- [ ] `NS.CastSeconds(2659) == 3` with the mock spell API, and `NS.CastSeconds(12345)` is `nil`
- [ ] `NS.Duration` gives `0:00`, `0:59`, `1:00`, `59:59`, `1:00:00` for 0, 59, 60, 3599, 3600; `NS.Duration(nil, true) == "?"`
- [ ] `NS.GoldPerHour(4870000, true) == "487 g/hr"`, `NS.GoldPerHour(4870000, true, true) == "487g/h"`, `NS.GoldPerHour(nil, true) == "? g/hr"`
- [ ] `NS.PlannerContext().castOf(9269) == 10`
- [ ] Both test files pass

**Verify:** `python3 tests/smoke.py && python3 tests/run.py` → ends with `smoke passed` and `all passed`

**Steps:**

- [ ] **Step 1: Add the mock spell API and the failing checks to `tests/smoke.py`**

In the `MOCK` string, right after the `RECIPES = { ... }` table (~line 186), add:
```lua
CASTS_MS = { [9269] = 10000, [3942] = 5000, [2657] = 3000, [3304] = 3000, [2659] = 3000 }
C_Spell = { GetSpellInfo = function(id) local ms = CASTS_MS[id]; if ms then return { castTime = ms } end end }
```
(`Recipes.lua`'s `spellName` checks for `C_Spell.GetSpellName` before using it, so this table doesn't change recipe names.)

Right after the `print("Plan 2 remotes")` block's checks (before `print("Window")`), add:
```python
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
check("unknown gold per hour", L("NS.GoldPerHour(nil, true)") == "? g/hr")
```

- [ ] **Step 2: Run it to see it fail**

Run: `python3 tests/smoke.py`
Expected: FAIL / Lua error on `NS.CastSeconds` (attempt to call a nil value).

- [ ] **Step 3: Add the formatters to `Util.lua`** (after `ns.SignedMoney`)

```lua
-- Seconds as a clock: 25 -> "0:25", 310 -> "5:10", 3725 -> "1:02:05". nil -> "?" (grey unless
-- plainText).
function ns.Duration(sec, plainText)
  if sec == nil then return plainText and "?" or "|cff888888?|r" end
  sec = math.floor(sec + 0.5)
  local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
  if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
  return ("%d:%02d"):format(m, s)
end

-- Copper per hour as whole gold: "487 g/hr" (short: "487g/h"), gold coloured, red when
-- negative. nil -> "? g/hr".
function ns.GoldPerHour(copperPerHour, plainText, short)
  local unit = short and "g/h" or " g/hr"
  if copperPerHour == nil then return (plainText and "?" or "|cff888888?|r") .. unit end
  local g = copperPerHour >= 0 and math.floor(copperPerHour / 10000 + 0.5) or -math.floor(-copperPerHour / 10000 + 0.5)
  local text = g .. unit
  if plainText then return text end
  return (g < 0 and "|cffff5050" or "|cffffd100") .. text .. "|r"
end
```

- [ ] **Step 4: Add `ns.CastSeconds` to `Recipes.lua`** (right after `local function spellName(id) ... end`)

```lua
-- A recipe's cast time in seconds, from the spell API, or nil when the client doesn't give one.
-- Known times are cached for the session; misses aren't, so late-loading spell info still counts.
-- Nothing is saved.
local castCache = {}
function ns.CastSeconds(recipeID)
  if not recipeID then return nil end
  local c = castCache[recipeID]
  if c then return c end
  local ms
  if C_Spell and C_Spell.GetSpellInfo then
    local info = C_Spell.GetSpellInfo(recipeID)
    ms = type(info) == "table" and ns.plain(info.castTime) or nil
  elseif GetSpellInfo then
    ms = ns.plain((select(4, GetSpellInfo(recipeID))))
  end
  if type(ms) ~= "number" or ms < 0 then return nil end
  castCache[recipeID] = ms / 1000
  return ms / 1000
end
```

If Task 0 found that only `GetSpellInfo` works on Forever (for example, `C_Spell.GetSpellInfo` exists but returns no `castTime`), change the condition so `GetSpellInfo` is also tried when the `C_Spell` path gives no number: replace `elseif GetSpellInfo then` with `end; if ms == nil and GetSpellInfo then`.

- [ ] **Step 5: Hand it to the planner in `Prices.lua`**

```lua
function ns.PlannerContext()
  return {
    recipesFor = ns.RecipesFor,
    yieldFor = function(recipeID, recipe) return ns.ExpectedYield(recipe, ns.CrafterFor(recipeID)) end,
    buyUnit = ns.BuyUnit,
    sellUnit = ns.SellUnit,
    castOf = ns.CastSeconds,
  }
end
```

Also add a line to the `ctx = {` comment block at the top of `Planner.lua`:
```lua
--   castOf(recipeID)         -> seconds one craft takes, or nil when unknown (optional)
```

- [ ] **Step 6: Run the tests**

Run: `python3 tests/smoke.py && python3 tests/run.py`
Expected: `smoke passed`, then `all passed`.

- [ ] **Step 7: Commit**

```bash
git add Util.lua Recipes.lua Prices.lua Planner.lua tests/smoke.py
git commit -m "Craft time: cast seconds from the spell API, duration and g/hr text"
```

```json:metadata
{"files": ["Util.lua", "Recipes.lua", "Prices.lua", "Planner.lua", "tests/smoke.py"], "verifyCommand": "python3 tests/smoke.py && python3 tests/run.py", "acceptanceCriteria": ["NS.CastSeconds(2659) == 3 and NS.CastSeconds(12345) is nil", "NS.Duration edges 0:00 0:59 1:00 59:59 1:00:00, nil -> ?", "NS.GoldPerHour 487 g/hr, short 487g/h, nil -> ? g/hr", "NS.PlannerContext().castOf(9269) == 10", "both test files pass"], "modelTier": "mechanical"}
```

---

### Task 2: Planner tree time and rates

**Goal:** Every tree node gets `cast`, `makeTime` and `time`. `Planner.Rate` and `Planner.RateWithout` turn them into gold per hour.

**Files:**
- Modify: `Planner.lua:43-140` (`buildNode`), plus new functions after `Planner.BuildTree`
- Test: `tests/run.py` (fixture + new section after "Unpriced", ~line 95)

**Acceptance Criteria:**
- [ ] GUR ×1 with casts {GUR 10, gizmo 5, smelts 3}: `root.time == 51`, bronze `time == 27`, gizmo `time == 14`
- [ ] Copper Bar overridden to Buy: copper `time == 0`, copper `makeTime == 9`, `root.time == 39`
- [ ] With Smelt Tin's cast missing: `root.time` is nil. With Tin Bar overridden to Buy as well: `root.time == 39`
- [ ] A buy-only node (Flask of Oil): `time == 0`, `makeTime` nil
- [ ] `Planner.Rate(profit, 51) == profit * 3600 / 51`; `Rate(x, nil)` and `Rate(x, 0)` are nil
- [ ] `Planner.RateWithout(root, bronze) == Rate(root.profit - bronze.saving, root.time - bronze.time)`; nil for the root and for bought nodes
- [ ] Without `castOf` in ctx, nothing breaks and `root.time` is nil
- [ ] Both test files pass

**Verify:** `python3 tests/run.py && python3 tests/smoke.py` → `all passed`, `smoke passed`

**Steps:**

- [ ] **Step 1: Add casts to the fixture and write the failing tests**

In `tests/run.py`, in the fixture block, after the `PRICES = { ... }` line add:
```lua
CASTS = { [2657] = 3, [3304] = 3, [2659] = 3, [3942] = 5, [9269] = 10 }
```
and in `makeCtx`'s returned table add:
```lua
    castOf = function(id) return CASTS[id] end,
```

After the `print("Unpriced")` checks, add:
```python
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
```

- [ ] **Step 2: Run to see it fail**

Run: `python3 tests/run.py`
Expected: FAIL on "root craft time 51s" (`rootT.time` is nil).

- [ ] **Step 3: Compute time in `buildNode`**

In the option loop, replace
```lua
      local total, complete = 0, true
      for _, reagent in ipairs(recipe.reagents) do
        local child = buildNode(ctx, reagent[1], reagent[2] * crafts, overrides, ancestors, depth + 1, false, pins)
        option.children[#option.children + 1] = child
        if child.cost == nil then complete = false else total = total + child.cost end
      end
```
with
```lua
      local total, complete = 0, true
      local partsTime = 0 -- nil once a part's time is unknown
      for _, reagent in ipairs(recipe.reagents) do
        local child = buildNode(ctx, reagent[1], reagent[2] * crafts, overrides, ancestors, depth + 1, false, pins)
        option.children[#option.children + 1] = child
        if child.cost == nil then complete = false else total = total + child.cost end
        if partsTime and child.time then partsTime = partsTime + child.time else partsTime = nil end
      end
      -- craft time: this recipe's casts plus the parts made for it (bought parts take none)
      local cast = ctx.castOf and ctx.castOf(r.recipeID)
      option.cast = cast
      option.time = (cast and partsTime) and (crafts * cast + partsTime) or nil
```

After `node.makeTotal = best and best.makeTotal`, add:
```lua
  node.makeTime = best and best.time
  node.cast = best and best.cast
```

After `if choice == "make" then node.cost = node.makeTotal else node.cost = node.buyTotal end`, add:
```lua
  -- craft time this choice takes: nil when a cast time is unknown, 0 when bought
  if choice == "make" then node.time = node.makeTime else node.time = 0 end
```

- [ ] **Step 4: Add the rate helpers** (after `Planner.BuildTree`, before `Planner.RememberChoices`)

```lua
-- Copper per hour for `copper` earned over `seconds` of crafting. nil when either is unknown
-- or there's no crafting time.
function Planner.Rate(copper, seconds)
  if copper == nil or seconds == nil or seconds <= 0 then return nil end
  return copper * 3600 / seconds
end

-- The plan's rate if this part were bought instead of made: its saving comes off the profit and
-- its craft time off the plan's. nil for the root, bought parts and unknowns.
function Planner.RateWithout(root, node)
  if not root or node.isRoot or node.choice ~= "make" then return nil end
  if root.profit == nil or node.saving == nil or root.time == nil or node.time == nil then return nil end
  return Planner.Rate(root.profit - node.saving, root.time - node.time)
end
```

- [ ] **Step 5: Run the tests**

Run: `python3 tests/run.py && python3 tests/smoke.py`
Expected: `all passed`, `smoke passed`. If 51 / 27 / 14 differ, check by hand which parts the fixture's prices choose to make before changing code. The cost checks above ("bronze make 810 (3 smelts; copper 450 + tin 360 from ore)") already pin down that copper and tin bars are smelted from ore.

- [ ] **Step 6: Commit**

```bash
git add Planner.lua tests/run.py
git commit -m "Planner: craft time per node, gold per hour helpers"
```

```json:metadata
{"files": ["Planner.lua", "tests/run.py"], "verifyCommand": "python3 tests/run.py && python3 tests/smoke.py", "acceptanceCriteria": ["root.time == 51, bronze 27, gizmo 14", "copper bought: time 0, makeTime 9, root 39", "missing tin cast: root time nil; tin bought too: 39", "buy-only node time 0, makeTime nil", "Planner.Rate formula and nil cases", "Planner.RateWithout matches formula; nil for root and bought", "no castOf: tree builds, time nil", "both test files pass"], "modelTier": "standard"}
```

---

### Task 3: Opportunities time and rate

**Goal:** Each Opportunities row gets `time` (its own cast, matching the Profit column's parts-at-market mix), `rate`, `chainTime` and `chainRate`.

**Files:**
- Modify: `Planner.lua` (`unitCost`, `Planner.UnitCost`, `Planner.Opportunities`, ~lines 480-545)
- Test: `tests/run.py` ("Opportunities" section, ~line 199)

**Acceptance Criteria:**
- [ ] GUR row: `time == 10`, `rate == Rate(profit, 10)`, `chainTime == 51` (the same as the tree), `chainRate == Rate(chainProfit, 51)`
- [ ] Smelt Bronze row: `time == 3`, `chainTime == 9`
- [ ] Without `castOf`: rows still have cost and profit; `time`, `rate`, `chainTime` are nil
- [ ] `Planner.UnitCost` still returns a single number (existing tests unchanged)
- [ ] Both test files pass

**Verify:** `python3 tests/run.py && python3 tests/smoke.py` → `all passed`, `smoke passed`

**Steps:**

- [ ] **Step 1: Write the failing tests** (append to the "Opportunities" section, after the existing GUR checks around line 204)

```python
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
```

Why 9 for bronze's chain: one smelt of bronze (3s) makes 2 bars from 1 copper bar and 1 tin bar, and each of those is smelted from ore (3s each) because that's cheaper.

- [ ] **Step 2: Run to see it fail**

Run: `python3 tests/run.py`
Expected: FAIL on "GUR opp time is its own cast".

- [ ] **Step 3: Return time from `unitCost`**

Replace the whole `unitCost` function and the `Planner.UnitCost` line with:
```lua
-- Cheapest cost per unit of itemID (memoised): min(buy, make per unit), and the craft time per
-- unit that choice takes (0 when bought, nil when a cast time is unknown). nil when unpriced.
local function unitCost(ctx, itemID, memo, visiting)
  local m = memo[itemID]
  if m ~= nil then
    if m then return m[1], m[2] end
    return nil
  end
  if visiting[itemID] then return nil end
  visiting[itemID] = true
  local best = ctx.buyUnit(itemID, 1)
  local bestTime = best and 0 or nil
  for _, r in ipairs(ctx.recipesFor(itemID) or {}) do
    local total, time, ok = 0, 0, true
    for _, reagent in ipairs(r.recipe.reagents) do
      local c, t = unitCost(ctx, reagent[1], memo, visiting)
      if not c then ok = false break end
      total = total + c * reagent[2]
      if time and t then time = time + t * reagent[2] else time = nil end
    end
    if ok then
      local per = total / expectedOf(r)
      if not best or per < best then
        best = per
        local cast = ctx.castOf and ctx.castOf(r.recipeID)
        bestTime = (cast and time) and (cast + time) / expectedOf(r) or nil
      end
    end
  end
  visiting[itemID] = nil
  memo[itemID] = best and { best, bestTime } or false
  return best, bestTime
end
Planner.UnitCost = function(ctx, itemID) return (unitCost(ctx, itemID, {}, {})) end
```

- [ ] **Step 4: Add time to the rows in `Planner.Opportunities`**

Replace the loop body's reagent loop and row construction:
```lua
      local total, chain, ok = 0, 0, true
      local chainParts = 0 -- craft time of the parts cheaper to make; nil when unknown
      for _, reagent in ipairs(recipe.reagents) do
        local c, t = unitCost(ctx, reagent[1], memo, { [recipe.output] = true })
        if not c then ok = false break end
        total = total + (ctx.buyUnit(reagent[1], 1) or c) * reagent[2]
        chain = chain + c * reagent[2]
        if chainParts and t then chainParts = chainParts + t * reagent[2] else chainParts = nil end
      end
      local yield = ctx.yieldFor and ctx.yieldFor(recipeID, recipe)
        or ((recipe.yield and recipe.yield > 0) and recipe.yield or 1)
      local sell = ctx.sellUnit(recipe.output)
      -- time per craft: the final craft alone (its parts bought, like cost); chainTime adds the
      -- parts cheaper to make
      local cast = ctx.castOf and ctx.castOf(recipeID)
      local row = { recipeID = recipeID, recipe = recipe, itemID = recipe.output,
        cost = ok and floor(total + 0.5) or nil, chainCost = ok and floor(chain + 0.5) or nil,
        sell = sell and floor(sell * yield) or nil,
        time = cast, chainTime = (ok and cast and chainParts) and (cast + chainParts) or nil }
      if row.cost and row.sell then
        row.profit = row.sell - row.cost
        row.margin = row.cost > 0 and row.profit / row.cost or nil
        row.chainProfit = row.sell - row.chainCost
        row.rate = Planner.Rate(row.profit, row.time)
        row.chainRate = Planner.Rate(row.chainProfit, row.chainTime)
      end
      rows[#rows + 1] = row
```
`Planner.Rate` is defined above `Planner.Opportunities` in the file, so it already exists when this runs.

Update the comment above `Planner.Opportunities` to list the new fields:
```lua
-- { recipeID=, recipe=, itemID=, cost=, sell=, profit=, margin=, chainCost=, chainProfit=,
--   time=, rate=, chainTime=, chainRate= } (per craft = per yield; times in seconds, rates in
-- copper per hour, nil when a cast time is unknown).
```

- [ ] **Step 5: Run the tests**

Run: `python3 tests/run.py && python3 tests/smoke.py`
Expected: `all passed`, `smoke passed`.

- [ ] **Step 6: Commit**

```bash
git add Planner.lua tests/run.py
git commit -m "Planner: craft time and gold per hour for opportunities"
```

```json:metadata
{"files": ["Planner.lua", "tests/run.py"], "verifyCommand": "python3 tests/run.py && python3 tests/smoke.py", "acceptanceCriteria": ["GUR row time 10, rate = Rate(profit, 10), chainTime 51, chainRate = Rate(chainProfit, 51)", "bronze row time 3, chainTime 9", "no castOf: priced, time/rate/chainTime nil", "Planner.UnitCost returns one value", "both test files pass"], "modelTier": "standard"}
```

---

### Task 4: Wider window, Tree Time column and tooltips

**Goal:** The window is 464 px. The Tree shows each row's craft time, and its tooltips show time and gold per hour.

**Files:**
- Modify: `UI.lua:9` (`WIDTH`)
- Modify: `UI.lua:986-1040` (`nodeTooltip`)
- Modify: `UI.lua:1042-1125` (`ns.BuildTreePage`: row build and fill)
- Test: `tests/smoke.py` ("Window" section)

**Acceptance Criteria:**
- [ ] `WIDTH` is 464
- [ ] The plan's top row shows `NS.Duration(root.time, true)` in its time cell; Make rows show their time; Buy rows with a recipe show `(+m:ss)` in grey; buy-only rows are blank
- [ ] Make/Buy chips and the quantity stepper anchor to the left of the time cell (nothing overlaps)
- [ ] Tooltip of a makeable part shows "Adds craft time" (or "Making would add" when bought), "Making earns … g/hr", and "Plan without it … g/hr" for made parts. The root tooltip shows "Craft time m:ss · N g/hr"
- [ ] Both test files pass

**Verify:** `python3 tests/smoke.py && python3 tests/run.py` → `smoke passed`, `all passed`

**Steps:**

- [ ] **Step 1: Write the failing smoke check** (in the "Window" section, after "tabs render without errors")

```python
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
```

- [ ] **Step 2: Run to see it fail**

Run: `python3 tests/smoke.py`
Expected: FAIL on "tree rows have a time cell".

- [ ] **Step 3: Widen the window**

`UI.lua:9`: `local WIDTH, HEIGHT = 464, 640`

- [ ] **Step 4: Add the time cell to the Tree row** (in `ns.BuildTreePage`'s row builder)

Replace
```lua
    row.saving = W.Text(row, nil, "RIGHT"); row.saving:SetPoint("RIGHT", 0, 0); row.saving:SetWidth(68)
    -- Buy | Make toggle: both choices visible, the current one lit
    row.make = W.FlatButton(row, "Make", 42, 16, "chipOff")
    row.make:SetPoint("RIGHT", row.saving, "LEFT", -6, 0)
```
with
```lua
    row.saving = W.Text(row, nil, "RIGHT"); row.saving:SetPoint("RIGHT", 0, 0); row.saving:SetWidth(68)
    -- craft time: made parts, the plan's total on its top row, (+what making would add) when bought
    row.time = W.Text(row, "GameFontHighlightSmall", "RIGHT"); row.time:SetPoint("RIGHT", row.saving, "LEFT", -6, 0); row.time:SetWidth(38)
    -- Buy | Make toggle: both choices visible, the current one lit
    row.make = W.FlatButton(row, "Make", 42, 16, "chipOff")
    row.make:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
```
and replace
```lua
    row.plus:SetPoint("RIGHT", row.saving, "LEFT", -6, 0)
```
with
```lua
    row.plus:SetPoint("RIGHT", row.time, "LEFT", -6, 0)
```

- [ ] **Step 5: Fill it** (in the row fill function, right before `if n.isRoot then` that sets `row.saving`)

```lua
    if n.isRoot or n.choice == "make" then
      row.time:SetText(n.canMake and ns.Duration(n.time) or "")
    elseif n.canMake then
      row.time:SetText("|cff888888(+" .. ns.Duration(n.makeTime, true) .. ")|r")
    else
      row.time:SetText("")
    end
```

- [ ] **Step 6: Tooltip lines** (in `nodeTooltip`)

After the block
```lua
  if n.saving then
    lines[#lines + 1] = { n.saving >= 0 and "Making saves" or "Making costs extra", ns.Money(math.abs(n.saving)) }
  end
```
add
```lua
  if n.canMake and not n.isRoot then
    local own = n.cast and n.crafts * n.cast
    local text = own and ("%s (%d x %gs)"):format(ns.Duration(own, true), n.crafts, n.cast) or "?"
    if own and n.makeTime and n.makeTime > own then
      text = text .. " + parts " .. ns.Duration(n.makeTime - own, true)
    end
    lines[#lines + 1] = { n.choice == "make" and "Adds craft time" or "Making would add", text }
    if n.saving then
      lines[#lines + 1] = { "Making earns", ns.GoldPerHour(ns.Planner.Rate(n.saving, n.makeTime)) }
    end
    local without = ns.Planner.RateWithout(row.entry and row.entry.root, n)
    if without then lines[#lines + 1] = { "Plan without it", ns.GoldPerHour(without) } end
  end
```
In the `if n.isRoot then` block, right before `lines[#lines + 1] = { "Profit", ... }`, add
```lua
    lines[#lines + 1] = { "Craft time", ns.Duration(n.time, true) .. " · " .. ns.GoldPerHour(ns.Planner.Rate(n.profit, n.time)) }
```

`row` here is the flattened item `{ node, key, entry }` that `nodeTooltip(item)` gets, and `entry.root` is the plan's root node.

- [ ] **Step 7: Run the tests**

Run: `python3 tests/smoke.py && python3 tests/run.py`
Expected: `smoke passed`, `all passed`.

- [ ] **Step 8: Commit**

```bash
git add UI.lua tests/smoke.py
git commit -m "Tree: craft time column and gold per hour in tooltips; window 464 px"
```

```json:metadata
{"files": ["UI.lua", "tests/smoke.py"], "verifyCommand": "python3 tests/smoke.py && python3 tests/run.py", "acceptanceCriteria": ["WIDTH is 464", "root row time cell = Duration(root.time); make rows time; bought makeable rows grey (+m:ss); buy-only blank", "Make/Buy chips and quantity stepper anchor left of the time cell", "tooltips: Adds craft time / Making would add, Making earns g/hr, Plan without it g/hr; root Craft time m:ss · N g/hr", "both test files pass"], "modelTier": "standard"}
```

---

### Task 5: Profit tile gold per hour and plans menu time left

**Goal:** The Profit tile's corner shows gold per hour, with time and margin in a new tile tooltip. Each plan in the plans menu shows its time left.

**Files:**
- Modify: `UI.lua:342-395` (`refreshHeader`)
- Modify: `UI.lua:436-450` (menu row build) and `UI.lua:500-520` (`menu:Refresh`)
- Modify: `UI.lua:658-670` (tiles: tooltip on the Profit tile)
- Test: `tests/smoke.py` ("Window" section)

**Acceptance Criteria:**
- [ ] With no losing last craft, `tiles[3].sub` text contains `g/hr`; with one, it still says "last craft loses"
- [ ] Hovering the Profit tile shows "Craft time" (Σ plan times, "crafts left, current choices") and "Margin"
- [ ] Menu rows: an unfinished plan shows `m:ss left`; a finished plan shows nothing there; "All plans" shows the sum over all plans; unknown shows `? left`
- [ ] Both test files pass

**Verify:** `python3 tests/smoke.py && python3 tests/run.py` → `smoke passed`, `all passed`

**Steps:**

- [ ] **Step 1: Write the failing smoke checks** (after the Task 4 checks in "Window")

```python
check("profit tile corner shows g/hr", "g/hr" in str(L("SubassemblyFrame.tiles[3].sub:GetText()")), L("SubassemblyFrame.tiles[3].sub:GetText()"))
L("function() SubassemblyFrame.menu:Refresh() end")()
plan_left = L("SubassemblyFrame.menu.rows[2].time:GetText()")
check("menu: plan shows time left", plan_left == L("NS.Duration(NS.model.plans[1].root.time, true)") + " left", plan_left)
check("menu: All plans shows the sum", L("SubassemblyFrame.menu.rows[1].time:GetText()") == plan_left, L("SubassemblyFrame.menu.rows[1].time:GetText()"))
```
(The smoke session has one plan at this point, so its time left and the sum are the same.)

- [ ] **Step 2: Run to see it fail**

Run: `python3 tests/smoke.py`
Expected: FAIL on "profit tile corner shows g/hr" (it shows "% margin").

- [ ] **Step 3: Rate in the Profit tile** (`refreshHeader`)

Change the accumulator line and loop to also sum time:
```lua
  local cost, revenue, profit, open, losers, time = 0, 0, 0, 0, 0, 0
  for _, entry in ipairs(scopedEntries()) do
    local r = entry.root
    if r then
      open = open + 1
      if r.craftProfit and r.craftProfit < 0 then losers = losers + 1 end
      if r.cost and cost then cost = cost + r.cost else cost = nil end
      if r.revenue and revenue then revenue = revenue + r.revenue else revenue = nil end
      if r.profit and profit then profit = profit + r.profit else profit = nil end
      if r.time and time then time = time + r.time else time = nil end
    end
  end
```
Replace the corner text branch
```lua
    else
      tiles[3].sub:SetText(cost > 0 and (math.floor(profit / cost * 100 + 0.5) .. "% margin") or "")
    end
```
with
```lua
    else
      tiles[3].sub:SetText(ns.GoldPerHour(ns.Planner.Rate(profit, time)))
    end
```
At the end of `refreshHeader` (after the profit/incomplete branch), store the tooltip lines:
```lua
  frame.profitTip = {
    { "Craft time", ns.Duration(time, true) .. " (crafts left, current choices)" },
    { "Margin", (profit and cost and cost > 0) and (math.floor(profit / cost * 100 + 0.5) .. "%") or "?" },
  }
```
In the two early `return` branches (no plans; `open == 0`), set `frame.profitTip = nil` before returning.

- [ ] **Step 4: Tooltip on the Profit tile** (in the tiles loop at ~line 661, after `frame.tiles[i] = t`)

```lua
    if i == 3 then
      t:EnableMouse(true)
      t:SetScript("OnEnter", function(self)
        if not frame.profitTip then return end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Profit", 1, 1, 1)
        for _, l in ipairs(frame.profitTip) do GameTooltip:AddDoubleLine(l[1], l[2], 1, 0.82, 0, 1, 1, 1) end
        GameTooltip:Show()
      end)
      t:SetScript("OnLeave", GameTooltip_Hide)
    end
```

- [ ] **Step 5: Time left in the plans menu**

In the menu row builder, replace
```lua
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0); row.name:SetPoint("RIGHT", row.count, "LEFT", -4, 0)
```
with
```lua
    row.time = W.Text(row, "GameFontDisableSmall", "RIGHT")
    row.time:SetPoint("RIGHT", row.count, "LEFT", -4, 0); row.time:SetWidth(56)
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0); row.name:SetPoint("RIGHT", row.time, "LEFT", -4, 0)
```
In `menu:Refresh`, before the row loop, sum all plans:
```lua
    local allTime, anyLeft = 0, false
    for _, e in ipairs(plans) do
      if e.root then
        anyLeft = true
        if e.root.time and allTime then allTime = allTime + e.root.time else allTime = nil end
      end
    end
```
In the `i == 1` branch add:
```lua
        row.time:SetText(anyLeft and (ns.Duration(allTime, true) .. " left") or "")
```
In the `elseif e then` branch, after `row.count:SetText(...)`, add:
```lua
        row.time:SetText((not done and e.root) and (ns.Duration(e.root.time, true) .. " left") or "")
```

- [ ] **Step 6: Run the tests**

Run: `python3 tests/smoke.py && python3 tests/run.py`
Expected: `smoke passed`, `all passed`. If an existing smoke check read `% margin` from the tile, point it at `SubassemblyFrame.profitTip` instead.

- [ ] **Step 7: Commit**

```bash
git add UI.lua tests/smoke.py
git commit -m "Header: gold per hour on the Profit tile, time left in the plans menu"
```

```json:metadata
{"files": ["UI.lua", "tests/smoke.py"], "verifyCommand": "python3 tests/smoke.py && python3 tests/run.py", "acceptanceCriteria": ["tiles[3].sub contains g/hr, unless a last craft loses", "Profit tile tooltip: Craft time (crafts left, current choices) and Margin", "menu: unfinished plan m:ss left, finished blank, All plans sum, unknown ? left", "both test files pass"], "modelTier": "standard"}
```

---

### Task 6: Opportunities gold per hour column and sort

**Goal:** Opportunities shows each recipe's gold per hour and can sort by it.

**Files:**
- Modify: `UITabs.lua:244-370` (`ns.BuildOpportunitiesPage`)
- Modify: `Core.lua:28` (setting comment)
- Test: `tests/smoke.py` ("Opportunities sort" section, ~line 983)

**Acceptance Criteria:**
- [ ] A "Gold/hr" chip sits right of Profit; clicking it sets `opportunitySort = "rate"` and lights it
- [ ] Rows show `487g/h`-style text in a 50 px column between Profit and Margin; blank when unknown
- [ ] With sort "rate", rows are ordered by `rate` (highest first, unknown last)
- [ ] The tooltip shows "Craft time m:ss · N g/hr", plus "  craft time" for "Making the parts too" when that line appears
- [ ] Both test files pass

**Verify:** `python3 tests/smoke.py && python3 tests/run.py` → `smoke passed`, `all passed`

**Steps:**

- [ ] **Step 1: Write the failing smoke check** (after `check("Profit sorts by profit per craft", ordered("profit"))`)

```python
L("function() NS.settings.opportunitySort = 'rate'; NS.RefreshWindow() end")()
check("Gold/hr sorts by rate", ordered("rate"))
check("rows carry a rate", L("OPPLIST.data[1].rate") is not None, L("OPPLIST.data[1].rate"))
```
(The existing `ordered(key)` helper treats nil as -1e18, so unknown rates must come last.)

- [ ] **Step 2: Run to see it fail**

Run: `python3 tests/smoke.py`
Expected: FAIL on "Gold/hr sorts by rate" (the list is still margin-ordered).

- [ ] **Step 3: Add the chip**

Replace
```lua
  local sortProfit = W.FlatButton(page, "Profit", 50, 18, "chipOff")
  sortProfit:SetPoint("TOPRIGHT", 0, -3)
```
with
```lua
  local sortRate = W.FlatButton(page, "Gold/hr", 56, 18, "chipOff")
  sortRate:SetPoint("TOPRIGHT", 0, -3)
  local sortProfit = W.FlatButton(page, "Profit", 50, 18, "chipOff")
  sortProfit:SetPoint("RIGHT", sortRate, "LEFT", -4, 0)
```
After the existing `W.Tip(sortProfit, ...)` add:
```lua
  W.Tip(sortRate, "Sort by gold per hour", "Highest profit per hour of crafting first: the final craft's profit over its cast time.")
```
Update the comment `-- sort: margin (profit over cost) or profit per craft` to `-- sort: margin (profit over cost), profit per craft, or gold per hour of crafting`.

- [ ] **Step 4: Add the column**

Replace
```lua
    row.profit = W.Text(row, nil, "RIGHT"); row.profit:SetPoint("RIGHT", row.margin, "LEFT", -4, 0); row.profit:SetWidth(80)
```
with
```lua
    row.rate = W.Text(row, "GameFontHighlightSmall", "RIGHT"); row.rate:SetPoint("RIGHT", row.margin, "LEFT", -4, 0); row.rate:SetWidth(50)
    row.profit = W.Text(row, nil, "RIGHT"); row.profit:SetPoint("RIGHT", row.rate, "LEFT", -4, 0); row.profit:SetWidth(80)
```
In the fill function, after `row.margin:SetText(...)`:
```lua
    row.rate:SetText(r.rate and ns.GoldPerHour(r.rate, false, true) or "")
```
In the tooltip `lines`, after the `{ "Final craft profit", ... }` entry, add
```lua
        { "Craft time", ns.Duration(r.time, true) .. " · " .. ns.GoldPerHour(r.rate) },
```
and inside `if r.chainProfit and r.chainProfit ~= r.profit then`, after the "Making the parts too" line:
```lua
        lines[#lines + 1] = { "  craft time", ns.Duration(r.chainTime, true) .. " · " .. ns.GoldPerHour(r.chainRate) }
```

- [ ] **Step 5: Sort by rate**

After `byMargin`, add:
```lua
  local function byRate(a, b)
    local ra, rb = a.rate or -math.huge, b.rate or -math.huge
    if ra ~= rb then return ra > rb end
    return byMargin(a, b)
  end
```
Replace
```lua
    local sortBy = ns.settings.opportunitySort == "profit" and "profit" or "margin"
    if sortBy == "margin" then table.sort(data, byMargin) end -- the planner ranks by profit
    W.StyleButton(sortMargin, sortBy == "margin" and "chipOn" or "chipOff")
    W.StyleButton(sortProfit, sortBy == "profit" and "chipOn" or "chipOff")
```
with
```lua
    local s = ns.settings.opportunitySort
    local sortBy = (s == "profit" or s == "rate") and s or "margin"
    if sortBy == "margin" then table.sort(data, byMargin) -- the planner ranks by profit
    elseif sortBy == "rate" then table.sort(data, byRate) end
    W.StyleButton(sortMargin, sortBy == "margin" and "chipOn" or "chipOff")
    W.StyleButton(sortProfit, sortBy == "profit" and "chipOn" or "chipOff")
    W.StyleButton(sortRate, sortBy == "rate" and "chipOn" or "chipOff")
```
Next to the existing `sortProfit:SetScript("OnClick", ...)` add:
```lua
  sortRate:SetScript("OnClick", function() ns.settings.opportunitySort = "rate"; apply() end)
```
In `Core.lua:28`, change the comment to `-- Opportunities order: "margin", "profit" (per craft) or "rate" (gold per hour)`.

- [ ] **Step 6: Run the tests**

Run: `python3 tests/smoke.py && python3 tests/run.py`
Expected: `smoke passed`, `all passed`.

- [ ] **Step 7: Commit**

```bash
git add UITabs.lua Core.lua tests/smoke.py
git commit -m "Opportunities: gold per hour column and sort"
```

```json:metadata
{"files": ["UITabs.lua", "Core.lua", "tests/smoke.py"], "verifyCommand": "python3 tests/smoke.py && python3 tests/run.py", "acceptanceCriteria": ["Gold/hr chip right of Profit sets opportunitySort = rate and lights", "rows show 487g/h in a 50 px column between Profit and Margin, blank when unknown", "sort rate orders by rate desc, unknown last", "tooltip Craft time m:ss · N g/hr, and chain craft time line", "both test files pass"], "modelTier": "mechanical"}
```

---

### Task 7: Docs, changelog, spec follow-ups, gitignore

**Goal:** The in-game test checklist, changelog and spec describe the shipped behaviour, and the mockups folder is ignored.

**Files:**
- Modify: `docs/TESTING.md` (section 2 "Plan")
- Modify: `CHANGELOG.md` (new `## Unreleased` section at the top)
- Modify: `docs/superpowers/specs/2026-12-12-craft-time-gold-per-hour-design.md`
- Modify: `.gitignore`

**Acceptance Criteria:**
- [ ] `docs/TESTING.md` has checklist items for: the 464 px window docking beside the profession window and the AH without overlap; the Tree Time column; tooltip lines; the Profit tile g/hr and its tooltip; "last craft loses" still winning; menu time left; Gold/hr sort; a recipe with no cast time showing `?`
- [ ] `CHANGELOG.md` has an Unreleased entry describing the feature
- [ ] The spec reflects refinements 1-5 from this plan's header
- [ ] `.gitignore` contains `.superpowers/`, and `git status --short` no longer lists it
- [ ] Both test files pass

**Verify:** `grep -c "g/hr" docs/TESTING.md CHANGELOG.md && git status --short && python3 tests/run.py && python3 tests/smoke.py` → non-zero counts, no `.superpowers/` line, both pass

**Steps:**

- [ ] **Step 1: TESTING.md** (append to section "## 2. Plan")

```markdown
- [ ] The window is a little wider (464 px) and still docks beside the profession window and the AH with no overlap.
- [ ] Tree: a **Time** column between Buy | Make and the saving. Made parts show their craft time (their casts plus the parts made for them); the plan's top row shows the plan's total; bought parts that could be made show a grey **(+m:ss)**; parts with no recipe show nothing. Nothing overlaps the quantity box on the top row.
- [ ] Hover a made part: **Adds craft time** (crafts x cast, + parts), **Making earns N g/hr**, **Plan without it N g/hr**. Hover a bought part with a recipe: **Making would add**. Hover the top row: **Craft time m:ss · N g/hr**.
- [ ] Switch a made part to Buy: its time turns grey (+m:ss) and the plan's time drops by that much.
- [ ] Profit tile: the corner shows **N g/hr**; hover shows Craft time and Margin. With a plan whose last craft loses, the corner still says **last craft loses**.
- [ ] Plan menu: each unfinished plan shows **m:ss left**, All plans shows the sum, finished plans show none.
- [ ] Opportunities: a **g/h** column, and **Gold/hr** sorts by it (unknown last). The tooltip shows the craft time and rate, and for "Making the parts too" its own time and rate.
- [ ] A recipe the client gives no cast time for shows **?** for its time and rate, and the plan's time and g/hr show **?** too (unless that part is bought).
```

- [ ] **Step 2: CHANGELOG.md** (insert after `# Changelog`)

```markdown
## Unreleased

- **Craft time and gold per hour.** The Tree has a **Time** column: how long the crafts for each made part take, from each recipe's cast time, and the plan's total on its top row. Bought parts that could be made show in grey what making them would add. Hover a part to see what making it earns per hour and what the whole plan would earn per hour if you bought it instead. The Profit tile shows the gold per hour of your plans (the margin moved into its tooltip), the plan menu shows each plan's time left, and Opportunities has a gold per hour column with a **Gold/hr** sort. Times count casts only, for what's left to make, the same way costs do; travel and Auction House time aren't included. The window is a little wider to make room.
```

- [ ] **Step 3: Spec follow-ups**

In `docs/superpowers/specs/2026-12-12-craft-time-gold-per-hour-design.md`:
- In "Planner": replace the `option.timeIncomplete` / `node.makeTimeIncomplete` / `node.timeIncomplete` bullets with: "Unknown time is `nil`: `option.time` is nil when its cast or any made part's time is unknown; bought nodes have `time = 0`."
- In "Planner", `Planner.Opportunities` paragraph: replace it with "each row gets `time` = the recipe's own cast (its parts bought, the same mix as its Profit column), `rate = Rate(profit, time)`, and `chainTime` / `chainRate` for making the parts that are cheaper to make."
- In "Cast times": replace "Cached in a session-local table (including misses)" with "Known times are cached for the session; misses aren't (spell info may load late)."
- In "Profit tile": add "The margin that used to sit in the corner moves into the tile's tooltip."
- In "Opportunities": replace the `g/hr` column bullet with "`g/h` column (`487g/h`), 50 px, between Profit and Margin." and the tooltip bullet with "`Craft time m:ss · N g/hr`; under 'Making the parts too', its own craft time and rate."

- [ ] **Step 4: .gitignore**

Run: `printf '.superpowers/\n' >> .gitignore && git status --short`
Expected: no `.superpowers/` line.

- [ ] **Step 5: Run the tests**

Run: `python3 tests/run.py && python3 tests/smoke.py`
Expected: `all passed`, `smoke passed`.

- [ ] **Step 6: Commit**

```bash
git add docs/TESTING.md CHANGELOG.md docs/superpowers/specs/2026-12-12-craft-time-gold-per-hour-design.md .gitignore
git commit -m "Docs: craft time and gold per hour checklist, changelog, spec follow-ups"
```

```json:metadata
{"files": ["docs/TESTING.md", "CHANGELOG.md", "docs/superpowers/specs/2026-12-12-craft-time-gold-per-hour-design.md", ".gitignore"], "verifyCommand": "grep -c \"g/hr\" docs/TESTING.md CHANGELOG.md && git status --short && python3 tests/run.py && python3 tests/smoke.py", "acceptanceCriteria": ["TESTING.md covers window docking, Time column, tooltips, Profit tile + tooltip, last craft loses precedence, menu time left, Gold/hr sort, unknown cast ?", "CHANGELOG.md Unreleased entry", "spec reflects refinements 1-5", ".gitignore has .superpowers/ and git status no longer lists it", "both test files pass"], "modelTier": "mechanical"}
```
