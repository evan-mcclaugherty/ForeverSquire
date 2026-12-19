# Step C: how the parallel builders work

Step C of the redesign builds the city visit in `AddOns/ArthasForever2`: the rules that decide every stack,
the actions that carry them out, and the companion that shows them. Several builders write it at once,
each in its own files, on the base described here. Written 2026-11-16.

## Ground rules

- **The player's rules are the spec.** RULES.md has every rule by ID, in his words.
  - Build what they say. Never change one on a guess. Where one is unclear, take the most conservative
    reading (never sell, never destroy, never mail on a doubt), say so in a code comment, and list it under
    "Questions for the player" in your report.
  - Numbers marked "ours, adjustable" may be used as written.
- **QUIRKS.md is how the client behaves.** Every client call you make follows the quirk that covers it.
  Cite the quirk ID in a short comment.
- **The old addon is reference only.** It lives in `AddOns/ArthasForever` and `AddOns/ArthasForeverCraft`.
  - Read it for how a client API was used and for the numbers it settled on.
  - Never copy its structure (each feature deciding for itself is what we are replacing).
  - Never edit it.
- **Forbidden:**
  - running `install_addon.py`, `build_app.py` or anything that publishes;
  - touching the server;
  - using git;
  - editing files you do not own (below).
- **A shared file you need changed:** describe the change in your report instead (the core, Lib, Readers,
  Boot, the toc, base.py). You may register a new fact kind from your own file:
  `NS.Store.KINDS.myKind = 'what the key is'`.
- **Comments:** short; say why, with the rule ID ("-- SELL-05: the vendor wins at 90% of the house net").
- **Rows and chat are in plain words**, a few words a row (UI-03). Rows never say "postage", "fate" or "tier".

## Read first

1. REDESIGN.md: "The shape" and the decided rounds (the money list, round 6).
2. FACTS.md.
3. RULES.md: your areas, plus MONEY, CITY and UI-01..09.
4. The code:
   - `Core/Store.lua`, `Core/Rules.lua`, `Core/Know.lua`, `Core/Planner.lua`, `Core/Errands.lua`,
     `Core/Why.lua`, `Core/Exec.lua`;
   - `Rules/Lib.lua`;
   - `Game/Readers.lua`, `Game/Env.lua`, `Game/Position.lua`, `Game/Visit.lua`, `Game/Sched.lua`,
     `Game/Boot.lua`.
5. The tests:
   - `tests2/base.py`;
   - `tests2/test_planner.py` (rule tests);
   - `tests2/test_errands.py`;
   - `tests2/test_readers.py` (tests in the mock client).

## The shape, in one paragraph

Readers write facts. Rules (pure Lua, `Rules/*.lua`) read facts through `ctx` and say:
- wants (`ctx:want`, `ctx:keep`);
- reminders (`ctx:remind`);
- what a spare stack is worth (a `fate` offer);
- where a short want can come from (a `source` offer).

The planner (`Core/Planner.lua`) decides:
1. every want claims the character's own stacks, in money-list order;
2. short wants get the cheapest source the character's gold allows;
3. every unclaimed stack gets the best offer, or "hold".

The errands (`Core/Errands.lua`) turn the plan into rows by place for the character being played. The
companion shows the rows, the big button runs the picked row through `NS.Act`, and the actions
(`Core/Exec.lua` shape) do it in the game.

## Contracts

### Rules (`Rules/*.lua`, pure: the tests load them in a Lua with no game; any game global is an error)
```lua
NS.Rules.add{id = 'SELL-01', title = 'Grey items are junk',          -- id: the RULES.md id it builds
    wants    = function(ctx) ... end,          -- per character planned
    fate     = function(ctx, stack) ... end,   -- per unclaimed stack: offer what it is worth
    source   = function(ctx, want) ... end,    -- per short want: offer where it can come from
    mailable = function(ctx, want, stack, n) return n end,  -- may another character's spare go by mail?
}
```
- One rule file per area may hold many `Rules.add` calls. Give each its RULES.md id. When one function
  covers several rules, use the main id and name the others in a comment.
- `ctx:keep{item=, items=, count=, where=, tier=, why=}` claims what the character holds and never acquires.
- `ctx:want{...}` acquires what is short.
  - `where`: `'bags'`, `'bank'`, `'worn'` or `'any'` (the default). A stack elsewhere becomes a move:
    take, bank, collect or equip.
  - `tier`, in money-list order: `must` (never touched: quest items, tools, crate items, poisons),
    `fight`, `training`, `money`, `gear`, `prof`, `favor`, `ahead` (getting ahead).
  - `why`: the sentence the tooltip shows (UI-04: say what it is for).
- **Protection is a keep.** What may never be sold, mailed or destroyed is kept (tier `must`, count = all
  held). Nothing unclaimed is ever touched without an offer.
- `ctx:offer` in a `fate`: `{fate = 'vendor'|'sell'|'mail'|'bank'|'disenchant'|'open'|'destroy', value = copper,
  to = character (mail), why = ...}`.
  - The best value wins; at equal value, `Planner.FATES` order decides.
  - No offer means "hold", never a guess.
  - Value conventions, so areas compare fairly:
    - **vendor:** the vendor price × count (`ctx:vendorPrice`), 0 when a vendor refused it (SELL-08).
    - **sell (the house):** the house net after the cut × 0.9, so a vendor paying 90% wins (SELL-05).
      Offer it only on the house's own check within the hour (CITY-20).
    - **bank:** for things the house might take but has not checked (BANK-07): the house usual net × 0.5.
    - **open:** the highest of all (openables are opened first, BAG-08/09): `value = 1e9`.
    - **mail:** what the receiver's need is worth; a planned need beats any sale (MAIL-03): `value = 1e8`.
    - **destroy:** never a fate offer. Destroying for room is a reminder with `kind = 'destroy'` and the
      `stack` id (BAG-28).
- `ctx:offer` in a `source`: `{kind = 'vendor'|'house'|'craft'|'gather'|'farm', cost = copper for the
  count, count = how many it can give, npc = vendor npc id, item = key, minutes = time, why = ...}`.
  Mail from another character is built in (MAIL-01); shape it with `mailable`.
- `ctx:remind{text, why, tier, where = 'town'|'field'|'any', urgent, kind, place = {kind = 'trainer'|
  'vendor'|'bank'|'mailbox'|'house', npc = id}, item, count, stack, cost}`.
  - `urgent` leads every list. Only FIGHT-18a's ammo is urgent in step C.
  - `where = 'field'` shows out of town. Everything else out of town folds into "Next city: N things
    waiting".
- Helpers: `ctx:me()`, `ctx:class()`, `ctx:level()`, `ctx:money()`, `ctx:usesMana()`, `ctx:canHeal()`,
  `ctx:info(item)`, `ctx:flags(item)`, `ctx:name(item)`, `ctx:vendorPrice(item)`, `ctx:price(item)`,
  `ctx:usual(item)`, `ctx:skill(name)`, `ctx:knows(spell)`, `ctx:questNeed(item)`, `ctx:where()`,
  `ctx:inTown()`, `ctx:sellers(item)`, `ctx:vendorBuyPrice(item)`, `ctx:held(item, place)`,
  `ctx:stacks(place)`, `ctx:setting(name, default)`, `ctx:leveler(profession)`, `ctx:isGear`,
  `isBag`, `isRecipe`, `isFoodOrDrink`, `isGrey`, `isOpenable`, `isCamp`, `isTool`, `isFavorItem`,
  `isQuestItem`, and `ctx:skipped('sell'|'mail', item)`. Lists: `NS.Lib`, `NS.Know`.
- **Item keys** are strings: "6948", or "727:12759" for a gear roll (Q-ITEM-04). Item info is keyed by
  the id. `ctx:info` returns nil while an item is not loaded: then decide nothing about it.

### Facts (as the readers write them; per character unless noted)
- `identity`: {name, realm, market, class, race, faction, level, money}
- `bags`, `bank`: {[container] = {size, family, reagent, bag (the bag item), items = {[slot] = {item, count,
  bound, link}}}}; the bank also has `slots = {owned, full, nextCost, tabs}`.
- `equipped`: {[slot] = {item, link, dur, durMax, count (the ammo slot 0)}}
- `mailbox`: {mails = {{sender, subject, money, cod, days, items = {{item, count, link, slot}}}}}
- `transit`: {{item, count, from, how}} (written by the mail and house actions: sent or bought, not
  collected yet).
- `quests`: {quests = {{id, title, items = {{name, have, need}}}}}
- `skills`: {[name] = {rank, max}}. `spells`: {known = {[name] = true}}. `pet`: {name, level, diet}.
- `where`: {zone, sub, map, town, capital, instance}
- `training`: the class (or pet, riding, weapon) trainer's list as last read: {npc, name, level,
  services = {{name, category, cost, level, index}}}
- Account-wide:
  - `iteminfo[id]`: {name, quality, ilvl, req, stack, equip, sell, class, sub, bind, use}
  - `item[id]`: {tooltip, open, camp, questStart, scarce, unique, locked, bagSlots, refuse}
  - `vendor[npc]`: {name, place, repair, items = {[key] = {price (a unit), lot, limited, favor, index}}}
  - `sells[key]`: {npc, ...}
  - `vendorsIn[zone]`: {npc, ...}
  - `trainer[npc]`: {name, place, tradeskill, services}
  - `place[kind]`: {{map, x, y, continent, wx, wy, zone, sub, at}} (mailbox, bank, house)
  - `settings['account']`: {minUpgrade = 50, minListing = 100, levelers = {[profession] = char},
    cook = char, fisherman = char}
  - `settings[char]`: {resting, spec = 'Combat', firstAid = true}. The Settings page writes these; rules
    read them with `ctx:setting(name)` and `ctx:leveler(profession)`.
  - `visit[char]`: {skip = {sell = {[item] = true}, mail = {...}}}
  - `skips[char]`
- References: `guide.*` (GuideData: npcs, prices, sells, trainers, lessons, bags, petfood, zones,
  places) and `prices` (the desktop feed for this market: {low7, ref, normal, qty, sellers, ...} per item
  key).

### Errands and rows (`NS.errands`, rebuilt with each plan and as he walks)
- Step kinds:
  - from fates: `vendor-sell`, `house-sell`, `mail-send`, `disenchant`, `open`;
  - from moves: `bank-take`, `bank-put`, `mail-collect`, `equip`;
  - from sources: `vendor-buy`, `house-buy`, `login`, or the source kind (`craft`, `gather`, `farm`);
  - from reminders: their `kind` or `remind`.
- A row: `{id, kind, title, stop, n (stop number), placeName, place, dist, steps = {...}, ahead, grey,
  urgent, why, rule}`.
- Each step carries `stack` (a stack id: "char|place|bag|slot"), `item`, `name`, `count`, `to`, `from`,
  `cost`, `npc`, `why`, `rule`, `tier`, plus a reminder's own fields.
- `NS.errands`: `{town, inTown, rows, stops, left, caughtUp, header, nextCity}`. `NS.Sched.onErrands(fn)`
  calls back with each new one.

### The game side
- Events: `NS.Game.on(event, fn)`.
- Work at addon load: `NS.onLoad = NS.onLoad or {}; table.insert(NS.onLoad, function(store) ... end)`.
- Calls into the client: `NS.Game.call('C_Container.UseContainerItem', bag, slot)` (nil when missing or failed).
- Actions: `NS.Exec.define{name, check, act, events, confirm, timeout, retries, press, say}` (`Core/Exec.lua`
  has the shape). Events declared in `events` are wired at PLAYER_LOGIN.
- `NS.Act`, the bridge from a row to the actions, owned by the actions builder:
  - `NS.Act.label(row)` returns text and a state ('ready', 'busy' or 'grey') for the big button.
  - `NS.Act.secure(row)` returns nil, or the secure attributes the big button needs for this row (using
    an item, a spell or a macro, UI-09), set in PreClick out of combat.
  - `NS.Act.press(row)` runs the row's next action (one action a press).
  - `NS.Act.list(row)` returns the stacks a `vendor-sell` or `mail-send` row will act on, for the popups:
    {{stack, item, name, count, value, to, skipped}}.
- `NS.House`, owned by the house builder: `NS.House.label(row)` and `NS.House.press(row)` for the
  `house-sell` and `house-buy` rows. `NS.Act` hands those rows to it.
- `NS.Room.candidate(plan, view, char)`, owned by the bags builder in `Rules/Bag.lua` (pure). It returns
  the cheapest unclaimed stack that may be destroyed for room, as {stack, item, value, why}, or nil. The
  actions builder's loot click (BAG-19) and the "Destroy X (bags full)" row use it.
- `NS.Popups.show(kind, row)`, owned by the companion builder: the vendor and mail lists (SELL-09,
  MAIL-20). `NS.Act.press` calls it on the visit's first vendor-sell or mail-send press.
- `NS.Visit.skip('sell'|'mail', item, on)` and `NS.Visit.isSkipped(kind, item)`: the popups' clicks.
- `NS.Why.stack(plan, stackId)`: the one sentence for a stack (UI-05).

## Who owns what

| Builder | Rules | Files |
|---|---|---|
| Supplies | FIGHT-01..38, CAMP-01..11 (not the field poison reminder FIELD-05..10) | `Rules/Fight.lua`, `Rules/Camp.lua`, `tests2/test_rules_fight.py`, `tests2/test_rules_camp.py` |
| Bags | BAG-01..31, SELL-01..19, BANK-01..24 | `Rules/Bag.lua`, `Rules/Sell.lua`, `Rules/Bank.lua`, `tests2/test_rules_bag.py`, `tests2/test_rules_sell.py`, `tests2/test_rules_bank.py` |
| Mail, training, crates | MAIL-01..30, TRAIN-01..14, CRATE-01..24, MONEY-19..21 | `Rules/Mail.lua`, `Rules/Train.lua`, `Rules/Crate.lua`, `tests2/test_rules_mail.py`, `tests2/test_rules_train.py`, `tests2/test_rules_crate.py` |
| Gear | GEAR-01..21, 28, 34 (held gear; buying gear is a later step) | `Rules/Gear.lua`, `Game/Pawn.lua`, `tests2/test_rules_gear.py` |
| House | AH-01..31, 43..57 basics, CITY-20/21, DATA-02..05 | `Rules/House.lua`, `Game/House.lua`, `tests2/test_house.py` |
| Actions | the executors for every row kind, `NS.Act`, SELL-13..16, MAIL-13..23, BANK-10..17, TRAIN-05, FIGHT-13/38, BAG-19..27 (the loot click) | `Game/Act.lua`, `Game/ExecVendor.lua`, `Game/ExecBank.lua`, `Game/ExecMail.lua`, `Game/ExecItems.lua`, `Game/ExecTrainer.lua`, `tests2/test_act.py` |
| Companion | UI-01..27, UI-33..38, CITY-02/03/18, SELL-09/10, MAIL-20, the settings switches (round 7 item 4) | `UI/Companion.lua`, `UI/Tooltip.lua`, `UI/Popups.lua`, `UI/Arrow.lua`, `UI/Settings.lua`, `tests2/test_ui.py` |

Builders run at the same time. A failing test in another builder's file is theirs: leave it, and
mention it.

## Tests

- `python -m unittest discover -s tests2 -q` runs everything. Run it before you finish.
- Rule tests: `CoreCase` from `base.py`. Build facts with `T.char`, `T.s:set(...)` and `T.s:addRef(...)`,
  then `T.plan('A-R')`. Assert with `T.parts(stackId)`, `T.want(i)`, `T.p.reminders` and
  `NS.Errands.build`. Give items their `iteminfo`, since rules decide nothing about unloaded items.
- Game tests: the mock client in `tests/wow_mock.lua`, loaded as in `tests2/test_readers.py`. Extend the
  mock in your own test file, by assigning globals before login. Never edit `tests/wow_mock.lua`, the
  frozen old addon's.
- Name tests after what the player would see ("junk joins the first vendor stop").

## Your report

Keep it short:
- files written;
- rule IDs built;
- rule IDs left out, and why;
- "Questions for the player" (conservative readings you chose);
- changes needed in files you do not own;
- the test count and result.
