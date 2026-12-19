"""DATA-29 (12-04, after the auction house audit): what his characters made, from ForeverSquire's own records in the app's
ledger (store.import_squire): per day (his PC's calendar day, DATA-26) and per character, the house sales (their gross
and the house's cut) and the gold change by where it came from (house, mail, vendor, trainer, flight, loot, quest, other).

Usage:
  python -m forever.money_report [--days 7] [DB]

DB is the app's database (default %LOCALAPPDATA%/ArthasForever/forever.sqlite3). It is never opened itself: it is copied
to a temporary folder first and the copy is read, so the running app's passes are never locked out (11-19).
"""
import argparse
import datetime
import json
import os
import shutil
import sqlite3
import sys
import tempfile
import time
from pathlib import Path

from forever import store

SOURCES = ('house', 'mail', 'vendor', 'trainer', 'flight', 'loot', 'quest', 'other')


def default_db():
    return Path(os.environ.get('LOCALAPPDATA', str(Path.home()))) / 'ArthasForever' / 'forever.sqlite3'


def gold(copper, sign=False):
    """Copper as gold, silver and copper: 1g 2s 3c; with sign, +/- in front."""
    c = int(copper or 0)
    head = ('-' if c < 0 else '+' if sign and c > 0 else '')
    c = abs(c)
    parts = [f'{n}{u}' for n, u in ((c // 10000, 'g'), (c // 100 % 100, 's'), (c % 100, 'c')) if n]
    return head + (' '.join(parts) if parts else '0c')


def copy_db(path, folder):
    """The database file (and a journal beside it) copied into `folder`; the copy's path."""
    out = Path(folder) / 'forever.sqlite3'
    shutil.copyfile(path, out)
    for suffix in ('-journal', '-wal'):
        side = Path(str(path) + suffix)
        if side.is_file():
            shutil.copyfile(side, Path(str(out) + suffix))
    return out


def _blank():
    return {'sales': 0, 'gross': 0, 'cut': 0, 'gold': {}}


def report(db, days=7, now=None):
    """{(day, char): {'sales', 'gross', 'cut', 'gold': {src: copper}}} over the last `days` calendar days, today included."""
    first = store.local_day(now or time.time()) - datetime.timedelta(days=max(1, int(days)) - 1)
    since = int(datetime.datetime.combine(first, datetime.time()).timestamp())
    per = {}
    for t, char, kind, copper, js in db.execute(
            "SELECT t, char, kind, copper, json FROM ledger WHERE kind IN ('ah_sale', 'gold') AND install=? AND t>=? ORDER BY t",
            (store.SQUIRE, since)):
        try:
            e = json.loads(js or '{}')
        except ValueError:
            e = {}
        rec = per.setdefault((store.local_day(t), char or '?'), _blank())
        if kind == 'ah_sale':
            rec['sales'] += 1
            rec['gross'] += int(copper or 0)
            rec['cut'] += int(e.get('fee') or 0)
        else:
            src = e.get('src') or 'other'
            rec['gold'][src] = rec['gold'].get(src, 0) + int(copper or 0)
    return per


def _who(char):
    return str(char).split('-', 1)[0]


def _line(who, rec, width):
    out = f'  {who:<{width}}'
    if rec['sales']:
        out += f'  house sales {rec["sales"]} for {gold(rec["gross"])} (cut {gold(rec["cut"])})'
    if rec['gold']:
        net = sum(rec['gold'].values())
        srcs = sorted(rec['gold'], key=lambda s: (SOURCES.index(s) if s in SOURCES else len(SOURCES), s))
        out += f'  gold {gold(net, True)}: ' + ', '.join(f'{s} {gold(rec["gold"][s], True)}' for s in srcs)
    return out


def _add(into, rec):
    into['sales'] += rec['sales']
    into['gross'] += rec['gross']
    into['cut'] += rec['cut']
    for s, c in rec['gold'].items():
        into['gold'][s] = into['gold'].get(s, 0) + c


def text(per):
    if not per:
        return ('No ForeverSquire records in this database yet: the app takes them from the saved file at the next /reload '
                'after its update (DATA-29).')
    width = max(len(_who(c)) for _, c in per) + 1
    width = max(width, len('All characters'))
    lines, week = [], {}
    for day in sorted({d for d, _ in per}):
        lines.append(day.strftime('%Y-%m-%d %a'))
        total = _blank()
        for (d, char), rec in sorted(per.items(), key=lambda kv: _who(kv[0][1])):
            if d != day:
                continue
            lines.append(_line(_who(char), rec, width))
            _add(total, rec)
            _add(week.setdefault(char, _blank()), rec)
        lines.append(_line('All characters', total, width))
        lines.append('')
    days = sorted({d for d, _ in per})
    lines.append(f'{days[0]:%Y-%m-%d} to {days[-1]:%Y-%m-%d}')
    total = _blank()
    for char in sorted(week, key=_who):
        lines.append(_line(_who(char), week[char], width))
        _add(total, week[char])
    lines.append(_line('All characters', total, width))
    return '\n'.join(lines)


def main(argv=None, now=None):
    ap = argparse.ArgumentParser(description='His house sales and gold changes, per day and character (DATA-29).')
    ap.add_argument('db', nargs='?', help='the app database (default %%LOCALAPPDATA%%/ArthasForever/forever.sqlite3); a copy is read')
    ap.add_argument('--days', type=int, default=7, help='calendar days back, today included (default 7)')
    args = ap.parse_args(argv)
    path = Path(args.db) if args.db else default_db()
    if not path.is_file():
        print(f'No database at {path}.')
        return 2
    with tempfile.TemporaryDirectory(prefix='forever-money-') as tmp:
        print(f'Reading a copy of {path} ({path.stat().st_size // (1024 * 1024)} MB)...')
        copy = copy_db(path, tmp)
        db = sqlite3.connect(str(copy))
        try:
            print(text(report(db, args.days, now)))
        except sqlite3.DatabaseError as exc:          # the app wrote while it was copied
            print(f'The copy could not be read ({exc}); run it again.')
            return 1
        finally:
            db.close()
    return 0


if __name__ == '__main__':
    sys.exit(main())
