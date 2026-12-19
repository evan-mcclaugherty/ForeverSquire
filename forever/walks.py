"""The walks ForeverSquire records (ROUTE-27, AddOns/ForeverSquire/Services/Walks.lua), as the app keeps them
(squire-walks/<account>.txt, a chunk a line, forever/squire_link.py keep_walks).

A chunk: "1|seq|key|continent|map|t0|tx|ty|points". Points are space-separated: the first "x,y[,z]" (world yards; the
height in tenths of a yard), each next "dt,dx,dy[,dz]" from the one before (dt in tenths of a second); a point made
indoors ends in "i", one swimming in "s". World yards are the game's: x grows north, y grows west (Q-MAP-05)."""
import re
from pathlib import Path

_POINT = re.compile(r'^(-?\d+(?:,-?\d+)*)([is]*)$')


def decode(line):
    """One chunk as a dict: seq, key, c, map, t0, tx, ty (None when not led), z (heights given), pts = [(t seconds from
    t0, x, y, z or None, flags)]; None for a line that is no chunk."""
    parts = str(line).strip().split('|')
    if len(parts) != 9 or parts[0] != '1':
        return None
    _, seq, key, c, m, t0, tx, ty, body = parts

    def num(v):
        return int(v) if v not in ('', None) else None

    pts, t = [], 0.0
    x = y = z = None
    has_z = False
    for i, tok in enumerate(body.split()):
        mt = _POINT.match(tok)
        if not mt:
            return None
        v = [int(n) for n in mt.group(1).split(',')]
        if i == 0:
            if len(v) not in (2, 3):
                return None
            x, y = v[0], v[1]
            has_z = len(v) == 3
            z = v[2] if has_z else None
        else:
            if len(v) != (4 if has_z else 3):
                return None
            t += v[0] / 10
            x, y = x + v[1], y + v[2]
            if has_z:
                z += v[3]
        pts.append((t, x, y, z / 10 if z is not None else None, mt.group(2)))
    return {'seq': int(seq), 'key': key, 'c': num(c), 'map': num(m), 't0': num(t0), 'tx': num(tx), 'ty': num(ty),
            'z': has_z, 'pts': pts}


def load(path):
    """Every chunk of a kept walks file, in order."""
    out = []
    p = Path(path)
    if not p.exists():
        return out
    for line in p.read_text(encoding='utf-8').splitlines():
        ch = decode(line)
        if ch:
            out.append(ch)
    return out


def from_saved(db):
    """The chunks still in a saved file's Walks section (ForeverSquireDB as savedvars reads it)."""
    sec = (((db or {}).get('modules') or {}).get('Walks') or {}).get('account') or {}
    chunks = sec.get('chunks') or []
    if isinstance(chunks, dict):
        chunks = [v for _, v in sorted(chunks.items(), key=lambda kv: int(kv[0]))]
    return [ch for ch in (decode(c) for c in chunks) if ch]
