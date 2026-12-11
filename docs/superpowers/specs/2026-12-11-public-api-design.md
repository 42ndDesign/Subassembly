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
- A `PRICES_UPDATED` event. Subassembly has no internal signal for "AH prices changed", and a
  hook into each price provider's scan would fire for some sources and not others. Consumers
  compute costs when they draw.

## Architecture

New file `API.lua`, listed in `Subassembly.toc` after `Lists.lua` and `CraftLog.lua` (it calls
into both) and before the UI files. It is a thin adapter over existing `ns.*` functions: argument
checks, item argument resolution, copying and reshaping, attribution, the chat notice and event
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

- **Caller name first.** A string of 1 to 64 characters with no `|`, normally the calling addon's folder name. Used for
  `addedBy`, the chat notice and error messages.
- **Item arguments**: a positive integer itemID; a numeric string (`"12345"`); an item link; or an
  `"item:12345..."` string. All resolve to an itemID. Zero, negative, non-integer, or anything
  else is a caller error.
- **Caller errors** (wrong types, out-of-range `qty`/`target`, unknown basis, empty list name, a bad caller name, a
  write before ready) raise `error(msg, 2)` so the error points at the caller's line. Messages
  start with `"Subassembly API: "`.
- **Missing data is not an error.** Reads return `nil`, or a table with `nil` fields.
- **Expected refusals** on writes return `nil, reason`. Reason strings are part of the contract;
  new ones may be added in a minor version, so callers must treat unknown reasons as failure.
- **Limits** (`maxBatches`, `limit`): a number is floored, then clamped to the documented range; a non-number
  other than `nil` is a caller error.
- **Money** is copper. Rounding to the nearest integer happens only at the API boundary, on the
  value returned; anything computed from a cost (break-even) uses the unrounded value.
  Ratios (`margin`) are not money and are not rounded. **Times** are `time()` seconds.
- **Returned tables are fresh copies.** Changing one never touches saved variables.

### Readiness

Subassembly is ready once it has handled `PLAYER_LOGIN` (its internal `SUB_LOGIN`): saved
variables are loaded and the current character is known. `api.IsReady()` reports it. The `READY`
callback fires once, at that moment; `IsReady()` is already true inside its handlers. A consumer
that loads later (load-on-demand, or registering after login) would miss it, so the documented
pattern is:

```lua
if api.IsReady() then start() else api.RegisterCallback(MyAddon, "READY", start) end
```

Reads before ready return `nil`. Writes before ready raise an error (silently dropping a write is
worse than failing loudly).

### Stability promise

After 0.10.0, v1 only grows: new functions, new optional fields in returned tables, new reason
strings, new events. Each such addition raises `MINOR`, so callers can feature-test
(`if api.MINOR >= 2`). Renaming or removing a function or field, or changing what a field means,
requires a new `Subassembly.API.v2` table, with `v1` kept beside it.

### Characters

Subassembly keys characters by player GUID, or by name for an alt known only through an
inventory addon. Wherever the API names a character it gives two fields: `...Key` (that internal
key, stable across sessions; usually a GUID, sometimes a name) and the display name
(`ns.CharName(key)`, with its `"?"` fallback mapped to `nil`).

## Read API

Every read returns `nil` when Subassembly isn't ready.

### Costs (per unit)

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
from "not ready"). All `each` values are per unit (per item, not per craft).

- `lastCrafted`: the last batch of this item in the account-wide craft log (`ns.LastCrafted`).
  Works on any character, including a bank alt with no professions. `how = "now"` means at
  least one reagent had no recorded price at craft time and was valued at today's price. When
  the item was crafted but a reagent has no price at all, `lastCrafted = { time = t }` with
  `each` and `how` nil. Never crafted: `lastCrafted = nil`.
- `avgCrafted`: average cost each over the last 30 days of crafts, else over all time (new
  `ns.AvgCrafted`, see Internal changes). Crafts whose cost can't be priced are left out.
- `makeNow`: cheapest cost each to make one now: the best usable recipe's reagents, each at its
  own cheapest of buy or make, divided by the recipe's expected yield (new `Planner.MakeCost`).
  Only recipes this character knows, plus alts' when the "use alt recipes" option is on — the
  same rule the planner uses. A character with no recipe for the item gets `nil`.
- `buyNow`: `ns.BuyUnit(itemID, 1)`.
- `sellNow`: `ns.SellUnit(itemID)`: the lowest listing after the 5% AH cut, or the vendor sell
  price when that's higher.

```lua
api.GetBreakEven(caller, item, basis) -> nil | copper
```

`basis` is required: `"lastCrafted" | "avgCrafted" | "makeNow" | "buyNow"`; anything else is a
caller error. Returns the lowest listing price whose proceeds after the AH cut
(`floor(price * AH_CUT)`, Prices.lua's cut, exported so the two can't drift) are at least the
basis's cost rounded up to whole copper.
`nil` when that basis has no `each`. The deposit is not included.

### Craft history

```lua
api.GetCraftHistory(caller, item, maxBatches) -> nil | {
  itemID, made, recent,             -- units: all time / last 30 days
  avgEach, avgWindow,               -- as avgCrafted; nil when nothing could be priced
  batches = { {                     -- newest first
    time, last, character, characterKey, recipeID, crafts, made, cost, each, how,
    reagents = { { itemID, qty, cost, priced, now }, ... },
  }, ... },
  days = { { day = "YYYY-MM-DD", time, made, cost, each, how }, ... },   -- oldest first
}
```

`nil` when not ready or when the item was never crafted (`ns.CraftHistory` reports `made == 0`).
`maxBatches` defaults to 20 and is clamped to 1–500; `days` is always complete.

Built from `ns.CraftHistory` with this mapping. Batch: `t → time`, `last → last`,
`char → characterKey` (plus `character`, the display name), `recipe → recipeID`; `crafts`,
`made`, `cost`, `each`, `how`, `reagents` unchanged. Day: `t → time`; the rest unchanged.
Dropped from the public shape: batch `history`, top-level `profs`, `chars`, `ahNow`, `saves`
(callers who want the AH price use `GetItemCost(...).sellNow`/`buyNow`). A batch's `cost`,
`each` and `how` are nil when a reagent has no price.

```lua
api.GetCraftedItems(caller) -> nil | { { itemID, made, recent, last }, ... }   -- newest first
```

### Recipes, plans, lists, opportunities

```lua
api.CanCraft(caller, item) -> nil | { { recipeID, crafter, crafterKey, prof }, ... }
```

`nil` when not ready or when no usable recipe makes the item (same rule as `makeNow`). Lets an
addon show a "Plan in Subassembly" button only where it would work.

```lua
api.GetPlans(caller) -> nil | { { id, itemID, qty, made, addedBy, created }, ... }
```

The current plan book: this character's plans, or the account-wide shared plans when "use alt
recipes" is on. Plan `id`s are only valid within the current plan book and can change when that
option is toggled (plans move between books and are renumbered). Callers should key on `itemID`
(one plan per item) and use `id` only immediately.

```lua
api.GetLists(caller) -> nil | { { id, name, items = { { itemID, target, addedBy }, ... } }, ... }
```

Lists are account-wide; their `id`s are stable.

```lua
api.GetOpportunities(caller, limit) -> nil | { {
  itemID, recipeID, yield, cost, sell, profit, margin, chainCost, chainProfit,
}, ... }
```

`Planner.Opportunities` over the recipes this character can use, best profit first. Money fields
are **per craft**, not per unit: `yield` is the expected units per craft (Master Chef included)
and `sell` is `floor(unrounded sell price per unit × yield)`. `margin` is `profit / cost` (a ratio). Rows whose `profit` is
nil (unpriceable) are left out. `limit` defaults to 50, clamped to 1–500. The docs mark it
expensive: it ranks every known recipe; don't call it per frame or per tooltip.

## Write API

```lua
api.AddPlan(caller, item, qty) -> planID, totalQty | nil, "not_craftable"
```

- `qty`: integer 1–10000 items; anything else is a caller error.
- Like the UI, plans are whole crafts: `qty` is rounded up to a multiple of the item's craft unit
  (`Planner.CraftUnit` without a tree: the first usable recipe's yield). For the rare item with
  several recipes of different yields this can differ from the unit the planned tree ends up
  using; accepted for v1 and noted in the docs. Then `ns.AddPlan` runs: an existing plan for the item is raised by that
  much, otherwise a plan is created. Recalc, events and saving happen exactly as for a click.
- Returns the plan's id (see `GetPlans` on id stability) and its total `qty` in items after the
  add.
- `"not_craftable"` when `CanCraft` would return nil.
- A new plan stores `addedBy = caller`. A raised existing plan is not re-attributed.

```lua
api.AddToList(caller, item, target, list) -> listID, target
                                           | nil, "not_craftable" | nil, "no_list"
```

- `list`: required. A list ID (number) or a name (leading and trailing whitespace trimmed; empty
  after trimming is a caller error, as is nil). The trimmed name is used to match and to create. A number that
  matches no list returns `nil, "no_list"`. A name with no matching list creates a list with that
  name; name matching is exact (case-sensitive), first match wins. Creating a list this way does
  **not** change which list the player has selected (`ns.CreateList` gains a no-select option).
- `target`: integer 1–100000, or `nil`. With `nil`, a new item gets one craft's worth
  (`ns.DefaultTarget`, as the UI does) and an existing item keeps its target. With a number, the
  item's target is set to it.
- Returns the list's id and the item's target after the call.
- `"not_craftable"`, as for `AddPlan`; Lists only hold things you make. Checked before a list is
  created, so a refused call creates nothing.
- A newly added item stores `addedBy = caller`; an existing item is not re-attributed.

```lua
api.ShowWindow(caller)            -- opens the planner (ns.ShowWindow)
api.ShowCraftLog(caller, item)    -- opens the Craft Log on that item (ns.ShowCraftLog)
```

Both may be called any time after ready. In combat `ShowWindow` prints "the planner opens after
combat." and does nothing (`ns.ShowWindow`'s existing behavior); `ShowCraftLog` works.

### Chat notice

Writes are applied at once and announced. Writes in the same frame are collected and printed on
the next frame (`C_Timer.After(0, ...)`), one line per caller per kind:

```
Subassembly: FirstListing added 3 plans (Item A ×5, Item B ×2, Item C ×1)
Subassembly: FirstListing raised a plan (Item E +4, now ×12)
Subassembly: FirstListing added Item D to list "Restock"
Subassembly: FirstListing set Item F's target to 40 in "Restock"
Subassembly: FirstListing created list "Restock"
```

A call that changes nothing (an existing item, `target` nil) prints nothing. Item names use the
cached name, else `item:12345`. A line lists at most 5 items, then "…and N more". Show calls print
nothing.

### Showing `addedBy` in the UI

The Plans picker tooltip and the Lists view row tooltip gain an "Added by FirstListing" line
when `addedBy` is set.

## Callbacks

`API.lua` embeds a CallbackHandler registry on `api`:
`api.RegisterCallback(obj, event, method)`, `api.UnregisterCallback(obj, event)`,
`api.UnregisterAllCallbacks(obj)`. CallbackHandler calls handlers with error protection, so a
failing handler can't break Subassembly. As with every CallbackHandler registry, handlers get
the event name first.

| Event | Handler args | Fired from |
|---|---|---|
| `READY` | `(event)` | `SUB_LOGIN` |
| `PLANS_CHANGED` | `(event)` | `SUB_PLAN_CHANGED` |
| `LISTS_CHANGED` | `(event)` | `SUB_LISTS_CHANGED` |
| `CRAFT_LOG_UPDATED` | `(event, itemID \| nil)` | `SUB_CRAFT_LOGGED`; `nil` = many entries changed (price backfill) |
| `RECIPES_CHANGED` | `(event)` | `SUB_RECIPES_CHANGED` and `SUB_SETTINGS_CHANGED` |

`RECIPES_CHANGED` means `CanCraft`, `makeNow` and `GetPlans` may now answer differently (new or
lost recipes, Master Chef rank, the "use alt recipes" toggle). It is coalesced to at most once per
frame and may fire when nothing relevant changed. `CRAFT_LOG_UPDATED` fires when a craft is
logged and again when its result count is corrected a moment later (see Internal changes), so
`made` figures can change after the first event. Other events are not coalesced in v1; the docs
say handlers should be cheap or debounce. Events pass no internal tables.

## Internal changes

1. **`Planner.MakeCost(ctx, itemID) -> each, recipeID`**: cheapest make-only cost per unit (the
   item itself must be made, its reagents at their cheapest of buy or make), using expected
   yield. Factor the per-recipe chain cost out of `Planner.Opportunities` into a shared helper so
   the two agree. `nil` when no usable recipe can be fully priced (a recipe with an unpriceable
   reagent is skipped, the others still count).

   `Planner.Opportunities` rows also gain `yield` (the expected yield it already computes), so
   `GetOpportunities` doesn't recompute it in `API.lua`.
2. **`ns.AvgCrafted(itemID) -> each, window`** in `CraftLog.lua`: walks that item's entries in the
   existing `byOutput` index (its build moves out of `ns.LastCrafted` into a shared local helper)
   on each call — no result cache, because entry costs use today's
   price for unrecorded reagents, the 30-day window moves with `time()`, and result counts get
   corrected after logging. Cheap per item. `ns.CraftHistory` keeps its own computation; a test
   checks the two agree.
3. **`SUB_CRAFT_LOGGED` after a result correction**: the `TRADE_SKILL_ITEM_CRAFTED_RESULT`
   handler in `CraftLog.lua` fires `SUB_CRAFT_LOGGED` with the entry when it changes `entry.n`.
   (Existing listeners only refresh, so a second fire is harmless.)
4. **`ns.AH_CUT`** exported from `Prices.lua` (the local stays).
5. **`addedBy`** on plans (`ns.AddPlan` takes an optional third argument) and list items
   (`ns.SetListTarget` / `ns.AddToList` likewise). Old saved data has none; nothing migrates.
6. **`ns.CreateList(name, items, noSelect)`**: optional flag to leave `selectedList` alone.

## Documentation

- **`docs/API.md`**: the contract. Every function, its return shape, units (per unit vs per
  craft), reason codes, events, readiness pattern, plan-id caveat, stability rules, and a worked
  "below cost" example in the FirstListing style.
- **LuaLS annotations** (`---@class`, `---@param`, `---@return`) in `API.lua` for editor
  autocomplete.
- **CurseForge description**: a short "For addon authors" section linking to `docs/API.md`.
- **README**: `API.lua` in the layout table; link to `docs/API.md`.
- **CHANGELOG**: 0.10.0 entry.

## Testing

Test infrastructure first:

- Move the mock client, currently an inline string in `tests/smoke.py`, into `tests/mock.py` so
  `smoke.py` and the new `tests/api.py` share it.
- Add `securecallfunction` to the mock (CallbackHandler calls it on every fire), with a
  protected variant so a test can show a failing handler doesn't stop other handlers.
- Allow the loader to stop before `PLAYER_LOGIN`, for the "before ready" tests.
- Add `Subassembly` to `smoke.py`'s allowed globals.

Tests:

- `tests/run.py`: `Planner.MakeCost` on the Gnomish Universal Remote tree, including a part where
  buying is cheaper than making (make-only cost must still make the item itself), and agreement
  with `Opportunities`' `chainCost / yield` within ±1 copper (`chainCost` is rounded), using a
  ctx where both use the same yield.
- `tests/api.py`:
  - every function's return shape on a populated mock;
  - reads before ready return nil; writes before ready raise; `READY` fires once with
    `IsReady()` true inside;
  - a caller error for each bad-argument kind, reported at the caller's level; numeric-string
    items accepted; limits clamped;
  - `not_craftable` for both writes (and no list created); `no_list` for an unknown list id;
  - `AddPlan` rounds up to whole crafts and returns the total;
  - a list created by name doesn't change `selectedList`;
  - mutating a returned table leaves `SubassemblyDB` unchanged;
  - `addedBy` set on new plans and list items, not on existing ones;
  - several writes in one frame print one line per caller per kind; no-op calls print nothing;
  - each callback fires with the documented arguments; `RECIPES_CHANGED` coalesces;
  - `ns.AvgCrafted` agrees with `ns.CraftHistory`'s `avgEach`;
  - `GetBreakEven` covers the cost rounded up to whole copper.
- **Contract test** (in `tests/api.py`): a frozen list of v1 function names and each return
  table's field names. Removing or renaming any fails the run.
- `docs/TESTING.md`: an in-game section with copy-paste `/run` lines for each function.

## Rollout

Work happens in the `api-v1` worktree (`../Subassembly-api`). The version bump to 0.10.0 and
the CHANGELOG entry come at merge time.
