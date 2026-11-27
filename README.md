# Subassembly

A crafting planner for **WoW: Forever**. Pick something to make and how many: Subassembly prices
the whole component tree at today's lowest AH listings, shows what making each part saves
compared with buying it, lets you switch any step between **Make** and **Buy**, builds the
shopping list (to Auctionator) and queues the crafts across professions.

See [docs/CURSEFORGE_DESCRIPTION.md](docs/CURSEFORGE_DESCRIPTION.md) for the player-facing
description, [docs/REQUIREMENTS.md](docs/REQUIREMENTS.md) for the requirements it was built
from, and [docs/SPEC.md](docs/SPEC.md) for the design.

## Layout

| File | Role |
|---|---|
| `Core.lua` | Namespace, saved variables, events, slash commands, plans |
| `Util.lua` | Money text, secret-value guards, item names, character keys |
| `Planner.lua` | **Pure** planning engine: cost tree, choices, allocation, craft order, opportunities |
| `Recipes.lua` | Reads profession windows into the recipe cache; optional SkillUpForever import |
| `Prices.lua` | Price providers (Auctionator / TSM / Countinghouse), vendor prices, live AH quotes |
| `Inventory.lua` | Bags, bank, alts (BagBrother / Syndicator) |
| `Mail.lua` | Mailbox: what's waiting or on the way, Take from mail |
| `Model.lua` | Builds the live model from all of the above |
| `Queue.lua` | Craft Next secure button, profession opening, progress, diagnostics |
| `Logistics.lua` | Auctionator shopping list, quotes, bank grab, vendor buying |
| `UI*.lua`, `Options.lua` | Docked panel (plan picker, Next card, Tree/Shopping/Queue/Opportunities views), options panel |

## Develop

```
./scripts/deploy.sh      # copy into WoW Forever's AddOns folder, then /reload
```

## Tests

```
pip install lupa
python3 tests/run.py     # planner engine against the real Gnomish Universal Remote tree
python3 tests/smoke.py   # whole addon against a mock client: scan, plan, shop, craft
```

In-game checklist: [docs/TESTING.md](docs/TESTING.md). Publishing: [docs/PUBLISHING.md](docs/PUBLISHING.md).

## License

MIT © 2026 42nd Design LLC
