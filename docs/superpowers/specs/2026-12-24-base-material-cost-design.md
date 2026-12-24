# Crafting costs from base materials: design

Approved 2026-12-24.

## Goal

"Last crafted" and the Craft Log charge a part at its price even when you made it, so a craft of
several tiers can look like it barely gains. An option shows what it cost from base materials.

## Decisions

- **One setting**, `baseMaterialCost`, off by default. Off: every number is as before.
- **Traced, not modelled.** The craft log is replayed in order; each reagent takes its cost from
  the crafts that made it, through every tier. Units with no logged craft count at their price.
- **Newest crafts first, all characters, each unit used once.** The log can't see sales, so oldest
  first would keep using parts sold long ago. Known limit: parts crafted, sold and bought again
  can count as crafted.
- **Base materials** count at what they cost to buy at craft time, farmed or not.
- **Break-even** (tooltip, only with the setting on): the listing that covers the cost after the
  5% AH cut, rounded up. Deposit not included.
- **Unchanged:** the saved `craftLog` format (craft-ledger reads it), the public API's values, and
  the planner, whose plan profit already covers the whole tree.

## Where

`CraftLog.lua`: the trace (kept in memory, extended as crafts are logged), and a `base` argument
on `ns.LastCrafted` and `ns.CraftHistory`. `CraftLogUI.lua` and the tooltip pass the setting.
`ns.BreakEven` (`Prices.lua`) is shared with the public API. Tests: `tests/basecost.py`.
