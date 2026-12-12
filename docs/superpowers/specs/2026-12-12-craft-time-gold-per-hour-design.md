# Craft time and gold per hour: design

Approved 2026-12-12. Mockups: `.superpowers/brainstorm/2275167-1797060024/content/`
(`time-in-tree.html` option A, `other-places.html` tile option 1).

## Goal

Show how much crafting time each Make/Buy choice costs, and how much gold per hour a plan (and
each part of it) earns, so a crafter can trade gold for time knowingly.

## Decisions

- **Time = cast time only.** `crafts × the recipe's cast time`. No AH trips, profession switches
  or key-press pace.
- **Source: spell API only.** Read at use, cached per session, never measured from real casts and
  never written to SavedVariables.
- **Cooldown recipes** (transmutes etc.) are treated like any craft: no detection, no exclusion.
- **Tree time everywhere.** Time follows the cost tree for the remaining quantity, like cost does:
  items in bags don't reduce it (the "everything is worth its AH value" principle). "Time left"
  in the plans menu uses the same number, so it can differ from the Queue's actual crafts.
- **Unknown cast time** shows `?` and propagates up (like unpriced items) to the plan's time and
  every rate that depends on it. Never treated as zero.

## Cast times (`Recipes.lua`)

`ns.CastSeconds(recipeID)` returns seconds or nil: `C_Spell.GetSpellInfo(id).castTime` when
`C_Spell.GetSpellInfo` exists, else the 4th return of `GetSpellInfo(id)`; milliseconds / 1000;
values read through `ns.plain`. Known times are cached for the session; misses aren't (spell info may load late).

**Unverified on Forever.** Step one of implementation is a throwaway probe addon (see the probe
addon technique) logging both calls' cast time for a few known recipes (a smelt, an engineering
craft, a cooking recipe). If neither returns a usable value, stop and revisit the source.

## Planner (`Planner.lua`, stays pure)

`ctx.castOf(recipeID)` -> seconds or nil, supplied by `Model.lua` from `ns.CastSeconds`.

In `buildNode`, per make option:

- `option.time = crafts × cast + Σ child.time` (children whose choice is Make; bought children
  add 0).
- Unknown time is `nil`: `option.time` is nil when its cast or any made part's time is unknown; bought nodes have `time = 0`.

Per node:

- `node.makeTime` from the chosen best option (set even when the node is bought).
- `node.time = makeTime` when the choice is Make (root always), else 0.

Derived (computed in UI from node fields, or as small Planner helpers so they are testable):

- `Planner.Rate(gold, seconds)` -> `gold / seconds × 3600`, nil when seconds is nil or 0.
- Plan rate: `Rate(root profit, root.time)`.
- A part's own rate: `Rate(node.saving, node.makeTime)`.
- Plan without that part: `Rate(profit − saving, root.time − node.time)` (Make nodes only).
- Any `nil` time input -> the rate is unknown (`?`).

`Planner.Opportunities`: each row gets `time` = the recipe's own cast plus the craft time of parts with no buy price
(which the Profit column costs as made), `rate = Rate(profit, time)`, and `chainTime` / `chainRate` for making the
parts that are cheaper to make.

## Formatting (`Util.lua`)

`ns.Duration(sec)`: `0:25`, `5:10`, `1:02:30` (seconds rounded); nil -> `?`.
Rates: whole gold with the gold color, e.g. `487 g/hr`; negative rates signed like money.

## UI

### Window (`UI.lua`)
`WIDTH` 420 -> 464. Check it still docks beside the profession window and the AH without overlap.

### Tree (`UI.lua`, `BuildTreePage`)
- New `row.time` FontString, 38 px, right-aligned, between the Buy/Make toggle (and the plan
  row's quantity stepper) and `row.saving`. Name width unchanged.
- Make rows: `Duration(node.time)`. Buy rows with a make option: grey `(+` `Duration(makeTime)` `)`.
  Buy-only rows: empty. A plan's top row: the plan's time.
- No tree footer (the plan's rate lives in the Profit tile).
- Tooltip lines (Make or makeable nodes):
  - `Adds craft time` -> `2:15 (45 × 3.0s)` (own crafts × cast; "+ parts" total when children
    are made)
  - `Making earns` -> `180 g/hr`
  - `Plan without it` -> `725 g/hr` (Make nodes only)
- Plan top row tooltip: `Craft time 5:10 · 487 g/hr`.

### Profit tile
Corner text (`tiles[3].sub`) shows the rate across the plans in view (Σprofit ÷ Σtime). The
existing "last craft(s) lose(s)" warning takes precedence. The margin that used to sit in the
corner moves into the tile's tooltip. Tile tooltip adds
`Craft time 5:10 (crafts left, current choices)`.

### Plans menu
Each row: `5:10 left` (or `done`) left of the made/qty count; "All plans" shows the sum. Unknown
-> `? left`.

### Opportunities (`UITabs.lua`)
- `g/h` column (`487g/h`), 50 px, between Profit and Margin.
- Third sort chip "Gold/hr"; `ns.settings.opportunitySort = "rate"`; unknown rates sort last.
- Tooltip: `Craft time m:ss · N g/hr`; under 'Making the parts too', its own craft time and rate.

## Testing

- `tests/run.py` (offline, lupa): add cast times to the Gnomish Universal Remote fixture and
  assert node `time`/`makeTime` with Make and Buy choices, `nil` time propagation when one
  cast is missing, plan rate, a part's own rate and "without it" rate, Opportunities time/rate,
  `ns.Duration` edges (0, 59, 60, 3599, 3600, nil).
- `docs/TESTING.md`: probe result for `castTime`; 464 px window docks cleanly; Time column and
  tooltips; Profit tile corner (and "last craft loses" still wins); plans menu time left; Gold/hr
  sort.
- `CHANGELOG.md` entry.

## Out of scope

Measured casts, AH/travel time, cooldown modeling, time-based Make/Buy auto-choice.
