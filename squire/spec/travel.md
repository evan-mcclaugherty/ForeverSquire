# ForeverSquire Travel and Wayfinding (build step 5)

The HUD moves to the Gathering step, because gathering spots are its main layer (11-28).

## Travel (Services/Travel.lua; adapter Foundation/GameTravel.lua)

**Job:** where he is and how far things are: in a town or not, near or not, minutes away, arrived.

**Settings (starting values):**
- in a town within 150 yd of a mailbox, bank or auction house (CITY-05);
- near within 300 yd;
- arrived within 6 yd (UI-24);
- a run is 7 yd a second;
- a flight master whose path he lacks is a row within 500 yd (ROUTE-16, ours).

**Reads:**
- His position, through the game adapter: once a frame at most (Q-MAP-03), with world yards from the game's own conversion (Q-MAP-04), and none inside an instance (Q-MAP-01).
- On every zone change and loading screen.
- Only while he moves (PLAYER_STARTED_MOVING to PLAYER_STOPPED_MOVING), twice a second. This is the one repeating timer on the allowed list.

**On a flight (UI-45, 45a, 45b):**
- The flight he takes (his click on the flight map, or ours, ROUTE-17) is read from the game's TakeTaxiNode, hooked as a function (never a frame of the flight map). Its node's place, on the zone map under the flight map's spot, is kept in the saved file with the time.
- Once the game says he is on a taxi (a beat after the flight is taken, or after the control is lost), Travel waits: nothing is read, no town is entered or left, no `changed` or `moved` is told, and nothing is asked of Shortest Path (walks, plans).
- For every module he stands where the flight lands (`here`, `inTown`, `yards`, `near`, `minutes` from there), built once at take-off. A landing read over an hour ago is no guide.
- `bearing` answers nothing, so the compass shows no stop. To do shows a greyed Now row: "On a flight: To do waits until you land".
- Landing (control back, off the taxi) catches up once. A reload in the air takes the saved landing back.

**Asks:**
- `here`, `inTown` (a capital (Q-MAP-06), or within reach of a mailbox, bank or auction house of his side), `flying`, `near (place)`, `yards (place)`.
- `minutes (place)`: the quicker of the walk and a flight. The walk is the straight line at a run, a quarter more for the way (ROUTE-06c). A flight is the walk to one of the three known points nearest him, the flying time (Route data's measured seconds, through points he knows only), 10 s at each flight master, and the walk on from one of the three known points nearest the place. Nothing across the sea until boats and teleports come in.
- `minutesBetween (a, b)`: the same between two places, never Shortest Path's time.
- `knows (name)`: whether this character knows a flight point. `mapRead`: whether his flight map was ever read the right way.
- `bearing (place)`: radians from north toward west, as the game's facing counts (Q-MAP-05), and the yards.
- ROUTE-07: `nearest (list)` (the place, its straight-line yards for the yard limits, its walking yards), `walk (place)`, `walkBetween (a, b)`, `walkKnown (a, b)`.

**Walking yards (ROUTE-07):**
- In a town everything goes by the straight line.
- Out of one, the nearest of a kind goes by the walk Shortest Path works out in the background (its EstimateWalks, under its own frame budget). One search goes from where he stands to the 4 nearest by the straight line (ROUTE-07b's number), never one question a candidate.
- From where he stands the walks are kept until he moves 10 yd. Between two fixed places they are kept in the saved file, by its walking maps' version (NavVersion); ArthasForever2's book is taken when its version matches.
- Never on a flight, in a fight or inside. Refused in a fight or while it loads, it is asked again 5 s later. Answers tell `Travel.walks`.
- Vendor's repairer, and the Job board's and Tailoring's bank and mailbox, use `nearest` (minimal hooks there) and look again on `Travel.walks`.

**The flight points he knows:**
- ArthasForever2's record, carried over once (its Travel bucket: flights, flight prices, walks, hearth), only when it was read the right way (its v 2). ROUTE-16a: a record that counted DISTANT as learned is not trusted.
- The flight map, read when it opens and again half a second later (Q-EVT-13). CURRENT and REACHABLE are learned, DISTANT is not (Q-EVT-13a). A point the map does not list (the other continent) is kept.
- OTHER-08c: the game's "New flight path discovered!" while he talks to a flight master marks its point learned (a map read comes first).

**Flight-path rows (ROUTE-16):** his side's flight masters are QuestieDB's, each matched to the Shortest Path flight point within 150 yd of it.
- Map never read: in a town, one Soon row at the nearest flight master on his map: "Open the flight map at Thor once".
- Map read: a flight master whose point he lacks, within 500 yd (or in the capital he stands in), is an On the way row shown near (`near = true`): "Learn the flight path · Thor". Talking to it learns it.
- With the Leveling mode in control, the journey's own flight-path steps lead instead (JOURNEY-16).
- These never send him anywhere by themselves: they show only where he already is.

**The hearthstone (QUEST-24, 24a):**
- His bind: the game's name for it (GetBindLocation) and its spot, recorded when the game says it is set (HEARTHSTONE_BOUND), else ArthasForever2's record carried over.
- Where he quests: the journey's next step (Leveling `nextStep`). The town of his errands: the bank he has used nearest it (Travel keeps the banks he opened), else his side's nearest bank.
- The candidates are each innkeeper of his side on those two maps (QuestieDB), and his bind. What a hearth there saves a trip is weighed by our own minutes (ROUTE-06c, never Shortest Path's): field to inn to town against field to town, or town to inn to field against town to field.
- It is weighed 4 s after login, 10 s after a zone change or a level, and 2 s after a bind.
- When the best saves 2 min a trip more than his own, an On the way row shows as he passes near that inn, never a trip of its own (the blueprint, 11-29): "Set your hearthstone at Innkeeper Heather · Westfall (saves about 4 min a trip)". It is done when the game says the hearthstone is set. His own bind's spot unknown, but named like the inn's city: the same inn.
- At that innkeeper, the gossip's binder option is picked (the game's type, else its inn icon and the game's word for home). The game's question is answered yes through its binder interaction (else ConfirmBinder), within 10 s of our pick. Never with Shift held, in the gamepad style or in a fight.

**Announces:**
- `Travel.changed (inTown)`, when he walks 25 yd or the town changes. The Director weighs what is near again.
- `Travel.moved`, for Wayfinding.
- `Travel.arrived (owner, key, place)`, when he stands at the place of what the button is on. Find's errand ends then.
- `Travel.flying (on, landing)`, `Travel.flightTaken (name)`, `Travel.walks`.

**Next:** boats and teleports in the minutes; JOURNEY-13's gold as time (flight prices).

## Trips (Services/Trips.lua; adapter Foundation/GameTravel.lua)

**Job:** far trips: Shortest Path works out the legs and our compass leads each one; near ones stay on our arrow.

**What the way leads to** is the Director's `leading` ask, the same for the arrow, arrival and trips:
- the row he picked, else a row he asked for himself (Find's errand), else the top row;
- in a quiet mode (No Mode) only the first two;
- after his Stop, nothing, until he picks a row, asks Find, presses To do or changes the mode (ROUTE-21).

**Settings (starting values):**
- `farYards` 500.
- `legsOurs` on (JOURNEY-09). Off: Shortest Path's own guidance leads far trips, as before.
- `pinYards` 25 (ROUTE-04).
- `flights` on (ROUTE-17a).
- `teleportMinutes` 10 (ROUTE-05d, JOURNEY-09's 10). The setup check (OTHER-16, UI/SettingsPanel.lua) asks for Shortest Path's "Minimum teleport saving" at it, and for its "Route to your map pin" off.

**Far or near:**
- Shortest Path counts only with its API at version 2 or later and its journeys on (ROUTE-01a/b). Without it every trip is ours.
- A trip is far when its place is on another map than his and more than 500 yd away in a straight line, or across the sea. On his own map it is ours however far (ROUTE-12, 12f, 12h).
- A near place that leads ends the far trip; our arrow shows the way (ROUTE-12i).

**Our legs (JOURNEY-09, his decision 11-29):**
- A far trip asks Shortest Path only for its route (its PlanRoute, API minor 15). No journey of its own starts, so it draws no arrow, waypoint, minimap line or map pins for it.
- While our legs lead, its arrow stands down (SetArrowShown) and its map marks are held back (SuspendMapPins). Both come back when the trip ends.
- Each leg leads in turn:
  - a walk at its end (the last walk at the trip's own place, its NPC with it);
  - a flight or a teleport where it starts;
  - a boat, the tram or a portal at its start until he is away on it, then where it lands.
- A walk's end is reached within 25 yd, a ride's landing within 200 yd. A later leg's end reached first moves on past it.
- Off the route (another continent, or away from both ends of a ride), it is planned again, 20 s apart at most.
- While it is still working the way out, the compass says "Shortest Path is finding the way...". No way found: straight at the place, said once in chat, planned again 30 s later (UI-14b, ROUTE-01b). Refused (a fight, loading, on a taxi): asked again on the next change.
- Our pin goes on a walk's end where nobody stands (a dock, the last place), never on a flight master's (ROUTE-20g).
- Its legs done and within 25 yd of the place, the trip ends (ROUTE-04).
- `way` answers the leg under way for the compass, the minimap trail and the beacon: {id, place, words ("Fly to Thelsamar, Loch Modan"), mode, n, of, left (minutes in all)}.
- `strip` answers UI-58's legs. The companion's strip is the Companion's to draw.

**The To do's leg (ROUTE-05a, 05b, 05d):**
- When the leg under way is the Hearthstone (its step's words name it), and the stone is in the bags and off its cooldown (a client that cannot say counts as ready): a Now row, "Use your Hearthstone" (the item).
- When it is one of his class teleports (a spell he knows starting "Teleport"): "Cast Teleport: Ironforge" (the spell; greyed while casting).
- Both carry `button`, a minimal hook in the Director: they take the To do over his pick, and the trip runs on behind them.

**Shortest Path's part (the setting off):**
- As before, it plans and guides the trip itself. In the destination's town its guidance is paused, and paused again whenever it comes back (2 s at most). One that will not pause ends, and our arrow leads (ROUTE-12a, 12g).
- A trip it ended itself is not sent again for the same row.
- Our compass shows its step (UI-23): its next bend, its leg's words and its time left, read twice a second at most.

**The flight at the flight master (ROUTE-17, 17a):**
- 0.6 s after the flight map opens, the flight of our trip is taken: the node he has (REACHABLE) nearest that flight's end, within 300 yd. The flight is our leg under way or the next, else the first two of its journey of ours.
- Never with Shift held, in the gamepad style or in a fight, nor for another addon's trip. The `flights` switch turns it off.

**Our map pin (Q-MAP-08, ROUTE-03a, 03b, 04, 13, 20g):**
- The game's pin, super-tracked, goes on the place the way leads to by itself, in his town and out of it, but only where nobody stands. A greyed row gets one only on his click; none inside.
- Within 25 yd of it, it comes off and is not set again while that row leads.
- The waypoint ours replaced is given back when ours comes off for good, unless another's stands by then. Never while Shortest Path's own guidance runs a trip of ours (ROUTE-20k).
- Another addon's waypoint is never cleared, and ours is never put back over it.

**Who leads, logged (ROUTE-15):**
- Each change is kept with where he stood and whether its guidance was on, in a capped log (60): planning, legs lead, a leg done, planned again, no way, sent, handed over, paused again, would not pause, lost, trip ends and why, our pin on and off, a waypoint given back, the flight taken, taken back after a reload.
- `log` and Send debug show the last 30.

**Kept over a reload (UI-47):**
- Saved at logout and taken back within 30 minutes: the trip (its row, its legs and the leg under way), the row whose trip he ended there, the row he arrived at, our pin and the waypoint it replaced.
- Shortest Path's own trip is taken back only while it still runs ours; our pin only while the game still shows it.
- For 10 s after a reload an empty list does not end the trip (the needs come back a beat later); his Stop does at once.

**Nothing runs constantly:** it acts on the Director's list, Travel's announcements (each step while a trip runs), the end of a fight, the flight map, the bags and spells, Shortest Path's answers and its Subscribe (`Game.spfChanged`).

**Asks:** `trip` (id, title, mode, handed, guided, legs, leg), `way`, `strip`, `flightNode`, `pin`, `log`, `debug`.

**Announces:** `Trips.started (id, title)`, `Trips.legs (id)`, `Trips.handed (id)`, `Trips.ended (id, why)`, `Trips.pinned (id)`.

**Not built (his call pending):** JOURNEY-09's replan question (JOURNEY-02) as a setting.

## Circuits (Services/Circuits.lua; FARM-33, ROUTE-09)

**Job:** leads round a picked herb or ore spot: a waypoint a node spot, lap after lap, learning from his laps.

**The circuit (FARM-33):**
- What the pick farms: a run's area and nodes (the run planner's), or a herb or ore node pick's ("mine:Copper Vein:Elwynn Forest") every spot in its zone. A node pick takes the area where the most nodes come round each minute (a lap under 5 min meets nodes not back yet; ArthasForever2's radii and centres). Mob picks have no circuit (ForeverSquire has no loop data).
- Its spots: Gather data's and his own finds, close ones (10 yd) merged. The spots he passed by on 2 laps are left out.
- The shortest walk round them (the nearest next, then 2-opt), by Shortest Path's real yards between the spots where it has answered (Travel's `walkKnown`), else the straight line. A spot every answered walk says there is no way to is left out.
- Each spot's walks to its 12 nearest are asked once (Travel's `walkBetween`). Once they are all in, it is worked out again.
- A node pick's circuit takes in the other nodes his skills gather within 40 yd of the path, at the cheapest place in it.
- What he showed it: a walk between two spots of 1.6 times the line and 60 yd more, seen twice, puts a bend waypoint where he turned.
- Worked out in a task, 3 ms a frame, only when the pick, what it learned, his skills or the walks change. The missed spots and bends are kept in the saved file by circuit.

**The walk (ROUTE-09):**
- On while the farm pick's row (`Farming:pick`) leads ungreyed and he is on its map within 400 yd of a point, not on a flight or inside.
- It starts from the point nearest him. The next leads once he is within 25 yd of it (or of one of the next 3: the ones before it were passed by). After the last it goes round again: "Copper Vein circuit: lap 1 done, round again." in chat, and `Circuits.lap` is told. Each lap's end works the circuit out anew.
- Trips pins its point (nobody stands at a node spot) and Wayfinding shows it: "Copper Vein · 3 of 12 · lap 2". Shortest Path's trip there ends once it leads. A far trip to the pick ends at its spot nearest him (`entry`).
- His Stop holds it until he has left the spot.

**Asks:** `way`, `entry`, `circuit`, `debug`. **Announces:** `Circuits.point (way)`, `Circuits.lap (key, laps, spots, minutes)`.

## Flight glow (UI/Flight.lua; ROUTE-23)

- At a flight master, 0.4 s after the flight map opens, the node to fly to glows over its button.
- The node is the trip's flight (Trips' `flightNode`), "Fly here · 5 min". Else, when the stop the way leads to is 600 yd or more away and a reachable node lies nearer it than he is, that node: "Closest to Thelsamar".
- One chat line names it.
- It answers the flight map's events and draws over the game's TaxiButton, never a hook on the map's frames. It works in the gamepad style, where the auto flight stays off.
- Its setting `glow` switches it off.

## Wayfinding (UI/Wayfinding.lua, Beacon.lua, Plates.lua, MiniTrail.lua, MapRoute.lua; adapter Foundation/GameWay.lua)

**Job:** shows the way to what the way leads to (the Director's `leading` row, his corpse while dead), ported from
ArthasForever2's UI-56, UI-57, UI-59, ROUTE-14, ROUTE-20, ROUTE-24 (11-29: "where's the compass?", "where's the icons and
stuff?").

**Pictures:**
- **Compass** (UI-56, F2 glass ribbon, top centre, click-through, details on hover): letters and ticks turn with his
  facing; the stop as a crystal in its task's colour with "name · N yd · M min" (minutes only from 1), "name · here" within
  Travel's arriveYards; a chevron at the bar's end when behind him. Off in Settings: the small arrow comes back.
- **Beacon** (ROUTE-20): the game's user waypoint drawn as our disc (task colour, line icon, name, what is done there,
  yards), the game's marker hidden while ours shows; fades 40 -> 10 yd (ROUTE-24, no banner); clamped inside the screen's
  edge (ROUTE-20d); a tracked quest's point shows neither (ROUTE-20e). Trips pins only where nobody stands (Q-MAP-08), so
  an NPC's stop has the head mark instead (ROUTE-20f). Trips answers `pin` and announces `Trips.pinned`.
- **Head marks** (ROUTE-14, 14b/d/e/f): a disc over each NPC the list's rows go to (place.npc), the leading one bright and
  bobbing with its words, the others small and dim; the bank's over every banker, the house's over every auctioneer;
  never on a unit he can attack; height from his distance; made out of a fight only.
- **Minimap trail** (UI-59): gold dots every 10 yd to the leading stop, the next 3 stops numbered (the leading one on the
  rim when out of reach); never while the HUD shows; on our legs it leads to the leg under way (JOURNEY-09), and no dots
  only while Shortest Path's own guidance runs our trip (the legsOurs setting off).
- **Map route** (UI-57, ROUTE-22): with the world map open, the list's stops as numbered discs (leading filled), gold legs
  with minutes, a list in the map's corner; a click picks a stop (`Map route.pick`, heard by the Director as a row pick).
- **Looks** (`Wayfinding.look (row)`): one colour a task (quest gold, town blue, train purple, travel teal, partner pink)
  and ROUTE-14d's line icon, by the row's owner, a journey step's `look` (pick/turn/obj/learn), else its words. The
  companion's rows show the same icon.

**Rules:**
- Nothing runs while he stands still: the pictures draw on Travel's, the Director's and the waypoint's announcements, and
  while he moves, turns or looks around (PLAYER_STARTED/STOPPED_MOVING/TURNING/LOOKING) a task draws each frame, once more
  after he stops (`FS.wayMotion`). The map route's OnUpdate is set only while the map shows (its layer's OnShow/OnHide).
- The icons are UI/Icons/*.tga (installed by install_addon's AUTOLOADED). The game finds a new file only at its next
  start: till then the same pictures from ArthasForever2's folder (`Game.icon`).
- Settings (UI-62, the Wayfinding card): compass, beacon, heads, trail, mapRoute.
- The compass shows the leg under way of a trip of ours (Trips' `way`: JOURNEY-09; UI-23, Shortest Path's step when its own
  guidance leads; ROUTE-20i), or the circuit's point at a farm spot (ROUTE-09), with the trip's minutes left; on a flight
  it shows no stop (UI-45). It is drawn beside Shortest Path's own arrow, never instead of it (0.7.245).

**Not ported (yet):** the compass's partner and party hearts, the kill-area band (rows carry no spawn spots), the
up/down floor marks (places carry no height), the turns of Shortest Path's walking path on the trail.
