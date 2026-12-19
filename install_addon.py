"""Copy the addons into the Forever client. Backs up what was there; never touches the new addon's
Data/Feed.lua or Data/Import.lua once there (the desktop app wrote those), and deletes the old addon.

    python install_addon.py [AddOns folder] [--now | --when-closed] [--squire]
        install or update Arthas Forever 2, Forever Together and ForeverSquire (--squire: the same, since 11-29)

OTHER-02c (11-20, the player: "completely delete the old one from all record, remove it as an option as well from
the desktop app"): the old addon (Arthas Forever and Arthas Forever Craft) is deleted from the game for good:
its folders, its saved files (every account's and every character's) and its backups in the app's folder;
its lines in each character's addon list go once the game is closed. The desktop app does the same at
every install (forever/app.py), so his partner's game loses it at her next update.
"""
import datetime
import os
import shutil
import sys
from pathlib import Path

SQUIRE = 'ForeverSquire'
# OTHER-02d (12-03: "get rid of arthasforever2 please we don't use it"): ForeverSquire is the app's addon; its version
# follows the app's (build_app.py). ArthasForever2 is taken out of every game into the backups (RETIRED); its source
# stays here, where ForeverSquire's data is still built from (forever/squire_sources.py), and its saved file stays.
# OTHER-02e (12-03: "i like the party icons on the maps can we fit that in somewhere else?"): ForeverTogether is taken
# out the same way; its map portraits are ForeverSquire's own now (UI/PartyPins.lua), its arrow at the feet gone.
MAIN = SQUIRE
ADDONS = [SQUIRE]
# OTHER-02c: the old addon, deleted with its saved files and backups (never moved into the backups).
DELETED = ['ArthasForever', 'ArthasForeverCraft']
# Addons the app used to carry and now takes back out of the game, into the backups (not deleted).
# The probe (the launch-day check of which functions the client has) asked the house for a full
# scan once a session, a second after it opened; the house answers one in fifteen minutes, so the
# probe's request could take the addon's turn and leave its scan unanswered (found 2026-11-08).
RETIRED = ['ArthasForeverProbe', 'WaypointUI',    # WaypointUI: our own beacon draws the waypoint (ROUTE-20a, 11-25)
           'ArthasForever2',                       # OTHER-02d (12-03): ForeverSquire replaced it
           'ForeverTogether']                      # OTHER-02e (12-03): its map portraits moved into ForeverSquire
# Files written in the game's folder by something else, kept once there: the addon's Data/Feed.lua
# (the desktop app's prices) and Data/Import.lua (the old addon's data, carried over 11-18). The source
# tree holds placeholders for both.
# FromApp, Journey, PriceData: ForeverSquire's, from the app (11-29: PriceData was put back to the placeholder by every
# install until the app wrote it again; a reload in between saw no prices).
KEEP_IF_PRESENT = {'Data/Feed.lua', 'Data/Import.lua', 'Data/FromApp.lua', 'Data/Journey.lua', 'Data/PriceData.lua',
                   'Data/Plans.lua'}           # OTHER-18: the app's plans (forever/squire_plans.py)
# ForeverSquire's data built by the app from this PC's source addons (forever/squire_sources.py) may be put back over by
# an install's copy; the app's next pass builds it again when this PC's source is newer than the copy's.
# Files the game reads from an addon's folder without its .toc naming them. Bindings.xml (the big
# button and the window toggle under Key Bindings > AddOns) was in the addon from 10-29 and never
# reached the game: only the files the .toc names were copied (found 2026-11-08).
AUTOLOADED = ['Bindings.xml', 'UI/HudMask.tga']     # the key bindings, and the ore HUD's clear mask (FARM-40)
# the companion rail's line icons (UI-55a, drawn by make_rail_icons.py)
RAIL_ICONS = ['leveling', 'done', 'night', 'ready', 'dungeon', 'window', 'chars']
AUTOLOADED += [f'UI/Icons/{n}.tga' for n in RAIL_ICONS]
# the beacon's and the compass's pictures (ROUTE-20, UI-56, drawn by make_way_icons.py)
WAY_ICONS = ['crystal', 'glow', 'chevron', 'heart', 'tri',
             # ROUTE-14d: the task icons on the discs over NPCs' heads
             'g_pickup', 'g_turnin', 'g_objective', 'g_coin', 'g_hammer', 'g_bank', 'g_mail', 'g_gavel', 'g_book',
             'g_feather', 'g_moon', 'g_heart', 'g_pin']
AUTOLOADED += [f'UI/Icons/{n}.tga' for n in WAY_ICONS]
DEFAULTS = [
    Path('C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns'),
    Path('C:/Program Files/World of Warcraft/_forever_/Interface/AddOns'),
]


def toc_files(toc):
    """The files a .toc names, with forward slashes (the addon's are in folders: Core\\Util.lua)."""
    out = []
    for line in toc.read_text(encoding='utf-8', errors='replace').splitlines():
        line = line.strip()
        if line and not line.startswith('#') and line.endswith(('.lua', '.xml')):
            out.append(line.replace('\\', '/'))
    return out


def install(source_root, addons_dir, backup_root, names=None):
    results = []
    for name in (names if names is not None else ADDONS):
        source = Path(source_root) / 'AddOns' / name
        if not source.is_dir():
            continue
        toc = source / f'{name}.toc'
        required = toc_files(toc)
        missing = [n for n in required if not (source / n).is_file()]
        if missing:
            raise ValueError(f'{name}: missing {missing}; nothing installed')
        dest = Path(addons_dir) / name
        files = [toc.name] + required + [n for n in AUTOLOADED if n not in required and (source / n).is_file()]
        # Only the files that differ are written: the game may be running, and nothing in its folder
        # is touched that does not have to be.
        changed = []
        for n in files:
            if n in KEEP_IF_PRESENT and (dest / n).is_file():
                continue
            if (dest / n).is_file() and (dest / n).read_bytes() == (source / n).read_bytes():
                continue
            changed.append(n)
        backup = None
        if dest.exists() and changed:
            backup = Path(backup_root) / name / datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
            shutil.copytree(dest, backup, dirs_exist_ok=True)   # two installs in one second share a backup folder
        dest.mkdir(parents=True, exist_ok=True)
        for n in changed:
            (dest / n).parent.mkdir(parents=True, exist_ok=True)
            tmp = dest / (n + '.new')
            shutil.copyfile(source / n, tmp)
            tmp.replace(dest / n)
        results.append((dest, backup))
    retire(addons_dir, backup_root)
    purge_old(addons_dir, backup_root)
    return results


def retired_present(addons_dir):
    return [name for name in RETIRED if (Path(addons_dir) / name).is_dir()]


def take_out(addons_dir, backup_root, names, why='removed'):
    """Move these addons out of the game folder into the backups (kept, never deleted). Returns [(name, backup)]."""
    moved = []
    for name in names:
        source = Path(addons_dir) / name
        if not source.is_dir():
            continue
        stamp = datetime.datetime.now().strftime('%Y%m%d-%H%M%S')
        backup = Path(backup_root) / name / f'{why}-{stamp}'
        n = 1
        while backup.exists():                       # two in one second: never moved inside the first
            n += 1
            backup = Path(backup_root) / name / f'{why}-{stamp}-{n}'
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(source), str(backup))
        moved.append((name, backup))
    return moved


def retire(addons_dir, backup_root):
    """Move the retired addons out of the game folder into the backups."""
    return take_out(addons_dir, backup_root, retired_present(addons_dir), 'retired')


# The old addon (OTHER-02c) ------------------------------------------------------------------------
def wtf_dir(addons_dir):
    return Path(addons_dir).resolve().parent.parent / 'WTF'


def addons_files(wtf):
    """Each character's addon list (WTF/Account/<account>/<realm>/<character>/AddOns.txt)."""
    base = Path(wtf) / 'Account'
    return sorted(base.rglob('AddOns.txt')) if base.is_dir() else []


def old_files(addons_dir, backup_root=None):
    """What is left of the old addon: its folders in the game, its saved files (each account's and each
    character's, with the game's .bak copies), and its backups (and the addon-list backups its switch kept)."""
    addons = Path(addons_dir)
    out = [addons / n for n in DELETED if (addons / n).exists()]
    accounts = wtf_dir(addons) / 'Account'
    if accounts.is_dir():
        for n in DELETED:
            for name in (f'{n}.lua', f'{n}.lua.bak'):
                out += sorted(accounts.glob(f'*/SavedVariables/{name}'))
                out += sorted(accounts.glob(f'*/*/*/SavedVariables/{name}'))
    if backup_root:
        b = Path(backup_root)
        out += [b / n for n in DELETED + ['switch'] if (b / n).exists()]
    return out


def old_lines(path):
    """Whether this addon list still names the old addon."""
    try:
        text = Path(path).read_bytes().decode('utf-8', errors='replace')
    except OSError:
        return False
    return any(line.partition(':')[0].strip() in DELETED for line in text.splitlines())


def drop_old_lines(path):
    """The old addon's lines out of one addon list; every other line as it was."""
    raw = Path(path).read_bytes().decode('utf-8', errors='replace')
    newline = '\r\n' if '\r\n' in raw else '\n'
    keep = [line for line in raw.splitlines() if line.partition(':')[0].strip() not in DELETED]
    tmp = Path(path).with_name(Path(path).name + '.new')
    tmp.write_bytes((newline.join(keep) + newline).encode('utf-8'))
    tmp.replace(path)


def purge_old(addons_dir, backup_root=None, running=None):
    """Delete the old addon for good (OTHER-02c): what old_files finds, and its lines in the addon lists
    once the game is closed (it writes them again as it exits). Returns the paths deleted or changed."""
    done = []
    for p in old_files(addons_dir, backup_root):
        try:
            if p.is_dir():
                shutil.rmtree(p)
            else:
                p.unlink()
            done.append(p)
        except OSError:
            pass
    lists = [f for f in addons_files(wtf_dir(addons_dir)) if old_lines(f)]
    if lists and not (game_running() if running is None else running):
        for f in lists:
            try:
                drop_old_lines(f)
                done.append(f)
            except OSError:
                pass
    return done


def game_running():
    """Whether the game (Wow.exe) is running. Nothing is written into its AddOns folder while it is:
    The player, 2026-11-10: "when you either make changes or i dont know publish while i'm playing, the
    games crashes hard every time". Seven crash reports (ERROR #132) did not line up with the
    installs in time, so the copy is not proven the cause, but a running game never needs one: the
    new files load only at a /reload or the next start. False where it cannot be told."""
    if os.name != 'nt':
        return False
    import subprocess
    try:
        done = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq Wow.exe', '/NH'], capture_output=True, text=True, timeout=15,
                              creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
    except (OSError, subprocess.SubprocessError):
        return False
    return 'wow.exe' in (done.stdout or '').lower()


def main(argv):
    flags = {a for a in argv[1:] if a.startswith('--')}
    args = [a for a in argv[1:] if not a.startswith('--')]
    target = Path(args[0]) if args else next((d for d in DEFAULTS if d.is_dir()), None)
    if not target:
        print('Pass the path to _forever_/Interface/AddOns')
        return 2
    backups = Path(os.environ.get('LOCALAPPDATA', str(Path.home()))) / 'ArthasForever' / 'addon-backups'
    if '--now' not in flags and game_running():
        if '--when-closed' not in flags:
            print('The game is running: nothing installed. Run again after you exit it, or with --when-closed to wait, or --now to install anyway.')
            return 3
        import time
        print('The game is running: waiting for it to close before installing...', flush=True)
        while game_running():
            time.sleep(10)
    if not args:
        # DATA-20, FARM-42n: QuestieDB, ForeverDungeonJournal and GatherMate2_Data updated by his addon updater: the
        # addon's data rebuilt from them first
        try:
            import data_sources
            data_sources.refresh_all(target)
        except Exception as exc:                                  # never stops an install
            print(f'data sources not checked: {exc}')
        # DATA-20a (12-14): ForeverSquire's own data files built into the project from the same addons, so an install
        # never puts older data back over what the app built in the game (it had: OneForAll 6.9.0 under 6.15.0)
        try:
            sys.path.insert(0, str(Path(__file__).parent / 'squire'))
            import build_data
            build_data.main([str(target)])
        except Exception as exc:                                  # never stops an install
            print(f'ForeverSquire data not checked: {exc}')
    gone = old_files(target, backups)
    # --squire (11-28): kept as a word; since 11-29 ForeverSquire is in ADDONS (OTHER-17), on every PC
    names = list(ADDONS)
    for dest, backup in install(Path(__file__).parent, target, backups, names):
        print(f'installed {dest}' + (f' (backup {backup})' if backup else ''))
    if gone:
        print(f'deleted the old addon: {len(gone)} folder(s) and file(s)')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
