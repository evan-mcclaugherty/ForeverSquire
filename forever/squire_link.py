"""ForeverSquire's side of the desktop link, in the app (squire/spec/foundation.md, Desktop link).

Each pass, for every account's ForeverSquire saved file that changed (the game writes it only at a reload or logout,
Q-SV-01):
- keep a copy of it, the start of a session replay;
- answer the questions in its outbox;
- take its Send debug report;
- keep its quest notes for the shared discoveries (QUEST-23), which the app sends up at its next pass.
Then write the addon's Data/FromApp.lua: the answers, the acks and how long the app took, so the addon knows when to
offer "Sync 2 of 2". ArthasForever2's data is carried over once (squire_convert) as Data/Import.lua while ForeverSquire
is installed and has not taken it. Nothing here touches ArthasForever2's own pass."""
import json
import time
from pathlib import Path

from forever import savedvars, squire_convert
from forever.sync import lua_exact

ADDON = 'ForeverSquire'
AF2 = 'ArthasForever2'
KEEP_SAVES = 20               # saved-file copies kept per account
KEEP_ANSWERS = 200
MARGIN = 10                   # seconds added to a measured time
MIN_TOOK = 15

# Each kind of question the app answers: kind -> function(request, ForeverSquireDB) -> answer: 'journey' (Leveling's),
# 'journey2' (Party's journey for two, squire/spec/party.md); 'ping' checks the round trip.
def _journey(request, db, ctx):
    from forever import squire_journey             # lupa and the quest data load only when a journey is asked
    return squire_journey.answer(request, db, ctx)


def _journey2(request, db, ctx):
    from forever import squire_journey             # the journey for two (squire/spec/party.md)
    return squire_journey.answer_pair(request, db, ctx)


# Each answerer takes (the request, the saved ForeverSquireDB, ctx = {game, addon_dir, base, log}).
# 'prices' (AH-36): a scan's prices are written in the same pass that imports it (sync.py imports the scans, then
# squire_prices writes Data/PriceData.lua, then this pass answers), so the answer is only the word that they are there.
ANSWERERS = {'ping': lambda request, db, ctx=None: {'pong': True}, 'journey': _journey, 'journey2': _journey2,
             'prices': lambda request, db, ctx=None: {'prices': True}}


# QUEST-23 (11-24: "then after the next reload or log or something then all of the quest problems get sent to you"): the
# quest notes Quests keeps (its log 'notes': a giver not there, a quest not offered, a mark taken back) go up with the
# shared discoveries as ArthasForever2's did: kind 'fact', 'questNote:<key>', so quest_notes.py reads both addons' alike.
# Never shared back (sync.SENT_FACTS); no Send debug needed.
NOTE_IDENT_MAX = 64


def quest_note_records(db):
    """ForeverSquireDB's quest notes as shared-discovery records."""
    quests = ((db or {}).get('modules') or {}).get('Quests') or {}
    notes = (quests.get('logs') or {}).get('notes')
    rows = notes.values() if isinstance(notes, dict) else (notes or [])
    out = []
    for e in rows:
        if not isinstance(e, dict) or not e.get('at') or not e.get('kind'):
            continue
        key = f"{int(e['at'])}:{e['kind']}:{e.get('quest') or e.get('npc') or ''}"
        ident = f'questNote:{key}'
        if len(ident) > NOTE_IDENT_MAX:
            continue
        v = dict(e)
        v['addon'] = ADDON
        out.append({'kind': 'fact', 'ident': ident, 'at': int(e['at']), 'data': {'kind': 'questNote', 'key': key, 'v': v}})
    return out


def keep_quest_notes(store_db, db):
    """The notes into the app's own 'mine' table (store.save_mine, sent at the next upload); how many were new."""
    from forever import store
    n = store.save_mine(store_db, quest_note_records(db))
    if n:
        store_db.commit()
    return n


def saved_files(game):
    out = []
    for account in sorted((Path(game) / 'WTF' / 'Account').glob('*')):
        f = account / 'SavedVariables' / f'{ADDON}.lua'
        if f.is_file():
            out.append((account.name, f))
    return out


def af2_file(game, account):
    f = Path(game) / 'WTF' / 'Account' / account / 'SavedVariables' / f'{AF2}.lua'
    return f if f.is_file() else None


def addon_dir(game):
    folder = Path(game) / 'Interface' / 'AddOns' / ADDON
    return folder if (folder / f'{ADDON}.toc').is_file() else None


def _section(db, module):
    m = ((db or {}).get('modules') or {}).get(module) or {}
    return m.get('account') or {}


def keep_copy(path, account, base):
    """The saved file as the game wrote it at this reload, for session replay; the newest KEEP_SAVES kept."""
    folder = Path(base) / 'squire-saves'
    folder.mkdir(parents=True, exist_ok=True)
    target = folder / f'{account}-{int(path.stat().st_mtime)}.lua'
    if not target.exists():
        target.write_bytes(path.read_bytes())
    mine = sorted(folder.glob(f'{account}-*.lua'), key=lambda p: p.stat().st_mtime)
    for old in mine[:-KEEP_SAVES]:
        old.unlink(missing_ok=True)
    return target


def keep_walks(base, account, db, st):
    """ROUTE-27 (12-14): the walks ForeverSquire packed in this save (its Walks module's chunks, one string each: "1|seq|
    key|continent|map|t0|tx|ty|points"), appended to squire-walks/<account>.txt, a chunk a line, each chunk once (its seq
    past the last one kept; a save whose seq starts again from 1 is a new saved file, read from its start). The game
    keeps only its newest chunks; this file keeps them all, for learning the ways in. How many were new."""
    chunks = _section(db, 'Walks').get('chunks') or []
    if isinstance(chunks, dict):
        chunks = [v for _, v in sorted(chunks.items(), key=lambda kv: int(kv[0]))]
    seqs = []
    for c in chunks:
        parts = str(c).split('|', 2)
        seqs.append(int(parts[1]) if len(parts) > 2 and parts[1].isdigit() else 0)
    kept = st.setdefault('walks', {})
    last = int(kept.get(account) or 0)
    top = max(seqs or [0])
    if top < last:                              # a new saved file (the old one gone): its chunks from the start
        last = 0
    new = [c for c, q in zip(chunks, seqs) if q > last]
    if new:
        folder = Path(base) / 'squire-walks'
        folder.mkdir(parents=True, exist_ok=True)
        with open(folder / f'{account}.txt', 'a', encoding='utf-8', newline='\n') as out:
            for c in new:
                out.write(str(c).replace('\n', ' ') + '\n')
    kept[account] = max(top, last)
    return len(new)


def keep_plans_current(db, ctx, st, log=print):
    """JOURNEY-18d (12-14: "i don't want to have to make a new leveling path every, single, time, i login or switch
    characters that's rediculous"): every character of this save with a plan whose plan the game would ask again at its
    next load (squire_journey.out_of_date) is planned again now, from this save (a character logged out stands where it
    left), and written where the game reads it: the login finds it current, no Sync. Once a character's saved state and
    route rules: a plan that cannot be made better is not tried again until the character changes. The keys planned."""
    from forever import squire_journey
    store = squire_journey.load_store(ctx.get('base')) if ctx.get('base') else {}
    mods = (db or {}).get('modules') or {}
    chars = (mods.get('Characters') or {}).get('chars') or {}
    lev = (mods.get('Leveling') or {}).get('chars') or {}
    drs = (mods.get('Director') or {}).get('chars') or {}
    qss = (mods.get('Quests') or {}).get('chars') or {}
    tried = st.setdefault('plansKept', {})
    aside = st.setdefault('asideKept', {})       # JOURNEY-30d: the plan made for a quest set aside, by character
    out = []
    for key, c in sorted(chars.items() if isinstance(chars, dict) else []):
        why = squire_journey.out_of_date(store.get(key), c, lev.get(key) if isinstance(lev, dict) else None,
                                         drs.get(key) if isinstance(drs, dict) else None,
                                         qss.get(key) if isinstance(qss, dict) else None)
        if not why:
            continue
        stamp = (store.get(key) or {}).get('stamp')
        if why.startswith('you set ') and stamp and aside.get(key) == stamp:
            continue                             # JOURNEY-30d: a plan of ours still holding it is the app's best
        mark = [c.get('level'), c.get('at'), c.get('map'), squire_journey.ROUTE_RULES, stamp]
        if tried.get(key) == mark:
            continue
        tried[key] = mark
        ans = squire_journey.answer({'id': f'{key}#kept', 'kind': 'journey'}, db, ctx)
        if isinstance(ans, dict) and ans.get('error'):
            log(f'ForeverSquire: no new plan for {key} ({why}): {ans["error"]}')
            continue
        log(f'ForeverSquire: planned {key} again ({why}) in {ans.get("seconds")} s')
        if why.startswith('you set ') and isinstance(ans, dict) and ans.get('stamp'):
            aside[key] = ans['stamp']
        out.append(key)
    return out


# JOURNEY-18 (11-30: "i need to be able to trigger a new leveling path myself from the desktop app"): the characters
# ForeverSquire knows on this PC (each account's saved file), the one played last first; and a journey planned again for
# one of them on his press, from his saved file as the game last wrote it (at his last /reload), written where the game
# reads it at the next.
def characters(game):
    out = []
    for account, f in saved_files(game):
        try:
            db = savedvars.load_file(f).get('ForeverSquireDB') or {}
        except Exception:
            continue
        chars = ((db.get('modules') or {}).get('Characters') or {}).get('chars') or {}
        for key, c in (chars.items() if isinstance(chars, dict) else []):
            if isinstance(c, dict) and c.get('level'):
                out.append({'key': str(key), 'account': account, 'file': str(f), 'level': c.get('level'),
                            'at': c.get('at') or 0})
    out.sort(key=lambda c: (-(c['at'] or 0), c['key']))
    return out


def new_journey(game, key, base=None, log=print):
    """JOURNEY-18: the answer squire_journey gives the game's own ask ({'stamp', 'visits', 'steps', 'seconds'} or
    {'error'}), made now for `key`."""
    from forever.sync import home
    from forever import squire_journey
    base = Path(base) if base else home()
    for account, f in saved_files(game):
        try:
            db = savedvars.load_file(f).get('ForeverSquireDB') or {}
        except Exception as exc:
            return {'error': f'the saved file could not be read: {exc}'}
        chars = ((db.get('modules') or {}).get('Characters') or {}).get('chars') or {}
        if isinstance(chars, dict) and key in chars:
            ctx = {'game': game, 'addon_dir': addon_dir(game), 'base': base, 'log': log}
            ans = squire_journey.answer({'id': key + '#app', 'kind': 'journey'}, db, ctx)
            ans['saved'] = f.stat().st_mtime
            c = chars.get(key) or {}
            ans['level'], ans['zone'] = c.get('level'), c.get('zone')     # JOURNEY-18a: what that save had
            return ans
    return {'error': 'no saved file of this PC knows ' + key}


def zone_page(game, key, base=None):
    """JOURNEY-27 (11-30 later, his "i wouldn't mind the visual"): the quest chains of the zone `key` stands in, as a
    page (zone-map.html in the app's folder): {'path', 'zone'} or {'error'}."""
    import json
    from forever.sync import home
    from forever import squire_journey, zone_map
    base = Path(base) if base else home()
    for account, f in saved_files(game):
        try:
            db = savedvars.load_file(f).get('ForeverSquireDB') or {}
        except Exception as exc:
            return {'error': f'the saved file could not be read: {exc}'}
        chars = ((db.get('modules') or {}).get('Characters') or {}).get('chars') or {}
        if isinstance(chars, dict) and key in chars:
            try:
                journeys = json.loads((base / 'squire-journeys.json').read_text(encoding='utf-8'))
            except (OSError, ValueError):
                journeys = {}
            zones = Path(game) / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
            host = squire_journey.Host(addon_dir(game))
            html, zone = zone_map.build(host, db, key, zones if zones.is_file() else None, journeys.get(key))
            out = base / 'zone-map.html'
            out.write_text(html, encoding='utf-8')
            return {'path': str(out), 'zone': zone}
    return {'error': 'no saved file of this PC knows ' + key}


def load_state(base):
    try:
        st = json.loads((Path(base) / 'squire-state.json').read_text(encoding='utf-8'))
    except (OSError, ValueError):
        st = {}
    for k in ('seen', 'answered', 'took', 'acked'):
        st.setdefault(k, {})
    return st


def save_state(base, st):
    p = Path(base) / 'squire-state.json'
    tmp = p.with_suffix('.json.new')
    tmp.write_text(json.dumps(st, indent=1, sort_keys=True), encoding='utf-8')
    tmp.replace(p)


def app_version():
    """JOURNEY-01c: this app's version (forever/app.py's APP_VERSION), for the game to ask a failed question again once
    the app is new."""
    import sys
    for name in ('forever.app', '__main__'):
        v = getattr(sys.modules.get(name), 'APP_VERSION', None)
        if v:
            return v
    try:
        from forever.app import APP_VERSION
        return APP_VERSION
    except Exception:
        return None


class _NoHost:
    def ask(self, *a):
        return None


def learn_ways_in(game, base, db):
    """ROUTE-27a (12-15: "no just start tracking where i walk"): the ways in every kept walk teaches (forever/walk_gates.py),
    for the game's Way in module (FromApp's data 'waysIn')."""
    from forever import squire_journey, walk_gates, walks
    zones = Path(game) / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
    folder = Path(base) / 'squire-walks'
    if not zones.is_file() or not folder.is_dir():
        return []
    chunks = []
    for f in sorted(folder.glob('*.txt')):
        chunks += walks.load(f)
    if not chunks:
        return []
    world = squire_journey.World(_NoHost(), zones, 'A', squire_journey.map_bounds(db))
    return walk_gates.learn(chunks, world)


def from_app_text(st, imported_scans=None):
    answered = {rid: True for rid in st['answered']}
    data = {'stamp': int(time.time()), 'answered': answered, 'answers': st['answered'], 'took': st['took'],
            'acked': st['acked']}
    if st.get('waysIn'):                   # ROUTE-27a: the game's Link 'data' ask
        data['data'] = {'waysIn': st['waysIn']}
    if app_version():
        data['app'] = app_version()
    if imported_scans:                     # the Auction module drops these from its saved list (squire/spec/gold.md)
        data['importedScans'] = list(imported_scans)
    return ('-- Written by the ForeverSquire app at each pass (forever/squire_link.py). Data only.\n'
            'local _, FS = ...\n'
            'FS.fromApp = ' + lua_exact(data) + '\n')


def _write(target, text):
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix('.lua.new')
    tmp.write_text(text, encoding='ascii')
    tmp.replace(target)


def _holds_import(path):
    try:
        with open(path, 'r', encoding='ascii', errors='replace') as f:
            return 'FS.imported = {' in f.read(4000)
    except OSError:
        return False


def planner_ready(adir):
    """OTHER-18: the installed ForeverSquire takes the app's plans (its Data/Plans.lua listed, its routes there)."""
    if adir is None:
        return False
    adir = Path(adir)
    try:
        return (adir / 'Services' / 'CraftRoutes.lua').is_file() and 'Data\\Plans.lua' in (
            adir / f'{ADDON}.toc').read_text(encoding='utf-8', errors='replace')
    except OSError:
        return False


def installed_version(adir):
    import re
    try:
        m = re.search(r'^## Version:\s*(\S+)', (Path(adir) / f'{ADDON}.toc').read_text(encoding='utf-8', errors='replace'), re.M)
    except OSError:
        return None
    return m.group(1) if m else None


def pass_once(game, log=print, base=None, imported_scans=None, store_db=None, plan=True):
    """One pass; returns what it did, for the log and the tests. store_db: the app's own database (sync.py's), for the
    quest notes it shares (QUEST-23). plan: the app's plans from each new save (OTHER-18)."""
    from forever.sync import home
    base = Path(base) if base else home()
    st = load_state(base)
    did = []
    accounts = []
    ctx = {'game': game, 'addon_dir': addon_dir(game), 'base': base, 'log': log}
    for account, f in saved_files(game):
        accounts.append(account)
        mtime = f.stat().st_mtime
        if st['seen'].get(str(f)) == mtime:
            continue
        st['seen'][str(f)] = mtime
        keep_copy(f, account, base)
        try:
            db = savedvars.load_file(f).get('ForeverSquireDB') or {}
        except Exception as exc:                # the game may be mid-write: read again next pass
            st['seen'].pop(str(f), None)
            log(f'ForeverSquire: {f.name} not read yet: {exc}')
            continue
        for rid, req in (_section(db, 'Desktop link').get('requests') or {}).items():
            kind = (req or {}).get('kind')
            if rid in st['answered'] or kind not in ANSWERERS:
                continue
            ans = ANSWERERS[kind](req, db, ctx)
            if isinstance(ans, dict) and ans.get('error') and app_version():
                ans['app'] = app_version()           # JOURNEY-01c: asked again once the app is new
            st['answered'][rid] = ans
            st['took'][kind] = max(MIN_TOOK, int(time.time() - mtime) + MARGIN)
            did.append(f'answered {kind}')
        # OTHER-14q: every report waiting in the saved file (the last few), not only the newest
        dbg = _section(db, 'Debug')
        waiting = dbg.get('reports')
        if isinstance(waiting, dict):
            waiting = [v for _, v in sorted(waiting.items(), key=lambda kv: str(kv[0]))]
        waiting = [r for r in (waiting if isinstance(waiting, list) else []) if isinstance(r, dict) and r.get('at')]
        report = dbg.get('report')
        if isinstance(report, dict) and report.get('at') and all(r.get('at') != report['at'] for r in waiting):
            waiting.append(report)
        kept = st.setdefault('debugKept', [])
        for report in sorted(waiting, key=lambda r: float(r.get('at') or 0)):
            if report['at'] in kept or st['acked'].get('debug') == report['at']:
                continue
            folder = base / 'squire-debug'
            folder.mkdir(parents=True, exist_ok=True)
            (folder / f'{account}-{int(report["at"])}.json').write_text(json.dumps(report, indent=1), encoding='utf-8')
            st['acked']['debug'] = report['at']
            kept.append(report['at'])
            did.append('debug report kept')
        del kept[:-20]
        if store_db is not None:
            try:
                n = keep_quest_notes(store_db, db)
                if n:
                    did.append(f'{n} quest notes kept for sharing')
            except Exception as exc:              # sharing never stands in the way of the rest
                log(f'ForeverSquire: quest notes not kept: {exc}')
        try:
            n = keep_walks(base, account, db, st)                     # ROUTE-27
            if n:
                did.append(f'{n} walks kept')
            if n or 'waysIn' not in st:
                ways = learn_ways_in(game, base, db)                  # ROUTE-27a
                if ways != st.get('waysIn', []):
                    did.append(f'{len(ways)} ways in learned from the walks')
                st['waysIn'] = ways
        except Exception as exc:                  # never in the way of the rest
            log(f'ForeverSquire: walks not kept: {exc}')
        if plan and ctx['addon_dir'] is not None:
            try:
                n = keep_plans_current(db, ctx, st, log)                # JOURNEY-18d: after the answers above
                if n:
                    did.append(f'{len(n)} leveling plans kept current')
            except Exception as exc:              # never in the way of the rest
                log(f'ForeverSquire: plans not kept current: {exc!r}')
        if db.get('importStamp'):
            st['importTaken'] = db['importStamp']
    while len(st['answered']) > KEEP_ANSWERS:
        st['answered'].pop(next(iter(st['answered'])))
    adir = addon_dir(game)
    # OTHER-18 (12-01, his lag: "we move crafting to the app"): the heavy planners run here, for the game's next load
    # (forever/squire_plans.py), once for each save and each installed version (an update plans again at once); a plan
    # that fails leaves the game planning on its own until the next save
    if plan and planner_ready(adir):
        version = installed_version(adir)
        planned = st.setdefault('plans', {})
        for account, f in saved_files(game):
            stamp = [version, f.stat().st_mtime]
            if planned.get(account) == stamp:
                continue
            planned[account] = stamp
            try:
                from forever import squire_plans
                db = savedvars.load_file(f).get('ForeverSquireDB') or {}
                chunk = squire_plans.plan_account(f, db, adir, account, log=log)
                if chunk:
                    squire_plans.write_plans(adir, base, account, chunk)
                    did.append('crafting planned')
            except Exception as exc:
                log(f'ForeverSquire: no plan from this save: {exc!r}')
    if adir is not None:
        # The source addons on this PC: what updated is built again into the game's ForeverSquire/Data, and loads at the
        # next reload (forever/squire_sources.py; 11-28: "the newest data everytime one of those addons updates").
        from forever import squire_sources
        sources_state = st.setdefault('sources', {})
        for name in squire_sources.refresh(Path(game) / 'Interface' / 'AddOns', adir / 'Data', log, sources_state):
            did.append(f'{name} data built')
        imp = adir / 'Data' / 'Import.lua'
        if not st.get('importTaken'):
            # one AddOns folder serves every account here: the first account with ArthasForever2 data is carried
            af2 = next((af2_file(game, a) for a in accounts + [p.name for p in sorted((Path(game) / 'WTF' / 'Account').glob('*'))]
                        if af2_file(game, a)), None)
            if af2 and not _holds_import(imp):
                result = squire_convert.convert_file(af2)
                _write(imp, squire_convert.to_lua(result))
                st['importWritten'] = result['stamp']
                did.append('import written')
        elif _holds_import(imp):
            _write(imp, squire_convert.EMPTY)
            did.append('import emptied')
        target = adir / 'Data' / 'FromApp.lua'
        text = from_app_text(st, imported_scans)
        old = target.read_text(encoding='ascii', errors='replace') if target.exists() else ''
        scans_new = bool(imported_scans) and ('["importedScans"]=' + lua_exact(list(imported_scans))) not in old
        app_new = bool(app_version()) and ('["app"]=' + lua_exact(app_version())) not in old    # JOURNEY-01c
        if did or 'FS.fromApp = {' not in old or scans_new or app_new:
            _write(target, text)
            did.append('wrote FromApp.lua')
    save_state(base, st)
    if did:
        log('ForeverSquire: ' + ', '.join(did))
    return did
