"""Write AddOns/ArthasForever2/Data/SkinData.lua: the beasts a character can skin, where they stand and what
their skins give (the player, 11-16: a gather row for Light Leather "doesn't help me find the best spots nor tell
me where they are"). Spawns from pfQuest (as build_farmdata.py reads them), skins from the VMaNGOS world
dump (creature_template.skinning_loot_id and skinning_loot_template, patch 1.12).

    python build_skindata.py <pfQuest db folder> <VMaNGOS world .sql>
"""
import datetime
import statistics
import sys
from pathlib import Path

import build_farmdata as F
import vmangos_sql as V

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'SkinData.lua'
PATCH = 10
MIN_SPAWNS = 3          # a beast seen fewer times in its zone is no place to skin (ours)
MIN_CHANCE = 5.0        # a skin's chance under 5% is left out (ours)


def skin_chances(rows):
    """{loot entry: {item: chance %}}: explicit chances, and a group's share split over its 0-chance entries."""
    by = {}
    for r in rows:
        if (r.get('patch_min') or 0) > PATCH or (r.get('patch_max') if r.get('patch_max') is not None else PATCH) < PATCH:
            continue
        if (r.get('mincountOrRef') or 1) < 0:
            continue                                   # a reference: none in the skinning tables of 1.12
        by.setdefault(r['entry'], []).append(r)
    out = {}
    for entry, rs in by.items():
        chances = {}
        groups = {}
        for r in rs:
            groups.setdefault(r.get('groupid') or 0, []).append(r)
        for gid, g in groups.items():
            explicit = sum(float(r['ChanceOrQuestChance'] or 0) for r in g if float(r['ChanceOrQuestChance'] or 0) > 0)
            zero = [r for r in g if float(r['ChanceOrQuestChance'] or 0) == 0]
            share = max(0.0, 100.0 - explicit) / len(zero) if (zero and gid) else (100.0 if zero else 0.0)
            for r in g:
                c = float(r['ChanceOrQuestChance'] or 0)
                c = c if c > 0 else share
                chances[r['item']] = chances.get(r['item'], 0) + c
        out[entry] = chances
    return out


def build(pf_folder, sql_path):
    db = F.load_pfdb(pf_folder)
    t = V.read_tables(sql_path, {
        'creature_template': {'entry', 'patch', 'name', 'level_min', 'level_max', 'skinning_loot_id', 'type', 'rank'},
        'skinning_loot_template': None,
    })
    creatures = V.latest(t['creature_template'], top=PATCH)
    chances = skin_chances(t['skinning_loot_template'])
    skins = {}       # item -> [[name, lo, hi, zone, x, y, chance, spawns], ...]
    beasts = 0
    for uid, u in db['units'].items():
        c = creatures.get(uid)
        if not c or not c.get('skinning_loot_id') or (c.get('rank') or 0) > 0:
            continue                                   # no skin, or an elite or rare
        loot = chances.get(c['skinning_loot_id'])
        if not loot:
            continue
        by = F.coords_by_zone(u.get('coords'))
        if not by:
            continue
        zid, cs = max(by.items(), key=lambda kv: len(kv[1]))
        if len(cs) < MIN_SPAWNS:
            continue
        lo, hi = c.get('level_min') or 1, c.get('level_max') or c.get('level_min') or 1
        x = round(statistics.median(p[0] for p in cs), 1)
        y = round(statistics.median(p[1] for p in cs), 1)
        name = db['unitNames'].get(uid) or c.get('name')
        beasts += 1
        for item, chance in loot.items():
            if chance >= MIN_CHANCE:
                skins.setdefault(item, []).append([name, lo, hi, zid, x, y, round(chance, 1), len(cs)])
    for item in skins:
        skins[item].sort(key=lambda s: (s[2], s[0]))
    return skins, beasts


def write(skins, beasts):
    lines = [
        '-- SkinData: the beasts that give a skin, where most of them stand. Built by build_skindata.py on',
        f'-- {datetime.date.today().isoformat()} from pfQuest (spawns) and VMaNGOS (skinning loot); do not edit by hand.',
        '-- [item] = {{beast, min level, max level, zone (area id, FarmData.zones), x, y (percent), chance %, spawns}, ...}',
        F.LICENSE,
        'local ADDON, NS = ...',
        'NS.SkinData = {',
    ]
    for item in sorted(skins):
        rows = ', '.join('{%s, %d, %d, %d, %g, %g, %g, %d}' % (F.lua_str(s[0]), s[1], s[2], s[3], s[4], s[5], s[6], s[7])
                         for s in skins[item])
        lines.append(f'    [{item}] = {{{rows}}},')
    lines.append('}')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'wrote {OUT} ({OUT.stat().st_size // 1024} KB): {len(skins)} skins from {beasts} beasts')


if __name__ == '__main__':
    if len(sys.argv) < 3:
        print(__doc__)
        sys.exit(2)
    write(*build(sys.argv[1], sys.argv[2]))
