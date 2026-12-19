"""The app's side of the desktop link and the converter, end to end with the addon: what the app writes, the addon
reads (forever/squire_link.py, forever/squire_convert.py, docs/history/REBUILD-DATA.md)."""
import json
import os
import sys
import tempfile
import time
import unittest
from pathlib import Path

from harness import ROOT, Squire, SquireCase

sys.path.insert(0, str(ROOT))
from forever import squire_convert, squire_link  # noqa: E402

ACCOUNT = '12345678#1'
REAL = Path('C:/Program Files (x86)/World of Warcraft/_forever_/WTF/Account/12345678#1/SavedVariables/ArthasForever2.lua')

AF2_SMALL = {
    'pace': {'Corwin Sparkwright-R': {'fights': [{'s': 31}], 'played': 96892}},
    'questsDone': {'Corwin Sparkwright-R': {'ids': [1, 2, 3], 'n': 3}},
    'debug': {'1': {'huge': 'x' * 100}},
    'facts': {
        'vendor': {'2589': {'at': 1, 'src': 'live', 'v': {'name': 'Gerard Abernathy'}}},
        'iteminfo': {'2589': {'at': 1, 'v': {'name': 'Linen Cloth'}}},
        'score': {'x|1': {'at': 1, 'v': [1, 2]}},
        'recipes': {'Corwin Tidwell-R': {'at': 5, 'src': 'live', 'v': {'Tailoring': {
            '2387': {'learned': True, 'reagents': [{'item': '2589', 'count': 2}]},
            '2389': {'learned': False}}}}},
        'item': {'236': {'at': 1, 'v': {'v': 3, 'tooltip': True}},
                 '4306': {'at': 2, 'src': 'live', 'v': {'v': 3, 'tooltip': True, 'refuse': True}}},
        'favor': {'Corwin Ashgrove-R': {'at': 1, 'v': {'amount': 90}}},
    },
    'logs': {'ledger': {'list': [{'copper': 5}]}, 'farm': {'list': [{'big': 1}]}},
}


class ConvertTests(unittest.TestCase):
    def test_what_is_carried_and_by_whom(self):
        r = squire_convert.convert(AF2_SMALL, now=7)
        b = r['buckets']
        self.assertEqual(r['stamp'], 7)
        self.assertEqual(b['Pace']['pace'], AF2_SMALL['pace'])
        self.assertEqual(b['Quests']['questsDone'], AF2_SMALL['questsDone'])
        self.assertEqual(b['World']['vendor'], AF2_SMALL['facts']['vendor'])
        self.assertEqual(b["Merchant's Favor"]['favor'], AF2_SMALL['facts']['favor'])
        self.assertEqual(b['Gold']['log:ledger'], AF2_SMALL['logs']['ledger'])
        # slimmed: only learned recipes, only what the game taught about items
        self.assertEqual(b['Craft routes']['recipesKnown']['Corwin Tidwell-R']['v'], {'Tailoring': {'2387': True}})
        self.assertEqual(list(b['Item data']['itemLearned']), ['4306'])
        self.assertEqual(b['Item data']['itemLearned']['4306']['v'], {'refuse': True})
        # dropped on purpose
        everything = json.dumps(b)
        for gone in ('huge', 'Linen Cloth', '"big"'):
            self.assertNotIn(gone, everything)


class LinkFolders:
    def __init__(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.game = root / 'game'
        self.base = root / 'app'
        self.base.mkdir()
        self.sv = self.game / 'WTF' / 'Account' / ACCOUNT / 'SavedVariables'
        self.sv.mkdir(parents=True)
        (self.game / 'Interface' / 'AddOns').mkdir(parents=True)
        self.logged = []

    def install(self):
        folder = self.game / 'Interface' / 'AddOns' / 'ForeverSquire'
        (folder / 'Data').mkdir(parents=True)
        (folder / 'ForeverSquire.toc').write_text('## Title: ForeverSquire\n')
        return folder

    def save(self, squire_text, mtime=None):
        f = self.sv / 'ForeverSquire.lua'
        f.write_text('ForeverSquireDB = ' + squire_text + '\n', encoding='utf-8')
        if mtime:
            os.utime(f, (mtime, mtime))
        return f

    def run(self):
        return squire_link.pass_once(self.game, self.logged.append, base=self.base)


class AppLinkTests(SquireCase):
    def setUp(self):
        self.f = LinkFolders()
        self.addCleanup(self.f.tmp.cleanup)

    def ask_ping(self):
        s = self.make()
        s.login()
        rid = s.ev("NS.link.request('ping', 'check the link', 'Test')")
        return s, rid, s.logout()

    def test_the_app_answers_and_the_addon_takes_the_answer_after_the_reloads(self):
        folder = self.f.install()
        s, rid, saved = self.ask_ping()
        self.f.save(saved)
        did = self.f.run()
        self.assertIn('answered ping', did)
        text = (folder / 'Data' / 'FromApp.lua').read_text(encoding='ascii')
        # the addon, after its reload: the file the app wrote is its Data/FromApp.lua
        s2 = Squire(saved=saved)
        s2.module(text, name='Data/FromApp.lua')
        s2.login()
        self.assertEqual(s2.pyev(f"NS.ask('Desktop link', 'answer', '{rid}')"), {'pong': True})
        self.assertEqual(s2.pyev("NS.ask('Desktop link', 'sync')")['step'], 'idle')

    def test_each_reloads_saved_file_is_kept_for_replay(self):
        self.f.install()
        _, _, saved = self.ask_ping()
        self.f.save(saved, mtime=time.time() - 100)
        self.f.run()
        self.f.save(saved, mtime=time.time() - 50)
        self.f.run()
        copies = sorted(p.name for p in (self.f.base / 'squire-saves').glob('*.lua'))
        self.assertEqual(len(copies), 2)
        self.assertTrue(all(c.startswith(ACCOUNT) for c in copies))

    def test_a_debug_report_is_kept_by_the_app_and_acked(self):
        folder = self.f.install()
        s = self.make()
        s.login()
        s.run("SlashCmdList.FOREVERSQUIRE_FS('debug')")
        at = s.ev('ForeverSquireDB.modules.Debug.account.report.at')
        saved = s.logout()
        self.f.save(saved)
        self.assertIn('debug report kept', self.f.run())
        self.assertEqual(len(list((self.f.base / 'squire-debug').glob('*.json'))), 1)
        text = (folder / 'Data' / 'FromApp.lua').read_text(encoding='ascii')
        s2 = Squire(saved=saved)
        s2.module(text, name='Data/FromApp.lua')
        s2.login()
        self.assertIsNone(s2.ev('ForeverSquireDB.modules.Debug.account.report'))
        self.assertTrue(at)

    def test_the_import_is_written_once_taken_by_the_addon_then_emptied(self):
        folder = self.f.install()
        from forever.sync import lua_exact
        (self.f.sv / 'ArthasForever2.lua').write_text('ArthasForever2DB = ' + lua_exact(AF2_SMALL) + '\n', encoding='utf-8')
        s = self.make()
        s.login()
        self.f.save(s.logout())
        self.assertIn('import written', self.f.run())
        imp = (folder / 'Data' / 'Import.lua').read_text(encoding='ascii')
        s2 = Squire()
        s2.module(imp, name='Data/Import.lua')
        s2.login()
        self.assertEqual(s2.ev("ForeverSquireDB.modules.Pace.chars['Corwin Sparkwright-R'].played"), 96892)   # Pace took it
        self.assertEqual(s2.ev("type(next(ForeverSquireDB.imported.World.vendor))"), 'string')   # '2589' stays a string
        self.f.save(s2.logout())
        self.assertIn('import emptied', self.f.run())
        self.assertNotIn('FS.imported = {', (folder / 'Data' / 'Import.lua').read_text(encoding='ascii'))

    def test_the_journey_for_two_is_a_kind_the_app_answers(self):
        self.assertIn('journey2', squire_link.ANSWERERS)                       # squire/spec/party.md
        self.f.install()
        s = self.make()
        s.login()
        s.ev("NS.link.request('journey2', 'plan the journey for you and Lenna', 'Party')")
        self.f.save(s.logout())
        self.assertIn('answered journey2', self.f.run())
        st = json.loads((self.f.base / 'squire-state.json').read_text(encoding='utf-8'))
        answer = next(iter(st['answered'].values()))
        self.assertIn('error', answer)                                         # no Shortest Path here: it says why

    def test_with_foreversquire_not_installed_nothing_is_written_into_the_game(self):
        _, _, saved = self.ask_ping()
        self.f.save(saved)
        did = self.f.run()
        self.assertEqual(did, ['answered ping'])
        self.assertFalse((self.f.game / 'Interface' / 'AddOns' / 'ForeverSquire').exists())

    def test_an_error_answer_and_fromapp_carry_the_apps_version(self):            # JOURNEY-01c (11-30)
        folder = self.f.install()
        s = self.make()
        s.login()
        rid = s.ev("NS.link.request('journey', 'plan your journey', 'Leveling')")
        self.f.save(s.logout())
        was = squire_link.app_version
        self.addCleanup(setattr, squire_link, 'app_version', was)
        squire_link.app_version = lambda: '9.9.1'
        self.f.run()
        text = (folder / 'Data' / 'FromApp.lua').read_text(encoding='ascii')
        self.assertIn('["app"]="9.9.1"', text)
        st = squire_link.load_state(self.f.base)
        self.assertIn('error', st['answered'][rid])                         # no ForeverSquire data in the test game
        self.assertEqual(st['answered'][rid]['app'], '9.9.1')
        self.assertEqual(self.f.run(), [])                                  # the same app: nothing new to write
        squire_link.app_version = lambda: '9.9.2'
        self.assertEqual(self.f.run(), ['wrote FromApp.lua'])               # a new app: the game learns its version
        self.assertIn('["app"]="9.9.2"', (folder / 'Data' / 'FromApp.lua').read_text(encoding='ascii'))

    def test_his_characters_and_a_new_path_on_his_press(self):                          # JOURNEY-18 (11-30)
        # "i need to be able to trigger a new leveling path myself from the desktop app"
        self.f.install()
        self.f.save('{modules = {Characters = {chars = {["Corwin Farstride-Forever"] = {level = 6, at = 20}, '
                    '["Corwin Tidwell-Forever"] = {level = 30, at = 10}}}}}')
        chars = squire_link.characters(self.f.game)
        self.assertEqual([c['key'] for c in chars], ['Corwin Farstride-Forever', 'Corwin Tidwell-Forever'])   # last played first
        ans = squire_link.new_journey(self.f.game, 'Corwin Farstride-Forever', base=self.f.base)
        self.assertIn('error', ans)                     # the test game has no Shortest Path: said, never a crash
        self.assertIn('error', squire_link.new_journey(self.f.game, 'Nobody-Realm', base=self.f.base))

    def test_nothing_to_do_when_nothing_changed(self):
        self.f.install()
        _, _, saved = self.ask_ping()
        self.f.save(saved)
        self.f.run()
        self.assertEqual(self.f.run(), [])


@unittest.skipUnless(REAL.is_file(), 'his saved file is on his PC only')
class RealFileTests(SquireCase):
    def test_his_arthasforever2_data_converts_and_the_addon_takes_it(self):
        result = squire_convert.convert_file(REAL)
        text = squire_convert.to_lua(result)
        self.assertLess(len(text), 4_000_000)
        for owner in ('World', 'Auction', 'Pace', 'Characters', 'Quests', 'Gold', "Merchant's Favor"):
            self.assertIn(owner, result['buckets'], owner)
        s = Squire()
        s.module(text, name='Data/Import.lua')
        s.login()
        waiting = {w['name'] for w in s.pyev('NS.saved.importWaiting()')}
        self.assertTrue({'World'} <= waiting)                                             # its plug's test loads it
        taken = set(s.pyev('ForeverSquireDB.importTaken'))
        self.assertTrue({'Pace', 'Characters', 'Quests', 'Travel', 'Gold', 'Auction', "Merchant's Favor",
                         'Craft routes'} <= taken)                                         # step 11 takes its own




class SquireScanTests(unittest.TestCase):
    def test_the_apps_import_reads_foreversquires_scans(self):
        from forever import sync
        saved = {'ForeverSquireDB': {'modules': {'Auction': {'account': {'scans': {'v': 1, 'scans': [
            {'id': 'S1', 'market': 'US:R:Alliance', 'at': 5, 'rows': []}, {'market': 'no id'}]}}}}}}
        got = sync.squire_scans(saved)['ArthasForeverScans']['scans']
        self.assertEqual([s['id'] for s in got], ['S1'])
        self.assertEqual(sync.squire_scans({})['ArthasForeverScans']['scans'], [])

    def test_packed_listings_are_one_row_each_again(self):                # DATA-30
        from forever import sync
        saved = {'ForeverSquireDB': {'modules': {'Auction': {'account': {'scans': {'v': 1, 'scans': [
            {'id': 'P', 'packed': True, 'rows': ['1,1,5,5,0,3,0\n2,1,6,6,0,3,0', '3,1,7,7,0,3,0']},
            {'id': 'U', 'rows': ['1,1,5,5,0,3,0', '2,1,6,6,0,3,0']}]}}}}}}
        got = {s['id']: s['rows'] for s in sync.squire_scans(saved)['ArthasForeverScans']['scans']}
        self.assertEqual(got['P'], ['1,1,5,5,0,3,0', '2,1,6,6,0,3,0', '3,1,7,7,0,3,0'])
        self.assertEqual(got['U'], ['1,1,5,5,0,3,0', '2,1,6,6,0,3,0'])

    def test_the_imported_scan_ids_go_back_to_the_addon(self):
        st = {'answered': {}, 'took': {}, 'acked': {}}
        text = squire_link.from_app_text(st, ['S1', 'S2'])
        self.assertIn('["importedScans"]={"S1","S2"}', text)
        self.assertNotIn('importedScans', squire_link.from_app_text(st))


if __name__ == '__main__':
    unittest.main()
