"""Reads tables out of a VMaNGOS world database dump (the .sql file of its releases), without a
database: each INSERT's rows are parsed as text. Used by build_guidedata.py.

The dump writes one INSERT per table chunk, its column list on the INSERT line and one row per line
after it ("\t(1, 'name', 2.5),"), the last ending in ";".
"""
from pathlib import Path


def _values(line):
    """The values of one row "(1, 'a\\'b', NULL, 2.5)" as Python values."""
    out, i, n = [], line.index('(') + 1, len(line)
    while i < n:
        c = line[i]
        if c in ' \t,':
            i += 1
            continue
        if c == ')':
            break
        if c == "'":
            buf, i = [], i + 1
            while i < n:
                ch = line[i]
                if ch == '\\' and i + 1 < n:
                    nxt = line[i + 1]
                    buf.append({'n': '\n', 'r': '\r', 't': '\t', '0': '\0'}.get(nxt, nxt))
                    i += 2
                    continue
                if ch == "'":
                    if i + 1 < n and line[i + 1] == "'":
                        buf.append("'")
                        i += 2
                        continue
                    i += 1
                    break
                buf.append(ch)
                i += 1
            out.append(''.join(buf))
            continue
        j = i
        while j < n and line[j] not in ',)':
            j += 1
        tok = line[i:j].strip()
        if tok == 'NULL':
            out.append(None)
        else:
            try:
                out.append(int(tok))
            except ValueError:
                try:
                    out.append(float(tok))
                except ValueError:
                    out.append(tok)
        i = j
    return out


def read_tables(path, wanted):
    """{table: [row dict, ...]} for the tables named in wanted ({table: set of columns or None})."""
    out = {t: [] for t in wanted}
    current, cols, keep = None, None, None
    with open(path, encoding='utf-8', errors='replace') as f:
        for line in f:
            if current is None:
                if not line.startswith('INSERT INTO `'):
                    continue
                table = line[13:line.index('`', 13)]
                if table not in wanted:
                    continue
                head = line[line.index('(') + 1:line.index(') VALUES')]
                cols = [c.strip().strip('`') for c in head.split(',')]
                want = wanted[table]
                keep = [(i, c) for i, c in enumerate(cols) if want is None or c in want]
                current = table
                rest = line[line.index(') VALUES') + 8:].strip()
                if rest.startswith('('):          # rows on the INSERT line itself
                    line = rest
                else:
                    continue
            s = line.strip()
            if not s:
                continue
            if s.startswith('('):
                vals = _values(s)
                out[current].append({c: vals[i] for i, c in keep if i < len(vals)})
            if s.endswith(';'):
                current = None
    return out


def latest(rows, key='entry', version='patch', top=None):
    """One row per key: the highest version at or under top."""
    best = {}
    for r in rows:
        v = r.get(version) or 0
        if top is not None and v > top:
            continue
        k = r[key]
        if k not in best or v > (best[k].get(version) or 0):
            best[k] = r
    return best


if __name__ == '__main__':
    import sys
    t = read_tables(Path(sys.argv[1]), {sys.argv[2]: None})
    rows = t[sys.argv[2]]
    print(len(rows), 'rows')
    for r in rows[:3]:
        print(r)
