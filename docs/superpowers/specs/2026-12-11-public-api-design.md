# Subassembly public API (v1): design

Date: 2026-12-11. Branch: `api-v1`. Ships as Subassembly 0.10.0.

## Goal

Give other addons a stable, documented way to read what Subassembly knows (what an item cost
to craft, what it costs to make now, the craft log, plans and lists) and to send work into it
(add a plan, add to a list). The aim is adoption: an API useful enough that other addons take
Subassembly as an optional dependency, and their users install it.

The first consumer is FirstListing (same author, separate repo), which will flag an auction
whose price has fallen below what the item cost to make. FirstListing's own changes get their
own spec in that repo, written against `docs/API.md`; they are out of scope here.

## Non-goals (v1)

- Driving crafts or the queue. `CraftRecipe` needs a hardware button press, so no API can do it.
- Exposing internals: cost tree nodes, the allocation, Make/Buy overrides, the `ns` table.
- Anything destructive: no remove, delete, rename or override from outside. Other addons can add
  to the player's data, never take it away. A later minor version may add removal if a real
  consumer needs it.
- A `PRICES_UPDATED` event. Subassembly has no internal signal for "AH prices changed" (its
  `SUB_SCAN_DONE` is a profession-window scan), and a hook into each price provider's scan
  would fire for some sources and not others. Consumers compute costs when they draw.

## Architecture

New file `API.lua`, listed in `Subassembly.toc` after `Lists.lua` and `CraftLog.lua` (it calls
into both) and before the UI files. It is a thin adapter over existing `ns.*` functions: argument
checks, item link to itemID conversion, copying, attribution, the chat notice and event
forwarding. No planning logic lives in it, so internals can keep changing behind a fixed
surface.

The global `Subassembly` is unused today. `API.lua` creates:

```lua
Subassembly = Subassembly or {}
Subassembly.API = Subassembly.API or {}
Subassembly.API.v1 = { MINOR = 1, ... }
```

A consumer:

```lua
-- ## OptionalDeps: Subassembly
local api = Subassembly and Subassembly.API and Subassembly.API.v1
if api then ... end
```

### Conventions (every function)

- **Caller name first.** A non-empty string, normally the calling addon's folder name. Used for
  `addedBy`, the chat notice and error messages.
- **Item arguments** accept an itemID (number) or an item link / `item:` string; both resolve to
  an itemID. Anything else is a caller error.
- **Caller errors** (wrong types, out-of-range numbers, unknown basis, a write before ready)
  raise `error(msg, 2)` so the error points at the caller's line. Messages start with
  `"Subassembly API: "`.
- **Missing data is not an error.** Reads return `nil`, or a table with `nil` fields.
- **Expected refusals** on writes return `nil, reason`. Reason strings are part of the contract;
  new ones may be added in a minor version, so callers must treat unknown reasons as failure.
- **Money** is copper, as integers (rounded to nearest). **Times** are `time()` seconds.
- **Returned tables are fresh copies.** Changing one never touches saved variables.
- **Readiness.** Saved variables exist from `PLAYER_LOGIN` (`SUB_LOGIN`). `api.IsReady()`
  reports it; the `READY` callback fires once at that point. Reads before ready return `nil`;
  writes before ready raise an error (silently dropping a write is worse than failing loudly).

### Stability promise

After 0.10.0, v1 only grows: new functions, new optional fields in returned tables, new reason
strings, new events. Each such addition raises `MINOR`, so callers can feature-test
(`if api.MINOR >= 2`). Renaming or removing a function or field, or changing what a field means,
requires a new `Subassembly.API.v2` table, with `v1` kept beside it.

## Read API

Every read returns `nil` when Subassembly isn't ready.

### Costs

```lua
api.GetItemCost(caller, item) -> nil | {
  itemID      = 12345,
  lastCrafted = { each = 1520, time = 1733400000, how = "then" } | nil,
  avgCrafted  = { each = 1480, window = "30 days" } | nil,   -- window: "30 days" | "all time"
  makeNow     = { each = 1390, recipeID = 9876 } | nil,
  buyNow      = { each = 2100, source = "AH" } | nil,        -- "AH" | "vendor" | "quote"
  sellNow     = { each = 1995, source = "AH" } | nil,        -- "AH" | "vendor"; after the AH cut
}
```

Returns the table whenever ready, even if every field is nil (so the caller can tell "no data"
from "not ready").

- `lastCrafted`: the last batch of this item in the account-wide craft log (`ns.LastCrafted`).
  Works on any character, including a bank alt with no professions. `how = "now"` means at
  least one reagent had no recorded price at craft time and was valued at today's price.
- `avgCrafted`: average cost each over the last 30 days of crafts, else over all time (the
  numbers `ns.CraftHistory` computes as `avgEach` / `avgWindow`).
- `makeNow`: cheapest cost each to make one now: the best usable recipe's reagents, each at its
  own cheapest of buy or make, divided by the recipe's expected yield. Only recipes this
  character knows, plus alts' when the "use alt recipes" option is on — the same rule the
  planner uses. A character with no recipes for the item gets `nil`.
- `buyNow`: `ns.BuyUnit(itemID, 1)`.
- `sellNow`: `ns.SellUnit(itemID)`: the lowest listing after the 5% AH cut, or the vendor sell
  price when that's higher.

```lua
api.GetBreakEven(caller, item, basis) -> copper | nil
```

`basis` is required: `"lastCrafted" | "avgCrafted" | "makeNow" | "buyNow"`; anything else is a
caller error. Returns the listing price whose proceeds after the AH cut cover that cost:
`ceil(cost / 0.95)` using Prices.lua's `AH_CUT` (exposed internally so the two can't drift).
`nil` when that basis has no value. The deposit is not included.

### Craft history

```lua
api.GetCraftHistory(caller, item, maxBatches) -> nil | {
  made, recent,                     -- units all time / last 30 days
  avgEach, avgWindow,
  batches = { {                     -- newest first, at most maxBatches (default 20, max 500)
    time, last, character, characterGUID, recipeID, crafts, made, cost, each, how,
    reagents = { { itemID, qty, cost, priced, now }, ... },
  }, ... },
  days = { { day = "YYYY-MM-DD", time, made, cost, each, how }, ... },   -- oldest first
}
```

`nil` when the item was never crafted. A copy of `ns.CraftHistory`, with `recipe` renamed
`recipeID` in the public shape. Internally characters are keyed by player GUID; the public shape
gives `characterGUID` (that key) and `character`, the display name Subassembly stored for it
(`SubassemblyDB.characters[key].name`), or `nil` if unknown.

```lua
api.GetCraftedItems(caller) -> { { itemID, made, recent, last }, ... }   -- newest first
```

### Recipes, plans, lists, opportunities

```lua
api.CanCraft(caller, item) -> nil | { { recipeID, crafter, crafterGUID, prof }, ... }
```

`nil` when no usable recipe makes the item (same rule as `makeNow`). `crafter` is the display
name and `crafterGUID` the key, as for craft history. Lets an addon show a
"Plan in Subassembly" button only where it would work.

```lua
api.GetPlans(caller) -> { { id, itemID, qty, made, addedBy, created }, ... }
api.GetLists(caller) -> { { id, name, items = { { itemID, target, addedBy }, ... } }, ... }
```

```lua
api.GetOpportunities(caller, limit) -> { {
  itemID, recipeID, cost, sell, profit, margin, chainCost, chainProfit,
}, ... }
```

`Planner.Opportunities` over the recipes this character can use, best profit first, at most
`limit` (default 50, max 500). The docs mark it expensive: it ranks every known recipe; don't
call it per frame or per tooltip.

## Write API

```lua
api.AddPlan(caller, item, qty) -> planID, totalQty | nil, "not_craftable"
```

- `qty`: integer, 1 to 10000; anything else is a caller error.
- Same behavior as the UI (`ns.AddPlan`): if a plan for the item exists, its quantity is raised;
  otherwise a plan is created. Recalc, events and saving happen exactly as for a click.
- `"not_craftable"` when `CanCraft` would return nil.
- A new plan stores `addedBy = caller`. A raised existing plan is not re-attributed.

```lua
api.AddToList(caller, item, target, list) -> listID, target | nil, "not_craftable"
```

- `list`: a list ID (number) or a name (string). A name with no matching list creates a list
  with that name. Name matching is exact (case-sensitive) and picks the first match.
- `target`: integer 1 to 100000, or `nil`. With `nil`, a new item gets one craft's worth
  (`ns.DefaultTarget`, as the UI does) and an existing item keeps its target. With a number, the
  item's target is set to it.
- `"not_craftable"`, as for `AddPlan`; Lists only hold things you make.
- A newly added item stores `addedBy = caller`.

```lua
api.ShowWindow(caller)            -- opens the planner (ns.ShowWindow)
api.ShowCraftLog(caller, item)    -- opens the Craft Log on that item (ns.ShowCraftLog)
```

Both raise an error in combat lockdown only if the underlying call would; they're plain frames.

### Chat notice

Writes are applied at once and announced. Writes in the same frame are collected and printed as
one line on the next frame (`C_Timer.After(0, ...)`), per caller:

```
Subassembly: FirstListing added 3 plans (Item A ×5, Item B ×2, Item C ×1)
Subassembly: FirstListing added Item D to list "Restock"
```

Item names use the cached name, else `item:12345`. Show calls print nothing.

### Showing `addedBy` in the UI

The Plans picker tooltip and the Lists view row tooltip gain an "Added by FirstListing" line
when `addedBy` is set. (The working tree is clean at 0.9.1, so this lands on the same branch.)

## Callbacks

`API.lua` embeds a CallbackHandler registry on `api`:
`api.RegisterCallback(obj, event, method)`, `api.UnregisterCallback(obj, event)`,
`api.UnregisterAllCallbacks(obj)`. CallbackHandler dispatches with error protection, so a
failing handler can't break Subassembly.

| Event | Args | Fired from |
|---|---|---|
| `READY` | — | `SUB_LOGIN` |
| `PLANS_CHANGED` | — | `SUB_PLAN_CHANGED` |
| `LISTS_CHANGED` | — | `SUB_LISTS_CHANGED` |
| `CRAFT_LOG_UPDATED` | `itemID` or `nil` | `SUB_CRAFT_LOGGED` (`nil` = many entries changed: price backfill) |
| `RECIPES_CHANGED` | — | `SUB_SCAN_DONE` |

Events pass no internal tables. Bursts of `PLANS_CHANGED` are not coalesced in v1; the docs say
handlers should be cheap or debounce.

## Internal changes

1. **`Planner.MakeCost(ctx, itemID) -> each, recipeID`**: cheapest make-only cost per unit (the
   root must be made, parts at their cheapest of buy or make), using expected yield. Shares a
   helper with `Planner.Opportunities`' per-recipe chain cost so the two agree. `nil` with no
   usable recipe or an unpriceable reagent.
2. **`ns.AvgCrafted(itemID) -> each, window`** in `CraftLog.lua`, cached per item like
   `LastCrafted`'s index; `CraftHistory` uses the same numbers. Caches clear on
   `SUB_CRAFT_LOGGED`. FirstListing calls `GetItemCost` for every visible row, so it must not
   scan the whole log per call.
3. **`ns.AH_CUT`** exported from `Prices.lua` (the local stays).
4. **`addedBy`** stored on plans (`ns.AddPlan` takes an optional third argument) and list items
   (`ns.SetListTarget` / `ns.AddToList` likewise). Old saved data has none; nothing migrates.

## Documentation

- **`docs/API.md`**: the contract. Every function, its return shape, reason codes, events,
  the stability rules, readiness, and a worked "below cost" example in the FirstListing style.
- **LuaLS annotations** (`---@class`, `---@param`, `---@return`) in `API.lua` for editor
  autocomplete.
- **CurseForge description**: a short "For addon authors" section linking to `docs/API.md`.
- **README**: `API.lua` in the layout table; link to `docs/API.md`.
- **CHANGELOG**: 0.10.0 entry.

## Testing

- `tests/run.py`: `Planner.MakeCost` on the Gnomish Universal Remote tree, including a part where
  buying is cheaper than making (make-only cost must still make the root), and agreement with
  `Opportunities`' `chainCost / yield`.
- `tests/api.py` (new, same lupa mock client as `smoke.py`):
  - every function's return shape on a populated mock;
  - reads before ready return nil; writes before ready raise;
  - a caller error for each bad-argument kind, and the error is reported at the caller's level;
  - `not_craftable` for both writes;
  - mutating a returned table leaves `SubassemblyDB` unchanged;
  - `addedBy` set on new plans and list items, not on raised existing plans;
  - several writes in one frame print one line per caller;
  - each callback fires with the documented arguments;
  - a list name that doesn't exist creates the list.
- **Contract test** (in `tests/api.py`): a frozen list of v1 function names and each return
  table's field names. Removing or renaming any fails the run.
- `docs/TESTING.md`: an in-game section with copy-paste `/run` lines for each function.

## Rollout

Work happens in the `api-v1` worktree (`../Subassembly-api`). The version bump to 0.10.0 and
the CHANGELOG entry come at merge time.
