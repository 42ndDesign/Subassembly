<!-- Paste into the CurseForge project's Description (Markdown). -->

**Summary (for the CurseForge summary field, max ~200 chars):**
Crafting planner for WoW Forever: prices the whole component tree at today's lowest AH listings, shows what making each part saves, builds the shopping list and queues the crafts.

---

# Subassembly

**Plan the whole craft, not just the last step.**

Deep recipes like the Gnomish Universal Remote need parts that need parts: bars, gizmos, oil,
gems, across Mining and Engineering. Subassembly works out the cheapest way to make a batch at
today's prices, lets you decide step by step what's worth making yourself, and walks you through
buying and crafting it.

## What it does

- 🌳 **The full tree.** Every part and sub-part, with its quantity, its buy price, what it costs
  to make, and what making it **saves** you. Smelting, Engineering and the rest in one plan.
- 🔀 **Make or Buy, your call.** Each step starts on whichever is cheaper. One click switches
  it. Saving 1c by smelting your own copper? Click **Buy** and move on.
- 💰 **Priced like the Forever AH really works.** Lowest listing only, since that's what sells.
  Everything you own counts at its AH value: farmed ore isn't free. Spare output from
  multi-yield recipes is credited at market value. Sale value is after the 5% cut.
- 🔎 **Live quotes.** At the Auction House, Subassembly walks the actual listings for the
  quantity you need, so a batch of 30 isn't priced off the one cheap stack.
- 🛒 **Shopping list.** One click sends it to Auctionator's Shopping tab, with quantities.
  Vendor reagents are bought for you at the vendor (optional).
- 🏦 **Bank grab.** Crafting only uses your bags: one click moves the planned materials out of
  the bank.
- ⚙️ **Craft queue across professions.** Parts first, one profession at a time. **Craft Next**
  (button or key) crafts the next batch, or opens the right profession first.
- 📈 **Opportunities.** Every recipe you know, ranked by profit per craft using the cheapest
  buy/make mix.
- 🔁 **Survives reloads.** The queue is worked out from your bags, so it carries on after a
  reload or logout. Finished items count toward their plan.

## Works with (all optional)

- **Prices:** Auctionator, TradeSkillMaster or Countinghouse (you choose which comes first).
- **Recipes:** read from your own profession windows (open each once). SkillUpForever can fill
  in professions you haven't opened yet and alts it has seen.
- **Alts:** BagBrother/Bagnon or Syndicator for what your alts hold (opt-in), with a list of
  what to mail. Alts' recipes are opt-in too.

## Getting started

1. Open each of your profession windows once so Subassembly can read your recipes, or press **Read** in the planner (`/sub read`) and it opens and reads them for you.
2. Scan the Auction House with your price addon.
3. In a profession window, select the recipe, set the Create box to how many you want, and press **Add to Subassembly**.
4. Switch steps between Make and Buy in the tree, then go shopping and press **Craft Next**.
5. Bind a key: Esc → Options → Keybindings → AddOns → Subassembly → *Craft next step*.

## Commands

| Command | Effect |
|---|---|
| `/sub` | Open or close the planner |
| `/sub add <item> [qty]` | Plan a craft (item link or ID) |
| `/sub next` | Craft the next step (for macros) |
| `/sub list` | Send the shopping list to Auctionator |
| `/sub quote` | Live-quote the shopping list (AH open) |
| `/sub grab` | Move planned materials from the bank (bank open) |
| `/sub status` | What Subassembly can see |
| `/sub options` | Settings |

## Good to know

- Forever needs a key press or click to craft and to buy at the AH. Subassembly never buys at
  the Auction House for you, and crafts one batch per press.
- Only recipes your characters know are planned.
- No price history or forecasting: the plan uses today's lowest listings.

Source: https://github.com/42ndDesign/Subassembly · MIT license
