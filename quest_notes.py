#!/usr/bin/env python3
"""The quest notes the players' games made (RULES.md QUEST-21..23): a quest a giver did not offer, an NPC marked "Not
here". Each player's desktop app sends them with its shared discoveries after a reload or logout; this reads them off
the server, newest first. Read only.

    python quest_notes.py            # the newest 40
    python quest_notes.py --n 200
"""
import argparse
import json
import time

import build_app

QUERY = ("import sqlite3, json, sys; db = sqlite3.connect('{data}/forever.sqlite3'); "
         "rows = db.execute(\"SELECT contributor, ident, at, data FROM discoveries WHERE kind = 'fact' AND ident LIKE "
         "'questNote:%' ORDER BY at DESC LIMIT {n}\").fetchall(); print(json.dumps(rows))")


def notes(n):
    cfg = build_app.publish_config()
    cmd = QUERY.format(data=build_app.SERVER_DATA, n=int(n))
    out = build_app.ssh(cfg, 'sudo -u arthas python3 -c "' + cmd.replace('"', '\\"') + '"')
    return json.loads(out or '[]')


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--n', type=int, default=40)
    args = ap.parse_args(argv)
    rows = notes(args.n)
    if not rows:
        print('No quest notes on the server yet.')
        return 0
    for contributor, ident, at, data in rows:
        d = json.loads(data).get('v') or {}
        when = time.strftime('%m-%d %H:%M', time.localtime(int(d.get('at') or at or 0)))
        where = f"map {d.get('map')} {d.get('x')},{d.get('y')} {d.get('sub') or d.get('zone') or ''}".strip()
        extra = ''
        if d.get('offered'):
            extra = ' | it offered: ' + ', '.join(str(x) for x in d['offered'])
        if d.get('by') == 'click':
            extra += ' | his menu (QUEST-22b)'
        if d.get('crumbTo'):
            extra += f" | learned: a breadcrumb to quest {d['crumbTo']} (QUEST-21c)"
        if d.get('kind') == 'crumbWrong':
            extra += f" | offered after all with quest {d.get('to')} held: breadcrumb mark dropped"
        print(f"{when} {d.get('char')} (level {d.get('level')}): {d.get('kind')} quest {d.get('quest')} "
              f"{d.get('title') or ''} at npc {d.get('npc')}; {where}{extra}")
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
