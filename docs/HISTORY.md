# History: four generations in four months

This project was rebuilt three times. Each rebuild targeted the specific way the previous version kept failing, so the history explains most of the current design.

| Generation | When (2026) | Shape | Why it was replaced |
|---|---|---|---|
| **Arthas Market** | Sep – Oct | Retail WoW trading tool: desktop collector + ledger addon + server | Not replaced. It remains a separate project, and its architecture carried over to everything after it |
| **Arthas Forever** (v1) | late Oct – Nov 15 | Port to WoW: Forever. One addon, a craft addon, desktop app, scan server | Every feature made its own decisions, and the copies drifted apart |
| **ArthasForever2** (v2) | Nov 15 – Dec 3 | One engine: facts → rules → one planner → errands → views | One global planner re-planned everything, all the time, inside the game |
| **ForeverSquire** (v3) | Nov 28 – today | Small modules with one owner each; needs with urgency; the desktop app plans, the game follows | (current) |

The names used for characters and people in this repository are placeholders.

---

## 0. Arthas Market: the retail predecessor (September – October)

Arthas Market was a trading assistant for retail World of Warcraft. A desktop app collected auction-house snapshots through Blizzard's web API, analyzed them, and handed buy and sell decisions to an in-game addon, which reduced each trade to one button press.

Several ideas from Arthas Market are still the backbone of the project today:

- **The saved file is the only channel.** WoW addons have no file or network access. The game writes an addon's saved variables to disk at `/reload` or logout, and reads Lua files from the addon folder at load. So the desktop app reads the saved file to learn what happened, and writes a data file the addon loads at its next reload.
- **A small server for shared data.** A single-file, standard-library Python server, behind an invite system that binds each invite to the first computer that uses it.
- **Self-updating Windows app.** One PyInstaller `.exe` that carries the addon inside it, installs itself, and swaps itself for a newer version when the server announces one. The announcement is signed with Ed25519. Builds go to a dev channel first and a stable channel later.
- **Measured rules, written down with their reasons.** The pricing rules carried their constants and the incident that produced each one (for example, "the house is last-in-first-out, so never undercut, match").

## 1. Arthas Forever: the port (late October – November 15)

WoW: Forever launched in early November with no auction API: every price had to come from a player's own scan.

- The addon scans the auction house.
- The desktop app uploads scan summaries.
- The server merges every invited player's scans into one price feed that each copy downloads.

Version 1 grew quickly around that core: holds and a ledger, savings, mail, gear, a separate crafting addon, leveling help, a To do companion, and a "banker" character role. It was built by several parallel workers on disjoint files to a written contract ([history/CONTRACT.md](history/CONTRACT.md)).

**Why it broke.** On 2026-11-15 the player summed it up: "one bug squash is opening another." The review ([history/REDESIGN.md](history/REDESIGN.md)) found five structural causes:

1. **Each feature decided for itself.** The mailbox, tooltip, vendor, sell page, loot room and bank each held their own copy of "what happens to this item", and the copies drifted. The trigger incident: the tooltip said to mail a pair of spare gloves to another character, the mailbox kept them, and the To do had no step for them.
2. **Each goal reserved items for itself.** Gear, training, savings, crafting and kits each worked out their own needs, and mail shuttled items between them.
3. **Decisions lived in the screens.** The To do screen alone was 4,259 lines and made its own decisions.
4. **Caches on caches.** Every consumer recomputed everything, so memos were added, and stale memos caused their own bugs.
5. **The planning code called the game.** Rules read item info and tooltips live, so the test mock could not reproduce what the game had decided.

Version 1 was frozen that day and deleted on 2026-11-20. The data it had collected was carried forward by a one-time importer.

## 2. ArthasForever2: one engine (November 15 – December 3)

The redesign put every decision in one place:

```
GAME EVENTS -> FACTS     one store, the only code that reads the game for planning
            -> RULES     one file each; they only say WANTS, KEEPS, REMINDERS
            -> PLANNER   the only code that decides: a pure function of the facts
            -> ERRANDS   decisions as steps at places, one stop per place
            -> VIEWS read the plan; EXECUTORS do one step per press
```

Two documents were written before any code:

- **[RULES.md](../RULES.md)**, the rule book. Every rule has an id (`BAG-18a`, `QUEST-20g`, …), the rule in one sentence, and the player's own words that produced it. Code cites rule ids in comments. A checker test fails when a rule is neither cited in code nor listed as "later".
- **[QUIRKS.md](../QUIRKS.md)**, what the Forever client does differently from documented WoW behavior. Each quirk has a test.

The build ran in lettered steps (A–G). Each step had a written brief ([history/BUILD-C.md](history/BUILD-C.md), D, E), and parallel builders each owned their own files.

**What improved.** The "copies disagree" class of bug disappeared: the tooltip, the companion and `/af why` printed the same sentence because they read the same plan. The player switched over on 2026-11-16. The suite grew to about 2,500 tests.

**Why it was replaced.** By late November, playing felt heavy, and two problems surfaced:

- **One planner knew everything, so it re-planned on everything.** An inventory ([history/REBUILD-BACKGROUND.md](history/REBUILD-BACKGROUND.md)) counted about 40 timers and 17 every-frame handlers running while the player simply rode a horse.
- **Old code lived on behind new code.** The old quest router was found still running behind the new level plan, and the screens were tangled with WoW's secure (combat-protected) buttons, so no screen could be replaced on its own.

The player's brief for the next version: "no expensive massive list of crazy rules", "each rule will live with its own module".

## 3. ForeverSquire: modules and needs (November 28 – today)

ForeverSquire keeps v2's rule book and replaces its engine. [ARCHITECTURE.md](ARCHITECTURE.md) covers the design in full. In short:

- **Modules with one owner per job.** There are about 130 files: Bags, Bank, Gear, Quests, Travel, Training, one per class, one per profession, and so on. A module answers questions (`FS.ask`) and announces changes. It never reaches into another module, and it never touches the game; only the game adapter does.
- **Needs instead of rules firing.** A module raises a need with an urgency (*Now*, *Soon*, *On the way*, *Someday*), priced in minutes of the player's time. The Director decides what shows. A town stop bundles every need it can meet.
- **Modes.** Leveling, Crafting, Farming and Party each own the main list while they are on.
- **The UI only reads rows and sends presses.** A test fails the build when UI code reads module internals or calls the game.
- **Data plugs.** Quest, recipe, gathering, dungeon, trainer and flight data come in through swappable plugs, rebuilt automatically when the source addon updates.
- **The leveling journey is compiled on the PC.** The desktop app plans the next two levels as zone visits, routed in real yards. The game follows that plan step by step without recalculating.

The rule book came across in full: `jobs_map.py` assigned all 662 top-level v2 rules to 64 modules and fails if any rule has no home. Four rules were dropped on purpose. ForeverSquire went live on both players' PCs on 2026-11-29, and v2 was retired on 2026-12-03.

### 3.1 The turn: "the app plans, the game follows" (December 1–2)

Modules fixed the tangle, but not the lag. On 2026-12-01 the player wrote: "the game can't handle it … is there any other way to build this software?" The root cause is structural: **an addon's Lua runs on the game's one drawing thread**, so every millisecond of planning is a millisecond the frame isn't drawn.

The answer was to move heavy planning out of the game entirely:

- **The desk game.** The desktop app runs the addon's own Lua (Lua 5.1 through [lupa](https://github.com/scoder/lupa)) on the PC. It uses the same fake game the tests use, logged in as the character from the last saved file. The planners run unchanged, just all at once, and their results are written to `Data/Plans.lua`, which the game loads at its next reload.
- **A watcher between triggers.** Between events, the game side only watches the player's position. Each trigger (a vendor window, the bank, loot) runs one handler that reads the plan for that place.
- **A perf gate before every install.** `squire/perf_gate.py` replays the player's real saved file through riding, looting, the bank, a vendor, a trainer, the profession window and a fight, and fails the install if any frame got slower.

| Measured on the player's data | Before | After |
|---|---|---|
| Login | 1.6 s | 1.0 s |
| Walking through a city (perf gate) | 129 ms | 9 ms |
| A bank row press | 26 ms | 5 ms |
| Memory used by one sale press | ~25 MB | ~10 MB |
| Riding, per 25 yards | ~290 KB | ~165 KB |

### 3.2 Since then

Most of the work since December 2 has been features on top of a design that is no longer in the way:

- **Party play** for two copies of the addon over the party link, with one shared journey at any level gap.
- **Dungeon runs.**
- **Talent builds**, read from the client's own talent data.
- **Smarter routes:** fly whenever a known flight point serves the destination, and a quest's biggest spawn zone first.
- **Talent and profession pacing.**

As of 2026-12-18 the desktop app is at version 0.7.705. Each release runs targeted tests and the perf gate before it installs.

---

## What carried through every generation

- **The player's words are the spec.** From v2 on, every behavior traces to a rule id and a quote. A fix that would change a rule goes back to the player first.
- **The saved file plus a data file is the only bridge.** Every generation lives inside WoW's addon sandbox.
- **One-press execution.** WoW requires a hardware event for buying, posting, mailing and crafting. The addon never automates those; it decides, and the player presses.
- **Each rebuild was a response to evidence.** The v1→v2 rebuild came from a bug report. The v2→v3 rebuild came from a timer inventory and the player's report. The December turn came from measured frame times.
