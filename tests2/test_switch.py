"""The new addon's own data and the desktop's part in it: the data carried over from the old addon at the
switch (DATA-01, its Data/Import.lua) seeding the store once, the read-outs (DATA-15, DATA-16, DATA-17), the
installer (and its deleting of the old addon, OTHER-02c) and the desktop's feed."""
import os
import tempfile
import unittest
from pathlib import Path

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

import install_addon
from forever import savedvars, sync

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
FIXTURES = Path(__file__).resolve().parent / 'fixtures'
KEY = 'Corwin Idlewood-Normal'
T0 = 1762300000            # the mock's server time at the start


class GameCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

    def give_import(self, name='import_one.lua'):
        # the carried-over data as the 11-18 import wrote it (DATA-01), saved from a small old file of three characters
        self.lua.globals().SRC = (FIXTURES / name).read_text(encoding='utf-8')
        self.lua.execute("assert(loadstring(SRC))('ArthasForever2', NS2)")

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        return self.lua.execute(code)

    def rec(self, kind, key):
        k = f"'{key}'" if isinstance(key, str) else str(key)
        return f"ArthasForever2DB.facts.{kind}[{k}]"

    def printed(self, start=0):
        return [self.ev(f'M.printed[{i}]') for i in range(start + 1, self.ev('#M.printed') + 1)]

    def slash(self, text):
        n = self.ev('#M.printed')
        self.run_lua(f"SlashCmdList.ARTHASFOREVERTWO({text!r})")
        return '\n'.join(self.printed(n))


class SeedTests(GameCase):
    def test_the_first_load_seeds_every_fact_from_the_import_with_its_old_time(self):
        self.give_import()
        self.login()
        bumblewit = self.rec('identity', 'Corwin Bumblewit-Normal')
        self.assertEqual(self.ev(f'{bumblewit}.src'), 'import')
        self.assertEqual(self.ev(f'{bumblewit}.at'), T0 - 5000)
        self.assertEqual(self.ev(f"{self.rec('recipes', KEY)}.v.Cooking[2538].item"), '2679')
        self.assertEqual(self.ev(f"{self.rec('vendor', 190)}.v.items['159'].price"), 5)
        self.assertEqual(self.ev("#NS2.store:log('farm')"), 1)
        self.assertEqual(self.ev('ArthasForever2DB.imported.stamp'), T0)
        self.assertTrue(any('carried over' in l for l in self.printed()))

    def test_live_reads_win_and_the_bank_keeps_its_old_time_until_the_next_visit(self):
        self.give_import()
        self.login('M.give(6948, 1)')
        me = self.rec('identity', KEY)
        self.assertEqual(self.ev(f'{me}.src'), 'live')                  # read at login: the mock's level 12
        self.assertEqual(self.ev(f'{me}.v.level'), 12)
        self.assertEqual(self.ev(f"{self.rec('bags', KEY)}.src"), 'live')
        bank = self.rec('bank', KEY)
        self.assertEqual((self.ev(f'{bank}.src'), self.ev(f'{bank}.at')), ('import', T0 - 86400))
        self.run_lua("M.bankOpen = true; M.bank[6] = {[1] = {itemID = 2589, count = 3}}; M.fire('BANKFRAME_OPENED'); M.settle()")
        self.assertEqual(self.ev(f'{bank}.src'), 'live')
        self.assertEqual(self.ev(f'{bank}.v[6].items[1].item'), '2589')

    def test_it_runs_once_and_never_replaces_a_fact_the_store_holds(self):
        self.give_import()
        self.login("""ArthasForever2DB = {facts = {
            vendor = {[190] = {v = {name = 'Farley, read live', items = {['4540'] = {price = 4, lot = 1}}}, at = 5, src = 'live'}},
            sells = {['159'] = {v = {777}, at = 5, src = 'live'}}}}""")
        self.assertEqual(self.ev(f"{self.rec('vendor', 190)}.v.name"), 'Farley, read live')
        self.assertEqual([self.ev(f"{self.rec('sells', '159')}.v[{i}]") for i in (1, 2)], [190, 777])     # the indexes join
        self.assertIsNone(self.ev('NS2.Import.seed(NS2.store)'))          # the same import again: nothing to do
        self.run_lua("NS2.store:forget('identity', 'Corwin Bumblewit-Normal')")
        self.assertIsNone(self.ev('NS2.Import.seed(NS2.store)'))
        self.assertIsNone(self.ev(self.rec('identity', 'Corwin Bumblewit-Normal')))

    def test_the_import_plans_the_other_characters_but_not_the_resting_ones(self):
        self.give_import()
        self.login()
        chars = self.ev("table.concat(NS2.Sched.current().chars, ',')").split(',')
        self.assertIn('Corwin Bumblewit-Normal', chars)
        self.assertNotIn('Corwin Coinpurse-Normal', chars)

    def test_old_prices_fill_what_the_feed_lacks(self):
        self.give_import()
        self.login("ArthasForever2Data = {generated = 7, prices = {['US:Normal:Alliance'] = {['2589'] = {ref = 15, low7 = 14}}}}")
        self.assertEqual(self.ev("NS2.store.refs.prices.data['2589'].ref"), 15)
        self.assertEqual(self.ev("NS2.store.refs.prices.data['7411:12750'].ref"), 2500)
        self.assertEqual(self.ev("NS2.store.refs['import.ledger'].data['2589'].sold"), 20)
        self.assertEqual(self.ev("ArthasForever2Data.prices['US:Normal:Alliance']['7411:12750']"), None)   # the feed's table untouched
        # OTHER-11b (11-22: "why is our addon in game memory 250MB?"): of the old list only what filled a gap stays
        self.assertIsNone(self.ev("NS2.ImportData.refs.prices['US:Normal:Alliance']['2589']"))
        self.assertEqual(self.ev("NS2.ImportData.refs.prices['US:Normal:Alliance']['7411:12750'].ref"), 2500)
        self.assertIsNone(self.ev("NS2.ImportData.refs.recipeBook"))
        self.run_lua("NS2.loadRefs(NS2.store)")                                    # a later load still fills the gap
        self.assertEqual(self.ev("NS2.store.refs.prices.data['7411:12750'].ref"), 2500)

    def test_no_import_file_changes_nothing(self):
        self.login()
        self.assertIsNone(self.ev('ArthasForever2DB.imported'))
        self.assertIn('nothing carried over', self.slash('import'))


class AccountSeedTests(GameCase):
    """BUILD-G: one Import.lua for every account on the PC; each account's saved file is seeded only with its own."""

    def give_accounts(self, name='import_two.lua'):
        self.give_import(name)

    def ident(self, key):
        return self.ev(f"(ArthasForever2DB.facts.identity['{key}'] or {{}}).src")

    def test_the_account_holding_the_character_logged_in_is_seeded(self):
        for name in ('import_two.lua', 'import_two_reversed.lua'):
            with self.subTest(file=name):
                self.setUp()
                self.give_accounts(name)
                self.login()
                self.assertEqual(self.ident('Corwin Bumblewit-Normal'), 'import')
                self.assertIsNone(self.ident('Mabel Bumblewit-Normal'))
                self.assertEqual(self.ev('ArthasForever2DB.imported.stamp'), T0)
                self.assertEqual(self.ev("NS2.ImportData.account"), 'ACC1')
                self.assertIsNone(self.ev("ArthasForever2DB.facts.settings.account.v.afkAlarm"))   # ACC2's "off" stays ACC2's

    def test_a_character_in_no_account_seeds_nothing(self):
        self.give_accounts()
        self.login("M.name = 'Zed Zero'")
        self.assertIsNone(self.ev('ArthasForever2DB.imported'))
        self.assertIsNone(self.ident('Corwin Bumblewit-Normal'))
        self.assertIsNone(self.ident('Mabel Bumblewit-Normal'))

    def test_the_first_name_finds_the_account_when_the_last_name_reads_differently(self):
        # Q-UNSURE-15: the last name may not come with UnitName
        self.give_accounts()
        self.login("M.name = 'Mabel'")
        self.assertEqual(self.ident('Mabel Bumblewit-Normal'), 'import')
        self.assertIsNone(self.ident('Corwin Bumblewit-Normal'))
        self.assertIs(self.ev("ArthasForever2DB.facts.settings.account.v.afkAlarm"), False)


class ReadoutTests(GameCase):
    def test_what_the_game_loaded_is_in_the_saved_file(self):
        # DATA-15
        self.login()
        loaded = 'ArthasForever2DB.loaded'
        self.assertEqual(self.ev(f'{loaded}.version'), self.ev('NS2.VERSION'))
        self.assertEqual(self.ev(f'{loaded}.at'), T0)
        self.assertEqual(self.ev(f'{loaded}.char'), KEY)
        self.assertGreater(self.ev(f'{loaded}.rules'), 0)
        self.assertIsNone(self.ev(f'{loaded}.missing'))

    def test_af_gear_says_what_the_plan_does_with_each_piece_and_why(self):
        # DATA-16
        self.login("M.equipped[16] = 6256; M.give(1234, 1, 0, -17)")
        self.run_lua("""
            NS2.store:set('iteminfo', '1234', {name = 'Cutlass', quality = 2, class = 2, sub = 7, equip = 'INVTYPE_WEAPON', sell = 150, req = 17, stack = 1})
            NS2.Sched.buildNow()""")
        out = self.slash('gear')
        self.assertIn('Gear for Corwin Idlewood', out)
        self.assertIn('Main hand: Fishing Pole', out)
        self.assertIn('(bags) Cutlass', out)
        self.assertEqual(self.ev("ArthasForever2DB.readouts.gear.char"), KEY)
        self.assertNotIn('fate', out)

    def test_af_gear_names_another_character_and_a_resting_one_says_so(self):
        self.give_import()
        self.login()
        self.assertIn('Gear for Corwin Bumblewit', self.slash('gear bumblewit'))
        self.assertIn('resting', self.slash('gear wallet'))
        self.assertIn('no character', self.slash('gear nobody'))

    def test_af_room_says_the_free_slots_and_what_a_loot_click_would_destroy(self):
        self.login("M.give(2589, 20); M.give(6948, 1)")
        out = self.slash('room')
        self.assertIn('Room for Corwin Idlewood', out)
        self.assertIn('The next loot click would destroy', out)
        self.assertIn('Staying in the bags', out)

    def test_af_bank_says_never_read_then_what_each_stack_is_for(self):
        self.login()
        self.assertIn('never read', self.slash('bank'))
        self.run_lua("M.bankOpen = true; M.bank[6] = {[1] = {itemID = 2589, count = 3}}; M.fire('BANKFRAME_OPENED'); M.settle()")
        out = self.slash('bank')
        self.assertIn('Bank of Corwin Idlewood', out)
        self.assertIn('Linen Cloth x3', out)

    def test_af_bank_on_the_old_addons_read(self):
        self.give_import()
        self.login()
        self.assertIn('by the old addon', self.slash('bank'))

    def test_a_long_frame_is_logged_with_our_share_and_saved_at_reload(self):
        # DATA-17
        self.login()
        self.run_lua("""
            NS2.Readouts.start()
            local t = 0
            debugprofilestop = function() return t end
            NS2.Readouts.measure('a heavy part', function() t = t + 30 end)
            NS2.Readouts.onFrame(0.25)
        """)
        last = 'NS2.Readouts.hitches[#NS2.Readouts.hitches]'
        self.assertEqual((self.ev(f'{last}.frame'), self.ev(f'{last}.ours'), self.ev(f'{last}.top')), (250, 30, 'a heavy part'))
        out = self.slash('slow')
        self.assertIn('Frames over 100 ms', out)
        self.assertIn('a heavy part', out)
        self.run_lua("M.fire('PLAYER_LOGOUT')")
        n = self.ev("#NS2.store:log('slow')")
        self.assertGreater(n, 0)
        self.assertEqual(self.ev(f"NS2.store:log('slow')[{n}].kind"), 'parts')
        self.assertEqual(self.ev(f"NS2.store:log('slow')[{n - 1}].top"), 'a heavy part')
        self.assertIn('Saved from earlier sessions', self.slash('slow'))

    def test_our_parts_are_timed_and_the_plan_still_builds(self):
        self.login()
        self.assertIsNotNone(self.ev('NS2.plan'))
        self.assertIsNone(self.ev("NS2.Readouts.timing['event ZONE_CHANGED']"))    # off unless started (11-28)
        self.run_lua("NS2.Readouts.start(); M.fire('ZONE_CHANGED')")
        self.assertIsNotNone(self.ev("NS2.Readouts.timing['event ZONE_CHANGED']"))


class InstallerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        game = Path(self.tmp.name) / '_forever_'
        self.addons = game / 'Interface' / 'AddOns'
        self.addons.mkdir(parents=True)
        self.backups = Path(self.tmp.name) / 'addon-backups'
        acc = game / 'WTF' / 'Account' / 'ACC'
        self.chars = acc / 'Normal'
        for c in ('Corwin Idlewood', 'Corwin Bumblewit'):
            (self.chars / c / 'SavedVariables').mkdir(parents=True)
        (acc / 'SavedVariables').mkdir(parents=True)
        self.saved = acc / 'SavedVariables'

    def tearDown(self):
        self.tmp.cleanup()

    def old_game(self):
        """The game as the old addon left it: its folders, saved files, backups and addon-list lines."""
        for n in install_addon.DELETED:
            (self.addons / n).mkdir()
            (self.addons / n / f'{n}.toc').write_text('## Title: old\n')
            (self.saved / f'{n}.lua').write_text('x = 1\n')
            (self.saved / f'{n}.lua.bak').write_text('x = 1\n')
            (self.backups / n / '20261101-000000').mkdir(parents=True)
        (self.backups / 'switch' / '20261118').mkdir(parents=True)
        (self.saved / 'ArthasForever2.lua').write_text('ArthasForever2DB = {}\n')
        (self.chars / 'Corwin Bumblewit' / 'SavedVariables' / 'ArthasForever.lua').write_text('x = 1\n')
        (self.chars / 'Corwin Idlewood' / 'AddOns.txt').write_bytes(
            b'ArthasForever: disabled\r\nArthasForever2: enabled\r\nArthasForeverCraft: disabled\r\nPawn: enabled\r\n')

    def test_an_install_puts_in_the_addon_and_forever_together(self):
        results = install_addon.install(ROOT, self.addons, self.backups)
        self.assertEqual(sorted(d.name for d, _ in results), sorted(install_addon.ADDONS))
        self.assertTrue((self.addons / 'ArthasForever2' / 'ArthasForever2.toc').is_file())

    def test_the_old_addon_is_deleted_with_its_saved_files_and_backups(self):
        # OTHER-02c (11-20: "completely delete the old one from all record")
        self.old_game()
        install_addon.install(ROOT, self.addons, self.backups)
        for n in install_addon.DELETED:
            self.assertFalse((self.addons / n).exists())
            self.assertFalse((self.saved / f'{n}.lua').exists())
            self.assertFalse((self.saved / f'{n}.lua.bak').exists())
            self.assertFalse((self.backups / n).exists())
        self.assertFalse((self.backups / 'switch').exists())
        self.assertFalse((self.chars / 'Corwin Bumblewit' / 'SavedVariables' / 'ArthasForever.lua').exists())
        self.assertTrue((self.saved / 'ArthasForever2.lua').is_file())        # the new addon's data stays

    def test_its_addon_list_lines_go_only_with_the_game_closed(self):
        self.old_game()
        lst = self.chars / 'Corwin Idlewood' / 'AddOns.txt'
        install_addon.purge_old(self.addons, self.backups, running=True)
        self.assertIn(b'ArthasForever: disabled', lst.read_bytes())          # the game writes them again as it exits
        install_addon.purge_old(self.addons, self.backups, running=False)
        self.assertEqual(lst.read_bytes(), b'ArthasForever2: enabled\r\nPawn: enabled\r\n')

    def test_the_feed_and_the_import_in_the_game_are_never_replaced(self):
        install_addon.install(ROOT, self.addons, self.backups)
        data = self.addons / 'ArthasForever2' / 'Data'
        (data / 'Feed.lua').write_text('ArthasForever2Data = {generated = 1}\n')
        (data / 'Import.lua').write_text('local _, NS = ...\nNS.ImportData = {generated = 1}\n')
        install_addon.install(ROOT, self.addons, self.backups)
        self.assertEqual((data / 'Feed.lua').read_text(), 'ArthasForever2Data = {generated = 1}\n')
        self.assertIn('NS.ImportData', (data / 'Import.lua').read_text())


class FeedTests(unittest.TestCase):
    PRICES = {'M': {'2589': {'ref': 1000, 'low7': 900, 'last': 950, 'qty': 30, 'scans': 3, 'at': 1, 'c': 2, 'src': 'feed'}}}
    META = {'M': {'at': 1, 'newest': 1, 'scans': 1, 'contributors': 1}}

    def test_the_feed_is_written_once_the_addon_is_installed(self):
        with tempfile.TemporaryDirectory() as tmp:
            game = Path(tmp) / '_forever_'
            (game / 'Interface' / 'AddOns').mkdir(parents=True)
            self.assertIsNone(sync.write_data(game, ['M:1'], 3, self.PRICES, self.META))   # not installed: nothing made
            new = game / 'Interface' / 'AddOns' / 'ArthasForever2'
            self.assertFalse(new.exists())
            self.assertFalse(sync.feed_missing(game))
            (new / 'Data').mkdir(parents=True)
            (new / 'ArthasForever2.toc').write_text('## Title: Arthas Forever 2\n')
            (new / 'Data' / 'Feed.lua').write_text('-- placeholder\nlocal _, NS = ...\n')
            self.assertTrue(sync.feed_missing(game))
            self.assertIsNotNone(sync.write_data(game, ['M:1'], 3, self.PRICES, self.META))
            feed = new / 'Data' / 'Feed.lua'
            data = savedvars.load_text(feed.read_text())['ArthasForever2Data']
            self.assertEqual(data['prices']['M']['2589']['low7'], 900)
            self.assertFalse(sync.feed_missing(game))
            stamp = os.stat(feed).st_mtime_ns
            sync.write_data(game, ['M:1'], 3, self.PRICES, self.META)
            self.assertEqual(os.stat(feed).st_mtime_ns, stamp)               # the same data: not written again
            self.assertFalse((game / 'Interface' / 'AddOns' / 'ArthasForever').exists())   # no old Data.lua made

    def test_a_sync_pass_writes_the_missing_feed(self):
        with tempfile.TemporaryDirectory() as tmp:
            game = Path(tmp) / '_forever_'
            (game / 'Interface' / 'AddOns').mkdir(parents=True)
            (game / 'WTF').mkdir(parents=True)
            log = []
            sync.run_once(game, Path(tmp) / 'db.sqlite3', log=log.append, cfg={'contributor': 'test'})
            new = game / 'Interface' / 'AddOns' / 'ArthasForever2'
            (new / 'Data').mkdir(parents=True)
            (new / 'ArthasForever2.toc').write_text('## Title: Arthas Forever 2\n')
            sync.run_once(game, Path(tmp) / 'db.sqlite3', log=log.append, cfg={'contributor': 'test'})
            self.assertIn('ArthasForever2Data = {', (new / 'Data' / 'Feed.lua').read_text())


if __name__ == '__main__':
    unittest.main()
