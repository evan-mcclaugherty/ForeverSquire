# Background work: what the rebuild keeps, changes or drops

Inventory of everything in ArthasForever2 that runs by itself while he plays (11-28). Today that is about 40 timers and
17 every-frame handlers. In the new build, everything runs through the one shared scheduler with a time budget each
frame, and a module only wakes for its own inputs.

## Drop: probes and experiments, nothing uses them

Already done in ArthasForever2 on 11-28 (0.7.318): the proc tester's triggers, the vignette sampler, the minimap probe in Send debug and the quest area probe were removed, and the stutter finder is off unless `/af slow on` starts it. The old router and the mode checks still run there, because current features depend on them.

| What | Where today | How often | Why it goes |
|---|---|---|---|
| Weapon proc tester (GEAR-13c/13d) | Game/Value.lua: P.readFight, P.meterProcs, the combat-log counter | After every fight; the combat-log part is forbidden on Forever (dead code) | Gear is weighed by OneForAll; proc rates were an experiment |
| Vignette sampler (FARM-39) | Game/Debug.lua: D.sampleVignettes | Every 3 s | A probe to learn whether Forever's nodes show as vignettes |
| Stutter instrumentation (OTHER-14) | Game/Readouts.lua: wraps ~45 functions plus a per-frame watcher | Every call, every frame | Replaced by per-module time and memory limits in the tests, plus a sampler switched on only for debugging |
| Old quest router | Game/QuestRoute.lua: R.compute on quest log updates, R.backTick, R.weighMaps | Every log update, every 3 s, on map change | Replaced by the compiled journey |
| Level plan off-plan check, pit stop sampler, Crafting Mode done check, party dungeon picker | LevelPlan.offTick, PitStop.tick, CraftMode.doneCheck, PartyDungeon.pick | 60 s, 60 s, 30 s, 10 s | Become parts of the modes, and wake on events |
| Minimap probe (FARM-41), quest area probe (OTHER-14p/q) | Hud.probeTest, Game/AreaProbe.lua | On Send debug | Probes; the Quests module reads the game's areas itself |
| Fishing tournament chat line (SKILL-08) | Readers.tourneyNote | Every 60 s | Becomes a Calendar module event |

## Keep the job, stop the polling: event-driven, or only while it matters

| What | Today | New build |
|---|---|---|
| Action-in-flight poll, action executor | 0.1 s and 0.25 s, always | Only while an action is in flight |
| House tick, house scan tick, scan bar | 0.25 s, 1 s, 0.5 s, always | Only while the auction house is open |
| Nameplate heights (Plates), beacon | 0.1 s each | Nameplate events, and only while a marker is shown |
| Partner follow, party look | 1 s, 60 s | Only in Party mode |
| "Not here" absence check | 1 s | On nameplate and target events |
| Position read | 2 s | On zone events, and while he moves |
| Food, drink and away reads; sleep; fishing check | 1 s, 5 s, 1 s | UNIT_AURA and spell events; fishing only while fishing |
| Plan scheduler (Sched.step every frame, 1 s ticker) | Always | Gone: the Director answers when a module raises a need |
| Gear work queue (Value.work every frame) | Always | Gear module tasks on the shared scheduler, after gear changes |
| Companion, window, HUD ticks; HUD north line | 0.5 s each; every frame | Redraw on change, only while shown |
| Map route, arrow, compass, minimap trail, quest dots, spots | 0.25 s; every frame | Only while shown and something moved |

## Keep: light, and needed

| What | Today | Why it stays |
|---|---|---|
| Fight and kill measurements (Pace) | Per fight | The journey compiler's kill times and XP per kill come from these |
| Played time, rested, level bars | 10 s, 1 s | Plans and the desktop app read them; rested becomes event-driven |
| PC summary for the other PC (QUEST-17i) | 15 min | Also written at logout |
| Summary and rested kept for the desktop app | 60 s | Written at logout and zone change |
| Farm session heartbeat | 30 s | Only while Farming mode runs |
| Hooks: merchant buy, mail take, taxi taken, item click | On those actions | Cheap; each moves into its module (Bags, Mail, Travel) |
