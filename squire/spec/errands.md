# ForeverSquire Errands (Director/Errands.lua; adapter Foundation/GameErrands.lua)

**Job:** turns a town's needs into numbered stops on the shortest walk (JOBS.md "Errands"). Ported from ArthasForever2's
Core/Errands.lua, the town visit of Game/Sched.lua and Game/Position.lua, and UI/Companion.lua's Ready to leave, Go now
and town lines.

## What Errands may and may not decide

- Errands never sets or changes a need's urgency or its cost. Only the module that raises a need does
  (squire/spec/director.md).
- It chooses which of the town's needs become stops on this visit, groups them by place, orders them and numbers them.
- Urgency decides what is on this visit:
  - **Now:** always.
  - **Soon:** when this town can meet it.
  - **On the way:** when its place is near (Travel's `near`).
  - **Someday:** only when nothing else waits.
- The rest goes on the "Next city: N things waiting" line (CITY-17).
- The mode in control still decides what shows at all. No Mode hides Soon needs, so in No Mode Errands only orders what
  is shown.

## How the Director asks

- After building its list, the Director asks `order (list, {town, mode, shows})`.
- Errands gives back the list, reordered in a town.
- Each row of a town stop carries `row.stop`, the stop's number.
- What this town cannot do leaves the list. Errands counts it on its own line.
- Out of town the list comes back in its own order. Only CITY-15 and CITY-19 grey rows there.
- On a flight (Travel's `flying`, UI-45, CITY-08a; 11-29) the list keeps the order and the stop numbers of its last build
  on the ground, and what is new comes after them. No town is entered or left up there and nothing is said.
- The Director builds once a frame at most, and only when something changes, so Errands runs only then. It never runs on
  a timer.
- Each build is a few small loops over the rows shown. It uses Travel's yards and the adapter's cached world positions,
  and asks nothing heavy: no flight sums unless a trainer or vendor is more than a 10-minute walk away.

## The order in a town

- **Now needs stay above the walk.** Examples are Find's "Go to X" and a red repair. This choice is one setting,
  `nowFirst`, on by default until he answers; off, Now needs join the walk, nearest first.
- **Then the town's stops, in walk order.** The walk starts from where he stands and goes nearest first (CITY-08). Only
  the order of operations (CITY-09, CITY-11) and the stop at his feet (CITY-10) bend it.
- **Then the mode's steps and the field.** These are gathering, farming and mob drops: the town's work comes before the
  field (CITY-16).
- **Greyed rows stay on the list,** after the walk, and are never numbered (CITY-09b).

## Grouped by place (CITY-12, CITY-12a, CITY-13)

- Each of these is one stop, however many needs it has:
  - the bank (every banker);
  - the house (every auctioneer);
  - the mailbox;
  - each vendor, trainer or NPC by its id;
  - a spot with no NPC.
- A stop's place is the nearest of its rows' places.
- A row with no place is done where he stands (CITY-13). It has no number and comes first (CITY-10).
- A Now row above the walk brings its place's other errands up with it, under the same number.
- Inside a stop, the rows go in ArthasForever2's order:
  - sales first, then collecting the mail;
  - then the bank's takes, then mail out;
  - then the buys, then the put-aways;
  - then repair, training and crafts.
- Junk riding along at a vendor still a walk away is listed after the stop's own reason (CITY-08d).
- The put-aways lead while the bags are full (BANK-14).

## What a row is

- Errands reads each row's kind of work from the module that raised it. For example, Vendor's `shop` is a vendor buy,
  Job board's "Take ..." is a bank take, and Mail's `mail` is collecting the mail.
- A need may say it itself with `errand = {kind, at, from, items, parts, ready, cost, craft, fight}`. The Director passes
  `errand` and `ahead` through.
- The fields:
  - `kind`: one of bank-take, bank-put, mail-collect, mail-send, vendor-sell, vendor-buy, repair, house-buy, house-sell,
    house, train, craft, turnin, quest, field.
  - `at`: the stop's key.
  - `from = 'bank' | 'mail'`: a stack still to fetch.
  - `items`, `parts`: item ids that let a craft wait only for its own fetches.
  - `ready = false`: a craft whose parts are not in the bags.
  - `cost`: copper, for the purse.
  - `craft`: this row is a craft's part or tool (CITY-08e).
  - `fight`: a fighting supply (UI-40).
- `ahead = true` marks getting ahead (CITY-02). A Someday need counts as getting ahead too.

## The order of operations (CITY-09, 09a, 10, 11)

- A **hard** wait is never skipped.
- A **soft** wait is skipped by a stop at his feet: within 40 yd of where the walk stands (`atFeet`).
- The waits:
  - A craft waits for the town's fetches: the bank's takes, vendor and house buys, and collecting the mail. The wait is
    soft while its crafts are ready (CITY-09a: standing at the station, the ready crafts are made first). It is hard when
    a need says `ready = false`.
  - Mail out waits for the fetches and the crafts. This is hard: never mail out before the making (CITY-10).
  - The bank's takes wait for the sales while the bags are full (soft).
  - A put-only bank stop waits for the house, collecting the mail and the crafts (soft). When the bags are full it goes
    first (BAG-31a).
  - Collecting the mail waits for the house buys. This is hard, as CITY-10's words say ("never ... mail in before the
    house buys").
  - When the purse cannot pay for the buys left, the mail leads instead. The buys and training then wait for its gold
    and for the sales (soft, CITY-11). The purse is short only on costs the needs state (`errand.cost`). Nothing is
    guessed.
  - Something still in the bank or the mail waits for its take or collect (hard, SELL-18).
- A stop of nothing but getting ahead is walked after every catch-up stop (CITY-02).

## The visit (CITY-05, 06, 07, 08a..i, 14, 15, 18)

- **In a town:** Travel's one answer (CITY-05, CITY-06): a capital, or within 150 yd of a mailbox, bank or auction house
  of his side. A dungeon is never a town (FIELD-03).
- **Which town:**
  - A capital by its map, named as the game names its zone.
  - Any other town by its nearest mailbox, bank or house. It is named for the subzone he first stood in there, and that
    name is kept in the saved file.
- **The town's reach (CITY-07):**
  - In a capital, its own map, or 300 yd.
  - Elsewhere, 300 yd of him or of where he came in. CITY-07's words say 250 yd; ArthasForever2 used 300 everywhere, and
    TRAIN-03 names 300. This is the `reach` setting, his to confirm.
  - The visit ends 150 yd past where he stepped out of the town (`leaveYards`), or in another town (a flight or a hearth
    too).
- **The journey is set once (CITY-08a):** `settle` seconds after he arrives, at the next change. From then on:
  - its stops keep their order while he walks;
  - a stop whose work is done leaves at once;
  - what is new on the visit is numbered after the set stops.
- **A checkpoint (CITY-08a):** when he closes a counter's window (the bank, the house, the mailbox, a vendor, a trainer),
  what is new joins the journey once. It goes in at the shortest detour, after any stop it must wait for. The chat says
  "Journey: + <its row>". A stop never goes ahead of one it must wait for (CITY-08b).
- **A place whose window he closed this visit takes no new work (CITY-08c):** new rows there grey in place with "Next
  visit: you were already there". What the place still had stays: its rows as he opened its window and as he closed it
  (a module may drop its trip row while the window is open), and the modules whose rows it or its open window showed.
- **What still goes back to a closed place:**
  - putting things in the bank before he leaves;
  - collecting mail a plan needs now;
  - training;
  - what a craft of this visit needs (`errand.craft`, CITY-08e);
  - the junk's sale while the bags are full (BAG-28a).
- **Two more CITY-08 rules:**
  - A row put off stays put off when a window closes (CITY-08h).
  - New work at the window open now is never put off (CITY-08i).
- **What lasts the visit (CITY-08f, 08g):** its journey, the places done, Go now and what was said. All of it is kept in
  each character's saved data. It is picked up again after a /reload or a switch of character in the same town within
  30 minutes (`keepMinutes`). A visit found over at login is forgotten without a word.
- **In a town nothing waits for a "next visit"** beyond that one visit's closed windows (CITY-14): the bank, the house and
  the mailbox come round again as stops.
- **Out of town (CITY-15):** what a place he just left had born since he left it greys "Next visit: you were just there",
  for 2 hours at most (`leftHours`).
  - What was there and left undone still sends him back.
  - Opening that place's window again lifts it.
  - Now rows and his own asks never wait.
- **The chat (CITY-18):**
  - Once the journey is set: "<Town>: N stops, the nearest first." (or "N things to do where you stand.", or "nothing to
    do here.").
  - Leaving: "Left <Town> with N errands for the next town." or "<Town> done."

## The lines under the rows (CITY-01..04, 17)

- **Ready to leave (CITY-02, 03, 04),** in a mode that plans town visits. It is always there in a town, so a city always
  has To dos for the visit. It reads one of:
  - "Ready to leave? N first";
  - "Caught up: ready to leave" (only getting ahead is left);
  - "Done here: leave whenever you like" (only field work is left);
  - "Ready to leave: caught up".
- Field work and the mode's steps never hold it back.
- Nothing is pressed to leave: he walks out. Its hover lists what is left. A click says it in chat.
- **Next city (CITY-17):** "Next city: N things waiting" counts what this town cannot do. Those needs are no rows.
- CITY-01 (every visit planned so he leaves up to date) is the modules' needs taken whole on each visit. Errands adds no
  need of its own.

## A far trainer or vendor (CITY-19)

- A trainer, vendor or repairer more than 10 minutes away (`farMinutes`; Travel's minutes, a flight counted) comes off
  the button: it is greyed "A long trip: a click points the way".
- Its words gain the zone. Its why gives who, the zone and coordinates, and the minutes.
- A click (his pick) still leads the way.
- Now rows are left alone: TRAIN-16's teleports are "a trip of its own". His own asks are left alone too.

## Go now (UI-40, UI-40a)

- "Go now" sits in the companion's header, beside Find. It works only in a town.
- What stays doable:
  - urgent rows;
  - the leaving kit (repair, junk, food and drink, ammo);
  - needs marked `errand.fight`.
- The rest greys "After Go now" in place. The kit's stops are numbered nearest first.
- The header button then reads "Full list", which brings the rest back.
- Go now ends when the visit ends. It is kept with the visit over a /reload (CITY-08g).

## Wayfinding reads the same numbers (ROUTE-14, UI-57, UI-59)

- The head marks, the world map's discs and the minimap's numbered dots take a row's `stop`. So a town's stop has the
  companion's number everywhere, one disc a stop.
- Out of town, where rows carry no number, they number the list's order as before.

## Asks and announcements

- **Asks:**
  - `order (list, ctx)`: the Director's.
  - `lines`: the town's lines, `{text, tip, color}`.
  - `goNow`.
  - `visit`: town, stops, next city, journey, version.
  - `debug`: the town, the journey and its version, each stop's number and waits, what is done, the places left, the
    open window.
  - The functions `kindOf`, `groupOf` and `placeOf` (FS.errands) for tests.
- **Announces:**
  - `Errands.changed`: a visit begun or ended, a counter opened or closed, Go now. The Director builds again.
  - `Errands.lines`: the Companion redraws its lines.
- **Listens:**
  - `Travel.changed`;
  - the counters' windows (BANKFRAME_OPENED/CLOSED, AUCTION_HOUSE_SHOW/CLOSED, MAIL_SHOW/CLOSED,
    MERCHANT_SHOW/CLOSED, TRAINER_SHOW/CLOSED);
  - `Companion.goNow`;
  - PLAYER_LOGOUT.
- **Adapter:** `Game.mapName (map)` (C_Map.GetMapInfo), for the far trip's zone.

## Not ported (yet), and why

- The vendor picked for junk staying for the visit, and new junk waiting once junk was sold (CITY-08a, 08c). In
  ForeverSquire junk is sold only at a vendor he has open (Vendor's `sell` has no place), so it is never a stop.
- Item-level matching (a craft waiting only for the fetches of its own parts, a post waiting for its stack's take).
  Today's needs carry no items, so a craft waits for every fetch in town, which is the safe reading of CITY-09. A module
  can give `errand.items` and `errand.parts` to make it exact.
- The purse's shortness (CITY-11, CITY-09). It acts only on `errand.cost`, which no module gives yet. Gold funds every buy
  before it is raised, so a short purse should be rare.
- ArthasForever2's level-plan veins (JOURNEY-01..05), Crafting Mode's helper filter (JOURNEY-06, 07) and the quest-loop
  order (QUEST-07k). These are the modes' and the Job board's in ForeverSquire: the mode's steps come after the walk in
  the mode's own order.

**Tests:** squire/tests/test_errands.py.
