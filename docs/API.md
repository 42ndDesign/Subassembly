# Subassembly API (v1)

Subassembly has a public API for other add-ons. You can read what an item cost to craft (from the
player's craft log), what it would cost to make now, craft history, usable recipes, plans, lists
and the most profitable crafts. You can also add plans and list items, and open Subassembly's
windows. Nothing here removes the player's data. Writes can add plans and raise their quantities, and
can add list items and set their targets, and every write is announced in chat.

The API is stable: v1 only grows (see [Stability](#stability)). It lives at `Subassembly.API.v1`.

## Getting started

Add Subassembly as an optional dependency in your `.toc`:

```
## OptionalDeps: Subassembly
```

Then look the API up and wait until it is ready:

```lua
local addonName, MyAddon = ...   -- your add-on's name, and a table that owns your callbacks

local function start()
  -- read from Subassembly here
end

local api = Subassembly and Subassembly.API and Subassembly.API.v1
if api then
  if api.IsReady() then start() else api.RegisterCallback(MyAddon, "READY", start) end
end
```

Pass `addonName` as the caller name in every call. `MyAddon` can be any table (your add-on's
table, or a new `{}`); `RegisterCallback` raises an error if its first argument is `nil`.

Subassembly is ready once it has handled `PLAYER_LOGIN`: its saved variables are loaded and the
current character is known. `READY` fires once, and `IsReady()` is already true inside your
handler. Check `IsReady()` first, because if you load late (load on demand, or you register after
login) you would miss the event.

`api.MINOR` is a number that goes up whenever something is added to v1. This document describes
`MINOR = 1`.

## Rules for every call

**Caller name.** The first argument of every function is your add-on's name: a string of 1 to 64
characters with no `|` character (which would break chat colour codes), normally your add-on's
folder name. Anything else is a caller error. Subassembly uses it in error messages, in the chat notice the
player sees, and to record who added a plan or list item.

**Item arguments.** Wherever a function takes an `item`, pass one of:

- an itemID: a positive whole number below 2^31 (`2841`)
- a string of plain digits (`"2841"`)
- an item link
- an `"item:N"` string (`"item:2841"`, or the item string inside a link)

Hex (`"0x10"`), exponent (`"1e3"`), infinity, NaN, zero, negative and fractional values are caller
errors.

**Caller errors raise.** A wrong type, a bad `qty` or `target`, an unknown `basis`, an empty list
name, or a bad item argument is a mistake in your code, so the call raises an error whose message
starts with `Subassembly API: ` and points at your line. Don't wrap calls in `pcall` to hide this;
fix the call.

**Reason codes return.** A refusal that can happen in correct code returns `nil, reason`. The
reasons are `"not_craftable"` and `"no_list"` (see [Adding work](#adding-work)). New reasons may be
added in a later minor version, so treat any reason you don't know as a failure.

**Missing data is not an error.** A read returns `nil` (or a table with `nil` fields) when
Subassembly doesn't know the answer.

**Before ready.** Every read returns `nil` until Subassembly is ready (after its arguments are
checked). Writes raise instead, because dropping a write quietly is worse than failing loudly. Wait
for `IsReady()` or `READY`.

**Money** is copper. Values are rounded to a whole copper only at the end, on the number you get
back. Anything Subassembly computes from a cost (break-even) uses the unrounded cost. Ratios such
as `margin` are not money and are not rounded. **Times** are `time()` seconds.

**Returned tables are copies.** Change them freely; saved data is never touched.

**Limits.** `maxBatches` and `limit` are floored to a whole number, then clamped to the documented
range. Passing something that is neither a number nor `nil` is a caller error.

## Costs

All costs are **per unit** (per item, not per craft).

### `api.GetItemCost(caller, item)`

Returns `nil` before ready. Once ready it always returns a table, even if every field is `nil`, so
you can tell "no data" from "not ready".

```lua
{
  itemID      = 2841,
  lastCrafted = { each = 1520, time = 1733400000, how = "then" } | nil,
  avgCrafted  = { each = 1480, window = "30 days" } | nil,
  makeNow     = { each = 1390, recipeID = 3319 } | nil,
  buyNow      = { each = 2100, source = "AH" } | nil,
  sellNow     = { each = 1995, source = "AH" } | nil,
}
```

- `lastCrafted`: the most recent batch of this item in the account-wide craft log. `each` is the
  cost of one unit then. `time` is when it was crafted. `how` is `"then"` when every reagent was
  priced as of that craft, or `"now"` when at least one reagent had no recorded price and was
  valued at today's price. If the item was crafted but a reagent has no price at all, you get
  `{ time = t }` with `each` and `how` both `nil`. If it was never crafted, `lastCrafted` is `nil`.
- `avgCrafted`: the average cost each over the last 30 days of crafts (`window = "30 days"`), or
  over all time when there were none recently (`window = "all time"`). Crafts that can't be priced
  are left out.
- `makeNow`: the cheapest cost each to make one now: the best usable recipe, with each reagent at
  the cheaper of buying or making it, divided by the recipe's expected yield. `recipeID` is the
  recipe used. Only recipes the player can use count: this character's, plus alts' when the
  player has "use alt recipes" turned on. `nil` when there is no usable recipe, or none that can
  be fully priced.
- `buyNow`: what one unit costs to buy now. `source` is `"AH"` (the price add-on's last scan),
  `"vendor"` or `"quote"` (the lowest listing Subassembly saw at the Auction House, used until
  the scan is newer). `nil` when the Auction House had none listed and no vendor sells it.
- `sellNow`: what one unit sells for now, after the 5% AH cut, or the vendor price when that is
  higher. `source` is `"AH"`, `"quote"` or `"vendor"`, as for `buyNow`.

Bank alts: `lastCrafted` and `avgCrafted` come from the craft log, which is account-wide, so they
work on any character, including a bank alt with no professions. `makeNow` needs a usable recipe,
so on such a character it is `nil`.

### `api.GetBreakEven(caller, item, basis)`

Returns the lowest listing price, in copper, whose proceeds after the AH cut cover a cost. The
proceeds of a listing at `price` are `floor(price * 0.95)`; the cost is the chosen basis's `each`
rounded up to whole copper. The deposit is not included.

`basis` is required and is one of `"lastCrafted"`, `"avgCrafted"`, `"makeNow"` or `"buyNow"`. Any
other value is a caller error (even before ready). Returns `nil` when that basis has no `each`, or
before ready.

## Craft history

### `api.GetCraftHistory(caller, item, maxBatches)`

One item's history from the account-wide craft log. Returns `nil` when not ready or when the item
was never crafted. `maxBatches` is how many of the newest batches to return: default 20, clamped
to 1 to 500. `days` is always complete.

```lua
{
  itemID    = 2841,
  made      = 120,          -- units crafted, all time
  recent    = 30,           -- units crafted in the last 30 days
  avgEach   = 1480 | nil,   -- as avgCrafted.each; nil when nothing could be priced
  avgWindow = "30 days" | "all time" | nil,
  batches = {               -- newest first
    {
      time = 1733400000,    -- first craft of the batch
      last = 1733400300,    -- last craft of the batch
      character = "Mira" | nil,
      characterKey = "Player-1234-ABCD",
      recipeID = 3319,
      crafts = 5,           -- number of crafts
      made = 5,             -- units made
      cost = 7600 | nil,    -- total copper; nil when a reagent has no price
      each = 1520 | nil,
      how = "then" | "now" | nil,
      reagents = { { itemID = 2840, qty = 10, cost = 5000, priced = true, now = false }, ... },
    },
    ...
  },
  days = {                  -- oldest first, only days with a price
    { day = "2026-12-04", time = 1733400000, made = 5, cost = 7600, each = 1520, how = "then" },
    ...
  },
}
```

A reagent's `cost` is its total for the batch. `priced` is false when the reagent had no price;
then `cost` is a partial sum that may be 0, not `nil`,
and `now` is `true` when its cost is today's price rather than the price at craft time, and `false`
when it was not repriced. A batch's `cost`, `each` and `how` are `nil` when any reagent has no
price.

Characters: `characterKey` is Subassembly's key for the character. It is stable across sessions
and is usually a GUID, sometimes a name (for an alt known only through an inventory add-on).
`character` is the display name, or `nil` when it isn't known. Use the key to compare characters
and the name to show them.

### `api.GetCraftedItems(caller)`

Every item in the craft log, most recently crafted first. Returns `nil` before ready.

```lua
{ { itemID = 2841, made = 120, recent = 30, last = 1733400300 }, ... }
```

`made` and `recent` are units (all time, last 30 days); `last` is the time of the latest craft.

## Recipes, plans, lists, opportunities

### `api.CanCraft(caller, item)`

The usable recipes that make the item: this character's, plus alts' when "use alt recipes" is on.
Returns `nil` when not ready or when no usable recipe makes it. Use it to show a "Plan in
Subassembly" button only where it would work.

```lua
{ { recipeID = 3319, crafter = "Mira" | nil, crafterKey = "Player-1234-ABCD", prof = "Blacksmithing" | nil }, ... }
```

`prof` is the client's localized profession name (here shown as an English client would), or
`"skill N"` when the profession is unknown. It is not a stable English key: don't compare it to
fixed strings.

`crafterKey` and `crafter` follow the same key-and-name rule as `characterKey` and `character`.

### `api.GetPlans(caller)`

The current plan book: this character's plans, or the account-wide shared plans when "use alt
recipes" is on. Returns `nil` before ready.

```lua
{ { id = 7, itemID = 2841, qty = 4, made = 1, addedBy = "MyAddon" | nil, created = 1733400000 | nil }, ... }
```

`qty` and `made` are in items. `addedBy` is the caller name that created the plan; it is `nil` for
plans the player made, or made before this API existed.

**Plan ids are only valid within the current plan book.** They can change when the player toggles
"use alt recipes", because plans move between books and are renumbered. There is one plan per item,
so key on `itemID` and use `id` only straight away.

### `api.GetLists(caller)`

Every list, with its items. Lists are account-wide and their ids are stable. Returns `nil` before
ready.

```lua
{ { id = 3, name = "Restock", items = { { itemID = 2841, target = 20, addedBy = "MyAddon" | nil }, ... } }, ... }
```

`target` is the stock the player wants to keep, in items.

### `api.GetOpportunities(caller, limit)`

The most profitable recipes the player can use, best profit first. Returns `nil` before ready.
`limit` defaults to 50 and is clamped to 1 to 500. Rows whose profit can't be worked out are left
out.

```lua
{ { itemID = 2841, recipeID = 3319, yield = 1, cost = 7600, sell = 9000, profit = 1400,
    margin = 0.18, chainCost = 7600, chainProfit = 1400 }, ... }
```

**Unlike every other cost in the API, the money here is per craft, not per unit.** `yield` is the
expected number of units one craft makes, and `sell` is what those units sell for after the AH cut,
or the vendor price when that is higher. `cost` is the craft with its parts at market price.
`chainCost` and `chainProfit` are the same craft's cost and profit when each part is bought or
made, whichever is cheaper. `margin` is `profit / cost`, a ratio, and is `nil` when `cost` is 0.

**This call is expensive**: it ranks every recipe the player knows. Call it when the player asks,
not per frame, per row or per tooltip.

## Adding work

Writes raise before ready, so check `IsReady()` first. The player sees every change (see
[What the player sees](#what-the-player-sees)).

### `api.AddPlan(caller, item, qty)`

Plans `qty` of an item. `qty` is a whole number of items from 1 to 10000; anything else is a caller
error. If the item already has a plan, that plan is raised by the amount; otherwise a plan is
created.

Returns `planID, totalQty` (the plan's id, see the plan-id caveat above, and its total quantity in
items after the add), or `nil, "not_craftable"` when `CanCraft` would return `nil`.

Plans are whole crafts, as in Subassembly's own window: `qty` is rounded up to a multiple of what
one craft makes, so `AddPlan(..., 3)` for an item that comes four to a craft plans 4. For the rare
item with several recipes of different yields, the rounding uses the first usable recipe's yield,
which can differ from the recipe the plan ends up using. A recipe with a fractional (average)
yield rounds in steps of 1. A new plan records your caller name as
`addedBy`; raising an existing plan does not change who added it.

### `api.AddToList(caller, item, target, list)`

Puts an item on a list. Returns `listID, target` (the list's id and the item's target after the
call), or `nil, reason`:

- `"not_craftable"`: no usable recipe makes the item. Lists only hold things the player makes. A
  refused call creates nothing.
- `"no_list"`: you passed a list id that matches no list.

`list` is required: a list id (a number) or a list name; anything else is a caller error. A name
has leading and trailing whitespace trimmed first, and a name that is empty after trimming is a
caller error. The trimmed name is used both to match and to create. A name that matches no list creates a list with that name, without changing which
list the player has selected. Names match exactly (case-sensitive), and the first match wins.

`target` is `nil` or a whole number of items from 1 to 100000; anything else is a caller error.

- With `nil`, an item that is new to the list gets one craft's worth, and an item already on the
  list keeps its target.
- With a number, the item's target is set to it.

A newly added item records your caller name as `addedBy`; an item already on the list keeps its
original `addedBy`.

### `api.ShowWindow(caller)`

Opens the planner. Raises before ready, like every write. In combat it prints a notice that the
planner opens after combat and does nothing.

### `api.ShowCraftLog(caller, item)`

Opens the Craft Log on that item. Raises before ready, like every write. This works in combat.

### What the player sees

Writes take effect at once and are announced in chat. Writes made in the same frame are collected
and printed on the next frame, one line per caller per kind, in this order:

```
Subassembly: MyAddon created list "Restock"
Subassembly: MyAddon added 3 plans (Bronze Bar ×4, Copper Bar ×2, Rough Grinding Stone ×1)
Subassembly: MyAddon raised a plan (Bronze Bar +4, now ×12)
Subassembly: MyAddon added Bronze Bar to list "Restock"
Subassembly: MyAddon set Bronze Bar's target to 40 in "Restock"
```

The kinds are: created lists, added plans, raised plans, added list items, and changed list
targets. A line names at most 5 items, then "…and N more". A call that changes nothing (an item
already on the list, with `target` nil) prints nothing, and `ShowWindow` and `ShowCraftLog` print
nothing. Item names come from the client's cache, falling back to `item:N`.

Plans and list items you add show "Added by MyAddon" in their tooltips in Subassembly's plan menu
and Lists view, so the player can see where they came from.

## Events

Register with `api.RegisterCallback(obj, event, method)`; remove with
`api.UnregisterCallback(obj, event)` or `api.UnregisterAllCallbacks(obj)`. This is a standard
CallbackHandler registry: `method` is a function or the name of a method on `obj`, and handlers
get the event name first. A function handler is called as `method(event, ...)`; a method-name
handler is called as `obj:method(event, ...)`, so it receives `(self, event, ...)`. Registering the
same `obj` and `event` again replaces the earlier handler.

| Event | Handler arguments | When |
|---|---|---|
| `READY` | `(event)` | Once, when Subassembly becomes ready |
| `PLANS_CHANGED` | `(event)` | The plan book changed. Also fires on craft progress and on "Reset choices", so it can fire often |
| `LISTS_CHANGED` | `(event)` | A list or a list's items or targets changed |
| `CRAFT_LOG_UPDATED` | `(event, itemID \| nil)` | A craft was logged or corrected. `nil` means many entries changed at once, such as a price backfill |
| `RECIPES_CHANGED` | `(event)` | The player's usable recipes changed (new or lost recipes, Master Chef rank, the "use alt recipes" setting) |

Things to know:

- A handler that raises an error can't break Subassembly or other add-ons' handlers.
- `CRAFT_LOG_UPDATED` fires when a craft is logged and again a moment later if its result count is
  corrected, so a `made` figure can change after the first event.
- `RECIPES_CHANGED` fires at most once per frame, and may fire when nothing you care about changed.
- The other events are not coalesced. **Keep handlers cheap**: set a dirty flag, or debounce, and do
  the work when you next draw.
- Events carry no tables. Call the read functions to get current data.
- There is no event for AH price changes. Compute costs when you draw.

## Stability

After this release, v1 only grows. Within v1, Subassembly may add:

- new functions
- new optional fields in returned tables (so don't assume a table has only the fields listed here)
- new reason codes (so treat unknown reasons as failure)
- new events

Each addition raises `api.MINOR`. To use something newer, feature-test it:

```lua
if api.MINOR >= 2 then ... end
```

Renaming or removing a function or field, or changing what a field means, would be a new
`Subassembly.API.v2` table, with `v1` kept beside it.

## Example: warn when a price is below cost

This marks an auction row whose price is below what the item costs to make, shows what it last cost
in the tooltip, and opens the Craft Log on click.

```lua
-- ## OptionalDeps: Subassembly   (in your .toc)
local addonName, MyAddon = ...

local api = Subassembly and Subassembly.API and Subassembly.API.v1
local subReady = false
if api then
  if api.IsReady() then
    subReady = true
  else
    api.RegisterCallback(MyAddon, "READY", function(event) subReady = true end)
  end
end

-- What the item cost to make: what it last cost to craft, else what it would cost now.
local function breakEven(itemID)
  if not subReady then return nil end
  return api.GetBreakEven(addonName, itemID, "lastCrafted")
      or api.GetBreakEven(addonName, itemID, "makeNow")
end

-- in your row update (row, itemID and postPrice are yours):
local be = breakEven(itemID)
if be and postPrice < be then row:SetStatus("below cost") end

-- in your tooltip:
local c = subReady and api.GetItemCost(addonName, itemID)
if c and c.lastCrafted and c.lastCrafted.each then
  GameTooltip:AddDoubleLine("Last crafted", GetMoneyString(c.lastCrafted.each))
end

-- on click:
if subReady then api.ShowCraftLog(addonName, itemID) end
```

`GetBreakEven` returns `nil` for an item the player has never crafted and can't make, so the row is
left alone. `GetBreakEven` computes only the basis you ask for, so a per-row call is reasonable, but the
bases differ in cost: `makeNow` walks the recipe tree and is the heaviest, `lastCrafted` and
`avgCrafted` are the lightest. Prefer a light basis in a long list, and cache results rather than
calling on every redraw.
