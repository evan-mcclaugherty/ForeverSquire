"""ArthasForever2's saved file: its scans (ArthasForever2DB.scans, in the scan shape the desktop has always
imported) import, wait for the upload and come back in importedScans so the addon drops them; its own
discoveries are shared (DATA-14). The old addon and its Data.lua are gone (OTHER-02c)."""
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from unittest import mock  # noqa: E402

from forever import savedvars, store, sync  # noqa: E402
from test_server import OWNER, HONEST2, _Fixture  # noqa: E402  (the in-process scan server)

NOW = int(time.time())
MARKET = 'US:Normal:Alliance'

NEW = r'''
ArthasForever2DB = {
["schema"] = 1, ["rev"] = 40,
["facts"] = {
  ["vendor"] = {
    [295] = { ["v"] = { ["name"] = "Innkeeper Firebrew", ["place"] = { ["map"] = 27, ["x"] = 0.5, ["y"] = 0.4, ["continent"] = 0, ["wx"] = 5000, ["wy"] = 4000, ["zone"] = "Dun Morogh" },
      ["items"] = { ["1179"] = { ["price"] = 25, ["lotPrice"] = 125, ["lot"] = 5 }, ["6256"] = { ["price"] = 23, ["lotPrice"] = 23, ["lot"] = 1, ["limited"] = true }, ["999"] = { ["price"] = 0, ["lotPrice"] = 0, ["lot"] = 1, ["favor"] = true } } },
      ["at"] = NOW2, ["src"] = "live" },
    [296] = { ["v"] = { ["name"] = "Her Vendor", ["place"] = { ["map"] = 27, ["x"] = 0.6, ["y"] = 0.4, ["wx"] = 6000, ["wy"] = 4000 }, ["items"] = {} }, ["at"] = NOW2, ["src"] = "shared" },
  },
  ["place"] = { ["mailbox"] = { ["v"] = { { ["map"] = 1453, ["x"] = 0.6, ["y"] = 0.7, ["continent"] = 0, ["wx"] = 100.4, ["wy"] = 200.6, ["at"] = NOW2 },
                                          { ["map"] = 1453, ["x"] = 0.7, ["y"] = 0.7, ["continent"] = 0, ["wx"] = 900, ["wy"] = 200, ["at"] = NOW2, ["shared"] = true } },
                                ["at"] = NOW2, ["src"] = "live" } },
},
["scanState"] = { ["asked"] = { ["US:Normal:Alliance"] = NEWAT } },
["scans"] = { ["v"] = 1, ["scans"] = {
  { ["v"] = 2, ["id"] = "US:Normal:Alliance:NEWAT", ["market"] = "US:Normal:Alliance", ["at"] = NEWAT, ["by"] = "0123456789abcdef", ["n"] = 3, ["ms"] = 290000, ["build"] = "2.0.0",
    ["rows"] = { "2589,20,2000,1500,0,3,0", "2589,5,600,500,0,2,0", "1234:-17,1,9000,8000,0,3,0" },
    ["items"] = { ["1234:-17"] = { ["lvl"] = 17, ["ilvl"] = 22, ["q"] = 2, ["cls"] = 2 } }, ["sellers"] = {} },
} },
}
'''.replace('NOW2', str(NOW - 500)).replace('NEWAT', str(NOW - 300))


# DATA-14a (11-18: "is her data all prepopulated? for example she has nothing in Three Corners"; "yes, but also whatever
# else she is missing that i have"): his new addon's world: a Favor vendor (its prices carried over from the old addon),
# a trainer, a flight master and the world facts.
WORLD = r"""
ArthasForever2DB = {
["schema"] = 1, ["rev"] = 40,
["facts"] = {
  ["identity"] = { ["Corwin Tidwell-Normal"] = { ["v"] = { ["name"] = "Corwin Tidwell", ["faction"] = "Alliance" }, ["at"] = NOW2, ["src"] = "live" } },
  ["vendor"] = {
    [256732] = { ["v"] = { ["name"] = "Alynsia", ["place"] = { ["map"] = 1433, ["x"] = 0.1, ["y"] = 0.72, ["continent"] = 0, ["wx"] = -9618, ["wy"] = -1891, ["zone"] = "Redridge Mountains", ["sub"] = "Three Corners" },
      ["items"] = { ["249496"] = { ["price"] = 0, ["lotPrice"] = 0, ["lot"] = 1, ["favor"] = true }, ["271624"] = { ["price"] = 0, ["lot"] = 1, ["favor"] = true },
                    ["4471"] = { ["price"] = 135, ["lotPrice"] = 135, ["lot"] = 1 } } }, ["at"] = NOW2, ["src"] = "live" },
  },
  ["favorCost"] = { [256732] = { ["v"] = { ["249496"] = { ["favor"] = 120, ["recipe"] = true }, ["271624"] = { ["favor"] = 1000 } }, ["at"] = NOW2, ["src"] = "import" } },
  ["trainer"] = {
    [11865] = { ["v"] = { ["name"] = "Buliwyf Stonehand", ["place"] = { ["map"] = 1455, ["x"] = 0.61, ["y"] = 0.89, ["continent"] = 0, ["wx"] = -5040, ["wy"] = -1198, ["zone"] = "Ironforge" },
      ["services"] = { { ["name"] = "Fist Weapons", ["category"] = "available", ["level"] = 0, ["index"] = 1, ["cost"] = 1000 } } }, ["at"] = NOW2, ["src"] = "live" },
    [11866] = { ["v"] = { ["name"] = "Shared To Him", ["place"] = { ["map"] = 1457, ["x"] = 0.5, ["y"] = 0.5, ["wx"] = 1, ["wy"] = 1 }, ["services"] = {} }, ["at"] = NOW2, ["src"] = "shared" },
  },
  ["place"] = { ["flight"] = { ["v"] = {
    { ["map"] = 1453, ["x"] = 0.66, ["y"] = 0.62, ["continent"] = 0, ["wx"] = -8835, ["wy"] = 481, ["npc"] = 352, ["name"] = "Dungar Longdrink", ["node"] = "Stormwind, Elwynn", ["at"] = NOW2 },
    { ["map"] = 1437, ["x"] = 0.09, ["y"] = 0.6, ["continent"] = 0, ["wx"] = -3791, ["wy"] = -781, ["npc"] = 1571, ["name"] = "Shellei Brondir", ["at"] = NOW2, ["shared"] = true } },
    ["at"] = NOW2, ["src"] = "live" } },
  ["deSeen"] = { ["armor:15"] = { ["v"] = { ["n"] = 19, ["mats"] = { ["10938"] = 4 } }, ["at"] = NOW2, ["src"] = "live" } },
  ["rollName"] = { ["13013"] = { ["v"] = "of the Whale", ["at"] = NOW2, ["src"] = "live" } },
  ["bands"] = { ["Tailoring"] = { ["v"] = { [6521] = { ["yellowMin"] = 98 } }, ["at"] = NOW2, ["src"] = "live" } },
  ["campItems"] = { ["account"] = { ["v"] = { ["279943"] = true }, ["at"] = NOW2, ["src"] = "live" } },
},
}
""".replace('NOW2', str(NOW - 500))


def make_game(tmp, new=True, installed=True):
    game = Path(tmp) / '_forever_'
    (game / 'Interface' / 'AddOns').mkdir(parents=True)
    if installed:
        (game / 'Interface' / 'AddOns' / 'ArthasForever2').mkdir(parents=True)
        (game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'ArthasForever2.toc').write_text('## Title: Arthas Forever 2\n')
    sv = game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables'
    sv.mkdir(parents=True)
    if new:
        (sv / 'ArthasForever2.lua').write_text(NEW)
    return game


@unittest.skipIf(savedvars.LuaRuntime is None, 'lupa (Lua 5.1) is required')
class NewAddonScanTests(unittest.TestCase):
    def game(self, tmp, new=True, installed=True):
        return make_game(tmp, new, installed)

    def data(self, game):
        return savedvars.load_text((game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']

    def test_the_addons_scans_import_and_are_listed_as_imported(self):
        with tempfile.TemporaryDirectory() as tmp:
            game = self.game(tmp)
            dbpath = Path(tmp) / 'f.sqlite3'
            log = []
            sync.run_once(game, dbpath, log=log.append, cfg={'contributor': 'testtoken'})     # no server address: never the live one
            db = store.connect(dbpath)
            new_id = f'{MARKET}:{NOW - 300}'
            self.assertEqual(db.execute('SELECT COUNT(*) FROM scans').fetchone()[0], 1)
            self.assertEqual(db.execute('SELECT n, v, build, partial FROM scans WHERE id=?', (new_id,)).fetchone(), (3, 2, '2.0.0', 0))
            self.assertEqual(db.execute("SELECT min_unit, qty FROM prices WHERE item='2589' AND at=?", (NOW - 300,)).fetchone(), (100, 25))
            self.assertEqual(db.execute("SELECT min_unit, ilvl FROM prices WHERE item='1234:-17'").fetchone(), (9000, 22))     # each roll its own good
            # it waits for the upload
            self.assertEqual([s['id'] for s in store.pending_uploads(db)], [new_id])
            # the feed lists it, so the addon drops it
            self.assertEqual(self.data(game)['importedScans'], [new_id])
            self.assertTrue(any('ArthasForever2.lua: 1 scans known' in l for l in log), log)
            self.assertFalse((game / 'Interface' / 'AddOns' / 'ArthasForever').exists())            # OTHER-02c: no old Data.lua
            # unchanged files: nothing read again
            log.clear()
            sync.run_once(game, dbpath, log=log.append, cfg={'contributor': 'testtoken'})
            self.assertFalse(any('imported' in l for l in log), log)
            db.close()

    def test_the_new_addon_alone(self):
        with tempfile.TemporaryDirectory() as tmp:
            game = self.game(tmp)
            dbpath = Path(tmp) / 'f.sqlite3'
            sync.run_once(game, dbpath, log=lambda *_: None, cfg={'contributor': 'testtoken'})
            data = self.data(game)
            self.assertEqual(data['importedScans'], [f'{MARKET}:{NOW - 300}'])
            self.assertIn('2589', data['prices'][MARKET])

    def test_a_saved_file_with_no_scans_or_a_broken_one_is_harmless(self):
        self.assertEqual(sync.new_addon_scans({'ArthasForever2DB': {'scans': {'v': 1, 'scans': {}}}})['ArthasForeverScans']['scans'], [])
        self.assertEqual(sync.new_addon_scans({'ArthasForever2DB': {}})['ArthasForeverScans']['scans'], [])
        self.assertEqual(sync.new_addon_scans({})['ArthasForeverScans']['scans'], [])
        with tempfile.TemporaryDirectory() as tmp:
            game = self.game(tmp)
            (game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ArthasForever2.lua').write_text('ArthasForever2DB = {')
            log = []
            sync.run_once(game, Path(tmp) / 'f.sqlite3', log=log.append, cfg={'contributor': 'testtoken'})
            self.assertTrue(any('skipped ArthasForever2.lua' in l for l in log), log)

    def test_the_new_addons_own_discoveries_are_shared_in_the_old_shape(self):
        recs = sync.new_addon_discoveries(savedvars.load_text(NEW))
        kinds = sorted((r['kind'], r['ident']) for r in recs)
        self.assertEqual(kinds, [('mailbox', '0:100:201'), ('vendor', '295')])       # never one shared to it
        vendor = next(r['data'] for r in recs if r['kind'] == 'vendor')
        self.assertEqual(vendor['items']['1179'], {'price': 125, 'batch': 5, 'seen': NOW - 500})     # the lot's price, as the old addon kept it
        self.assertTrue(vendor['items']['6256']['limited'])
        self.assertNotIn('999', vendor['items'])                                      # a Favor item stays out
        self.assertEqual((vendor['map'], vendor['wx'], vendor['zone']), (27, 5000, 'Dun Morogh'))
        # DATA-14b (11-23, the whole-process review): a place carries the side that met it, as vendors and trainers do
        with mock.patch.object(sync, '_side', return_value='Alliance'):
            sided = sync.new_addon_discoveries(savedvars.load_text(NEW))
        mailbox = next(r['data'] for r in sided if r['kind'] == 'mailbox')
        self.assertEqual(list(mailbox['seenBy']), ['Alliance'])
        with tempfile.TemporaryDirectory() as tmp:
            game = self.game(tmp)
            dbpath = Path(tmp) / 'f.sqlite3'
            sync.run_once(game, dbpath, log=lambda *_: None, cfg={'contributor': 'testtoken'})
            db = store.connect(dbpath)
            self.assertEqual(sorted(k for k, *_ in store.unsent_mine(db)), ['mailbox', 'vendor'])
            db.close()

    def test_the_new_addons_world_is_shared_in_the_old_shapes(self):
        recs = sync.new_addon_discoveries(savedvars.load_text(WORLD))
        self.assertEqual(sorted((r['kind'], r['ident']) for r in recs), [
            ('fact', 'bands:Tailoring'), ('fact', 'campItems:account'), ('fact', 'deSeen:armor:15'), ('fact', 'rollName:13013'),
            ('flight', '352'), ('trainer', '11865'), ('vendor', '256732')])                 # never one shared to him
        vendor = next(r['data'] for r in recs if r['kind'] == 'vendor')
        self.assertEqual(vendor['items']['249496'], {'price': 0, 'batch': 1, 'seen': NOW - 500, 'cls': 9,
                                                     'costs': [{'value': 120, 'currency': "Merchant's Favor"}]})
        self.assertEqual(vendor['items']['271624']['costs'], [{'value': 1000, 'currency': "Merchant's Favor"}])
        self.assertNotIn('cls', vendor['items']['271624'])
        self.assertEqual(vendor['items']['4471']['price'], 135)
        self.assertEqual(vendor['sub'], 'Three Corners')
        trainer = next(r['data'] for r in recs if r['kind'] == 'trainer')
        self.assertEqual(trainer['services'], [{'name': 'Fist Weapons', 'cost': 1000, 'level': 0, 'skillReq': 0, 'rank': 'available'}])
        self.assertEqual(trainer['seenBy'], {'Alliance': NOW - 500})
        flight = next(r['data'] for r in recs if r['kind'] == 'flight')
        self.assertEqual((flight['name'], flight['node'], flight['wx']), ('Dungar Longdrink', 'Stormwind, Elwynn', -8835))
        bands = next(r['data'] for r in recs if r['ident'] == 'bands:Tailoring')
        self.assertEqual((bands['kind'], bands['key']), ('bands', 'Tailoring'))

    def test_quest_notes_go_up_and_not_here_comes_back_shared(self):
        # QUEST-22, QUEST-23 (11-24: "it gets logged, and then ... all of the quest problems get sent to you")
        text = ('ArthasForever2DB = {facts = {questNote = {["1795514131:notOffered:97894"] = {v = {kind = "notOffered", '
                'quest = 97894, npc = 7232, at = 1795514131}, at = 1795514131, src = "live"}}, '
                'notHere = {[16478] = {v = {at = 1795514000, by = "Corwin Idlewood-Realm"}, at = 1795514000, src = "live"}}}}')
        recs = sync.new_addon_discoveries(savedvars.load_text(text))
        idents = sorted(r['ident'] for r in recs)
        self.assertEqual(idents, ['notHere:16478', 'questNote:1795514131:notOffered:97894'])
        lua = sync.shared_lua(recs)
        self.assertIn('notHere', lua)                                  # shared back to the others' games
        self.assertNotIn('questNote', lua)                             # the notes are the player's reading only

    def test_what_the_game_paid_goes_up_and_comes_back(self):
        # QUEST-17i (11-24: "do what you think"): each PC's measured pace, under its random id
        text = ('ArthasForever2DB = {facts = {paceShared = {["5f3a91c20b1e"] = {v = {v = 1, n = 3, q = {["-2"] = {p = 300, '
                'b = 400, n = 2}}, k = {["22|-2|n"] = {x = 160, k = 2}}, xm = {[22] = 29400}}, at = 1795514131, src = "live"}}}}')
        recs = sync.new_addon_discoveries(savedvars.load_text(text))
        self.assertEqual([r['ident'] for r in recs], ['paceShared:5f3a91c20b1e'])
        lua = sync.shared_lua(recs)
        self.assertIn('paceShared', lua)
        self.assertIn('29400', lua)


@unittest.skipIf(savedvars.LuaRuntime is None, 'lupa (Lua 5.1) is required')
class WorldShareTests(_Fixture):
    """DATA-14a: his world reaches her feed; a server without the world facts yet leaves them waiting."""

    def his_game(self, tmp):
        game = make_game(tmp / 'owner', new=False)
        (game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ArthasForever2.lua').write_text(WORLD)
        return game

    def run_as(self, game, db, key, device, log, force=False):
        self.store.rate.clear()
        with mock.patch.object(sync, 'device', return_value=device):
            sync.run_once(game, db, log=log.append, cfg=sync.load_config() if key is None else
                          dict(sync.load_config(), feed=self.base, contributor=key), force_feed=force)

    def test_his_world_reaches_her_feed(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            his, hers = self.his_game(tmp), make_game(tmp / 'partner', new=False)
            log = []
            self.run_as(his, tmp / 'owner.sqlite3', OWNER, 'dev-owner', log)
            self.assertIn('shared 7 discoveries', log)
            with self.store.connect() as sdb:
                kinds = sorted(r[0] for r in sdb.execute('SELECT kind FROM discoveries WHERE contributor=?', (OWNER,)))
            self.assertEqual(kinds, ['fact', 'fact', 'fact', 'fact', 'flight', 'trainer', 'vendor'])
            log.clear()
            self.run_as(hers, tmp / 'partner.sqlite3', HONEST2, 'dev-partner', log, force=True)
            feed = savedvars.load_text((hers / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']
            shared = feed['shared']
            self.assertEqual(shared['vendors'][256732]['items'][249496]['costs'][0]['value'], 120)
            self.assertEqual(shared['trainers'][11865]['services'][0]['name'], 'Fist Weapons')
            self.assertEqual(shared['flights'][352]['node'], 'Stormwind, Elwynn')
            self.assertEqual(shared['facts']['bands']['Tailoring'][6521]['yellowMin'], 98)
            self.assertEqual(shared['facts']['rollName'][13013], 'of the Whale')
            self.assertTrue(shared['facts']['campItems']['account'][279943])
            self.assertEqual(shared['facts']['deSeen']['armor:15']['n'], 19)

    def test_a_server_without_the_world_facts_leaves_them_waiting(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp = Path(tmp)
            his = self.his_game(tmp)
            log = []
            from forever import server
            with mock.patch.object(server, 'DISCOVERY_KINDS', ('vendor', 'trainer', 'flight', 'mailbox', 'bank', 'house')):
                self.run_as(his, tmp / 'owner.sqlite3', OWNER, 'dev-owner', log)
            self.assertIn('the server does not take the world facts yet: they wait', log)
            self.assertIn('shared 3 discoveries', log)                                   # the rest went
            db = store.connect(tmp / 'owner.sqlite3')
            self.assertEqual(sorted(k for k, *_ in store.unsent_mine(db)), ['fact'] * 4)
            db.close()
            self.assertTrue(sync.load_config().get('factsRefused'))
            log.clear()
            self.run_as(his, tmp / 'owner.sqlite3', OWNER, 'dev-owner', log)                # within the hour: not asked
            self.assertFalse(any(l.startswith('the server does not') or l.startswith('shared ') for l in log), log)
            cfg = sync.load_config()
            cfg['factsRefused'] = 1
            sync.save_config(cfg)
            log.clear()
            self.run_as(his, tmp / 'owner.sqlite3', OWNER, 'dev-owner', log)                # the server updated, an hour on
            self.assertIn('shared 4 discoveries', log)
            self.assertIsNone(sync.load_config().get('factsRefused'))


@unittest.skipIf(savedvars.LuaRuntime is None, 'lupa (Lua 5.1) is required')
class NewAddonUploadTests(_Fixture):
    def test_the_new_addons_scan_goes_up_to_the_server_and_its_feed_comes_back(self):
        with tempfile.TemporaryDirectory() as tmp:
            game = make_game(tmp)
            log = []
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, Path(tmp) / 'local.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': OWNER})
            self.assertTrue(any('uploaded 1 scan' in l for l in log), log)
            db = store.connect(Path(tmp) / 'local.sqlite3')
            self.assertEqual(store.pending_uploads(db), [])
            db.close()
            feed = savedvars.load_text((game / 'Interface' / 'AddOns' / 'ArthasForever2' / 'Data' / 'Feed.lua').read_text())['ArthasForever2Data']
            self.assertEqual(feed['importedScans'], [f'{MARKET}:{NOW - 300}'])
            self.assertEqual(feed['feed'][MARKET]['newest'], NOW - 300)
            self.assertIn('1234:-17', feed['prices'][MARKET])


    def test_foreversquires_report_is_picked_up_with_its_character(self):
        # OTHER-17 (11-29): her PC is on ForeverSquire; its Send debug report goes up like ArthasForever2's
        saved = {'ForeverSquireDB': {'modules': {'Debug': {'account': {'report': {
            'at': NOW - 30, 'character': 'Lenna Marvel-Realm', 'version': '0.7.325', 'errors': []}}}}}}
        reps = sync.squire_debug(saved)
        self.assertEqual(len(reps), 1)
        self.assertEqual((reps[0]['char'], reps[0]['kind']), ('Lenna Marvel-Realm', 'squire'))
        self.assertEqual(sync.squire_debug({'ForeverSquireDB': {'modules': {}}}), [])

    def test_a_debug_report_goes_up_once_with_its_answers(self):
        # The player (11-16): "can her debug get sent as well"; three short answers ride with it
        report = ('["debug"] = { { ["at"] = NOWD, ["char"] = "Corwin Tidwell-Normal", ["reason"] = "settings button", '
                  '["answers"] = { ["doing"] = "selling at the vendor", ["happened"] = "quest items listed" }, '
                  '["errors"] = {}, ["chat"] = { { ["at"] = NOWD, ["text"] = "hello" } } } },').replace('NOWD', str(NOW - 30))
        with tempfile.TemporaryDirectory() as tmp:
            game = make_game(tmp)
            f = game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ArthasForever2.lua'
            f.write_text(NEW.replace('["schema"] = 1, ["rev"] = 40,', '["schema"] = 1, ["rev"] = 40, ' + report))
            log = []
            cfg = {'feed': self.base, 'contributor': OWNER}
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, Path(tmp) / 'local.sqlite3', log=log.append, cfg=cfg)
            self.assertTrue(any('sent 1 debug report' in l for l in log), log)
            kept = list((Path(self.tmp.name) / 'debug' / 'Owner').glob('*.json.gz'))
            self.assertEqual(len(kept), 1)
            import gzip, json
            got = json.loads(gzip.decompress(kept[0].read_bytes()))
            self.assertEqual(got['answers']['doing'], 'selling at the vendor')
            back = savedvars.load_text('R = ' + got['lua'])['R']                  # the report itself, as Lua
            self.assertEqual(back['chat'][0]['text'], 'hello')
            self.assertEqual(cfg['debugSent'], [f'Corwin Tidwell-Normal|{NOW - 30}'])
            # the file changes (a reload), the same report is not sent again
            log.clear()
            f.write_text(f.read_text() + '\n')
            later = time.time() + 5
            import os
            os.utime(f, (later, later))
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, Path(tmp) / 'local.sqlite3', log=log.append, cfg=cfg)
            self.assertTrue(any('ArthasForever2.lua' in l for l in log), log)             # read again
            self.assertFalse(any('debug report' in l for l in log), log)
            self.assertEqual(len(list((Path(self.tmp.name) / 'debug' / 'Owner').glob('*.json.gz'))), 1)

    def test_the_games_taint_log_goes_up_with_a_debug_report(self):
        # OTHER-14e (11-22, his partner's addon force-closed by the game's "blocked from an action" box): the game's own
        # taint log names what made it block; its tail rides with the report
        report = ('["debug"] = { { ["at"] = NOWD, ["char"] = "Lenna Bumblewit-Normal", ["reason"] = "settings button", '
                  '["errors"] = {} } },').replace('NOWD', str(NOW - 30))
        with tempfile.TemporaryDirectory() as tmp:
            game = make_game(tmp)
            f = game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ArthasForever2.lua'
            f.write_text(NEW.replace('["schema"] = 1, ["rev"] = 40,', '["schema"] = 1, ["rev"] = 40, ' + report))
            (game / 'Logs').mkdir(exist_ok=True)
            (game / 'Logs' / 'taint.log').write_text('old line\n' + 'x' * 70000 + '\n11/22 11:50:16.123  Global variable '
                                                     'Foo tainted by ArthasForever2 - Interface/AddOns/ArthasForever2/UI/Plates.lua:174\n')
            log = []
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, Path(tmp) / 'local.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': OWNER})
            import gzip, json
            kept = [json.loads(gzip.decompress(k.read_bytes())) for k in (Path(self.tmp.name) / 'debug' / 'Owner').glob('*.json.gz')]
            got = [k for k in kept if k.get('char') == 'Lenna Bumblewit-Normal'][0]
            self.assertIn('tainted by ArthasForever2', got['taint'])
            self.assertNotIn('old line', got['taint'])                                    # only its last 60 KB
            self.assertLessEqual(len(got['taint']), sync.TAINT_TAIL)

    def test_the_games_crash_logs_go_up_with_a_debug_report(self):
        # OTHER-14i (11-23, an ACCESS_VIOLATION box: "hopefully the debug is setup to find stuff like this")
        report = ('["debug"] = { { ["at"] = NOWD, ["char"] = "Lenna Bumblewit-Normal", ["reason"] = "settings button", '
                  '["errors"] = {} } },').replace('NOWD', str(NOW - 30))
        with tempfile.TemporaryDirectory() as tmp:
            game = make_game(tmp)
            f = game / 'WTF' / 'Account' / 'ACC1' / 'SavedVariables' / 'ArthasForever2.lua'
            f.write_text(NEW.replace('["schema"] = 1, ["rev"] = 40,', '["schema"] = 1, ["rev"] = 40, ' + report))
            (game / 'Errors').mkdir(exist_ok=True)
            (game / 'Errors' / '2026-11-23_14.22.16_Crash_31336.txt').write_text(CRASH_LOG)
            log = []
            with mock.patch.object(sync, 'device', return_value='dev-owner'):
                sync.run_once(game, Path(tmp) / 'local.sqlite3', log=log.append, cfg={'feed': self.base, 'contributor': OWNER})
            import gzip, json
            kept = [json.loads(gzip.decompress(k.read_bytes())) for k in (Path(self.tmp.name) / 'debug' / 'Owner').glob('*.json.gz')]
            got = [k for k in kept if k.get('char') == 'Lenna Bumblewit-Normal'][0]
            self.assertEqual(len(got['crashes']), 1)
            c = got['crashes'][0]
            self.assertEqual(c['module'], 'Wow_loader.dll')
            self.assertEqual(c['offset'], '0x12c0c68')
            self.assertFalse(c['gameThread'])                                             # a side thread: no addon runs there
            self.assertEqual(c['addons'], ['ArthasForever2 2.0.0', 'GatherMate2 1.52.7'])
            from forever import crashlog
            text = ' '.join(crashlog.lines(got['crashes']))
            self.assertIn("Forever's own loader, not an addon", text)
            self.assertIn('00:14:38 in the world', text)

    def test_old_crash_logs_stay_out_of_the_report(self):
        from forever import crashlog
        with tempfile.TemporaryDirectory() as tmp:
            (Path(tmp) / 'Errors').mkdir()
            f = Path(tmp) / 'Errors' / '2026-10-01_10.00.00_Crash_1.txt'
            f.write_text(CRASH_LOG)
            old = time.time() - 30 * 86400
            import os
            os.utime(f, (old, old))
            self.assertEqual(crashlog.recent(tmp), [])
            self.assertEqual(crashlog.recent(None), [])

    def test_without_a_taint_log_the_report_goes_as_before(self):
        self.assertIsNone(sync.taint_log(None))
        with tempfile.TemporaryDirectory() as tmp:
            self.assertIsNone(sync.taint_log(tmp))

CRASH_LOG = """World of Warcraft: Retail Build (build 71037)
Time:     Nov 23, 2026  2:22:16.812 PM
Exception: ACCESS_VIOLATION - The instruction at "0x00007ff914be0c68" referenced memory at "0x00000000000000dd".
ThreadID: 6372
Exe Built: Nov 18 2026 14:17:01
Time in World(hh:mm:ss): 00:14:38
<Set.Addons.All.Loaded> ArthasForever2 2.0.0
<Set.Addons.All.Loaded> GatherMate2 1.52.7
<Set.Addons.All.Unloaded> GatherMate2_Data
<UIReloads> 7
<LuaErrors> 1
RIP=00007FF914BE0C68  CSR=00001F80
--- Thread ID: 33456 ---
DBG-ADDR<00007ff68d0e1a44>("Wow.exe")
DBG-ADDR<00007ffa20dddda7>("KERNEL32.DLL")

--- Thread ID: 6372 [Current Thread] ---
DBG-ADDR<00007ff914be0c68>("<unknown>")
DBG-ADDR<00007ffa1f552a50>("KERNELBASE.dll")

--- Thread ID: 29868, Name: WowConnWork 0 ---
DBG-ADDR<00007ff68d21d731>("Wow.exe")
DBG-MODULE<00007ff68ab90000 05A81000 "Wow.exe" "Wow.pdb" 0 {} 1 0>
DBG-MODULE<00007ff913920000 02850000 "Wow_loader.dll" "" 0 {} 1 0>
"""


if __name__ == '__main__':
    unittest.main()
