#!/usr/bin/env python3
"""Builds FarmData.lua, the drop table the farm spots start from: AddOns/ArthasForever2/Data/FarmData.lua
(FARM-02) (the player,
2026-11-11: "isn't there webpages that track location of mobs and zones that drop these items?...
as we track and collect data we can either verify, match it, correct it").

From pfQuest's Classic (vanilla) database (MIT License, Copyright (c) 2017-2021 Eric Mauser (Shagu);
its data comes from VMaNGOS): every mob in the open zones that drops, at 2% or more, an item this
market's auction house has listed in the last two weeks, with its level, its zone, how many spawn
there, the middle of where they stand and the respawn; and the herb and ore nodes with the skill each
needs and what they give. Elites and rares, dungeons and cities are left out. Skinning yields and
fishing waters are not in the source: the addon's own records cover those.

Run: python build_farmdata.py <pfQuest db folder>   (the folder holding items.lua, units.lua, enUS/...)
The pfQuest files are read as data in a Lua sandbox that sees nothing but the table they fill.
"""
import base64
import datetime
import json
import statistics
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent
# ArthasForever2's copy (Data/FarmData.lua); the old addon's is gone (OTHER-02c, 11-20).
OUT2 = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'FarmData.lua'
OUTS = (OUT2,)
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
MIN_CHANCE = 2.0          # a drop under 2% a kill is luck, not a farm
MIN_SPAWNS = 2
# The open zones of Classic (AreaTable ids) and their names as the client gives them.
OUTDOOR = {
    1: 'Dun Morogh', 3: 'Badlands', 4: 'Blasted Lands', 8: 'Swamp of Sorrows', 10: 'Duskwood', 11: 'Wetlands',
    12: 'Elwynn Forest', 28: 'Western Plaguelands', 33: 'Stranglethorn Vale', 36: 'Alterac Mountains',
    38: 'Loch Modan', 40: 'Westfall', 41: 'Deadwind Pass', 44: 'Redridge Mountains', 45: 'Arathi Highlands',
    46: 'Burning Steppes', 47: 'The Hinterlands', 51: 'Searing Gorge', 85: 'Tirisfal Glades', 130: 'Silverpine Forest',
    139: 'Eastern Plaguelands', 267: 'Hillsbrad Foothills', 14: 'Durotar', 15: 'Dustwallow Marsh', 16: 'Azshara',
    17: 'The Barrens', 141: 'Teldrassil', 148: 'Darkshore', 215: 'Mulgore', 331: 'Ashenvale', 357: 'Feralas',
    361: 'Felwood', 400: 'Thousand Needles', 405: 'Desolace', 406: 'Stonetalon Mountains', 440: 'Tanaris',
    490: "Un'Goro Crater", 493: 'Moonglade', 618: 'Winterspring', 1377: 'Silithus',
}
# Where each dungeon is entered (area id: name, the zone outside, x, y), the meeting stones' places
# checked against pfQuest's. A source inside points there (the player, 2026-11-11: "don't we know where
# deviate scale is located since we added that data?").
DUNGEONS = {
    2437: ('Ragefire Chasm', 'Orgrimmar', 51.4, 48.7), 718: ('Wailing Caverns', 'The Barrens', 46.0, 36.4),
    1581: ('The Deadmines', 'Westfall', 42.5, 71.7), 209: ('Shadowfang Keep', 'Silverpine Forest', 44.8, 67.8),
    719: ('Blackfathom Deeps', 'Ashenvale', 14.5, 14.2), 717: ('The Stockade', 'Stormwind City', 40.5, 55.9),
    721: ('Gnomeregan', 'Dun Morogh', 24.3, 40.4), 491: ('Razorfen Kraul', 'The Barrens', 42.3, 89.9),
    722: ('Razorfen Downs', 'The Barrens', 49.0, 93.9), 796: ('Scarlet Monastery', 'Tirisfal Glades', 82.6, 33.8),
    1337: ('Uldaman', 'Badlands', 42.4, 18.6), 1176: ("Zul'Farrak", 'Tanaris', 38.7, 20.0),
    2100: ('Maraudon', 'Desolace', 29.1, 62.5), 1477: ('Sunken Temple', 'Swamp of Sorrows', 69.1, 54.7),
    1584: ('Blackrock Depths', 'Searing Gorge', 34.8, 85.3), 1583: ('Blackrock Spire', 'Burning Steppes', 29.4, 38.1),
    2557: ('Dire Maul', 'Feralas', 58.5, 44.1), 2057: ('Scholomance', 'Western Plaguelands', 69.4, 73.2),
    2017: ('Stratholme', 'Eastern Plaguelands', 30.9, 16.6),
}
# The best places an item comes from, for To do's "where": the best few of EVERY zone it drops in. The
# best 16 of the world left a drop as common as Linen Cloth in six zones, and To do sent Tidwell across the
# world for what the mobs around him dropped (the player, 2026-11-13: "if i'm in a zone maybe it should just
# send me to the mobs here in the zone i'm in already for linen").
SOURCES_KEEP = 400
SOURCES_PER_ZONE = 2
LICENSE = """-- Drop data: pfQuest's Classic database (data from VMaNGOS), used under its MIT License:
--   MIT License. Copyright (c) 2017-2021 Eric Mauser (Shagu)
--   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and
--   associated documentation files (the "Software"), to deal in the Software without restriction,
--   including without limitation the rights to use, copy, modify, merge, publish, distribute,
--   sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is
--   furnished to do so, subject to the following conditions: The above copyright notice and this
--   permission notice shall be included in all copies or substantial portions of the Software.
--   THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT
--   NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
--   NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM,
--   DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT
--   OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."""


# Forever's client draws two maps in another frame than pfQuest's vanilla one (the player, 11-16: "i'm right next to
# my class trainer and its says its 291 yards away"). Fitted from the places his characters captured beside
# the NPCs themselves (11-16 saved file: 80 Stormwind NPCs, worst 0.4 off after the fit; 19 in Redridge,
# worst 0.35; walking vendors left out); every other map he has visited matches within 0.2.
# pfQuest zone id -> (ax, bx, ay, by): forever x = ax * x + bx, y = ay * y + by (percent).
FOREVER_FRAME = {
    1519: (0.7721, 19.785, 0.7721, 24.565),     # Stormwind City (uiMap 1453)
    44: (1.0040, -5.213, 1.0004, 0.070),        # Redridge Mountains (uiMap 1433)
}


def forever_frame(db):
    """Moves every pfQuest position on the maps Forever frames differently (FOREVER_FRAME), in place."""
    moved = 0
    for kind in ('units', 'objects'):
        for rec in db[kind].values():
            coords = rec.get('coords') if isinstance(rec, dict) else None
            for c in (coords or {}).values():
                if isinstance(c, dict):
                    zone, x, y, kx, ky = c.get(3), c.get(1), c.get(2), 1, 2
                elif isinstance(c, list) and len(c) >= 3:
                    zone, x, y, kx, ky = c[2], c[0], c[1], 0, 1
                else:
                    continue
                f = FOREVER_FRAME.get(zone)
                if f and x is not None and y is not None and x >= 0:
                    c[kx] = round(f[0] * x + f[1], 2)
                    c[ky] = round(f[2] * y + f[3], 2)
                    moved += 1
    return moved


def load_pfdb(folder):
    """pfQuest's tables as Python dicts, each file run as data in a sandbox, with Forever's map frames
    (FOREVER_FRAME) applied."""
    from lupa.lua51 import LuaRuntime
    lua = LuaRuntime(register_eval=False, register_builtins=False, unpack_returned_tuples=True)
    lua.execute('python = nil; os = nil; io = nil; require = nil; dofile = nil; loadfile = nil; package = nil; debug = nil')
    env = lua.eval('{pfDB = {items = {}, units = {}, objects = {}, zones = {}, refloot = {}, meta = {}}}')
    run = lua.eval("""function(src, env)
        local f, err = loadstring(src)
        if not f then error(err) end
        setfenv(f, env)
        f()
    end""")
    for name in ('items.lua', 'units.lua', 'objects.lua', 'meta.lua', 'enUS/units.lua', 'enUS/objects.lua', 'enUS/zones.lua'):
        run((Path(folder) / name).read_text(encoding='utf-8'), env)

    def py(t):
        if hasattr(t, 'items'):
            return {k: py(v) for k, v in t.items()}
        return t
    db = env['pfDB']
    out = {
        'items': py(db['items']['data']), 'units': py(db['units']['data']), 'objects': py(db['objects']['data']),
        'meta': py(db['meta']), 'unitNames': py(db['units']['enUS']), 'objectNames': py(db['objects']['enUS']),
        'zoneNames': py(db['zones']['enUS']),
    }
    forever_frame(out)
    return out


def listed_items():
    """Item ids this market's house listed in the last 14 days (the server's daily table, read only)."""
    sys.path.insert(0, str(ROOT))
    import build_app
    q = (
        "import sqlite3, json\n"
        "c = sqlite3.connect('file:/var/lib/arthas/forever/forever.sqlite3?mode=ro', uri=True)\n"
        f"mk = {MARKET!r}\n"
        "last = c.execute('select max(day) from daily where market=?', (mk,)).fetchone()[0]\n"
        "rows = c.execute(\"select distinct item from daily where market=? and day>=? and p5_med>0 and item not like '%:%'\", (mk, last - 14)).fetchall()\n"
        "print(json.dumps([r[0] for r in rows]))\n"
    )
    b = base64.b64encode(q.encode()).decode()
    out = build_app.ssh(build_app.publish_config(), f'echo {b} | base64 -d | sudo -u arthas python3 -')
    return {int(x) for x in json.loads(out) if str(x).isdigit()}


def levels(s):
    parts = [int(p) for p in str(s).split('-') if p.strip().isdigit()]
    return (min(parts), max(parts)) if parts else (None, None)


def coords_by_zone(coords):
    by = {}
    for c in (coords or {}).values():
        c = [c[i] for i in sorted(c)] if isinstance(c, dict) else c
        if len(c) >= 3 and c[2] in OUTDOOR and c[0] is not None and c[0] >= 0:
            by.setdefault(c[2], []).append(c)
    return by


def build(folder):
    db = load_pfdb(folder)
    sellable = listed_items()
    print(f'{len(sellable)} items listed at the house in the last two weeks')
    for zid, name in OUTDOOR.items():
        if db['zoneNames'].get(zid) != name:
            print(f'  zone {zid}: pfQuest calls it {db["zoneNames"].get(zid)!r}, expected {name!r}')
    units, zone_levels = {}, {}
    for uid, u in db['units'].items():
        lo, hi = levels(u.get('lvl'))
        if lo is None or u.get('rnk'):
            continue
        by = coords_by_zone(u.get('coords'))
        for zid, cs in by.items():
            zone_levels.setdefault(zid, []).extend([hi] * len(cs))
        if not by:
            continue
        zid, cs = max(by.items(), key=lambda kv: len(kv[1]))
        if len(cs) < MIN_SPAWNS:
            continue
        units[uid] = {'name': db['unitNames'].get(uid), 'lo': lo, 'hi': hi, 'zone': zid, 'spawns': len(cs),
                      'x': round(statistics.median(c[0] for c in cs), 1), 'y': round(statistics.median(c[1] for c in cs), 1),
                      'respawn': int(statistics.median(c[3] for c in cs if len(c) > 3) if any(len(c) > 3 for c in cs) else 300), 'drops': []}
    nodes = {}
    for kind, key in (('herb', 'herbs'), ('mine', 'mines')):
        for neg, skill in db['meta'].get(key, {}).items():
            oid = -int(neg)
            o = db['objects'].get(oid)
            by = coords_by_zone(o.get('coords') if o else None)
            if not by:
                continue
            spots = []
            for zid, cs in sorted(by.items(), key=lambda kv: -len(kv[1])):
                spots += [zid, len(cs), round(statistics.median(c[0] for c in cs), 1), round(statistics.median(c[1] for c in cs), 1)]
            nodes[oid] = {'name': db['objectNames'].get(oid), 'kind': kind, 'skill': int(skill), 'spots': spots, 'drops': []}
    for iid, it in db['items'].items():
        if iid not in sellable:
            continue
        for uid, chance in (it.get('U') or {}).items():
            if uid in units and (chance or 0) >= MIN_CHANCE:
                units[uid]['drops'] += [iid, round(chance, 1)]
        for oid, chance in (it.get('O') or {}).items():
            if oid in nodes and (chance or 0) > 0:
                nodes[oid]['drops'] += [iid, round(chance, 1)]
    units = {k: v for k, v in units.items() if v['drops'] and v['name']}
    nodes = {k: v for k, v in nodes.items() if v['drops'] and v['name']}
    zones = {}
    for zid, name in OUTDOOR.items():
        lv = sorted(zone_levels.get(zid, []))
        if lv:
            zones[zid] = [name, lv[0], lv[int(len(lv) * 0.8) - 1 if len(lv) > 1 else 0]]
    return zones, units, nodes, sources_for(db)


def reagents():
    """Every item a recipe of the catalogue takes (Catalog.lua's r={{item, qty}, ...})."""
    import re
    text = (ROOT / 'data' / 'Catalog.lua').read_text(encoding='utf-8')         # forever/recipes.py writes it
    out = set()
    for block in re.findall(r'r=\{((?:\{\d+,\s*\d+\},?\s*)+)\}', text):
        out.update(int(i) for i, _ in re.findall(r'\{(\d+),\s*(\d+)\}', block))
    return out


def sources_for(db):
    """Where each reagent comes from: {item: [[kind, name, lo, hi, zone, x, y, chance, spawns, elite], ...]},
    the best SOURCES_KEEP by chance and spawns. Mobs (elites too, said so; no rares or bosses) and
    objects in the open zones and in the dungeons (DUNGEONS: the entrance stands for the spot)."""
    for zid, (name, _, _, _) in DUNGEONS.items():
        if db['zoneNames'].get(zid) != name:
            print(f'  dungeon {zid}: pfQuest calls it {db["zoneNames"].get(zid)!r}, expected {name!r}')
    herb = {-int(k) for k in db['meta'].get('herbs', {})}
    mine = {-int(k) for k in db['meta'].get('mines', {})}
    places = set(OUTDOOR) | set(DUNGEONS)

    def where(coords):
        by = {}
        for c in (coords or {}).values():
            c = [c[i] for i in sorted(c)] if isinstance(c, dict) else c
            if len(c) >= 3 and c[2] in places and c[0] is not None and c[0] >= 0:
                by.setdefault(c[2], []).append(c)
        if not by:
            return None
        zid, cs = max(by.items(), key=lambda kv: len(kv[1]))
        return zid, len(cs), round(statistics.median(c[0] for c in cs), 1), round(statistics.median(c[1] for c in cs), 1)

    out = {}
    for iid in sorted(reagents()):
        it = db['items'].get(iid)
        if not it:
            continue
        cands = []
        for uid, chance in (it.get('U') or {}).items():
            u = db['units'].get(uid) or {}
            rank = int(u.get('rnk') or 0)       # pfQuest keeps it as text: '1' elite, '2' rare elite, '3' boss, '4' rare
            lo, hi = levels(u.get('lvl'))
            name = db['unitNames'].get(uid)
            w = where(u.get('coords'))
            if not (w and name and lo is not None) or rank not in (0, 1) or (chance or 0) < 1:
                continue
            zid, n, x, y = w
            score = chance * min(n, 20) * (0.5 if rank == 1 else 1) * (0.5 if zid in DUNGEONS else 1)
            cands.append((score, ['m', name, lo, hi, zid, x, y, round(chance, 1), n, 1 if rank == 1 else 0]))
        for oid, chance in (it.get('O') or {}).items():
            o = db['objects'].get(oid) or {}
            name = db['objectNames'].get(oid)
            w = where(o.get('coords'))
            if not (w and name) or (chance or 0) <= 0:
                continue
            zid, n, x, y = w
            if n < 2:
                continue
            kind = 'h' if oid in herb else ('n' if oid in mine else 'o')
            cands.append((chance * min(n, 20), [kind, name, 0, 0, zid, x, y, round(chance, 1), n, 0]))
        if cands:
            # The best few of every zone, so a low zone's place is not crowded out by a high one's.
            cands.sort(key=lambda c: -c[0])
            per, keep = {}, []
            for c in cands:
                zid = c[1][4]
                if per.get(zid, 0) < SOURCES_PER_ZONE:
                    per[zid] = per.get(zid, 0) + 1
                    keep.append(c[1])
                if len(keep) >= SOURCES_KEEP:
                    break
            out[iid] = keep
    print(f'{len(out)} reagents with a source')
    return out


def lua_str(s):
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'


def write(zones, units, nodes, sources):
    def nums(xs):
        return ', '.join(('%g' % x) if isinstance(x, float) else str(x) for x in xs)
    lines = [
        '-- FarmData: what the Farm page starts from, before the addon has seen a place itself. Built by',
        f'-- build_farmdata.py on {datetime.date.today().isoformat()}; do not edit by hand, run the script again.',
        '-- zones: [area id] = {name, lowest mob level, top mob level (80th percentile)}',
        '-- units: [npc id] = {name, min level, max level, zone, spawns there, x, y (percent), respawn seconds, {item, chance %, ...}}',
        '-- nodes: [object id] = {name, "herb"|"mine", skill, {zone, count, x, y, ...}, {item, chance %, ...}}',
        '-- sources: [item] = {{"m" mob | "h" herb | "n" ore | "o" object, name, min level, max level, zone, x, y, chance %, spawns, elite 1/0}, ...}',
        '-- dungeons: [area id] = {name, the zone outside, x, y of the entrance}',
        LICENSE,
        'local ADDON, NS = ...',
        'NS.FarmData = {',
        f"    built = '{datetime.date.today().isoformat()}', source = 'pfQuest Classic (VMaNGOS)',",
        '    zones = {',
    ]
    for zid in sorted(zones):
        z = zones[zid]
        lines.append(f'        [{zid}] = {{{lua_str(z[0])}, {z[1]}, {z[2]}}},')
    lines.append('    },')
    lines.append('    units = {')
    for uid in sorted(units):
        u = units[uid]
        lines.append(f"        [{uid}] = {{{lua_str(u['name'])}, {u['lo']}, {u['hi']}, {u['zone']}, {u['spawns']}, {u['x']:g}, {u['y']:g}, {u['respawn']}, {{{nums(u['drops'])}}}}},")
    lines.append('    },')
    lines.append('    nodes = {')
    for oid in sorted(nodes):
        n = nodes[oid]
        lines.append(f"        [{oid}] = {{{lua_str(n['name'])}, '{n['kind']}', {n['skill']}, {{{nums(n['spots'])}}}, {{{nums(n['drops'])}}}}},")
    lines.append('    },')
    lines.append('    dungeons = {')
    for zid in sorted(DUNGEONS):
        name, outside, x, y = DUNGEONS[zid]
        lines.append(f'        [{zid}] = {{{lua_str(name)}, {lua_str(outside)}, {x:g}, {y:g}}},')
    lines.append('    },')
    lines.append('    sources = {')
    for iid in sorted(sources):
        rows = []
        for s in sources[iid]:
            rows.append('{' + ', '.join([lua_str(s[0]), lua_str(s[1])] + [('%g' % v) if isinstance(v, float) else str(v) for v in s[2:]]) + '}')
        lines.append(f'        [{iid}] = {{{", ".join(rows)}}},')
    lines.append('    },')
    lines.append('}')
    text = '\n'.join(lines) + '\n'
    for out in OUTS:
        out.parent.mkdir(parents=True, exist_ok=True)
        out.write_text(text, encoding='utf-8', newline='\n')
        print(f'wrote {out} ({out.stat().st_size // 1024} KB): {len(zones)} zones, {len(units)} mobs, {len(nodes)} nodes')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    write(*build(sys.argv[1]))
