# Step E: scanning, the big window, Make Money

Step E builds what REDESIGN.md's step E section (decided 11-16) lists, in `AddOns/ArthasForever2` and
the desktop app. Builders work in parallel, each in its own files. Written 2026-11-16.

**Read BUILD-C.md, then BUILD-D.md:** their ground rules, contracts, tests and report format all still
hold.

**What is different now:**
- **His PC runs ArthasForever2 every day.** Every change must keep his game working. Nothing installs
  until the coordinator does it.
- **A debug report shows how the code behaves in his game.** `python debug_report.py` reads his newest
  report (the companion's rows, the plan, the house log, blocked actions, errors). Read it before
  guessing how the client behaves.
- **Lessons from the first day in the real client:**
  - **Q-OTHER-20:** an addon cannot call ReloadUI.
  - **Q-OTHER-22:** the plan builds over many frames, and facts written every frame once starved it.
  - **Q-SEC-02:** the house refuses any protected call that his press does not start; it names it
    "UNKNOWN()". Everything protected must happen inside his click.
  - **Q-UI-01:** check marks and arrows draw as boxes.
- **The desktop app is a released program his partner also runs.** A change to `forever/` must keep the old
  addon's path working, and keep `python -m unittest discover -s tests -q` passing. It reaches her
  only when he releases.

## Who owns what

| Builder | Rules | Files |
|---|---|---|
| Scanning | AH-32..37, AH-17, AH-18, the scans upload (FACTS.md "scans"), DATA-14 | `Game/Scan.lua`, `UI/ScanBar.lua`, and in `forever/sync.py` the part that reads ArthasForever2's saved file (`db.scans`) beside the old addon's, uploads them as today, and lists them as imported in the feed so the addon drops them. Tests: `tests2/test_scan.py`; `tests/` stays green. |
| Window, Browse and Find | UI-28..32, UI-15, UI-17, UI-27's text, UI-38, DATA-10..13; the Browse page and the Find menu as REDESIGN.md describes | `UI/Window.lua` (the big window: Browse, Make Money, Settings tabs), `UI/Browse.lua`, `UI/Find.lua`, `Game/Find.lua` (the finder: places, trainers and vendors by kind, nearest first), `Data/Items.lua` with its build script `build_itemdata.py` (names, levels, quality, class, slot, vendor prices for every item the addon can show, so Browse searches by name), `build_guidedata.py` (add innkeepers, stable masters and vendor kinds), and in `UI/Companion.lua` only the header's Find button. Settings moves into the window: change `UI/Settings.lua` only as needed to draw into a parent. Tests: `tests2/test_window.py`, `tests2/test_find.py`. |
| Make Money | MONEY-08..17, AH-58..62, PROF-41..43, FARM-01..16, FARM-25, FARM-26, the farm session (start, stop, time, loot, gold) | `Rules/Money.lua` (flips and craft to sell as offers and rows), `Rules/Farm.lua` (farm spots ranked, "what we need to farm"), `Game/Farm.lua` (loot and kill records, the session), `Data/FarmData.lua` (a copy of the old addon's drop rates, `build_farmdata.py` writing both), `UI/MakeMoney.lua` (the tab). Tests: `tests2/test_money.py`, `tests2/test_farm.py`. |

**The window's tabs** are defined here so two builders never wait on each other:
- A tab is registered as `NS.WindowTabs = NS.WindowTabs or {}` plus
  `table.insert(NS.WindowTabs, {key = 'money', title = 'Make Money', order = 2, build = function(parent) ... end,
  refresh = function() ... end})`.
- `build` makes the tab's content inside `parent` once.
- `refresh` redraws it when the plan or the errands change.
- The window builder reads `NS.WindowTabs` when the window is first shown.

**The scan bar:** the scanning builder shows its progress (AH-37) in its own small bar under the
companion. It writes the companion's status line through `NS.Companion.say(text)`.

**Placeholders are listed in the toc already.** A file you add beyond them goes in your report.
