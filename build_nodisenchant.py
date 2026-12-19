"""Write AddOns/ArthasForever2/Data/NoDisenchant.lua: the green, blue and purple weapons and armor the game will
not disenchant (PROF-47a). The player, 11-16: "there are some things that cannot be disenchanted ... the first
time you try to disenchant it you get the error message ... do we start keeping records or can you research
what can and cannot be disenchanted?" Both: this list from the data, and the game's own refusals recorded
live (Game/ExecItems.lua), which win.

From the VMaNGOS world database (item_template.disenchant_id: 0 = no disenchant table, so the game refuses
it; patch 1.12). The Lesser Magic Wand an enchanter makes is one (11287).

    python build_nodisenchant.py <VMaNGOS world_full_*.sql>
"""
import datetime
import sys
from pathlib import Path

import vmangos_sql as V

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'NoDisenchant.lua'
PATCH = 10
GEAR = (2, 4)                 # weapons, armor
QUALITIES = (2, 3, 4)         # green, blue, purple: what can be disenchanted at all


def build(sql_path):
    t = V.read_tables(sql_path, {'item_template': {'entry', 'patch', 'class', 'quality', 'disenchant_id'}})
    items = V.latest(t['item_template'], top=PATCH)
    return sorted(i for i, r in items.items()
                  if r.get('class') in GEAR and (r.get('quality') or 0) in QUALITIES and not r.get('disenchant_id'))


def write(ids):
    today = datetime.date.today().isoformat()
    rows = []
    for k in range(0, len(ids), 16):
        rows.append(', '.join(f'[{i}] = true' for i in ids[k:k + 16]) + ',')
    lines = [
        '-- NoDisenchant: the green, blue and purple weapons and armor the game will not disenchant (PROF-47a).',
        f'-- Built by build_nodisenchant.py on {today}; do not edit by hand, run the script again.',
        '-- From the VMaNGOS world database (https://github.com/vmangos/core), patch 1.12: item_template.disenchant_id 0,',
        '--   read from its world_full_14_june_2021.sql release (GPL-2.0 project; the data is facts of the game).',
        '-- The game\'s own refusal, recorded live (the item fact\'s noDisenchant), wins over this list.',
        'local _, NS = ...',
        'NS.NoDisenchant = {',
    ] + rows + ['}']
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8', newline='\n')
    print(f'wrote {OUT} ({OUT.stat().st_size // 1024} KB): {len(ids)} pieces never disenchanted')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        print(__doc__)
        sys.exit(2)
    write(build(sys.argv[1]))
