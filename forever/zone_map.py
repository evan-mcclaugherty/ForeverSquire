"""JOURNEY-27: a zone's quest chains as a page the app opens in the browser.

Each chain is drawn as the game designed it: its first quest, then what each turn-in opens. The chain quests, the side
quests (no follow-up, no earlier quest), the clumps (givers within CLUMP yd of each other), where each quest starts and
ends on the zone map, what the character has done, what is in its log, what its leveling plan does next, and every link
the plan cannot follow (in red: a giver or turn-in with no place, an earlier quest the data lacks).
"""
import html
import json
import math
from pathlib import Path

from forever import squire_journey as sj

CLUMP = sj.CLUMP


def _esc(s):
    return html.escape(str(s if s is not None else ''))


def zone_quests(host, st, m):
    """The quests that start or end on map m and are offered to the character's side and class."""
    ask = host.ask
    race, cls = st.get('raceId'), st.get('classId')
    side_mask = 77 if (st.get('side') or 'A') == 'A' else 178
    done, log = set(st['done']), st['log']
    out = {}
    for qid in ask('Quest data', 'allIds') or []:
        q = ask('Quest data', 'quest', qid)
        if not q or q.get('rp') or ask('Quest data', 'isEvent', qid):
            continue
        ra = int(q.get('ra') or 0)
        if ra and not (ra & side_mask) and qid not in done and qid not in log:
            continue
        c = int(q.get('c') or 0)
        if c and cls and not (c >> (int(cls) - 1)) & 1 and qid not in done and qid not in log:
            continue

        def where(npcs, objs):
            for n in npcs or []:
                r = ask('Quest data', 'npc', n)
                if r and r.get('map') and r.get('x') is not None and r.get('x') >= 0:
                    return {'name': r.get('name'), 'map': int(r['map']), 'x': float(r['x']), 'y': float(r['y']),
                            'fixed': bool(r.get('fixed'))}
            for o in objs or []:
                r = ask('Quest data', 'object', o)
                for mm, pts in ((r or {}).get('sp') or {}).items():
                    if pts:
                        return {'name': r.get('n'), 'map': int(mm), 'x': float(pts[0][0]), 'y': float(pts[0][1]), 'object': True}
            return None
        s = where(q.get('sn'), q.get('so'))
        e = where(q.get('fn'), q.get('fo'))
        if not ((s and s['map'] == m) or (e and e['map'] == m)):
            continue
        pre = [int(p) for p in (q.get('pg') or []) + (q.get('p1') or [])]
        problems = []
        if not s:
            problems.append('starts from an item' if q.get('si') else 'giver has no place on the map')
        if not e:
            problems.append('turn-in has no place on the map')
        for p in pre:
            if not ask('Quest data', 'quest', p):
                problems.append(f'needs quest {p}, which the data lacks')
        qq = int(qid)
        status = ('done' if qq in done else 'complete' if (log.get(qq) or {}).get('complete')
                  else 'log' if qq in log else 'open')
        out[qq] = {'id': qq, 'n': q.get('n'), 'l': q.get('l'), 'r': q.get('r'), 'pre': pre, 'start': s, 'end': e,
                   'problems': problems, 'status': status}
    for q in out.values():
        if q['status'] == 'open' and q['pre']:
            need_all = [p for p in q['pre'] if p in out or ask('Quest data', 'quest', p)]
            if need_all and not any(p in done for p in need_all):
                q['status'] = 'locked'
        if q['status'] == 'open' and (q['r'] or 0) > (st.get('level') or 1):
            q['status'] = 'later'
    return out


def chains(qs):
    """Chains as trees from their first quests; side quests apart."""
    nxt = {}
    for q in qs.values():
        for p in q['pre']:
            if p in qs:
                nxt.setdefault(p, []).append(q['id'])
    in_chain = set(nxt) | {q['id'] for q in qs.values() if any(p in qs for p in q['pre'])}
    roots = [q['id'] for q in qs.values() if q['id'] in in_chain and not any(p in qs for p in q['pre'])]
    side = [q['id'] for q in qs.values() if q['id'] not in in_chain]
    return roots, nxt, side


def clumps(host, qs, m, zones):
    """Givers within CLUMP yd of each other, as groups of quest ids."""
    W = sj.World(host, zones, 'A', {}) if zones else None
    pts = []
    for q in qs.values():
        s = q['start']
        if s and s['map'] == m:
            w = W.world(m, s['x'], s['y']) if W else None
            pts.append((q['id'], w, s))
    groups, seen = [], set()
    for i, (qid, w, s) in enumerate(pts):
        if qid in seen:
            continue
        g, stack = [], [i]
        while stack:
            j = stack.pop()
            if pts[j][0] in seen:
                continue
            seen.add(pts[j][0])
            g.append(pts[j][0])
            for k, (q2, w2, s2) in enumerate(pts):
                if q2 in seen:
                    continue
                if w and w2:
                    d = W.dist(pts[j][1], w2)
                else:
                    d = math.hypot(pts[j][2]['x'] - s2['x'], pts[j][2]['y'] - s2['y']) * 40      # rough yd per %
                if d <= CLUMP:
                    stack.append(k)
        if len(g) > 1:
            groups.append(g)
    return groups


COLORS = {'done': '#8a9199', 'complete': '#2f9e44', 'log': '#1c7ed6', 'open': '#f08c00', 'locked': '#adb5bd',
          'later': '#ced4da'}
WORDS = {'done': 'done', 'complete': 'ready to turn in', 'log': 'in your log', 'open': 'can pick up', 'locked': 'opens later',
         'later': 'above your level'}


def page(name, zone, st, qs, roots, nxt, side, groups, plan_order):
    """The page's HTML."""
    rows = []
    seen = set()

    def node(qid, depth):
        q = qs[qid]
        again = qid in seen
        seen.add(qid)
        step = plan_order.get(qid)
        bad = ''.join(f'<div class="bad">&#9888; {_esc(p)}</div>' for p in q['problems'])
        s, e = q['start'], q['end']
        loc = ((f"{_esc(s['name'])} {s['x']:.0f},{s['y']:.0f}" if s else '?') + ' &rarr; ' +
               (f"{_esc(e['name'])} {e['x']:.0f},{e['y']:.0f}" if e else '?'))
        rows.append(f'<div class="q {q["status"]}" style="margin-left:{depth * 22}px">'
                    f'<span class="dot" style="background:{COLORS[q["status"]]}"></span>'
                    f'<b>{_esc(q["n"])}</b> <span class="lv">L{_esc(q["l"])}</span> '
                    f'<span class="st">{WORDS[q["status"]]}</span>'
                    + (f' <span class="plan">plan step {step}</span>' if step else '')
                    + (' <span class="again">(also above)</span>' if again else '')
                    + f'<div class="loc">{loc}</div>{bad}</div>')
        if not again:
            for n in sorted(nxt.get(qid, []), key=lambda i: (qs[i]['l'] or 0, i)):
                node(n, depth + 1)

    for r in sorted(roots, key=lambda i: (qs[i]['l'] or 0, i)):
        rows.append('<div class="chain">')
        node(r, 0)
        rows.append('</div>')
    side_rows = []
    for qid in sorted(side, key=lambda i: (qs[i]['l'] or 0, i)):
        q = qs[qid]
        step = plan_order.get(qid)
        side_rows.append(f'<div class="q {q["status"]}"><span class="dot" style="background:{COLORS[q["status"]]}"></span>'
                         f'<b>{_esc(q["n"])}</b> <span class="lv">L{_esc(q["l"])}</span> '
                         f'<span class="st">{WORDS[q["status"]]}</span>'
                         + (f' <span class="plan">plan step {step}</span>' if step else '')
                         + ''.join(f'<div class="bad">&#9888; {_esc(p)}</div>' for p in q['problems']) + '</div>')
    # the map: each quest's giver as a dot, chains as lines from giver to the next giver, clumps circled
    svg = ['<svg viewBox="0 0 100 100" class="map">', '<rect x="0" y="0" width="100" height="100" class="land"/>']
    for g in groups:
        xs = [qs[i]['start']['x'] for i in g]
        ys = [qs[i]['start']['y'] for i in g]
        cx, cy = sum(xs) / len(xs), sum(ys) / len(ys)
        r = max(2.5, max(math.hypot(x - cx, y - cy) for x, y in zip(xs, ys)) + 1.5)
        svg.append(f'<circle cx="{cx:.1f}" cy="{cy:.1f}" r="{r:.1f}" class="clump"/>')
    for a, outs in nxt.items():
        for b in outs:
            sa, sb = qs[a]['start'], qs[b]['start']
            if sa and sb and sa['map'] == sb['map'] == st['map_shown']:
                svg.append(f'<line x1="{sa["x"]:.1f}" y1="{sa["y"]:.1f}" x2="{sb["x"]:.1f}" y2="{sb["y"]:.1f}" class="link"/>')
    for q in qs.values():
        s = q['start']
        if s and s['map'] == st['map_shown']:
            svg.append(f'<circle cx="{s["x"]:.1f}" cy="{s["y"]:.1f}" r="1.1" fill="{COLORS[q["status"]]}">'
                       f'<title>{_esc(q["n"])} ({WORDS[q["status"]]})</title></circle>')
    if st.get('x') is not None and st.get('map') == st['map_shown']:
        svg.append(f'<circle cx="{st["x"]:.1f}" cy="{st["y"]:.1f}" r="1.6" class="you"><title>You</title></circle>')
    svg.append('</svg>')
    n_chain = sum(1 for q in qs if q not in side)
    n_done = sum(1 for q in qs.values() if q['status'] == 'done')
    n_bad = sum(1 for q in qs.values() if q['problems'])
    return f"""<!doctype html><html><head><meta charset="utf-8"><title>{_esc(zone)} quest chains</title>
<style>
:root {{ --bg:#f8f9fa; --fg:#212529; --muted:#6c757d; --card:#fff; --line:#dee2e6; }}
@media (prefers-color-scheme: dark) {{ :root {{ --bg:#16181b; --fg:#e9ecef; --muted:#9aa1a8; --card:#1f2226; --line:#343a40; }} }}
body {{ background:var(--bg); color:var(--fg); font:14px/1.45 system-ui, sans-serif; margin:0; padding:16px 24px; }}
h1 {{ margin:0 0 4px; font-size:22px; }} .sub {{ color:var(--muted); margin-bottom:16px; }}
.wrap {{ display:grid; grid-template-columns:minmax(0,1fr) 420px; gap:24px; }}
@media (max-width: 900px) {{ .wrap {{ grid-template-columns:1fr; }} }}
.chain {{ background:var(--card); border:1px solid var(--line); border-radius:8px; padding:8px 12px; margin-bottom:10px; }}
.q {{ padding:3px 0; }} .q.done b {{ color:var(--muted); text-decoration:line-through; }}
.dot {{ display:inline-block; width:9px; height:9px; border-radius:50%; margin-right:6px; }}
.lv, .st, .loc {{ color:var(--muted); font-size:12px; }} .loc {{ margin-left:15px; }}
.plan {{ background:#1c7ed6; color:#fff; border-radius:4px; padding:0 5px; font-size:11px; }}
.again {{ color:var(--muted); font-size:11px; }} .bad {{ color:#e03131; margin-left:15px; font-size:12px; }}
.map {{ width:100%; background:var(--card); border:1px solid var(--line); border-radius:8px; position:sticky; top:12px; }}
.land {{ fill:none; }} .clump {{ fill:rgba(240,140,0,.12); stroke:#f08c00; stroke-width:.25; }}
.link {{ stroke:var(--muted); stroke-width:.25; }} .you {{ fill:#e03131; stroke:#fff; stroke-width:.3; }}
.legend span {{ margin-right:12px; font-size:12px; }} h2 {{ font-size:16px; margin:18px 0 8px; }}
</style></head><body>
<h1>{_esc(zone)}</h1>
<div class="sub">{_esc(name)} · level {_esc(st.get('level'))} · {len(qs)} quests: {n_chain} in {len(roots)} chains, {len(side)} side quests ·
{n_done} done · {len(groups)} clumps · {n_bad} with a link the plan cannot follow</div>
<div class="legend">{''.join(f'<span><span class="dot" style="background:{COLORS[k]}"></span>{WORDS[k]}</span>' for k in COLORS)}
<span><span class="plan">plan step</span> the leveling plan's order</span></div>
<div class="wrap"><div><h2>Chains</h2>{''.join(rows)}<h2>Side quests</h2>{''.join(side_rows) or '<div class="sub">none</div>'}</div>
<div><h2>Map · givers, chains, clumps (circled)</h2>{''.join(svg)}</div></div>
</body></html>"""


def build(host, db, key, zones=None, journey=None, map_id=None):
    """The zone page for character `key` (its own zone unless map_id is given): (html, zone name)."""
    st = sj.char_state(db, key)
    m = int(map_id or st.get('map') or 0)
    names = host.ask('Quest data', 'mapNames') or {}
    zone = names.get(m) or names.get(str(m)) or f'map {m}'
    qs = zone_quests(host, st, m)
    roots, nxt, side = chains(qs)
    groups = clumps(host, qs, m, zones)
    plan_order = {}
    for v in (journey or {}).get('visits') or []:
        for s in v.get('steps') or []:
            q = s.get('q')
            if q and q not in plan_order:
                plan_order[q] = len(plan_order) + 1
    st = dict(st, map_shown=m)
    return page(key.split('-')[0], zone, st, qs, roots, nxt, side, groups, plan_order), zone
