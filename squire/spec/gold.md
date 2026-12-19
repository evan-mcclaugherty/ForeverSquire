# ForeverSquire Gold and the house (build step 9)

## Gold (Services/Gold.lua)

**Job:** what gold is worth in minutes, what is never spent, and which purchases are paid for first.

Decided 11-28 ("1. what do you recommend?" — needs by value, B; "2. next level's training and repairs"; "gear has a need by value too because killing monsters faster has value").

**One pot, needs by value:**
- Every module that wants gold for something answers `spend (key)`: `{{id, cost (copper), minutes (what it saves him, his own measured time), words, why}}`. Gear's minutes are the kills it makes faster (step 10); training's, a spell's; a craft step's, the legacy points; a Favor recipe's, its payback.
- Gold turns copper into minutes at his own gold an hour, and pays first what saves the most minutes per copper, as long as it saves more minutes than the gold took to earn. What is not paid waits.
- The fight kit (food, drink, potions, bandages, ammo, poisons, reagents, repairs) never waits: Vendor buys it whenever he can pay (FIGHT-13).

**The reserve, never spent:** next level's class training (the lessons up to his next level he does not know, at the trainer's price; a talent's lesson only when he has the talent) and repairs (the dearest repair a vendor asked of him in the last 14 days). The training is WhatsTraining's own view when it is loaded (11-29, "i thought we were using Whats Training addon to work that out, it shows 1g 93s 50c for our next spells if we go to iron forge"): its lessons available, missing a rank, or coming at most one level on, at the price at the trainer picked there (the reputation discount in it), never what he told it to ignore; without it, Forever's trainer data at its listed cost. Each character's reserve is saved so another's session can count it: the 150 push's gold mailed to the crafter covers what the crafter keeps too (gold already in the mail counts as the crafter's).

**Gold an hour:** his own income (vendor sales, loot, quests, the house; never gold mailed between his characters) over the played hours it came in, the last 10 at most; nothing until an hour is measured, and then gold counts as no minutes at all (ArthasForever2's stance). Farming's measured spots refine it (step 12).

**Asks:** `rate`, `minutes (copper)`, `reserve`, `spendable`, `plan` (every ask for gold, ranked, each paid or waiting and why), `funded (id)`, `debug`.

**Announces:** `Gold.plan`.

## Auction: the full scan (Services/Auction.lua)

**Job:** scans the whole auction house now and then, and keeps each scan for the desktop app until it has it. The full scan is ArthasForever2's AH-32..AH-39; selling, its item searches and the price rules are in "Selling at the house" below; buying and flips in "Buying at the house" and "Flips". Partners hear nothing and are heard from not at all.

**When a scan starts:**
- The house is his faction's, open (AUCTION_HOUSE_SHOW to AUCTION_HOUSE_CLOSED, Q-AH-04). A neutral house is never scanned, by place or by auctioneer (AH-63).
- Two seconds after the house opens, and then whenever the newest full scan of the market is an hour old (the `scanMinutes` setting, 15 to 600) while the house stays open (AH-32).
- Never within 15 minutes of the last request to that house, kept in the saved file across reloads, because the house answers one full scan in 15 minutes and a request inside it is never answered (Q-AH-05).
- Only once the house's other work is done: a module working at the house answers `houseWork` with `busy` (a search, price, post or buy in flight) or `waiting` (one waits for his press). Busy holds the scan; waiting holds it until 90 s with no press (AH-33). His own use of the house window holds it 8 s (AH-40, Q-AH-36).
- A once-a-second check runs only while the house is open; nothing runs on a clock otherwise.
- Should the game ever refuse the request (Q-SEC-02, Q-AH-40), it is asked from then on only by his press: a To do row, "Scan the house".

**Running it:**
- While it runs, nothing at the house may search, post or buy (AH-34, Q-AH-11): other modules ask `scanning`.
- A row says how far it is and to stay ("Scan: reading 80,000 of about 200,000 listings, 0:39"; "Stay to finish it, or go: it scans on a later visit") (AH-37).
- The first list event starts the reading; a later one may only raise the count (Q-AH-07).
- The list is read 10 ms a frame, as ArthasForever2 read it (its 263,000-row house took 52 s), each slice behind the frame's other work (Q-AH-08). Every row is read guarded; a row with no item id is skipped (Q-AH-09).
- A list past 500,000 rows is a loop gone wrong: nothing of it is kept (Q-AH-07).
- No list in 10 minutes ends it, with nothing kept; reading past 20 minutes ends it, kept as far as it got (AH-39, Q-AH-06).
- Closing the house ends it: kept as far as it was read, dropped if still waiting (Q-AH-12).

**The record**, one per scan, in the shape the app has always imported (forever/store.py `import_saved`): `{v = 2, id = market .. ':' .. at, market, at (the realm's clock), by (the install's token, never a name), n, rows, sellers, items, partial (only when it is), ms, build}`.
- Each row is `key,count,buyout,minBid,bidAmount,timeLeft,self`. The key is the listing's link, so each roll is its own good (AH-17, Q-ITEM-04). `self` is 1 for his own listing (Q-AH-26).
- `sellers` counts the named sellers of each key; this client names none, so it is usually empty (Q-AH-10).
- `items` holds each key's level, item level, quality, class, subclass and binding where the client had loaded it. An unloaded item is asked for as its row goes by and looked at once more at the end, never waited for (Q-AH-09).

**Data it owns (account):**
- `scans = {v = 1, scans = {...}}`, the records waiting for the app (forever/sync.py `squire_scans` reads it).
- `scanState`: `asked` and `last` by market, `stats` by market (rows, ms, the wait), the install's `contributor` token, `pressOnly`.
- ArthasForever2's scan bookkeeping is carried over: the same contributor token (the price server counts one install) and when each house was last asked (the 15-minute guard holds across the switch).
- `carried`: ArthasForever2's house reads (its houseRecord, houseCheck, houseReset, rollName, houseQuirks and give-up log), kept for the modules that will use them.

**What the saved file keeps:** at each load and after each scan, the scans the app lists as imported go (`importedScans` in Data/FromApp.lua). So do run-away ones (Q-AH-07), ones a week old that the server would refuse (Q-APP-10), and all but the newest two full scans of each market (Q-SV-10). A visit's item searches (House checks) count apart, 20 at most (DATA-02a). A saved scan's listings are packed, a line break between them, in strings of at most 16,000 characters (`packed = true`; one saved before is packed at the load): the game loads no saved file past 262,143 distinct strings and numbers, and one string a listing put a full scan at 154,000 of them (DATA-30). The app splits them again (forever/sync.py `squire_scans`).

**Asks:** `scans`, `scanning`, `progress`, `status` (the house's status line: a few words and the full sentence for its tooltip, AH-38), `debug`.

**Announces:** `Auction.scanStarted (market, at)`, `Auction.scanned (market, at, n, partial)`, `Auction.scanStopped (market, why)`.

**Not yet:** the reload prompt that sends a scan and loads its prices (AH-36: it belongs with the Sync), and the partner's start and finish messages (AH-35).

## Mail (Services/Mail.lua), built 11-28

**Job:** the mailbox: what waits is taken, the house's sales booked; mail between your characters.
- **Collecting** (MAIL-16, 17, 18; Q-MAIL-09..14): one press takes every mail, a mail a step from the last to the first, about 0.6 s apart, the inbox read again each step; each mail opened before it is taken (Q-MAIL-11). Cash on delivery is never taken. A mail the game will not hand over is asked for twice, then left with a chat line. Attachments only while the general bags have room.
- **House sales** (MAIL-18, Q-MAIL-17, 19): each final seller invoice is booked once (item, count, gross, net, fee, deposit).
- **Sending** (MAIL-01..03, 06, 08, 12..15, 19, 20, 27, 30): after collecting, what another character (not resting, his side) is short of in its stock that comes by mail, after what it holds and what is already on its way, goes from this character's spare stacks: never bound, never what its own needs keep, never what a vendor sells freely. The first press shows every letter, the next sends them one at a time (MAIL_SEND_SUCCESS, else let go after 10 s), each stack checked where the plan saw it. What went counts as the receiver's at once, until it opens its mailbox (Q-MAIL-15). Whole stacks only for now.
- **The banker's tenth** (11-13: "the banker gets 10% of all the gold every character gets from any source combined, and is only mailed when that number reaches 1g ... no matter what"): 10% of every character's new gold (house sales count; gold from his own characters, refunds and outbid returns do not, told apart by the mail it came in), mailed to the character switched to Banker once it reaches 1g, on a letter that goes anyway when there is one (MAIL-25), the amount on the row (MAIL-24); paid off on send. The banker owes none.
- **Recipes** (MAIL-07, 07a, MAIL-03, 08, 30; built 11-29): a recipe in his bags goes to the profession's leveler when one is set, else the character with the profession that does not know it (its window read says so; a window never read is a doubt and nothing goes), the highest rank first, never a Resting one or the other side, never bound; one a vendor sells only while the stamp is cheaper than the vendor's price. It fills a need, so it goes whatever its sale value; until the letter it rides in the bags (a Mail claim: never banked or sold).
- **What his own plan keeps** (BANK-13, MAIL-29a; built 11-29): what this character's claims keep in the bank (the routes' materials, a supply to use soon) is never mailed to another's need: the bags' stacks of it are kept as far as the bank does not hold it already.
- **Trickle-down** (FIGHT-41, MAIL-06; built 11-29): a stock entry marked `trickle` (Supplies' and Experience food's outgrown supplies) goes only when what the receiver would pay (a vendor's price, else the house's usual) beats the stack's worth (House prices) plus the stamp; then even what a vendor sells goes.
- **Bags full at the box** (BAG-31a, Q-MAIL-13): a mail with only things waits, greyed "Bags full: make room first"; the gold is still taken, the row saying the things wait; with nothing takeable the letters can still go.
- **Away from the box** (MAIL-22, 23, 23a, Q-MAIL-11, 15, 21; built 11-29): "Collect your mail" points at his side's nearest mailbox and sends nothing, while mail waits for the character being played: what his characters sent and the house sold him (on its way), what the last inbox read left, and the game's new-mail flag (HasNewMail, with who sent it); for 3 minutes after the box was seen with nothing to take the inbox is believed over the flag. Out of a city (a capital or a town with a bank) only what a plan collects (a thing bought or sent for it) or an upgrade he can wear (Gear's `rewardGain`) is a stop; gold and the flag wait for the next city. With the bags full and only things waiting it is greyed (BAG-31a).
- **Not yet:** a part of a stack (Q-MAIL-04's split first), the push's gold (with Crafting).

## Merchant's Favor (Services/Favor.lua), built 11-28, crates and Favor recipes 11-29

**Job:** Merchant's Favor: crates bought, filled and turned in, and what each character holds and spends. Ported from ArthasForever2's Rules/Crate.lua, the Favor part of Rules/Recipes.lua and Game/ExecItems.lua's Favor reads.

**What it knows:**
- Each character's Favor and Commerce Authority standing, read a second after a loading screen, a turn-in, a vendor's close, a reputation or currency change, or a money change (CRATE-18, Q-EVT-16). Until his own read, ArthasForever2's last read stands; a standing never read is unknown (never a guess).
- Favor items, known by name (CRATE-02, 03: Waylaid Crates, sealed crates and Notarized Shipping Containers among Forever's ids, Craftsman's Writs and sealed writs, Shipping Labels, Forged Delivery Receipts), and Forever's crate ids for one not loaded yet: never sold, mailed or destroyed.
- Every Waylaid Crate by id (30 kinds, his game's crates as ArthasForever2 read them): its kind, its quality and its bundles. The Favor it pays: Apprentice 5, Journeyman 10, Expert 15, Artisan 20, doubled for a green one (CRATE-09). Who may open it: Apprentice and Journeyman at 10, Expert at 20, Artisan at 35, or the level its own tooltip named (CRATE-08). A crate not held is never asked of the client.
- A held crate's tooltip list of bundles is read once and kept; each name is resolved to its item (CRATE-10, 10a). A read whose every name resolved wins over the table.
- What each vendor asks in Favor, read a beat after a vendor opens (CRATE-22, Q-VEND-05: the merchant row's extended cost), kept in this module's saved data by vendor, over ArthasForever2's carried reads; never a placed vendor (DATA-07). A recipe's standing is guessed from its price's place among its vendor's recipe prices: the cheapest open to all, the next Friendly, the dearer Honored (CRATE-20).

**The recipes' Favor demand (CRATE-19a, 04a):**
- Each unlearned recipe Forever sells for Favor, in a profession the character levels, its window read (never on a guess).
- Its product does not bind on pickup and sells on his own scans' proof (10 sales on 3 days, AH-59c), and every part has a price.
- It earns a tenth of the product's confirmed daily sales a day, each craft at the median sale less the cut and the parts. Its payback is its Favor at the best crate's gold a Favor over that; never slower than 30 days.
- Certifications are never planned (CRATE-21).
- The Favor short is what these recipes need (ready, or within 10 skill) less his Favor, the Favor his held and incoming crates pay and his sealed crates' (CRATE-04a). A cheap crate counts the recipes within 50 skill (04c).

**Filling a crate:**
- Each crate held is filled with its cheapest bundle: what he holds spare counts at what it would sell for, the rest at the cheapest buy (CRATE-11).
- Spare is what no other module claims or stocks (CRATE-12, 12a, 12b): a route's materials, a quest's items and the like are never a crate's. What was bought to fill a crate is that crate's, as far as its crates take, and Craft routes never counts it (CRATE-11a, 11b; Craft routes asks `keptAll`).
- A crate whose bundle can be brought now rides in the bags with that bundle (CRATE-10, 10b); the rest wait in the bank, one not openable yet until its level (CRATE-08). What is on its way counts toward the rest, so a fill is never bought twice.
- The fill is To do's, never the Quick button's (UI-61): "Fill Waylaid Crate: X (40 Linen Cloth)", Now, the crate used by his press. Only when that bundle alone is in the bags: another full bundle of the crate is banked first, the row greyed until then (CRATE-13, 13a).
- In a town with a bank the fill is an errand at the bank, so the sealed crate goes in on the same visit. At the bank (open, or within 30 yd) and out of town it is done where he stands (CRATE-14a).
- The bags open once for each crate whose fill can be done where he stands, and on every press of the fill. In gamepad style a chat line asks him to open them (CRATE-14b, 14c, 14d, OTHER-14f).
- While a crate is still to be filled the sealed crates stay where they are; then they go in the bank together (CRATE-15, 15a).

**The turn-in (CRATE-16, 17, DATA-08b):** at five sealed crates (bags and bank) they go to Marcy Baker (Horde: Dokimi), 5 at a time, Now within 200 yd of her. On a day the camp's banker was seen (World's `campToday`) the trip comes at once and the crates come out of the bank next door. Else they come out of a real bank first, and the trip waits until they ride in the bags.

**Buying crates (CRATE-04a, 04c, 04d, 04e, 05, 06, 07, 07a, 23, 24; MONEY-27):**
- The crates this character can open, best Favor per gold first: (the normal price + its cheapest fill - 50c a Favor the turn-in pays) / Favor (CRATE-07, 07a).
- Bought only as far as the Favor short: no more crates than the gap (04a). A crate listed under 80% of its normal price stocks for the recipes within 50 skill (04c).
- A crate the house listed within the hour at a price where the turn-in pays back 90% of crate and fill is bought, every one listed at or under that price, Favor short or not (04d). Each crate kind that could be nearly free is searched at every visit (04e), and the best three while Favor is short.
- At most 15% over the crate's normal price (CRATE-06), its fill within the house's limit (AH-43).
- Gold pays for them through its needs by value (MONEY-27: Favor and gold buy different things; gold buys the crates, Favor the recipes). Each set (the crates and their fill) is one `spend` ask. Its minutes are what it earns back: the turn-in's gold, plus each Favor point toward the short recipes at what it earns them over 30 days, the rest at what a Favor point costs by the best crate.
- A held crate's fill is worth at least what it costs (CRATE-11, "saving for it is fine"): it is paid once nothing that saves more waits. A nearly free crate is worth at least 10% over its cost.
- What Gold paid for goes to Buying as `houseBuys` marked `funds` (this module's own ask paid it): the fill first, the crate once its fill is held or on its way, never an empty crate (CRATE-05).
- A crate buy is a trip only when the house is open or within 150 yd (CRATE-24); a held crate's fill may be a trip on the house's own live check (CITY-20). A crate is not bought again until the house looks again after a buy (CRATE-24).
- At the house, with Favor short and no crate to buy, one greyed line says why ("waits for gold", "none at a good price", "its fill is not at the house at a good price", "not checked at the house yet"), naming the best crate, its cost with its fill, its gold a Favor and the gold spare (CRATE-23).

**Spending Favor (CRATE-19a, 19b):** at a vendor that sells one of the gold-first recipes for Favor, the first one ready (skill, level and standing there) that his Favor covers is a row, "Buy Recipe: X for 45 Favor", bought on his press. A better one coming within 10 skill keeps its Favor (19b).

**Asks:** `favor (key)`, `crate (id)`, `offers (item)`, `costAt (item, npc)`, `tip (item)`, `recipes (key)`, `claims`, `stock`, `spend`, `houseBuys`, `houseChecks`, `kept (item)`, `keptAll`, `debug`. **Announces:** `changed`, `costs`, `spendChanged`.

**Game adapter** (Foundation/GameShop.lua): `merchantCurrencyCosts (currency)`, `openAllBags`.

**Not yet:**
- The Three Corners page (UI-47, the Big window's).
- Across characters, the one whose short Favor earns the most buys crates first, and gold is mailed to it (CRATE-04b).
- Favor spent on the crafter's own gear recipes, weapons first (CRATE-19's gear part): it waits for crafted gear (PROF-11).
- A held crate's fill mailed from another character or gathered (CRATE-12's "mailed, gathered"): it is bought at the house or waits.
- A writ's order filled and turned in (CRATE-02b).

## Selling at the house (Services/HouseChecks.lua, HousePrices.lua, Selling.lua, Relisting.lua), built 11-28

Ported from ArthasForever2's Rules/House.lua, Rules/Sell.lua and Game/House.lua: the selling half only. Four small modules: House checks asks the house, House prices prices, Selling decides and posts, Relisting cancels what is stuck. Each character sells its own things (AH-01). Every search, post and cancel goes through the house adapter (Foundation/GameHouse.lua).

### What goes where (Selling, through Bags)

- What nothing claims goes to its best way out (BAG-02). Bags offers each such stack to the modules that answer `sells`; Selling answers 'house', 'vendor' or 'bank' with why. With no answer it waits in the bank for the house's check (BANK-07).
- What a module claims never reaches it, so a claimed thing is never sold here.
- Selling also leaves alone what is not its to sell yet, because the module that owns it is not built. Those things wait in the bank as before:
  - crafting tools on every character (the item rules of 11-13);
  - library books (BAG-35) and the mage's "Scroll:" items (BAG-37);
  - quest items, keys, bags and quivers (BAG-10), recipes (SELL-04) and locked boxes (the rogue's);
  - his holding bin, carried over from ArthasForever2 (BAG-33; Bags answers `binned`).
- Never sold: grey (Vendor's junk, SELL-01), and what was bought in the last 2 hours (SELL-20).
- The house: only on its own check within the hour (AH-01, CITY-20), when that check gives a price that posts. It is never on a price guess.
- A vendor takes it when:
  - the vendor pays at least 90% of what the house would net (SELL-05): on the live check's net when there is one (DATA-05), else on the usual price;
  - the house cannot sell it at a profit (SELL-06): it gave up (AH-12, 12a, 21a), its check says no, the item is bound or damaged (AH-21b), the feed has no price for it, or it nets under the minimum listing;
  - it is a white stack under the junk limit, 0.5% of his gold and never under 20c (SELL-07).
- "No price" counts only when the app's feed covers this market. With no feed at all, nothing goes to a vendor on that guess.
- The bank: when the house's own check says to wait for a better day (its cheapest under the floor, or enough of ours already up, BANK-07). The bank row then says why.
- Vendor's sale list carries the vendor fates after the junk, shown first (SELL-09). Greys still go by the game's Sell Junk (SELL-15), the rest one stack at a time.

### The house's checks (House checks)

- At his faction's house (never a neutral one, AH-63), every check of the visit runs before any press, one search at a time (AH-27).
- The order: the bags' stacks nothing claims, then the bank's (AH-31). Modules ask through `houseChecks`.
- A check younger than 15 minutes is not asked again (AH-30).
- A search is SendSearchQuery on the item's own key (Q-AH-15, 18). An answer that names no item belongs to the search in flight (Q-AH-16). An empty answer waits half a second.
- Unanswered after 10 s, the lists are read anyway (AH-65). Three unanswered and the item is left for this visit (Q-AH-16, AH-39).
- Nothing is searched:
  - while a full scan runs (AH-34);
  - for 8 s after his own use of the house window (AH-40);
  - past a "not ready" throttle, which holds for 3 s at most (Q-AH-14).
- Each answer is kept a day (AH-54) as `{at, low, levels, mine, sellers, commodity, deposit}`:
  - levels: other sellers' prices, cheapest first, 10 at most; our own rows are never a competitor (Q-AH-26);
  - commodity: which list filled (Q-AH-17);
  - deposit: the house's own deposit for the bags' stack, by duration (Q-AH-02).
- A deposit quoted under 1s means Forever's minimum has dropped; it is kept by market. Until a quote says so, the minimum is 1s.
- Our listings' checks (Relisting's) wait while any press waits (AH-41). A press can ask for its item first (AH-23).
- DATA-02a: the visit's answers go to the app as one check scan, at closing or at a reload at the house. Auction keeps it with the scans, in the scan's own rows. Two visits a minute apart are one scan, and a check scan sits a minute clear of a full scan.
- While the checks run, the post row says "Checking prices at the house... N left", greyed. Its tooltip lists the one searched now first (AH-28, AH-28a).

### The price (House prices)

**The inputs:**
- The usual price is the 7-day low, else the reference price (DATA-03).
- Sales a day are those his own scans confirmed (`soldDay`), else the feed's speed (DATA-04b). The app's feed now carries soldDay and soldP.
- Half that speed is trusted (AH-09).

**One listing of an item, on the house's own check:**
- Never under the vendor after the cut or 80% of the usual price, and never over 130% of it (AH-06).
- A lone listing under 20% of usual is bait and is ignored (AH-08).
- Others listing: it matches the cheapest. One a hair above (within 2%) matches it, never undercut by a copper (AH-08, Q-AH-38).
- A place further back only when the stock ahead clears in 8 h and it pays 2% more (AH-08).
- A slow item (under 24 sold a day) matches at once (AH-07a). A busy one may sit up to 8% over the cheapest on its first post (AH-08a), or ask 115% of usual where the deposit is light (AH-07).
- Nobody else listing: 115% of usual first, then a tenth less for each unsold return, never back up (AH-07, AH-14).
- Only what should sell within the listing is posted, counting ours already up (AH-09). A bigger stack posts in part.
- Green and blue gear nobody is seen to buy is priced by item level (AH-16): 1s to 10s a level, 5s with no other seller, stepping down 3, 2, 1 on each return. It never asks a price that failed, and bids at 85%.
- A single item posts in whole silver until the house takes copper (AH-19, 19b, Q-AH-20). When whole silver would pass its ceiling or the listing it meant to match, it is not listed (AH-19a).
- The relist of a cancelled stuck listing asks the highest price that clears in 8 h, never more than 15% under the chain's first price (AH-26).

**Deposits** (AH-10, AH-11, Q-AH-02):
- The house's own figure for the bags' stack, else 5%, 20% or 60% of the vendor price for 2, 8 or 24 h, at the minimum.
- Half the deposit is at risk. A listing waits when that part is over a quarter of its net (AH-10).
- While the 1s minimum stands, what came back unsold waits (AH-13).

**The minimum listing:** 25c (AH-02a), the `minListing` setting.

**Given up** (a vendor takes it if one pays, else it waits in the bank):
- after 3 unsold returns in a row, or once the lost deposits reach a quarter of the ask (AH-12);
- after the house sat under the floor at the end of 3 visits running (AH-12a);
- after the house refused it on 2 visits running, or once for a reason that stays (repair, bound, quest), never for the purse or a busy house (AH-21a).

**Worth:** the `worth` ask gives a held item the price of its best way out (DATA-05): the vendor's when the vendor wins, else the house's net. It uses the house's quote, else the usual price for what sells once a day (DATA-04).

**Not yet:** a roll nobody lists priced from its siblings (AH-17), and the reset marks (AH-18). Both come from the scan's analysis; the price rule asks Prices for them (`rollPrice`, `reset`), and it does not answer yet. AH-06's "never under cost" waits for the ledger.

### Posting (Selling)

- At the house, one row and one listing a press: "Post 6 Linen Cloth: 1s 10c each, 6s 60c" (AH-24). The tooltip says why that price.
- The post call is made only inside his press, which reaches Selling as 'Director.pressed' within the click (Q-SEC-01).
- Nothing posts:
  - while the checks run (AH-27);
  - under a full scan (AH-34, Q-AH-11): the row says "Scanning the house..." and to stay;
  - while the house answers the last post: "Waiting for the house: X (N s)" (AH-42, AH-65).
- A check over 15 minutes old, or of an unknown kind, is searched first by the press: "Check the price of X" (AH-23, Q-AH-17).
- What is posted:
  - the bags as they are now, never a count from the check (AH-20, Q-AH-21);
  - a commodity by the unit, anything else one by one;
  - for 24 h; 8 h only for a price that moved 20%, with half its time in his busy hours, 2 pm to 11 pm on this computer's clock, and a deposit under the 24 h one (AH-05, Q-AH-39).
- A deposit the purse cannot pay leaves the item for this visit with the reason (AH-21, Q-AH-22).
- The post is pending before the call (Q-AH-23). It answers with:
  - AUCTION_HOUSE_AUCTION_CREATED: done (Q-AH-25);
  - a red line within 3 s, or the house's own error: refused;
  - a call that answers true: confirmed in the same press (Q-AH-24);
  - AUCTION_HOUSE_POST_WARNING: the next press confirms (AH-22);
  - nothing in 8 s: let go (AH-21).
- Not posted, the item stays off until the next visit (AH-25). A refusal counts against it (AH-21a). A single item refused with copper in its price puts whole silver back, and is not held against the item (AH-19b).
- Posted, the listing is kept: item, count, unit, deposit, duration and the auction it became. The refusal, under-floor and relist counts start again.
- What did not go through is said once, at closing: "Not done at the house this visit (N): ... Each row says why." (AH-64). Posted still says so.
- Away from the house, in a town, a 'soon' row: "Post N things at the house". It shows only for what the house's own check said yes to within the hour (CITY-20), at the nearest of his faction's auctioneers (AH-63).
- The visit (CITY-08g) ends when he leaves the town, or when it is found 30 minutes old. It holds the passes (AH-25) and the under-floor counts (AH-12a), in the character's saved section, so a reload at the house keeps them.

### How a listing ended (Selling)

- The house's mail is told by its sender, "Alliance Auction House" (Q-MAIL-17), and its subject: expired, successful or cancelled. Each mail counts once, by what it says and its expiry within a minute (Q-MAIL-18).
- Expired: one more unsold return. The deposit lost is booked at the formula rate, never more than was paid (Q-AH-03). The price that came back is never asked again (AH-14, AH-16).
- Sold: the count of returns, the lost deposits and the chain of cancels start again.
- The gold itself is Mail's to collect and book (MAIL-18).
- The house records `{streak, lost, sold, ask, tried, refused, underFloor, cancels, chainFirst, cancelAt, relist}` are kept by market and item.
- ArthasForever2's houseRecord and its copper answer are carried over once, from what the Auction module took of its data. Its checks are hours old and are not carried.

### Stuck listings (Relisting, AH-26, never loosened unasked, AH-15)

- When the house opens, our own auctions are asked for, with no press (Q-AH-27, Q-SEC-03). Should the game refuse that ask, it is never made again (Q-SEC-02).
- Each listing ours past its first 6 h is searched live, behind any press (AH-41), 10 a visit, the most worth first.
- A listing is stuck when more cheaper stock is ahead of it than sells in its time left (x 1.25, x 1.5 when its deposit is dear). Then the row is "Cancel 10 Linen Cloth: stuck, relists at 1s 5c each". It shows only once nothing else waits to sell and the checks are done.
- Never:
  - under its floor;
  - in its first 6 h;
  - when its deposit is over 20% of its worth;
  - twice in 24 h;
  - after 2 cancels in a row;
  - when nothing cheaper sells within 8 hours.
- The cancel is made only inside his press (Q-SEC-01), one at a time, and never tried again. It is done on AUCTION_CANCELED, its going from our auctions, or "Auction cancelled.".
- A cancel with no answer in 8 s still counts for the 24 h and the 2 in a row.
- The record keeps the relist's price for the next visit. A click leaves a listing to run this visit.

### Not yet

- Buying at the house and flips are built (below).
- The bank's take of what the house said yes to (BANK-08), and the bank waiting for the house on this visit's journey (BANK-07a, 07b).
- White gear, bound gear and recipes to a vendor (SELL-02..04), gear's spares and disenchanting (the Gear and Enchanting modules).
- Looting's cheapest stack weighed at the house's price (BAG-23: the `worth` ask is ready for it).
- The House page and the passed rows of their own (AH-28a, AH-57, UI-08e). The post row's tooltip lists them for now.

## Buying at the house (Services/Buying.lua, Bought.lua), built 11-28

Ported from ArthasForever2's Rules/House.lua buying (AH-43..57) and Game/House.lua's buy plan, price requests, purchases and bids (Q-AH-28..35, Q-SEC-02, Q-SEC-04). Two modules: Buying asks the house and buys; Bought remembers what was bought. Every call goes through the house adapter (Foundation/GameHouse.lua).

### What a module asks for

- A module that wants something bought at the house answers `houseBuys (key)` for the character: `{{item, count, maxUnit, minutes, why, urgency}}`. `maxUnit` is the most a unit may cost, in copper; `minutes` is what the buy saves him, for Gold.
- Optional fields: `part` (a craft's part, AH-43b), `kit` (for the fight kit), `quiet` (says nothing when too dear, AH-29b), `flip` and `funds` (the banker's flips, below).
- Buying's `limit (item, part)` ask gives AH-43's limit, for a module that wants it as its max.

### What is never bought here

- The fight kit (FIGHT-03b): healing potions and bandages, whoever asks (Supplies answers `neverAtHouse`), and any want marked `kit` (the cloth and herbs a bandage or potion is made of).
- What binds on pickup, and quest items: the house never has them.
- Anything for the banker's own use (banker-only-flips). The banker buys only its flips, and only the banker flips.
- What is already on its way by mail (AH-48, Q-MAIL-21): a want counts as met by what Bought holds in transit.

### The limit

- A want pays at most its own max, and never more than AH-43's limit where the item has a usual price (AH-43).
- AH-43's limit is 15% over the feed's normal price, never under the usual (AH-43a). A recipe may cost twice the usual (AH-45). A craft's part may cost 5c a unit more (AH-43b).
- With no max and no usual price, nothing is bought: never on a guess.

### Gold

- Buying answers `spend` for each want: `{id = 'house:<module>:<item>', cost, minutes, words, why}`. The cost is what the house's live check lists at the limit; with no check yet, the count at the limit.
- A want is bought only once `funded (id)` says Gold paid for it (MONEY-20). Until then its row is greyed "Waits for gold", with Gold's reason. It is still checked at the house, quietly (AH-29b).
- A want marked `funds` is paid by its own module: the banker's flips, from the banker's own gold.
- Gold now plans again when a module that asks for gold announces `spendChanged`. Buying does so when a check comes in, when a buy is made, and when its wants change.

### At the house

- Every want is checked with the visit's other checks, after the bags' sells and before the bank's (AH-27). A commodity buy reuses its check for the hour it counts as live (AH-30a).
- Each want is a row, keyed by its module and item. The row says the next step its press makes (AH-53):
  - "Search X" when there is no check within the hour, or for an item with no list from this opening;
  - "Price N X" for a commodity (AH-52: on Forever the first press asks the price, the next one buys);
  - "Buy N X for T" once the price is in, or for an item's auction.
- A row is greyed:
  - while the visit's checks run (AH-27), under a full scan (AH-34), or while the house answers a price or a purchase ("Waiting for the house: X (N s)", AH-42, AH-50);
  - while a post waits for his press: selling comes first, so there is gold for the buys (AH-04);
  - while another buy's price is held: one price at a time (Q-AH-29);
  - "not enough gold yet" when the purse is short;
  - "Bought X: on its way by mail" for 2 minutes after a buy of it (AH-49).
- The price request and the purchase are made only inside his press, which reaches Buying as 'Director.pressed' within the click (Q-SEC-02).

### A commodity (Q-AH-28..30)

- The press asks the price of the units the check lists at the limit, as far as the purse reaches: StartCommoditiesPurchase. A held request is cancelled first, never while a purchase is in flight (Q-AH-29).
- A price over the limit is cancelled before anything is spent, and the house's buy dialog hidden (never in gamepad style, Q-SEC-22). The item is then too dear for the visit, whatever the list showed (Q-AH-30).
- The answer is good for 60 s. Unanswered after 6 s it is let go; three of those a visit and the item waits for the next visit (AH-51).
- "Price unavailable" sends the item back to be searched first; twice a visit and it waits (Q-AH-30).
- The next press confirms: ConfirmCommoditiesPurchase. COMMODITY_PURCHASE_SUCCEEDED is the buy; _FAILED, or no answer in 10 s, is not. A success after that wait still counts (AH-48).
- The press that buys also asks the next buy's price, so each buy after the first is one press (Q-SEC-04). A purchase that fails within 3 s of such a chained ask, or a chained ask the game refuses, stops the chaining for good (saved).

### An item (Q-AH-31..35)

- An item is bought by its auction, the cheapest within the limit, from this opening's own list (House checks' `rows`). A bid at the buyout takes the whole auction, so an auction worth more than the want's count at the limit, or more than the purse, is skipped (Q-AH-31).
- One bid at a time (Q-AH-33). A win counts by whichever comes first: AUCTION_HOUSE_PURCHASE_COMPLETED, or the chat line "You won an auction for X" within 120 s (Q-AH-34). A late win still counts.
- An error ("Item not found", or the house's own error) waits 3 s for its win before the bid counts as refused (Q-AH-35). With no answer in 15 s it is let go.
- An auction bought or refused this visit is never bid on again (Q-AH-32).

### Passes (AH-44, AH-51, AH-57, AH-64)

- Over the limit, none listed, only bigger lots than wanted, refused twice, or no answer to its search three times (AH-39): the want waits greyed for the next visit.
- Too dear gives the cheapest price, the usual, the limit and how far over in the row's tooltip (AH-44).
- What did not go through is said once, at closing, on Selling's line: "Not done at the house this visit (N): ... Each row says why." (AH-64). A buy still says so: "Bought 20 Copper Bar for 10s. It arrives by mail."
- The visit (CITY-08g) ends when he leaves the town, or when it is found 30 minutes old. It is kept in the character's saved section, so a reload at the house keeps it.

### Away from the house

- In a town, a row "Buy N things at the house", at the nearest auctioneer of his faction (AH-63). It shows only funded wants that the house's own check within the hour listed at their price (CITY-20, trips on live checks only). A want never checked waits for a visit that goes there anyway (AH-54).

### What was bought (Bought)

- Each purchase is held at once, on its way by mail (AH-48, Q-MAIL-21), so a want is never bought twice.
- It stops being on its way when:
  - it lands in the bags while the house is open, within 60 s of paying (Q-UNSURE-07);
  - or a full read of the inbox more than 15 s after the buy no longer holds it among the house's mails (Q-MAIL-21: one buy may come as several mails, and Open All takes them without our collect).
- What was bought in the last 2 hours is never sold back, at a vendor or the house, unless it was bought to flip (SELL-20).
- The buys are kept 21 days, with the want each was for (`boughtFor`), so a module can tell what it already bought (Gear's "a slot bought for rests").
- Asks: `transit (item)`, `onTheWay`, `recent (item)`, `boughtNow (item)`, `boughtFor (want, days)`, `buys`.

### Not yet

- A vendor flip (AH-61, 61a, 61b) waits for Vendor's prices of every vendor met.
- Gear and crafting materials ask through `houseBuys` once their modules are built; Merchant's Favor's crates and fills do, marked `funds`.
- The House page (UI-28) and the passed rows of their own.

## Flips (Services/Flips.lua), built 11-28

**Job:** the banker's flips: goods his own scans saw sell, bought well under their usual price and sold again at the house. Ported from ArthasForever2's Rules/Money.lua (E.gate, E.houseFlip, E.offerFor, E.toCheck) and its flip stock (Game/Farm.lua).

**Who flips:** only the character switched to Banker (Characters' `banker` setting; memory banker-only-flips). It buys nothing for its own use. Its gold is its own: what it sold, and the tenth the other characters mail it. RULES.md's MONEY-14 ("Whoever is playing flips. There is no banker", 11-15) is the rule this replaces.

**What may be flipped (the gates):**
- Only trade goods the house can sell (not bound, not a quest item).
- Nothing it already holds or has on its way (AH-62: never bought twice); nothing a plan uses (the crafting module's `material` ask, once it is built); nothing passed this visit.
- Its price has 3 sellers behind it (the listings stand in for a count the scan cannot name) and 10 scans; how many people scanned never counts (AH-59, 59a, 59b).
- Sales his own scans confirmed: 10 in 7 days, on 3 days (AH-59c, memory buys-need-sales-proof). Listings that vanish never count.
- It sells fast: at least once a day, and what is listed sells within a day (MONEY-10).
- A dip, not a new price: the last day at least 85% of normal. With no normal price yet, no flip (AH-58). No flip during a reset (AH-18, once the scan marks them).
- A reliable price (DATA-04).

**What it buys, on the house's own check within the hour:**
- At most 70% of the usual price (ours), valued at no more than the median price his scans saw it sell at (AH-59c).
- Only units that still make a profit after the cut and half the deposit at risk (AH-10).
- Never more than sells in two days, its own listings counted, and never more than 200 (MONEY-12).
- Each item at most a fifth of its gold, less the small floor every character keeps (20c a level, MONEY-11, MONEY-19). The most profit first.
- Each flip must make the minimum trade: 1s, or 0.2% of its gold (AH-60).
- A flip takes what is there (AH-46). It goes to Buying as a want with `flip` and `funds`, at most the dearest unit it planned on.

**What gets checked:** the feed's dips that pass the gates (the fifth unit at the newest scan at or under 70% of the usual price) are searched after the visit's other checks, 10 a visit (AH-58).

**Flip stock (AH-62):**
- What a flip bought is kept as flip stock: the count, what a unit cost, and when. ArthasForever2's flip stock is carried over once.
- It is set against what the banker holds (bags, bank, on its way, its listings, the house's mail still in the mailbox) a second after the mailbox, the house or the bank closes.
- It is for sale only: never mailed away (the banker mails nothing but gold), and never a plan's material.
- Bought in the last day and not checked by the house within the hour, it rides in the bags to the house (AH-62a).
- Selling sells it like anything else, with one exception: it is never held back as a profession's material.
- It is never sold under its cost. The house takes it only when it nets at least what a unit cost; a vendor only when it pays 90% of that. Else it waits in the bank: "Bought to resell at X each: it waits until the house pays more" (AH-62).
- The cost fades to nothing between 14 and 45 days held (AH-06). Then it is sold as anything else is.

**Asks:** `houseBuys`, `houseChecks`, `claims`, `holds (item)`, `cost (item)` (Selling weighs every module's `cost`), `flips`, `gate (item)`, `debug`.

**The feed:** the app's prices now carry `p5` (the fifth unit's price at the newest scan) and `scans` (the scans behind the price). The Prices plug's `salesProof` gives `{sales, units, days, price, perDay}`, where `sales` is the count of sales his scans saw, as AH-59c counts them (it gave the units before). Its `dips (share, cls)` lists the dips.
