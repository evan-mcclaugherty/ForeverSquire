"""Zone visits: each visit clears everything doable in that zone right then (required level met, chain met, not 6+ levels
under him); the next visit goes to the zone holding the most such experience. Quest experience only (kills not counted)."""
import runpy
ns = runpy.run_path(r'C:\Users\you\AppData\Local\Temp\scratch\zone_study.py',
                    run_name='zone_study')
zones, BARS, qxp, table = ns['zones'], ns['BARS'], ns['qxp'], ns['table']
names = {t['zone'] for t in table}


def doable(q, level, done):
    if q['id'] in done or q['r'] > level or level - q['l'] >= 6:
        return False
    if q['pg'] and not all(p in done for p in q['pg']):
        return False
    if q['p1'] and not any(p in done for p in q['p1']):
        return False
    if q['ex'] and any(e in done for e in q['ex']):
        return False
    if q['bf'] and q['bf'] in done:
        return False
    return True


level, cur, done = 1, 0, set()
visits = []
while level < 60 and len(visits) < 120:
    best, bx = None, 0
    for z in names:
        x = sum(qxp(q['x'], level, q['l']) for q in zones[z] if doable(q, level, done))
        if x > bx:
            best, bx = z, x
    if not best:
        break
    enter, n, xp = level, 0, 0
    progress = True
    while progress:
        progress = False
        for q in sorted(zones[best], key=lambda q: (q['r'], q['l'], q['id'])):
            if doable(q, level, done):
                g = qxp(q['x'], level, q['l'])
                done.add(q['id'])
                n, xp, cur = n + 1, xp + g, cur + g
                while level < 60 and cur >= BARS[level]:
                    cur -= BARS[level]
                    level += 1
                progress = True
    visits.append((best, enter, level, n, int(xp)))

print('visit | zone | level in -> out | quests | quest XP')
for i, (z, a, b, n, x) in enumerate(visits, 1):
    print(f'{i} | {z} | {a} -> {b} | {n} | {x}')
seen = {}
for z, *_ in visits:
    seen[z] = seen.get(z, 0) + 1
print(f'level {level} after {len(visits)} visits to {len(seen)} zones; zones visited more than once: '
      + ', '.join(f'{z} x{c}' for z, c in sorted(seen.items(), key=lambda kv: -kv[1]) if c > 1))
per = {}
for z, a, b, n, x in visits:
    for l in range(a, max(a + 1, b)):
        per.setdefault(l // 10, set()).add(z)
print('zones per 10 levels:', {f'{k * 10}-{k * 10 + 9}': len(v) for k, v in sorted(per.items())})
