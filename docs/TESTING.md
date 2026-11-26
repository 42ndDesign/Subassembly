# In-game test checklist

Turn on Lua errors first: `/console scriptErrors 1` (BugSack works too).

## 1. Setup
- [ ] `/sub status`: price source says **Auctionator**; SkillUpForever **found**.
- [ ] Open **Engineering**, then **Mining** (smelting). `/sub status` lists both professions and a recipe count.
      If it says *filtered list*, clear the profession window's search/filters and reopen.
- [ ] `/sub test`: note which lines say **no**.

## 2. Plan
- [ ] `/sub`, type `Gnomish Universal Remote`, qty 2, **Add**. The tree shows Bronze Bar → Smelt Bronze →
      Copper/Tin Bar → ore, Whirring Bronze Gizmo, Flask of Oil, Tigerseye, Malachite.
- [ ] Hover rows: buy, make and saving numbers make sense against Auctionator.
- [ ] Click **Make** on Copper Bar → **Buy***. Root cost goes up by the saving shown. **Reset choices** undoes it.
- [ ] Opportunities tab lists your Engineering recipes, sorted by profit.

## 3. Shopping
- [ ] Shopping tab: AH section, bank section (after you've opened the bank once).
- [ ] At the bank: **Grab from bank** moves the listed stacks into your bags.
- [ ] At the AH: the list gets quoted on open (chat says "live quotes updated"); rows show *live quote*.
- [ ] **Send to Auctionator**: a "Subassembly" list appears in Auctionator's Shopping tab with quantities.
- [ ] At a trade-goods vendor: **Buy from vendor** buys the planned Flasks of Oil (if the vendor sells them),
      in whole bundles. Then buy something by hand from the same vendor: does it still work?

## 4. Crafting (the important unknowns)
- [ ] Bind *Craft next step* (Esc → Options → Keybindings → AddOns → Subassembly).
- [ ] With Mining open and ore in bags: press the key. **Does it smelt?** (CraftRecipe from a key press)
- [ ] Close all profession windows, press the key. **Does Mining/Smelting open?** (secure spell cast)
      If not: `/sub options` → *Use C_TradeSkillUI.OpenTradeSkill* and retry.
- [ ] After the smelts, press again: **does Engineering open**, then craft the Gizmo?
- [ ] **Taint check:** after Craft Next has crafted something, click Blizzard's own **Create** on a
      different recipe (a potion or a conversion if you have one). Does it still craft? If not (and `/reload`
      fixes it), turn on `/sub options` → *Assist mode* and tell me.
- [ ] Auto-continue on: after one batch finishes, **does the next one start by itself?**
      If the game blocks it, chat says auto-continue turned off. That's expected on some clients.
- [ ] Craft a Remote: the plan shows *1/2*. `/reload`: the queue and progress are still right.
- [ ] Enter combat with the window open: it hides, and comes back after combat. No errors.

Report back which of the bold questions failed; each one has a fallback already wired in.
