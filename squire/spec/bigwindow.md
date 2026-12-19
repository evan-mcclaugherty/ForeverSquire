# The Big window (UI/BigWindow.lua), built 11-29

**Job:** the big window and its pages: the house's work, each craft's route and the 150 push, places and trainers to go
to, making money and the dungeons. Ported from ArthasForever2's UI/Window.lua, HouseTab.lua, Browse.lua's Places,
Professions.lua and DungeonsTab.lua (UI-15, UI-28 to UI-32, AH-25, AH-26, AH-28a, AH-57, UI-08e, PROF-68, PROF-70,
QUEST-10b).

**What it is:** a movable window, 760 by 520, over the world's frames (strata HIGH); Escape closes it. Its bar drags it and
holds its title, the six page tabs (House, Professions, Vendors, Three Corners, Make money, Dungeons) and Close. It only shows what the modules answer and announce, and sends only clicks.
It keeps only its own looks, for the account: where it sits and the page open. Nothing else of it is saved.

**Opening it:**
- By hand: "Big window" in the Companion's mode menu, or `/fs window` (`/fs window vendors` opens it on a page: house,
  professions, vendors, money, dungeons). A second time closes it (UI-17).
- By itself at the auction house, on the House page, beside the game's own house window (UI-15). A neutral house never
  opens it (AH-63: Auction's `houseOpen`). Opened by the house, it closes with the house; opened by hand, it stays.
- It redraws only when a module announces what its page shows changed, once a frame at most, and only the page shown.
  It runs no timer of its own.

**Every text** has its width and stays inside its window; a long one is cut short with "..." and its full words are on
the hover (11-28). Prices are right-aligned in their own column and counts are short, 236k (UI-30).

## House (UI-28)

- Only the house's work, one line an item, in columns: Action, Item, Qty, Each, Total, Why.
- The posts first (AH-04: selling pays for the buys): what Bags gives the house, which is what the house's own check
  within the hour said yes to (AH-01, CITY-20), the most worth first as Selling posts them, at Selling's price and count
  (its `sells` answer: "Post 6 Linen Cloth, 1s 10c, 6s 60c", AH-09, AH-24).
- Then the buys and flips: Buying's wants with each one's plan (search, price, buy, waits for gold, passed). Two plans
  wanting one item are one line.
- Then, at the house, the stuck listings to cancel (Relisting's rows, AH-26), and what is still being checked, the one
  searched now first (House checks' `checking`, AH-28a).
- The head says where the house stands: the checks left (AH-27), else the scan's status (AH-37, 38).
- At the house the line the To do button presses next is lit: Selling's post, Buying's want or Relisting's cancel, as the
  Director's top row names it. When the top row is no house row, the foot says what To do does first.
- A waiting line says why, in its owner's own words: the checks first (AH-27), the scan (AH-34), the house answering
  (AH-42), posting first (AH-04), gold (MONEY-20), next visit (AH-57).
- A click on a post skips it this visit; a second click brings it back (AH-25). It goes to Selling as `Selling
  panel.skip`, which Selling already takes. A click on a buy does the same through Buying (`Buying panel.skip`, AH-57):
  the want is passed "skipped by you" for the visit, greyed on To do and never the button's, never said again at closing
  (AH-64: his own), and a price held for it is let go (never while a purchase is in flight, Q-AH-29). A post or a buy
  the house passed for its own reason only says why. A click on a stuck listing leaves it to run this visit; a second
  click brings it back (AH-26, `Relisting panel.leave`). A click on a check only says where it stands.
- Rows never vanish on a click: a post or a buy skipped, or left for the visit for any reason, stays where it was,
  greyed with why (UI-08e), until the visit ends. Each click says so in one chat line. The order stays: posts, buys,
  cancels, checks, each in the order first seen.
- Away from the house, the next visit: the posts the house said yes to within the hour, every want with where its plan
  stands, and what the next visit checks (the bags' and the bank's things worth posting, a possible flip). Nothing is
  lit there.

## Professions (PROF-68)

- On the left each profession a character levels (Craft routes' routes and the push's), the push's first, then the
  crafts, Cooking, First Aid (PROF-04f); its name, the character and its skill.
- On the right the one picked: its route from the skill now to its end, by Craft routes' own route (the push route to
  150 for a character the push holds, PROF-70):
  - the gold: up front to 150 for the push (what is held counted free, and the part that could be gathered), the parts
    and lessons to 150 and to its end, and what comes back from sales his scans confirmed;
  - what his own crafts give a craft, once measured (PROF-61a);
  - the stretches with their crafts, colours and gold, a green-only stretch in red (PROF-62b);
  - the rank trainings and the lessons and patterns learned on the way, before the stretch each falls in;
  - where it is stuck, in red;
  - the materials the rest takes, the 12 most gold first: how many, how many are held, where the rest comes from (the
    house, a vendor, gathered, held only) and each one's price; one nothing sources is red.
- The 150 push (MONEY-02b): while Crafting Mode stands, its crafter's legacy crafts read "The 150 push" and every other
  craft "Waits for the 150 push: Ashgrove's Alchemy 77 to 150 come first". With it off, the character the push would take
  first reads that its To do offers Crafting Mode (JOURNEY-06).

## Vendors (UI-32)

- On the left the kinds: Places (mailbox, bank, auction house, repair, flight master, innkeeper, a hunter's stable
  master), Trainers (class trainer, profession trainer, weapon master, a hunter's pet trainer), Vendors (the closest
  vendor, UI-44b; food and drink, a hunter's ammo, a rogue's poison supplies, a caster's class reagents, trade supplies,
  fishing supplies, weapons, armor, bags).
- The profession trainer has its picker: the twelve professions, the one picked lit, his first profession to start with.
- On the right the kind's places, nearest first: yards, minutes (Travel's), name and where (zone and coordinates).
- Where his characters met an NPC it stands where they met it (DATA-14, in white); the rest is QuestieDB's and the
  guide's (in grey), of his side and the neutral towns. A neutral auction house is left out (AH-63).
- The trainers: the guide's trainers of the profession, class (TRAIN-06: "Mage Trainer"), weapon or pet, and QuestieDB's
  NPCs of his side titled for it.
- A click pins the place: Find makes it his own errand, "Go to X", urgency Now, asked (`Big window.pin`), which the
  arrow and Trips lead to (Shortest Path for a far one, ROUTE-12), until he arrives or presses Stop (UI-25, UI-39). A
  chat line and the page's last line say where it is and how far.

## Three Corners (UI-47, the Merchant's Favor page)

- What the Commerce Authority sells for Merchant's Favor: every recipe Forever's list says is bought with Favor (Recipe
  data's `fav`) whose price a vendor showed (Merchant's Favor's `offers`: his own reads at the vendor, CRATE-22, over
  ArthasForever2's). The cheapest vendor's price counts.
- On the left the crafts (Leatherworking, Tailoring, Blacksmithing, Engineering, Alchemy, Enchanting, Cooking, First Aid,
  Fishing, Other), each with how many it has. His pick shows; else the first with items that the character playing has;
  else the first with items.
- On the right, under a header per group of what it makes (Head to Boots, Rings, Weapons, Bags, Armor kits, Potions and
  elixirs, Food, Reagents and parts, Not loaded yet...), each one cheapest first, in columns:
  - its standing (guessed from its vendor's price tiers, CRATE-20);
  - who knows it, else who has its craft, else "No X here". Characters sharing a first name are named by their last;
  - the gold a day its product earns and the days its Favor takes to pay back, from Merchant's Favor's gold-first list for
    the character playing (CRATE-19a); "Binds: yours only" for a product that binds on pickup;
  - the character playing: Known, Can buy, N short, Needs Friendly, or Favor not read;
  - its Favor cost.
- The header: the character playing's Favor and standing (CRATE-18).
- A click says where it is sold, in Merchant's Favor's own words ("30 at Stondry Darkhammer (Friendly); you have 45").
  Alt-click leads to its vendor, as a pin through Find (UI-38).
- With no price read yet: "Visit a Favor vendor at Three Corners to fill this list".
- A name not loaded is asked for (Item data) and drawn when it comes (`Item data.loaded`).

## Make money

- His gold an hour (Gold's `rate`, over his last 10 played hours; gold mailed between his characters never counts), or
  that it is not measured yet.
- What is kept and never spent (the reserve: his next spells and repairs) and what is free to spend.
- Gold's plan: what gold pays for, the most minutes saved a copper first, each with its gold, the minutes it saves and
  whether it is paid or why it waits (needs by value, 11-28).
- The crafts to sell, one line a crafting profession (Crafts to sell's `board`, MONEY-29b): its best craft (how many, who
  makes it, the gold its parts take, the profit today and at which amount of work: buy all, make parts, also gather), or
  "no craft to sell". While the 150 push runs it says the crafts wait for it (PROF-41b).
- The flips planned at the house, with their gold and profit (AH-58), and the vendor flips (Flips' `vendorFlips`,
  AH-61): "Buy 5 X from Vendor", its gold and profit; a click leads to the vendor.
- "Open the Make Money board": the board itself (UI/MoneyBoard.lua, MONEY-29), never a second copy of it here.
- "Plan a gathering run": the run planner's own window (Run planner and Run window, FARM-31), as `/fsrun` opens it.

## Browse (UI-28c, 12-07)

- Every item a vendor of his side sells (World's `soldItems`) and every item the feed has a usual price for (Prices'
  `keys`, the plain key), read once a session when the page first opens, a few ms a frame, never loading an item.
- Left: the category tree (the game's classes and subclasses, armor by type and slot), "All items" first.
- Over the list: a search box, Vendors / Auction house / Usable (Gear's `canWear` and his level), a level range.
- Columns Price (the cheaper of World's `vendorPrice` and the house's usual), From, Name, Level, Sells a day; a head
  click sorts, again reverses.
- A click shows the item under the list: its prices and its vendors nearest first (World's `vendorsOf`, `priceAt`),
  a click on one pinned (UI-32); Alt-click on a line pins its nearest vendor (UI-38).
- Find's item results end with a line opening Browse at the words (`Find.browse`).

## Dungeons (QUEST-10b)

- On the left each dungeon of his side that starts no more than 10 levels over him (Dungeons' board), with its levels and
  how far along it is ("3 of 6 in the log", "ready", "all done").
- On the right the one picked: its range and the level it is best at, its entrance, the runs made (QUEST-10f), each of
  its quests he can take with where it stands, and its bosses in the order of the run (QUEST-10e).
- Entrance leads there, as a pin through Find (UI-44a).

## Not here (UI-29, and what waits)

- No gold history and no characters overview (UI-29).
- The companion stepping aside at the house (UI-15) and the window's own house button (UI-28: "its button presses only
  these"): the To do button on the companion is the one press there; the page lights what it presses next.
- The patterns hunted at the house (PROF-69): not built in Craft routes yet.
- Dungeons' Go (QUEST-10c) and the quests each boss serves: not asks of Dungeons yet.
- Three Corners lists only recipes: what else the Favor vendors sell (tabards, bags) has no ask that lists it (Merchant's
  Favor answers `offers` an item at a time). ArthasForever2's "Write my ad" for enchants (MONEY-28) waits for the
  channel reads.

## Edits outside its own files

- The toc: `Foundation/GameBigWindow.lua` (the game's house window to sit beside, UI-15; the Alt key, UI-38) and
  `UI/BigWindow.lua`.
- Buying: `Buying panel.skip` (his skip of a buy, as Selling's).
- The Run planner: `Big window.plan` opens it, as the Money board's "Plan a run" does.
- The Companion's mode menu: "Big window" (`Companion.window`).
- Debug's `/fs`: `window [page]` (`Debug.window`).
- Find: `Big window.pin` is his errand, as a pick of its own.
- The Money board: `Big window.money` opens it.
- World (`Plugs/GuideData.lua`): `met (kind)` and `kind (k)`, read-only.

**Tests:** `squire/tests/test_bigwindow.py`: every page builds and draws, opened from the Companion's menu and
`/fs window`, the page kept; the window opens at the house and closes with it, never at a neutral house; the checks
first, then the post in columns, lit; a click greys a post in place and a second brings it back; the next visit's list
away; a buy's line with its price, lit; a click greys a buy in place and a second brings it back; the Vendors page
nearest first and a click that pins; the trainer picker; a route stretch by stretch with the 150 push; Three Corners by
craft with its cost, standing and "Can buy", a click in Merchant's Favor's words and Alt-click to the vendor; the Make
money page's line a profession, a vendor flip leading to its vendor, and the run planner opened; the dungeons in reach
and the entrance pinned; every text inside its window, no column over another; no timer of its own.
