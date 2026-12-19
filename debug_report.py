"""Read the newest debug report the game saved (Settings' "Send debug" or /af debug) and print what
matters: errors first, then the plan, the rows, the read-outs, and a replay of its snapshot.

    python debug_report.py            # the newest report
    python debug_report.py --n 2      # the one before
    python debug_report.py --all      # every read-out in full
    python debug_report.py --from Partner   # the newest report her desktop app uploaded (read on the server)
"""
import argparse
import json
import re
import sys
import time
from pathlib import Path

from replay import SAVED, core_runtime, load_saved

# A character the console cannot show (an arrow, a check mark) is replaced, never the end of the report (11-27: the
# companion's "Level 20 -> 21" header stopped it half-way)
for _stream in (sys.stdout, sys.stderr):
    try:
        _stream.reconfigure(errors='replace')
    except (AttributeError, ValueError):
        pass


def lua_list(t):
    """A Lua array (lupa table) as a Python list."""
    if t is None:
        return []
    out, i = [], 1
    while t[i] is not None:
        out.append(t[i])
        i += 1
    return out


def when(stamp):
    try:
        return time.strftime('%m-%d %H:%M:%S', time.localtime(float(stamp)))
    except (TypeError, ValueError):
        return str(stamp)


SERVER_DEBUG = '/var/lib/arthas/forever/debug'


REMOTE = {}


def fix_escapes(text):
    """11-22: a desktop app before 3-digit escapes wrote a quote as \\34, so a quote and a digit after it read as one
    escape too large ("\\345"). Each decimal escape is read back as the longest run of up to three digits that stays
    a byte, and written with three digits."""
    out, i, n = [], 0, len(text)
    while i < n:
        c = text[i]
        if c == '\\' and i + 1 < n:
            d = text[i + 1]
            if d.isdigit():
                j = i + 1
                while j < n and j < i + 4 and text[j].isdigit():
                    j += 1
                digits = text[i + 1:j]
                while int(digits) > 255:
                    digits = digits[:-1]
                out.append('\\%03d' % int(digits))
                i = i + 1 + len(digits)
                continue
            out.append(c + d)
            i += 2
            continue
        out.append(c)
        i += 1
    return ''.join(out)


def remote_report(lua, who, n):
    """The n-th newest report a player's desktop app uploaded (forever/server.py POST /debug keeps them
    on the server as <at>-<char>.json.gz, the report itself as exact Lua text). None when there is none."""
    import build_app
    folder = f"{SERVER_DEBUG}/{re.sub(r'[^A-Za-z0-9_-]+', '_', who)[:40]}"
    cfg = build_app.publish_config()
    listing = build_app.ssh(cfg, f"sudo -u arthas sh -c 'ls -1 {folder} 2>/dev/null | sort -r | head -n {int(n)}'")
    files = [f for f in listing.splitlines() if f.strip().endswith('.json.gz')]
    if len(files) < n:
        return None
    record = json.loads(build_app.ssh(cfg, f'sudo -u arthas zcat {folder}/{files[n - 1]}'))
    REMOTE['taint'] = record.get('taint')                    # OTHER-14e: the game's taint log, sent by the desktop app
    REMOTE['crashes'] = record.get('crashes') or []          # OTHER-14i: the game's crash logs, read short
    return lua.execute('return ' + fix_escapes(record['lua']))


def squire_remote(who, n, out_dir):
    """OTHER-17: the n-th newest ForeverSquire report a player's desktop app uploaded, kept as JSON in out_dir; its path
    and the report, or None."""
    import build_app
    from lupa.lua51 import LuaRuntime
    folder = f"{SERVER_DEBUG}/{re.sub(r'[^A-Za-z0-9_-]+', '_', who)[:40]}"
    cfg = build_app.publish_config()
    listing = build_app.ssh(cfg, f"sudo -u arthas sh -c 'ls -1 {folder} 2>/dev/null | sort -r | head -n 40'")
    found = 0
    for f in [x.strip() for x in listing.splitlines() if x.strip().endswith('.json.gz')]:
        record = json.loads(build_app.ssh(cfg, f'sudo -u arthas zcat {folder}/{f}'))
        if record.get('kind') != 'squire':
            continue
        found += 1
        if found < n:
            continue
        lua = LuaRuntime(unpack_returned_tuples=True)

        def py(v):
            if v is None or isinstance(v, (bool, int, float, str)):
                return v
            keys = list(v.keys())
            if keys and all(isinstance(k, int) for k in keys) and sorted(keys) == list(range(1, len(keys) + 1)):
                return [py(v[k]) for k in sorted(keys)]
            return {str(k): py(v[k]) for k in keys}
        rep = py(lua.execute('return ' + fix_escapes(record['lua'])))
        Path(out_dir).mkdir(parents=True, exist_ok=True)
        path = Path(out_dir) / f"remote-{re.sub(r'[^A-Za-z0-9_-]+', '_', who)}-{int(float(rep.get('at') or 0))}.json"
        path.write_text(json.dumps(rep, indent=1, default=str), encoding='utf-8')
        return path, rep
    return None


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--file', default=str(SAVED))
    ap.add_argument('--n', type=int, default=1)
    ap.add_argument('--all', action='store_true')
    ap.add_argument('--from', dest='who', help="a player's invite name on the server (e.g. Partner): the reports their desktop app sent")
    ap.add_argument('--squire', action='store_true', help="with --from: their ForeverSquire report, kept as JSON (OTHER-17)")
    args = ap.parse_args(argv)
    if args.squire:
        import os
        out = Path(os.environ.get('LOCALAPPDATA', str(Path.home()))) / 'ArthasForever' / 'squire-debug'
        got = squire_remote(args.who or 'Partner', args.n, out)
        if not got:
            print(f'No ForeverSquire debug report from {args.who or "Partner"} on the server yet: her desktop app uploads one '
                  'after she presses Send debug (app 0.7.325 or later).')
            return 2
        path, rep = got
        print(f"ForeverSquire report: {when(rep.get('at'))}, {rep.get('character')}, version {rep.get('version')}")
        print(f"  errors: {len(rep.get('errors') or [])}; modules: {len(rep.get('modules') or {})}")
        print(f'  kept as {path}')
        return 0
    lua = core_runtime(quest_data=True)
    if args.who:
        r = remote_report(lua, args.who, args.n)
        if r is None:
            print(f'No debug report from {args.who} on the server yet: she presses "Send debug", answers, '
                  'presses Send, and her desktop app uploads it (the server needs the /debug route deployed).')
            return 2
    else:
        if not Path(args.file).exists():
            print(f'No saved file at {args.file}: the game writes it at a /reload or logout.')
            return 2
        env = load_saved(lua, args.file)
        db = env['ArthasForever2DB']
        reports = lua_list(db and db['debug'])
        if len(reports) < args.n:
            print('No debug report saved yet: press "Send debug" in /af settings (or type /af debug).')
            if db and db['debugError']:
                print('The last attempt failed:', db['debugError'])
            return 2
        r = reports[args.n - 1]
    print(f"Debug report {args.n}: {when(r['at'])}, {r['char']}, addon {r['version']} ({r['reason']})")
    ans = r['answers']
    if ans:
        for key, q in (('wrong', 'What went wrong?'), ('doing', 'What were you doing?'), ('expected', 'What did you expect?'),
                       ('happened', 'What happened instead?')):
            if ans[key]:
                print(f'  {q}')
                for line in str(ans[key]).splitlines():
                    print(f'    {line}')
    where = r['where']
    if where:
        print(f"  where: {where['zone']} / {where['sub']} (map {where['map']}){' in ' + where['instance'] if where['instance'] else ''}")
    wf = r['whereFact']                  # OTHER-14h: the plan's own record of where he stands
    if wf and wf['v']:
        v = wf['v']
        same = where and v['map'] == where['map'] and v['zone'] == where['zone']
        print(f"  the plan's where: {v['zone']} / {v['sub']} (map {v['map']}), set {when(wf['at'])} ({wf['src']})"
              + ('' if same else '  <-- NOT where you stand'))

    errors = lua_list(r['errors'])
    print(f'\nLua errors from the addon: {len(errors)}')
    for e in errors[-10:]:
        print(f"  {when(e['at'])} {e['msg']}")
        if e['stack'] and args.all:
            print('    ' + str(e['stack']).replace('\n', '\n    '))
    plan = r['plan']
    if plan:
        perr, viol, cont = lua_list(plan['errors']), lua_list(plan['violations']), lua_list(plan['contests'])
        print(f"\nPlan: {plan['wants']} wants, {plan['reminders']} reminders, {len(perr)} rule errors, "
              f"{len(viol)} held by the never-lists, {len(cont)} disagreements")
        for x in perr:
            print(f"  rule error {x['rule']} ({x['phase']}, {x['char']}): {x['err']}")
        for v in viol:
            print(f"  held {v['item']}: {v['rule']} wanted to {v['fate']} it ({v['guard']})")
        for c in cont:
            print(f"  {c['item']}: {c['took']['rule']} left {c['short']['rule']} short")
    inp = r['input']                                         # OTHER-14e
    if inp:
        print(f"\nInput (OTHER-14e): interface style {inp['style']}, GamePadEnable {inp['gamePad']}, taintLog {inp['taintLog']}")
    taint = REMOTE.get('taint')
    if taint:
        lines = [x for x in taint.splitlines() if x.strip()]
        print(f'Game taint log (last {min(len(lines), 60)} of {len(lines)} lines):')
        for x in lines[-60:]:
            print('  ' + x)
    # OTHER-14i: the game's own crashes (its Errors folder): his are read here, hers come with her report
    from forever import crashlog
    if 'crashes' in REMOTE:
        crashes = REMOTE['crashes']
    else:
        game = next((x.parent for x in Path(SAVED).parents if x.name == 'WTF'), None)
        crashes = crashlog.recent(game)
    if crashes:
        print(f"\nGame crashes (the game's Errors folder, newest first, last {crashlog.CRASH_DAYS} days):")
        for x in crashlog.lines(crashes):
            print('  ' + x)
    print(f"\nCompanion: {r['header']}")
    b = r['button']
    if b:
        print(f"  big button: {b['text']} [{b['state']}] (row: {b['row']})")
    for row in lua_list(r['rows']):
        n = f"{row['n']}. " if row['n'] else ''
        extra = f"  [{row['grey']}]" if row['grey'] else ''
        place = f"  @ {row['place']} {row['dist']} yd" if row['place'] else ''
        print(f"  {n}{row['title']}{extra}{place}  ({row['rule']})")
    trips = lua_list(r['trips'])
    if trips:
        print(f'\nTrips: where the arrow led, newest last ({len(trips)})')
        for t in trips[-30:]:
            d = f" {t['dist']} yd" if t['dist'] is not None else ''
            why = f" - {t['why']}" if t['why'] else ''
            print(f"  {when(t['at'])} {t['place']}{d}: {t['title']} ({t['rule']}){why}")
            if t['also']:
                print(f"      same stop: {t['also']}")
            if t['here']:
                print(f"      where you stand: {t['here']}")
    route = lua_list(r['route'])                    # ROUTE-15: who led the way, and when it changed
    if route:
        print(f'\nRoute hand-overs (Shortest Path and our arrow), newest last ({len(route)})')
        for e in route[-30:]:
            why = f": {e['why']}" if e['why'] else ''
            where = ' / '.join(str(x) for x in (e['zone'], e['sub']) if x) or '?'
            flags = ', '.join(x for x in (('its guidance on' if e['guided'] else ''), ('ours' if e['ours'] else '')) if x)
            inst = f" (in {e['instance']})" if e['instance'] else ''
            print(f"  {when(e['at'])} {e['what']}{why} @ {where} map {e['map']}{inst}{' [' + flags + ']' if flags else ''}")
    vig = r['vignettes']
    if vig:
        lst = lua_list(vig['list']) if vig['list'] else []
        print()
        print(f"Vignettes the client listed (FARM-39): {len(lst)} seen in {vig['calls'] or 0} looks"
              + (' (no C_VignetteInfo in this client)' if vig['missing'] else ''))
        for v in lst:
            pos = v['pos']
            where = f" at {pos['x']}, {pos['y']}" if pos and pos['x'] is not None else ''
            print(f"  {when(v['at'])} {v['name']} [{v['atlas']}] type {v['type']} object {v['object']} "
                  f"minimap {v['minimap']} map {v['map']}{where}")
    hud = r['hud']
    if hud:
        errs = lua_list(hud['errors']) if hud['errors'] else []
        tracking = lua_list(hud['tracking']) if hud['tracking'] else []
        print()
        state = f"on, {hud['size']} wide" if hud['on'] else f"not showing: {hud['why']}"
        print(f"Ore HUD (FARM-40): {state}; see-through picture {'loaded' if hud['mask'] else ('missing' if hud['mask'] is False else 'not tried')}"
              + (', off for this character' if hud['off'] else ''))
        print(f"  tracking on: {', '.join(str(t) for t in tracking) or 'none'}")
        off = sorted(str(k) for k in hud['trackOff'].keys()) if hud['trackOff'] else []
        print(f"  faded: {hud['faded']} things; his mask {hud['own']} (shape {hud['shape']}); "
              f"tracking switched off meanwhile: {', '.join(off) or 'none'}")
        tl = lua_list(hud['trackLog']) if hud['trackLog'] else []
        if tl:
            print(f"  tracking changes, newest last (FARM-41b):")
            for e in tl:
                by = f" by {e['by']}" if e['by'] else ''
                print(f"    {when(e['at'])} {e['what']}{by}; on now: {e['on'] or 'none'}")
        for e in errs:
            print(f'  error: {e}')
    pr = r['probe']
    if pr:
        print()
        if pr['error']:
            print(f"Minimap probe test (FARM-41): failed: {pr['error']}")
        elif pr['missing']:
            print('Minimap probe test (FARM-41): this client has no way to ask the minimap (no UpdateMouseoverAtPoint '
                  'or C_TooltipInfo.GetMinimapMouseover)')
        else:
            tr = lua_list(pr['tracking']) if pr['tracking'] else []
            print(f"Minimap probe test (FARM-41): {pr['width']} px wide, zoom {pr['zoom']} ({pr['yards']:.0f} yd across"
                  f"{', indoors' if pr['indoors'] else ''}), turning {pr['rotate']}, HUD {'on' if pr['hud'] else 'off'}; "
                  f"tracking on: {', '.join(str(t) for t in tr) or 'none'}")
            for c in (lua_list(pr['conventions']) if pr['conventions'] else []):
                names = lua_list(c['names']) if c['names'] else []
                extra = []
                if c['refused']:
                    extra.append(f"{c['refused']} refused ({c['error']})")
                if c['blank']:
                    extra.append(f"{c['blank']} answered with no name")
                print(f"  grid, written as {c['name']}: {c['answers']} of {c['probes']} points named something"
                      + (f": {', '.join(str(n) for n in names)}" if names else '')
                      + (f"; {'; '.join(extra)}" if extra else ''))
            spots = lua_list(pr['spots']) if pr['spots'] else []
            print(f"  spots within reach: {len(spots)}")
            for s in spots:
                hits = dict(s['hits'].items()) if s['hits'] else {}
                how = dict(s['how'].items()) if s['how'] else {}
                said = '; '.join(f"{k}: {v}" for k, v in sorted(hits.items())) or ('off the minimap' if s['off'] else
                       'nothing (' + ', '.join(f"{k} {v}" for k, v in sorted(how.items())) + ')')
                print(f"    {s['node']} ({s['kind']}) {s['dist']} yd: {said}")
    procs = lua_list(r['procs']) if r['procs'] else []
    if procs:
        print(f'\nWeapon blasts measured (GEAR-13e)')
        for x in procs:
            print(f"  {x['name']}: {x['spell'] or 'blast not learned yet'}, {x['rate']:.2f} a minute, "
                  f"{x['blasts']:.1f} blasts in {x['secs']:.0f} s ({x['state']})")
    fights = lua_list(r['fights']) if r['fights'] else []
    if fights:
        print(f'\nFights from the damage meter (GEAR-13d), newest last ({len(fights)})')
        for f in fights:
            if f['note']:
                print(f"  {when(f['at'])} {f['note']}")
                continue
            for s in lua_list(f['sessions']) if f['sessions'] else []:
                spells = lua_list(s['spells']) if s['spells'] else []
                parts = []
                for sp in spells:
                    if sp['secret']:
                        parts.append('secret')
                    else:
                        parts.append(f"{sp['name']} ({sp['id']}) {sp['total']}")
                print(f"  {when(f['at'])} type {s['type']}: {s['dur']} s; " + '; '.join(parts))
                k = next((sp['keys'] for sp in spells if sp['keys']), None)
                if k:
                    print(f'      fields: {k}')
    pace = r['pace']
    if pace:
        if pace['error']:
            print(f"\nPace log (QUEST-04): error {pace['error']}")
        else:
            print(f"\nPace log (QUEST-04): {pace['fights']} fights, {pace['deaths']} deaths, {pace['openQuests']} quests open, "
                  f"{pace['finishedQuests']} finished, played {(pace['played'] or 0) / 3600:.1f} h, log limit {pace['logMax']}")
            sh = pace['shared']
            if sh:                                                     # QUEST-17i, QUEST-13i
                print(f"  measured on this PC: {pace['measured']}; from the other PC ({sh['pcs']}): {sh['turnIns']} turn-ins, "
                      f"{sh['kills']} kills alone")
            gaps = dict(pace['byGap'].items()) if pace['byGap'] else {}

            def gap_key(k):
                # QUEST-13g: fights with the partner and in other groups are listed apart, after the ones alone
                k = str(k)
                who = 2 if k.startswith('partner ') else (1 if k.startswith('group ') else 0)
                k = k.replace('partner ', '').replace('group ', '')
                elite = k.startswith('elite ')
                return (who, elite, int(k.replace('elite ', '')))
            for k in sorted(gaps, key=gap_key):
                g = gaps[k]
                print(f"  level {k}: {g['fights']} fights, {g['kills']} kills, {g['secsPerKill'] or '-'} s a kill, "
                      f"{g['xpPerKill'] or '-'} XP a kill, {g['restPerFight']} s recovering a fight, {g['deaths']} deaths")
            for f in lua_list(pace['newestFights']) if pace['newestFights'] else []:
                mobs = ', '.join(lua_list(f['m'])) if f['m'] else ''
                print(f"  {when(f['t'])} fight {f['d']} s at {f['lv']}: {f['k']} kills, {f['x']} XP"
                      f"{' (rested +' + str(f['rb']) + ')' if f['rb'] else ''}; {mobs or 'no kill line'}"
                      f"{'; started on ' + f['tg'] if f['tg'] else ''}{'; recovered ' + str(f['r']) + ' s' if f['r'] else ''}"
                      f"{' (next fight first)' if f['rn'] else ''}{'; DIED' if f['dd'] else ''}")
            for q in lua_list(pace['newestQuests']) if pace['newestQuests'] else []:
                print(f"  quest {q['id']} (level {q['ql']}): {'abandoned' if q['ab'] else str(q['xp']) + ' XP measured'}"
                      f" (game said {q['xa']} XP, {q['ma']} copper) at {q['my']}, taken at {q['lvA']}; "
                      f"{q['mins'] if q['mins'] is not None else '?'} min played ({q['toDone'] if q['toDone'] is not None else '?'}"
                      f" to objectives done); rested pool {q['rest']}")
            for dd in lua_list(pace['newestDeaths']) if pace['newestDeaths'] else []:
                mobs = ', '.join(lua_list(dd['m'])) if dd['m'] else (dd['tg'] or '?')
                print(f"  {when(dd['t'])} died at {dd['lv']} to {mobs}; back after {dd['back'] or '?'} s")
    qd = r['questData']
    if qd:
        if qd['error']:
            print(f"\nQuest data (QUEST-05): error {qd['error']}")
        else:
            c = qd['counts']
            if c:
                u = c['unpacked']
                print(f"\nQuest data (QUEST-05): {c['quests']} quests, {c['mobs']} mobs, {c['objects']} objects, {c['items']} items, "
                      f"{c['dungeons']} dungeons, {c['stories']} stories; unpacked so far {u['quests'] if u else 0} quests")
            else:
                print('\nQuest data (QUEST-05): not loaded')
            print(f"  this character finished {qd['done']} quests (read via {qd['via']})")
            for s in lua_list(qd['stories']) if qd['stories'] else []:
                print(f"  {s['zone']}: {s['finale']} {s['done']} of {s['steps']}"
                      f"{' (finished)' if s['finished'] else ''}{' (Forever new)' if s['new'] else ''}")
    ld = r['lead']                                           # UI-25b: what the arrow follows, and why
    if ld:
        print(f"\nArrow (UI-25b): follows {ld['row'] or 'nothing'} ({ld['why']}){' [grey: ' + str(ld['grey']) + ']' if ld['grey'] else ''}; "
              f"aim {ld['aim']}, pick {ld['pick']}; our waypoint {ld['wpTag']} (set while doable: {ld['wpTagDoable']}, "
              f"ours: {ld['pinOurs']}){'; his own pin' if ld['manual'] else ''}")
    rlog = lua_list(r['routeLog']) if r['routeLog'] else []   # ROUTE-15: what was sent to Shortest Path
    if rlog:
        print(f'\nRoute log (ROUTE-15), newest last ({len(rlog)})')
        for e in rlog:
            print(f"  {when(e['at'])} {e['what']}: {e['why'] if e['why'] is not None else ''}")
    pd = r['pantry']                                          # QUEST-11
    if pd and pd['pantry']:
        pp = pd['pantry']
        items = lua_list(pp['items']) if pp['items'] else []
        print(f"\nPantry (QUEST-11): {len(items)} items laid up{' (' + str(pp['why']) + ')' if pp['why'] else ''}"
              f"{', farming ' + str(pp['goldHour']) + 'c an hour' if pp['goldHour'] else ''}{'; error ' + str(pd['err']) if pd['err'] else ''}")
        for e in items[:10]:
            print(f"  {e['count']} x item {e['item']} for {e['title']} (level {e['level']}), at most {e['maxEach']}c each")
    tq = r['timed']                                           # QUEST-25
    if tq:
        tl = lua_list(tq['list']) if tq['list'] else []
        print(f"\nTimed quests (QUEST-25): {len(tl)}; the game's timers answered via {tq['via'] or 'nothing yet'}")
        for e in tl:
            left = (e['ends'] - tq['at']) if e['ends'] and tq['at'] else None
            state = 'failed' if e['failed'] else ('done: turn it in' if e['complete'] else 'running')
            print(f"  {e['title']} ({e['id']}): {state}" + (f", {int(left // 60)}:{int(left % 60):02d} left at the report" if left is not None and left > 0 else ''))
    qt = r['questTalk']                                       # QUEST-06d: what was said to quest NPCs
    if qt and qt['log']:
        tlog = lua_list(qt['log'])
        print(f"\nQuest talk (QUEST-06d), newest last ({len(tlog)})")
        for e in tlog[-12:]:
            print(f"  {when(e['at'])} {e['what']}: {e['detail']}")
    nt = lua_list(r['npcTalk']) if r['npcTalk'] else []       # QUEST-06o, 06p: each step of a conversation with an NPC
    if nt:
        stuck = sum(1 for e in nt if str(e['what']).startswith('stuck'))
        print(f"\nTalking to NPCs (QUEST-06o, kept over reloads), newest last ({len(nt)}; {stuck} stuck)")
        for e in nt[-60:]:
            shows = '+'.join(k for k in ('quest', 'gossip') if e[k]) or 'none'
            talk = e['talking'] if e['talking'] not in (None, '') else ('-' if e['talking'] == '' else '?')
            who = ', '.join(f"{k} {e[k]}" for k in ('npc', 'soft', 'target') if e[k])
            d = f" {e['detail']}" if e['detail'] is not None else ''
            print(f"  {when(e['at'])} {e['what']}{d} | windows {shows}, talking {talk}" + (f" | {who}" if who else ''))
    ws = lua_list(r['writs']) if r['writs'] else []            # CRATE-02b: the writs' orders, read whole
    if ws:
        print(f"\nWrits read (CRATE-02b), {len(ws)}")
        for w in ws:
            lines = lua_list(w['text']) if w['text'] else []
            print(f"  item {w['id']}: " + ' / '.join(str(x) for x in lines))
    tg = r['together']                                        # QUEST-13l..o: together mode
    cu = tg['catch'] if tg else None                          # QUEST-13q: catch up, both lists
    if cu and cu['mode'] in ('behind', 'ahead'):
        print(f"\nCatch up (QUEST-13q): {'behind, telling the rows' if cu['mode'] == 'behind' else 'ahead, showing hers'}; "
              f"rows told by the partner {cu['told']}, shown {cu['shown']}, heard {when(cu['toldAt']) if cu['toldAt'] else 'never'}, "
              f"last sent {cu['sentAt']}")
    if tg and (tg['active'] or tg['ended']):
        th = tg['theirs']
        print(f"\nTogether mode (QUEST-13l): {'on' if tg['active'] else 'ended by him'}, with {tg['partner']}, adventure "
              f"{tg['adventure']}; phase {tg['phase']}, {tg['left']} left to leave, {tg['later']} of his own for later"
              + (f"; theirs: ready {th['ready']}, {th['left']} left, next {th['next']}, at the meeting spot {th['atMeet']}" if th else
                 '; theirs: not told yet'))
    pt = r['partner']                                         # QUEST-13a..e
    if pt:
        if pt['error']:
            print(f"\nPartner mode (QUEST-13): error {pt['error']}")
        else:
            pa, pl = pt['partner'], pt['plan']
            print(f"\nPartner mode (QUEST-13): in a group {pt['inGroup']}, messages heard {pt['heard']}, sent {pt['sent']}, "
                  f"leads the adventure {pt['leads']}" + (f"; error {pt['err']}" if pt['err'] else '')
                  + (f"; weighing error {pt['weighErr']}" if pt['weighErr'] else ''))
            if pa:
                nlog = len(list(pa['log'].keys())) if pa['log'] else 0
                ndone = len(lua_list(pa['done'])) if pa['done'] else 0
                print(f"  partner {pa['name']}: level {pa['level']} ({pa['xp']}/{pa['xpMax']}), map {pa['map']}, {nlog} in the log, "
                      f"{ndone} finished, told {when(pa['at'])}")
            if pl:
                share = [str(x['title']) for x in lua_list(pl['share'])] if pl['share'] else []
                theirs = [str(x['title']) for x in lua_list(pl['theirs'])] if pl['theirs'] else []
                nshared = len(list(pl['shared'].keys())) if pl['shared'] else 0
                print(f"  {pl['mode']}, gap {pl['gap']}; {nshared} in both logs; to share: {', '.join(share) or '-'}; "
                      f"theirs to take: {', '.join(theirs) or '-'}")
                adv = pl['adventure']
                if adv:
                    print(f"  adventure: {adv['name']} ({adv['map']}), {adv['quests']} quests, {adv['perHour']} an hour (here {adv['here']})"
                          f"{', new to both' if adv['new'] else ''}")
            units = lua_list(pt['units']) if pt['units'] else []
            if units or pt['me']:
                # QUEST-13h: the party's names as the game reads them
                print(f"  names: me {pt['me']}; " + ('; '.join(f"{u['unit']} UnitName {u['first']!r}, {u['second']!r} -> read {u['read']!r}"
                                                           for u in units) or 'no party units read'))
            for e in (lua_list(pt['log']) if pt['log'] else [])[-8:]:
                print(f"  {when(e['at'])} {e['what']}")
    dg = r['dungeon']                                         # QUEST-10c..f
    if dg:
        if dg['error']:
            print(f"\nDungeons (QUEST-10): error {dg['error']}")
        else:
            go = dg['go']
            print(f"\nDungeons (QUEST-10): {dg['source'] or 'no journal data'}; "
                  + (f"Go: {go['name']} since {when(go['at'])}" if go else 'no Go'))
            if go:
                for pk in (lua_list(go['picks']) if go['picks'] else []):
                    extra = f" (step {pk['n']} of {pk['of']} before {pk['forTitle']})" if pk['forTitle'] else ''
                    print(f"  pick up {pk['title']} ({pk['id']}) at {pk['giver']}{extra}")
                for w in (lua_list(go['waits']) if go['waits'] else []):
                    print(f"  waits: {w['title']} ({w['id']}) from level {w['level']}")
                chain = go['chain']
                if chain:
                    print('  working on (never let go): ' + ', '.join(str(k) for k in chain.keys()))
            here = dg['here']
            if here:
                print(f"  inside: {', '.join(lua_list(here['names']))} (instance {here['id']}, {here['zone']})")
            runs = dg['runs']
            if runs:
                for name in runs.keys():
                    rr = runs[name]
                    walk = ', '.join(lua_list(rr['walk'])) if rr['walk'] else ''
                    print(f"  {name}: run {rr['n']} time(s){', inside now' if rr['inside'] else ''}"
                          f"{'; bosses met: ' + walk if walk else ''}")
    hd = r['hearth']                                          # QUEST-24
    if hd:
        b = hd['best']
        print(f"\nHearthstone (QUEST-24): set at {hd['bind']} (spot {'known' if hd['bindPlace'] else 'not recorded'}); "
              f"last weighing: {hd['last']}")
        if b and b['best']:
            bb = b['best']
            print(f"  best: {bb['name']} ({bb['zone']}) saves {bb['saves']} min a trip; yours saves {b['bindSaves']}; "
                  f"gain {b['gain']} (field {b['fieldName']}, town {b['townName']})")
    ps = r['pitStop']                                         # JOURNEY-05
    if ps:
        cur = ps['current']
        print(f"\nPit stops (JOURNEY-05): bags {ps['free']} free, gear {ps['dur']}; runways: bags {ps['bags']} min, "
              f"gear {ps['gear']} min ({ps['samples']} samples)"
              f"{'; now: ' + str(cur['name']) + ' (' + str(cur['why']) + ')' + (' arrived' if cur['arrived'] else '') if cur else ''}")
        if ps['supplies']:                                    # JOURNEY-05b
            print(f"  supplies: {ps['supplies']}")
    lp = r['levelPlan']                                       # JOURNEY-01..03
    if lp:
        if lp['error']:
            print(f"\nLevel plan (JOURNEY-01): error {lp['error']}")
        elif lp['none']:
            print(f"\nLevel plan (JOURNEY-01): none (applies {lp['applies']}){'; last build failed: ' + str(lp['err']) if lp['err'] else ''}")
        else:
            print(f"\nLevel plan (JOURNEY-01): level {lp['level']}, made {when(lp["made"])} ({lp['why']}), "
                  f"{lp['steps']} steps, about {lp['mins']} min, {lp['planned']} XP planned of {lp['need']} needed"
                  f"{', ' + str(lp['appended']) + ' added' if lp['appended'] else ''}; applies {lp['applies']}"
                  f"{', building now' if lp['building'] else ''}{'; last build failed: ' + str(lp['err']) if lp['err'] else ''}"
                  f"; off-plan samples {lp['off']}")
            if lp['levels']:                                                          # JOURNEY-10..14
                print(f"  levels {lp['levels']}: {lp['need1']} XP to the next level, about {lp['mins1']} min to it; "
                      f"{lp['stays']} zone stays, {lp['hubs']} hub merges, {lp['improved']} moves rearranged, "
                      f"{lp['ahead']} pickups ahead, {lp['later'] or 0} Later presses")
            tv = lp['travel']
            if tv:                                                                    # JOURNEY-13
                if tv['none']:
                    print(f"  travel: no flight network (data {tv['data']})")
                else:
                    print(f"  travel: {tv['known']} flight points known, {tv['priced']} prices recorded"
                          f"{', ' + str(tv['perSec']) + ' copper a flight second' if tv['perSec'] else ''}; gold an hour {tv['goldHour']}"
                          f"{'; teleports ' + str(tv['teleports']) if tv['teleports'] else ''}")
            for line in lua_list(lp['list']) if lp['list'] else []:
                print(f"  {line}")
            for line in lua_list(lp['log']) if lp['log'] else []:                   # JOURNEY-01b
                print(f"  last: {line}")
    rt = r['questRoute']
    if rt:
        take = lua_list(rt['take']) if rt['take'] else []
        skip = lua_list(rt['skip']) if rt['skip'] else []
        print(f"\nQuest route (QUEST-07): map {rt['map']}, level {rt['level']}, {rt['mode']} mode, middle {rt['median']} XP a "
              f"minute; {len(take)} taken, {len(skip)} skipped")
        for t in take[:8]:
            print(f"  take {t['title']} ({t['id']}): {t['rate']} a min, {t['mins']} min, {t['why']}")
        for t in skip[:8]:
            print(f"  skip {t['title']} ({t['id']}): {t['rate']} a min, {t['why']}")
        for d in lua_list(rt['drop']) if rt['drop'] else []:
            print(f"  let go {d['title']} ({d['id']}): {d['why']}")
        lp = rt['loop']                                          # QUEST-07j, QUEST-07l: the loop
        if lp:
            print(f"  loop (QUEST-07j): {lp['stops']} stops, about {lp['mins']} min of legs; weighed in {lp['ms']} ms; "
                  f"{lp['asked']} legs asked of Shortest Path")
            for l in lua_list(lp['legs']) if lp['legs'] else []:
                print(f"    {l['kind']} {l['title']} ({l['q']}): {l['secs']} s")
        if rt['lastRun'] or rt['lastErr']:                      # QUEST-15d
            le = rt['lastErr']
            print(f"  last weighed {when(rt['lastRun']) if rt['lastRun'] else 'never this session'}"
                  f"{'; last error ' + when(le['at']) + ': ' + str(le['err']) if le else ''}")
        nx = rt['next']
        if nx:
            print(f"  next maps (QUEST-07g): this map {nx['here']} XP an hour")
            for m in lua_list(nx['maps']) if nx['maps'] else []:
                print(f"    {m['name']} ({m['map']}): {m['quests']} quests, {m['perHour']} XP an hour, trip {m['trip']} min"
                      f"{' (guessed)' if m['guessed'] else ''}, from {m['giver']}")
        if rt['nextErr']:
            print(f"  next maps error: {rt['nextErr']}")
        lt = rt['trip']                                          # QUEST-26: the trip to the next level
        if lt:
            if lt['back']:
                print(f"  level trip (QUEST-26a): level {lt['back']} reached: back to town")
            else:
                print(f"  level trip (QUEST-26): to level {lt['level']}, {lt['need']} XP needed: his log {lt['logXp']}, with the "
                      f"picks {lt['have']}; {lt['cut']} picks for the next level" + (f"; about {lt['kills']} kills short"
                                                                                    if lt['kills'] else ''))
        g = rt['guard']
        if g:
            print(f"  finale guard (QUEST-17b): {g['title']} level {g['level']}, full to {g['limit']} (window {g['window']}), "
                  f"projected {g['projected']}, {g['held']} held back")
    finds = lua_list(r['finds']) if r['finds'] else []
    if finds:
        print(f'\nFind presses (UI-14a), newest last ({len(finds)})')
        for e in finds:
            arg = f" {e['arg']}" if e['arg'] else ''
            print(f"  {when(e['at'])} {e['kind']}{arg}: {e['n']} found; picked {e['picked']}"
                  f"{' (Shortest Path leads)' if e['spf'] else ''}; said: {e['text']}")
            if e['top']:
                print(f"      nearest: {e['top']}")
    reads = lua_list(r['trainerReads']) if r['trainerReads'] else []
    if reads:
        print(f'\nTrainer reads (TRAIN-15a), newest last ({len(reads)})')
        for e in reads:
            print(f"  {when(e['at'])} {e['name']} ({e['npc']}) at level {e['level']}: shown {e['shown']}, with every filter"
                  f" {e['all']} after {e['tries']} reads, kept {e['kept']}; his filters: {e['filters']}"
                  f"{'' if e['open'] else '; the window closed meanwhile'}")
    craft = lua_list(r['craft']) if r['craft'] else []
    if craft:
        print(f'\nCraft trace (PROF-35b), newest last ({len(craft)})')
        for e in craft[-60:]:
            n = f" x{e['n']} over {e['span']} s" if (e['n'] or 1) > 1 else ''
            dd = f": {e['d']}" if e['d'] else ''
            print(f"  {e['ago']} s ago  {e['ev']}{dd}{n}")
    loot = lua_list(r['loot']) if r['loot'] else []
    if loot:
        print(f'''
Loot window events (BAG-19), newest last ({len(loot)})''')
        for e in loot[-60:]:
            n = f" x{e['n']} over {e['span']} s" if (e['n'] or 1) > 1 else ''
            d = f": {e['d']}" if e['d'] else ''
            print(f"  {e['ago']} s ago  {e['ev']}{d}{n}")
    rt = r['route']
    if rt and rt['circuit']:
        print(f"\nFarm circuit (ROUTE-09, our waypoints): {rt['circuit']}")
    if rt and rt['on']:
        print(f"\nShortest Path: following={rt['follow']} ours now={rt['ours']} ended={rt['ended']}; {rt['settings']}")
        for s in lua_list(rt['stops']):
            print(f'  stop {s}')
        if rt['walk']:
            print(f"  its walk: {rt['walk']}")
        if rt['lead']:
            print(f"  ours leads: {rt['lead']}")
        if not rt['goal'] and rt['follow']:
            print(f"  no journey: Journey says {rt['journeyWhy']}, Guidance says {rt['guideWhy']}, {rt['sentAgo']} s after"
                  f" we sent it{'; our straight arrow leads (' + str(rt['noWay']) + ')' if rt['noWay'] else ''}")
        if rt['goal']:
            print(f"  its journey to {rt['goal']}, {rt['secondsLeft']} s left:")
        for leg in lua_list(rt['legs']):
            print(f'    {leg}')
    pl = r['plates']
    if pl:
        print(f"\nNumbers overhead (ROUTE-14): {pl['seen']} nameplates seen, {pl['shown']} numbered, {pl['wanted']} errand"
              f" places wanted; friendly NPC nameplates CVar = {pl['friendlyNPCs']}")
        for s in lua_list(pl['list']):
            print(f'  {s}')
    ex = r['exec']
    giveups = lua_list(ex and ex['giveups'])
    if (ex and ex['busy']) or giveups:
        print(f"\nActions: busy={ex['busy']}; gave up {len(giveups)} times")
        for g in giveups[-8:]:
            print('  ' + ', '.join(f'{k}={g[k]}' for k in ('action', 'why', 'at') if g[k] is not None))
    slow = lua_list(r['slow'])
    if slow:
        print(f'\nSlow frames: {len(slow)} (newest last)')
        for s in slow[-12:]:
            if s['kind'] == 'parts':
                # the session's timed parts, the heaviest first (Game/Readouts.lua O.flush)
                rows = [p for p in lua_list(s['parts']) if p is not None]
                rows.sort(key=lambda p: -(p['total'] or 0))
                print(f"  {when(s['at'])} session parts ({s['hitches']} hitches): " +
                      '; '.join(f"{p['label']} {p['total']} ms in {p['n']}, max {p['max']}" for p in rows[:6]))
                # OTHER-14 (11-27): the memory each part made (what the collector later cleans up), the most first
                mem = [p for p in rows if p['kb']]
                mem.sort(key=lambda p: -(p['kb'] or 0))
                if mem or s['madeMinMb']:
                    print(f"      memory made: {s['madeMinMb']} MB a minute by every addon; ours: " +
                          '; '.join(f"{p['label']} {round((p['kb'] or 0) / 1024, 1)} MB (most in one {round((p['kbMax'] or 0) / 1024, 1)} MB)"
                                    for p in mem[:8]))
            elif s['frame'] is not None:
                extra = (f", made {round(s['madeKb'] / 1024, 1)} MB" if s['madeKb'] else '') + \
                        (f", collector freed {round(s['freedKb'] / 1024, 1)} MB" if s['freedKb'] else '')
                print(f"  {when(s['at'])} frame {s['frame']} ms, ours {s['ours']} ms, top: {s['top']} {s['topMs']} ms{extra}")
            else:
                print('  ' + ', '.join(f'{k}={s[k]}' for k in ('ms', 'part', 'share') if s[k] is not None))
    # OTHER-14 (11-27): the rules whose one piece of plan work held a frame longest this session
    rms = [x for x in lua_list(r['ruleMs']) if x is not None]
    if rms:
        print('  longest plan pieces by rule: ' + ', '.join(f"{x['rule']} {x['ms']} ms" for x in rms))
    # OTHER-14c: the plan's builds this session, and what started them
    rp = r['replans']
    if rp and rp['builds']:
        mins = max(1, ((r['at'] or 0) - (rp['since'] or r['at'] or 0)) / 60)
        kinds = sorted(((k, v) for k, v in rp['startedBy'].items()), key=lambda kv: -kv[1]) if rp['startedBy'] else []
        print(f"\nPlan builds this session: {rp['builds']} in {mins:.0f} min (one every {60 * mins / rp['builds']:.0f} s); "
              "started by (a build counts each kind of fact that changed before it):")
        print('  ' + ', '.join(f'{k} {v}' for k, v in kinds[:20]))
    # OTHER-14b: the game's addon list; every one not loaded, and any whose name asks (Questie)
    addons = r['addons']
    if addons and addons['error']:
        print(f"\nAddons in the game: could not be read: {addons['error']}")
    elif addons:
        rows = lua_list(addons)
        off = [a for a in rows if not a['loaded']]
        print(f'\nAddons in the game: {len(rows)}, {len(rows) - len(off)} loaded')
        for a in off:
            deps = f", needs {', '.join(lua_list(a['deps']))}" if a['deps'] else ''
            print(f"  not loaded: {a['name']} (reason {a['reason'] or '-'}, on/off for this character {a['state'] or '-'}, "
                  f"loadable {a['loadable']}{deps})")
        on = sorted(str(a['name']) for a in rows if a['loaded'])
        if on:
            print('  loaded: ' + ', '.join(on))
    # OTHER-14d: every addon's blocked or forbidden action, and every addon switched off, kept over reloads
    bl = lua_list(r['blockedLog']) if r['blockedLog'] else []
    if bl:
        print(f'\nActions the game blocked, every addon (kept over reloads): {len(bl)}, newest last')
        for b in bl[-15:]:
            print(f"  {when(b['at'])} {b['event'].replace('ADDON_ACTION_', '').lower()}: {b['addon']} {b['fn']}"
                  f" at {b['place']}{' in combat' if b['combat'] else ''}")
    off = lua_list(r['addonsOff']) if r['addonsOff'] else []
    if off:
        print(f'\nAddons switched off (kept over reloads): {len(off)}, newest last')
        for o in off[-15:]:
            print(f"  {when(o['at'])} {o['addon']} by {o['by']} ({o['what']}) at {o['place']}{' in combat' if o['combat'] else ''}")
    # OTHER-14l: each block with the addon's own calls of the 30 s before it
    bt = lua_list(r['blockTrail']) if r['blockTrail'] else []
    if bt:
        print(f'\nWhat the addon did before each block (OTHER-14l, kept over reloads), newest last ({len(bt)})')
        for b in bt[-6:]:
            print(f"  {when(b['at'])} {str(b['event']).replace('ADDON_ACTION_', '').lower()}: {b['addon']} {b['fn']}")
            calls = lua_list(b['calls']) if b['calls'] else []
            for c in calls[-25:]:
                d = f" {c['d']}" if c['d'] else ''
                print(f"      {c['ago']} s before: {c['what']}{d}")
            if not calls:
                print('      nothing of ours in the 30 s before')
    ts = lua_list(r['taintSeen']) if r['taintSeen'] else []          # OTHER-14o
    tl = r['taintLooked']
    if ts or tl:
        print(f"\nGame values carrying an addon's name (OTHER-14o, gamepad style, the first time each session, kept over "
              f"reloads), newest last ({len(ts)})")
        if tl:
            print(f"  this session's last look {when(tl['at'])} after {tl['why']}: {tl['looked']} values looked at, "
                  f"{tl['found']} carrying a name, {tl['new']} new")
        for x in ts[-40:]:
            print(f"  {when(x['at'])} after {x['why']}: {x['path']} by {x['by']} ({x['what']})")
            ev = lua_list(x['events']) if x['events'] else []
            if ev:
                print('      the game just before: ' + ', '.join(
                    f"{e['what']}{' x' + str(int(e['n'])) if e['n'] and e['n'] > 1 else ''} {e['ago']} s" for e in ev[-12:]))
            calls = lua_list(x['calls']) if x['calls'] else []
            if calls:
                print('      ours just before: ' + ', '.join(f"{c['what']} {c['ago']} s" for c in calls[-8:]))
    logins = lua_list(r['addonsAtLogin']) if r['addonsAtLogin'] else []
    if logins:
        print(f'\nAddons off at each login (kept over reloads), newest last:')
        for x in logins[-10:]:
            print(f"  {when(x['at'])} {str(x['char']).split('-')[0]}: {x['off'] or 'none off'}")
    blocked = lua_list(r['blocked'])
    if blocked:
        print(f'\nActions the game blocked: {len(blocked)}')
        for b in blocked[-8:]:
            print(f"  {when(b['at'])} {b['event']}: {b['fn']}")
    h = r['house']
    if h and h['open'] is not None:
        q = h['quote']
        print(f"\nAuction house: open={h['open']} busy={h['busy']} checksLeft={h['checksLeft']} autoOff={h['autoOff']}")
        if q:
            print(f"  quote: {q['key']} x{q['qty']} how={q['how']} total={q['total']} asked {round(h['clock'] - q['at'], 1)} s before")
        if h['exec']:
            print(f"  action in flight: {h['exec']['name']} tries={h['exec']['tries']} waitingPress={h['exec']['waitingPress']}")
    sc = r['scan']
    if sc:
        keys = sorted(str(k) for k in sc.keys())
        print('\nFull scan: ' +', '.join(f'{k}={sc[k]}' for k in keys if lua.eval('type')(sc[k]) != 'table'))
    hl = lua_list(r['houseLog'])
    if hl:
        print(f'\nAuction house log (last {min(len(hl), 25)}):')
        for e in hl[-25:]:
            print(f"  {when(e['at'])} {e['what']} {e['args']}")
    chat = lua_list(r['chat'])
    # OTHER-14m (11-25: "do these go in the debug files that i send?"): every error it caught and said, each once
    caught = {}
    for c in chat:
        t = str(c['text'])
        if ' failed: ' in t or 'attempt to ' in t or 'stack traceback' in t:
            e = caught.setdefault(t[:200], {'n': 0, 'at': None})
            e['n'] += 1
            e['at'] = c['at']
    if caught:
        print(f'\nErrors the addon caught and said (OTHER-14m): {len(caught)}')
        for k, e in caught.items():
            print(f"  {e['n']}x, last {when(e['at'])}: {k}")
    print(f'\nThe addon said (last {min(len(chat), 12)}):')
    for c in chat[-12:]:
        print(f"  {when(c['at'])} {c['text']}")
    readouts = r['readouts']
    if readouts:
        for word in ('plan', 'rules', 'poisons', 'gear', 'room', 'bank', 'import', 'scan', 'version'):
            lines = lua_list(readouts[word])
            if lines:
                show = lines if args.all else lines[:8]
                print(f'\n/af {word}:' + ('' if args.all or len(lines) <= 8 else f' (first 8 of {len(lines)}; --all for the rest)'))
                for line in show:
                    print('  ' + str(line))
    snap = r['snapshot']
    if snap:
        # SKILL-08a: the realm clock as read, and when the addon puts the next fishing tournament
        off, start, fisher, n = lua.eval('''function(s)
            local view = NS.Snapshot.restore(s):view(s.now)
            local cal = view:get('calendar', 'account')
            local ctx = NS.Rules.context(view, s.char, s.char, {id = 'SKILL-08'}, {holdingsOf = function() return {} end})
            local start = NS.Skill and NS.Skill.tourney and NS.Skill.tourney(ctx)
            return cal and cal.offset, start, ctx:setting('fisherman'), cal and cal.events and #cal.events or 0
        end''')(snap)
        lead = 'not read yet (taken as the server clock)' if off is None else f'{off / 3600:+g} h on the server clock'
        print(f'\nRealm clock (SKILL-08a): {lead}; {n} holidays read; fisherman {fisher}')
        if start:
            print(f'  next fishing tournament: {when(start)} on this PC\'s clock')
        _, same, _ = lua.eval('function(s) return NS.Snapshot.replay(s) end')(snap)
        print('\nReplay of its snapshot: ' + ('the planner decides the same here.' if same
                                             else 'DIFFERENT here: the planner disagrees with the game (python replay.py shows how).'))
    elif r['snapshotError']:
        print('\nNo snapshot:', r['snapshotError'])
    elif r['snapshotAged']:
        print('\nNo snapshot: dropped a day after the report (OTHER-11b, the memory it held)')
    return 0


if __name__ == '__main__':
    sys.exit(main())
