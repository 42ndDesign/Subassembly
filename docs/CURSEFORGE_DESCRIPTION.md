<!-- Paste into the CurseForge project's Description (Markdown). -->

**Summary (for the CurseForge summary field, max ~200 chars):**
Crafting planner for WoW Forever: prices the whole component tree at today's lowest AH listings, shows what making each part saves, gathers the materials and queues the crafts.

---

# Subassembly

**Plan the whole craft, not just the last step.**

Deep recipes like the Gnomish Universal Remote need parts that need parts: bars, gizmos, oil,
gems, across Mining and Engineering. Subassembly works out the cheapest way to make a batch at
today's prices, lets you decide part by part what's worth making yourself, and walks you through
gathering the materials and crafting it.

## What it does

- 🧭 **One panel, one next step.** A compact panel docks beside the profession window, the
  Auction House, your bank or the mailbox. Its **Next** card always says what to do now and
  holds the one button for it: Craft Next, Search in Auctionator, Grab from bank, Take from mail,
  Send mail or Buy from vendor.
- 🌳 **The full tree.** Every part and sub-part, with its quantity, its buy price, what it costs
  to make, and what making it **saves** you. Smelting, Engineering and the rest in one plan.
- 🔀 **Buy | Make, your call.** Each part starts on whichever is cheaper. One click switches it.
  Saving 1c by smelting your own copper? Click **Buy** and move on. Choices hold steady: small
  price moves don't flip them, and ore you bought to smelt stays on Make.
- 📋 **Several plans at once.** **All plans** (the default) totals everything, shows each plan's
  tree and shops for them all in one trip. Pick one plan to see and shop for just that one.
  Finished plans can clear themselves (optional).
- 👥 **Crafting across your alts.** Let alts craft the steps they know and your plans are shared
  by all your characters. Each step's materials are gathered where they're crafted: the miner
  smelts and mails the bars, the blacksmith buys their own vendor reagents. What the character
  you're on can craft itself always comes first.
- 💰 **Priced like the Forever AH really works.** Lowest listing only, since that's what sells.
  Everything you own counts at its AH value: farmed ore isn't free. Spare output from
  multi-yield recipes is credited at market value. Sale value is after the 5% cut.
- 🍳 **Master Chef aware.** Each character's Master Chef Legacy rank is read from the talent tree.
  Cooking plans still count crafts, so you buy exactly what they use, and the extra results show
  as a forecast in the expected yield and profit.
- 🔎 **Live quotes.** At the Auction House, Subassembly walks the actual listings for the
  quantity you need, so a batch of 30 isn't priced off the one cheap stack.
- 🛒 **Shopping list.** One click sends it to Auctionator, and at the AH Auctionator searches it
  straight away. Vendor reagents can be bought for you at the vendor.
- 📬 **Mail counts.** What's in your mailbox, what you just bought at the AH and what you mailed
  your own characters all count as yours, so you're never told to buy it twice. At a mailbox,
  **Take from mail** takes only what your plans need (never COD letters or gold), and
  **Send mail** mails each alt what it crafts with, addressed and attached for you.
- 🏦 **Bank grab.** Crafting only uses your bags: one click moves the planned materials out of
  the bank. Taking from the mail and bank, and sending to alts, can also happen automatically
  when you open them (optional).
- 🔧 **Tools and stations.** Recipes that need an Arclight Spanner, a Blacksmith Hammer or an
  Anvil say so. A missing tool goes on the list once, and away from the Anvil the card says
  where to go instead of failing to craft.
- ⚙️ **Craft queue across professions.** Parts first, one profession at a time. **Craft Next**
  (button or key) crafts the next batch, or opens the right profession first, and shows the
  batch's progress while it runs.
- 📈 **Opportunities.** Every recipe you know, ranked by what the final craft itself earns, with
  its parts at market price. A chain that only profits because its parts do won't fool you: the
  tree flags a last craft that loses money.
- 🔁 **Survives reloads.** The queue is worked out from your bags, so it carries on after a
  reload or logout. Finished items count toward their plan.

## Works with (all optional)

- **Prices:** Auctionator, TradeSkillMaster or Countinghouse (you choose which comes first).
- **Recipes:** read from your own profession windows. Subassembly tells you which professions
  it hasn't read yet and **Read** opens each one for you. SkillUpForever can fill in professions
  you haven't opened and alts it has seen.
- **Alts:** BagBrother/Bagnon or Syndicator for what your alts hold (opt-in), with a list of
  who mails what to whom. Alts' recipes are opt-in too.
- **Minimap:** a standard LibDBIcon button, so button collectors gather it and broker bars
  (Titan Panel, Bazooka, ChocolateBar) can show it. Hide it in Options.

## Getting started

1. Open each of your profession windows once so Subassembly can read your recipes, or press
   **Read** in the planner (`/sub read`) and it opens and reads them for you.
2. Scan the Auction House with your price addon.
3. In a profession window, select the recipe, set the Create box to how many crafts you want, and press
   **Add to Subassembly**. (The **Subassembly** button at the top of the profession window, or the
   minimap button, opens the planner.)
4. Switch parts between Buy and Make in the tree, then follow the Next card: shop, collect,
   and press **Craft Next**.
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
| `/sub read` | Open and read the professions Subassembly hasn't seen yet |
| `/sub minimap` | Show or hide the minimap button |
| `/sub status` | What Subassembly can see |
| `/sub options` | Settings |

## Good to know

- **One press per batch.** Forever only allows crafting from a key press or click, so there's no
  auto-continue: earlier versions tried it and Forever blocked it. Press Craft Next (or your key)
  once per batch; the card tells you when the next one is ready.
- Subassembly never buys at the Auction House for you: Auctionator searches, you click Buy.
- Only recipes your characters know are planned.
- No price history or forecasting: the plan uses today's lowest listings.

Source: https://github.com/42ndDesign/Subassembly · MIT license
