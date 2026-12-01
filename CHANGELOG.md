# Changelog

## v0.3.1

- The quantity counts whole crafts. For a recipe that makes several at once (Mithril Gyro-Shot makes 200), a typed amount rounds up to a whole number of crafts, and - / + and the mouse wheel step one craft at a time (Shift: 10 crafts).
- **Add to Subassembly** reads the Create box as crafts, as the profession window does: 1 craft of Mithril Gyro-Shot plans 200, not 1.
- Opportunities ranks recipes by the final craft's own profit, with its parts at market price. Before, a recipe whose parts were profitable to make could look profitable even when the last step lost money, and you'd have earned more making the parts and selling those. The tooltip still shows the profit when you make the parts too.
- The Tree's top row shows the final craft's own profit, with an orange **!** when it's a loss. Hover it to see the final craft, what making the parts adds, and the total. The header's Profit tile says "last craft loses" when that happens.

## v0.3.0

- **All plans** is the default view. The header totals every plan, the Tree shows each plan's tree one after another, and Shopping, the queue and the Next card cover them all, as before. Pick one plan in the plan menu to see, shop for and craft just that one; the Next card then says "THIS PLAN ONLY". Back to All plans from the top of the menu.
- Adding a plan no longer switches the view to it.
- A minimap button: click to open the planner, right-click for options, drag it around the minimap. It's a standard LibDBIcon button, so button collectors gather it and broker bars (Titan Panel, Bazooka, ChocolateBar) can show it instead. Hide it in Options or with `/sub minimap`.
- Right-clicking Subassembly in the add-on compartment menu opens Options.
- Professions you haven't opened yet are no longer silently missing. Subassembly knows which crafting professions each character has, and says which it hasn't read: in chat at login, in the Next card before your first plan, and at the top of Opportunities. **Read** (or `/sub read`) opens each one, reads its recipes and closes it again.
- The quantity box applies by itself: a moment after you type, or when you click away. Enter still works, and Escape undoes the edit. New - / + buttons and the mouse wheel step it (hold Shift for 10).
- Fixed the Next card flickering between "Crafting…" and "Craft N × …" during a batch. It now says "Crafting 3 of 12" until the batch finishes.
- Fixed the Shopping count jumping around while taking from the mail or grabbing from the bank. It updates once the items have landed in your bags, and it now counts mailbox rows too.

## v0.2.0

- The panel is a little wider (420 px) so each part shows a Buy | Make toggle with the current choice lit, instead of one chip.
- The footer hint is no longer cut off.
- Options has a gear icon and a frame.
- Removed the small Craft Next button from the footer. Craft Next is the big button in the Next card; while the card is about the AH, bank, mailbox or a vendor, use the key binding.
- Mail counts as yours. At a mailbox Subassembly reads your inbox (as Bagnon does) and plans with what's there; AH purchases and mail you send your own characters count as "on the way" until a mailbox shows them, so the shopping list stops asking you to buy them again.
- At a mailbox the Next card offers **Take from mail**: only what your plans need, one attachment at a time, never COD letters or gold. Opening a mailbox with planned materials in it opens the panel.
- New options, off by default: take planned materials from the mail automatically, and take them from the bank automatically.
- Tools and stations. Recipes that need a tool in your bags (Arclight Spanner, Blacksmith Hammer, Runed Copper Rod...) or a station (Anvil, Forge) say so. A missing tool blocks that step: the Next card says "Get an Arclight Spanner", and it's fetched from your mailbox or bank or added to the shopping list once (not per craft). Away from the station, the card says "Go to an Anvil" instead of trying to craft. Hover a part in the Tree for its station and tools. Read from the profession window, so open each profession once after updating.

## v0.1.0

First release.

- Plan any craft you know: the full component tree across professions, priced at the lowest AH listing from your last scan.
- Every part shows its buy price, its make cost and what making it saves. Switch any part between Make and Buy; choices last for that plan.
- Spare output from multi-yield recipes (like Smelt Bronze) is credited at market value. Sale value is after the 5% AH cut.
- A compact panel that docks beside the profession window, the Auction House or your bank. A **Next** card always says what to do and holds the one button for it: Craft Next, or Search in Auctionator, Grab from bank or Buy from vendor when that window is open. Tree, Shopping, Queue and Opportunities views below it.
- Add plans from the profession window: **Add to Subassembly** on the recipe page uses the quantity in the Create box. A **Subassembly** button on the profession window opens the panel.
- Live quotes at the Auction House price the exact quantity you need from the real listings.
- Shopping list: send it to Auctionator (with the AH open, Auctionator searches it straight away), buy vendor reagents (optionally automatically), grab materials from your bank, and see what to mail from alts (optional). Opening the bank when a plan needs something from it opens the panel.
- Craft queue: parts first, one profession at a time. Craft Next (button or key binding) crafts the next batch or opens the right profession. One press per batch: Forever only allows crafting from a key press or click.
- Opportunities: every recipe you know, ranked by profit per craft.
- Optional integrations: Auctionator, TSM, Countinghouse, SkillUpForever, BagBrother/Bagnon, Syndicator.
