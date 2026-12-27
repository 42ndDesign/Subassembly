# Subassembly: design spec (v1)

A crafting planner for WoW: Forever. Pick something to make and a quantity, and Subassembly
prices the whole component tree from your last AH scan, shows what each step saves you
compared with buying, lets you flip any step between **Make** and **Buy**, builds the
shopping list and queues the crafts across professions.

## Principles (from [REQUIREMENTS.md](REQUIREMENTS.md), 2026-11-26)

- **Everything is worth its AH value.** Items you own or farmed cost their minimum AH listing
  price. Inventory changes *what you buy and craft*, never what a craft *costs*.
- **Minimum listing price only.** On Forever only the cheapest listings sell, so averages and
  medians are ignored. While the AH is open, a **live quote** walks the actual listings for
  the exact quantity you need.
- **No rules, just visibility.** There is no "minimum savings" setting. The tree shows the
  saving of every step and you choose. Choices last for one plan (markets change).
- **Sale value** = max(min listing × 0.95, vendor sell price). Deposits and failed auctions
  are out of scope (Journalator tracks them).
- **Leftovers** from multi-yield recipes (e.g. Smelt Bronze makes 2) are credited at market
  value.
- **Only known recipes.** Unknown recipes are hidden. Alts' recipes are opt-in.
- **Optional integrations, no hard dependencies.** Prices: Auctionator, TSM, Countinghouse,
  Profiteer (first available, order configurable). Recipes: scanned from your own profession windows,
  with SkillUpForever as an optional fill-in. Alt inventory: BagBrother/Bagnon or Syndicator.

## Modules (one role per file; no frames outside UI*.lua)

| File | Role |
|---|---|
| `Core.lua` | Namespace, SavedVariables + defaults, event dispatch, slash commands |
| `Util.lua` | Money formatting, secret-value guards, item names, character keys |
| `Recipes.lua` | Scans open profession windows into the recipe cache; SkillUp fill-in |
| `Prices.lua` | Price providers, vendor price cache, live AH quotes |
| `Inventory.lua` | Live bags/bank for this character; alts via BagBrother/Syndicator |
| `Mail.lua` | Inbox snapshot at the mailbox, AH purchases and mail to your own characters noted as on the way, Take from mail |
| `Planner.lua` | **Pure.** Cost tree, buy/make choice, allocation, shopping list, craft order, opportunities |
| `Queue.lua` | Craft Next button/keybind, profession switching, completion tracking |
| `Logistics.lua` | Bank grab, vendor auto-buy, shopping list (Auctionator or Profiteer), mail list |
| `UI*.lua` | Docked panel: plan picker, Next card, Tree / Shopping / Queue / Opportunities views; options |

## Planner

**Cost tree** (`Planner.BuildTree`), per plan, for the remaining quantity:
for every node, `buy = unitPrice × qty`; `make = Σ children + 0` minus leftover credit;
`saving = buy − make`. Choice = the plan's override for that item, else the cheaper.
Unpriced nodes are flagged and propagate "incomplete" upward. Cycles are cut by tracking
ancestors. The root is always Make; its profit = sale value × qty − make cost.

**Allocation** (`Planner.Allocate`): walks every plan's choices top-down with a shared
inventory pool: bags → bank (grab list) → alts (mail list, opt-in) → buy (AH or vendor) or
craft (rescaled to the actual need). Because the queue is derived from current inventory,
it survives /reload and logout without fragile counters; only finished top-level items are
counted (`plan.made`, from `TRADE_SKILL_ITEM_CRAFTED_RESULT`).

**Craft order**: steps sorted deepest-first (a reagent is always deeper than what uses it),
then grouped by profession to minimise window switches.

## Forever constraints that shape the design

- Crafting and AH purchases need a key press or click. **Craft Next** is a secure button
  with a keybind: one press per batch. If the step's profession isn't open, the same press
  opens it first. `C_TradeSkillUI.CraftRecipe` is protected outside a hardware event, so
  there is no auto-continue: each batch needs its own press.
- `GetRealmName()` returns "" since build 71037: characters are keyed by GUID.
- `GetAllRecipeIDs` may be missing: scan uses it when present, else `GetFilteredRecipeIDs`.
- Some values are secret (`issecretvalue`): every read goes through a guard.
- Crafting only uses bag contents: hence the bank grab.

## Out of scope for v1

Price history/forecasting, posting, mail sending automation, guild bank, recipe discovery
for unknown recipes.
