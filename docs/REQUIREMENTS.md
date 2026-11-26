# Subassembly: initial requirements

Captured 2026-11-26 from the requirements interview, before v0.1.0 was built. The design
that implements these is in [SPEC.md](SPEC.md). When a requirement changes, update this file
and note the date.

## Problem

Deep recipes (the example was **Gnomish Universal Remote**: Engineering parts that need
Smelting bars, which need ore) mean tracking a component tree, a shopping list and a craft
order across professions by hand. No existing WoW Forever addon combines full-tree costing,
per-step make/buy control, an Auctionator shopping list and a cross-profession craft queue.

## Core workflow

1. **Most profitable way to make a batch**, based on the most recent AH scan.
2. **A tree of components and sub-components**, with the ability to cut off steps (for example,
   don't bother smelting copper to save 1c).
3. **Choose how many to make**, and manage the shopping list for buying the ingredients at the AH.
4. **Queue the crafts** and manage the crafting process.

## Requirements

### Purpose and scope
- **Goal is gold.** Skill-ups are covered by SkillUpForever. Helping SkillUp with queues for
  complicated items is a bonus, but those items are rarely used for skilling.
- Gnomish Universal Remote is a **stand-in**: Engineering (and other professions) have many deep
  recipes. The addon must handle any of them.
- Selling intermediates (e.g. Gizmos) is not a goal of this addon. The user makes a diverse set
  of profitable end items.

### Pricing
- **Everything is worth its AH value.** Items already owned, or farmed, cost their AH price.
  Treating farmed materials as free is wrong: anything else is a missed opportunity.
- **Only the minimum listing price matters.** On Forever's AH only the cheapest listings sell, so
  median and average prices are useless.
- **No price history or forecasting** in this addon. A forecasting/prediction addon is a separate,
  much harder idea.
- **Costs on a sale: the 5% AH cut only.** The deposit is refunded on a sale, and failed auctions
  are tracked in Journalator.
- **Leftovers** from multi-yield recipes are valued at market value.
- **Quantity pricing:** plan on the minimum price; while the AH is open, re-quote each item by
  walking the actual listings for the exact quantity needed. *(Decision, 2026-11-26.)*

### The tree and make/buy cutoffs
- **No rule or threshold.** The UI must show how much each step saves compared with buying from
  the AH, and let the user elect to buy an item instead of making it. There is no predefined
  "minimum saving"; the control lives in the UI that displays the crafting hierarchy.
- **Choices don't stick.** Markets change, so a make/buy choice isn't remembered permanently.
- **Gathering and smelting are like any other step**, as long as the profession is available.
  The source of an item doesn't matter; it's valued at its AH price (see Pricing).
- **Hide unknown recipes.** Only recipes the user's characters know are planned.

### Characters and logistics
- **Alts are opt-in.** Today no alts have professions, but they will. Using alts' recipes and
  inventory must be an option, since logging in and out for low-value crafts may not be worth it.
- **Grab materials from the bank** into the bags (crafting only uses bag contents).
- **Vendor buying:** buy vendor reagents automatically, controlled by a setting.

### Shopping
- **Auctionator's buy panel is good enough.** No custom AH buy UI; send the shopping list to it.

### Queue and crafting
- **Fully automated crafting is preferred** but may not be possible on Forever. One key press per
  batch is acceptable if an end-to-end queue isn't possible.
- **The queue survives reload/logout**, if possible.
- **Posting is out of scope.** The user handles posting.

### Integrations and dependencies
- **Be agnostic to the auction addon** where possible (there are several). Optional integrations,
  not hard dependencies.
- **Don't build or hand-maintain a recipe list.** Avoid a hard dependency on SkillUpForever too.
  Use it as an optional integration; a hard dependency only if unavoidable.

### Release
- **Build all the main features for the first release**; more features will come in a second.
- **Name:** Subassembly. *(Decision, 2026-11-26.)*
- **Publish on CurseForge** under 42nd Design, MIT, public repo `42ndDesign/Subassembly`, with the
  same packaging setup as ForeverTrack.
- **UI:** a standalone window that also docks beside the profession window and the AH.
  *(Decision, 2026-11-26.)*

## Constraints found during research (2026-11-26)

These came from reading the existing Forever crafting addons and the user's installed addons;
they shape how the requirements are met.

- Crafting and AH purchases need a key press or click from the player.
- Forever uses the modern profession and AH APIs (`C_TradeSkillUI`, `ProfessionsFrame`,
  `C_AuctionHouse`) and crafts only from bags.
- `GetRealmName()` returns an empty string, so saved data can't be keyed on realm.
- Some values (item counts, tooltip text) are "secret" and unreadable by addons.
- Calling `CraftRecipe` or `BuyMerchantItem` from addon code may taint Blizzard's own buttons on
  this client (per SkillUpForever); needs in-game verification, with an assist-mode fallback.
- Auctionator's full public API, including shopping lists, works on Forever.

## Not yet decided / candidates for v2

- Price forecasting (explicitly a separate addon).
- Automating mail between alts.
- Selling intermediates and posting.
