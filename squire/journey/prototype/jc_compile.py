"""Journey compiler prototype (not the product): Corwin Sparkwright from his saved state, zone visit by zone visit, each routed
in real yards (QuestieDB positions on Shortest Path's map bounds), flights over the flight points he knows, his own kill
times and kill experience from his recorded fights. Writes jc_journey.json for the presentation."""
import json
import math
import random
import statistics
import sys
from pathlib import Path

sys.path.insert(0, r'C:\Users\you\Documents\ArthasForever')
import replay
import lupa

OUT = Path(r'C:\Users\you\AppData\Local\Temp\scratch\jc_journey.json')
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
RACE, CLASS = 7, 8                     # gnome, mage (his identity)
TARGET = 30
RUN = 7.0                              # yd a second (the addon's R.RUN)
FLIGHT_STOP = 20                       # s at each end of a flight (JOURNEY-13)
BOAT = 300                             # s the boat Menethil-Auberdine with its wait (ours, for this sample)
KILLS, ITEMS, ITEM_KILLS, OBJECT = 8, 6, 1.5, 10    # the addon's R.KILLS, R.ITEMS, R.ITEM_KILLS, R.OBJECT
TALK = 8                               # s at a giver or finisher (ours)
SHARE = 0.5                            # a quest stays in only at half the visit's middle rate or better (R.SHARE)

def py(o):
    if type(o).__name__ == '_LuaTable':
        keys = list(o.keys())
        if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
            return [py(o[k]) for k in sorted(keys)]
        return {k: py(v) for k, v in o.items()}
    return o

lua = replay.core_runtime(quest_data=True, strict=False)
env = replay.load_saved(lua, str(replay.SAVED))
db = env['ArthasForever2DB']
facts = db['facts']

# --- his state
ident = facts['identity'][ME]['v']
level = int(ident['level'])
need1 = int(facts['levelPlan'][ME]['v']['need1'])
_qd = db['questsDone'][ME]['ids']
done = set(int(v) for v in _qd.values()) if not any(isinstance(v, bool) for v in _qd.values()) else set(int(k) for k in _qd.keys())
logq = {}
for e in facts['quests'][ME]['v']['quests'].values():
    objs = [py(o) for o in (e['objs'] or {}).values()] if e['objs'] else []
    left = 1.0
    need = sum(int(o.get('need') or 1) for o in objs)
    have = sum(min(int(o.get('need') or 1), int(o.get('have') or 0) if not o.get('done') else int(o.get('need') or 1)) for o in objs)
    if need:
        left = max(0.0, (need - have) / need)
    logq[int(e['id'])] = {'complete': bool(e['complete']), 'left': 0.0 if e['complete'] else left, 'title': str(e['title'])}
known = set(k for k, v in facts['flights'][ME]['v']['known'].items() if v)
where = facts['where'][ME]['v']
pace = db['pace'][ME]

STANDARD = {20: 23200, 21: 25200, 22: 27300, 23: 29400, 24: 31700, 25: 34000, 26: 36400, 27: 38900, 28: 41400, 29: 44300, 30: 47400}
bars = dict(STANDARD)
for _, d in db['pace'].items():
    for lv, m in (d['xpMax'] or {}).items():
        bars[int(lv)] = int(m)
xp = bars[level] - need1

# his kills: the time from one kill to the next out in the field (fighting, looting, resting, walking to the next) and
# the experience a kill paid by how far the mob was above or below him (as a share of a same-level kill)
fights = sorted((py(f) for f in pace['fights'].values()), key=lambda f: f['t'])
cycles, ratio = [], {}
prev = None
for f in fights:
    if f.get('k', 0) >= 1:
        if prev is not None and 0 < f['t'] - prev <= 120:
            cycles.append(f['t'] - prev)
        prev = f['t']
        tg = str(f.get('tg') or '')
        if ':' in tg and f.get('x', 0) > 0:
            try:
                ml = int(tg.rsplit(':', 1)[1])
            except ValueError:
                continue
            g = ml - int(f['lv'])
            ratio.setdefault(g, []).append(f['x'] / (5 * int(f['lv']) + 45) / f['k'])
CYCLE = statistics.median(cycles[-300:]) if cycles else 45
RATIO = {g: statistics.median(v) for g, v in ratio.items() if len(v) >= 5}
print(f'his kills: {len(cycles)} kill-to-kill gaps, median {CYCLE:.0f} s; kill xp share by gap: '
      + ', '.join(f'{g:+d}: {RATIO[g]:.2f}' for g in sorted(RATIO)))

def kill_xp(lvl, mob):
    g = int(round(mob - lvl))
    if g in RATIO:
        r = RATIO[g]
    else:
        near = min(RATIO, key=lambda k: abs(k - g)) if RATIO else 0
        r = RATIO.get(near, 1.0)
    return max(0.0, r) * (5 * lvl + 45)

# --- the map bounds (Shortest Path's Data/Zones.lua: world yards per uiMap)
spf = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ShortestPathForever\Data')
from lupa.lua51 import LuaRuntime as LR
L2 = LR(unpack_returned_tuples=True)
ns = L2.eval('{}')
L2.eval('function(src) return assert(loadstring(src, "zones")) end')((spf / 'Zones.lua').read_text(encoding='utf-8'))('SPF', ns)
ZB = {}
for m, z in ns['Zones'].items():
    if z['minX'] is not None:
        ZB[int(m)] = (int(z['map']), float(z['minX']), float(z['minY']), float(z['maxX']), float(z['maxY']))

def world(m, x, y):
    b = ZB.get(m)
    if not b:
        return None
    c, minX, minY, maxX, maxY = b
    return (c, maxX - y * (maxX - minX), maxY - x * (maxY - minY))

def onmap(m, w):
    """A world point as 0-1 x, y on map m (outside 0-1 when off it)."""
    c, minX, minY, maxX, maxY = ZB[m]
    return ((maxY - w[2]) / (maxY - minY), (maxX - w[1]) / (maxX - minX))

# --- flights over his known points (Data/TaxiData.lua)
L3 = LR(unpack_returned_tuples=True)
ns3 = L3.eval('{}')
L3.eval('function(src) return assert(loadstring(src, "taxi")) end')(
    Path(r'C:\Users\you\Documents\ArthasForever\AddOns\ArthasForever2\Data\TaxiData.lua').read_text(encoding='utf-8'))('AF', ns3)
TD = ns3['TaxiData']
nodes = {}
for nid, n in TD['nodes'].items():
    if (n[5] in (None, 'A')):
        nodes[int(nid)] = {'c': int(n[1]), 'wx': float(n[2]), 'wy': float(n[3]), 'name': str(n[4])}
hops = [(int(h[1]), int(h[2]), int(h[3])) for h in TD['paths'].values()]

def flight_table(names):
    ids = [i for i, n in nodes.items() if n['name'] in names]
    F = {a: {a: 0} for a in ids}
    for a, b, s in hops:
        if a in F and b in F and (b not in F[a] or s < F[a][b]):
            F[a][b] = s
    for k in ids:
        for i in ids:
            if k in F[i]:
                for j, kj in F[k].items():
                    if j in ids and (j not in F[i] or F[i][k] + kj < F[i][j]):
                        F[i][j] = F[i][k] + kj
    return ids, F

_FT_CACHE = {}
def set_known(ks):
    global FIDS, FT, CURKEY
    key = frozenset(ks)
    if key not in _FT_CACHE:
        _FT_CACHE[key] = flight_table(key)
    FIDS, FT = _FT_CACHE[key]
    CURKEY = key
CURKEY = None
set_known(known)

def dist(a, b):
    return math.hypot(a[1] - b[1], a[2] - b[2])

MENETHIL, AUBERDINE = world(1437, 0.05, 0.60), world(1439, 0.325, 0.435)

def leg(a, b, detail=False):
    """Seconds from a to b (world points): the walk, or a flight between his known points, a boat across the sea."""
    if a is None or b is None:
        return (180, 'unknown') if detail else 180
    if a[0] != b[0]:
        dock_a, dock_b = (MENETHIL, AUBERDINE) if a[0] == 0 else (AUBERDINE, MENETHIL)
        s = leg(a, dock_a) + BOAT + leg(dock_b, b)
        return (s, 'boat') if detail else s
    best, how = dist(a, b) / RUN, ('walk',)
    near_a = sorted((dist(a, (nodes[i]['c'], nodes[i]['wx'], nodes[i]['wy'])), i) for i in FIDS if nodes[i]['c'] == a[0])[:3]
    near_b = sorted((dist(b, (nodes[i]['c'], nodes[i]['wx'], nodes[i]['wy'])), i) for i in FIDS if nodes[i]['c'] == b[0])[:3]
    for da, ia in near_a:
        for db_, ib in near_b:
            if ia != ib and ib in FT[ia]:
                s = da / RUN + FLIGHT_STOP + FT[ia][ib] + FLIGHT_STOP + db_ / RUN
                if s < best:
                    best, how = s, ('flight', nodes[ia]['name'], nodes[ib]['name'], FT[ia][ib])
    return (best, how) if detail else best

# --- the quests (Lua: QuestieDB through the addon's own Core/QuestData.lua)
raw = py(lua.eval(f"""(function()
    local QD, D = NS.QData, NS.QuestieData
    local out = {{}}
    local function pos(n) local r = D.npcs[n]; if r and r[4] and r[5] then return {{r[4], r[5] / 100, r[6] / 100, r[1]}} end end
    for id in pairs(D.quests) do
        local q = QD.quest(id)
        if q and QD.fits(id, {RACE}, {CLASS}) and not q.rp and not q.sk then
            local c = {{}}
            local ok, cs = pcall(QD.candidates, q)
            for _, o in ipairs(ok and cs or {{}}) do
                local sp = {{}}
                for i, s in ipairs(o.spots or {{}}) do if i <= 40 and s.map then sp[#sp + 1] = {{s.map, s.x, s.y}} end end
                local cnt
                if o.kind == 'item' and q.ic then for _, idd in ipairs(o.ids or {{}}) do cnt = cnt or q.ic[idd] end end
                c[#c + 1] = {{kind = o.kind, name = o.name, lvl = o.lvl, elite = o.elite and true or false, spots = sp, count = cnt}}
            end
            local z = q.z and q.z > 0 and QD.zone(q.z) or nil
            out[#out + 1] = {{id = id, n = q.n, l = q.l or 0, r = q.r or 0, x = q.x or 0, zone = z and z.name or false,
                start = q.sn and q.sn[1] and pos(q.sn[1]) or false, startNpc = q.sn and q.sn[1] or false,
                finish = q.fn and q.fn[1] and pos(q.fn[1]) or false, objs = c,
                p1 = q.p1 or false, pg = q.pg or false, ex = q.ex or false, bf = q.bf or false,
                dungeon = QD.dungeonOf(id) or false, class = (q.c or 0) ~= 0, elite = QD.elite(id) and true or false}}
        end
    end
    return out
end)()"""))
Q = {q['id']: q for q in raw}
print(f'{len(Q)} quests open to a gnome mage; {sum(1 for q in raw if q["dungeon"])} of them dungeon quests')
sample = next(q for q in raw if q['objs'] and q['objs'][0]['spots'])
print('a spot:', sample['objs'][0]['spots'][0])

def wpt(p):
    return world(int(p[0]), float(p[1]), float(p[2])) if p else None

FMS = py(lua.eval("""(function()
    local D, F = NS.QuestieData, NS.Find
    local bit = D.flags.FLIGHT_MASTER
    local out = {}
    for npc, r in pairs(D.npcs) do
        if r[7] and math.floor(r[7] / bit) % 2 == 1 and tostring(r[3]):find('A') and r[4] then
            out[#out + 1] = {npc = npc, name = r[1], map = r[4], x = r[5] / 100, y = r[6] / 100}
        end
    end
    return out end)()"""))
for f in FMS:
    w = world(f['map'], f['x'], f['y'])
    f['w'] = w
    best = None
    for i, n in nodes.items():
        if w and n['c'] == w[0]:
            d = dist(w, (n['c'], n['wx'], n['wy']))
            if d <= 150 and (best is None or d < best[0]):
                best = (d, n['name'])
    f['node'] = best[1] if best else None

# --- availability
def prereq_ok(q, finished):
    if q['pg'] and not all(p in finished for p in q['pg']):
        return False
    if q['p1'] and not any(p in finished for p in q['p1']):
        return False
    if q['ex'] and any(e in finished for e in q['ex']):
        return False
    if q['bf'] and (q['bf'] in finished or q['bf'] in logq):
        return False
    return True

def objective_points(q, near):
    """Each objective at its spot nearest to `near` (a world point)."""
    pts = []
    for o in q['objs']:
        best = None
        for s in (o.get('spots') or []):
            w = wpt(s)
            if w and near and w[0] == near[0]:
                d = dist(w, near)
                if best is None or d < best[0]:
                    best = (d, w, s)
            elif w and best is None:
                best = (1e9, w, s)
        if best:
            kind = o.get('kind')
            n = (o.get('count') or ITEMS) * ITEM_KILLS if kind == 'item' else (KILLS if kind == 'monster' else (o.get('count') or ITEMS))
            secs = n * CYCLE if kind in ('monster', 'item') else n * OBJECT
            kills = n if kind in ('monster', 'item') else 0
            pts.append({'w': best[1], 'spot': best[2], 'name': o.get('name', ''), 'kind': kind, 'secs': secs, 'kills': kills,
                        'mob': o.get('lvl') or q['l'], 'elite': o.get('elite')})
    return pts

# --- a visit's route: stops with precedence (pick before its objectives before its turn-in), cheapest insertion then
# moves of single stops and runs of two or three wherever they make the route quicker
def route_len(order, start):
    t, at = 0.0, start
    for s in order:
        t += leg(at, s['w']) + s['work']
        at = s['w']
    return t

MEMO = {}
def L(a, b):
    k = (CURKEY, a, b)
    v = MEMO.get(k)
    if v is None:
        v = leg(a, b)
        MEMO[k] = v
    return v

def total(order, start):
    t, at = 0.0, start
    for s in order:
        t += L(at, s['w']) + s['work']
        at = s['w']
    return t

def valid(order):
    seen = {}
    for i, s in enumerate(order):
        seen.setdefault(s['q'], []).append(s['kind'])
    for i, s in enumerate(order):
        pass
    pos = {}
    for i, s in enumerate(order):
        pos.setdefault((s['q'], s['kind']), []).append(i)
    for (q, kind), idx in pos.items():
        if kind == 'obj':
            if (q, 'pick') in pos and max(pos[(q, 'pick')]) > min(idx):
                return False
            if (q, 'turn') in pos and min(pos[(q, 'turn')]) < max(idx):
                return False
        if kind == 'turn' and (q, 'pick') in pos and max(pos[(q, 'pick')]) > min(idx):
            return False
    return True

def insert_quest(order, stops, start):
    best = None
    # stops in their order: each at its cheapest place after the one before
    base = order
    for first in range(len(base) + 1):
        trial = base[:first] + [stops[0]] + base[first:]
        at = first + 1
        ok = True
        for s in stops[1:]:
            bi, bc = None, None
            for i in range(at, len(trial) + 1):
                t2 = trial[:i] + [s] + trial[i:]
                c = total(t2, start)
                if bc is None or c < bc:
                    bi, bc = i, c
            trial = trial[:bi] + [s] + trial[bi:]
            at = bi + 1
        c = total(trial, start)
        if best is None or c < best[0]:
            best = (c, trial)
    return best[1], best[0]

def improve(order, start, passes=8):
    cur = total(order, start)
    for _ in range(passes):
        gained = False
        for k in (1, 2, 3):
            i = 0
            while i + k <= len(order):
                block = order[i:i + k]
                rest = order[:i] + order[i + k:]
                best = None
                for j in range(len(rest) + 1):
                    if j == i:
                        continue
                    t2 = rest[:j] + block + rest[j:]
                    if not valid(t2):
                        continue
                    c = total(t2, start)
                    if c < cur - 1 and (best is None or c < best[0]):
                        best = (c, t2)
                if best:
                    cur, order = best
                    gained = True
                i += 1
        if not gained:
            break
    return order, cur

def stops_for(q, start_pt, inlog):
    out = []
    s = wpt(q['start'])
    if not inlog:
        if not s:
            return None
        out.append({'q': q['id'], 'kind': 'pick', 'w': s, 'work': TALK, 'title': q['n'], 'who': q['start'][3] if q['start'] else '',
                    'map': int(q['start'][0])})
    near = s or start_pt
    lq = logq.get(q['id'])
    if not (lq and lq['complete']):
        share = lq['left'] if lq else 1.0
        for o in objective_points(q, near):
            out.append({'q': q['id'], 'kind': 'obj', 'w': o['w'], 'work': o['secs'] * share, 'title': q['n'], 'what': o['name'],
                        'kills': o['kills'] * share, 'mob': o['mob'], 'okind': o.get('kind'), 'map': int(o['spot'][0])})
    f = wpt(q['finish'])
    if f:
        out.append({'q': q['id'], 'kind': 'turn', 'w': f, 'work': TALK, 'title': q['n'], 'who': q['finish'][3] if q['finish'] else '',
                    'map': int(q['finish'][0])})
    return out

def quest_xp(q, lvl):
    d = lvl - q['l']
    f = 1.0 if d <= 5 else {6: 0.8, 7: 0.6, 8: 0.4, 9: 0.2}.get(d, 0.1)
    return q['x'] * f

def map_of(w):
    """The map a world point falls on, smallest box first (a capital before its zone)."""
    best = None
    for m, (c, minX, minY, maxX, maxY) in ZB.items():
        if c == w[0] and minX <= w[1] <= maxX and minY <= w[2] <= maxY:
            area = (maxX - minX) * (maxY - minY)
            if best is None or area < best[0]:
                best = (area, m)
    return best[1] if best else None

MAPNAME = py(lua.eval('''(function() local out = {}
    for id in pairs(NS.QuestieData.zones) do
        local z = NS.QData.zone(id)
        if z and z.map and z.name and (not out[z.map] or #z.name < #out[z.map]) then out[z.map] = z.name end
    end
    return out end)()'''))
MAPNAME = {int(k): v for k, v in MAPNAME.items()}

def simulate(order, lvl, cur):
    """Walk the route: arrival times, his level at each stop, the experience."""
    t, at = 0.0, None
    out = []
    for s in order:
        tl = 0 if at is None else L(at, s['w'])
        t += tl
        gain = 0
        q = Q.get(s['q'])
        if q is None:
            pass
        elif s['kind'] == 'obj':
            gain = s.get('kills', 0) * kill_xp(lvl, s.get('mob') or q['l'])
        elif s['kind'] == 'turn':
            gain = quest_xp(q, lvl)
        cur += gain
        while lvl < 60 and cur >= bars.get(lvl, 50000):
            cur -= bars.get(lvl, 50000)
            lvl += 1
        t += s['work']
        out.append({'t': t, 'travel': tl, 'lvl': lvl, 'gain': gain})
        at = s['w']
    return out, lvl, cur

# --- the journey
_lk = next(n for n in nodes.values() if n['name'] == 'Lakeshire, Redridge')
here = (_lk['c'], _lk['wx'], _lk['wy'])            # his file says Redridge, Lake Everstill, with no coordinates: Lakeshire
here_map = 1433


def anchor_of(q, inlog, lq):
    if not inlog and q['start']:
        return int(q['start'][0])
    if inlog:
        if lq and lq['complete'] and q['finish']:
            return int(q['finish'][0])
        if q['objs'] and q['objs'][0].get('spots'):
            return int(q['objs'][0]['spots'][0][0])
        if q['finish']:
            return int(q['finish'][0])
    return None


def doable_now(lvl, finished, inplan, log):
    out = []
    for q in raw:
        qid = q['id']
        if qid in finished or qid in inplan or q['dungeon']:
            continue
        inlog = qid in log
        if q['elite'] or any(o.get('elite') for o in (q['objs'] or [])):
            continue                     # an elite's quest is carried (a group, a dungeon, or later), never planned solo
        if not inlog and (q['r'] > lvl or not prereq_ok(q, finished) or lvl - q['l'] >= 6 or q['l'] > lvl + 2):
            continue
        out.append((q, inlog))
    return out


def offers_from(here, lvl, finished, inplan, log):
    byzone = {}
    for q, inlog in doable_now(lvl, finished, inplan, log):
        m = anchor_of(q, inlog, log.get(q['id']))
        if m and m in ZB and m not in (1453, 1455, 1457):
            byzone.setdefault(m, []).append((q, inlog))
    offers = []
    for m, items in byzone.items():
        order, rates, xp_sum = [], [], 0
        for q, inlog in sorted(items, key=lambda it: (not it[1], -it[0]['x'])):
            st = stops_for(q, here, inlog)
            if not st:
                continue
            base = total(order, here) if order else 0
            trial, c = insert_quest(order, st, here)
            g = quest_xp(q, lvl) + sum(s.get('kills', 0) * kill_xp(lvl, s.get('mob') or q['l']) for s in st if s['kind'] == 'obj')
            rate = g / max(30, c - base) * 3600
            if not rates or rate >= SHARE * statistics.median(rates):
                order, xp_sum = trial, xp_sum + g
                rates.append(rate)
        if order:
            secs = total(order, here)
            offers.append({'score': xp_sum / max(60, secs) * 3600, 'm': m, 'order': order, 'xp': xp_sum, 'secs': secs,
                           'cont': ZB[m][0]})
    return offers


def after(o, lvl, cur, finished, inplan, log):
    sim, l2, c2 = simulate(o['order'], lvl, cur)
    fin = finished | {s['q'] for s in o['order'] if s['kind'] == 'turn'}
    ip = inplan | {s['q'] for s in o['order']}
    lg = {k: v for k, v in log.items() if k not in fin}
    return o['order'][-1]['w'], l2, c2, fin, ip, lg


def choose(here, lvl, cur, finished, inplan, log):
    """The next visit, looking one visit further: the pair of visits with the most experience an hour (a trip across
    the sea pays for both); another continent only for 25% more an hour."""
    offers = offers_from(here, lvl, finished, inplan, log)
    if not offers:
        return None
    big = [o for o in offers if o['xp'] >= 0.25 * bars.get(lvl, 30000)] or offers
    same = [o for o in big if o['cont'] == here[0]]
    other = [o for o in big if o['cont'] != here[0]]
    there = sum(o['xp'] for o in other)
    if same and other:
        best_same = max(o['score'] for o in same)
        best_other = max(o['score'] for o in other)
        if not (there >= bars.get(lvl, 30000) and best_other >= 1.25 * best_same):
            big = same
    top = sorted(big, key=lambda o: -o['score'])[:6]
    best = None
    for o in top:
        h2, l2, c2, f2, i2, lg2 = after(o, lvl, cur, finished, inplan, log)
        nxt = offers_from(h2, l2, f2, i2, lg2)
        nbig = [n for n in nxt if n['xp'] >= 0.25 * bars.get(l2, 30000)] or nxt
        n_best = max(nbig, key=lambda n: n['xp'] / max(60, n['secs'])) if nbig else None
        xp2 = o['xp'] + (n_best['xp'] if n_best else 0)
        secs2 = o['secs'] + (n_best['secs'] if n_best else 0)
        pair = xp2 / max(60, secs2) * 3600
        bias = 1.0
        if best is None or pair * bias > best[0]:
            best = (pair * bias, o)
    return best[1]


def learn_flights(order, m):
    """JOURNEY-16: each flight path of this map he passes within 500 yd of: learned there (a step), and flown from then on."""
    global FIDS, FT
    added = []
    for f in FMS:
        if not f['node'] or f['node'] in known or not f['w'] or f['map'] != m:
            continue
        best = None
        for i, s in enumerate(order):
            if s['w'][0] == f['w'][0]:
                d = dist(s['w'], f['w'])
                if d <= 500 and (best is None or d < best[0]):
                    best = (d, i)
        if best is None:
            continue
        order.insert(best[1] + 1, {'q': -1, 'kind': 'learn', 'w': f['w'], 'work': TALK, 'title': 'the flight path',
                                   'who': f['name'], 'node': f['node'], 'map': m})
        known.add(f['node'])
        added.append(f['node'])
    if added:
        set_known(known)
    return added


ZONE_FMS = {}
for f in FMS:
    if f['node']:
        ZONE_FMS.setdefault(f['map'], set()).add(f['node'])

def to_target(lvl, cur):
    return sum(bars.get(l, 50000) for l in range(lvl, TARGET)) - cur

BEAM, BRANCH, DEPTH = 5, 4, 40
start_state = {'t': 0.0, 'lvl': level, 'cur': xp, 'here': here, 'finished': set(done), 'inplan': set(), 'log': dict(logq),
               'known': set(known), 'path': [], 'gained': 0.0}
beam, done_states = [start_state], []
for depth in range(DEPTH):
    children = []
    for st in beam:
        set_known(st['known'])
        offers = offers_from(st['here'], st['lvl'], st['finished'], st['inplan'], st['log'])
        if not offers:
            continue
        big = [o for o in offers if o['xp'] >= 0.25 * bars.get(st['lvl'], 30000)] or offers
        for o in sorted(big, key=lambda o: -o['score'])[:BRANCH]:
            sim, l2, c2 = simulate(o['order'], st['lvl'], st['cur'])
            fin = st['finished'] | {x['q'] for x in o['order'] if x['kind'] == 'turn'}
            ch = {'t': st['t'] + o['secs'], 'lvl': l2, 'cur': c2, 'here': o['order'][-1]['w'], 'finished': fin,
                  'inplan': st['inplan'] | {x['q'] for x in o['order']}, 'log': {k: v for k, v in st['log'].items() if k not in fin},
                  'known': st['known'] | ZONE_FMS.get(o['m'], set()), 'path': st['path'] + [(o['m'], o['order'])],
                  'gained': st['gained'] + sum(r['gain'] for r in sim)}
            (done_states if l2 >= TARGET else children).append(ch)
    if not children:
        break
    for ch in children:
        rate = ch['gained'] / max(600, ch['t'])
        ch['proj'] = ch['t'] + to_target(ch['lvl'], ch['cur']) / max(rate, 1e-6)
    beam = sorted(children, key=lambda c: c['proj'])[:BEAM]
    print(f"search depth {depth + 1}: {len(children)} journeys weighed, best so far reaches {TARGET} in about "
          f"{beam[0]['proj'] / 3600:.1f} h ({' > '.join(MAPNAME.get(m, str(m)) for m, _ in beam[0]['path'])})")
    if done_states and min(d['t'] for d in done_states) <= beam[0]['proj']:
        break
best_state = min(done_states, key=lambda d: d['t']) if done_states else beam[0]
print(f"chosen: level {best_state['lvl']} in {best_state['t'] / 3600:.1f} h: "
      + ' > '.join(MAPNAME.get(m, str(m)) for m, _ in best_state['path']))
set_known(known)

journey = []
finished = set(done)
inplan = set()
lvl, cur = level, xp
print(f'start: level {lvl}, {cur} of {bars[lvl]} xp, at {where["zone"]} ({where["sub"]})')
for m, order in best_state['path']:
    if lvl >= TARGET:
        break
    order = [dict(x) for x in order]
    order, secs = improve(order, here)
    # quests the visit opens on this map (their chain done, his level reached) join it where they cost least
    for _ in range(3):
        sim, l2, _c = simulate(order, lvl, cur)
        fin2 = finished | {s['q'] for s in order if s['kind'] == 'turn'}
        added = False
        base_rate = sum(quest_xp(Q[x['q']], lvl) for x in order if x['kind'] == 'turn' and x['q'] in Q) / max(60, total(order, here)) * 3600
        for q in raw:
            qid = q['id']
            if qid in fin2 or qid in inplan or any(s['q'] == qid for s in order) or q['dungeon'] or q['elite']:
                continue
            if not (q['start'] and int(q['start'][0]) == m) or q['r'] > l2 or not prereq_ok(q, fin2) or l2 - q['l'] >= 6 \
                    or q['l'] > l2 + 2:
                continue
            st = stops_for(q, here, False)
            if not st:
                continue
            base = total(order, here)
            trial, c = insert_quest(order, st, here)
            g = quest_xp(q, l2) + sum(s.get('kills', 0) * kill_xp(l2, s.get('mob') or q['l']) for s in st if s['kind'] == 'obj')
            if valid(trial) and g / max(30, c - base) * 3600 >= SHARE * base_rate:
                order, added = trial, True
        if not added:
            break
        order, secs = improve(order, here, passes=4)
    order = [x for x in order if x['q'] < 0 or x['q'] not in finished]      # done by an earlier visit's additions
    if not any(x['kind'] != 'learn' for x in order):
        continue
    learned = learn_flights(order, m)
    # dungeon quests picked up on the way: a giver within 60 yd of a stop of this visit (the run is his own time)
    carry = []
    for q in raw:
        if q['dungeon'] and q['id'] not in finished and q['id'] not in logq and q['id'] not in inplan and q['start'] \
                and q['r'] <= lvl + 3 and lvl - q['l'] < 6 and prereq_ok(q, finished):
            s = wpt(q['start'])
            for i, st in enumerate(order):
                if s and st['w'][0] == s[0] and dist(st['w'], s) <= 60:
                    carry.append((i, q))
                    break
    for i, q in sorted(carry, key=lambda c: -c[0]):
        order.insert(i + 1, {'q': q['id'], 'kind': 'pick', 'w': wpt(q['start']), 'work': TALK, 'title': q['n'],
                             'who': q['start'][3], 'dungeon': q['dungeon'], 'map': int(q['start'][0])})
    first_leg, how = leg(here, order[0]['w'], detail=True)
    sim, lvl2, cur2 = simulate(order, lvl, cur)
    for r in sim:
        r['t'] += first_leg
    steps = []
    for s, r in zip(order, sim):
        x, y = onmap(m, s['w'])
        sm = s.get('map')
        steps.append({'kind': s['kind'], 'q': s['q'], 'title': s['title'], 'who': s.get('who', ''), 'what': s.get('what', ''),
                      'x': round(x, 4), 'y': round(y, 4), 'map': MAPNAME.get(sm, str(sm)), 'off': sm != m,
                      't': round(r['t']), 'travel': round(r['travel']), 'lvl': r['lvl'], 'gain': round(r['gain']),
                      'dungeon': s.get('dungeon') or None, 'node': s.get('node')})
    travel = sum(r['travel'] for r in sim) + first_leg
    span = sim[-1]['t'] if sim else 0
    gained = sum(r['gain'] for r in sim)
    fms = [{'name': f['name'], 'node': f['node'], 'x': round(onmap(m, f['w'])[0], 4), 'y': round(onmap(m, f['w'])[1], 4),
            'known': f['node'] in known if f['node'] else False}
           for f in FMS if f['w'] and f['map'] == m]
    v = {'n': len(journey) + 1, 'map': m, 'zone': MAPNAME.get(m, str(m)), 'lvlIn': lvl, 'lvlOut': lvl2, 'mins': round(span / 60),
         'arrive': {'secs': round(first_leg), 'how': list(how) if isinstance(how, tuple) else [how],
                    'from': MAPNAME.get(here_map, '?')},
         'xp': round(gained), 'xpHour': round(gained / max(1, span) * 3600), 'runShare': round(travel / max(1, span), 2),
         'quests': len({s['q'] for s in order if s['q'] > 0}), 'steps': steps, 'fms': fms, 'learned': learned,
         'dungeonPicks': [q['n'] for _, q in carry]}
    if journey and journey[-1]['map'] == m:                     # the same zone again: one visit
        prev = journey[-1]
        base = prev['steps'][-1]['t'] if prev['steps'] else 0
        for st in steps:
            st['t'] += base
        prev['steps'] += steps
        prev['lvlOut'], prev['xp'], prev['quests'] = lvl2, prev['xp'] + v['xp'], prev['quests'] + v['quests']
        prev['mins'] = round(prev['steps'][-1]['t'] / 60)
        prev['xpHour'] = round(prev['xp'] / max(1, prev['steps'][-1]['t']) * 3600)
        v = prev
    else:
        journey.append(v)
    print(f"visit {v['n']}: {v['zone']} {v['lvlIn']} -> {lvl2}, {v['quests']} quests, {len(v['steps'])} steps, {v['mins']} min, "
          f"{v['xpHour']} xp/h, running {int(v['runShare'] * 100)}%, arrive by {how[0] if isinstance(how, tuple) else how} "
          f"({round(first_leg / 60)} min), learned {learned}, dungeon pickups {[q['n'] for _, q in carry]}")
    for s in order:
        if s['q'] > 0:
            inplan.add(s['q'])
            if s['kind'] == 'turn':
                finished.add(s['q'])
                logq.pop(s['q'], None)
    here, here_map = order[-1]['w'], order[-1].get('map')
    lvl, cur = lvl2, cur2

json.dump({'char': 'Corwin Sparkwright', 'start': {'level': level, 'zone': str(where['zone']), 'sub': str(where['sub'])},
           'cycle': round(CYCLE), 'known': sorted(known), 'journey': journey}, OUT.open('w'), indent=1)
print('wrote', OUT)
