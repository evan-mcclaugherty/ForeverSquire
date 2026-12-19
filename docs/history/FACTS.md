# FACTS: what ArthasForever2 knows, and how it keeps it

Build step A, part 3 (after RULES.md and QUIRKS.md). Written 2026-11-16.
The facts layer is the only planning code that reads the game. Rules, the planner, the errands and the
views read facts, never the game. Every reader applies the quirks in QUIRKS.md.

## Principles

1. **One store, one reader per kind of fact.** The bank has one reader, the bags have one reader, and so on.
2. **Every fact says when and from where:** `at` (the time it was read) and `src`. A live read beats a
   shared one (another player through the server), and a shared one beats the guide data. An imported
   one (from the old addon) counts as live from its `at`.
3. **Never read is nil, not empty** (Q-BANK-08). The planner treats unknown as unknown: it asks for a
   visit, and it never buys on a guess (Q-BANK-09).
4. **Versioned.** Every write that changes a value bumps the store's `rev` and that kind's counter.
   The plan is rebuilt when `rev` moves, one slice a frame, never in combat.
5. **The planner sees a frozen copy.** Rules cannot write facts or call the game. So a test with the
   same facts gets the same plan (what broke on the gloves).
6. **A small saved file.** The budget is 2 MB; the old addon saved 11.3 MB. Big read-only data lives in
   data files the desktop writes, and logs are capped.
7. **Snapshots and replay.** A snapshot holds the facts the plan read (and only those, reference data
   included), the plan's decisions and the addon version. One is taken on `/af snap`, on every executor
   give-up, and when "Ready to leave" is pressed. The last 3 are kept. `python replay.py` runs the
   planner on one offline, so a bad plan from his game becomes a test.
8. **First looks settle quirks.** For each Unsure quirk, the first time the game shows what it does, the
   answer goes in `observed` (postage by attachment count, CraftRecipe with a count, where a bought
   commodity lands). He never tests by hand.

## Keys

- **Character:** "First Last-Realm", e.g. "Corwin Bumblewit-CAMWOW US2 Realm 3 PvE" (Forever names are first
  plus last, Q-UNSURE-15).
- **Market:** "US:Realm:Faction".
- **Item:** the id for anything that stacks; "id:bonus" for gear rolls (Q-ITEM-04). The link is kept for
  display and Pawn.
- **Place:** map id, x and y, plus world x and y for distances.

## Saved variables

- `ArthasForever2DB`, account-wide: the store below, and `snaps`, the last 3 snapshots. There are no
  per-character saved variables, so every character sees the others (mail sources, "Log into X").

## The store

### settings: his switches
- Per character:
  - Resting;
  - the leveler of each profession;
  - the cook and the fisherman;
  - First Aid on or off;
  - the Spec button (weapon style and stat weights).
- Account:
  - the upgrade minimum (50%);
  - the minimum listing (1s, tuned by the desktop, U8);
  - the companion's place and size.

### chars[character]
| Fact | Read from (event) | Notes |
|---|---|---|
| identity: class, race, faction, level, money | entering the world, PLAYER_LEVEL_UP, PLAYER_MONEY | |
| equipped: slot to item, durability | PLAYER_EQUIPMENT_CHANGED, UPDATE_INVENTORY_DURABILITY | |
| bags: each bag (size, family), each slot (item, count, bound) | BAG_UPDATE_DELAYED | keyring left out (Q-BAG-04); reagent bag by index (Q-UNSURE-16) |
| bank: the same, plus bank bag slots owned and the next one's price | bank events, only while open | nil until the first visit (Q-BANK-03, 04, 08) |
| mailbox: inbox mails (sender, items, COD, expiry) | MAIL_INBOX_UPDATE while open | |
| mailFlag: the game's new-mail flag and its latest senders (logged-in character) | login, UPDATE_PENDING_MAIL, the mailbox closing | false for 3 minutes after the inbox was seen with nothing to take (Q-MAIL-11) |
| in transit: items sent or bought, not yet in hand | the send, the win, the invoice | counted as held (Q-MAIL-21) |
| skills: professions (rank, max), Lockpicking, Poisons, riding | SKILL_LINES_CHANGED, profession windows | |
| recipes per profession: learned, colour bands, reagents, tools, station, product | profession window reads | learned also from NEW_RECIPE_LEARNED (Q-EVT-08) |
| class spells: known, and due (level, cost) | spellbook, TRAINER_SHOW | |
| pet (hunter): diet, training | pet events | |
| deadItems (account): dead weight he chose to leave alone, {[item] = at} (BANK-23a) | the bank popup's Leave it | never asked again; Undo removes it |
| flights: the flight paths this character knows, {known = {[node name] = true}} (OTHER-08) | TAXIMAP_OPENED (and 0.5 s later) | nil until its taxi map is first read: unknown, nothing said |
| field: poison on each hand, ammo, the first-fight flag, in town or not, the farm session | combat, zone and enchant events | |
| quests: item objectives (needed, held) | QUEST_LOG_UPDATE | |
| gearBought, skips (item to visits skipped), Merchant's Favor, crates | his presses, the crate window | skips feed the "a rule may be wrong" flag |

### account
- **house:** my listings (item, count, price, expiry); failed tries per item (give up after 3).
- **ledger:** every event (bought, sold, listed, expired, cancelled, mailed in or out, vendored, destroyed,
  crafted, looted, disenchanted), each with its cost basis. Events wait in the saved file until the
  desktop acks them, then the last 30 days stay. The full history lives on the desktop, and the per-item
  sums the planner needs come back in Data.lua: how fast it sells, failures, and the open flip basis.
- **scans:** my own auction scans, waiting for the desktop; dropped once it acks them (one scan per 15
  min, saved to disk).
- Usual prices are not saved here: Data.lua holds them.

### world: learned, account-wide, tagged by faction
- **vendors:** each NPC's place and items (price, limited stock), and who saw it (MERCHANT_SHOW).
- **trainers:** each NPC's place and lessons (cost, level, skill needed) (TRAINER_SHOW).
- **places:** mailboxes, banks, houses, repairers, forges and anvils, auctioneers; flight masters, known
  per character.
  At a trade camp (DATA-08b) a bank or mailbox also keeps `first` (first seen), `at` (last seen), `seen` (each
  sighting, one a half hour, the last 60) and `othersAt` (the newest shared sighting).
  A flight master's record (`place['flight']`) keeps `node`, its own path's name from a taxi read there (OTHER-08).
- **items:** what the game taught about an item:
  - a vendor refuses it;
  - house kind (commodity or not);
  - gear level;
  - bag size;
  - camp item, with its craft and skill;
  - disenchant results;
  - roll names;
  - crate ids and bundles.
- **farm:** kill, loot and gather records (mob, level, place, items), giving drop rates and "where I've
  been getting it"; 90 days kept.
- **observed:** the first looks (principle 8).

### logs, capped
- Executor give-ups and errors: the last 200.
- Slow frames: the last 100.
- The why-trace is not saved; it is rebuilt with the plan.

### Added in step C (the code is the reference: `Core/Store.lua` KINDS and the files named)
- **Per character:**
  - `where`: zone, subzone, map, town, capital, instance;
  - `training`: the last trainer list read;
  - `trainRecord`: class, pet and riding kept apart (Rules/Train.lua);
  - `visit`: this vendor or mailbox visit's clicks;
  - `houseVisit`: what the house passed this visit;
  - `pawn`: whether Pawn is loaded, the spec, the scale;
  - `proficiency`: the weapon skills known.
- **Account:**
  - `sells[item]`: the live vendors of an item;
  - `vendorsIn[zone]`: the live vendors in a zone;
  - `houseCheck[market|item]`: the house's own check;
  - `houseRecord[market|item]`: unsold returns, lost deposits;
  - `score[char|item]`: {value, scale, off, offScale, total, offTotal}, written by Game/Pawn.lua;
  - `stats[item]`: for the no-Pawn score.
- **More fields on existing kinds:**
  - `iteminfo.spell`: the use spell's name;
  - `item.wellFed`, `item.bundles` ({qty, name, item}), `item.refuse`;
  - `vendor.items[k].lotPrice`;
  - `pet.family`.

### Added in step E
- **Account:**
  - `houseReset[market|item]`: a reset found in the feed or a scan, {at, usual, wall, qty, usualQty, src},
    read for 6 h by `ctx:houseReset` (AH-18; found by Game/Scan.lua, declared in Rules/House.lua);
  - `rollName[roll id]`: a roll's name, learned from scans (AH-17);
  - `place` gains `flight` (live, with the npc, DATA-06) and `stable` (Game/Find.lua);
  - facts with src `shared`: other players' places from the feed's `shared` section (DATA-14). One's
    own record always wins; theirs count only where none of ours is within 30 yd.
- **References:** `rolls.byId` and `rolls.premium` (built from the prices, AH-17); the guide's
  `places.inn`, `places.stable`, vendor `kinds`, and weapon trainers (`{"weapon"}`).
- **Saved, not facts:** `db.scans` holds up to 2 scans per market for the desktop (about 4.5 MB each,
  over the 2 MB budget by design; older than 7 days dropped).
- **Check scans (DATA-02a):** each house visit's item searches, one partial scan (`checks = true`) in `db.scans`, up to 20 per market apart from the full scans; written when the house closes or at a reload.

## Reference data: read-only files, never saved

- **Data.lua:** the desktop's feed (usual prices per market, shared vendors and trainers, the ledger sums).
- **GuideData.lua:** pfQuest and VMaNGOS (NPCs, vendors, trainers, places, lessons, bags, pet food).
- **FarmData.lua:** drop chances.
- **NodeData.lua (new):** for the pace's reach (PROF-04a), SKILL-11 and fishing:
  - gathering nodes by zone, with the skill each needs;
  - zone level bands;
  - fishing skill by zone;
  - lockpicking places.
- **Tables in code:**
  - the legacy line;
  - the crate table;
  - riding prices;
  - bank slot prices.
- **Import.lua (new, written once):** the old addon's data, below.

## Carried over from the old addon

Round 2 decided: prices, vendor and trainer captures, recipes read, and the ledger.
- **The old files on his PC (11-16):**
  - ArthasForever.lua, 9.9 MB;
  - ArthasForeverCraft.lua, 1.4 MB.
- **How:** the desktop app already reads saved files (forever/savedvars.py). It converts them once into
  Import.lua, read-only, inside ArthasForever2. Live reads replace imported facts as they come.
- **His partner's PC:** her desktop app does the same from her files at the release (step G).

| Old key | Size | Goes to |
|---|---|---|
| prices | 4.2 MB | Import.lua, only items the feed lacks (the feed already has the rest) |
| ledger | 2.7 MB | already on the desktop (acked to event 16,520); Import.lua gets the per-item sums and open flip basis |
| vendors | 0.76 MB | world.vendors |
| trainers, savings.classSkills | 0.45 + 0.08 MB | world.trainers and class lessons |
| Craft known, bands | 1.2 MB | chars[].recipes |
| farm | 0.31 MB | world.farm |
| chars: bags, bank, equipped | 0.04 MB | seeds; the bank keeps its old `at` until the next visit |
| places, flights, auctioneers | small | world.places |
| noVendor, deSeen, campReq, campItem, houseKind, gearLevels, bagSizes, rollNames, crateIds, crateBundles | small | world.items |
| specs, settings.minUpgrade, gearBought, transit, goldTransit, own | small | settings and chars (the Wallet characters come in as Resting) |

**Not carried:**
- Re-learned or rebuilt:
  - resets (0.56 MB, re-learned from scans);
  - sellChecks (per visit);
  - the Craft plan and houseMissed (the planner rebuilds them).
- For retired rules (see RULES.md, Retired):
  - learning (the events engine);
  - the rest of savings;
  - events;
  - holds;
  - positions;
  - keep and neverSell;
  - parked;
  - the poison picker.
- Logs: mailSeen, bankAudit, clientCheck, slowLog, roomLog.
- ArthasForeverScans: the old addon sends its waiting scans before the switch.

## Done when

- Every rule in RULES.md names the facts it reads, and each one is in this file.
- The importer runs on his saved files, and every table above lands with a count.
- A snapshot taken in the game replays in the Python tests to the same plan.
