# ForeverSquire farming, gathering, drops and the HUD (build step 12)

Ported from ArthasForever2's Rules/Farm.lua, Game/Farm.lua, Rules/Gather.lua, UI/GatherPick.lua (the HUD) and
UI/Spots.lua, with their rule ids. Five modules and one adapter file:

| File | Module | Job |
|---|---|---|
| Modes/Farming.lua | Farming (a mode) | one picked spot at a time, for gold an hour or for what the plans need; the farm log and each spot's measure |
| Services/Gathering.lua | Gathering | where herbs and ore grow, which give skill, the finders, the tracking switcher, the HUD's spots, gathering on the way |
| Services/Drops.lua | Mob drops | which mobs to kill for gold or for what the plans need |
| UI/HUD.lua | HUD | the big see-through minimap with the layers modules offer, north and the way he faces |
| UI/MoneyBoard.lua | Money board | the Make Money board: what to farm, best first; a click picks |
| Services/RunPlan.lua | Run planner | plans a gathering run: three questions, up to 3 runs, what else is there, the laps |
| UI/RunPlanner.lua | Run window | the run planner's window: the questions, the runs, Go and Keep |
| Services/Fishing.lua (its FARM-26 part) | Fishing | fishing estimates for gold, and cooking to sell |
| Foundation/GameFarm.lua | (adapter) | loot sources, casts, the tracking, CVars, the minimap moved and put back |

Decided for him 11-28 (DECISIONS-1128.md): Farming farms one picked spot at a time, for gold an hour or for the
materials a plan needs; spots are ranked by measured gold an hour where measured, else the data's estimate marked as
one. Gather asks are sized to what is needed now. The tracking switcher is the one timer, only while the HUD shows and he
moves, never in a fight. The HUD draws only while it shows and he moves or turns, or a layer changes.

## Farming (Modes/Farming.lua), a mode

**The farm log** (FARM-02, FARM-03, FARM-15, Q-LOOT-05..08):
- Every loot window from a place he can go back to is recorded: the mob, its skin, the node or the water; the zone and
  spot; the coin; the items; the seconds since the last loot.
- The source is the loot window's GUID (Q-LOOT-06). A mob's name and level come from reading it as his target or under
  the mouse; a node's name from the cast that opened it (UNIT_SPELLCAST_SENT's target), its kind from the spell's name
  (Herb Gathering, Mining, Skinning, Fishing), matched within 10 s. IsFishingLoot marks a catch.
- A second loot of one creature in a session is its skin (Q-LOOT-07). The coin is the purse at the close less the purse
  at the open (Q-LOOT-08).
- A pocket picked counts in the session only, never as a spot, and the corpse after it is the mob's own loot (FARM-15a).
- Loot from no place (a disenchant, a clam, a bag) is never recorded (FARM-15).
- Kept summed by spot for the account (a spot: its loots, timed loots, seconds, coin, items, skins, levels, middle), and
  each character's last 2 hours of loots (FARM-11). Announced as `Farming.looted (rec)`.

**What an item is worth** (FARM-07, FARM-16): the house's net as far as the house takes it: full when the listings clear
in a day, half within 3 days, else the vendor's price; a listing that came back unsold counts as more stock ahead; a
falling price is discounted by its fall, never under half; the house's sales are split between the characters holding
it. An hour's worth: the house takes no more an hour than it sells, the rest at the vendor's price.

**The spots for gold** (FARM-03, FARM-07..12):
- Measured first: a spot of his is measured after 3 timed loots and 2 minutes (FARM-03). A mob there in his band, a node
  of a skill he has; never the other side's home zones (FARM-08, 09). A mob spot dropping its best guide drop at under
  half the guide's rate after 20 loots is marked (FARM-10).
- A spot's own sessions, once 10 minutes are known (ours), are its gold an hour: what he earned there (`rate`).
- The rest are the method modules' estimates (`farmSpots`), marked as estimates.
- Each is weighed against the trip (Travel's minutes, else 20, FARM-09): its gold an hour over an hour's farming and the
  trip; the zone he is in counts double (FARM-12).

**Where an item comes from** (FARM-11, 12, 14): his own loot of the last 2 hours first, then the account's measured
spots, then the method modules' ways (`farmWhere`), quickest first with the trip; mobs over his level and the other side's
lands last.

**What the plans need farmed** (FARM-01, 17, 18, 19, 20, 22, 23, MONEY-22, PROF-22):
- Every module that wants something farmed answers `farmWants (key)`: `{{item, count, why}}`, and announces
  `<Module>.farmWants` when that changes. Asked once a character a pass. Who asks today:
  - Craft routes (`farmWants (char)`, FARM-19, the-150-push's "buy then farm"): only the character in Crafting Mode
    crafts, so only its routes (its push routes to 150, else the routes it levels). "Now" is each route's next 2 stretches
    from the skill it has. A part our own gathering is the cheapest source of (PROF-63), or that nothing sells, is asked
    for those stretches. For the push the path plans on the whole account's spare gold (each character's reserve kept):
    once that stops covering a stretch's house parts, those parts are farmed in full from the skill now to the end of
    the 2 stretches past the gold, none of them bought (MONEY-22, FARM-19). What the crafter holds and has on its way
    comes off. Said again only when its asks change. Farming sums the asks, so a part one route gathers is gathered for
    every route (FARM-19).
  - A short purse (MONEY-22): Gold marks a house buy of a material (a craft's part, or a trade good) it leaves unpaid
    `gathered` when Farming can farm it (`farms (item)`: not bought only, FARM-18, and some way of his reaches it), and
    then every buy of that material, none of it bought (FARM-19); the gold that frees is paid down the list again. A
    material he cannot farm waits for its gold. Farming asks the unpaid count, less what the plans' own asks already
    want of it (the same need seen twice). His own only: Gold plans the character playing.
  - A quest's crafts (PROF-22, quest-crafts-done): a quest in his log asking for something one of ours makes (Recipe
    data's maker, that character's book) has its parts farmed by the maker: what nothing sells (no vendor, no house
    price), and the house's parts while his spendable gold does not cover them; a part one of the maker's recipes makes
    is followed to its own parts, two deep. The making and the house buy are Quests' (PROF-22's other half, not built);
    once Quests answers `farmWants` itself, Farming's own steps aside.
- Green or "Scarce" is bought at the house while it has a price, never farmed (FARM-18).
- What the other characters hold beyond their own wants comes by mail (FARM-20).
- An ask is at most an hour of its quickest way, never days (FARM-17; his 11-09 "Gather 1441 Copper Ore").
- A character whose primary professions only gather gathers for the others; one with the profession gathers for those
  without it (FARM-22, 23). The mail is Mail's, from the wanting module's stock.
- `wants (key)`: `{{item, name, count, need, why, forChar, ways}}`, his own first, the easiest first.

**The pick** (FARM-06, FARM-13): his pick on the Make Money board, a spot or an item with one of its ways. It lasts 2
hours (a setting) from the pick or its last loot in its zone.
- While Farming leads, the pick is the mode's step; in any other mode it is his own Now errand (`asked`), so it leads
  there in a quiet mode too.
- In a town, while a town errand waits, it waits greyed: the town's work first (CITY-16).
- With no pick, Farming's steps are what a press would pick (the top material ask, the best spot for gold) and "Open the
  Make Money board". They have no place: nothing leads him anywhere on an estimate (trips on live checks only).

**The session** (FARM-04, 05, 28, 29):
- It starts by his press at the spot (within 150 yd), or by itself with his first loot in the picked zone out of a town.
- It stops by itself at a hearth, in a city (a capital or a town with a bank) once it has been out of one (never a
  questing town), and at a logout (a session last noted 5 minutes or more before the next login ended then).
- Stop (the board's, or the Companion's while Farming leads) ends it and drops the pick (FARM-04a).
- At its end a chat line: the minutes, the loot's worth, the coin, what of it the plans need. Its gold and minutes are
  added to the spot's own measure.
- An item pick counts its goal down (the ask when it started): each pickup says its count in chat; at the goal a "Done"
  line, and the press sets the next batch or ends it when the plans ask no more. The row shows the session: the goal or
  the minutes and gold, with the rate an hour after 3 minutes and the last pickup in its why.

**Chat** (FARM-25): a pickup of what the plans need says how many are left, once per change; the login line lists them.

**A run picked** (FARM-32): the run planner's Go makes the run Farming's pick (kind `run`): its zone, the area's middle
as its place (the trip there is the pick's, Shortest Path when far), its first plan item counted down by the session
(FARM-28) and shown as what he farms (FARM-46). Its row reads "Gather ore in Elwynn Forest", "Start the run: ..." at
the spot. A session under way for another pick ends first.

**Asks:** `steps`, `worth (item)`, `perHour (item, units)`, `spots`, `where (item, count)`, `wants`, `farms (item)`,
`pick`, `session`, `target` (FARM-46: what he farms now), `rate (spot)` (no spot: his best measured: what Gold may read
as his farming rate), `board` (with `cooks`, FARM-26), `measured (spot)`, `spotsOf (kind)` (the account's spots of a
kind), `keepOut (side)` (FARM-09's area ids), `debug`.

**Announces:** `Farming.steps`, `Farming.looted (rec)`, `Farming.target`, `Farming.session` (the session at a start;
nil, the session and its summary at the end), `Farming.board`, `Farming.openBoard`. **Listens for** `Run planner.go
(run)`, `Gold.plan` (only when what it leaves to be gathered changes), `Quests.logChanged`, `Professions.read`,
`World.places` (a bank he met counts for a city at once; the banks are World's `spots ('bank')`).

## The run planner (Services/RunPlan.lua, UI/RunPlanner.lua)

Ported from ArthasForever2's Rules/RunPlan.lua, UI/RunPlanner.lua and Game/Farm.lua's run checks and laps.

**Opened** by "Plan a run" on the Make Money board, by a press on Gathering's "Gather N X" row (that item ticked, the
goal on the plan's items), by "Plan the next run" (FARM-35), and `/fsrun`. Worked out in slices of 3 ms a frame only then
("Working out the runs..." meanwhile); a new answer starts it again.

**The questions** (FARM-31), each answered already: what for (a bit of everything, the default; plan items, ticked from
Farming's wants a herb or ore of his gives; skill; gold); herbs, ore or both (asked only of one with both: with one skill
its own button, named with its rank); 15, 30 or 60 minutes (30), his free bag slots beside it.

**The runs** (FARM-32, 32a, 32b): up to 3, best first for the goal. The zones: those of the nodes his skills gather
whose mobs top out by his level + 2 (Gathering's reach; ArthasForever2's roadmap bands are not carried), never the
other side's home lands. In each, every spawn spot of those nodes (Gather data's and his own finds, 10 yd ones one), each
weighted for the goal (mix: its gold, 30s a plan unit, 20s a skill point); the area where the weight comes round most a
minute (30 centres, 150 to 900 yd); its lap walked through its spots (nearest next, then 2-opt; 90 at most, the rest
estimated), never under 5 minutes; the time asked is the whole run, the trip there included. What it brings: a quarter
of the spots have their node up as he passes until his laps say (FARM-36), a herb gives 2, an ore 1.5; the items, the
gold at Farming's worth, the skill points by the colours (orange to 25 over the node's skill, yellow to 50, green to 100,
grey after; a skill-1 node counts from 0, FARM-32b), the chance Classic's rule corrected where Craft routes keeps his
records, none past the cap; the plan items ("Copper Ore 30 of 40"); the stacks against his free slots; the zone's mob
levels beside his. A run's words: "Elwynn Forest · 4 min away · lap 7 min · Copper Vein 55", "In 30 min (26 there):
Mining 50 → 73 · about 6s 87c", "Mobs 1-10 (you 23) · estimated", and "While there: ...".

**While you're there** (FARM-34): his quests in that zone (the log's zone headers), the drops his plans need from mobs
near the run's area (within its radius + 60 yd), and for a character with Lockpicking the chests there
(ArthasForever2's lockpicking places, SKILL-11's list, his skill within their band, his side's).

**Mid-run** (FARM-35): on a run under way (its session), when its goal is met, every node of it turns grey for him, its
minutes are up (looked at once when due, and at each loot), the bags are full, or a lap brought under half what was
expected: "Plan the next run: <why>" on the Quick button (the farm row keeps the To do, FARM-28) and a chat line, once
each a session; its press opens the planner. It never switches by itself. It goes with the pick.

**The laps** (FARM-36): ForeverSquire leads round the spots by the HUD's next-spot marker, not a circuit (FARM-33 is not
built), so a lap is the run's area covered: every spot of it checked once (Gathering's `Gathering.checked`, the
finders' range passed over it, FARM-42b), with the run's herb and ore loots since the last lap. The last 20 are kept for
the account by run (its zone and kinds); from 2 laps their share of spots that gave a node replaces the quarter. "Keep
this run" while a run is picked keeps it by name ("Elwynn Forest (ore)") with what its session brought an hour so far
(from 3 minutes); kept runs are listed first, each with a Go. When every node of his that gives the run's first plan
item is grey for him and another playing character still gets skill from one, the planner names it (a gatherer first,
then the highest rank; FARM-22, 23, 32c).

**Saved:** account `circuits` (laps by run), `kept`; the character's notice, the lap under way and what was said.
**Asks:** `view` (what the window shows), `runs`, `working`, `kept`, `measuredYield (key)`, `whileThere (run)`,
`colour (rank, skill)`, `betterGatherer (run)`, `debug`. **Announces:** `Run planner.open`, `Run planner.runs`,
`Run planner.go (run)`. **Listens for** the window's `Run window.set (question, answer)`, `.tick (item)`, `.go (i)`,
`.goKept (i)`, `.keep`, `.shown`; `Money board.plan`, `Gathering.planRun (item)`, `Gathering.checked (spot)`,
`Farming.looted`, `Farming.session`.

## Fishing and cooking as money makers (Services/Fishing.lua, FARM-26)

**Fishing estimates** (`farmSpots`, `farmWhere`), marked as estimates on the board; a water he measured (3 timed
catches and 2 minutes) is Farming's own:
- a water he fished too little to measure: what each of his catches there brought, at his catch pace;
- the fishing pools of pfQuest's data (the Drops plug's `pools`: its objects named as the game names them, "Oily
  Blackmouth School", "Stonescale Eel Swarm", "Floating Wreckage" ...) in a zone his Fishing lands every catch in (each
  water's skill from ArthasForever2's Data/NodeData.lua, VMaNGOS's skill_fishing_base_level + 95), each catch giving
  the pool's items at their chances; never the other side's home lands.
- His catch pace: the seconds between his own fishing loots (5 timed catches or more), else a catch every 20 s (ours).

**Cooking to sell** (FARM-26 with PROF-41b, 42, 43, 43a; buys-need-sales-proof): a dish the character's Cooking book has
learned is cooked to sell only when our own scans saw it sell (10 sales on 3 days, Craft routes' `confirmed`), valued at
their median after the house's 5%; its parts at their usual price (fished ones too: what they would sell for), a
vendor's at its price; a part with no price at all leaves it out. It must make 1s a craft and clear its parts by 30%. A
batch is a fifth of a day's sales, at most 20, made from what he holds (his catch, the bank) and what a vendor sells.
It is the executor's craft (`crafts`: "Make 2 Brilliant Smallfish", in a city, on his press); its vendor parts are one
Gold ask a dish (`spend`, the profit's minutes) and bought only once paid; the held parts are kept from a sale meanwhile
(`claims`). It waits while Crafting Mode holds the character (PROF-41b). The board lists them under "Cook to sell".

## Gathering (Services/Gathering.lua)

**The spots** (FARM-42, 42j, 42m): Gather data's spots of each map (GatherMate2_Data's Forever set) and every herb or ore
he gathers himself, kept for good when more than half a percent of the map from those known. Close ones (10 yd) are one,
at their middle, reaching over each. A map's spots are made over frames (3 ms a frame) and kept for the session, the map
before as well, no more.

**The node data:** each node's skill and drops from the Drops plug (pfQuest/VMaNGOS node table). A node gives no skill at
its skill + 100, a skill-1 node from 100 (FARM-32b).

**How each node shows** (FARM-47, 42c, 42e, 46, 47a): three switches, any together: Money nodes, Skill ups, Currently
farming; a node shows when any switch on wants it, else it is a dark dot (small, a dark earth colour, fully opaque over
the game's dot); none on, all show; a bingo node always shows, ringed in gold. A node above his rank is only ever a dark
dot. What he farms (Farming's target, a node giving it in 25% of its picks or more) shows however grey.

**Money and bingo** (FARM-47a): a node's worth a pick is what it gave him (10 picks or more), else the data's chances,
at Farming's worth; a money node is worth twice the zone's usual pick or more; a bingo node has a drop under 10% a pick
worth an hour of his farming (Farming's rate, else Gold's) or more.

**The marks it offers the HUD** (`hudMarks (view)`):
- On the HUD (FARM-42i, 42l): the dark dots within the finders' range (185 yd, measured, FARM-42h), the bingo rings, and
  the next spot to walk to: of the spots he tracks that show, not checked and beyond the range, the one whose walk checks
  the most spots a yard; it stays unless another is clearly better (a quarter), picked again every 2 s at most, at once
  when it is checked; on the rim when off the HUD, with its yards.
- On the minimap in the corner (FARM-42, 42h; off for a new copy): each spot's own picture, faint beyond the range, gone
  within it while its finder is on; the dark dots; the rings. The nearest 80.
- A spot within the range while its finder is on is checked: skipped 10 minutes, kept over a reload an hour (FARM-42b,
  CITY-08g). A kind whose finder was on within 30 s still counts while the other finder is (FARM-42g).

**The finders** (FARM-44, 44a, 44b): a character that mines or picks herbs and has the finder, out in the world with none
on (still so 2 s later), gets the Quick button's "Turn on Find Minerals" (Find Minerals first); one finder on is enough.

**The tracking switcher** (FARM-45, 45a): with Mining and Herbalism both, Find Minerals and Find Herbs take turns every
3 s while he moves and the HUD shows; never in a fight, a cast or a flight, never while TrackingSwitch_X is loaded; what
he farms holds its finder (FARM-46). The game's sound effects are off for half a second around each switch; a login
after a crash then puts them back. This is ForeverSquire's one repeater besides Travel's (`('Gathering', 'tracking')`).

**On the way** (FARM-17, FARM-21, PROF-04b), out of town only, as 'way' needs (shown when near, never a trip):
- "Gather 30 Copper Ore": a node that gives what a plan wants (Farming's wants, an hour at most), at the nearest such
  spot on his map, never a node grey for him (FARM-32c).
- "Mine Tin Vein: 12 behind": a gathering skill behind the pace (6 a level to 150 at 25, then to 225 at 45 and 300 at
  60, and never under 5 x (level + 2)) and under its cap, at the nearest spot that still gives skill. Only on the
  character switched on for it in Craft routes when one is; Craft routes has no switch for gathering, so every character
  with the skill keeps up.

**For Farming:** `farmSpots (key, who)`: every node his skill gathers, in the first zone of its spots his level reaches
(its mobs top out by his level + 2, never the other side's), 20 nodes an hour (ours) each giving its items at their
chances times a node's yield (2 a herb, 1.5 an ore, FARM-32a). `farmWhere (item, count, key, who)`: one row a zone in
reach, its biggest patch (FARM-27a).

**Settings** (character's own): moneyNodes, skillUps, farming, oreHud, herbHud, oreMap, herbMap, switcher; onTheWay
(account).

**For the run planner:** a press on a "Gather N X" row opens it with that item ticked (`Gathering.planRun (item)`,
FARM-31); a spot newly checked is said (`Gathering.checked (spot)`, FARM-36's laps).

**Asks:** `hudMarks`, `kinds`, `gives (item)`, `node (name)`, `pace (level)`, `values (map)`, `farmSpots`, `farmWhere`,
`found (kind, map)` (his own finds), `noSkill (rank, skill)`, `debug`. **Announces:** `Gathering.hudMarks`,
`Gathering.checked`, `Gathering.planRun`.

## Mob drops (Services/Drops.lua)

- `farmSpots` (FARM-02, 07, 08, 09): the mobs from 4 under his level to his own (the Drops plug's units), his side's
  zones only, each worth its drops of 2% and up at his kill pace: Pace's measured cycle once it has one, else 40 s at
  his level and 30 s at 4 under (ours), never quicker than the mobs come back.
- `farmWhere` (FARM-14, 24): the mobs that drop an item, an elite at 2.5 times the pace; over his level by more than 2
  and the other side's lands go last.

## The HUD (UI/HUD.lua)

**When it shows** (FARM-40, 40d, 40h): switched on for this character (off at first; a copy that had ArthasForever2's
HUD on keeps it), out in the world: not dead, not on a taxi, not in an instance, not in a capital, not within 60 yd of a
small town's mailbox, bank or auction house. `/fshud` switches it; `/fshud menu` opens its menu. Its clear picture is a
new file the game finds only at its next start: until then it says so once.

**Showing** (FARM-40, 40a, 40b, 40e, 40f, 40g, 40i, 40j, 40k; the adapter's FS.game.hud):
- The game's own minimap, 0.6 of the screen's height, in the middle, turning with him (rotateMinimap on, what it was
  kept to put back), at the widest zoom, never taking a click or the wheel, its map picture see-through.
- Its own mask goes back on top of any mask set while it shows (OneForAll's square); his own is put back after.
- Everything else on or around the minimap is faded to nothing (never hidden), an addon setting it visible again faded
  at once; an icon of a switched-on layer keeps its alpha (GatherMate2's, RareScanner's, other addons', known by
  HereBeDragons' registry).
- Every tracking but the finders and the quest ones is switched off while it shows (never in a fight or a cast), by
  name, kept in the saved data to come back; a switched-on layer ('town': flight masters, innkeepers, the rest) keeps
  its tracking. Put back only once the game reads it on, three tries a session. Once a character, out of the HUD, every
  quest tracking found off is put back on.
- Going back: everything as it was, and a moment later the minimap set up again and its map redrawn by a zoom step.

**The marks** (the layers modules offer, `hudMarks`): asked again when he moves (Travel.moved), when a module announces
`<Module>.hudMarks`, and when the HUD comes or goes. Placed every frame only while he moves or turns
(PLAYER_STARTED/STOPPED_MOVING, _TURNING, _LOOKING), one frame more, then nothing runs.

**North** (FARM-47b): an N of three bars riding the rim where north is, its foot on the edge, turning with him; a gold
tick at the top, just inside the rim, for the way he faces.

**The menu** (FARM-43, 47c): the HUD for this character, the three node buttons, the ore and herb spots on the minimap
and the HUD, the switcher, and what else shows on the HUD; each switch is its module's own setting.

**Settings** (character's own): town, rares, other, gathermate. **Saved:** on per character, the copy's default, the
trackings to put back, the camera turn to put back (ArthasForever2's HUD record carried once). **Asks:** `shown`,
`status`, `debug`. **Announces:** `HUD.shown (on)`. **Listens for** `Companion.hud`, `Companion.hudMenu` (a Companion
button, when its owner adds one).

## The Make Money board (UI/MoneyBoard.lua)

What Farming offers (its `board` ask): what the plans need farmed (each with up to two ways), then the spots for gold,
each with its gold an hour marked "(estimate)", "(your loot)" or "(your sessions)", its zone and spot, and the trip, then
what the cook makes to sell (FARM-26). A click picks (`Money board.pick`); "Stop farming" ends the session and the pick
(`Money board.stop`); "Plan a run" opens the run planner (`Money board.plan`, FARM-31). `/fsmoney`, Farming's "Open the
Make Money board" row, or `Companion.money` opens it.

## Left out, on purpose or for later

- Circuits (FARM-33, ROUTE-09): one waypoint a spot round a run, learned from his laps (passed-by spots left out, bend
  points). The run planner is built; the HUD's next-spot marker (FARM-42i) leads round a run's spots, and a lap is its
  area covered.
- FARM-38 (rising materials): it needs the price feed's daily history, which ForeverSquire's Prices do not carry.
- Skinning spots and estimates (ArthasForever2's SkinData): not carried into ForeverSquire's data.
- Open-water catch tables: no data carries what a zone's open water gives, so the fishing estimates come from the
  pools and his own catches only.
- FARM-41 (asking the minimap what it shows): FARM-41c found the game never answers; dropped.
- The training of the next gathering rank and its savings (FARM-21's second half): Training's.
