#!/usr/bin/env python3
"""Session replay (the blueprint's "Built for fast fixes"; squire/spec/foundation.md, Recorder): a Send debug report's
last minutes run again through ForeverSquire's modules on this PC, without the game, in the test harness
(squire/tests/harness.py, its fake game).

    python squire/replay.py <debug report .json>              # newest saved copy before the window, from squire-saves
    python squire/replay.py <report> --saved <saved .lua>      # a saved file of your own choosing
    python squire/replay.py <report> --show 40                 # how many differences to print (default 20)
    python squire/replay.py <saved .lua> --preview             # the To do that saved file gives at the login

What it does:
- starts from the saved file as it was at the reload just before the window (the app keeps a copy at every reload in
  %LOCALAPPDATA%\\ArthasForever\\squire-saves); a window that starts at a login or reload is exact from its first event;
- loads every module and data file of the addon but the UI, as the character the report was made on;
- feeds the recorded game events back in order, letting the recorded time pass frame by frame so work that ran on a
  later frame runs as it did; what the UI announced (his clicks: a pick, Stop, a Find search) is announced again, since
  the UI is not loaded;
- compares what the modules announce with what they announced in the game ('said'), and prints where it differs, with
  the errors any module stopped on.

The fake game answers what the recording does not carry (his bags, his position) with its own defaults, so a
difference can come from that; the first differences are the ones to read. A session that replays a bug is the start of
its test: squire/tests/test_replay.py shows how one is kept as a test.
"""
import argparse
import json
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE / 'tests'))
from harness import ADDON, Squire, toc_files, py  # noqa: E402

DEFAULT_SHOW = 20


def ui_modules():
    """The module names the UI files declare: what they announce came from his clicks."""
    names = set()
    for rel in toc_files():
        if rel.startswith('UI/'):
            text = (ADDON / rel).read_text(encoding='utf-8', errors='replace')
            names.update(re.findall(r"FS\.module\('([^']+)'", text))
    return names


def args_of(entry):
    """An entry's arguments as a list: the recorder keeps {n, 1..n}; JSON may give a list or a dict of string keys."""
    a = entry.get('a') or {}
    if isinstance(a, list):
        return list(a)
    n = int(a.get('n') or 0)
    return [a.get(i, a.get(str(i))) for i in range(1, n + 1)]


def window_start(session):
    """The wall-clock time the recorded window starts at."""
    entries = session.get('entries') or []
    if not entries:
        return None
    return (session.get('wall') or 0) - ((session.get('now') or 0) - (entries[0].get('t') or 0))


def saves_folder():
    base = os.environ.get('LOCALAPPDATA')
    return Path(base) / 'ArthasForever' / 'squire-saves' if base else None


def saved_before(report_path, wall, folder=None):
    """The newest saved copy of the report's account taken at or before the window's start."""
    folder = Path(folder) if folder else saves_folder()
    if not (folder and folder.is_dir() and wall):
        return None
    account = re.sub(r'-\d+$', '', Path(report_path).stem)
    best = None
    for p in folder.glob(f'{account}-*.lua'):
        m = re.search(r'-(\d+)$', p.stem)
        at = int(m.group(1)) if m else int(p.stat().st_mtime)
        if at <= wall + 1 and (best is None or at > best[0]):
            best = (at, p)
    return best[1] if best else None


def identity_lua(character):
    """fake's name and realm from the report's "First Last-Realm"."""
    name, _, realm = str(character or '').partition('-')
    first, _, last = name.partition(' ')
    out = []
    if first:
        out.append(f'fake.first = {json.dumps(first)}')
        out.append(f'fake.last = {json.dumps(last) if last else "nil"}')
    if realm:
        out.append(f'fake.realm = {json.dumps(realm)}')
    return '; '.join(out)


def who_lua(character):
    """fake's level, class, race, side and gold from the saved file's own Characters section, where it has them."""
    return f'''
local db = ForeverSquireDB
local c = db and db.modules and db.modules.Characters and db.modules.Characters.chars
c = c and c[{json.dumps(str(character or ''))}]
if type(c) == 'table' then
    fake.me.level = tonumber(c.level) or fake.me.level
    fake.me.money = tonumber(c.money) or fake.me.money
    if type(c.class) == 'string' then
        fake.me.class = {{c.class:sub(1, 1) .. c.class:sub(2):lower(), c.class:upper(), tonumber(c.classId) or fake.me.class[3]}}
    end
    if type(c.race) == 'string' then fake.me.race = {{c.race, c.race, tonumber(c.raceId) or fake.me.race[3]}} end
    if c.side == 'H' then fake.faction = 'Horde' end
end'''


def replay(report, saved_text=None, show=DEFAULT_SHOW, files=None):
    """Run a report's session again. Returns {recorded, replayed, differences, errors, events, injected, start}."""
    session = report.get('session') or {}
    entries = sorted(session.get('entries') or [], key=lambda e: e.get('t') or 0)
    if files is None:
        files = [f for f in toc_files() if not f.startswith('UI/')]
    ui = ui_modules()
    before = identity_lua(report.get('character'))
    if saved_text:
        before = (before + '\n' if before else '') + saved_text + '\n' + who_lua(report.get('character'))
    s = Squire(files=files, before=before or None)
    # where he stood: Travel's own section of the report (at its end; the recording does not carry positions)
    here = (((report.get('modules') or {}).get('Travel') or {}).get('own') or {}).get('here') or {}
    if here.get('map') and here.get('x') is not None and here.get('y') is not None:
        s.run(f"fake.pos = {{map = {int(here['map'])}, x = {float(here['x']) / 100}, y = {float(here['y']) / 100}}}")
    start = entries[0]['t'] if entries else 1000
    s.run(f'fake.time = {start - 1}')
    s.run('NS.recorder.clear()')
    boots = any(e.get('k') == 'event' and e.get('e') == 'ADDON_LOADED' and args_of(e)[:1] == ['ForeverSquire']
                for e in entries)
    if not boots:                                          # a window from mid-session: the addon is running already
        s.login()
        s.frame()
    s.run('NS.recorder.clear()')
    events = injected = 0
    for e in entries:
        t = e.get('t') or start
        gap = t - s.ev('fake.time')
        if gap > 0:
            s.run(f'fake.advance({gap})')
        s.run(f'fake.time = {t}')
        kind, name = e.get('k'), e.get('e')
        if kind == 'event':
            s.fire(name, *args_of(e))
            events += 1
        elif kind == 'said' and str(name).split('.', 1)[0] in ui:
            s.lua.globals().NS.bus.publish(name, *args_of(e))
            injected += 1
    s.advance(1)
    recorded = [(e['e'], args_of(e)) for e in entries
                if e.get('k') == 'said' and str(e.get('e')).split('.', 1)[0] not in ui]
    replayed = [(n, a) for n, a in s.said() if n.split('.', 1)[0] not in ui]
    differences = []
    i = j = 0
    while (i < len(recorded) or j < len(replayed)) and len(differences) < show:
        a = recorded[i] if i < len(recorded) else None
        b = replayed[j] if j < len(replayed) else None
        if a == b:
            i, j = i + 1, j + 1
            continue
        if a is not None and a in replayed[j:j + 50]:          # the replay said more first
            differences.append(('only in the replay', b))
            j += 1
        elif b is not None and b in recorded[i:i + 50]:        # the game said more first
            differences.append(('only in the game', a))
            i += 1
        else:
            differences.append(('changed', a, b))
            i, j = i + 1, j + 1
    errors = py(s.ev('NS.errors')) or []
    return {'recorded': recorded, 'replayed': replayed, 'differences': differences, 'errors': errors,
            'events': events, 'injected': injected, 'start': start, 'squire': s}


def characters_in(saved_text):
    """The characters a saved file knows (Characters' section), newest read last."""
    from lupa.lua51 import LuaRuntime
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(saved_text)
    db = lua.globals().ForeverSquireDB
    out = []
    try:
        chars = db.modules.Characters.chars
        for k in chars.keys():
            c = chars[k]
            out.append((c.at or 0, str(k)))
    except (AttributeError, TypeError):
        return []
    return [k for _, k in sorted(out)]


def preview(saved_text, character, files=None):
    """The blueprint's "A preview on the PC": the modules run on a saved file, as `character`, and say what the To do
    would show at the login (no position: what needs one waits). Returns (rows, waiting, mode)."""
    if files is None:
        files = [f for f in toc_files() if not f.startswith('UI/')]
    before = '\n'.join([identity_lua(character), saved_text, who_lua(character)])
    s = Squire(files=files, before=before)
    s.login()
    s.advance(6)
    rows = py(s.ev("(NS.ask('Director', 'list'))")) or []
    waiting = py(s.ev("(select(2, NS.ask('Director', 'list')))")) or {}
    if not isinstance(waiting, dict):
        waiting = {}
    return rows, waiting, s.ev("NS.ask('Director', 'mode')")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('report', help='a Send debug report (.json, as the app keeps it in squire-debug); with --preview, a saved file')
    ap.add_argument('--saved', help='the saved file to start from (default: the newest copy before the window)')
    ap.add_argument('--show', type=int, default=DEFAULT_SHOW, help='differences to print')
    ap.add_argument('--preview', action='store_true', help='the To do a saved file gives at the login, without the game')
    ap.add_argument('--character', help='with --preview: "First Last-Realm" (default: the one read last)')
    args = ap.parse_args(argv)
    if args.preview:
        text = Path(args.report).read_text(encoding='utf-8', errors='replace')
        who = args.character or (characters_in(text) or [None])[-1]
        if not who:
            print('No character in that saved file.')
            return 1
        rows, waiting, mode = preview(text, who)
        print(f'{who}, mode {mode}: {len(rows)} rows')
        for r in rows:
            print(f"  {r.get('words')}  [{r.get('owner')}, {r.get('urgency') or r.get('kind')}]"
                  + (f"  (not now: {r.get('wait')})" if r.get('wait') else ''))
        if waiting:
            print('  waiting: ' + ', '.join(f'{k} {v}' for k, v in sorted(waiting.items())))
        return 0
    report = json.loads(Path(args.report).read_text(encoding='utf-8'))
    session = report.get('session') or {}
    n = len(session.get('entries') or [])
    if n == 0:
        print('This report has no session recorded (Core recordMinutes 0?).')
        return 1
    saved = Path(args.saved) if args.saved else saved_before(args.report, window_start(session))
    print(f"Report {Path(args.report).name}: {report.get('character')}, version {report.get('version')}, "
          f"{n} entries over {session.get('minutes')} min")
    print(f'Starting from {saved}' if saved else 'No saved copy before the window: starting from an empty saved file')
    r = replay(report, saved.read_text(encoding='utf-8', errors='replace') if saved else None, show=args.show)
    print(f"Replayed {r['events']} game events and {r['injected']} of his clicks; the game said {len(r['recorded'])} "
          f"things, the replay {len(r['replayed'])}.")
    if not r['differences']:
        print('The replay says the same as the game did.')
    for d in r['differences']:
        if d[0] == 'changed':
            print(f'  changed: the game said {d[1]}, the replay {d[2]}')
        else:
            print(f'  {d[0]}: {d[1]}')
    for e in r['errors']:
        print(f"  error: {e.get('module') if isinstance(e, dict) else ''} {e}")
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
