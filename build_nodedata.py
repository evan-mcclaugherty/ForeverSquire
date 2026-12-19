#!/usr/bin/env python3
"""Builds AddOns/ArthasForever2/Data/NodeData.lua: where each gathering node is, by zone, with the skill
it needs, and each zone's level band, so a gather ask never points past the character's zones
(RULES.md PROF-04a; The player, 2026-11-16: "asking for a resource lets say in a lvl 40 zone when you are
only 30 makes no sense"). Also the fishing skill each zone's water needs (PROF-04b, SKILL-08) and his
lockpicking places by skill (SKILL-11).

The zone bands are his roadmap of 11-16 (quoted in ROADMAP below); the zones it leaves out take
their Classic bands (warcraft.wiki.gg). Where the nodes stand and what they give:
- herbs and ore: pfQuest's Classic database (MIT License, Copyright (c) 2017-2021 Eric Mauser (Shagu);
  its data comes from VMaNGOS): the node objects with the skill each needs (meta herbs and mines),
  their spawns by zone, and what each gives (items' O chances);
- skinning: VMaNGOS's world database (creature_template.skinning_loot_id, skinning_loot_template and
  reference_loot_template, patch 1.12) for what each beast's skin gives, and pfQuest for where they
  stand; the skill a beast needs is Classic's: 1 to level 10, then (level - 10) x 10 to 20, then
  level x 5;
- fishing: VMaNGOS's skill_fishing_base_level (a zone's water lands every catch at its base + 95).
Forever's own zones (Zephras Isle, Riverglades) are in no database: they get his band and no nodes.

Run: python build_nodedata.py <pfQuest db folder> <VMaNGOS world_full_*.sql>
The pfQuest files are read as data in a Lua sandbox that sees nothing but the table they fill.
"""
import datetime
import re
import statistics
import sys
from pathlib import Path

import build_farmdata as F
import vmangos_sql as V

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'NodeData.lua'
PATCH = 10               # 1.12

# His roadmap (11-16): character levels, the zones for them. "Riverglades (35-45)" is his own band.
ROADMAP = [
    (1, 12, ['Elwynn Forest', 'Durotar', 'Dun Morogh', 'Tirisfal Glades', 'Teldrassil', 'Mulgore', 'Zephras Isle']),
    (12, 20, ['Westfall', 'Loch Modan', 'Darkshore', 'The Barrens', 'Silverpine Forest']),
    (20, 30, ['Redridge Mountains', 'Duskwood', 'Wetlands', 'Hillsbrad Foothills', 'Ashenvale', 'Stonetalon Mountains']),
    (30, 40, ['Thousand Needles', 'Stranglethorn Vale', 'Desolace', 'Arathi Highlands']),
    (35, 45, ['Riverglades']),
    (40, 50, ['Tanaris', 'Feralas', 'The Hinterlands', 'Searing Gorge']),
    (50, 60, ["Un'Goro Crater", 'Felwood', 'Western Plaguelands', 'Eastern Plaguelands', 'Burning Steppes', 'Winterspring']),
]
# The zones his roadmap leaves out: Classic's bands (warcraft.wiki.gg, "Zones by level (Classic)").
CLASSIC = {
    'Alterac Mountains': (30, 40), 'Badlands': (35, 45), 'Swamp of Sorrows': (35, 45), 'Dustwallow Marsh': (35, 45),
    'Blasted Lands': (45, 55), 'Azshara': (45, 55), 'Deadwind Pass': (55, 60), 'Silithus': (55, 60), 'Moonglade': (55, 60),
}
# Each faction's home zones: never named to the other side (FARM-09's rule, kept for gathering too).
HOME = {
    'A': ['Elwynn Forest', 'Dun Morogh', 'Teldrassil', 'Westfall', 'Loch Modan', 'Darkshore'],
    'H': ['Durotar', 'Mulgore', 'Tirisfal Glades', 'The Barrens', 'Silverpine Forest'],
}
KALIMDOR = {'Durotar', 'Mulgore', 'The Barrens', 'Teldrassil', 'Darkshore', 'Ashenvale', 'Stonetalon Mountains',
            'Thousand Needles', 'Desolace', 'Dustwallow Marsh', 'Feralas', 'Tanaris', 'Azshara', 'Felwood',
            "Un'Goro Crater", 'Moonglade', 'Winterspring', 'Silithus'}
FOREVER = {'Zephras Isle', 'Riverglades'}     # Forever's own zones: continent unknown
MIN_ITEM = 10.0          # % a node visit: a gem at 2% a vein is luck, not an ask
MIN_SKIN = 10.0          # % a skin
MIN_SPAWNS = 3           # a node kind with fewer spawns in a zone is not worth naming
# His lockpicking places by skill (SKILL-11, 11-16): {from, to, side ('A', 'H' or None for both), place,
# spots}. SKILL-11a (11-18: "why didn't it tell me where to go or at what level i can go?"): each spot is
# (name, zone, the client's map id, pfQuest's object ids for its boxes, level or None); its x, y are the
# median of those boxes' spawns in that zone, its level the zone's band; the practice boxes from 16 (Pick Lock's level:
# they are there for new rogues, under Redridge's 20-30), Blackrock Depths from Classic's 52 (both ours).
LOCKPICKING = [
    (1, 100, 'A', "Alther's Mill practice lockboxes, NE Redridge Mountains",
     [("Alther's Mill", 'Redridge Mountains', 1433, (178244, 178245, 178246), 16)]),
    (1, 100, 'H', "Buccaneer's Strongboxes on the pirate ship SE of Ratchet, The Barrens",
     [('the pirate ship SE of Ratchet', 'The Barrens', 1413, (123330, 123331, 123332, 123333), 16)]),
    # 11-18, asked ("Yes, Lake Everstill first"): the same Waterlogged Footlockers (179487) as Zoram Strand's, in Redridge
    (100, 150, None, 'Waterlogged Footlockers in Lake Everstill, Redridge Mountains, at Zoram Strand, Ashenvale, or Durnholde Keep, Hillsbrad Foothills',
     [('Lake Everstill', 'Redridge Mountains', 1433, (179487,), None),
      ('Zoram Strand', 'Ashenvale', 1440, (179487, 179489), None),
      ('Durnholde Keep', 'Hillsbrad Foothills', 1424, (179486, 179488), None)]),
    (150, 175, None, 'Battered Footlockers upstairs in Angor Fortress, Badlands',
     [('Angor Fortress', 'Badlands', 1418, (179490,), None)]),
    (175, 200, None, 'Dented Footlockers downstairs in Angor Fortress, Badlands',
     [('Angor Fortress', 'Badlands', 1418, (179492,), None)]),
    # 11-20 (his notes, verified): the Slag Pit's upper Dented Footlockers keep giving skill to 275 on Forever
    (200, 250, None, 'The Slag Pit, Searing Gorge: footlockers (the upper Dented ones to 275 on Forever), and Sturdy '
     'Junkboxes from Dark Iron pickpockets',
     [('the Slag Pit', 'Searing Gorge', 1427, (179494, 179496), None)]),
    # 11-20 (his notes): Blackrock Depths' door reset, safest and fastest, else Tyr's Hand's Scarlet Footlockers (179498)
    (250, 300, None, "Blackrock Depths: the Shadowforge Gate and the next two Garrison doors with Pick Lock cast on them "
     "(right-clicking uses the Shadowforge Key: no skill), then step outside and reset (up to 5 an hour), all the way to "
     "300; or Tyr's Hand, Eastern Plaguelands: Scarlet Footlockers (250, to 300), and Heavy Junkboxes from its Scarlets' "
     "pockets",
     [('Blackrock Depths', 'Blackrock Depths', None, (), 52),
      ("Tyr's Hand", 'Eastern Plaguelands', 1423, (179498,), None)]),
]


def lock_spots(db):
    """Each LOCKPICKING row's spots with x, y: the median of its boxes' spawns in its zone."""
    out = []
    for lo, hi, side, place, spots in LOCKPICKING:
        rows = []
        for name, zone, mapid, objs, level in spots:
            pts = []
            for oid in objs:
                o = db['objects'].get(oid)
                for zid, cs in F.coords_by_zone(o.get('coords') if o else None).items():
                    if F.OUTDOOR.get(zid) == zone:
                        pts += [(c[0], c[1]) for c in cs]
            if objs and not pts:
                raise SystemExit(f'lockpicking: no spawns of {objs} in {zone}')
            x = round(statistics.median(p[0] for p in pts), 1) if pts else None
            y = round(statistics.median(p[1] for p in pts), 1) if pts else None
            rows.append((name, zone, mapid, x, y, level))
        out.append((lo, hi, side, place, rows))
    return out


def skin_skill(level):
    """The Skinning a beast of this level needs (Classic)."""
    level = int(level or 1)
    if level <= 10:
        return 1
    if level <= 20:
        return (level - 10) * 10
    return level * 5


def load_pf(folder):
    """pfQuest's tables (build_farmdata's reader) plus the item names."""
    db = F.load_pfdb(folder)
    from lupa.lua51 import LuaRuntime
    lua = LuaRuntime(register_eval=False, register_builtins=False, unpack_returned_tuples=True)
    lua.execute('python = nil; os = nil; io = nil; require = nil; dofile = nil; loadfile = nil; package = nil; debug = nil')
    env = lua.eval('{pfDB = {items = {}}}')
    run = lua.eval("""function(src, env)
        local f, err = loadstring(src)
        if not f then error(err) end
        setfenv(f, env)
        f()
    end""")
    run((Path(folder) / 'enUS' / 'items.lua').read_text(encoding='utf-8'), env)
    db['itemNames'] = {k: v for k, v in env['pfDB']['items']['enUS'].items()}
    return db


def zones_of(db):
    """{name: [lo, hi, continent, side]} for the open zones, his roadmap first."""
    out = {}
    for lo, hi, names in ROADMAP:
        for n in names:
            if n not in out:
                out[n] = [lo, hi]
    for n, (lo, hi) in CLASSIC.items():
        out.setdefault(n, [lo, hi])
    for zid, name in F.OUTDOOR.items():
        if name not in out:
            print(f'  {name}: no band (left out)')
    for n, z in out.items():
        z.append('?' if n in FOREVER else ('K' if n in KALIMDOR else 'EK'))
        side = None
        for s, names in HOME.items():
            if n in names:
                side = s
        z.append(side)
    return out


def herb_and_ore(db):
    """{zone name: {node name: {kind, skill, spawns, items {id: chance}, x, y}}}."""
    by_zone = {}
    for kind, key in (('herb', 'herbs'), ('mine', 'mines')):
        objects = {-int(neg): max(1, int(skill)) for neg, skill in db['meta'].get(key, {}).items()}
        gives = {}
        for iid, it in db['items'].items():
            for oid, chance in (it.get('O') or {}).items():
                if oid in objects and (chance or 0) >= MIN_ITEM:
                    gives.setdefault(oid, {})[iid] = max(gives.get(oid, {}).get(iid, 0), round(chance, 1))
        for oid, skill in objects.items():
            o = db['objects'].get(oid)
            name = db['objectNames'].get(oid)
            if not (o and name and gives.get(oid)):
                continue
            for zid, cs in F.coords_by_zone(o.get('coords')).items():
                zname = F.OUTDOOR.get(zid)
                node = by_zone.setdefault(zname, {}).setdefault(name, {'kind': kind, 'skill': skill, 'spawns': 0, 'items': {}, 'pts': []})
                node['skill'] = min(node['skill'], skill)
                node['spawns'] += len(cs)
                node['pts'] += [(c[0], c[1]) for c in cs]
                for iid, ch in gives[oid].items():
                    node['items'][iid] = max(node['items'].get(iid, 0), ch)
    return by_zone


def skins(db, sql):
    """{zone name: {leather name: {kind 'skin', skill (lowest), top, spawns, items {id: chance}}}}."""
    t = V.read_tables(sql, {
        'creature_template': {'entry', 'patch', 'level_min', 'level_max', 'rank', 'skinning_loot_id'},
        'skinning_loot_template': {'entry', 'item', 'ChanceOrQuestChance', 'groupid', 'mincountOrRef', 'patch_min', 'patch_max'},
        'reference_loot_template': {'entry', 'item', 'ChanceOrQuestChance', 'groupid', 'mincountOrRef', 'patch_min', 'patch_max'},
        'item_template': {'entry', 'patch', 'class'},
    })
    creatures = V.latest(t['creature_template'], top=PATCH)
    items = V.latest(t['item_template'], top=PATCH)
    # Only leather, hides and scales (1.12 files them all as trade goods, subclass 0, so by name): a
    # humanoid's "skin" of cloth is no skin.
    leather = {i for i, r in items.items() if r.get('class') == 7
               and re.search(r'Leather|Hide|Scale|Scraps', db['itemNames'].get(i) or '')}

    def table(rows):
        out = {}
        for r in rows:
            if (r.get('patch_min') or 0) > PATCH or (r.get('patch_max') if r.get('patch_max') is not None else PATCH) < PATCH:
                continue
            out.setdefault(r['entry'], []).append(r)
        return out
    skin, ref = table(t['skinning_loot_template']), table(t['reference_loot_template'])

    def loot(rows, depth=0):
        """{item: chance %} of one loot table, groups shared out as the server does."""
        out, groups = {}, {}
        for r in rows or []:
            groups.setdefault(r.get('groupid') or 0, []).append(r)
        for gid, rs in groups.items():
            fixed = sum(max(0, r['ChanceOrQuestChance'] or 0) for r in rs if (r['ChanceOrQuestChance'] or 0) > 0)
            zero = [r for r in rs if (r['ChanceOrQuestChance'] or 0) == 0]
            share = max(0.0, 100.0 - fixed) / len(zero) if (gid and zero) else 0.0
            for r in rs:
                ch = (r['ChanceOrQuestChance'] or 0) or share
                if (r.get('mincountOrRef') or 0) < 0 and depth < 3:
                    for iid, c in loot(ref.get(-r['mincountOrRef']), depth + 1).items():
                        out[iid] = out.get(iid, 0) + ch * c / 100.0
                elif ch > 0:
                    out[r['item']] = out.get(r['item'], 0) + ch
        return out

    by_zone = {}
    for uid, u in db['units'].items():
        c = creatures.get(uid)
        if not c or not c.get('skinning_loot_id') or u.get('rnk') or (c.get('rank') or 0):
            continue
        drops = loot(skin.get(c['skinning_loot_id']))
        if not drops:
            continue
        need = skin_skill(c.get('level_max') or c.get('level_min'))
        for zid, cs in F.coords_by_zone(u.get('coords')).items():
            zname = F.OUTDOOR.get(zid)
            for iid, ch in drops.items():
                if ch < MIN_SKIN or iid not in leather:
                    continue
                name = db['itemNames'].get(iid) or str(iid)
                e = by_zone.setdefault(zname, {}).setdefault(name, {'kind': 'skin', 'skill': need, 'top': need, 'spawns': 0,
                                                                   'items': {iid: 0.0}, 'w': 0.0, 'pts': []})
                e['skill'] = min(e['skill'], need)
                e['top'] = max(e['top'], need)
                e['w'] += ch * len(cs)
                e['spawns'] += len(cs)
                e['pts'] += [(p[0], p[1]) for p in cs]
    for nodes in by_zone.values():
        for e in nodes.values():
            iid = next(iter(e['items']))
            e['items'][iid] = round(e['w'] / max(1, e['spawns']), 1)
    return by_zone


def fishing(db, sql):
    """{zone name: the Fishing that lands every catch there}."""
    t = V.read_tables(sql, {'skill_fishing_base_level': {'entry', 'skill'}})
    out = {}
    for r in t['skill_fishing_base_level']:
        name = F.OUTDOOR.get(r['entry'])
        if name:
            out[name] = max(1, int(r['skill']) + 95)
    return out


def lua_str(s):
    return '"' + str(s).replace('\\', '\\\\').replace('"', '\\"') + '"'


def write(zones, nodes, fish, locks):
    def num(x):
        return ('%g' % x) if isinstance(x, float) else str(x)
    today = datetime.date.today().isoformat()
    lines = [
        '-- NodeData: gathering nodes by zone, with the skill each needs, and each zone\'s level band (PROF-04a),',
        '-- the Fishing each zone\'s water needs (PROF-04b, SKILL-08) and his lockpicking places (SKILL-11).',
        f'-- Built by build_nodedata.py on {today}; do not edit by hand, run the script again.',
        '-- zones[name] = {lowest level, highest level, continent ("EK", "K", "?"), home side ("A", "H") or nil}',
        '--   his roadmap of 11-16; the zones it leaves out, Classic\'s bands',
        '-- nodes[zone] = {{kind ("herb", "mine", "skin"), name, skill needed, highest needed, spawns, x, y, {item, chance %, ...}}, ...}',
        '--   a skin row is one leather: the beasts that give it there, the skill the lowest and the highest need',
        '-- fishing[zone] = the Fishing that lands every catch there',
        '-- lockpicking = {{from skill, to skill, side ("A", "H", or false for both), place,',
        '--   {{spot, zone, map id or false, x or false, y or false, level or false (the zone\'s band)}, ...}}, ...}',
        F.LICENSE.replace('-- Drop data:', '-- Nodes and positions:') + """
-- Skinning loot, creature levels and fishing water: the VMaNGOS world database (https://github.com/vmangos/core),
--   patch 1.12, read from its world_full_14_june_2021.sql release.""",
        'local _, NS = ...',
        'NS.NodeData = {',
        f"    built = '{today}', source = 'his roadmap (11-16); pfQuest Classic and VMaNGOS 1.12',",
        '    zones = {',
    ]
    for n in sorted(zones):
        lo, hi, cont, side = zones[n]
        lines.append(f'        [{lua_str(n)}] = {{{lo}, {hi}, {lua_str(cont)}{", " + lua_str(side) if side else ""}}},')
    lines.append('    },')
    lines.append('    nodes = {')
    count = 0
    for z in sorted(nodes):
        if z not in zones:
            continue
        rows = []
        for name, e in sorted(nodes[z].items(), key=lambda kv: (kv[1]['kind'], kv[1]['skill'], kv[0])):
            if e['spawns'] < MIN_SPAWNS:
                continue
            x = round(statistics.median(p[0] for p in e['pts']), 1)
            y = round(statistics.median(p[1] for p in e['pts']), 1)
            items = []
            for iid, ch in sorted(e['items'].items(), key=lambda kv: -kv[1]):
                items += [iid, ch]
            rows.append('{' + ', '.join([lua_str(e['kind']), lua_str(name), str(e['skill']), str(e.get('top', e['skill'])),
                                         str(e['spawns']), num(x), num(y), '{' + ', '.join(num(v) for v in items) + '}']) + '}')
            count += 1
        if rows:
            lines.append(f'        [{lua_str(z)}] = {{')
            for r in rows:
                lines.append(f'            {r},')
            lines.append('        },')
    lines.append('    },')
    lines.append('    fishing = {')
    for z in sorted(fish):
        lines.append(f'        [{lua_str(z)}] = {fish[z]},')
    lines.append('    },')
    lines.append('    lockpicking = {')
    def opt(v):
        return 'false' if v is None else num(v)
    for lo, hi, side, place, spots in locks:
        sp = ', '.join('{' + ', '.join([lua_str(n), lua_str(z), opt(m), opt(x), opt(y), opt(lv)]) + '}'
                       for n, z, m, x, y, lv in spots)
        lines.append(f'        {{{lo}, {hi}, {lua_str(side) if side else "false"}, {lua_str(place)}, {{{sp}}}}},')
    lines.append('    },')
    lines.append('}')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'wrote {OUT} ({OUT.stat().st_size // 1024} KB): {len(zones)} zones, {count} node rows, {len(fish)} waters')


def build(folder, sql):
    db = load_pf(folder)
    sql = Path(sql)
    zones = zones_of(db)
    nodes = herb_and_ore(db)
    for z, rows in skins(db, sql).items():
        nodes.setdefault(z, {}).update(rows)
    return zones, nodes, fishing(db, sql), lock_spots(db)


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    write(*build(sys.argv[1], sys.argv[2]))
