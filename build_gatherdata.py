#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/GatherData.lua: every ore and herb spot of GatherMate2_Data's WoW: Forever set,
with his own GatherMate2 finds folded in, so the addon needs neither GatherMate2 nor its data addon (RULES.md FARM-42m;
11-24: "do we actually need the Gathermate2 addon if all we are using is the database? I'd like to get rid of it").

GatherMate2 (Kagaro, Xinhuan, Nevcairiel and others) and GatherMate2_Data (its Wowhead-fetched spots) are read as data:
the node names from GatherMate2's Constants.lua, the spots from GatherMate2_Data's Forever folder (the set its
Interface 16001 toc loads on Forever) and his finds from GatherMate2's saved file. A spot is GatherMate2's packed coord
(x * 10000 * 1000000 + y * 10000 * 100): written here as x, y in percent.

Run: python build_gatherdata.py [AddOns folder] [SavedVariables folder]
"""
import re
import shutil
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'GatherData.lua'
ADDONS = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns')
SAVED = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\WTF\Account\12345678#1\SavedVariables')
KINDS = {'mine': ('Mining', 'MiningData.lua', 'GatherMateData2MineDB', 'GatherMate2MineDB'),
         'herb': ('Herb Gathering', 'HerbalismData.lua', 'GatherMateData2HerbDB', 'GatherMate2HerbDB'),
         'treasure': ('Treasure', 'TreasureData.lua', 'GatherMateData2TreasureDB', 'GatherMate2TreasureDB')}
WORDS = {'mine': 'ore', 'herb': 'herb', 'treasure': 'treasure'}
# FARM-59 (12-06): the treasure set is what Find Treasure shows, less what is no chest: Noblegarden's eggs (a spring
# holiday's) and Un'Goro's Bloodpetal Sprouts (a quest's plant). The node kinds GatherMate2 itself has commented out of
# its names (Un'Goro Dirt Pile, Blood of Heroes) are left out without a warning.
SKIP = {'treasure': {'Brightly Colored Egg', 'Bloodpetal Sprout'}}


def table_block(src, start):
    """The text of the Lua table that opens at src[start] ('{'), its braces balanced (strings skipped)."""
    depth, i, n = 0, start, len(src)
    while i < n:
        c = src[i]
        if c == '"' or c == "'":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == '\\' else 1
            i = j
        elif c == '-' and src.startswith('--', i):
            j = src.find('\n', i)
            i = n if j < 0 else j
            continue
        elif c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0:
                return src[start:i + 1]
        i += 1
    raise ValueError('unbalanced table')


def commented_ids(gm):
    """The node ids GatherMate2's Constants.lua has commented out of its names (e.g. --["Un'Goro Dirt Pile"] = 511)."""
    src = (gm / 'Constants.lua').read_text(encoding='utf-8', errors='replace')
    k = src.find('local node_ids = {')
    if k < 0:
        return set()
    block = table_block(src, src.index('{', k))
    return {int(m.group(1)) for m in re.finditer(r'--\s*\["[^"]+"\]\s*=\s*(\d+)', block)}


def node_names(lua, gm):
    src = (gm / 'Constants.lua').read_text(encoding='utf-8', errors='replace')
    k = src.index('local node_ids = {')
    block = table_block(src, src.index('{', k))
    t = lua.execute('return ' + block)
    out = {}
    for kind, (gk, _, _, _) in KINDS.items():
        ids = {}
        sect = t[gk]
        for name in list(sect.keys()):
            v = sect[name]
            nid = v if isinstance(v, (int, float)) else v['id']
            ids[int(nid)] = name
            if not isinstance(v, (int, float)) and v['old_ids']:
                for oid in list(v['old_ids'].values()):
                    ids.setdefault(int(oid), name)
        out[kind] = ids
    return out


def load_db(lua, path, glob):
    if not path.exists():
        return {}
    lua.execute(f'{glob} = nil')
    lua.execute(path.read_text(encoding='utf-8', errors='replace'))
    db = lua.globals()[glob]
    out = {}
    if db is None:
        return out
    for m in list(db.keys()):
        if not isinstance(m, (int, float)):
            continue
        z = db[m]
        if z is None or not hasattr(z, 'keys'):
            continue
        out[int(m)] = {int(c): int(v) for c, v in ((c, z[c]) for c in list(z.keys())) if isinstance(v, (int, float))}
    return out


# 11-24 ("why is it ok to delete our datasource again?"): the files this script reads, kept in the project so
# GatherMate2 and its data addon can leave his AddOns folder and the spots can still be built again.
KEPT = ROOT / 'sources' / 'gathermate2'


# FARM-42n: the GatherMate2_Data version a build read: its toc's "## Version:" (the toc that loads the Forever folder)
# and the Forever set's generatedVersion, e.g. 'v2026-11-21 (578)'; None when it is not there.
def data_version(addons):
    d = Path(addons) / 'GatherMate2_Data'
    ver = None
    for toc in sorted(d.glob('*.toc')):
        text = toc.read_text(encoding='utf-8', errors='replace')
        m = re.search(r'^## Version:\s*(\S+)', text, re.M)
        if m and (ver is None or 'Forever\\' in text):
            ver = m.group(1)
    gen = d / 'Forever' / 'GatherMateData.lua'
    g = re.search(r'generatedVersion\s*=\s*"([^"]+)"', gen.read_text(encoding='utf-8', errors='replace')) if gen.exists() else None
    if not ver and not g:
        return None
    return f'{ver or "?"} ({g.group(1) if g else "?"})'


VERSION_LINE = '-- Source: GatherMate2_Data '


def built_version(out=None):
    out = Path(out or OUT)
    if not out.exists():
        return None
    for line in out.read_text(encoding='utf-8', errors='replace').splitlines()[:10]:
        if line.startswith(VERSION_LINE):
            return line[len(VERSION_LINE):].split(' -- ')[0].strip()
    return None


def names_folder(addons, kept=None):
    """Where GatherMate2's Constants.lua (the node names) is read from: the installed GatherMate2, else the kept copy.
    11-28: GatherMate2 itself was taken out (only GatherMate2_Data stays), and the refresh then skipped every new
    GatherMate2_Data in silence while the install said "unchanged"."""
    live = Path(addons) / 'GatherMate2'
    if (live / 'Constants.lua').exists():
        return live
    return Path(kept or KEPT) / 'AddOns' / 'GatherMate2'


def keep_copy(addons, saved, kept=None):
    """The files a build reads, copied into the project (sources/gathermate2) so a build never needs the game's."""
    kept = Path(kept or KEPT)
    addons, saved = Path(addons), Path(saved)
    (kept / 'AddOns' / 'GatherMate2').mkdir(parents=True, exist_ok=True)
    if (addons / 'GatherMate2' / 'Constants.lua').exists():          # else the kept one stands
        shutil.copy2(addons / 'GatherMate2' / 'Constants.lua', kept / 'AddOns' / 'GatherMate2' / 'Constants.lua')
    dest = kept / 'AddOns' / 'GatherMate2_Data'
    if dest.exists():
        shutil.rmtree(dest)
    dest.mkdir(parents=True)
    shutil.copytree(addons / 'GatherMate2_Data' / 'Forever', dest / 'Forever')
    for toc in (addons / 'GatherMate2_Data').glob('*.toc'):
        shutil.copy2(toc, dest / toc.name)
    if (saved / 'GatherMate2.lua').exists():
        (kept / 'SavedVariables').mkdir(parents=True, exist_ok=True)
        shutil.copy2(saved / 'GatherMate2.lua', kept / 'SavedVariables' / 'GatherMate2.lua')


def refresh(addons=None, saved=None, out=None, kept=None):
    """FARM-42n: rebuild GatherData.lua when the GatherMate2_Data on disk is another version than the one built from;
    the kept copy goes with it. Returns what it did, or None when nothing was to do."""
    addons, saved = Path(addons or ADDONS), Path(saved or SAVED)
    have = data_version(addons)
    if not have or not (names_folder(addons, kept) / 'Constants.lua').exists():
        return None
    was = built_version(out)
    if have == was:
        return None
    code = build(addons, saved, out, gm=names_folder(addons, kept))
    if code:
        return f'gathering spots not rebuilt (GatherMate2_Data {have})'
    keep_copy(addons, saved, kept)
    return f'gathering spots rebuilt: GatherMate2_Data {was or "unknown"} -> {have}'


def main(argv):
    addons = Path(argv[1]) if len(argv) > 1 else ADDONS
    saved = Path(argv[2]) if len(argv) > 2 else SAVED
    if len(argv) <= 1 and not (addons / 'GatherMate2' / 'Constants.lua').exists():
        addons, saved = KEPT / 'AddOns', KEPT / 'SavedVariables'
        print(f'GatherMate2 is not installed: building from the kept copy at {KEPT}')
    return build(addons, saved)


def build(addons, saved, out=None, gm=None):
    out = Path(out or OUT)
    addons, saved = Path(addons), Path(saved)
    gm, data = Path(gm) if gm else addons / 'GatherMate2', addons / 'GatherMate2_Data' / 'Forever'
    if not (gm / 'Constants.lua').exists() or not data.exists():
        print(f'GatherMate2 or its Forever data is not at {addons}')
        return 2
    lua = LuaRuntime(unpack_returned_tuples=True)
    names = node_names(lua, gm)
    off = commented_ids(gm)
    lines = ['-- GatherData: every ore, herb and treasure spot of GatherMate2_Data\'s WoW: Forever set (GatherMate2\'s Wowhead-fetched data,',
             '-- by Kagaro, Xinhuan, Nevcairiel and others), with his own GatherMate2 finds folded in, so neither addon is needed',
             '-- (RULES.md FARM-42m). Built by build_gatherdata.py; do not edit by hand, run the script again.',
             VERSION_LINE + (data_version(addons) or 'unknown') + ' -- rebuilt on install when it changes (FARM-42n)',
             '-- mine / herb / treasure [uiMapID] = {[node name] = {x1, y1, x2, y2, ...} (percent)}',
             'local _, NS = ...',
             'NS.GatherData = {']
    total, unknown = {}, {}
    for kind, (gk, fname, dglob, sglob) in KINDS.items():
        spots = {}
        for src, glob in ((data / fname, dglob), (saved / 'GatherMate2.lua', sglob)):
            for m, zone in load_db(lua, src, glob).items():
                for coord, nid in zone.items():
                    name = names[kind].get(nid)
                    if not name:
                        if nid not in off:
                            unknown[kind] = unknown.get(kind, 0) + 1
                        continue
                    if name in SKIP.get(kind, ()):
                        continue
                    x = (coord // 1000000) / 100
                    y = (coord % 1000000 // 100) / 100
                    spots.setdefault(m, {}).setdefault(name, set()).add((round(x, 2), round(y, 2)))
        lines.append(f'{kind} = {{')
        n = 0
        for m in sorted(spots):
            parts = []
            for name in sorted(spots[m]):
                pts = sorted(spots[m][name])
                n += len(pts)
                nums = ','.join(f'{x:g},{y:g}' for x, y in pts)
                parts.append(f'["{name}"]={{{nums}}}')
            lines.append(f'[{m}]={{' + ','.join(parts) + '},')
        lines.append('},')
        total[kind] = n
    lines.append('}')
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'{out.name}: ' + ', '.join(f'{total[k]} {WORDS[k]} spots' for k in KINDS) + f'; {out.stat().st_size // 1024} KB')
    if unknown:
        # 11-28: none on 11-28 (29,234 spots, all named). A node kind GatherMate2 added after our kept Constants.lua
        # has no name here: installing GatherMate2 (it may stay disabled) brings its names in at the next build.
        print(f'WARNING: {sum(unknown.values())} spots of node kinds the kept GatherMate2 names do not know were left out '
              f'({", ".join(f"{k} {n}" for k, n in unknown.items())}); install GatherMate2 (disabled is fine) and build again')
    return 0


if __name__ == '__main__':
    sys.exit(main(sys.argv))
