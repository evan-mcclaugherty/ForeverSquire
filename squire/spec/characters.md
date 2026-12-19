# ForeverSquire Characters and the class modules (build step 7)

## Characters (Services/Characters.lua)

**Job:** who each character is, where it stands, and what it holds and knows.

**Reads** (the game adapter's Foundation/GameBags.lua and GamePlayer.lua, ported from ArthasForever2's Game/Readers.lua):
- his facts at login, on experience, rest, money and zone changes, and half a second after a level-up;
- the bags 3 s after entering the world (Q-BAG-14), then a frame after each BAG_UPDATE_DELAYED;
- the bank only while it is open, half a second after it opens (Q-EVT-13), and on its changes; Forever's bank tabs as Bagnon reads them (BANK-17a, 18c);
- worn gear on equipment and durability changes (OTHER-08a: a kit or enchant changes the link);
- skills and spells on their changes.

**Switches**, each character's own: Resting (OTHER-09: nothing is made, gathered, saved or sent for it) and Banker (only buys and sells at the auction house). Who levels a profession is that profession's own switch (PROF-02, step 11), never a role here (OTHER-10).

**Carried over:** ArthasForever2's last read of every character (identity, where, bags, bank, gear, skills, spells, mailbox, transit, proficiency, gear spec), so the account is known before each character logs in again.

**Asks:** `me`, `char (key)`, `all`, `bags (key)`, `bank (key)`, `equipped (key)`, `skills (key)`, `spells (key)`, `count (item, where, key)`, `free (key)` (general bag slots only, BAG-25), `skill (name, key)`, `knows (spell, key)`, `resting (key)`, `banker (key)`, `bankOpen`.

**Announces:** `Characters.levelUp`, `Characters.changed`, `Characters.bags`, `Characters.bank`, `Characters.equipped`, `Characters.skills`, `Characters.spells`.

## The items contract

Every module that cares about an item says so in one of two asks. Bags, Bank, Vendor, Mail and Crafting (step 8 onward) act on what they say; no module moves an item another module claims.

**`claims (key)`**: what a module claims of a character's items: `{{item, count, where, why, never}}`.
- `item`: an item key ("id" or "id:suffix") or an id (every suffix).
- `count`: how many are claimed; nothing means all of them.
- `where`: `'bags'` (it must ride in the bags), `'bank'`, or `'any'`.
- `never`: what may never happen to it: a list of `'sell'`, `'mail'`, `'bank'`, `'destroy'`.

**`stock (key)`**: what a module wants a character to hold, and how to get it: `{{item, bags, bank, refill, get, why, urgency}}`.
- `bags`: how many in the bags; `bank`: how many more in the bank.
- `refill`: topped up when the bags hold this many or fewer (nothing means whenever short).
- `get`: the ways, in order: `'bank'` (taken out), `'vendor'` (bought), `'make'` (crafted), `'mail'` (sent by another character).

## Class kit (Classes/Kit.lua)

**Job:** what every class carries: its spells' reagents, and its class quests.

- **Reagents** (FIGHT-36, 36a, MONEY-02g): the reagents his known spells ask for, as each spell's own tooltip says ("Reagents: Rune of Teleportation"). A stack of each rides in the bags, all of each is kept there, never sold, mailed or destroyed. Bought after his spells. A reagent another class module keeps by its own rule is left to it: Shiny Fish Scales are the Shaman module's (BAG-39).
- **Class quests** (QUEST-29): a quest QuestieDB gives only to some classes, his among them, is wanted as soon as the game offers it to him. Its pickup is a Now row at its giver.

## Rogue (Classes/Rogue.lua, UI/PoisonChooser.lua)

**Job:** poisons, Flash Powder, Thieves' Tools, locked boxes, Lockpicking and the Poisons skill, and the poison reminder.

- **Thieves' Tools** once he can pick locks: one, always in the bags (FIGHT-22).
- **Poisons** from level 20 (SKILL-05): a stack of every poison he can use, the best rank for his level (FIGHT-23); a stack in the bags and a stack in the bank, the bags refilled from the bank, made again when the bank's is used up (FIGHT-24). No vendor sells poisons on Forever: they are made (FIGHT-27).
- **Flash Powder** once Vanish is known: a stack in the bags, one in the bank (FIGHT-25).
- Poisons, Flash Powder and Thieves' Tools are never sold, vendored, mailed or destroyed (FIGHT-26).

**Locked boxes** (BAG-32, 32a, 32b). Bags leaves every box that can be locked to this module, picked or not.
- Each slot of a box in his bags is read from its own tooltip, every time the bags change. So a picked box is never held with the locked ones of its kind (32a). Its "Requires Pick Lock (N)" is kept for the account.
- A rogue picks every locked box at once, anywhere: "Pick the lock: X" on the Quick button casts Pick Lock on that slot. A picked box is "Open X" on the Quick button, for whoever holds it.
- After a Pick Lock goes through, the slots are read again 0.5 s and 2 s later, and 0.3 s after a loot window closes (32b).
- A box waits in the bank only when the game refused it (its red error naming the skill, with the cast failing within 1.5 s) or when his Lockpicking is under what it needs. A refused box is tried again at his next level.
- Another character's locked box goes to the rogue whose Lockpicking opens it, else the one with the most Lockpicking. Never a Resting one, and only of the holder's side. It stays in the holder's bags, never sold or banked, until Mail sends it (the rogue's stock by mail). One in the holder's bank is taken out at the bank to be mailed.

**Lockpicking** (SKILL-11, 11a, 11b, 11c; his list of spots, carried from ArthasForever2's NodeData).
- Raised only for what it opens, when his level allows it (5 x level). Targets: Heavy Bronze Lockboxes 25, Iron 70, Strong Iron 125, Gnomeregan's door 150, Steel Lockboxes and Scarlet Monastery's doors 175, Reinforced Steel and up 225, Blackrock Depths 250, Scholomance 280, Stratholme and Dire Maul 300.
- At the level a target opens, under its skill, the line names the spot of his list for his skill. The spot on his continent comes first, and of a row's spots the one whose best boxes he can open: "Lockpicking to 125: Lake Everstill, Redridge Mountains up to 110".
- "Up to" is the first of: the target, where the spot's boxes stop giving skill (100 over their need; the Slag Pit to 275 on Forever), where a better spot of the row opens, and where his list's next place starts.
- Under the spot's levels it says "Lockpicking to 70: Alther's Mill from level 16" and points nowhere. Between targets there is no line. At a spot of his list with nothing due: "Lockpicking done for now: next 150 at level 30".
- Its why gives every spot of the row with its map position and its zone's levels, and the next target.
- A line out in the world: in a town only at a spot of his list. Away from the spot it is Someday, pointing at the spot. In the spot's zone it is On the way, near, so it shows while he picks there.

**The Poisons skill** (SKILL-04, SKILL-01).
- Poisons is kept ahead of the trainer's lessons due within 2 levels, never past the cap.
- It is raised by the cheapest point among his Poisons window's learned recipes that are orange or yellow (never green, PROF-14). A part held counts at what a vendor pays for it. A part to buy counts at the cheapest vendor's price, else the house's. A part with no price counts as 5g and is never bought on a guess.
- At most 20 makes a visit (PROF-07), and only the whole makes his bags, bank and gold above the reserve cover.
- When the point is the same poison as the kit's make, it rides on that row. Otherwise it is a row of its own that stops when the recipe turns green. Its parts join the kit's in one stock.

**The reminder and the chooser** (FIELD-05..10).
- From the first fight out of a town, or at once in a dungeon, a hand with a weapon and no poison puts "Poison your main hand" (or both hands) on the Quick button. Each hand is tracked, so it comes back when one wears off. A town resets it, and the hands skipped. No poison in the bags: a greyed "next town" row.
- The row's press opens the chooser (FIELD-08; built 11-29 at his pick, in place of a one-press row a hand). It asks hand by hand, main hand then off hand.
- It lists every poison he holds that his level uses, each line's best rank first, with last time's pick for that hand marked.
- Each poison is one of the adapter's secure buttons ('Poison 1' to 'Poison 8'), armed by this module with "/use <poison>" then "/use 16" or 17 (Q-SEC-18). So the poison goes on inside his click.
- Skip leaves that hand bare until the next town. Later closes it, and the row stays. Pressed in a fight, it opens after the fight (Q-SEC-13).
- After a pick, the next hand is asked half a second after the cast ends, else 5 s later (FIELD-09, Q-SPELL-11).
- The window (UI/PoisonChooser.lua) only places and dresses the buttons, shows what `Rogue.chooser` says, and sends `Poison chooser.skip` and `.later`. It shows, hides and changes only out of a fight.

**Not built here:** the Quick button's orange pulse for the poison row and its red edge for an urgent row (FIELD-05, FIGHT-18a) are the Companion's to draw. Cheap lockboxes at the house (SKILL-11, ours) are the house page's.

## Mage (Classes/Mage.lua)

**Job:** conjured food and water; the mage's feathers and scrolls.

- A mage buys no food or drink for health; he conjures it (FIGHT-07a). When the bags hold less than a stack of his best conjured water (or food), the Quick button conjures it.
- Light Feathers go to the mage, never sold or destroyed (BAG-38; the mailing comes with Mail).

## Shaman (Classes/Shaman.lua)

**Job:** totems, and the Shiny Fish Scales for Water Breathing.

- A shaman's totems stay in its bags: one each, never banked, sold, mailed or destroyed (FIGHT-35).
- **Shiny Fish Scales** (BAG-39) go to the shaman: the highest-level one not resting, of the holder's side.
- He keeps one stack in his bags, never sold or mailed, out of the bank or the mail when his bags hold fewer. What is past the stack waits in the bank: Bags banks what is over a claim's count.
- Every other character mails its scales to him while he holds less than a stack (bags, bank and on their way counted). Until 5 wait, or what he lacks, they stay where they are, never sold. Then they ride in the bags, never sold or banked, until Mail sends them, whole stacks up to what he lacks.
- Once he has his stack, the others' follow the other rules.

## Hunter (Classes/Hunter.lua)

**Job:** ammo, the pet and its food.

- The pet's diet is read from the game (FIGHT-30). Food the pet eats is never sold, mailed or banked. One stack of it rides in the bags (FIGHT-31).
- The pet's food to buy is the cheapest that fills it by what a vendor asks him (World's price, with his measured vendor discount). Only when World prices none of them does it go by what a vendor pays for it (FIGHT-33).
- Ammo (FIGHT-15 to 18) is the best a vendor sells for his level, of the kind his bow, crossbow or gun fires. It fills the quiver or pouch, else 400. Vendor buys it at any vendor that sells it.
- The ammo in use, the kind bought and the best kind held are kept in the bags, never sold, banked or mailed (FIGHT-19). Ammo is never gear: Bags gives it the ways out, not the Gear module.
- **Better ammo** in the bags than the ammo slot's (by the level each is used from) is "Put X in your ammo slot" on the Quick button: a use of its biggest stack (FIGHT-20).
- **Weaker ammo** than the slot's goes to a vendor, whatever the house would pay (FIGHT-21, 21a): Selling steps aside and this module's `sells` gives it the vendor. One no vendor buys and the house has no price for is "Destroy X" on the Quick button in a town, a stack a press, inside his click.
- **One stack left** (FIGHT-18a, FIELD-02's one exception): out of a town, with his usable ammo down to one of the game's stacks, "Ammo: 1 stack left" is a Now row at the nearest seller of his side. A non-hunter whose full is one stack is warned at a quarter of it ("Ammo running low").
- Pet training (TRAIN-12) comes with Training.

## Hooks in other parts' files (11-29)

- Services/Bags.lua: a box that can be locked is never Bags' openable claim nor its "Open X" row (BAG-32, 32a); ammo is never gear (FIGHT-21).
- Services/Selling.lua: weaker ammo a vendor buys is not Selling's to sell (FIGHT-21a).

**Tests:** squire/tests/test_rogue.py, test_hunter.py, test_shaman.py (fakes: fakeclasses.lua, a slot's own tooltip by its slot), and the class tests in test_characters.py.
