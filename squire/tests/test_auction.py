"""Auction (squire/spec/gold.md): the full scan of the house (ArthasForever2's AH-32..AH-39 and Q-AH quirks): when it
starts, the list read a slice a frame, the record in the shape the app imports, and what the saved file keeps."""
import sys
import unittest

from harness import NO_POTION_BUYS, ROOT, SquireCase, toc_field

sys.path.insert(0, str(ROOT))
from forever import store, sync          # noqa: E402

MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
EPOCH = 1795900000                       # fake.epoch: time() at login
LINEN = "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}"
MONKEY = '|cff1eff00|Hitem:15211:0:0:0:0:0:-12:0|h[Militant Shortsword of the Monkey]|h|r'
POSTER = '''
local _, FS = ...
FS.test = {work = 'waiting'}
FS.module('Poster', {}):answer('houseWork', function() return FS.test.work end)
'''


class Base(SquireCase):
    extra = None
    saved = None
    before = ''

    def setUp(self):
        self.s = self.make(saved=self.saved)
        self.s.run(NO_POTION_BUYS)
        self.s.run(self.before)
        if self.extra:
            self.s.module(self.extra)
        self.s.login()
        self.s.advance(1)

    def open(self):
        self.s.run('fake.openHouse()')

    def close(self):
        self.s.run('fake.closeHouse()')

    def asked(self):
        return self.s.ev('fake.house.asked')

    def debug(self):
        return self.s.pyev("NS.ask('Auction', 'debug')")

    def scans(self):
        return self.s.pyev("NS.ask('Auction', 'scans')") or []

    def book(self):
        return self.s.pyev('ForeverSquireDB.modules.Auction.account.scanState')

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])

    def need(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Auction' and n['key'] == 'scan':
                return n['need']
        return None

    def full_scan(self, rows=3):
        self.s.run(f'fake.house.fill({rows})')
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.run('fake.house.send()')
        self.s.frame(3)

    def healthy(self):
        self.assertEqual(self.s.ev("NS.state('Auction')"), 'ready')
        self.assertEqual(self.s.pyev('NS.errors'), [])


class WhenItStartsTests(Base):
    def test_it_starts_when_the_house_opens_after_its_first_beat(self):
        self.open()
        self.s.advance(1.5)
        self.assertEqual(self.asked(), 0)                              # the house builds its checks first
        self.s.advance(1.5)
        self.assertEqual(self.asked(), 0)                              # AH-33a: and reads them again
        self.s.advance(4)
        self.assertEqual(self.asked(), 1)
        self.assertTrue(self.s.ev("NS.ask('Auction', 'scanning')"))
        self.assertIn('Scanning the house: about 5 min. Stay to finish it, or go: it scans on a later visit.', self.chat())
        self.assertTrue(self.need()['words'].startswith('Scan: the house is sending its list, 0:0'))   # AH-37

    def test_a_neutral_house_is_never_scanned(self):
        self.s.run("fake.windows.auction = true; fake.npc(8661, 'Auctioneer Beardo'); fake.fire('AUCTION_HOUSE_SHOW')")
        self.s.advance(5)
        self.assertEqual(self.asked(), 0)
        self.assertIsNone(self.s.pyev("NS.ask('Auction', 'status')"))

    def test_the_house_answers_one_scan_in_15_minutes_even_across_a_reload(self):
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.assertEqual(self.asked(), 1)
        self.close()                                                   # still waiting: nothing kept
        self.assertIn('The scan stopped with the house closed; it scans on a later visit.', self.chat())
        self.assertEqual(self.scans(), [])
        saved = self.s.logout()
        s2 = self.make(saved=saved)
        s2.run('fake.epoch = fake.epoch + 300')                        # five minutes later
        s2.login()
        s2.run('fake.openHouse()')
        s2.advance(5)
        self.assertEqual(s2.ev('fake.house.asked'), 0)                 # Q-AH-05
        self.assertEqual(s2.pyev("NS.ask('Auction', 'status')")['text'], 'Next scan in 10 min')
        s2.advance(601, dt=1)
        self.assertEqual(s2.ev('fake.house.asked'), 1)

    def test_then_hourly_while_the_house_stays_open(self):
        self.full_scan()
        self.close()
        self.s.advance(1800, dt=1)
        self.open()
        self.s.advance(5)
        self.assertEqual(self.asked(), 1)                              # half an hour: not due
        self.assertEqual(self.s.pyev("NS.ask('Auction', 'status')")['text'], 'Scanned 30 min ago; next in 30 min')
        self.s.advance(1810, dt=1)
        self.assertEqual(self.asked(), 2)

    def test_an_unanswered_scan_stops_after_ten_minutes(self):
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.advance(601, dt=1)
        self.assertFalse(self.s.ev("NS.ask('Auction', 'scanning')"))
        self.assertIn('The house sent no list in 10 minutes, so the scan stopped', self.chat())
        self.assertEqual(self.asked(), 1)
        self.healthy()


class HouseWorkTests(Base):
    extra = POSTER

    def test_it_waits_for_a_press_due_here_or_90_seconds_of_quiet(self):
        self.open()
        self.s.advance(10)
        self.assertEqual(self.asked(), 0)
        self.assertEqual(self.s.pyev("NS.ask('Auction', 'status')")['text'], 'Scan after the selling and buying here')
        self.s.advance(85)
        self.assertEqual(self.asked(), 1)                              # AH-33: 90 s with no press

    def test_work_in_flight_holds_it(self):
        self.s.run("NS.test.work = 'busy'")
        self.open()
        self.s.advance(120, dt=0.5)
        self.assertEqual(self.asked(), 0)
        self.s.run('NS.test.work = nil')
        self.s.advance(3)
        self.assertEqual(self.asked(), 1)

    def test_his_own_use_of_the_house_window_holds_it_8_seconds(self):
        self.s.run('NS.test.work = nil')
        self.open()
        self.s.advance(1)
        self.s.run("fake.house.stack = 'Interface/AddOns/Blizzard_AuctionHouseUI/Blizzard_AuctionHouseFrame.lua'; "
                   "C_AuctionHouse.SendSearchQuery()")
        self.s.advance(6)
        self.assertEqual(self.asked(), 0)                              # AH-40
        self.s.advance(4)
        self.assertEqual(self.asked(), 1)


class BlockedTests(Base):
    before = 'fake.house.block = true'

    def test_a_refused_request_waits_for_his_press_from_then_on(self):
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.assertEqual(self.asked(), 1)
        self.assertFalse(self.s.ev("NS.ask('Auction', 'scanning')"))
        self.assertTrue(self.book()['pressOnly'])                       # Q-SEC-02
        self.assertEqual(self.book()['asked'], [])                       # the house was never really asked
        self.assertEqual(self.need()['words'], 'Scan the house')
        self.s.run('fake.house.block = false')
        self.s.advance(3)
        self.assertEqual(self.asked(), 1)                              # never again from the timer
        self.s.run("NS.bus.publish('Director.pressed', 'Auction', 'scan')")
        self.assertEqual(self.asked(), 2)
        self.assertTrue(self.s.ev("NS.ask('Auction', 'scanning')"))
        self.healthy()


class ReadingTests(Base):
    before = 'fake.house.rowMs = 0.025'                               # 400 rows in a 10 ms slice (Q-AH-08)

    def test_the_list_is_read_a_slice_a_frame(self):
        self.s.run('fake.house.fill(1000)')
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.run('fake.house.send()')
        self.s.frame(1)
        read = self.debug()['scan']['i']
        self.assertTrue(0 < read < 1000, read)                         # Q-AH-08
        self.assertTrue(self.need()['words'].startswith('Scan: reading'))
        self.s.frame(4)
        self.assertEqual([s['n'] for s in self.scans()], [1000])
        self.assertIn('Scan done: 1,000 listings in', self.chat())
        self.s.frame(2)
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)          # no reading left
        self.assertIsNone(self.need())

    def test_a_list_event_mid_read_never_starts_it_over(self):
        self.s.run('fake.house.fill(1000)')
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.run('fake.house.send()')
        for _ in range(5):                                             # Q-AH-07
            self.s.frame(1)
            self.s.run('fake.house.send()')
        self.s.frame(3)
        self.assertEqual([s['n'] for s in self.scans()], [1000])

    def test_closing_the_house_mid_read_keeps_what_was_read(self):
        self.s.run('fake.house.fill(1000)')
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.run('fake.house.send()')
        self.s.frame(1)
        self.close()                                                   # Q-AH-12
        self.s.advance(5)
        got = self.scans()
        self.assertEqual(len(got), 1)
        self.assertTrue(got[0]['partial'])
        self.assertTrue(0 < got[0]['n'] < 1000)
        self.assertEqual(self.book()['last'], [])                      # a partial scan is not the last full one
        self.s.advance(3)                                              # BAG-18a: the bags' clean-up tries 2 s and 5 s on
        self.assertEqual(self.s.ev('fake.liveTimers()'), 0)            # nothing left running
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)
        self.healthy()

    def test_a_list_past_the_cap_is_not_a_market(self):
        self.s.run("for m in NS.each() do if m.name == 'Auction' then m.MAX_ROWS = 10 end end")   # 500,000 in play
        self.s.run('fake.house.fill(30)')
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.run('fake.house.send()')
        self.s.frame(3)
        self.assertEqual(self.scans(), [])                             # Q-AH-07: nothing kept
        self.assertIn('Scan abandoned: the list passed 10 rows and never ended. Nothing was kept.', self.chat())
        self.healthy()


class RecordTests(Base):
    before = LINEN

    def test_the_record_is_what_the_app_imports(self):
        self.s.run("fake.house.rows = {"
                   "{id = 2589, count = 20, buyout = 2000, minBid = 1500, left = 3}, "
                   f"{{id = 15211, count = 1, buyout = 50000, minBid = 40000, left = 2, link = '{MONKEY}', owner = 'Corwin-CAMWOW'}}, "
                   f"{{id = 15211, count = 1, buyout = 52000, minBid = 40000, bid = 41000, left = 2, link = '{MONKEY}', owner = 'Someone'}}, "
                   "{name = 'no id'}}")
        self.open()
        self.s.advance(7)                                              # AH-33a: after the checks' second read
        self.s.run('fake.house.send()')
        self.s.frame(2)
        [scan] = self.scans()
        self.assertEqual(set(scan), {'v', 'id', 'market', 'at', 'by', 'n', 'rows', 'packed', 'sellers', 'items', 'ms', 'build'})
        self.assertEqual((scan['v'], scan['market'], scan['n'], scan['build']), (2, MARKET, 3, toc_field('Version')))
        self.assertEqual(scan['id'], f"{MARKET}:{scan['at']}")
        self.assertTrue(abs(scan['at'] - EPOCH) < 10)
        self.assertRegex(scan['by'], r'^[0-9a-f]{16}$')                 # the install's token, never a name
        self.assertEqual(scan['rows'], ['2589,20,2000,1500,0,3,0\n'                    # DATA-30: packed
                                        '15211:-12,1,50000,40000,0,2,1\n'     # his own listing (Q-AH-26)
                                        '15211:-12,1,52000,40000,41000,2,0'])
        self.assertEqual(scan['sellers'], {'15211:-12': 2})
        self.assertEqual(scan['items']['2589'], {'lvl': 0, 'ilvl': 5, 'q': 1, 'cls': 7, 'sub': 5})
        self.assertIn(15211, self.s.pyev('fake.itemAsks'))              # asked for as the row went by
        # the app's own import of it
        saved = {'ForeverSquireDB': self.s.pyev('ForeverSquireDB')}
        [got] = sync.squire_scans(saved)['ArthasForeverScans']['scans']
        self.assertEqual([store.parse_row(r) for r in got['rows']],
                         [['2589', 20, 2000, 1500, 0, 3, 0], ['15211:-12', 1, 50000, 40000, 0, 2, 1],
                          ['15211:-12', 1, 52000, 40000, 41000, 2, 0]])
        db = store.connect(':memory:')
        imported, _ = store.import_saved(db, sync.squire_scans(saved), now=scan['at'])
        self.assertEqual(imported, [scan['id']])
        self.assertEqual(db.execute('SELECT market, n, partial, v, build FROM scans').fetchall(), [(MARKET, 3, 0, 2, toc_field('Version'))])
        self.assertEqual(db.execute("SELECT q, cls FROM prices WHERE item='2589'").fetchall(), [(1, 7)])
        self.assertEqual(db.execute("SELECT sellers FROM prices WHERE item='15211:-12'").fetchall(), [(2,)])
        book = self.book()
        self.assertEqual(book['last'], {MARKET: scan['at']})
        self.assertEqual(book['stats'][MARKET]['n'], 3)


class PackTests(Base):
    """DATA-30 (12-06): the game loads no saved file past 262,143 distinct strings and numbers, and one string a listing
    put a full scan at 154,000 of them: a saved scan's listings are packed, in strings the game is known to round-trip."""
    before = LINEN

    def test_a_big_scan_is_saved_in_a_few_strings_and_the_app_gets_every_listing(self):
        self.full_scan(rows=2000)
        [scan] = self.scans()
        self.assertEqual(scan['n'], 2000)
        self.assertTrue(scan['packed'])
        chunks = scan['rows']
        self.assertTrue(3 <= len(chunks) <= 10, len(chunks))
        self.assertTrue(all(len(c) <= 16000 for c in chunks))
        [got] = sync.squire_scans({'ForeverSquireDB': self.s.pyev('ForeverSquireDB')})['ArthasForeverScans']['scans']
        self.assertEqual(len(got['rows']), 2000)
        self.assertTrue(all(store.parse_row(r) for r in got['rows']))
        db = store.connect(':memory:')
        imported, _ = store.import_saved(db, sync.squire_scans({'ForeverSquireDB': self.s.pyev('ForeverSquireDB')}),
                                         now=scan['at'])
        self.assertEqual(imported, [scan['id']])
        self.assertEqual(db.execute('SELECT n FROM scans').fetchone(), (2000,))
        self.assertEqual(db.execute('SELECT COUNT(*) FROM scan_rows').fetchone(), (2000,))
        self.healthy()


class OldScanTests(Base):
    """DATA-30: a scan saved before the packing is packed at the load."""
    saved = None

    def setUp(self):
        self.saved = saved_with([{'id': 'OLD', 'at': EPOCH - 100, 'n': 3,
                                  'rows': ['2589,1,100,100,0,3,0', '2589,2,200,150,0,3,0', '2590,1,50,40,0,2,0']}])
        super().setUp()

    def test_it_is_packed_and_the_app_reads_it_the_same(self):
        [scan] = self.scans()
        self.assertEqual(scan['rows'], ['2589,1,100,100,0,3,0\n2589,2,200,150,0,3,0\n2590,1,50,40,0,2,0'])
        self.assertTrue(scan['packed'])
        [got] = sync.squire_scans({'ForeverSquireDB': self.s.pyev('ForeverSquireDB')})['ArthasForeverScans']['scans']
        self.assertEqual(got['rows'], ['2589,1,100,100,0,3,0', '2589,2,200,150,0,3,0', '2590,1,50,40,0,2,0'])
        self.healthy()


def saved_with(scans):
    def one(s):
        rows = '{' + ','.join(f"'{r}'" for r in s.get('rows', ['2589,1,100,100,0,3,0'])) + '}'
        return (f"{{id = '{s['id']}', market = '{s.get('market', MARKET)}', at = {s['at']}, n = {s.get('n', 1)}, "
                f"rows = {rows}, v = 2}}")
    return ('{modules = {Auction = {v = 1, account = {scans = {v = 1, scans = {'
            + ', '.join(one(s) for s in scans) + '}}}}}}')


class SyncTests(Base):
    def test_a_full_scan_asks_for_the_sync_that_brings_its_prices(self):
        self.full_scan()
        open_ = self.s.pyev("NS.ask('Desktop link', 'debug').open") or []
        self.assertTrue(any('prices' in o for o in open_), open_)        # AH-36: Sync 1 of 2


class KeptTests(Base):
    saved = saved_with([
        {'id': 'A', 'at': EPOCH - 100},                              # the app has it
        {'id': 'B', 'at': EPOCH - 8 * 86400},                        # too old for the server (Q-APP-10)
        {'id': 'C', 'at': EPOCH - 300},
        {'id': 'D', 'at': EPOCH - 200},
        {'id': 'E', 'at': EPOCH - 400},                              # a third of the market (Q-SV-10)
        {'id': 'R', 'at': EPOCH - 50, 'n': 600000},                  # run-away (Q-AH-07)
        {'id': 'X', 'at': EPOCH - 500, 'market': 'US:Other:Horde'},
    ])
    before = ("NS.fromApp = {importedScans = {'A'}}; "
              "NS.imported = {stamp = 7, from = 'ArthasForever2', buckets = {Auction = {houseRecord = {['2589'] = {at = 1}}, "
              "scanState = {contributor = 'edbdf9d75e389baf', asked = {['" + MARKET + "'] = " + str(EPOCH - 3600) + "}}}}}")

    def test_imported_old_and_extra_scans_go_at_the_load(self):
        self.assertEqual([s['id'] for s in self.scans()], ['D', 'C', 'X'])
        self.assertIn('Dropped 1 run-away scan from the saved file.', self.chat())

    def test_a_new_scan_pushes_out_the_oldest_of_its_market(self):
        self.full_scan()
        self.assertEqual([s['id'] for s in self.scans()][:2], [f"{MARKET}:{self.scans()[0]['at']}", 'D'])
        self.assertEqual([s['id'] for s in self.scans()][2:], ['X'])

    def test_arthasforever2s_house_reads_are_carried(self):
        acct = self.s.pyev('ForeverSquireDB.modules.Auction.account')
        self.assertEqual(acct['carried']['houseRecord'], {'2589': {'at': 1}})
        self.assertEqual(acct['scanState']['contributor'], 'edbdf9d75e389baf')       # one install, not two
        self.assertEqual(acct['scanState']['asked'][MARKET], EPOCH - 3600)              # the 15-minute guard holds
        self.assertNotIn('Auction', [w['name'] for w in self.s.pyev('NS.saved.importWaiting()')])


if __name__ == '__main__':
    unittest.main()
