"""ForeverSquire's data sources: each source addon on this PC is checked, and its data built again when it updates
(squire/spec/data-plugs.md; 11-28: "i want to make sure that we are getting the newest data everytime one of those
addons updates").

refresh() runs at every app pass (forever/squire_link.py, into the game's ForeverSquire/Data, once ForeverSquire is
installed), and by hand with `python squire/build_data.py` (into the project's AddOns/ForeverSquire/Data, the copy the
app carries to every PC).

The rules:
- The cheap look first: the source's version, and its files' sizes and times. Only when those move is the
  fingerprint taken.
- A source is built again only when its version is newer than the one the data was built from, or the same version
  with other files. An older copy on another PC never replaces newer data that came with the app.
- A source that is not on this PC leaves the data as it is.
- Every data file names its source in its first line: "-- Source: <name> <version> (<fingerprint>)".
- A data file something else replaced (an install putting the project's copy back) is looked at again at the next pass,
  not only when its source moves (DATA-20a, 12-14).
- The recipes' materials are the game's own where its hotfixes changed them (DATA-31, 12-14): the hotfix cache beside
  the AddOns folder wins over OneForAll's lists.
"""
import hashlib
import re
import struct
from pathlib import Path

from forever.sync import lua_exact

STAMP = '-- Source: '


def version_key(v):
    """'1.60.1.14' -> (1, 60, 1, 14); 'v2026-11-21' -> (2026, 11, 21)."""
    return tuple(int(x) for x in re.findall(r'\d+', str(v or '')))


class Source:
    name = '?'              # how the stamp names it
    addon = '?'             # its folder in AddOns
    out = '?'               # the data file it builds, in ForeverSquire/Data

    def folder(self, addons):
        f = Path(addons) / self.addon
        return f if f.is_dir() else None

    def files(self, folder):
        raise NotImplementedError

    def version(self, folder):
        for toc in sorted(Path(folder).glob('*.toc')):
            m = re.search(r'^## Version:\s*(\S+)', toc.read_text(encoding='utf-8', errors='replace'), re.M)
            if m:
                return m.group(1)
        return '?'

    def body(self, folder, stamp):
        """The data file after its stamp line."""
        raise NotImplementedError

    depends = ()            # data files this one is built from too (the dungeons read the quest data)

    def _depends(self, data_dir):
        return [list(read_stamp(Path(data_dir) / d) or ()) for d in self.depends] if data_dir else []

    # what the stamp is made of
    def quick(self, folder, data_dir=None):
        files = self.files(folder)
        return [self.version(folder), sum(f.stat().st_size for f in files),
                max((f.stat().st_mtime for f in files), default=0)] + self._depends(data_dir)

    def fingerprint(self, folder, data_dir=None):
        h = hashlib.sha1()
        for f in self.files(folder):
            h.update(f.relative_to(folder).as_posix().encode())
            h.update(f.read_bytes())
        for d in self._depends(data_dir):
            h.update(repr(d).encode())
        return h.hexdigest()[:12]

    def build(self, folder, stamp, data_dir):
        return self.body(folder, stamp)


def read_stamp(path):
    """(name, version, fingerprint) from a data file's first lines, or None."""
    try:
        with open(path, encoding='utf-8', errors='replace') as f:
            for n, line in enumerate(f):
                if n > 5:
                    break
                m = re.match(r'^-- Source: (.+?) (\S+) \(([0-9a-f]+)\)', line)
                if m:
                    return m.group(1), m.group(2), m.group(3)
    except OSError:
        pass
    return None


# ------------------------------------------------------------------------------------------------------ the sources
# DATA-31 (12-14): Forever's hotfixes change recipes' materials on the server (12-08: 217 recipes cut, most of the
# Merchant's Favor ones); the game keeps them in its hotfix cache, Cache/ADB/<locale>/DBCache.bin: "XFTH", its version
# and build, a 32-byte hash, then records, each "XFTH", region, push, unique id, table hash, record id, size, status
# (1 = in force), 3 bytes, and its data. SpellReagents' data: the spell, 8 items, 8 counts (16 bits), 24 bytes more.
SPELL_REAGENTS = 0xAB66C99F
SPELL_REAGENTS_SIZE = 76


def hotfix_cache(addons):
    """The game's hotfix cache beside this AddOns folder (English first), or None."""
    adb = Path(addons).parent.parent / 'Cache' / 'ADB'
    for f in [adb / 'enUS' / 'DBCache.bin', *sorted(adb.glob('*/DBCache.bin'))]:
        if f.is_file():
            return f
    return None


def hotfix_reagents(path):
    """{spell: ((item, count), ...)} from the hotfix cache's SpellReagents records in force, the newest push of each
    record; {} when there is no cache or it cannot be read. The game's file is only read."""
    try:
        b = Path(path).read_bytes() if path else b''
    except OSError:
        return {}
    if b[:4] != b'XFTH':
        return {}
    pos, rows = 12 + 32, {}
    while pos + 32 <= len(b) and b[pos:pos + 4] == b'XFTH':
        _, push, _, table, rid, size, status = struct.unpack_from('<iiIIIIB', b, pos + 4)
        data = b[pos + 32:pos + 32 + size]
        pos += 32 + size
        if table == SPELL_REAGENTS and len(data) == SPELL_REAGENTS_SIZE and (rid not in rows or push >= rows[rid][0]):
            rows[rid] = (push, status, data)
    out = {}
    for push, status, data in sorted(rows.values(), key=lambda r: r[0]):
        if status != 1:
            continue
        spell = struct.unpack_from('<i', data, 0)[0]
        items, counts = struct.unpack_from('<8i', data, 4), struct.unpack_from('<8h', data, 36)
        out[spell] = tuple((i, c) for i, c in zip(items, counts) if i > 0 and c > 0)
    return out


class OneForAllRecipes(Source):
    """Every recipe of every profession from OneForAll's Data/Professions (GPL-3): taken from the Forever client's own
    tables, checked daily against wowtbc.gg's Forever data. In place of the hand-saved SeeMeta pages (11-28: "1. yes")."""
    name = 'OneForAll'
    addon = 'OneForAll'
    out = 'RecipeData.lua'

    def files(self, folder):
        return sorted((Path(folder) / 'Data' / 'Professions').glob('*.lua'))

    # DATA-31: the hotfix cache moves at every login; only its materials records make the data new
    def quick(self, folder, data_dir=None):
        f = hotfix_cache(Path(folder).parent)
        st = f.stat() if f else None
        return super().quick(folder, data_dir) + ([st.st_size, st.st_mtime] if st else [])

    def fingerprint(self, folder, data_dir=None):
        hot = hotfix_reagents(hotfix_cache(Path(folder).parent))
        if not hot:
            return super().fingerprint(folder, data_dir)
        h = hashlib.sha1(super().fingerprint(folder, data_dir).encode())
        h.update(repr(sorted(hot.items())).encode())
        return h.hexdigest()[:12]

    def body(self, folder, stamp):
        from lupa.lua51 import LuaRuntime
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('FLT = {}')
        run = lua.eval('function(src, name) local f = assert(loadstring(src, name)); setfenv(f, {FLT = FLT}); f(nil, FLT) end')
        for f in self.files(folder):
            run(f.read_text(encoding='utf-8', errors='replace'), f.name)
        from forever.savedvars import _convert
        flt = _convert(lua.globals().FLT, lua.globals().type)
        data = {'stamp': stamp, 'profs': flt.get('PROFESSION_RECIPES') or {}, 'bossDrops': flt.get('RECIPE_BOSS_DROPS') or {}}
        n = sum(len(v) for v in data['profs'].values())
        fixed = self.hotfixed(data['profs'], hotfix_reagents(hotfix_cache(Path(folder).parent)))
        return ('-- Every recipe of every profession, from OneForAll\'s Data/Professions (GPL-3; the Forever client\'s own\n'
                f'-- tables). {n} recipes, {fixed} with the materials of the game\'s hotfixes (DATA-31). Built by\n'
                '-- forever/squire_sources.py; do not edit by hand.\n'
                'local _, FS = ...\n'
                'FS.RecipeData = ' + lua_exact(data) + '\n')


    @staticmethod
    def hotfixed(profs, hot):
        """DATA-31: each recipe the hotfixes changed takes the game's materials, in the game's order; returns how many
        changed."""
        if not hot:
            return 0
        names = {}
        for rows in profs.values():
            for r in rows:
                if r.get('i') and r.get('n'):
                    names.setdefault(r['i'], r['n'])
                for m in r.get('r') or ():
                    if len(m) > 2 and m[2]:
                        names[m[0]] = m[2]
        fixed = 0
        for rows in profs.values():
            for r in rows:
                mats = hot.get(r.get('s'))
                if mats is None:
                    continue
                now = [[i, c, names.get(i, '')] for i, c in mats]
                if sorted((m[0], m[1]) for m in r.get('r') or ()) != sorted(mats):
                    fixed += 1
                r['r'] = now
        return fixed


class OneForAllGearWeights(Source):
    """OneForAll's stat weights (Geared Forever's values, GPL-3): a profile per talent tree, raid at 60 and a curve below,
    and the Leveling curve for no talents. Read by the Gear weights plug as OneForAll's own GearValue.lua reads them."""
    name = 'OneForAll'
    addon = 'OneForAll'
    out = 'GearWeights.lua'

    def files(self, folder):
        f = Path(folder) / 'Data' / 'GearWeights.lua'
        return [f] if f.exists() else []

    def body(self, folder, stamp):
        from lupa.lua51 import LuaRuntime
        from forever.savedvars import _convert
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('FLT = {}')
        run = lua.eval('function(src) local f = assert(loadstring(src, "GearWeights")); setfenv(f, {FLT = FLT}); f(nil, FLT) end')
        run(self.files(folder)[0].read_text(encoding='utf-8', errors='replace'))
        flt = _convert(lua.globals().FLT, lua.globals().type)
        data = {'keys': flt.get('GEAR_STAT_KEYS') or {}, 'rating': flt.get('GEAR_RATING') or {},
                'weights': flt.get('GEAR_WEIGHTS') or {}}
        return ('-- Stat weights by class, talent tree and level, from OneForAll\'s Data/GearWeights.lua (Geared Forever 1.2 by\n'
                '-- fistedwaffles05, GPL-3). Built by forever/squire_sources.py; do not edit by hand.\n'
                'local _, FS = ...\n'
                'FS.GearWeights = ' + lua_exact(data) + '\n')


def copy_static(src_file, out, name, version):
    """A data file built once from a fixed source (VMaNGOS 1.12, pfQuest Classic) carried as it is, stamped. These never
    update, so the sources job does not look at them; `python squire/build_data.py` copies them. Returns True if written."""
    src_file, out = Path(src_file), Path(out)
    body = src_file.read_text(encoding='utf-8')
    fp = hashlib.sha1(body.encode('utf-8')).hexdigest()[:12]
    built = read_stamp(out)
    if built and built[2] == fp:
        return False
    stamp = f'{name} {version} ({fp})'
    text = (STAMP + stamp + ' -- a fixed source, carried as it is (squire/spec/data-plugs.md)\n' + body.rstrip('\n') +
            '\ndo local _, S = ...; S.dataStamps = S.dataStamps or {}; '
            f'S.dataStamps["{out.name}"] = {lua_exact(stamp)} end\n')
    out.write_text(text, encoding='utf-8')
    return True


class _Built(Source):
    """A source whose builder is one of the project's build_*.py (kept for ArthasForever2, now ForeverSquire's too): it is
    run with its output pointed into a scratch file, and that file is the data (its `local _, NS = ...` lines load the
    same into ForeverSquire). The builder's own "-- Source:" line stays under ours."""
    def run(self, folder, out, data_dir):
        raise NotImplementedError

    def build(self, folder, stamp, data_dir):
        import tempfile
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / self.out
            code = self.run(Path(folder), out, Path(data_dir))
            if code or not out.exists():
                raise RuntimeError(f'its builder stopped ({code})')
            return out.read_text(encoding='utf-8')


class _Pointing:
    """A module's paths pointed elsewhere for one build, and put back after."""
    def __init__(self, module, **attrs):
        self.module, self.attrs, self.old = module, attrs, {}

    def __enter__(self):
        for k, v in self.attrs.items():
            self.old[k] = getattr(self.module, k)
            setattr(self.module, k, v)

    def __exit__(self, *exc):
        for k, v in self.old.items():
            setattr(self.module, k, v)


class QuestieDB(_Built):
    """QuestieDB's Forever build (GPL-3): NPCs, quests, mobs, objects, items (build_questiedata.py)."""
    name, addon, out = 'QuestieDB', 'QuestieDB', 'QuestieData.lua'

    def folder(self, addons):
        f = Path(addons) / self.addon
        return f if any(f.glob('QuestieDB_*.toc')) else None

    def files(self, folder):
        import build_questiedata as Q
        return list(Q.source_files(folder))

    def version(self, folder):
        import build_questiedata as Q
        return Q.read_toc(Path(folder))[0].get('Version', '?')

    def fingerprint(self, folder, data_dir=None):
        # QUEST-20d (12-07): the spawn spots' shape (2% squares, 40 a map; was 4%, 8) built again on every PC, once
        import build_questiedata as Q
        h = hashlib.sha1(super().fingerprint(folder, data_dir).encode())
        h.update(f'spots {Q.SPOT_GRID} {Q.SPOTS_KEEP}'.encode())
        # DATA-32 (12-14): Skyborne's own quests kept (race bit 32): built again on every PC, once
        h.update(f'races {Q.ALLIANCE_RACES}'.encode())
        return h.hexdigest()[:12]

    def run(self, folder, out, data_dir):
        import build_questiedata as Q
        with _Pointing(Q, OUT=out):
            return Q.main(['build_questiedata.py', str(folder)])


class DungeonJournal(_Built):
    """Exehn's ForeverDungeonJournal: Forever's dungeons, their quests and chains; read with the quest data."""
    name, addon, out = 'ForeverDungeonJournal', 'ForeverDungeonJournal', 'DungeonData.lua'
    depends = ('QuestieData.lua',)

    def files(self, folder):
        import build_dungeondata as D
        return list(D.source_files(folder))

    # What the builder takes from the journal: one that takes more (DUNGEON-07, 12-17: each dungeon's lowest boss level)
    # builds the same journal again, on every PC, once.
    SHAPE = 'blo'

    def fingerprint(self, folder, data_dir=None):
        h = hashlib.sha1(super().fingerprint(folder, data_dir).encode())
        h.update(self.SHAPE.encode())
        return h.hexdigest()[:12]

    def run(self, folder, out, data_dir):
        import build_dungeondata as D
        with _Pointing(D, OUT=out, QUESTIE=data_dir / 'QuestieData.lua'):
            return D.main(['build_dungeondata.py', str(folder)])


class GatherMate2Data(_Built):
    """GatherMate2_Data's Forever spots (Wowhead-fetched); the node names from GatherMate2's Constants.lua, the kept copy
    when GatherMate2 itself is not installed (it need not be, 11-28)."""
    name, addon, out = 'GatherMate2_Data', 'GatherMate2_Data', 'GatherData.lua'
    # What the builder takes from the files: a builder that takes more (FARM-59, 12-06: the treasure spots) builds the
    # same GatherMate2_Data again, on every PC, once.
    SHAPE = 'mine,herb,treasure'

    def files(self, folder):
        return sorted(Path(folder).glob('*.toc')) + sorted((Path(folder) / 'Forever').glob('*.lua'))

    def fingerprint(self, folder, data_dir=None):
        h = hashlib.sha1(super().fingerprint(folder, data_dir).encode())
        h.update(self.SHAPE.encode())
        return h.hexdigest()[:12]

    def run(self, folder, out, data_dir):
        import build_gatherdata as G
        addons = Path(folder).parent
        game = addons.parent.parent
        finds = next((p.parent for p in sorted((game / 'WTF' / 'Account').glob('*/SavedVariables/GatherMate2.lua'))),
                     game / 'WTF' / 'none')
        return G.build(addons, finds, out, gm=G.names_folder(addons))


class WhatsTraining(_Built):
    """WhatsTraining's Forever class files: every class's lessons, level and cost (build_trainingdata.py)."""
    name, addon, out = 'WhatsTraining', 'WhatsTraining', 'TrainingData.lua'

    def files(self, folder):
        import build_trainingdata as T
        return [f for f in T.source_files(folder) if f.exists()]

    def run(self, folder, out, data_dir):
        import build_trainingdata as T
        return T.build(folder, out)


class ShortestPath(_Built):
    """Shortest Path Forever's flight network (the game's taxi nodes and paths, InFlight's times) and the teleports."""
    name, addon, out = 'ShortestPathForever', 'ShortestPathForever', 'TaxiData.lua'

    def files(self, folder):
        import build_taxidata as X
        return [f for f in X.source_files(folder) if f.exists()]

    def run(self, folder, out, data_dir):
        import build_taxidata as X
        return X.build(folder, out)


# In order: the dungeons are built after the quest data they read.
SOURCES = [OneForAllRecipes(), OneForAllGearWeights(), QuestieDB(), DungeonJournal(), GatherMate2Data(), WhatsTraining(),
           ShortestPath()]

# Fixed sources, carried as they are: (ArthasForever2's built file, ForeverSquire's name for it, the source's name)
STATIC = [('Items.lua', 'ItemList.lua', 'VMaNGOS'), ('FarmData.lua', 'FarmData.lua', 'pfQuest'),
          ('GuideData.lua', 'GuideData.lua', 'pfQuest+VMaNGOS')]


# ------------------------------------------------------------------------------------------------------ refreshing
def _seen(out):
    """A data file's size and time, to see it replaced (DATA-20a); None when it is not there."""
    try:
        st = Path(out).stat()
    except OSError:
        return None
    return [st.st_size, st.st_mtime]


def refresh(addons, data_dir, log=print, state=None, sources=None):
    """Build again what changed; returns the names built. `state` (a dict kept by the caller between passes) holds the
    cheap look of each source, so an unchanged source costs a few file stats."""
    state = state if state is not None else {}
    done = []
    data_dir = Path(data_dir)
    for src in (sources or SOURCES):
        folder = src.folder(addons)
        if folder is None or not src.files(folder):
            continue
        quick = src.quick(folder, data_dir)
        out = data_dir / src.out
        seen = [quick, _seen(out)]           # DATA-20a: a data file an install put back is looked at again
        if state.get(src.out) == seen and out.exists():
            continue
        have_version, have_fp = quick[0], src.fingerprint(folder, data_dir)
        built = read_stamp(out)
        if built:
            _, built_version, built_fp = built
            if built_fp == have_fp:
                state[src.out] = seen
                continue
            if version_key(built_version) > version_key(have_version):
                log(f'{src.name} {have_version} on this PC is older than the data ({built_version}): kept as it is')
                state[src.out] = seen
                continue
        stamp = f'{src.name} {have_version} ({have_fp})'
        try:
            text = STAMP + stamp + ' -- built again when it updates (squire/spec/data-plugs.md)\n' + src.build(folder, stamp, data_dir)
            # the stamp where the game reads it too: each plug says which data it answers from (Send debug)
            text = text.rstrip('\n') + ('\ndo local _, S = ...; S.dataStamps = S.dataStamps or {}; '
                                        f'S.dataStamps["{src.out}"] = {lua_exact(stamp)} end\n')
        except Exception as exc:
            log(f'{src.name} not built: {exc}')
            continue
        data_dir.mkdir(parents=True, exist_ok=True)
        tmp = out.with_suffix('.lua.new')
        tmp.write_text(text, encoding='utf-8')         # names like Krol'dok's curly quote: the game reads UTF-8
        tmp.replace(out)
        state[src.out] = [quick, _seen(out)]
        log(f'{src.out} built from {stamp}' + (f' (was {built[1]})' if built else ''))
        done.append(src.name)
    return done
