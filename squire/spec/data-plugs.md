# ForeverSquire data plugs (build step 3)

A data plug answers every question about one kind of data, from one source, so a source can be swapped by writing one new plug with the same asks. This page starts with an audit of where the data comes from today (11-28), because the plugs are only as current as their data. He asked: "i want to make sure that we are getting the newest data everytime one of those addons updates."

## Where the data comes from today

| Source | Installed | What is built from it | When it is built again | Found 11-28 |
|---|---|---|---|---|
| QuestieDB | 1.1.7 | QuestieData.lua (1.8 MB): NPCs, quests, mobs, objects, items | at an install on his PC, when its version or files change | current |
| ForeverDungeonJournal | 2.1.8 | DungeonData.lua | the same, and after a new QuestieDB | current |
| GatherMate2_Data | v2026-11-21 | GatherData.lua | the same | **a new version was skipped in silence once GatherMate2 itself was removed; fixed 11-28 (the node names come from the kept copy)** |
| WhatsTraining | 11.4.11 | TrainingData.lua | the same | current |
| Shortest Path Forever | 1.50.1 | TaxiData.lua | the same | built again 11-28 |
| OneForAll | 6.3.0 | nothing built; gear weights, library books and the dungeon list are read in the game | always current in the game | its Data folder holds much more Forever data, unused (below) |
| SeeMeta's Forever profession pages | n/a | Recipes.lua (2,100 recipes) | only when the pages are saved by hand | **a month old (captured 10-29)** |
| pfQuest, VMaNGOS (Classic dumps) | fixed | FarmData, GuideData, SkinData, NoDisenchant, Items, NodeData, FarmLoops | never | Classic, not Forever; QuestieDB wins where both speak |
| Wowhead's experience-food list | fixed | XpFood.lua | by hand (he pasted it 11-17) | fixed |
| RareScanner, Leatrix_Maps, LFGForever, ForeverCore | n/a | nothing | n/a | not data sources |
| ForeverFishing | 0.9.264 | nothing, and it cannot be one | n/a | its files say "All Rights Reserved. Unauthorized redistribution or modification is prohibited"; our app hands its data files to Lenna and invited friends |

**The gap:** everything is built again only when an install runs on his PC, and Lenna's data changes only with an app release.

## How ForeverSquire keeps the data current on each PC

1. Each pass, the app looks at every source addon's version, file sizes and file times, which is cheap. Only when those move does it take the fingerprint of the files the build reads.
2. A changed source is built again on that PC and written into ForeverSquire's Data folder in the game. It loads at the next reload, and the app's window says what was built.
3. A source is built only when its version is newer than the one the data came from. An older copy on Lenna's PC never replaces newer data that came with the app from his.
4. Every data file names its source, version and fingerprint in its first line. Each plug reports it in Send debug, and the app lists them all.
5. The builders move into the app, so they run on Lenna's PC too. A source missing from a PC leaves the data that came with the app.

## OneForAll as a source (GPL-3, as QuestieDB is)

Its Data folder is Forever's own. It is generated from the Forever client's tables (through wago.tools exports) and QuestieDB, and it is updated often: 6.3.0 is from 11-27.

wago.tools itself refused an automated fetch (HTTP 403, 11-28), so the app does not fetch from it; OneForAll carries what we need.

Each plug takes what it needs when it is built, not all at once.

| OneForAll file | What it holds | Plug |
|---|---|---|
| Data/Professions/*.lua | every recipe from the Forever client (build 1.60.1.70205): skill to learn and its yellow, green and grey levels, reagents, recipe item, Merchant's Favor and Camping recipes, side; checked daily against wowtbc.gg's Forever data | Recipe data, in place of the hand-saved SeeMeta pages |
| ProfessionTools, ProfessionFees, ProfessionTrainers, VendorReagents, ReagentSources | the tools a recipe needs, trainer fees, where reagents are sold or drop | Recipe data, World |
| TrainerSpells | class trainer spells | Trainer data, beside WhatsTraining |
| ClassQuests | class quest milestones | Quest data |
| DungeonQuestChains, DungeonKeys, RaidAttunements, BossInfo, DungeonEncounters, DungeonDropChance | chains, keys, attunements, bosses, drops | Dungeon data |
| HunterPets, HunterPetTames, HunterPetSpells | pets, where to tame them, pet skills | the Hunter class module |
| GearWeights, BisLists, Armory, ItemSets, BoeItems | stat weights and best-in-slot lists | Gear weights |
| FlightPaths | flight paths | Route data |
| QuestPins, QuestDrops, QuestRewards | quest spots, drops, rewards | Quest data, as a check against QuestieDB |
| GatheringGuide, MapOverlays | gathering guidance, map overlays | Gather data |

## The plugs

| Plug | Source | Asks |
|---|---|---|
| Quest data | QuestieDB, plus OneForAll's class quests | quest(id), giversOn(map), objectiveSpots(quest), startsFrom(item), offeredTo(character) |
| Dungeon data | ForeverDungeonJournal, plus OneForAll | dungeon(name), questsOf(dungeon), entrance(dungeon) |
| Prices | the app's feed from our own scans | price(item), salesProof(item), dips(share, cls) |
| Route data | Shortest Path Forever | the flight network, teleports |
| Gather data | GatherMate2_Data | spots(map, kind) |
| Trainer data | WhatsTraining, plus OneForAll | lessons(class, level) |
| Gear weights | OneForAll, in the game | weights(class, spec) |
| Item data | QuestieDB items and the game | item(id) |
| Recipe data | OneForAll's recipes from the Forever client | recipes(profession), recipe(id) |
| World | vendors, trainers and places met live, QuestieDB's NPCs, the guide | npc, sells, vendorsOf, vendorPrice, priceAt, rate, places, spots, met, campToday, kind, bags, foodSold, petFood, trainersOf, lessons, find |
| Drops | VMaNGOS loot tables and QuestieDB's drops | droppers(item) |

Every plug has the same contract: its asks, the source stamp of its data, an answer of `nil` (never an error) for what its data lacks, and a test on the real data file.

## Order within step 3

1. The app's sources job: detect, build, write, stamp. It starts with today's five sources and the GatherMate2 fix.
2. The plug contract and its test.
3. The plugs, one by one, from the sources above.

**Decided 11-28:**
- OneForAll is a source, starting with recipes ("1. yes").
- The automatic rebuild is for ForeverSquire only, not ArthasForever2 ("no that will soon be obsolete").
- GatherMate2 itself is not needed. All 29,234 spots had known node kinds on 11-28, and the build warns by name if GatherMate2_Data ever uses a kind our kept names lack.

**Built 11-28:**
- `forever/squire_sources.py`: the sources job, with its rules, run at every app pass once ForeverSquire is installed.
- `squire/build_data.py`: builds the copy the app carries.
- The first source, OneForAll's recipes: 2,177 recipes, 842 KB, in 0.4 s.
- The first plug, `Plugs/RecipeData.lua`, with asks `stamp`, `professions`, `recipes (prof)`, `recipe (spell)`, `madeBy (item)`, `taughtBy (recipe item)` and `bossDrops (npc)`.
- Tests: `squire/tests/test_sources.py`. A plug's data loads only in that plug's tests (`Squire(plugs=[...])`), so every other test stays fast.

**Built 11-28, second part (after "yes move on"):**
- The five sources of today are in the sources job, written into ForeverSquire's Data in 3 s:
  - QuestieDB → QuestieData.lua (1.8 MB)
  - ForeverDungeonJournal → DungeonData.lua, which is built again whenever the quest data it reads changes
  - GatherMate2_Data → GatherData.lua
  - WhatsTraining → TrainingData.lua
  - Shortest Path → TaxiData.lua
- How the five are wrapped:
  - Each runs its `build_*.py` with the output pointed into a scratch file.
  - The game reads every data file's stamp from its last line (`FS.dataStamps[file]`), and each plug's `stamp` ask returns it.
  - The app carries the builders and the kept GatherMate2 names. Its `--check` fails when they are missing.
- Their plugs:
  - **Quest data** (`Plugs/QuestieData.lua`, ported from ArthasForever2's Core/QuestData.lua): `quest`, `npc`, `mob`, `object`, `item`, `zone`, `spots`, `droppers`, `offeredTo (quest, who)`, `fits`, `isNew`, `isEvent`, `elite`, `startsFrom (item)`, `classQuests`, `giversOn (map)`, `dungeonOf`, `stories`, `storiesOf`, `mailboxes`.
  - **Dungeon data:** `names`, `dungeon`, `byInstance`, `chain`, `start`, `questsOf`, `entrance`.
  - **Gather data:** `spots (kind, map)`, `maps (kind)`.
  - **Trainer data:** `classes`, `lesson (class, spell)`, `upTo (class, level, side)`.
  - **Route data:** `node`, `nodes`, `paths`, `teleport`.
- Tests:
  - `squire/tests/test_plugs.py` holds the contract for every plug (the stamp names the source; nothing, never an error, for what the data lacks) and checks each on the real data. Ira's Dagger starts 96137 and drops from the Lost Stalker, with 8 spawn spots.
  - A freshness test fails when the carried data is behind his installed addons.
  - Every ForeverSquire test: 99 in 2.7 s.

**Built 11-28, third part (after "continue"); step 3 is done:**
- **Gear weights** (`Plugs/GearWeights.lua`):
  - Source: OneForAll's Data/GearWeights.lua (Geared Forever's values), built by the sources job.
  - Read exactly as OneForAll's own GearValue.lua reads it: its `curveAt`; the raid profile at 60; the tree's curve below 60; the Leveling curve with no talents; Forever's single hit and crit rating.
  - Asks: `specs`, `weights (class, tree, level)`, `statKey`, `rating`.
- **Item data** (`Plugs/ItemList.lua`):
  - The game's own item info first, through the adapter's `itemInfo`, C_Item first (Q-ITEM-01).
  - Then the fixed VMaNGOS list (`Data/ItemList.lua`), then QuestieDB's name, then "item <id>".
  - An item not yet loaded is asked of the game. Only the items asked for are announced, as `Item data.loaded` (Q-ITEM-03).
- **Drops** (`Plugs/FarmData.lua`): pfQuest's Classic chances (`Data/FarmData.lua`, carried as is), else QuestieDB's droppers. Forever's own items (Ira's Dagger) come from QuestieDB.
- **World** (`Plugs/GuideData.lua`):
  - It takes ArthasForever2's World bucket (what his characters met) at its first start.
  - It answers met first, then QuestieDB, then the guide (`Data/GuideData.lua`).
  - Asks: `npc`, `sells`, `vendorsOf`, `places`; for the big window's Vendors page (squire/spec/bigwindow.md, UI-32)
    `met (kind)` (the vendors or trainers his characters met, where they met them) and `kind (k)` (the guide's vendors of a
    kind: food, ammo, poison, reagent, trade, fishing, weapon, armor, bag).
- **Prices** (`Plugs/PriceData.lua`):
  - The app writes `Data/PriceData.lua` on each PC (`forever/squire_prices.py`, at the end of every pass, while ForeverSquire is installed).
  - On his store: 32,623 items in 3.2 MB, from the 15 MB feed, in 1.4 s. Kept per item: usual price, 7-day low, last day, trend, listings, sellers, contributors, sales seen, level and quality.
  - Asks: `markets`, `price`, `salesProof` (sales seen, units, days with a sale, their median price, units a day: AH-59c), `dips (share, cls)` (the feed's dips at its newest scan, AH-58), `buyList`.
  - The adapter's `market()` keys it as the app does.
- All 11 plugs are in the contract test. ForeverSquire's tests: 104 in 3.1 s. The app's: 36 and 15, all passing.

## World, built 11-29 (DATA-06..09, 12, 19, and his vendor rate)

**What he meets is recorded where he meets it, and wins (DATA-06, DATA-09).**
- A vendor read (Vendor's `Vendor.read`): every item with its unit price (a lot's price counted per unit), its lot, limited stock and Favor-only items; whether the vendor repairs; where he stood; his side; who read it and at what rate.
- A trainer opened: its name and where it stands. Its list stays Training's and Professions' to keep (DATA-13).
- A flight master (with its own point on the flight map), a stable master, a mailbox, a bank and his own faction's auction house: one record a spot (25 yd, Q-MAP-10), with the NPC's id when an NPC opened it.
- A neutral house is never recorded (AH-63). It is recorded a beat after it opens, once Auction has said whose house it is.
- Everything is read once, when the window opens. Nothing is read every frame.
- What ArthasForever2 recorded was carried over once. If it arrives after something was met, the newest of each wins.

**Never recorded (DATA-07):** the placed vendors and stations (Reagent Bot, Repair Bot, Field Repair Bot 74A, Mana Well), and any NPC named like an item a recipe makes (Q-VEND-14). Old records with those names are forgotten at login.

**Mailboxes (DATA-08):**
- A mail window an NPC opens is never a mailbox (Q-MAIL-16: Marcy Baker's at Three Corners).
- `/fsnothere` forgets every mailbox, bank and house recorded within 25 yd of him.
- The spot is then kept as one that has none. QuestieDB's and the guide's places there are passed too, until he opens one of that kind there again.
- The command is `/fsnothere`, as `/fsparty` and `/fshud` are: `/fs` belongs to Debug.

**The trade camps (DATA-08b):**
- At Three Corners and Durotar Supply and Logistics, a bank or mailbox counts only on the day it was last seen, by his clock's day.
- Every sighting there is kept, one a half hour, the last 60, to learn the schedule.
- `campToday (kind)` answers whether the camp's bank (or mailbox) was seen today.
- **Not wired yet:** Merchant's Favor still sends him to Marcy Baker while the crates wait in the bank on a day no camp banker was seen (CRATE-16). Two lines in Services/Favor.lua do it; they wait for the Favor worker, because they change what test_favor expects.

**The guide and QuestieDB, his side only (DATA-09, 09a, 10, 19):**
- `vendorsOf (item)`: first the vendors he read whose own list has the item, then the guide's of his side and the neutral towns' he never read. A vendor he read is its own list: the guide adds nothing to it (09a).
- `places (kind)`:
  - Banks, houses, flight masters, repairers, innkeepers and stable masters are NPC ids: the ones he met first, then QuestieDB's NPCs with that service (Forever's own bankers and auctioneers, DATA-19), then the guide's.
  - His side's only. A house only of his own faction, never a neutral one (AH-63).
  - A repairer he read that does not repair is passed (09a). A camp's NPC counts only on its day.
- Mailboxes are spots (QUEST-05b):
  - his own first;
  - then QuestieDB's on the maps it has them for (two within 1.5% of a map are one; a capital's are its side's, else the side of the guide's nearest box);
  - then the guide's on the other maps;
  - none within 25 yd of his own.
- `spots (kind)`: the same places with their positions, and the banks and houses he recorded without an NPC. Travel's town test (CITY-05) uses them.
- `foodSold` counts only his side's vendors. A vendor he read counts by its own list.
- Find matches QuestieDB's titles too ("shaman trainer" finds Ingrid Dunwald), and "banker" and "auctioneer" are service words.
- `npc (id)`: where he met it (a vendor, a trainer, a place he opened), else QuestieDB's spot, else the guide's.

**DATA-11 is dropped** (11-29: "drop the per-zone correction of guide positions; QuestieDB's positions win"). Where QuestieDB knows an NPC, its spot is used (DATA-19), and the guide's spots are not corrected.

**Vendor prices: his own rate, measured (11-29: "a 5% discount at vendors from Forever's legacy points, soon 10%. Never assume the number: measure it"):**
- At each vendor read, his rate is his price divided by the guide's list price (VMaNGOS), the median over the vendor's items. Items under 1s are left out, because a copper of rounding is 5% of 20c.
- His rate is the median of his last 20 reads, one a vendor, kept per character.
- A vendor that sells anything at a reputation is a faction's vendor, and its reads are left out (its prices may carry that reputation's discount too).
- `vendorPrice (item)`:
  - First, the cheapest unlimited seller he read, at the price he read.
  - Else the guide's list price times his rate, only when a guide seller of his side stands on his continent (DATA-12).
  - It answers `{unit, lot, faction, rank, npc, from, base, rate}`. Before any read, the rate is nil and the list price is used as it is.
- A price read at a rate 1% or more from his rate today is scaled to today's rate, faction vendors' never. That covers another character's read, and reads made before the discount changed.
- `sells (npc)` gives the guide's items with that estimate (`estimated`). `priceAt (npc, item)` gives one vendor's price. `rate (key)` gives a character's rate.
- Send debug's World part says the rate as a discount ("5.0% ..."), with every read behind it.
- **Who reads prices without World:**
  - Every module that buys from a vendor asks World `vendorPrice`: Crafting routes, Enchanting, the Job board, Tailoring, the Tooltip, Fishing, Potions and Supplies.
  - Vendor buys at the live merchant's prices, which already are his price.
  - `sellPrice` reads are what a vendor pays him: worth, loot, deposits. The buying discount does not touch them.
  - The exception: Classes/Hunter.lua picks the cheapest pet food to buy by its `sellPrice`, not by World's `vendorPrice`.

**Left out:** sharing the camp sightings and the places with the other players (DATA-14, through the app). A guide vendor kind (`kind`) is the guide's list: a vendor he read is not re-sorted into kinds by its stock.

**Tests:** `squire/tests/test_world.py` (23).
