#!/usr/bin/env python3
"""DATA-22: what QuestieDB's Forever build lacks, from outof.games' WoW Forever database (the game's own data).

    python squire/quest_fixes.py            # find the dead ends, read their pages (cached), write Data/QuestFixes.lua
    python squire/quest_fixes.py --report   # only say what is missing and what the pages fill

A dead end is a quest the leveling plan cannot follow: its giver or turn-in NPC has no place on the map, it has no
giver or turn-in at all, or it needs an earlier quest the data lacks. Each such quest's page (and each missing earlier
quest's) is read once, one a second, and kept in %LOCALAPPDATA%\\ArthasForever\\quest-pages. QuestieDB's own facts always
win: the fixes only fill what it lacks (Plugs/QuestieData.lua reads them).
"""
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from forever import squire_journey as sj  # noqa: E402

GAME = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_')
INSTALLED = GAME / 'Interface' / 'AddOns' / 'ForeverSquire'
OUT = ROOT / 'AddOns' / 'ForeverSquire' / 'Data' / 'QuestFixes.lua'
CACHE = Path(os.environ.get('LOCALAPPDATA', '.')) / 'ArthasForever' / 'quest-pages'
SITE = 'https://outof.games/realms/forever'
UA = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
WAIT = 1.0                       # seconds between two reads of the site (ours)
SOURCE = 'outof.games WoW Forever database'

FACT = re.compile(r'<dt>(Starts at|Ends at)</dt>\s*<dd>(.*?)</dd>', re.S)
LINK = re.compile(r'<a href="/realms/forever/(npc|object|item)/(\d+)-[^"]*/">(.*?)</a>'
                  r'(?:<span class="fdb-fact-note">(.*?)</span>)?', re.S)
NOTE = re.compile(r'^(.*?)\s+(-?\d+(?:\.\d+)?),\s*(-?\d+(?:\.\d+)?)$')
NPC_PLACE = re.compile(r'<dt>Location</dt>\s*<dd><a [^>]*>(.*?)</a><span class="fdb-fact-note">\s*(-?\d+(?:\.\d+)?),\s*'
                       r'(-?\d+(?:\.\d+)?)\s*</span>', re.S)


def text(s):
    return html.unescape(re.sub(r'<[^>]+>', '', s or '')).strip()


def read(kind, oid):
    """A page of the site, from the cache when read before."""
    CACHE.mkdir(parents=True, exist_ok=True)
    path = CACHE / f'{kind[0]}{oid}.html'
    if path.exists():
        return path.read_text(encoding='utf-8', errors='replace')
    req = urllib.request.Request(f'{SITE}/{kind}/{oid}/', headers={'User-Agent': UA})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            body = r.read().decode('utf-8', errors='replace')
    except urllib.error.HTTPError as e:
        if e.code >= 500:                  # 12-05: the site down (502) is no answer: read again next time, never kept
            print(f'  {kind} {oid}: HTTP {e.code}')
            return ''
        body = f'<!-- HTTP {e.code} -->'
    except urllib.error.URLError as e:
        print(f'  {kind} {oid}: {e}')
        return ''
    path.write_text(body, encoding='utf-8')
    time.sleep(WAIT)
    return body


def quest_page(qid):
    t = read('quest', qid)
    if 'Quick facts' not in t:
        return None
    out = {'id': int(qid), 'start': [], 'end': []}
    m = re.search(r'<h1[^>]*>(.*?)</h1>', t, re.S)
    out['name'] = text(m.group(1)) if m else None
    for label, dd in FACT.findall(t):
        key = 'start' if label == 'Starts at' else 'end'
        for kind, oid, name, note in LINK.findall(dd):
            e = {'kind': kind, 'id': int(oid), 'name': text(name)}
            nm = NOTE.match(text(note))
            if nm:
                e['zone'], e['x'], e['y'] = nm.group(1), float(nm.group(2)), float(nm.group(3))
            out[key].append(e)
    for label, key in (('Zone', 'zone'), ('Quest level', 'level'), ('Side', 'side')):
        m = re.search(r'<dt>' + label + r'</dt>\s*<dd>(.*?)</dd>', t, re.S)
        if m:
            out[key] = text(m.group(1))
    return out


def npc_place(nid):
    """An NPC's own page: its zone and spot, when it shows one."""
    m = NPC_PLACE.search(read('npc', nid))
    return (text(m.group(1)), float(m.group(2)), float(m.group(3))) if m else None


def norm(name):
    return re.sub(r'[^a-z0-9]', '', (name or '').lower())


def dead_ends(host):
    """The quests the plan cannot follow for want of data, and the earlier quests the data lacks."""
    ask = host.ask

    def placed(i):
        n = ask('Quest data', 'npc', i)
        return bool(n and n.get('map') and n.get('x') is not None and n.get('x') >= 0)
    want, missing = set(), set()
    for qid in ask('Quest data', 'allIds') or []:
        q = ask('Quest data', 'quest', qid)
        if not q or q.get('rp'):
            continue
        sn, fn = q.get('sn') or [], q.get('fn') or []
        if not (q.get('so') or q.get('si')) and not any(placed(n) for n in sn):
            want.add(int(qid))
        if not q.get('fo') and not any(placed(n) for n in fn):
            want.add(int(qid))
        for p in (q.get('pg') or []) + (q.get('p1') or []):
            if not ask('Quest data', 'quest', p):
                want.add(int(qid))
                missing.add(int(p))
    return want, missing


def build(report_only=False):
    host = sj.Host(INSTALLED, fixes=False)
    ask = host.ask
    maps = {}
    for mid, name in (ask('Quest data', 'mapNames') or {}).items():
        maps.setdefault(norm(name), int(mid))
    zones = GAME / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
    if zones.is_file():                     # Shortest Path names the maps QuestieDB's list lacks (Mount Hyjal, 2482)
        for mid, name in re.findall(r'\[(\d+)\]\s*=\s*"([^"]+)"', zones.read_text(encoding='utf-8', errors='replace')):
            maps.setdefault(norm(name), int(mid))
    want, missing = dead_ends(host)
    print(f'{len(want)} quests the plan cannot follow; {len(missing)} earlier quests missing from the data')
    if report_only:
        return
    npcs, starts, ends, quests = {}, {}, {}, {}
    unplaced, unknown_zone = set(), set()

    def take(e, qid, role):
        if e['kind'] != 'npc':
            return None
        n = ask('Quest data', 'npc', e['id'])
        if n and n.get('map') and n.get('x') is not None and n.get('x') >= 0:
            return e['id']                                                 # QuestieDB has it placed
        zone, x, y = e.get('zone'), e.get('x'), e.get('y')
        if x is None:
            got = npc_place(e['id'])
            if got:
                zone, x, y = got
        m = maps.get(norm(zone)) if zone else None
        if zone and m is None:
            unknown_zone.add(zone)
        if m is None or x is None:
            unplaced.add((e['id'], e['name']))
            return e['id'] if n else None
        rec = npcs.setdefault(e['id'], [e['name'], m, x, y, [], []])
        rec[4 if role == 'start' else 5].append(qid)
        return e['id']

    ids = sorted(want | missing)
    for i, qid in enumerate(ids):
        p = quest_page(qid)
        if i % 50 == 0:
            print(f'  {i}/{len(ids)}')
        if not p:
            continue
        s_ids = [x for x in (take(e, qid, 'start') for e in p['start']) if x]
        e_ids = [x for x in (take(e, qid, 'end') for e in p['end']) if x]
        q = ask('Quest data', 'quest', qid)
        if q is None:                                                       # a quest the data lacks
            if s_ids or e_ids:
                rec = {'n': p.get('name') or '?', 'sn': s_ids, 'fn': e_ids}
                if (p.get('level') or '').isdigit():
                    rec['l'] = int(p['level'])
                    rec['r'] = max(1, int(p['level']) - 4)
                if p.get('side') == 'Alliance':
                    rec['ra'] = 77
                elif p.get('side') == 'Horde':
                    rec['ra'] = 178
                quests[qid] = rec
            continue
        if s_ids and not (q.get('sn') or q.get('so') or q.get('si')):
            starts[qid] = s_ids
        if e_ids and not (q.get('fn') or q.get('fo')):
            ends[qid] = e_ids
    write(npcs, starts, ends, quests)
    print(f'filled: {len(npcs)} NPC places, {len(starts)} givers, {len(ends)} turn-ins, {len(quests)} missing quests')
    print(f'still without a place: {len(unplaced)} NPCs (most stand in a dungeon); zones not known: {sorted(unknown_zone)}')


def lua(v):
    if isinstance(v, str):
        return json.dumps(v, ensure_ascii=False)
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, list):
        return '{' + ', '.join(lua(x) for x in v) + '}'
    if isinstance(v, dict):
        return '{' + ', '.join(f'{k} = {lua(x)}' for k, x in v.items()) + '}'
    return 'nil'


def write(npcs, starts, ends, quests):
    lines = ['-- ForeverSquire data: DATA-22 quest fixes, made by squire/quest_fixes.py from the ' + SOURCE + '.',
             '-- What QuestieDB\'s Forever build lacks: NPC places {name, map, x, y, starts, ends}, givers and turn-ins',
             '-- by quest, and quests a chain needs. QuestieDB\'s own facts always win (Plugs/QuestieData.lua).',
             'local _, FS = ...',
             f'FS.QuestFixes = {{source = {lua(SOURCE)}, made = {int(time.time())},',
             '  npcs = {']
    for k in sorted(npcs):
        lines.append(f'    [{k}] = {lua(npcs[k])},')
    lines.append('  },')
    for name, table in (('starts', starts), ('ends', ends)):
        lines.append(f'  {name} = {{')
        for k in sorted(table):
            lines.append(f'    [{k}] = {lua(table[k])},')
        lines.append('  },')
    lines.append('  quests = {')
    for k in sorted(quests):
        lines.append(f'    [{k}] = {lua(quests[k])},')
    lines.append('  },')
    lines.append('}')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'wrote {OUT}')


if __name__ == '__main__':
    build(report_only='--report' in sys.argv)
