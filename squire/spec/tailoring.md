# ForeverSquire Tailoring: bags for every character (Services/Tailoring.lua)

Built 11-29. JOBS.md gives Tailoring the job "Bags for every character" (BAG-12, BAG-13). Ported from ArthasForever2's
Rules/Prof.lua (P.bagPlan, P.bagBuy), Rules/Bag.lua (B.allocate, B.bagKind, B.bagSize), Rules/Bank.lua (BK.bagPrices)
and Game/ExecItems.lua ('equip-bag', 'bag-move', 'bag-off', 'swap-bag'). The bag rules JOBS.md lists under Bags that it
needs (BAG-10, 11, 16, 17, 17a) were never ported to FS's Bags module, so this module carries them for the bags it plans.
The game calls are in Foundation/GameTailoring.lua.

**Job:** every bag slot on the account holds the biggest bag the account can get it, made by the account's tailor, or
bought when that is cheaper; each spare reaches its owner and goes on.

## What a bag is

- A bag's kind is read from the client: a plain bag is class 1, subclass 0; a reagent bag class 1, subclass 11, or its
  tooltip reads "N Slot Reagent Bag" (Q-BAG-03). Herb, soul and other bags are special, and quivers are the ammo's: never
  pooled with plain bags (BAG-11).
- A bag's slots: a worn copy first (its real size, kept for the account), then its tooltip ("N Slot Bag"), then the
  guide's size; a guide size is never kept (Q-BAG-15: Forever made some bags bigger, a Red Linen Bag holds 8).
- Bags are judged by slot count, never by name, one price per size (BAG-11).

## Who gets which bag (BAG-10, BAG-16)

- The slots: each playing character's four bag slots after the backpack, empty or holding a plain bag (never a quiver
  or a profession bag, Q-BAG-05), and its reagent slot apart. The account has a reagent slot when the client says so
  (NUM_TOTAL_EQUIPPED_BAG_SLOTS reaches Enum.BagIndex.ReagentBag, Q-BAG-01), or once any character's reagent bag was
  read. A character whose bags were never read has no slots yet.
- The bags held: every unworn bag in a character's bags and bank (as last seen), in his own mailbox (as last read), and
  on its way to it (mailed by Mail, the Job board or this module, or bought at the house: BAG-16).
- A character's own bags fill its own smaller slots first, the biggest bag into the smallest slot; of equal slots, the
  one holding the fewest things (BAG-17a). Then each spare unbound bag in a bags or bank goes to whoever it adds the
  most slots to (an empty slot before a smaller bag), the higher level on a tie, then the name (ours) (BAG-10).
- Playing characters only: never a Resting one (MAIL-30), only his side, and never a second record of the one he
  plays under another realm (OTHER-15).

## Making them (BAG-12, BAG-13)

- The tailor: whoever of ours has learned the biggest plain bag (and, apart, the biggest reagent bag) in Tailoring,
  read from his Tailoring window in ForeverSquire, else from what ArthasForever2 read of it (Craft routes carries that
  list; Forever's recipe list gives each recipe's product and parts); of the same size, Tailoring's leveler first.
  Never assumed: no window read and nothing carried means no tailor.
- The tailor makes that bag for every slot on the account still smaller than it, after the bags held and on their way
  and the bags being bought (BAG-12); reagent bags the same way, one for every smaller reagent slot (BAG-13).
- The crafts go through Professions (`crafts`): "Make N Red Woolen Bag", in a city only (PROF-01a), on his press; with
  his window unread, "Open Tailoring: make ...". The why says whom they are for.
- The parts (PROF-20): a part the tailor makes itself (a bolt from its cloth) is made one level down, only as far as the
  bags can be made this visit, the bag's other parts held or sold by a vendor (PROF-20a), and never bought. His parts
  ride in his bags and are never sold (PROF-40); the bank's are taken out; a vendor's part is bought in a city; a part
  no vendor sells comes by another character's mail (MAIL-06), else from the house when none of ours holds any.
- While the 150 push runs (Crafting Mode), no bag is made for anyone (MONEY-02c: "everything goes on hold"); the tailor
  sees a Someday row "Make N bags for your characters", waiting for the push. Buys, letters and putting bags on go on.

## Buying them instead (BAG-12a, MONEY-13b, 13c, PROF-21, AH-55)

- The character playing buys for every plain bag slot on the account, with its spare gold (Gold's spendable: never the
  reserve). Of the sizes sold, bigger than the tailor's or cheaper than making it, the one that adds the most slots for
  that gold, the bigger on a tie, the smallest slots first. Prices: the cheapest bag of each size, a vendor's unlimited
  price or the house's usual, among the bags the account wears or holds and every bag the guide knows.
- A character under level 10 is set up first: its empty slots only (MONEY-13b, 13c), ranked before everything but the
  reserve. A bigger bag over one it already wears is an ordinary buy.
- A house buy goes to Buying (`houseBuys`), checked and bought only on the house's own answer; a bag no bigger than the
  tailor's is capped at the parts' cost, so it is crafted again once the house asks more (PROF-21). A bag the house had
  none of this visit is no house buy, so the slot goes back to the tailor (AH-55).
- A vendor's bag is asked of Gold (`spend`) and stocked for the vendor once Gold pays; Vendor buys it at the nearest
  vendor of the town that sells it.
- Minutes for Gold (ours, adjustable): MONEY-13b's buys 1,000,000 (first); otherwise 10 minutes for each slot a buy
  adds.

## Getting them to their owner (BAG-10, MAIL-03, 19a)

- The holder of a spare mails it to its owner: one letter to each, "Mail 4 Red Woolen Bag to Corwin Coinpurse", sent from
  the mailbox on his press, 30c a bag (a bag fills a need, so it goes whatever its sale value). The bags ride in his bags
  until then, never sold, banked or destroyed; one still in the bank is taken out by the Bank row first, and the letter
  waits until then (one letter, one stamp). Bound bags are never mailed (MAIL-08). A bag bought at a vendor is mailed
  too (BAG-12a: bought by the one playing for all).
- A letter sent counts as the receiver's at once, until it opens its mailbox (MAIL-27, Q-MAIL-15).

## Putting them on (BAG-17, 17a, UI-61)

- His own bigger bag in his bags is the Quick button's "Put on X", the most slots gained first; never in a fight. Into
  an empty slot it is picked up and put in the slot (PutItemInBag); a refused drop is put on the way his right-click
  does, never with a counter open (Q-UNSURE-10, UI-41).
- Over a smaller bag one press does it all: each thing in the old bag goes to a free slot of another ordinary bag (the
  open bank's after them), one move at a time once the last has landed (Q-BAG-07..11), then the empty old bag the same
  way, then the new bag in its place. With fewer free slots than what it holds plus the old bag, the row is a bank stop,
  "Put on X at the bank: N more free slots needed". The old bag then follows the bag rules like any other spare.
- His own bigger bags in the bank are taken out by the Bank row to go on.

## What it keeps (claims, stock)

- Own bigger bags: kept in the bags, never sold, banked, mailed or destroyed. Spares for another: kept in the bags for
  the letter, never sold, banked or destroyed. The tailor's parts: never sold.

## When it works it out

- Only when something it reads changes: bags, banks, skills, a window read, the routes built, Crafting Mode, purchases
  on their way, the mailbox and the bank opening or closing, a fight starting or ending, prices (a scan, a house check,
  a pass, a vendor's list, a new visit), and his gold where bags are bought (a town or an open vendor). Never on a timer.
  A burst of changes is one build a frame later; the guide's bag prices are kept until a price moves.
- Gold hears of it only when its asks changed (`Tailoring.spendChanged`), Professions only when the crafts changed
  (`Tailoring.crafts`).

## Asks

`crafts (key)`, `stock (key)`, `claims (key)`, `houseBuys (key)`, `spend (key)`, `whom (item)` (whom a bag would add
slots to now, the most first: for the tooltip's UI-34), `kind (item)`, `size (item)`, `plan`, `debug`.

## Added to other parts for it

- World (Plugs/GuideData.lua): `bags`, the guide's bag sizes.
- Craft routes (Services/CraftRoutes.lua): `carriedRecipes (char, prof)`, ArthasForever2's carried list of a
  character's learned recipes.

## Not here

- The bank's own bag slots (BAG-17's bank part, BANK-18..20) stay the Bank's; BAG-14 (an unbound bag that adds slots is
  never sold) is Selling's, which never sells a bag; BAG-15 (a useless soulbound bag vendored) is not built.
