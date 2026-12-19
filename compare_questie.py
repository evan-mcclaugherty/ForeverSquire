#!/usr/bin/env python3
"""QUEST-05a: where QuestieDB (its WoW: Forever build) is better than the addon's older data, compared before it is
swapped (the player, 11-23: "if what we are using is old or questionable replace it with Queste"; 11-24: "4. yes").

    python compare_questie.py mailboxes        # QuestieDB's mailboxes against Data/GuideData.lua's (pfQuest/VMaNGOS)
    python compare_questie.py farm             # the farm list's mobs against QuestieDB's spawns (Data/FarmData.lua)
    python compare_questie.py drops            # the farm list's drop lists (which mobs drop an item) against QuestieDB's

Each prints, map by map, what matches, what only one side has and what moved, and the verdict; `--write` writes
QuestieDB's where the verdict says so (Data/QuestieMail.lua for the mailboxes).
"""
import math
import re
import sys
from pathlib import Path

from lupa.lua51 import LuaRuntime

import build_questiedata as BQ

ROOT = Path(__file__).resolve().parent
ADDON = ROOT / 'AddOns' / 'ArthasForever2'
SAME = 1.5          # percent of a map: two spots this close are the same box (ours)

MAILBOXES = BQ.MAILBOXES


def ours_mailboxes():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute('NS = {}')
    lua.execute(f'assert(loadfile("{(ADDON / "Data" / "GuideData.lua").as_posix()}"))("ArthasForever2", NS)')
    rows = lua.eval('''function()
        local out = {}
        local G = NS.GuideData
        for _, m in ipairs(G.places.mailbox or {}) do
            local z = G.zones[m[1]]
            out[#out + 1] = {z and z[2] or 0, m[2], m[3], m[4], z and z[1] or '?'}
        end
        return out
    end''')()
    out = []
    for i in range(1, len(rows) + 1):
        r = rows[i]
        out.append({'map': int(r[1] or 0), 'x': float(r[2]), 'y': float(r[3]), 'side': r[4], 'zone': r[5]})
    return out


def questie_mailboxes(folder):
    lua, _ = BQ.load(folder)
    rows = lua.execute(MAILBOXES)
    out = []
    for i in range(1, len(rows) + 1):
        r = rows[i]
        out.append({'obj': int(r[1]), 'map': int(r[2]), 'x': round(float(r[3]), 2), 'y': round(float(r[4]), 2)})
    return out


def compare(ours, theirs):
    by_map = {}
    for o in ours:
        by_map.setdefault(o['map'], {'ours': [], 'qdb': []})['ours'].append(o)
    for q in theirs:
        by_map.setdefault(q['map'], {'ours': [], 'qdb': []})['qdb'].append(q)
    report = []
    for m, d in sorted(by_map.items()):
        used = set()
        matched, moved, only_q = 0, [], []
        for q in d['qdb']:
            best, bd = None, None
            for i, o in enumerate(d['ours']):
                if i in used:
                    continue
                dist = math.hypot(o['x'] - q['x'], o['y'] - q['y'])
                if bd is None or dist < bd:
                    best, bd = i, dist
            if best is not None and bd <= SAME:
                used.add(best)
                matched += 1
            else:
                only_q.append(q)
        only_o = [o for i, o in enumerate(d['ours']) if i not in used]
        report.append({'map': m, 'ours': len(d['ours']), 'qdb': len(d['qdb']), 'matched': matched, 'only_q': only_q,
                       'only_o': only_o, 'zone': (d['ours'][0]['zone'] if d['ours'] else '')})
    return report


FARM = r'''
local ids = ...
local N = NpcDB
local out = {}
for _, id in ipairs(ids) do
    local sp = N.spawns(id)
    local pts = {}
    for z, list in pairs(type(sp) == 'table' and sp or {}) do
        for _, p in ipairs(type(list) == 'table' and list or {}) do
            if p[1] and p[1] >= 0 then pts[#pts + 1] = z .. ':' .. p[1] .. ':' .. p[2] end
        end
    end
    out[#out + 1] = {id, N.name(id) or '', N.minLevel(id) or 0, N.maxLevel(id) or 0, table.concat(pts, ',')}
end
return out
'''


def ours_farm():
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute('NS = {}')
    lua.execute(f'assert(loadfile("{(ADDON / "Data" / "FarmData.lua").as_posix()}"))("ArthasForever2", NS)')
    rows = lua.eval('''function()
        local out = {}
        local F = NS.FarmData
        for id, u in pairs(F.units or {}) do out[#out + 1] = {id, u[1], u[2], u[3], u[4], u[5], u[6], u[7]} end
        return out
    end''')()
    out = {}
    for i in range(1, len(rows) + 1):
        r = rows[i]
        out[int(r[1])] = {'name': r[2], 'min': int(r[3] or 0), 'max': int(r[4] or 0), 'zone': int(r[5] or 0),
                          'spawns': int(r[6] or 0), 'x': float(r[7] or 0), 'y': float(r[8] or 0)}
    return out


def farm(folder):
    ours = ours_farm()
    lua, _ = BQ.load(folder)
    ids = lua.table(*sorted(ours))
    rows = lua.execute(FARM, ids)
    missing, renamed, levels, nozone, moved, same = [], [], [], [], [], 0
    qdb = {}
    for i in range(1, len(rows) + 1):
        r = rows[i]
        nid, name, lo, hi, pts = int(r[1]), (r[2] or b'').decode() if isinstance(r[2], bytes) else (r[2] or ''), int(r[3] or 0), int(r[4] or 0), r[5]
        pts = pts.decode() if isinstance(pts, bytes) else (pts or '')
        o = ours[nid]
        if not name:
            missing.append(nid)
            continue
        if name != o['name']:
            renamed.append((nid, o['name'], name))
        if (lo, hi) != (o['min'], o['max']) and lo:
            levels.append((nid, o['name'], (o['min'], o['max']), (lo, hi)))
        here = []
        byzone = {}
        for p in pts.split(',') if pts else []:
            z, x, y = p.split(':')
            byzone.setdefault(int(z), []).append((float(x), float(y)))
            if int(z) == o['zone']:
                here.append((float(x), float(y)))
        qdb[nid] = {'lo': lo, 'hi': hi, 'byzone': byzone}
        if not here:
            nozone.append((nid, o['name'], o['zone']))
            continue
        d = min(math.hypot(x - o['x'], y - o['y']) for x, y in here)
        if d <= 3.0:
            same += 1
        else:
            moved.append((nid, o['name'], round(d, 1)))
    print(f'Farm mobs: ours {len(ours)}; the same spot in QuestieDB {same}; moved more than 3% {len(moved)}; '
          f'not in that zone in QuestieDB {len(nozone)}; not in QuestieDB {len(missing)}; renamed {len(renamed)}; '
          f'other levels {len(levels)}')
    for label, lst in (('moved', moved), ('not in that zone', nozone), ('renamed', renamed), ('levels', levels)):
        print(f'  {label} (first 12): {lst[:12]}')
    return {'same': same, 'moved': moved, 'nozone': nozone, 'missing': missing, 'renamed': renamed, 'levels': levels,
            'qdb': qdb, 'ours': ours}


FARM_FILE = ADDON / 'Data' / 'FarmData.lua'
UNIT_LINE = re.compile(r'^(\s*)\[(\d+)\] = \{("(?:[^"\\]|\\.)*"), (-?\d+), (-?\d+), (\d+), (\d+), (-?[\d.]+), (-?[\d.]+), '
                       r'(\d+), (\{.*\})\},$')
SOURCE_M = re.compile(r'\{"m", ("(?:[^"\\]|\\.)*"), (-?\d+), (-?\d+), (\d+), (-?[\d.]+), (-?[\d.]+), ([\d.]+), (\d+), (\d)\}')


def fmt(v):
    return f'{v:g}'


def densest(pts, radius=5.0):
    """The middle of the densest camp: the spawn with the most others within `radius` percent, those spawns' median."""
    import statistics
    best = max(pts, key=lambda p: sum(1 for q in pts if math.hypot(p[0] - q[0], p[1] - q[1]) <= radius))
    near = [q for q in pts if math.hypot(best[0] - q[0], best[1] - q[1]) <= radius]
    return round(statistics.median(q[0] for q in near), 1), round(statistics.median(q[1] for q in near), 1)


def farm_write(res):
    """QUEST-05c: QuestieDB's zone, spot, spawns and levels for each mob that differs; pfQuest's drop chances stay."""
    import statistics
    text = FARM_FILE.read_text(encoding='utf-8')
    lines = text.split('\n')
    zs = next(i for i, l in enumerate(lines) if l.strip() == 'zones = {')
    allowed = set()
    for l in lines[zs + 1:]:
        if l.strip().startswith('}'):
            break
        m = re.match(r'\s*\[(\d+)\]', l)
        if m:
            allowed.add(int(m.group(1)))
    changed, by_name = 0, {}
    for i, l in enumerate(lines):
        m = UNIT_LINE.match(l)
        if not m:
            continue
        nid = int(m.group(2))
        q = res['qdb'].get(nid)
        if not q:
            continue
        zone0 = int(m.group(6))
        zone, spawns, x, y = zone0, int(m.group(7)), float(m.group(8)), float(m.group(9))
        lo, hi = int(m.group(4)), int(m.group(5))
        pts = q['byzone'].get(zone)
        if not pts:
            cands = [(len(v), z) for z, v in q['byzone'].items() if z in allowed]
            if cands:
                zone = max(cands)[1]
                pts = q['byzone'][zone]
        new = (lo, hi, zone0, spawns, x, y)
        # only where they differ: the old spot more than 3% from every QuestieDB spawn there, or another zone
        if pts and (zone != zone0 or min(math.hypot(px - x, py - y) for px, py in pts) > 3.0):
            nx, ny = densest(pts)
            new = (lo, hi, zone, len(pts), nx, ny)
        if q['lo'] and (q['lo'], q['hi']) != (lo, hi):
            new = (q['lo'], q['hi']) + new[2:]
        if new != (lo, hi, zone0, spawns, x, y):
            lines[i] = (f'{m.group(1)}[{nid}] = {{{m.group(3)}, {new[0]}, {new[1]}, {new[2]}, {new[3]}, {fmt(new[4])}, '
                        f'{fmt(new[5])}, {m.group(10)}, {m.group(11)}}},')
            changed += 1
            by_name[(m.group(3), zone0)] = new
    src_changed = 0

    def fix(mm):
        nonlocal src_changed
        new = by_name.get((mm.group(1), int(mm.group(4))))
        if not new:
            return mm.group(0)
        src_changed += 1
        return (f'{{"m", {mm.group(1)}, {new[0]}, {new[1]}, {new[2]}, {fmt(new[4])}, {fmt(new[5])}, {mm.group(7)}, '
                f'{new[3]}, {mm.group(9)}}}')
    lines = [SOURCE_M.sub(fix, l) for l in lines]
    if not any(l.startswith('-- QUEST-05c') for l in lines):
        lines.insert(2, "-- QUEST-05c: mob zones, spots, spawn counts and levels from QuestieDB (Forever's build) where they "
                        "differed (compare_questie.py farm --write).")
    FARM_FILE.write_text('\n'.join(lines), encoding='utf-8')
    print(f'wrote {FARM_FILE.name}: {changed} mobs from QuestieDB, {src_changed} reagent sources with them')


DROPS = r'''
local items = ...
local I = ItemDB
local out = {}
for i = 1, #items do
  local it = items[i]
  local nd = I.npcDrops(it)
  local s = {}
  if type(nd) == 'table' then for _, m in ipairs(nd) do s[#s + 1] = tostring(m) end end
  out[#out + 1] = {it, I.name(it) or '', table.concat(s, ',')}
end
return out
'''


def ours_drops():
    """The farm list's drop lists: {item: {npc: chance}} and the mobs' names."""
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute('NS = {}')
    lua.execute(f'assert(loadfile("{FARM_FILE.as_posix()}"))("ArthasForever2", NS)')
    rows = lua.eval('''function()
        local out = {}
        for id, u in pairs(NS.FarmData.units or {}) do
            local d = u[9] or {}
            for k = 1, #d - 1, 2 do out[#out + 1] = {id, d[k], d[k + 1], u[1]} end
        end
        return out
    end''')()
    drops, names = {}, {}
    for i in range(1, len(rows) + 1):
        r = rows[i]
        npc, item, chance = int(r[1]), int(r[2]), float(r[3] or 0)
        drops.setdefault(item, {})[npc] = chance
        names[npc] = r[4]
    return drops, names


def drops(folder):
    ours, names = ours_drops()
    lua, _ = BQ.load(folder)
    rows = lua.execute(DROPS, lua.table(*sorted(ours)))
    same, more, fewer, none, diff = 0, [], [], [], []
    qdb = {}
    for i in range(1, len(rows) + 1):
        r = rows[i]
        item = int(r[1])
        txt = r[3].decode() if isinstance(r[3], bytes) else (r[3] or '')
        q = {int(x) for x in txt.split(',') if x}
        qdb[item] = q
        o = set(ours[item])
        if not q:
            none.append(item)
        elif q == o:
            same += 1
        else:
            if q - o:
                more.append((item, sorted(q - o)[:6], len(q - o)))
            if o - q:
                fewer.append((item, sorted(o - q)[:6], len(o - q)))
            diff.append(item)
    print(f'Drop lists: {len(ours)} items in the farm list; QuestieDB the same mobs {same}; QuestieDB has more mobs '
          f'{len(more)}; QuestieDB lacks mobs ours have {len(fewer)}; QuestieDB knows no dropper {len(none)}')
    print(f'  more (first 12): {more[:12]}')
    print(f'  fewer (first 12): {fewer[:12]}')
    print(f'  no dropper in QuestieDB (first 20): {none[:20]}')
    return {'same': same, 'more': more, 'fewer': fewer, 'none': none, 'qdb': qdb, 'ours': ours, 'names': names}


def main(argv):
    what = argv[1] if len(argv) > 1 else 'mailboxes'
    folder = BQ.DEFAULT
    if what == 'mailboxes':
        ours, theirs = ours_mailboxes(), questie_mailboxes(folder)
        rep = compare(ours, theirs)
        tm = sum(r['matched'] for r in rep)
        print(f'Mailboxes: ours {len(ours)}, QuestieDB {len(theirs)}, the same spot {tm}')
        for r in rep:
            if r['only_q'] or r['only_o']:
                print(f"  map {r['map']} {r['zone']}: ours {r['ours']}, QuestieDB {r['qdb']}, same {r['matched']}; "
                      f"QuestieDB only {[(q['x'], q['y']) for q in r['only_q']]}; ours only {[(o['x'], o['y']) for o in r['only_o']]}")
        return 0
    if what == 'drops':
        drops(folder)
        return 0
    if what == 'farm':
        res = farm(folder)
        if '--write' in argv:
            farm_write(res)
        return 0
    print('unknown:', what)
    return 2


if __name__ == '__main__':
    sys.exit(main(sys.argv))
