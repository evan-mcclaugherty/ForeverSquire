"""ForeverSquire (until 11-28 Arthas Forever), the Windows application: one window, a tray icon, no Python needed once built.

It does what the sync agent does and shows it: finds the Forever client, installs the addon it
carries, watches the SavedVariables, sends scan summaries to the server, fetches the feed, writes
Data.lua. The game's saved data is read every 15 seconds; the server is asked for the feed right
after a send and otherwise every five minutes (sync.FEED_EVERY), and Data.lua is rewritten only
when something changed. It installs itself on first run from wherever it was
unzipped (Documents\\Arthas Forever, desktop and Start menu shortcuts, start with Windows), lives
in the system tray when closed, and updates itself when the server announces a newer version
(checked every five minutes; the announcement must carry a valid Ed25519 signature when a public
key is baked into defaults.json, see verify_announcement).

Each copy carries an invite (baked in by build_app.py --invite, or typed into the window). The
server binds the invite to the first computer that uses it and refuses it from any other; a refused
copy stops talking to the server and says why. Passes are offset by a few seconds derived from the
invite so copies do not all call the server at the same moment.

It carries Arthas Forever 2 (and Forever Together). OTHER-02c (11-20, the player: "completely delete the old one
from all record, remove it as an option as well from the desktop app"): the old addon is no longer an option;
each install deletes it from the game, with its saved files and its backups (install_addon.purge_old).

Build it with build_app.py; run forever/app.py directly while developing. `--check` runs one pass
without a window and exits (0 on success). `--minimized` starts hidden in the tray, which is what
the Windows startup shortcut passes. `--install` installs without asking.
"""
import base64
import binascii
import datetime
import hashlib
import json
import os
import queue
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
import urllib.parse
import urllib.request
import webbrowser
from pathlib import Path

if __package__ in (None, ''):  # run as a script or frozen: make `forever` importable
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from forever import store, sync  # noqa: E402
import install_addon  # noqa: E402

APP_VERSION = '0.7.705'
APP_NAME = 'ForeverSquire'             # 11-28: renamed (what you see: window, tray, shortcuts, messages)
# The folder, the program's file name and the data folder keep the old name: the self-update swaps the new program
# into the same path (update_script), and %LOCALAPPDATA%\ArthasForever holds the auction house history.
INSTALL_FOLDER = 'Arthas Forever'
OLD_SHORTCUT_NAMES = ('Arthas Forever',)
INTERVAL = 15
UPDATE_CHECK_EVERY = 300    # seconds between looks at /app.json: a pass every 15 s does not need one each time
LOG_LINES = 400
MIN_EXE = 1024 * 1024
AUTO_UPDATE_DELAY = 30      # seconds between seeing a new version and applying it, so Not now can be pressed
POSTPONE = 3600             # Not now holds the update off for an hour
INSTALL_WATCH = 3           # seconds between looks at the game while a newer addon waits for it to close


# Signed announcements. build_app.py --publish signs "version|url|size|sha256" with an Ed25519 key
# whose public half is baked into defaults.json as update_key. A copy with a key baked in refuses an
# unsigned or wrongly signed announcement: whoever can write app.json on the server (or sit between
# the server and a copy on plain http) must not be able to hand every contributor a program.
def announcement_message(info):
    size = info.get('size')
    return f"{info.get('version') or ''}|{info.get('url') or ''}|{int(size) if size is not None else ''}|{str(info.get('sha256') or '').lower()}"


def verify_announcement(info, key_b64):
    """None when the announcement may be used, else the reason it must not."""
    if not key_b64:
        return None
    sig = info.get('sig')
    if not sig:
        return 'The update announcement is not signed.'
    try:
        from cryptography.exceptions import InvalidSignature
        from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
    except ImportError:
        return 'This copy cannot check update signatures.'
    try:
        Ed25519PublicKey.from_public_bytes(base64.b64decode(key_b64)).verify(base64.b64decode(sig), announcement_message(info).encode('utf-8'))
    except (InvalidSignature, ValueError, binascii.Error):
        return 'The update announcement has a bad signature.'
    return None


# One running copy per user. The first holds a local port; a second launch asks it to show its
# window and exits, so a double-clicked shortcut never leaves two copies with two tray icons.
INSTANCE_PORT = 47325


def instance_lock(port=INSTANCE_PORT):
    """The listening socket when this is the first copy, else None."""
    try:
        srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        srv.bind(('127.0.0.1', port))
        srv.listen(2)
        return srv
    except OSError:
        return None


def signal_existing(port=INSTANCE_PORT, message=b'show'):
    try:
        with socket.create_connection(('127.0.0.1', port), timeout=2) as c:
            c.sendall(message)
        return True
    except OSError:
        return False


def resource_root():
    """Where AddOns/ lives: the project folder, or the unpacked bundle when frozen."""
    if getattr(sys, 'frozen', False):
        return Path(getattr(sys, '_MEIPASS', Path(sys.executable).parent))
    return Path(__file__).resolve().parents[1]


def frozen_exe():
    return Path(sys.executable) if getattr(sys, 'frozen', False) else None


# The one-file launcher tells the program it runs where it unpacked itself, through environment
# variables. Anything we start must not inherit them: a new launcher that sees them skips unpacking
# and looks for its Python in a folder that is gone ("Failed to load Python DLL").
LAUNCHER_VARS = ('_PYI_', '_MEIPASS')


def clean_env():
    return {k: v for k, v in os.environ.items() if not k.startswith(LAUNCHER_VARS)}


def bundled_defaults():
    """defaults.json written by build_app.py: the server address and, in a personal build, the invite."""
    try:
        return json.loads((resource_root() / 'defaults.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return {}


def log_path():
    return sync.home() / 'app.log'


def addon_version(folder, name=install_addon.MAIN):
    toc = Path(folder) / name / f'{name}.toc'
    try:
        for line in toc.read_text(encoding='utf-8', errors='replace').splitlines():
            if line.startswith('## Version:'):
                return line.split(':', 1)[1].strip()
    except OSError:
        return None
    return None


# What the game folder holds, said on the update check's line (the server's log keeps every line): his
# partner's copy reported 0.7.110 while her game seemed to run an older addon (the player, 2026-11-15: "i think even
# though you see her updated i don't think hers is installing correctly"). n: the addon's version in
# Interface\AddOns; e: the last install error's kind; dup: another folder holding an Arthas addon; vs: a copy
# Windows redirected into its VirtualStore (the game never sees it). No path, no name.
def duplicate_addons(addons):
    out = []
    try:
        dirs = [d for d in Path(addons).iterdir() if d.is_dir()]
    except OSError:
        return out
    for d in dirs:
        if d.name in install_addon.ADDONS or d.name in install_addon.DELETED or d.name in install_addon.RETIRED:
            continue
        for toc in d.glob('*.toc'):
            try:
                head = toc.read_text(encoding='utf-8', errors='replace')[:2000]
            except OSError:
                continue
            if re.search(r'^## Title:.*Arthas', head, re.M) or toc.stem in install_addon.ADDONS:
                out.append(d.name[:30])
                break
    return out


def virtual_store(addons):
    base = os.environ.get('LOCALAPPDATA')
    if not base:
        return False
    rel = Path(addons)
    rel = Path(*rel.parts[1:]) if rel.drive else rel
    return (Path(base) / 'VirtualStore' / rel / NEW_ADDON).is_dir()


def addon_report(game, install_error=None):
    if not game:
        return {'g': 'none'}
    addons = Path(game) / 'Interface' / 'AddOns'
    out = {'n': addon_version(addons, NEW_ADDON) or '-'}
    if install_error:
        out['e'] = str(install_error)[:40]
    dups = duplicate_addons(addons)
    if dups:
        out['dup'] = ','.join(dups)[:80]
    if virtual_store(addons):
        out['vs'] = '1'
    return out


# The addon ---------------------------------------------------------------------------------------
NEW_ADDON = install_addon.MAIN


def addon_names(folder, name=None):
    """The addon's own files in a folder, by the app's list today: its toc, what the toc names and the files the
    game reads unnamed (install_addon.AUTOLOADED), not the feed and the import written in the game. None when
    it is not there."""
    name = name or NEW_ADDON
    toc = Path(folder) / name / f'{name}.toc'
    if not toc.is_file():
        return None
    try:
        return sorted({toc.name, *install_addon.toc_files(toc), *install_addon.AUTOLOADED} - set(install_addon.KEEP_IF_PRESENT))
    except OSError:
        return None


def digest_of(folder, name, names):
    """A fingerprint of these files of an addon in a folder (a missing one counts as missing)."""
    base = Path(folder) / (name or NEW_ADDON)
    h = hashlib.sha256()
    for n in sorted(names):
        h.update(n.encode('utf-8') + b'\0')
        try:
            h.update(hashlib.sha256((base / n).read_bytes()).digest())
        except OSError:
            h.update(b'-')
    return h.hexdigest()


def addon_digest(folder, name=None):
    """A fingerprint of an addon's own files in a folder (addon_names), or None when it is not there."""
    names = addon_names(folder, name)
    return None if names is None else digest_of(folder, name, names)


# The file lists the fingerprint was taken over before the app recorded them (11-21: his partner's game kept an
# addon from 11-20 morning through every update since: UI/HudMask.tga joined AUTOLOADED at 12:23 that day, so
# each newer app counted one more file, found her copy's fingerprint changed, took it for one it never put there
# and left it). Bindings.xml joined on 11-08, Data/Import.lua was kept out from 11-18.
EARLIER_AUTOLOADED = [(), ('Bindings.xml',), ('Bindings.xml', 'UI/HudMask.tga')]
EARLIER_KEPT = [('Data/Feed.lua',), ('Data/Feed.lua', 'Data/Import.lua')]


def earlier_digests(folder, name=None):
    """The fingerprint of an addon in a folder under every file list the app used before it kept the list."""
    name = name or NEW_ADDON
    toc = Path(folder) / name / f'{name}.toc'
    if not toc.is_file():
        return set()
    try:
        named = {toc.name, *install_addon.toc_files(toc)}
    except OSError:
        return set()
    return {digest_of(folder, name, (named | set(auto)) - set(kept)) for auto in EARLIER_AUTOLOADED for kept in EARLIER_KEPT}


def feed_written(game):
    """Whether the new addon's Data/Feed.lua holds the desktop's prices (not the install's placeholder)."""
    path = sync.feed_path(Path(game)) if game else None
    try:
        with open(path, 'r', encoding='ascii', errors='replace') as f:
            return f'{sync.FEED_GLOBAL} = {{' in f.read(600)
    except (OSError, TypeError):
        return False


def newer(a, b):
    def parts(v):
        return tuple(int(x) if x.isdigit() else 0 for x in str(v).split('.'))
    return parts(a) > parts(b)


def stagger(key, interval=INTERVAL):
    """Seconds this copy waits before its first pass, so copies spread over the interval."""
    try:
        return int(hashlib.sha256(str(key or '').encode()).hexdigest()[:4], 16) % interval
    except ValueError:
        return 0


def apply_defaults(cfg):
    """The server address and the invite a personal build carries, taken once and remembered."""
    d = bundled_defaults()
    changed = False
    if not cfg.get('feed') and d.get('feed'):
        cfg['feed'] = d['feed']
        changed = True
    elif d.get('feed') and cfg.get('feed') and cfg['feed'] != d['feed'] and ('feedFromBuild' not in cfg or cfg.get('feed') == cfg.get('feedFromBuild')):
        cfg['feed'] = d['feed']          # the server moved; follow the build (a pre-0.5.0 config never recorded where its address came from)
        changed = True
    if d.get('feed') and cfg.get('feedFromBuild') != d['feed']:
        cfg['feedFromBuild'] = d['feed']
        changed = True
    if d.get('invite') and cfg.get('inviteApplied') != d['invite']:
        cfg['contributor'] = d['invite']
        cfg['inviteApplied'] = d['invite']
        cfg['inviteName'] = d.get('name') or ''
        cfg.pop('blocked', None)
        changed = True
    return changed


# Installing itself --------------------------------------------------------------------------------
def install_dir():
    return Path.home() / 'Documents' / INSTALL_FOLDER


def shortcut_dirs():
    """Desktop, Start menu, Startup. Startup is what makes it run with Windows."""
    appdata = Path(os.environ.get('APPDATA', Path.home() / 'AppData' / 'Roaming'))
    programs = appdata / 'Microsoft' / 'Windows' / 'Start Menu' / 'Programs'
    return {'desktop': Path.home() / 'Desktop', 'programs': programs, 'startup': programs / 'Startup'}


def make_shortcut(link, target, args='', workdir=None, icon=None):
    """One .lnk through the shell, the only way Windows offers without extra libraries."""
    link, target = Path(link), Path(target)
    link.parent.mkdir(parents=True, exist_ok=True)
    ps = ("$s = New-Object -ComObject WScript.Shell; $l = $s.CreateShortcut('%s'); $l.TargetPath = '%s'; $l.Arguments = '%s'; "
          "$l.WorkingDirectory = '%s'; $l.IconLocation = '%s'; $l.Description = 'ForeverSquire: auction scans, feed and addons for WoW Forever'; $l.Save()"
          % (link, target, args, workdir or target.parent, icon or f'{target},0'))
    flags = {'creationflags': subprocess.CREATE_NO_WINDOW} if sys.platform == 'win32' else {}
    done = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', ps], capture_output=True, text=True, **flags)
    if done.returncode != 0 or not link.is_file():
        raise RuntimeError(f'could not create {link.name}: ' + ((done.stderr or done.stdout or '').strip().splitlines() or ['no reason given'])[-1])
    return link


def set_autostart(on, exe=None, dirs=None):
    """Start with Windows: a shortcut in the Startup folder that opens the app minimized."""
    dirs = dirs or shortcut_dirs()
    link = dirs['startup'] / f'{APP_NAME}.lnk'
    exe = exe or frozen_exe()
    if on and exe:
        make_shortcut(link, exe, '--minimized')
    elif not on:
        link.unlink(missing_ok=True)
    return link


def rename_shortcuts(exe, dirs=None):
    """The shortcuts the app made under its old name ("Arthas Forever.lnk") made again under APP_NAME, the startup
    one too (so it still starts with Windows, minimized), and the old ones deleted. Returns the folders renamed in."""
    dirs = dirs or shortcut_dirs()
    done = []
    for where in ('desktop', 'programs', 'startup'):
        for old_name in OLD_SHORTCUT_NAMES:
            old = dirs[where] / f'{old_name}.lnk'
            if not old.exists():
                continue
            new = dirs[where] / f'{APP_NAME}.lnk'
            if not new.exists():
                make_shortcut(new, exe, '--minimized' if where == 'startup' else '')
            old.unlink(missing_ok=True)
            done.append(where)
    return done


def stop_other_copies():
    """End every other running Arthas Forever, so an install can replace the file. Their data is on
    disk; the next pass picks up where they left off."""
    if sys.platform != 'win32':
        return
    flags = {'creationflags': subprocess.CREATE_NO_WINDOW}
    subprocess.run(['taskkill', '/F', '/IM', 'ArthasForever.exe', '/FI', f'PID ne {os.getpid()}', '/FI', f'PID ne {os.getppid()}'], capture_output=True, **flags)


def is_installed_here(exe=None):
    exe = exe or frozen_exe()
    try:
        return exe is not None and exe.parent.resolve() == install_dir().resolve()
    except OSError:
        return False


def install_self(exe, home=None, dirs=None, autostart=True, cfg=None):
    """Copy the .exe to Documents\\Arthas Forever, make the shortcuts, remember the defaults.
    Returns the installed path. Safe to run again: it just refreshes everything."""
    home = Path(home) if home else install_dir()
    dirs = dirs or shortcut_dirs()
    home.mkdir(parents=True, exist_ok=True)
    target = home / 'ArthasForever.exe'
    if Path(exe).resolve() != target.resolve():
        tmp = home / 'ArthasForever.exe.new'
        shutil.copyfile(exe, tmp)
        for attempt in range(20):
            try:
                tmp.replace(target)
                break
            except PermissionError:
                if attempt == 0:
                    stop_other_copies()
                time.sleep(0.5)
        else:
            tmp.unlink(missing_ok=True)
            raise RuntimeError(f'{target} is running and would not close. Right-click the tray icon, Quit, then install again.')
    guide = resource_root() / 'CONTRIBUTOR-GUIDE.md'
    if guide.is_file():
        shutil.copyfile(guide, home / guide.name)
    make_shortcut(dirs['desktop'] / f'{APP_NAME}.lnk', target)
    make_shortcut(dirs['programs'] / f'{APP_NAME}.lnk', target)
    set_autostart(autostart, target, dirs)
    cfg = cfg if cfg is not None else sync.load_config()
    cfg['autostart'] = bool(autostart)
    cfg.setdefault('closeToTray', True)
    apply_defaults(cfg)
    sync.save_config(cfg)
    return target


class Agent:
    """The sync loop and everything the window shows, independent of tkinter."""

    def __init__(self, log):
        self.log = log
        self.cfg = sync.load_config()
        if apply_defaults(self.cfg):
            sync.save_config(self.cfg)
        self.game = sync.find_game(self.cfg.get('game'))
        self.dbpath = sync.home() / 'forever.sqlite3'
        self.last = None
        self.last_ok = None
        self.update = None     # {'version', 'url', 'size', 'sha256', 'sig'} when the server announces a newer application
        self.update_problem = None   # why the last announcement was refused (unsigned, bad signature)
        self.update_checked = 0.0
        self.announced = False
        self.lock = threading.Lock()

    def set_game(self, folder):
        g = sync.find_game(folder)
        if not g:
            return False
        self.game = g
        self.cfg['game'] = str(g)
        sync.save_config(self.cfg)
        return True

    def set_feed(self, url):
        self.cfg['feed'] = (url or '').strip().rstrip('/')
        self.cfg.pop('blocked', None)
        sync.save_config(self.cfg)

    def set_invite(self, code):
        code = (code or '').strip()
        if not code:
            return False
        self.cfg['contributor'] = code
        self.cfg['inviteApplied'] = code
        self.cfg.pop('blocked', None)
        sync.save_config(self.cfg)
        return True

    def set_option(self, key, value):
        self.cfg[key] = value
        sync.save_config(self.cfg)

    def blocked(self):
        return sync.blocked(self.cfg)

    # The addon -----------------------------------------------------------------------------------
    def install(self, names=None):
        """The addons this app carries into the game (ForeverSquire, Forever Together); the old addon is
        deleted on the way (install_addon.purge_old, OTHER-02c)."""
        if not self.game:
            raise RuntimeError('Forever client not found: choose its folder first.')
        backups = sync.home() / 'addon-backups'
        if names is None:
            names = list(install_addon.ADDONS)
        results = install_addon.install(resource_root(), self.game / 'Interface' / 'AddOns', backups, names)
        if NEW_ADDON in names:
            self.remember_new_addon(NEW_ADDON)
        return results

    # What this app last put in the game of the new addon, by its files' fingerprint. The new addon's version
    # (2.0.0) does not move with each build, so an update also goes over a copy that is still exactly what
    # this app put there; a copy that differs (his, installed by hand from the source) is never replaced
    # unless this app's version is newer.
    # The files it was taken over are kept with it (newAddonFiles), so a file added to the app's list later
    # never makes a copy it put there look like someone else's.
    def remember_new_addon(self, name=NEW_ADDON):
        key, addons = f'{self.game}|{name}', self.game / 'Interface' / 'AddOns'
        names = addon_names(addons, name)
        mine = dict(self.cfg.get('newAddonInstalled') or {})
        mine[key] = None if names is None else digest_of(addons, name, names)
        files = dict(self.cfg.get('newAddonFiles') or {})
        files[key] = names
        self.cfg['newAddonInstalled'], self.cfg['newAddonFiles'] = mine, files
        sync.save_config(self.cfg)

    def put_there_by_me(self, name=NEW_ADDON):
        key, addons = f'{self.game}|{name}', self.game / 'Interface' / 'AddOns'
        mine = (self.cfg.get('newAddonInstalled') or {}).get(key)
        if not mine or not (addons / name / f'{name}.toc').is_file():
            return False
        names = (self.cfg.get('newAddonFiles') or {}).get(key)
        if isinstance(names, list) and names:
            return mine == digest_of(addons, name, names)
        return mine in earlier_digests(addons, name)       # recorded before the files were kept with it

    def addon_updates(self):
        """[(name, what changes)]: an addon not in the game, or older than this app's copy, and Arthas Forever 2
        at the same version with other files over a copy this app put there (its version, 2.0.0, does not move
        with each build). A copy this app did not put there (his, from the source) is kept unless this app's
        is newer."""
        out = []
        addons = self.game / 'Interface' / 'AddOns'
        for name in install_addon.ADDONS:
            bundled, installed = addon_version(resource_root() / 'AddOns', name), addon_version(addons, name)
            if not bundled:
                continue
            if not installed:
                out.append((name, f'{name} {bundled}'))
            elif newer(bundled, installed):
                out.append((name, f'{name} {bundled} over {installed}'))
            elif (name == NEW_ADDON and not newer(installed, bundled) and self.put_there_by_me(name)
                  and addon_digest(resource_root() / 'AddOns', name) != addon_digest(addons, name)):
                out.append((name, f'{name} {bundled}, new files'))
        return out

    def auto_install_addon(self):
        """Install what addon_updates finds, and delete the old addon from the game (OTHER-02c)."""
        if not self.game:
            return False
        addons = self.game / 'Interface' / 'AddOns'
        backups = sync.home() / 'addon-backups'
        # OTHER-02c: whatever is left of the old addon goes, the game running or not (its lines in the addon
        # lists wait for the game to close)
        try:
            gone = install_addon.purge_old(addons, backups)
        except Exception as exc:
            gone = []
            self.log(f'the old addon could not be deleted yet: {exc}')
        if any(p.name in install_addon.DELETED for p in gone):
            self.log('Deleted the old Arthas Forever addon from the game, with its saved files and backups.')
        updates = self.addon_updates()
        changes = [words for _, words in updates]
        # An addon the app no longer carries is taken out (into the backups) at the next install.
        changes += [f'{name} removed' for name in install_addon.retired_present(addons)]
        if not changes:
            return False
        names = [name for name, _ in updates] or list(install_addon.ADDONS)
        # Into the game folder at once, the game running or not (the player, 2026-11-13: "why can't you just
        # install the addons again every time the desktop app updates?"): held until the game closed, his
        # partner's game kept the old addon through updates. The crashes it was held for (2026-11-10) were
        # never shown to come from an install, and a /reload loads the new files.
        running = install_addon.game_running()
        self.install_waiting = False
        try:
            self.install(names)
            self.install_error = None
        except Exception as exc:
            # A file the game holds open: tried again on the next look (watch_install).
            self.install_error = f'{type(exc).__name__}:{getattr(exc, "errno", "") or ""}'
            self.install_waiting = True
            self.log(f'addon install failed: {exc}; trying again in a moment.')
            return False
        self.log('Installed ' + ', '.join(changes) + '. Type /reload in the game' + (' to load it.' if running else ', or start it, to load it.'))
        return True

    def new_journey(self, key):
        """JOURNEY-18: a new leveling path for `key`, planned now (the sync waits meanwhile)."""
        from forever import squire_link
        if not self.game:
            return {'error': 'the game folder is not set'}
        with self.lock:
            ans = squire_link.new_journey(self.game, key, log=self.log)
        if ans.get('error'):
            self.log(f'New leveling path for {key}: not planned: {ans["error"]}')
        else:
            when = time.strftime('%H:%M', time.localtime(ans.get('saved') or time.time()))
            # JOURNEY-18a (12-01: "i was not in elywnn forest when that plan was made"; "the desktop app always thinks
            # i'm one level lower"): this button plans from his last /reload, so it says what that save had
            had = f'level {ans.get("level")} in {ans.get("zone") or "an unknown zone"}'
            self.log(f'New leveling path for {key}: {ans["steps"]} steps in {ans["visits"]} visits, planned from your last '
                     f'/reload at {when} ({had}). Type /reload in the game to follow it. If you have leveled or moved since, '
                     f"use Menu > New leveling path from here in the game instead: it sends where you are now.")
        return ans

    def install_if_waiting(self):
        """A newer addon whose install failed (a file the game held): tried again every few seconds,
        not only in the sync pass (every 15 s, with sync on, after a pass that worked)."""
        if not getattr(self, 'install_waiting', False):
            return False
        if not self.lock.acquire(blocking=False):      # a pass is running; it tries too
            return False
        try:
            return self.auto_install_addon()
        except Exception as exc:
            self.log(f'addon install failed: {exc}')
            return False
        finally:
            self.lock.release()

    def watch_install(self):
        """Looks at the game every few seconds while an addon waits for it (a thread of its own)."""
        while True:
            time.sleep(INSTALL_WATCH)
            self.install_if_waiting()

    # The application -----------------------------------------------------------------------------
    def blocked_version(self):
        """The version Windows refused to start on this PC, if the helper had to roll back."""
        exe = frozen_exe()
        if not exe:
            return None
        try:
            return exe.with_name('update-blocked.txt').read_text(encoding='ascii').strip() or None
        except OSError:
            return None

    def check_update(self, force=False, now=None):
        """Ask /app.json at most every UPDATE_CHECK_EVERY seconds; between looks the last answer stands."""
        base = (self.cfg.get('feed') or '').rstrip('/')
        if not base:
            return None
        now = now or time.time()
        if not force and now - self.update_checked < UPDATE_CHECK_EVERY:
            return self.update
        self.update_checked = now
        try:
            try:
                report = '&' + urllib.parse.urlencode(addon_report(self.game, getattr(self, 'install_error', None)))
            except Exception:
                report = ''
            info = sync._request(base + '/app.json?c=' + urllib.request.quote(self.cfg.get('contributor') or '') + '&v=' + APP_VERSION + report, cfg=self.cfg)
        except sync.ServerError:
            return None
        version = str(info.get('version') or '')
        if version and newer(version, APP_VERSION) and info.get('url'):
            problem = verify_announcement(info, bundled_defaults().get('update_key'))
            if problem:
                if self.update_problem != f'{version}: {problem}':
                    self.log(f'Update {version} refused: {problem} Nothing was downloaded.')
                self.update_problem = f'{version}: {problem}'
                self.update = None
                return None
            self.update_problem = None
            self.update = {'version': version, 'url': str(info['url']), 'size': info.get('size'), 'sha256': info.get('sha256'), 'sig': info.get('sig'),
                           'channel': info.get('channel') or 'stable'}
            if version == self.blocked_version():
                self.update['blocked'] = True   # Windows refused this one already; offered, not forced
        else:
            self.update = None
            self.update_problem = None
        return self.update

    def download_update(self, progress=None):
        """Fetch the new .exe next to this one. Returns its path, or raises with a plain reason."""
        if not self.update:
            raise RuntimeError('No update announced.')
        exe = frozen_exe()
        if not exe:
            raise RuntimeError('Running from source: pull the project instead of self-updating.')
        target = exe.with_name(exe.stem + '.new.exe')
        req = urllib.request.Request(self.update['url'], headers={'User-Agent': f'ArthasForever/{APP_VERSION}'})
        with urllib.request.urlopen(req, timeout=60) as resp, open(target, 'wb') as out:
            total = int(resp.headers.get('Content-Length') or 0)
            done = 0
            while True:
                chunk = resp.read(256 * 1024)
                if not chunk:
                    break
                out.write(chunk)
                done += len(chunk)
                if progress:
                    progress(done, total)
        problem = verify_download(target, total, self.update.get('size'), self.update.get('sha256'))
        if problem:
            target.unlink(missing_ok=True)
            raise RuntimeError(problem + ' Nothing was changed; it will try again later.')
        return target

    def apply_update(self, new_exe, minimized=False):
        """Start the helper and return; the caller closes the window. The helper does the rest."""
        exe = frozen_exe()
        script = exe.with_name('ArthasForever-update.cmd')
        script.write_text(update_script(os.getpid(), new_exe, exe, '--minimized' if minimized else '', parent_pid=os.getppid(), version=self.update['version']), encoding='ascii')
        flags = subprocess.CREATE_NO_WINDOW | subprocess.CREATE_NEW_PROCESS_GROUP if sys.platform == 'win32' else 0
        subprocess.Popen(['cmd', '/c', str(script)], creationflags=flags, close_fds=True, cwd=str(exe.parent), env=clean_env())
        self.log(f'Updating to {self.update["version"]}: closing, the new version opens in a moment.')

    # The pass ------------------------------------------------------------------------------------
    def status(self):
        s = {'game': str(self.game) if self.game else None, 'feed': self.cfg.get('feed') or '', 'contributor': self.cfg.get('contributor'),
             'inviteName': self.cfg.get('inviteName') or '', 'blocked': self.blocked(),
             'bundled': addon_version(resource_root() / 'AddOns'), 'installed': addon_version(self.game / 'Interface' / 'AddOns') if self.game else None,
             'last': self.last, 'last_ok': self.last_ok, 'scans': 0, 'uploaded': 0, 'events': 0, 'markets': []}
        if self.dbpath.is_file():
            db = None
            try:
                db = store.connect(self.dbpath)
                s['scans'], s['uploaded'] = db.execute('SELECT COUNT(*), COALESCE(SUM(uploaded),0) FROM scans').fetchone()
                s['events'] = db.execute('SELECT COUNT(*) FROM ledger').fetchone()[0]
                for market, at, newest, scans, contributors in db.execute('SELECT market, at, newest, scans, contributors FROM feed_meta ORDER BY market').fetchall():
                    n = db.execute('SELECT COUNT(*) FROM feed WHERE market=?', (market,)).fetchone()[0]
                    s['markets'].append({'market': market, 'items': n, 'contributors': contributors or 0, 'scans': scans or 0, 'newest': newest})
            except Exception as exc:  # the database is being written by the pass
                self.log(f'status: {exc}')
            finally:
                if db is not None:   # 11-19: never left open (an open read blocked every pass after it)
                    try:
                        db.close()
                    except Exception:
                        pass
        return s

    def run_pass(self):
        if not self.game:
            self.log('Forever client not found. Choose its folder.')
            self.last, self.last_ok = time.time(), False
            return False
        with self.lock:
            try:
                sync.run_once(self.game, self.dbpath, log=self.log, cfg=self.cfg)
                self.last, self.last_ok = time.time(), True
                if getattr(self, 'install_waiting', False):
                    self.auto_install_addon()          # held while the game ran: tried again each pass
                if self.check_update() and not self.announced:
                    self.announced = True
                    self.log(f'{APP_NAME} {self.update["version"]} is available (this is {APP_VERSION}). It updates itself shortly.')
                return True
            except Exception as exc:
                self.log(f'pass failed: {exc}')
                self.last, self.last_ok = time.time(), False
                return False


def verify_download(path, content_length=0, expected_size=None, expected_sha256=None):
    """A reason the file must not be installed, or None. Half a download is the one thing that
    must never replace a working program: it starts, says 'Failed to load Python DLL', and dies."""
    path = Path(path)
    size = path.stat().st_size
    if size < MIN_EXE or path.open('rb').read(2) != b'MZ':
        return 'The download was not a program file.'
    if content_length and size != content_length:
        return f'The download stopped early ({size} of {content_length} bytes).'
    if expected_size and size != int(expected_size):
        return f'The download is the wrong size ({size}, expected {expected_size}).'
    if expected_sha256:
        h = hashlib.sha256()
        with path.open('rb') as f:
            for chunk in iter(lambda: f.read(1024 * 1024), b''):
                h.update(chunk)
        if h.hexdigest() != str(expected_sha256).lower():
            return 'The download did not match what the server announced.'
    return None


def update_script(pid, new_exe, exe, args='', parent_pid=None, version='?'):
    """The helper that finishes a self-update after this process has exited.

    cmd is used because it is on every Windows PC and needs nothing of ours to keep running after
    the app closes. A one-file build is two processes: the launcher that unpacks itself, and the
    program it runs; the launcher keeps the .exe open until it has cleaned up. So the helper waits
    for both, then retries the swap for up to a minute (antivirus and the launcher's cleanup both
    hold the file briefly), starts the new app, and deletes itself. If the swap never succeeds it
    starts the old app again so nothing is lost."""
    lines = ['@echo off', 'set tries=0', 'set "_MEIPASS2="', 'set "_PYI_APPLICATION_HOME_DIR="', 'set "_PYI_ARCHIVE_FILE="', 'set "_PYI_PARENT_PROCESS_LEVEL="', 'set "_PYI_SPLASH_IPC="']
    for name, p in (('wait', pid), ('waitparent', parent_pid)):
        if p:
            lines += [f':{name}', f'tasklist /FI "PID eq {p}" 2>nul | find "{p}" >nul', f'if errorlevel 1 goto {name}done', 'timeout /t 1 /nobreak >nul', f'goto {name}', f':{name}done']
    old_exe = str(exe) + '.old'
    lines += [
        ':move',
        f'move /y "{exe}" "{old_exe}" >nul 2>&1',
        'if errorlevel 1 goto retry',
        f'move /y "{new_exe}" "{exe}" >nul 2>&1',
        'if not errorlevel 1 goto run',
        f'move /y "{old_exe}" "{exe}" >nul 2>&1',
        ':retry',
        'set /a tries+=1',
        'if %tries% GEQ 60 goto giveup',
        'timeout /t 1 /nobreak >nul',
        'goto move',
        ':run',
        f'start "" "{exe}" {args}'.rstrip(),
        # The new copy must actually come up. Windows Smart App Control, or antivirus, can refuse an
        # unsigned program outright; then the old one goes back so nothing is left dead.
        'timeout /t 10 /nobreak >nul',
        'tasklist /FI "IMAGENAME eq ArthasForever.exe" 2>nul | find /I "ArthasForever.exe" >nul',
        'if not errorlevel 1 goto done',
        f'move /y "{old_exe}" "{exe}" >nul 2>&1',
        f'echo {version} > "{Path(exe).with_name("update-blocked.txt")}"',
        f'start "" "{exe}" {args}'.rstrip(),
        'del "%~f0"',
        'exit',
        ':done',
        f'del "{Path(exe).with_name("update-blocked.txt")}" >nul 2>&1',
        f'del "{old_exe}" >nul 2>&1',
        'del "%~f0"',
        'exit',
        ':giveup',
        f'del "{new_exe}" >nul 2>&1',
        f'start "" "{exe}" {args}'.rstrip(),
        'del "%~f0"',
        'exit',
        '',
    ]
    return '\r\n'.join(lines)


def clock(ts, now=None):
    """A time the way a person reads it: 3:27 pm today, Nov 6 3:27 pm before that, never when unset."""
    if not ts:
        return 'never'
    now = now or time.time()
    t = datetime.datetime.fromtimestamp(ts)
    hm = t.strftime('%I:%M %p').lstrip('0').lower()
    if datetime.datetime.fromtimestamp(now).date() == t.date():
        return hm
    return t.strftime('%b %d ').replace(' 0', ' ') + hm


def ago(ts, now=None):
    if not ts:
        return 'never'
    m = int(((now or time.time()) - ts) / 60)
    if m < 1:
        return 'just now'
    return f'{m} min ago' if m < 120 else f'{m // 60} h ago'


def addon_line(installed, bundled, game_found=True):
    """What the game runs and what this app would do about it. The app's copy only ever
    replaces an older one, so a newer copy in the game (installed by hand) is kept."""
    if installed is None:
        return (f'Not installed yet. This app carries ForeverSquire {bundled}.' if not game_found
                else f'Installing ForeverSquire {bundled}...')
    if newer(bundled, installed):
        return f'ForeverSquire {installed} in the game. This app carries {bundled}: it installs at once.'
    if newer(installed, bundled):
        return f'ForeverSquire {installed} in the game, newer than this app\'s copy ({bundled}); kept as it is.'
    return f'ForeverSquire {installed} in the game, current.'


ROUTINE = ('feed ', 'wrote ', 'status: ', 'exiting', 'backup saved')


def pretty_log_line(line, now=None):
    """The window's view of a log line: what happened and when, in plain words; None for the
    routine every-pass lines, which stay in the file. The file keeps the full form."""
    m = re.match(r'^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2}):(\d{2})  (.*)$', line)
    if not m:
        return line
    y, mo, d, hh, mm, ss, msg = m.groups()
    if msg.startswith(ROUTINE):
        return None
    ts = time.mktime((int(y), int(mo), int(d), int(hh), int(mm), int(ss), 0, 0, -1))
    r = re.match(r'^imported .*?: (\d+) scans? known, ledger seq (\d+)$', msg)
    if r:
        msg = f'read the game\'s saved data: {r.group(1)} scan(s) waiting, ledger at {r.group(2)}'
    r = re.match(r'^uploaded (\d+) scan\(s\), (\d+) already known$', msg)
    if r:
        msg = f'sent {r.group(1)} scan(s) to the server' + (f' ({r.group(2)} already there)' if int(r.group(2)) else '')
    r = re.match(r'^skipped (\S+): (.*)$', msg)
    if r:
        msg = f'left {r.group(1)} alone: {r.group(2)}'
    return f'{clock(ts, now)}  {msg}'


def file_logger():
    path = log_path()

    def log(msg):
        line = f'{datetime.datetime.now().strftime("%Y-%m-%d %H:%M:%S")}  {msg}'
        try:
            with open(path, 'a', encoding='utf-8') as f:
                f.write(line + '\n')
        except OSError:
            pass
        return line
    return log


def check():
    log = file_logger()
    agent = Agent(lambda m: print(log(m)))
    print(f'{APP_NAME} {APP_VERSION}: game {agent.game}, server {agent.cfg.get("feed") or "none"}, invite {agent.cfg.get("contributor")} ({agent.cfg.get("inviteName") or "unnamed"}) on {sync.device_name()}')
    print('addon: ' + ('installed now' if agent.auto_install_addon() else 'already current'))
    ok = agent.run_pass()
    s = agent.status()
    print(f'scans {s["scans"]} (uploaded {s["uploaded"]}), ledger events {s["events"]}, feed markets {len(s["markets"])}, addon installed {s["installed"]} bundled {s["bundled"]}')
    print('server: ' + (f'refused ({s["blocked"]["message"]})' if s['blocked'] else 'ok'))
    print('update: ' + (f'{agent.update["version"]} at {agent.update["url"]}' if agent.update else (f'refused: {agent.update_problem}' if agent.update_problem else 'none announced')))
    # ForeverSquire's data sources build on every PC (forever/squire_sources.py): the builders must be in this program
    sources_ok = True
    try:
        from forever import squire_sources
        import build_questiedata, build_dungeondata, build_gatherdata, build_trainingdata, build_taxidata  # noqa: F401
        kept = build_gatherdata.names_folder(Path('nowhere')) / 'Constants.lua'
        print(f'ForeverSquire sources: {len(squire_sources.SOURCES)} builders carried; GatherMate2 names kept: {kept.is_file()}')
        sources_ok = kept.is_file()
        from forever import squire_journey                      # the journey compiler runs Lua: lupa must be carried
        from lupa.lua51 import LuaRuntime  # noqa: F401
        print(f'ForeverSquire journey compiler: carried ({squire_journey.LEVELS} levels a plan)')
        from forever import squire_plans                        # OTHER-18: the app's plans run the desk game
        h = squire_plans._harness()
        h.Squire(files=[])
        print(f'ForeverSquire plans: the desk game carried ({len(list(h.FAKE.parent.glob("fake*.lua")))} fakes)')
    except Exception as exc:
        print(f'ForeverSquire sources: missing from this program: {exc}')
        sources_ok = False
    return 0 if ok and not s['blocked'] and sources_ok else 1


def tray_image():
    from PIL import Image
    png = resource_root() / 'arthas.png'
    if png.is_file():
        return Image.open(png).convert('RGBA').resize((64, 64))
    return Image.new('RGBA', (64, 64), (60, 120, 200, 255))


def gui(minimized=False):
    import tkinter as tk
    from tkinter import filedialog, messagebox, ttk

    lines = queue.Queue()
    flog = file_logger()

    def log(msg):
        lines.put(flog(msg))

    # First run from a download or an unzipped folder: offer to install properly.
    exe = frozen_exe()
    if exe and not is_installed_here(exe) and not sync.load_config().get('portable'):
        probe = tk.Tk(); probe.withdraw()
        want = messagebox.askyesnocancel(APP_NAME, f'Install {APP_NAME}?\n\nIt will be copied to Documents\\{INSTALL_FOLDER}, get a desktop and Start menu shortcut, and start with Windows in the tray.\n\nYes: install (recommended).  No: run from here this once.  Cancel: run from here and never ask again.')
        if want is None:
            cfg = sync.load_config(); cfg['portable'] = True; sync.save_config(cfg)
        elif want:
            try:
                target = install_self(exe)
                probe.destroy()
                subprocess.Popen([str(target)], cwd=str(target.parent), close_fds=True, env=clean_env())
                return 0
            except Exception as exc:
                messagebox.showerror(APP_NAME, f'Install failed: {exc}\n\nRunning from here instead.')
        probe.destroy()

    lock = instance_lock()
    if lock is None:
        signal_existing()   # the running copy shows its window; this one is not needed
        return 0

    agent = Agent(log)
    if exe and is_installed_here(exe):
        try:
            renamed = rename_shortcuts(exe)
            if renamed:
                log(f'Arthas Forever is now {APP_NAME}: its shortcuts were renamed ({", ".join(renamed)}).')
        except Exception as exc:          # never stands in the way of starting
            log(f'shortcuts not renamed yet: {exc}')
    root = tk.Tk()
    root.title(f'{APP_NAME} {APP_VERSION}')
    root.minsize(780, 620)
    icon = resource_root() / 'arthas.ico'
    if icon.is_file():
        try:
            root.iconbitmap(str(icon))
        except tk.TclError:
            pass
    pad = {'padx': 10, 'pady': 4}
    updating = {'busy': False}
    hidden = {'now': False}
    countdown = {'left': None, 'until': 0}   # seconds left before the update applies itself; postponed until a time

    top = ttk.Frame(root)
    top.pack(fill='x', **pad)
    top.columnconfigure(1, weight=1)

    def row(r, label):
        ttk.Label(top, text=label).grid(row=r, column=0, sticky='nw', padx=(0, 10), pady=3)

    # Game: where it is, and what addons it runs.
    row(0, 'Game')
    game_var = tk.StringVar()
    ttk.Label(top, textvariable=game_var).grid(row=0, column=1, sticky='w')

    def choose():
        folder = filedialog.askdirectory(title='Choose the World of Warcraft/_forever_ folder')
        if folder and not agent.set_game(folder):
            messagebox.showerror(APP_NAME, 'That folder has no Interface\\AddOns and WTF inside it. Pick the _forever_ folder itself.')
        elif folder:
            agent.auto_install_addon()
        refresh()
    ttk.Button(top, text='Choose folder', command=choose).grid(row=0, column=2, sticky='e')

    row(1, 'Addons')
    addon_var = tk.StringVar()
    ttk.Label(top, textvariable=addon_var, wraplength=560, justify='left').grid(row=1, column=1, sticky='w')

    def install():
        try:
            results = agent.install()
            log('installed ' + ', '.join(str(d) for d, b in results))
            messagebox.showinfo(APP_NAME, 'Addon installed. Start the game, or /reload if it is running.')
        except Exception as exc:
            messagebox.showerror(APP_NAME, str(exc))
        refresh()
    ttk.Button(top, text='Reinstall addon', command=install).grid(row=1, column=2, sticky='e')

    # JOURNEY-18: a new leveling path for a character, on his press
    row(2, 'Leveling')
    path_row = ttk.Frame(top)
    path_row.grid(row=2, column=1, sticky='w')
    path_var = tk.StringVar(value='')
    path_pick = ttk.Combobox(path_row, textvariable=path_var, state='readonly', width=40, values=[])
    path_pick.pack(side='left')
    path_note = tk.StringVar(value='Characters load in a moment...')
    ttk.Label(path_row, textvariable=path_note).pack(side='left', padx=(8, 0))

    def load_characters():
        try:
            from forever import squire_link
            chars = squire_link.characters(agent.game) if agent.game else []
        except Exception as exc:
            chars = []
            log(f'characters not read: {exc}')
        lines.put(('chars', chars))
    threading.Thread(target=load_characters, daemon=True).start()

    def new_path():
        key = path_var.get().split('  (')[0].strip()
        if not key:
            messagebox.showinfo(APP_NAME, 'Pick a character first.')
            return
        path_note.set('Planning ' + key + '...')

        def work():
            ans = agent.new_journey(key)
            lines.put(('path', (key, ans)))
        threading.Thread(target=work, daemon=True).start()
    ttk.Button(top, text='New leveling path', command=new_path).grid(row=2, column=2, sticky='e')

    # JOURNEY-27: the zone's quest chains, clumps and side quests as a page in the browser
    def zone_page():
        key = path_var.get().split('  (')[0].strip()
        if not key:
            messagebox.showinfo(APP_NAME, 'Pick a character first.')
            return
        path_note.set('Mapping ' + key + "'s zone...")

        def work():
            try:
                from forever import squire_link
                ans = squire_link.zone_page(agent.game, key)
            except Exception as exc:
                ans = {'error': str(exc)}
            lines.put(('zone', (key, ans)))
        threading.Thread(target=work, daemon=True).start()
    ttk.Button(top, text='Zone map', command=zone_page).grid(row=2, column=3, sticky='e', padx=(6, 0))

    # Server: one line; the address and the invite code live under Settings.
    row(3, 'Server')
    invite_var = tk.StringVar()
    ttk.Label(top, textvariable=invite_var, wraplength=560, justify='left').grid(row=3, column=1, sticky='w')

    row(4, 'Last sync')
    last_var = tk.StringVar()
    ttk.Label(top, textvariable=last_var).grid(row=4, column=1, sticky='w')

    def sync_now():
        threading.Thread(target=agent.run_pass, daemon=True).start()
    ttk.Button(top, text='Sync now', command=sync_now).grid(row=4, column=2, sticky='e')

    row(5, 'Prices')
    prices_var = tk.StringVar()
    ttk.Label(top, textvariable=prices_var, wraplength=560, justify='left').grid(row=5, column=1, sticky='w')

    # This app: the version, when it last looked for an update, and a button to look now.
    row(6, 'This app')
    update_var = tk.StringVar(value=f'{APP_VERSION}')
    ttk.Label(top, textvariable=update_var, wraplength=560, justify='left').grid(row=6, column=1, sticky='w')
    update_buttons = ttk.Frame(top)
    update_buttons.grid(row=6, column=2, sticky='ne')

    def update_now():
        if updating['busy'] or not agent.update:
            return
        if not frozen_exe():
            webbrowser.open(agent.update['url'])
            return
        updating['busy'] = True
        update_button.configure(state='disabled')

        def worker():
            try:
                def progress(done, total):
                    lines.put(('status', f'Downloading {agent.update["version"]}: {done // (1024 * 1024)} of {total // (1024 * 1024)} MB' if total else f'Downloading {agent.update["version"]}...'))
                new_exe = agent.download_update(progress)
                agent.apply_update(new_exe, minimized=hidden['now'])
                lines.put(('quit', None))
            except Exception as exc:
                log(f'update failed: {exc}')
                updating['busy'] = False
                lines.put(('status', f'Update failed: {exc}'))
        threading.Thread(target=worker, daemon=True).start()

    def check_now():
        check_button.configure(state='disabled')

        def worker():
            try:
                info = agent.check_update(force=True)
                if info:
                    log(f'Checked for updates: version {info["version"]} is out (this is {APP_VERSION}).')
                elif agent.update_problem:
                    log(f'Checked for updates: {agent.update_problem}')
                elif not agent.cfg.get('feed'):
                    log('Checked for updates: no server address set, so nothing to ask.')
                else:
                    log(f'Checked for updates: {APP_VERSION} is the newest.')
            finally:
                lines.put(('checked', None))
        threading.Thread(target=worker, daemon=True).start()
    check_button = ttk.Button(update_buttons, text='Check for updates', command=check_now)
    check_button.pack(side='right')
    update_button = ttk.Button(update_buttons, text='Update now', command=update_now)
    update_button.pack(side='right', padx=(0, 6))
    update_button.pack_forget()

    def not_now():
        countdown['left'] = None
        countdown['until'] = time.time() + POSTPONE
        log('Update postponed for an hour. Press Update now whenever you like.')
        refresh()
    later_button = ttk.Button(update_buttons, text='Not now', command=not_now)
    later_button.pack(side='right', padx=(0, 6))
    later_button.pack_forget()

    def tick():
        if agent.update and not agent.update.get('blocked') and not updating['busy'] and countdown['left'] is None and frozen_exe() and time.time() >= countdown['until']:
            countdown['left'] = AUTO_UPDATE_DELAY     # starts whether or not the window is showing
        if countdown['left'] is not None and agent.update and not updating['busy']:
            countdown['left'] -= 1
            if countdown['left'] <= 0:
                countdown['left'] = None
                log(f'Updating to {agent.update["version"]} now.')
                update_now()
            else:
                update_var.set(f'{APP_VERSION}. Version {agent.update["version"]} is out: updating itself in {countdown["left"]} s. Not now holds it for an hour.')
        root.after(1000, tick)

    # Settings: folded away; the address and the code are set once and rarely looked at again.
    settings_open = {'now': False}
    settings_button = ttk.Button(top, text='Settings...')
    settings_button.grid(row=7, column=0, sticky='w', pady=(6, 0))
    settings = ttk.Frame(top)
    settings.columnconfigure(1, weight=1)

    ttk.Label(settings, text='Server address').grid(row=0, column=0, sticky='w', padx=(0, 10), pady=3)
    feed_var = tk.StringVar(value=agent.cfg.get('feed') or '')
    ttk.Entry(settings, textvariable=feed_var).grid(row=0, column=1, sticky='ew')

    def save_feed():
        agent.set_feed(feed_var.get())
        log('server address saved: ' + (agent.cfg.get('feed') or 'none, local scans only'))
        refresh()
    ttk.Button(settings, text='Save', command=save_feed).grid(row=0, column=2, sticky='e', padx=(6, 0))

    ttk.Label(settings, text='Invite code').grid(row=1, column=0, sticky='w', padx=(0, 10), pady=3)
    code_var = tk.StringVar(value=agent.cfg.get('contributor') or '')
    ttk.Entry(settings, textvariable=code_var).grid(row=1, column=1, sticky='ew')

    def apply_invite():
        if agent.set_invite(code_var.get()):
            log('invite code saved; trying the server now.')
            threading.Thread(target=agent.run_pass, daemon=True).start()
        refresh()
    ttk.Button(settings, text='Use this code', command=apply_invite).grid(row=1, column=2, sticky='e', padx=(6, 0))

    opts = ttk.Frame(settings)
    opts.grid(row=2, column=0, columnspan=3, sticky='w', pady=(4, 0))
    auto_var = tk.BooleanVar(value=agent.cfg.get('auto', True) is not False)
    ttk.Checkbutton(opts, text=f'Sync every {INTERVAL} s', variable=auto_var, command=lambda: agent.set_option('auto', auto_var.get())).pack(side='left')
    autostart_var = tk.BooleanVar(value=bool(agent.cfg.get('autostart', False)))
    tray_var = tk.BooleanVar(value=agent.cfg.get('closeToTray', True) is not False)

    def save_autostart():
        try:
            set_autostart(autostart_var.get())
            agent.set_option('autostart', autostart_var.get())
            log('start with Windows ' + ('on' if autostart_var.get() else 'off'))
        except Exception as exc:
            messagebox.showerror(APP_NAME, f'Could not change the startup shortcut: {exc}')
            autostart_var.set(not autostart_var.get())
    ttk.Checkbutton(opts, text='Start with Windows, minimized', variable=autostart_var, command=save_autostart, state='normal' if frozen_exe() else 'disabled').pack(side='left', padx=12)
    ttk.Checkbutton(opts, text='Closing hides to the tray', variable=tray_var, command=lambda: agent.set_option('closeToTray', tray_var.get())).pack(side='left')
    links = ttk.Frame(settings)
    links.grid(row=3, column=0, columnspan=3, sticky='w', pady=(4, 0))
    ttk.Button(links, text='Open data folder', command=lambda: os.startfile(str(sync.home()))).pack(side='left')
    ttk.Button(links, text='Open the full log', command=lambda: os.startfile(str(log_path()))).pack(side='left', padx=6)

    def toggle_settings():
        settings_open['now'] = not settings_open['now']
        if settings_open['now']:
            settings.grid(row=8, column=0, columnspan=3, sticky='ew', pady=(2, 0))
            settings_button.configure(text='Settings: hide')
        else:
            settings.grid_remove()
            settings_button.configure(text='Settings...')
    settings_button.configure(command=toggle_settings)

    buttons = ttk.Frame(root)
    buttons.pack(fill='x', **pad)
    ttk.Label(buttons, text='What happened').pack(side='left')
    ttk.Button(buttons, text='Hide to tray', command=lambda: hide()).pack(side='right')
    text = tk.Text(root, height=12, wrap='word', state='disabled')
    text.pack(fill='both', expand=True, padx=10, pady=(0, 10))

    def refresh():
        s = agent.status()
        now = time.time()
        game_var.set(s['game'] or 'Not found. Choose the _forever_ folder.')
        addon_var.set(addon_line(s['installed'], s['bundled'], game_found=bool(s['game'])))
        if not s['feed']:
            invite_var.set('No server address: local scans only. Set one under Settings.')
        elif s['blocked']:
            invite_var.set('REFUSED: ' + s['blocked']['message'] + ' Enter a new code under Settings, or wait: it retries every 10 minutes.')
        elif s['last_ok']:
            invite_var.set(f'Connected{(" as " + s["inviteName"]) if s["inviteName"] else ""} from this computer ({sync.device_name()}).')
        else:
            invite_var.set((f'Invited as {s["inviteName"]}. ' if s['inviteName'] else '') + 'Not reached yet.')
        if s['last'] is None:
            last_var.set('not yet')
        else:
            last_var.set(f'{clock(s["last"], now)} ({ago(s["last"], now)}), ' + ('ok' if s['last_ok'] else 'failed, see below'))
        if s['markets']:
            parts = []
            for m in s['markets']:
                parts.append(f'{m["items"]:,} items priced from {m["contributors"]} contributor(s), {m["scans"]} scans in the last 48 h; newest scan {clock(m["newest"], now)} ({ago(m["newest"], now)}). {m["market"]}.')
            prices_var.set('\n'.join(parts))
        else:
            prices_var.set('No prices yet: scan the house once in the game, then sync.')
        checked = f' Checked for updates {ago(agent.update_checked, now) if agent.update_checked else "not yet"}.'
        if agent.update and agent.update.get('blocked') and not updating['busy']:
            update_var.set(f'{APP_VERSION}. Windows refused to start version {agent.update["version"]} on this PC (Smart App Control). See the guide, then press Update now.')
            update_button.pack(side='right', padx=(0, 6)); later_button.pack_forget()
        elif agent.update and not updating['busy']:
            update_button.pack(side='right', padx=(0, 6))
            if frozen_exe() and time.time() >= countdown['until']:
                if countdown['left'] is None:
                    countdown['left'] = AUTO_UPDATE_DELAY
                update_var.set(f'{APP_VERSION}. Version {agent.update["version"]} is out: updating itself in {countdown["left"]} s. Not now holds it for an hour.')
                later_button.pack(side='right', padx=(0, 6))
            else:
                update_var.set(f'{APP_VERSION}. Version {agent.update["version"]} is out: press Update now, it does the rest.')
                later_button.pack_forget()
        elif not updating['busy']:
            if agent.update_problem:
                update_var.set(f'{APP_VERSION}. Update {agent.update_problem} Not installed.' + checked)
            else:
                update_var.set(f'{APP_VERSION}, the newest.' + checked if s['feed'] else f'{APP_VERSION}. No server address, so no update check.')
            update_button.pack_forget(); later_button.pack_forget()
        check_button.configure(state='normal' if s['feed'] and not updating['busy'] else 'disabled')

    # The tray ------------------------------------------------------------------------------------
    tray = {'icon': None}

    def show():
        hidden['now'] = False
        root.deiconify()
        root.lift()
        refresh()

    def hide():
        hidden['now'] = True
        root.withdraw()

    def quit_app():
        lines.put(('quit', None))

    try:
        import pystray
        menu = pystray.Menu(
            pystray.MenuItem(f'Open {APP_NAME}', lambda icon, item: lines.put(('show', None)), default=True),
            pystray.MenuItem('Sync now', lambda icon, item: sync_now()),
            pystray.MenuItem('Quit', lambda icon, item: quit_app()),
        )
        blocked = agent.blocked_version()
        tray['icon'] = pystray.Icon('ArthasForever', tray_image(), f'{APP_NAME} {APP_VERSION}' + (f' (Windows refused {blocked})' if blocked else ''), menu)
        tray['icon'].run_detached()
    except Exception as exc:  # no tray: the window just stays a window
        log(f'no tray icon ({exc}); closing the window quits.')
        tray['icon'] = None

    def on_close():
        if tray['icon'] and agent.cfg.get('closeToTray', True) is not False:
            hide()
        else:
            quit_app()
    root.protocol('WM_DELETE_WINDOW', on_close)
    root.bind('<Unmap>', lambda e: hide() if tray['icon'] and root.state() == 'iconic' else None)

    def pump():
        shown = False
        while True:
            try:
                item = lines.get_nowait()
            except queue.Empty:
                break
            if isinstance(item, tuple):
                kind, value = item
                if kind == 'status':
                    update_var.set(value)
                elif kind == 'chars':                            # JOURNEY-18: the characters to plan for
                    names = [f"{c['key']}  (level {c['level']})" for c in value]
                    path_pick.configure(values=names)
                    if names and not path_var.get():
                        path_var.set(names[0])
                    path_note.set('' if names else 'No character known yet: log in once with ForeverSquire on.')
                elif kind == 'path':
                    key, ans = value
                    if ans.get('error'):
                        path_note.set('Not planned: ' + str(ans['error']))
                    else:
                        path_note.set(f"Planned: {ans['steps']} steps. Type /reload in the game.")
                elif kind == 'zone':                             # JOURNEY-27: the zone page, in the browser
                    key, ans = value
                    if ans.get('error'):
                        path_note.set('No zone map: ' + str(ans['error']))
                    else:
                        path_note.set(f"Zone map: {ans['zone']}")
                        webbrowser.open(Path(ans['path']).as_uri())
                elif kind == 'checked':
                    refresh()
                elif kind == 'show':
                    show()
                elif kind == 'quit':
                    if tray['icon']:
                        try:
                            tray['icon'].visible = False   # take the icon down now, or Windows keeps a ghost of it
                            tray['icon'].stop()
                        except Exception:
                            pass
                    root.after(200, root.destroy)
                continue
            item = pretty_log_line(item)
            if item is None:
                continue
            text.configure(state='normal')
            text.insert('end', item + '\n')
            if int(text.index('end-1c').split('.')[0]) > LOG_LINES:
                text.delete('1.0', '2.0')
            text.see('end')
            text.configure(state='disabled')
            shown = True
        if shown and not hidden['now']:
            refresh()
        root.after(500, pump)

    def listen():
        while True:
            try:
                conn, _ = lock.accept()
                with conn:
                    if conn.recv(16).startswith(b'show'):
                        lines.put(('show', None))
            except OSError:
                return
    threading.Thread(target=listen, daemon=True).start()

    def loop():
        time.sleep(stagger(agent.cfg.get('contributor')))
        while True:
            if auto_var.get() and not updating['busy']:
                agent.run_pass()
            for _ in range(INTERVAL * 2):
                time.sleep(0.5)
    threading.Thread(target=loop, daemon=True).start()
    threading.Thread(target=agent.watch_install, daemon=True).start()

    log(f'{APP_NAME} {APP_VERSION} started. Data in {sync.home()}.')
    agent.auto_install_addon()
    refresh()
    pump()
    tick()
    if minimized and tray['icon']:
        hide()
    root.mainloop()
    try:
        lock.close()
    except OSError:
        pass
    flog('exiting')
    os._exit(0)   # nothing of ours may linger: the update helper is waiting for this process to be gone


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    if '--check' in argv:
        return check()
    if '--install' in argv:
        exe = frozen_exe()
        if not exe:
            print('--install needs the built .exe')
            return 2
        target = install_self(exe)
        print(f'installed {target}')
        return 0
    return gui(minimized='--minimized' in argv)


if __name__ == '__main__':
    sys.exit(main())
