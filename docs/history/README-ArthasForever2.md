# Arthas Forever

The addon and desktop app for World of Warcraft: Forever. Separate from Arthas Market (the retail
app); nothing is shared but the author.

- `AddOns/ArthasForever2` is the addon: one planner (Core), the rules (Rules), what it reads and does
  in the game (Game) and the companion, the big window and the tooltips (UI). `/af` in the game.
- `AddOns/ForeverTogether` finds each other in a party (an arrow at your feet, portraits on the maps).
- `RULES.md` is the spec: every rule the addon follows, with the words it came from. `docs/history/FACTS.md` is how
  the addon keeps what it knows, `QUIRKS.md` what the Forever client does differently, `docs/history/REDESIGN.md`
  how the addon was built, `docs/history/STRATEGY.md` the economy, `docs/history/CONTRACT.md` the desktop's feed and the server.
- `forever/` is the desktop side: `python -m forever.sync` watches the addon's saved file, imports its
  scans into SQLite under `%LOCALAPPDATA%\ArthasForever`, sends scan summaries to the scan server,
  fetches the merged feed and writes it to the addon's `Data/Feed.lua`.
- `forever/server.py` is the scan server, running on the collector box as `arthas-forever`.
  `docs/history/SERVER.md` has the address, what moves, and how to update it.
- `data/` holds the reference data the build scripts read: the recipe catalogue (`recipes.json`,
  `Catalog.lua`; regenerate with `python -m forever.recipes data/seemeta` after saving fresh pages from
  https://seemeta.com/en/wow-forever/professions/ into `data/seemeta/`).
- The old addon (Arthas Forever and Arthas Forever Craft) was deleted on 2026-11-20 (RULES.md OTHER-02c);
  what it carried over lives on in the addon's `Data/Import.lua`.

## The Windows application
`Build-App.bat` (or `python build_app.py`) produces `dist\ArthasForever.exe`: one file, no Python
needed on the PC that runs it. It carries the addon inside it. Open it and it finds the Forever client,
installs the addon whenever the game folder has an older one (and deletes the old addon if it is still
there), and every 15 seconds reads the game's saved data and sends new scan summaries to the server. It
fetches the feed right after a send and otherwise every five minutes, and rewrites the feed only when
something changed. Data and the log live in `%LOCALAPPDATA%\ArthasForever`. `ArthasForever.exe --check`
runs one pass without a window.

## Handing it out
Double-click **Invite-A-Friend.bat**, type the friend's name. It registers an invite on the server,
builds a personal copy with the invite inside, and opens the folder with
`dist\ArthasForever-for-<Name>.zip` selected (about 31 MB: Google Drive, not a mail attachment).
Send it to that person only. On their side: double-click the .exe (inside the zip is fine), click
Yes. The server ties the invite to their computer; a forwarded copy is refused and the refusal is
counted against the invite with the computer name it came from. `python build_app.py --list`
shows every invite; `--revoke Name` switches one off; `--rebind Name` moves it to a new PC.
Never send the addon folder on its own: it is inside the .exe.

Two channels. `python build_app.py --check --publish` goes to the **dev** channel, which only
The player's invite follows, so every build lands on his PC and nobody else's. When a build has proven
itself, `python build_app.py --check --publish --release` sends it to the player and then everyone in one
run (`--publish --channel stable` is stable alone, for a hotfix that skips dev).
`python build_app.py --channel-of "Robin dev"` moves an invite between channels; `--list` shows it.

To ship an update:
1. Bump `APP_VERSION` in `forever/app.py`. The addon's version stays 2.0.0: the app updates a copy it
   put in the game whenever its files differ.
2. `python build_app.py --check --publish --install`. It builds, uploads the .exe to the server
   (atomic rename, size and hash announced), and writes the version. Every running copy counts
   down 30 seconds, downloads, verifies, swaps itself and reopens; the new app then installs its
   addon at start. Nothing to email, nothing for them to do but `/reload`. Updates keep each copy's invite.

## Install (developer, from the project)
```
python install_addon.py --now
python -m forever.sync --feed http://203.0.113.10/API_SECRET/api --once
```
The `--feed` address is remembered after the first run; leave it off afterwards.
Requires Python 3.10+ and `pip install lupa` (the desktop reads the game's Lua files with it).

## Tests
```
cd tests2 && python -m unittest discover      (the addon: its Lua in Lua 5.1 against tests/wow_mock.lua)
cd tests && python -m unittest discover       (the desktop app, the sync and the server)
python rules_check.py                         (every rule in RULES.md built or listed for later)
```

## Reading his game
`python debug_report.py` reads the newest "Send debug" report from the saved file; `python replay.py`
runs the newest plan snapshot through the planner outside the game.
