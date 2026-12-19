# Problems encountered, and how they were solved

Each entry has three parts: what was seen, the actual cause, and the fix. The id in brackets is the rule in [RULES.md](../RULES.md) or [QUIRKS.md](../QUIRKS.md) that records the decision.

## Architecture

### Every fix broke something else
- **Seen.** In v1, a pair of spare gloves was marked "mail to the enchanter" in the tooltip, but the mailbox kept them, and the To do list had no step for them at all.
- **Cause.** Six features (mailbox, tooltip, vendor, sell page, loot room, bank) each held their own copy of the keep/sell rules, and the copies had drifted apart. The 4,259-line To do screen made decisions of its own.
- **Fix.** v2 put every item's fate in one planner, a pure function of one facts store. Every screen read the same plan. v3 kept the principle and made it local: one owner module per decision. See [HISTORY.md](HISTORY.md).

### The addon was busy while the player did nothing
- **Seen.** Riding through a zone felt heavy. A session's debug report showed the HUD spending 42 s, Wayfinding 20 s and the Director 13 s of background work in about 55 minutes of play.
- **Cause.** About 40 timers and 17 every-frame handlers (v2). In v3's first weeks, one bag change woke about 60 listeners and every 25 yards of movement woke 26.
- **Fix.**
  - Modules wake only for their own inputs.
  - A bag read keeps the record of every slot that didn't change, and listeners look only at what moved. A bag change dropped from about 240 KB of work to about 55 KB (OTHER-11n).
  - Bursts settle (`FS.settle`) and heavy work queues behind a per-frame budget (`FS.queue`).
  - Between triggers, only a position watcher runs.

### The game can't afford to think
- **Seen.** "the game can't handle it … is there any other way to build this software?"
- **Cause.** WoW runs addon Lua on the same thread that draws the frame. Planning cost frames no matter how it was sliced.
- **Fix.** The desk game: the desktop app runs the addon's own Lua on the PC, with the test suite's fake game, from the last saved file, and writes the result into a data file the game loads (OTHER-18). Login went from 1.6 to 1.0 s, and a walk through a city from 129 to 9 ms in the perf gate.

### Old code kept running behind new code
- **Seen.** The v2 level plan was in charge, but the player's arrow still followed an older quest router.
- **Cause.** The new feature was added on top of the old one, and nothing checked that the old path was gone.
- **Fix.** v3 was built from a complete blueprint, and `jobs_map.py` assigns every one of the 662 inherited rules to exactly one module. It fails on a rule with no home.

## Living inside the WoW addon sandbox

### No files, no network
- **Constraint.** An addon can't read files or open connections. Its saved variables are written to disk only at `/reload` or logout, and its data files are read only at load (Q-SV-01).
- **Solution.** The saved file is the outbox and the addon's `Data/*.lua` files are the inbox.
  - The addon writes a request ("Sync: plan my journey") into its saved section and reloads.
  - The desktop app sees the new file within 15 seconds, answers by writing `Data/FromApp.lua` and `Data/Journey.lua`, and the addon asks for one more reload.
  - The addon counts down the app's measured planning time, so the second reload lands when the answer is ready.

### The game silently dropped the whole saved file
- **Seen.** After a reload, every module started empty, as if the addon were freshly installed.
- **Cause.** The client refuses any saved file with more than 262,143 distinct constants and logs only a line in `Logs/FrameXML.log` ("constant table overflow"). Stored auction scans had crossed that limit (DATA-30).
- **Fix.**
  - Scan listings are packed into strings of at most 16,000 characters.
  - Every module's saved section has a byte limit and reports its size.
  - The desktop app keeps the last 20 copies of each saved file, so a lost save can be restored with the game closed.

### Secure buttons and combat lockdown
- **Constraint.** Buying, posting, mailing, crafting and using items require a hardware event. Buttons that do them are "secure" and can't be changed while in combat.
- **Solution.** The game adapter owns the only two secure buttons ("To do" and "Quick") and arms them from the Director's top row, so the label always matches what a press will do. The row list is a separate insecure frame that may redraw in combat. The addon decides and the player presses; nothing is automated against the game's rules.

### The Forever client differs from documented WoW
Every surprise is recorded in [QUIRKS.md](../QUIRKS.md) (about 330 entries), each with a test. Some examples:
- **No realm name.** `GetRealmName()` is empty on this client, so "who am I" had to be worked out from the saved file. Resolving it on every ask cost about 0.2 ms each time, so it is now resolved once per session (OTHER-11am).
- **A loot API that talks.** Asking for the loot rule while not in a group prints "You aren't in a party." to the player's chat. The adapter now never asks when the player is alone (OTHER-23).
- **A new item slot type.** Some items report `INVTYPE_NON_EQUIP_IGNORE`, and the adapter normalizes it in one place.
- **A different bank API.** The bank is the modern `C_Bank` tab system.

## Performance bugs

### A module that never ran again
- **Seen.** Bag rows showed stale answers, and every button press recomputed everything inside the click.
- **Cause.** A background pass treated "nothing spent yet this frame" as "first step of the frame". On the game's fine-grained clock a little time is always spent, so a module that had once overrun its budget never got another step (OTHER-11u).
- **Fix.** Each pass always gets its first step. The perf gate now uses a high-resolution clock (the coarse `os.clock` had hidden the bug), and a test fakes a moving clock. Riding dropped from 77 to 29 ms of addon time per 20 s, and a bank press from 26 to 5 ms.

### 2,716 messages in the party queue
- **Seen.** One player finished a quest, and the other player's screen didn't update for minutes.
- **Cause.** Every state change was queued for the party link, which is rate-limited, and mismatches triggered re-asks that snowballed.
- **Fix.** Only the newest message of each kind waits to be sent (QUEST-13x). The other copy never hears anything minutes old.

## Data and domain

### The auction house is last-in, first-out
- **Common practice.** Undercut the cheapest listing by a copper.
- **Cause.** Among listings at the same price, the newest sells first (confirmed on 2026-10-22). Undercutting gives money away and still loses to the next poster.
- **Fix.** Match the cheapest price level, never undercut, and hold when the cheapest competitor is under the floor price ([history/STRATEGY.md](history/STRATEGY.md)).

### Two copies of one item are different goods
- **Cause.** Gear carries a random suffix ("of the Bear") or a bonus id, and each roll has its own price.
- **Fix.** Every price, scan row and hold is keyed by an *item key*: `"2589"`, `"1234:-17"` (id:suffix) or `"727:12759"` (id:bonus). The key format is shared by the addon, the desktop app and the server ([history/CONTRACT.md](history/CONTRACT.md) §1).

### The arrow pointed at a tiny spawn area
- **Seen.** In Stranglethorn Vale the arrow sent the player to a corner with four basilisks, while the map showed several large spawn areas for the same quest item.
- **Cause.** The objective's level and its first area came from the *easiest* mob that drops the item, and only by distance from the player.
- **Fix.**
  - Spawn points within 150 yards are joined into areas (union-find), and each area is weighed by its busiest spot.
  - The biggest area the player can fight in leads, and a right-click "Try the next area" moves on to the next biggest.
  - The quest's level for planning now comes from the main mob of its biggest zone (QUEST-20f, QUEST-20g).

### Map coordinates are not distances
- **Cause.** WoW gives positions as percentages of each zone map.
- **Fix.** Zone bounds in world yards (from Shortest Path's zone table, checked to within 3 yards) turn every position into yards. Trips into a zone whose flight point the player knows fly, unless the walk takes less than half the flight's time (ROUTE-28).

### Third-party data is wrong for this server
- **Fix.** Every data source is a plug with a version stamp, and the app rebuilds it when the source updates. Fixes for this server's differences are kept in our own data files. The addon's live observations always override guide data: an NPC seen in the game beats an NPC in a database.

### A plan made from yesterday's save
- **Seen.** The plan said "one level lower" and started in the wrong zone.
- **Cause.** The app plans from the last saved file, and the game writes it only at reload or logout.
- **Fix.** At every save it reads, the app re-plans each character whose plan would be asked for again at the next load (JOURNEY-18d). In the game, the menu offers "New leveling path from here".

## Process

### Rules lost in a rebuild
- **Seen.** "Bank full error again", and features that "used to work".
- **Cause.** The rebuilt module had never implemented a rule the previous version had.
- **Fix.** When the player reports a bug, read the rule book first. If the rule exists, build it as written and cite it, and say plainly that it had been missed. A fix never changes a rule the player set, unless the player agrees.

### Patching symptoms
- **Seen.** Three quick fixes in a row, each followed by the same kind of failure in another row.
- **Fix.** Trace every report through the whole path: rule → need → errand → button → arrival → done, including whether a reload or character switch keeps the state it relies on. Then check the same pattern across every row kind.

### Slow feedback
- **Fix.**
  - Each Lua runtime is built per test in milliseconds, so a change runs only its own module's tests plus the contract tests of its neighbours.
  - The perf gate runs the player's real data before every install.
  - A "Send debug" button gives a JSON report that replays on the PC, including from the second player's computer.
