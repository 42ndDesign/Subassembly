<!-- Paste into the CurseForge project's Description (Markdown). -->

**Summary (for the CurseForge summary field, max ~200 chars):**
Crafting planner for WoW Forever. Prices a recipe's whole component tree at the lowest AH listings, shows what making each part saves, mails materials between your alts and queues the crafts.

---

# Subassembly

A Gnomish Universal Remote needs gizmos, which need bars, which need ore, and the smelting is
Mining, not Engineering. Subassembly prices that whole tree at the lowest AH listings and starts
each part on whichever is cheaper, buying it or making it. You can switch any part. Then it tells
you what to buy, fetch from the bank or mailbox, send to an alt and craft, one step at a time.

## What it does

- **One panel.** A small panel docks beside the profession window, the Auction House, your bank
  or the mailbox. Its Next card says what to do now and has the one button for it: Craft Next,
  Search in Auctionator, Grab from bank, Take from mail, Send mail or Buy from vendor.
- **The whole tree.** Every part and sub-part shows its quantity, its buy price, its make cost
  and what making it saves. Mining and Engineering steps sit in the same plan.
- **Buy or Make.** Each part starts on whichever is cheaper, and one click switches it. Saving 1c
  by smelting your own copper? Click Buy and move on. An automatic choice only flips once the
  other way is at least 5% cheaper, and a part stays on Make while you hold the ore you bought
  for it.
- **Prices.** Parts are priced at the lowest listing from your last scan. At the Auction House, a
  live quote walks the listings for the amount you need, so a batch of 30 isn't priced off one
  cheap stack. Materials you already own count at their AH value, because farmed ore isn't free.
  Spare output from multi-yield recipes is credited at market value, and sale value is after the
  5% AH cut.
- **Several plans.** The default view, All plans, totals every plan and shops for all of them in
  one trip. Pick one plan in the menu to see, shop for and craft just that one. There's an option
  to clear finished plans.
- **Alts.** Turn on "Let alts craft steps they know" and all your characters share the same
  plans. Each step's materials go to the character who crafts it. Your miner smelts the bars and
  mails them to your blacksmith, and the blacksmith buys their own vendor reagents. The character
  you're on gets first claim on its bags, mail and bank, so you can craft what you can right away.
- **Shopping.** One click sends the list to Auctionator or Forever Profiteer. With the AH open, it searches
  the list straight away. At a vendor, Buy from vendor buys the reagents your plans need, or turn on
  the option to buy them as soon as you open the vendor.
- **Mail and bank.** What's in your mailbox, what you just bought at the AH and what you mailed
  your own characters all count as yours, so the list doesn't ask you to buy them again. Take
  from mail takes only what your plans need and leaves COD letters and gold alone. Send mail
  attaches each alt's materials, addresses the letter and sends it. Grab from bank moves planned
  materials into your bags, because crafting only uses bags. Options, off by default, do the
  taking, grabbing and sending for you when you open the mailbox or bank.
- **Tools and stations.** Recipes that need an Arclight Spanner, a Blacksmith Hammer or an Anvil
  say so. A missing tool is fetched from your bank or mail if you have one, or goes on the
  shopping list once. Away from the station, the card says "Go to an Anvil" instead of trying to
  craft.
- **Craft queue.** Parts come first, one profession at a time. Craft Next crafts the next batch
  or opens the right profession, and the card says "Crafting 3 of 12" while the batch runs.
  Click a ready step to craft it next, or drag steps into your own order (parts stay first). Each step shows its craft
  time, and the Queue shows the time left.
- **Master Chef.** Subassembly reads each character's rank in the Master Chef Legacy talent.
  Cooking plans still count crafts, so you buy materials for exactly the crafts you planned. The
  extra food shows as a forecast in the yield and profit, like "~45 expected" on 30 crafts. An
  extra only counts toward a later step once it's in your bags.
- **Lists.** Save the things you sell as a list, each with a target stock. Restock plans only
  what's short, counting your bags, bank, mail, alts and what you have on the Auction House;
  Plan full amounts plans the whole list. Add items by typing part of their name, from your
  current plans, or by dragging them onto the list. Both work in whole crafts and raise the plans you
  already have instead of adding duplicates.
- **Opportunities.** Every recipe you know, ranked by what the final craft earns with its parts
  at market price. A recipe whose last step loses money doesn't rank well just because its parts
  are cheap to make, and the tree marks that step with an orange **!**.
- **Reloads.** The queue is worked out from your bags, so it picks up where it was after a reload
  or logout.

## Works with

You need one price addon. The rest are optional.

- Prices come from Auctionator, TradeSkillMaster, Countinghouse or Forever Profiteer. You pick which comes first.
- Subassembly reads recipes from your own profession windows and tells you which professions it
  hasn't read yet. SkillUpForever can fill in professions you haven't opened and alts it has seen.
- BagBrother/Bagnon or Syndicator tell it what your alts hold, if you opt in. Shopping then lists
  who mails what to whom.
- The minimap button is a standard LibDBIcon button, so button collectors and broker bars such as
  Titan Panel, Bazooka and ChocolateBar can pick it up. Hide it in Options or with `/sub minimap`.

## Getting started

1. Open each profession window once so Subassembly can read your recipes. Or press Read in the
   planner, or type `/sub read`, and it opens them for you.
2. Scan the Auction House with your price addon.
3. In a profession window, select the recipe, set the Create box to how many crafts you want and
   press Add to Subassembly.
4. Open the planner with the Subassembly icon in the profession window's title bar or with the
   minimap button. Switch any parts you like between Buy and Make.
5. Follow the Next card until the plan is done.
6. Bind a key for Craft Next under Esc → Options → Keybindings → AddOns → Subassembly → *Craft
   next step*.

## Commands

| Command | Effect |
|---|---|
| `/sub` | Open or close the planner |
| `/sub add <item> [qty]` | Plan a craft, by item link or ID |
| `/sub next` | Craft the next step, for macros |
| `/sub list` | Send the shopping list to Auctionator or Forever Profiteer |
| `/sub quote` | Live-quote the shopping list, with the AH open |
| `/sub grab` | Move planned materials out of the bank, with the bank open |
| `/sub read` | Open and read the professions Subassembly hasn't seen yet |
| `/sub minimap` | Show or hide the minimap button |
| `/sub status` | Print the price source, recipes and crafting mode it sees |
| `/sub options` | Settings |

## For addon authors

Subassembly has a public API: what an item cost to craft (from the craft log), what it costs to
make now, craft history, recipes, plans and lists, plus calls to add plans and list items. Look
for `Subassembly.API.v1`. See the [API reference](https://github.com/42ndDesign/Subassembly/blob/main/docs/API.md).

## Good to know

- One press per batch. Forever only lets addons craft from a key press or click, so Subassembly
  can't chain batches. Press Craft Next once per batch, and the card says when the next one is
  ready.
- Subassembly never buys at the Auction House for you. Auctionator or Forever Profiteer searches, you click Buy.
- It only plans recipes your characters know.
- There's no price history or forecasting. Plans use the lowest listings from your last scan.

Source: https://github.com/42ndDesign/Subassembly · MIT license
