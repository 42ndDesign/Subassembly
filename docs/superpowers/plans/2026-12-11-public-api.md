# Subassembly public API (v1) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers-extended-cc:subagent-driven-development (recommended) or superpowers-extended-cc:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add `Subassembly.API.v1`, a stable public API other addons can depend on: item costs, craft history, recipes, plans, lists, opportunities, adding plans and list items, and change callbacks.

**Architecture:** A new `API.lua` is a thin adapter over existing `ns.*` functions (argument checks, copies, attribution, a batched chat notice, CallbackHandler events). A few small internal additions support it: `Planner.MakeCost`, `ns.AvgCrafted`, `ns.AH_CUT`, `addedBy` on plans and list items, and a no-select option on `ns.CreateList`. The tests share one mock WoW client (`tests/mock.py`), and a new `tests/api.py` covers the API.

**Tech Stack:** Lua 5.1 (WoW addon, WoW Forever client, interface 16001), CallbackHandler-1.0 (already embedded), Python + lupa for offline tests.

**Spec:** `docs/superpowers/specs/2026-12-11-public-api-design.md`. Read it before starting any task. It is the contract, and where this plan is silent, the spec decides.

## Global Constraints

- Work only in the worktree `/home/jwilliams/projects/Subassembly-api` (branch `api-v1`). Never touch `/home/jwilliams/projects/Subassembly`.
- Tests run with `uv run --with lupa python3 tests/<file>.py` from the worktree root (lupa is not installed system-wide). Every task ends with **all three** suites passing: `tests/run.py`, `tests/smoke.py`, `tests/api.py` (once it exists).
- WoW runs Lua 5.1; lupa runs a newer Lua. Write 5.1-compatible code: no `goto`, no integer division `//`, no `<const>`, no `table.unpack` in addon code (use `unpack`).
- In `API.lua`, never `return f(...)` (a tail call) where `f` may raise. A tail call removes a stack frame and shifts the `error(msg, level)` blame. Assign to a local first, then return it.
- Caller-error messages start with exactly `"Subassembly API: "`.
- Money returned by the API is rounded to the nearest copper only at the API boundary. Break-even is computed from the unrounded cost.
- Do not bump the version or edit `CHANGELOG.md`. Both happen at merge time (spec, "Rollout").
- The `craftLog` entry fields (`t, c, r, o, n, y, g, p`) must not change. The sibling project craft-ledger reads them.
- Commit messages: plain imperative subject, no attribution lines.

**User decisions (already made):**
- Target the wider addon community and drive adoption; FirstListing is the first consumer.
- v1 covers both reads (pricing/craft data) and writes (plans/lists).
- Writes from other addons apply immediately, are announced in chat, and are attributed with `addedBy`.
- Discovery uses a versioned global table, `Subassembly.API.v1`, Auctionator-style.
- `GetItemCost` returns every cost basis it has; the consumer picks.
- The spec was approved as written (`docs/superpowers/specs/2026-12-11-public-api-design.md`).

---

## File map

| File | Change |
|---|---|
| `tests/mock.py` | **Create.** Mock WoW client (moved from `smoke.py`) plus a `new_session(stage)` loader. |
| `tests/smoke.py` | Use `tests/mock.py`; allow the `Subassembly` global. |
| `tests/api.py` | **Create.** API tests and the v1 contract test. |
| `tests/run.py` | `Planner.MakeCost` tests. |
| `Planner.lua` | `recipeCosts` helper shared by `Opportunities` and new `MakeCost`; `yield` on Opportunities rows. |
| `CraftLog.lua` | `outputIndex()` helper; `ns.AvgCrafted`; fire `SUB_CRAFT_LOGGED` after a result correction. |
| `Prices.lua` | Export `ns.AH_CUT`. |
| `Core.lua` | `ns.AddPlan(itemID, qty, addedBy)` returns `plan, created`. |
| `Lists.lua` | `addedBy` on list items; `ns.CreateList(name, items, noSelect)`; `ListRows` passes `addedBy`. |
| `API.lua` | **Create.** The public API. |
| `Subassembly.toc` | `API.lua` after `Lists.lua`. |
| `UI.lua`, `UITabs.lua` | "Added by" tooltip lines. |
| `docs/API.md` | **Create.** The public contract for addon authors. |
| `README.md`, `docs/CURSEFORGE_DESCRIPTION.md`, `docs/TESTING.md` | Links and the in-game checklist. |

---

### Task 1: Shared test mock and api.py skeleton

**Goal:** Move the mock WoW client from `tests/smoke.py` into `tests/mock.py` with a `new_session(stage)` loader, add `securecallfunction`, and create a `tests/api.py` skeleton that loads the addon through it.

**Files:**
- Create: `tests/mock.py`
- Create: `tests/api.py`
- Modify: `tests/smoke.py:1-257` (mock string, loader, login), `tests/smoke.py:1052-1055` (allowed globals)

**Acceptance Criteria:**
- [ ] `tests/smoke.py` no longer contains the `MOCK = r"""` string; it imports `new_session` from `mock`.
- [ ] `uv run --with lupa python3 tests/smoke.py` ends with `smoke passed`, with the same checks as before.
- [ ] `tests/mock.py` defines `securecallfunction`, which calls the function under `pcall` and appends any error to the Lua global `HANDLER_ERRORS` instead of raising.
- [ ] `new_session("none")` loads the files only; `"loaded"` also fires `ADDON_LOADED`; `"login"` (default) also fires `PLAYER_LOGIN` and flushes timers.
- [ ] `"Subassembly"` is in `smoke.py`'s allowed-globals list.
- [ ] `uv run --with lupa python3 tests/api.py` prints `api passed`.

**Verify:** `uv run --with lupa python3 tests/smoke.py | tail -1 && uv run --with lupa python3 tests/api.py | tail -1` → `smoke passed` then `api passed`

**Steps:**

- [ ] **Step 1: Create `tests/mock.py`.** Move the entire `MOCK = r""" ... """` string from `tests/smoke.py` (it currently spans from the line `MOCK = r"""` to the closing `"""` just before `lua.execute(MOCK)`) into the new file **verbatim**. Then add `securecallfunction` and `HANDLER_ERRORS` at the end of the `-- ---------- misc globals ----------` block (right after the `geterrorhandler = ...` line):

```lua
HANDLER_ERRORS = {}
-- WoW's securecallfunction calls fn and reports an error without stopping the caller.
securecallfunction = function(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then table.insert(HANDLER_ERRORS, err) end
end
```

Add the loader below the string:

```python
"""Mock WoW client shared by the offline tests (smoke.py, api.py).

new_session(stage) returns a fresh LuaRuntime with the mock installed and every file in
Subassembly.toc loaded as WoW loads them. stage: "none" (files only), "loaded" (+ ADDON_LOADED,
saved variables exist but no PLAYER_LOGIN yet) or "login" (+ PLAYER_LOGIN, timers flushed).
"""
import pathlib
import re

from lupa import LuaRuntime

ROOT = pathlib.Path(__file__).resolve().parent.parent

MOCK = r"""
... (moved verbatim from smoke.py, plus securecallfunction above) ...
"""


def toc_files():
    toc = (ROOT / "Subassembly.toc").read_text()
    files = []
    for l in toc.splitlines():
        l = l.strip().replace("\\", "/")
        if l.endswith(".lua"):
            files.append(l)
        elif l.endswith(".xml"):  # library embeds: <Script file="..."/> relative to the xml
            base = (ROOT / l).parent
            for f in re.findall(r'<Script file="([^"]+)"', (ROOT / l).read_text()):
                files.append(str((base / f.replace("\\", "/")).relative_to(ROOT)))
    return files


def new_session(stage="login"):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(MOCK)
    lua.execute("NS = {}")
    loader = lua.eval("function(src, name) local f = assert(load(src, name)); return f('Subassembly', NS) end")
    files = toc_files()
    for name in files:
        loader((ROOT / name).read_text(), "@" + name)
    print("loaded", len(files), "files")
    if stage in ("loaded", "login"):
        lua.eval("function() FireEvent('ADDON_LOADED', 'Subassembly') end")()
    if stage == "login":
        lua.eval("function() FireEvent('PLAYER_LOGIN'); FlushTimers() end")()
    return lua
```

- [ ] **Step 2: Point `tests/smoke.py` at it.** Replace everything from `from lupa import LuaRuntime` through the line `print("loaded", len(files), "files")` (this includes `ROOT`, `lua = LuaRuntime(...)`, the `MOCK` string, `lua.execute(MOCK)`, `lua.execute("NS = {}")`, the loader and the toc loop) with:

```python
from mock import new_session

lua = new_session("none")
```

Keep `import pathlib`, `import re` and `import sys` (re is still used at the end). The existing line `L("function() FireEvent('ADDON_LOADED', 'Subassembly'); FireEvent('PLAYER_LOGIN'); FlushTimers() end")()` stays as it is. Smoke drives its own login.

- [ ] **Step 3: Allow the new global.** In `tests/smoke.py`'s `allowed = [...]` list under `print("Leaked globals")`, add `"Subassembly"` to the list.

- [ ] **Step 4: Create `tests/api.py`.**

```python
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
```

- [ ] **Step 5: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 6: Commit**

```bash
git add tests/mock.py tests/smoke.py tests/api.py
git commit -m "Tests: shared mock client, api.py skeleton"
```

---

### Task 2: Planner.MakeCost and yield on Opportunities rows

**Goal:** Add `Planner.MakeCost(ctx, itemID) -> each, recipeID` (cheapest make-only cost per unit), sharing its per-recipe chain math with `Planner.Opportunities`, and add `yield` to Opportunities rows.

**Files:**
- Modify: `Planner.lua:475-547` (the Opportunities section)
- Test: `tests/run.py` (new section before the final summary)

**Acceptance Criteria:**
- [ ] `Planner.MakeCost(ctx, 2841)` returns `135, 2659` with the run.py fixture (copper bar 150 from ore + tin bar 120 from ore = 270 per craft, yield 2).
- [ ] With bronze bars priced at 100 (cheaper to buy), `Planner.UnitCost` returns 100 but `Planner.MakeCost` still returns 135.
- [ ] `MakeCost` returns nil for an item with no recipe (wool) and when no recipe can be fully priced.
- [ ] `MakeCost` agrees with the Opportunities row for the same recipe: `|MakeCost - chainCost / yield| <= 1`.
- [ ] Opportunities rows carry `yield`. Every existing run.py and smoke.py check still passes.

**Verify:** `uv run --with lupa python3 tests/run.py | tail -1` → `all passed`

**Steps:**

- [ ] **Step 1: Write the failing tests.** In `tests/run.py`, insert before the final `print()` / failures block:

```python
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
```

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/run.py`
Expected: an error like `attempt to call a nil value (field 'MakeCost')`.

- [ ] **Step 3: Implement.** In `Planner.lua`, directly after the line `Planner.UnitCost = function(ctx, itemID) return unitCost(ctx, itemID, {}, {}) end`, add the shared helper and `MakeCost`:

```lua
-- One recipe's reagent cost per craft: `total` with each part at market price (its cheapest
-- make when unpriced) and `chain` with each part at its cheapest of buy or make. nil when a
-- part can't be priced. The output is cut out of the search (transmute loops), with a fresh
-- memo per recipe: costs found while this output is cut out would be wrong for others.
local function recipeCosts(ctx, recipe)
  local memo, cut = {}, { [recipe.output] = true }
  local total, chain = 0, 0
  for _, reagent in ipairs(recipe.reagents) do
    local c = unitCost(ctx, reagent[1], memo, cut)
    if not c then return nil end
    total = total + (ctx.buyUnit(reagent[1], 1) or c) * reagent[2]
    chain = chain + c * reagent[2]
  end
  return total, chain
end

-- Cheapest cost per unit to make itemID now (it must be made; its parts at their cheapest of
-- buy or make), by expected yield, and that recipe. nil when no usable recipe can be priced.
function Planner.MakeCost(ctx, itemID)
  local best, bestID
  for _, r in ipairs(ctx.recipesFor(itemID) or {}) do
    local _, chain = recipeCosts(ctx, r.recipe)
    if chain then
      local per = chain / expectedOf(r)
      if not best or per < best then best, bestID = per, r.recipeID end
    end
  end
  return best, bestID
end
```

Then replace the body of `Planner.Opportunities` from `local rows = {}` up to (not including) `table.sort(rows, ...)` with:

```lua
  local rows = {}
  for recipeID, recipe in pairs(recipes) do
    if recipe.output then
      local total, chain = recipeCosts(ctx, recipe)
      local ok = total ~= nil
      local yield = ctx.yieldFor and ctx.yieldFor(recipeID, recipe)
        or ((recipe.yield and recipe.yield > 0) and recipe.yield or 1)
      local sell = ctx.sellUnit(recipe.output)
      local row = { recipeID = recipeID, recipe = recipe, itemID = recipe.output, yield = yield,
        cost = ok and floor(total + 0.5) or nil, chainCost = ok and floor(chain + 0.5) or nil,
        sell = sell and floor(sell * yield) or nil }
      if row.cost and row.sell then
        row.profit = row.sell - row.cost
        row.margin = row.cost > 0 and row.profit / row.cost or nil
        row.chainProfit = row.sell - row.chainCost
      end
      rows[#rows + 1] = row
    end
  end
```

Update the comment above `Planner.Opportunities` so its row list reads `{ recipeID=, recipe=, itemID=, yield=, cost=, sell=, profit=, margin=, chainCost=, chainProfit= }`.

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 5: Commit**

```bash
git add Planner.lua tests/run.py
git commit -m "Planner: MakeCost (make-only cost per unit), yield on opportunity rows"
```

---

### Task 3: Craft log average, result event, exported AH cut

**Goal:** Add `ns.AvgCrafted(itemID) -> each, window` over a shared `outputIndex()` helper, fire `SUB_CRAFT_LOGGED` when a craft's result count is corrected, and export `ns.AH_CUT`.

**Files:**
- Modify: `CraftLog.lua:60-72` (result handler), `CraftLog.lua:156-166` (LastCrafted's index build), after `ns.LastCrafted`
- Modify: `Prices.lua:7`
- Test: `tests/api.py`

**Acceptance Criteria:**
- [ ] After a logged Smelt Bronze cast (copper bar 160 + tin bar 140, yield 2) and its result event, `ns.AvgCrafted(2841)` returns `150, "30 days"` and equals `ns.CraftHistory(2841).avgEach`.
- [ ] With every bronze entry's `t` moved 40 days back, `ns.AvgCrafted(2841)` returns window `"all time"`, again equal to CraftHistory's.
- [ ] `ns.AvgCrafted` of a never-crafted item returns nil.
- [ ] A `TRADE_SKILL_ITEM_CRAFTED_RESULT` that changes an open entry fires `SUB_CRAFT_LOGGED` with that entry.
- [ ] `ns.AH_CUT == 0.95`.
- [ ] `ns.LastCrafted` behaves as before (smoke's craft-log checks pass).

**Verify:** `uv run --with lupa python3 tests/api.py | tail -1` → `api passed`

**Steps:**

- [ ] **Step 1: Write the failing tests.** In `tests/api.py`, before the final `print()`, add:

```python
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
```

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/api.py`
Expected: FAIL on "cast and result each fire SUB_CRAFT_LOGGED" (1 event) and an error calling nil `AvgCrafted`.

- [ ] **Step 3: Implement.**

`Prices.lua`: directly below `local AH_CUT = 0.95` add:

```lua
ns.AH_CUT = AH_CUT -- the public API's break-even uses the same cut
```

`CraftLog.lua`, in the `TRADE_SKILL_ITEM_CRAFTED_RESULT` handler, after the `if o.entry.y == "result" then ... else ... end` block (still inside `if o and GetTime() - o.at <= MATCH_WINDOW then`), add:

```lua
    ns.Fire("SUB_CRAFT_LOGGED", o.entry) -- the count changed: listeners refresh
```

`CraftLog.lua`: directly above `function ns.LastCrafted(itemID)`, add:

```lua
-- byOutput, built on first use (append keeps it current; trimming the log resets it).
local function outputIndex()
  if not byOutput then
    byOutput = {}
    for _, e in ipairs(log()) do
      if e.o then
        local list = byOutput[e.o] or {}
        byOutput[e.o] = list
        list[#list + 1] = e
      end
    end
  end
  return byOutput
end
```

In `ns.LastCrafted`, replace the `if not byOutput then ... end` block and the line `local list = byOutput[itemID]` with:

```lua
  local list = outputIndex()[itemID]
```

Directly after `ns.LastCrafted`'s closing `end`, add:

```lua
-- Average cost each of itemID: over the last 30 days of crafts, else all time. Crafts that
-- can't be priced are left out. Walks the item's entries on every call (no cache): costs use
-- today's prices for unrecorded reagents, the window moves, and result counts get corrected.
-- Returns each, "30 days" | "all time"; nil when nothing could be priced.
function ns.AvgCrafted(itemID)
  local list = outputIndex()[itemID]
  if not list then return nil end
  local cutoff = time() - RECENT
  local sumAll, nAll, sumRecent, nRecent = 0, 0, 0, 0
  for _, e in ipairs(list) do
    local cost = entryCost(e)
    if cost then
      local n = e.n or 1
      sumAll, nAll = sumAll + cost, nAll + n
      if e.t >= cutoff then sumRecent, nRecent = sumRecent + cost, nRecent + n end
    end
  end
  if nRecent > 0 then return sumRecent / nRecent, "30 days" end
  if nAll > 0 then return sumAll / nAll, "all time" end
end
```

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 5: Commit**

```bash
git add CraftLog.lua Prices.lua tests/api.py
git commit -m "Craft log: AvgCrafted, event on result correction; export AH cut"
```

---

### Task 4: addedBy on plans and list items, CreateList without selecting

**Goal:** Let `ns.AddPlan`, `ns.SetListTarget` and `ns.AddToList` record who added an entry, make `ns.AddPlan` report whether it created the plan, let `ns.CreateList` leave the selected list alone, and pass `addedBy` through `ns.ListRows`.

**Files:**
- Modify: `Core.lua` (`ns.AddPlan`)
- Modify: `Lists.lua` (`ns.CreateList`, `ns.SetListTarget`, `ns.AddToList`, `ns.ListRows`)
- Test: `tests/api.py`

**Acceptance Criteria:**
- [ ] `ns.AddPlan(id, qty, "X")` on a new item returns `plan, true` with `plan.addedBy == "X"`. On an existing item it returns `plan, false` and leaves `addedBy` as it was.
- [ ] `ns.SetListTarget(listID, itemID, target, "X")` on a new item stores `addedBy = "X"`. Updating an existing item doesn't change `addedBy`.
- [ ] `ns.AddToList(listID, itemID, "X")` passes `addedBy` through.
- [ ] `ns.CreateList(name, nil, true)` leaves `SubassemblyDB.selectedList` unchanged; without the flag it selects the new list as before.
- [ ] `ns.ListRows(list)` rows carry `addedBy`.
- [ ] Existing callers are unaffected (smoke passes).

**Verify:** `uv run --with lupa python3 tests/api.py | tail -1` → `api passed`

**Steps:**

- [ ] **Step 1: Write the failing tests.** In `tests/api.py`, before the final `print()`:

```python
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
```

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/api.py`
Expected: FAIL on "new plan: created, attributed".

- [ ] **Step 3: Implement.**

`Core.lua`, replace `ns.AddPlan`:

```lua
-- Returns the plan and whether it was created (false: an existing plan was raised).
-- addedBy (optional): the add-on that created it, through the public API.
function ns.AddPlan(itemID, qty, addedBy)
  itemID, qty = tonumber(itemID), math.max(1, math.floor(tonumber(qty) or 1))
  if not itemID then return end
  -- one plan per item: adding again raises its quantity
  for _, p in ipairs(ns.Plans()) do
    if p.itemID == itemID then
      p.qty = p.qty + qty
      ns.Fire("SUB_PLAN_CHANGED")
      return p, false
    end
  end
  local book = ns.PlanBook()
  local plan = { id = book.nextPlanID, itemID = itemID, qty = qty, made = 0, overrides = {}, created = time(),
    addedBy = addedBy }
  book.nextPlanID = book.nextPlanID + 1
  table.insert(book.plans, plan)
  ns.Fire("SUB_PLAN_CHANGED")
  return plan, true
end
```

Also update the `plans` comment in `CHAR_DEFAULTS` to `{ id, itemID, qty, made, overrides = { [itemID] = "buy"|"make" }, created, addedBy }`, and the `lists` comment in `DEFAULTS` to `{ { id, name, items = { { itemID, target, addedBy } } } }`.

`Lists.lua`, `ns.CreateList`: change the signature to `function ns.CreateList(name, items, noSelect)` and the line `ns.db.selectedList = id` to:

```lua
  if not noSelect then ns.db.selectedList = id end
```

`Lists.lua`, `ns.SetListTarget`: change the signature to `function ns.SetListTarget(listID, itemID, target, addedBy)` and the insert line to:

```lua
    table.insert(l.items, { itemID = itemID, target = target, addedBy = addedBy })
```

Add a comment line above it: `-- addedBy (optional): the add-on that added a new item, through the public API.`

`Lists.lua`, `ns.AddToList`: change the signature to `function ns.AddToList(listID, itemID, addedBy)` and the call to `ns.SetListTarget(listID, itemID, ns.DefaultTarget(itemID), addedBy)`.

`Lists.lua`, `ns.ListRows`: in the `local row = { ... }` constructor add `addedBy = it.addedBy,` after `target = it.target,`.

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 5: Commit**

```bash
git add Core.lua Lists.lua tests/api.py
git commit -m "Plans and lists remember addedBy; CreateList can skip selecting"
```

---

### Task 5: API.lua foundation: table, argument checks, readiness, callbacks

**Goal:** Create `API.lua` with the `Subassembly.API.v1` table, `MINOR`, `IsReady`, the shared argument validators, and the CallbackHandler registry with the five forwarded events, and load it from the toc.

**Files:**
- Create: `API.lua`
- Modify: `Subassembly.toc` (add `API.lua` after `Lists.lua`)
- Test: `tests/api.py`

**Acceptance Criteria:**
- [ ] `Subassembly.API.v1.MINOR == 1`. `RegisterCallback`, `UnregisterCallback`, `UnregisterAllCallbacks` and `IsReady` are functions.
- [ ] In a `"loaded"` session, `IsReady()` is false. After `PLAYER_LOGIN`, a handler registered for `READY` runs exactly once, `IsReady()` is true inside it, and it receives `"READY"` as its first argument.
- [ ] `PLANS_CHANGED` fires on `ns.AddPlan` and `LISTS_CHANGED` on a list change. `CRAFT_LOG_UPDATED` gets `(event, 2841)` on a Smelt Bronze cast and `(event, nil)` on `SUB_CRAFT_LOGGED` with no entry.
- [ ] `SUB_RECIPES_CHANGED` twice plus `SUB_SETTINGS_CHANGED` once in the same frame produce exactly one `RECIPES_CHANGED` after `FlushTimers()`.
- [ ] A handler that raises doesn't stop a second handler for the same event, and its error lands in `HANDLER_ERRORS`.
- [ ] No events reach consumers before ready.

**Verify:** `uv run --with lupa python3 tests/api.py | tail -1` → `api passed`

**Steps:**

- [ ] **Step 1: Write the failing tests.** In `tests/api.py`, before the final `print()`:

```python
print("Foundation: table, readiness, events")
early = new_session("loaded")
E = early.eval
check("v1 table with MINOR 1", E("Subassembly.API.v1.MINOR") == 1)
for fn in ("RegisterCallback", "UnregisterCallback", "UnregisterAllCallbacks", "IsReady"):
    check(f"{fn} is a function", E(f"type(Subassembly.API.v1.{fn})") == "function")
check("not ready before PLAYER_LOGIN", E("Subassembly.API.v1.IsReady()") is False)
E("""function()
  local api = Subassembly.API.v1
  CONS = {}; READYS = {}; SEEN = {}
  api.RegisterCallback(CONS, 'READY', function(ev) table.insert(READYS, { ev, api.IsReady() }) end)
  api.RegisterCallback(CONS, 'PLANS_CHANGED', function(ev) table.insert(SEEN, ev) end)
  NS.AddPlan(4375, 1)
end""")()
check("no events before ready", E("#SEEN") == 0, E("#SEEN"))
E("function() FireEvent('PLAYER_LOGIN'); FlushTimers() end")()
check("READY fires once", E("#READYS") == 1, E("#READYS"))
check("READY handler gets the event name and sees IsReady", E("READYS[1][1]") == "READY" and E("READYS[1][2]") is True)

E("""function()
  local api = Subassembly.API.v1
  GOT = {}
  local function rec(ev, ...) table.insert(GOT, { ev, ... }) end
  for _, ev in ipairs({ 'PLANS_CHANGED', 'LISTS_CHANGED', 'CRAFT_LOG_UPDATED', 'RECIPES_CHANGED' }) do
    api.RegisterCallback(GOT, ev, rec)
  end
end""")()
E("function() NS.AddPlan(4375, 1) end")()
check("PLANS_CHANGED forwarded", E("GOT[#GOT][1]") == "PLANS_CHANGED")
E("function() NS.CreateList('E', nil, true); FlushTimers() end")()
check("LISTS_CHANGED forwarded", E("GOT[#GOT][1]") == "LISTS_CHANGED")
E("function() NS.Fire('SUB_CRAFT_LOGGED', { o = 2841 }) end")()
check("CRAFT_LOG_UPDATED with the itemID", E("GOT[#GOT][1]") == "CRAFT_LOG_UPDATED" and E("GOT[#GOT][2]") == 2841)
E("function() NS.Fire('SUB_CRAFT_LOGGED') end")()
check("CRAFT_LOG_UPDATED nil for many", E("GOT[#GOT][1]") == "CRAFT_LOG_UPDATED" and E("GOT[#GOT][2]") is None)
E("""function()
  N0 = #GOT
  NS.Fire('SUB_RECIPES_CHANGED'); NS.Fire('SUB_RECIPES_CHANGED'); NS.Fire('SUB_SETTINGS_CHANGED')
  NBEFORE = #GOT
  FlushTimers()
end""")()
check("RECIPES_CHANGED waits for the next frame", E("NBEFORE") == E("N0"))
recipes_events = E("function() local n = 0 for i = N0 + 1, #GOT do if GOT[i][1] == 'RECIPES_CHANGED' then n = n + 1 end end return n end")()
check("RECIPES_CHANGED coalesced to one", recipes_events == 1, recipes_events)
E("""function()
  local api = Subassembly.API.v1
  BAD, GOOD = {}, {}; HANDLER_ERRORS = {}; OKRAN = false
  api.RegisterCallback(BAD, 'LISTS_CHANGED', function() error('boom') end)
  api.RegisterCallback(GOOD, 'LISTS_CHANGED', function() OKRAN = true end)
  NS.Fire('SUB_LISTS_CHANGED')
end""")()
check("a failing handler doesn't stop the others", E("OKRAN") is True and E("#HANDLER_ERRORS") == 1)
```

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/api.py`
Expected: an error indexing nil `Subassembly`.

- [ ] **Step 3: Implement `API.lua`.**

```lua
-- Public API for other add-ons: Subassembly.API.v1. The contract (shapes, units, reason codes,
-- events, stability rules) is docs/API.md; change it only by adding, and raise MINOR when you
-- do. This file is a thin adapter over ns.*: argument checks, copies, attribution, the chat
-- notice and event forwarding. No planning logic lives here.
--
-- Errors: a caller's mistake raises error(msg, level) at the caller's line. Validators below
-- raise at level 3 (validator -> API function -> caller); API functions raise at level 2.
-- Never `return f()` where f can raise: a tail call drops a frame and blames the wrong line.
local _, ns = ...

local CallbackHandler = LibStub("CallbackHandler-1.0")

---@class SubassemblyAPIv1
local api = { MINOR = 1 }

Subassembly = Subassembly or {}
Subassembly.API = Subassembly.API or {}
Subassembly.API.v1 = api

local PREFIX = "Subassembly API: "
local floor = math.floor

-- ---------------------------------------------------------------------------------------------
-- Readiness and callbacks
-- ---------------------------------------------------------------------------------------------
local callbacks = CallbackHandler:New(api)
local ready = false

---True once saved variables are loaded and the character is known (after PLAYER_LOGIN).
---@return boolean
function api.IsReady() return ready end

ns.On("SUB_LOGIN", function()
  ready = true
  callbacks:Fire("READY")
end)

local function forward(event, ...)
  if ready then callbacks:Fire(event, ...) end
end
ns.On("SUB_PLAN_CHANGED", function() forward("PLANS_CHANGED") end)
ns.On("SUB_LISTS_CHANGED", function() forward("LISTS_CHANGED") end)
ns.On("SUB_CRAFT_LOGGED", function(entry) forward("CRAFT_LOG_UPDATED", entry and entry.o or nil) end)

-- Recipes, Master Chef and the alt-recipes setting: at most one RECIPES_CHANGED per frame.
local recipesQueued = false
local function recipesChanged()
  if recipesQueued then return end
  recipesQueued = true
  C_Timer.After(0, function()
    recipesQueued = false
    forward("RECIPES_CHANGED")
  end)
end
ns.On("SUB_RECIPES_CHANGED", recipesChanged)
ns.On("SUB_SETTINGS_CHANGED", recipesChanged)

-- ---------------------------------------------------------------------------------------------
-- Argument checks (each raises at level 3: the API function's caller)
-- ---------------------------------------------------------------------------------------------
local function checkCaller(caller)
  if type(caller) ~= "string" or caller == "" then
    error(PREFIX .. "the first argument must be your add-on's name (a non-empty string)", 3)
  end
end

-- itemID, numeric string, item link or "item:N..." -> positive integer itemID, else nil.
local function toItemID(item)
  local id
  if type(item) == "number" then
    id = item
  elseif type(item) == "string" then
    id = tonumber(item) or tonumber(item:match("item:(%d+)"))
  end
  if not id or id <= 0 or id ~= floor(id) then return nil end
  return id
end

local function checkItem(item)
  local id = toItemID(item)
  if not id then
    error(PREFIX .. "item must be an itemID, an item link or an \"item:N\" string (got " .. tostring(item) .. ")", 3)
  end
  return id
end

-- nil -> default; a number is floored, then clamped to 1..max; anything else raises.
local function checkLimit(v, default, max, name)
  if v == nil then return default end
  if type(v) ~= "number" then error(PREFIX .. name .. " must be a number", 3) end
  return math.max(1, math.min(max, floor(v)))
end

local function checkWriteReady()
  if not ready then
    error(PREFIX .. "not ready yet: wait for IsReady() or the READY callback", 3)
  end
end
```

Tasks 6 and 7 append to this same file, so the validators and `ready` stay file locals. Nothing internal is put on `api` or `ns`.

Then in `Subassembly.toc`, add a line `API.lua` directly after `Lists.lua` (before `UIWidgets.lua`).

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 5: Commit**

```bash
git add API.lua Subassembly.toc tests/api.py
git commit -m "API: Subassembly.API.v1 table, readiness, callbacks"
```

---

### Task 6: API reads

**Goal:** Implement `GetItemCost`, `GetBreakEven`, `GetCraftHistory`, `GetCraftedItems`, `CanCraft`, `GetPlans`, `GetLists` and `GetOpportunities` exactly as the spec's "Read API" section defines them.

**Files:**
- Modify: `API.lua` (append a "Reads" section)
- Test: `tests/api.py`

**Acceptance Criteria:**
- [ ] Every read returns nil before ready, and raises a `"Subassembly API: "` error for a bad caller or item, blamed on the calling line (the error message contains the caller chunk's name).
- [ ] After a logged Smelt Bronze cast (each 150), `GetItemCost(c, 2841)` returns `lastCrafted = {each=150, how="then"}` with a `time`, `avgCrafted = {each=150, window="30 days"}`, `makeNow = {each=135, recipeID=2659}`, `buyNow = {each=195, source="AH"}`, `sellNow = {each=185, source="AH"}`.
- [ ] `GetItemCost` accepts the item as `"2841"`, as an item link, and as `"item:2841:0"`.
- [ ] `GetItemCost(c, 2592)` (wool: never crafted, no recipe) returns a table with `itemID` and no `lastCrafted`, `avgCrafted` or `makeNow` (it still has `buyNow`/`sellNow` from its AH price).
- [ ] `GetBreakEven(c, 2841, "lastCrafted") == 158`: `floor(158 * 0.95) >= 150` and `floor(157 * 0.95) < 150`. An unknown basis raises. A basis with no value returns nil.
- [ ] `GetCraftHistory(c, 2841)` has `made == 2`, one batch with `characterKey == "Player-1-0000AAAA"`, `character` set, `recipeID == 2659`, `time`, and `reagents`. A never-crafted item returns nil. `maxBatches = 0` clamps to 1.
- [ ] `CanCraft(c, 2841)` returns one entry `{recipeID=2659, crafterKey="Player-1-0000AAAA", crafter=<name>, prof=...}`. `CanCraft(c, 2592)` returns nil.
- [ ] `GetPlans`, `GetLists`, `GetCraftedItems` and `GetOpportunities` return copies: changing them leaves `SubassemblyDB` and the plans unchanged.
- [ ] `GetOpportunities(c, 2)` returns 2 rows with `yield`, all with a non-nil `profit`, sorted by profit descending.

**Verify:** `uv run --with lupa python3 tests/api.py | tail -1` → `api passed`

**Steps:**

- [ ] **Step 1: Write the failing tests.** In `tests/api.py`, before the final `print()`. The main session `lua` already has one Smelt Bronze craft logged (Task 3's tests), with the result `n = 2`:

```python
print("Reads")
A = "Subassembly.API.v1"
L(f"function() API = {A} end")()
fresh = new_session("loaded")
check("GetItemCost before ready: nil", fresh.eval("Subassembly.API.v1.GetItemCost('T', 2841)") is None)
check("GetPlans before ready: nil", fresh.eval("Subassembly.API.v1.GetPlans('T')") is None)

c = L("API.GetItemCost('T', 2841)")
check("lastCrafted 150 'then'", c.lastCrafted.each == 150 and c.lastCrafted.how == "then" and c.lastCrafted.time is not None)
check("avgCrafted 150 over 30 days", c.avgCrafted.each == 150 and c.avgCrafted.window == "30 days")
check("makeNow 135 by Smelt Bronze", c.makeNow.each == 135 and c.makeNow.recipeID == 2659, (c.makeNow.each, c.makeNow.recipeID))
check("buyNow 195 AH", c.buyNow.each == 195 and c.buyNow.source == "AH")
check("sellNow 185 AH", c.sellNow.each == 185 and c.sellNow.source == "AH", c.sellNow.each)
for arg in ('"2841"', '"|cff1eff00|Hitem:2841::::|h[Bronze Bar]|h|r"', '"item:2841:0"'):
    check(f"item argument {arg[:18]}…", L(f"API.GetItemCost('T', {arg}).itemID") == 2841)
w = L("API.GetItemCost('T', 2592)")
check("no craft data: itemID, no craft-based costs", w.itemID == 2592 and w.lastCrafted is None and w.makeNow is None)

check("break-even on last crafted 158", L("API.GetBreakEven('T', 2841, 'lastCrafted')") == 158)
check("break-even covers the cost", (158 * 95) // 100 >= 150 and (157 * 95) // 100 < 150)
check("break-even nil without a value", L("API.GetBreakEven('T', 2592, 'makeNow')") is None)

# caller errors, blamed on the calling chunk
blame = L("""function(src)
  local f = assert(load(src, '@caller.lua'))
  local ok, err = pcall(f)
  return ok, err
end""")
for src, label in (("Subassembly.API.v1.GetItemCost('', 2841)", "empty caller"),
                   ("Subassembly.API.v1.GetItemCost('T', 0)", "item 0"),
                   ("Subassembly.API.v1.GetItemCost('T', 2841.5)", "non-integer item"),
                   ("Subassembly.API.v1.GetItemCost('T', {})", "table item"),
                   ("Subassembly.API.v1.GetBreakEven('T', 2841, 'cheapest')", "unknown basis"),
                   ("Subassembly.API.v1.GetCraftHistory('T', 2841, 'ten')", "non-number limit")):
    ok, err = blame(src)
    check(f"caller error: {label}", ok is False and "Subassembly API: " in str(err) and "caller.lua:" in str(err), err)

h = L("API.GetCraftHistory('T', 2841)")
check("history made 2", h.made == 2, h.made)
b = h.batches[1]
check("batch shape", b.characterKey == "Player-1-0000AAAA" and b.character and b.recipeID == 2659 and b.time and b.reagents[1].itemID)
check("history of never-crafted: nil", L("API.GetCraftHistory('T', 7506)") is None)
check("maxBatches 0 clamps to 1", L("#API.GetCraftHistory('T', 2841, 0).batches") == 1)
check("crafted items list bronze", L("API.GetCraftedItems('T')[1].itemID") == 2841)

cc = L("API.CanCraft('T', 2841)")
check("CanCraft bronze", cc[1].recipeID == 2659 and cc[1].crafterKey == "Player-1-0000AAAA" and cc[1].crafter and cc[1].prof)
check("CanCraft wool: nil", L("API.CanCraft('T', 2592)") is None)

L("function() NS.ClearAllPlans(); NS.AddPlan(4375, 1, 'X'); LR = NS.CreateList('R', nil, true); NS.SetListTarget(LR.id, 4375, 3) end")()
check("GetPlans shape", L("API.GetPlans('T')[1].itemID") == 4375 and L("API.GetPlans('T')[1].addedBy") == "X")
L("function() API.GetPlans('T')[1].qty = 999; local ls = API.GetLists('T'); ls[#ls].items[1].target = 999 end")()
check("GetPlans is a copy", L("NS.Plans()[1].qty") == 1)
check("GetLists is a copy", L("LR.items[1].target") == 3)

ops = L("API.GetOpportunities('T', 2)")
check("opportunities limited to 2", L("#API.GetOpportunities('T', 2)") == 2)
check("opportunity rows have yield and profit", ops[1].yield and ops[1].profit is not None and ops[2].profit is not None)
check("sorted by profit", ops[1].profit >= ops[2].profit)
L("function() NS.ClearAllPlans(); NS.DeleteList(LR.id); FlushTimers() end")()
```

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/api.py`
Expected: an error calling nil `GetItemCost`.

- [ ] **Step 3: Implement.** Append to `API.lua`:

```lua
-- ---------------------------------------------------------------------------------------------
-- Reads. Every read returns nil before ready (after checking its arguments).
-- ---------------------------------------------------------------------------------------------
local function round(x) return x and floor(x + 0.5) or nil end

local function charName(key)
  local n = key and ns.CharName(key)
  if n == "?" then return nil end
  return n
end

-- Unrounded costs per unit; GetItemCost rounds a copy, GetBreakEven uses these.
local function rawCosts(id)
  local c = { itemID = id }
  local each, t, how = ns.LastCrafted(id)
  if t then c.lastCrafted = { each = each, time = t, how = each and how or nil } end
  local avg, window = ns.AvgCrafted(id)
  if avg then c.avgCrafted = { each = avg, window = window } end
  local make, recipeID = ns.Planner.MakeCost(ns.PlannerContext(), id)
  if make then c.makeNow = { each = make, recipeID = recipeID } end
  local buy, bsrc = ns.BuyUnit(id, 1)
  if buy then c.buyNow = { each = buy, source = bsrc } end
  local sell, ssrc = ns.SellUnit(id)
  if sell then c.sellNow = { each = sell, source = ssrc } end
  return c
end

---@class SubassemblyCost
---@field each number|nil copper per unit
---@class SubassemblyItemCost
---@field itemID number
---@field lastCrafted {each: number|nil, time: number, how: "then"|"now"|nil}|nil
---@field avgCrafted {each: number, window: "30 days"|"all time"}|nil
---@field makeNow {each: number, recipeID: number}|nil
---@field buyNow {each: number, source: "AH"|"vendor"|"quote"}|nil
---@field sellNow {each: number, source: "AH"|"vendor"}|nil

---Every cost Subassembly knows for one unit of an item. Fields are nil when unknown.
---@param caller string your add-on's name
---@param item number|string itemID, item link or "item:N"
---@return SubassemblyItemCost|nil
function api.GetItemCost(caller, item)
  checkCaller(caller)
  local id = checkItem(item)
  if not ready then return nil end
  local c = rawCosts(id)
  for _, k in ipairs({ "lastCrafted", "avgCrafted", "makeNow", "buyNow", "sellNow" }) do
    if c[k] then c[k].each = round(c[k].each) end
  end
  return c
end

local BASES = { lastCrafted = true, avgCrafted = true, makeNow = true, buyNow = true }

---The listing price whose proceeds after the AH cut cover the chosen cost. Deposit not included.
---@param caller string
---@param item number|string
---@param basis "lastCrafted"|"avgCrafted"|"makeNow"|"buyNow"
---@return number|nil copper
function api.GetBreakEven(caller, item, basis)
  checkCaller(caller)
  local id = checkItem(item)
  if not BASES[basis] then
    error(PREFIX .. "basis must be \"lastCrafted\", \"avgCrafted\", \"makeNow\" or \"buyNow\" (got " .. tostring(basis) .. ")", 2)
  end
  if not ready then return nil end
  local b = rawCosts(id)[basis]
  if not (b and b.each) then return nil end
  return math.ceil(b.each / ns.AH_CUT - 1e-6)
end

---One item's craft history from the account-wide craft log. nil when never crafted.
---@param caller string
---@param item number|string
---@param maxBatches number|nil newest batches to return, default 20, clamped to 1..500
---@return table|nil
function api.GetCraftHistory(caller, item, maxBatches)
  checkCaller(caller)
  local id = checkItem(item)
  local limit = checkLimit(maxBatches, 20, 500, "maxBatches")
  if not ready then return nil end
  local h = ns.CraftHistory(id)
  if h.made == 0 then return nil end
  local out = { itemID = id, made = h.made, recent = h.recent, avgEach = round(h.avgEach),
    avgWindow = h.avgWindow, batches = {}, days = {} }
  for i = 1, math.min(#h.batches, limit) do
    local b = h.batches[i]
    local reagents = {}
    for j, g in ipairs(b.reagents) do
      reagents[j] = { itemID = g.itemID, qty = g.qty, cost = round(g.cost), priced = g.priced, now = g.now and true or false }
    end
    out.batches[i] = { time = b.t, last = b.last, characterKey = b.char, character = charName(b.char),
      recipeID = b.recipe, crafts = b.crafts, made = b.made, cost = round(b.cost), each = round(b.each),
      how = b.how, reagents = reagents }
  end
  for i, d in ipairs(h.days) do
    out.days[i] = { day = d.day, time = d.t, made = d.made, cost = round(d.cost), each = round(d.each), how = d.how }
  end
  return out
end

---Every item in the craft log, most recently crafted first.
---@param caller string
---@return {itemID: number, made: number, recent: number, last: number}[]|nil
function api.GetCraftedItems(caller)
  checkCaller(caller)
  if not ready then return nil end
  local out = {}
  for i, it in ipairs(ns.CraftLogItems()) do
    out[i] = { itemID = it.itemID, made = it.made, recent = it.recent, last = it.last }
  end
  return out
end

---Usable recipes that make the item (this character's, plus alts' with "use alt recipes" on).
---@param caller string
---@param item number|string
---@return {recipeID: number, crafter: string|nil, crafterKey: string, prof: string|nil}[]|nil
function api.CanCraft(caller, item)
  checkCaller(caller)
  local id = checkItem(item)
  if not ready then return nil end
  local rs = ns.RecipesFor(id)
  if #rs == 0 then return nil end
  local out = {}
  for i, r in ipairs(rs) do
    out[i] = { recipeID = r.recipeID, crafterKey = r.crafter, crafter = charName(r.crafter),
      prof = r.recipe and r.recipe.prof }
  end
  return out
end

---The current plan book. Plan ids are only valid within it: key on itemID.
---@param caller string
---@return {id: number, itemID: number, qty: number, made: number, addedBy: string|nil, created: number|nil}[]|nil
function api.GetPlans(caller)
  checkCaller(caller)
  if not ready then return nil end
  local out = {}
  for i, p in ipairs(ns.Plans()) do
    out[i] = { id = p.id, itemID = p.itemID, qty = p.qty, made = p.made or 0, addedBy = p.addedBy, created = p.created }
  end
  return out
end

---Every list (account-wide), with its items' targets.
---@param caller string
---@return {id: number, name: string, items: {itemID: number, target: number, addedBy: string|nil}[]}[]|nil
function api.GetLists(caller)
  checkCaller(caller)
  if not ready then return nil end
  local out = {}
  for i, l in ipairs(ns.Lists()) do
    local items = {}
    for j, it in ipairs(l.items) do items[j] = { itemID = it.itemID, target = it.target, addedBy = it.addedBy } end
    out[i] = { id = l.id, name = l.name, items = items }
  end
  return out
end

---The most profitable recipes you can use, best profit first. Money is PER CRAFT. Expensive:
---ranks every known recipe; don't call it per frame or per tooltip.
---@param caller string
---@param limit number|nil default 50, clamped to 1..500
---@return table[]|nil
function api.GetOpportunities(caller, limit)
  checkCaller(caller)
  local n = checkLimit(limit, 50, 500, "limit")
  if not ready then return nil end
  local out = {}
  for _, r in ipairs(ns.Planner.Opportunities(ns.PlannerContext(), ns.KnownRecipes())) do
    if r.profit then
      out[#out + 1] = { itemID = r.itemID, recipeID = r.recipeID, yield = r.yield, cost = round(r.cost),
        sell = round(r.sell), profit = round(r.profit), margin = r.margin, chainCost = round(r.chainCost),
        chainProfit = round(r.chainProfit) }
      if #out >= n then break end
    end
  end
  return out
end
```

`Planner.Opportunities` sorts nil-profit rows last, so stopping at `n` profitable rows keeps the best-first order.

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`. If a caller-error check fails because the message lacks `caller.lua:`, look for a tail call in the failing function (Global Constraints).

- [ ] **Step 5: Commit**

```bash
git add API.lua tests/api.py
git commit -m "API: reads (costs, break-even, craft history, recipes, plans, lists, opportunities)"
```

---

### Task 7: API writes, chat notice, show calls

**Goal:** Implement `AddPlan`, `AddToList`, `ShowWindow` and `ShowCraftLog` as the spec's "Write API" defines them, with the per-frame batched chat notice.

**Files:**
- Modify: `API.lua` (append a "Writes" section)
- Test: `tests/api.py`

**Acceptance Criteria:**
- [ ] Writes before ready raise. A bad `qty` (0, 10001, 2.5, "3") or `target` (0, 100001, 1.5) raises. A nil or empty `list` raises.
- [ ] `AddPlan(c, 2841, 3)` with no existing plan returns `(planID, 4)`: rounded up to whole crafts of yield 2. The plan has `addedBy == c`. A second `AddPlan(c, 2841, 1)` returns `(sameID, 6)` and doesn't re-attribute.
- [ ] `AddPlan(c, 2592, 1)` returns `nil, "not_craftable"` and creates no plan.
- [ ] `AddToList(c, 4375, nil, "Gizmos")` creates list "Gizmos" without changing `selectedList`, adds the item at `ns.DefaultTarget(4375)` with `addedBy == c`, and returns `(listID, target)`.
- [ ] `AddToList(c, 4375, 7, "Gizmos")` sets the target to 7 and returns `(listID, 7)`. `AddToList(c, 4375, nil, "Gizmos")` changes nothing and returns `(listID, 7)`.
- [ ] `AddToList(c, 4375, nil, 9999)` returns `nil, "no_list"`. `AddToList(c, 2592, nil, "New")` returns `nil, "not_craftable"` and creates no list.
- [ ] Writes made in one frame print nothing until `FlushTimers()`, then exactly one line per caller per kind, each starting with `Subassembly:`. A no-op call prints nothing.
- [ ] `ShowWindow(c)` shows `SubassemblyFrame`. `ShowCraftLog(c, 2841)` shows `SubassemblyCraftLogFrame`. Both raise before ready.

**Verify:** `uv run --with lupa python3 tests/api.py | tail -1` → `api passed`

**Steps:**

- [ ] **Step 1: Write the failing tests.** In `tests/api.py`, before the final `print()`:

```python
print("Writes")
check("write before ready raises", fresh.eval("function() return pcall(Subassembly.API.v1.AddPlan, 'T', 2841, 1) end")()[0] is False)
for args, label in (("'T', 2841, 0", "qty 0"), ("'T', 2841, 10001", "qty 10001"), ("'T', 2841, 2.5", "qty 2.5"),
                    ("'T', 2841, '3'", "qty string")):
    check(f"AddPlan raises on {label}", L(f"function() return pcall(API.AddPlan, {args}) end")()[0] is False)
for args, label in (("'T', 4375, 0, 'L'", "target 0"), ("'T', 4375, 100001, 'L'", "target 100001"),
                    ("'T', 4375, 1.5, 'L'", "target 1.5"), ("'T', 4375, nil, nil", "nil list"), ("'T', 4375, nil, ''", "empty list")):
    check(f"AddToList raises on {label}", L(f"function() return pcall(API.AddToList, {args}) end")()[0] is False)

L("function() NS.ClearAllPlans(); FlushTimers(); printed = {} end")()
r1 = L("function() return API.AddPlan('Tester', 2841, 3) end")()
check("AddPlan rounds up to whole crafts", r1[1] == 4, r1)
check("new plan attributed", L("NS.Plans()[1].addedBy") == "Tester")
r2 = L("function() return API.AddPlan('Other', 2841, 1) end")()
check("raise returns the same plan and the total", r2[0] == r1[0] and r2[1] == 6, r2)
check("raise doesn't re-attribute", L("NS.Plans()[1].addedBy") == "Tester")
r3 = L("function() return API.AddPlan('Tester', 2592, 1) end")()
check("not craftable", r3 == (None, "not_craftable") and L("#NS.Plans()") == 1, r3)

L("function() SEL1 = SubassemblyDB.selectedList; NLISTS = #NS.Lists() end")()
a1 = L("function() return API.AddToList('Tester', 4375, nil, 'Gizmos') end")()
check("list created by name, item added at a craft's worth",
      a1[0] is not None and a1[1] == L("NS.DefaultTarget(4375)") and L("#NS.Lists()") == L("NLISTS") + 1, a1)
check("created list not selected", L("SubassemblyDB.selectedList") == L("SEL1"))
check("list item attributed", L(f"NS.GetList({a1[0]}).items[1].addedBy") == "Tester")
a2 = L("function() return API.AddToList('Tester', 4375, 7, 'Gizmos') end")()
check("target set", a2 == (a1[0], 7), a2)
L("function() FlushTimers(); printed = {} end")()
a3 = L(f"function() return API.AddToList('Tester', 4375, nil, {a1[0]}) end")()
L("function() FlushTimers() end")()
check("existing item, nil target: unchanged and silent", a3 == (a1[0], 7) and L("#printed") == 0, (a3, L("#printed")))
check("unknown list id", L("function() return API.AddToList('Tester', 4375, nil, 9999) end")() == (None, "no_list"))
L("function() NLISTS = #NS.Lists() end")()
check("not craftable creates no list",
      L("function() return API.AddToList('Tester', 2592, nil, 'New') end")() == (None, "not_craftable") and L("#NS.Lists()") == L("NLISTS"))

L("function() NS.ClearAllPlans(); FlushTimers(); printed = {} end")()
L("""function()
  API.AddPlan('A1', 2841, 2); API.AddPlan('A1', 4375, 1); API.AddPlan('A2', 7506, 1)
  NPRINT0 = #printed
  FlushTimers()
end""")()
check("nothing printed until the next frame", L("NPRINT0") == 0)
lines = list(L("printed").values())
check("one line per caller per kind", len(lines) == 2, lines)
check("lines name the caller", any("A1 added 2 plans" in l for l in lines) and any("A2 added a plan" in l for l in lines), lines)
check("lines carry the Subassembly prefix", all("Subassembly:" in l for l in lines), lines)

L("function() API.ShowWindow('T'); API.ShowCraftLog('T', 2841); FlushTimers() end")()
check("ShowWindow shows the planner", L("SubassemblyFrame:IsShown()") is True)
check("ShowCraftLog shows the craft log", L("SubassemblyCraftLogFrame:IsShown()") is True)
check("Show before ready raises", fresh.eval("function() return pcall(Subassembly.API.v1.ShowWindow, 'T') end")()[0] is False)
L("function() NS.ClearAllPlans(); for _, l in ipairs(NS.Lists()) do if l.name == 'Gizmos' then NS.DeleteList(l.id) end end; FlushTimers() end")()
```

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/api.py`
Expected: FAIL on the first "AddPlan raises" check (nil function), or an error calling nil `AddPlan`.

- [ ] **Step 3: Implement.** Append to `API.lua`:

```lua
-- ---------------------------------------------------------------------------------------------
-- Chat notice: writes in one frame are announced on the next, one line per caller per kind.
-- ---------------------------------------------------------------------------------------------
local KINDS = { "created", "plans", "raised", "listAdd", "listSet" }
local pending, flushQueued = {}, false

local function joinFew(list)
  local shown = {}
  for i = 1, math.min(#list, 5) do shown[i] = list[i] end
  local s = table.concat(shown, ", ")
  if #list > 5 then s = s .. ", …and " .. (#list - 5) .. " more" end
  return s
end

local function lineFor(caller, kind, list)
  local n = #list
  if kind == "created" then
    return ("%s created %s %s"):format(caller, n == 1 and "list" or "lists", joinFew(list))
  elseif kind == "plans" then
    return n == 1 and ("%s added a plan (%s)"):format(caller, list[1])
      or ("%s added %d plans (%s)"):format(caller, n, joinFew(list))
  elseif kind == "raised" then
    return n == 1 and ("%s raised a plan (%s)"):format(caller, list[1])
      or ("%s raised %d plans (%s)"):format(caller, n, joinFew(list))
  elseif kind == "listAdd" then
    return n == 1 and ("%s added %s"):format(caller, list[1])
      or ("%s added %d list items (%s)"):format(caller, n, joinFew(list))
  else -- listSet
    return n == 1 and ("%s set %s"):format(caller, list[1])
      or ("%s changed %d list targets (%s)"):format(caller, n, joinFew(list))
  end
end

local function flush()
  flushQueued = false
  local callers = {}
  for caller in pairs(pending) do callers[#callers + 1] = caller end
  table.sort(callers)
  for _, caller in ipairs(callers) do
    for _, kind in ipairs(KINDS) do
      local list = pending[caller][kind]
      if list then ns.Print(lineFor(caller, kind, list)) end
    end
  end
  wipe(pending)
end

local function note(caller, kind, text)
  local p = pending[caller] or {}
  pending[caller] = p
  p[kind] = p[kind] or {}
  table.insert(p[kind], text)
  if not flushQueued then
    flushQueued = true
    C_Timer.After(0, flush)
  end
end

-- ---------------------------------------------------------------------------------------------
-- Writes. They raise before ready (dropping a write quietly is worse than failing loudly).
-- ---------------------------------------------------------------------------------------------
local MAX_QTY, MAX_TARGET = 10000, 100000

local function isWhole(v, max) return type(v) == "number" and v == floor(v) and v >= 1 and v <= max end

---Plan `qty` of an item (rounded up to whole crafts). An existing plan for it is raised.
---@param caller string
---@param item number|string
---@param qty number whole number, 1..10000 items
---@return number|nil planID only valid in the current plan book (key on itemID)
---@return number|string total qty in items, or the reason: "not_craftable"
function api.AddPlan(caller, item, qty)
  checkCaller(caller)
  checkWriteReady()
  local id = checkItem(item)
  if not isWhole(qty, MAX_QTY) then
    error(PREFIX .. "qty must be a whole number from 1 to " .. MAX_QTY .. " (got " .. tostring(qty) .. ")", 2)
  end
  if #ns.RecipesFor(id) == 0 then return nil, "not_craftable" end
  local unit = ns.Planner.CraftUnit(ns.PlannerContext(), id)
  local add = math.ceil(qty / unit) * unit
  local plan, created = ns.AddPlan(id, add, caller)
  if created then
    note(caller, "plans", ("%s ×%d"):format(ns.ItemName(id), add))
  else
    note(caller, "raised", ("%s +%d, now ×%d"):format(ns.ItemName(id), add, plan.qty))
  end
  return plan.id, plan.qty
end

---Put an item on a list (by id, or by name: a new name creates the list, without selecting it).
---@param caller string
---@param item number|string
---@param target number|nil 1..100000; nil: a new item gets one craft's worth, an existing one keeps its target
---@param list number|string list id or name
---@return number|nil listID
---@return number|string the item's target, or the reason: "not_craftable" | "no_list"
function api.AddToList(caller, item, target, list)
  checkCaller(caller)
  checkWriteReady()
  local id = checkItem(item)
  if target ~= nil and not isWhole(target, MAX_TARGET) then
    error(PREFIX .. "target must be nil or a whole number from 1 to " .. MAX_TARGET .. " (got " .. tostring(target) .. ")", 2)
  end
  local l
  if type(list) == "number" then
    l = ns.GetList(list)
    if not l then return nil, "no_list" end
  elseif type(list) == "string" and list ~= "" then
    for _, x in ipairs(ns.Lists()) do
      if x.name == list then l = x break end
    end
  else
    error(PREFIX .. "list must be a list id or a non-empty list name", 2)
  end
  if #ns.RecipesFor(id) == 0 then return nil, "not_craftable" end
  if not l then
    l = ns.CreateList(list, nil, true)
    note(caller, "created", ("\"%s\""):format(l.name))
  end
  for _, it in ipairs(l.items) do
    if it.itemID == id then
      if target and target ~= it.target then
        ns.SetListTarget(l.id, id, target)
        note(caller, "listSet", ("%s's target to %d in \"%s\""):format(ns.ItemName(id), target, l.name))
      end
      return l.id, it.target
    end
  end
  local t = target or ns.DefaultTarget(id)
  ns.SetListTarget(l.id, id, t, caller)
  note(caller, "listAdd", ("%s to list \"%s\""):format(ns.ItemName(id), l.name))
  return l.id, t
end

---Open the planner. In combat it prints a notice and does nothing.
---@param caller string
function api.ShowWindow(caller)
  checkCaller(caller)
  checkWriteReady()
  ns.ShowWindow()
end

---Open the Craft Log on an item.
---@param caller string
---@param item number|string
function api.ShowCraftLog(caller, item)
  checkCaller(caller)
  checkWriteReady()
  local id = checkItem(item)
  ns.ShowCraftLog(id)
end
```

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 5: Commit**

```bash
git add API.lua tests/api.py
git commit -m "API: AddPlan, AddToList, Show calls, batched chat notice"
```

---

### Task 8: v1 contract test and "Added by" tooltips

**Goal:** Freeze the v1 surface in a contract test, and show `addedBy` in the Plans picker and the Lists view tooltips.

**Files:**
- Modify: `tests/api.py`
- Modify: `UI.lua:507-517` (plan menu rows)
- Modify: `UITabs.lua:589-613` (list row tooltip)

**Acceptance Criteria:**
- [ ] `tests/api.py` holds a frozen list of all 16 v1 functions plus `MINOR`, and checks each exists with the right type.
- [ ] It holds a frozen field list for each documented return shape and checks each field is present on a fully populated return (`GetItemCost` and its five sub-tables, `GetCraftHistory` + batch + reagent + day, `GetCraftedItems` row, `CanCraft` row, `GetPlans` row, `GetLists` row and item, `GetOpportunities` row).
- [ ] Hovering a plan row in the plan menu shows the item tooltip, plus "Added by X" when the plan has `addedBy`. Hovering a list row adds "Added by X" when set.
- [ ] smoke passes (UI code runs in the mock).

**Verify:** `uv run --with lupa python3 tests/api.py | tail -1` → `api passed`

**Steps:**

- [ ] **Step 1: Write the contract test.** In `tests/api.py`, before the final `print()`:

```python
print("v1 contract (frozen: removing or renaming anything here breaks consumers)")
V1_FUNCTIONS = ["IsReady", "RegisterCallback", "UnregisterCallback", "UnregisterAllCallbacks",
                "GetItemCost", "GetBreakEven", "GetCraftHistory", "GetCraftedItems", "CanCraft",
                "GetPlans", "GetLists", "GetOpportunities", "AddPlan", "AddToList", "ShowWindow", "ShowCraftLog"]
for fn in V1_FUNCTIONS:
    check(f"v1.{fn}", L(f"type(Subassembly.API.v1.{fn})") == "function")
check("v1.MINOR is a number", L("type(Subassembly.API.v1.MINOR)") == "number")

def has(t, fields, label):
    missing = [f for f in fields if t[f] is None]
    check(f"{label} fields", not missing, missing)

L("""function()
  NS.ClearAllPlans(); NS.AddPlan(2841, 2, 'C')
  LC = NS.CreateList('Contract', nil, true); NS.SetListTarget(LC.id, 2841, 4, 'C')
end""")()
c = L("API.GetItemCost('T', 2841)")
has(c, ["itemID", "lastCrafted", "avgCrafted", "makeNow", "buyNow", "sellNow"], "GetItemCost")
has(c.lastCrafted, ["each", "time", "how"], "lastCrafted")
has(c.avgCrafted, ["each", "window"], "avgCrafted")
has(c.makeNow, ["each", "recipeID"], "makeNow")
has(c.buyNow, ["each", "source"], "buyNow")
has(c.sellNow, ["each", "source"], "sellNow")
h = L("API.GetCraftHistory('T', 2841)")
has(h, ["itemID", "made", "recent", "avgEach", "avgWindow", "batches", "days"], "GetCraftHistory")
has(h.batches[1], ["time", "last", "character", "characterKey", "recipeID", "crafts", "made", "cost", "each", "how", "reagents"], "batch")
has(h.batches[1].reagents[1], ["itemID", "qty", "cost", "priced", "now"], "reagent")
has(h.days[1], ["day", "time", "made", "cost", "each", "how"], "day")
has(L("API.GetCraftedItems('T')[1]"), ["itemID", "made", "recent", "last"], "GetCraftedItems row")
has(L("API.CanCraft('T', 2841)[1]"), ["recipeID", "crafter", "crafterKey", "prof"], "CanCraft row")
has(L("API.GetPlans('T')[1]"), ["id", "itemID", "qty", "made", "addedBy", "created"], "GetPlans row")
lists = L("API.GetLists('T')")
contract_list = [l for l in lists.values() if l.name == "Contract"][0]
has(contract_list, ["id", "name", "items"], "GetLists row")
has(contract_list.items[1], ["itemID", "target", "addedBy"], "list item")
has(L("API.GetOpportunities('T', 1)[1]"), ["itemID", "recipeID", "yield", "cost", "sell", "profit", "margin", "chainCost", "chainProfit"], "opportunity row")
L("function() NS.ClearAllPlans(); NS.DeleteList(LC.id); FlushTimers() end")()
```

Then add the UI checks:

```python
print("Added by in tooltips")
L("""function()
  TIP = {}
  GameTooltip.AddLine = function(_, text) table.insert(TIP, tostring(text)) end
  GameTooltip.AddDoubleLine = function(_, a, b) table.insert(TIP, tostring(a) .. "=" .. tostring(b)) end
  NS.ClearAllPlans(); NS.AddPlan(2841, 2, 'Tipper'); NS.Recalc(); NS.ShowWindow(); FlushTimers()
  SubassemblyFrame.menu:Refresh() -- builds the plan menu's rows, as clicking the picker does
end""")()
tip = L("""function()
  TIP = {}
  for _, f in ipairs(ALLFRAMES()) do
    if f._addedByPlanRow then local s = f:GetScript('OnEnter'); if s then s(f) end end
  end
  for _, t in ipairs(TIP) do if t:find('Added by Tipper') then return true end end
  return false
end""")()
check("plan menu row tooltip names who added it", tip is True)
L("function() NS.ClearAllPlans(); FlushTimers() end")()
```

The `_addedByPlanRow` marker is set in Step 3 so the test can find the plan menu rows.

- [ ] **Step 2: Run to verify it fails.**

Run: `uv run --with lupa python3 tests/api.py`
Expected: the contract checks pass (Tasks 5-7 built the surface). "plan menu row tooltip names who added it" fails.

- [ ] **Step 3: Implement the tooltips.**

`UI.lua`, in the plan menu's refresh loop (the `elseif e then` branch that sets `row.icon`, `row.name`, `row.count`, `row.sel`), add after the `row.remove:SetScript(...)` line:

```lua
        row._addedByPlanRow = true
        row:SetScript("OnEnter", function(self)
          W.ItemTooltip(self, plan.itemID, plan.addedBy and { "Added by " .. plan.addedBy } or nil)
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
```

In the `if i == 1 then` ("All plans") branch, add `row:SetScript("OnEnter", nil)` so a reused row doesn't keep a stale plan tooltip.

`UITabs.lua`, in the list row's `OnEnter` handler, directly before `W.ItemTooltip(self, r.itemID, lines)`, add:

```lua
      if r.addedBy then lines[#lines + 1] = "Added by " .. r.addedBy end
```

- [ ] **Step 4: Run all suites.**

Run: `uv run --with lupa python3 tests/run.py | tail -1; uv run --with lupa python3 tests/smoke.py | tail -1; uv run --with lupa python3 tests/api.py | tail -1`
Expected: `all passed`, `smoke passed`, `api passed`

- [ ] **Step 5: Commit**

```bash
git add UI.lua UITabs.lua tests/api.py
git commit -m "API: v1 contract test; Added by in plan and list tooltips"
```

---

### Task 9: Documentation for addon authors

**Goal:** Write `docs/API.md` (the public contract) and link it from the README and the CurseForge description, and add an in-game API section to `docs/TESTING.md`.

**Files:**
- Create: `docs/API.md`
- Modify: `README.md` (layout table, docs links), `docs/CURSEFORGE_DESCRIPTION.md` (new "For addon authors" section before "Good to know"), `docs/TESTING.md` (new "Public API" section at the end)

**Acceptance Criteria:**
- [ ] `docs/API.md` documents, for every function in the v1 contract list: its signature, return shape, units and nil cases. It also documents the caller-name rule, item arguments, caller errors vs reason codes (`not_craftable`, `no_list`), readiness with the `IsReady()`-or-`READY` pattern, the plan-id caveat, the five events with handler arguments, the craft-unit rounding note, the per-craft units of `GetOpportunities`, and the stability promise (`MINOR`, v2).
- [ ] `docs/API.md` has a complete "below cost" example: OptionalDeps, the `api` lookup, the ready pattern, `GetBreakEven` with `"lastCrafted"` falling back to `"makeNow"`, and `ShowCraftLog` on click.
- [ ] Every field name in `docs/API.md` matches `tests/api.py`'s contract lists (`grep` each name).
- [ ] The README layout table lists `API.lua`, and the README links `docs/API.md`.
- [ ] The CurseForge description has a short "For addon authors" section linking to `docs/API.md` on GitHub (`https://github.com/42ndDesign/Subassembly/blob/main/docs/API.md`).
- [ ] `docs/TESTING.md` has a "Public API" section with copy-paste `/run` lines for each function.

**Verify:** `for f in GetItemCost GetBreakEven GetCraftHistory GetCraftedItems CanCraft GetPlans GetLists GetOpportunities AddPlan AddToList ShowWindow ShowCraftLog IsReady RegisterCallback not_craftable no_list RECIPES_CHANGED CRAFT_LOG_UPDATED; do grep -q "$f" docs/API.md || echo "missing $f"; done` → no output

**Steps:**

- [ ] **Step 1: Write `docs/API.md`.** Base it on the spec's Conventions, Readiness, Stability promise, Characters, Read API, Write API, Chat notice and Callbacks sections. Write it for a third-party addon author: second person, no internal names (`ns.*`, `SUB_*` events, file names). Use this structure:

  1. **Subassembly API (v1)**: one paragraph on what it offers, and that it is stable.
  2. **Getting started**: OptionalDeps, the lookup, and the ready pattern:
     ```lua
     -- ## OptionalDeps: Subassembly
     local api = Subassembly and Subassembly.API and Subassembly.API.v1
     if api then
       if api.IsReady() then start() else api.RegisterCallback(MyAddon, "READY", start) end
     end
     ```
  3. **Rules for every call**: caller name, item arguments, caller errors (they raise, blamed on your line) vs reason codes (`nil, reason`; treat unknown reasons as failure), money in copper rounded at the boundary, returned tables are copies, nil before ready, limits floored then clamped.
  4. **Costs**: `GetItemCost` (shape and each field's meaning, including the bank-alt note: craft-log data works on any character, `makeNow` needs a usable recipe), and `GetBreakEven`.
  5. **Craft history**: `GetCraftHistory`, `GetCraftedItems`, and the character fields (`character` vs `characterKey`).
  6. **Recipes, plans, lists, opportunities**: `CanCraft`, `GetPlans` (plan-id caveat), `GetLists`, `GetOpportunities` (per craft, expensive).
  7. **Adding work**: `AddPlan` (whole-craft rounding, including the first-usable-recipe note), `AddToList` (id or name, creation without selecting, target semantics), `ShowWindow`, `ShowCraftLog`, and what the player sees (the chat notice and "Added by").
  8. **Events**: the table from the spec with `(event, ...)` handler arguments, coalescing, and "keep handlers cheap".
  9. **Stability**: what may change within v1, `MINOR` feature tests, and v2.
  10. **Example: warn when a price is below cost**:
      ```lua
      local function breakEven(itemID)
        return api.GetBreakEven("MyAddon", itemID, "lastCrafted")
            or api.GetBreakEven("MyAddon", itemID, "makeNow")
      end
      -- in your row update:
      local be = breakEven(itemID)
      if be and postPrice < be then row:SetStatus("below cost") end
      -- in your tooltip:
      local c = api.GetItemCost("MyAddon", itemID)
      if c and c.lastCrafted and c.lastCrafted.each then
        GameTooltip:AddDoubleLine("Last crafted", GetMoneyString(c.lastCrafted.each))
      end
      -- on click:
      api.ShowCraftLog("MyAddon", itemID)
      ```

- [ ] **Step 2: README.** Add a row `| \`API.lua\` | Public API for other add-ons (\`Subassembly.API.v1\`), see docs/API.md |` to the layout table after the `Lists.lua` row. Add `[docs/API.md](docs/API.md) for the public API other add-ons can use` to the "See ..." sentence at the top.

- [ ] **Step 3: CurseForge description.** Before `## Good to know`, add:

```markdown
## For addon authors

Subassembly has a public API: what an item cost to craft (from the craft log), what it costs to
make now, craft history, recipes, plans and lists, plus calls to add plans and list items. Look
for `Subassembly.API.v1`. See the [API reference](https://github.com/42ndDesign/Subassembly/blob/main/docs/API.md).
```

- [ ] **Step 4: TESTING.md.** At the end, add a `## Public API` section with one `/run` line per function, each printing its result. For example:

```
/run local a=Subassembly.API.v1; print(a.IsReady(), a.MINOR)
/run local c=Subassembly.API.v1.GetItemCost("Test", 2841); print(c.lastCrafted and c.lastCrafted.each, c.makeNow and c.makeNow.each, c.sellNow and c.sellNow.each)
/run print(Subassembly.API.v1.GetBreakEven("Test", 2841, "makeNow"))
/run print(Subassembly.API.v1.AddPlan("Test", 2841, 3))     -- chat: "Test added a plan (Bronze Bar ×4)"
/run print(Subassembly.API.v1.AddToList("Test", 2841, nil, "API test"))
/run Subassembly.API.v1.ShowCraftLog("Test", 2841)
```

Include a line for each of the remaining functions (GetCraftHistory, GetCraftedItems, CanCraft, GetPlans, GetLists, GetOpportunities, ShowWindow), and a check that hovering the new plan in the plan menu shows "Added by Test". Use 2841 (Bronze Bar) or tell the tester to substitute an item they craft.

- [ ] **Step 5: Run the verify loop and all suites.**

Run the **Verify** command above, then all three test suites.
Expected: no "missing" output; `all passed`, `smoke passed`, `api passed`.

- [ ] **Step 6: Commit**

```bash
git add docs/API.md README.md docs/CURSEFORGE_DESCRIPTION.md docs/TESTING.md
git commit -m "Docs: public API reference, links, in-game checklist"
```
