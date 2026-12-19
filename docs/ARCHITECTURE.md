# Architecture

ForeverSquire is three programs that talk through files:

```
 ┌──────────────────────────── World of Warcraft (the game) ─────────────────────────────┐
 │                                                                                         │
 │  Foundation/Game*.lua   the game adapter: the ONLY code that calls WoW                  │
 │        │ events                                                     ▲ secure buttons    │
 │        ▼                                                            │                   │
 │  Bus ── Core ── Scheduler (4 ms/frame budget) ── Saved (a section per module)          │
 │        │                                                                                │
 │  Plugs (data)   Services (48)   Classes (8)   Modes: Leveling · Crafting · Farming · Party │
 │        │  needs, each with an urgency: Now · Soon · On the way · Someday                │
 │        ▼                                                                                │
 │  Director ──rows──▶ UI: Companion, HUD, big window, tooltip  (reads rows, sends presses) │
 │                                                                                         │
 │  SavedVariables/ForeverSquire.lua  ◀── written by the game at /reload or logout         │
 │  AddOns/ForeverSquire/Data/*.lua   ──▶ read by the game at load                        │
 └─────────────────────────────────────────────────────────────────────────────────────────┘
              ▲ reads the saved file every 15 s                 │ writes data files
              │                                                  ▼
 ┌──────────────────────────── Desktop app (Windows, Python) ─────────────────────────────┐
 │  forever/app.py     tray app, installer, self-update (Ed25519-signed), invites          │
 │  forever/sync.py    auction scans → local SQLite (millions of listings) → scan server   │
 │  forever/squire_link.py   answers the addon's requests ("Sync"), keeps save copies      │
 │  forever/squire_journey.py   the leveling journey compiler                              │
 │  forever/squire_plans.py     the "desk game": the addon's own Lua run on the PC         │
 │  forever/squire_sources.py   rebuilds data plugs when a source addon updates            │
 └────────────────────────────────────────────────────────────────────────────────────────┘
              │ HTTPS: scan summaries up, merged price feed down
              ▼
 ┌──────────── forever/server.py ────────────┐
 │ one file, standard library only; invites  │
 │ bound to one PC; dev/stable app channels  │
 └───────────────────────────────────────────┘
```

The sections below are the decisions that shape the code. Each gives the reason for the decision and what it costs.

---

## 1. One adapter touches the game

**Decision.** Only `AddOns/ForeverSquire/Foundation/Game*.lua` may call WoW's API. Every other file runs with no WoW in reach.

**Why.** In v1 the planning code read item info and tooltips live, so the test mock and the game could disagree, and the bug only showed up in the game. With one adapter, everything else is plain Lua that runs identically in the game, in the tests, and on the desktop (see §8).

**How it's enforced.** The test harness ([squire/tests/harness.py](../squire/tests/harness.py)) loads every non-adapter file into a Lua 5.1 runtime with only a fake game (`fakegame.lua` plus about 20 focused fakes). `test_layout.py` fails if a module reaches for the game or sets a global.

**Cost.** Each new game fact needs an adapter function and a fake. That cost is intended: it documents exactly what the addon depends on.

## 2. Modules, asks and announcements

**Decision.** Each job has exactly one owner module, declared once:

```lua
local S = FS.module('Bag sort', {
    job = "The game's Clean Up, only when what the bags hold changed: never on a timer, never in a fight.",
    settings = {
        {key = 'on', default = true, words = "Sort the bags with the game's Clean Up when what they hold changed (BAG-18)"},
        {key = 'openGap', default = 60, min = 10, max = 600, step = 10, words = 'Seconds between sorts when you open the bags (BAG-18)'},
    },
})
```

Modules reach each other in only two ways:

- `FS.ask('Characters', 'bags')`: a read-only answer.
- Listening for announcements on the bus (`Characters.bankRead`), the same way they listen to game events (`BAG_UPDATE`).

**Why.** v1 and v2 broke when two places owned the same decision. With one owner and no shared internals, a bug lives in one file, and so does its fix.

**Guarantees** (each one tested in [test_core.py](../squire/tests/test_core.py), `test_bus.py`, `test_scheduler.py`, `test_saved.py`):

- **A broken module stops alone.** Every handler, answer and task runs guarded. An error stops only that module, records it for the debug report, and announces `Core.moduleStopped`.
- **Any module can be switched off in Settings.** A switched-off module hears and answers nothing.
- **The bus delivers in the order things happened.** More than 1,000 deliveries in one go counts as a storm: the rest waits a frame, and the debug report says so.
- **The adapter registers a game event only once some module listens to it**, so the addon wakes only for what it uses.

## 3. Needs with urgency, instead of rules that fire

**Decision.** Modules don't do things; they raise needs:

```lua
-- Classes/Hunter.lua: the hunter's ammo is running low
H:need('ammoLow', {words = 'Ammo running low', urgency = 'now',
                   place = {map = seller.map, x = seller.x, y = seller.y, name = seller.name, npc = seller.id},
                   why = string.format('%d %s left: %s sells more (FIGHT-18a)', a.bagsUsable, 'arrows', seller.name)})
-- ...and when the bags are full again:
H:drop('ammoLow')
```

Each need carries an urgency: **Now**, **Soon** (in town), **On the way** (near the player's route), or **Someday** (idle). The **Director** ([Director/Director.lua](../AddOns/ForeverSquire/Director/Director.lua)) builds the one list the player sees: Now, then the mode's steps, then Soon in town, On the way when near, Someday when idle. Everything else collapses into a "Waiting: N" count.

**Why.** The player asked for "no thresholds I have to set". So every need is priced in **minutes** of the player's time, with gold converted at the player's *measured* farming rate. A detour is taken when it saves more than it costs. A town stop bundles every need that place can meet ("one stop per place").

**Modes.** Leveling, Crafting, Farming and Party are each a module with `def.mode`. While a mode is on, it owns the main list and decides which urgencies show.

## 4. The UI only reads rows and sends presses

**Decision.** A UI file reads only:

- the Director's rows;
- the current mode;
- Travel's target;
- the layers modules offer (map pins, HUD dots).

It sends only presses, picks, menu choices and settings. It redraws on announced changes, never on a timer.

**Why.** In v2 the screens owned WoW's *secure* buttons. WoW forbids changing those during combat, so screen code and combat rules were tangled together, and no screen could be swapped. Now the adapter owns the two secure buttons ("To do" and "Quick"). The row list is a separate, insecure frame that may change in combat.

## 5. A time budget, and nothing on a clock without a reason

**Decision.** `m:task(fn)` runs work in slices within a **4 ms per frame** budget, and never in combat unless the task says so. `m:every(seconds, fn)` exists, but every repeating timer is listed by owner, and a test keeps the list of who may have one.

**Why.** v2 had about 40 timers and 17 every-frame handlers. The rule now is that a module wakes for its own inputs only.

**Lesson built in.** A budget check of "has nothing been spent yet this frame?" looked correct, but on a fine-grained clock it is never true. A module that once overran its budget therefore never ran again (OTHER-11u). The perf gate now runs on a high-resolution clock, and a test fakes a moving clock.

## 6. Saved data: a section per module, with a limit

**Decision.** `ForeverSquireDB.modules[name] = {v, account, chars = {...}, logs}`. Each module owns one section, with a version and a byte limit. A failed migration keeps the old data and stops only that module.

**Why.** The saved file is the only memory that survives a reload, and it has hard limits. In one incident the game silently refused to load the player's whole saved file, and every module started empty. The cause: the client drops any saved file with more than 262,143 distinct constants (DATA-30). Now auction scans are packed into strings, every section reports its size, and the desktop app keeps the last 20 copies of every saved file.

## 7. Data comes through plugs

**Decision.** External data (quests, recipes, gathering nodes, dungeons, trainers, flights, gear weights) loads through **plugs**, one per data file, each with a stamp of the source version it was built from.

| Plug | Built from |
|---|---|
| Quest data | QuestieDB (WoW: Forever build) |
| Recipe data, gear weights | OneForAll |
| Gather data | GatherMate2_Data |
| Dungeon data | ForeverDungeonJournal |
| Trainer data | What's Training |
| Route data | Shortest Path Forever |
| Prices | the players' own auction scans (desktop app) |

**Why.** The data sources update often. The desktop app ([forever/squire_sources.py](../forever/squire_sources.py)) compares each installed source addon's version with the stamp, and rebuilds only when the source is newer. `test_plugs.py` checks each plug's contract and freshness. (Third-party data is not redistributed in this repository; see [DATA.md](DATA.md).)

## 8. The app plans, the game follows

**Decision.** Heavy planning runs in the desktop app, not in the game.

**Why.** An addon's Lua runs on the game's single drawing thread. In one play session the crafting-route planner alone took 4.5 s of frame time.

**How.** The *desk game* ([forever/squire_plans.py](../forever/squire_plans.py)) loads the addon's own Lua files into Lua 5.1 on the PC, with the test suite's fake game standing in for WoW, logged in as the character from the last saved file. The planners run unchanged, all at once, and their results are written to `Data/Plans.lua`. In the game, a planner takes its plan at login and never rebuilds during play.

**Cost.** A plan is only as fresh as the last `/reload`. The addon detects a stale plan and asks for a "Sync", and the app re-plans characters on its own whenever their plan would be asked again (JOURNEY-18d).

## 9. The leveling journey is compiled

**Decision.** [forever/squire_journey.py](../forever/squire_journey.py) plans a character's next two levels as a sequence of zone visits:

- **Search.** A beam search over zone visits. Each visit's quests are chosen by experience per hour, and its stops are ordered by cheapest insertion, then improved by moving single stops and runs of two or three.
- **Real distances.** Distances are in real yards. Map bounds come from Shortest Path's zone table (checked to within 3 yards), and flights come from the known flight network.
- **Measured, not assumed.** Kill times, experience per kill and travel speed come from the player's own measured play (the `Pace` module), not constants.
- **Quest levels.** A quest's level is the level of the fights it requires. For an objective that several mobs satisfy, that is the main mob of its biggest spawn zone (QUEST-20g).

In the game, the Leveling mode follows the compiled steps without recalculating. It only re-reads the world as needed: which spawn area to sweep, and whether the player has arrived.

## 10. Two copies of the addon in one party

The Party mode coordinates two players' addons over WoW's addon-message channel (`Services/PartyLink.lua`). The leader's copy plans one journey for both. The rule is "the highest-level quests both can do, never above the higher player's level". Each step says whose it is. The other copy gets the steps over the link. Each kind of message only ever keeps its newest version in the queue. That rule came from an incident where 2,716 stale messages had piled up (QUEST-13x).

## 11. The rule book is the spec, and tests hold the code to it

- **[RULES.md](../RULES.md)** has about 1,800 rules and sub-rules in about 20 areas (QUEST, JOURNEY, UI, PROF, FARM, FIGHT, AH, BAG, ROUTE, …). Each one is stated in a sentence and followed by the request that produced it.
- **Code cites rule ids** next to the code that implements them. In v2, `tests2/test_rules_check.py` failed when a rule was neither cited in the code nor listed as "later", and `python rules_check.py <ID>` prints a rule with its code.
- **[JOBS.md](../JOBS.md)** (generated by `jobs_map.py`) places every rule in its owning module. The script fails if a rule has no home.
- **[QUIRKS.md](../QUIRKS.md)** has about 330 entries on how WoW: Forever's client differs from documented WoW. Examples: there is no realm name, the bank uses the modern `C_Bank` tab API, and saved variables are only written at reload.

## 12. Fast feedback

- **About 2,000 tests for ForeverSquire alone**, in Python driving Lua through lupa. Each test builds a fresh Lua runtime in milliseconds, so a change runs only its own module's tests plus the contract tests of the modules it talks to.
- **The perf gate** ([squire/perf_gate.py](../squire/perf_gate.py)) replays the player's real saved file through riding, looting, bank, vendor, trainer, profession window, mailbox and a fight, and fails an install that makes any frame slower. A/B mode compares the installed addon with the candidate.
- **Debug reports.** A "Send debug" button stores a report: module states, slow frames with the module that caused them, recent events in and actions out, and versions. The app uploads it as JSON, and `debug_report.py` and `replay.py` reproduce the session on the PC.
- **Release pipeline.** `python build_app.py --check --publish --release` builds the Windows app with the addon inside, signs the update announcement, and publishes to the dev channel and then to stable. Running copies verify the signature, swap themselves and reinstall the addon. The players only `/reload`.

---

## Repository map

| Path | What |
|---|---|
| `AddOns/ForeverSquire/` | The current addon (v3) |
| `  Foundation/` | Core, Bus, Scheduler, Saved, Needs, Link, Debug, and the game adapter (`Game*.lua`) |
| `  Director/` | The Director (one list), Errands (stops by place), Find |
| `  Modes/` | Leveling, Crafting, Farming, Party |
| `  Services/` | 48 single-job modules: Bags, Bank, Gear, Quests, Travel, Training, Mail, Selling, … |
| `  Classes/` | Class kits: Hunter (ammo, pet), Mage (conjuring), Rogue (poisons, lockpicking), … |
| `  Plugs/`, `Data/` | Data plugs and their generated data files (stubs here; see DATA.md) |
| `  UI/` | Companion, HUD, big window, tooltip, wayfinding, party frames |
| `AddOns/ForeverTogether/` | A small standalone addon: an arrow to your party member, and their portrait on the map |
| `AddOns/ArthasForever2/` | The retired v2 addon, kept for reference (its tests are in `tests2/`) |
| `forever/` | The desktop app, sync, journey compiler, desk-game planner, scan server |
| `squire/` | ForeverSquire's specs (`spec/`), tests (`tests/`), data builder, perf gate, prototypes |
| `tests/` | Desktop app and server tests |
| `build_*.py` | Data builders for each source (QuestieDB, VMaNGOS, pfQuest, …) |
| `RULES.md`, `QUIRKS.md`, `JOBS.md` | The rule book, the client's quirks, the rule-to-module map |
| `docs/` | This document, the history, engineering notes, and the design documents of earlier versions |
