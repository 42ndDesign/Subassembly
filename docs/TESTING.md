# In-game test checklist

Turn on Lua errors first: `/console scriptErrors 1` (BugSack works too).

## 1. Setup
- [ ] `/sub status`: price source says **Auctionator**; SkillUpForever **found**.
- [ ] Open **Engineering**, then **Mining** (smelting). `/sub status` lists both professions and a recipe count.
      If it says *filtered list*, clear the profession window's search/filters and reopen.

- [ ] A Subassembly button sits on the minimap edge: click opens/closes the planner, right-click opens Options, drag moves it and it stays put after /reload. Options > "Show the minimap button" off hides it; `/sub minimap` brings it back. With a button collector installed, it's collected.

- [ ] On a character without SkillUpForever who hasn't opened Cooking: chat at login says Cooking isn't read; the Next card (no plans) offers **Read Cooking**; it opens Cooking, reads it and closes it. Opportunities then lists the cooking recipes.

## 2. Plan
- [ ] In Engineering, select **Gnomish Universal Remote**, set the Create box to 2, press **Add to Subassembly**. The tree shows Bronze Bar → Smelt Bronze →
      Copper/Tin Bar → ore, Whirring Bronze Gizmo, Flask of Oil, Tigerseye, Malachite.
- [ ] Hover rows: buy, make and saving numbers make sense against Auctionator.
- [ ] Click **Make** on Copper Bar → **Buy***. Root cost goes up by the saving shown. **Reset choices** (in the plan menu under the plan's name) undoes it.
- [ ] The Opportunities view lists your Engineering recipes, sorted by profit.
- [ ] **Hide planned** on Opportunities is ticked from the start (also after v0.9.0), with a margin between its label and the window's edge: items with a plan aren't listed. Untick and they're back; `/reload` keeps the choice.
- [ ] With All plans and two plans: each plan's top row in the Tree has **-** [n] **+**. **+** and **-** change that plan only (Shift: 10 crafts), typing a number applies after a moment, Escape puts it back. Nothing overlaps the name or the profit.
- [ ] The window is a little wider (464 px) and still docks beside the profession window and the AH with no overlap.
- [ ] Tree: a **Time** column between Buy | Make and the saving. Made parts show their craft time (their casts plus the parts made for them); the plan's top row shows the plan's total; bought parts that could be made show a grey **(+m:ss)**; parts with no recipe show nothing. Nothing overlaps the quantity box on the top row. A plan over an hour shows its h:mm:ss time, and a bought part its grey (+h:mm:ss), without being cut off in the 38 px Time column.
- [ ] Hover a made part: **Adds craft time** (crafts x cast, + parts), **Making earns N g/hr**, **Plan without it N g/hr**. Hover a bought part with a recipe: **Making would add**. Hover the top row: **Craft time m:ss · N g/hr**.
- [ ] Tree: each plan's top row shows the plan's profit, matching its **Profit** line in the tooltip. A plan whose final craft loses but whose parts make up for it shows an orange **!** before a green profit; its tooltip's **Final craft** is negative.
- [ ] Switch a made part to Buy: its time turns grey (+m:ss) and the plan's time drops by that much.
- [ ] Profit tile: the corner shows **N g/hr**; hover shows Craft time and Margin. With a plan whose last craft loses, the corner still says **last craft loses**.
- [ ] Plan menu: each unfinished plan shows **m:ss left**, All plans shows the sum, finished plans show none. Long plan names don't run into the time-left text.
- Cast times come from `C_Spell.GetSpellInfo(id).castTime` (milliseconds). Confirmed on Forever 2026-12-13: smelts and cooking 3.0s, Whirring Bronze Gizmo 5.125s, Gnomish Universal Remote 12.5s; the global `GetSpellInfo` doesn't exist.
- [ ] Opportunities: a **g/h** column, and **Gold/hr** sorts by it (unknown last). The tooltip shows the craft time and rate, and for "Making the parts too" its own time and rate. The header row (filter box, Unpriced, Sort, Margin / Profit / Gold/hr chips) fits without overlapping at the new width.
- [ ] A recipe the client gives no cast time for shows **?** for its time and rate, and the plan's time and g/hr show **?** too (unless that part is bought).

## 3. Shopping
- [ ] With two plans: the header says **All plans**, the Tree shows both, and Shopping's total covers both. Pick one plan in the menu: Tree, totals, Shopping, Queue and Search in Auctionator narrow to it, and the Next card says THIS PLAN ONLY.
- [ ] The window is a narrow panel docked beside the profession window (and beside the AH there), with no overlap.
- [ ] The Next card names what to do: "Get the materials" before shopping, "Craft N × …" once the materials are in your bags.
- [ ] Shopping view: Auction House section, bank section (after you've opened the bank once).
- [ ] At the bank: the Next card says **Grab from bank**; it moves the listed stacks into your bags.
- [ ] With FirstListing (or another add-on that reads your auctions) on: post an auction. Subassembly doesn't ask for your auctions again when the other add-on already has, and Lists still count the new auction in **Have** (its tooltip lists it under On AH).
- [ ] At the AH: the list gets quoted on open (chat says "live quotes updated"); rows show *live quote*.
- [ ] Hover a bought part in the Tree: **price from** says *live quote, N min ago* (or *last scan, today*, *vendor*). Hover the top row: the sale price's source is under **Sells for**. Hover the Profit tile: it counts parts by source with the oldest, and names the sale price's source.
- [ ] Wait 11 minutes after the quotes (or `/reload`): the prices don't jump back to the scan; tooltips still say *live quote, N min ago*. Then run an Auctionator scan: items whose scan price changed now say *last scan, today*.
- [ ] Plan more of something than the AH lists (a thin market): Shopping says *only N listed* in orange; the Tree tooltip says how many are priced at the most expensive listing.
- [ ] Quote an item nobody is selling: Shopping says *none listed*; the Tree tooltip says *None listed at the AH*, and the part switches to Make if it has a recipe.
- [ ] Opportunities and the Tree show the same cost for a part at the same moment (no quote arriving between).
- [ ] While the quotes run (several items on the list), Post buttons (Blizzard's sell tab, Auctionator, FirstListing) stay greyed (at most a rare one-frame blink in Auctionator's); they come back once chat says "live quotes updated".
- [ ] At the AH the Next card says **Search in Auctionator**: a "Subassembly" list appears in Auctionator's Shopping tab with quantities.
- [ ] At a trade-goods vendor: the Next card's **Buy from vendor** buys the planned Flasks of Oil (if the vendor sells them),
      in whole bundles. Then buy something by hand from the same vendor: does it still work?
- [ ] Buy a planned reagent at the AH (through Auctionator). The Shopping view moves it to **Your mailbox** as *on the way*, and it leaves the buy list.
- [ ] Open a mailbox: the panel opens beside it, the item shows as *mailbox*, and **Take from mail** takes only planned items. A COD letter and other mail stay put.
- [ ] With a big restock in the mail and only a few bag slots free: **Take from mail** takes the first steps' materials (deepest first), leaves 2 slots free and says in chat from which step on the rest stays. Craft them, take again: the next steps' materials come out. The bank grab does the same, and fills stacks you already carry first.
- [ ] Mail a planned reagent from an alt to this character; log in here: it shows as *on the way* before you visit a mailbox.
- [ ] With alt inventory on, an item under **Mail from <alt>** has a **Buy** button: click it and the item moves to the Auction House (or Vendor) section with a **Mail** button; `/reload` keeps it; **Mail** puts it back under Mail from <alt>. Finish or clear those plans, then plan something that uses the item again: it's mailed from the alt as usual.
- [ ] Options: turn on "Take planned materials from the mail automatically" and "…from the bank automatically"; opening the mailbox / bank takes them without a click.

## 4. Crafting (the important unknowns)
- [ ] Plan an Engineering item with the Arclight Spanner in your bank: the Next card says "Get an Arclight Spanner", Shopping lists it under Your bank (×1), and the Queue says "needs Arclight Spanner". Carry it: the step is craftable again.
- [ ] Plan a Blacksmithing item away from an anvil with the Blacksmithing window open: the Next card says "Go to an Anvil". Walk to one: Craft Next crafts.
- [ ] Bind *Craft next step* (Esc → Options → Keybindings → AddOns → Subassembly).
- [ ] With Mining open and ore in bags: press the key. **Does it smelt?** (CraftRecipe from a key press)
- [ ] Close all profession windows, press the key. **Does Mining/Smelting open?** (secure spell cast)
- [ ] After the smelts, press again: **does Engineering open**, then craft the Gizmo?
- [ ] **Taint check:** after Craft Next has crafted something, click Blizzard's own **Create** on a
      different recipe (a potion or a conversion if you have one). Does it still craft?
- [ ] Craft a Remote: the plan shows *1/2*. `/reload`: the queue and progress are still right.
- [ ] Enter combat with the window open: it hides, and comes back after combat. No errors.

Report back which of the bold questions failed.

## Steady counts (v0.10.4)
- [ ] Open the Queue tab and craft one step by hand with Blizzard's **Create**. **Do its counts change
      once, about half a second after the cast, and not twice?**
- [ ] Craft Next a batch of 3 or more. **During the batch, do Shopping and the Queue hold still** (the
      Next card counts the casts), then update once when it ends?
- [ ] Use **Create All** in the profession window: the same, one update at the end.
- [ ] Loot something no plan or list uses (mob drops, herbs) with the window open. **The window doesn't flicker.**
      Loot something a plan uses: its count updates.
- [ ] Buy planned reagents with Buy from vendor. **The shopping list updates once,** not row by row.

## The Queue is yours (v0.11.0)
- [ ] Plan something with parts from two professions, with materials for steps in both. In the Queue,
      click a ready step in the profession that isn't open. **Does it move to the top, and does Craft
      Next (button and key) open its profession and then craft it?**
- [ ] Drag a step by its grab tab. **Does a copy of the row follow the cursor while the list makes room
      where it will land, and does it stop above the steps that use it and below the steps that make
      its parts?** Clicking a step without its
      materials does nothing. `/reload`: **is your order still there?** Change a plan's quantity: the
      planner's order comes back.
- [ ] Set an order, then click **Planner order**: the planner's order comes back.
- [ ] **Does each step show a time, and the header the time left and the time ready now?** Compare one
      step with the Tree's Time column for the same part.
- [ ] Craft Next a batch of 5 or more. **Do that step's crafts left, its time and the header's times
      count down with each cast,** while Shopping holds still until the batch ends?

## Restock keeps what a list holds (v0.11.1)

- [ ] Make a list with an item and one of its parts (EZ-Thro Gadge Transporter and Gadge Transporter), with some of the parts in your bags and a target for each. Restock: the parts are planned too, not shown as stocked, and their tooltip shows "Parts for your plans (not counted)".
- [ ] Craft the plans: you end with both items at their targets. Restock again: nothing new is planned.

## Profit in Lists (SUB-4)

- [ ] Lists has no On AH column: **Have** is bags, bank, mail, alts and your auctions together, and its tooltip still lists each. A **Profit** column sits between the item name and Target: each item's profit per craft, green or red, blank when it can't be priced. A profit in the thousands of gold shows its coppers, not cut off, and there is room between it and the Target box.
- [ ] An item's Profit matches its **Profit** on Opportunities (untick **Hide planned** there if it's planned), at the same moment.
- [ ] An item that loses money has an orange **!** before its name and a red profit. Its tooltip says "One craft loses money at today's prices."
- [ ] Hover an item: Parts at market price, Sells for, Profit per craft, Margin and Craft time · g/hr, the same as the Opportunities tooltip. Where making the parts earns more, "Making the parts too" appears as well.
- [ ] With something short, the summary's second line says **Restock earns +N**, which is the profit per craft times the crafts Restock adds. With a losing item short: "(1 loses money)" in orange. When nothing is short, there's no second line. Both lines fit between **Plan full amounts** and **Restock**.

## Restock minimum (SUB-5)

- [ ] A **Min** box sits left of **Restock**, with "Min" in grey while it's empty. Its tooltip explains 5g / 75s / 15% / 0. The summary beside it still fits, wrapping if it must.
- [ ] Type `5g` and press Enter: short items earning under 5g a craft show a grey **skipped** in To make; their tooltip says "Restock skips it: … a craft is under the minimum (5g)". The summary counts "N skipped", and **Restock earns** leaves them out.
- [ ] Press **Restock**: skipped items get no plan, and chat ends "N skipped under 5g". Restock again: still skipped, nothing new.
- [ ] `15%`: items under a 15% margin are skipped and their tooltip gives the margin. `0`: only items that lose money are skipped.
- [ ] Type `abc`: chat says it can't read it, and the box goes back to the last minimum.
- [ ] Switch to another list: its own minimum shows (empty if it has none). `/reload`: each list keeps its minimum.
- [ ] **Plan full amounts** plans everything, skipped items included.
- [ ] Clear the box: nothing is skipped.

## Title bar button (v0.11.2)

- [ ] Open a profession without TSM: the Subassembly button is where it was, just left of Blizzard's buttons.
- [ ] With TradeSkillMaster enabled: the button sits left of TSM's, not on top of it. Close and reopen the window: it stays clear.

## Click to show the recipe (v0.11.3)

- [ ] Open Engineering, click a Queue step for an Engineering recipe: the window's search box shows the recipe's name and its list shows that recipe. Click the row in the list, then **Create**: it crafts (selecting stays the client's own, so nothing is tainted).
- [ ] Click a ready step: it moves to the top of the Queue *and* is searched for.
- [ ] Click an Opportunities row: same.
- [ ] Click a Mining step with Engineering open: chat says *open Mining to see ...*. Open Mining: the search shows it.
- [ ] With SkillUpForever's Route tab showing, click a step: the window goes back to the crafting page with the search filled in.
- [ ] A step made by an alt: chat says who makes it; the search isn't touched.

## Craft log
- [ ] Craft 3 of something (a batch), `/reload`, then check `SubassemblyDB.craftLog` in `WTF/Account/<account>/SavedVariables/Subassembly.lua`: 3 entries, right recipe (`r`), output (`o`), character (`c`) and reagents (`g`).
- [ ] Their `y` says `"result"` (the client's crafted-result event arrived after the cast). If it says `"yield"`, the event doesn't fire or comes before the cast on this client: counts fall back to the recipe's yield.
- [ ] Cook something with Master Chef ranks until an extra result procs: that entry's `n` is higher than the recipe's yield.
- [ ] `/sub status` shows the craft count.
- [ ] `/sub crafts` (and the book button at the bottom right of the main window) opens the Craft Log. Your crafted items are listed, newest first; typing in "Find an item" filters them.
- [ ] Pick an item: the tiles, the bar chart (one bar per day) and the batch table fill in. Hover a batch for its reagents and prices; hover a bar for that day.
- [ ] Craft something with the Craft Log open: it shows up within a second, priced (no ~).
- [ ] Crafts from before this version are priced too: their batch tooltip says the prices come from Auctionator's history for that day. Only reagents Auctionator never scanned near that day show ~.
- [ ] Esc closes it; it remembers where you dragged it.
- [ ] Hover something you've crafted (in bags, the AH, a chat link): the tooltip has *Last crafted <date>  <cost> each*. Craft another batch: the line updates. The Options checkbox hides it.
- [ ] Options: every checkbox and the buttons below them fit in the panel.
- [ ] Turn on **Show crafting costs from base materials** in Options, then hover something whose parts you crafted too: *Last crafted* says *(base materials)* and is lower when the parts were cheaper to make than to buy; *Break-even on the AH* is that cost plus the 5% cut. Off: the old line only.
- [ ] With it on, the Craft Log's chart title says *from base materials*, and a batch's tooltip says which parts were crafted. Switching the option updates an open Craft Log.

## Public API
Use 2841 (Bronze Bar) below, or substitute an item you craft. Items you have never crafted print `nil` for the craft-log lines. Each `/run` line prints its result.
- [ ] `/run local a=Subassembly.API.v1; print(a.IsReady(), a.MINOR)` prints `true 1`.
- [ ] `/run local c=Subassembly.API.v1.GetItemCost("Test", 2841); print(c.lastCrafted and c.lastCrafted.each, c.avgCrafted and c.avgCrafted.each, c.makeNow and c.makeNow.each, c.buyNow and c.buyNow.each, c.sellNow and c.sellNow.each)` prints copper values (nil where unknown), not an error.
- [ ] `/run print(Subassembly.API.v1.GetBreakEven("Test", 2841, "makeNow"))` prints a copper price a little above the make cost (the AH cut). `"lastCrafted"`, `"avgCrafted"` and `"buyNow"` work too.
- [ ] `/run print(Subassembly.API.v1.GetBreakEven("Test", 2841, "bogus"))` raises "Subassembly API: basis must be ..." pointing at that line.
- [ ] `/run local h=Subassembly.API.v1.GetCraftHistory("Test", 2841, 3); print(h and h.made, h and h.recent, h and #h.batches, h and h.batches[1] and h.batches[1].character)` prints at most 3 batches.
- [ ] `/run local l=Subassembly.API.v1.GetCraftedItems("Test"); print(l and #l, l and l[1] and l[1].itemID)` matches the first item in the Craft Log.
- [ ] `/run local r=Subassembly.API.v1.CanCraft("Test", 2841); print(r and #r, r and r[1].recipeID, r and r[1].crafter, r and r[1].prof)` prints a recipe if you can make it, else `nil`.
- [ ] `/run for _,p in ipairs(Subassembly.API.v1.GetPlans("Test")) do print(p.id, p.itemID, p.qty, p.made, p.addedBy) end` lists your plans.
- [ ] `/run for _,l in ipairs(Subassembly.API.v1.GetLists("Test")) do print(l.id, l.name, #l.items) end` lists your lists.
- [ ] `/run for i,o in ipairs(Subassembly.API.v1.GetOpportunities("Test", 3)) do print(i, o.itemID, o.cost, o.sell, o.profit) end` prints up to 3 rows, best profit first. Money is per craft (compare with the Opportunities view).
- [ ] `/run print(Subassembly.API.v1.AddPlan("Test", 2841, 3))` prints a plan id and a total rounded up to whole crafts. Next frame, chat says "Subassembly: Test added a plan (Bronze Bar ×4)". Run it again: "Test raised a plan (...)".
- [ ] Open the plan menu and hover the new plan: the tooltip shows "Added by Test". A plan you made yourself has no such line.
- [ ] `/run print(Subassembly.API.v1.AddPlan("Test", 6948, 1))` (Hearthstone, not craftable) prints `nil not_craftable` and adds nothing.
- [ ] `/run print(Subassembly.API.v1.AddToList("Test", 2841, nil, "API test"))` prints a list id and a target. Chat says 'Test created list "API test"' and 'Test added Bronze Bar to list "API test"'. The list you had selected is still selected.
- [ ] Hover that item in the Lists view: "Added by Test". Run the line again: nothing is printed to chat. Then `/run print(Subassembly.API.v1.AddToList("Test", 2841, 40, "API test"))` prints the list id and 40, and chat says "Test set Bronze Bar's target to 40 in "API test"".
- [ ] `/run print(Subassembly.API.v1.AddToList("Test", 2841, nil, 99999))` prints `nil no_list`.
- [ ] `/run Subassembly.API.v1.ShowWindow("Test")` opens the planner (in combat it prints that it opens after combat).
- [ ] `/run Subassembly.API.v1.ShowCraftLog("Test", 2841)` opens the Craft Log on that item.
- [ ] Clean up: delete the "API test" list and the test plan in the UI.

## Forever Profiteer (checked against 0.9.1)
- [ ] With only Profiteer enabled: `/sub status` says the price source is **Profiteer**, and tree prices match its tooltips. Turning on its "Stand in for Auctionator" and "Stand in for TSM" (/reload) changes nothing here.
- [ ] Run a Profiteer scan: Subassembly's prices update when it finishes.
- [ ] Away from the AH, **Send to Profiteer** in Shopping: Profiteer has a "Subassembly" list with every item and quantity, and your other lists are unchanged. Send it again: the same list, quantities not doubled.
- [ ] At the AH the Next card says **Search in Profiteer** and its Search tab lists the items. Live prices still run.
- [ ] Subassembly docks beside Profiteer's window, right or left, wherever there's room, and follows when you drag or resize that window. Make it too wide for either side: ours sits on top and can be dragged. Its **Blizzard AH** button: ours moves beside Blizzard's window; switching back, beside Profiteer's. Check with "Hide Blizzard's AH window" on and off. Beside it, open the plan menu, the Lists menu and the item search: solid, nothing shows through.
- [ ] After **Search in Profiteer**, click an item, then a price: the box beside Buy has the list's quantity. Type another number: it stays. Buy part of it: the box shows what's left. Search for something by name yourself: the box starts where Profiteer's settings say.
- [ ] Buy one of the items in Profiteer: it leaves Profiteer's list, and shows as on the way in Subassembly.
- [ ] With Auctionator enabled too: the list goes to Auctionator; pick Profiteer in Options and it goes to Profiteer.
