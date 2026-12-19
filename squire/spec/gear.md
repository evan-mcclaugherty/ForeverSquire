# ForeverSquire Gear and Training (build step 10)

Ported from ArthasForever2's Rules/Gear.lua, Game/Value.lua, Rules/Train.lua and Game/ExecTrainer.lua, with their rules
(GEAR-*, TRAIN-*, SKILL-03) and quirks. The game is reached only through Foundation/GameGear.lua.

Decided 11-28 (his "gear has a need by value too because killing monsters faster has value", and the decisions made for
him that day): gear by spec on OneForAll's weights; held upgrades always put on; wands first; gear's value in minutes;
the house's best piece a slot; training rows only in a town with the trainer. On 11-28 the lead also said there is no
banker role: Gear and Training apply to every playing character, and only a Resting one (OTHER-09) gets nothing.

## Gear (Services/Gear.lua)

**Job:** what each character wears: upgrades put on, gear for later banked, spares let go, the house's best piece a slot.

**Weighing (GEAR-10, 10a, 13, 13b, 14):**
- Every piece is weighed on OneForAll's stat weights (the Gear weights plug: class, talent tree, level), the piece and
  what is worn on the same weights, as OneForAll's own Gear Value counts them: each stat by its weight (ratings per 1%),
  weapon damage a second on the hand's own weight (an off hand's own, else half the main hand's), spell power at the
  better of its damage and healing weights, one hit and one crit, the weapon's speed.
- A weapon's "Chance on hit" damage counts as firing once a minute (GEAR-13b). The proc tester is retired.
- A piece's own stats count (the key's own link, Q-ITEM-04, Q-ITEM-12); an enchant does not.
- Without weights (the data missing): item level, a step a quality, and the tree's simple stat weights (GEAR-13).
- Every character is weighed on its own tree and level: its pieces are read from Characters (carried ones too).

**The spec (GEAR-08, 09, 09a, 12):**
- The Settings pick (Gear spec: 0 from the talents, 1 to 3 the trees in OneForAll's order, 4 a druid's Feral (Bear)).
- Else the talent tree with the most points, read at the character's login and when talents change (OneForAll's
  TalentPointsPerTree, else the classic GetTalentTabInfo). Another character: its own last read, else ArthasForever2's.
- No pick and no talents: weighed on the leveling curve, nothing is bought, and from level 10 a Someday row "Pick your
  gear spec in Settings" names the trees.
- The spec sets the weapon style: 2h, shield, dual or caster (GEAR-15, 16).

**What a character wears (GEAR-03, 03a, 04, 05, 05b, 05c, 06, 07, 15..20, BANK-21):**
- Each slot group keeps as many as it takes: one; two rings or trinkets; two one-handers for a dual wielder (GEAR-18).
- A held piece (bags or bank) that beats what is worn is put on, at any gain, whoever made it (GEAR-03, 04). Between
  pieces his weights score alike, more armor, then more weapon damage a second, wins (GEAR-03a).
- Any armor type the class can wear is worn when held, never cloth on a class that wears none (GEAR-05); a piece whose
  tooltip names other classes is never his (GEAR-05b); a piece asking a profession's skill he lacks is not his gear, one
  asking more skill than he has waits for it like a later level's (GEAR-05c).
- A better weapon of a kind not learned is kept, and Training's "Learn X" row follows (GEAR-07).
- A piece for a later level that beats what will be worn waits in the bank (BANK-21).
- A piece not weighed yet (not loaded, or what is worn there not weighed) is kept, never sold on a guess (GEAR-19).
- A tool in the hands holds the weapons back (Q-ITEM-20); profession tools are never gear (GEAR-34).

**The items contract:**
- claims: an upgrade rides in the bags (taken from the bank), never sold, mailed or destroyed, and Bags gives it the
  `wear` fate; a weapon waiting for its skill and a piece not weighed yet stay where they are; a piece for later waits in
  the bank.
- MAIL-09: a free spare in the bags that another playing character will wear (a slot upgrade it does not hold) is claimed
  for none in the bags, never banked or sold, so Mail sends it; the wearer's `stock` asks it by mail.
- BANK-22: such a spare that waits in the bank is claimed for as many in the bags, so the Bank row takes it out; once in
  the bags it is claimed for none there and Mail sends it.
- PROF-11: the parts a character holds for its planned pieces (below) are claimed wherever they are, never sold.
- Everything else of his gear is a spare (GEAR-01, 18, 20, 21): Bags asks Gear `spare (item, key)` and lets Selling sell
  it (bound: a vendor; else the house on its own check, or the bank to wait for one).

**Put on X (the Quick button, GEAR-03, Q-ITEM-21, Q-ITEM-28, 28a):**
- The first piece to put on that is in the bags: a wand first for a mage, priest or warlock (GEAR-17a), then weapons,
  then the biggest gain (GEAR-17). One a press.
- The press weighs it again (GEAR-10) and puts it on as his hands do: picked up from its bag slot and laid in the slot
  Gear chose (the weaker ring or trinket, the hand that gains most), never by its link and never a use of the item (with a
  vendor open a use sells it, UI-41). A piece that binds when worn raises the game's box: UI-10 (his "yes", 11-29),
  the same press answers it for that piece, inside his click (EquipPendingItem with the box's slot, then the bind boxes
  hidden, Q-ITEM-22), "Put on X (chest): it is bound to you now." In the gamepad interface style the box stays his to
  answer (OTHER-14f) and the piece waits on the cursor.
- UI-10a: while a bind box waits the bags are never sorted (Gear's `moving`, which Bag sort asks); the box's life (each
  show and hide and what hid it, the pending equip answered or cancelled, each equip call and its caller, a cursor clear,
  a hide or a sort meanwhile) goes to the recorder for Send debug, the last 40 also in Gear's `debug` (`bindTrace`).
- Never in a fight: the row waits "After the fight".

**A quest's reward (QUEST-08):** `rewardGain (link)` is its score over what is worn where it goes (an empty slot counts
0), on his weights; nothing when it is not his gear or his level. Quests takes the biggest.

**Gear's minutes (ours, adjustable):**
- minutes saved = his minutes to the end of the next two levels x the share of his played time spent fighting x
  gain / (1 + gain).
- His minutes: the rest of this level's bar and the next two levels' bars (Pace's levelXp, else this bar), at Pace's
  experience an hour (the last measured one is kept).
- The fighting share: his fights' seconds over the played seconds they came in (the last 10 played hours, from half an
  hour measured); until then his median fight over Pace's kill-to-kill cycle.
- gain: the piece's weighted score over what it replaces, as a share of the weighted score of everything he wears (so a
  ring's +100% is not twice the kill speed). A piece for a later level counts only from that level.
- Nothing measured (no rate): no minutes, so Gold pays for no gear yet.

**Gear from the house (GEAR-22, 22b, 23, 27, 28, 29, 31, 33; MONEY-17):**
- A cheap pass over the price feed, a few hundred rows a pause: armor and weapons listed at the newest scans (2 days),
  the buyer's own armor type and weapons (GEAR-05, 06), the slots of his style, from 5 levels under him to 2 over,
  better than what is worn by item level and quality. Of each slot's best 6 items, the rolls best on his weights are
  kept for the session (6 a slot, 4 ahead); rolls the client had to load are looked at again 3 s later, 5 times.
- The picks are chosen again whenever anything they read changes: the best piece a slot, then the cheapest within 95%
  of it (GEAR-22). An upgrade must clear 50% (GEAR-02, a setting), a weapon 25% (GEAR-02a, a setting); an empty slot
  takes anything. A later level's only for a slot with no upgrade at his level, the nearest level (GEAR-23).
- A ring or trinket buys for its weaker slot. A dual wielder's one-hander best for both hands is one buy of two, unless
  unique (GEAR-27).
- Never twice (GEAR-28, 29): a held piece covers its slot, and so do one on its way (Bought), one another character
  mails it, a later level's and an unweighed one; a slot bought for rests until he is 2 levels past the piece's level
  (Buying tells each purchase; ArthasForever2's records carried).
- The gold a piece may take: a quarter of his spendable gold, a weapon half, a slot whose worn piece is 5+ levels under
  him half (GEAR-22b). Over it: not offered.
- Nothing is bought without a known spec (GEAR-09a), for a Resting character, or while a held piece is not loaded.
- `houseBuys (key)`: `{item, count, maxUnit, minutes, why, urgency ('soon', 'someday' ahead), words, slot, slots, gain,
  req, weapon, wand, price, guess, rank}`, a wand first, then weapons, empty slots, the most gained per gold. Buying caps
  maxUnit at AH-43's 15% over the normal price, checks the house first, and asks Gold with these minutes (its own
  `spend`), so the gold goes by value.

**Crafted gear (GEAR-24, 25, 26, 28, 30; PROF-11, 12, 13, 21; AH-55; ArthasForever2's Rules/Prof.lua P.gearPlan):**
- What every playing crafter's recipes make is weighed for every playing wearer: a learned recipe of its window's book
  (its reagents and tools as read; a tool must be the crafter's own or on its way, PROF-51), and PROF-13: a recipe a
  trainer of its side teaches it now (the lesson's level and the skill reached, the profession leveled on it).
- A pick: a piece of the wearer's own armor type (GEAR-05, 06) at or under its level, no cutoff below (GEAR-20a), that
  clears the minimum over what it will wear, its held upgrades on (50% armor, 25% a weapon; an empty slot takes anything,
  GEAR-02, 02a), never a weapon skill it lacks (GEAR-07), never a covered slot (GEAR-28, 29), never on a guess (GEAR-19);
  the hands only with a known spec (GEAR-09a: the spec sets the weapon style). Bound on pickup: only its crafter's.
- GEAR-28: a piece the wearer holds (worn, bags, bank) or has on its way, or a free spare any of ours holds (MAIL-09 mails
  it), is never made. A part nothing holds, sells or lists keeps the piece off the plan.
- GEAR-30: the best piece a wearer and slot, whoever makes it; on a tie the cheaper, then the crafter by name.
- Its cost: the parts it holds at what they fetch (never above buying them again, PROF-15), the rest at a vendor's price,
  another of ours' (mailed, MAIL-01) or the house's (Craft routes' `base`), and the recipe's fee; its gold: what is bought.
- GEAR-25: against the house's pick for that slot, the craft wins when about as good (within 10% both ways) and no
  dearer, or better; the house's piece wins otherwise and the craft leaves the plan. A house piece for a later level never
  takes a slot a craft fills now. GEAR-26: the house's pick for a slot a craft wins is not bought.
- PROF-21: a craft whose own piece the house sells for less than its parts and fee is bought instead, at most that less
  1c ("cheaper at the house than making it"); AH-55: a piece the house had none of (or asked too much for) this visit
  (Buying's `passed`) goes back to being made, and a house pick it had none of loses its slot to the craft.
- Each crafter's pieces in GEAR-17's order (a wand, weapons, the biggest gain); its held parts go to them in that order.
- The crafter's own piece: an executor craft (`crafts`), "Make 1 X", in a city (PROF-01a); its why names the wearer, the
  house it beat and every part with where it comes from. A piece for another character: a Job board 'make' job on the
  crafter (`makeJobs`, PROF-23's way), "Make 1 X for Ashgrove"; once made, MAIL-09 mails it (BANK-22 from the bank).
- PROF-13: a piece whose recipe is not learned yet is learned first: "Learn X (5s)" Soon in a town with a trainer that
  teaches it (within reach, or on the capital's map he stands on), Now at that trainer's open window, where his press buys
  the lesson; its fee is asked of Gold (`spend` "gear:learn:<profession>:<recipe>").
- MONEY-24: a learned piece's bought parts are one ask (`spend` "gear:craft:<item>:<wearer>:<slot>"), with the wearer's
  minutes for it. Paid, in a city its vendor parts ride in the bags for Vendor (`stock`) and its house parts go to Buying as
  paid (`houseBuys`, `funds`); the held ones come out of the bank, with a tool from the bank (PROF-52). A part another of
  ours holds is asked of it by mail (`stock` get mail).
- PROF-11: what the planned pieces take of a crafter's parts is the gear's (`keptAll`, `kept`): Craft routes counts it as
  not held, Crafting Mode's visit does not use it, and it is claimed from sale.
- PROF-12: the skill at which a leveler's next trainer recipe makes a pick for one of ours (`gearAt (char, prof)`: skill,
  item, wearer, minutes); Crafting Mode adds those minutes to that profession's buys below that skill.
- MONEY-02c (11-29: in Crafting Mode every resource goes to the push), PROF-04d: while Crafting Mode runs nothing is made;
  the crafter sees one quiet Someday line "Make 2 pieces of gear for your characters", waiting for the push.
- Worked out in slices of 3 ms a frame, a second after what it reads changed (its windows' books, the routes, the house
  pass, Gold's plan, the house's checks and passes, Crafting Mode); the asks read the last plan, and each reader hears of a
  change only when what it reads changed (`Gear.crafts`, `Gear.jobs`, `Gear.kept`, `Gear.spendChanged`).

**Asks:** `claims`, `stock`, `spare`, `slotFor`, `wear`, `learn`, `spec`, `rewardGain`, `houseBuys`, `picks`, `crafts`,
`makeJobs`, `keptAll`, `kept`, `gearAt`, `crafted`, `spend`, `moving`, `upgradeFor`,
`candidates`, `minutes (delta, req, key)`, `debug`.

**Announces:** `Gear.changed`; `Gear.crafts` (the executor's), `Gear.jobs` (the Job board's), `Gear.kept` (Craft routes'),
`Gear.spendChanged` (Gold's and Buying's), each only when what it reads of the crafted plan changed.

**Saved:** each character's spec read and weapon skills, his fights for the share, his last measured rate, the gear buys
(GEAR-29); the account's tooltip reads (classes, a profession's skill, unique, speed, blast), dropped past 3,000.

**GEAR-32:** a gear buy is one auction: Buying offers the trip only to a house within 400 yd (its `GEAR_REACH`, for every
want Gear answers or that says it is gear), the other wants keeping the town's reach.

**Not yet:** a slot a quest reward in his log fills (QUEST-08's cover); the greyed over-the-gold weapon row (GEAR-22a:
Buying would show it); a loot upgrade for Looting (BAG-19b). Of crafted gear: a pattern bought or read for a picked piece
(only trainer recipes are learned first, PROF-13; patterns stay Crafting Mode's, PROF-26..28); a part another of ours
makes for it (a bar smelted, PROF-20a: a part must be held, sold or listed); a tool another of ours holds (it is not
mailed for gear: the recipe waits); a piece for a later level (crafts are for his level and under, as ArthasForever2's).

## Training (Services/Training.lua)

**Job:** class, pet and portal training: what is due, a row in a town with your trainer, the lessons bought on your press.

**What is due:**
- His class's lessons up to his level from Forever's trainer data (TRAIN-17), that the game says he lacks (IsPlayerSpell,
  TRAIN-07a), and can take: each one's earlier rank or needed spell known or taken with it; a talent's own lesson never,
  a later rank of one once the earlier is known (TRAIN-10). A lesson bought counts as learned at once for 60 s (Q-SPELL-04).
- A hunter's pet skills from level 10 (TRAIN-12): the pet trainer's last read (his own, else ArthasForever2's), what came
  with the levels since and what the visit left that it could not pay for (TRAIN-08, 09, Q-SPELL-16).
- A mage's teleports and portals (TRAIN-16): each at or under his level that he lacks, at the portal trainer of its city
  (QuestieDB's "Portal Trainer" whose map names the city); a portal trainer's read wins.
- A weapon skill a held better weapon waits for (GEAR-07, SKILL-03).
- Riding at 40 and 60 (TRAIN-13), at his race's riding trainer, the trainer's price when read.

**The rows:**
- Class, pet, weapon and riding: a Soon row only in a town that has the trainer (within reach, or on the capital's map he
  stands on), with the gold (TRAIN-02, 03): "Train level 22 spells · Jennea Cannon", naming the lessons and their cost.
  Nothing elsewhere; the `due` ask holds it for a spell book.
- A teleport or portal: a trip of its own from anywhere, Now, "Learn Teleport: Darnassus · Elissa Dumas"; short of gold a
  greyed Someday "Save for Teleport: Darnassus".
- The purse keeps 20c a level (MONEY-19). Gold's reserve already holds next level's training.
- A trainer is his class trainer by QuestieDB's title; a weapon master, a portal trainer or another class's trainer never
  is (TRAIN-06, 06a, 06b); with no title, a list sharing 3 of his class's spells is (TRAIN-04a).

**At the window (TRAIN-05, 06, 07, 11, Q-SPELL-01, 05, 06):**
- Read half a second after it shows or changes, as shown (Q-SPELL-01: the category by its value).
- While open, a Now row "Learn 2 lessons here (38s)": his press learns every wanted lesson the purse covers, from the last
  index to the first. Wanted: his class trainer's every lesson, the pet trainer's pet skills, a portal trainer's lessons,
  a weapon master's only the skill a weapon waits for, the riding trainer's riding. A profession trainer is Crafting's.
- The chat says what was learned and what is left; the trainer is read again half a second later.

**Asks:** `due`, `open`, `kindOf`, `debug`. **Announces:** `Training.read (npc, kind)`.

**Saved:** each character's trainer reads (40 at most, with where each stands), the portal lessons seen, the lessons just
bought; ArthasForever2's trainer records carried.

**Left out on purpose:** TRAIN-15's full read with every filter on (the data gives the later levels), MONEY-09's save rows
(Gold's reserve), TRAIN-02a's gold from another character, OTHER-08's flight paths (Travel and the journey).
