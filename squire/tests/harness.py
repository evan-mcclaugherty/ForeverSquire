"""ForeverSquire's test harness: the addon's files in a Lua 5.1 with a fake game (fakegame.lua). Each test builds its own
runtime in a few milliseconds. Every file but Game.lua is loaded with no WoW in reach."""
import re
import unittest
from pathlib import Path

try:
    from lupa.lua51 import LuaRuntime
except ImportError:                       # pragma: no cover
    LuaRuntime = None

ROOT = Path(__file__).resolve().parents[2]
ADDON = ROOT / 'AddOns' / 'ForeverSquire'
TOC = ADDON / 'ForeverSquire.toc'
FAKE = Path(__file__).with_name('fakegame.lua')
# The only files that touch the game: the adapter, Foundation/Game*.lua (each new adapter file is one of them by name).
FULL = {f'Foundation/{p.name}' for p in (ADDON / 'Foundation').glob('Game*.lua')}
# FIGHT-04d: Supplies wants the best healing potion he can use on every house visit; a house test about something else
# keeps that want out of the house's checks.
NO_POTION_BUYS = ("for m in NS.each() do if m.name == 'Supplies' then "
                  "m.answers.houseBuys = function() return {} end end end")


def toc_files(addon=None):
    toc = (Path(addon) / 'ForeverSquire.toc') if addon else TOC
    out = []
    for line in toc.read_text(encoding='utf-8').splitlines():
        line = line.strip()
        if line and not line.startswith('#'):
            out.append(line.replace('\\', '/'))
    return out


def foundation_files(addon=None):
    """The toc's files without the data plugs and their data: what every test loads. A plug's test adds its own
    (Squire(plugs=[...])), so a change runs only the tests of what it touches, in seconds (his testing goal, 11-28)."""
    return [f for f in toc_files(addon)
            if not f.startswith('Plugs/') and not f.startswith('UI/')
            and not (f.startswith('Data/') and f not in ('Data/FromApp.lua', 'Data/Import.lua'))]


def toc_field(name, addon=None):
    toc = (Path(addon) / 'ForeverSquire.toc') if addon else TOC
    m = re.search(r'^## ' + re.escape(name) + r':\s*(.+)$', toc.read_text(encoding='utf-8'), re.M)
    return m.group(1).strip() if m else None


def py(v):
    """A Lua value as Python: tables with keys 1..n become lists, other tables dicts."""
    if v is None or isinstance(v, (bool, int, float, str)):
        return v
    if type(v).__name__ == '_LuaTable':
        keys = list(v.keys())
        if not keys:
            return []                         # an empty table reads as an empty list
        if all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [py(v[k]) for k in sorted(keys)]
        return {k: py(v[k]) for k in keys}
    return v


class Squire:
    # MODE-01 (11-29): a new character starts on the switch's side (Leveling); the tests written for the board start it
    # in Free play, as every character started before the switch. start=None: on the switch.
    # addon: another copy of ForeverSquire to load (the desk game's: the one the game has installed, OTHER-31)
    def __init__(self, files=None, saved=None, before=None, plugs=(), ui=False, start='No Mode', addon=None):
        self.start = start
        addon = Path(addon) if addon else ADDON
        if files is None:
            files = foundation_files(addon)
            if ui:                                # a UI is a layer above: loaded only by the tests that are about it
                files += [f for f in toc_files(addon) if f.startswith('UI/')]
            for p in plugs:                       # a plug with the data it reads
                data = f'Data/{p}.lua'
                if data in toc_files(addon):
                    files.append(data)
                files.append(f'Plugs/{p}.lua')
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(FAKE.read_text(encoding='utf-8'))
        # every other fake beside the game's (fakehouse.lua, fakecraft.lua, ...), in name order, after it
        for extra in sorted(FAKE.parent.glob('fake*.lua')):
            if extra.name != FAKE.name:
                self.lua.execute(extra.read_text(encoding='utf-8'))
        self.fake = self.lua.globals().fake
        self.fake.meta.Version = toc_field('Version', addon)
        self.lua.execute('NS = {}')
        if saved is not None:
            self.lua.execute('ForeverSquireDB = ' + saved)
        if before:
            self.lua.execute(before)
        for rel in files:
            kind = 'full' if rel in FULL else 'restricted'
            self.lua.globals().fake.load((addon / rel).as_posix(), kind, rel)

    def module(self, src, name='test module'):
        """A module file of the test's own, loaded like the addon's: no WoW in reach."""
        self.lua.globals().fake.loadString(src, 'restricted', name)

    def run(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def pyev(self, expr):
        return py(self.lua.eval(expr))

    def fire(self, event, *args):
        self.fake.fire(event, *args)

    def frame(self, n=1, dt=1 / 60):
        for _ in range(n):
            self.fake.frame(dt)

    def advance(self, seconds, dt=0.1):
        self.fake.advance(seconds, dt)

    def login(self):
        if self.start:
            # in the saved file before the load, as a character that picked it would carry it: every module reads it
            # from its first look (Class kit, Leveling's journey ask)
            self.lua.execute("local key = NS.game and NS.game.me and NS.game.me(); if key then "
                             "ForeverSquireDB = ForeverSquireDB or {}; local db = ForeverSquireDB; db.modules = db.modules or {}; "
                             "local d = db.modules.Director or {v = 1, account = {}, chars = {}}; db.modules.Director = d; "
                             "d.chars = d.chars or {}; d.chars[key] = d.chars[key] or {}; "
                             f"if d.chars[key].mode == nil then d.chars[key].mode = '{self.start}' end end")
        self.fire('ADDON_LOADED', 'ForeverSquire')
        if self.start:                      # a key the load files under another realm's name: seeded now
            self.lua.execute("local d = NS.director; local s = d and d.charSaved and d:charSaved(); "
                             f"if s and s.mode == nil then s.mode = '{self.start}' end")
        self.fire('PLAYER_LOGIN')
        self.fire('PLAYER_ENTERING_WORLD', True, False)

    def logout(self):
        """A reload or logout: PLAYER_LOGOUT, then the saved file as the game would write it."""
        self.fire('PLAYER_LOGOUT')
        return self.lua.eval('fake.serialize(ForeverSquireDB)')

    def said(self):
        """Every module announcement the recorder kept: [(name, args), ...]."""
        out = []
        for e in py(self.lua.eval('NS.recorder.dump().entries')) or []:
            if e['k'] == 'said':
                args = e.get('a') or {}
                n = args.get('n', 0) if isinstance(args, dict) else len(args)
                vals = [args.get(i) if isinstance(args, dict) else args[i - 1] for i in range(1, n + 1)]
                out.append((e['e'], vals))
        return out


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class SquireCase(unittest.TestCase):
    def make(self, **kw):
        return Squire(**kw)

    @staticmethod
    def no_app_question(s):
        """MODE-01 (11-29): a character starts on the switch's Leveling side, whose journey asks the app at login (the
        Sync row); a test of something else takes that question back."""
        s.run('NS.link:saved().requests = {}; NS.link.refresh()')
        s.frame()

    def free_play(self, s):
        """MODE-02: the board's tests start in Free play (once a new character's start), with no app question."""
        s.run("NS.bus.publish('Companion.mode', 'No Mode')")
        self.no_app_question(s)
