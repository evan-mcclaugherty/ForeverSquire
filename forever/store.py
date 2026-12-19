"""SQLite store for scans, ledger events, characters and vendors imported from the addon, plus the
per-scan price ladders that go up to the server and the merged feed that comes back.

Items are keyed by the item key, a string: "2589" for a plain item, "1234:-17" (id, colon, suffix
id) for gear whose item string carries a random suffix. Two rolls of one item are different goods
with different prices (contract section 1). Scan records come in two shapes: v1 rows start with a
bare item id, v2 rows with a key, and v2 carries `items` meta per key (lvl, ilvl, q, cls, sub, bind)
where the client had it cached. Both import; a bare id is the key of a suffix-less item.
"""
import hashlib
import json
import re
import sqlite3
import collections
import datetime
import statistics
import time

KEY = re.compile(r'^\d+(:-?\d+)?$')
RETENTION_DAYS = 14                        # raw listings (scan_rows) and the importedScans list look back this far
MAX_SCAN_ROWS = 500000                     # more rows than any house holds: the addon's scan loop gone wrong (0.11.26 kept 37 million)
META = ('lvl', 'ilvl', 'q', 'cls')         # the per-key meta carried on prices, uploads and the feed
# DATA-27 (12-04, after the auction house audit; AH-71): the realm Forever sells at the CAMWOW realm's house, one house,
# so a market keyed by the realm Forever is filed under the CAMWOW realm's (the addon's Game.HOUSE_REALM, the same map).
HOUSE_REALM = {'Forever': 'CAMWOW US2 Realm 3 PvE'}

SCHEMA = """
CREATE TABLE IF NOT EXISTS scans (id TEXT PRIMARY KEY, market TEXT, at INTEGER, by TEXT, n INTEGER, partial INTEGER, ms INTEGER, imported INTEGER, uploaded INTEGER DEFAULT 0, v INTEGER DEFAULT 1, build TEXT);
CREATE TABLE IF NOT EXISTS scan_rows (scan_id TEXT, item TEXT, count INTEGER, buyout INTEGER, min_bid INTEGER, bid INTEGER, time_left INTEGER, mine INTEGER);
CREATE INDEX IF NOT EXISTS scan_rows_item ON scan_rows (item, scan_id);
CREATE INDEX IF NOT EXISTS scan_rows_scan ON scan_rows (scan_id);
CREATE TABLE IF NOT EXISTS ledger (id TEXT PRIMARY KEY, install TEXT, seq INTEGER, t INTEGER, char TEXT, kind TEXT, item TEXT, qty INTEGER, copper INTEGER, who TEXT, own INTEGER, json TEXT);
CREATE INDEX IF NOT EXISTS ledger_time ON ledger (t);
CREATE TABLE IF NOT EXISTS chars (key TEXT PRIMARY KEY, name TEXT, realm TEXT, faction TEXT, region TEXT, level INTEGER, money INTEGER, seen INTEGER, json TEXT);
CREATE TABLE IF NOT EXISTS vendors (npc INTEGER PRIMARY KEY, name TEXT, zone TEXT, sub TEXT, map INTEGER, x REAL, y REAL, continent INTEGER, wx REAL, wy REAL, at INTEGER, json TEXT);
CREATE TABLE IF NOT EXISTS vendor_items (npc INTEGER, item INTEGER, price INTEGER, batch INTEGER, limited INTEGER, avail INTEGER, seen INTEGER, costs TEXT, PRIMARY KEY (npc, item));
CREATE TABLE IF NOT EXISTS trainers (npc INTEGER PRIMARY KEY, name TEXT, zone TEXT, map INTEGER, x REAL, y REAL, at INTEGER, json TEXT);
CREATE TABLE IF NOT EXISTS prices (market TEXT, item TEXT, at INTEGER, min_unit INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, p5 INTEGER, p20 INTEGER, vel INTEGER, lvl INTEGER, ilvl INTEGER, q INTEGER, cls INTEGER, PRIMARY KEY (market, item, at));
CREATE INDEX IF NOT EXISTS prices_market_at ON prices (market, at);
CREATE TABLE IF NOT EXISTS imports (path TEXT PRIMARY KEY, mtime REAL, at INTEGER, install TEXT, max_seq INTEGER);
CREATE TABLE IF NOT EXISTS feed (market TEXT, item TEXT, ref INTEGER, ref7 INTEGER, last INTEGER, p5 INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, scans INTEGER, contributors INTEGER, at INTEGER, history TEXT, vel INTEGER, low7 INTEGER, normal INTEGER, lastday INTEGER, trend INTEGER, p20 INTEGER, lvl INTEGER, ilvl INTEGER, q INTEGER, cls INTEGER, PRIMARY KEY (market, item));
CREATE TABLE IF NOT EXISTS feed_meta (market TEXT PRIMARY KEY, at INTEGER, newest INTEGER, scans INTEGER, contributors INTEGER, etag TEXT);
CREATE TABLE IF NOT EXISTS shared_mine (kind TEXT, ident TEXT, at INTEGER, hash TEXT, sent TEXT, data TEXT, PRIMARY KEY (kind, ident));
CREATE TABLE IF NOT EXISTS shared_feed (id INTEGER PRIMARY KEY, etag TEXT, body TEXT, at INTEGER);
CREATE TABLE IF NOT EXISTS sales (market TEXT, item TEXT, units INTEGER, unit INTEGER, at INTEGER, scan_a TEXT);
CREATE INDEX IF NOT EXISTS sales_item ON sales (market, at, item);
CREATE TABLE IF NOT EXISTS sales_pairs (a TEXT PRIMARY KEY, b TEXT, market TEXT, at INTEGER, gap INTEGER, sold INTEGER);
"""
MIGRATIONS = {
    'scans': {'uploaded': 'INTEGER DEFAULT 0', 'v': 'INTEGER DEFAULT 1', 'build': 'TEXT'},
    'prices': {'p5': 'INTEGER', 'p20': 'INTEGER', 'vel': 'INTEGER', 'lvl': 'INTEGER', 'ilvl': 'INTEGER', 'q': 'INTEGER', 'cls': 'INTEGER'},
    'feed': {'history': 'TEXT', 'vel': 'INTEGER', 'low7': 'INTEGER', 'normal': 'INTEGER', 'lastday': 'INTEGER', 'trend': 'INTEGER', 'p20': 'INTEGER',
             'lvl': 'INTEGER', 'ilvl': 'INTEGER', 'q': 'INTEGER', 'cls': 'INTEGER'},
    'feed_meta': {'etag': 'TEXT'},
}
# Tables whose item column was INTEGER before item keys: rebuilt as TEXT, integers re-keyed to strings.
REKEY = {
    'scan_rows': ('item_id', 'CREATE TABLE scan_rows (scan_id TEXT, item TEXT, count INTEGER, buyout INTEGER, min_bid INTEGER, bid INTEGER, time_left INTEGER, mine INTEGER)',
                  'INSERT INTO scan_rows SELECT scan_id, CAST(item_id AS TEXT), count, buyout, min_bid, bid, time_left, mine FROM {old}'),
    'prices': ('item', 'CREATE TABLE prices (market TEXT, item TEXT, at INTEGER, min_unit INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, p5 INTEGER, p20 INTEGER, vel INTEGER, lvl INTEGER, ilvl INTEGER, q INTEGER, cls INTEGER, PRIMARY KEY (market, item, at))',
               'INSERT INTO prices (market, item, at, min_unit, qty, listings, sellers, p5, p20, vel) SELECT market, CAST(item AS TEXT), at, min_unit, qty, listings, sellers, p5, p20, vel FROM {old}'),
    'feed': ('item', 'CREATE TABLE feed (market TEXT, item TEXT, ref INTEGER, ref7 INTEGER, last INTEGER, p5 INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, scans INTEGER, contributors INTEGER, at INTEGER, history TEXT, vel INTEGER, low7 INTEGER, normal INTEGER, lastday INTEGER, trend INTEGER, p20 INTEGER, lvl INTEGER, ilvl INTEGER, q INTEGER, cls INTEGER, PRIMARY KEY (market, item))',
             'INSERT INTO feed (market, item, ref, ref7, last, p5, qty, listings, sellers, scans, contributors, at, history, vel) SELECT market, CAST(item AS TEXT), ref, ref7, last, p5, qty, listings, sellers, scans, contributors, at, history, vel FROM {old}'),
    'ledger': ('item', 'CREATE TABLE ledger (id TEXT PRIMARY KEY, install TEXT, seq INTEGER, t INTEGER, char TEXT, kind TEXT, item TEXT, qty INTEGER, copper INTEGER, who TEXT, own INTEGER, json TEXT)',
               'INSERT INTO ledger SELECT id, install, seq, t, char, kind, CAST(item AS TEXT), qty, copper, who, own, json FROM {old}'),
}


def _columns(db, table):
    return {r[1]: (r[2] or '').upper() for r in db.execute(f'PRAGMA table_info({table})')}


def connect(path):
    # 11-19 (the app's passes failed "database is locked" for half an hour, the scans unread and the addon stuck on
    # "Reload 2 of 2"): a lock someone else holds a moment is waited out, not failed on
    db = sqlite3.connect(str(path), timeout=30)
    for table, (col, create, copy) in REKEY.items():   # before the schema: its indexes name the new column
        cols = _columns(db, table)
        if col in cols and (col == 'item_id' or cols[col] != 'TEXT'):
            old = f'{table}_v1'
            db.execute(f'ALTER TABLE {table} RENAME TO {old}')
            db.execute(create)
            db.execute(copy.format(old=old))
            db.execute(f'DROP TABLE {old}')
    db.executescript(SCHEMA)
    for table, cols in MIGRATIONS.items():
        have = _columns(db, table)
        for col, decl in cols.items():
            if col not in have:
                db.execute(f'ALTER TABLE {table} ADD COLUMN {col} {decl}')
    file_aliased_markets(db)
    db.commit()
    return db


def market_key(market):
    """The market a key is filed under (DATA-27): 'US:Forever:Alliance' -> 'US:CAMWOW US2 Realm 3 PvE:Alliance'."""
    if not isinstance(market, str):
        return market
    parts = market.split(':')
    if len(parts) == 3 and parts[1] in HOUSE_REALM:
        parts[1] = HOUSE_REALM[parts[1]]
        return ':'.join(parts)
    return market


def file_aliased_markets(db):
    """DATA-27: what the store holds under an aliased market (the realm Forever's 18 scans of 11-28..12-02) moves to its
    house's market, once (nothing is left under the old key after): the scans and their ladders (a ladder the house's own
    market already has at that second is kept, the other dropped); the feed the server sent for the old key is dropped.
    The confirmed sales of the merged market are read again from its scan pairs, in one order (infer_sales, a little
    each pass): two keys' pairs overlapping in time would count one sale twice. Returns the markets moved."""
    olds = {m for (m,) in db.execute('SELECT DISTINCT market FROM scans')} | {m for (m,) in db.execute('SELECT market FROM feed_meta')}
    olds = sorted(m for m in olds if market_key(m) != m)
    for old in olds:
        new = market_key(old)
        if db.execute('UPDATE scans SET market=? WHERE market=?', (new, old)).rowcount:
            db.execute('UPDATE OR IGNORE prices SET market=? WHERE market=?', (new, old))
            db.execute('DELETE FROM sales WHERE market IN (?,?)', (old, new))
            db.execute('DELETE FROM sales_pairs WHERE market IN (?,?)', (old, new))
        db.execute('DELETE FROM prices WHERE market=?', (old,))
        db.execute('DELETE FROM sales WHERE market=?', (old,))
        db.execute('DELETE FROM sales_pairs WHERE market=?', (old,))
        db.execute('DELETE FROM feed WHERE market=?', (old,))
        db.execute('DELETE FROM feed_meta WHERE market=?', (old,))
    return olds


def item_key(value):
    """The key as a string, or None when it is not one. Numbers and digit strings are plain keys;
    a ':0' suffix is the same as none."""
    if value is None or isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return str(int(value)) if value > 0 else None
    s = str(value).strip()
    if not KEY.match(s):
        return None
    if s.endswith(':0'):
        s = s[:-2]
    return s if s != '0' else None


def key_id(key):
    """The numeric item id inside a key."""
    return int(str(key).split(':', 1)[0])


def parse_row(text):
    """A scan row 'key,count,buyout,minBid,bidAmount,timeLeft,self' -> [key, ints...]; None when the key is bad."""
    parts = text.split(',')
    while len(parts) < 7:
        parts.append('0')
    key = item_key(parts[0].strip())
    if not key:
        return None
    return [key] + [int(float(p or 0)) for p in parts[1:7]]


def ladder(rows):
    """Per key: [cheapest unit, unit of the 5th unit, unit of the 20th unit, quantity, listings].
    The fifth-unit price is the one that matters: one unit at a silver cannot define a market."""
    units, qty, listings = {}, {}, {}
    for item, count, buyout, min_bid, bid, left, mine in rows:
        qty[item] = qty.get(item, 0) + count
        listings[item] = listings.get(item, 0) + 1
        if buyout > 0:
            units.setdefault(item, []).append((buyout / max(count, 1), count))
    out = {}
    for item in qty:
        mn = p5 = p20 = 0
        if item in units:
            lad = sorted(units[item])
            mn = lad[0][0]
            cum = 0
            for unit, count in lad:
                cum += count
                if not p5 and cum >= 5:
                    p5 = unit
                if not p20 and cum >= 20:
                    p20 = unit
                    break
            p5 = p5 or lad[-1][0]
            p20 = p20 or lad[-1][0]
        out[item] = [int(round(mn)), int(round(p5)), int(round(p20)), qty[item], listings[item]]
    return out


def _meta(items):
    """{key: {lvl, ilvl, q, cls}} from a v2 scan's items table; anything odd is dropped."""
    out = {}
    for k, m in (items or {}).items():
        key = item_key(k)
        if not key or not isinstance(m, dict):
            continue
        rec = {}
        for f in META:
            v = m.get(f)
            if isinstance(v, (int, float)) and not isinstance(v, bool):
                rec[f] = int(v)
        out[key] = rec
    return out


def import_saved(db, saved, path='', mtime=0.0, now=None):
    """Import one SavedVariables file's tables. Returns (scan ids imported, max ledger seq)."""
    now = int(now or time.time())
    data = saved.get('ArthasForeverDB') or {}
    scans = (saved.get('ArthasForeverScans') or {}).get('scans') or []
    install = data.get('install') or ''
    imported = []
    for scan in scans:
        sid = scan.get('id')
        if not sid:
            continue
        if db.execute('SELECT 1 FROM scans WHERE id=?', (sid,)).fetchone():
            imported.append(sid)
            continue
        raw = scan.get('rows') or []
        if len(raw) > MAX_SCAN_ROWS or int(scan.get('n') or 0) > MAX_SCAN_ROWS:
            continue   # a run-away scan: not a market, and 37 million rows once took the database to 23 GB
        rows = [r for r in (parse_row(r) for r in raw if isinstance(r, str)) if r]
        at = int(scan.get('at') or 0)
        market = market_key(scan.get('market'))                        # DATA-27
        db.execute('INSERT INTO scans (id, market, at, by, n, partial, ms, imported, uploaded, v, build) VALUES (?,?,?,?,?,?,?,?,0,?,?)',
                   (sid, market, at, str(scan.get('by') or '')[:64], len(rows), 1 if scan.get('partial') else 0, int(scan.get('ms') or 0), 1,
                    int(scan.get('v') or 1), str(scan.get('build') or '')[:32] or None))
        db.executemany('INSERT INTO scan_rows VALUES (?,?,?,?,?,?,?,?)', [[sid] + r for r in rows])
        sellers = {}
        for k, v in (scan.get('sellers') or {}).items():
            key = item_key(k)
            if key:
                sellers[key] = int(v or 0)
        summarize_scan(db, sid, market, at, rows, sellers, _meta(scan.get('items')))
        record_velocity(db, sid, market, at, rows, bool(scan.get('partial')))
        imported.append(sid)
    max_seq = 0
    for e in (data.get('ledger') or {}).get('events') or []:
        seq = int(e.get('seq') or 0)
        max_seq = max(max_seq, seq)
        eid = f'{install}:{seq}'
        if db.execute('SELECT 1 FROM ledger WHERE id=?', (eid,)).fetchone():
            continue
        db.execute('INSERT INTO ledger VALUES (?,?,?,?,?,?,?,?,?,?,?,?)', (
            eid, install, seq, int(e.get('t') or 0), e.get('char'), e.get('kind'), item_key(e.get('key') or e.get('item')),
            e.get('qty'), e.get('copper'), e.get('who'), 1 if e.get('own') else 0, json.dumps(e, sort_keys=True)))
    for key, c in (data.get('chars') or {}).items():
        db.execute('INSERT OR REPLACE INTO chars VALUES (?,?,?,?,?,?,?,?,?)', (
            key, c.get('name'), c.get('realm'), c.get('faction'), c.get('region'), c.get('level'), c.get('money'), c.get('lastSeen'), json.dumps(c, sort_keys=True)))
    for npc, v in (data.get('vendors') or {}).items():
        db.execute('INSERT OR REPLACE INTO vendors VALUES (?,?,?,?,?,?,?,?,?,?,?,?)', (
            int(npc), v.get('name'), v.get('zone'), v.get('sub'), v.get('map'), v.get('x'), v.get('y'), v.get('continent'), v.get('wx'), v.get('wy'), v.get('at'), json.dumps(v, sort_keys=True)))
        for item, it in (v.get('items') or {}).items():
            db.execute('INSERT OR REPLACE INTO vendor_items VALUES (?,?,?,?,?,?,?,?)', (
                int(npc), key_id(item), it.get('price'), it.get('batch'), 1 if it.get('limited') else 0, it.get('avail'), it.get('seen'), json.dumps(it.get('costs')) if it.get('costs') else None))
    for npc, t in (data.get('trainers') or {}).items():
        db.execute('INSERT OR REPLACE INTO trainers VALUES (?,?,?,?,?,?,?,?)', (
            int(npc), t.get('name'), t.get('zone'), t.get('map'), t.get('x'), t.get('y'), t.get('at'), json.dumps(t, sort_keys=True)))
    if path:
        db.execute('INSERT OR REPLACE INTO imports VALUES (?,?,?,?,?)', (str(path), float(mtime), now, install, max_seq))
    prune(db, now)
    db.commit()
    return imported, max_seq


def summarize_scan(db, sid, market, at, rows, sellers=None, meta=None):
    sellers, meta = sellers or {}, meta or {}
    db.executemany('INSERT OR REPLACE INTO prices (market, item, at, min_unit, qty, listings, sellers, p5, p20, lvl, ilvl, q, cls) VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',
                   [(market, item, at, l[0], l[3], l[4], sellers.get(item), l[1], l[2]) + tuple(meta.get(item, {}).get(f) for f in META)
                    for item, l in ladder(rows).items()])


def prune(db, now=None):
    """Raw listings older than the retention are dropped on every pass; ladders and scans stay (small)."""
    now = int(now or time.time())
    cutoff = now - RETENTION_DAYS * 86400
    db.execute('DELETE FROM scan_rows WHERE scan_id IN (SELECT id FROM scans WHERE at<?)', (cutoff,))


def recent_scan_ids(db, now=None):
    """The scan ids the addon may drop: everything imported in the last RETENTION_DAYS."""
    now = int(now or time.time())
    return [r[0] for r in db.execute('SELECT id FROM scans WHERE at>=? ORDER BY at', (now - RETENTION_DAYS * 86400,))]


# Sales speed ------------------------------------------------------------------------------------
VEL_MIN_GAP, VEL_MAX_GAP = 0.25, 24.0     # hours between two scans for the comparison to mean anything
VEL_SCALE = 100                            # velocities travel as units per hour x 100, as integers


def disappeared(prev_rows, rows):
    """Units per item that were listed in the earlier scan and are gone in the later one, with
    relists explained away: each listing that appeared can account for one that vanished, and a
    listing in its last time band (about to expire) is not counted as a sale. Rows carry no auction
    id, so a listing is its (item, count, buyout, minBid); identical copies are a multiset. An item
    missing from the later scan altogether has sold out: every listing of it counts."""
    def keyed(rs):
        out = {}
        for item, count, buyout, min_bid, bid, left, mine in rs:
            out.setdefault((item, count, buyout, min_bid), []).append(left)
        return out
    before, after = keyed(prev_rows), keyed(rows)
    gone, appeared = {}, {}
    for key, lefts in before.items():
        n_after = len(after.get(key, []))
        extra = len(lefts) - n_after
        if extra > 0:
            # The copies most likely to have expired are the ones with the least time left.
            lefts = sorted(lefts)
            for left in lefts[:extra]:
                if left > 1:
                    gone.setdefault(key[0], []).append(key[1])
    for key, lefts in after.items():
        n_before = len(before.get(key, []))
        if len(lefts) > n_before:
            appeared[key[0]] = appeared.get(key[0], 0) + (len(lefts) - n_before)
    units = {}
    for item, counts in gone.items():
        counts.sort()
        relists = min(appeared.get(item, 0), len(counts))
        n = sum(counts[relists:])              # the smallest vanished listings are the ones a relist explains
        if n > 0:
            units[item] = n
    return units


def record_velocity(db, sid, market, at, rows, partial=False):
    """Store units per hour per item for this scan against the previous full scan of the market.

    The sold-out bug: an item listed in the previous scan and absent now has no price row in this
    scan, so the first version's UPDATE had nothing to write its speed to and the sale was lost,
    which was exactly the item that sold fastest. Now such an item gets a row of its own (nothing
    listed, speed set) so its whole previous quantity counts when the gap qualifies."""
    if partial:
        return 0
    prev = db.execute('SELECT id, at FROM scans WHERE market=? AND at<? AND partial=0 AND id<>? ORDER BY at DESC LIMIT 1', (market, at, sid)).fetchone()
    if not prev:
        return 0
    gap = (at - prev[1]) / 3600
    if gap < VEL_MIN_GAP or gap > VEL_MAX_GAP:
        return 0
    prev_rows = [list(r) for r in db.execute('SELECT item, count, buyout, min_bid, bid, time_left, mine FROM scan_rows WHERE scan_id=?', (prev[0],))]
    units = disappeared(prev_rows, rows)
    items = {item for item, *_ in prev_rows}
    now_items = {item for item, *_ in rows}
    db.executemany('INSERT OR IGNORE INTO prices (market, item, at, min_unit, qty, listings, sellers, p5, p20) VALUES (?,?,?,0,0,0,0,0,0)',
                   [(market, item, at) for item in items - now_items])
    db.executemany('UPDATE prices SET vel=? WHERE market=? AND item=? AND at=?',
                   [(int(round(units.get(item, 0) / gap * VEL_SCALE)), market, item, at) for item in items])
    db.commit()
    return len(items)


def latest_prices(db, market, hours=48):
    """Reference per item from this machine's own scans: the median fifth-unit price over the window.
    Sold-out rows (nothing listed) carry only the speed; the price fields come from the newest row
    with a price, the quantity from the newest row of all."""
    cutoff = db.execute('SELECT MAX(at) FROM scans WHERE market=?', (market,)).fetchone()[0]
    if cutoff is None:
        return {}
    since = cutoff - hours * 3600
    rows = db.execute('SELECT item, min_unit, qty, at, p5, sellers, vel, p20, listings, lvl, ilvl, q, cls FROM prices WHERE market=? AND at>=? ORDER BY at', (market, since)).fetchall()
    per_item, vels, newest = {}, {}, {}
    for item, unit, qty, at, p5, sellers, vel, p20, listings, lvl, ilvl, q, cls in rows:
        if vel is not None:
            vels.setdefault(item, []).append(vel)
        newest[item] = (at, qty or 0, listings or 0)
        if unit and unit > 0:
            per_item.setdefault(item, []).append((unit, qty, at, p5 or unit, sellers or 0, p20 or p5 or unit, listings or 0, (lvl, ilvl, q, cls)))
    out = {}
    for item, obs in per_item.items():
        last = obs[-1]
        at, qty, listings = newest[item]
        rec = {'ref': int(statistics.median(o[3] for o in obs)), 'last': last[0], 'qty': qty, 'listings': listings, 'scans': len(obs), 'at': at,
               'p5': last[3], 'p20': last[5], 'sellers': last[4], 'c': 1, 'src': 'local', 'v': int(round(statistics.mean(vels[item]))) if vels.get(item) else None}
        meta = next((o[7] for o in reversed(obs) if any(x is not None for x in o[7])), None)
        if meta:
            rec.update({f: v for f, v in zip(META, meta) if v is not None})
        out[item] = rec
    return out


# Uploads ------------------------------------------------------------------------------------------
def pending_uploads(db, limit=50):
    """Scans not yet sent, as the server's upload shape (schema 2): per key
    [min, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls], never raw rows, never who scanned."""
    out = []
    for sid, market, at, n, partial in db.execute('SELECT id, market, at, n, partial FROM scans WHERE uploaded=0 ORDER BY at LIMIT ?', (limit,)):
        items = {}
        for item, mn, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls in db.execute(
                'SELECT item, min_unit, p5, p20, qty, listings, sellers, vel, lvl, ilvl, q, cls FROM prices WHERE market=? AND at=?', (market, at)):
            items[item] = [mn or 0, p5 or 0, p20 or 0, qty or 0, listings or 0, sellers or 0, -1 if vel is None else vel, lvl, ilvl, q, cls]
        out.append({'id': sid, 'market': market, 'at': at, 'n': n, 'partial': bool(partial), 'items': items})
    return out


def mark_uploaded(db, ids):
    db.executemany('UPDATE scans SET uploaded=1 WHERE id=?', [(i,) for i in ids])
    db.commit()


# The feed -----------------------------------------------------------------------------------------
FEED_COLS = ('ref', 'ref7', 'last', 'p5', 'qty', 'listings', 'sellers', 'scans', 'contributors', 'at', 'history', 'vel',
             'low7', 'normal', 'lastday', 'trend', 'p20', 'lvl', 'ilvl', 'q', 'cls')


# Discoveries shared between players (sync.discoveries): what this PC's players recorded, sent when it
# changes, and what the others recorded, as the server last gave it.
VOLATILE = ('at', 'seen', 'shared')


def _stable(v):
    if isinstance(v, dict):
        return {str(k): _stable(x) for k, x in v.items() if k not in VOLATILE}
    if isinstance(v, list):
        return [_stable(x) for x in v]
    return v


def discovery_hash(data):
    """What a record says, its times aside: a visit that only refreshes them sends nothing."""
    return hashlib.sha1(json.dumps(_stable(data), sort_keys=True, separators=(',', ':')).encode('utf-8')).hexdigest()


def save_mine(db, records):
    n = 0
    for r in records:
        h = discovery_hash(r['data'])
        row = db.execute('SELECT hash FROM shared_mine WHERE kind=? AND ident=?', (r['kind'], r['ident'])).fetchone()
        if row and row[0] == h:
            continue
        db.execute('INSERT OR REPLACE INTO shared_mine (kind, ident, at, hash, sent, data) VALUES (?,?,?,?,(SELECT sent FROM shared_mine WHERE kind=? AND ident=?),?)',
                   (r['kind'], r['ident'], int(r.get('at') or 0), h, r['kind'], r['ident'], json.dumps(r['data'], separators=(',', ':'))))
        n += 1
    return n


def unsent_mine(db, limit=200):
    return db.execute('SELECT kind, ident, at, hash, data FROM shared_mine WHERE sent IS NULL OR sent<>hash LIMIT ?', (limit,)).fetchall()


def mark_sent(db, rows):
    db.executemany('UPDATE shared_mine SET sent=? WHERE kind=? AND ident=?', [(h, k, i) for k, i, h in rows])
    db.commit()


def shared_etag(db):
    row = db.execute('SELECT etag FROM shared_feed WHERE id=1').fetchone()
    return row[0] if row else None


def save_shared(db, etag, records):
    db.execute('INSERT OR REPLACE INTO shared_feed (id, etag, body, at) VALUES (1,?,?,?)', (etag, json.dumps(records, separators=(',', ':')), int(time.time())))
    db.commit()


def shared_records(db):
    row = db.execute('SELECT body FROM shared_feed WHERE id=1').fetchone()
    try:
        return json.loads(row[0]) if row and row[0] else []
    except ValueError:
        return []


def save_feed(db, data, etag=None):
    market = market_key(data['market'])                                 # DATA-27
    db.execute('DELETE FROM feed WHERE market=?', (market,))
    rows = []
    for item, r in (data.get('items') or {}).items():
        key = item_key(item)
        if not key:
            continue
        rows.append((market, key, r.get('ref'), r.get('ref7'), r.get('last'), r.get('p5'), r.get('qty'), r.get('listings'), r.get('sellers'),
                     r.get('scans'), r.get('contributors'), r.get('at'), history_text(r.get('h')), r.get('v'),
                     r.get('low7'), r.get('normal'), r.get('lastday'), r.get('trend'), r.get('p20'), r.get('lvl'), r.get('ilvl'), r.get('q'), r.get('cls')))
    db.executemany('INSERT INTO feed (market, item, ' + ', '.join(FEED_COLS) + ') VALUES (' + ','.join('?' * (len(FEED_COLS) + 2)) + ')', rows)
    db.execute('INSERT OR REPLACE INTO feed_meta VALUES (?,?,?,?,?,?)', (market, data.get('at'), data.get('newest'), data.get('scans'), data.get('contributors'), etag))
    db.commit()


def feed_etag(db, market):
    row = db.execute('SELECT etag FROM feed_meta WHERE market=?', (market,)).fetchone()
    return row[0] if row else None


def feed_meta(db, market):
    row = db.execute('SELECT at, newest, scans, contributors FROM feed_meta WHERE market=?', (market,)).fetchone()
    return {'at': row[0], 'newest': row[1], 'scans': row[2], 'contributors': row[3]} if row else {}


def history_text(h):
    """The feed's daily points as one short string the addon parses: 'daysAgo:price:qty[:low];...'.
    The lower quartile comes fourth so the three-field parser of older addons still reads it."""
    if not h:
        return None
    try:
        out = []
        for point in h:
            if len(point) >= 4:
                d, p, low, q = point[:4]
                out.append(f'{int(d)}:{int(p)}:{int(q)}:{int(low)}')
            else:
                d, p, q = point[:3]
                out.append(f'{int(d)}:{int(p)}:{int(q)}')
        return ';'.join(out)
    except (TypeError, ValueError):
        return None


def history_points(text):
    """The inverse: [(daysAgo, price, qty, low or None), ...] from the stored string."""
    out = []
    for part in (text or '').split(';'):
        bits = part.split(':')
        if len(bits) < 3:
            continue
        try:
            out.append((int(bits[0]), int(bits[1]), int(bits[2]), int(bits[3]) if len(bits) > 3 else None))
        except ValueError:
            continue
    return out


def feed_prices(db, market):
    out = {}
    for row in db.execute('SELECT item, ' + ', '.join(FEED_COLS) + ' FROM feed WHERE market=?', (market,)):
        item, r = row[0], dict(zip(FEED_COLS, row[1:]))
        if r['ref']:
            rec = {'ref': r['ref'], 'ref7': r['ref7'], 'last': r['last'] or 0, 'qty': r['qty'] or 0, 'listings': r['listings'] or 0, 'scans': r['scans'] or 0,
                   'at': r['at'] or 0, 'p5': r['p5'] or 0, 'p20': r['p20'], 'sellers': r['sellers'] or 0, 'c': r['contributors'] or 0, 'src': 'feed',
                   'h': r['history'], 'v': r['vel'], 'low7': r['low7'], 'normal': r['normal'], 'lastday': r['lastday'], 'trend': r['trend']}
            for f in META:
                if r[f] is not None:
                    rec[f] = r[f]
            out[item] = rec
    return out


def feed_markets(db):
    return [r[0] for r in db.execute('SELECT market FROM feed_meta')]


def merged_prices(db, market):
    """What the addon gets: the feed where it is at least as fresh as our own scan, ours otherwise.
    A feed built from one contributor is still the feed, labelled by c=1 so the addon can call it thin.
    Each record carries the sales our own scans confirmed (sales_summary)."""
    local = latest_prices(db, market)
    feed = feed_prices(db, market)
    out = dict(local)
    for item, f in feed.items():
        l = local.get(item)
        if l is None or f['at'] >= l['at'] or (f.get('c') or 0) >= 2:
            out[item] = f
    for item, s in sales_summary(db, market).items():
        if item in out:
            out[item] = dict(out[item], **s)
    return out

# Confirmed sales (11-19, the player: "that should be collected from our own data with a higher value of probability") ----------
# Two full scans close together: an auction in the first and gone from the second sold when it could not have expired
# (time left 4: over 12 h; 3: over 2 h, only for gaps under 2 h), was not cancelled and relisted cheaper (a new auction of
# the same count at a lower unit price), and was not dearer than one of its kind that stayed (buyers take the cheapest
# first). A smaller stack left at the same unit price means only the difference sold. Each pair is read once
# (sales_pairs), newest first, a little each sync pass; the feed carries the last 7 days per item (sales_summary).
SALES_MIN_GAP, SALES_MAX_GAP = 0.25 * 3600, 3.2 * 3600
SALES_FULL = 10000           # rows in a full scan of the house (a visit's checks are far fewer)
SALES_DAYS = 7
SALES_BUDGET = 2.0           # seconds of a sync pass spent reading scan pairs


def _sale_rows(db, sid):
    by = {}
    for item, count, buyout, left in db.execute('SELECT item, count, buyout, time_left FROM scan_rows WHERE scan_id=?', (sid,)):
        if buyout and buyout > 0 and count and count > 0:
            by.setdefault(item, []).append((count, buyout, left or 0))
    return by


def sold_between(before, after, gap):
    """The sales between two scans' rows ({item: [(count, buyout, time_left)]}): [(item, units, unit price)]."""
    out = []
    for item, aa in before.items():
        bb = after.get(item, [])
        ca = collections.Counter((c, b) for c, b, _ in aa)
        cb = collections.Counter((c, b) for c, b, _ in bb)
        dropped = ca - cb
        if not dropped:
            continue
        lefts = {}
        for c, b, left in aa:
            lefts.setdefault((c, b), []).append(left)
        new = []
        for (c, b), k in (cb - ca).items():
            new += [[c, b]] * k
        stayed = ca & cb
        cheapest_stayed = min((b / c for (c, b) in stayed), default=None)
        for (c, b), k in dropped.items():
            ls = sorted(lefts[(c, b)], reverse=True)
            for i in range(k):
                left = ls[i] if i < len(ls) else 1
                if not (left == 4 or (left == 3 and gap <= 2 * 3600)):
                    continue                                   # it may have expired
                unit = b / c
                relist = next((x for x in new if x[0] == c and x[1] / x[0] < unit), None)
                if relist:
                    new.remove(relist)
                    continue                                   # cancelled and relisted cheaper
                units = c
                part = next((x for x in new if x[0] < c and abs(x[1] / x[0] - unit) < 1), None)
                if part:
                    new.remove(part)
                    units = c - part[0]                        # part of the stack bought
                if cheapest_stayed is not None and unit > cheapest_stayed * 1.001:
                    continue                                   # dearer than one that stayed: most likely cancelled
                out.append((item, units, unit))
    return out


def infer_sales(db, budget=SALES_BUDGET):
    """Read the scan pairs not read yet, newest first, for at most `budget` seconds. Returns how many were read."""
    t0 = time.time()
    done = {r[0] for r in db.execute('SELECT a FROM sales_pairs')}
    scans = db.execute('SELECT id, market, at FROM scans WHERE partial=0 AND n>=? ORDER BY market, at', (SALES_FULL,)).fetchall()
    pending = [(a, b) for a, b in zip(scans, scans[1:]) if a[1] == b[1] and a[0] not in done]
    pending.sort(key=lambda p: -p[0][2])
    n = 0
    for (ida, market, ata), (idb, _, atb) in pending:
        gap = atb - ata
        sold = None
        if SALES_MIN_GAP <= gap <= SALES_MAX_GAP:
            before, after = _sale_rows(db, ida), _sale_rows(db, idb)
            if before and after:
                found = sold_between(before, after, gap)
                db.executemany('INSERT INTO sales (market, item, units, unit, at, scan_a) VALUES (?,?,?,?,?,?)',
                               [(market, item, units, int(round(unit)), ata, ida) for item, units, unit in found])
                sold = len(found)
            else:
                sold = -1                                      # its rows are gone (RETENTION_DAYS)
        db.execute('INSERT OR REPLACE INTO sales_pairs (a, b, market, at, gap, sold) VALUES (?,?,?,?,?,?)', (ida, idb, market, ata, gap, sold))
        n += 1
        if time.time() - t0 >= budget:
            break
    if n:
        db.commit()
    return n


def local_day(at):
    """DATA-26 (12-04, after the auction house audit): a sale's day is his PC's own calendar day. The UTC day turns at 5 pm
    on Mountain time, inside his evening's play, so one evening counted as two of AH-59c's 3 days."""
    return datetime.date.fromtimestamp(int(at))


def sales_summary(db, market, days=SALES_DAYS):
    """Per item over the last `days`: sales7 (sales seen), sold7 (units), soldP (the units' median price), soldDays (the
    days with a sale: a few sightings on one day may be cancels) and soldDay (units a day x 100, over the hours the scan
    pairs covered)."""
    newest = db.execute('SELECT MAX(at) FROM scans WHERE market=?', (market,)).fetchone()[0]
    if newest is None:
        return {}
    since = newest - days * 86400
    covered = db.execute('SELECT COALESCE(SUM(gap), 0) FROM sales_pairs WHERE market=? AND at>=? AND sold>=0', (market, since)).fetchone()[0]
    per, days = {}, {}
    for item, units, unit, at in db.execute('SELECT item, units, unit, at FROM sales WHERE market=? AND at>=?', (market, since)):
        per.setdefault(item, []).append((unit, units))
        days.setdefault(item, set()).add(local_day(at))                # DATA-26
    out = {}
    for item, xs in per.items():
        total = sum(u for _, u in xs)
        xs.sort()
        acc, med = 0, xs[-1][0]
        for unit, u in xs:
            acc += u
            if acc * 2 >= total:
                med = unit
                break
        rec = {'sales7': len(xs), 'sold7': total, 'soldP': int(med), 'soldDays': len(days[item])}
        if covered > 0:
            rec['soldDay'] = int(round(total / covered * 86400 * 100))
        out[item] = rec
    return out



# ForeverSquire's own records (DATA-29) ----------------------------------------------------------------
SQUIRE = 'ForeverSquire'
SALE_TWIN = 120              # seconds: a sale booked again this soon after, its gold already taken (net 0), is the same sale
FACTION = {'A': 'Alliance', 'H': 'Horde'}


def _int(v):
    return int(v) if isinstance(v, (int, float)) and not isinstance(v, bool) else None


def _numbered(entries, key):
    """(key, n) per entry, n its place among the alike ones before it in the log (1, 2, ...): two alike in one second are
    two (two invoices of one read, two mails' gold taken in one second), and a log trimmed from its front keeps the
    numbers of those left, so nothing is taken twice."""
    seen = collections.Counter()
    for e in entries:
        k = key(e)
        seen[k] += 1
        yield e, k, seen[k]


def import_squire(db, recs):
    """DATA-29 (12-04, after the auction house audit): ForeverSquire's records (sync.squire_records) into the ledger and
    the characters, a little at a time (its logs are capped: what was taken stays). A house sale is kind 'ah_sale' (copper
    the gross; the cut, deposit and net in its json), kept once by char|at|name|count|gross|net and its place among alike
    ones; the same sale booked again within SALE_TWIN seconds with its gold already taken (net 0: the addon re-books an
    invoice once its gold is out, 53 of his 155 to 12-04) is not a sale. A gold change is kind 'gold' (copper the change;
    src and p, his played seconds, in its json), kept once by char|t|d|p and its place. A character's row is replaced
    by its newest read: level, money (kept when the read has none), what its bags and bank held. Returns (sales added,
    gold changes added, characters)."""
    sales = gold = 0
    entries = [e for e in recs.get('sales') or [] if e.get('char') and _int(e.get('at'))]
    for e, (char, at, name, count, gross, net), n in _numbered(entries, lambda e: (
            e['char'], _int(e['at']), e.get('name'), _int(e.get('count')) or 0, _int(e.get('gross')) or 0, _int(e.get('net')) or 0)):
        eid = f'fs:sale:{char}|{at}|{name}|{count}|{gross}|{net}|{n}'
        if db.execute('SELECT 1 FROM ledger WHERE id=?', (eid,)).fetchone():
            continue
        if not net:
            twins = db.execute("SELECT json FROM ledger WHERE kind='ah_sale' AND char=? AND qty=? AND copper=? AND t BETWEEN ? AND ?",
                               (char, count, gross, at - SALE_TWIN, at + SALE_TWIN)).fetchall()
            if any(x.get('name') == name and (_int(x.get('net')) or 0) > 0 for x in (json.loads(js or '{}') for (js,) in twins)):
                continue
        db.execute('INSERT INTO ledger VALUES (?,?,?,?,?,?,?,?,?,?,?,?)',
                   (eid, SQUIRE, 0, at, char, 'ah_sale', None, count, gross, e.get('sender'), 0, json.dumps(e, sort_keys=True)))
        sales += 1
    for char, log in (recs.get('gold') or {}).items():
        entries = [e for e in log if _int(e.get('t')) and _int(e.get('d'))]
        rows = [(f'fs:gold:{char}|{t}|{d}|{p}|{n}', SQUIRE, 0, t, char, 'gold', None, None, d, None, 0, json.dumps(e, sort_keys=True))
                for e, (t, d, p), n in _numbered(entries, lambda e: (_int(e['t']), _int(e['d']), _int(e.get('p'))))]
        before = db.total_changes
        db.executemany('INSERT OR IGNORE INTO ledger VALUES (?,?,?,?,?,?,?,?,?,?,?,?)', rows)
        gold += db.total_changes - before
    chars = recs.get('chars') or {}
    for key, c in chars.items():
        rec = dict(c, src=SQUIRE)
        db.execute('INSERT OR REPLACE INTO chars VALUES (?,?,?,?,?,?,COALESCE(?, (SELECT money FROM chars WHERE key=?)),?,?)',
                   (key, c.get('name'), c.get('realm'), FACTION.get(c.get('side')), None, _int(c.get('level')), _int(c.get('money')), key,
                    _int(c.get('at')), json.dumps(rec, sort_keys=True)))
    db.commit()
    return sales, gold, len(chars)


# What the characters hold --------------------------------------------------------------------------
def _char_rows(db):
    """(money, record) per character: ForeverSquire's (DATA-29) once it has any, the old addon's frozen rows only before."""
    rows = []
    for money, js in db.execute('SELECT money, json FROM chars'):
        try:
            c = json.loads(js) if js else {}
        except ValueError:
            c = {}
        rows.append((money, c if isinstance(c, dict) else {}))
    mine = [r for r in rows if r[1].get('src') == SQUIRE]
    return mine or rows


def holdings(db):
    """Units held per key across every character: bags, bank and live auctions from the last
    snapshot the addon saved. Used to keep the desktop from recommending what is already held."""
    out = {}

    def add(key, q):
        key = item_key(key)
        if key:
            out[key] = out.get(key, 0) + int(q or 0)

    for _, c in _char_rows(db):
        for place in ('bags', 'bank'):
            rows = c.get(place) or {}
            if isinstance(rows, dict):
                for k, v in rows.items():
                    if isinstance(v, dict):
                        add(v.get('key') or k, v.get('q'))
                    else:
                        add(k, v)
            elif isinstance(rows, list):
                for v in rows:
                    if isinstance(v, dict):
                        add(v.get('key') or v.get('item'), v.get('q'))
        auctions = c.get('auctions') or []
        for a in (auctions.values() if isinstance(auctions, dict) else auctions):
            if isinstance(a, dict):
                add(a.get('key') or a.get('item'), a.get('q'))
    return out


def liquid_gold(db):
    """Copper across every character the addon has seen; None when it has seen none."""
    rows = _char_rows(db)
    return sum(int(m or 0) for m, _ in rows) if rows else None
