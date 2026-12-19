"""The Forever scan server: invited contributors upload scan summaries, everyone invited downloads
a merged feed. Standard library only, one file, so it runs on the collector box as it is:

    python3 forever_server.py --data /var/lib/arthas/forever --port 8081          serve
    python3 forever_server.py --data DIR invite "Robin" [--realm Illidan] [--game market|forever|both]
    python3 forever_server.py --data DIR list | revoke <name|code> | rebind <name|code> | grandfather <code> <name>
    python3 forever_server.py --data DIR admin <name|code> [on|off]                make an invite an admin (or not)
    python3 forever_server.py --data DIR realm <name|code> <realm> | game <name|code> <market|forever|both>
    python3 forever_server.py --data DIR announce <market|forever>[-dev] <file.json>  publish an app announcement

It listens on localhost; Caddy proxies it under a secret path (docs/history/SERVER.md). Endpoints:

    GET  /app.json              newest application version, download and Ed25519 signature (open, so old copies can update)
    GET  /apps/<name>.json      the same for any app: market.json, market-dev.json, forever.json ... (open, rate-limited)
    GET  /apps/<file>           a program download streamed from --apps-dir (open, rate-limited)
    GET  /index.json            markets, scans and connected apps (invite required); the invite list only for admin invites
    POST /scans                 {"schema":1|2,"contributor":...,"scans":[...]}  (invite required; gzip body accepted)
                                schema 1 items: {"<itemID>": [min_unit, p5, p20, qty, listings, sellers, vel]}
                                schema 2 items: {"<key>": [min_unit, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls]}
                                key = "2589" or "1234:-17" (id:suffix); vel = units/hour x 100, -1 unknown; meta may be null
    GET  /feed/<market>.json    merged reference prices for one market, gzip body, ETag (invite required);
                                ?schema=2 for item keys with suffixes and the four-field history, plain for 0.6.x copies
    GET  /backup.sqlite         a consistent copy of the database (admin invites only)
    GET  /retail/index.json     the retail collector's published feed (--retail-feed), file by file, ETag (market invites)
    GET  /retail/<file>         ... delta-/levels-/base- files exactly as stored (gzip inside; no listings)
    GET  /retail/realms.json    {"realms": {name: connected-realm id}, "wanted": [names on live invites]} (market invites)

Every request except /app.json and /apps/* carries three headers: X-Arthas-Key (the invite code),
X-Arthas-Device (a fingerprint of the computer, required) and X-Arthas-Device-Name. The first
computer to use an invite is bound to it; another computer presenting the same code is refused with
code "device", counted, and told to stop; a request with no fingerprint is refused the same way.
Revoked invites are refused with code "revoked"; unknown codes with code "invite"; an invite for
the other game (games column: forever, market or both) with code "game". A request over the budget
(one pass's worth per 15 seconds per invite; a sync's worth per minute on /retail/) gets 429.
Every change to the invites rewrites --wanted-realms (/var/lib/arthas/wanted-realms.json:
{"wanted": [realm names on unrevoked invites]}); the retail collector reads it and writes
realms.json beside it with the ids it resolved. Scans: dropped when the id is known, when the
same contributor sent one for that market within a minute, or when another contributor sent the
same snapshot (same market, within a minute, 95% of shared keys at the same fifth-unit price);
rejected when stamped more than ten minutes in the future or over a week off; quarantined when two
or more other contributors in the same half hour disagree by more than 2x on the cheapest or the
fifth-unit price; raw observations deleted after 14 days, the daily table kept for good. Nothing
identifies a character: the `by` field of a scan is dropped on arrival.
"""
import argparse
import gzip
import hashlib
import io
import json
import os
import re
import secrets
import sqlite3
import statistics
import sys
import tempfile
import threading
import time
import urllib.parse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

SCHEMA_VERSION = 1           # the wire schema 0.6.x copies expect on the feed and the index
UPLOAD_SCHEMAS = (1, 2)
RETENTION = 14 * 86400
WINDOW_48 = 48 * 3600
WINDOW_7D = 7 * 86400
WINDOW_14D = 14 * 86400
HISTORY_DAYS = 30            # daily points per item in the feed, from the daily table
DAILY_REBUILD_DAYS = 2       # days re-derived from obs on every prune
VOTE_WINDOW = 900            # one vote per contributor per 15 minutes in every median
PEER_WINDOW = 1800
FUTURE_SLACK = 600           # a scan stamped further ahead than this is a wrong clock, refused
SNAPSHOT_WINDOW = 60         # identical snapshots: same market, within a minute,
SNAPSHOT_SHARE = .95         #   95% of shared keys with the same fifth-unit price,
SNAPSHOT_MIN = 10            #   over at least this many shared keys
TREND_MIN_DAYS = 4
MAX_BODY = 32 * 1024 * 1024  # on the wire
MAX_RAW = 8 * 1024 * 1024    # after decompression
MAX_SCANS = 50
# What players have found in the world, shared between them (the player, 2026-11-15: "yes you should share all
# discoveries"): vendors (their stock), trainers (their lessons), flight masters, mailboxes, banks,
# auction houses, as each addon recorded them. Game data only; no character's name. Each contributor
# sends what changed; each gets everyone else's, the newest of each. 'fact' (DATA-14a, 11-18: "yes, but also whatever
# else she is missing that i have"): the new addon's world facts ({kind, key, v}: what a disenchant gave, a roll's
# name, the profession windows' colours, the Camping headers' items).
DISCOVERY_KINDS = ('vendor', 'trainer', 'flight', 'mailbox', 'bank', 'house', 'fact')
MAX_DISCOVERIES = 500           # records a request
MAX_DEBUG = 6 * 1024 * 1024     # one debug report's json (ArthasForever2's Send debug, its snapshot included)
MAX_DEBUG_N = 5                 # reports a request
DEBUG_KEEP = 20                 # reports kept a player, newest first
DEBUG_NAME = re.compile(r'[^A-Za-z0-9_-]+')
MAX_DISCOVERY = 64 * 1024       # one record's json
MAX_ITEMS = 200000
MAX_SCAN_N = 500000          # listings in one scan; more is the addon's scan loop gone wrong (0.11.26 sent one of 37 million)
FEED_TTL = 300
PRUNE_EVERY = 600
RATE_WINDOW = 15
RATE_BUDGET = 6              # requests per invite per window: one pass is three
ANON_BUDGET = 10             # requests per address per minute without a valid invite
RETAIL_WINDOW = 60           # /retail/: a sync is the index, every missed hour, the ladder, maybe the base
RETAIL_BUDGET = 600
MARKET = re.compile(r'^[A-Za-z0-9:_ -]{1,64}$')
KEY = re.compile(r'^[A-Za-z0-9_-]{8,64}$')
ITEM = re.compile(r'^\d+(:-?\d+)?$')
FILE = re.compile(r'^[A-Za-z0-9._-]+$')          # a published file: one path segment, no hidden files, no '..'
REALM = re.compile(r"^[A-Za-z0-9' -]{2,32}$")
GAMES = ('forever', 'market', 'both')
GRANDFATHERED_ADMINS = ('Owner',)
GRANDFATHERED_REALM = 'Arthas'   # the realm of the grandfathered admin's invite, so the collector's default stays wanted
RETAIL_FEED = '/srv/arthas/feed'
APPS_DIR = '/srv/arthas/apps'
WANTED_FILE = '/var/lib/arthas/wanted-realms.json'
CHUNK = 1024 * 1024

SCHEMA = """
CREATE TABLE IF NOT EXISTS scans (id TEXT PRIMARY KEY, market TEXT, at INTEGER, contributor TEXT, by TEXT, n INTEGER, partial INTEGER, received INTEGER, quarantined INTEGER DEFAULT 0, reason TEXT);
CREATE INDEX IF NOT EXISTS scans_market_at ON scans (market, at);
CREATE TABLE IF NOT EXISTS obs (scan_id TEXT, market TEXT, item TEXT, at INTEGER, min_unit INTEGER, p5 INTEGER, p20 INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, vel INTEGER, lvl INTEGER, ilvl INTEGER, q INTEGER, cls INTEGER);
CREATE INDEX IF NOT EXISTS obs_market_item ON obs (market, item, at);
CREATE INDEX IF NOT EXISTS obs_scan ON obs (scan_id);
CREATE TABLE IF NOT EXISTS daily (market TEXT, item TEXT, day INTEGER, p5_med INTEGER, p5_low INTEGER, qty_med INTEGER, scans INTEGER, contributors INTEGER, PRIMARY KEY (market, item, day));
CREATE INDEX IF NOT EXISTS daily_market_day ON daily (market, day);
CREATE TABLE IF NOT EXISTS contributors (key TEXT PRIMARY KEY, first INTEGER, last INTEGER, scans INTEGER DEFAULT 0, quarantined INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS apps (key TEXT PRIMARY KEY, version TEXT, first INTEGER, last INTEGER, checks INTEGER DEFAULT 0);
CREATE TABLE IF NOT EXISTS discoveries (contributor TEXT, kind TEXT, ident TEXT, at INTEGER, received INTEGER, data TEXT, PRIMARY KEY (contributor, kind, ident));
CREATE TABLE IF NOT EXISTS invites (key TEXT PRIMARY KEY, name TEXT, created INTEGER, device TEXT, device_name TEXT, bound_at INTEGER, revoked INTEGER DEFAULT 0, last INTEGER, requests INTEGER DEFAULT 0, denied INTEGER DEFAULT 0, denied_device TEXT, denied_at INTEGER, channel TEXT DEFAULT 'stable', admin INTEGER DEFAULT 0, realm TEXT, games TEXT DEFAULT 'forever');
"""
OBS_COLS = ('scan_id', 'market', 'item', 'at', 'min_unit', 'p5', 'p20', 'qty', 'listings', 'sellers', 'vel', 'lvl', 'ilvl', 'q', 'cls')


class Refused(Exception):
    def __init__(self, status, code, message):
        super().__init__(message)
        self.status, self.code, self.message = status, code, message


class _Conn:
    """sqlite3's own context manager only commits; the connection must be closed as well, or the
    file stays open until garbage collection (and Windows refuses to delete it)."""

    def __init__(self, path):
        self.db = sqlite3.connect(path, timeout=30)
        self.db.execute('PRAGMA journal_mode=WAL')

    def __enter__(self):
        return self.db

    def __exit__(self, exc_type, exc, tb):
        try:
            if exc_type is None:
                self.db.commit()
        finally:
            self.db.close()


def item_key(value):
    """The item key as text, or None. Integers and digit strings are plain keys."""
    s = str(value).strip()
    if not ITEM.match(s):
        return None
    if s.endswith(':0'):
        s = s[:-2]
    return s if s != '0' else None


def median(values):
    return int(statistics.median(values)) if values else None


def lower_quartile(values):
    """Retail's "usual" price: the lower quartile of the window, what a buyer could count on."""
    if not values:
        return None
    s = sorted(values)
    return int(s[int((len(s) - 1) * .25)])


def votes(obs, index, since, until=None):
    """One vote per contributor per VOTE_WINDOW: a contributor scanning every minute does not
    outvote one scanning every quarter hour. The vote is the median of that contributor's values in
    the window; zero values (nothing priced) do not vote. obs rows: (at, contributor, ...)."""
    groups = {}
    for o in obs:
        at, v = o[0], o[index]
        if at < since or (until is not None and at > until) or v is None or v <= 0:
            continue
        groups.setdefault((o[1], at // VOTE_WINDOW), []).append(v)
    return [statistics.median(v) for v in groups.values()]


def trend_of(points):
    """Percent change from the first half of the daily medians to the second (integer, negative =
    falling): retail pricing.py price_change, clamped to -99..999. None under TREND_MIN_DAYS points."""
    vals = [p for d, p in sorted(points) if p]
    if len(vals) < TREND_MIN_DAYS:
        return None
    half = len(vals) // 2
    first, second = statistics.median(vals[:half]), statistics.median(vals[half:])
    if not first:
        return None
    return max(-99, min(999, int(round((second / first - 1) * 100))))


class Store:
    def __init__(self, path, wanted_file=None):
        self.path = str(path)
        self.app_file = Path(path).parent / 'app.json'   # {"version","url","addon","size","sha256","sig"}: written by build_app.py --publish
        # Where the realm names on live invites are written for the retail collector (None: nowhere).
        # The collector answers with realms.json beside it: the connected-realm id of every name.
        self.wanted_file = Path(wanted_file) if wanted_file else None
        self.lock = threading.Lock()
        self.cache_lock = threading.Lock()
        self.changed = {}   # market -> time of the last accepted scan
        self.cache = {}     # (market, schema) -> (built_at, gz bytes, etag)
        self.rate = {}      # key or address -> (window start, count)
        self.dirty = set()  # (market, day) with scans accepted since the daily table was last built
        self.pruned_at = 0
        with self.connect() as db:
            db.executescript(SCHEMA)
            self._migrate(db)
            self._write_wanted(db)

    def _migrate(self, db):
        cols = {r[1]: (r[2] or '').upper() for r in db.execute('PRAGMA table_info(obs)')}
        if cols.get('item') != 'TEXT':
            # Item ids become item keys: the same digits as text, so nothing is lost.
            db.execute('ALTER TABLE obs RENAME TO obs_v1')
            db.execute('CREATE TABLE obs (scan_id TEXT, market TEXT, item TEXT, at INTEGER, min_unit INTEGER, p5 INTEGER, p20 INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, vel INTEGER, lvl INTEGER, ilvl INTEGER, q INTEGER, cls INTEGER)')
            have = [c for c in ('scan_id', 'market', 'item', 'at', 'min_unit', 'p5', 'p20', 'qty', 'listings', 'sellers', 'vel') if c in cols]
            db.execute(f'INSERT INTO obs ({", ".join(have)}) SELECT {", ".join("CAST(item AS TEXT)" if c == "item" else c for c in have)} FROM obs_v1')
            db.execute('DROP TABLE obs_v1')
            db.executescript(SCHEMA)
            cols = {r[1]: (r[2] or '').upper() for r in db.execute('PRAGMA table_info(obs)')}
        for col in ('vel', 'lvl', 'ilvl', 'q', 'cls'):
            if col not in cols:
                db.execute(f'ALTER TABLE obs ADD COLUMN {col} INTEGER')
        inv = {r[1] for r in db.execute('PRAGMA table_info(invites)')}
        if 'channel' not in inv:
            db.execute("ALTER TABLE invites ADD COLUMN channel TEXT DEFAULT 'stable'")
        if 'admin' not in inv:
            db.execute('ALTER TABLE invites ADD COLUMN admin INTEGER DEFAULT 0')
            db.executemany('UPDATE invites SET admin=1 WHERE name=?', [(n,) for n in GRANDFATHERED_ADMINS])
        if 'realm' not in inv:
            # The realm a market invite plays on and which games the invite is for. Every invite
            # from before is a Forever one; the grandfathered admin's is for both, on Arthas.
            db.execute('ALTER TABLE invites ADD COLUMN realm TEXT')
            db.execute("ALTER TABLE invites ADD COLUMN games TEXT DEFAULT 'forever'")
            db.executemany("UPDATE invites SET realm=?, games='both' WHERE name=?", [(GRANDFATHERED_REALM, n) for n in GRANDFATHERED_ADMINS])
        db.execute("UPDATE scans SET by='' WHERE by IS NOT NULL AND by<>''")   # character names never stay
        self._quarantine_runaway(db)

    def _quarantine_runaway(self, db):
        """A scan already stored with more listings than any house holds (one of 37 million rows
        arrived on 2026-11-06, every quantity a thousand times the market) is quarantined at start,
        and its days and market rebuilt, so the feed stops counting it."""
        bad = db.execute('SELECT s.id, s.market, s.at FROM scans s WHERE s.quarantined=0 AND s.id IN '
                         '(SELECT scan_id FROM obs GROUP BY scan_id HAVING SUM(listings)>?)', (MAX_SCAN_N,)).fetchall()
        for sid, market, at in bad:
            db.execute("UPDATE scans SET quarantined=1, reason='run-away scan' WHERE id=?", (sid,))
            self.changed[market] = int(time.time())
            self.dirty.add((market, at // 86400))
        return len(bad)

    def _write_wanted(self, db):
        """The realm names on unrevoked invites, for the retail collector. Rewritten on every
        change to the invites (and on start, so a fresh deploy has the file without waiting)."""
        if not self.wanted_file:
            return
        names = sorted({r[0] for r in db.execute("SELECT realm FROM invites WHERE revoked=0 AND realm IS NOT NULL AND realm<>''")}, key=str.lower)
        try:
            self.wanted_file.parent.mkdir(parents=True, exist_ok=True)
            tmp = self.wanted_file.with_suffix('.tmp')
            tmp.write_text(json.dumps({'wanted': names, 'at': int(time.time())}, indent=1), encoding='utf-8')
            tmp.replace(self.wanted_file)
        except OSError as exc:
            print(f'wanted realms not written to {self.wanted_file}: {exc}', file=sys.stderr, flush=True)

    def wanted_realms(self):
        with self.connect() as db:
            return sorted({r[0] for r in db.execute("SELECT realm FROM invites WHERE revoked=0 AND realm IS NOT NULL AND realm<>''")}, key=str.lower)

    def known_realms(self):
        """{realm name: connected-realm id} as the retail collector last resolved them: realms.json
        beside the wanted file. Empty when the collector has not written it (or there is no file)."""
        if not self.wanted_file:
            return {}
        try:
            data = json.loads(self.wanted_file.with_name('realms.json').read_text(encoding='utf-8'))
        except (OSError, ValueError):
            return {}
        realms = data.get('realms') if isinstance(data, dict) and isinstance(data.get('realms'), dict) else data
        if not isinstance(realms, dict):
            return {}
        return {str(k): int(v) for k, v in realms.items() if isinstance(v, int) and not isinstance(v, bool)}

    def connect(self):
        return _Conn(self.path)

    # Invites ------------------------------------------------------------------------------------
    @staticmethod
    def _realm(realm):
        realm = (realm or '').strip()
        if not realm:
            return None
        if not REALM.match(realm):
            raise ValueError('a realm name is letters, digits, spaces and apostrophes, 2 to 32 of them')
        return realm

    @staticmethod
    def _games(games):
        games = (games or 'forever').strip().lower()
        if games not in GAMES:
            raise ValueError('game must be one of %s' % ', '.join(GAMES))
        return games

    def invite(self, name, now=None, realm=None, games='forever'):
        now = int(now or time.time())
        key = secrets.token_hex(12)
        name = name.strip()[:64]
        realm, games = self._realm(realm), self._games(games)
        with self.lock, self.connect() as db:
            db.execute('INSERT INTO invites (key, name, created, admin, realm, games) VALUES (?,?,?,?,?,?)',
                       (key, name, now, 1 if name in GRANDFATHERED_ADMINS else 0, realm, games))
            self._write_wanted(db)
        return key

    def invite_existing(self, key, name, now=None, realm=None, games=None):
        """Grandfather a key an app already uses."""
        now = int(now or time.time())
        name = name.strip()[:64]
        grandfathered = name in GRANDFATHERED_ADMINS
        realm = self._realm(realm) or (GRANDFATHERED_REALM if grandfathered else None)
        games = self._games(games or ('both' if grandfathered else 'forever'))
        with self.lock, self.connect() as db:
            db.execute('INSERT OR IGNORE INTO invites (key, name, created, admin, realm, games) VALUES (?,?,?,?,?,?)',
                       (key, name, now, 1 if grandfathered else 0, realm, games))
            self._write_wanted(db)

    def _find(self, db, ident):
        row = db.execute('SELECT key FROM invites WHERE key=? OR name=?', (ident, ident)).fetchone()
        return row[0] if row else None

    def revoke(self, ident):
        with self.lock, self.connect() as db:
            key = self._find(db, ident)
            if key:
                db.execute('UPDATE invites SET revoked=1 WHERE key=?', (key,))
                self._write_wanted(db)
            return key

    def rebind(self, ident):
        """Forget the bound computer, so the next computer to use the invite becomes its computer."""
        with self.lock, self.connect() as db:
            key = self._find(db, ident)
            if key:
                db.execute('UPDATE invites SET device=NULL, device_name=NULL, bound_at=NULL, revoked=0 WHERE key=?', (key,))
                self._write_wanted(db)
            return key

    def set_realm(self, ident, realm):
        """The realm a market invite plays on; '' or 'none' forgets it."""
        realm = None if (realm or '').strip().lower() in ('', 'none', '-') else self._realm(realm)
        with self.lock, self.connect() as db:
            key = self._find(db, ident)
            if key:
                db.execute('UPDATE invites SET realm=? WHERE key=?', (realm, key))
                self._write_wanted(db)
            return key

    def set_games(self, ident, games):
        games = self._games(games)
        with self.lock, self.connect() as db:
            key = self._find(db, ident)
            if key:
                db.execute('UPDATE invites SET games=? WHERE key=?', (games, key))
            return key

    def set_channel(self, ident, channel):
        with self.lock, self.connect() as db:
            key = self._find(db, ident)
            if key:
                db.execute('UPDATE invites SET channel=? WHERE key=?', (channel, key))
            return key

    def set_admin(self, ident, on=True):
        with self.lock, self.connect() as db:
            key = self._find(db, ident)
            if key:
                db.execute('UPDATE invites SET admin=? WHERE key=?', (1 if on else 0, key))
            return key

    def is_admin(self, key):
        with self.connect() as db:
            row = db.execute('SELECT admin FROM invites WHERE key=? AND revoked=0', (key,)).fetchone()
        return bool(row and row[0])

    def channel_of(self, key):
        with self.connect() as db:
            row = db.execute('SELECT channel FROM invites WHERE key=?', (key,)).fetchone()
        return (row[0] if row and row[0] else 'stable')

    def invites(self):
        cols = ['key', 'name', 'created', 'device_name', 'bound_at', 'revoked', 'last', 'requests', 'denied', 'denied_device', 'denied_at', 'channel', 'admin', 'realm', 'games']
        with self.connect() as db:
            rows = [dict(zip(cols, r)) for r in db.execute('SELECT ' + ', '.join(cols) + ' FROM invites ORDER BY created')]
        for r in rows:
            r['games'] = r['games'] or 'forever'
        return rows

    def authorize(self, key, device, device_name, now=None, game=None):
        """Raise Refused, or return the invite's name. Binds the first computer that uses the invite.
        A request without a computer fingerprint is refused: nothing can be bound to it, and once an
        invite is bound a missing header must not be a way around the binding. game: 'forever' or
        'market', the game the endpoint serves; an invite for the other one is refused with 'game'
        before anything is bound."""
        now = int(now or time.time())
        if not key or not KEY.match(key):
            raise Refused(403, 'invite', 'This copy has no invite. Ask the player for one.')
        if not device:
            raise Refused(403, 'device', 'This copy did not say which computer it is. Update it, or ask the player.')
        with self.lock, self.connect() as db:
            row = db.execute('SELECT name, device, revoked, games FROM invites WHERE key=?', (key,)).fetchone()
            if not row:
                raise Refused(403, 'invite', 'This invite is not known to the server. Ask the player for one.')
            name, bound, revoked, games = row
            if revoked:
                raise Refused(403, 'revoked', 'This invite has been switched off. Ask the player.')
            games = games or 'forever'
            if game and games != 'both' and games != game:
                other = {'forever': 'Arthas Forever', 'market': 'Arthas Market'}
                raise Refused(403, 'game', f'This invite is for {other.get(games, games)}, not {other.get(game, game)}. Ask the player for one.')
            if bound and bound != device:
                db.execute('UPDATE invites SET denied=denied+1, denied_device=?, denied_at=? WHERE key=?', (device_name or device, now, key))
                db.commit()   # the refusal below would roll it back otherwise
                raise Refused(403, 'device', 'This invite is already in use on another computer. Ask the player if that is you.')
            if not bound:
                db.execute('UPDATE invites SET device=?, device_name=?, bound_at=? WHERE key=?', (device, device_name or '', now, key))
            db.execute('UPDATE invites SET last=?, requests=requests+1 WHERE key=?', (now, key))
            return name

    def allow(self, ident, budget, window, now=None):
        """A fixed-window budget per invite or per address. True when this request is within it."""
        now = now or time.time()
        with self.lock:
            start, count = self.rate.get(ident, (now, 0))
            if now - start >= window:
                start, count = now, 0
            count += 1
            self.rate[ident] = (start, count)
            if len(self.rate) > 10000:
                self.rate = {k: v for k, v in self.rate.items() if now - v[0] < window}
            return count <= budget

    # Uploads ------------------------------------------------------------------------------------
    def accept(self, contributor, scans, now=None, schema=1):
        now = int(now or time.time())
        result = {'accepted': [], 'known': [], 'rejected': [], 'quarantined': []}
        with self.lock, self.connect() as db:
            db.execute('INSERT OR IGNORE INTO contributors VALUES (?,?,?,0,0)', (contributor, now, now))
            for scan in scans:
                verdict, why = self._one(db, contributor, scan, now, schema)
                result[verdict].append(scan.get('id') if verdict != 'rejected' else {'id': scan.get('id'), 'why': why})
            db.execute('UPDATE contributors SET last=?, scans=scans+?, quarantined=quarantined+? WHERE key=?',
                       (now, len(result['accepted']) + len(result['quarantined']), len(result['quarantined']), contributor))
            self._prune(db, now)
        return result

    def _one(self, db, contributor, scan, now, schema):
        sid, market, at = scan.get('id'), scan.get('market'), scan.get('at')
        if not isinstance(sid, str) or not 1 <= len(sid) <= 128 or not isinstance(market, str) or not MARKET.match(market):
            return 'rejected', 'bad id or market'
        if not isinstance(at, int) or isinstance(at, bool):
            return 'rejected', 'scan time is not within a week of now'
        if at - now > FUTURE_SLACK:
            return 'rejected', 'scan time is in the future: check the clock'
        if abs(now - at) > 7 * 86400:
            return 'rejected', 'scan time is not within a week of now'
        items = scan.get('items')
        if not isinstance(items, dict) or len(items) > MAX_ITEMS:
            return 'rejected', 'items missing or too many'
        n = scan.get('n')
        if isinstance(n, int) and not isinstance(n, bool) and n > MAX_SCAN_N:
            return 'rejected', 'run-away scan: more listings than any house holds'
        if db.execute('SELECT 1 FROM scans WHERE id=?', (sid,)).fetchone():
            return 'known', None
        if db.execute('SELECT 1 FROM scans WHERE market=? AND contributor=? AND ABS(at-?)<60', (market, contributor, at)).fetchone():
            return 'known', None
        rows = []
        for key, v in items.items():
            item = item_key(key)
            try:
                if not item or not isinstance(v, (list, tuple)) or len(v) < 4:
                    raise ValueError
                vals = [max(0, int(x or 0)) for x in v[:6]]
                vel = int(v[6]) if len(v) > 6 and v[6] is not None and int(v[6]) >= 0 else None
                meta = [None] * 4
                if schema >= 2 and len(v) > 7:
                    extra = list(v[7:11]) + [None] * 4
                    meta = [int(x) if x is not None and not isinstance(x, bool) else None for x in extra[:4]]
            except (TypeError, ValueError):
                return 'rejected', f'bad item row for {key!r}'
            while len(vals) < 6:
                vals.append(0)
            mn, p5, p20, qty, listings, sellers = vals
            rows.append((sid, market, item, at, mn, p5 or mn, p20 or p5 or mn, qty, listings, sellers, vel) + tuple(meta))
        if sum(r[8] for r in rows) > MAX_SCAN_N:   # the listings add up to the rows the scan had
            return 'rejected', 'run-away scan: more listings than any house holds'
        mine_p5 = {r[2]: r[5] for r in rows}
        if self._same_snapshot(db, market, at, contributor, mine_p5):
            return 'known', None
        quarantined, reason = self._quarantine(db, market, at, contributor, {r[2]: r[4] for r in rows}, mine_p5)
        db.execute('INSERT INTO scans VALUES (?,?,?,?,?,?,?,?,?,?)', (
            sid, market, at, contributor, '', len(rows), 1 if scan.get('partial') else 0, now, 1 if quarantined else 0, reason))
        db.executemany('INSERT INTO obs VALUES (' + ','.join('?' * len(OBS_COLS)) + ')', rows)
        if not quarantined:
            self.changed[market] = now
            self.dirty.add((market, at // 86400))
        return ('quarantined' if quarantined else 'accepted'), reason

    def _same_snapshot(self, db, market, at, contributor, mine):
        """Another contributor's scan of the same house moments earlier is the same snapshot, not a
        second opinion: fed twice it would double that reading's vote."""
        if len(mine) < SNAPSHOT_MIN:
            return False
        peers = db.execute('SELECT id FROM scans WHERE market=? AND contributor<>? AND quarantined=0 AND ABS(at-?)<=?',
                           (market, contributor, at, SNAPSHOT_WINDOW)).fetchall()
        for (pid,) in peers:
            theirs = dict(db.execute('SELECT item, p5 FROM obs WHERE scan_id=?', (pid,)).fetchall())
            shared = [i for i in mine if i in theirs]
            if len(shared) >= SNAPSHOT_MIN and sum(1 for i in shared if mine[i] == theirs[i]) >= SNAPSHOT_SHARE * len(shared):
                return True
        return False

    def _quarantine(self, db, market, at, contributor, mine_min, mine_p5):
        """Compare against other contributors' scans of the same market within half an hour, on the
        cheapest unit and on the fifth unit: a scan can agree on one and lie on the other."""
        peers = db.execute('SELECT id FROM scans WHERE market=? AND contributor<>? AND quarantined=0 AND ABS(at-?)<=?',
                           (market, contributor, at, PEER_WINDOW)).fetchall()
        verdicts = {'min': [], 'p5': []}
        for (pid,) in peers:
            theirs = {i: (mn, p5) for i, mn, p5 in db.execute('SELECT item, min_unit, p5 FROM obs WHERE scan_id=? AND min_unit>0', (pid,)).fetchall()}
            for name, mine, idx in (('min', mine_min, 0), ('p5', mine_p5, 1)):
                ratios = [mine[i] / theirs[i][idx] for i in mine if i in theirs and mine[i] > 0 and theirs[i][idx] > 0]
                if len(ratios) >= 20:
                    verdicts[name].append(statistics.median(ratios))
        for name, vs in verdicts.items():
            if len(vs) >= 2 and all(r < 0.5 or r > 2 for r in vs):
                return True, 'median %s price ratio %s against %d other contributors' % (name, ', '.join('%.2f' % r for r in vs), len(vs))
        return False, None

    def _prune(self, db, now, force=False):
        """Drop raw data past the retention and refresh the daily table for the last two days (and
        any older day a late scan touched). Throttled: it runs on every upload otherwise."""
        if not force and now - self.pruned_at < PRUNE_EVERY and not any(d < now // 86400 - DAILY_REBUILD_DAYS for m, d in self.dirty):
            return
        self.pruned_at = now
        cutoff = now - RETENTION
        old = [r[0] for r in db.execute('SELECT id FROM scans WHERE at<?', (cutoff,)).fetchall()]
        if old:
            db.executemany('DELETE FROM obs WHERE scan_id=?', [(i,) for i in old])
            db.executemany('DELETE FROM scans WHERE id=?', [(i,) for i in old])
        markets = [r[0] for r in db.execute('SELECT DISTINCT market FROM scans')]
        today = now // 86400
        days = {}
        for m in markets:
            days[m] = {today - i for i in range(DAILY_REBUILD_DAYS + 1)}
        for m, d in self.dirty:
            days.setdefault(m, set()).add(d)
        oldest_kept = cutoff // 86400
        for m, ds in days.items():
            for d in ds:
                if d >= oldest_kept:      # a day whose obs are gone keeps the daily row it has
                    rebuild_daily(db, m, d)
        self.dirty.clear()

    # Reads --------------------------------------------------------------------------------------
    def seen(self, key, version, now=None):
        """An application checked in: remember it, so the index can say how many are connected."""
        now = int(now or time.time())
        with self.lock, self.connect() as db:
            db.execute('INSERT INTO apps VALUES (?,?,?,?,1) ON CONFLICT(key) DO UPDATE SET version=excluded.version, last=excluded.last, checks=checks+1',
                       (key, str(version or '')[:32], now, now))

    def index(self, now=None, admin=False):
        now = int(now or time.time())
        out = {'schema': SCHEMA_VERSION, 'at': now, 'markets': {}, 'apps': {'connected': 0, 'total': 0, 'versions': {}}}
        with self.connect() as db:
            for market, n, q, c, newest, oldest in db.execute(
                    'SELECT market, COUNT(*), SUM(quarantined), COUNT(DISTINCT contributor), MAX(at), MIN(at) FROM scans GROUP BY market'):
                out['markets'][market] = {'scans': n, 'quarantined': q or 0, 'contributors': c, 'newest': newest, 'oldest': oldest}
            for version, last in db.execute('SELECT version, last FROM apps'):
                out['apps']['total'] += 1
                if now - (last or 0) <= 600:   # a running app checks the version every five minutes
                    out['apps']['connected'] += 1
                    out['apps']['versions'][version] = out['apps']['versions'].get(version, 0) + 1
            if admin:
                out['invites'] = []
                for name, device_name, bound_at, revoked, last, requests, denied, denied_device, denied_at, channel, adm, realm, games in db.execute(
                        'SELECT name, device_name, bound_at, revoked, last, requests, denied, denied_device, denied_at, channel, admin, realm, games FROM invites ORDER BY created'):
                    out['invites'].append({'name': name, 'computer': device_name, 'bound': bound_at, 'revoked': bool(revoked), 'last': last,
                                           'online': bool(last and now - last <= 120), 'requests': requests, 'denied': denied, 'deniedFrom': denied_device,
                                           'deniedAt': denied_at, 'channel': channel or 'stable', 'admin': bool(adm), 'realm': realm, 'games': games or 'forever'})
        return out

    def realms(self):
        """What /retail/realms.json answers: the ids the collector resolved and the names wanted."""
        return {'realms': self.known_realms(), 'wanted': self.wanted_realms()}

    def app(self, channel='stable'):
        """The announcement for a channel: app.json for stable, app-<channel>.json otherwise."""
        path = self.app_file if channel in (None, '', 'stable') else self.app_file.with_name(f'app-{channel}.json')
        try:
            data = json.loads(path.read_text(encoding='utf-8'))
            if isinstance(data, dict):
                data['channel'] = channel or 'stable'
                return data
            return {}
        except (OSError, ValueError):
            return {}

    def feed(self, market, now=None, schema=1):
        """The merged feed for a market as (gzip bytes, etag); rebuilt when stale or after a new
        scan. One builder at a time per process: two passes landing together share one build."""
        now = int(now or time.time())
        with self.cache_lock:
            built, body, etag = self.cache.get((market, schema), (0, None, None))
            if body is not None and now - built < FEED_TTL and self.changed.get(market, 0) < built:   # a scan in the build's own second counts as newer
                return body, etag
            with self.connect() as db:
                today = now // 86400
                for d in range(DAILY_REBUILD_DAYS + 1):
                    rebuild_daily(db, market, today - d)
                data = build_feed(db, market, now, schema)
            # DATA-28 (12-04): the tag is the feed's own text's, so a rebuild with nothing new keeps it and the app's
            # next ask is answered 304 (the gzip header carries the build's clock; the feed's `at` is its newest scan)
            raw = json.dumps(data, separators=(',', ':'), sort_keys=True).encode('utf-8')
            body = gzip.compress(raw, compresslevel=6)
            etag = '"' + hashlib.sha256(raw).hexdigest()[:24] + '"'
            self.cache[(market, schema)] = (now, body, etag)
            return body, etag

    def put_discoveries(self, contributor, records, now=None):
        now = int(now or time.time())
        taken, rejected = 0, 0
        with self.lock, self.connect() as db:
            for r in records:
                kind = r.get('kind') if isinstance(r, dict) else None
                ident = str(r.get('ident') or '') if isinstance(r, dict) else ''
                data = r.get('data') if isinstance(r, dict) else None
                if kind not in DISCOVERY_KINDS or not ident or len(ident) > 64 or not isinstance(data, dict):
                    rejected += 1
                    continue
                text = json.dumps(data, separators=(',', ':'))
                if len(text) > MAX_DISCOVERY:
                    rejected += 1
                    continue
                at = r.get('at')
                db.execute('INSERT OR REPLACE INTO discoveries VALUES (?,?,?,?,?,?)',
                           (contributor, kind, ident, int(at) if isinstance(at, (int, float)) else 0, now, text))
                taken += 1
        with self.cache_lock:
            self.cache.pop(('discoveries', contributor), None)
            self.discoveries_at = now
        return {'accepted': taken, 'rejected': rejected}

    def discoveries(self, contributor, now=None):
        """Everyone else's discoveries, the newest of each (by when it was seen, then received), as
        (gzip bytes, etag)."""
        with self.cache_lock:
            hit = self.cache.get(('discoveries', contributor))
            if hit and hit[0] >= getattr(self, 'discoveries_at', 0):
                return hit[1], hit[2]
            with self.connect() as db:
                rows = db.execute('SELECT kind, ident, at, received, data FROM discoveries WHERE contributor<>? ORDER BY at, received',
                                  (contributor,)).fetchall()
            best = {}
            for kind, ident, at, received, data in rows:
                best[(kind, ident)] = (at, data)
            records = [{'kind': k, 'ident': i, 'at': at, 'data': json.loads(d)} for (k, i), (at, d) in sorted(best.items())]
            body = gzip.compress(json.dumps({'schema': 1, 'records': records}, separators=(',', ':')).encode('utf-8'), compresslevel=6)
            etag = '"' + hashlib.sha256(body).hexdigest()[:24] + '"'
            self.cache[('discoveries', contributor)] = (int(now or time.time()), body, etag)
            return body, etag

    def backup(self):
        """A consistent copy of the database in a temporary file (VACUUM INTO). The caller streams
        it and deletes it."""
        fd, path = tempfile.mkstemp(prefix='forever-backup-', suffix='.sqlite3', dir=str(Path(self.path).parent))
        os.close(fd)
        os.unlink(path)   # VACUUM INTO refuses an existing file
        with self.connect() as db:
            db.execute('VACUUM INTO ?', (path,))
        return Path(path)


def rebuild_daily(db, market, day):
    """One row per item for one day from the obs of accepted scans: the median and lower quartile of
    the fifth-unit price (one vote per contributor per window), the median quantity, how many scans
    and contributors. Kept after the obs are pruned, so the feed's history reaches back 30 days."""
    lo, hi = day * 86400, (day + 1) * 86400
    db.execute('DELETE FROM daily WHERE market=? AND day=?', (market, day))
    per = {}
    for item, at, contributor, p5, qty in db.execute(
            'SELECT o.item, o.at, s.contributor, o.p5, o.qty FROM obs o JOIN scans s ON s.id=o.scan_id '
            'WHERE o.market=? AND o.at>=? AND o.at<? AND s.quarantined=0', (market, lo, hi)):
        per.setdefault(item, []).append((at, contributor, p5, qty))
    rows = []
    for item, obs in per.items():
        v = votes(obs, 2, lo)
        if not v:
            continue
        rows.append((market, item, day, median(v), lower_quartile(v), median([o[3] for o in obs]) or 0, len(obs), len({o[1] for o in obs})))
    db.executemany('INSERT OR REPLACE INTO daily VALUES (?,?,?,?,?,?,?,?)', rows)
    return len(rows)


def build_feed(db, market, now, schema=1):
    """Schema 1 (0.6.x copies): plain integer keys only, three-field history. Schema 2: every key,
    low7, normal, lastday, trend, the meta and the four-field history [daysAgo, medianP5, lowP5, medianQty]."""
    newest = db.execute('SELECT MAX(at) FROM scans WHERE market=? AND quarantined=0', (market,)).fetchone()[0]
    # DATA-28 (12-04): `at` is the newest scan behind the feed, as each item's `at` is the newest scan it was seen in; the
    # build's own clock made every 5-minute rebuild a new feed (a new tag, never 304) and PriceData.lua rewritten each time
    out = {'schema': SCHEMA_VERSION if schema < 2 else 2, 'market': market, 'at': newest, 'newest': newest, 'scans': 0, 'contributors': 0, 'items': {}}
    if newest is None:
        return out
    since7, since48, since14, since24 = newest - WINDOW_7D, newest - WINDOW_48, newest - WINDOW_14D, newest - 86400
    scans = db.execute('SELECT id, at, contributor FROM scans WHERE market=? AND quarantined=0 AND at>=?', (market, since14)).fetchall()
    meta = {sid: (at, c) for sid, at, c in scans}
    out['scans'] = sum(1 for sid, at, c in scans if at >= since48)
    out['contributors'] = len({c for sid, at, c in scans if at >= since48})
    per = {}
    for sid, item, at, mn, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls in db.execute(
            'SELECT scan_id, item, at, min_unit, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls FROM obs WHERE market=? AND at>=?', (market, since14)):
        if sid not in meta:
            continue
        # (at, contributor, mn, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls)
        per.setdefault(item, []).append((at, meta[sid][1], mn, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls))
    today = now // 86400
    daily = {}
    for item, day, p5_med, p5_low, qty_med in db.execute('SELECT item, day, p5_med, p5_low, qty_med FROM daily WHERE market=? AND day>?', (market, today - HISTORY_DAYS)):
        daily.setdefault(item, []).append((day, p5_med, p5_low, qty_med))
    for item, obs in per.items():
        if schema < 2 and ':' in item:
            continue
        obs.sort()
        last = obs[-1]
        priced = [o for o in obs if o[3] > 0]
        lastp = priced[-1] if priced else last
        rec = {'last': lastp[2], 'p5': lastp[3], 'p20': lastp[4], 'qty': last[5], 'listings': last[6], 'sellers': last[7], 'at': last[0],
               'scans': sum(1 for o in obs if o[0] >= since48 and o[3] > 0), 'contributors': len({o[1] for o in obs if o[0] >= since48 and o[3] > 0})}
        v48 = votes(obs, 3, since48)
        if v48:
            rec['ref'] = median(v48)
        v7 = votes(obs, 3, since7)
        if v7:
            rec['ref7'] = median(v7)
        # Sales speed: units per hour x 100, the median of the contributors' estimates from the last 48 hours.
        vel = votes(obs, 8, since48)
        if vel:
            rec['v'] = median(vel)
        points = daily.get(item, [])
        if schema >= 2:
            # Usual (low7), normal and the last day: from obs where they reach back a week, else from the daily table.
            span = obs[-1][0] - obs[0][0]
            if span >= WINDOW_7D:
                rec['low7'] = lower_quartile(v7)
                rec['normal'] = median(votes(obs, 3, since14))
            else:
                week = [p[1] for p in points if p[0] > today - 7 and p[1]]
                fortnight = [p[1] for p in points if p[0] > today - 14 and p[1]]
                rec['low7'] = lower_quartile(week) if week else (lower_quartile(v7) if v7 else None)
                rec['normal'] = median(fortnight) if fortnight else (median(votes(obs, 3, since14)) or None)
            v24 = votes(obs, 3, since24)
            rec['lastday'] = median(v24) if v24 else None
            rec['trend'] = trend_of([(p[0], p[1]) for p in points])
            for i, name in ((9, 'lvl'), (10, 'ilvl'), (11, 'q'), (12, 'cls')):
                val = next((o[i] for o in reversed(obs) if o[i] is not None), None)
                if val is not None:
                    rec[name] = val
            rec = {k: v for k, v in rec.items() if v is not None}
            rec['h'] = [[today - d, p, low, q] for d, p, low, q in sorted(points, key=lambda p: -p[0])]
        else:
            rec['h'] = [[today - d, p, q] for d, p, low, q in sorted(points, key=lambda p: -p[0])]
        out['items'][item] = rec
    return out


def published_file(directory, name):
    """The file `name` inside `directory`, or None: one plain path segment, nothing hidden, nothing
    that is not a regular file. The regex alone would let '..' through."""
    if not directory or not name or not FILE.match(name) or name.startswith('.') or '..' in name:
        return None
    path = Path(directory) / name
    return path if path.is_file() else None


def content_type(name):
    if name.endswith('.json'):
        return 'application/json'
    if name.endswith('.gz'):
        return 'application/gzip'
    return 'application/octet-stream'


class Handler(BaseHTTPRequestHandler):
    store = None
    server_version = 'ArthasForever/3'
    quiet = False
    retail_feed = None      # the retail collector's published directory, served under /retail/
    apps_dir = None         # announcements and program downloads, served under /apps/
    debug_dir = None        # debug reports (POST /debug), one folder a player, read on the server only

    def log_message(self, fmt, *args):
        if not self.quiet:
            print(time.strftime('%Y-%m-%d %H:%M:%S'), self.address_string(), fmt % args, flush=True)

    def _send(self, code, body, ctype='application/json', gz=False, etag=None):
        self.send_response(code)
        self.send_header('Content-Type', ctype)
        if gz:
            self.send_header('Content-Encoding', 'gzip')
        if etag:
            self.send_header('ETag', etag)
        self.send_header('Content-Length', str(len(body)))
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        self.wfile.write(body)

    def _json(self, code, data):
        self._send(code, json.dumps(data).encode('utf-8'))

    def _not_modified(self, etag):
        self.send_response(304)
        self.send_header('ETag', etag)
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()

    def _send_file(self, path, ctype=None):
        """Stream a file as stored, with an ETag from its size and mtime and a 304 on If-None-Match.
        A .gz file goes out as application/gzip, not as a gzip-encoded body: the client unpacks it."""
        st = path.stat()
        etag = '"%x-%x"' % (st.st_size, st.st_mtime_ns)
        if self.headers.get('If-None-Match') == etag:
            return self._not_modified(etag)
        self.send_response(200)
        self.send_header('Content-Type', ctype or content_type(path.name))
        self.send_header('Content-Length', str(st.st_size))
        self.send_header('ETag', etag)
        self.send_header('Cache-Control', 'no-store')
        self.end_headers()
        with open(path, 'rb') as f:
            while True:
                chunk = f.read(CHUNK)
                if not chunk:
                    break
                self.wfile.write(chunk)

    def _client(self):
        # Behind Caddy the peer is localhost; the real address is in X-Forwarded-For.
        fwd = self.headers.get('X-Forwarded-For')
        return fwd.split(',')[0].strip() if fwd else self.client_address[0]

    def _auth(self, game='forever', budget=RATE_BUDGET, window=RATE_WINDOW):
        """(key, name) for this request, or None after sending the refusal."""
        key = (self.headers.get('X-Arthas-Key') or '').strip()
        device = (self.headers.get('X-Arthas-Device') or '').strip()[:64]
        device_name = (self.headers.get('X-Arthas-Device-Name') or '').strip()[:64]
        try:
            if not KEY.match(key or ''):
                raise Refused(403, 'invite', 'This copy has no invite. Ask the player for one.')
            if not self.store.allow(f'{game}:' + key, budget, window):
                raise Refused(429, 'rate', 'Too many requests; slow down.')
            name = self.store.authorize(key, device, device_name, game=game)
        except Refused as r:
            if r.status != 429 and not self.store.allow('addr:' + self._client(), ANON_BUDGET, 60):
                r = Refused(429, 'rate', 'Too many requests.')
            self._json(r.status, {'error': r.message, 'code': r.code})
            return None
        return key, name

    def _apps(self, name):
        """/apps/<file>: an announcement (<app>.json, <app>-dev.json) or a program download, open
        like /app.json so an old or refused copy can still find the update. forever[-dev].json falls
        back to the announcement /app.json serves, so one file can feed both routes."""
        if not self.store.allow('addr:' + self._client(), ANON_BUDGET * 6, 60):
            return self._json(429, {'error': 'Too many requests.', 'code': 'rate'})
        path = published_file(self.apps_dir, name)
        if name.endswith('.json'):
            m = re.match(r'^forever(?:-([A-Za-z0-9_-]+))?\.json$', name)
            if path is None and m:
                return self._json(200, self.store.app(m.group(1) or 'stable'))
            if path is None:
                return self._json(404, {'error': 'not found'})
            try:
                data = json.loads(path.read_text(encoding='utf-8'))
            except (OSError, ValueError):
                data = {}
            if not isinstance(data, dict):
                data = {}
            if data:
                data.setdefault('channel', 'dev' if name.endswith('-dev.json') else 'stable')
            return self._json(200, data)
        if path is None:
            return self._json(404, {'error': 'not found'})
        return self._send_file(path)

    def _retail(self, name):
        """/retail/<file>: the retail collector's published feed, file by file, to market invites."""
        auth = self._auth(game='market', budget=RETAIL_BUDGET, window=RETAIL_WINDOW)
        if not auth:
            return
        if name == 'realms.json':
            return self._json(200, self.store.realms())
        path = published_file(self.retail_feed, name)
        if path is None:
            return self._json(404, {'error': 'not found'})
        return self._send_file(path)

    def do_GET(self):
        path, _, query = self.path.partition('?')
        q = urllib.parse.parse_qs(query)
        if path == '/app.json':
            # Open on purpose: an old or unauthorized copy must still be able to find the update.
            if not self.store.allow('addr:' + self._client(), ANON_BUDGET * 6, 60):
                return self._json(429, {'error': 'Too many requests.', 'code': 'rate'})
            key = (q.get('c') or [self.headers.get('X-Arthas-Key') or ''])[0]
            version = (q.get('v') or [''])[0]
            channel = 'stable'
            if KEY.match(key):
                try:
                    self.store.seen(key, version)
                    channel = self.store.channel_of(key)
                except sqlite3.Error:
                    pass
            return self._json(200, self.store.app(channel))
        m = re.match(r'^/apps/([^/]+)$', path)
        if m:
            return self._apps(urllib.parse.unquote(m.group(1)))
        m = re.match(r'^/retail/([^/]+)$', path)
        if m:
            return self._retail(urllib.parse.unquote(m.group(1)))
        if path.startswith('/apps') or path.startswith('/retail'):
            return self._json(404, {'error': 'not found'})     # never a directory listing
        auth = self._auth()
        if not auth:
            return
        key, name = auth
        if path in ('/', '/index.json'):
            return self._json(200, self.store.index(admin=self.store.is_admin(key)))
        if path == '/backup.sqlite':
            if not self.store.is_admin(key):
                return self._json(403, {'error': 'Backups are for admin invites.', 'code': 'admin'})
            try:
                copy = self.store.backup()
            except sqlite3.Error as exc:
                return self._json(500, {'error': 'backup: %s' % exc})
            try:
                size = copy.stat().st_size
                self.send_response(200)
                self.send_header('Content-Type', 'application/octet-stream')
                self.send_header('Content-Length', str(size))
                self.send_header('Content-Disposition', 'attachment; filename="forever-%s.sqlite3"' % time.strftime('%Y%m%d-%H%M%S'))
                self.send_header('Cache-Control', 'no-store')
                self.end_headers()
                with open(copy, 'rb') as f:
                    while True:
                        chunk = f.read(1024 * 1024)
                        if not chunk:
                            break
                        self.wfile.write(chunk)
            finally:
                try:
                    copy.unlink()
                except OSError:
                    pass
            return
        if path == '/discoveries.json':
            body, etag = self.store.discoveries(key)
            if etag and self.headers.get('If-None-Match') == etag:
                return self._not_modified(etag)
            return self._send(200, body, gz=True, etag=etag)
        m = re.match(r'^/feed/([^/]+)\.json$', path)
        if m:
            market = urllib.parse.unquote(m.group(1))
            if not MARKET.match(market):
                return self._json(404, {'error': 'unknown market'})
            schema = 2 if (q.get('schema') or [''])[0] == '2' else 1
            body, etag = self.store.feed(market, schema=schema)
            if etag and self.headers.get('If-None-Match') == etag:
                return self._not_modified(etag)
            return self._send(200, body, gz=True, etag=etag)
        self._json(404, {'error': 'not found'})

    def do_POST(self):
        route = self.path.split('?', 1)[0]
        if route not in ('/scans', '/discoveries', '/debug'):
            return self._json(404, {'error': 'not found'})
        auth = self._auth()
        if not auth:
            return
        key, name = auth
        length = int(self.headers.get('Content-Length') or 0)
        if length <= 0 or length > MAX_BODY:
            return self._json(413, {'error': 'body missing or too large'})
        raw = self.rfile.read(length)
        if self.headers.get('Content-Encoding') == 'gzip':
            try:
                with gzip.GzipFile(fileobj=io.BytesIO(raw)) as g:
                    raw = g.read(MAX_RAW + 1)
            except (OSError, EOFError):
                return self._json(400, {'error': 'bad gzip'})
        if len(raw) > MAX_RAW:
            return self._json(413, {'error': 'body too large: send fewer scans'})
        try:
            data = json.loads(raw.decode('utf-8'))
        except ValueError:
            return self._json(400, {'error': 'bad json'})
        if route == '/debug':
            return self._json(*self._debug(name, data))
        if route == '/discoveries':
            records = data.get('records') if isinstance(data, dict) else None
            if not isinstance(records, list) or not records or len(records) > MAX_DISCOVERIES:
                return self._json(400, {'error': 'send 1 to %d records' % MAX_DISCOVERIES})
            try:
                return self._json(200, self.store.put_discoveries(key, records))
            except sqlite3.Error as exc:
                return self._json(500, {'error': 'store: %s' % exc})
        if not isinstance(data, dict) or data.get('schema') not in UPLOAD_SCHEMAS:
            return self._json(400, {'error': 'schema must be one of %s' % ', '.join(map(str, UPLOAD_SCHEMAS))})
        scans = data.get('scans')
        if not isinstance(scans, list) or not scans or len(scans) > MAX_SCANS:
            return self._json(400, {'error': 'send 1 to %d scans' % MAX_SCANS})
        try:
            result = self.store.accept(key, scans, schema=int(data['schema']))
        except sqlite3.Error as exc:
            return self._json(500, {'error': 'store: %s' % exc})
        self._json(200, result)

    def _debug(self, name, data):
        """POST /debug: a player's debug reports from ArthasForever2 (the player, 11-16: "can her debug get sent
        as well"). Kept as files under <data>/debug/<player>/, the newest DEBUG_KEEP; nobody reads them
        back over the web: the coordinator reads them on the server (debug_report.py --from)."""
        reports = data.get('reports') if isinstance(data, dict) else None
        if not isinstance(reports, list) or not reports or len(reports) > MAX_DEBUG_N:
            return 400, {'error': 'send 1 to %d reports' % MAX_DEBUG_N}
        if self.debug_dir is None:
            return 503, {'error': 'debug reports are not kept here'}
        folder = Path(self.debug_dir) / (DEBUG_NAME.sub('_', str(name or ''))[:40] or 'unknown')
        folder.mkdir(parents=True, exist_ok=True)
        accepted, refused = [], []
        for r in reports:
            if not isinstance(r, dict):
                refused.append({'id': None, 'why': 'not a report'})
                continue
            rid = '%s|%s' % (r.get('char'), r.get('at'))
            blob = json.dumps(r, separators=(',', ':')).encode('utf-8')
            if len(blob) > MAX_DEBUG:
                refused.append({'id': rid, 'why': 'too large'})
                continue
            try:
                at = int(float(r.get('at') or time.time()))
            except (TypeError, ValueError):
                at = int(time.time())
            fname = '%d-%s.json.gz' % (at, DEBUG_NAME.sub('_', str(r.get('char') or ''))[:40] or 'char')
            with gzip.open(folder / fname, 'wb') as out:
                out.write(blob)
            accepted.append(rid)
        kept = sorted(folder.glob('*.json.gz'), key=lambda f: f.name, reverse=True)
        for old in kept[DEBUG_KEEP:]:
            try:
                old.unlink()
            except OSError:
                pass
        return 200, {'accepted': accepted, 'refused': refused}


def serve(data_dir, host, port, store_cls=Store, retail_feed=None, apps_dir=None, wanted_file=None):
    data_dir = Path(data_dir)
    data_dir.mkdir(parents=True, exist_ok=True)
    Handler.store = store_cls(data_dir / 'forever.sqlite3', wanted_file=wanted_file)
    Handler.retail_feed = retail_feed
    Handler.apps_dir = apps_dir
    Handler.debug_dir = data_dir / 'debug'
    httpd = ThreadingHTTPServer((host, port), Handler)
    httpd.daemon_threads = True
    return httpd


def _flags(argv, names):
    """Pull `--realm X` style flags out of a command line: (the rest, {name: value})."""
    rest, found, i = [], {}, 0
    while i < len(argv):
        arg = argv[i]
        if arg.startswith('--') and arg[2:].split('=', 1)[0] in names:
            name, eq, value = arg[2:].partition('=')
            if not eq:
                i += 1
                value = argv[i] if i < len(argv) else ''
            found[name] = value
        else:
            rest.append(arg)
        i += 1
    return rest, found


def admin(store, argv, apps_dir=None):
    """invite <name> [--realm <realm>] [--game market|forever|both] | code <name> | list | channel <name> <stable|dev> | admin <name|code> [on|off] | realm <name|code> <realm|none> | game <name|code> <market|forever|both> | revoke <name|code> | rebind <name|code> | grandfather <code> <name> | announce <app>[-dev] <file.json>"""
    argv, flags = _flags(argv, ('realm', 'game'))
    cmd = argv[0] if argv else ''
    try:
        if cmd == 'invite' and len(argv) >= 2:
            print(store.invite(' '.join(argv[1:]), realm=flags.get('realm'), games=flags.get('game') or 'forever'))
        elif cmd == 'grandfather' and len(argv) >= 3:
            store.invite_existing(argv[1], ' '.join(argv[2:]), realm=flags.get('realm'), games=flags.get('game'))
            print(argv[1])
        elif cmd == 'list':
            for i in store.invites():
                state = 'revoked' if i['revoked'] else ('bound to ' + (i['device_name'] or '?')) if i['bound_at'] else 'not used yet'
                last = time.strftime('%Y-%m-%d %H:%M', time.localtime(i['last'])) if i['last'] else 'never'
                denied = f", {i['denied']} refused from {i['denied_device']}" if i['denied'] else ''
                adm = ' admin' if i['admin'] else ''
                where = i['games'] + (f"@{i['realm']}" if i['realm'] else '')
                print(f"{i['name']:20} {i['key']}  [{i['channel'] or 'stable'}{adm}] {where}; {state}; last seen {last}, {i['requests']} requests{denied}")
        elif cmd == 'realm' and len(argv) >= 3:
            print(store.set_realm(' '.join(argv[1:-1]), argv[-1]) or 'no such invite')
        elif cmd == 'game' and len(argv) >= 3:
            print(store.set_games(' '.join(argv[1:-1]), argv[-1]) or 'no such invite')
        elif cmd == 'announce' and len(argv) == 3:
            name = argv[1] if argv[1].endswith('.json') else argv[1] + '.json'
            if not FILE.match(name) or name.startswith('.') or '..' in name:
                print('bad announcement name')
                return 2
            data = json.loads(Path(argv[2]).read_text(encoding='utf-8'))
            if not isinstance(data, dict) or not data.get('version'):
                print('not an announcement: no version')
                return 2
            target = Path(apps_dir or APPS_DIR) / name
            target.parent.mkdir(parents=True, exist_ok=True)
            tmp = target.with_suffix('.tmp')
            tmp.write_text(json.dumps(data, indent=1), encoding='utf-8')
            tmp.replace(target)
            print(target)
        elif cmd == 'channel' and len(argv) >= 3:
            print(store.set_channel(' '.join(argv[1:-1]), argv[-1]) or 'no such invite')
        elif cmd == 'admin' and len(argv) >= 2:
            on = True
            names = argv[1:]
            if names[-1] in ('on', 'off'):
                on = names[-1] == 'on'
                names = names[:-1]
            print(store.set_admin(' '.join(names), on) or 'no such invite')
        elif cmd == 'code' and len(argv) >= 2:
            name = ' '.join(argv[1:])
            live = [i for i in store.invites() if i['name'] == name and not i['revoked']]
            print(live[-1]['key'] if live else 'no such invite')
            return 0 if live else 1
        elif cmd in ('revoke', 'rebind') and len(argv) >= 2:
            key = (store.revoke if cmd == 'revoke' else store.rebind)(' '.join(argv[1:]))
            print(key or 'no such invite')
        else:
            print(admin.__doc__)
            return 2
    except (ValueError, OSError) as exc:
        print(exc)
        return 2
    return 0


def main(argv=None):
    ap = argparse.ArgumentParser(description='Arthas Forever scan server')
    ap.add_argument('--data', default='/var/lib/arthas/forever')
    ap.add_argument('--host', default='127.0.0.1')
    ap.add_argument('--port', type=int, default=8081)
    ap.add_argument('--retail-feed', default=RETAIL_FEED, help='the retail collector\'s published directory, served under /retail/')
    ap.add_argument('--apps-dir', default=APPS_DIR, help='announcements (<app>.json) and program downloads, served under /apps/')
    ap.add_argument('--wanted-realms', default=WANTED_FILE, help='written on every invite change; the collector reads it and writes realms.json beside it')
    ap.add_argument('--realm', help='with invite/grandfather: the realm the invite plays on')
    ap.add_argument('--game', choices=GAMES, help='with invite/grandfather: market, forever or both (default forever)')
    ap.add_argument('command', nargs='*')
    args = ap.parse_args(argv)
    if args.command:
        Path(args.data).mkdir(parents=True, exist_ok=True)
        extra = (['--realm', args.realm] if args.realm else []) + (['--game', args.game] if args.game else [])
        return admin(Store(Path(args.data) / 'forever.sqlite3', wanted_file=args.wanted_realms), args.command + extra, apps_dir=args.apps_dir)
    httpd = serve(args.data, args.host, args.port, retail_feed=args.retail_feed, apps_dir=args.apps_dir, wanted_file=args.wanted_realms)
    print(f'serving {args.data} on {args.host}:{args.port}; retail feed {args.retail_feed}, apps {args.apps_dir}, wanted realms {args.wanted_realms}', flush=True)
    try:
        httpd.serve_forever()
    except KeyboardInterrupt:
        pass
    return 0


if __name__ == '__main__':
    sys.exit(main())
