#!/usr/bin/env python3
"""TRAIN-17: Forever's class trainers' lessons, from the WhatsTraining addon's Forever ("Camelot") class files: every
spell a trainer teaches each class, at its level, for its cost (copper, before the reputation discount), only to one side
when it says so (a mage's teleports and portals), and what it needs first (an earlier rank, a talent).

    python build_trainingdata.py [AddOns folder]

Writes AddOns/ArthasForever2/Data/TrainingData.lua:

    NS.TrainingData = {MAGE = {[3565] = {30, 8000, 'A'}, ...}, ...}
    -- {level, cost, side ('A', 'H' or false), needs (spell ids or false), talent (id or false)}

Its first lines name the source ("-- Source: WhatsTraining <version> (<fingerprint>)"), so data_sources.py builds it
again when WhatsTraining changes; the files read are kept under sources/whatstraining.
"""
import hashlib
import re
import sys
from pathlib import Path

import lupa

ROOT = Path(__file__).resolve().parent
OUT = ROOT / 'AddOns' / 'ArthasForever2' / 'Data' / 'TrainingData.lua'
ADDONS = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns')
KEPT = ROOT / 'sources' / 'whatstraining'
CLASSES = ['Druid', 'Hunter', 'Mage', 'Paladin', 'Priest', 'Rogue', 'Shaman', 'Warlock', 'Warrior']
SIDES = {'Alliance': 'A', 'Horde': 'H'}


def folder_of(addons):
    return Path(addons) / 'WhatsTraining'


def source_files(src):
    src = Path(src)
    return [src / 'WhatsTraining.toc'] + [src / 'Classes' / 'Camelot' / f'{c}.lua' for c in CLASSES]


def source_stamp(src):
    """'WhatsTraining <version> (<fingerprint of the class files>)', or None when it is not there."""
    src = Path(src)
    toc = src / 'WhatsTraining.toc'
    files = source_files(src)
    if not all(f.exists() for f in files):
        return None
    m = re.search(r'^## Version:\s*(\S+)', toc.read_text(encoding='utf-8', errors='replace'), re.M)
    h = hashlib.sha1()
    for f in files[1:]:
        h.update(f.read_bytes())
    return f'WhatsTraining {m.group(1) if m else "?"} ({h.hexdigest()[:10]})'


def read_class(path):
    """{spell id: (level, cost, side, needs, talent)} of one class file."""
    L = lupa.LuaRuntime(unpack_returned_tuples=True)
    L.execute('wt = {}; function wt.forClass(name) wt.class = {name = name}; return wt.class end')
    chunk = L.eval('function(src) return assert((loadstring or load)(src, "class")) end')(path.read_text(encoding='utf-8'))
    chunk('WhatsTraining', L.globals().wt)
    cls = L.globals().wt['class']
    out = {}
    for level, spells in (cls.spellsByLevel or {}).items():
        for _, s in spells.items():
            sid = int(s.id)
            needs = [int(v) for v in s.requiredIds.values()] if s.requiredIds else None
            out[sid] = (int(level), int(s.cost or 0), SIDES.get(s.faction), needs,
                        int(s.requiredTalentId) if s.requiredTalentId else None)
    return str(cls.name), out


def lua_row(sid, row):
    level, cost, side, needs, talent = row
    parts = [str(level), str(cost), f"'{side}'" if side else 'false',
             ('{' + ', '.join(str(n) for n in needs) + '}') if needs else 'false', str(talent) if talent else 'false']
    while parts[-1] == 'false':
        parts.pop()
    return f'[{sid}] = {{{", ".join(parts)}}},'


def build(src, out=None):
    src, out = Path(src), Path(out or OUT)
    stamp = source_stamp(src)
    if not stamp:
        print(f'WhatsTraining is not at {src}: nothing built')
        return 1
    lines = [f'-- Source: {stamp} -- built by build_trainingdata.py; do not edit',
             '-- TRAIN-17: Forever\'s class trainers\' lessons, from WhatsTraining\'s Forever ("Camelot") class files.',
             '-- [spell id] = {level, cost (copper, before the reputation discount), side (\'A\'/\'H\', else every side),',
             '--               needs (spell ids learned first), talent (the talent it needs)}',
             'local _, NS = ...', 'NS.TrainingData = {']
    total = 0
    for c in CLASSES:
        name, rows = read_class(src / 'Classes' / 'Camelot' / f'{c}.lua')
        lines.append(f'{name} = {{')
        for sid in sorted(rows, key=lambda k: (rows[k][0], k)):
            lines.append(lua_row(sid, rows[sid]))
        lines.append('},')
        total += len(rows)
    lines.append('}')
    out.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'TrainingData.lua: {total} lessons of {len(CLASSES)} classes from {stamp}')
    return 0


def main(argv):
    addons = Path(argv[1]) if len(argv) > 1 else ADDONS
    src = folder_of(addons)
    if not (src / 'WhatsTraining.toc').exists() and (KEPT / 'WhatsTraining.toc').exists():
        print(f'WhatsTraining is not installed: building from the kept copy at {KEPT}')
        src = KEPT
    return build(src)


if __name__ == '__main__':
    sys.exit(main(sys.argv))
