"""The scan server, run in-process: invites, device binding and admin, rate limits, uploads in
schema 1 and 2, dedupe (same contributor, identical snapshots), quarantine on min and p5, one vote
per contributor per window, the daily table and history, ETags, backups, the version announcement,
and the sync agent end to end."""
import gzip
import io
import json
import os
import sys
import tempfile
import threading
import time
import unittest
import urllib.request
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from forever import server, store, sync, savedvars  # noqa: E402

NOW = int(time.time())
OWNER = 'abcdefabcdefabcdefabcdef'
HONEST2 = 'bbbbbbbbbbbbbbbbbbbbbbbb'
LIAR = 'cccccccccccccccccccccccc'
MARKET = 'US:Normal:Alliance'
FEED = '/feed/US%3ANormal%3AAlliance.json'


def scan(sid, market, at, items):
    return {'id': sid, 'market': market, 'at': at, 'n': len(items), 'partial': False, 'items': {str(k): v for k, v in items.items()}}


def hdrs(key, device='dev-owner', name='OWNER-PC'):
    h = {'X-Arthas-Key': key, 'X-Arthas-Device-Name': name}
    if device:
        h['X-Arthas-Device'] = device
    return h


def get(url, headers=None):
    req = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(req) as r:
            body = r.read()
            if r.headers.get('Content-Encoding') == 'gzip':
                body = gzip.decompress(body)
            return r.status, json.loads(body)
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


def get_raw(url, headers=None):
    req = urllib.request.Request(url, headers=headers or {})
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read()


def post(url, payload, headers=None, raw=None):
    h = {'Content-Type': 'application/json'}
    h.update(headers or {})
    req = urllib.request.Request(url, data=raw if raw is not None else json.dumps(payload).encode(), headers=h, method='POST')
    try:
        with urllib.request.urlopen(req) as r:
            return r.status, json.loads(r.read())
    except urllib.error.HTTPError as e:
        return e.code, json.loads(e.read())


class _Fixture(unittest.TestCase):
    """One in-process server per class; a fresh store with three invites per test."""

    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        server.Handler.quiet = True
        cls.httpd = server.serve(cls.tmp.name, '127.0.0.1', 0)
        cls.base = 'http://127.0.0.1:%d' % cls.httpd.server_address[1]
        cls.thread = threading.Thread(target=cls.httpd.serve_forever, daemon=True)
        cls.thread.start()

    @classmethod
    def tearDownClass(cls):
        cls.httpd.shutdown()
        cls.httpd.server_close()
        cls.tmp.cleanup()

    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        # The sync agent saves its config under LOCALAPPDATA; never the real one from a test.
        self.old_home = os.environ.get('LOCALAPPDATA')
        os.environ['LOCALAPPDATA'] = self.dir.name
        st = server.Store(Path(self.dir.name) / 'f.sqlite3')
        st.invite_existing(OWNER, 'Owner')
        st.invite_existing(HONEST2, 'Partner')
        st.invite_existing(LIAR, 'Liar')
        server.Handler.store = st
        self.store = st

    def tearDown(self):
        if self.old_home is None:
            os.environ.pop('LOCALAPPDATA', None)
        else:
            os.environ['LOCALAPPDATA'] = self.old_home
        self.dir.cleanup()

    def upload(self, key, scans, device='dev-owner', name='OWNER-PC', schema=2):
        self.store.rate.clear()    # the budget has its own test; the others send more than a pass's worth
        return post(self.base + '/scans', {'schema': schema, 'contributor': key, 'scans': scans}, hdrs(key, device, name))

    def feed(self, key=OWNER, schema=2, device='dev-owner'):
        self.store.rate.clear()
        return get(self.base + FEED + ('?schema=2' if schema == 2 else ''), hdrs(key, device))[1]


class ServerTests(_Fixture):
    def test_invites_bind_to_the_first_computer_and_need_a_fingerprint(self):
        code, r = get(self.base + '/index.json')
        self.assertEqual((code, r['code']), (403, 'invite'))
        code, r = get(self.base + '/index.json', hdrs('not-an-invite-000000000'))
        self.assertEqual((code, r['code']), (403, 'invite'))
        code, r = get(self.base + '/index.json', hdrs(OWNER, device=None))
        self.assertEqual((code, r['code']), (403, 'device'))          # no fingerprint: nothing to bind, refused
        code, r = get(self.base + '/index.json', hdrs(OWNER, 'dev-owner', 'OWNER-PC'))
        self.assertEqual(code, 200)
        me = [i for i in r['invites'] if i['name'] == 'Owner'][0]
        self.assertEqual((me['computer'], me['online'], me['denied'], me['admin']), ('OWNER-PC', True, 0, True))
        # The same invite from another computer is refused and counted; the real computer still works.
        code, r = get(self.base + '/index.json', hdrs(OWNER, 'dev-thief', 'THIEF-PC'))
        self.assertEqual((code, r['code']), (403, 'device'))
        code, r = get(self.base + '/index.json', hdrs(OWNER, device=None))
        self.assertEqual((code, r['code']), (403, 'device'))          # once bound, a missing header is no way around it
        code, r = get(self.base + '/index.json', hdrs(OWNER))
        me = [i for i in r['invites'] if i['name'] == 'Owner'][0]
        self.assertEqual((me['denied'], me['deniedFrom']), (1, 'THIEF-PC'))
        # Rebinding lets a new computer take over; revoking shuts the invite off.
        self.store.rate.clear()
        self.store.rebind('Owner')
        self.assertEqual(get(self.base + '/index.json', hdrs(OWNER, 'dev-new', 'NEW-PC'))[0], 200)
        self.assertEqual(get(self.base + '/index.json', hdrs(OWNER, 'dev-owner', 'OWNER-PC'))[1]['code'], 'device')
        self.store.revoke('Owner')
        self.assertEqual(get(self.base + '/index.json', hdrs(OWNER, 'dev-new'))[1]['code'], 'revoked')

    def test_index_lists_invites_only_for_admins(self):
        code, r = get(self.base + '/index.json', hdrs(HONEST2, 'dev-partner', 'PARTNER-PC'))
        self.assertEqual(code, 200)
        self.assertNotIn('invites', r)
        self.assertIn('markets', r)
        self.store.set_admin('Partner', True)
        self.assertIn('invites', get(self.base + '/index.json', hdrs(HONEST2, 'dev-partner', 'PARTNER-PC'))[1])
        self.store.set_admin('Partner', False)
        self.assertNotIn('invites', get(self.base + '/index.json', hdrs(HONEST2, 'dev-partner', 'PARTNER-PC'))[1])

    def test_app_json_stays_open_and_counts_callers(self):
        code, r = get(self.base + '/app.json?c=' + OWNER + '&v=0.5.0')
        self.assertEqual((code, r), (200, {}))
        get(self.base + '/app.json?c=zzzzzzzzzzzzzzzzzzzzzzzz&v=0.4.3')
        idx = get(self.base + '/index.json', hdrs(OWNER))[1]
        self.assertEqual((idx['apps']['connected'], idx['apps']['versions']), (2, {'0.5.0': 1, '0.4.3': 1}))
        # Channels: a dev invite sees the dev announcement, everyone else the stable one.
        (Path(self.dir.name) / 'app.json').write_text('{"version": "1.0.0"}')
        (Path(self.dir.name) / 'app-dev.json').write_text('{"version": "1.1.0"}')
        self.store.set_channel('Owner', 'dev')
        self.assertEqual(get(self.base + '/app.json?c=' + OWNER + '&v=0.5.0')[1]['version'], '1.1.0')
        self.assertEqual(get(self.base + '/app.json?c=' + HONEST2 + '&v=0.4.3')[1]['version'], '1.0.0')
        self.assertEqual(get(self.base + '/app.json')[1]['version'], '1.0.0')
        self.assertEqual([i['channel'] for i in self.store.invites() if i['name'] == 'Owner'], ['dev'])

    def test_rate_limit_per_invite(self):
        codes = [get(self.base + '/index.json', hdrs(OWNER))[0] for _ in range(server.RATE_BUDGET + 2)]
        self.assertEqual(codes[:server.RATE_BUDGET], [200] * server.RATE_BUDGET)
        self.assertEqual(codes[server.RATE_BUDGET:], [429, 429])

    def test_upload_index_feed_and_dedupe(self):
        items = {'2589': [100, 120, 150, 25, 2, 2, 300, 1, 5, 1, 7], '2770': [200, 200, 200, 10, 1, 1, -1, None, None, None, None],
                 '1234:-17': [5000, 5000, 5000, 1, 1, 1, -1, 20, 25, 2, 4]}
        code, r = self.upload(OWNER, [scan('M:1', MARKET, NOW - 600, items)])
        self.assertEqual((code, r['accepted'], r['known']), (200, ['M:1'], []))
        code, r = self.upload(OWNER, [scan('M:1', MARKET, NOW - 600, items)])
        self.assertEqual((r['accepted'], r['known']), ([], ['M:1']))
        code, r = self.upload(OWNER, [scan('M:2', MARKET, NOW - 580, items)])
        self.assertEqual(r['known'], ['M:2'])
        index = get(self.base + '/index.json', hdrs(OWNER))[1]
        self.assertEqual(index['markets'][MARKET]['scans'], 1)
        feed = self.feed()
        self.assertEqual((feed['schema'], feed['market']), (2, MARKET))
        linen = feed['items']['2589']
        self.assertEqual((linen['ref'], linen['last'], linen['contributors'], linen['sellers'], linen['v']), (120, 100, 1, 2, 300))
        self.assertEqual((linen['lvl'], linen['ilvl'], linen['q'], linen['cls']), (1, 5, 1, 7))
        day_ago = NOW // 86400 - (NOW - 600) // 86400
        self.assertEqual(linen['h'], [[day_ago, 120, 120, 25]])          # [daysAgo, median p5, lower-quartile p5, median qty]
        self.assertEqual((linen['low7'], linen['normal'], linen['lastday']), (120, 120, 120))
        self.assertNotIn('trend', linen)                                    # four days of history needed
        self.assertNotIn('v', feed['items']['2770'])
        self.assertEqual(feed['items']['1234:-17']['p5'], 5000)
        # The schema 1 feed, for 0.6.x copies: plain integer keys only, three-field history.
        old = self.feed(schema=1)
        self.assertEqual(old['schema'], 1)
        self.assertNotIn('1234:-17', old['items'])
        self.assertEqual(old['items']['2589']['h'], [[day_ago, 120, 25]])
        code, empty = get(self.base + '/feed/Nowhere.json', hdrs(OWNER))
        self.assertEqual((empty['market'], empty['items'], empty['newest']), ('Nowhere', {}, None))
        self.assertEqual(get(self.base + '/feed/Nowhere.json')[0], 403)
        # Schema 1 uploads still work and never carry the character name into the store.
        code, r = self.upload(HONEST2, [dict(scan('M:3', MARKET, NOW - 300, {'2589': [100, 120, 150, 25, 2, 2]}), by='Corwin-Normal')], device='dev-partner', schema=1)
        self.assertEqual(r['accepted'], ['M:3'])
        with self.store.connect() as db:
            self.assertEqual(db.execute('SELECT by FROM scans WHERE id=?', ('M:3',)).fetchone()[0], '')

    def test_feed_etag_and_not_modified(self):
        self.upload(OWNER, [scan('M:1', MARKET, NOW - 600, {'2589': [100, 120, 150, 25, 2, 2, 300]})])
        status, headers, body = get_raw(self.base + FEED + '?schema=2', hdrs(OWNER))
        etag = headers.get('ETag')
        self.assertEqual(status, 200)
        self.assertTrue(etag and etag.startswith('"'))
        h = hdrs(OWNER)
        h['If-None-Match'] = etag
        status, headers2, body2 = get_raw(self.base + FEED + '?schema=2', h)
        self.assertEqual((status, body2), (304, b''))
        self.assertEqual(headers2.get('ETag'), etag)
        # A new scan changes the feed and the tag.
        self.upload(HONEST2, [scan('M:2', MARKET, NOW - 300, {'2589': [90, 110, 150, 25, 2, 2, 300]})], device='dev-partner')
        status, headers3, body3 = get_raw(self.base + FEED + '?schema=2', h)
        self.assertEqual(status, 200)
        self.assertNotEqual(headers3.get('ETag'), etag)

    def test_a_rebuild_with_nothing_new_keeps_the_tag(self):          # DATA-28 (12-04)
        st = self.store
        noon = (NOW // 86400) * 86400 + 43200
        st.accept(OWNER, [scan('E:1', MARKET, noon - 600, {'2589': [100, 120, 150, 25, 2, 2, 300]})], now=noon, schema=2)
        body, etag = st.feed(MARKET, now=noon, schema=2)
        feed = json.loads(gzip.decompress(body))
        self.assertEqual((feed['at'], feed['newest'], feed['items']['2589']['at']), (noon - 600, noon - 600, noon - 600))
        later = noon + server.FEED_TTL + 5                                 # past the cache: built again, a second gzip
        body2, etag2 = st.feed(MARKET, now=later, schema=2)
        self.assertEqual(etag2, etag)
        self.assertEqual(json.loads(gzip.decompress(body2))['at'], noon - 600)
        st.accept(HONEST2, [scan('W:1', MARKET, later - 60, {'2589': [90, 110, 150, 25, 2, 2, 300]})], now=later, schema=2)
        body3, etag3 = st.feed(MARKET, now=later + 1, schema=2)
        self.assertNotEqual(etag3, etag)
        self.assertEqual(json.loads(gzip.decompress(body3))['items']['2589']['at'], later - 60)

    def test_rejections(self):
        code, r = post(self.base + '/scans', {'schema': 2, 'scans': []}, hdrs(OWNER))
        self.assertEqual(code, 400)
        code, r = post(self.base + '/scans', {'schema': 3, 'scans': [scan('M:9', MARKET, NOW, {})]}, hdrs(OWNER))
        self.assertEqual(code, 400)
        code, r = self.upload(OWNER, [scan('M:9', MARKET, NOW - 30 * 86400, {1: [1, 1, 1, 1, 1, 1]})])
        self.assertEqual(r['rejected'][0]['why'], 'scan time is not within a week of now')
        code, r = self.upload(OWNER, [scan('M:9', MARKET, NOW + 1200, {1: [1, 1, 1, 1, 1, 1]})])
        self.assertIn('future', r['rejected'][0]['why'])
        code, r = self.upload(OWNER, [scan('M:9', MARKET, NOW + 300, {1: [1, 1, 1, 1, 1, 1]})])
        self.assertEqual(r['accepted'], ['M:9'])                           # five minutes ahead is a clock, not a lie
        code, r = self.upload(OWNER, [scan('M:9', 'bad/market', NOW, {1: [1, 1, 1, 1, 1, 1]})])
        self.assertEqual(r['rejected'][0]['why'], 'bad id or market')
        code, r = self.upload(OWNER, [scan('M:8', MARKET, NOW, {'x': [1]})])
        self.assertTrue(r['rejected'][0]['why'].startswith('bad item row'))
        code, r = self.upload(OWNER, [scan('M:8', MARKET, NOW, {'12:abc': [1, 1, 1, 1]})])
        self.assertTrue(r['rejected'][0]['why'].startswith('bad item row'))
        self.assertEqual(post(self.base + '/other', {}, hdrs(OWNER))[0], 404)
        # A body over 8 MB once decompressed is refused before it is parsed.
        big = gzip.compress(b' ' * (server.MAX_RAW + 10))
        h = hdrs(OWNER)
        h['Content-Encoding'] = 'gzip'
        self.assertEqual(post(self.base + '/scans', None, h, raw=big)[0], 413)

    def test_quarantine_needs_two_disagreeing_peers_on_min_or_p5(self):
        items = {i: [100 + i, 110 + i, 120 + i, 30, 3, 2] for i in range(1, 31)}
        tenfold = {i: [v * 10 for v in row[:3]] + row[3:] for i, row in items.items()}
        p5_only = {i: [row[0], row[1] * 10, row[2] * 10] + row[3:] for i, row in items.items()}   # honest cheapest, lying fifth unit
        def send(key, sid, at, its, dev):
            return self.upload(key, [scan(sid, MARKET, at, its)], device=dev, name=dev)[1]
        send(OWNER, 'A:1', NOW - 300, items, 'dev-owner')
        r = send(LIAR, 'C:1', NOW - 200, tenfold, 'dev-liar')
        self.assertEqual(r['accepted'], ['C:1'])
        send(HONEST2, 'B:1', NOW - 100, items, 'dev-partner')
        r = send(LIAR, 'C:2', NOW - 20, tenfold, 'dev-liar')
        self.assertEqual(r['quarantined'], ['C:2'])
        r = send(LIAR, 'C:3', NOW + 100, p5_only, 'dev-liar')
        self.assertEqual(r['quarantined'], ['C:3'])
        with self.store.connect() as db:
            self.assertIn('median p5 price ratio', db.execute('SELECT reason FROM scans WHERE id=?', ('C:3',)).fetchone()[0])
        feed = self.feed()
        self.assertEqual(feed['contributors'], 3)
        self.assertEqual(feed['items']['1']['ref'], 111)
        index = get(self.base + '/index.json', hdrs(OWNER))[1]
        self.assertEqual(index['markets'][MARKET]['quarantined'], 2)

    def test_identical_snapshot_from_another_contributor_is_known(self):
        items = {i: [100 + i, 110 + i, 120 + i, 30, 3, 2] for i in range(1, 31)}
        self.upload(OWNER, [scan('A:1', MARKET, NOW - 300, items)])
        r = self.upload(HONEST2, [scan('B:1', MARKET, NOW - 270, items)], device='dev-partner')[1]
        self.assertEqual((r['accepted'], r['known']), ([], ['B:1']))          # the same house half a minute later
        changed = {i: (row[:1] + [row[1] + 1] + row[2:] if i <= 1 else row) for i, row in items.items()}
        r = self.upload(HONEST2, [scan('B:2', MARKET, NOW - 240, changed)], device='dev-partner')[1]
        self.assertEqual(r['known'], ['B:2'])                                   # 29 of 30 equal is still the same snapshot
        changed = {i: (row[:1] + [row[1] + 1] + row[2:] if i <= 10 else row) for i, row in items.items()}
        r = self.upload(HONEST2, [scan('B:3', MARKET, NOW - 200, changed)], device='dev-partner')[1]
        self.assertEqual(r['accepted'], ['B:3'])                                # a third of the keys moved: new information
        r = self.upload(HONEST2, [scan('B:4', MARKET, NOW - 100, items)], device='dev-partner')[1]
        self.assertEqual(r['accepted'], ['B:4'])                                # too long after the player's to be the same view
        self.assertEqual(self.feed()['scans'], 3)

    def test_a_partial_scan_of_one_item_prices_only_that_item(self):
        # DATA-02a (2026-11-17: "all scans are valuable and count"): the addon's item searches at the house
        # come as a small partial scan; it is that item's newest price and leaves every other item alone
        self.upload(OWNER, [scan('P:full', MARKET, NOW - 3600, {'2589': [100, 100, 110, 20, 2, 3, 100], '2841': [169, 169, 170, 40, 2, 3, 100]})])
        part = scan('P:checks', MARKET, NOW - 600, {'2841': [488, 488, 490, 646, 2, 0, -1]})
        part['partial'] = True
        self.upload(OWNER, [part])
        items = self.feed()['items']
        self.assertEqual(items['2841']['last'], 488)
        self.assertEqual(items['2841']['qty'], 646)
        self.assertEqual(items['2589']['last'], 100)          # not in the partial scan: untouched, never "sold out"
        self.assertEqual(items['2589']['qty'], 20)

    def test_one_vote_per_contributor_per_window(self):
        base = (NOW // server.VOTE_WINDOW) * server.VOTE_WINDOW - 2 * server.VOTE_WINDOW
        for i in range(5):   # five scans in one quarter hour from the player at 100 ...
            self.upload(OWNER, [scan(f'A:{i}', MARKET, base + i * 120, {'2589': [100, 100, 100, 30, 3, 3, 100 + i * 100]})])
        self.upload(HONEST2, [scan('B:1', MARKET, base + 700, {'2589': [200, 200, 200, 30, 3, 3, 600]})], device='dev-partner')
        linen = self.feed()['items']['2589']
        self.assertEqual(linen['scans'], 6)
        self.assertEqual(linen['ref'], 150)        # ... count once against the partner's 200: median of two votes, not six
        self.assertEqual(linen['v'], 450)          # the speed too: The player's vote is his median 300, against the partner's 600

    def test_a_run_away_scan_is_rejected_and_one_already_stored_is_quarantined_at_start(self):
        st = self.store
        noon = (NOW // 86400) * 86400 + 43200
        # The honest reading: linen at 100, 2 listings.
        st.accept(HONEST2, [scan('W:1', MARKET, noon - 3000, {'2589': [100, 100, 110, 20, 2, 3, 100]})], now=noon, schema=2)
        # The addon's count says run-away: refused outright. So does a ladder whose listings add up past the cap.
        bad = scan('E:n', MARKET, noon - 600, {'2589': [100, 100, 110, 20, 2, 3, 100]}); bad['n'] = 37495361; bad['partial'] = True
        r = st.accept(OWNER, [bad], now=noon, schema=2)
        self.assertEqual(r['rejected'][0]['why'], 'run-away scan: more listings than any house holds')
        r = st.accept(OWNER, [scan('E:l', MARKET, noon - 500, {'2589': [100, 100, 110, 20000, 2000, 3, 100], '2770': [50, 50, 60, 5000000, 600000, 2, 100]})], now=noon, schema=2)
        self.assertEqual([x['id'] for x in r['rejected']], ['E:l'])
        self.assertEqual(json.loads(gzip.decompress(st.feed(MARKET, now=noon, schema=2)[0]))['items']['2589']['listings'], 2)
        # One that got in before the cap (the server of 11-06) is quarantined when the store starts, and the feed forgets it.
        old = server.MAX_SCAN_N
        try:
            server.MAX_SCAN_N = 10 ** 9
            r = st.accept(OWNER, [scan('E:old', MARKET, noon - 400, {'2589': [100, 100, 110, 20000, 2000, 3, 100], '2770': [50, 50, 60, 5000000, 600000, 2, 100]})], now=noon, schema=2)
            self.assertEqual(r['accepted'], ['E:old'])
            self.assertEqual(json.loads(gzip.decompress(st.feed(MARKET, now=noon, schema=2)[0]))['items']['2589']['listings'], 2000)
        finally:
            server.MAX_SCAN_N = old
        st2 = server.Store(st.path)
        with st2.connect() as db:
            self.assertEqual(db.execute("SELECT quarantined, reason FROM scans WHERE id='E:old'").fetchone(), (1, 'run-away scan'))
            self.assertEqual(db.execute("SELECT quarantined FROM scans WHERE id='W:1'").fetchone(), (0,))
        self.assertEqual(json.loads(gzip.decompress(st2.feed(MARKET, now=noon + 1, schema=2)[0]))['items']['2589']['listings'], 2)

    def test_daily_table_history_and_trend_survive_the_prune(self):
        st = self.store
        noon = (NOW // 86400) * 86400 + 43200          # a fixed clock at midday UTC, so no scan straddles a day
        prices = [100, 100, 110, 120, 140, 160]        # oldest to newest: rising
        for d, p in enumerate(reversed(prices)):
            at = noon - d * 86400 - 600
            st.accept(OWNER, [scan(f'E:{d}', MARKET, at, {'2589': [p, p, p + 10, 20, 2, 3, 100]})], now=noon, schema=2)
            st.accept(HONEST2, [scan(f'W:{d}', MARKET, at - 3000, {'2589': [p + 20, p + 20, p + 30, 20, 2, 3, 100]})], now=noon, schema=2)
        feed = json.loads(gzip.decompress(st.feed(MARKET, now=noon, schema=2)[0]))
        linen = feed['items']['2589']
        days = [h[0] for h in linen['h']]
        self.assertEqual(days, [0, 1, 2, 3, 4, 5])
        self.assertEqual([h[1] for h in linen['h']][:2], [170, 150])       # newest first: median of 160 and 180, then 140 and 160
        self.assertEqual([h[2] for h in linen['h']][:1], [160])            # the lower quartile of that day's votes
        self.assertEqual(linen['trend'], 36)                                # medians 110,110,120 then 130,150,170: 110 -> 150
        self.assertEqual(linen['lastday'], 160)                             # 140 (a day before the newest), 160, 180
        self.assertEqual((linen['low7'], linen['normal']), (110, 125))      # under a week of obs: from the daily medians
        with st.connect() as db:
            self.assertEqual(db.execute('SELECT COUNT(*) FROM daily WHERE market=?', (MARKET,)).fetchone()[0], 6)
        # Twenty days on, the raw observations are gone; the daily rows are not, and a new scan's feed still shows them.
        later = noon + 20 * 86400
        with st.connect() as db:
            st._prune(db, later, force=True)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM obs').fetchone()[0], 0)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM daily').fetchone()[0], 6)
        st.accept(OWNER, [scan('E:new', MARKET, later - 60, {'2589': [180, 180, 190, 20, 2, 3, 100]})], now=later, schema=2)
        linen = json.loads(gzip.decompress(st.feed(MARKET, now=later, schema=2)[0]))['items']['2589']
        self.assertEqual(len(linen['h']), 7)
        self.assertEqual(linen['h'][0][:2], [0, 180])
        self.assertIn('trend', linen)

    def test_backup_streams_a_consistent_copy_to_admins_only(self):
        self.upload(OWNER, [scan('M:1', MARKET, NOW - 600, {'2589': [100, 120, 150, 25, 2, 2, 300]})])
        code, r = get(self.base + '/backup.sqlite', hdrs(HONEST2, 'dev-partner', 'PARTNER-PC'))
        self.assertEqual((code, r['code']), (403, 'admin'))
        status, headers, body = get_raw(self.base + '/backup.sqlite', hdrs(OWNER))
        self.assertEqual(status, 200)
        self.assertTrue(body.startswith(b'SQLite format 3\x00'))
        self.assertEqual(int(headers['Content-Length']), len(body))
        for _ in range(50):      # the server deletes its temporary copy right after the last byte goes out
            if not list(Path(self.dir.name).glob('forever-backup-*')):
                break
            time.sleep(0.1)
        self.assertEqual([p.name for p in Path(self.dir.name).glob('forever-backup-*')], [])     # the temp copy is gone
        # The sync agent's --backup saves it under server-backups and keeps the last seven.
        folder = Path(self.dir.name) / 'server-backups'
        cfg = {'feed': self.base, 'contributor': OWNER}
        log = []
        with mock.patch.object(sync, 'device', return_value='dev-owner'):
            for i in range(9):
                self.store.rate.clear()
                sync.backup(cfg, log=log.append, folder=folder, now=NOW + i)
        kept = sorted(folder.glob('forever-*.sqlite3'))
        self.assertEqual(len(kept), 7)
        import sqlite3
        db = sqlite3.connect(kept[-1])
        self.assertEqual(db.execute('SELECT COUNT(*) FROM scans').fetchone()[0], 1)
        db.close()
        with mock.patch.object(sync, 'device', return_value='dev-partner'):
            with self.assertRaises(sync.ServerError) as refused:
                sync.backup({'feed': self.base, 'contributor': HONEST2}, log=log.append, folder=folder)
        self.assertEqual(refused.exception.code, 'admin')

    def test_discoveries_go_up_from_one_player_and_down_to_the_other(self):
        # The player (2026-11-15): "yes you should share all discoveries". His Stormwind Harbor mailbox (not in the
        # original game, so in no guide) and his vendors reach his partner's feed; what was shared to him
        # never goes back up; his own come back to nobody but her.
        def game_with(tmp, name, vendors, places):
            game = tmp / name
            (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data').mkdir(parents=True)
            (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'ArthasForever2.toc').write_text('## Version: 2.0.0\n')
            sv = game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables'
            sv.mkdir(parents=True)
            (sv / 'ArthasForever2.lua').write_text('ArthasForever2DB = { ["schema"] = 1, ["facts"] = { ["vendor"] = %s, ["place"] = %s } }\n' % (vendors, places))
            return game, sv / 'ArthasForever2.lua'
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            owner, owner_sv = game_with(tmp, 'owner',
                '{ [1286] = { ["v"] = { ["name"] = "Edna Mullby", ["place"] = { ["map"] = 1453, ["x"] = 0.6, ["y"] = 0.7, ["wx"] = -8823.0, ["wy"] = 600.0, '
                '["continent"] = 0, ["zone"] = "Stormwind City" }, ["items"] = { ["2928"] = { ["price"] = 20, ["lotPrice"] = 20, ["lot"] = 1 } } }, ["at"] = 100, ["src"] = "live" }, '
                '[999] = { ["v"] = { ["name"] = "From Her", ["place"] = { ["map"] = 1429, ["x"] = 0.1, ["y"] = 0.1, ["wx"] = 1.0, ["wy"] = 1.0, ["continent"] = 0 }, '
                '["items"] = {} }, ["at"] = 100, ["src"] = "shared" } }',
                '{ ["mailbox"] = { ["v"] = { { ["map"] = 1453, ["x"] = 0.3, ["y"] = 0.49, ["wx"] = -8600.0, ["wy"] = 1100.0, ["continent"] = 0, '
                '["sub"] = "Stormwind Harbor", ["at"] = 100 } }, ["at"] = 100, ["src"] = "live" } }')
            partner, _ = game_with(tmp, 'partner', '{}', '{}')
            log = []
            self.store.rate.clear()
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(owner, tmp / 'owner.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': OWNER})
            self.assertTrue(any(l == 'shared 2 discoveries' for l in log), log)          # Edna and the mailbox, not hers
            with self.store.connect() as sdb:
                self.assertEqual(sorted(r[0] for r in sdb.execute('SELECT kind FROM discoveries WHERE contributor=?', (OWNER,))), ['mailbox', 'vendor'])
            mine = savedvars.load_text((owner / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']
            self.assertEqual(mine['shared']['vendors'], {})                                # his own are not handed back to him
            log.clear()
            self.store.rate.clear()
            with mock.patch.object(sync, 'device', return_value='dev-partner'):
                sync.run_once(partner, tmp / 'partner.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': HONEST2}, force_feed=True)
            self.assertIn('discoveries: 2 from other players', log)
            shared = savedvars.load_text((partner / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']['shared']
            self.assertEqual(shared['vendors'][1286]['name'], 'Edna Mullby')
            self.assertEqual(shared['vendors'][1286]['items'][2928]['price'], 20)             # an item id stays a number
            self.assertEqual(shared['places']['mailbox'][0]['sub'], 'Stormwind Harbor')
            # A visit that only refreshes the times sends nothing again; a new item does.
            text = owner_sv.read_text()
            owner_sv.write_text(text.replace('["at"] = 100', '["at"] = 200'))
            os.utime(owner_sv, (time.time() + 5, time.time() + 5))
            log.clear()
            self.store.rate.clear()
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(owner, tmp / 'owner.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': OWNER})
            self.assertFalse(any(l.startswith('shared ') for l in log), log)
            owner_sv.write_text(text.replace('["2928"] = { ["price"] = 20, ["lotPrice"] = 20, ["lot"] = 1 }',
                                            '["2928"] = { ["price"] = 20, ["lotPrice"] = 20, ["lot"] = 1 }, ["3371"] = { ["price"] = 4, ["lotPrice"] = 20, ["lot"] = 5 }'))
            os.utime(owner_sv, (time.time() + 10, time.time() + 10))
            log.clear()
            self.store.rate.clear()
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(owner, tmp / 'owner.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': OWNER})
            self.assertIn('shared 1 discoveries', log)
            # Nonsense is turned away.
            self.store.rate.clear()
            status, body = post(self.base + '/discoveries', {'schema': 1, 'records': [{'kind': 'spaceship', 'ident': '1', 'data': {}}]}, hdrs(OWNER, 'dev-owner', 'OWNER-PC'))
            self.assertEqual((status, body['accepted'], body['rejected']), (200, 0, 1))

    def test_sync_agent_uploads_downloads_and_handles_refusal(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            game = tmp / '_forever_'
            (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data').mkdir(parents=True)
            (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'ArthasForever2.toc').write_text('## Version: 2.0.0\n')
            sv = game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables'
            sv.mkdir(parents=True)
            (sv / 'ArthasForever2.lua').write_text('''
ArthasForever2DB = { ["schema"] = 1, ["facts"] = {}, ["scans"] = { ["v"] = 1, ["scans"] = { { ["v"] = 2, ["id"] = "US:Normal:Alliance:%d", ["market"] = "US:Normal:Alliance", ["at"] = %d, ["by"] = "tok-1", ["n"] = 4, ["build"] = "1.0",
  ["rows"] = { "2589,20,3000,2500,0,3,0", "2589,5,500,400,0,2,0", "2770,10,2000,0,0,4,1", "1234:-17,1,50000,0,0,4,0" }, ["sellers"] = { ["2589"] = 2, ["2770"] = 1, ["1234:-17"] = 1 },
  ["items"] = { ["2589"] = { ["lvl"] = 1, ["q"] = 1, ["cls"] = 7 }, ["1234:-17"] = { ["lvl"] = 20, ["ilvl"] = 25, ["q"] = 2, ["cls"] = 4 } } } } } }
''' % (NOW - 60, NOW - 60))
            cfg = {'feed': self.base, 'contributor': OWNER}
            log = []
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, tmp / 'local.sqlite3', log=log.append, cfg=cfg)
            self.assertTrue(any('uploaded 1 scan' in l for l in log), log)
            db = store.connect(tmp / 'local.sqlite3')
            self.assertEqual(db.execute('SELECT uploaded, by FROM scans').fetchone(), (1, 'tok-1'))
            self.assertEqual(db.execute("SELECT min_unit, p5, p20, qty, sellers, lvl, cls FROM prices WHERE item='2589'").fetchone(), (100, 100, 150, 25, 2, 1, 7))
            self.assertEqual(db.execute("SELECT p5, lvl, ilvl FROM prices WHERE item='1234:-17'").fetchone(), (50000, 20, 25))
            self.assertEqual(db.execute("SELECT ref, contributors, lvl FROM feed WHERE item='2589'").fetchone(), (100, 1, 1))
            self.assertEqual(db.execute("SELECT ref FROM feed WHERE item='1234:-17'").fetchone(), (50000,))
            self.assertTrue(db.execute('SELECT etag FROM feed_meta').fetchone()[0])
            db.close()
            # What went up: schema 2, the eleven-field rows, no character and no token inside the scan.
            with self.store.connect() as sdb:
                self.assertEqual(sdb.execute('SELECT contributor, by FROM scans').fetchone(), (OWNER, ''))
                self.assertEqual(sdb.execute("SELECT lvl, ilvl, q, cls FROM obs WHERE item='1234:-17'").fetchone(), (20, 25, 2, 4))
            data = savedvars.load_text((game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']
            self.assertEqual(data['schema'], 2)
            p = data['prices'][MARKET]['2589']
            day_ago = NOW // 86400 - (NOW - 60) // 86400
            self.assertEqual((p['ref'], p['c'], p['src'], p['s'], p['sellers'], p['h'], p['lvl'], p['low7'], p['normal'], p['lastday']),
                             (100, 1, 'feed', 2, 2, f'{day_ago}:100:25:100', 1, 100, 100, 100))
            self.assertEqual(data['prices'][MARKET]['1234:-17']['ilvl'], 25)
            self.assertEqual(data['candidates'], {MARKET: {}})
            # A second pass sent nothing and the feed was asked for seconds ago: the server is left alone
            # and the feed is not rewritten (the game only reads it at a reload).
            log.clear()
            data_file = game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua'
            before = data_file.stat().st_mtime_ns
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, tmp / 'local.sqlite3', log=log.append, cfg=cfg)
            self.assertFalse(any('feed' in l or 'wrote' in l for l in log), log)
            self.assertEqual(data_file.stat().st_mtime_ns, before)
            # When the feed is due, an unchanged feed is answered 304 and leaves the stored feed alone.
            log.clear()
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, tmp / 'local.sqlite3', log=log.append, cfg=cfg, force_feed=True)
            self.assertTrue(any('unchanged' in l for l in log), log)
            self.assertFalse(any('wrote' in l for l in log), log)
            # A copy with no invite is refused and remembers it.
            log.clear()
            bad = {'feed': self.base, 'contributor': 'notinvited000000000000000'}
            sync.run_once(game, tmp / 'local.sqlite3', log=log.append, cfg=bad)
            self.assertTrue(any('server refused this copy' in l for l in log), log)
            self.assertEqual(bad['blocked']['code'], 'invite')
            log.clear()
            sync.run_once(game, tmp / 'local.sqlite3', log=log.append, cfg=bad)
            self.assertFalse(any('refused' in l for l in log), log)        # left alone until the retry time
            # A wrong address degrades to local scans.
            log.clear()
            sync.run_once(game, tmp / 'local.sqlite3', log=log.append, cfg={'feed': 'http://127.0.0.1:9/x', 'contributor': OWNER})
            self.assertTrue(any('server unreachable' in l for l in log), log)

    def test_store_migrates_an_integer_keyed_database(self):
        import sqlite3
        path = Path(self.dir.name) / 'old.sqlite3'
        db = sqlite3.connect(path)
        db.executescript('''
CREATE TABLE scans (id TEXT PRIMARY KEY, market TEXT, at INTEGER, contributor TEXT, by TEXT, n INTEGER, partial INTEGER, received INTEGER, quarantined INTEGER DEFAULT 0, reason TEXT);
CREATE TABLE obs (scan_id TEXT, market TEXT, item INTEGER, at INTEGER, min_unit INTEGER, p5 INTEGER, p20 INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER);
CREATE TABLE invites (key TEXT PRIMARY KEY, name TEXT, created INTEGER, device TEXT, device_name TEXT, bound_at INTEGER, revoked INTEGER DEFAULT 0, last INTEGER, requests INTEGER DEFAULT 0, denied INTEGER DEFAULT 0, denied_device TEXT, denied_at INTEGER);
INSERT INTO scans VALUES ('S:1', 'M', %d, 'k', 'Corwin-Normal', 1, 0, %d, 0, NULL);
INSERT INTO obs VALUES ('S:1', 'M', 2589, %d, 100, 120, 150, 25, 2, 2);
INSERT INTO invites (key, name, created) VALUES ('%s', 'Owner', 1), ('%s', 'Partner', 2);
''' % (NOW - 600, NOW, NOW - 600, OWNER, HONEST2))
        db.commit()
        db.close()
        st = server.Store(path)
        with st.connect() as db:
            self.assertEqual(db.execute('SELECT item, typeof(item), vel, lvl FROM obs').fetchone(), ('2589', 'text', None, None))
            self.assertEqual(db.execute('SELECT by FROM scans').fetchone()[0], '')
            self.assertEqual(dict(db.execute('SELECT name, admin FROM invites')), {'Owner': 1, 'Partner': 0})
            # Every invite from before is a Forever one; The player's is for both games, on Arthas.
            self.assertEqual({n: (r, g) for n, r, g in db.execute('SELECT name, realm, games FROM invites')},
                             {'Owner': ('Arthas', 'both'), 'Partner': (None, 'forever')})
        feed = json.loads(gzip.decompress(st.feed('M', now=NOW, schema=2)[0]))
        self.assertEqual(feed['items']['2589']['ref'], 120)


ROBIN = 'dddddddddddddddddddddddd'


class RetailAndAppsTests(_Fixture):
    """The retail feed behind market invites, the realm list the collector and server share, and
    the open /apps/ route for announcements and downloads."""

    def setUp(self):
        super().setUp()
        root = Path(self.dir.name)
        self.feed_dir = root / 'feed'; self.feed_dir.mkdir()
        self.apps_dir = root / 'apps'; self.apps_dir.mkdir()
        self.wanted = root / 'lib' / 'wanted-realms.json'
        st = server.Store(root / 'f.sqlite3', wanted_file=self.wanted)   # the same database, now writing the wanted file
        st.invite_existing(ROBIN, 'Robin', realm='Illidan', games='market')
        server.Handler.store = st
        server.Handler.retail_feed = self.feed_dir
        server.Handler.apps_dir = self.apps_dir
        self.store = st
        (self.feed_dir / 'index.json').write_text('{"schema": 1, "at": %d, "deltas": [], "realms": {"Arthas": 69}}' % NOW)
        (self.feed_dir / 'delta-00000001.json.gz').write_bytes(gzip.compress(b'{"schema":1,"tables":{}}'))
        (self.feed_dir / '.base-00000001.sqlite3').write_bytes(b'hidden')

    def tearDown(self):
        server.Handler.retail_feed = None
        server.Handler.apps_dir = None
        super().tearDown()

    def test_invites_carry_a_realm_and_a_game_and_write_the_wanted_file(self):
        wanted = lambda: json.loads(self.wanted.read_text())['wanted']
        self.assertEqual(wanted(), ['Arthas', 'Illidan'])                 # the player (grandfathered, Arthas) and Robin
        code = self.store.invite('Sam', realm="Kel'Thuzad", games='both')
        self.assertEqual(wanted(), ['Arthas', 'Illidan', "Kel'Thuzad"])
        self.store.revoke('Sam')
        self.assertEqual(wanted(), ['Arthas', 'Illidan'])                 # a revoked invite wants nothing
        self.store.rebind('Sam')                                           # rebind un-revokes
        self.assertEqual(wanted(), ['Arthas', 'Illidan', "Kel'Thuzad"])
        self.store.set_realm('Sam', 'Area 52')
        self.assertEqual(wanted(), ['Area 52', 'Arthas', 'Illidan'])
        self.store.set_realm('Sam', 'none')
        self.assertEqual(wanted(), ['Arthas', 'Illidan'])
        with self.assertRaises(ValueError):
            self.store.set_realm('Sam', '../etc')
        with self.assertRaises(ValueError):
            self.store.invite('Bad', games='chess')
        self.store.set_games('Sam', 'market')
        mine = {i['name']: (i['realm'], i['games']) for i in self.store.invites()}
        self.assertEqual(mine['Sam'], (None, 'market'))
        self.assertEqual(mine['Owner'], ('Arthas', 'both'))
        self.assertEqual(mine['Partner'], (None, 'forever'))
        idx = get(self.base + '/index.json', hdrs(OWNER))[1]
        self.assertEqual([(i['realm'], i['games']) for i in idx['invites'] if i['name'] == 'Robin'], [('Illidan', 'market')])
        self.assertEqual(self.store.realms(), {'realms': {}, 'wanted': ['Arthas', 'Illidan']})
        self.wanted.with_name('realms.json').write_text('{"realms": {"Arthas": 69, "Illidan": 57}, "at": 1}')
        self.assertEqual(self.store.realms()['realms'], {'Arthas': 69, 'Illidan': 57})

    def test_the_retail_feed_is_served_file_by_file_to_market_invites(self):
        # A Forever-only invite is refused with 'game' and nothing is bound to it; a market one gets the files.
        code, r = get(self.base + '/retail/index.json', hdrs(HONEST2, 'dev-partner', 'PARTNER-PC'))
        self.assertEqual((code, r['code']), (403, 'game'))
        self.assertIn('Arthas Forever', r['error'])
        self.assertIsNone([i['bound_at'] for i in self.store.invites() if i['name'] == 'Partner'][0])
        self.assertEqual(get(self.base + '/retail/index.json')[0], 403)
        status, headers, body = get_raw(self.base + '/retail/index.json', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))
        self.assertEqual(status, 200)
        self.assertEqual(json.loads(body)['realms'], {'Arthas': 69})
        self.assertEqual(headers['Content-Type'], 'application/json')
        etag = headers['ETag']
        self.assertTrue(etag.startswith('"'))
        h = hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'); h['If-None-Match'] = etag
        status, headers2, body2 = get_raw(self.base + '/retail/index.json', h)
        self.assertEqual((status, body2, headers2['ETag']), (304, b'', etag))
        (self.feed_dir / 'index.json').write_text('{"schema": 1, "at": %d, "deltas": [], "realms": {"Arthas": 69}, "x": 1}' % NOW)
        self.assertEqual(get_raw(self.base + '/retail/index.json', h)[0], 200)      # changed: a new tag
        # Gzip files go out exactly as stored, as application/gzip, not as a gzip-encoded body.
        status, headers, body = get_raw(self.base + '/retail/delta-00000001.json.gz', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))
        self.assertEqual((status, headers['Content-Type'], headers.get('Content-Encoding')), (200, 'application/gzip', None))
        self.assertEqual(json.loads(gzip.decompress(body)), {'schema': 1, 'tables': {}})
        self.assertEqual(int(headers['Content-Length']), len(body))
        # Nothing hidden, nothing above the directory, no listing.
        for path in ('/retail/.base-00000001.sqlite3', '/retail/..', '/retail/../f.sqlite3', '/retail/', '/retail', '/retail/nope.gz', '/retail/a/b'):
            self.store.rate.clear()
            self.assertEqual(get(self.base + path, hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))[0], 404, path)
        # realms.json: what the collector resolved and what the invites want. Both invites' realms, the player's included.
        self.wanted.with_name('realms.json').write_text('{"realms": {"Arthas": 69, "Illidan": 57}, "at": 1}')
        self.assertEqual(get(self.base + '/retail/realms.json', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))[1],
                         {'realms': {'Arthas': 69, 'Illidan': 57}, 'wanted': ['Arthas', 'Illidan']})
        # The player's invite is for both games; Robin's market invite is refused on the Forever side.
        self.assertEqual(get(self.base + '/retail/realms.json', hdrs(OWNER))[0], 200)
        self.assertEqual(get(self.base + '/index.json', hdrs(OWNER))[0], 200)
        code, r = get(self.base + '/index.json', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))
        self.assertEqual((code, r['code']), (403, 'game'))
        # Revoked and other-computer refusals apply as everywhere else.
        self.assertEqual(get(self.base + '/retail/index.json', hdrs(ROBIN, 'dev-thief', 'THIEF'))[1]['code'], 'device')
        self.store.revoke('Robin')
        self.assertEqual(get(self.base + '/retail/index.json', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))[1]['code'], 'revoked')

    def test_the_retail_budget_covers_a_whole_catch_up(self):
        """A night away is the index, a dozen deltas, the ladder and the base in one go: far more
        than the Forever budget of six per 15 seconds, so /retail/ has its own."""
        codes = [get(self.base + '/retail/index.json', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))[0] for _ in range(40)]
        self.assertEqual(codes, [200] * 40)
        self.store.rate['market:' + ROBIN] = (time.time(), server.RETAIL_BUDGET)
        self.assertEqual(get(self.base + '/retail/index.json', hdrs(ROBIN, 'dev-robin', 'ROBIN-PC'))[0], 429)

    def test_apps_announcements_and_downloads_are_open(self):
        (self.apps_dir / 'market.json').write_text('{"version": "1.2.0", "url": "http://x/apps/ArthasMarket.exe", "sig": "s"}')
        (self.apps_dir / 'market-dev.json').write_text('{"version": "1.3.0"}')
        (self.apps_dir / 'ArthasMarket.exe').write_bytes(b'MZ' + b'\0' * 5000)
        self.assertEqual(get(self.base + '/apps/market.json')[1], {'version': '1.2.0', 'url': 'http://x/apps/ArthasMarket.exe', 'sig': 's', 'channel': 'stable'})
        self.assertEqual(get(self.base + '/apps/market-dev.json')[1], {'version': '1.3.0', 'channel': 'dev'})
        self.assertEqual(get(self.base + '/apps/forever.json')[1], {})                    # nothing published yet
        (Path(self.dir.name) / 'app.json').write_text('{"version": "0.7.0"}')
        (Path(self.dir.name) / 'app-dev.json').write_text('{"version": "0.7.1"}')
        self.assertEqual(get(self.base + '/apps/forever.json')[1], {'version': '0.7.0', 'channel': 'stable'})   # /app.json's file
        self.assertEqual(get(self.base + '/apps/forever-dev.json')[1], {'version': '0.7.1', 'channel': 'dev'})
        (self.apps_dir / 'forever.json').write_text('{"version": "0.8.0"}')
        self.assertEqual(get(self.base + '/apps/forever.json')[1]['version'], '0.8.0')                           # the apps dir wins once it has one
        status, headers, body = get_raw(self.base + '/apps/ArthasMarket.exe')
        self.assertEqual((status, headers['Content-Type'], len(body)), (200, 'application/octet-stream', 5002))
        self.assertTrue(body.startswith(b'MZ'))
        h = {'If-None-Match': headers['ETag']}
        self.assertEqual(get_raw(self.base + '/apps/ArthasMarket.exe', h)[0], 304)
        for path in ('/apps/nope.exe', '/apps/nope.json', '/apps/..', '/apps/', '/apps'):
            self.assertEqual(get(self.base + path)[0], 404, path)
        (self.apps_dir / 'broken.json').write_text('{not json')
        self.assertEqual(get(self.base + '/apps/broken.json')[1], {})
        # Open, but not unlimited: the per-address budget of the version check.
        self.store.rate['addr:127.0.0.1'] = (time.time(), server.ANON_BUDGET * 6)
        self.assertEqual(get(self.base + '/apps/market.json')[0], 429)

    def test_admin_realm_game_and_announce_commands(self):
        import contextlib
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            server.admin(self.store, ['invite', 'Sam', 'Jones', '--game', 'market', '--realm', 'Area 52'])
        code = out.getvalue().strip()
        self.assertRegex(code, r'^[0-9a-f]{24}$')
        self.assertEqual({i['name']: (i['realm'], i['games']) for i in self.store.invites()}['Sam Jones'], ('Area 52', 'market'))
        self.assertEqual(self.store.authorize(code, 'dev-sam', 'SAM-PC', game='market'), 'Sam Jones')
        with self.assertRaises(server.Refused) as r:
            self.store.authorize(code, 'dev-sam', 'SAM-PC', game='forever')
        self.assertEqual(r.exception.code, 'game')
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            server.admin(self.store, ['list'])
        self.assertIn('market@Area 52', out.getvalue())
        self.assertIn('both@Arthas', out.getvalue())
        self.assertIn('[stable admin]', out.getvalue())
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(server.admin(self.store, ['realm', 'Sam Jones', 'Illidan']), 0)
            self.assertEqual(server.admin(self.store, ['game', 'Sam Jones', 'both']), 0)
            self.assertEqual(server.admin(self.store, ['game', 'Sam Jones', 'chess']), 2)
            self.assertEqual(server.admin(self.store, ['invite', 'Odd', '--realm', 'x']), 2)
        self.assertEqual({i['name']: (i['realm'], i['games']) for i in self.store.invites()}['Sam Jones'], ('Illidan', 'both'))
        self.assertEqual(json.loads(self.wanted.read_text())['wanted'], ['Arthas', 'Illidan'])
        self.assertEqual(self.store.authorize(code, 'dev-sam', 'SAM-PC', game='forever'), 'Sam Jones')
        # announce: a checked copy of an announcement into the apps directory.
        src = Path(self.dir.name) / 'm.json'
        src.write_text('{"version": "2.0.0", "url": "u", "sig": "s"}')
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(server.admin(self.store, ['announce', 'market-dev', str(src)], apps_dir=self.apps_dir), 0)
            self.assertEqual(server.admin(self.store, ['announce', '../x', str(src)], apps_dir=self.apps_dir), 2)
            src.write_text('{"no": "version"}')
            self.assertEqual(server.admin(self.store, ['announce', 'market', str(src)], apps_dir=self.apps_dir), 2)
        self.assertEqual(get(self.base + '/apps/market-dev.json')[1]['version'], '2.0.0')
        self.assertFalse((self.apps_dir / 'market.json').exists())
        # The command line carries the flags through argparse.
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(server.main(['--data', str(Path(self.dir.name) / 'cli'), '--wanted-realms', str(Path(self.dir.name) / 'cli' / 'w.json'),
                                          'invite', 'Pat', '--realm', 'Illidan', '--game', 'market']), 0)
        self.assertEqual(json.loads((Path(self.dir.name) / 'cli' / 'w.json').read_text())['wanted'], ['Illidan'])


class AnnouncementAndAdminTests(unittest.TestCase):
    def test_app_json_file_and_version_compare(self):
        from forever import app
        self.assertTrue(app.newer('0.3.0', '0.2.9'))
        self.assertTrue(app.newer('1.0', '0.9.9'))
        self.assertFalse(app.newer('0.2.0', '0.2.0'))
        self.assertFalse(app.newer('', '0.2.0'))
        with tempfile.TemporaryDirectory() as tmp:
            st = server.Store(Path(tmp) / 'f.sqlite3')
            self.assertEqual(st.app(), {})
            (Path(tmp) / 'app.json').write_text('{"version": "9.9.9", "url": "http://x/ArthasForever.exe"}')
            self.assertEqual(st.app()['version'], '9.9.9')
            st.seen('abcdefabcdef', '0.4.1'); st.seen('abcdefabcdef', '0.4.1'); st.seen('zzzzzzzzzzzz', '0.4.0')
            idx = st.index()
            self.assertEqual((idx['apps']['connected'], idx['apps']['total'], idx['apps']['versions']), (2, 2, {'0.4.1': 1, '0.4.0': 1}))

    def test_admin_commands(self):
        import contextlib
        with tempfile.TemporaryDirectory() as tmp:
            st = server.Store(Path(tmp) / 'f.sqlite3')
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                server.admin(st, ['invite', 'Robin Smith'])
            code = out.getvalue().strip()
            self.assertRegex(code, r'^[0-9a-f]{24}$')
            self.assertEqual(st.authorize(code, 'dev-robin', 'ROBIN-PC'), 'Robin Smith')
            with self.assertRaises(server.Refused) as r:
                st.authorize(code, 'dev-other', 'OTHER-PC')
            self.assertEqual(r.exception.code, 'device')
            with self.assertRaises(server.Refused) as r:
                st.authorize(code, '', 'OTHER-PC')
            self.assertEqual(r.exception.code, 'device')
            self.assertFalse(st.is_admin(code))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                server.admin(st, ['admin', 'Robin Smith'])
            self.assertEqual(out.getvalue().strip(), code)
            self.assertTrue(st.is_admin(code))
            out = io.StringIO()
            with contextlib.redirect_stdout(out):
                server.admin(st, ['list'])
            self.assertIn('Robin Smith', out.getvalue())
            self.assertIn('[stable admin]', out.getvalue())
            self.assertIn('bound to ROBIN-PC', out.getvalue())
            self.assertIn('1 refused from OTHER-PC', out.getvalue())
            with contextlib.redirect_stdout(io.StringIO()):
                server.admin(st, ['admin', 'Robin Smith', 'off'])
            self.assertFalse(st.is_admin(code))
            with contextlib.redirect_stdout(io.StringIO()):
                server.admin(st, ['grandfather', OWNER, 'Owner'])
            self.assertTrue(st.is_admin(OWNER))                       # the player is an admin by name
            with contextlib.redirect_stdout(io.StringIO()):
                server.admin(st, ['revoke', 'Robin Smith'])
            with self.assertRaises(server.Refused) as r:
                st.authorize(code, 'dev-robin', 'ROBIN-PC')
            self.assertEqual(r.exception.code, 'revoked')
            with contextlib.redirect_stdout(io.StringIO()):
                server.admin(st, ['rebind', 'Robin Smith'])
            self.assertEqual(st.authorize(code, 'dev-other', 'OTHER-PC'), 'Robin Smith')


class CommandLineTests(unittest.TestCase):
    def test_help_text_builds(self):
        import contextlib
        with contextlib.redirect_stdout(io.StringIO()):
            with self.assertRaises(SystemExit) as stop:
                sync.main(['--help'])
        self.assertEqual(stop.exception.code, 0)


if __name__ == '__main__':
    unittest.main()
