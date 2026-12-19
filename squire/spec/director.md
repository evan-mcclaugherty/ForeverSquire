# ForeverSquire Director, needs and modes (build step 4)

The blueprint is at (a private design page). Step 4 comes in three parts:
- the Director, needs and modes (this page, built first);
- the Companion with the To do and Quick buttons;
- Find and Settings.

## Needs (Foundation/Needs.lua)

**Job:** the one board every module raises its needs on. A module says what it wants. It never decides when that is met.

**How a module raises one:** `m:need(key, need)` and `m:drop(key)`. A need is:
- `words`: the row, a few words ("Sell junk at Marda Weller").
- `why`: the reason with its numbers ("Bags: 0 free; the loot is worth 45s, the cheapest stack 3s").
- `urgency`: `now`, `soon`, `way` (on the way) or `someday`.
- `place`: where it is met, `{map, x, y, name, npc}`, or none for one met where you stand.
- `minutes`: what it costs. The Director never guesses this.
- `act`: what a press does. Either a secure action for the game adapter (`{type = 'item' | 'spell' | 'macro', ...}`), or none: then the press is announced to the module, which acts itself.
- `quick = true`: a right-here thing (open a box, start an item's quest, put on gear). It goes on the Quick button, never in the list or on To do (UI-61).
- `wait`: why it cannot be done now; the row is greyed with this.
- `near = true`: the module knows its place is close. Travel says so for everyone once it is built.
- `kit = true`: part of the leaving kit (repair, junk, food and drink, ammo), which Party keeps.
- `asked = true`: he asked for it himself (Find's errand); the way leads to it even in a quiet mode.
- `alert`: what its button shows (11-29). `'red'`: the To do's edge turns red (FIGHT-18a). `'pulse'`: the Quick button's edge pulses orange (FIELD-05). The Director also knows two by their module and key: Hunter's `ammoLow` (red) and Rogue's `poison` (pulse).
- `buff`: the name of a missing buff (11-29, UI-43). The need is then a small button of its own under the companion, never a row nor the Quick button's. `order` places it on the bar; `item` names the item for its icon and count, else the item its `act` uses. The Director also knows Experience food's `eat` as "Well Fed".

**Rules:**
- A switched-off or stopped module's needs are not shown.
- Raising the same need again with the same fields changes nothing.
- The board announces `Needs.changed`; nothing is polled.

## Modes

A mode is a module whose `def.mode` says what it shows. Exactly one mode is in control, picked per character and kept over reloads. A mode answers `steps`: its next rows, in order, each shaped like a need without an urgency.

**What each mode shows (`def.mode.shows`):**
- `now`: needs urgent now.
- `steps`: the mode's own steps.
- `soon`: soon needs, in a town that can meet them; otherwise they are counted on one line.
- `way`: on-the-way needs, when near their place.
- `someday`: someday needs, only when nothing else waits.
- `kit`: only the leaving kit of the soon needs (Party).
- `quiet = true`: the mode leads nowhere by itself (no Wayfinding, no chat). It only lists.

**No Mode** (decided 11-28: "i think the suggestions should probably still show right just in case i'm near something"):
- It shows `now`, and `way` when near, quietly.
- Everything else waits on one line, "Waiting: N".
- It has no steps of its own. The Director provides it, so free play always exists.

## The Director (Director/Director.lua)

**Job:** builds the To do list from the needs and the mode in control, and keeps the To do and Quick buttons armed with what is on top.

**The list, in order:**
1. Now needs, cheapest first.
2. The mode's steps.
3. Soon needs (in a town).
4. On-the-way needs (near).
5. Someday needs (idle).

What the mode does not show is counted, by urgency, in a `waiting` line. A row a press cannot do now is greyed with its `wait` words, and is never the button's.

In a town, Errands then orders the list as the visit's walk and numbers each stop (`row.stop`): Now above, the town's stops nearest first, then the mode's steps and the field. What the town cannot do leaves the list for Errands' "Next city" line (squire/spec/errands.md). Errands never changes an urgency.

**What a UI may send, as announcements the Director listens to:**
- `Companion.press (row)`: a click on the picked row (UI-07). It does what the To do's press does: the owner hears `Director.pressed`. A row with a secure action needs the To do itself (UI-09): a chat line says so. A greyed row says why.
- `Companion.pick (row)`: the row sticks as the button's until it is done or Stop.
- `Companion.step (1 | -1)` and the key bindings' `Game.step`: the next or the previous row that can be done is picked (UI-18).
- `Companion.stop`.
- `Companion.mode (name)`.
- `Companion.dungeon (r | false)`: a dungeon from the Companion's menu leads to its entrance; `false` stops going there (UI-55b).
- `Companion.rowMenuPick (module, owner, key, choice)`: a choice on the row menu. The Director takes its own (JOURNEY-15).

**Announces:**
- `Director.list (rows, waiting, top, quick, buffs)` when the list changes, and when what the way leads to settles.
- `Director.pressed (owner, key)`: the owner acts, or learns its secure action ran.
- `Director.mode (name)`.
- `Director.planEdited (owner, key, choice)`.

**The buttons:**
- To do is armed with the picked row, else the first row that is not greyed. A trip's own leg (Trips' Hearthstone or teleport row, `button`) takes it over the pick.
- At the auction house only the house's own rows (Selling, Buying, Relisting, Auction, Flips, House checks, or Errands' house kinds) take the To do. With none left it is empty until the house closes (UI-28: "its button presses only these, the rest waits for the companion").
- Quick is armed with the first quick need.
- Buff 1 to Buff 6 are armed with the missing buffs, in their order (UI-43).
- Arming goes through the game adapter, which waits out a fight (Q-SEC-13).

**His pick (ROUTE-04a, ROUTE-22):**
- It sticks while the need behind it stands, however far and out of town. A pick whose row the mode does not show there (a Soon need out of town, one Errands sent to "Next city") stays on the list after the Now rows, still the button's.
- It lets go when its need is gone for 1.5 s: a module raising a row anew never ends it.
- A greyed pick leads the way but is never the button's. On arriving within 25 yd of its place it ends (UI-25b).
- A greyed row with no place is never picked: a click says why in chat, and a pick already on such a row is dropped (UI-25c). The way stays the button's row's.

**His pin (UI-25):**
- A pin he made by hand leads the way first: his own map pin (the game's waypoint when it is not Trips' pin), or a dungeon he picked from the Companion's menu.
- It leads until he is within 25 yd (Trips' `pinYards`), picks a row, asks Find, presses Stop, or 30 minutes pass. His map pin taken off the map ends it.
- His last five map pins are remembered. One the game gets back (Trips gives back the waypoint ours replaced, ROUTE-03a) keeps what is left of its own 30 minutes, and one that ended never leads again.
- Making one lets go of Stop's hold (ROUTE-21: a pick).

**The way never flicks (UI-42a, 42b, 42d, 42e):**
- His own pick, his Find errand and his pin move the way at once, and so does their end.
- When the list leads, a new place leads only once it has done so for a second while the old row is still listed (42a). At a craft's station, while that craft is listed, it waits 8 s (42e).
- Out of town, a stop of the same urgency takes over only when it is more than 40 yd nearer (42b). In a town the visit's journey decides.
- When the stop he stands at (within 10 yd) is done, the way stays there up to 6 s while the needs are still changing (42d). "The plan has not caught up" is read as a need raised or dropped within the last second. A craft done moves it at once.
- The button follows the list at once; only the way (compass, pin, trips) waits.
- The trip log of each new place (UI-42, 42c, 42f) is Debug's (Debug.noteLeg).

**Kept over a reload (UI-47, ROUTE-21):** the pick and Stop's hold, taken back at this character's next login within 30 minutes; his pin for its own 30 minutes.

**The plan's row menu (JOURNEY-15),** added to the Companion's one right-click menu through `rowMenu (row)`, on a step row of the mode in control whose mode answers `questOf (key)`:
- An objective: "In the background" (its row greys "In the background: do it as you pass by" in place, so the To do moves on to the next step), or "Back in the plan".
- Any step: "Later". The step, and its quest's steps after it, go to the end of the steps shown, in the order he put them off.
- A pickup or an objective: "Drop". The quest's steps leave the plan. The drop is kept for the character, for his next plans too.
- An objective of a quest in his log: "Drop and abandon". Quests abandons it inside the same click (`Director.pressed ('Quests', 'abandon:<id>')`).
- Quests' "Not here" and "Here, but no such quest" come first in the same menu.
- In the background and Later last while the mode's journey keeps its stamp. Each choice is said in chat.

**Asks:** `list`, `mode`, `modes`, `leading` (what the way leads to: his pin, else his pick, else a row he asked Find for, else the top row as UI-42 settles it; in a quiet mode only the first three; nothing after his Stop until he picks, asks Find, presses To do or changes the mode, ROUTE-21; travel.md), `buffs`, `held`, `pin`, `rowMenu (row)`, `planEdits` (`{mode, background, later, dropped}`, for the mode and the journey compiler), `left (key)` (a character's first rows as last seen, for the characters window), `debug`.

**Data it owns:** each character's mode, pick, Stop's hold, pin and last map pins, the plan's choices, and its first rows (what it was working on).

**Never:**
- polls (it builds again, once a frame at most, when the needs, the mode, the pick, a module's state or the rest state change);
- decides a need's urgency or cost;
- presses anything itself.

**Built 11-28 (part 1):**
- `Foundation/Needs.lua` (`m:need`, `m:drop`).
- `Director/Director.lua`, with No Mode.
- The game adapter's `resting()`.
- `squire/tests/test_director.py`.
- Every ForeverSquire test: 119 in 3.1 s.
- A session replay now lets the recorded time pass frame by frame, so work that runs on the next frame (the Director's list) replays as it ran.

## The Companion (UI/Companion.lua; part 2, built 11-28)

**Job:** the To do list, the To do and Quick buttons, the mode switch and the waiting line. It is what you see and press.

**What it reads:** `Director.list (rows, waiting, top, quick, buffs)` and `Director.mode`. The Director names the top row, so the To do button's label is always what a press does. Also Trips' `strip`, Errands' `lines` and `goNow`, Find's `lookup ('dungeons')`, and the modules' `rowMenu (row)`.

**What it sends:** `Companion.pick (row)` (a click on a row), `Companion.press (row)` (a click on the picked row, UI-07), `Companion.step (d)` (the wheel over To do), `Companion.stop`, `Companion.mode (name)`, `Companion.dungeon (r | false)`, `Companion.chars`, `Companion.rowMenuPick`, and its menu's windows (`find`, `settings`, `hud`, `money`, `window`, `goNow`). Its menus are its own frames; no game menu (Q-SEC-22).

**What it keeps:** only its looks, for the account: where it sits, locked or not, folded or not.

**Its parts:**
- **A panel** holding the title (the mode), Mode, Stop, the To do button and the Quick button. It holds the secure buttons, so in a fight it never moves, resizes, shows or hides (Q-SEC-13). A drag starts only out of a fight and ends on PLAYER_REGEN_DISABLED, before the lock (Q-SEC-14).
- **The rows**, in their own frame under the panel, so they change in a fight too:
  - each row's words, coloured by kind (now red, step gold, soon blue, on the way green, someday grey);
  - greyed when the row cannot be done now;
  - "> " when picked;
  - on hover, a styled tooltip that never repeats the row's words (UI-03, 03a): "Why" in gold over its why, then "Not now" and "Good to know" (its minutes). The To do and Quick buttons have the same tooltip;
  - eight rows shown; the wheel over the rows scrolls them, and a line says how many are out of view ("4 more below: scroll", "1 above, 3 below"). The To do's row is kept in view when it moves (UI-18);
  - then "Waiting: N", whose tooltip has the count by urgency.

**Added 11-29:**
- **A click** picks a row; a click on the picked row does it (UI-07). A right-click opens the row's one menu (QUEST-22b, JOURNEY-15).
- **The wheel over To do** picks the next row (down) or the previous one (up). So do the key bindings "Next row" and "Previous row" (UI-18, Bindings.xml, Foundation/GameCompanion.lua).
- **Lock and fold** (UI-19). "Lock in place" in the menu: it never drags until unlocked. The "-" at the bottom right of the list folds it ("+" unfolds). Folded, only the list goes: the panel, the buttons, the trip's strip and the town's lines stay.
- **The buff bar** (UI-43): small square buttons outside the companion's bottom-left corner, stacked upward, each the item's icon and count. Its tooltip says what is missing and why. A click uses the item (the adapter's secure buttons Buff 1 to 6, on the down click as the game's own, Q-SEC-15). The bar is anchored to the panel and shows, hides and resizes only out of a fight; with nothing missing it is gone.
- **The red edge and the orange pulse** (FIGHT-18a, FIELD-05): the To do's edge turns red while its row says `alert = 'red'` (one stack of ammo left); the Quick button's edge pulses orange while its row says `pulse` (the poison reminder). They are textures, so they change in a fight too.
- **The trip's strip** (UI-58) at the top of the list: "To <goal> · N min left", a chip a leg (the last two done struck through, the one under way lit, the next ones grey, the stop's name last), a boat, zeppelin, tram or lift under way as a clock ("Boat 6:50"), "+N" for what does not fit, and under it a bar of how far into the trip he is. It comes from Trips' `strip` and is drawn again when Trips announces its legs.
- **The menu** (UI-55b; Done questing and Done for the night dropped by him on 11-29):
  - the modes; HUD on / off; Make Money board; Big window;
  - "Go to a dungeon..." (his side's dungeons and raids by level, the outgrown left out, at most 14, then "All dungeons and raids in Find"; a click leads to its entrance), or "Stop going to X" while one leads;
  - "Your characters" (UI-53);
  - "Options: <the picked row>" when it has a menu (QUEST-22a: in the gamepad style there is no right-click);
  - "Lock in place" / "Unlock".
- **At the house** the To do reads "Nothing more at the house" once the house's own work is done (UI-28).

**Built with** the game adapter's UI kit (`FS.game.ui`: root, frame, button, text, texture, secure, tooltip, hideTooltip, whenCalm). It touches nothing else of the game.

**Keys:** Bindings.xml clicks the two named secure buttons (Q-SEC-19), and runs `ForeverSquireStep(1)` / `(-1)` for the next and the previous row (UI-18). The installer must copy Bindings.xml with ForeverSquire, as it does for ArthasForever2 (`install_addon.AUTOLOADED`).

**Tests:** `squire/tests/test_companion.py`, `test_companion2.py` (11-29), and the Director's `test_director2.py`.
- The fake game now locks a frame holding a secure button in a fight, as the game does, so a UI that breaks the lock fails its tests.
- A UI loads only in the tests about it (`Squire(ui=True)`).
- Every ForeverSquire test: 130 in 3.6 s.

## Your characters (UI/Characters.lua; built 11-29)

**Job:** the "Your characters" window (UI-53, UI-53a, QUEST-12b; ArthasForever2's UI/Summary.lua). It only shows.

**When:** at the first login of a session (not a /reload), 10 s in, once Craft routes has worked out its routes (at most a minute late); from the Companion's menu ("Your characters"); with `/fs chars`. A second time closes it. Escape closes it too, but never in the gamepad style; its Close button always does.

**What it shows**, each part from what the modules answer now:
1. **The push** in its own box: who (in its class colour), Crafting Mode's push, else Craft routes' next one ("next, when Crafting Mode starts").
   - Each craft with a bar to its mark (150, or the next legacy mark), the lowest first, and what the push takes up front.
   - What the character played sends it, as Mail last planned its letters ("Nothing to send right now" else).
   - Everyone else's spare gold goes to it and their crafting waits. Or: nobody pushes.
2. **Play next:**
   - "Level next": rested full first, then the most rested, then the nearest to level 25; never the one pushing.
   - "With <partner> (level): <the character nearest that level>" (Party link's `known`).
   - Whose rested is full (1.5 bars, QUEST-12d), or that nobody's is.
3. **A row a character** not resting, highest level first:
   - its name in its class colour, level with its bar, where (zone · subzone), rested ("FULL", "0.8 bar", "not read yet"), its part (pushing, next to push, helps the push);
   - under it its crafting and gathering professions, each with a bar to 150 (the number alone past it), and the way to 25 (levels, and about how long at its own experience an hour from Pace, else the account's middle);
   - dimmed, what it was doing when it left (the Director's `left`).

**A login line** (QUEST-12b) names the most rested of his other characters.

**Rested:** Characters' own estimate when it answers `restedNow (key)` (`{share, measured}`). Until then it is the pool as Characters last read it, marked "(as kept)": the growth since a logout is not measured yet.

**Game adapter:** `Foundation/GameCompanion.lua` (a class's colour; the next and previous row keys).

**Tests:** `squire/tests/test_characters_window.py`.

## Find and Settings (part 3, built 11-28; completed 11-29)

**Find** (`Director/Find.lua`):
- It asks every ready module that answers `find (words)`, and keeps one result a person or place. A place met live beats the same one from the data.
- It sorts nearest first: Travel's minutes, his map's own distance until Travel answers, then whatever has no place. Shortest Path is never asked while he looks at a list (ROUTE-06c). A list keeps the nearest 30; a category's whole list (the dungeons) keeps every one.
- A pick of a place is the need `Find:go`, urgency Now, "Go to X", which the Director puts first. Stop, arriving or "Stop pointing" ends it.

**Who answers what** (the blueprint's table). A new kind becomes searchable when its module answers `find`; Find does not change.

| He searches for | Answered by |
|---|---|
| A place or service, somebody by name | World (services by their everyday words; vendors and trainers met or in the guide), Quest data (NPCs of his side) |
| An item | Item data; a pick lists who sells it |
| The nearest vendor to sell junk ("sell junk", "vendor"), vendors by what they sell ("food and drink", "ammo", "bags" ...) | Vendor: the ones met, then QuestieDB's on his map; a kind the guide's; the nearest 20 by straight yards |
| His class trainer ("class trainer", "mage trainer"), "weapon master", "pet trainer", "portal trainer", "tailoring trainer" | Training |
| Who teaches a rank ("expert tailoring trainer") | Training: those seen teaching it, else the guide's with it in their lessons; none known, the profession's nearest, said so |
| A rank no trainer gives ("expert cooking") | that profession's module: Cooking, First Aid, Fishing (PROF-09, 09a) |
| Quest givers with a quest for him now ("quest givers") | Quests: the givers on his map with a quest QuestieDB offers him now, never one marked not here, nor a quest marked not offered |
| A dungeon or raid by name | Dungeon data |
| Every dungeon and raid ("dungeons") | Dungeons: his side's with an entrance, the level range and how it fits him (fits, soon, higher, outgrown) |
| "partner", "party member", a member's name | Party: where each stands (the game's map spot, else what the partner's copy told) |
| "holiday", "calendar" | Calendar (nothing to go to) |

**A press** (UI-14):
- A pick with no place says why in chat ("Darkmoon Faire: no place is known for it, so nothing is pointed at."): a silent click is worse. A pick with a place says its yards and minutes.
- Each press is logged (UI-14a): what was asked, the nearest few with yards, minutes and source, the one picked, the line said, and whether Shortest Path took the trip. Find's `debug` section shows the last five.
- While Shortest Path works the trip out, chat says "Shortest Path is finding the way to X…". A trip of Find's it has shown no way for 12 s (no legs worked out, or no stop of its own guidance) says "Shortest Path found no way to X yet: the compass points straight at it" (UI-14b). Our compass always points straight at it.
- A profession's ranks (UI-14c): Training's `ranks (prof)` for the character playing.
  - The nearest trainer comes first, then Apprentice, Journeyman, Expert and Artisan.
  - Each says "learned", "train now", or "train at 125 (you are 116)", with the level it waits for.
  - The trainer's own lesson gives the skill and level, else Q-CRAFT-25's 50/10, 125/20, 200/35.
  - A click leads to whoever teaches that rank; a rank no trainer gives, to its book's or quest's NPC; a learned one says so.
- A party member (UI-14d, 44c) is followed:
  - the errand moves with them every 25 yd they go;
  - it ends within 10 yd ("With Lenna."), on Stop, on another pick, when the party ends, or after 30 minutes;
  - where the game hides them (inside a dungeon), the pick says so.

**The Find panel** (`UI/FindPanel.lua`, UI-44e, F1 search first):
- A box that never takes the keys by itself. Typed, it shows its results; a click or Enter picks.
- Empty, it shows tiles:
  - "Nearest vendor: sell junk", with its name and distance;
  - "Party member ›" while he is in a group (its names open below it);
  - Places ›, Trainers ›, Vendors › and Dungeons & Raids ›.
- A category opens its list in place, with "‹ All" to go back:
  - a line goes to the nearest that answers its words;
  - "Profession trainer ›" lists his professions first, then the rest, and a profession opens its ranks;
  - Dungeons & Raids lists every entrance by level, coloured by fit, in two columns when long.
- "Stop pointing" sits at the foot.
- Not built: the chips All, Items, Names and Places, and UI-44f's headings in a typed search.

**Settings** (`UI/SettingsPanel.lua`; the module `Settings` is never switched off itself, since it is the page that switches the others back on). Two pages, each fitting its 960 x 560 window with no scrolling and no paging (UI-51):
- **Who does what** (UI-31: facts, not descriptions):
  - "Who levels what" (squire/spec/crafting.md, 11-29: every character levels every profession it has; Craft routes' switch, on at first, only keeps one back):
    - each profession someone has (the crafts, gathering, Cooking, First Aid, Fishing) lists every character that has it, most skill first;
    - each character's tick shows its name in the class colour, its skill and the legacy pace's line now (orange when it is behind as far as its ranks reach), with the numbers in words on the hover;
    - the tick is lit when it levels it; a click keeps it back or levels it again. For him and the others alike that is `Settings.leveler (prof, character, on)`, which Craft routes applies (through `FS.setSettingOf` for another character);
    - two ticks a line, three when two would run past the panel;
    - over them, the cook and the fisherman, as the most-skilled: the cook is Craft routes' leveler of Cooking; the fisherman is the one Fishing keeps, else the most-skilled leveling Fishing.
  - "Characters": a character a row in its class colour, with:
    - Resting;
    - its class's trees as spec buttons (Gear weights' names, else Settings' own list), the picked one lit; a click again goes back to "from talents";
    - a Resting row dimmed.
    - First Aid is a profession's tick in "Who levels what" now, no longer a column here.
  - "Gear", under Characters: the armor and weapon upgrade minimums, stepping within their range.
  - `facts` answers the same: `levelers`, `roles`, `chars` and text lines.
- **Modules**: every module that can be switched off, as a grid of names (green on, grey off, red stopped).
  - A module picked shows its job, its On/Off and its settings, built from the modules (`FS.moduleList`). A module's new setting shows here with no change to the page.
  - Numbers step within their range; on/off settings toggle.
- **Another character's switches**: Resting and the spec are set for any character through `FS.setSettingOf` (foundation.md); a profession's tick through Craft routes (`Settings.leveler`). Nothing waits for him to log into it.
- **The setup check** (OTHER-16; the Setup check button, or /fs setup) lists what the addon counts on, a line each, OK or Check, and why:
  - friendly NPC nameplates on, and the interact icons off: game settings, with a Fix button that sets them on his click, never in a fight;
  - Sparkles_Forever and TrackingSwitch_X off;
  - GatherMate2's own minimap icons off;
  - Shortest Path's journeys on and its trips to map pins off; for a mage, its class teleports at Trips' teleport minimum;
  - OneForAll on, Waypoint UI out.
  - An addon that is not there has no line. Another addon's setting is a step to do there, never written into it.
  - Once a session, 20 s after the login, a chat line counts what is to check.
  - Left out of ArthasForever2's list: Shortest Path's own arrow and minimap line (Trips stands them down while our legs lead), and its journey tracker (kept until ForeverSquire's trip strip shows).
- Send debug is at the bottom right. The page opens from the Companion's Set, /fs settings or /fs setup.

**Tests:**
- `squire/tests/test_find_settings.py`, on the real data:
  - Corina Steele by name;
  - the nearest mailbox on his map;
  - the Deadmines entrance;
  - who sells Coarse Thread;
  - the pick as the first row until Stop;
  - typing in the panel;
  - a setting kept within its range, on the Modules page.
- `test_find_kinds.py`: each kind of the table, the ranks, a pick with no place, the log, Shortest Path finding the way, a party member followed, the tiles and categories.
- `test_settings_page.py`: the facts, his own and another's ticks (gathering and First Aid too), a big account fitting, Resting and the spec of another, every switchable module's On/Off, the setup check.
- `test_ui_layout.py`: both pages fit.

**Town, until Travel is built:** the game's rest state (an inn or a city) stands in for "in a town". Travel's own answer replaces it.

## Tooltip (UI/Tooltip.lua; built 11-29)

**Job:** an item's worth and what it is for, on its own tooltip; alt-click on an item leads to whoever sells it. ArthasForever2's UI/Tooltip.lua, ported (UI-33..38, 36a, 48, 50). 11-29: "why is there no tooltips from us?"

**What it shows**, after a blank line, a gold label with its value (UI-50):
- **Plan** (UI-33, UI-35): what the hovered stack becomes, in Bags' own words (Keep, Put on, Bank, Sell at a vendor or the house), else this character's first stack of it. "Mail to X" when Mail's letters, as last planned at the mailbox, carry that stack. A soulbound stack that a letter or a job board mail would take reads "Soulbound: this one cannot be mailed".
- **Vendor pays** each and for the stack (nothing when a vendor refused it). **Likely sells**: the feed's usual price, "(checked there)" (UI-36). **At the house now**: the house's own check within the hour.
- **At the house** (UI-36a): about how many sell a day, how many were listed at the feed's last scan (its time), and how long a stack's sales take.
- **This roll** (UI-34): a suffixed piece's premium over the plain one.
- **Merchant's Favor** (CRATE-22): what it costs at the cheapest vendor that sells it for Favor, the standing that price asks (CRATE-20) and his own Favor: "120 at Nina Surefire (Friendly); you have 85" (Merchant's Favor's `tip`).
- **Disenchants** (UI-34): its materials and about what they are worth; the net after the 30c stamp when the enchanter is another character.
- **Make or buy** (UI-48, UI-50): for an item one of our characters' recipes makes, the recipe being his own learned one first, then another's learned one, then one not learned yet by a character with that profession.
  - Make against Buy (the cheaper green, the dearer red), and the verdict.
  - Each part (6 at most) at its cheapest: the house, an unlimited vendor, or made by one of our learned recipes (two levels down), with the other way's price.
- **Upgrade for** (UI-37): Gear's `upgradeFor`: each playing character it beats what it wears at its best slot. A piece one of ours holds counts at any gain; any other only at the minimum upgrade (armor minUpgrade, weapons weaponMin). An empty slot takes anything. Never above its level plus 2.
- **Held** (UI-33): each character's bags and bank as last seen, and what is on its way by mail.
- **Needs** (UI-33): what his bags' plan still wants of it, the crafter's route materials past what the crafter holds, and a job board mail.

**Alt-click** (UI-38):
- On an item, it leads to the nearest vendor that sells it for gold, else for Merchant's Favor (naming the Favor it costs there, Merchant's Favor's `costAt`). This is the need `Tooltip:go`, Now, "Go to X", which the Director leads to as it does a Find pick. It says in chat who sells it and for how much.
- With no vendor known, it says who holds it and leads to the nearest auction house that is not neutral.
- Stop, arriving or a Find pick ends it.

**Cost:**
- It works only when an item tooltip fills.
- An item's lines are kept 3 s (Q-ITEM-08).
- The bags' plan (Bags `wants`, and `fates` only for an item he carries) and the who-holds-what index are read on the first hover. They are kept until the bags, bank or worn gear change, or 10 s pass. On his data that first hover is ~15 ms in the test game; later hovers take ~0.2 ms.
- It never asks Mail to plan (Mail `planned`), never scans the price feed, and never walks every character's bags on a hover.

**Game adapter** (`Foundation/GameTip.lua`):
- `tipItem` (the hovered stack, Q-ITEM-09).
- `tipLines` (UI-50's layout).
- `hookItemTips`: TooltipDataProcessor's item post-call where the client has it, else OnTooltipSetItem, once a fill (Q-ITEM-08).
- `onAltItemClick` (HandleModifiedItemClick with Alt, Q-ITEM-10).
- `clockText`.

**Asks:** `lines (item)`, `debug`. **Switched off** (Settings), it adds nothing.

**Not yet:**
- A weapon's blast (GEAR-13e).
- Whom a bag adds slots to (FS has no bag size).
- Mail waiting in a character's mailbox (only what is on its way).

**Tests:** `squire/tests/test_tooltip.py`:
- a priced stack's worth, sales, plan and holders;
- the lines put on once a fill;
- off adds nothing;
- make against buy and its parts;
- alt-click to the nearest vendor, and with none, who holds it;
- a soulbound stack never "mail".
