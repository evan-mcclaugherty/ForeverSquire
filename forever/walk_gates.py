"""ROUTE-27a (12-15: "no just start tracking where i walk"): the ways in the app learns from the walks ForeverSquire
records (ROUTE-27, forever/walks.py). Forever's client gives no heights (12-14), so a way in is learned from where his
walks come together, not from slopes.

A trip is a walk the To do led to one target (the recorder's chunks joined) that reached it. Two trips to one place
(targets within SAME_TARGET) from starts in different directions (SPREAD degrees apart, seen from the place), one of them
having gone well around (DETOUR), that walked the same way in for a stretch (RUN points within TOL of each other),
somewhere GATE_MIN..GATE_MAX yd from the place: the outer end of that shared stretch is the place's way in. Where the
ground is open, walks from different sides only meet at the place itself, so nothing is learned there; a pit or a
hilltop camp with one path is where they join. Each way in is {map, x, y (percent, the zone's map), to: {map, x, y}, n
(trips through it), id}, what the game's Way in module leads to first (ROUTE-25). Cities teach none (their walls and
canals are no way in to a quest)."""
import math

ARRIVE = 40          # yd: a trip that ends this near its target reached it (Way in's W.NEAR)
MIN_STRAIGHT = 80    # yd: a trip that starts nearer than this teaches nothing
DETOUR = 1.4         # a trip walking 40% more than the straight line went around something
JOIN = 60            # yd: a chunk starting this near where the one before ended goes on the same walk
TOL = 15             # yd: two walks this near each other walked the same way
RUN = 3              # points in a row (about 24 yd) walked the same way: a shared stretch, not a crossing
GATE_MIN = 30        # yd: a meeting this near the place is the place itself
GATE_MAX = 250       # yd: further out, a meeting is the road there, not the way in
SAME_TARGET = 40     # yd: targets this near are one place (Way in's W.NEAR)
SAME_GATE = 30       # yd: ways in this near are one
SPREAD = 45          # degrees between two trips' starts, seen from the place, for them to come from different sides
CITIES = {1453, 1454, 1455, 1456, 1457, 1458}     # the planner's CAPITALS


def _d(a, b):
    return math.hypot(a[0] - b[0], a[1] - b[1])


def trips(chunks):
    """The chunks joined into trips: one character's walk toward one target, chunk after chunk, kept when it reached
    the target. Each is {key, c, target: (x, y), pts: [(x, y)]}."""
    out, cur = [], None
    for ch in chunks:
        pts = [(p[1], p[2]) for p in ch['pts']]
        if not pts:
            continue
        tgt = (ch['tx'], ch['ty']) if ch.get('tx') is not None and ch.get('ty') is not None else None
        if (cur is not None and tgt is not None and cur['target'] is not None and cur['key'] == ch['key']
                and cur['c'] == ch['c'] and _d(cur['target'], tgt) <= 5 and _d(cur['pts'][-1], pts[0]) <= JOIN):
            cur['pts'].extend(pts)
            continue
        cur = {'key': ch['key'], 'c': ch['c'], 'target': tgt, 'pts': list(pts)}
        out.append(cur)
    return [t for t in out if t['target'] is not None and len(t['pts']) >= 3
            and _d(t['pts'][-1], t['target']) <= ARRIVE and _d(t['pts'][0], t['target']) >= MIN_STRAIGHT]


def _walked(pts):
    return sum(_d(pts[i], pts[i + 1]) for i in range(len(pts) - 1))


def _bearing(frm, to):
    return math.degrees(math.atan2(frm[1] - to[1], frm[0] - to[0])) % 360


def _apart(a, b):
    x = abs(a - b) % 360
    return min(x, 360 - x)


def _grid(pts):
    g = {}
    for p in pts:
        g.setdefault((int(p[0] // TOL), int(p[1] // TOL)), []).append(p)
    return g


def _near(g, p):
    cx, cy = int(p[0] // TOL), int(p[1] // TOL)
    for i in (cx - 1, cx, cx + 1):
        for j in (cy - 1, cy, cy + 1):
            for q in g.get((i, j), ()):
                if _d(p, q) <= TOL:
                    return True
    return False


def meeting(a, b, target):
    """Where trips a and b walked the same way in: the outer end (from the place) of their shared stretches
    GATE_MIN..GATE_MAX yd out, as (x, y); None where they only meet at the place."""
    g = _grid(b['pts'])
    best, run, run_far = None, 0, None
    for p in a['pts']:
        if _near(g, p):
            run += 1
            d = _d(p, target)
            if GATE_MIN <= d <= GATE_MAX and (run_far is None or d > _d(run_far, target)):
                run_far = p
            if run >= RUN and run_far is not None and (best is None or _d(run_far, target) > _d(best, target)):
                best = run_far
        else:
            run, run_far = 0, None
    return best


def learn(chunks, world):
    """The ways in his walks teach (see the module's note). `world` turns a world point into a map's percent: it has
    map_of((c, x, y)) and onmap(map, (c, x, y)) (squire_journey.World's)."""
    places = []                                      # {'c', 'target', 'trips': [...]}
    for t in trips(chunks):
        for p in places:
            if p['c'] == t['c'] and _d(p['target'], t['target']) <= SAME_TARGET:
                p['trips'].append(t)
                break
        else:
            places.append({'c': t['c'], 'target': t['target'], 'trips': [t]})
    out = []
    for p in places:
        tgt, ts = p['target'], p['trips']
        m = world.map_of((p['c'], tgt[0], tgt[1]))
        if m is None or m in CITIES:
            continue
        gates = []                                   # [(x, y), trips through it]
        for i in range(len(ts)):
            for j in range(i + 1, len(ts)):
                a, b = ts[i], ts[j]
                if _apart(_bearing(a['pts'][0], tgt), _bearing(b['pts'][0], tgt)) < SPREAD:
                    continue
                if not any(_walked(t['pts']) >= DETOUR * _d(t['pts'][0], tgt) for t in (a, b)):
                    continue
                g = meeting(a, b, tgt)
                if g is None:
                    continue
                for e in gates:
                    if _d(e[0], g) <= SAME_GATE:
                        e[1].update((i, j))
                        break
                else:
                    gates.append([g, {i, j}])
        for g, who in gates:
            x, y = world.onmap(m, (p['c'], g[0], g[1]))
            tx, ty = world.onmap(m, (p['c'], tgt[0], tgt[1]))
            if 0 <= x <= 100 and 0 <= y <= 100:
                out.append({'map': m, 'x': x, 'y': y, 'to': {'map': m, 'x': tx, 'y': ty}, 'n': len(who),
                            'id': 'walks:%d:%.1f:%.1f' % (m, x, y)})
    return out
