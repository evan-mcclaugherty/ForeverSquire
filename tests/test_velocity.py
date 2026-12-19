"""Sales speed: listings that vanish between consecutive scans, relists explained away, expiring
listings ignored, sold-out items counted; carried to the server and back; used to size postings
and craft batches. Scan records v1 and v2, keyed by item key, and the local retention."""
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from forever import store  # noqa: E402

try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()


def row(item, count, buyout, left=3, min_bid=0):
    return [str(item), count, buyout, min_bid, 0, left, 0]


class KeyTests(unittest.TestCase):
    def test_item_keys(self):
        self.assertEqual(store.item_key(2589), '2589')
        self.assertEqual(store.item_key('2589'), '2589')
        self.assertEqual(store.item_key('1234:-17'), '1234:-17')
        self.assertEqual(store.item_key('1234:0'), '1234')
        self.assertEqual(store.item_key(2589.0), '2589')
        for bad in ('', 'abc', '12:x', 0, None, True, '0'):
            self.assertIsNone(store.item_key(bad), bad)
        self.assertEqual(store.key_id('1234:-17'), 1234)
        self.assertEqual(store.parse_row('1234:-17,1,50000,0,0,4,0'), ['1234:-17', 1, 50000, 0, 0, 4, 0])
        self.assertEqual(store.parse_row('2589,20,3000'), ['2589', 20, 3000, 0, 0, 0, 0])
        self.assertIsNone(store.parse_row('junk,1,1,1,1,1,1'))

    def test_history_round_trip(self):
        self.assertEqual(store.history_text([[0, 120, 100, 25], [1, 110, 90, 30]]), '0:120:25:100;1:110:30:90')
        self.assertEqual(store.history_text([[0, 120, 25]]), '0:120:25')
        self.assertEqual(store.history_points('0:120:25:100;1:110:30'), [(0, 120, 25, 100), (1, 110, 30, None)])
        self.assertIsNone(store.history_text(None))


class ConfirmedSalesTests(unittest.TestCase):
    """AH-59c (11-19: "that should be collected from our own data with a higher value of probability"): sales the
    scans confirmed, read once per pair of close full scans, and carried in the feed."""
    def test_what_counts_as_sold(self):
        A = {'1': [(1, 500, 4)],                       # gone, 12 h+ left: sold
             '2': [(1, 500, 1)],                       # gone with little time left: may have expired
             '3': [(5, 500, 4)],                       # gone, a 5-stack relisted cheaper: a cancel
             '4': [(20, 2000, 4)],                     # 20 at 1s each, 5 left at the same price: 15 sold
             '5': [(1, 900, 4), (1, 500, 4)]}          # the dearer one gone while the cheaper stayed: a cancel
        B = {'3': [(5, 400, 4)], '4': [(5, 500, 4)], '5': [(1, 500, 4)]}
        sold = sorted((i, u, round(p)) for i, u, p in store.sold_between(A, B, 3600))
        self.assertEqual(sold, [('1', 1, 500), ('4', 15, 100)])

    def test_pairs_are_read_once_and_summed_for_the_feed(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 's.sqlite3')
            store.SALES_FULL_WAS, store.SALES_FULL = store.SALES_FULL, 1
            try:
                t0 = 1_800_000_000
                scans = []
                for day in range(3):
                    at = t0 + day * 86400
                    for k in range(5):                 # 5 sales a day, 1 h apart
                        scans.append((f'S:{day}:{k}', at + k * 3600, ['2589,1,500,0,0,4,0'] * (6 - k)))
                saved = {'ArthasForeverDB': {}, 'ArthasForeverScans': {'v': 1, 'scans': [
                    {'id': sid, 'market': 'M', 'at': at, 'by': 'x', 'n': len(rows), 'rows': rows} for sid, at, rows in scans]}}
                store.import_saved(db, saved, now=t0 + 3 * 86400)
                while store.infer_sales(db, budget=10) > 0:
                    pass
                self.assertEqual(store.infer_sales(db), 0)                     # each pair once
                s = store.sales_summary(db, 'M')['2589']
                self.assertEqual((s['sales7'], s['sold7'], s['soldP'], s['soldDays']), (12, 12, 500, 3))
                # the feed's record carries them
                rec = store.merged_prices(db, 'M')['2589']
                self.assertEqual(rec['sales7'], 12)
                from forever import sync
                self.assertIn('sales7=12', sync._price_fields(rec))
                self.assertIn('soldDays=3', sync._price_fields(rec))
            finally:
                store.SALES_FULL = store.SALES_FULL_WAS
                db.close()

    def test_sale_days_are_his_pcs_calendar_days(self):                # DATA-26 (12-04)
        import datetime
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 's.sqlite3')
            evening = int(datetime.datetime(2026, 12, 3, 16, 0).timestamp())          # 4 pm on this PC's clock
            morning = int(datetime.datetime(2026, 12, 4, 10, 0).timestamp())
            db.execute("INSERT INTO scans (id, market, at, n, partial) VALUES ('S', 'M', ?, 1, 0)", (morning + 3600,))
            # 4 pm, 6 pm and 9 pm: one evening's play (on Mountain time the UTC day turns at 5 pm: two days by UTC)
            db.executemany('INSERT INTO sales VALUES (?,?,?,?,?,?)', [('M', '2589', 1, 500, evening + h * 3600, 'S') for h in (0, 2, 5)])
            self.assertEqual(store.sales_summary(db, 'M')['2589']['soldDays'], 1)
            db.execute('INSERT INTO sales VALUES (?,?,?,?,?,?)', ('M', '2589', 1, 500, morning, 'S'))
            self.assertEqual(store.sales_summary(db, 'M')['2589']['soldDays'], 2)
            self.assertEqual(store.local_day(evening + 5 * 3600), datetime.date(2026, 12, 3))
            db.close()


class DisappearanceTests(unittest.TestCase):
    def test_vanished_listings_count_as_sales_unless_relisted_or_expiring(self):
        before = [row(1, 20, 2000), row(1, 20, 2000), row(1, 5, 600), row(1, 10, 1000, left=1), row(2, 1, 500), row(3, 7, 700)]
        after = [row(1, 20, 2000), row(1, 5, 600), row(1, 20, 1900), row(3, 7, 700)]
        units = store.disappeared(before, after)
        # Item 1: one of the two 20-stacks vanished, but a new 20-stack appeared at a new price: a relist. The
        # 10-stack vanished but was in its last time band: expiring, not a sale. So nothing counted.
        # Item 2: the single unit vanished: sold. Item 3: unchanged.
        self.assertEqual(units, {'2': 1})
        after2 = [row(1, 5, 600), row(3, 7, 700)]
        self.assertEqual(store.disappeared(before, after2), {'1': 40, '2': 1})   # both 20-stacks gone, no relist

    def test_velocity_recorded_against_the_previous_full_scan(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 'v.sqlite3')
            t0 = 1_800_000_000
            scans = [
                ('S:1', t0, ['2589,20,3000,0,0,3,0', '2589,20,3000,0,0,3,0', '2770,10,2000,0,0,3,0'], False),
                ('S:2', t0 + 7200, ['2589,20,3000,0,0,3,0', '2770,10,2000,0,0,3,0'], False),            # 2 h later: one linen stack sold
                ('S:3', t0 + 7200 + 60, ['2589,20,3000,0,0,3,0'], False),                              # 1 minute later: too close to compare
                ('S:4', t0 + 7200 + 3600, [], True),                                                   # partial scans never compare
            ]
            saved = {'ArthasForeverDB': {}, 'ArthasForeverScans': {'v': 1, 'scans': [
                {'id': sid, 'market': 'M', 'at': at, 'by': 'x', 'n': len(rows), 'rows': rows, 'partial': partial} for sid, at, rows, partial in scans]}}
            store.import_saved(db, saved, now=t0 + 4 * 3600)
            vel = dict(db.execute('SELECT item, vel FROM prices WHERE at=?', (t0 + 7200,)).fetchall())
            self.assertEqual(vel, {'2589': 1000, '2770': 0})      # 20 units in 2 hours = 10 an hour, x100; copper ore: nothing sold
            self.assertEqual(db.execute('SELECT vel FROM prices WHERE at=?', (t0,)).fetchone()[0], None)
            self.assertEqual(db.execute("SELECT vel FROM prices WHERE at=? AND item='2589'", (t0 + 7260,)).fetchone()[0], None)
            prices = store.latest_prices(db, 'M')
            self.assertEqual(prices['2589']['v'], 1000)
            pend = store.pending_uploads(db)
            by_id = {p['id']: p for p in pend}
            self.assertEqual(by_id['S:2']['items']['2589'], [150, 150, 150, 20, 1, 0, 1000, None, None, None, None])
            self.assertEqual(by_id['S:1']['items']['2589'][6], -1)
            self.assertNotIn('by', by_id['S:1'])
            db.close()

    def test_sold_out_item_counts_its_whole_quantity(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 'v.sqlite3')
            t0 = 1_800_000_000
            scans = [
                ('S:1', t0, ['2589,20,3000,0,0,3,0', '2770,10,2000,0,0,3,0', '2770,5,1200,0,0,1,0'], False),
                ('S:2', t0 + 3600, ['2589,20,3000,0,0,3,0'], False),       # an hour later copper ore is gone altogether
                ('S:3', t0 + 7200, ['2589,20,3000,0,0,3,0', '2770,4,900,0,0,4,0'], False),
            ]
            saved = {'ArthasForeverDB': {}, 'ArthasForeverScans': {'v': 2, 'scans': [
                {'v': 2, 'id': sid, 'market': 'M', 'at': at, 'by': 'tok', 'n': len(rows), 'rows': rows, 'partial': partial} for sid, at, rows, partial in scans]}}
            store.import_saved(db, saved, now=t0 + 3 * 3600)
            # The 10-stack sold (the 5-stack was expiring): 10 units an hour, on a price row of its own with nothing listed.
            self.assertEqual(db.execute("SELECT vel, min_unit, qty, listings FROM prices WHERE at=? AND item='2770'", (t0 + 3600,)).fetchone(), (1000, 0, 0, 0))
            self.assertEqual(db.execute("SELECT vel FROM prices WHERE at=? AND item='2770'", (t0 + 7200,)).fetchone()[0], None)   # not listed before: no speed
            prices = store.latest_prices(db, 'M')
            self.assertEqual((prices['2770']['v'], prices['2770']['last'], prices['2770']['qty']), (1000, 225, 4))
            pend = {p['id']: p for p in store.pending_uploads(db)}
            self.assertEqual(pend['S:2']['items']['2770'][:7], [0, 0, 0, 0, 0, 0, 1000])
            db.close()

    def test_v2_scans_meta_sellers_and_retention(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 'v.sqlite3')
            now = 1_800_000_000
            old, fresh = now - 20 * 86400, now - 600
            saved = {'ArthasForeverDB': {}, 'ArthasForeverScans': {'v': 2, 'scans': [
                {'v': 2, 'id': 'M:old', 'market': 'M', 'at': old, 'by': 'tok', 'n': 1, 'rows': ['2589,20,3000,0,0,3,0']},
                {'v': 2, 'id': 'M:new', 'market': 'M', 'at': fresh, 'by': 'tok', 'n': 2, 'rows': ['2589,20,3000,0,0,3,0', '1234:-17,1,50000,0,0,4,0'],
                 'sellers': {'2589': 3, '1234:-17': 1}, 'items': {'2589': {'lvl': 1, 'q': 1, 'cls': 7, 'bind': 0}, '1234:-17': {'lvl': 20, 'ilvl': 25, 'q': 2, 'cls': 4, 'sub': 1}}}]}}
            imported, _ = store.import_saved(db, saved, now=now)
            self.assertEqual(imported, ['M:old', 'M:new'])
            self.assertEqual(db.execute("SELECT sellers, lvl, ilvl, q, cls FROM prices WHERE item='1234:-17'").fetchone(), (1, 20, 25, 2, 4))
            self.assertEqual(db.execute("SELECT sellers, lvl, ilvl, q, cls FROM prices WHERE item='2589' AND at=?", (fresh,)).fetchone(), (3, 1, None, 1, 7))
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows WHERE scan_id=?', ('M:old',)).fetchone()[0], 0)     # raw rows past 14 days are pruned
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows WHERE scan_id=?', ('M:new',)).fetchone()[0], 2)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scans').fetchone()[0], 2)                                       # the scan and its ladder stay
            self.assertEqual(store.recent_scan_ids(db, now), ['M:new'])                                                      # the addon may drop only recent ids
            prices = store.latest_prices(db, 'M')
            self.assertEqual((prices['1234:-17']['lvl'], prices['1234:-17']['ilvl'], prices['2589']['cls']), (20, 25, 7))
            names = {r[1] for r in db.execute('PRAGMA index_list(scan_rows)')}
            self.assertIn('scan_rows_scan', names)
            db.close()

    def test_old_integer_keyed_database_is_rekeyed(self):
        import sqlite3
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'old.sqlite3'
            db = sqlite3.connect(path)
            db.executescript('''
CREATE TABLE scans (id TEXT PRIMARY KEY, market TEXT, at INTEGER, by TEXT, n INTEGER, partial INTEGER, ms INTEGER, imported INTEGER, uploaded INTEGER DEFAULT 0);
CREATE TABLE scan_rows (scan_id TEXT, item_id INTEGER, count INTEGER, buyout INTEGER, min_bid INTEGER, bid INTEGER, time_left INTEGER, mine INTEGER);
CREATE TABLE prices (market TEXT, item INTEGER, at INTEGER, min_unit INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, p5 INTEGER, p20 INTEGER, vel INTEGER, PRIMARY KEY (market, item, at));
CREATE TABLE feed (market TEXT, item INTEGER, ref INTEGER, ref7 INTEGER, last INTEGER, p5 INTEGER, qty INTEGER, listings INTEGER, sellers INTEGER, scans INTEGER, contributors INTEGER, at INTEGER, history TEXT, vel INTEGER, PRIMARY KEY (market, item));
CREATE TABLE ledger (id TEXT PRIMARY KEY, install TEXT, seq INTEGER, t INTEGER, char TEXT, kind TEXT, item INTEGER, qty INTEGER, copper INTEGER, who TEXT, own INTEGER, json TEXT);
INSERT INTO scans VALUES ('M:1', 'M', 1800000000, 'Corwin', 1, 0, 0, 1, 1);
INSERT INTO scan_rows VALUES ('M:1', 2589, 20, 3000, 0, 0, 3, 0);
INSERT INTO prices VALUES ('M', 2589, 1800000000, 150, 20, 1, 2, 150, 150, NULL);
INSERT INTO feed VALUES ('M', 2589, 140, 145, 150, 150, 20, 1, 2, 3, 2, 1800000000, '0:140:20', 50);
INSERT INTO ledger VALUES ('P:1', 'P', 1, 1800000000, 'W', 'ah_posted', 2589, 1, 100, NULL, 0, '{}');
''')
            db.commit()
            db.close()
            db = store.connect(path)
            self.assertEqual(db.execute('SELECT item, typeof(item) FROM scan_rows').fetchone(), ('2589', 'text'))
            self.assertEqual(db.execute('SELECT item, typeof(item), lvl FROM prices').fetchone(), ('2589', 'text', None))
            self.assertEqual(db.execute('SELECT item, typeof(item), low7 FROM feed').fetchone(), ('2589', 'text', None))
            self.assertEqual(db.execute('SELECT item, typeof(item) FROM ledger').fetchone(), ('2589', 'text'))
            self.assertEqual(store.feed_prices(db, 'M')['2589']['ref'], 140)
            self.assertEqual(store.latest_prices(db, 'M')['2589']['p5'], 150)
            db.close()


if __name__ == '__main__':
    unittest.main()
