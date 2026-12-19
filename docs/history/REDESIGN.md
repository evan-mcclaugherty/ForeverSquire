# Arthas Forever: the redesign

Started 2026-11-15. The player: "it just seems like one bug squash is opening another... lets have a top down
approach of how this addon should be redesigned." This document is the agreed design. Nothing is rebuilt
until the open questions at the bottom are answered.

## Why the old one keeps breaking

1. **Each feature decides for itself.** Mail, vendor, sell page, bank, loot room, tooltip and To do each
   hold their own copy of "what happens to this item". The copies drift apart. Example, 11-15: the tooltip
   mailed spare gloves to Ashgrove, but the mailbox kept them, so To do had no step.
2. **Each goal reserves for itself.** Gear, training, savings, crafting, kits and crates each work out
   their own needs. Mail then shuttles things between them.
3. **Decisions live in the screens.** To do (4,259 lines) decides crates, kits and bank takes itself.
4. **Caches on caches.** Every consumer recomputes everything, so memos were added, and stale ones caused
   their own bugs.
5. **The planning code calls the game.** Rules read item info, Pawn and tooltips live, so the test mock
   cannot reproduce what the game decided (the gloves: the mock said keep, the game said mail).

## The shape

```
GAME EVENTS -> FACTS (one store, versioned; the only code that reads the game for planning)
            -> RULES (one file each; they only say WANTS, KEEPS, REMINDERS)
            -> PLANNER (the only code that decides: a pure function of the facts)
                 1. every held stack gets one fate: keep for X / wear / bank / mail to X / sell / vendor /
                    disenchant / open / destroy-if-room-needed
                 2. every unmet want gets its cheapest source: house, vendor, craft, gather, another character
                 3. what is left goes to money: flip, then craft, then farm
            -> ERRANDS (decisions as steps at places; one stop per place, nearest first)
            -> VIEWS read the plan (companion, tooltip, big window); EXECUTORS do one step per press
```

- **Only the planner decides.** Each rule lives in one file. The tooltip, the companion and `/af why`
  show the same sentence.
- **One priority order** for gold and materials:
  1. ready to fight;
  2. gear;
  3. class training;
  4. profession skill (a goal of its own, cheapest point first);
  5. Merchant's Favor;
  6. make money.
- **Mail is only transport.** "Another character holds it" is a source whose cost is the stamp and the
  wait. Each character is self-sufficient. Mail is used when it wins: gear for someone, a crafter's
  materials, disenchanting, and gold to whoever needs it.
- **Gear is just wants.** Spares need no rule: a stack no want claims is spare.
- **Selling is the default.** An unclaimed stack goes to its best value: house, vendor, disenchant or
  destroy.
- **One cache.** The plan is rebuilt when a fact's version changes, a slice a frame, never in combat.
- **Buttons stay.** The game needs a press for buying, posting, mailing, crafting and destroying.

## Decided (2026-11-15)

1. The priority order above. Yes.
2. Profession skill is a goal of its own. Yes.
3. **Make money: easiest first.** Flipping at the house is always first; then crafting from house
   materials to sell; then farming. "Go farm" is always available, even when it is not the most money.
4. Self-sufficient characters, with mail only when it wins. Gold may be mailed.
5. **No banker.** Whoever is playing flips.
6. One addon, plus a data addon.
7. **Fresh start.**
8. No gold history and no characters overview in the big window.
9. **Farming:**
   - drop rates are included (FarmData already has pfQuest/VMaNGOS chances, 2%+);
   - a clear "what we need to farm" list, separate from farming for money;
   - how farming ranks against flipping and crafting is still open (below).
10. The same engine for everyone (his partner's copy too).

**Big window:** Auction House (searchable usual prices; buy, sell and flip in one), Make Money, Vendors,
Settings. Gone: Positions, Savings, Details, Sell, Buy, Mail, Craft, Use, Professions, Materials.

**Companion (the main surface):**
- Leveling every skill: class, professions, cooking, first aid, fishing, lockpicking, poisons,
  pet training, riding. (Weapon skills dropped in round 8.)
- Reminders: equip, buy for later, save gold.
- Every city visit planned so he leaves up to date (supplies, buffs, camping, bag space).
- **Rows are a few words.** The what/why/how goes in a styled tooltip on hover, not in the row.

## Decided, round 2 (2026-11-15)

1. **Money lanes:** flip, then craft to sell, then farm. Each is ranked inside itself, and "Go farm" is
   always one button.
2. **Farm estimates** start from drop rates and are replaced by what he actually earns per spot.
   **Farming sessions:** a start/stop button times them. At stop it says the time, the loot value, the
   gold, and what was gathered for the plans.
3. **No shadow mode:** built fresh and switched over.
4. **The low-level game code is rewritten too, but its quirks are kept.** Every quirk in today's code
   comments and tests (dated "the player, ..." notes) goes into a quirks list, each with a test, before any
   executor is written. Every executor has one shape: check, one action per press, wait for the game's
   confirming event (with a timeout), retry a set number of times, then give up with a chat line.
5. Old data carried over: prices, vendor and trainer captures, recipes read, the ledger.
6. **Skills:** class training, all professions, cooking, first aid, fishing, lockpicking, poisons, pet
   training, riding. (Weapon skills dropped in round 8.)
7. **City visits keep him busy:**
   - one thing after another: the catch-up steps first;
   - then "Caught up" on the companion;
   - then get-ahead steps for as long as he wants (craft ahead, flip, stock materials, gear for later
     levels);
   - the "Ready to leave" check shows the state at any time, and the player decides when to leave.
8. **Never character leveling (quests, zones).** That is the player's. The addon makes the character the
   best version of its current level, with suggestions for that.

## Decided, round 3 (2026-11-15)

1. **Gold:** each character keeps its own. Gold is mailed only for a priority want it cannot afford
   (training, gear), from whoever has the most to spare.
2. **Getting ahead:** no cap, as long as expenses and savings (future wants of a higher priority) are
   never compromised. This replaces "gear 2 levels ahead".
3. **Best version of the level:** everything is in:
   - every slot and bags;
   - enchants (before an item binds, or on the enchanter's own gear);
   - stones, kits and spikes;
   - skills at the cap;
   - class and pet ranks;
   - consumables;
   - flight paths.
4. **Consumables to carry:**
   - one stack of food and one of drink;
   - 5 of the best healing potion;
   - 5 bandages;
   - 1 stack of buff food.

   When gold is short or needed higher up, gather, craft or farm them instead of buying.
5. **The farm timer** stops by itself (hearth, a city, logout), and he can stop it himself.
6. **The old addon is frozen as it is.** His PC switches first. His partner's copy gets the new one when it
   is fully built.

## Decided, round 4 (2026-11-15)

- **Camp items:** five each, in the bags of each character who can place them. A code comment saying
  "two" is stale.
- **Buff food is its own thing,** only for the buff: **one stack of buff food per character** (the player,
  2026-11-15). Healing between fights
  is plain "just health" food, or First Aid (bandages) for classes that cannot heal.
- **Rule review:** RULES-REVIEW.md lists the disagreements first, then the unclear ones; he writes his
  answer at the end of each line. City-visit areas first.
- **Folder:** the new addon is `ArthasForever2`. The old one stays installed, turned off, for rollback.

## Decided, round 5: the rules review (2026-11-15, his answers in RULES-REVIEW.md)

**Gear**
- Minimum upgrade to buy or craft: **50%**. A piece already in the bags is worn at any gain.
- Buy or craft only your own armor type; wear any held piece that scores better.

**Bags, supplies and kits**
- **Camp items:** five each in the bags of the character that can **craft** them (only a crafter can
  place them).
- **Flint and Tinder** lives in the bank. It is taken out to make campfires, and put back once the bags
  hold the camp count.
- **Supplies by class:**
  - health food for classes without a heal;
  - drink for mana users;
  - 5 bandages for classes without a heal;
  - everyone carries 5 of the best healing potion and 1 stack of buff food.
- Supplies are topped up in the city. No red line out in the world.
- **Ammo:** topped up whenever near a vendor that sells it. No "half" rule.

**Selling and keeping**
- Cheap items that came back unsold: vendor them if a vendor buys them; otherwise bank them until the
  deposit drops.
- **No destroying blue or better.**
- **Minimum listing: 1s**, adjusted over time as the economy grows (the desktop app tunes it).
- **"Never sell" (a permanent mark) is too dangerous.** The vendor and mail popups are only for looking
  and checking; a click there takes an item out for this visit.

**Repair, room and crates**
- **Repair:** whenever a repairer is close and any gear needs repair.
- **Room:** quest items, and items or objects that start a quest, always destroy the cheapest unclaimed
  stack so they can be picked up.
- **Crates:** no limit on how many. A crate is bought only together with what fills it, filled in one
  go; never an empty crate sitting around.
- **Merchant's Favor per crate** (from the web, until confirmed in game):

  | Tier | Level | White | Green |
  |---|---|---|---|
  | Apprentice | 10+ | 5 | 10 |
  | Journeyman | 10+ | 10 | 20 |
  | Expert | 20+ | 15 | 30 |
  | Artisan | 35+ | higher, unverified | higher, unverified |

**Professions**
- **No greens for skill in any craft,** unless one is needed to get another recipe ("greens just waste
  material").
- **One cook.** Every character knows Cooking (Forever cannot unlearn it), but one is chosen. The others'
  cooking is off, and cooking materials and recipe drops go to the cook.
- A profession (First Aid too) is leveled only on a character switched on for it.
- **Legacy points pace:** primary crafting professions at 150 by level 25, 225 by 45 and 300 by 60
  (his pace; the game's point is skill-only and once per account, see round 8). Gathering is not
  eligible.

**Bank, city and lists**
- **Bank:** expanded only when needed. Bigger bags always come before bank slots that cost 10g or more.
- **Leaving a city:** the bags hold only the field kit (fighting-ready supplies, buffs, camp items).
- **Rows:** a click never removes a row; a **completed step is removed**, not greyed.

**Other**
- **Riding:** 100g for apprentice at 40, 1000g for journeyman at 60. Mounts are free.
- **The Darkmoon Faire is left out of v2 entirely.**

## Decided, round 6: the money list (2026-11-15)

**Gold needed now stays as gold. Gold needed later works at the auction house until it is due.**

Each character, in this order when gold is short:
1. **Ready to fight:** repair, ammo, poisons, food and drink, bandages, potions, buff food, pet food.
2. **Class training due now:** spells, pet skills, riding at 40 (100g) and 60 (1000g).
3. **The money ball:** flips and crafting to sell. All gold not needed today lives here, savings
   included.
4. **Gear at your level:** 50%+ upgrades.
5. **Professions on the legacy pace.**
6. **Merchant's Favor:** crates bought already filled.
7. **Getting ahead:** paid from profits.

How it works:
- **Flips come before gear when gold is short,** fast sellers only. Gear may wait a city visit; the gold
  comes back bigger.
- **Savings (riding, next training) stay in flips until due within 2 levels,** then are held as gold.
- **Flip safety comes from rules, not a cap on total gold:**
  - only items the data shows sell fast;
  - no single item takes a big share of the ball;
  - never more than the market sells in a couple of days.

Professions:
- **One leveler per profession** (every profession), chosen by a switch.
- **The legacy pace applies to every character,** in each primary crafting profession it levels. The
  minimum line is 150 by 25, 225 by 45 and 300 by 60, smooth in between. Above it is getting ahead.

Keeping and Favor:
- **No permanent "never sell" mark.** A popup click skips an item for this visit. Skipping the same item
  three visits in a row makes the companion flag that a rule may be wrong.
- Merchant's Favor and gold buy different things, so no rule is needed there.

## Decided, round 7: screens and the field (2026-11-15)

1. **Out in the world** the companion shows only what can be acted on there:
   - poisons on the weapons (first fight, or entering a dungeon);
   - full bags (what the next loot click would destroy);
   - the farm session (timer and loot so far);
   - plan needs that can be gathered or killed nearby;
   - one line: "Next city: N things waiting".

   No trips and no red lines.
2. **At the auction house** one big button runs everything: checks, then sells (flip resales included),
   then buys (needs and flips). The flips are listed, and a click skips one this visit. The button buys
   them without confirming each one.
3. **Companion layout:**
   - today's size;
   - rows of a few words, about 10 showing, then scroll;
   - a header like "Stormwind · 7 left · Caught up ✓";
   - hovering a row shows What / Why / How / Where.
4. **Settings:**
   - the profession switches (one leveler each, the one cook);
   - a Resting switch for characters not being played (nothing planned for them, nothing mailed to them);
   - the 50% upgrade minimum.
5. **The big window** opens by itself only at the auction house. Anywhere else, from a minimap button or
   `/af`.

## Decided, round 8: skills and loose ends (2026-11-16)

1. **Profession pace:** decided, see the next section.
2. **Weapon skills are not tracked.** Learning a new weapon at a weapon master stays (SKILL-03).
   **Lockpicking** keeps up with its cap (5 x level), with his place list by skill (SKILL-11).
3. **Ammo at one stack:** the field row leads and the big button's border turns red, like the poison
   reminder. The only red out in the world.
4. **Repair "close":** the same town, or within 150 yd of a repairer.
5. **Wearing a better held piece:** any armor the class can wear, except cloth on a non-cloth class.
6. **Every row helps the character logged in.** "Log into X" only when this character needs something
   another holds. No lowest-level-first nudges: he plays whom he likes.
7. **One fisherman,** picked in Settings next to the cook. The tournament reminder is for the fisherman.
8. **Forever Together** stays its own addon, unchanged.
9. **Postage:** 30c for each attachment slot filled, one item or a stack alike.
10. **Bank growth:** the cheapest way per slot gained, a bigger bag or a new bank bag slot with a bag
    (slot prices 10s, 1g, 10g, 25g, 50g, 100g; 7th and 8th read at the banker). Only when needed.
11. **Another class's trainer refuses.**

## Decided: the profession pace (round 8, item 1, 2026-11-16)

He wanted one line for every profession, primary and secondary, but "asking for a resource lets say in
a lvl 40 zone when you are only 30 makes no sense". He left 1-4 to me ("what you believe will be the
best character leveling experience") and dropped the legacy tooltip.

**What the game does** (checked 11-16, warcraft.wiki.gg and wow.gg; he confirmed):
- Classes: a point at levels 25, 45 and 60, once per class: 3 x 9 classes = 27.
- Professions: a point at skill 150, 225 and 300 in each of the six crafts: 18. Skill alone, no
  character level, once per account (the first character to get there).
- Gathering, Cooking, First Aid and Fishing give none.

So 150 at 25 is his pace, not a game deadline.

**Decided:**
1. **One line on every character,** for every profession it is switched on for, crafts and secondaries
   alike: 150 at 25, 225 at 45, 300 at 60, straight between (6 a level before 25). Kept on every
   character though only the first earns a point: it is the best-version standard.
2. **Reach.** A gather ask only names nodes in zones at or below the character's level that its skill
   can gather. His zone roadmap becomes data. A craft's materials from higher zones come from the
   house; if the house has none, the next cheapest recipe that still gives a point is used.
3. **The line runs under his roadmap** at every band (level 30: 169 against 175; 40: 206 against 225;
   50: 250 against 275), so gathering in its own zones keeps a character on it. One that falls behind
   (a level 30 with Mining 60) gets a quiet line with the gap and the nearest nodes that still give
   skill. Never a trip.
4. **Secondaries** on the same line, only on the character switched on: Cooking (the cook) and First
   Aid from house materials, like a craft. Fishing is time only: behind the line it is a "Go fish"
   lane on Make Money, with the best water for its skill.
5. No legacy mark in tooltips.

## Build order

A. **Spec, no code.** Written 11-16.
   - RULES.md: every rule, by area, in his words. He reviews only the conflicts and questions.
   - QUIRKS.md: every Forever client quirk, each with how it is handled.
   - FACTS.md: the facts schema, and what is carried over from the old saved data.

B. **Foundation.** Built 11-16, not installed (his PC switches at D).
   - The facts store, with the snapshot and replay harness (the "replay your game" promise is proven
     first).
   - The planner, the rule interface and the why-trace.
   - The executor shape.

   Where it is:
   - `AddOns/ArthasForever2/Core/`: Util, Store (facts), Rules (the interface), Planner, Why,
     Snapshot, Exec. No game calls; the tests load it in a Lua with no game.
   - `AddOns/ArthasForever2/Game/`: Env, Readers (identity, bags, equipped so far), Sched (a plan
     slice a frame, never in combat), Boot (`/af why`, `/af plan`, `/af snap`).
   - `replay.py`: replays a snapshot from his saved file.
   - `tests2/`: `python -m unittest discover -s tests2 -q` (the old addon's `tests/` stays as is).

C. **City visit.**
   - Rules: bags and room, keep/sell/vendor/destroy, bank, mail, repair, class training, kits, crates.
   - Executors: vendor, bank, mail, basic house selling and buying.
   - The companion, with hover tooltips and "Ready to leave".

   Started 11-16. The base is done:
   - the readers for every city fact (bank, mail, vendors, trainers, item info and tooltips, quests,
     skills, spells, pet, places, town);
   - `Core/Know.lua` and `Rules/Lib.lua` (what rules ask about items);
   - `Core/Errands.lua` (stops by place, nearest first, the order of operations, "Caught up").

   The rule areas, the actions and the companion were built in parallel, each in its own files, to the
   contract in BUILD-C.md, then integrated (588 tests). Not installed yet.

   Added 11-16 after his answers:
   - trickle-down of outgrown supplies (FIGHT-39..41);
   - the rule checker (OTHER-14), made of four parts:
     - the never-lists guard on every plan;
     - `/af rules`;
     - the coverage test with `tests2/rules_later.txt`;
     - `python rules_check.py <rule>` for new rules.
   606 tests.

   Left for later steps:
   - gold moving between characters (MONEY-13, MAIL-24..28): the planner needs a gold source; step D;
   - buying crates with their bundles (CRATE-05..13, 23, 24): the bundle reader is in; step E's house;
   - the field poison reminder and chooser (FIELD-05..10): step D, before his PC switches;
   - MAIL-23's new-mail flag; the tailor's bags (BAG-12/13); house scans, flips and relisting (step E).

D. **Skills and crafting.** Professions, recipes, lockpicking, poisons, first aid,
   cooking, fishing and pet training. Reading profession windows, and the craft executor. **His PC
   switches here.**

   Built 11-16 to the brief in BUILD-D.md, with five parallel builders plus the coordinator:
   - the craft plan (professions, recipes, the legacy pace, gear crafted for every character, bags);
   - gathering, skills (Poisons, First Aid, Lockpicking, the fishing tournament) and disenchanting,
     with node data;
   - the profession window reader and the craft executor;
   - the field poison reminder and chooser;
   - the switch-over: `import_old.py`, `install_addon.py --switch` / `--rollback`, the desktop's feed
     for the new addon, the read-outs;
   - gold between characters (the coordinator's).

   875 tests; 428 of 514 rules built, the rest listed for steps E and F.

   **Switched 11-16 on his PC** ("switch it all"):
   - `install_addon.py --switch` set 6 characters' addon lists: the old core and craft addons off,
     ArthasForever2 on (backup in %LOCALAPPDATA%\ArthasForeverddon-backups\switch);
   - `import_old.py` brought 2,674 records, plus 3,716 old prices the feed lacks;
   - a one-time `Data/Feed.lua` was copied from the old addon's `Data.lua`.

   The new desktop build, which keeps `Feed.lua` fresh, is his `python build_app.py --install`.
   Undo: `python install_addon.py --rollback` with the game closed.

E. **Auction House window and Make Money.** Flip, craft to sell, the farm lanes, farm sessions and drop
   rates.

   Decided 11-16, built in three pieces, each installed when ready:
   1. **Scanning:**
      - the full scan when the house opens and hourly (AH-32..37);
      - the scans saved for the desktop to upload, which also needs the desktop's new build.
   2. **The big window: Browse.** The tabs are Browse, Make Money and Settings (Settings moves in).
      - Browse mixes the auction house and vendors in one list, in our own look, like the game's
        browse window.
      - The left menu has categories and slots, plus a "Places" section (places and trainers, the
        full list with distances).
      - Search, and a Filter dropdown: level range, usable only, rarity, Auction house and Vendors
        checkboxes.
      - The columns Price (the cheaper of usual and vendor, tagged), Name, Level and Sells sort by a
        click.
      - An item's details: usual and today's cheapest, who holds it, the plan's sentence, and its
        vendors nearest first, a click pinning one.
      - The desktop builds an item list (names, levels, slots, vendors) so 27k items search by name.
   3. **Make Money:** flips, craft to sell, and farm spots with "Go farm" and a session timer.
   - **The companion's "Find" menu:** one click points the arrow at the nearest one.
     - Places: mailbox, bank, his faction's house, repair, flight master, innkeeper.
     - Trainers: class, a profession, weapon master, pet and stable master (hunters).
     - Vendors: food and drink, ammo, poison supplies, class reagents, trade supplies, fishing
       supplies, weapons, armor, bags, and the Merchant's Favor vendor.
     - "An item..." opens Browse.
     - Innkeepers and stable masters are added to the guide data.

   **Built and installed 11-16** to the brief in BUILD-E.md, with three parallel builders plus the
   coordinator; 1,066 tests (tests/ 596). The coordinator also:
   - moved the scan's waiting into Game/House.lua (`H.scanAware`);
   - moved the roll and reset readers into Rules/House.lua, so replays have them. AH-17 prices a
     lone roll from its siblings; AH-18 lists into a reset and buys nothing during one;
   - gave flips their own buy limit and up to 10 live dip checks a visit;
   - added the planner's `claimable` hook (AH-62: flip stock is never taken by a plan);
   - made flips and crafts to sell "getting ahead" rows (CITY-02).

   The same day, the player's TODO-V2 reports were fixed:
   - quest objectives (Q-ITEM-19a);
   - "Right Click to Open" read from the bag slot (Q-ITEM-16a);
   - skills from GetProfessions, because Forever has no skill lines (Q-OTHER-23). Every character
     had kept the import's ranks;
   - BAG-32: a rogue picks every box at once, and a refusal waits a level;
   - the mail popup lists every receiver;
   - the debug questions window, uploaded by the desktop (POST /debug, read with
     `debug_report.py --from <name>`).

   Waiting on the player:
   - the desktop build (`python build_app.py --install`, for the scan and debug uploads);
   - a server deploy (the /debug route);
   - the builders' questions, listed in their reports and in the reply of 11-16.

   **After the install, 11-16:**
   - The player asked for a House tab back ("i really liked having a separate tab for the auction house"). It is
     built: UI/HouseTab.lua, UI-28.
   - He said no to keeping a stack of vendor reagents: "we only need vendor reagents when we are crafting
     so just buy what we need, make it, and then they are gone".

F. **Getting ahead and the best version.** The journey map over levels, and the best-version check.

G. **Release to his partner.**

## Open questions

See the reply of 2026-11-15 (round 4).
