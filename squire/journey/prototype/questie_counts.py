"""How many quests QuestieDB (Forever build) holds in all, by side, and how many kill objectives its objective text counts."""
import re
import sys
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import build_questiedata as BQ

lua, _meta = BQ.load(BQ.DEFAULT)
quests, items, mobs, objs, uimap, names, dungeons = BQ.extract_quests(lua)
print('quests in QuestieDB (Forever build):', len(quests))
A = 1 | 4 | 8 | 64        # Human, Dwarf, Night Elf, Gnome
H = 2 | 16 | 32 | 128     # Orc, Undead, Tauren, Troll
side = {'both or any': 0, 'Alliance only': 0, 'Horde only': 0}
for q in quests.values():
    ra = q['ra'] & 0xFF if q['ra'] else 0
    if ra == 0 or (ra & A and ra & H):
        side['both or any'] += 1
    elif ra & A:
        side['Alliance only'] += 1
    else:
        side['Horde only'] += 1
print('by side:', side)

def plural(n):
    n = n.lower()
    forms = [n, n + 's', n + 'es']
    if n.endswith('y'):
        forms.append(n[:-1] + 'ies')
    if n.endswith('f'):
        forms.append(n[:-1] + 'ves')
    if n.endswith('man'):
        forms.append(n[:-3] + 'men')
    return forms

with_kills, counted, objectives, obj_counted = 0, 0, 0, 0
for q in quests.values():
    ks = q.get('k') or []
    if not ks:
        continue
    with_kills += 1
    text = (q.get('ot') or '').lower()
    got = 0
    for m in ks:
        objectives += 1
        name = (mobs.get(m) or {}).get('n')
        if not name or not text:
            continue
        for form in plural(name):
            if re.search(r'(\d+)\s+' + re.escape(form) + r'(?![a-z])', text):
                got += 1
                obj_counted += 1
                break
    if got:
        counted += 1
print(f'quests with kill objectives: {with_kills}; their objective text names a count for {obj_counted} of {objectives} '
      f'kill objectives ({obj_counted / max(1, objectives):.0%}), on {counted} quests')
samples = [q for q in quests.values() if q.get('k') and q.get('ot')][:3]
for q in samples:
    print(' e.g.', q['id'], q['n'], '|', q['ot'][:140])
