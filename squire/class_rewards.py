#!/usr/bin/env python3
"""DATA-25: what each class quest gives, from outof.games' WoW Forever database (the game's own data).

    python squire/class_rewards.py            # read the pages (cached), write Data/ClassRewards.lua
    python squire/class_rewards.py --report   # only say what the pages hold

QUEST-29g (12-04, his rules: "we can skip the class quests entirely if they only offer like a green uncommon item. if its
for like a class ability then yes stop everything and do it right then and there. if its a rare item and its fits the
spec we are in then sure we should probably do it"): each class quest's page has a Rewards table: the items (their
quality, given or one to choose), the spell it teaches, its experience, and the quests it leads to. The pages are read
once, one a second, kept in %LOCALAPPDATA%\\ArthasForever\\quest-pages (quest_fixes.py's), the class quests of the
Alliance and every quest their chains lead to.
"""
import html
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(Path(__file__).resolve().parent))
import quest_fixes as qf  # noqa: E402

DATA = ROOT / 'AddOns' / 'ForeverSquire' / 'Data' / 'QuestieData.lua'
OUT = ROOT / 'AddOns' / 'ForeverSquire' / 'Data' / 'ClassRewards.lua'
ALLIANCE = 1 + 4 + 8 + 64                       # human, dwarf, night elf, gnome (QuestieDB's race bits)
QUALITY = {'poor': 0, 'common': 1, 'uncommon': 2, 'rare': 3, 'epic': 4, 'legendary': 5, 'artifact': 6}
PROFESSION = re.compile(r'[{,]sk=\{')


def class_quests():
    """The Alliance's class quests of one class (QuestieDB: c a single class bit, no profession needed), and nx."""
    t = DATA.read_text(encoding='utf-8')
    out, nxt = [], {}
    for qid, s in re.findall(r'^\[(\d+)\]=\[=\[(\{n=.*?\})\]=\]', t, re.M):
        qid = int(qid)
        for key in ('nx', 'bf'):                          # its next quest, the quest it is a breadcrumb for
            m = re.search(r'[{,]' + key + r'=(\d+)', s)
            if m:
                nxt.setdefault(qid, []).append(int(m.group(1)))
        c = re.search(r'[{,]c=(\d+)', s)
        if not c or PROFESSION.search(s):
            continue
        c = int(c.group(1))
        if c == 0 or c & (c - 1):
            continue
        ra = re.search(r'[{,]ra=(\d+)', s)
        if ra and not int(ra.group(1)) & ALLIANCE:
            continue
        out.append(qid)
    return out, nxt


def text(s):
    return html.unescape(re.sub(r'<[^>]+>', ' ', s or '')).split()


def page(qid):
    """{x, i = {{id, quality, kind ('c' choice, 'g' given), name}}, s = {spell names}, nx = {quest ids}}, or None."""
    t = qf.read('quest', qid)
    if 'Quick facts' not in t:
        return None
    out = {}
    m = re.search(r'<dt class="oog-cd-stat-label">Experience</dt>\s*<dd class="oog-cd-stat-value">([\d,]+)</dd>', t)
    if m:
        out['x'] = int(m.group(1).replace(',', ''))
    items, spells = [], []
    panel = re.search(r'id="rewards".*?</table>', t, re.S)
    for row in re.findall(r'<tr>(.*?)</tr>', panel.group(0) if panel else '', re.S):
        cells = [' '.join(text(c)) for c in re.findall(r'<td[^>]*>(.*?)</td>', row, re.S)]
        if len(cells) < 2:
            continue
        link = re.search(r'href="/realms/forever/item/(\d+)[^"]*" class="fdb-link fdb-q-(\w+)', row)
        if link:
            kind = 'c' if cells[1].lower().startswith('choice') else 'g'
            items.append([int(link.group(1)), QUALITY.get(link.group(2), 1), kind, cells[0]])
        elif cells[1].lower().startswith('spell'):
            spells.append(cells[0])
    if items:
        out['i'] = items
    if spells:
        out['s'] = spells
    lead = re.search(r'<dt>Leads to</dt>\s*<dd>(.*?)</dd>', t, re.S)
    if lead:
        ids = sorted({int(x) for x in re.findall(r'/realms/forever/quest/(\d+)', lead.group(1))})
        if ids:
            out['nx'] = ids
    return out


def build(report_only=False):
    start, nxt = class_quests()
    seen, todo, found = set(), list(start), {}
    t0 = time.time()
    while todo:
        q = todo.pop(0)
        if q in seen:
            continue
        seen.add(q)
        p = page(q)
        if p is None:
            continue
        found[q] = p
        # the page's "Leads to" and QuestieDB's next quest and breadcrumb: the chain a step is worth (QUEST-29g)
        p['nx'] = sorted(set(p.get('nx', [])) | set(nxt.get(q, [])))
        if not p['nx']:
            del p['nx']
        for n in p.get('nx', []):
            if n not in seen:
                todo.append(n)
        if len(seen) % 100 == 0:
            print(f'  {len(seen)} read, {len(todo)} to go ({time.time() - t0:.0f} s)', flush=True)
    spells = sum(1 for p in found.values() if p.get('s'))
    gear = sum(1 for p in found.values() if p.get('i'))
    print(f'{len(start)} class quests, {len(found)} pages with their chains: {spells} teach a spell, {gear} give items')
    if not report_only:
        write(found)


def write(found):
    lines = ['-- ForeverSquire data: DATA-25 class quest rewards, made by squire/class_rewards.py from the '
             + qf.SOURCE + '.',
             '-- [quest] = {x experience, i items {{id, quality (2 green, 3 blue), kind (c a choice, g given), name}},',
             '-- s spells it teaches, nx the quests it leads to} (QUEST-29g).',
             'local _, FS = ...',
             f'FS.ClassRewards = {{source = {qf.lua(qf.SOURCE)}, made = {int(time.time())}, quests = {{']
    for k in sorted(found):
        lines.append(f'  [{k}] = {qf.lua(found[k])},')
    lines.append('}}')
    OUT.write_text('\n'.join(lines) + '\n', encoding='utf-8')
    print(f'wrote {OUT}')


if __name__ == '__main__':
    build('--report' in sys.argv)
