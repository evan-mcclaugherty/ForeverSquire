"""Zone clearing study on WoW: Forever's QuestieDB (Data/QuestieData.lua): per zone the quests an Alliance human mage can do,
their levels and experience, how many leave the zone, and a simulated climb that clears zones one at a time."""
import json
import sys
sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay

lua = replay.core_runtime(quest_data=True, strict=False)
env = replay.load_saved(lua, str(replay.SAVED))
db = env['ArthasForever2DB']

# the level bars as his characters' clients gave them (Pace's xpMax); the standard Classic table only where none measured
STANDARD = {1: 400, 2: 900, 3: 1400, 4: 2100, 5: 2800, 6: 3600, 7: 4500, 8: 5400, 9: 6500, 10: 7600, 11: 8800, 12: 10100,
            13: 11400, 14: 12900, 15: 14400, 16: 16000, 17: 17700, 18: 19400, 19: 21300, 20: 23200, 21: 25200, 22: 27300,
            23: 29400, 24: 31700, 25: 34000, 26: 36400, 27: 38900, 28: 41400, 29: 44300, 30: 47400, 31: 50800, 32: 54500,
            33: 58600, 34: 62800, 35: 67100, 36: 71600, 37: 76100, 38: 80800, 39: 85700, 40: 90700, 41: 95800, 42: 101000,
            43: 106300, 44: 111800, 45: 117500, 46: 123200, 47: 129100, 48: 135100, 49: 141200, 50: 147500, 51: 153900,
            52: 160400, 53: 167100, 54: 173900, 55: 180800, 56: 187900, 57: 195000, 58: 202300, 59: 209800}
measured = {}
paces = db['pace'] if db['pace'] else None
if paces:
    for _, d in paces.items():
        xm = d['xpMax'] if d and d['xpMax'] else None
        if xm:
            for lvl, m in xm.items():
                measured[int(lvl)] = int(m)
BARS = {l: measured.get(l, STANDARD[l]) for l in STANDARD}
print('bars measured on his characters:', sorted(measured))
diff = {l: (measured[l], STANDARD[l]) for l in measured if measured[l] != STANDARD[l]}
print('measured bars that differ from the standard table:', diff)

rows = lua.eval("""(function()
    local QD, D = NS.QData, NS.QuestieData
    local out = {}
    local function npcMap(n) local r = D.npcs[n]; return r and r[4] or nil end
    for id in pairs(D.quests) do
        local q = QD.quest(id)
        if q then
            local z = q.z and q.z > 0 and QD.zone(q.z) or nil
            local maps = {}
            local start = q.sn and q.sn[1] and npcMap(q.sn[1]) or nil
            local finish = q.fn and q.fn[1] and npcMap(q.fn[1]) or nil
            local objs = {}
            local ok, cands = pcall(QD.candidates, q)
            for _, c in ipairs(ok and cands or {}) do
                for _, s in ipairs(c.spots or {}) do if s.map then objs[s.map] = true end end
            end
            local ol = {}
            for m in pairs(objs) do ol[#ol + 1] = m end
            out[#out + 1] = {id = id, n = q.n, l = q.l or 0, r = q.r or 0, x = q.x or 0, zone = z and z.name or nil,
                zmap = z and z.map or nil, start = start, finish = finish, objs = ol,
                rp = q.rp and true or false, class = (q.c or 0) ~= 0, sk = q.sk ~= nil,
                dungeon = QD.dungeonOf(id) ~= nil, fits = QD.fits(id, 1, 8) and true or false,
                p1 = q.p1, pg = q.pg, bf = q.bf, ex = q.ex, isNew = QD.isNew and QD.isNew(id) or false,
                elite = (q.qf and math.floor(q.qf / 64) % 2 == 1) or false}
        end
    end
    return out
end)()""")

quests = []
for r in rows.values():
    q = {k: r[k] for k in ('id', 'n', 'l', 'r', 'x', 'zone', 'zmap', 'start', 'finish', 'rp', 'class', 'sk', 'dungeon', 'fits', 'bf', 'isNew')}
    q['objs'] = list(r['objs'].values()) if r['objs'] else []
    q['p1'] = list(r['p1'].values()) if r['p1'] else []
    q['pg'] = list(r['pg'].values()) if r['pg'] else []
    q['ex'] = list(r['ex'].values()) if r['ex'] else []
    quests.append(q)
byId = {q['id']: q for q in quests}
mapName = {}
for q in quests:
    if q['zmap'] and q['zone']:
        mapName[q['zmap']] = q['zone']

play = [q for q in quests if q['zone'] and not q['rp'] and not q['class'] and not q['sk'] and not q['dungeon'] and q['fits'] and q['l'] > 0]
print(f"{len(quests)} quests in the data; {len(play)} an Alliance human mage can quest (no repeatables, class, profession or dungeon quests)")


def where(q):
    """The maps a quest takes him to besides its own zone: start, objectives, turn-in."""
    out = set()
    for m in [q['start'], q['finish']] + q['objs']:
        if m and m != q['zmap']:
            out.add(m)
    return out


zones = {}
for q in play:
    zones.setdefault(q['zone'], []).append(q)


def pct(vals, p):
    vals = sorted(vals)
    if not vals:
        return 0
    i = min(len(vals) - 1, max(0, int(round(p * (len(vals) - 1)))))
    return vals[i]


table = []
for z, qs in zones.items():
    if len(qs) < 8:
        continue
    levels = [q['l'] for q in qs]
    out = [q for q in qs if where(q)]
    elsewhere = {}
    for q in out:
        for m in where(q):
            elsewhere[mapName.get(m, str(m))] = elsewhere.get(mapName.get(m, str(m)), 0) + 1
    top = sorted(elsewhere.items(), key=lambda kv: -kv[1])[:3]
    table.append({'zone': z, 'n': len(qs), 'lo': pct(levels, 0.1), 'mid': pct(levels, 0.5), 'hi': pct(levels, 0.9),
                  'min': min(levels), 'max': max(levels), 'xp': sum(q['x'] for q in qs), 'out': len(out),
                  'top': ', '.join(f'{k} {v}' for k, v in top), 'new': sum(1 for q in qs if q['isNew'])})
table.sort(key=lambda t: (t['mid'], t['zone']))
print('\nzone | quests | levels 10%-50%-90% (min-max) | quest XP | leave the zone (top places) | Forever new')
for t in table:
    print(f"{t['zone']} | {t['n']} | {t['lo']}-{t['mid']}-{t['hi']} ({t['min']}-{t['max']}) | {t['xp']} | {t['out']} ({t['top']}) | {t['new']}")


# Classic's quest experience by how far above the quest he is (vanilla core: full to +5, then 80/60/40/20%, 10% at +10)
def qxp(x, player, ql):
    d = player - ql
    if d <= 5:
        return x
    return x * {6: 0.8, 7: 0.6, 8: 0.4, 9: 0.2}.get(d, 0.1)


def climb(start_level=1, order_rule='nearest'):
    level, cur = start_level, 0
    done = set()
    log = []
    cleared = set()
    total_quests, gray, left_behind = 0, 0, 0
    while level < 60:
        # the zone to clear next: not cleared, its quests' middle level nearest his level (never far below)
        cands = [t for t in table if t['zone'] not in cleared and t['hi'] >= level]
        if not cands:
            break
        t = min(cands, key=lambda t: (abs(t['mid'] - level), t['mid']))
        cleared.add(t['zone'])
        qs = zones[t['zone']]
        enter = level
        n_here, xp_here, gray_here = 0, 0, 0
        progress = True
        while progress:
            progress = False
            for q in sorted(qs, key=lambda q: (q['r'], q['l'], q['id'])):
                if q['id'] in done or q['r'] > level:
                    continue
                if q['pg'] and not all(p in done for p in q['pg']):
                    continue
                if q['p1'] and not any(p in done for p in q['p1']):
                    continue
                if q['ex'] and any(e in done for e in q['ex']):
                    continue
                if q['bf'] and q['bf'] in done:
                    continue
                gain = qxp(q['x'], level, q['l'])
                if level - q['l'] >= 6:
                    gray_here += 1
                done.add(q['id'])
                n_here += 1
                xp_here += gain
                cur += gain
                while level < 60 and cur >= BARS[level]:
                    cur -= BARS[level]
                    level += 1
                progress = True
        left = sum(1 for q in qs if q['id'] not in done)
        total_quests += n_here
        gray += gray_here
        left_behind += left
        log.append((t['zone'], enter, level, n_here, int(xp_here), gray_here, left))
        if len(log) > 40:
            break
    return log, level, total_quests, gray, left_behind


log, level, n, gray, left = climb()
print('\nSimulated climb, clearing one zone at a time (quest experience only; kills not counted):')
print('zone | level in -> out | quests done | quest XP | done 6+ levels under (reduced XP) | left (too high or chain not met)')
for z, a, b, k, x, g, l in log:
    print(f'{z} | {a} -> {b} | {k} | {x} | {g} | {l}')
print(f'ends at level {level} after {len(log)} zones: {n} quests, {gray} of them 6+ levels under, {left} left behind')
json.dump({'table': table, 'log': log}, open(r'C:\Users\you\AppData\Local\Temp\scratch\zone_study.json', 'w'))
