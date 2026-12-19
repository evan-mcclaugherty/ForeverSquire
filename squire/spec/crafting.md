# ForeverSquire crafting (build step 11): Professions, Craft routes, Crafting Mode, the Job board

Ported from ArthasForever2's Rules/Routes.lua (the route engine), Rules/Push.lua (the 150 push), Rules/Prof.lua (who
levels what, the hold), Rules/Recipes.lua (where a recipe is learned), Game/Professions.lua (the windows), Game/ExecCraft.lua
(the craft press) and Game/CraftMode.lua (Crafting Mode and the job board). Built 11-28.

## Professions (Services/Professions.lua, Foundation/GameCraft.lua)

**Job:** the profession windows: what each character knows and makes, its skill-ups, and making a recipe on his press.

**The windows** (PROF-37, 39; Q-CRAFT-01..20, Q-EVT-06..09, 13):
- A window is read a second after it shows (Q-EVT-13), and half a second after a burst of list updates settles (Q-EVT-06), never while a craft casts (Q-EVT-07).
- Only the modern trade-skill API (Q-CRAFT-01). The open window's profession: the child's info, else the base's, else the old call (Q-CRAFT-18). Smelting is Mining; the Poisons window is Poisons (Q-CRAFT-20).
- A window is named by its first recipes when a saved book holds them, else by the products' votes (Forever's recipe list says which profession makes each), else the client's name. A list sharing nothing with its named book, or a shorter one, waits 3 s (Q-CRAFT-05, 06).
- A full read only when something moved: skill, cap, recipe count, a colour, or (once in 5 s) the learned count (Q-CRAFT-10). An empty list never replaces a book (Q-CRAFT-19).
- Each recipe: name, product, how many a craft makes, learned, the window's own colour (Q-CRAFT-04), its skill-ups, the reagents it uses up (Q-CRAFT-07), its tools and the place to stand (Q-CRAFT-08, PROF-53), a Camping header (Q-CRAFT-09, CAMP-02), its cooldown (Q-CRAFT-24). An unlearned recipe keeps only its name, product and colour, so the saved file stays small.
- Chat says only a recipe learned, by name, and a first look once (PROF-39).
- A recipe learned away from the window: NEW_RECIPE_LEARNED's id at once, the rest by IsPlayerSpell a second later, and 5 s after entering the world (Q-CRAFT-11, Q-EVT-08, 09).
- A profession he has (skill above 0, Q-CRAFT-17) whose window was never read gets the Quick button's "Open your X window" (PROF-37).
- A profession trainer's list is kept when it opens, so its fees and categories win over the guide's (DATA-13).

**The skill:** the highest of Characters' read, the window's and the game's skill message (Q-OTHER-23). Every craft of a learned recipe is announced (`Professions.crafted`: profession, spell, colour, skill, skill-ups) and every skill message with the rank it names (`Professions.skillUp`), for PROF-61.

**The executor (the one craft press every module uses):**
- A module that wants something made answers `crafts (key)`: `{{key, item or spell, prof, count (crafts), why, urgency, skillOnly, colour (the colour it was picked at), place, anywhere}}`. Each becomes a row "Make N X", made on his press. A profession craft only in a city, a town with a bank (PROF-01a), unless the request says `anywhere`. Later steps (camp items, poisons, bandages, potions) plug in here.
- A mode's step announces `<mode>.make (request)` inside his press (Crafting and the Job board do).
- The row says what a press does now (PROF-31..35, PROF-01i, BAG-30): open the window by its spell (PROF-35a, a secure cast), make N, or wait with why (not learned, grey for skill, green when picked orange or yellow (PROF-14a), a tool not in the bags, saying where it is (PROF-51, 52: "in your bank: the Bank row takes it out", "worn", "on its way by mail", "on Corwin Idlewood: it comes to you by mail (PROF-54)", "Nobody of yours holds it: it is bought"; a worn tool is left for the window to judge), a station not met (PROF-33), no reagents in the bags (Q-CRAFT-13), bags full (Q-CRAFT-14), reading the window (PROF-35b)). An enchant makes no item: the press opens its window at it and he casts it by hand (PROF-01i).
- One press makes all that is left (PROF-34), selected before the call (Q-CRAFT-02), CraftRecipe only inside his click (Q-SEC-05). Results are counted from the game's events (Q-CRAFT-22). No cast within 2 s: that recipe goes one a press this session (Q-CRAFT-12). A chain is over 15 s after its last result.
- PROF-36 (11-11): while a profession's window is open its crafts lead the list: the executor's rows of that profession that are not waiting are Now, and Crafting Mode's steps and the Job board's parts to make of it come first. The open window's profession is announced (`Professions.window`) once the window is read, and again (nothing) when it shuts.
- A chain made for skill stops when the window shows it grey, or green when it was picked orange or yellow (PROF-31, 14a); the stop is asked once, and a game that refuses it from addon code is told "Stop crafting: press Esc or move." from then on (Q-SEC-06).

**Asks:** `books (key)`, `book (prof, key)`, `skill (prof, key)`, `recipe`, `knowsRecipeFor (item, key, prof)` (true or false once that window was read, nil before), `isUp`, `current`, `running`, `row (request)`, `toolWhere (item, key)` ('bags', 'worn', 'bank', 'mail', 'other' and who, or nothing), `toolWords (name, item)`, `profOf (request)`, `inCity`, `trainers`, `done`, `debug`.

## Craft routes (Services/CraftRoutes.lua)

**Job:** one route a profession at real costs, who levels what, the legacy pace and pushes, and what the routes keep.

**Who levels what** (11-29, his crafting design; PROF-02 retired): every character levels every profession it has, crafts, gathering and secondaries alike. The Settings switch "Level Alchemy on this character" is on by default and only keeps one back, per character and profession. Two miners both mine on the way; the ore goes where it is needed, the push first, then whoever is furthest behind its pace (PROF-04e). "The" leveler other modules name (the enchanter, the alchemist, the cook who makes experience food for the others) is the playing character leveling it with the most skill. ArthasForever2's one-leveler switches are carried for the record only. A character with only gathering professions gathers for everyone (`onlyGathers`).

**The route** (PROF-60..63, 67, 70), from the skill now to 300, each point by the recipe whose expected cost a point is lowest:
- Forever's own recipe list (Recipe data, OneForAll's from the client): each recipe's learn skill, yellow, green and grey, its parts. A trainer's recipe needs a lesson a trainer of his side teaches at his level (the guide's lessons, a live trainer's list over them, a specialization's trainer only for one who knows its spell, PROF-60a). A pattern: held by one of ours, sold by a vendor of his side at the guide's price (PROF-60b: not at a reputation), or listed at the house on its own check within the hour. A recipe the window says is not learned is not "known from the start" (PROF-32). A recipe Forever's list sold only for Merchant's Favor is the Favor's, never the route's.
- The chance (PROF-61, 61a): orange always; yellow and green by Classic's rule, (grey − skill) ÷ (grey − yellow), corrected by his own crafts once 20 of a colour are recorded (each record weighs the older ones down 2%), as many points as the window's skill-ups say, up to 5. The window's own colour wins at the skill it was read at.
- A part at its cheapest real source (PROF-62c, 63): a vendor, the house (its own check within the hour at a part's price, AH-43b, else the usual price for what sells every day, DATA-04), one of ours who gathers it at its auction value, one of our recipes (a window's too: smelting, PROF-01c), or what is only held. Leather is never made from lesser leather while someone skins (FARM-24).
- What a craft gives back: a part a later step uses, else a sale only on sales his scans confirmed (10 in 7 days on 3 days, AH-59c) at their median, a week of them at most, else the vendor (PROF-15a, 63).
- No green while an orange or yellow gives the point (PROF-14); a green-only stretch is ground (PROF-62b). Within 10% of the cheapest point, the one the bags and bank already pay for wins (PROF-16). An unlearned recipe's fee is spread over the points it can give (PROF-18). The ranks are trained at 75, 150 and 225 (Q-CRAFT-25).
- A push route ranks a point by the gold it takes up front, what the account holds counted free (PROF-70).
- A recipe's tools (the window's own list, PROF-53): held by the leveler (bags, bank, worn) or on its way to it; else held by another of ours, mailed to it (PROF-54); else sold by a vendor at World's own price, bought once, its price a fee of the route spread like a lesson's (PROF-51, 18). With none of these the recipe stays off the route. The route keeps each tool it needs once (`tools`: how, cost, who, the recipe).
- Each stretch keeps its parts with the source its route picked for each (`partUnits`: a vendor, the house, a gather, what is held, one of our recipes with its own parts), so Crafting buys and makes what the route chose (PROF-20), and what its products give back (`value`).
- Worked out in slices of 3 ms a frame (PROF-70a), once a second at most after a change, and kept until its skill, cap, learned count, window read, price stamp or measured chance moves, or 15 minutes pass (5 for a push route).

**The legacy pace** (PROF-04, his 11-29 design): every profession is at 150 during level 24 (before 25), 225 during level 44 (before 45) and 300 during level 59 (before 60), straight between the marks, from nothing at level 1 (`paceLine (level and the share of it done)`). Forever's rank gates still hold: the skill a level can train to is 75, 150 from level 10 (Journeyman), 225 from 20 (Expert), 300 from 35 (Artisan) (`reachAt`). `pace (char, prof)` gives {skill, max, line, target (the line as far as the ranks reach), behind}.

**The pushes** (MONEY-02b, 11-29): a character's push is its legacy crafts under its next legacy mark (150, 225, 300: the lowest above its lowest legacy craft), each on its route to the mark by the gold up front, open once its level trains the rank that reaches the mark. The next push picks itself across every playing character and the six crafts: the lowest mark first (every 150 push before any 225 push), then the least gold that cannot be gathered or farmed instead, then the least gold up front (`candidate`).

**What the routes keep** (PROF-64, 01f, 01h): every material any route uses to its end (the push's too) is claimed where it is held, in the bank, never sold or destroyed. Until the first routes are worked out every trade good waits (Q-BANK-09). Flips ask `material (item)`.

**Gear first** (PROF-11, his 11-07 "leveling the craft comes second to creating gear for my character"): what Gear's planned pieces take of a character's parts (Gear's `keptAll`) is not counted as held by the routes; the routes are worked out again when it changes (`Gear.kept`).

**What is farmed for them** (`farmWants (char)`, FARM-19, MONEY-22, gathering-asks-must-be-doable): in Crafting Mode the push's materials that gathering or farming brings, its next 2 stretches (any character he plays gathers for it; past the account's gold a stretch's house parts are farmed in full); in Leveling mode each character's own catch-up behind the pace, this visit's one stretch. Said only when the asks change.

**Asks:** `route (char, prof)` (the push route when it has one), `levelRoute (char, prof)` (its route to 300), `routes`, `toolOnWay (char, item)`, `levels`, `leveler`, `levelers`, `pace (char, prof)`, `paceLine (x)`, `reachAt (level)`, `marks`, `push`, `pushAll`, `candidate`, `pushCrafts`, `built`, `held`, `material`, `farmWants (char)`, `playing`, `onlyGathers`, `lessons`, `recipes`, `correction`, `skillUps`, `confirmed`, `base`, `claims`, `knowsRecipeFor (item, key)` (Rogue's poisons), `carriedRecipes`, `debug`.

**Carried over:** ArthasForever2's skill-ups (PROF-61), its learned recipes by character (`recipesKnown`), its colour bands and trainer refusals (kept, unused for now).

## Crafting (Modes/Crafting.lua), a mode

**Job:** Crafting Mode (the account on its next legacy push) and the legacy pace while leveling (JOURNEY-06, PROF-72).

**On and off** (JOURNEY-06, his 11-29 design):
- Crafting Mode is account-wide, one account setting ("Crafting Mode: every character works on the next legacy push"). Picked in the mode menu on any character it is on for all; another mode picked on any character turns it off for all.
- While it is on it is in control on every character (the Director's `holds`): all leveling stops account-wide, questing steps and pace needs alike.
- All resources go to the next push, which picks itself (Craft routes' `candidate`): the character he plays does its part. The push character crafts its push crafts; every other character gathers or mails the push's materials, makes part crafts or mails gold (the Job board).
- The house searches only for the push (`housePaused (owner)`, which Buying and House checks ask): the gear finder, flips (vendor flips too), Merchant's Favor, crafts to sell and every other house buy and check wait. Selling his loot at the house goes on, its price checks and relists included, because its gold funds the push (his 11-29 pick); it is one switch, "Crafting Mode: keep selling your loot at the house", on by default.
- Secondary crafts (Cooking, Fishing, First Aid) never level in Crafting Mode.
- When the push reaches its mark the next push starts by itself, with a chat line ("Corwin Ashgrove reached 150. Next push: Corwin Sparkwright's Engineering 46 to 150"); with none left Crafting Mode ends ("Crafting Mode done", JOURNEY-06a). Before the routes are worked out the steps say "working out the next legacy push".
- With it off, any character shows a quiet Someday row "Start Crafting Mode: Corwin Ashgrove's Alchemy 77, Enchanting 136 to 150".
- ArthasForever2's Crafting Mode is carried over once (on; the push picks itself).

**The push character's steps** (its push crafts to the push's mark by the gold up front), every primary craft before the secondaries, the lowest skill first (PROF-04f):
- At a cap, the next rank at its trainer, once his level and Gold allow (PROF-08).
- A recipe the route learns next: at its trainer (PROF-29), bought from its vendor however far (PROF-26, 27), bought at the house, or read from the bags by the big button (PROF-28), taken from the bank first (PROF-28b).
- The craft: "Make N X", N the crafts its stretch takes from the skill now; in a city the stretches after it whose recipes are learned follow, up to 3 (PROF-38, 38a). An anvil or forge craft is made at the blacksmith trainer (PROF-33). Its why lists every part, held and where the rest comes from.
- PROF-20a (11-22, his partner sent across Ironforge's forges to "Make 14 Copper Bar" with no Tin Ore at all): a part the crafter's own recipe makes (its own profession's, or another window of its own: smelting) is a step of its own, "Make 2 Bronze Bar", before the craft it is for (PROF-52b), only as many as this visit makes of that craft, what is held of the part counted first; none while that craft cannot be made. What a visit can make counts what is held (bags, bank, on its way), what it buys (a vendor's, the house's) and what its own part crafts can make, a gathered part only as far as it is held.
- In a city this visit's parts ride in the bags (`stock`): from the bank; a vendor's (Vendor buys it, PROF-40) and the house's (`houseBuys`, a craft's part) only once Gold has paid for the whole craft (MONEY-24, below). A part its own craft makes comes from that craft, only what is held of it from the bank.
- A step's tools (PROF-51, 52, 54): one in the bank is taken out with the parts; one on another of ours is mailed by the Job board; one nobody of his holds (bags, bank, worn, mail, on its way, any character) is bought once: "Buy Arclight Spanner from Vendy (10s)" at the nearest vendor of his side that sells it, World's own price, Gold paying (`spend` "craft:tool:<item>"), else at the house; never again once held anywhere.
- "Helpers: Corwin Idlewood (1)" when other characters hold jobs for it.
- PROF-11: a visit never uses what Gear's planned pieces take of the crafter's parts (Gear's `kept`); PROF-12: below the
  skill at which the profession makes a piece one of ours would wear (Gear's `gearAt`), a buy's minutes (past a push)
  carry that piece's minutes too, so leveling toward it counts as gear.

**Gold** (11-28, his order: ready to fight, training, then the push): the push's buys (lessons, patterns, ranks, tools, the gold held for it) ask Gold with a minutes value so large they rank first after the reserve. Past the push the crafts go gold first: a buy's minutes are what its products give back (sold on confirmed sales, or used by a later step), at his gold an hour (nothing until an hour is measured).

**Whole crafts** (MONEY-24, his 11-29 "yes"): a craft's bought parts, its vendor's and the house's and those of its own part crafts, are one ask for gold ("craft:make:<profession>:<recipe>", at the house's limit for a part, AH-43b, and World's vendor price), so Gold never pays half a craft. The push's crafts rank in plan order, each copper worth the same, the earlier first. Until it is paid the craft and its part crafts wait greyed "Waits for gold: X (MONEY-24: a whole craft)", nothing is bought for it and only what is held comes out of the bank; every craft after an unpaid one waits behind it ("Waits behind X: whole crafts in plan order"), so a lower craft never spends what a higher one went without. Paid, its house parts go to Buying as paid already (`funds`) and its vendor parts ride in the bags for Vendor to buy. MONEY-24a: in a town, what the vendor visit sells (the junk and the selling rules' vendor stacks) counts as gold in Gold's plan (Gold's `townSales`); never the house's sales; each buy still waits for the gold in hand (MONEY-20). (Not yet: the crafts that go unpaid gathering their own parts, MONEY-22's farm asks.)

**The legacy pace while leveling** (PROF-72 replaced, PROF-04, PROF-07, his 11-29 "however you want to roll out the plan for it to happen"): with Crafting Mode off, every profession on every character keeps the pace, as needs that surface, never a trip.
- **Behind the line:** a Soon need, the catch-up sized for a visit (PROF-07: to the line now, as far as its level's ranks reach), on its route to 300 (`levelRoute`), with the same steps as a push: the crafts, the crafter's own part crafts first (PROF-20a), a lesson or a rank at its trainer, a pattern, a tool. Crafts show only in a town with a bank (PROF-01a); everything is met in a town he is in anyway (Errands takes what this town can meet). Its why says "Behind the legacy pace (150 during level 24, 225 during 44, 300 during 59)".
- **At or ahead of the line:** nothing.
- **Materials:** gathered on the way (Craft routes' `farmWants`: this visit's stretch), held, from the bank, mailed by our characters, or bought once Gold pays for the whole craft (MONEY-24; their minutes are what the products give back at his gold an hour). Another character's catch-up short of a material asks for it by mail (`stock` by mail, Mail sends it); of two short of the same, the one furthest behind its pace asks (PROF-04e).
- Gathering keeps its pace on the way (Gathering's own rows, on this line); Fishing by fishing.
- With a profession window open its catch-up crafts are Now (PROF-36).

## Job board (Services/JobBoard.lua)

**Job:** what the other characters do for the push in Crafting Mode: materials and gold mailed, parts made (JOURNEY-07, PROF-23, MONEY-02d, 02f). The push character is Crafting's (`crafter`), the one the account works on now.
- Worked out for every playing character from what each was last seen to hold, and kept for the account, so logging into a helper shows exactly its jobs for the crafter.
- **Materials:** what the crafter's routes use and it does not hold (bags, bank, on its way), from the helper holding most first, even one whose own leveling uses it (MONEY-02f). Never what a vendor sells (MAIL-06), never bound, never a letter whose stamp is worth more than it carries (MAIL-04). In the bank: "Take N X out of the bank for Ashgrove", its bank a trip of its own however far (JOURNEY-07a); the Bank row takes it out (the job's claim rides in the bags). In the bags: "Mail N X to Ashgrove" at the nearest mailbox; his press sends the letter.
- **Gold:** during the push, what it still takes up front past the crafter's own gold, from the most spare first; less than 1g only when that finishes it (postage must be worth it). Held for it with Gold until mailed.
- **Tools** (PROF-54): a tool the crafter's route needs that it does not hold or have on its way, from a helper holding one (bags or bank, not bound): first one without that profession, else one not leveling it. "Mail 1 Arclight Spanner to Corwin Sparkwright", though a vendor sells it (PROF-51) and whatever its stamp (MAIL-03).
- **Parts** (PROF-23, PROF-20a): a part another character's recipe makes for the crafter is "Make N X for Ashgrove" on that maker, through the executor: as many as the crafter's next visit makes of the craft it is for (the stretches a city visit shows, none while that craft cannot be made once the part is there), less what the crafter holds or has on its way, less what the board already mails it of a helper's spare (PROF-23: what is held spare is mailed, not made again); never the route's whole count.
- **The stamp** (MAIL-02, MAIL-03, his 11-29 pick): a push material fills a need, so it is mailed whatever it would sell for; a material for a crafter past the push waits while its stamp is worth more than it carries. Gold under 1g goes only when it finishes the push, any amount then (MAIL-26, his 11-29 pick).
- With a profession window open, the parts to make of it come first (PROF-36).
- On a helper in Crafting Mode the jobs are the mode's steps; with none left, "Done: log into another character (Corwin Ashgrove)". On a helper that picked its own mode they are rows of their own.
- What it mailed counts as the crafter's at once, until the crafter opens its mailbox (Q-MAIL-15).
- **Gear** (GEAR-24, PROF-23's way; Gear's `makeJobs`, squire/spec/gear.md): a piece one of ours makes for another
  character is a 'make' job on its crafter, Crafting Mode or not, "Make 1 Linen Robe for Corwin Tidwell", after the push's
  jobs; on the crafter in Crafting Mode they stay rows of its own. Once made, Gear's MAIL-09 mails it (BANK-22 takes it
  from the bank). Built again when Gear's jobs change (`Gear.jobs`).

## Crafts to sell (Services/CraftSell.lua), built 11-29

**Job:** crafts that pay: every recipe weighed for gold, and the batch made and sold once Gold pays its parts (PROF-41a, 41b, 42, 42a, 43, 43a, 43b, MONEY-15 under Gold B, MONEY-24; ArthasForever2's Rules/Money.lua E.board, E.craftRow and its PROF-41 rule).
- **The board:** every recipe a playing character learned that makes an item, and the ones it can learn now (PROF-41a: the skill Forever's list learns it at is reached, and a trainer of his side teaches it at his level, or its pattern is held by one of ours or sold by a vendor; never a Merchant's Favor recipe), the playing character's first. Worked out in slices of 3 ms a frame, 2 s after a window read, a skill, a level, a price index or the house closing.
- **The product** (PROF-42, AH-59a, AH-59c, DATA-04): only on sales his own scans confirmed (10 in 7 days, on 3 days), 10 scans and 3 sellers behind its price and a reliable price; at the lower of the usual price and the median it sold at, after the house's 5% cut and half the deposit at risk for the batch.
- **The parts** (PROF-42, 42a): each at its offer now (World's vendor price, his discount in it; the house's own check within the hour at a part's limit), else its usual price; tools are free. Three amounts of work: buy all (every part has an offer), make parts (a part one of ours makes from bought parts, when cheaper), also gather (what one of ours gathers costs no gold).
- **The bar** (PROF-43, 43a, 43b): at least 1s a craft and 30% over its parts after the cut; a batch is a fifth of a day's sales, at most 20, counted in what it makes; weighed by what a batch makes whatever gold he holds, with how many his gold covers now beside it (`afford`).
- **On the character playing**, the three best that pay at buy all or make parts (his own part crafts) are made: what is held or listed of the product counts (a batch made and not sold is not made again). Gold B (MONEY-15's lanes are needs by value now): its parts' gold is one ask (`spend` "sell:<item>", MONEY-24), its minutes what the batch brings back at his gold an hour, less the parts already held at their worth and his time (3 s a craft, 2 minutes posting; ours). Once paid (or with nothing to buy), in a city the parts ride in the bags (the bank's, a vendor's), the house's go to Buying as paid (`funds`), and the executor shows "Make N X" (his part crafts first). Selling sells what it makes.
- **Waits** (PROF-41b, MONEY-02c): while Crafting Mode (the 150 push) runs nothing is asked, and the board says "Waits for the 150 push (Ashgrove)".
- **Asks:** `board` ({rows: the ten best, learn: the five best to learn, profs: each of the six crafts' best row or false (MONEY-29b), waits, ball}), `plan`, `spend`, `stock`, `houseBuys`, `crafts`, `debug`.

## Vendor flips (in Services/Flips.lua), built 11-29

- AH-61, 61a, 61b: an item a vendor he met sells (World's read price, his discount in it, never the game files' guesses) for under 60% of what the house nets is a flip: at most a tenth of a day's sales and one stack. Any kind the house takes but weapons and armor (61b), on the gates of a resale: sales his scans confirmed (AH-59c), 10 scans and 3 sellers (59a), no new price (AH-58), sells once a day, not held, not a plan's material, not passed this visit. Valued on the lowest of the usual price, the last day and the median it sold at.
- The feed's keys are looked over once a feed and market, 400 a pause, 3 ms a frame, from the Prices index (never the feed walked per ask).
- Gold B: each asks for its gold (`spend` "vflip:<item>"), its minutes the gold it brings back at his gold an hour less the trip (Travel's minutes; a vendor Travel cannot time is not asked) and a minute posting. Paid, it rides in the bags from the vendor (`stock` by vendor: Vendor buys it there, and the town's shopping row names it). What Vendor bought for it is flip stock (AH-62: for sale only, never under its cost). `vendorFlips` lists them with the vendor and where, for the Make Money page.

## Rules changed 11-29 (his crafting design)

- **PROF-02** retired: every character levels every profession it has; the switch only keeps one back (was: one leveler a profession, chosen by a switch).
- **PROF-04** stands: 150 by level 25, 225 by 45, 300 by 60 (during level 24, 44, 59), straight between; Forever's rank gates (10, 20, 35) still apply.
- **PROF-72** replaced: while leveling, crafts for skill are the pace's needs (was: nothing crafted to level a profession while leveling).
- **MONEY-02b:** the push picks itself across every character and the six crafts, the lowest mark first, then the cheapest; a push opens at the rank gate of its mark (was: a character at 25 or more under 150, the cheapest to 150).
- **MONEY-02c:** in Crafting Mode all leveling stops account-wide and every resource goes to the push; the house searches only for it, selling his loot aside (was: only the push character crafted, the others' crafting waited).
- **JOURNEY-06, 06a:** Crafting Mode is account-wide, and runs push after push until none is left (was: one character at a time, ending at 150).

## Not built in this step

- Disenchanting (PROF-44..49), library books, Cooking's, First Aid's and Fishing's specifics (ranks no trainer gives, PROF-09), and making camp items, poisons, bandages and potions: those modules answer `crafts` when they come.
- Dips bought ahead on the house's check (PROF-64's buys), patterns hunted at the house (PROF-69), the pattern watch list (PROF-62's speculative route), leftovers crafted on to sell (PROF-66), the Make Money page's Crafting and vendor stock lines (MONEY-29b, AH-61a: `Crafts to sell` `board` and Flips' `vendorFlips` are ready for it; the page's owner draws them), the Settings page's per-character switches for who levels what (its owner's), picking a craft to sell on the board (PROF-41's pick: Gold B pays the best ones by value instead), Merchant's Favor recipes (CRATE-19), the unpaid crafts' gather asks (MONEY-22), the Professions tab (PROF-68), the cooldown reminder (PROF-24), "Craft before questing" (PROF-06), the colour bands (PROF-07a's guesses: the route reads Forever's numbers instead), a campfire placed for a cooking fire (PROF-33a, 33b), learning a pattern held in the bags outside Crafting Mode (PROF-28's general row), leveling mode (PROF-72).
