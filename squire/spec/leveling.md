# ForeverSquire Leveling (build step 6)

Leveling follows a journey the desktop app compiles. The game never plans quests itself: it reads what happened, marks the journey's steps done, and asks the app for the next journey through a Sync.

Looting (room for loot) moves to step 8, because it values items the way Bags, Vendor and Auction do.

## Characters (Services/Characters.lua), the part leveling needs

The rest (bags, bank, skills, spells, roles) comes in step 7.

**Job:** who each character is and where it stands: name, side, race, class, level, experience, rested, money, map.

**Reads:**
- A logout's read keeps the last bar and rested pool when the game no longer answers (its bar reads 0, QUEST-12e).
- At login, on PLAYER_LEVEL_UP, PLAYER_XP_UPDATE, UPDATE_EXHAUSTION, PLAYER_MONEY and zone changes.
- At logout, where he stands (Travel's position).

**Saved:** each character's facts; ArthasForever2's identity, where and summary carried over once.

**Asks:** `me` (this character's facts), `char (key)`, `all` (every character's facts).

**Announces:** `Characters.levelUp (level)`, `Characters.changed`.

## Quests (Services/Quests.lua)

**Job:** the quest log, the quests each character finished, and the quest windows. It is also in charge of the log's room, the givers that are not there, and every item a quest needs, starts, uses or leaves behind.

**The log** (QUEST-06a, QUEST-04e, Q-ITEM-19):
- Read a frame after QUEST_LOG_UPDATE, QUEST_ACCEPTED and QUEST_REMOVED, and 2 s after entering the world.
- C_QuestLog first (GetNumQuestLogEntries, GetInfo, IsComplete, IsFailed, GetQuestObjectives), the old globals as the fallback (GetQuestLogTitle, GetQuestLogLeaderBoard).
- Each quest: id, title, level, zone (its header), complete, failed, each objective (kind, name, have, need, done), the item it gives to use (GetQuestLogSpecialItemInfo), its timer.
- The game's own "finished" wins over the counts (QUEST-06h).
- The log's limit, as the client gives it (GetMaxNumQuestsCanAccept), is kept with it.

**Finished quests** (QUEST-05b):
- Read 3 s after login: C_QuestLog.GetAllCompletedQuestIDs, else GetQuestsCompleted, else IsQuestFlaggedCompleted over the quest data. Which call answered is kept.
- A turn-in adds its quest at once.
- ArthasForever2's list is carried over.

**The quest windows** (QUEST-06d, 06m, 06n, 06q, 08, ArthasForever2's Game/QuestTalk.lua):
- A done quest of his is handed in by itself. The reward taken is the biggest upgrade (asked of a module that answers `rewardGain`, Gear from step 10), else the one that sells for most.
- A quest is accepted only when some module wants it (`wantsQuest (id)`: Leveling's journey now; Party and Dungeons later), or it is a chain's next step: its earlier step turned in within 5 minutes, at this NPC or another.
- An NPC he talks to for something else keeps its other quests.
- Never while Shift is held, never in the gamepad interface style (OTHER-14f), never in a fight.
- Two switches: hand in by itself, accept by itself (QUEST-06n).
- Once it took or handed in a quest at an NPC and nothing more is wanted there, the window closes (QUEST-06q). A window he opened where nothing was done stays open.
- **Stuck NPC** (QUEST-06o, 06p): every step of a conversation is kept for Send debug. Three seconds after one of our quest calls, if the game still has him talking with no quest or talk window showing, the conversation is closed and the companion says so.

**Not here** (QUEST-22, 22a..d, QUEST-21; decided 11-27, "i keep telling you they aren't here and you keep sending me"):
- A right-click on a pickup or turn-in row opens a small menu, drawn by the Companion from the `rowMenu (row)` ask. The quest and its NPC are on the title's two lines. The choices are "Not here" (or "They're back") and, on a pickup, "Here, but no such quest". The menu is as wide as its longest line, at most 360 px. Escape, a second right-click or a click outside closes it.
- The row's owner says which quest and NPC it is (`questOf (key)`: Leveling's steps, the Class kit's class quest).
- "Not here" marks the NPC for every character on the account. A mark lasts a day. An NPC missed a second time within the week stays out until he sees it again. Each mark is said in chat and noted (the `notes` log, QUEST-23).
- Standing within 15 yd of the giver's spot of the quest row the way leads to, with nameplates showing other NPCs but never that one's for 10 s, marks it the same way (QUEST-22a: his partner plays in the gamepad style and cannot right-click). Never in a fight or on a flight.
- A marked NPC's nameplate near him clears its mark, and a chat line says it is back.
- "Here, but no such quest" leaves that quest out for this character until his next level (QUEST-21).
- ArthasForever2's marks (`notHere`, each character's `notOffered`) are carried once.
- Every pickup honours the marks (`stepHold (kind, quest, npc)`, `notHere (npc)`, `notOffered (id)`):
  - Leveling: a marked giver's pickup stays, greyed "Not here: marked", and is not counted among the steps shown. Its quest's later steps wait behind it. A turn-in whose NPC is marked is greyed. A flight master marked passes its step (JOURNEY-16). A quest not offered passes its steps.
  - Class kit (QUEST-29): a marked giver is passed for another of the quest's givers or the next class quest. With every one marked, the row stays, greyed.

**The log's room** (QUEST-15, 15a..d):
- A quest goes when he is more than 5 levels above it. When the log cannot hold the journey's next pickups (those of the zone visit they start in), quests the journey does not take go too. The least experience left goes first (a quest in his log is priced on what is left of it), and only while the pickup needing the room pays more.
- Leveling's `letGo` (QUEST-28a: its kills pay him nothing) joins the same rows.
- Never let go: one ready to turn in or whose objectives all read done, a profession quest (it asks a skill, or an objective raises one), a class quest, a dungeon quest, a story step, the journey's own, a library book's quest, or one some module wants.
- Each is a Quick row, "Abandon Kobold Camp Cleanup: you are 12 levels above it". Its press abandons it by the client's own calls. Still in the log 2 s later, the client said no: the row says "Abandon X in your quest log", and its press opens the quest log at it (never in the gamepad style, OTHER-14f).
- With the log full (its count at the client's limit), the pickups wait, "Your quest log is full (20/20): let one go first", and the rows to let go are Now.
- A row stands only while its quest is in his log. They are weighed again whenever his log, bags, journey or level change, never in a fight. Send debug shows when they were last weighed and the last error.

**The quests' items** (BAG-05, BAG-06, QUEST-01, 01a, 06e, 16):
- Kept in the bags, never sold, mailed, banked or destroyed: what a quest in the log asks for, hands him, needs brought or is started by, and the item it gives him to use (BAG-05). Answered for any character from its saved log.
- An item that begins a quest he has not done is never sold, banked or destroyed (BAG-06). It is known from QuestieDB's `startsFrom`, else from the bag slot's own tooltip ("This Item Begins a Quest", read once a session for quest items), else from ArthasForever2's carried flag. The first one whose quest is open to him now is the Quick button's "Start quest: X". Its press uses the item, and the quest it shows is taken (his press counts for 30 s). One known only by the tooltip is offered once a session.
- What a quest the journey will pick up asks for (its items, the item that starts it) stays in the bags until it is turned in (QUEST-01a).
- A quest done with an item (the log's own, else the one the quest gave him when the game says it is used) gets the Quick row "Use X" while he is within 80 yd of one of its objective spots on his map and the item is in his bags (QUEST-01, QUEST-06e).
- **Leftovers** (QUEST-16, on BANK-23a, BAG-05a): a quest item (class Quest, or bound as one) that no quest in any of his characters' logs uses, with every quest of his own log known to the quest data. It must start no quest still to do, be wanted by no journey pickup, be claimed or stocked by no module, be outside his holding bin (BAG-33), and be no gear (the Gear module judges gear, BAG-29). One a vendor buys goes to the vendor (`sells`). Otherwise it is the Quick row "Destroy X" for a bag stack, or a bank stack while the bank is open. The slot is read again at the press and destroyed in his click, never in a fight.

**What the quests ask him to bring** (PROF-22, QUEST-11, 11a..c):
- For each quest in his log, each item it asks for that is no quest item and no library book, summed over his quests. The count is the log's, else QuestieDB's. What he holds (bags, bank, on its way by mail) comes off.
- **Made or bought** (PROF-22, 11-15: "need to be done even i buy them in the ah because its cheaper"): when one of his learned recipes makes it, it is made through the Professions executor (`crafts`, in a city). Its parts are stocked (bank, vendor, mail), and a part no vendor sells is asked of the house. It is bought at the house instead when the house's offer is cheaper than the parts. The offer is the house's own check within the hour, else its usual price when it sells every day; the parts are priced at a vendor's price, else the house's usual. A buy's minutes are the quest's experience at his own rate, never less than the parts' gold in minutes.
- **Mailed or bought under its worth** (QUEST-11c, MAIL-05c): any other item is stocked for the mail (another of ours sends it), a vendor and the bank. What none of ours holds is bought at the house under its worth. With no Make Money spot measured, none is bought.
- **The pantry** (QUEST-11, 11a, 11b): the quests 1 to 3 levels over his level that will be open to him then (QuestieDB's every condition, his professions' ranks now), not done, not in his log, no dungeon's, no library book's. Each item one asks for that is no quest item is laid up. The count is what a log of that quest showed on any of his characters, else QuestieDB's; with neither, nothing. An item's worth is one and a half kills at his own pace (Pace's kill to kill, else ArthasForever2's 35 s) at the gold a minute of his best measured Make Money spot; with none measured, nothing is laid up. It is stocked in the bank (Someday), filled by the mail and his loot, and bought at the house only under its worth. Each want names its quest and level. Weighed a slice a frame once the game has told the log at login, and at each level; never on a clock.

**Asks:** `log`, `quest (id)` (his log's entry), `inLog (id)`, `done (id)`, `doneSet`, `objectiveDone (id, name)`, `claims`, `stock`, `crafts`, `houseBuys`, `sells`, `notHere (npc)`, `notOffered (id, key)`, `stepHold (kind, quest, npc)`, `logFull`, `rowMenu (row)`, `talk` (the conversation log), `notes` (QUEST-23's notes), `debug`.

**Announces:** `Quests.accepted (id)`, `Quests.turnedIn (id)`, `Quests.removed (id)`, `Quests.logChanged`, `Quests.marks` (a mark made or cleared), `Quests.crafts` (its crafts and wants changed).

**Game adapter** (Foundation/GameQuests.lua): `questLogIndex`, `questInLog`, `abandonQuest`, `openQuestLogAt`, `itemSpell`, `questStartText`.

**Hooks in other parts (minimal):** Leveling (`stepHold` on its steps, `questOf`), Class kit (the marks, the full log, `questOf`), the Companion (the right-click menu), Library (`isBook`), Quest data (`withItemsAt (lo, hi)`: the quests with items to bring by level, found in the packed data).

**Not yet:**
- The marks shared with his partner's install through the desktop app (DATA-14a). Within one install they are the account's.
- QUEST-21's own check at a giver's window (a quest the route expected there that the NPC does not offer). Only his menu's "Here, but no such quest" marks one.
- QUEST-21c's learned breadcrumbs, and the app's quest notes report (QUEST-23). The notes are kept for Send debug.
- A leftover in the bank that a vendor buys: it stays in the bank (no take-out to sell yet).
- BANK-03's "taken out for the trip to their zone": the pantry's items come out once their quest is in his log (BAG-05).

**Tests:** `squire/tests/test_quests.py` (24 tests).

## Pace (Services/Pace.lua)

**Job:** measures fights, kills, quests and walks for each character. The journey compiler is calibrated on them (QUEST-04, 04a-d, 28).

ArthasForever2's pace log is carried over and kept in its shape, so the measurements go on without a break.

**Fights** (QUEST-04), from PLAYER_REGEN_DISABLED to PLAYER_REGEN_ENABLED:
- seconds, his level, the experience it paid, the kills that paid it, the mobs the game's experience lines named (CHAT_MSG_COMBAT_XP_GAIN) with the level and elite last seen on a unit, the target he started on, the rested bonus;
- the rested pool it spent (`rp`, QUEST-12c): a drop of the pool (GetXPExhaustion, read at each experience gain and UPDATE_EXHAUSTION) in the fight or 2 s after it. 11-29: in 1,500 fights Forever's kill line never carried its "Rested bonus" while his turn-ins saw a pool, so the pool itself is read; the line's own bonus (`rb`) wins where it is read;
- whether it was in a group, and with his partner.
- Nothing about the fight is read during it (Forever can make combat numbers secret). No combat log (Q-SEC-21).

**Recovery** (QUEST-04a): after a fight below 90% health (or mana, or the pet's health), the seconds he stood still until ready, at most 180 s. It is counted from the game's own events (moving, stopped, health and power), never on a timer.

**Deaths** (QUEST-04b), and the seconds until alive again.

**Experience** (QUEST-04c): each gain from the change in his bar, filed as a kill's (in a fight or 2 s after), a quest's (2 s either side of a turn-in) or other. Each level's bar is kept, as the client gives it.

**Quests** (QUEST-04d): accepted, objectives done, turned in or abandoned, in played seconds; the experience and money a turn-in paid; the rested pool then.

**Played time:** the session's seconds less the time the game marks him away (PLAYER_FLAGS_CHANGED), summed at logout. No timer.

**The fight cap** (JOURNEY-11, 11-29: "the cap is per character, learned"): the hardest mob the journey may send this character to fight is his level + his cap. It starts at +2 and moves up one level when he kills mobs at its top gap easily, measured on his own fights only (characters differ in power and gear), weighed after every fight and at login:
- at least `capKills` kills at that gap (default 10; non-elite, alone, not a fight he died in), and 5 at his own level to compare with;
- a kill there, with the rest after it ((fight seconds + recovery) / kills), in at most `capPace` % of one at his own level (default 130);
- at most `capDeaths` of his kept deaths at that gap (default 0).
The three are settings (Pace's, adjustable). No ceiling; each step needs measured easy kills at the cap he has, and it never moves down. A step up is said in chat ("Your fight cap is now +3: you kill mobs 2 levels over you easily (12 kills, 13 s each against 11 s at your level)"). Send debug shows the cap, its steps and the last measure (kills, seconds a kill there and at his level, deaths, easy or not).

**Asks:** `cap (char)` (his fight cap, +2 until learned), `rate` (experience an hour over the last hour, once 10 minutes are known), `cycle` (seconds from one kill to the next out in the field), `killShare (gap)` (what his kills alone at a gap paid of a level's base, 5 x level + 45, the rested part out; 5 fights at least), `paysAt (level, gap, elite)` (QUEST-28: true once 5 kills of every character at that level and gap paid him; nothing when not measured), `levelXp (level)`, `played`, `record (char)` (the whole log, for the app), `debug`.

## Leveling (Modes/Leveling.lua), a mode

**Job:** reach the next level fastest by following the compiled journey.

**The journey** (Data/Journey.lua, written by the app): for each character, the visits the app planned, each a zone and its steps in order. A step is one of:
- `pick`: take a quest from its giver;
- `obj`: do an objective (kill, collect, use) at its spot;
- `turn`: hand a quest in;
- `learn`: learn a flight path (JOURNEY-16);
- `travel`: the leg to the next visit (JOURNEY-01): a flight from his flight master, the boat, a teleport he casts, or the walk to another map;

Each step has the quest, its title, the NPC (name and id), the objective's name, the map and x, y, the planned seconds from the start of its visit, and his level then. A step may also say: `bg` (a background objective, QUEST-27), `okind` and `mobName` (its kind and the mob most of it spawns on), `elite` (QUEST-02), `story` (the finale of the story it is a step of, QUEST-17), `new` (Forever's new quest never played, QUEST-17g), `prof` (QUEST-14a), `dungeon` (a pickup gathered for that dungeon, JOURNEY-01), `how`, `to`, `toMap`, `node`, `dest`, `spell`, `spellName`, `secs` (a travel leg). The journey also carries `skipped` (each with its reason: a specialization, kills that pay nothing, held back for a finale), `dungeon`, `stories`, `fullWindow`, `pace`, and `travel` (the flight points known, the prices recorded, the copper a second of those priced, the gold an hour used, his teleports: JOURNEY-13's read-out).

**Rules:**
- The journey is set in stone (JOURNEY-02). The steps are followed in order. A step that is already done (in the log, finished, learned) is passed. A later step done first passes the ones before it that are about the same quest.
- The list shows the next three steps not done; the first is the To do button's. Each says why: "Westfall, step 5 of 31 · level 23 to 25".
- A step's place is the NPC's for a pickup or a turn-in, the objective's spot for an objective, the flight master's for a flight path.
- Quests the journey wants are taken at their givers (Quests asks `wantsQuest`). A pickup the journey holds for later is taken too when he stands at its giver, so he never walks back (JOURNEY-11).
- A new journey is asked of the app (a Sync) when there is none for this character, when he has reached the level it was planned to, or when every step is done. One ask a level, so a missing app never loops.
- While a Sync is under way the steps of the old journey still lead, if any are left.
- Nothing sends him to a town (11-29: "never send him to a city"): a town's needs are other modules' own, met when the route passes one.

**The steps' rows** (11-29):
- A pickup of an elite's quest says "(elite)" (QUEST-02); a row's why names its story, Forever's new quest, its profession or its elite.
- A travel step: "Fly to Sentinel Hill, Westfall · Dungar Longdrink" (his flight master's place), "Take the boat to Darkshore", "Cast Teleport: Stormwind · for Duskwood" (the button casts it), "Travel to Westfall". It is done once he is on its map, or the step after it is done; once done it stays done.
- A dungeon's pickup says what it is for ("for The Stockade, gathered on the way"). The run itself is no step of the solo journey (11-29: "dungeon runs urgency should keep it in the list but i want to do these with lenna mostly in partner mode"): once it is ready, Dungeons' own note stays in the list, a note that never takes the button, naming the partner he last met: "The Stockade is ready, best with Lenna: 5 quests in your log, best at 27" (Services/Dungeons.lua `D.notice`, a hook). In Party mode the run is taken as built (JOURNEY-08: dungeons waiting for both first).
- QUEST-27, JOURNEY-01a: a background objective before the plan reaches its step is a greyed row with no place and no mark: "On your way: kill Snow Leopard as you meet them", "On your way: loot Fine Crab Chunks as you meet Reef Crawler". Up to 3 such rows show past the next steps, for quests in his log. Once its step is the first, it leads where most of it spawns and sweeps.
- QUEST-20b: the leading objective points at the nearest of its spawn spots on his map he has not reached; within 40 yd of it (ours) it counts as reached and the next nearest leads; when all are reached, they all count again. Read on Travel's moves, never on a timer.
- QUEST-20a: while the lead is an objective of a quest in his log, that quest is the game's tracked quest (C_SuperTrack), unless a trip of ours runs (Trips' `trip`); at a pickup, a turn-in or any other row, the quest we tracked is untracked. Weighed when the Director's list or a trip changes.

**What the journey keeps and wants** (11-29):
- QUEST-01a, BAG-34: every quest the journey picks up that is not done and not in his log has its items (QuestieDB's objectives' items, the item that starts it, an item it must be offered with) claimed wherever they are: never sold, mailed, banked, destroyed or disenchanted, named for that quest. Answered for any character the app planned.
- QUEST-14a: a quest that needs a profession of his (QuestieDB's skill, his rank at it, Characters' `skill`), never over his level, is wanted at any giver; a specialization (exclusive to a quest of the same profession by another name that his race and class may take) is not.
- QUEST-28a: `letGo` lists the quests in his log whose kills pay him nothing (a mob's lowest level, for an item the highest of its droppers' lowest levels; the objectives not done only; a mob at most 5 levels under him pays, or one his kills at that level and gap paid, Pace's `paysAt`), never one ready to turn in, a profession or class quest. Quests offers each on its own let-go row (Services/Quests.lua `Q.drops`, a hook), his press decides.

**The plan log** (JOURNEY-01b): each level's start (its played seconds) is kept; at a level up the level left is logged: the minutes the journey planned for it (from its first step at that level to its last), the minutes it took (played), its steps done, crossed off and planned. The last 10 levels are kept and Send debug shows them: "Level 20: planned 79 min, took 52; 9 done, 2 crossed off of 12".

**Prices for the compiler** (JOURNEY-13): at each flight map, a beat after it opens, the price from the point he stands at to each point he can fly to ('From>To' = copper, the account's); when a journey is asked, each teleport rune's vendor price (World's `vendorPrice`) for the teleports he knows.

**Wakes on:** a quest accepted, an objective counted, a quest turned in, a flight path learned, a level reached, a new journey loaded, a new zone (a second later), a run left, the Director's list, a trip started or ended, his moves (the sweep only). Never on a timer.

**Asks:** `nextStep`, `journey` (this character's), `steps` (for the Director), `wantsQuest (id)`, `questOf (row key)`, `claims (key)`, `letGo`, `planLog`, `debug`.

**Game adapter** (Foundation/GameLeveling.lua): `trackedQuest`, `trackQuest (id)` (0 clears it), `taxiPrices` (the flight map's CURRENT point and each REACHABLE one's TaxiNodeCost). The Quest data plug answers `skillName (skill id)`.

**Announces:** `Leveling.stepDone (index)`, `Leveling.levelReached (level)`.

## Combat (Services/Combat.lua)

**Job:** fight helpers and the away-from-keyboard alarm.

**The alarm** (OTHER-12, Q-OTHER-04): Forever logs an idle character out 30 minutes after the last input, and the AFK flag comes at 5 minutes. So once the AFK flag is on, 10 sounds play in the 30 s before 25 minutes are up. They stop when the flag clears. A setting turns it off. It is the only sound the addon makes.

## The journey compiler (forever/squire_journey.py, in the app)

**Asked by:** a Sync request of kind `journey` from Leveling. The answer is written into Data/Journey.lua for that character; the request's answer holds only its stamp and size.

**Reads:**
- the character's saved facts (Characters: level, bar, rested pool, skills, spells; Quests: the log and every character's finished quests; Pace: fights, turn-ins and their gold; Travel: the flight points known, ArthasForever2's flight prices) from ForeverSquire's saved file;
- Leveling's flight and rune prices, Farming's measured spots (its gold an hour), Dungeons' runs;
- the quest data through ForeverSquire's own Quest data plug, run in the app (one reader of QuestieDB, never two), and the dungeons through the Dungeon data plug;
- the flight network and the class teleports from Data/TaxiData.lua, and the map bounds from Shortest Path's Zones.lua.

**Plans** as the prototype (squire/journey/prototype/jc_compile.py) did, two levels at a time (JOURNEY-10):
- zone visits, each routed in real yards, flights over the points he knows (and the ones learned on the way); a quest's stops put in where they add least, the cost counted on what each insertion adds (so two levels still plan in under a second);
- his own kill times by level gap (and elite; a gap not measured takes the nearest gap measured, the harder of two as near, else his cycle) and kill experience by level gap from his fights, the rested part taken out; quest experience by level gap; each visit improved by moves priced on the legs at their two ends;
- JOURNEY-11 (11-29: the fight cap replaces "quests up to 2 levels over him"): never before a quest's required level (the game's gate); a quest qualifies when the hardest mob it makes him fight is at most his level + his learned cap (Pace's): a kill objective's mob at its highest level, an item's easiest mob that drops it (the lowest of their highest levels); a quest with no fights (a delivery, a talk, objects) has no cap beyond the game's gate and its worth in time. The low end stays (QUEST-28's paying kills, a quest 6 under him left);
- no dungeon quest (but JOURNEY-01's pickups), repeatable or class-restricted quest he cannot take;
- a zone left only when the next pays 25% more an hour (JOURNEY-12).

**The rules on top** (11-29):
- QUEST-02: elite and group quests are planned (a mob of it elite, or every dropper of its item), priced on his own elite kills at that gap; until they are measured an elite's kill takes three of his kills' time and pays as a normal kill. The journey for two plans them too (11-29: "yes"), priced on the pair's grouped elite kills (QUEST-13g, else alone); for two the fights may be as hard as the higher one's level (or the lower one's level and cap), the quests never above the higher one's level.
- QUEST-03: a quest's gold (what a turn-in of it paid on any character, else the middle of 3 or more turn-ins at its level) counts as the minutes of farming it saves him at his best measured Make Money spot (Farming's spots of 10 minutes or more), turned into experience at what his kills at his level pay a second (ours); with no spot measured it counts nothing. A quest is taken only in its best-level window: at a level where it pays at least 90% (ours) of its best over the levels until it is outgrown; only his measured numbers change with the level (a gap's kill time and experience, a kill that stops paying), so nothing is put off on a guess.
- QUEST-12c: while he is rested, a quest's kills count their rested share (his rested kills' own share over their plain experience, 5 kills at least; none measured, none counted), never past his pool, in the quests' rates and the plan's levels.
- QUEST-14, 14a: a quest needing a profession he has at its rank is always taken (no rate floor, under the 5-level line too), never over his level; a specialization is skipped "a specialization (Engineering): your choice". QUEST-14b (reputation for a recipe) is not built.
- QUEST-17 (Auto only, 11-29; no Story/Speed switch): a step of a zone's story (QuestieDB's chains to their finale) is always taken while no character has finished its finale (the account's ledger, QUEST-17c) and he has not outgrown the finale (his level within its full-experience window, QUEST-17e/17f: the widest gap his turn-ins paid 95% at, two a gap, 0 before any); Forever's new quest none of his characters finished is always taken while inside that window and its kills pay (QUEST-17g). The finale guard (QUEST-17b): in a visit that turns a finale in, side quests are held back, the least a minute first, while his level at the finale would be past its window: "would outgrow The Defias Brotherhood (level 22) before it". Not built: 17d's switch (dropped), 17h's "New in Forever" map row, 17i's sharing between PCs.
- QUEST-27, JOURNEY-01a: an objective whose spawns spread wide (80% of them more than 400 yd from their middle) is no stop: its work counts with no detour; its step goes where most of it spawns, after the visit's first stay on its map after the pickup (never on that map: where its turn-in is), and its turn-in after it.
- QUEST-28 (the low end, kept with the fight cap): a quest whose kills pay him nothing (a mob's lowest level more than 5 under him, unless his kills at that level and gap paid) is never planned, a story step, a new quest or a dungeon's too; a profession quest apart. His log's such quests are listed in `skipped`.
- JOURNEY-01: the dungeon that fits the plan's levels (his side's, its range over them, his continent first, then the most quests he can carry into it on the way): its pickups open now from a giver on a map the plan visits (into that visit, never a trip of its own), the earlier step each other one waits on (on such a map, or a step the plan does; its pickup right after that step's turn-in). No run step and no turn-ins after it in the solo journey (11-29); the journey's `dungeon` says which, how many it carries and how many it picks up. Each visit starts with its travel step.
- JOURNEY-13: a flight's price (the flight master's, else the copper a second of those priced) and a teleport's rune count as seconds at his farming gold an hour (none measured: nothing); a mage's (or druid's) teleport he knows is a leg when it saves 10 minutes (the Settings page's minimum is JOURNEY-09's, not built).
- Nothing sends him to a town: there is no return to a city at a level (QUEST-26's), no "Done questing" or "Done for the night" (dropped 11-29). A city is a stop only for a quest's own giver or finisher or a dungeon's entrance there.

**Measured:** the compile's own seconds go into the app's `took`, so the next Sync waits as long as it needs.

**Tests:** squire/tests/test_journey_compiler.py, test_journey_rules.py (the rules of 11-29, on his PC's real data), test_leveling.py, test_leveling_journey.py (the game side, the fight cap, the ready note).
