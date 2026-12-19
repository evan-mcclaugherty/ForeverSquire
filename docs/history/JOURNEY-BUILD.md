# Journey build log (JOURNEY-01..09)

Design agreed with the player 11-27: (a private design page). The rules are in RULES.md, section JOURNEY.
Steps J1-J5 are listed in tests2/rules_later.txt until built. The player said "we are going to do it all and no rush ... just do it
all". Ship each step through the normal chain (tests2, tests, rules_check, install, release).

## Status

| Step | What | Rules | State |
|---|---|---|---|
| J1 | The level plan, frozen; main vein leads; side-vein rows | JOURNEY-01..03 | built 11-27 |
| J2 | Pit stops from runways; budgets on the Quests tab | JOURNEY-04, 05 | built 11-27 |
| J3 | Travel ours: Shortest Path a calculator, our legs and waypoints; 3 settings | JOURNEY-09 | built 11-27 |
| J4 | Crafting Mode (one crafter, cheapest to 150 offered) and helpers' jobs | JOURNEY-06, 07 | built 11-27 |
| J5 | Together: the waiting dungeon picked (Go), shares, prerequisites first | JOURNEY-08 | built 11-27 |

## J1 design

**Module: Game/LevelPlan.lua (NS.LevelPlan).** It is built in a coroutine, because the candidates are every giver on the
world map.

- **Store:** fact `levelPlan` per character:
  `{level, made, why, need, planned, steps = {{k = 'pick:Q' | 'obj:Q' | 'turn:Q', kind, q, title, map, x, y, xp, secs}},
  crossed = {[k] = reason}, appended}`.
- **Build triggers:**
  - no plan, or `plan.level ~= UnitLevel` (at login and at a level-up, after R.DING_WAIT);
  - his Replan press;
  - "Replan from here?" answered yes.
  Only for a character in leveling mode; never while Together mode is on (J5 takes that over).
- **Candidates:**
  - his log's quests (not dungeon quests, not over his level, not grey kills QUEST-28, not given up QUEST-25a), work left
    priced as R.estimate × R.left;
  - the class quests offered to him (forced in);
  - every giver from NS.Find.giversElsewhere (level window [level-5, level], not done, not in log, not dungeon, giver
    not marked not here, quest not offered-refused).
- **Selection:** greedy on a QuestTour from where he stands:
  - class quests first;
  - then repeatedly the candidate whose experience a minute is best on what it adds to the tour (T.plan);
  - each must be at least R.SHARE × the median rate;
  - until the planned experience is at least `need × LP.MARGIN` (1.15).
  Keep the log room: picks are counted against logMax minus the log.
- **Steps:** T.walk(tour, keep) in order; one step per kind:q, at its first place.
- **Done:**
  - pick: the quest is in his log or done;
  - obj: the log entry is complete or the quest is done;
  - turn: the quest is done (NS.QuestsDone).
- **Crossed:**
  - the giver is marked not here (U.notHereLive);
  - not offered to him (notOffered at this level);
  - he let it go (was in the log, now neither in the log nor done);
  - he gave it up (questFails.giveUp).
- **Short of experience:** when the remaining planned experience drops below what he still needs, more is appended
  from the last step's place (same greedy), never reordering what is there.
- **Off plan (JOURNEY-02):**
  - Every 60 s we sample the distance to the current step.
  - It counts as off when, for LP.OFF_MIN (10) minutes, he is not on the map of the current step or of the next 3 steps,
    and the distance has not dropped by LP.PROGRESS yd.
  - Then a popup asks "Replan from here?": Replan / Keep the plan. "Keep" quiets it for 30 minutes.
- **Rows:**
  - Rules/Quest.lua: with a plan, pickups come from the plan's pick steps (any map), not route.take; QUEST-07g's
    "Quest in X" rows are not made.
  - Core/Errands.lua: opts.planOrder = ranks. Final pass: plan stops (quest stops with a rank, not greyed) first in rank
    order, numbered 1..n, `vein = 'main'`; the rest after with `vein = 'side'`. In town, quest work is no longer pushed
    behind the town's errands.
- **Companion:**
  - The button's default row is the main vein's first row. A clicked side row sticks until done (ROUTE-22, the side
    vein), then the main vein comes back. A counter's open window still gives its own row.
  - The header reads "Level 20 → 21 · step 4 of 31".
  - The menu gains "Replan".
  - Side rows sit under a "Side veins" label.
- **Retired while a plan stands:**
  - QUEST-26a back-to-town leading (training is optional, JOURNEY-04);
  - QUEST-29's classFirst ordering (the plan places class quests);
  - QUEST-07k loop order (the plan's ranks replace it).
- **Plan tab:** the whole level's steps: done, crossed (with why), to do, with experience and minutes.

## Notes
- QuestTour points use world yards. A different continent costs QT.FAR_CONTINENT, so the greedy clusters continents.
- R.compute (the per-map router) still runs; the plan only uses its pieces (R.estimate, R.stopsOf, R.left, R.greyKills).

## Where each step lives (built 11-27)
- **J1:**
  - Game/LevelPlan.lua: the plan, its states, ordering, off-plan question and debug.
  - Rules/Quest.lua: Q.planOf and the plan's pickups; with a plan, no route.take, no "Quest in X" row, no saved-for-next greying.
  - Core/Errands.lua: E.veins (urgent, pit, main, side) and the "Side veins" line; with a plan, no classFirst.
  - Game/Sched.lua: S.planInfo and LP.order as questOrder.
  - UI/Quests.lua: QP.planLines.
  - UI/Companion.lua: the header and Replan in the menu.
  - Game/QuestRoute.lua: backTick skips the level-up trip under a plan.
  - JOURNEY-01a (11-27): LP.placeBackground gives a background objective its step after its first stay on that map, turn-in after; old plans put right once (bgPlaced); Rules/Quest.lua Q.planReached greys its row until then.
  - JOURNEY-01a under way (11-27): LP.putRight places the new step after the steps done (at the end when its map's stay is over).
  - JOURNEY-02a (11-27): Rules/Quest.lua planTurn: the plan's turn-ins are rows in a town on any map (Q.rows anyMap).
  - QUEST-27c (11-27): Q.rows shows an objective with a stop before a background one.
- **J2:**
  - Game/PitStop.lua: runways, due, where, lifecycle and the 'pit-stop' Act kind.
  - Rules/Journey.lua: JOURNEY-05's row.
  - E.pitStop and the 'pit' vein.
  - UI/Quests.lua: QP.budgetLines.
- **J3:**
  - Game/Route.lua: R.takeLegs, R.legTick, R.ourTrip, R.legNow; Pause after the plan; flightNode, teleportRow and hearthRow read our leg.
  - UI/Settings.lua: the travel, replan and teleport settings, plus setup lines for its minimap trail and map-pin trips.
- **J4:**
  - Rules/Push.lua: Push.crafter, Push.target only for the crafter, Push.candidate; the planner takes every character's gold.
  - Game/CraftMode.lua: start/stop, jobs, opts and the 'craft-mode' kind.
  - Core/Errands.lua: E.craftFilter.
  - Rules/Journey.lua: JOURNEY-06's suggestion row.
  - UI/Companion.lua: the menu.
- **J5:**
  - Game/QuestRoute.lua: R.dungeonPass's `waiting`.
  - Game/PartyDungeon.lua: auto Go while together.
- **Tests:** tests2/test_journey.py; OurLegsTests in test_route.py; test_push.py moved to Crafting Mode.

## The route rework (11-27, JOURNEY-10..15: "questing needs reworked")
- **JOURNEY-10** two levels a plan: LP.LEVELS, LP.nextBar, LP.needAll; p.levels, p.need1, p.mins1 (the log's planned minutes).
- **JOURNEY-11** quests ahead: LP.AHEAD (2); LP.candidates returns `ahead` (over the level the plan reaches); LP.make fills his next level with quests he can do now first (lowOnly), then the rest; LP.gates / LP.gateOk / LP.applyGates on the tour, LP.gateSteps on the steps (a step's `lv`); LP.aheadPicks (pickup alone at a hub, log room kept, step.ahead); stepState 'waits' for an objective over his level.
- **JOURNEY-12** zone by zone: LP.zonePick (LP.ZONE_GAIN 1.25, LP.ZONE_LOOK 6), LP.zoneOf, LP.hubMerge (LP.HUB_YARDS 60).
- **JOURNEY-13** travel: Game/Travel.lua (flight network over his known points, Floyd-Warshall, prices from 'flightCosts' recorded by Find.readTaxi, teleports, gold as seconds at Pantry's farming rate); Data/TaxiData.lua from Shortest Path (build_taxidata.py, data_sources.py); QT.legSecs = min(QT.plainSecs, Travel).
- **JOURNEY-14** QT.improve (stops and runs of 2-3 moved, QT.fits precedence, gateOk on the moved order), QT.reinsert, QT.length.
- **JOURNEY-15** LP.background / LP.later / LP.drop / LP.placeTurn, 'planDropped'; stepState 'background' and 'dropped'; Rules/Quest.lua greys the row (bgMobs from Q.rows' objIds); UI/Companion.lua C.questMenu offers the plan's choices (turn-in rows open the menu too).
- **JOURNEY-16** flight paths on the way: Travel.unlearned (QuestieDB flight masters matched to TaxiData points, TV.FM_MATCH 150), TV.netWith / TV.legNet; LP.flightSteps (LP.FLIGHT_NEAR 500, worth-a-trip by later legs saved, LP.FLIGHT_MAX 4); step kind 'learn' (LP.learnState); Rules/Train.lua plan rows 'flight-plan:<node>'; Errands E.planFlight and loopRank's 'learn:<node>'; Find.learnedHere falls back to the plan's step.
- **Tests:** tests2/test_route_rework.py.

## Open after the build
- Teleport minimum: Shortest Path's own setting is what plans; ours is the value the setup check asks it to match.
- Crafting Mode has no auto stop at the goal: he stops it from the menu.
- Pit stops measure bags and durability. Ammo, poison and food still come from their own rules (urgent rows, top-offs).
