# ForeverSquire

**A companion addon and Windows desktop app for *World of Warcraft: Forever*.** It decides what a character should do next, whether that's a quest, an errand, a craft or an upgrade, and puts it on one button. The heavy planning runs on the PC, so the game never stutters.

![In Darkshire on the way to Stranglethorn Vale: the next step floats over the town ("Singing Crystal Shard 4/10: Fly from Felicia Maline to Sentinel Hill, Westfall"), the HUD ring traces the walk to the flight master, a marker shows her at 105 yards, and the companion panel on the right lists the trip, the journey and the errands](docs/images/hud-route.jpg)
<sub>Other players' names and chat are blurred in every screenshot.</sub>

This repository is the fourth generation of the project, built across September–December 2026. It was rebuilt three times, each time around the specific way the previous version kept breaking, and that history is the most interesting part. Start with **[docs/HISTORY.md](docs/HISTORY.md)**.

> **A display project.** This repository is here to show the design, the code and how the project evolved. It isn't packaged to install or run. The game data it builds on belongs to other addon authors and databases and is protected by their licenses, so it isn't included (see [docs/DATA.md](docs/DATA.md)). The players' own data, the server address and the keys are left out too.

| | |
|---|---|
| Addon (Lua) | ~75,000 lines in 129 files, plus a 700-line companion addon |
| Desktop app and server (Python) | ~11,000 lines, plus ~9,000 lines of build and data tooling |
| Tests | ~2,000 for ForeverSquire, ~2,500 for the retired v2, 130 for the app and server |
| Rule book | ~1,800 numbered rules ([RULES.md](RULES.md)); ~330 recorded client quirks ([QUIRKS.md](QUIRKS.md)) |
| Releases | desktop app version 0.7.705; each release runs targeted tests and a perf gate on real play data |

---

## What it does

<img src="docs/images/companion-leveling.png" alt="The companion while leveling: the To do button on a quest objective, an errand button, the trip with walk and flight times, the journey list for Stranglethorn Vale, levels 33-36, and the errands" width="426" align="right">

- **One "To do" button.** It always holds the next useful thing ("Turn in …", "Fly to …", "Put on …", "Ammo running low", "Talent point free: press to open your talents") and does it on the next press.
- **A compiled leveling route.** The desktop app plans the next two levels as a sequence of zone visits, routed in real yards with flights. It uses experience per hour, measured from the player's own fights.
- **Errands bundled by place.** Training, repairs, bank, mail, ammo, food and reagents become one stop per town, and only when the detour pays for itself in minutes.
- **Professions and gear.** Professions are leveled on pace, crafts are made or bought (whichever is cheaper), and gear upgrades come from the auction house, weighed by talent spec.
- **Shared prices.** The server merges every invited player's auction scans into one price feed. The game has no auction API, so every price is a real scan.
- **Party play.** Two copies of the addon plan one shared route at any level gap, over WoW's addon-message channel.

## Screenshots

<table>
<tr>
<td width="50%"><img src="docs/images/browse.png" alt="The big window's Browse page: bags from vendors and the auction house with prices and sales a day, and a tooltip working out make-or-buy for a Red Linen Bag"><br><sub><b>Browse.</b> Vendors and the auction house in one list, with sales per day from the players' own scans. The tooltip works out make-or-buy: the Red Linen Bag is 11c cheaper to make, and it names the cheapest source for each part.</sub></td>
<td width="50%"><img src="docs/images/professions.png" alt="The Professions page: Engineering's cheapest route from 150 to 225, recipe by recipe with crafts, colors, trainer lessons and gold"><br><sub><b>Professions.</b> Each craft's cheapest route to the next cap, worked out by the desktop app from the game's own recipe list: what to make, how many, which lessons to learn and what it costs.</sub></td>
</tr>
<tr>
<td width="50%"><img src="docs/images/dungeons.png" alt="The Dungeons page: Wailing Caverns with its entrance, quests and where each stands, and its bosses in the order of the run"><br><sub><b>Dungeons.</b> Every dungeon the character fits, its quests and where each one stands, and the bosses in the order of the run.</sub></td>
<td width="50%"><img src="docs/images/settings.png" alt="Settings: which character levels which profession, and each character's talent spec for weighing gear"><br><sub><b>Settings.</b> One account, ten characters: who levels which profession (skill and the pace it should be at now), which characters are resting, and the spec that decides how gear is weighed.</sub></td>
</tr>
</table>

## How it works

```
 WoW game client                          Desktop app (Python)                Scan server
 ───────────────                          ────────────────────                ───────────
 ForeverSquire addon  ── saved file ──▶   reads it every 15 s           ──▶   merges every
   modules raise needs                    plans the journey & crafting         player's scans
   the Director shows one list            runs the addon's own Lua             into one feed
   the player presses one button  ◀── Data/*.lua ── writes the plans   ◀──    (signed updates,
                                                                                invites)
```

Three structural decisions carry most of the weight:

1. **Only one adapter touches the game.** Every other Lua file runs unchanged in the game, in the tests (a fake game in Lua 5.1 through [lupa](https://github.com/scoder/lupa)), and on the desktop.
2. **Small modules, one owner per job, raising *needs* with an urgency.** Each need is *Now*, *Soon*, *On the way* or *Someday*, and is priced in minutes of the player's time. A Director turns them into the one list the player sees.
3. **The app plans, the game follows.** Addon Lua runs on the game's drawing thread, so heavy planners run on the PC, inside the same code and the same fake game the tests use, and hand the game a plan.

Details and the reasons behind each: **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)**.

## Versions

| Generation | Shape | What broke it |
|---|---|---|
| Arthas Market (retail) | desktop collector + ledger addon + server | still a separate project; its architecture carried over |
| Arthas Forever (v1) | the port to WoW: Forever | each feature decided for itself, and the copies drifted |
| ArthasForever2 (v2) | one engine: facts → rules → one planner → errands | one global planner re-planned everything inside the game |
| **ForeverSquire (v3)** | modules + needs + desktop planning | (current) |

→ **[docs/HISTORY.md](docs/HISTORY.md)**

## Problems worth reading about

- **The game silently dropped the whole saved file.** The cause was a 262,143-constant limit in the client's loader, recorded only in a log file. → [details](docs/PROBLEMS-AND-SOLUTIONS.md#the-game-silently-dropped-the-whole-saved-file)
- **A module that never ran again.** A frame-budget check that was correct on a coarse clock and wrong on the game's fine one. → [details](docs/PROBLEMS-AND-SOLUTIONS.md#a-module-that-never-ran-again)
- **2,716 messages stuck in the party queue.** → [details](docs/PROBLEMS-AND-SOLUTIONS.md#2716-messages-in-the-party-queue)
- **The auction house is last-in, first-out**, so undercutting loses money. → [details](docs/PROBLEMS-AND-SOLUTIONS.md#the-auction-house-is-last-in-first-out)
- **Every fix broke something else.** The bug that ended version 1. → [details](docs/PROBLEMS-AND-SOLUTIONS.md#every-fix-broke-something-else)

→ **[docs/PROBLEMS-AND-SOLUTIONS.md](docs/PROBLEMS-AND-SOLUTIONS.md)**

## Repository layout

```
AddOns/ForeverSquire/     the addon (v3): Foundation, Director, Modes, Services, Classes, Plugs, UI
AddOns/ForeverTogether/   a small standalone party-finder addon
AddOns/ArthasForever2/    the retired v2 addon, kept for comparison
forever/                  desktop app, sync, journey compiler, desk-game planner, scan server
squire/                   v3 specs, tests, data builder, perf gate, journey prototypes
tests/, tests2/           app/server tests; v2 tests
RULES.md, QUIRKS.md       the rule book and the client's quirks
docs/                     architecture, history, problems & solutions, data sources, earlier design documents
```

## Tests

The tests are Python driving the addon's Lua through [lupa](https://pypi.org/project/lupa/). On the development machine they ran like this:

```
cd squire/tests && python -m unittest discover -q          # ForeverSquire
cd tests2       && python -m unittest discover -q          # the retired v2
python -m unittest discover -s tests -q                    # desktop app and server
```

They need the game data files, the players' saved files and the installed game, none of which are in this repository. Many tests will fail in this copy as published, and that's expected.

## How it was built

This is a personal project, built for real play by two players, and every rule in the rule book traces to something that happened in a session. Development was AI-assisted. The developer owned the product:

- the goals and the design decisions at each rebuild;
- every rule, stated as a request in the developer's own words;
- in-game testing, and the debug reports from both players' PCs.

[Claude Code](https://claude.com/claude-code) wrote most of the implementation, specs and tests against that rule book, and kept the documents in this repository. Several habits made that collaboration work:

- **A rule book with ids.** Every behavior has an id and the request that produced it, so a change can be checked against intent rather than memory.
- **Tests that hold the boundaries.** For example, a module that touches the game fails its tests.
- **Measured performance.** The perf gate runs the player's real data before every install.
- **One-click debug reports.** They replay on the PC, so a bug report is evidence, not a description.

## Data and privacy

- **Third-party data.** Game data built from other addons and databases is not redistributed; [docs/DATA.md](docs/DATA.md) lists every source and its builder.
- **Placeholder names.** Character names, people and machine names in the docs and tests are placeholders. The screenshots show the real characters.
- **No live service details.** The server address, keys and invites are not part of the repository.

## License

Copyright © 2026 Evan McClaugherty. All rights reserved; published for viewing only. See [LICENSE](LICENSE).

The level interpolation of the gear weights came from OneForAll, which is GPL-3.0, so it is left out of this copy: `curveAt` in `Plugs/GearWeights.lua` and in the retired addon's `Game/Value.lua` is a stub, and gear weights below level 60 read as none.
