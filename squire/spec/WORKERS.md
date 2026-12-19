# Working on ForeverSquire: the shared brief

Read this first. You are porting one part of the old addon ArthasForever2 ("AF2", AddOns/ArthasForever2) into its rebuild
ForeverSquire ("FS", AddOns/ForeverSquire). Repo root: c:\Users\you\Documents\ArthasForever. Other workers are building
other parts at the same time, in their own files.

## Never

- Never touch AF2's files, never run AF2's test suite (tests2), never install, release or commit.
- Never edit another part's files. Shared files you may NOT edit: squire/tests/fakegame.lua, squire/tests/fakehouse.lua,
  squire/tests/harness.py, Foundation/Core.lua, Foundation/Bus.lua, Foundation/Scheduler.lua, Foundation/Saved.lua,
  Foundation/Game.lua (put game calls in your own adapter file instead). If you truly need a change in a shared file,
  make the smallest possible edit, say so in your report, and re-read the file right before editing it.
- Never assume game mechanics. Port AF2's handling and its quirk notes (QUIRKS.md Q-*) faithfully, with the rule ids
  (RULES.md) in comments as AF2 does. The user's own decisions are in
  C:\Users\you\.claude\projects\c--Users-you-Documents-ArthasForever\memory\*.md (MEMORY.md is the index): they
  override older rules. Read the ones that touch your part.

## The contract (read squire/spec/foundation.md, director.md, items.md, gold.md, leveling.md, characters.md, travel.md)

- A module: `local M = FS.module('Name', {job = '...', saved = {version = 1, limit = n}, settings = {...}, logs = {...},
  mode = {...}})`; `M:answer(ask, fn)`, `M:listen(event, fn)` (game events and other modules' 'Module.event'),
  `M:announce(event, ...)`, `M:saved()` (account), `M:charSaved()`, `M:charsSaved()`, `M:imported()` (AF2's carried
  bucket, once; see forever/squire_convert.py for which AF2 data goes to which module name), `M:task(fn, {label})`
  (frame-budgeted), `M:after(seconds, fn, label)`. No `M:every` repeaters (only an allowed list passes
  squire/tests/test_scheduler.py; nothing runs constantly). `FS.ask('Module', 'ask', ...)`, `FS.answering(ask)`.
  `M.def.init = function(m) ... end` runs once the saved data is ready; `M.def.off` when switched off.
- Modules never touch WoW globals: the test sandbox errors. Only Foundation/Game*.lua (the adapter) touches the game;
  add your own adapter file Foundation/Game<Part>.lua (it is picked up by the tests by its name).
- Rows on the To do are needs: `M:need(key, {words, why, urgency = 'now'|'soon'|'way'|'someday', place = {map, x, y
  (percent), name, npc}, act (a secure action: {type = 'item'|'spell'|'macro', ...}), quick = true (the Quick button),
  wait = 'why greyed', asked = true})`, `M:drop(key)`. A press reaches modules as 'Director.pressed' (owner, key),
  synchronously inside his click: protected calls happen only there.
- A mode (one in control): `mode = {shows = {now = true, steps = true, soon = 'town', way = 'near', someday = 'idle'}}`
  and an ask `steps` returning rows; announce '<Mode name>.steps' when they change (Modes/Leveling.lua is the example).
- Items: every module says what it keeps in `claims (key)` {item, count, where = 'bags'|'bank'|'any', why, never =
  {'sell','mail','bank','destroy'}} and what it wants held in `stock (key)` {item, bags, bank, refill, get =
  {'bank','vendor','make','mail','house'}, why, urgency}. Bags, Bank, Vendor, Mail, Selling act on them. Answer them for
  any character key, not only the logged-in one, where its saved data allows.
- Gold (needs by value, the user's choice): a module wanting gold answers `spend (key)` {id, cost, minutes (what it
  saves him), words, why}; it buys only what `FS.ask('Gold', 'funded', id)` says. The reserve and the fight kit are
  Gold's/Vendor's.
- Other asks in use: Quests `wantsQuest (id)` (a module wanting a quest taken), `rewardGain (link)` (Gear), Bags `sells
  (stack)` (Selling), Auction `houseWork` / `scanning`, Desktop link `FS.link.request(kind, words, by)` (a Sync to the app;
  the app answers in forever/squire_link.py ANSWERERS), Travel `here/inTown/yards/near/minutes/bearing/knows`,
  Characters `me/char/all/bags/bank/equipped/skills/spells/count/free/skill/knows/resting/banker`, Item data
  `item/name/idByName/learned`, Quest data, World (GuideData), Prices, Route data, Gear weights, Recipe data, Trainer
  data, Dungeon data, Gather data, Drops (FarmData): read Plugs/*.lua for their asks.

## Where your files go

- New module files in AddOns/ForeverSquire/{Services,Modes,Classes,UI}/; adapter in Foundation/Game<Part>.lua.
- The toc (AddOns/ForeverSquire/ForeverSquire.toc) has a labelled comment line for each part ("# step 10 Gear and
  Training", "# adapters: step 10 Gear and Training", "# UI: steps 10-13" ...). Insert your lines right after your own
  label, re-reading the toc right before you edit it; check at the end that your lines are still there.
- Fakes for tests: your own squire/tests/fake<part>.lua (loaded after fakegame.lua and fakehouse.lua automatically). It
  may add globals and override fake functions; never edit fakegame.lua.
- Tests: squire/tests/test_<part>*.py (see test_selling.py, test_bank.py, test_leveling.py for style; SquireCase,
  self.make(plugs=[...], ui=...), s.run/ev/pyev/fire/frame/advance/login).
- Spec: your own squire/spec/<part>.md, plain sentences, rule ids in parentheses.

## Tests

Run `cd squire/tests && python -m unittest discover` (about 40 s). It must end OK for your files. Another worker's
half-done work may break other tests while you run: if a failure is only in files you did not touch, say so in your
report and do not fix their files. If an existing test declares a stand-in module with a name you now use, rename the
stand-in in that test.

## Report back (concise)

Files created and changed; what you ported and what you left out; the rules as built; choices you made that the user
should confirm (with your recommendation); test count and result; anything uncertain about AF2's behaviour.
