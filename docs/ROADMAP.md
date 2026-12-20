# Subassembly roadmap (proposed 2026-12-15, at v0.10.1)

**Status, 2026-12-19 (at v0.11.1):** v0.10.2 through v0.11.1 are shipped. v0.10.3 went out as
the LuaLS type check (no change in game), so "steady counts" moved to v0.10.4. v0.11.1 fixed a
Restock bug found after v0.11.0. Next is v0.12.0, Lists that pay. Shipped items are marked **Done** below.

A proposal, not a commitment. It comes from a read of the whole addon, a survey of the other
add-ons installed on the Forever client, research into the client's limits, and a comparison with
crafting add-ons from Classic and retail. Each item says where in the code it comes from, so it can
be checked. Items marked **(probe)** depend on client behaviour nobody has confirmed on Forever:
test them with a throwaway probe add-on before building on them.

Order of the releases: bug fixes first (prices, then counts), then everything else by impact, as
rated in the table under Releases. Each release is small enough to ship on its own.

## What the research found

### The client (WoW Forever 1.60.1, interface 16001)

| Limit | What it means for Subassembly | Confidence |
|---|---|---|
| Modern retail client and API (`C_AuctionHouse`, `C_TradeSkillUI`, `C_Container`, `C_Item`); mail is still the classic globals | No change; this is what the addon already uses | Confirmed (client API dump, Blizzard's generated docs) |
| `SendSearchQuery` is limited to 100 a minute and goes through the shared throttle | One search per item is the slowest way to price a list | Confirmed (Blizzard's doc string) |
| `SearchForItemKeys` takes up to 100 item keys in one throttled call and returns each one's lowest price and total quantity | Could price a whole plan in one or two calls | In the client's API; **untested on Forever (probe)**. No installed add-on uses it |
| Any browse result of up to 500 rows is filed into Auctionator's price database, whoever asked | A browse query of ours refreshes Auctionator for free and fires its update callback | Confirmed (Auctionator v359 source) |
| Auctionator's price age is in whole days | "20 minutes old" and "23 hours old" both read as 0: keep our own timestamps | Confirmed (Auctionator v359 source) |
| A search for an item key the client hasn't cached is dropped without an error | Likely cause of quotes that time out after 8 s. **Handled in v0.10.2:** searches wait for the item key and retry once | Reported by Auctionator and FirstListing, which both wait for `GetItemKeyInfo` first |
| A full scan (`ReplicateItems`) has a 15 minute limit shared by every add-on, and may need a click | Don't build on full scans; leave them to Auctionator | Reported (VendorFloor changelog) |
| `CraftRecipe` only works from a key press or click | One press per batch stays | Confirmed in game |
| Calling `CraftRecipe` from add-on code may taint Blizzard's own Create button until `/reload` | Could break crafting by hand after Craft Next. Already a check in TESTING.md | Reported by SkillUpForever; **(probe)** |
| Some values are secret (`issecretvalue`). SkillUpForever guards item counts against it | A secret stack count is skipped today, which under-counts | Secret values confirmed; whether bag counts go secret, and when, is **(probe)** |
| `GetRealmName()` is empty | Already handled: characters are keyed by GUID | Confirmed |
| No crafting orders, no warband bank confirmed, add-on messages can be restricted | Don't plan features on them yet | Mixed; account bank is **(probe)** |

### Other add-ons

- **On Forever.** ProfessionsForever is the closest competitor: a cross-profession queue with
  sub-crafts, a shopping list, alt inventory, a mail planner, cooldowns, a disenchant mode and a
  24 hour stale-price flag. ForeverArtisan, Forever Profession Master and Forever AH cover parts of
  the same ground. None of them shows a Buy | Make choice per part with its saving, gold per hour,
  live quotes for the exact quantity, or a craft log with what each batch cost. Those are
  Subassembly's ground.
- **Installed here.** Nothing installed tracks cooldowns or has restock rules. SkillUpForever
  accepts live prices from other add-ons (`SkillUpForever.API.ObservePrices`) and reads several
  price sources that carry a timestamp.
- **Classic and retail.** The features players valued most in TradeSkillMaster, CraftSim, Skillet
  and LilSparky's Workshop that Subassembly lacks: cooldown tracking across alts, a profit gate on
  restocking, a price override per item, price age on every figure, and cost and profit shown in
  the profession window. The loudest complaints: TSM's setup, stale prices, and profit figures
  nobody can check. A planner that needs no setup and shows where each number came from answers
  all three.

## Releases

Bug fixes come first. After them, the order follows impact: how often you meet the thing (every
session, every AH visit, now and then), what it changes (which crafts you choose and what they
earn, time spent, trust in the numbers), and how much work it is. Reordered on 2026-12-15.

| Item | How often | What it changes | Size | Impact | Release |
|---|---|---|---|---|---|
| Pick the step to craft | Every crafting session | Today the order can't be changed at all | M | High | v0.11 |
| Craft time in the Queue | Every crafting session | Know how long the session is before starting; the data is already read | S | High for its size | v0.11 |
| Profit in Lists | Every restock | Restock plans whatever is short, including items that now lose money | M | High | v0.12 |
| Restock only what pays | Every restock | The same, without reading each row | S | High | v0.12 |
| Fewer AH calls: skip fresh, read others' answers, quote what matters | Every AH visit | Seconds to tens of seconds of waiting, and Post buttons held grey | M | High | v0.13 |
| Whole plan in one AH call (probe) | Every AH visit | The first visit becomes fast too | M | High if the probe passes | v0.13 |
| Every number explains itself, clear states | Whenever a figure looks wrong | Trust in profit figures; the top complaint about other add-ons | M | Medium | v0.14 |
| A price you set | Whenever a part has no price | Ends "incomplete" plans | S | Medium | v0.14 |
| A price warning | Now and then | Stops one stray auction passing for the market | S | Medium | v0.14 |
| No more "item:1234", lists hold still | First open after login | Looks finished | S | Medium | v0.14 |
| Cooldowns across alts | Daily, if you have cooldown recipes | Gold you'd otherwise forget to make | M | Medium (High with several alts) | v0.15 |
| What each alt does next | Each alt login | Fewer wasted logins | M | Medium | v0.15 |
| Lighter: prices looked up once, Opportunities kept | Constant, mostly unseen | Hitches with Opportunities open during a batch; little else to notice | M | Medium | v0.16 |
| Saved variables, timers, work while closed | Login, `/reload` | Small | S | Low | v0.16 |
| Tooltip lines | Constant | Convenience | S | Low to medium | later |
| How many to buy | Each big purchase | Better buys on thin markets | L | Medium, costly | later |
| Cost and profit in the profession window | Often | Auctionator already shows a panel there | M | Low | later |
| More price sources, sharing ours | Rare | Only with those add-ons installed | S | Low | later |
| Lists as text | Rare | Sharing, backups | S | Low | later |
| Account and guild bank (probe) | Unknown | May not exist on Forever | M | Low | later |
| Prices from outside the game | Each login | Hour-old prices with no calls; needs a program outside the game | L | Low for now | later |

The Queue goes ahead of the AH calls on your say that the new items matter more, and because
craft time is a day's work. If the AH wait hurts more in practice, swap v0.11 and v0.13: neither
depends on the other.

### v0.10.2: prices you can trust (Done, shipped in v0.10.2)

All five fixes and the price-source tooltips shipped in `877912d` (PR #5). See CHANGELOG.md.

The oddities in what a final product is worth come from five places.

| # | Problem | Where | Fix |
|---|---|---|---|
| 1 | **Done.** **A final product's sale value never uses a live quote.** `SellUnit` only reads the last scan, while its parts are priced from quotes. The quote for the product is already fetched (every step's output is quoted) and then ignored | `Prices.lua:279`, `Logistics.lua:74` | Sell at the quote's lowest listing by someone else when there is one. It also stops your own auction counting as the price to beat |
| 2 | **Done.** **A quote expires after 10 minutes and the price goes back to the scan,** which can be a day older than the quote. Nothing redraws at that moment, so the figures change at the next unrelated event | `Prices.lua:139`, `Core.lua:25` | Keep the lowest price seen per item with its time. Use whichever of that and the scan is newer. Only the depth of a quote (how many at what price) expires |
| 3 | **Done.** **Quotes are asked for one quantity and read for another.** The shopping quantity is quoted; the Tree asks for the whole plan's quantity. When the AH lists fewer than that, the quote is dropped without a word and the scan price is used | `Planner.lua:51`, `Prices.lua:141`, `Logistics.lua:72` | Price what's listed, and say when the AH is short. Price each item once for the total needed across branches and plans |
| 4 | **Done.** **An item with no listings is priced as if it could be bought,** at its old scan price. A timed-out search is never retried | `Prices.lua:156`, `Prices.lua:195` | Show "none listed". Wait for the item key to load before searching, and retry once |
| 5 | **Done.** **Opportunities and the Tree can disagree.** Opportunities reprices on every redraw; the Tree keeps the prices of the last recalculation | `UITabs.lua:385`, `Model.lua:38` | One price snapshot per recalculation, used by every view |

Also (**Done**): show where each price came from and how old it is (live quote 4 min ago, last scan today,
vendor) on the Profit tile and in the row tooltips, using our own timestamps.

### v0.10.3: type-checked against the WoW API (Done, not in the original plan)

LuaLS checks every change against the WoW API annotations, with stubs for Auctionator,
SkillUpForever and ForeverCore (PR #6). No change in game.

### v0.10.4: steady counts (Done)

Bug fixes: the counts that flicker while crafting and looting.

| # | Problem | Where | Fix |
|---|---|---|---|
| 1 | **Done.** **A craft is counted in two steps.** (Probed 2026-12-16: cast succeeded, then the result 0 to 0.2 s later, then the bags 0.1 to 0.8 s after the cast; `GetRemainingRecasts` at a cast's end is the casts still to come.) The plan's "made" goes up on the cast event; the bags are read about half a second later. In between the model has the new count and the old bags (or the reverse), so Shopping and the Queue jump | `Queue.lua:193`, `Inventory.lua:129`, `Model.lua:206` | After a cast, wait for the bags to settle (1 s at most), then apply both at once. During a batch, show the batch's progress and recalculate when it ends |
| 2 | **Done.** **Every bag change recalculates everything,** even loot no plan uses | `Inventory.lua:129` | Recalculate only when the count of an item a plan uses has changed (SkillUpForever does this) |
| 3 | **Done.** **The timers fire a fixed time after the first event,** not after the last one, so a long burst is cut in half | `Model.lua:206`, `Inventory.lua:129` | Wait for quiet, with a longest wait |
| 4 | **Dropped (2026-12-16).** ~~A secret stack count is skipped~~. Probed: 132 bag reads while crafting and looting, none secret. Combat doesn't matter for a crafting add-on: the window closes in combat | `Inventory.lua` | |
| 5 | **Done.** **Vendor buying isn't held** the way Take from mail and Grab from bank are | `Logistics.lua:204` | Hold recalculation until the purchases land |
| 6 | **Done.** **Several redraws in one frame.** Batch, cast and model events each redraw the whole window | `UI.lua:819` | One redraw per frame |
| 7 | **Done** (`tests/counts.py`). The mock client gets a test for the order of events in a craft, so this can't come back unnoticed | `tests/` | |
| 8 | **Dropped (2026-12-16).** ~~Crafted gear with random suffixes~~. Probed: a variant carries a bonus ID (12731 for "of Stamina"), its AH key a different `itemSuffix` (14311), and a search with `MakeItemKey(itemID)` (suffix 0) finds none listed, while the exact key finds the listings. Auctionator prices all variants as one item. Not fixed: no plan crafts random-suffix items, and a fallback search would cost AH calls for nothing | `Prices.lua` | Revisit only if such a craft is ever planned |
| 9 | **Passed (2026-12-16).** Craft Next and Blizzard's Create button: after Craft Next crafted, Create still worked on another recipe, and no blocked actions were reported | `Queue.lua:87` | If crafting by hand breaks after Craft Next, make Craft Next click the profession window's own Create button through a secure button, as SkillUpForever does |

### v0.11.0: the Queue is yours (Done)

| # | Change | Where | Notes |
|---|---|---|---|
| 1 | **Done.** **Pick the step to craft.** Click a ready step in the Queue to make it the next one: Craft Next (button and key) crafts it, opening its profession first if needed. Ready steps can also be moved up and down; the order is kept until the plans change | `UITabs.lua:200`, `Queue.lua:26` | Today the order is fixed: deepest part first, the open profession first. Only steps with their materials in the bags can be picked, so a part is never skipped. Craft Next reads the choice at the moment of the press, as it reads the order now, so the secure button doesn't change |
| 2 | **Done.** **Craft time in the Queue.** Each step shows how long its crafts take (crafts x cast time), and the tab shows the time left for the whole queue and for what's ready now | `UITabs.lua:194`, `Recipes.lua:424` | The cast times are already read for the Tree's Time column; a step with no cast time shows ? |

### v0.11.1: restock keeps what a list holds (Done)

Bug fix, reported 2026-12-16. Reproduced in `tests/smoke.py` (Bronze Bars and Gnomish Universal Remotes on one list).

| # | Problem | Where | Fix |
|---|---|---|---|
| 1 | **Done.** **Restock lets one list item use up another's stock.** Example: a list with both EZ-Thro Gadge Transporters and Gadge Transporters (a part of the EZ-Thro). Restock counts each item's shortfall against its own stock, so the plain transporters on hand read as "stocked" and only EZ-Thros are planned. The planner then takes those same transporters from the bags as parts for the EZ-Thros. You end up with the EZ-Thros, and the plain transporters are below their target | `Lists.lua:366` (each row's `RestockLine` sees the full stock), `Planner.lua:389` (a part is taken from the pool with nothing held back) | When restocking, raise the shortfall of a list item that other list items use: target + what the planned crafts of the others will use from it - stock. Holding a list's stock back from the allocator would also work, but it would change the Tree for plans that aren't from a list. Add a test in `tests/` with a list that contains both an item and one of its parts |

### v0.12.0: Lists that pay

| # | Change | Where | Notes |
|---|---|---|---|
| 1 | **Profit in Lists.** Each list item shows what one craft earns, its margin and gold per hour at today's prices, and the list shows the total for what Restock would make. Items that lose money are marked | `UITabs.lua:526`, `Lists.lua:361`, `Planner.lua:586` | Same figures as Opportunities, from the same price snapshot (v0.10.2 item 5, done), so the two agree |
| 2 | **Restock only what pays.** A minimum profit or margin on Restock; the rest is listed as skipped, with why | `Lists.lua:383` | The most used TSM and CraftSim setting, as one field. It filters Restock only, so the "no rules" principle for the Tree is untouched |

### v0.13.0: fewer Auction House calls

Today, opening the AH with a 25 item plan sends about 25 to 40 searches, and pressing Search in
Auctionator then searches the same items again.

| # | Change | Where | Saves |
|---|---|---|---|
| 1 | **Don't re-quote what's fresh.** Every AH visit and every Live prices press clears the queue and quotes everything again, duplicates included | `Prices.lua:248` | Almost every call on a second visit |
| 2 | **Read the answers to other add-ons' searches.** Results for searches Subassembly didn't send are thrown away. Auctionator's shopping search returns the same data | `Prices.lua:206`, `Prices.lua:227` | The whole auto-quote when you go on to search in Auctionator |
| 3 | **Quote only what can change a decision:** final products, items to buy, and parts whose Buy and Make costs are close. Parts you've fixed, and parts far from switching, don't need it | `Logistics.lua:74` | Roughly a third of a deep plan |
| 4 | **One recalculation per quote run,** not one per item. Each answer now rebuilds the model and redraws the window | `Model.lua:216` | CPU, not calls: N rebuilds become 1 |
| 5 | **Stand aside for other add-ons:** pause while another search is running, and while the mouse is over a Post or Cancel button (FirstListing does this) | `Prices.lua:167` | Lost searches and 8 s waits |
| 6 | **Ask for more rows only when the quantity needs them** (today up to 3 extra calls an item) | `Prices.lua:217` | Up to 3 calls an item |
| 7 | `/sub status` counts AH calls this session, so the saving can be measured | new | |
| 8 | **(probe)** Price the whole plan with `SearchForItemKeys`: one call per 100 items gives each item's lowest price and total quantity, and Auctionator files the answer too. Per-item searches are then only for large quantities, where walking the listings matters | new | 25 to 40 calls become 1 to 5 |

Staying current: items 1 to 3 cost nothing in freshness, since a price is only reused while it is
young. Item 8 trades the exact walk of the listings for speed on small purchases; keep the walk
where the quantity is a real share of what's listed.

### v0.14.0: numbers you can check

- **Every number explains itself.** Hover a cost or profit to see each input, its source, its age
  and the AH cut.
- **Clear states.** Loading, no price, none listed, and stale each look different; a figure built
  on a price older than a day says so.
- **A price you set.** For an item with no AH price, or one you know better: used until you clear
  it, and marked wherever it's used. Ends "incomplete" plans.
- **A price warning.** Mark a product whose lowest listing is far under its week's usual low
  (Auctionator's history): the price may be one stray auction. A flag, not a forecast.
- **No more "item:1234".** Load the names of every recipe's output and reagents when a profession
  is read, and keep them (`Util.lua:66`).
- **Lists hold still.** Keep the scroll position and the selected row through a redraw; rows with
  equal values keep their order.

### v0.15.0: alts and cooldowns

- **Cooldowns across alts.** Which transmutes and daily crafts are ready, on which character, and
  what each earns. Opportunities ranks them per day, not per hour. Nothing installed here does it.
- **What each alt does next.** One view of every character's next step, and a line at login when
  something is waiting for this one. Finishes the alt logistics added in v0.4.0.

### v0.16.0: lighter

| # | Problem | Where | Fix |
|---|---|---|---|
| 1 | **Prices are looked up again for every part, every time.** Each lookup goes through two protected calls into Auctionator. Opportunities does it for every recipe you know, on every redraw while its tab is open, including after each cast | `Prices.lua:58`, `Planner.lua:547`, `UITabs.lua:385` | Look each item up once per recalculation. Keep the Opportunities rows until prices or recipes change |
| 2 | **The bags are walked several times per recalculation,** and the Next card re-reads the bags and the whole inbox on every redraw at a mailbox or bank | `Model.lua:80`, `Inventory.lua:250`, `UI.lua:157`, `Mail.lua:93` | One snapshot per bag update |
| 3 | **Work is done with the window closed.** | `Model.lua:206` | Mark the model out of date and recalculate when something needs it: the window, Craft Next, an errand window opening |
| 4 | A check on every frame while the profession window is open, and a timer every 2 s for the whole session | `UI.lua:933`, `Queue.lua:267` | Use events; run the timer only during a batch |
| 5 | **Saved variables are 2.2 MB.** Find which table it is (the craft log's limit is 20,000 crafts) and trim or pack it, keeping the fields craft-ledger reads | `CraftLog.lua:18` | Faster login and `/reload` |
| 6 | `/sub perf`: time per recalculation, recalculations a minute, and the client's own profiler figures for the addon (`C_AddOnProfiler`) | new | Numbers to hold future releases to |


Item 4 of v0.13 (one recalculation per quote run) and items 2 and 6 of v0.10.4 (no recalculation
for loot no plan uses, one redraw per frame) are the largest savings and ship earlier.

### Later

Size: S a day or two, M about a week, L more.

| Feature | Why | Size |
|---|---|---|
| **Tooltip lines.** "Plans need 40, you have 25" and "Costs 3g 20s to make" on any item | Cheap, visible everywhere | S |
| **How many to buy.** Using the listings a quote has walked: buy until the next unit costs more than making it | Only possible with live quotes; nobody on Forever has it | L |
| **Cost and profit in the profession window's recipe list** | Players expect it there (LilSparky's Workshop, CraftSim). Auctionator already shows a panel, so lower | M |
| **More price sources, and sharing ours.** Sources that carry a timestamp (AuctionDB, ForeverLedger, NaowhForever); send our live quotes to SkillUpForever | Fresher prices for both add-ons, no extra calls | S |
| **Lists as text.** Copy a list out and paste one in | Sharing, backups | S |
| **Account bank and guild bank as stock (probe)** | Only if the account bank exists on Forever | M |
| **Prices from outside the game.** A small program writes the hourly Battle.net prices into a data file the addon loads | No AH calls at all for the long tail; an hour or more old, so never for quotes | L |

Not planned, as the requirements say: posting, a buying window of our own, price forecasting.

## Before building: things to probe in game

1. Does `C_AuctionHouse.SearchForItemKeys` answer on Forever, with how many keys, and does
   Auctionator file the result? (Decides v0.13 item 8.)
2. Do stack counts in the bags ever come back secret, and when: combat, instances? (v0.10.4 item 4.)
3. After Craft Next has crafted, does Blizzard's Create button still work on another recipe?
   (v0.10.4 item 9.)
4. In a craft, which arrives first: the crafted-result event or the bag update? (v0.10.4 item 1.)
5. Which table makes up the 2.2 MB of saved variables? (v0.16 item 5.)
6. Is the account bank available to players? (Later.)

## Ready for 1.0 when

- Every price shows its source and age, and the Tree, Opportunities and Lists agree. (Partly met in
  v0.10.2: one price snapshot for every view; source and age in Tree and Shopping tooltips and the
  Profit tile. Lists don't show profit until v0.12.)
- A second AH visit within a few minutes sends no searches.
- Restock never plans a craft that loses money unless you ask it to.
- Counts don't move during a batch or while looting, except to their final value.
- `/sub perf` shows recalculation under a few milliseconds for a typical set of plans.
- The checks in TESTING.md pass, the taint check included.
