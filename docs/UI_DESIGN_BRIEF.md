# Subassembly UI: design brief

What the UI has to do, what it looks like today, and what the WoW: Forever add-on environment
allows. Written 2026-11-27 for the redesign exploration on the Claude Design canvas.

## Who uses it, and when

A WoW: Forever crafter who wants to make something deep (e.g. *Ultrasafe Transporter:
Gadgetzan*, 4 levels of parts across Mining and Engineering) at the lowest cost. They use it in
three places, in this order:

1. **At the profession window**: pick a recipe, plan a quantity, decide Make vs Buy per part.
2. **At the Auction House / bank / mailbox / vendor**: get the missing materials.
3. **Back at the profession window**: press Craft Next (a key) once per batch until done.

## What each screen must show

### Plan (the core screen)
- Plans: each planned item, quantity, progress (`made / qty`), remove. Several plans at once.
- For the selected plan, the **component tree**: every node shows item icon + name, quantity
  needed, choice (Make or Buy), buy cost, make cost, and the **saving** of making (buy - make,
  green when making is cheaper, red when it costs extra).
- Any node that can be both made and bought can be flipped Make/Buy; flips last for that plan.
  "Reset choices" undoes them.
- Unpriced items are flagged; they make totals "incomplete".
- Root line: cost, sale value (after 5% AH cut), profit, margin.
- Hover tooltips carry detail: per-unit price, price source (last scan / live quote / vendor),
  scan age, yield per craft, spare output credited, which alt crafts it.
- Quantity editor for the selected plan. "Clear finished" removes completed plans.
- Plans are added from the profession window ("Add to Subassembly" button on the recipe page,
  quantity from the Create box) or the "+ Selected recipe" button.

### Shopping
Grouped by where you go:
- **Buy at the Auction House**: item, qty, each, total, price source (last scan / live quote /
  "only N listed" warning / no price). Actions: *Send to Auctionator* (creates a list and
  searches it when the AH is open), *Quote at AH* (walks real listings; AH must be open).
- **Buy from a vendor**: same columns. Action: *Buy from vendor* (vendor window must be open;
  optional auto-buy).
- **Take from your bank**: item, qty. Action: *Grab from bank* (bank must be open).
- **Mail to this character from your alts**: item, qty, which alt has it.
- Total to buy; count of unpriced items.
- Rule shown to the user: bags count first, then bank, then alts; crafting only uses bags.

### Queue
- Ordered craft steps: profession, recipe, crafts, ready now, status (ready / N now, rest needs
  materials / waiting for materials / made by <alt>).
- Order rule: parts before what uses them, grouped by profession.
- Key binding for Craft Next (or how to bind one).

### Opportunities
- Every known recipe: cost (cheapest buy/make mix), sells for, profit, margin; filter by name or
  profession; "show unpriced"; summary "169 recipes, 94 profitable". A *Plan* action per row.

### Always visible
- Totals: cost, sells for, profit, to buy.
- **Craft Next**: the one button that does the next thing. Its label changes:
  "Craft 12 x Smelt Mithril", "Open Mining", or "Craft Next" + a reason when waiting
  ("Missing materials: see Shopping", "X is made by <alt>", "In combat").

## Today's problems (from the screenshots)

- Every control is the same bright red Blizzard button: tabs, actions, per-row Make/Buy and
  per-row Plan all shout equally. No hierarchy; the primary action (Craft Next) doesn't stand out.
- Plan tab shows totals twice (pane summary and window footer).
- Plan list column is mostly empty space; the tree is cramped and truncates names.
- Make/Buy as a red button per row reads as a call to action, not a state.
- Shopping: action buttons are greyed out with no explanation of what would enable them.
- Queue and Shopping tabs are mostly empty; the window is the same 840x540 regardless.
- Docked beside the profession window it is very wide (profession window + 66 px tab column +
  840 px), and beside the AH it covers most of the screen.
- Status is spread across hint lines in small grey text.

## The environment: hard limits

The UI is built with WoW's Lua widget API, not HTML. A design must be buildable from these:

- **Widgets**: Frame, Button, CheckButton, EditBox, ScrollFrame, Slider, StatusBar, FontString,
  Texture (incl. MaskTexture), GameTooltip. Anchored layout (points + offsets); no flexbox,
  no automatic text reflow beyond a FontString's width + word wrap.
- **Lists** are virtual: a fixed pool of fixed-height rows that get refilled while scrolling.
  Variable-height rows, inline expansion animations and nested scroll areas are costly.
- **Look**: anything not from a Blizzard template or atlas must be a texture shipped with the
  add-on (.tga/.blp, power-of-two sizes) or flat color textures. No CSS shadows, gradients
  (except simple vertex gradients on a texture), blur or rounded corners without a texture.
  Blizzard atlases from the modern Professions UI (dark panels, gold borders, tabs) are
  available on Forever and blend in best.
- **Fonts**: the game's (Friz Quadrata for UI text, Arial Narrow for numbers, Morpheus/Skurri
  display); an add-on can ship its own .ttf. Sizes ~10-14 px at UI scale 1; text uses game
  color conventions: gold headers (#FFD100), white values, grey secondary, green good,
  red bad, item quality colors. Money is "1g 12s 32c" with gold/silver/copper colors or coin icons.
- **Screen**: must fit 1920x1080 at UI scale 1 *beside* the profession window (~800 px wide +
  66 px tab column) and beside the Auction House (~800 px). Draggable when not docked.
- **Combat**: the window holds a secure button, so it cannot show, hide, move or resize in
  combat (it hides on combat start and returns after).
- **Craft Next** must be a secure action button. It crafts only from a real key press or click,
  one batch per press; it can't be triggered by a timer. Its label/size can change out of combat.
- **No hardware-event-free actions**: buying at the AH, crafting and opening professions need
  the player's click/key. The add-on can prepare things (fill searches, select recipes), not do them.
- **Tooltips** are the standard GameTooltip (title + lines + optional double columns).
- **No accessibility layer**: no screen reader; don't rely on red/green alone (use +/- signs,
  icons, or position), keep text >= 10 px, high contrast on dark backgrounds.
- **Performance**: refreshes happen on bag updates and AH quotes; designs shouldn't need
  per-frame updates or hundreds of live frames.

## Good directions to explore

- Native look that matches the modern Professions frame instead of generic red buttons.
- One clear primary action at a time; secondary actions quieter; state as state, not buttons.
- A smaller, docked "sidecar" that works next to the profession window and the AH.
- Make the Plan → Gather → Craft flow visible, with clear "what's next" and why.
