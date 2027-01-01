# Changelog

## v0.13.0

- **Lists show what each item earns.** A new Profit column gives each list item's profit per craft at today's prices, the same figure Opportunities shows for it, from the same prices. Items that lose money get an orange **!** before their name, so you can see when Restock would plan crafts at a loss. Hover an item for its parts' cost, sale price, margin and gold per hour.
- **See what Restock will earn before you press it.** Under the short / planned / stocked counts, the Lists summary says what the crafts Restock would add earn in total, and how many of those items lose money or have no price.
- **Have includes your auctions.** The On AH column is gone: Have now counts bags, bank, mail, alts and your auctions together, as Restock always did. Hover an item to see each source, auctions included.

## v0.12.2

- **Restock no longer plans list items your alts already hold.** Take a list that has both a part and something made from it, such as Ultrasafe Transporters and EZ-Thro Field Transporters. Planning the EZ-Thros would mail the Ultrasafes from your bank alt to craft with, so Restock counted them as used and planned the same number of Ultrasafes again. Now your alts keep their copies of anything on a list, up to its target, and those count toward the target. The crafts make fresh parts instead. Copies above the target are still mailed over as parts, and your current character's bags and bank are used as before.
- **Profiteer's Buy box fills in after a reload too.** Starting the box at the quantity you need only worked in the session you sent the shopping list. After a `/reload` or a restart, searching the "Subassembly" list in Profiteer left the box at 1.

## v0.12.1

- **No more taint errors from ping markers.** v0.11.7 stopped Subassembly measuring nameplates when a profession window opened, but it still measured the marker the game puts on a ping ("PingPin … Can't measure restricted regions"). To place its title bar button it now looks only at the profession window's own buttons, where TradeSkillMaster puts its button, and never at anything else on the screen.

## v0.12.0

- **Works with Forever Profiteer.** Profiteer is a new price source in Options, so Subassembly can use its scans and its desktop app's prices, with no Auctionator needed. Send to Profiteer puts everything you still need to buy on a Profiteer shopping list called "Subassembly", and with the Auction House open Profiteer searches it. With both add-ons installed, prices and the shopping list go to whichever comes first in Options (Auctionator, unless you change it). You don't need Profiteer's "Stand in for Auctionator" setting.
- **Profiteer's Buy box starts at the quantity you need.** After Search in Profiteer, picking an item's price fills the box beside Buy with what the shopping list still needs, as Auctionator does, instead of 1. It goes down as you buy, stays within Profiteer's own buy limits, and leaves a number you typed alone. Use the Buy button: double-clicking a price still buys the quantity set in Profiteer's settings.
- **The window docks beside Profiteer's.** At the Auction House it sits on the right or left of Profiteer's window, wherever there's room, and moves when you drag that window. With no room on either side it sits on top, and you can drag it where you like.

## v0.11.7

- **No more nameplate taint errors with Plater.** When a profession window opened, Subassembly measured the frames around its title bar button to step past other add-ons' buttons, including the nameplates Plater puts on the screen. The client doesn't let add-ons measure nameplates, so BugSack filled with "Can't measure restricted regions … Lua Taint: Subassembly". Unit frames such as nameplates are now skipped without being measured.

## v0.11.6

- **Send mail no longer gets stuck.** If Subassembly missed the mailbox closing, it still thought you were at one: the Next card said "At the mailbox", and Send mail started without a mailbox, then waited forever for the server to answer. It held the plan's recalculation the whole time, so Next stopped moving even with crafts ready. Now the mail window closing counts as leaving the mailbox, closing the mailbox stops a send that's waiting, and a letter with no answer after 30 seconds gives up and says so in chat.

## v0.11.5

- **See what a craft cost from its base materials.** "Last crafted" and the Craft Log charge a part at its price, even when you made it yourself, so a craft of several tiers can look like it barely gains. The new option **Show crafting costs from base materials** (off by default) counts parts you crafted at what their own materials cost, through every tier. Item tooltips then also show **Break-even on the AH**: the lowest listing that covers that cost after the AH's 5% cut (deposit not included). It works for crafts already in your log. The log doesn't see sales, so parts you crafted, sold and bought again can count as crafted.

## v0.11.4

- **The craft log prices a batch at what the batch costs.** Each cast's reagents were priced for that one cast, so a live quote only ever counted the cheapest few listings, even when the batch bought far more. They're now priced for the whole batch (a Craft Next batch, or Create All), or for the total your plans need when the planner prices the item that way, as Shopping does.
- **Materials you hold get crafted.** A part only stayed on Make for the materials you held if it was already on Make. When its price tipped to Buy (a live quote walked deep for the whole amount, as if you held none of it), its step left the Queue. Craft Next then showed the next character's step ("Mail N items to …") with your ore still in your bags. A part now goes on Make when you hold at least half of every material its crafts take.
- **Send mail sends only what's needed from a partial stack.** Attaching a split stack took the whole stack with it, so mailing 2.5 stacks out of 2.8 sent all 2.8. The part is now split into an empty bag slot first, and that stack is attached. With no empty slot, that part waits and chat says what wasn't sent.
- **No more mail ping-pong.** When an alt held materials its own step needed, this character's steps could claim them first. Then the alt mailed them here, and this character made more and mailed them back. This character now takes from alts only what they don't need for their own steps.
- **A part's step always comes before the step that uses it in the Queue.** Steps at the same depth were sorted by profession name, so a Blacksmithing step could come before the Mining step that smelts its bars.

## v0.11.3

- **Click a recipe to find it in the profession window.** Clicking a step in the Queue or a row in Opportunities shows its recipe in the profession window: the window's own search box is filled in with the recipe's name, so the list shows just that recipe for you to click. Clicking a ready step in the Queue still makes it the next craft too. If the window is closed or on another profession, Subassembly says which profession to open and searches when you open it (within two minutes). A step made by another character says who makes it. Subassembly fills in the search box instead of selecting the recipe itself because, on this client, selecting a recipe from add-on code can stop the window's own Create button working until a /reload, and opening a recipe from add-on code closes the window.
- **Plain wording for short markets.** The tooltips say "the most expensive listing" where they said "the dearest listing".

## v0.11.2

- **The profession window's Subassembly button makes room for other add-ons.** TradeSkillMaster puts a button in the same place, at the top right of the crafting window. Subassembly's button now moves left past any add-on button that sits where it would go, and moves back when there's none.

## v0.11.1

- **Restock keeps what a list holds.** When one list item is a part of another (Gadge Transporters and EZ-Thro Gadge Transporters), Restock counted the parts on hand toward the part's own target, then the planner used those same parts to craft the other item, so the part ended below its target. Restock now leaves out what your plans will use as parts, its own new plans included. The item's tooltip in Lists shows how many are set aside as parts.

## v0.11.0

The Queue is yours.

- **Pick the step to craft.** Click a ready step in the Queue to make it the next one: Craft Next (button and key) crafts it, opening its profession first if needed. Drag any step by its grab tab to reorder the Queue. A step always stays below the steps that make its parts and above the steps that use what it makes, so the order can't ask for a craft before its parts. Only a step with its materials in your bags can be picked. Your order is kept until you change the plans (add one, change a quantity, switch Buy or Make); a plan cleared because it's finished keeps it. **Planner order** puts the planner's order back.
- **Craft time in the Queue.** Each step shows how long its crafts take (crafts x cast time), and the tab shows the time left for the whole queue and for what you can craft now. A step with no cast time shows ?.
- **The Queue counts down during a batch.** Since v0.10.4 the counts held still until a batch ended. Now each step's crafts left and what's ready count down with every cast, and the times tick down through each cast, while the rest of the window still updates once at the end.

## v0.10.4

Steady counts.

- **A craft lands in one step.** The plan's count went up on the cast, and the bags were read about half a second later, so Shopping and the Queue jumped twice for each craft. Subassembly now waits from the start of a craft until the bags have settled after it (2 s at most), then updates both at once. A Craft Next batch, or the profession window's Create All, updates once when the whole batch ends; the Next card shows the batch's progress meanwhile.
- **Loot doesn't recalculate.** A bag change only recalculates when it changes the count of something a plan or a list uses, or a tool a step needs. At the bank, the mailbox or a vendor every change still counts, since free bag slots decide the errands there.
- **Bursts wait for quiet.** Bag updates and recalculations wait until things have been quiet for a moment, with a longest wait, instead of firing a fixed time after the first event and cutting a long burst in half.
- **Vendor buying is held** the way Take from mail and Grab from bank are: the shopping list updates once the purchases are in your bags.
- **One redraw per frame.** A cast, its batch and the model each redrew the whole window; now they share one redraw.

## v0.10.3

- **No changes you'll see in game.** Subassembly is now type-checked against the WoW API on every change, so a misspelt API call, or a wrong argument to Auctionator, SkillUpForever or ForeverCore, is caught before a release, where before it could quietly stop a price or recipe from loading.

## v0.10.2

Prices you can trust.

- **A final product's sale value uses what you saw at the Auction House.** The product's own quote was fetched and then ignored: the sale value came from the last scan only. It now uses the lowest listing by someone else, so your own auction no longer counts as the price to beat.
- **A live price doesn't fall back to an older scan after 10 minutes.** Subassembly keeps the lowest listing it saw for each item, with when it saw it, and uses it until your price add-on's scan has changed since. Only a quote's depth (how many at what price) still expires, and the window now redraws when it does, not at the next unrelated event.
- **Short markets are priced as listed.** When the AH lists fewer than you need, the units listed are priced at their listing prices and the rest at the most expensive listing. The Tree and Shopping say how many are listed. Before, the quote was dropped without a word and the scan price used. An item used in several branches or plans is priced once, for the total, and quoted for that total.
- **"None listed" when the AH has none.** An item with no listings was priced at its old scan price as if you could buy it. Now it has no buy price (vendor items still do), the Tree and Shopping say *none listed*, and a sale value falls back to the scan. Searches wait for the client to load the item first, and a search with no answer is tried once more.
- **Opportunities and the Tree agree.** Every view (Tree, Shopping, Opportunities, Lists, the public API) prices from one snapshot taken at each recalculation. Before, Opportunities read fresh prices on every redraw.
- **Every price says where it came from.** Tree and Shopping tooltips show *live quote, 4 min ago*, *last scan, today* or *vendor*, and the plan's top row shows where the sale price came from. The Profit tile's tooltip counts the parts priced by each source, with the oldest, and names the sale price's source.

## v0.10.1

- **The Tree's top row shows the whole plan's profit**, parts included, the same figure the Profit tile adds up. Before, it showed only the final craft with its parts at market price, so a plan could read as a loss there while the Profit tile and the rows below it showed a gain. The orange **!** still marks a plan whose final craft loses on its own, and hovering the row still breaks it down into the final craft and what making the parts adds.

## v0.10.0

- **Public API for other add-ons.** `Subassembly.API.v1` lets other add-ons read what an item cost to craft (from the craft log), what it would cost to make now, its break-even price, craft history, usable recipes, plans, lists and Opportunities, and add plans and list items or open Subassembly's windows. Nothing it offers removes your data, and every write is announced in chat. Plans and list items another add-on adds say so in their tooltip ("Added by ..."). See [docs/API.md](https://github.com/42ndDesign/Subassembly/blob/main/docs/API.md).
- **Live quotes price grouped auctions correctly.** When the Auction House grouped several identical auctions into one row, the quote divided their price by how many there were, so seven 14.40g auctions read as 2.06g each. Buying looked far cheaper than it was, and the Tree's Buy | Make choices and profit could disagree with Opportunities.
- **Craft time and gold per hour.** The Tree has a **Time** column: how long the crafts for each made part take, from each recipe's cast time, and the plan's total on its top row. Bought parts that could be made show in grey what making them would add. Hover a part to see what making it earns per hour and what the whole plan would earn per hour if you bought it instead. The Profit tile shows the gold per hour of your plans (the margin moved into its tooltip), the plan menu shows each plan's time left, and Opportunities has a gold per hour column with a **Gold/hr** sort. Times count casts only, for what's left to make, the same way costs do; travel and Auction House time aren't included. The window is a little wider to make room.

## v0.9.1

- **Hide planned is on by default**, for everyone, including if you've run v0.9.0. Untick it on Opportunities to list planned items again; that's remembered. The checkbox also sits further from the window's edge.

## v0.9.0

- **Change a plan's quantity in the Tree.** Each plan's top row in the Tree has a quantity box with **-** and **+** where the parts have Buy | Make, so with All plans selected you can change any plan without picking it first. It counts whole crafts; the mouse wheel steps it too, and Shift steps 10 crafts at a time. The quantity box and - / + in the header are gone, and the plan picker uses the full width.
- **Post buttons no longer flicker during live quotes.** Each quote's search now goes out the moment the Auction House is free, so the AH doesn't sit idle for a split second between searches. Blizzard's, Auctionator's and FirstListing's Post buttons stay greyed for the run instead of switching on and off. Auctionator's may still blink for a single frame now and then. Post once the quotes finish.
- **No duplicate request for your auctions after a post.** Subassembly now sees another add-on's request for your auctions (FirstListing's, say) even when it's made right as the post goes through, and no longer asks a second time. Your auctions now count as out of date from the moment a post or cancel is sent, by any add-on, not from when the Auction House confirms it.
- **Hide planned opportunities.** The Opportunities tab has a **Hide planned** checkbox: items you already have a plan for (any plan, including finished ones you haven't cleared) drop out of the list. It's remembered.

## v0.8.3

- **Taking materials no longer fills your bags with half of everything.** Take from mail and Grab from bank now take materials in craft order, one step's full set at a time, and stop while 2 bag slots are still free so the crafts have somewhere to put what they make. If a step's set doesn't all fit, they take as many whole crafts' worth as fit. Before, they took whatever came first in the mailbox or bank until the bags were full, which could leave no step with everything it needs and no room to craft. When some is left behind, the chat line says from which step on; craft, then take more. Mail attachments are taken whole, so a step may get a little more than it needs.
- **Grab from bank tops up stacks you already carry** before using an empty slot.
- **The Next card knows when your bags are full.** At a mailbox or the bank it only offers to take what fits. When nothing fits and nothing can be crafted, it says to free a few bag slots. With nothing left to buy, it says whether the rest is in the mail or the bank.
- **Fewer auction house requests.** After you post or cancel an auction, Subassembly asks the server for your auctions only if no other add-on (FirstListing, say) already has: everyone gets the same answer. If another add-on's request goes unanswered for 5 seconds, Subassembly asks itself.

## v0.8.2

- **Buy instead of mailing from an alt.** In the Shopping tab, each item under "Mail from <alt>" has a **Buy** button: Subassembly leaves that alt's copies alone and puts what's needed on the buy list. It's a one-off: it applies to the current plans (or the selected one) and ends with them, so new plans mail from alts as usual. The bought row has a **Mail** button to undo it. Lists still count the alt's copies as stock.

## v0.8.1

- **"Last crafted" in item tooltips.** Anything you've crafted shows what each one cost in your last batch (reagents priced when you made them) and the date, next to the other add-ons' last bought and sold lines. Options has a checkbox to turn it off.

## v0.8.0

- **Craft log.** Every craft any of your characters makes is recorded in Subassembly's saved variables: when, which character, the recipe, how many it made (the client's real result when it reports one, Master Chef extras included, else the recipe's yield) and the reagents it used. Tools outside the game can read it to tie each sale back to the craft and what it cost. Only recipes Subassembly has seen are logged, so open each profession window once. The log keeps the newest 20,000 crafts. `/sub status` shows how many are recorded.
- **Craft Log window.** `/sub crafts`, the book button at the bottom of the main window, or a key binding opens a second window. Pick anything you've crafted (or search for it) to see how many you made in the last 30 days, what each cost on average next to the AH price now, a bar chart of cost each per day you crafted it, and every batch with its reagents priced as they were at the time. Reagent prices (live quote, last scan or vendor) are now saved with each craft. Crafts logged before this get their reagents priced from Auctionator's history for the day they were made (the midpoint of that day's low and high, or the nearest scan within a week); any reagent still without a price uses today's and is marked with ~.
- **Soulbound copies aren't stock.** A list's "Have" leaves out soulbound copies in this character's bags and bank (say, the Bind on Use gadget you've used yourself), so a target of 1 still asks for one to sell. The row's tooltip shows them as "Soulbound (not counted)". Your other characters' copies still count: BagBrother and Syndicator don't say whether an item is bound.

## v0.7.0

- **Adding to a list by name.** Start typing in the Lists tab's search box and it suggests the items your characters can craft that match (names that start with what you typed come first). Click one, or use Up/Down and Enter. Items already on the list are greyed out. Adding by item ID is gone.
- **+ Current plans** adds every planned item that isn't on the list yet, with its planned amount as the target. Dragging an item from your bags onto the list still works, and an empty list says how to add things.
- Opportunities sorts by **margin** (profit relative to the parts' cost), highest first. **Sort: Margin | Profit** at the top right switches back to profit per craft, and it remembers your choice.

## v0.6.0

- **Lists: target stock.** A list is a saved set of end products, each with how many you want in stock. The new Lists tab shows each item's target, what you have (bags, bank, mail and what's on its way, plus your alts through BagBrother/Bagnon or Syndicator), what's on the Auction House and how many to make. **Plan full amounts** plans every item at its target; **Restock** plans only what's short. Both work in whole crafts, count cooking at your Master Chef expected yield, and raise a plan you already have rather than add a second one, never lowering it. Add items by dragging them onto the list or by item ID, or save your current plans as a list.
- **Your auctions count as stock.** Each character's own auctions are read whenever it opens the Auction House, and anything you post is added straight away. Whether an auction sold is only known at the next visit; an auction past its end time stops counting, since it's back in the mail.
- The plans menu has **Clear all** (click twice) to remove every plan.
- The plans menu shows 14 plans and scrolls with the mouse wheel past that (it stopped at 8). The Lists picker scrolls the same way.
- The profession window's Subassembly button is now a small icon in its title bar, beside the minimize and close buttons.

## v0.5.0

- **Master Chef forecasts extra results.** Subassembly reads each character's rank in the Master Chef Legacy talent (10% per rank of an extra result when cooking). Cooking plans still count crafts: 30 Fried Fish is 30 crafts and materials for 30, and each cast counts one toward the plan however many results it gives. The extras show as a forecast: "~45 expected" on the plan's top row, "Master Chef: expect" in its tooltip, and in the sale value and profit. Opportunities shows the expected yield as "~x1.5". The extras are never planned on: a cooked part used further up the tree counts only once it's in your bags. Ranks are read on login and when talents change; if the talent is known but its rank can't be read, it counts as 30% (what the tooltip says).

## v0.4.1

- **Buy | Make choices hold steady.** A plan remembers each part's automatic choice and only switches once the other way is at least 5% cheaper, so near-equal prices (ore vs. bars) no longer flip it back and forth.
- **What you bought for a part is used.** A part on Make stays on Make while you hold its materials, even if buying becomes cheaper. Before, buying the cheapest ore raised the next ore quote, the bars flipped to Buy, and the queue asked you to buy bars with the ore in your bags.
- Hover the chosen Buy or Make button to see when it's being held.

## v0.4.0

- **Plans are shared across your characters** when "Let alts craft steps they know" is on. Every character sees and works on the same plans; plans a character already had join when it logs in (the same item folds into one plan). Turning the option off gives the shared plans back to the character that turned it off.
- **Materials go where they're crafted.** Each step's materials are gathered at the character who crafts it. If your blacksmith makes the final item, the bars your miner smelts and the AH purchases for it are mailed to the blacksmith, not to whoever is logged in. Alts mail each other directly, and spare output stays with whoever made it.
- **The character you're on comes first.** Its own crafting gets its bags, mail and bank before anything is mailed to an alt, so you can craft what you can right away.
- **Vendor reagents for an alt's step are bought by that alt** instead of bought and mailed. Shopping lists them under "<alt> buys from a vendor", and the Next card mentions them while you wait.
- **Send mail.** At a mailbox, the Next card offers to send each alt what it crafts with: planned items still in the mailbox are taken first, then everything is attached from your bags (splitting stacks as needed), addressed with the alt's full name and sent, up to 12 stacks a letter. Items in your bank are on the Grab from bank list first. Away from a mailbox the card says "Mail N items to <alt>". Shopping groups mail by sender and recipient.
- New option: **Send alts their materials automatically** when a mailbox opens (after taking from the mail, if that's on). Auto-take and auto-send now wait for the inbox to load.
- Mail to your own characters is recognized by their full first and last name, and counts as theirs until they open their mailbox (up to 30 days).
- New option: **Clear finished plans automatically** as soon as their last item is made.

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
