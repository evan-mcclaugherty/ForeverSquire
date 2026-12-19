# ForeverSquire profession extras (build step 11b): Enchanting, Library, Potions, First Aid, Cooking, Fishing, Camping, Rogue

Built 11-28 on the crafting core (crafting.md). Ported from ArthasForever2's Rules/Disenchant.lua, Rules/Lib.lua,
Rules/Bag.lua (BAG-35..38c), Rules/Camp.lua, Rules/Fight.lua (poisons, potions, bandages, lures), Rules/Skill.lua
(SKILL-07, 08), Rules/Prof.lua (P.SPECIAL_RANKS, P.campChoice, the 'supply' crafts), Game/Readers.lua (books, Study) and
Game/ExecItems.lua (the disenchant, comprehend and study presses). Everything made goes through the core's executor: a
module answers `crafts (key)` and Professions shows "Make N X", made on his press, in a city unless the request says
`anywhere` (PROF-01a).

The game calls are in Foundation/GameCraft2.lua: Disenchant's and Comprehend Scroll's names (Q-SPELL-09), a quest's
completed flag, a spell's cooldown, an item's "Requires <skill> (n)" line (Q-ITEM-13).

## Enchanting (Services/Enchanting.lua): disenchant or sell

**Job:** what a spare piece is worth disenchanted, who disenchants it, and the press that does it.

- **Who** (PROF-46): the holder when it has Enchanting, else the account's enchanter: the Enchanting leveler with the
  skill, else the playing character with the most Enchanting; never a Resting one.
- **Which pieces** (PROF-47, 47a): green, blue or purple weapons and armor with an item level, that Gear judged spare and
  no other module keeps (his holding bin, quests, gear to wear, mail to another wearer); never a tool, a Merchant's Favor
  item, or one the game will not take apart (its refusal "That item is not a valid target." kept; else Forever's data,
  Data/NoDisenchant.lua, and ArthasForever2's learned noDisenchant).
- **Worth** (PROF-44, 45, 49, Q-CRAFT-23): the Classic tables with Forever's corrections; after 20 disenchants of a row
  what Forever really gave replaces it (each disenchant's loot is recorded; ArthasForever2's records carried over). A
  material is worth its buying price while the enchanter's leveling uses it (he levels Enchanting and a learned orange or
  yellow recipe takes it), else what the house reliably nets (95% after the cut, at 90% like a piece's own sale), else a
  vendor's.
- **Against the sale** (memory, 11-13: "a sale the house will actually make"): a bound piece only at a vendor; else
  Selling's own way out (the house on its live check, else a vendor); else what it reliably fetches, with no house sale
  for one the house refused in the last 7 days or gave up on.
- **Disenchanted** on the enchanter when the materials beat the sale. The piece is claimed (kept in the bags, the bank's
  taken out, never sold, mailed or banked), so Selling never offers it.
- **Mailed** (MAIL-10): on another character, an unbound piece (never one that binds when picked up) from the bags goes
  to the enchanter when the materials still beat the sale with a 30c stamp a piece paid: a claim of none keeps it in the
  bags for the letter, and the enchanter's `stock` asks this character's Mail for it.
- **The press** (PROF-48, Q-SEC-11, Q-SEC-17): the Quick button's "Disenchant X (N pieces)", a secure Disenchant cast on
  the next piece still in the bags and unlocked; nothing is armed while a Disenchant cast runs; never a macro.

## Library (Services/Library.lua)

**Job:** Forever's library books, the mage's scrolls and Study.

- **Books** (BAG-35, 36, 36a): OneForAll's 40 books, never sold, mailed or destroyed. They wait in the bank. In the
  turn-in's city (Garion Wendell, the top of the Stormwind Mage Tower; Horde: Owen Thadd, Undercity) with 5 or more this
  character has not turned in (bags and bank), they come to the bags and are one Soon stop "Turn in N library books to
  Garion Wendell", where he last talked to him, else QuestieDB Forever's spot. Never a trip of their own. Which are
  turned in is read from the game's quest flags (4 s after entering the world, and after each turn-in); ArthasForever2's
  record is carried over.
- **Scrolls** (BAG-37, 37a, 37c): a "Scroll: ..." is never sold or destroyed. The mage who knows Comprehend Scroll reads
  each where he stands, the Quick button's "Comprehend Scroll: TOPAZ YORAK", one press a scroll (nothing armed while he
  casts). The game's refusal (skill or level) is kept at his level and Comprehension: that scroll, and any of its item
  level or higher, waits in the bank until either rises; then the lowest is tried first. Every other character keeps its
  scrolls until 3 wait, then mails them to the mage (the one who reads them, the highest level first). A mage keeps his
  Scroll of Liminal Passage up to two full stacks.
- **Study** (BAG-38a, 38b, 38c): the mage who knows Study keeps 10 Light Feathers in the bags (bank, then a vendor). With
  Study ready (its cast rests it an hour; the game's cooldown when it answers) and a feather in the bags, in a town with a
  library (Ironforge's at 76.0, 11.0; Stormwind's; Undercity's; every spot he has cast it in since, learned) it is a Soon
  stop "Cast Study in the library"; within 30 yd of the spot it is the Quick button's secure cast. Elsewhere nothing.

## Potions (Services/Potions.lua)

**Job:** healing potions for every playing character, made by the account's alchemist (FIGHT-04c, memory 11-27).

- The alchemist of a potion: the Alchemy leveler when his window says he makes it, else the one of ours with the most
  Alchemy who does.
- For each playing character its top healing potion (the highest it can use), five each, less what it holds and what is
  on its way; the alchemist's own five less what he holds. When nobody makes a character's top potion, none is made for
  it (never a lesser one).
- On the alchemist it is "Make N Minor Healing Potion" in a city; this visit's parts ride in the bags (herbs from the
  bank, vials from the bank or a vendor in a city). What he made for the others stays in the bags for the letter (never
  banked); Supplies stocks each character's potion by mail, so Mail sends it.
- MAIL-05b: the others' herbs for his potions are asked of their Mail, as many as the potions take; never a vendor's
  part (MAIL-06), never bought at the house (FIGHT-03b).

## First Aid (Services/FirstAid.lua)

**Job:** each character's five bandages made from the cloth it carries; the First Aid ranks no trainer gives.

- FIGHT-03, 03b, MONEY-23: the bandage Supplies stocks (the best his First Aid can use and get) is made where he stands
  (`anywhere`: no tool, no station), as many as the bags lack of five (the bank's counted: the Bank row takes those out
  first). With the bags full out of town it is not listed (BAG-30).
- FIGHT-03c: the cloth for them is kept in the bags, never sold.
- PROF-09, 09a, 28c (for a character switched on for First Aid): at the 150 or 225 cap, when no trainer of his side
  teaches the rank, a Soon row "Expert First Aid: a book" points at a vendor seen selling the book, else the guide's NPC
  for his side (Deneb Walker; Balai Lok'Wein), however far. The book held is the Quick button's "Learn Expert First Aid"
  (kept in the bags, out of the bank). Artisan's is Classic's quest "Triage" (not yet seen on Forever, said in the why).

## Cooking (Services/Cooking.lua)

- PROF-10: one cook, Craft routes' Cooking switch (ArthasForever2's cook carried over).
- PROF-09, 09a, 28c for the cook: the Expert Cookbook (Shandrina; Wulan) and Artisan's quest (Dirge Quikcleave), as
  First Aid's.
- The cook's experience food (Services/XpFood.lua, items.md "Experience food", built 11-29): FIGHT-05c, the ingredients
  of a learned Nutritious recipe he can eat, held in full, kept in his bags up to a stack of what they make (never a
  quest's objectives); FIGHT-05d, never a recipe that takes Mild Spices, and no spices carried; FIGHT-05e, with a cook
  chosen only the cook keeps them and cooks, the others' experience food being the cook's (by mail, trickle-down) or
  the house's; no cook chosen, each its own. FIELD-13 with PROF-33a: out in the field, none to eat but the bags hold
  the ingredients and a campfire kit (or the recipe needs no fire): a red "Make N X", the best for his spec, whose
  press places the campfire; then the executor cooks it where he stands (`anywhere`), and FIELD-11 says to eat.

## Fishing (Services/Fishing.lua)

- SKILL-07: one fisherman, a Settings switch on the character ("Fisherman: this character"), one for the account;
  ArthasForever2's fisherman carried over.
- FIGHT-43, 43b: the fisherman stocks a stack of the best lure his Fishing can use that a vendor sells (its Fishing read
  from its tooltip, never guessed), bought at any vendor that sells it; each character with Fishing keeps the lures at its
  own best level; a lower one goes by mail to the fisher it is still the best for (the fisherman first, else a lower
  fisherman alt), else nothing keeps it and the selling rules sell it.
- PROF-09: at the cap, Expert Fishing's book on the Booty Bay docks and Artisan's quest from Nat Pagle.
- SKILL-08, 08a, 08c (the fisherman's): the Stranglethorn tournament, from the calendar's own window, else Sunday 2 pm on
  the realm's clock. From 3 days before: "Fishing tournament in N h" (Soon), "Fishing to 150 for the tournament" while
  short, and 10 Draughts of Water Walking stocked (kept up to 10 between tournaments); within 6 h "Be on the Stranglethorn
  coast" (Now); during it "Fishing tournament: N of 40 Tastyfish"; at 40 a chat line and the alarm clock once, and "Run to
  Riggle Bassbait on the Booty Bay docks" (SKILL-08b; the big pulsing window is not built).

## Camping (Services/Camping.lua, extended)

- CAMP-01, 02: a camp item is on Forever's id list, says campfire in its tooltip, or sits under a window's Camping header
  (every character's books, and ArthasForever2's carried list).
- CAMP-04, 05, 05a: each character keeps five of each camp item it makes in its bags; made again once one is left, four
  more; a refill once begun runs to five. CAMP-04a (11-18, later than the memory note's five): campfire kits are a stack
  of 20, made again at 10. CAMP-07: of the campfires only the best tier it can both place and make (Basic; Journeyman at
  Cooking 90; Expert at 220). CAMP-08: the mail on its way counts as held.
- Before any window is read, every camp item held is kept where it is and nothing is made.
- CAMP-06: one it cannot make goes by mail to the playing character that makes it holding the fewest.
- CAMP-10, 11: Flint and Tinder lives in the bank; while a campfire is to be made it rides in the bags (taken out of the
  bank, else bought) and goes back once the kits are made. Never sold or mailed.
- The made items go through the executor (in a city).

## Rogue's poisons (Classes/Rogue.lua, extended)

- FIGHT-24, 27, Q-CRAFT-21, Q-ITEM-25: two stacks of each poison (bags and bank) are made once the bags and bank are
  down to one stack, its stack size read from the client; the recipe is the Poisons window's, else VMaNGOS's (Crippling
  takes Essence of Pain).
- FIGHT-28: the reagents for them ride in the bags: out of the bank first, else bought at any vendor that sells them; the
  make waits until they are in the bags (the executor's row says so). The Poisons window opens by its spell (Q-SEC-18).

## Supplies (small changes)

- FIGHT-03b: the bandage and the potion stocked are the best he can use that he can get: held, sold by a vendor, made
  from what his bags hold (his First Aid's bandage), his top potion when the alchemist makes it, or what another of ours
  holds and has outgrown or uses none of; with none of these nothing is stocked.
- FIGHT-04c: a potion is stocked five in the bags, the bank's stack kept when held but never sent for (ArthasForever2's
  F.extraStack), and may go by mail.

## The executor's rows (11-29, crafting.md)

- Every module's craft row (camp items, poisons, bandages, potions) now says where a missing tool is (PROF-51: the bank,
  worn, on its way, another character, or nobody), and leads the list while its profession's window is open (PROF-36).

## Who levels (11-29, crafting.md)

- Every character levels every profession it has unless its Settings switch is off (PROF-02 retired). Cooking's rank
  books (PROF-09) are every Cooking character's; "the cook" who makes experience food for the others (FIGHT-05e) is the
  most skilled Cooking character, a role apart from leveling. The alchemist who makes the potions and the enchanter
  are likewise the most skilled of their profession.
- In Crafting Mode no bag is made (Tailoring waits, his pick). Secondaries never level there (his 11-29 rule): Cooking's,
  First Aid's and Fishing's rank rows (PROF-09) and "Fishing to N for the tournament" wait; bandages for the fight kit,
  camp items and the tournament itself go on.

## Not built in this step

- MAIL-11's materials to the profession's leveler: the craft routes own that job. Recipe drops to whoever levels the
  profession and can learn it are Mail's (MAIL-07, built 11-29, gold.md).
- SKILL-04 (leveling Poisons ahead of the lessons), FIGHT-29 (the poison row pointing at the nearest rogue supplier).
- BAG-38 (Light Feathers mailed to the mage once 5 wait): Mage.lua keeps them where they are.
- Light Feathers and lures bought at the house; herbs mailed in part stacks (Mail sends whole stacks only for now).
- SKILL-08b's pulsing window and its 15-second repeats; MONEY-28 (enchanting as a service); BAG-23's disenchant value
  for the loot room.

**Tests:** squire/tests/test_professions_extra.py (39), fakes in squire/tests/fakecraft2.lua.
