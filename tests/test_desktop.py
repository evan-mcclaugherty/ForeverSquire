"""SavedVariables parsing, the SQLite import of the addon's scans, and the feed (Data/Feed.lua) round trip."""
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from forever import savedvars, store, sync  # noqa: E402

NOW = int(time.time())
# ArthasForever2's saved file as the game writes it: its scans wait in ArthasForever2DB.scans.
SAMPLE_TEMPLATE = r'''
ArthasForever2DB = {
["scans"] = { ["v"] = 1, ["scans"] = { { ["id"] = "US:Normal:Alliance:1762300200", ["market"] = "US:Normal:Alliance", ["at"] = 1762300200, ["by"] = "Corwin Idlewood-Normal", ["n"] = 2, ["rows"] = { "2589,20,3000,2500,0,3,0", "2589,5,500,400,0,2,0" } } } },
["facts"] = {},
}
'''
SAMPLE = SAMPLE_TEMPLATE.replace('1762300200', str(NOW))


def game_with_addon(tmp):
    """A game folder with the addon installed (so its feed is written) and an account's saved folder."""
    game = Path(tmp) / '_forever_'
    addon = game / 'Interface' / 'AddOns' / 'ArthasForever2'
    (addon / 'Data').mkdir(parents=True)
    (addon / 'ArthasForever2.toc').write_text('## Title: Arthas Forever 2\n## Version: 2.0.0\n')
    (game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables').mkdir(parents=True)
    return game, game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ArthasForever2.lua'


def feed(game):
    return savedvars.load_text((game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']


@unittest.skipIf(savedvars.LuaRuntime is None, 'lupa (Lua 5.1) is required')
class DesktopTests(unittest.TestCase):
    def test_parse_saved_variables(self):
        data = savedvars.load_text(SAMPLE)
        scans = data['ArthasForever2DB']['scans']['scans']
        self.assertEqual(scans[0]['by'], 'Corwin Idlewood-Normal')
        self.assertEqual(scans[0]['rows'][1], '2589,5,500,400,0,2,0')

    def test_saved_variables_cannot_reach_the_system(self):
        with self.assertRaises(Exception):
            savedvars.load_text('x = os.getenv("PATH")')
        with self.assertRaises(Exception):
            savedvars.load_text('x = loadstring("return 1")()')

    def test_import_and_round_trip(self):
        with tempfile.TemporaryDirectory() as tmp:
            game, saved = game_with_addon(tmp)
            saved.write_text(SAMPLE)
            dbpath = Path(tmp) / 'f.sqlite3'
            log = []
            # No server address: the test never talks to the live server.
            cfg = {'contributor': 'testtoken'}
            sync.run_once(game, dbpath, log=log.append, cfg=cfg)
            db = store.connect(dbpath)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows').fetchone()[0], 2)
            self.assertEqual(db.execute("SELECT min_unit, qty FROM prices WHERE item='2589'").fetchone(), (100, 25))
            data = feed(game)
            self.assertEqual(data['importedScans'], ['US:Normal:Alliance:%d' % NOW])
            self.assertEqual(data['prices']['US:Normal:Alliance']['2589']['ref'], 100)
            # A second run with the file unchanged imports nothing more.
            sync.run_once(game, dbpath, log=log.append, cfg=cfg)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows').fetchone()[0], 2)
            self.assertEqual(feed(game)['importedScans'], ['US:Normal:Alliance:%d' % NOW])
            self.assertFalse((game / 'Interface' / 'AddOns' / 'ArthasForever').exists())   # OTHER-02c: no old Data.lua
            db.close()

    def test_a_run_away_scan_is_not_imported_and_a_huge_file_is_left_alone(self):
        # A scan with more rows than any house holds (the addon's loop gone wrong) is skipped; the sane one beside it imports.
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 'r.sqlite3')
            rows = ['2589,20,3000,2500,0,3,0'] * 5
            saved = {'ArthasForever2DB': {'scans': {'v': 1, 'scans': [
                {'id': 'M:1', 'market': 'M', 'at': NOW, 'by': 'x', 'n': 37495361, 'rows': rows, 'partial': True},     # the count says run-away
                {'id': 'M:2', 'market': 'M', 'at': NOW - 100, 'by': 'x', 'n': 2, 'rows': rows[:2]},
                {'id': 'M:3', 'market': 'M', 'at': NOW - 200, 'by': 'x', 'n': 5, 'rows': rows}]}}}                    # the rows say so, under a low cap
            old = store.MAX_SCAN_ROWS
            try:
                store.MAX_SCAN_ROWS = 4
                imported, _ = store.import_saved(db, sync.new_addon_scans(saved), now=NOW)
            finally:
                store.MAX_SCAN_ROWS = old
            self.assertEqual(imported, ['M:2'])
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows').fetchone()[0], 2)
            db.close()
        # A saved file past the size cap is not even parsed (parsing an 886 MB one took 8 GB); it is retried once the addon has trimmed it.
        with tempfile.TemporaryDirectory() as tmp:
            game, saved = game_with_addon(tmp)
            saved.write_text(SAMPLE)
            dbpath = Path(tmp) / 'f.sqlite3'
            log = []
            old = sync.MAX_SAVED_BYTES
            try:
                sync.MAX_SAVED_BYTES = 100
                sync.run_once(game, dbpath, log=log.append, cfg={'contributor': 'testtoken'})
            finally:
                sync.MAX_SAVED_BYTES = old
            self.assertTrue(any('skipped ArthasForever2.lua' in l and 'run-away scan' in l for l in log), log)
            db = store.connect(dbpath)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows').fetchone()[0], 0)
            self.assertIsNone(db.execute('SELECT 1 FROM imports').fetchone())
            db.close()
            sync.run_once(game, dbpath, log=log.append, cfg={'contributor': 'testtoken'})     # trimmed: imported now
            db = store.connect(dbpath)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows').fetchone()[0], 2)
            db.close()


OLD, HOUSE = 'US:Forever:Alliance', 'US:CAMWOW US2 Realm 3 PvE:Alliance'


def game_with_squire(tmp):
    """A game folder with ForeverSquire installed (its PriceData.lua the install's placeholder) and an account's saved folder."""
    game = Path(tmp) / '_forever_'
    addon = game / 'Interface' / 'AddOns' / 'ForeverSquire'
    (addon / 'Data').mkdir(parents=True)
    (addon / 'ForeverSquire.toc').write_text('## Title: ForeverSquire\n')
    (addon / 'Data' / 'PriceData.lua').write_text('local _, FS = ...\nFS.PriceData = nil\n')
    (game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables').mkdir(parents=True)
    return game, game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ForeverSquire.lua'


class HouseRealmTests(unittest.TestCase):
    """DATA-27 (12-04): the realm Forever's market is the CAMWOW realm's house in the app too (AH-71's Game.HOUSE_REALM)."""
    def test_the_market_key(self):
        self.assertEqual(store.market_key(OLD), HOUSE)
        self.assertEqual(store.market_key('US:Forever:Horde'), 'US:CAMWOW US2 Realm 3 PvE:Horde')
        for m in (HOUSE, 'US:Normal:Alliance', 'M', None):
            self.assertEqual(store.market_key(m), m)

    def test_a_scan_and_a_feed_of_the_old_key_are_filed_under_the_house(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 'h.sqlite3')
            saved = {'ArthasForeverScans': {'v': 1, 'scans': [{'id': 'F:1', 'market': OLD, 'at': NOW, 'n': 1, 'rows': ['2589,20,3000,0,0,3,0']}]}}
            store.import_saved(db, saved, now=NOW)
            self.assertEqual(db.execute('SELECT DISTINCT market FROM scans').fetchall(), [(HOUSE,)])
            self.assertEqual(db.execute('SELECT DISTINCT market FROM prices').fetchall(), [(HOUSE,)])
            store.save_feed(db, {'market': OLD, 'at': NOW, 'items': {'2589': {'ref': 470, 'at': NOW}}}, etag='"e"')
            self.assertEqual(db.execute('SELECT market, ref FROM feed').fetchall(), [(HOUSE, 470)])
            # The server is asked for the house's feed only, whichever key the markets carry.
            import json
            from unittest import mock
            asked = []

            def fetch(url, headers=None, cfg=None):
                asked.append(url)
                return 200, {'ETag': '"t"'}, json.dumps({'schema': 2, 'market': HOUSE, 'items': {'2589': {'ref': 480, 'at': NOW}}}).encode()
            with mock.patch.object(sync, '_fetch', fetch):
                meta = sync.download(db, {'feed': 'http://x/api', 'contributor': 't'}, {OLD, HOUSE}, log=lambda *_: None)
            self.assertEqual((len(asked), set(meta)), (1, {HOUSE}))
            self.assertIn('CAMWOW', asked[0])
            # ForeverSquire's prices carry no block of the old key's own.
            from forever import squire_prices
            text = squire_prices.text({OLD: {'2589': {'ref': 1, 'at': NOW}}, HOUSE: {'2589': {'ref': 2, 'at': NOW}}})
            self.assertNotIn('["%s"]' % OLD, text)
            self.assertIn('["%s"]' % HOUSE, text)
            db.close()

    def test_the_old_keys_rows_move_to_the_house_once(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'm.sqlite3'
            db = store.connect(path)
            t0 = 1_800_000_000
            # A scan under each key an hour apart, one house: the Linen gone between them was bought.
            db.executemany('INSERT INTO scans (id, market, at, by, n, partial, ms, imported, uploaded) VALUES (?,?,?,?,?,0,0,1,1)',
                           [('F:1', OLD, t0, 'x', 2), ('C:1', HOUSE, t0 + 3600, 'x', 1)])
            db.executemany('INSERT INTO scan_rows VALUES (?,?,?,?,?,?,?,?)',
                           [('F:1', '2589', 1, 500, 0, 0, 4, 0), ('F:1', '2770', 1, 900, 0, 0, 4, 0), ('C:1', '2770', 1, 900, 0, 0, 4, 0)])
            db.executemany('INSERT INTO prices (market, item, at, min_unit, qty, listings) VALUES (?,?,?,?,?,?)',
                           [(OLD, '2589', t0, 500, 1, 1), (OLD, '2770', t0, 900, 1, 1),
                            (OLD, '2770', t0 + 3600, 1, 1, 1), (HOUSE, '2770', t0 + 3600, 900, 1, 1)])   # the same second under both
            db.execute("INSERT INTO sales VALUES (?, '2589', 1, 500, ?, 'F:0')", (OLD, t0 - 3600))
            db.execute("INSERT INTO sales_pairs VALUES ('F:0', 'F:1', ?, ?, 3600, 1)", (OLD, t0 - 3600))
            db.executemany('INSERT INTO feed (market, item, ref) VALUES (?, ?, ?)', [(OLD, '2589', 400), (HOUSE, '2589', 450)])
            db.executemany('INSERT INTO feed_meta (market, at) VALUES (?, ?)', [(OLD, t0), (HOUSE, t0)])
            db.commit()
            db.close()
            db = store.connect(path)                                            # the app's next start
            for table in ('scans', 'prices', 'sales', 'sales_pairs', 'feed', 'feed_meta'):
                self.assertEqual(db.execute(f'SELECT COUNT(*) FROM {table} WHERE market=?', (OLD,)).fetchone()[0], 0, table)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scans WHERE market=?', (HOUSE,)).fetchone()[0], 2)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM prices WHERE market=?', (HOUSE,)).fetchone()[0], 3)
            self.assertEqual(db.execute("SELECT min_unit FROM prices WHERE market=? AND item='2770' AND at=?", (HOUSE, t0 + 3600)).fetchone(), (900,))
            self.assertEqual(db.execute('SELECT market, ref FROM feed').fetchall(), [(HOUSE, 450)])
            # The house's sales are read again in one order, the pair across the two keys among them.
            self.assertEqual(db.execute('SELECT COUNT(*) FROM sales_pairs').fetchone()[0], 0)
            old = store.SALES_FULL
            try:
                store.SALES_FULL = 1
                self.assertEqual(store.infer_sales(db, budget=10), 1)
            finally:
                store.SALES_FULL = old
            self.assertEqual(store.sales_summary(db, HOUSE)['2589']['sales7'], 1)
            db.close()
            db = store.connect(path)                                            # once: nothing moves again
            self.assertEqual(store.file_aliased_markets(db), [])
            self.assertEqual(db.execute('SELECT COUNT(*) FROM sales').fetchone()[0], 1)
            db.close()


class PriceDataWriteTests(unittest.TestCase):
    """DATA-28 (12-04): Data/PriceData.lua is rewritten only when what it says changed, its stamps aside."""
    def test_written_once_then_left_alone_until_a_price_changes(self):
        from forever import squire_prices
        with tempfile.TemporaryDirectory() as tmp:
            game, _ = game_with_squire(tmp)
            db = store.connect(Path(tmp) / 'p.sqlite3')
            scan = {'id': 'S:1', 'market': 'M', 'at': NOW - 600, 'n': 1, 'rows': ['2589,20,3000,0,0,3,0']}
            store.import_saved(db, {'ArthasForeverScans': {'v': 1, 'scans': [scan]}}, now=NOW)
            log = []
            out = squire_prices.maybe_write(game, db, {'M'}, False, log.append)            # the placeholder: written
            self.assertIsNotNone(out)
            first = out.read_bytes()
            self.assertIn(b'["M"]', first)
            self.assertIsNone(squire_prices.maybe_write(game, db, {'M'}, True, log.append))  # nothing new: left alone
            self.assertEqual(out.read_bytes(), first)
            self.assertIn('ForeverSquire: PriceData.lua unchanged, not rewritten', log)
            scan2 = dict(scan, id='S:2', at=NOW - 60, rows=['2589,20,2000,0,0,3,0'])
            store.import_saved(db, {'ArthasForeverScans': {'v': 1, 'scans': [scan2]}}, now=NOW)
            self.assertIsNotNone(squire_prices.maybe_write(game, db, {'M'}, True, log.append))
            self.assertNotEqual(out.read_bytes(), first)
            db.close()

    def test_only_the_stamps_are_set_aside(self):
        from forever import squire_prices
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / 'PriceData.lua'
            rows = {'M': {'2589': {'ref': 100, 'at': NOW}}}
            path.write_text(squire_prices.text(rows, now=1), encoding='utf-8')
            self.assertTrue(squire_prices.same_text(path, squire_prices.text(rows, now=2)))
            self.assertFalse(squire_prices.same_text(path, squire_prices.text({'M': {'2589': {'ref': 101, 'at': NOW}}}, now=1)))
            self.assertFalse(squire_prices.same_text(Path(tmp) / 'none.lua', squire_prices.text(rows)))


SQUIRE_SAVED = r'''
ForeverSquireDB = {
["modules"] = {
  ["Auction"] = { ["account"] = { ["scans"] = { ["v"] = 1, ["scans"] = {
    { ["id"] = "US:Forever:Alliance:T0", ["market"] = "US:Forever:Alliance", ["at"] = T0, ["by"] = "Corwin Farstride-Forever", ["n"] = 1, ["rows"] = { "2589,20,3000,2500,0,3,0" } } } } } },
  ["Mail"] = { ["logs"] = { ["sales"] = {
    { ["ev"] = "sold", ["name"] = "Linen Cloth", ["count"] = 20, ["gross"] = 3000, ["net"] = 2950, ["fee"] = 150, ["deposit"] = 100, ["at"] = T1, ["char"] = "Corwin Farstride-Forever", ["sender"] = "Alliance Auction House" },
    { ["ev"] = "sold", ["name"] = "Linen Cloth", ["count"] = 20, ["gross"] = 3000, ["net"] = 0, ["fee"] = 150, ["deposit"] = 100, ["at"] = T1R, ["char"] = "Corwin Farstride-Forever", ["sender"] = "Alliance Auction House" },
    { ["ev"] = "sold", ["name"] = "Linen Cloth", ["count"] = 5, ["gross"] = 600, ["net"] = 590, ["fee"] = 30, ["deposit"] = 20, ["at"] = T2, ["char"] = "Corwin Farstride-Forever", ["sender"] = "Alliance Auction House" },
    { ["ev"] = "sold", ["name"] = "Linen Cloth", ["count"] = 5, ["gross"] = 600, ["net"] = 590, ["fee"] = 30, ["deposit"] = 20, ["at"] = T2, ["char"] = "Corwin Farstride-Forever", ["sender"] = "Alliance Auction House" },
  } } },
  ["Gold"] = { ["chars"] = { ["Corwin Farstride-Forever"] = { ["log"] = {
    { ["t"] = T1, ["d"] = 2950, ["p"] = 500, ["src"] = "house" },
    { ["t"] = T1, ["d"] = 2950, ["p"] = 500, ["src"] = "house" },
    { ["t"] = T2, ["d"] = -120, ["p"] = 560, ["src"] = "trainer" },
  } } } },
  ["Characters"] = { ["chars"] = { ["Corwin Farstride-Forever"] = { ["name"] = "Corwin Farstride", ["realm"] = "Forever", ["key"] = "Corwin Farstride-Forever",
    ["level"] = 25, ["money"] = 19619, ["side"] = "A", ["class"] = "HUNTER", ["at"] = T2,
    ["bags"] = { [0] = { ["size"] = 16, ["items"] = { { ["item"] = "3030", ["count"] = 200 }, { ["item"] = "3030", ["count"] = 150 } } } },
    ["bank"] = { [6] = { ["size"] = 28, ["items"] = { [3] = { ["item"] = "2589", ["count"] = 7 } } }, ["slots"] = { ["owned"] = 1 } } } } },
} }
'''


@unittest.skipIf(savedvars.LuaRuntime is None, 'lupa (Lua 5.1) is required')
class SquireRecordsTests(unittest.TestCase):
    """DATA-29 (12-04): ForeverSquire's house sales, gold logs and characters reach the app's ledger and characters."""
    def test_its_records_import_once_and_the_money_report_reads_them(self):
        import datetime
        import io
        import os
        from contextlib import redirect_stdout
        from forever import money_report
        t1 = int(datetime.datetime(2026, 12, 3, 20, 0).timestamp())                  # 8 pm on this PC's clock
        t2 = t1 + 60
        with tempfile.TemporaryDirectory() as tmp:
            game, saved = game_with_squire(tmp)
            # T1R: the T1 invoice booked again 5 s on, its gold already taken (net 0): not a sale. T2: two alike invoices
            # of one read, each a sale. Two alike gold changes in one second are two.
            saved.write_text(SQUIRE_SAVED.replace('T0', str(NOW - 600)).replace('T1R', str(t1 + 5)).replace('T1', str(t1)).replace('T2', str(t2)))
            dbpath = Path(tmp) / 'f.sqlite3'
            log = []
            sync.run_once(game, dbpath, log=log.append, cfg={'contributor': 'testtoken'})
            self.assertIn('ForeverSquire records: 3 house sale(s), 3 gold change(s), 1 character(s)', log)
            db = store.connect(dbpath)
            sales = db.execute("SELECT char, t, qty, copper, json FROM ledger WHERE kind='ah_sale' ORDER BY copper, t").fetchall()
            self.assertEqual([s[:4] for s in sales], [('Corwin Farstride-Forever', t2, 5, 600)] * 2 + [('Corwin Farstride-Forever', t1, 20, 3000)])
            import json
            self.assertEqual({k: json.loads(sales[2][4])[k] for k in ('fee', 'deposit', 'net')}, {'fee': 150, 'deposit': 100, 'net': 2950})
            self.assertEqual(db.execute("SELECT t, copper FROM ledger WHERE kind='gold' ORDER BY t").fetchall(), [(t1, 2950), (t1, 2950), (t2, -120)])
            self.assertEqual(db.execute("SELECT name, realm, faction, level, money, seen FROM chars").fetchall(),
                             [('Corwin Farstride', 'Forever', 'Alliance', 25, 19619, t2)])
            self.assertEqual(store.liquid_gold(db), 19619)
            self.assertEqual({k: v for k, v in store.holdings(db).items()}, {'3030': 350, '2589': 7})
            # Its scan is the house's (DATA-27), and PriceData.lua carries the house's block only.
            self.assertEqual(db.execute('SELECT market FROM scans').fetchall(), [(HOUSE,)])
            price_file = game / 'Interface' / 'AddOns' / 'ForeverSquire' / 'Data' / 'PriceData.lua'
            written = price_file.read_text(encoding='utf-8')
            self.assertIn('["%s"]' % HOUSE, written)
            self.assertNotIn('["%s"]' % OLD, written)
            before = price_file.read_bytes()
            db.close()
            # The file saved again with nothing new: nothing booked twice, PriceData.lua left alone (DATA-28).
            os.utime(saved, (NOW + 5, NOW + 5))
            log.clear()
            sync.run_once(game, dbpath, log=log.append, cfg={'contributor': 'testtoken'})
            self.assertFalse(any(l.startswith('ForeverSquire records') for l in log), log)
            self.assertIn('ForeverSquire: PriceData.lua unchanged, not rewritten', log)
            self.assertEqual(price_file.read_bytes(), before)
            db = store.connect(dbpath)
            self.assertEqual(db.execute('SELECT COUNT(*) FROM ledger').fetchone()[0], 6)
            # The read-out: per day and character, the house sales, their cut and the gold by where it came from.
            per = money_report.report(db, days=7, now=t2 + 3600)
            self.assertEqual(per, {(datetime.date(2026, 12, 3), 'Corwin Farstride-Forever'):
                                   {'sales': 3, 'gross': 4200, 'cut': 210, 'gold': {'house': 5900, 'trainer': -120}}})
            text = money_report.text(per)
            self.assertIn('Corwin Farstride  ', text)
            self.assertIn('house sales 3 for 42s (cut 2s 10c)', text)
            self.assertIn('gold +57s 80c: house +59s, trainer -1s 20c', text)
            db.close()
            out = io.StringIO()
            with redirect_stdout(out):
                self.assertEqual(money_report.main([str(dbpath), '--days', '3'], now=t2), 0)
            self.assertIn('Reading a copy of', out.getvalue())
            self.assertIn('All characters', out.getvalue())
            self.assertEqual(money_report.gold(-10203), '-1g 2s 3c')

    def test_a_log_trimmed_from_its_front_adds_only_what_is_new(self):
        with tempfile.TemporaryDirectory() as tmp:
            db = store.connect(Path(tmp) / 'l.sqlite3')
            g = {'t': 1_800_000_000, 'd': 577, 'p': 900, 'src': 'vendor'}
            s = {'ev': 'sold', 'name': 'Red Woolen Bag', 'count': 1, 'gross': 1890, 'net': 2216, 'fee': 94, 'at': 1_800_000_000, 'char': 'W-R'}
            self.assertEqual(store.import_squire(db, {'sales': [s, s, s], 'gold': {'W-R': [g, g, g]}}), (3, 3, 0))
            self.assertEqual(store.import_squire(db, {'sales': [s, s], 'gold': {'W-R': [g, g]}}), (0, 0, 0))     # the oldest trimmed
            later = dict(g, t=g['t'] + 9)
            self.assertEqual(store.import_squire(db, {'sales': [s, s], 'gold': {'W-R': [g, g, later]}}), (0, 1, 0))
            # A booking with no gold in it and no paid twin beside it is the only record of that sale: kept.
            lone = dict(s, name='Linen Cloth', net=0, at=s['at'] + 500)
            self.assertEqual(store.import_squire(db, {'sales': [lone]})[0], 1)
            db.close()


if __name__ == '__main__':
    unittest.main()
