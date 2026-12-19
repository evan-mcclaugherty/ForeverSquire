"""The sync agent: watch the Forever SavedVariables, import into SQLite, send scans to the server,
fetch the merged feed, write Data.lua back.

Usage:
  python -m forever.sync --once                       import, upload, download, write Data.lua, exit
                                                      (and ArthasForever2's Data/Feed.lua once it is installed)
  python -m forever.sync                              keep doing that every 15 seconds
  python -m forever.sync --feed http://HOST/SECRET/api    remember the server address (see docs/history/SERVER.md)
  python -m forever.sync --game "C:/Program Files (x86)/World of Warcraft/_forever_"
  python -m forever.sync --backup                     fetch a consistent copy of the server's database
                                                      (admin invites only) into %LOCALAPPDATA%/ArthasForever/server-backups

The server address and this machine's invite code live in %LOCALAPPDATA%/ArthasForever/config.json.
Every request to the server carries the invite code and a fingerprint of this computer; the server
binds the invite to the first computer that uses it. Without a server address everything still
works from local scans alone.

What leaves this PC: per scan, the market, the time and one row per item key with its price ladder
and depth (schema 2, see store.pending_uploads); the invite code, the device fingerprint and the
computer name in headers. Never a character name, never raw listings, never the ledger.
"""
import argparse
import gzip
import hashlib
import json
import os
import re
import secrets
import sqlite3
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

from . import analysis, crashlog, savedvars, store

# The addon (ArthasForever2) reads the feed from its own Data/Feed.lua, as the global ArthasForever2Data
# (its Game/Boot.lua). OTHER-02c (11-20): the old addon and its Data.lua are gone.
NEW_ADDON = 'ArthasForever2'
FEED_GLOBAL = 'ArthasForever2Data'
SAFE_TEXT = re.compile(r'^[\x20-\x7e]*$')
DEFAULT_GAME_DIRS = [
    Path('C:/Program Files (x86)/World of Warcraft/_forever_'),
    Path('C:/Program Files/World of Warcraft/_forever_'),
    Path('D:/World of Warcraft/_forever_'),
    Path('D:/Games/World of Warcraft/_forever_'),
]
TIMEOUT = 30
BLOCKED_RETRY = 600          # seconds between tries once the server has refused this copy
UPLOAD_SCHEMA = 2
FEED_SCHEMAS = (1, 2)
DATA_SCHEMA = 2
KEEP_BACKUPS = 7
MAX_SAVED_BYTES = 256 * 1024 * 1024   # a saved file past this carries a run-away scan; parsing it took 8 GB of memory (2026-11-06)


def home():
    base = Path(os.environ.get('LOCALAPPDATA', str(Path.home()))) / 'ArthasForever'
    base.mkdir(parents=True, exist_ok=True)
    return base


def load_config(base=None):
    base = base or home()
    path = base / 'config.json'
    try:
        cfg = json.loads(path.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        cfg = {}
    if not cfg.get('contributor'):
        cfg['contributor'] = secrets.token_hex(12)
        save_config(cfg, base)
    return cfg


def save_config(cfg, base=None):
    base = base or home()
    path = base / 'config.json'
    tmp = path.with_suffix('.json.tmp')
    tmp.write_text(json.dumps(cfg, indent=1), encoding='utf-8')
    tmp.replace(path)


# This computer -------------------------------------------------------------------------------------
def device():
    """A stable fingerprint of this Windows installation and user: the machine's own id plus the
    account name, hashed. Not reversible, not secret, the same every run."""
    parts = []
    try:
        import winreg
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, r'SOFTWARE\Microsoft\Cryptography') as k:
            parts.append(str(winreg.QueryValueEx(k, 'MachineGuid')[0]))
    except Exception:
        import uuid
        parts.append(str(uuid.getnode()))
    parts.append(os.environ.get('USERNAME') or os.environ.get('USER') or '')
    return hashlib.sha256('|'.join(parts).encode('utf-8')).hexdigest()[:32]


def device_name():
    return (os.environ.get('COMPUTERNAME') or os.environ.get('HOSTNAME') or 'pc')[:64]


def find_game(explicit=None):
    candidates = [Path(explicit)] if explicit else DEFAULT_GAME_DIRS
    for c in candidates:
        if (c / 'Interface' / 'AddOns').is_dir() and (c / 'WTF').is_dir():
            return c
    return None


# The addon's saved file, one an account. Its scans wait in ArthasForever2DB.scans, in the scan shape the
# desktop has always imported ({v = 1, scans = {...}}), so they import, upload and come back in
# importedScans (docs/history/FACTS.md "scans").
def new_saved_files(game):
    out = []
    for account in (Path(game) / 'WTF' / 'Account').glob('*'):
        f = account / 'SavedVariables' / f'{NEW_ADDON}.lua'
        if f.is_file():
            out.append(f)
    return out


def new_addon_scans(saved):
    """ArthasForever2's waiting scans as the saved tables store.import_saved reads: its scans and nothing
    else (its ledger, characters and vendors are not the old addon's tables)."""
    db = (saved or {}).get('ArthasForever2DB')
    scans = db.get('scans') if isinstance(db, dict) else None
    lst = scans.get('scans') if isinstance(scans, dict) else None
    if isinstance(lst, dict):          # a Lua table with gaps reads as a dict
        lst = [v for _, v in sorted(lst.items(), key=lambda kv: str(kv[0]))]
    if not isinstance(lst, list):
        lst = []
    return {'ArthasForeverDB': {}, 'ArthasForeverScans': {'v': 1, 'scans': [x for x in lst if isinstance(x, dict) and x.get('id')]}}


SQUIRE = 'ForeverSquire'


def squire_saved_files(game):
    out = []
    for account in (Path(game) / 'WTF' / 'Account').glob('*'):
        f = account / 'SavedVariables' / f'{SQUIRE}.lua'
        if f.is_file():
            out.append(f)
    return out


def _unpacked(scan):
    """DATA-30: a scan whose listings the addon saved packed (a line break between them, in strings of at most 16,000
    characters, so the game's 262,143-constant limit on one file is never reached) with one row each again; a scan saved
    before the packing as it is."""
    rows = scan.get('rows')
    if not isinstance(rows, list) or not any(isinstance(r, str) and '\n' in r for r in rows):
        return scan
    out = []
    for r in rows:
        if isinstance(r, str):
            out.extend(x for x in r.split('\n') if x)
    return dict(scan, rows=out)


def squire_scans(saved):
    """ForeverSquire's waiting scans (its Auction module's saved section, squire/spec/gold.md), in the shape
    store.import_saved reads: the same records ArthasForever2 writes."""
    db = (saved or {}).get('ForeverSquireDB')
    mods = db.get('modules') if isinstance(db, dict) else None
    auction = mods.get('Auction') if isinstance(mods, dict) else None
    acct = auction.get('account') if isinstance(auction, dict) else None
    scans = acct.get('scans') if isinstance(acct, dict) else None
    lst = scans.get('scans') if isinstance(scans, dict) else None
    if isinstance(lst, dict):
        lst = [v for _, v in sorted(lst.items(), key=lambda kv: str(kv[0]))]
    if not isinstance(lst, list):
        lst = []
    return {'ArthasForeverDB': {}, 'ArthasForeverScans': {'v': 1, 'scans': [_unpacked(x) for x in lst
                                                                             if isinstance(x, dict) and x.get('id')]}}


def _held(containers):
    """{item key: count} across a Characters read of the bags or the bank ({[bag] = {items = {[slot] = {item, count}}}})."""
    out = {}
    for _, bag in _rows(containers):
        for _, it in _rows(bag.get('items') if isinstance(bag, dict) else None):
            key = store.item_key(it.get('item')) if isinstance(it, dict) else None
            if key:
                out[key] = out.get(key, 0) + int(it.get('count') or 1)
    return out


def _log(t):
    """A saved log's entries in their order, oldest first (a Lua list with gaps reads as a dict)."""
    if isinstance(t, dict):
        return [v for _, v in sorted(t.items(), key=lambda kv: (not isinstance(kv[0], int), kv[0] if isinstance(kv[0], int) else str(kv[0])))]
    return list(t) if isinstance(t, list) else []


def squire_records(saved):
    """DATA-29 (12-04, after the auction house audit): ForeverSquire's own records, for the app's ledger and characters
    (store.import_squire), from the same parse as its scans: the house sales its Mail module booked (logs.sales), each
    character's gold log (Gold, chars[char].log: t, d the change, p his played seconds then, src) and each character's
    last read (Characters: level, money, what the bags and the bank held). The old addon's tables stood still from 11-20."""
    db = (saved or {}).get('ForeverSquireDB')
    mods = db.get('modules') if isinstance(db, dict) else None
    mods = mods if isinstance(mods, dict) else {}

    def section(name, *path):
        v = mods.get(name)
        for p in path:
            v = v.get(p) if isinstance(v, dict) else None
        return v

    sales = [e for e in _log(section('Mail', 'logs', 'sales')) if isinstance(e, dict) and e.get('ev') == 'sold']
    gold = {}
    for char, c in _rows(section('Gold', 'chars')):
        log = [e for e in _log(c.get('log') if isinstance(c, dict) else None) if isinstance(e, dict)]
        if log:
            gold[str(char)] = log
    chars = {}
    for key, c in _rows(section('Characters', 'chars')):
        if isinstance(c, dict) and c.get('name'):
            rec = {f: c.get(f) for f in ('name', 'realm', 'key', 'level', 'money', 'class', 'side', 'at', 'bagsAt', 'bankAt')
                   if c.get(f) is not None}
            rec['bags'], rec['bank'] = _held(c.get('bags')), _held(c.get('bank'))
            chars[str(key)] = rec
    return {'sales': sales, 'gold': gold, 'chars': chars}


def new_addon_debug(saved):
    """ArthasForever2's debug reports (its Settings' "Send debug"), oldest first."""
    db = (saved or {}).get('ArthasForever2DB')
    reps = db.get('debug') if isinstance(db, dict) else None
    if isinstance(reps, dict):         # a Lua table with gaps reads as a dict
        reps = [v for _, v in sorted(reps.items(), key=lambda kv: str(kv[0]))]
    if not isinstance(reps, list):
        return []
    out = [r for r in reps if isinstance(r, dict) and r.get('at') and r.get('char')]
    out.sort(key=lambda r: float(r.get('at') or 0))
    return out


def squire_debug(saved):
    """ForeverSquire's Send debug report (its Debug module's saved section) with the character it came from, uploaded like
    ArthasForever2's (OTHER-17, 11-29: his partner's PC is on ForeverSquire too, and its reports stayed on her PC)."""
    db = (saved or {}).get('ForeverSquireDB')
    mods = db.get('modules') if isinstance(db, dict) else None
    dbg = mods.get('Debug') if isinstance(mods, dict) else None
    acc = dbg.get('account') if isinstance(dbg, dict) else None
    if not isinstance(acc, dict):
        return []
    # OTHER-14q: the last few reports wait in `reports` until the app has each one; `report` is the newest
    reps = acc.get('reports')
    if isinstance(reps, dict):                         # a Lua list with gaps reads as a dict
        reps = [v for _, v in sorted(reps.items(), key=lambda kv: str(kv[0]))]
    reps = [r for r in (reps if isinstance(reps, list) else []) if isinstance(r, dict) and r.get('at')]
    r = acc.get('report')
    if isinstance(r, dict) and r.get('at') and all(x.get('at') != r.get('at') for x in reps):
        reps.append(r)
    out = []
    for r in sorted(reps, key=lambda x: float(x.get('at') or 0)):
        o = dict(r)
        o['char'] = r.get('character') or 'ForeverSquire'
        o['kind'] = 'squire'
        out.append(o)
    return out


def debug_id(report):
    return f"{report.get('char')}|{report.get('at')}"


def lua_exact_string(text):
    """A Lua string literal of every byte: printable ASCII as is, the rest (a stack's line breaks, a
    name's accents in UTF-8) as decimal escapes, which Lua 5.1 reads back byte for byte."""
    out = ['"']
    for b in str(text).encode('utf-8'):
        if 0x20 <= b <= 0x7e and b not in (0x22, 0x5c):
            out.append(chr(b))
        else:
            out.append('\\%03d' % b)   # 11-22: three digits, so a digit after it never joins it ("\34" + "5")
    out.append('"')
    return ''.join(out)


def lua_exact(v, depth=0):
    """A Lua value that reads back exactly: a number key stays a number and a string key a string (an
    item key '2589' is a string in the new addon's facts), so a debug report's snapshot replays here."""
    if depth > 60:
        return 'nil'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        return repr(v) if v == v and abs(v) != float('inf') else '0'
    if isinstance(v, str):
        return lua_exact_string(v)
    if isinstance(v, list):
        return '{' + ','.join(lua_exact(x, depth + 1) for x in v) + '}'
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            key = f'[{k}]' if isinstance(k, int) and not isinstance(k, bool) else f'[{lua_exact_string(k)}]'
            parts.append(f'{key}={lua_exact(x, depth + 1)}')
        return '{' + ','.join(parts) + '}'
    return 'nil'


TAINT_TAIL = 60000        # bytes of the game's taint log sent with a debug report (ours)


def taint_log(game):
    """OTHER-14e (11-22, his partner's addon force-closed by the game's "blocked from an action" box): the game's own
    taint log (Logs/taint.log, written while its taintLog setting is on; the addon switches it on after the first
    block), its last 60 KB: it names what an addon touched that made the game block an action. None when absent."""
    if not game:
        return None
    try:
        data = (Path(game) / 'Logs' / 'taint.log').read_bytes()
    except OSError:
        return None
    return data[-TAINT_TAIL:].decode('utf-8', 'replace') or None


def upload_debug(reports, cfg, log=print, batch=2, taint=None, crashes=None):
    """Send the debug reports this copy has not sent yet (the player, 11-16: "can her debug get sent as well").
    The server keeps them for the coordinator only; what it accepted (or refused as too large) is
    remembered in the config, so each goes once."""
    base = (cfg.get('feed') or '').rstrip('/')
    if not base or not reports:
        return 0
    sent = list(cfg.get('debugSent') or [])
    new = [r for r in reports if debug_id(r) not in sent]
    if not new:
        return 0
    done = []
    try:
        for i in range(0, len(new), batch):
            extra = dict(({'taint': taint} if taint else {}), **({'crashes': crashes} if crashes else {}))   # OTHER-14i
            payload = {'reports': [dict({'char': r.get('char'), 'at': r.get('at'), 'answers': r.get('answers'),
                                         'kind': r.get('kind'), 'lua': lua_exact(r)}, **extra)
                                    for r in new[i:i + batch]]}
            body = gzip.compress(json.dumps(payload, separators=(',', ':'), default=str).encode('utf-8'))
            result = _request(base + '/debug', body, {'Content-Type': 'application/json', 'Content-Encoding': 'gzip'}, cfg=cfg)
            done += [d for d in (result.get('accepted') or []) if d]
            for r in result.get('refused') or []:
                if isinstance(r, dict) and r.get('id'):
                    done.append(r['id'])
                    log(f'server refused debug report {r["id"]}: {r.get("why")}')
    finally:
        if done:
            cfg['debugSent'] = (sent + done)[-100:]
            save_config(cfg)
    log(f'sent {len(done)} debug report(s)')
    return len(done)


def lua_string(text):
    text = str(text)
    if not SAFE_TEXT.match(text):
        text = ''.join(ch if SAFE_TEXT.match(ch) else '?' for ch in text)
    return '"' + text.replace('\\', '\\\\').replace('"', '\\"') + '"'


PRICE_INTS = ('ref', 'ref7', 'low7', 'normal', 'lastday', 'trend', 'last', 'p5', 'p20', 'qty', 'listings', 'sellers', 'scans', 'at', 'c')
PRICE_META = ('v', 'lvl', 'ilvl', 'q', 'cls', 'sales7', 'sold7', 'soldP', 'soldDay', 'soldDays')   # sales: store.sales_summary
CANDIDATE_INTS = ('qty', 'maxUnit', 'target', 'expect', 'depth', 'atUnits')


def _price_fields(p):
    out = []
    for f in PRICE_INTS:
        v = p.get(f)
        if v is None:
            if f in ('ref', 'last', 'qty', 'scans', 'at'):
                v = 0
            elif f == 'c':
                v = 1
            else:
                continue
        out.append(f'{f}={int(v)}')
    out.append(f'src={lua_string(p.get("src") or "local")}')
    if p.get('sellers') is not None:
        out.append(f's={int(p["sellers"])}')         # the older name the addon read first
    if p.get('h'):
        out.append(f'h={lua_string(p["h"])}')
    for f in PRICE_META:
        if p.get(f) is not None:
            out.append(f'{f}={int(p[f])}')
    return ', '.join(out)


# Discoveries shared between players (the player, 2026-11-15: "yes you should share all discoveries"): the
# vendors (with what they sell), trainers (with their lessons), flight masters, mailboxes, banks and
# auction houses each player's addon recorded. Game data only. One's own visit still wins in the game.
SHARED_FIELDS = {'vendors': 'vendor', 'trainers': 'trainer', 'flights': 'flight'}
SHARED_PLACES = ('mailbox', 'bank', 'house')


def _rows(t):
    """A Lua table's rows, whether it read as a list or a dict."""
    if isinstance(t, dict):
        return list(t.items())
    if isinstance(t, list):
        return list(enumerate(t, 1))
    return []


FAVOR = "Merchant's Favor"
PLACE_FIELDS = ('zone', 'sub', 'map', 'x', 'y', 'continent', 'wx', 'wy')
# DATA-14a (the player, 11-18: "yes, but also whatever else she is missing that i have"): the world facts the new addon
# learns that are the same for everyone, shared as kind 'fact' ({kind, key, v}): what a disenchant gave, a roll's
# name, the profession windows' colours, the Camping headers' items. Never a character's own.
# QUEST-17i (11-24): paceShared, what the game paid as each PC measured it (its random id as the key, no names)
SHARED_FACTS = ('deSeen', 'rollName', 'bands', 'campItems', 'notHere', 'paceShared')
# QUEST-23 (the player, 11-24: "it gets logged, and then after the next reload or log or something then all of the quest
# problems get sent to you"): the addon's quest notes go up with the world facts, for quest_notes.py; never shared back.
SENT_FACTS = ('questNote',)


def _place_of(place):
    if not isinstance(place, dict) or place.get('map') is None or place.get('x') is None or place.get('wx') is None:
        return None
    return {f: place[f] for f in PLACE_FIELDS if place.get(f) is not None}


def _side(facts):
    """{faction: at} when every character of this account is of one side (its trainers and flight masters are
    then that side's), else None."""
    sides = {r['v'].get('faction') for _, r in _rows(facts.get('identity'))
             if isinstance(r, dict) and isinstance(r.get('v'), dict) and r['v'].get('faction')}
    return next(iter(sides)) if len(sides) == 1 else None


def new_addon_discoveries(saved):
    """The same from ArthasForever2's saved file, in the old addon's record shapes, so the shared section stays
    one shape for both addons: the vendors (their Favor prices too, from the favorCost facts, CRATE-22), trainers,
    flight masters, mailboxes, banks and houses its players recorded live (src 'live'), and the world facts
    (SHARED_FACTS). Never what was shared to it or carried over from the old addon (the old addon shared those),
    except the Favor prices, which the old addon never sent on their own."""
    db = (saved or {}).get('ArthasForever2DB')
    facts = db.get('facts') if isinstance(db, dict) else None
    if not isinstance(facts, dict):
        return []
    out = []
    side = _side(facts)
    favor = {str(npc): r.get('v') for npc, r in _rows(facts.get('favorCost'))
             if isinstance(r, dict) and r.get('src', 'live') in ('live', 'import') and isinstance(r.get('v'), dict)}
    for npc, rec in _rows(facts.get('vendor')):
        if not isinstance(rec, dict) or rec.get('src', 'live') != 'live' or not str(npc).isdigit():
            continue
        v, at = rec.get('v'), int(rec.get('at') or 0)
        data = _place_of(v.get('place') if isinstance(v, dict) else None)
        if data is None:
            continue
        costs = favor.get(str(npc)) or {}
        items = {}
        for key, it in _rows(v.get('items')):
            if not str(key).isdigit() or not isinstance(it, dict):
                continue
            if it.get('favor'):
                # what it asks in Favor, as the old addon kept it (an extended cost, its gold price 0)
                c = costs.get(str(key))
                if isinstance(c, dict) and isinstance(c.get('favor'), (int, float)):
                    row = {'price': 0, 'batch': 1, 'seen': at, 'costs': [{'value': int(c['favor']), 'currency': FAVOR}]}
                    if c.get('recipe'):
                        row['cls'] = 9
                    items[str(key)] = row
                continue
            row = {'price': int(it['lotPrice'] if it.get('lotPrice') is not None else (it.get('price') or 0)), 'batch': int(it.get('lot') or 1), 'seen': at}
            if it.get('limited'):
                row['limited'] = True
            items[str(key)] = row
        data.update({'name': v.get('name'), 'at': at, 'items': items})
        if v.get('repair'):
            data['repair'] = True
        out.append({'kind': 'vendor', 'ident': str(npc), 'at': at, 'data': data})
    # trainers: their lessons in the old shape (rank, skillReq)
    for npc, rec in _rows(facts.get('trainer')):
        if not isinstance(rec, dict) or rec.get('src', 'live') != 'live' or not str(npc).isdigit():
            continue
        v, at = rec.get('v'), int(rec.get('at') or 0)
        data = _place_of(v.get('place') if isinstance(v, dict) else None)
        if data is None:
            continue
        services = []
        for _, s in _rows(v.get('services')):
            if isinstance(s, dict) and s.get('name'):
                row = {'name': s['name'], 'cost': int(s.get('cost') or 0), 'level': int(s.get('level') or 0),
                       'skillReq': int(s.get('skill') or 0)}
                if s.get('category'):
                    row['rank'] = s['category']
                services.append(row)
        data.update({'name': v.get('name'), 'at': at, 'services': services})
        if v.get('tradeskill'):
            data['tradeskill'] = True
        if side:
            data['seenBy'] = {side: at}
        out.append({'kind': 'trainer', 'ident': str(npc), 'at': at, 'data': data})
    places = facts.get('place') if isinstance(facts.get('place'), dict) else {}
    # flight masters, by NPC, with the taxi node each stands at (OTHER-08)
    fl = places.get('flight')
    if isinstance(fl, dict) and fl.get('src', 'live') == 'live':
        for _, p in _rows(fl.get('v')):
            if isinstance(p, dict) and not p.get('shared') and str(p.get('npc') or '').isdigit():
                data = _place_of(p)
                if data is None:
                    continue
                at = int(p.get('at') or 0)
                data.update({'name': p.get('name'), 'at': at})
                if p.get('node'):
                    data['node'] = p['node']
                if side:
                    data['seenBy'] = {side: at}
                out.append({'kind': 'flight', 'ident': str(p['npc']), 'at': at, 'data': data})
    for kind in SHARED_PLACES:
        rec = places.get(kind)
        if not isinstance(rec, dict) or rec.get('src', 'live') != 'live':
            continue
        for _, p in _rows(rec.get('v')):
            if isinstance(p, dict) and not p.get('shared') and p.get('wx') is not None and p.get('wy') is not None:
                ident = f"{p.get('continent')}:{round(p['wx'])}:{round(p['wy'])}"
                data = dict(p)
                if side:                                   # DATA-14b: whose side met it, as for vendors and trainers
                    data['seenBy'] = {side: int(p.get('at') or 0)}
                out.append({'kind': kind, 'ident': ident, 'at': int(p.get('at') or 0), 'data': data})
    for kind in SHARED_FACTS + SENT_FACTS:
        for key, rec in _rows(facts.get(kind)):
            if isinstance(rec, dict) and rec.get('src', 'live') == 'live' and rec.get('v') is not None:
                ident = f'{kind}:{key}'
                if len(ident) <= 64:
                    out.append({'kind': 'fact', 'ident': ident, 'at': int(rec.get('at') or 0),
                                'data': {'kind': kind, 'key': str(key), 'v': rec['v']}})
    return out


def lua_value(v, depth=0):
    """A plain Lua value: numbers, strings, booleans and tables of them. Keys of digits are numbers
    (an item or npc id); a list is a Lua sequence."""
    if depth > 12:
        return 'nil'
    if isinstance(v, bool):
        return 'true' if v else 'false'
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        return repr(v) if v == v and abs(v) != float('inf') else '0'
    if isinstance(v, str):
        return lua_string(v)
    if isinstance(v, list):
        return '{' + ', '.join(lua_value(x, depth + 1) for x in v) + '}'
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if isinstance(k, int) or (isinstance(k, str) and k.isdigit() and len(k) < 12):
                key = f'[{int(k)}]'
            else:
                key = f'[{lua_string(k)}]'
            parts.append(f'{key} = {lua_value(x, depth + 1)}')
        return '{' + ', '.join(parts) + '}'
    return 'nil'


def shared_lua(records):
    """Data.lua's shared section: vendors, trainers and flight masters by npc id; places by kind; the world
    facts by their kind and key (DATA-14a)."""
    by = {'vendor': {}, 'trainer': {}, 'flight': {}}
    places = {k: [] for k in SHARED_PLACES}
    facts = {}
    for r in records or []:
        kind, data = r.get('kind'), r.get('data')
        if not isinstance(data, dict):
            continue
        if kind in by and str(r.get('ident') or '').isdigit():
            by[kind][int(r['ident'])] = data
        elif kind in places:
            places[kind].append(data)
        elif kind == 'fact' and data.get('kind') in SHARED_FACTS and data.get('key') is not None and data.get('v') is not None:
            facts.setdefault(data['kind'], {})[str(data['key'])] = data['v']
    return lua_value({'vendors': by['vendor'], 'trainers': by['trainer'], 'flights': by['flight'], 'places': places, 'facts': facts})


FACTS_RETRY = 3600     # a server that refused the world facts (not deployed yet) is asked again after this


def upload_discoveries(db, cfg, log=print, batch=200):
    base = (cfg.get('feed') or '').rstrip('/')
    if not base:
        return 0
    total = 0
    rows = store.unsent_mine(db, 1000000)
    # the world facts go in requests of their own: a server without them yet refuses them, and they wait (DATA-14a)
    held = time.time() - (cfg.get('factsRefused') or 0) < FACTS_RETRY
    for facts in (False, True):
        group_all = [r for r in rows if (r[0] == 'fact') == facts]
        if facts and held:
            break
        for start in range(0, len(group_all), batch):
            group = group_all[start:start + batch]
            payload = {'schema': 1, 'contributor': cfg['contributor'],
                       'records': [{'kind': k, 'ident': i, 'at': at, 'data': json.loads(d)} for k, i, at, h, d in group]}
            body = gzip.compress(json.dumps(payload, separators=(',', ':')).encode('utf-8'))
            result = _request(base + '/discoveries', body, {'Content-Type': 'application/json', 'Content-Encoding': 'gzip'}, cfg=cfg)
            if facts and (not isinstance(result, dict) or (result.get('accepted') or 0) < len(group)):
                cfg['factsRefused'] = int(time.time())
                save_config(cfg)
                log('the server does not take the world facts yet: they wait')
                break
            if facts and cfg.pop('factsRefused', None) is not None:
                save_config(cfg)
            store.mark_sent(db, [(k, i, h) for k, i, at, h, d in group])
            total += len(group)
    if total:
        log(f'shared {total} discoveries')
    return total


def download_discoveries(db, cfg, log=print):
    """True when the others' discoveries came back new."""
    base = (cfg.get('feed') or '').rstrip('/')
    if not base:
        return False
    etag = store.shared_etag(db)
    status, headers, body = _fetch(base + '/discoveries.json', headers={'If-None-Match': etag} if etag else {}, cfg=cfg)
    if status == 304:
        return False
    try:
        data = json.loads(body.decode('utf-8'))
    except ValueError:
        log('discoveries: unexpected reply')
        return False
    records = data.get('records') if isinstance(data, dict) else None
    if not isinstance(records, list):
        log('discoveries: unexpected reply')
        return False
    store.save_shared(db, headers.get('ETag'), records)
    log(f'discoveries: {len(records)} from other players')
    return True


def feed_path(game):
    """The addon's feed (Data/Feed.lua), or None while the addon is not installed."""
    folder = Path(game) / 'Interface' / 'AddOns' / NEW_ADDON
    if not (folder / f'{NEW_ADDON}.toc').is_file():
        return None
    return folder / 'Data' / 'Feed.lua'


_feed_failed = {}      # Feed.lua path -> when writing it last failed


def feed_missing(game):
    """Whether the new addon is installed and its Feed.lua is not written yet (the install's
    placeholder, or none). After a failed write it waits FEED_EVERY seconds: the feed is not worked
    out again every pass for a file that cannot be written."""
    target = feed_path(game)
    if target is None or time.time() - _feed_failed.get(str(target), 0) < FEED_EVERY:
        return False
    try:
        with open(target, 'r', encoding='ascii', errors='replace') as f:
            head = f.read(600)
    except OSError:
        return True
    return f'{FEED_GLOBAL} = {{' not in head


def write_feed(game, text):
    """The feed's text as the addon's Data/Feed.lua, rewritten only when its data changed. Returns the path
    written, or None (not installed, the same data, or a failure: tried again after FEED_EVERY)."""
    target = feed_path(game)
    if target is None:
        return None
    if _same_data(target, text):
        return None
    try:
        target.parent.mkdir(parents=True, exist_ok=True)
        tmp = target.with_suffix('.lua.new')
        tmp.write_text(text, encoding='ascii')
        tmp.replace(target)
    except OSError:
        _feed_failed[str(target)] = time.time()
        return None
    _feed_failed.pop(str(target), None)
    return target


def write_data(game, imported, ack_seq, prices, feed_meta=None, candidates=None, ack_by=None, shared=None):
    """The addon's Data/Feed.lua: plain data, no other Lua (schema 2, contract section 3). Returns the path
    written, or None (the addon not installed, or the data the same).

    prices[market][key] = {ref, ref7, low7, normal, lastday, trend, last, p5, p20, qty, listings,
    sellers, scans, at, c, src, s, v, h, lvl, ilvl, q, cls}; keys are the item key strings.
    c is how many contributors stand behind the reference; one means thin. h is the daily history
    'daysAgo:price:qty[:low];...'. candidates[market] is the desktop's buy list (analysis.py).
    ackLedgerSeq is the lowest acknowledged ledger sequence across the accounts on this PC (safe
    for every one of them); ackLedgerSeqBy holds the exact one per install id."""
    lines = ['-- Written by the Arthas Forever desktop sync agent. Data only.', f'{FEED_GLOBAL} = {{', f'  schema = {DATA_SCHEMA},', f'  generated = {int(time.time())},']
    lines.append('  importedScans = {' + ', '.join(lua_string(i) for i in sorted(imported)) + '},')
    lines.append(f'  ackLedgerSeq = {int(ack_seq)},')
    lines.append('  ackLedgerSeqBy = {' + ', '.join(f'[{lua_string(k)}] = {int(v)}' for k, v in sorted((ack_by or {}).items())) + '},')
    lines.append('  feed = {')
    for market, m in sorted((feed_meta or {}).items()):
        lines.append(f'    [{lua_string(market)}] = {{at={int(m.get("at") or 0)}, newest={int(m.get("newest") or 0)}, scans={int(m.get("scans") or 0)}, contributors={int(m.get("contributors") or 0)}}},')
    lines.append('  },')
    lines.append('  prices = {')
    for market, items in sorted(prices.items()):
        lines.append(f'    [{lua_string(market)}] = {{')
        for item, p in sorted(items.items(), key=lambda kv: (store.key_id(kv[0]), kv[0])):
            lines.append(f'      [{lua_string(item)}] = {{{_price_fields(p)}}},')
        lines.append('    },')
    lines.append('  },')
    lines.append('  candidates = {')
    for market, rows in sorted((candidates or {}).items()):
        lines.append(f'    [{lua_string(market)}] = {{')
        for c in rows:
            fields = [f'key={lua_string(c["key"])}'] + [f'{f}={int(c.get(f) or 0)}' for f in CANDIDATE_INTS]
            fields.append(f'horizon={lua_string(c.get("horizon") or "swing")}')
            fields.append(f'why={lua_string(c.get("why") or "")}')
            lines.append('      {' + ', '.join(fields) + '},')
        lines.append('    },')
    lines.append('  },')
    lines.append('  shared = ' + shared_lua(shared) + ',')
    lines.append('}')
    # Rewritten only when the data in it changed, not for a new "generated" stamp: the feed came
    # back the same every five minutes and the file under the running game was replaced each time,
    # some 300 times a day. The game crashed three times on 2026-11-07/08 inside its own loader
    # (Wow_loader.dll), each within minutes of a rewrite; nothing ties the two, and nothing is lost
    # by not rewriting the same data.
    return write_feed(game, '\n'.join(lines) + '\n')


def _same_data(target, text):
    """Whether the feed already holds this text, its generated stamp aside."""
    try:
        old = target.read_text(encoding='ascii', errors='replace')
    except OSError:
        return False
    def strip(s):
        return [l for l in s.splitlines() if not l.lstrip().startswith('generated = ')]
    return strip(old) == strip(text)


# Server ---------------------------------------------------------------------------------------------
class ServerError(Exception):
    def __init__(self, message, code=None, status=None):
        super().__init__(message)
        self.code, self.status = code, status


BLOCKING = ('invite', 'device', 'revoked')


def headers_for(cfg):
    return {'X-Arthas-Key': cfg.get('contributor') or '', 'X-Arthas-Device': device(), 'X-Arthas-Device-Name': device_name()}


def _fetch(url, data=None, headers=None, cfg=None, timeout=TIMEOUT):
    """(status, headers, body bytes). 304 comes back as a status, not an error."""
    h = dict(headers_for(cfg)) if cfg else {}
    h.update(headers or {})
    req = urllib.request.Request(url, data=data, headers=h, method='POST' if data is not None else 'GET')
    try:
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            body = resp.read()
            if resp.headers.get('Content-Encoding') == 'gzip':
                body = gzip.decompress(body)
            return resp.status, resp.headers, body
    except urllib.error.HTTPError as exc:
        if exc.code == 304:
            return 304, exc.headers, b''
        detail, code = None, None
        try:
            payload = json.loads(exc.read().decode('utf-8'))
            detail, code = payload.get('error'), payload.get('code')
        except Exception:
            pass
        raise ServerError(detail or f'{url}: HTTP {exc.code}', code=code, status=exc.code)
    except (urllib.error.URLError, OSError, ValueError) as exc:
        raise ServerError(f'{url}: {exc}')


def _request(url, data=None, headers=None, cfg=None):
    status, _, body = _fetch(url, data, headers, cfg)
    try:
        return json.loads(body.decode('utf-8'))
    except ValueError as exc:
        raise ServerError(f'{url}: {exc}')


def upload(db, cfg, log=print):
    base = (cfg.get('feed') or '').rstrip('/')
    if not base:
        return 0
    pending = store.pending_uploads(db)
    if not pending:
        return 0
    # The token in `contributor` is the whole identity; no scan carries who made it.
    payload = {'schema': UPLOAD_SCHEMA, 'contributor': cfg['contributor'], 'scans': [{k: v for k, v in s.items() if k != 'by'} for s in pending]}
    body = gzip.compress(json.dumps(payload, separators=(',', ':')).encode('utf-8'))
    result = _request(base + '/scans', body, {'Content-Type': 'application/json', 'Content-Encoding': 'gzip'}, cfg=cfg)
    done = list(result.get('accepted') or []) + list(result.get('known') or []) + list(result.get('quarantined') or [])
    rejected = result.get('rejected') or []
    done += [r.get('id') for r in rejected if isinstance(r, dict) and r.get('id')]
    store.mark_uploaded(db, [d for d in done if d])
    for r in rejected:
        log(f'server rejected scan {r.get("id") if isinstance(r, dict) else r}: {r.get("why") if isinstance(r, dict) else ""}')
    if result.get('quarantined'):
        log(f'server quarantined {len(result["quarantined"])} scan(s): their prices disagree with other contributors')
    log(f'uploaded {len(result.get("accepted") or [])} scan(s), {len(result.get("known") or [])} already known')
    return len(done)


def download(db, cfg, markets, log=print):
    base = (cfg.get('feed') or '').rstrip('/')
    if not base:
        return {}
    # DATA-27: an aliased market (the realm Forever's) is asked for as its house's, never on its own
    wanted = {store.market_key(m) for m in set(markets) | set(cfg.get('markets') or [])}
    if not wanted:
        index = _request(base + '/index.json', cfg=cfg)
        wanted = {store.market_key(m) for m in (index.get('markets') or {}).keys()}
    meta = {}
    for market in sorted(wanted):
        url = base + '/feed/' + urllib.request.quote(market, safe='') + '.json?schema=2'
        etag = store.feed_etag(db, market)
        status, headers, body = _fetch(url, headers={'If-None-Match': etag} if etag else {}, cfg=cfg)
        if status == 304:
            meta[market] = store.feed_meta(db, market)
            log(f'feed {market}: unchanged')
            continue
        try:
            data = json.loads(body.decode('utf-8'))
        except ValueError:
            log(f'feed for {market}: unexpected reply')
            continue
        if not isinstance(data, dict) or data.get('schema') not in FEED_SCHEMAS or store.market_key(data.get('market')) != market:
            log(f'feed for {market}: unexpected reply')
            continue
        store.save_feed(db, data, etag=headers.get('ETag'))
        meta[market] = {'at': data.get('at'), 'newest': data.get('newest'), 'scans': data.get('scans'), 'contributors': data.get('contributors'), 'fresh': True}
        log(f'feed {market}: {len(data.get("items") or {})} items from {data.get("contributors") or 0} contributor(s), {data.get("scans") or 0} scans in 48 h')
    return meta


def blocked(cfg):
    """The refusal the server last gave this copy, if it is still in force."""
    b = cfg.get('blocked')
    return b if isinstance(b, dict) and b.get('code') in BLOCKING else None


def backup(cfg, log=print, folder=None, now=None):
    """GET /backup.sqlite (admin invites only) into server-backups/, keeping the last KEEP_BACKUPS.
    Returns the saved path. The copy is checked to be a readable SQLite file before it is kept."""
    base = (cfg.get('feed') or '').rstrip('/')
    if not base:
        raise ServerError('no server address; run with --feed first')
    folder = Path(folder) if folder else home() / 'server-backups'
    folder.mkdir(parents=True, exist_ok=True)
    stamp = time.strftime('%Y%m%d-%H%M%S', time.localtime(now or time.time()))
    target = folder / f'forever-{stamp}.sqlite3'
    tmp = target.with_suffix('.sqlite3.part')
    req = urllib.request.Request(base + '/backup.sqlite', headers=headers_for(cfg))
    try:
        with urllib.request.urlopen(req, timeout=600) as resp, open(tmp, 'wb') as out:
            while True:
                chunk = resp.read(1024 * 1024)
                if not chunk:
                    break
                out.write(chunk)
    except urllib.error.HTTPError as exc:
        tmp.unlink(missing_ok=True)
        try:
            payload = json.loads(exc.read().decode('utf-8'))
        except Exception:
            payload = {}
        raise ServerError(payload.get('error') or f'HTTP {exc.code}', code=payload.get('code'), status=exc.code)
    except (urllib.error.URLError, OSError) as exc:
        tmp.unlink(missing_ok=True)
        raise ServerError(f'{base}/backup.sqlite: {exc}')
    try:
        with open(tmp, 'rb') as f:
            head = f.read(16)
        if head != b'SQLite format 3\x00':
            raise ServerError('the server did not send a database file')
        check = sqlite3.connect(f'file:{tmp.as_posix()}?mode=ro', uri=True)
        try:
            ok = check.execute('PRAGMA quick_check').fetchone()[0]
            n = check.execute('SELECT COUNT(*) FROM scans').fetchone()[0]
        finally:
            check.close()
        if ok != 'ok':
            raise ServerError(f'the copy failed its integrity check: {ok}')
    except (sqlite3.Error, ServerError) as exc:
        tmp.unlink(missing_ok=True)
        raise exc if isinstance(exc, ServerError) else ServerError(f'the copy is not readable: {exc}')
    tmp.replace(target)
    old = sorted(folder.glob('forever-*.sqlite3'))
    for p in old[:-KEEP_BACKUPS]:
        p.unlink(missing_ok=True)
    log(f'backup saved: {target} ({target.stat().st_size // 1024} KB, {n} scans); keeping {min(len(old), KEEP_BACKUPS)}')
    return target


# The server is asked for the feed right after this copy sent a scan, and otherwise once every
# FEED_EVERY seconds: the game only reads Data.lua at a reload, so a fresher poll buys nothing,
# and a copy that polled every pass (15 s) made some 6,000 requests a day for nothing (2026-11-04).
FEED_EVERY = 300
_last_feed_check = {}      # dbpath and invite -> when the feed was last asked for


def run_once(game, dbpath, log=print, cfg=None, force_feed=False):
    # 11-19: the connection is closed however the pass ends, so a failed pass never leaves a lock behind
    db = store.connect(dbpath)
    try:
        return _run_once(db, game, dbpath, log, cfg, force_feed)
    finally:
        try:
            db.close()
        except Exception:
            pass


def _run_once(db, game, dbpath, log=print, cfg=None, force_feed=False):
    cfg = cfg if cfg is not None else load_config()
    ack_by = {}
    imported_any = False
    debug_reports = []
    # ForeverSquire's scans, from its own saved file, into the same store
    for f in squire_saved_files(game):
        mtime = f.stat().st_mtime
        row = db.execute('SELECT mtime FROM imports WHERE path=?', (str(f),)).fetchone()
        if (row and abs(row[0] - mtime) < 0.001) or f.stat().st_size > MAX_SAVED_BYTES:
            continue
        try:
            saved = savedvars.load_file(f)
        except Exception as exc:  # the game may be mid-write
            log(f'skipped {f.name}: {exc}')
            continue
        imported, _ = store.import_saved(db, squire_scans(saved), path=f, mtime=mtime)
        debug_reports += squire_debug(saved)                       # OTHER-17: ForeverSquire's Send debug, uploaded too
        imported_any = True
        log(f'imported {f}: {len(imported)} ForeverSquire scans known')
        try:                                                       # DATA-29: its sales, gold logs and characters
            sales, gold, chars = store.import_squire(db, squire_records(saved))
            if sales or gold:
                log(f'ForeverSquire records: {sales} house sale(s), {gold} gold change(s), {chars} character(s)')
        except Exception as exc:  # the prices never wait on it
            log(f'ForeverSquire records not read from {f.name}: {exc}')
    for f in new_saved_files(game):
        mtime = f.stat().st_mtime
        row = db.execute('SELECT mtime FROM imports WHERE path=?', (str(f),)).fetchone()
        if row and abs(row[0] - mtime) < 0.001:
            continue
        size = f.stat().st_size
        if size > MAX_SAVED_BYTES:
            log(f'skipped {f.name}: {size // (1024 * 1024)} MB is a run-away scan, not a market; the addon drops it at the next reload')
            continue
        try:
            saved = savedvars.load_file(f)
        except Exception as exc:  # the game may be mid-write
            log(f'skipped {f.name}: {exc}')
            continue
        imported, _ = store.import_saved(db, new_addon_scans(saved), path=f, mtime=mtime)
        debug_reports += new_addon_debug(saved)
        try:
            store.save_mine(db, new_addon_discoveries(saved))
        except Exception as exc:  # sharing never stands in the way of the prices
            log(f'discoveries not read from {f.name}: {exc}')
        imported_any = True
        log(f'imported {f}: {len(imported)} scans known')
    store.prune(db)
    db.commit()
    markets = {m for (m,) in db.execute('SELECT DISTINCT market FROM scans')}
    feed_meta = {}
    b = blocked(cfg)
    if cfg.get('feed') and b and time.time() - (b.get('at') or 0) < BLOCKED_RETRY:
        pass   # refused recently: leave the server alone until the retry time
    elif cfg.get('feed'):
        try:
            sent = upload(db, cfg, log)
            key = f'{dbpath}|{cfg.get("feed")}|{cfg.get("contributor")}'   # a new invite or address talks at once
            if force_feed or sent > 0 or time.time() - _last_feed_check.get(key, 0) >= FEED_EVERY:
                feed_meta = download(db, cfg, markets, log)
                _last_feed_check[key] = time.time()
            if cfg.get('blocked'):
                cfg.pop('blocked', None)
                save_config(cfg)
                log('the server accepts this copy again')
        except ServerError as exc:
            if exc.code in BLOCKING:
                cfg['blocked'] = {'code': exc.code, 'message': str(exc), 'at': int(time.time())}
                save_config(cfg)
                log(f'server refused this copy: {exc}')
            elif exc.code == 'rate':
                log(f'server asked for a slower pace: {exc}')
            else:
                log(f'server unreachable, working from local scans: {exc}')
    # Discoveries, on their own: a server without them yet (or a refusal) leaves the prices alone.
    shared_new = False
    if cfg.get('feed') and not (b and time.time() - (b.get('at') or 0) < BLOCKED_RETRY):
        try:
            upload_discoveries(db, cfg, log)
            key = f'{dbpath}|{cfg.get("feed")}|{cfg.get("contributor")}|shared'
            if force_feed or time.time() - _last_feed_check.get(key, 0) >= FEED_EVERY:
                shared_new = download_discoveries(db, cfg, log)
                _last_feed_check[key] = time.time()
        except ServerError as exc:
            log(f'discoveries not shared: {exc}')
    # Debug reports, on their own: a server without the route yet only logs it.
    if debug_reports and cfg.get('feed') and not (b and time.time() - (b.get('at') or 0) < BLOCKED_RETRY):
        try:
            upload_debug(debug_reports, cfg, log, taint=taint_log(game),       # OTHER-14e
                         crashes=crashlog.recent(game))                       # OTHER-14i
        except ServerError as exc:
            log(f'debug reports not sent: {exc}')
    feed_new = any(isinstance(m, dict) and m.pop('fresh', False) for m in feed_meta.values())
    for m in store.feed_markets(db):
        markets.add(m)
        feed_meta.setdefault(m, store.feed_meta(db, m))
    # The feed is rewritten only when something in it changed: a file was imported (scans), the
    # server's feed came back new, or the file is missing (the addon's placeholder).
    target = feed_path(game)
    # Confirmed sales (store.infer_sales): a few scan pairs a pass; new ones rewrite the feed
    try:
        sales_new = store.infer_sales(db) > 0
    except Exception as exc:  # the prices never wait on it
        sales_new = False
        log(f'sales not read: {exc}')
    if target is not None and (imported_any or feed_new or shared_new or sales_new or not target.exists() or feed_missing(game)):
        prices = {m: store.merged_prices(db, m) for m in markets}
        held, liquid = store.holdings(db), store.liquid_gold(db)
        candidates = {m: analysis.candidates(prices[m], held, liquid) for m in markets}
        imported_ids = store.recent_scan_ids(db)
        ack = min(ack_by.values()) if ack_by else 0
        target = write_data(game, imported_ids, ack, prices, feed_meta, candidates, ack_by, shared=store.shared_records(db))
        if target:
            log(f'wrote {target} ({sum(len(v) for v in prices.values())} prices, {sum(len(v) for v in candidates.values())} candidates in {len(prices)} markets)')
    # ForeverSquire's prices (forever/squire_prices.py), on their own as well
    try:
        from forever import squire_prices
        squire_prices.maybe_write(game, db, markets, imported_any or feed_new or shared_new or sales_new, log)
    except Exception as exc:
        log(f'ForeverSquire prices: {exc}')
    # ForeverSquire's side of the desktop link (forever/squire_link.py), on its own: it never stands in
    # ArthasForever2's way.
    try:
        from forever import squire_link
        squire_link.pass_once(game, log, imported_scans=store.recent_scan_ids(db), store_db=db)   # QUEST-23
    except Exception as exc:
        log(f'ForeverSquire link: {exc}')
    db.close()


def main(argv=None):
    ap = argparse.ArgumentParser(description='Arthas Forever sync agent')
    ap.add_argument('--game', help='path to the _forever_ folder')
    ap.add_argument('--db', help='SQLite file (default: %%LOCALAPPDATA%%/ArthasForever/forever.sqlite3)')
    ap.add_argument('--feed', help='server address to remember, e.g. http://HOST/SECRET/api; "off" forgets it')
    ap.add_argument('--once', action='store_true')
    ap.add_argument('--backup', action='store_true', help='save a copy of the server database (admin invites only) and exit')
    ap.add_argument('--interval', type=int, default=15)
    args = ap.parse_args(argv)
    cfg = load_config()
    if args.feed:
        cfg['feed'] = '' if args.feed == 'off' else args.feed.rstrip('/')
        save_config(cfg)
        print(f'server address: {cfg["feed"] or "none"}')
    if args.backup:
        try:
            backup(cfg)
            return 0
        except ServerError as exc:
            print(f'backup failed: {exc}')
            return 1
    game = find_game(args.game)
    if not game:
        print('Forever client not found. Pass --game "C:/.../World of Warcraft/_forever_".')
        return 2
    dbpath = Path(args.db) if args.db else home() / 'forever.sqlite3'
    print(f'game: {game}\ndb:   {dbpath}\nserver: {cfg.get("feed") or "none (local scans only)"}\ninvite: {cfg["contributor"]} on {device_name()}')
    while True:
        try:
            run_once(game, dbpath, cfg=cfg)
        except Exception as exc:
            print(f'sync error: {exc}')
        if args.once:
            return 0
        time.sleep(args.interval)


if __name__ == '__main__':
    sys.exit(main())
