# Subassembly

A crafting planner for **WoW: Forever**. Pick something to make and how many: Subassembly prices
the whole component tree at today's lowest AH listings, shows what making each part saves
compared with buying it, lets you switch any step between **Make** and **Buy**, builds the
shopping list (to Auctionator or Forever Profiteer) and queues the crafts across professions.

See [docs/CURSEFORGE_DESCRIPTION.md](docs/CURSEFORGE_DESCRIPTION.md) for the player-facing
description, [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) for the requirements it was built
from, and [docs/SPEC.md](docs/SPEC.md) for the design, and
[docs/API.md](docs/API.md) for the public API other add-ons can use.

## Layout

| File | Role |
|---|---|
| `Core.lua` | Namespace, saved variables, events, slash commands, plans |
| `Util.lua` | Money text, secret-value guards, item names, character keys |
| `Planner.lua` | **Pure** planning engine: cost tree, choices, allocation, craft order, opportunities |
| `Gather.lua` | **Pure**: what to take from the mail or bank now, in craft order, while it fits in the bags |
| `Recipes.lua` | Reads profession windows into the recipe cache; optional SkillUpForever import |
| `Prices.lua` | Price providers (Auctionator / TSM / Countinghouse), vendor prices, live AH quotes |
| `Profiteer.lua` | Forever Profiteer: price source and shopping list target. The only file that calls its internals |
| `Inventory.lua` | Bags, bank, alts (BagBrother / Syndicator) |
| `Mail.lua` | Mailbox: what's waiting or on the way, Take from mail, Send mail to alts |
| `Model.lua` | Builds the live model from all of the above |
| `Queue.lua` | Craft Next secure button, profession opening, progress, diagnostics |
| `Logistics.lua` | Shopping list (Auctionator / Profiteer), quotes, bank grab, vendor buying |
| `Lists.lua` | Lists with target stock, own-auction tracking, Restock |
| `API.lua` | Public API for other add-ons (`Subassembly.API.v1`), see docs/API.md |
| `CraftLog.lua` | Log of every craft (with reagent prices then) and the history queries |
| `CraftLogUI.lua` | The Craft Log window: crafted items, cost each over time, batches |
| `UI*.lua`, `Options.lua` | Docked panel (plan picker, Next card, Tree/Shopping/Queue/Opportunities views), options panel |
| `Minimap.lua` | Minimap button (LibDataBroker launcher shown by LibDBIcon) |
| `Libs/` | Embedded libraries, unmodified: LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0 |

## Develop

```
./scripts/deploy.sh      # copy into WoW Forever's AddOns folder, then /reload
```

## Tests

```
pip install lupa
python3 tests/run.py     # planner engine against the real Gnomish Universal Remote tree
python3 tests/smoke.py   # whole addon against a mock client: scan, plan, shop, craft
python3 tests/api.py     # public API (Subassembly.API.v1) against the same mock client
python3 tests/counts.py  # what recalculates when: crafts, loot, vendor buying (virtual clock)
python3 tests/basecost.py # crafting costs from base materials: tooltip, Craft Log
python3 tests/queue.py   # the Queue: picking and moving steps, craft time
python3 tests/profiteer.py # Forever Profiteer: prices, choosing a source, the shopping list
```

Every push runs the shared checks from [42ndDesign/addon-ci](https://github.com/42ndDesign/addon-ci) (luacheck and
a smoke test against a fake client, once per class) and the test scripts above. A release tag only packages
and uploads if these pass. New WoW API calls need adding to `.luacheckrc`.

In-game checklist: [docs/TESTING.md](docs/TESTING.md). Publishing: [docs/PUBLISHING.md](docs/PUBLISHING.md).

## License

MIT © 2026 42nd Design LLC. The embedded libraries in `Libs/` keep their own authors and terms: LibStub (public domain), CallbackHandler-1.0 (Ace3, BSD), LibDataBroker-1.1 (public domain) and LibDBIcon-1.0 (see its CurseForge project page).
