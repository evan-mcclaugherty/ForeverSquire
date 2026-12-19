#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/FarmLoops.lua: for each mob, beast and herb or ore node the farm picker can
offer (Data/FarmData.lua's units, sources and nodes, Data/SkinData.lua's beasts), a loop of up to 8 points through
where they stand in that zone, in walking order, so Shortest Path Forever can walk him round them while he farms
(RULES.md ROUTE-09; The player, 11-18: "Yes, after the basics" to "a loop through the spawns ... instead of one point in
the middle of the area").

Where they stand: pfQuest's Classic database (MIT License, Copyright (c) 2017-2021 Eric Mauser (Shagu); its data
comes from VMaNGOS), the same spawns FarmData.lua takes its middles from. The loop keeps the spawns around the
middle (within LOOP_REACH map percent, else the nearest LOOP_NEAREST), groups them into up to LOOP_POINTS places
(k-means, seeded far apart), and orders those as a walk (nearest next, from the one nearest the middle).

Also every herb and ore node's own spawn spots there (nodes["name|zone"]), close ones merged, for the farm circuit
that walks through the nodes themselves (RULES.md FARM-33; The player, 11-18: "is it possible for you to calculate a route with
many waypoints that takes me through the nodes not to them"); in the game GatherMate2's Forever spots join them.

Run: python build_farmloops.py <pfQuest db folder>
"""
import datetime
import math
import statistics
import sys
from pathlib import Path

import build_farmdata as F

ROOT = Path(__file__).resolve().parent
DATA = ROOT / 'AddOns' / 'ArthasForever2' / 'Data'
OUT = DATA / 'FarmLoops.lua'
LOOP_POINTS = 8          # at most this many stops a loop (ours)
LOOP_MIN = 4             # fewer spawns than this: the one spot is enough
LOOP_REACH = 12.0        # map percent from the middle: the spawns of one farming area (ours)
LOOP_NEAREST = 24        # else the nearest this many spawns
SPOT_MERGE = 0.3         # map percent: node spawns closer than this are one spot (ours)


def lua_tables():
    """FarmData.lua and SkinData.lua as Python data, read in a Lua sandbox."""
    from lupa.lua51 import LuaRuntime
    lua = LuaRuntime(register_eval=False, register_builtins=False, unpack_returned_tuples=True)
    lua.execute('python = nil; os = nil; io = nil; require = nil; dofile = nil; loadfile = nil; package = nil; debug = nil')
    ns = lua.eval('{}')
    run = lua.eval('function(src, ns) local f = assert(loadstring(src)); f("ArthasForever2", ns) end')
    for name in ('FarmData.lua', 'SkinData.lua'):
        run((DATA / name).read_text(encoding='utf-8'), ns)
    return ns['FarmData'], ns['SkinData']


def wanted(farm, skin):
    """{(name, zone name), ...}: everything a farm pick can name, with the zone it names."""
    zones = {int(k): v[1] for k, v in farm['zones'].items()}
    out = set()
    for _, u in farm['units'].items():
        z = zones.get(int(u[4]))
        if z:
            out.add((u[1], z))
    for _, rows in farm['sources'].items():
        for _, r in rows.items():
            z = zones.get(int(r[5]))
            if z and r[1] in ('m', 'h', 'n', 'o'):
                out.add((r[2], z))
    for _, n in farm['nodes'].items():
        spots = n[4]
        for i in range(1, len(spots) + 1, 4):
            z = zones.get(int(spots[i]))
            if z:
                out.add((n[1], z))
    for _, rows in (skin or {}).items():
        for _, r in rows.items():
            z = zones.get(int(r[4]))
            if z:
                out.add((r[1], z))
    return out, zones


def spawns(db, zones):
    """{(name, zone name): [(x, y), ...]}: every unit's and object's spawns in the open zones, by name."""
    by = {}
    for uid, u in db['units'].items():
        name = db['unitNames'].get(uid)
        if not name:
            continue
        for zid, cs in F.coords_by_zone(u.get('coords')).items():
            if zid in zones:
                by.setdefault((name, zones[zid]), []).extend((c[0], c[1]) for c in cs)
    for oid, o in db['objects'].items():
        name = db['objectNames'].get(oid)
        if not name:
            continue
        for zid, cs in F.coords_by_zone(o.get('coords')).items():
            if zid in zones:
                by.setdefault((name, zones[zid]), []).extend((c[0], c[1]) for c in cs)
    return by


def dist(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def loop_of(points):
    """Up to LOOP_POINTS places through the spawns around their middle, as a walk; None for too few."""
    if len(points) < LOOP_MIN:
        return None
    mid = (statistics.median(p[0] for p in points), statistics.median(p[1] for p in points))
    near = [p for p in points if dist(p, mid) <= LOOP_REACH]
    if len(near) < LOOP_MIN:
        near = sorted(points, key=lambda p: dist(p, mid))[:LOOP_NEAREST]
    k = max(3, min(LOOP_POINTS, round(len(near) / 3)))
    k = min(k, len(near))
    # seeds far apart: the spawn nearest the middle, then each time the one farthest from the seeds so far
    seeds = [min(near, key=lambda p: dist(p, mid))]
    while len(seeds) < k:
        seeds.append(max(near, key=lambda p: min(dist(p, s) for s in seeds)))
    cents = list(seeds)
    for _ in range(12):
        groups = [[] for _ in cents]
        for p in near:
            groups[min(range(len(cents)), key=lambda i: dist(p, cents[i]))].append(p)
        new = [(sum(p[0] for p in g) / len(g), sum(p[1] for p in g) / len(g)) if g else cents[i] for i, g in enumerate(groups)]
        if new == cents:
            break
        cents = new
    # a walk: from the place nearest the middle, the nearest next each time
    left = list(cents)
    walk = [min(left, key=lambda c: dist(c, mid))]
    left.remove(walk[0])
    while left:
        nxt = min(left, key=lambda c: dist(c, walk[-1]))
        walk.append(nxt)
        left.remove(nxt)
    return [(round(x, 1), round(y, 1)) for x, y in walk]


def lua_str(s):
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'


def merged(points):
    """The spawns with close ones merged (SPOT_MERGE), in a stable order."""
    out = []
    for p in sorted(points):
        if not any(dist(p, q) < SPOT_MERGE for q in out):
            out.append(p)
    return [(round(x, 1), round(y, 1)) for x, y in out]


def node_names(farm):
    return {n[1] for _, n in farm['nodes'].items()}


def build(folder):
    farm, skin = lua_tables()
    want, zones = wanted(farm, skin)
    db = F.load_pfdb(folder)
    by = spawns(db, zones)
    loops = {}
    for key in sorted(want):
        pts = by.get(key)
        loop = pts and loop_of(pts)
        if loop:
            loops[key] = loop
    names = node_names(farm)
    nodes = {key: merged(pts) for key, pts in by.items() if key[0] in names and pts}
    print(f'{len(want)} names a pick can give; {len(loops)} loops; {len(nodes)} node spot lists, '
          f'{sum(len(v) for v in nodes.values())} spots')
    return loops, nodes


def write(built):
    loops, nodes = built
    today = datetime.date.today().isoformat()
    lines = [
        '-- FarmLoops: for each mob, beast and herb or ore node a farm pick can name, up to 8 points through where they',
        '-- stand in that zone, in walking order (ROUTE-09). Built by build_farmloops.py on ' + today + '; do not edit by',
        '-- hand, run the script again.',
        '-- loops["name|zone"] = {x1, y1, x2, y2, ...} (map percent of the zone)',
        '-- nodes["name|zone"] = {x1, y1, ...}: every spawn spot of a herb or ore node there, close ones merged (FARM-33)',
        F.LICENSE,
        'local _, NS = ...',
        'NS.FarmLoops = {',
        f"    built = '{today}', source = 'pfQuest Classic (VMaNGOS)',",
        '    loops = {',
    ]
    for (name, zone), loop in sorted(loops.items()):
        nums = ', '.join('%g, %g' % p for p in loop)
        lines.append(f'        [{lua_str(name + "|" + zone)}] = {{{nums}}},')
    lines.append('    },')
    lines.append('    nodes = {')
    for (name, zone), pts in sorted(nodes.items()):
        nums = ', '.join('%g, %g' % p for p in pts)
        lines.append(f'        [{lua_str(name + "|" + zone)}] = {{{nums}}},')
    lines.append('    },')
    lines.append('}')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'wrote {OUT} ({OUT.stat().st_size // 1024} KB)')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    write(build(sys.argv[1]))
