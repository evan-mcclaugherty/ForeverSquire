#!/usr/bin/env python3
"""JOURNEY-13: the flight network and the class teleports, from Shortest Path Forever's own data (its Data/Taxi.lua,
built from the game's TaxiNodes/TaxiPath with InFlight's measured flight times, and Data/Teleports.lua).

    python build_taxidata.py [AddOns folder]

Writes AddOns/ArthasForever2/Data/TaxiData.lua:

    NS.TaxiData = {
        nodes = {[2] = {0, -8832.77, 478.62, 'Stormwind, Elwynn', 'A'}, ...},   -- {continent, x, y, name, side}
        paths = {{2, 4, 78}, ...},                                              -- {from, to, seconds}: one hop
        teleports = {[3561] = {0, -9003.46, 870.03, 17031, 10}, ...},           -- {continent, x, y, rune, cast s}
    }

Positions are world yards as the game's C_Map.GetWorldPosFromMapPos gives them (Shortest Path's ns.WorldPoint is the same
call). Its first lines name the source ("-- Source: ShortestPathForever <version> (<fingerprint>)"), so data_sources.py
builds it again when Shortest Path changes; the files read are kept under sources/shortestpath.
"""
import hashlib
import re
import sys
from pathlib import Path

import lupa

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'TaxiData.lua'
ADDONS = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns')
KEPT = ROOT / 'sources' / 'shortestpath'
SIDES = {'Alliance': 'A', 'Horde': 'H'}


def folder_of(addons):
    return Path(addons) / 'ShortestPathForever'


def source_files(src):
    src = Path(src)
    return [src / 'ShortestPathForever.toc', src / 'Data' / 'Taxi.lua', src / 'Data' / 'Teleports.lua']


def source_stamp(src):
    """'ShortestPathForever <version> (<fingerprint of the data files>)', or None when it is not there."""
    files = source_files(src)
    if not all(f.exists() for f in files):
        return None
    m = re.search(r'^## Version:\s*(\S+)', files[0].read_text(encoding='utf-8', errors='replace'), re.M)
    h = hashlib.sha1()
    for f in files[1:]:
        h.update(f.read_bytes())
    return f'ShortestPathForever {m.group(1) if m else "?"} ({h.hexdigest()[:10]})'


def read(path):
    """Shortest Path's namespace after one of its data files ran."""
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    ns = L.eval('{}')
    chunk = L.eval('function(src) return assert((loadstring or load)(src, "data")) end')(path.read_text(encoding='utf-8'))
    chunk('ShortestPathForever', ns)
    return ns


def q(s):
    return "'" + str(s).replace('\\', '\\\\').replace("'", "\\'") + "'"


def build(src, out=None):
    """0 when written."""
    src = Path(src)
    stamp = source_stamp(src)
    if not stamp:
        print('Shortest Path Forever not found at', src)
        return 1
    taxi = read(src / 'Data' / 'Taxi.lua')
    tele = read(src / 'Data' / 'Teleports.lua')
    lines = [f'-- Source: {stamp} -- built by build_taxidata.py; do not edit (JOURNEY-13)',
             '-- The flight network (Data/Taxi.lua there: the game\'s TaxiNodes and TaxiPath, InFlight\'s measured',
             '-- flight times, MIT) and the class teleports (Data/Teleports.lua there).',
             'local _, NS = ...', 'NS.TaxiData = {', 'nodes = {']
    nodes = taxi['TaxiNodes']
    for nid in sorted(int(k) for k in nodes.keys()):
        n = nodes[nid]
        if n['class']:                                       # a druid's own flight masters: no one else's
            continue
        side = SIDES.get(n['faction'])
        lines.append(f'[{nid}] = {{{int(n["map"])}, {round(float(n["x"]), 1)}, {round(float(n["y"]), 1)}, {q(n["name"])}'
                     + (f", '{side}'" if side else '') + '},')
    lines.append('},')
    lines.append('paths = {')
    paths = taxi['TaxiPaths']
    for i in range(1, len(paths) + 1):
        pth = paths[i]
        a, b, secs = int(pth['from']), int(pth['to']), pth['seconds']
        if a in nodes and b in nodes and secs:
            lines.append(f'{{{a}, {b}, {int(round(float(secs)))}}},')
    lines.append('},')
    lines.append('teleports = {')
    tps = tele['Teleports']
    for i in range(1, len(tps) + 1):
        t = tps[i]
        to = t['to']
        if not to or t['bind']:
            continue
        rune = None
        for k in (t['reagents'] or {}).keys():
            rune = int(k)
        cast = int(round(float(t['cast'] or 10000) / 1000))
        lines.append(f'[{int(t["spell"])}] = {{{int(to["map"])}, {round(float(to["x"]), 1)}, {round(float(to["y"]), 1)}, '
                     f'{rune if rune else "false"}, {cast}}},')
    lines.append('},')
    lines.append('}')
    out = Path(out or OUT)
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print('wrote', out, f'({sum(1 for _ in nodes.keys())} flight points, {len(paths)} paths)')
    return 0


def main(argv):
    addons = Path(argv[1]) if len(argv) > 1 else ADDONS
    return build(folder_of(addons))


if __name__ == '__main__':
    sys.exit(main(sys.argv))
