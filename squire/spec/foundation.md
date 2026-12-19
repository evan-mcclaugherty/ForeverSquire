# ForeverSquire foundation (build step 1)

Everything a module runs on. The foundation has no gameplay of its own. It decides nothing about the game; it carries events, runs work within a time budget, keeps each module's saved data apart, and is the only code that touches WoW.

The blueprint is at (a private design page). Every module, these included, has the same parts: a job in one sentence, its settings with starting values, the data it owns, the asks it answers, what it announces, its few nevers, and its own tests.

## The module contract

- A module is declared once with `FS.module(name, def)`. Its file keeps the handle; nothing else can get it.
- Another module reaches it only through `FS.ask(name, ask, ...)` (an answer, read-only) or by listening to what it announces (`Name.event` on the bus).
- A module listens to game events by their game names (`BAG_UPDATE`) and to other modules' announcements by `Name.event`. It announces only under its own name.
- A module never touches WoW. Only the game adapter does. The tests load every other file in an environment with no WoW in it, so a module that reaches for `CreateFrame` fails its tests.
- `def` holds: `job` (one sentence), `settings` (a list: key, default, min, max, step, words, scope), `saved` (version, limit in bytes, migrate), `logs` (name = cap), `init` (run once the saved data is ready), `off` (run when it is switched off or stops on an error: it ends what it left running in the game, such as a trip or a map pin).

## Core

**Job:** declares modules, carries asks, keeps each module's state (ready, off, stopped), and holds the settings.

**Settings:** a module's own, from its `def.settings`; each module also gets an on/off switch.

**Data it owns:** which modules are switched off; every module's setting values (account-wide, or a character's own when the setting says so).

**Asks:** `FS.ask(name, ask, ...)`. It returns nothing when the module is missing, off or stopped, or has no such answer.

**Announces:** `Core.ready` (saved data loaded, every module's `init` run), `Core.moduleStopped (name, message)`, `Core.moduleSwitched (name, on)`, `Core.settingChanged (name, key, value)`.

**Another character's setting** (11-29, UI-51): `FS.setSettingOf(name, key, value, character)` writes a character-scoped setting for another character (Settings' Resting and spec). It is checked as `FS.setSetting` checks it, and announced as `Core.settingOfChanged (name, key, value, character)`. A listener of `Core.settingChanged` therefore never takes it for the character playing. For the one playing it is `FS.setSetting` itself.

**Nevers:**
- One module's error never reaches another. Every handler, answer and task runs guarded.
- An error stops only that module, records it for Send debug, and announces `Core.moduleStopped`.
- A setting outside its range is never stored.

## Bus

**Job:** carries game events and module announcements to the modules that listen, in the order they started listening.

**Rules of delivery:**
- An announcement made while another event is being delivered waits its turn in a queue, so delivery order is the order things happened.
- More than 1,000 deliveries in one go is a storm: the rest waits for the next frame, and Send debug says so.
- A module that is off or stopped gets nothing.
- The game adapter registers a game event only once some module listens to it, so the addon wakes only for what its modules need.

## Scheduler

**Job:** runs work within a time budget a frame, and never in a fight unless the task says it may.

**Settings:** the frame budget, 4 ms (1 to 20).

**What it offers a module:**
- `m:task(fn, {label, combat})`: called once a frame within the budget until it returns nothing.
- `m:after(seconds, fn, label)`: once, later.
- `m:every(seconds, fn, label)`: again and again. Every repeating timer is listed by owner and label in Send debug, and the tests keep the list of who may have one. Nothing runs on a clock without being on that list.

**Nevers:**
- The scheduler's frame handler is set only while tasks wait, and taken off when none do.
- No task runs in a fight unless it says `combat = true`; the rest resume when the fight ends.

## Saved data

**Job:** keeps each module's saved data in its own section, with a version and a size limit.

**Data it owns:** `ForeverSquireDB`:
- `schema`
- `modules[name] = {v, account, chars = {[character] = ...}, logs}`

**What it offers a module:**
- `m:saved()`: the account section.
- `m:charSaved()`: the character's section.
- `m:log(name, entry)`: a capped log, newest kept.

**Nevers:**
- Never wipes a section. A migration that fails keeps the old data and stops the module (Q-SV-07).
- A section over its limit is kept and reported in Send debug; its module's tests fail on it.
- The file is written by the game only at a reload or logout (Q-SV-01). What must outlast a reload is saved, never kept only in memory (Q-SV-04).

## Game adapter

**Job:** the only code that touches WoW. It turns the game's events into bus events, gives modules the few game facts the foundation needs, and owns the secure buttons.

**What it offers:**
- `FS.game.now()`: seconds.
- `FS.game.ms()`: a fine clock for budgets.
- `FS.game.inCombat()`.
- `FS.game.me()`: the character's key, as ArthasForever2 files it.
- `FS.game.version()`: from the .toc (Q-SV-08).
- `FS.game.isLoaded(addon)`.
- `FS.game.gamepad()`: true in gamepad interface style.
- `FS.game.reload()`.
- `FS.game.slash(word, fn)`.

The character's key is "First Last-Realm", as ArthasForever2 files it:
- Forever's UnitName gives a first and a last name.
- An empty realm is never a realm: use the last one this session gave, else the saved one, else 'Forever' (OTHER-15).

**Secure buttons:** `FS.game.button(name)`, `FS.game.arm(name, action)`, `FS.game.disarm(name)`.
- An action is `{type = 'item'|'spell'|'macro', item, spell, macrotext, target}` plus an `id` the press is reported with (`Game.pressed`).
- A button is registered for down and up clicks (Q-SEC-15).
- Only the click that ActionButtonUseKeyDown names acts; on the other half the type is held back (Q-SEC-15b).
- Disarming clears every secure key and lets a held type go (Q-SEC-15c).
- No attribute changes in a fight: an arm asked for then waits for the fight to end (Q-SEC-13).

**Nevers:**
- Never registers the combat log (Q-SEC-21).
- Registers each event in its own pcall (Q-EVT-01).
- In gamepad interface style, never opens or closes a game window (Q-SEC-22); this is the gate those calls go through when modules need them.

**Announces:**
- the game events modules listen to;
- `Game.pressed (id, button)` for a secure button's acting click;
- `Game.armWaiting (name)` when a fight holds an arm back.

## Recorder

**Job:** keeps the last 15 minutes of what the game said and what we did, for session replay.

**Data:** in memory only, written into a Send debug report. Each entry is `{t, kind, name, args}`, where `kind` is `event` (from the game), `action` (a press, an arm) or `said` (a module's announcement). At most 20,000 entries.

**Replay** (`python squire/replay.py <report .json>`, built 11-29): on the PC, the session runs again through the modules in the test harness, without the game.
- The report is the one the app keeps in `squire-debug`.
- It starts from the saved file as it was at the reload just before the window. The app keeps that copy at every reload (`squire-saves`); `--saved` picks another.
- It loads every module and data file but the UI, as the character the report was made on, with its level, class, race, side and gold from the saved file. He stands where Travel's section of the report says.
- The recorded game events are fed back in order, the recorded time passing frame by frame, so work that ran on a later frame runs as it did.
- What the UI announced (his clicks: a pick, Stop, a search) is announced again, since the UI is not loaded. A click that carried a table (a Find result) is recorded only as `<table>` and cannot come back.
- The `said` entries are compared with what the replay announces. It prints the first differences ("changed", "only in the game", "only in the replay") and the errors any module stopped on.
- The fake game answers what the recording does not carry (his bags, where he walked) with its own defaults, so the first differences are the ones to read.
- A session that replays a bug is the start of its test: `squire/tests/test_replay.py` records a session, keeps it as the app does, replays it and asserts what it says.

**Preview** (`python squire/replay.py <saved .lua> --preview [--character "First Last-Realm"]`; the blueprint's "A preview on the PC"): the modules run on a saved file, as that character (else the one read last), and it prints the To do, the mode and the waiting count at the login, without the game. It has no position, so what needs one waits. The app does not show it yet.

**Starting point:** the replay is exact when the window starts at a login or reload. A window that starts mid-session also needs the saved file as it was at that reload, and since step 2 the app keeps that copy at every reload (`squire-saves`). The replay starts from the copy taken just before the window.

## Debug

**Job:** Send debug. A report with one section per module, every version, the errors, the repeating timers, the deliveries that stormed, the sections over their limit, the slowest frames, the trip log and the session recording; then a reload so the file is written.

**Asks:** each module may answer `debug` with its own section (Find's carries its last presses, UI-14a). Debug answers `trips`.

**Data it owns:** the last report, replaced by the next; the slow frames over a reload; the trip log (60 kept) and its last leg.

**Commands:**
- `/fs debug`: Send debug.
- The read-outs (DATA-16) say in chat what the addon does and why, from the modules' own asks, so her copy can be checked from his PC; at most 8 lines each:
  - `/fs why`: the button's row, with its owner, urgency, why, why not now and minutes.
  - `/fs why <words>`: the row holding those words; else an item of that name in his bags, with its fate in Bags' plan and whoever keeps it (claims).
  - `/fs gear`: his spec, what to put on, what to learn first, what the house has.
  - `/fs room`: his free slots and what goes out of the bags, by fate.
  - `/fs bank`: what to take out and what to put away.
  - `/fs poisons` (the Rogue's) and `/fs stock <module>`: what a module wants held against what is held.
- `/fs setup` (the setup check, director.md), `/fs settings`, `/fs window`.

**The trip log** (UI-42, 42a, 42c, 42f) is a read-out and changes nothing:
- Each new place the way leads to (the Director's `leading`) is logged once it has led 1.5 s: where, the row, its owner and why, the other rows at that stop, and the row done where he stood just before (within 10 yd).
- The last leg is kept over a reload, so one walk is one entry.
- Send debug carries the last 20.
- Not built here: the arrow's steadiness rules (42a's second before moving, 42b's 40 yd, 42d's 6 s at a done stop, 42e's 8 s at a craft station). They belong to the Director's `leading`.

**UI-46** holds as built:
- An action that gives up is a log line, never a snapshot; ForeverSquire keeps no snapshots.
- The saved file keeps one debug report, replaced by the next and dropped once the app has it.
- Every guarded call (events, tasks, timers) is timed into the slow-frame log (Core).
- 46b is moot: Merchant's Favor asks no crafts plan.

**Quest notes** (QUEST-23): Quests keeps them (its log `notes`: a giver not there, a quest not offered, a mark taken back). The app sends them up with its shared discoveries, as ArthasForever2's were: forever/squire_link.py turns each into a fact `questNote:<at>:<kind>:<quest or npc>` in the app's own table (`store.save_mine`), and the next upload sends it. `python quest_notes.py` reads both addons' notes off the server. No Send debug is needed.

## Desktop link (build step 2)

**Job:** the round trip to the ForeverSquire app.

**How the round trip works:**
- What goes out rides in the saved file, which the game writes only at a reload (Q-SV-01).
- What comes back is `Data/FromApp.lua`, which the game reads only at a reload (Q-APP-02).
- So one question takes two reloads, the Sync.

**Settings:** seconds to give the app before "Sync 2 of 2": 45 (15 to 600). This is used until the app has measured its own time for that kind of question.

**Data it owns:** the open questions `{id, kind, words, by, at, session, tries}`, and a session count (one per login or reload).

**What it offers a module:**
- `FS.link.request(kind, words, by)`: a question; its words finish "reload so the app can ...".
- Asks: `sync` (where the Sync stands), `answer (id)`, `data (key)`.

**The Sync, step by step:**
1. Asked this session: "Sync 1 of 2: reload so the app can ...".
2. After that reload: "The app is working on it: Sync 2 of 2 in about N s", for the app's measured time (`took`).
3. Then "Sync 2 of 2: reload to bring it in".
4. Answered: the question closes, and `Desktop link.answered (kind, id)` is announced.
5. Still no answer after both reloads: "The ForeverSquire app has not answered. Is it running on this PC?"

**Announces:**
- `Desktop link.sync (state)` when the Sync changes.
- `Desktop link.answered (kind, id)`.
- `Desktop link.acked (what, at)` when the app has taken something. Debug then drops the report the app has.

**The app's side:** `forever/squire_link.py`, run at the end of every app pass on its own, so it never stands in ArthasForever2's way. For each changed ForeverSquire saved file it does four things:
- keeps a copy (the newest 20 an account, in `%LOCALAPPDATA%\ArthasForever\squire-saves`), the starting point of a replay;
- answers the open questions (kinds the app knows; `ping` checks the round trip);
- keeps the debug report (`squire-debug`) and acks it;
- keeps Quests' quest notes in the app's own table for the shared discoveries, so the next upload sends them (QUEST-23; `store_db`, sync.py's database, passed in).

It then writes `Data/FromApp.lua`: the answers, `took` by kind (from the reload to the answer, plus 10 s), and the acks.

**The one-time import:** `forever/squire_convert.py` carries ArthasForever2's saved data over (docs/history/REBUILD-DATA.md). On his file of 11-28: 14.6 MB in, 1.7 MB out, in buckets for 23 modules.
- While ForeverSquire is installed and has not taken it, the app writes it as `Data/Import.lua`.
- At the first login, Saved keeps it by owner.
- Each module takes its bucket once, with `m:imported()`.
- Once ForeverSquireDB carries `importStamp`, the app empties the file.
- A later import is not taken over an earlier one.
- Every key keeps its type (Q-SV-09).

## Boot

**Job:** starts it all, and keeps ForeverSquire off when ArthasForever2 is on.

**Rules:**
- At the addon's own ADDON_LOADED: if ArthasForever2 is loaded, ForeverSquire does nothing more this session (the two never run together); it turns ArthasForever2 off in the game's AddOns list and shows a Reload button, so the next reload starts ForeverSquire (OTHER-17, 11-29). Where the game will not turn it off, it says to turn one of them off.
- Otherwise: the saved data is read, each module's `init` runs in the order the files load, and `Core.ready` is announced.
- PLAYER_LOGOUT (also a reload, Q-SV-02) runs each module's `beforeSave` and measures every section against its limit.
