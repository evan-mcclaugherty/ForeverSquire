# Saved data: what the new addon carries over, reads again, or drops

Inventory of ArthasForever2DB as saved on 11-28 (14 MB on disk, measured with the scratchpad script saved_inventory.py). Sizes are approximate.

Built 11-28 (step 2): `forever/squire_convert.py`, run by hand with `python squire/convert.py`. On his file it takes 14.6 MB down to 1.7 MB, in buckets for 23 modules; `squire/tests/test_app_link.py` converts the real file and has the addon take it.

How the move works: the new addon has its own saved file and never reads ArthasForever2DB in game. The desktop app already parses ArthasForever2.lua, so a one-time converter there writes the carried-over parts into the new addon's first-login import. The converter is tested on his real file before the switch. Vendors, trainers, flight masters and places are also on the server already, so nothing learned is lost even if a part is dropped by mistake.

In the new addon each module owns its own section of the saved file, with its own version number and a size limit its tests enforce. A Send debug report is kept only until the desktop app has picked it up.

## The auction house history stays whole

Every buying and selling decision rests on this, and none of it is in the addon's saved file. It is in the desktop app's database (forever.sqlite3, 3.2 GB, counted on a copy on 11-28):

| What | Rows | Span |
|---|---|---|
| Full house scans | 231 | 11-06 to 11-27 (21 days) |
| Listings seen in those scans | 11.6 million | the same |
| Price points per item per scan | 1.39 million | the same |
| Sales detected between scans (the sales proof: 10 sales on 3 days) | 469,000 | 11-06 to 11-27 |
| Price feed rows the addon reads (usual, low, trend, sales a week) | 47,500 | rebuilt each sync |
| Gold ledger (sales, buys, mail, from the addon) | 17,000 | |
| Vendors and their items; trainers | 264 and 3,398; 114 | 11-04 to 11-20 |

The switch does not touch it. The new addon reads the same price feed, and its Auction module sends full scans in the same shape, so the history keeps growing with no gap. The addon's own house reads (listing results, search answers, usual prices) are carried over too; see the Auction row below.

## Where the 14 MB goes today

| Part | Size | What it is |
|---|---|---|
| debug | 5.4 MB | The last Send debug report, kept inside the saved file |
| facts: iteminfo, stats, item | 2.7 MB | Copies of the client's item info and item stats (4,800 items) |
| facts: score | 1.2 MB | Computed gear scores (7,700) |
| facts: recipes | 1.1 MB | Every recipe of 5 characters with its full reagent lists |
| logs | 1.2 MB | Capped read-out logs; the farm log alone is 0.76 MB |
| facts: vendor, trainer, sells | 0.9 MB | Vendors and trainers he met, with what they sell or teach |
| facts: houseReset, houseCheck, houseRecord | 0.6 MB | The house's price reads and how his listings ended |
| pace | 0.28 MB | Fights, kills, deaths, quests and played time, per character |
| everything else | about 0.6 MB | 90 small parts |

After the move: about 2 MB carried over, and the new file stays small because caches and read-outs are not saved.

## Carry over: only the game showed us these, or he chose them

| Part | Size | Why the new addon needs it | New owner |
|---|---|---|---|
| pace (fights, deaths, quests, played) | 277 KB | His real kill times and XP a kill; the journey compiler is calibrated on them | Pace |
| walks (measured walking times between points) | 4 KB | Real walking times instead of straight lines | Travel |
| questsDone | 19 KB | Each character's finished quests, for the PC compiler while they are logged out (the game gives it again at login) | Quests |
| facts: vendor, sells, vendorsIn | 495 KB | Forever's vendors as met live, with prices and lots | World data plug |
| facts: trainer, training, trainerReads | 445 KB | Forever's trainers and what each teaches (Forever changed trainer lists) | World data plug, class modules |
| facts: place (flight masters, mailboxes, banks, houses) | 12 KB | Where things stand, met live | World data plug |
| facts: trainRecord, flights, flightCosts | 14 KB | Flight paths each character knows and what each flight cost; the class training record (a pet trainer may not touch it) | Travel, class modules |
| facts: favorCost, favor | 17 KB | Merchant's Favor prices and each character's Favor | Merchant's Favor (its own module: crates, Favor, Favor recipes, turn-ins at Three Corners) |
| facts: houseRecord, houseCheck, houseReset, giveup log | 600 KB | The addon's own house reads: how his listings ended, the house's answers to searches, usual prices, the 3-strikes give-up count | Auction |
| ledger log | 77 KB | Gold in and out; the measured gold an hour comes from it | Gold |
| facts: skillUps, bands | 11 KB | Measured skill-ups a colour, and each profession's colour bands | Profession modules |
| facts: recipes, slimmed | ~50 KB (from 1.1 MB) | Which recipes each character knows; reagents come from data/recipes.json (the converter's test checks nothing Forever-only is lost) | Profession modules |
| facts: bags, bank, equipped, mailbox, transit, spells, skills, identity, where, proficiency, gearSpec, quests | ~130 KB | Each character's last read, so a character can plan for one who is logged out (mail, crafting for others, bank errands) | Characters |
| facts: holdBin, deadItems, gearBought, planBuys, booksDone, campItems | ~6 KB | His choices and the addon's promises: never sell, never ask again, never buy twice | Bags, Gear |
| facts: notHere, notOffered, questLater, npcSeen | ~53 KB | Givers he marked not here, quests not offered, his Later picks, nameplates seen | Quests |
| facts: rollName, deSeen, comprehendRefused, trainerRefused, houseQuirks, studySpots, portalLessons, hearthBind, dungeonWalk, dungeonRuns, levelPlanLog, paceShared | ~8 KB | Small things the game taught (roll names, disenchant results, refusals, boss order, real minutes a level) | Each in its module |
| enchantAsk | 14 KB | Enchants people asked for in trade chat (demand) | Enchanting |
| facts: flipStock | 0.4 KB | The banker's flip stock, while flips continue | Banker |
| summary, rested, restedRates, restedMax | 2 KB | The PC summary, and rested XP of logged-out characters | Characters |
| shareId, settings, hud | 3 KB | The sharing identity; settings that still mean something in the new build (each one mapped by hand, the rest dropped) | Settings |

## Read again from the game or the data, never carried

| Part | Size | Why it can go |
|---|---|---|
| facts: iteminfo, stats, item | 2.7 MB | The client answers again; Forever's items come from the item data plug. Only the learned flags in item (a vendor refuses it, bag size) are carried |
| scans | small | The hand-off queue to the desktop app; the new addon has its own |
| questWatch, hearthBest, calendar, finders, gearWeights | ~3 KB | Read from the game at login or on its events |

## Drop: computed results, plans, read-outs and bookkeeping

| Part | Size | Why |
|---|---|---|
| debug | 5.4 MB | A debug report stays only until the desktop app has it |
| facts: score | 1.2 MB | Computed again by the Gear module |
| farm log and read-out logs (trips, house, said, slow, npcTalk, route, finds, addonsAtLogin, addonsOff, blocked) | 1.1 MB | Read-outs for finding AF2 bugs; the farm rates worth keeping are measured again in the farming method modules |
| facts: questRoute, questNext, levelPlan, questTrip, pitStop, partnerPlan | ~60 KB | Plans; the journey is compiled again on the PC |
| facts: gearCands, pantry, saleIncome, kitPending, campFill, recentBuys, mailFlag, visit, houseVisit, farmPick, farmSession, conjured, study, flightTo, trainTold, dungeonPrep, dungeonGo, dungeonHere, dungeonTrip, partner | ~25 KB | Runtime state of AF2's planner |
| facts: questNote | 19 KB | Already sent to the server; only unsent notes are carried |
| facts: procSeen | 0.3 KB | The proc tester was retired on 11-28 |
| houseMailSeen | 85 KB | Bookkeeping so each house mail is counted once; the new Mail module starts fresh |
| visits, keep, readouts, observed, imported, circuits, kindRev, rev, schema, loads, loaded, snaps, scanState, guideTownNames, dungeonReadySaid, farmLast, farmNoAuto, spotsChecked, flipSeen | ~25 KB | AF2's reload state, said-once flags, caches and the old-addon import record |

## Other addons' saved data the new addon reads (never writes)

| Saved file | Size | What we read |
|---|---|---|
| ShortestPathForever | 796 KB | The flight points each character knows (ShortestPathForeverCharDB.taxi) |
| ForeverDungeonJournal | 384 KB | Dungeon journal data (the Dungeons plug) |
| ForeverFishing, ForeverCore | 26 KB | Only if the Fishing module needs them; not decided |
