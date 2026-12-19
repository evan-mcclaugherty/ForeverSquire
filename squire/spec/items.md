# ForeverSquire items (build step 8): Vendor, Bank, Bags, Bag sort, Supplies, Camping, Looting

Every module says what it wants of an item through the two asks of the items contract (characters.md): `claims` (what
it keeps, and what may never happen to it) and `stock` (what it wants held, and how to get it). These modules act on
them; none decides for another.

## Vendor (Services/Vendor.lua), built 11-28

**Job:** at an open vendor: repairs, buys what the modules stock, and sells the junk, shown first.

**Rules:**
- **Repair** (FIGHT-38, Q-VEND-12): 0.2 s after the vendor opens, everything worn and in the bags is repaired at any vendor that repairs, with his own gold (never the guild's), when he can pay. A setting turns it off.
- **Buy** (FIGHT-13, Q-VEND-13): 0.6 s after it opens, every stock entry whose ways include the vendor and that is short in the bags is bought from this vendor when it sells it. When the stock takes from the bank first and the bank (as last seen) holds enough, nothing is bought. A price is for one lot (Q-VEND-02); a buy is a whole number of lots, capped by the vendor's stock (Q-VEND-04) and the most one purchase takes (Q-VEND-03); nothing sold only for a currency (Q-VEND-05). Only what he can pay. A setting turns it off.
- **Bag room** (BAG-31a, built 11-29): a vendor window buys by itself only what the general bags take now: their free slots less what waits in the mail and on its way (Mail's `waitingSlots`), and the room left in the stacks of that item held (counted once for all its wants); an unknown stack size decides nothing (Q-ITEM-25). The rest waits, said once a visit: "Your bags are full: the rest of the buying here waits for room (sell your junk or bank first)."
- **Each buy says have, want and why** (FIGHT-14): a chat line "Bought N X for Y: H of W in your bags now (why)." The shop row's tooltip says each item's "H of W, N to buy (why)".
- **Junk** (SELL-01, Q-VEND-11): grey stacks a vendor buys. Never junk: what a module claims as never sold, what Vendor bought in the last 2 hours (SELL-20), what a vendor refused (SELL-08).
- **Shown first** (SELL-09, SELL-19): the row names the item, "Sell junk: Ruined Pelt and 1 more, 23c", and its tooltip names every stack (most worth first) from the start; the first press lists them, a click keeps an item for this visit, a second click puts it back (`Vendor panel.keep`); the next press ("Sell Ruined Pelt and 1 more for 23c") sells the rest. Leaving the vendor forgets the clicks.
- **Kept three visits in a row** (SELL-12, built 11-29): leaving a vendor whose list was shown, an item kept again adds to its streak, one shown and not kept starts again; at the third a chat line says a rule may be wrong, naming why it was sold, and the item is kept in the flagged list (`skips`, Send debug). Only visits that showed the item count (ours: a vendor opened only to repair says nothing of it).
- **Junk away from a vendor** (SELL-17, 17a..c, FIELD-04a, BAG-28a, 28c, CITY-08c; built 11-29): the row "Sell junk: X and N more · Vendor" (a stop of its own, the press only points the way) joins a vendor stop made anyway (another module's row at a vendor, in the town's reach), else the vendor he stands at (40 yd), whatever its count. In a town it is a stop of its own from 5 stacks (a setting) at the nearest vendor of his side within the town's reach, not again once junk was sold this visit (CITY-08c), and with the bags full whatever its count (BAG-28a). The vendor picked stays for the town visit while it is within the town's reach (SELL-17a, 17b); out of town while it is no more than 40 yd farther than the nearest. Out of town it is a stop only with the bags full, the nearest vendor within the town's reach (BAG-28c, Now); `junkStop` names it so the full bags' destroy can wait for it (BAG-28b, Looting's). The town's reach is Errands' (CITY-07: its `reach`, a capital's whole map or its `capitalReach`); the shopping trip and the repair use the same.
- **Selling** (SELL-13, 14, 15; Q-VEND-06, 07, 09): the game's own Sell Junk when every grey held is junk and none was kept; else one stack every 0.25 s, each slot checked again, only while the vendor is up. Every junk stack, never just 12 (Q-VEND-08).
- **A refusal** (SELL-08, Q-VEND-10): "The merchant doesn't want that item." within 1.5 s of a sale: that item is never junk again, and a chat line names it.
- What a vendor sells is announced (`Vendor.read (npc, goods)`) for World to keep.

- **The selling rules' stacks** (SELL-05, 06, 07): what Bags gives a vendor (Selling, gold.md) joins the junk on the same list, shown first; the greys still go by Sell Junk, the rest one stack at a time.

**Next:** white gear (SELL-02) with the Gear module.

## Bags (Services/Bags.lua), built 11-28

**Job:** one fate for every stack in the bags (BAG-01): keep, bank, sell or wait.
- Kept: what a module claims or stocks in the bags (up to its count; the biggest stacks stay), a module's claim that may never be banked, keys, a sleeping bag (FIELD-14), and the field kit it owns itself for now: the Hearthstone and the gathering tools (BANK-04).
- Banked: what is more than the bags need (FIGHT-24, 39), and everything nothing claims that is not sold (BANK-05, BANK-07: it waits in the bank for the house's check). The Blacksmith Hammer is a town-only tool.
- Sold (BAG-02): what nothing claims is offered to the modules that answer `sells`: Selling gives it the house ('house', on the house's own check within the hour) or a vendor ('vendor', SELL-05, 06, 07), or banks it saying why (BANK-07); see gold.md, "Selling at the house".
- Sold: Vendor's junk.
- Waits where it is: gear (the Gear module judges it, step 10), and an item the client has not loaded (Q-BANK-09: nothing is moved on a guess).
- **The bag rules** (BAG-11, 14, 15, 17; built 11-29): a bag is judged by its slots, not its name (Tailoring's kind and size, Q-BAG-15). Tailoring owns who wears which bag (BAG-10, 12, 16, 17a). A plain bag no module keeps fills its holder's own bank bag slots, the biggest bag into the smallest slot, bound ones too ('bank', BAG-17). An unbound one that would still add slots to anyone (a bag slot by Tailoring's `whom`, or another character's bank bag slot) waits in the bank (BAG-14). A soulbound one none of his bag or bank bag slots needs is vendored (BAG-15), or, with no vendor price, asked about at the bank (BANK-23a). An unbound one nothing takes sells as anything else (BAG-02: Selling asks Bags' `givenUp`). While his bank was never read, a plain bag waits (Q-BANK-08: never on a guess). Quivers and profession bags wait in the bank as before (BAG-11: not pooled).
- **Destroyed** (BAG-29): soulbound weapons and armor, green or lower, that no vendor buys, that Gear judged a spare: the fate 'destroy', and the Quick button's "Destroy X", one stack a press, inside his press (Q-SEC-08). Never a hearthstone, key, quest item or field kit. It waits while an "Open X" or the mage's "Comprehend Scroll" is up (BAG-09).
- **The bank judged as the bags** (BANK-09, 16, 23, SELL-18, BANK-08): openables in the bank are claimed to the bags (not a locked box); of what no module keeps, grey junk, what Selling gives a vendor (what will not sell, BANK-23; a bound bag nothing needs, BAG-15) and what the house said yes to within the hour (BANK-08) come out at the bank for the next vendor or the house. The rest stays (BANK-07).
- **Dead weight** (BANK-23a): what nothing uses, no vendor buys and the house cannot sell (bound, or no price where the price feed covers the market), in the bags or the bank; never blue or better, a key, a quest item, a recipe, an openable, a locked box, his holding bin, the field kit, or gear Gear has not judged. Once each time the bank opens, a window (UI/DeadPanel.lua) lists it, each line with Destroy (one stack a click, in his click), Leave it (never asked again, kept; Undo) and Later (asked at the next bank opening; Undo). A line greys in place, never moves or vanishes; its hover shows the game's own tooltip and why. ArthasForever2's "leave it" choices are carried over.

## Bank (Services/Bank.lua), built 11-28

**Job:** at an open bank, one press takes what the bags are short of and puts away what waits (BANK-10).
- Takes: stock taken from the bank, and claims that ride in the bags, as far as the bank (as last seen) holds them.
- Put-aways: Bags' 'bank' fates, a part of a stack when only some of it goes.
- A stack a step, 0.35 s apart (Q-BANK-06): a whole stack by a use (Q-BANK-05), a part split onto the cursor and laid on a stack of the item with room, else in a free ordinary slot (BANK-10d). Each step checks the bank is open now (Q-BANK-04); a locked slot is tried again 3 times, then skipped; full bags or a full bank stop it and say so (BANK-14, 17).
- Nothing moved one way goes back the other the same visit (BANK-12).
- In a town with a bank, waiting takes and put-aways are an errand (Soon) at its nearest bank; never a trip from the field (BANK-06, 15). A take alone makes the stop (11-29: a craft's "Take X from the bank" waited on a bank row that never came); a stock's take only at its refill mark (FIGHT-12). What comes out only to be sold never makes a stop (SELL-18, BANK-08: while at the bank).
- A press takes the plan's takes and puts away; when the takes need more slots than are free, the put-aways go first (BANK-14a); then, room permitting, what comes out to be sold (SELL-18). A take bigger than one stack goes on with the next stack.
- **The bank grows** (BANK-18, 18a, 19, 20; built 11-29): "needed" means the bank is filling up, fewer than 8 free slots (a setting) or less room than what waits to go in (BANK-19). Then, or once every character carries the biggest plain bag the account's tailor makes (BANK-20), a bag the bag rules gave a bank bag slot is the row "Bank bag slot: X": into an empty bank bag slot in one press, or over a smaller bank bag in one press, its things to free bank slots (then the bags), the empty old bag the same way, then the new bag in (BANK-18a; one move a step, with Foundation/GameTailoring.lua's calls). With no such bag, the cheapest way per slot gained: a bigger bag in the smallest bank bag slot (its price / the slots gained) or a new bank bag slot with a bag ((slot price + bag) / its slots; 10s, 1g, 10g, 25g, 50g, 100g, the next read at the banker; never on Forever's tab bank, BANK-18c). Gold decides (`spend`): a vendor's bag is a stock entry Vendor buys; a house bag is a Buying want, only when his own bag slots would not take it first (BANK-18b); a slot is bought through the game's own confirmation on his press. Bank bag slots are read as Forever's tabs or the Classic slots (BANK-18c).
- Characters' bank read drops what a shutting tab bank answers (Q-BANK-03) and reads again on every bank event (Q-BANK-07).

## Supplies (Services/Supplies.lua), built 11-28

**Job:** food, drink, healing potions, bandages and buff food kept topped up, as stock and claims.
- Food for classes without a heal (FIGHT-01), drink for mana users but the mage, who conjures (FIGHT-02, 07a): a stack in the bags and one in the bank (FIGHT-39).
- The kind (FIGHT-07, 08, 11): the best tier a vendor sells for his level (World's `foodSold`); of that tier the one held most while over half a stack, else the one a vendor that sells it showed (`Vendor.read`).
- Five of the best healing potion he can use (FIGHT-04); five of the best bandage his First Aid makes, for classes without a heal (FIGHT-03). Never bought at the house (FIGHT-03b): from the bank, a vendor, the mail (the alchemist) or made.
- Topped up to full in a city, at half out in the field (FIGHT-12).
- The kinds he carries stay in the bags, never sold or mailed (FIGHT-09); at level 60 a stack of the buff food held most is kept for the buff (FIGHT-05); below 60 the buff food is experience food (below).
- **No vendor food known for his level** (FIGHT-08, built 11-29): the best of that kind he holds counts, the highest level he can eat, then the most held. Food and drink are told apart by the item's use spell (Q-ITEM-24: "Food", "Drink"; Foundation/GameSupplies.lua), else the drink list and the guide's pet foods.
- **Drink on a class without mana** (FIGHT-10), and a mage's food or drink he did not conjure (FIGHT-07a), are sold to a vendor (Supplies' `sells`), never left to wait in the bank for the house; only the house's own yes within the hour sells it there instead.
- **Trickle-down** (FIGHT-40, 41, MAIL-06): food, drink, bandages and an outgrown potion no one of ours makes come by mail from another character that does not use them, into the bags and the bank's stack, only when what he would pay (a vendor's price, else the house's usual) beats the stack's sale value and the 30c stamp (Mail's check); then even what a vendor sells goes. The alchemist's potions are a need and go whatever their value (MAIL-03).
- **A supply to use soon** (FIGHT-42, built 11-29): a potion, food, drink or buff food his class uses and his level reaches within 5 levels waits in the bank, one stack (a 'bank' claim, never sold or mailed); further off it trickles down or is sold. Bags banks every stack of a claimed item, so a second stack is banked too (Bags owns the count).

## Experience food (Services/XpFood.lua), built 11-29

**Job:** below level 60, one stack of the best experience food for his spec, and a reminder to eat it out in the field.
- **What it is** (FIGHT-05a, Q-UNSURE-18): food or drink whose use spell is "Nutritious Food" or "Nutritious Drink" (Well Fed, 5% more experience from kills for 15 minutes), every class alike; a mage's too, only his food and drink for health are conjured (FIGHT-05g, FIGHT-07a).
- **Which** (FIGHT-05b): the best for his spec's stats (Gear's spec; ArthasForever2's sections and Wowhead's stat list, ArthasForever2's Data/XpFood.lua): the lower rank of its stat in his section, then more of it, then the higher level, then the cheaper. No spec known: the higher level, then the cheaper.
- **One kind, one stack** (FIGHT-05f, 12a, 39): the one held most while over half a stack, else the best he can get (held, a vendor's, or priced at the house); a stack in the bags, bought again at half, and one in the bank. Another kind leaves the bags (it trickles down or is sold). It comes from the bank, a vendor that sells it, another of ours (trickle-down, FIGHT-41's check), or, when no vendor sells it, the house on its own live check (`houseBuys`, FIGHT-05e: "the cook's or the house's"; each food counts 0.75 minutes, 15 minutes of Well Fed at 5%, ours).
- **The cook's ingredients** (FIGHT-05c, 05d, 05e): what a leveling character cooks its own experience food from stays in its bags, never sold: the ingredients of a learned Nutritious recipe it can eat when it holds all of them (never a quest's objectives), up to a stack of what they make; never a recipe that takes Mild Spices. With a cook chosen (Cooking's), only the cook.
- **Out in the field** (FIELD-05, 06, 11, 11a, 12, 13, PROF-33a): from the first fight out of a town (or entering a dungeon; a town resets it; kept over a /reload, not a fresh login), below 60, Well Fed gone (read from the buffs out of a fight only, still gone 1.5 s later), not eating, not dead: "Eat X" on the Quick button, the best Nutritious food in the bags for his spec, used by his click (Q-SEC-12); none, but a learned recipe makes one from what the bags hold with a campfire kit in them (or no fire needed), the cook's alone: a red "Make N X" whose press places the kit's campfire, then the executor's "Make N X" (anywhere); else a greyed "No experience food in your bags" ("Next town ...").

## Hunter's ammo (Classes/Hunter.lua), built 11-28

- Anyone with a bow, gun or crossbow carries the best ammo for his level of the kind it fires (FIGHT-15, 16), the quiver or pouch full (its slots times 200), else 400 (FIGHT-17), topped up at any vendor that sells it (FIGHT-18). The ammo in use and the best held are never sold, banked or mailed (FIGHT-19).

## Bag sort (Services/BagSort.lua), built 11-29

**Job:** the game's Clean Up, calmly (BAG-18, 18a; memory bag-sort-calm).
- Only when what the bags hold changed (how many of each item, not where), never on a timer (Q-BAG-12). A counter (vendor, bank, mailbox, house, trainer) closing sorts half a second later, and tries again 2 s and 5 s later when the bags were busy (BAG-18a). A bag opening sorts at most once a minute (a setting; Q-BAG-13: the game's bag functions are hooked at login). Part stacks of one item that would fit fewer slots sort once the bags settle, once for the same contents, at most once a minute (BAG-18a).
- Never in a fight, with an item on the cursor, a slot locked, a counter open, or while a module says it is `moving` things (the Bank's moves). A setting turns it off.

## Looting (Services/Looting.lua, UI/LootPanel.lua), built 11-28

**Job:** room for loot when the bags are full (BAG-19..28).
- "Inventory is full." with a loot window up (Q-LOOT-01): 0.1 s later, the loot that will not go in (not stacking onto a held stack with room, Q-LOOT-04; item slots only, Q-LOOT-05) is weighed against the cheapest stack nothing keeps (BAG-23, rebuilt 12-03: the stack at its best, a vendor's price or the house's usual after the cut; the loot at its reliable worth, a vendor's price or the house's net when it sells at least once a day, DATA-04; a disenchant net is not weighed yet).
- Offered only when the loot is worth more (BAG-20), or is a quest's (BAG-21), or a gear upgrade he can put on now (BAG-19b, Gear's `rewardGain`).
- **Left behind** (BAG-19c, rebuilt 12-03): when what will not go in is all the loot holds (no coin, no other piece), none of it for a quest or an upgrade, and no master looter hands it out, the loot closes by itself (never in gamepad style, OTHER-14f) and a chat line names what was left and why ("worth less than anything in your bags (the cheapest: ...)" or "nothing else in your bags can go for it"). Once a corpse, for 10 minutes: opened again, the window says so with "Move on" only. "Move on" never closes the game's loot window in gamepad style (OTHER-14f).
- A window in the middle of the screen: "Destroy & loot" destroys that stack in his click and takes the loot 0.3 s later (Q-SEC-08, Q-LOOT-03); "Keep instead" (11-29, his decision) spares that stack for this loot window only and offers the next-cheapest stack nothing keeps, or nothing; nothing is remembered once the loot closes (the old saved bin, all of it from "Keep instead", is cleared on load); "Move on" closes the loot. At most 4 destroys a loot window. An "Open X" or "Comprehend Scroll" row is named in the window as a first choice (BAG-09).
- Never destroyed (BAG-24): blue or better, what no vendor buys, bags, keys, quest items, gear, anything a module claims or stocks, his holding bin (BAG-33, Bags'), anything not loaded.
- Bags full out of town with no loot window: the To do button destroys the cheapest such stack, one a press (BAG-28); it waits, greyed, while an "Open X" or "Comprehend Scroll" row is up, which may make the room first (BAG-09). In a town the vendor and the bank make room.
- His key on the To do button presses the Quick row first while one waits (UI-61, Foundation/Game.lua): for that press the To do button carries the Quick row's aim; a mouse click on To do does its own; in a fight the key does the To do's own.

## Openables and camp items (Services/Bags.lua, Services/Camping.lua), built 11-28

- Each item's looks come from the bag slot's own tooltip (Q-ITEM-16a), read once per item and kept, an item that can be locked read every time (Q-OTHER-21); ArthasForever2's learned flags are carried over (Item data's `learned`).
- **Openables** (BAG-08): the first "<Right Click to Open>" stack that is not a locked box is the Quick button's "Open X", one a press, a secure use of that bag slot. Never sold, banked, mailed or destroyed; the bank's come out to be opened (BANK-16, by the looks kept of the item).
- Buff food held only in the bank comes out too (BANK-16: Supplies counts the bank's for its claim).
- **Camp items** (CAMP-01, 03, 09, 10, 11): Forever's own ids (Q-ITEM-13) and anything whose tooltip says campfire: kept in the bags, never sold or destroyed. Flint and Tinder lives in the bank. Making them (CAMP-04, 05, 07) comes with Crafting.

## Pet food (Classes/Hunter.lua), built 11-28

- The pet's diet from the game, else its family (FIGHT-30, Q-SPELL-12); the guide's pet food table says each food's kind and level.
- One stack, one kind (FIGHT-31): when her own food fills the pet, that one stack is both (and of two foods as good for her, the one her pet eats is hers); else the food held most that fills it while over half a stack; else the cheapest vendor food that fills it (FIGHT-33). A food fills the pet within 5 levels of it (FIGHT-32). Never sold, mailed or banked.

## Stones and kits (Services/StonesKits.lua), built 12-04

**Job:** weapon stones, armor kits and a tank's shield spike: carried, made or bought, put on with a click (OTHER-08, 08a, 08b, 08d, 08e, UI-43; ArthasForever2's Rules/Fight.lua and Rules/Field.lua rebuilt).

- **Who:** warriors and rogues; paladins (Protection, Retribution), shamans (Enhancement) and druids (Feral) by Gear's spec. Stones not for shamans and druids, nor a rogue from level 20 (poisons). The spike only for a tank: a Protection warrior or paladin (OTHER-08d).
- **The carry:** the best stone each hand's weapon takes (edged: axes, swords, polearms, daggers; blunt: maces, staves), 5 a hand; a kit for each chest, legs, hands and feet piece with nothing on it (its link's enchant); one spike for a bare shield, at most a tenth of his gold unless held. The best is the highest level he can use and get (held, a vendor's, the house's usual price, or one of ours makes it); held ones as good count.
- **Getting it (OTHER-08e):** bought (vendor, else the house: Buying's `houseBuys`), or made by one of ours when the parts (5g a part with no price) plus a 30c stamp for another's are cheaper. The maker's `crafts` make it in a city, first a part he makes himself; his parts are his `stock` (bank, vendor in a city; the others mail theirs, never a vendor's); what he made for the others is claimed (count 0) until Mail sends it to them, whose `stock` asks it by mail.
- **The buttons (UI-43):** a kit on the first bare piece ("Armor kit"), a stone on each bare hand ("Weapon stone", the hand's temporary enchant read), a spike on a bare shield ("Shield spike"): each a macro `/use <item>` then `/use <slot>`. OTHER-08a: a piece clicked is passed over 15 s; 08b: when the kit is still in the bags 8 s after the click, 30 minutes while the same piece is worn. A stone's or spike's click is looked at again 4 and 8 s later. Characters' worn signature includes each link's enchant, so a kit landing is said.

## Left for later steps

- Quest items in the bank trimmed to the log's count (BANK-23): Quests' claims have no count yet.
- Quivers and profession bags (herb, enchanting, soul): not pooled (BAG-11); they wait in the bank until a rule for them is built.

- White gear to a vendor (SELL-02), bound gear and recipes (SELL-03, 04): the Gear and crafting modules. Selling at the house is built (gold.md).
- Mailing Light Feathers to the mage and locked boxes to the rogue (BAG-38, BAG-32): their class modules. Camp items go by Camping's mail stock; recipes by Mail itself (MAIL-07, gold.md); bags by Tailoring's own letters.
- Gear's fates (wear, outgrown): Gear, step 10. Making camp items, poisons, bandages and potions: Crafting, step 11.
