"""Debug (Send debug) and Boot (start, and never beside ArthasForever2) (squire/spec/foundation.md)."""
import unittest

from harness import SquireCase, toc_field


class DebugTests(SquireCase):
    def test_send_debug_saves_one_section_a_module_and_reloads(self):
        s = self.make()
        s.module('''
local _, FS = ...
local M = FS.module('Satchel', {job = 'one fate for every stack'})
M:answer('debug', function() return {free = 3} end)
FS.module('Broken', {}):listen('BAG_UPDATE', function() error('oops') end)
''')
        s.login()
        s.fire('BAG_UPDATE', 0)
        s.run("SlashCmdList.FOREVERSQUIRE_FS('debug')")
        self.assertEqual(s.ev('fake.reloads'), 1)
        r = s.pyev('ForeverSquireDB.modules.Debug.account.report')
        self.assertEqual(r['version'], toc_field('Version'))
        self.assertEqual(r['character'], 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE')
        self.assertEqual(r['modules']['Satchel']['own'], {'free': 3})
        self.assertEqual(r['modules']['Satchel']['job'], 'one fate for every stack')
        self.assertEqual(r['modules']['Broken']['state'], 'stopped')
        self.assertIn('oops', r['errors'][0]['message'])
        self.assertTrue(any(e['e'] == 'BAG_UPDATE' for e in r['session']['entries']))

    def test_slash_without_a_word_says_what_it_does(self):
        s = self.make()
        s.login()
        s.run("SlashCmdList.FOREVERSQUIRE_FS('')")
        self.assertEqual(s.ev('fake.reloads'), 0)
        self.assertIn('/fs debug', s.pyev('fake.chat')[-1])


INIT = '''
local _, FS = ...
FS.test = {order = {}, heard = 0}
FS.module('First', {init = function() table.insert(FS.test.order, 'First') end})
local S = FS.module('Second', {init = function() table.insert(FS.test.order, 'Second') end})
S:listen('Core.ready', function() table.insert(FS.test.order, 'ready') end)
S:listen('BAG_UPDATE', function() FS.test.heard = FS.test.heard + 1 end)
'''


class BootTests(SquireCase):
    def test_modules_start_in_order_and_then_ready_is_announced(self):
        s = self.make()
        s.module(INIT)
        s.login()
        self.assertEqual(s.pyev('NS.test.order'), ['First', 'Second', 'ready'])
        self.assertTrue(s.ev('NS.ready'))

    def test_another_addons_load_is_not_ours(self):
        s = self.make()
        s.module(INIT)
        s.fire('ADDON_LOADED', 'Questie')
        self.assertIsNone(s.ev('NS.ready'))

    def test_with_arthasforever2_on_nothing_of_foreversquire_runs(self):
        s = self.make(before='fake.loaded.ArthasForever2 = true', start=None)   # no saved file of ours at all
        s.module(INIT)
        s.login()
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev('NS.test.heard'), 0)
        self.assertEqual(s.pyev('NS.test.order') or [], [])
        self.assertIsNone(s.ev('ForeverSquireDB'))                    # its saved data is not even touched
        # OTHER-17 (11-29: "push all to her computer"): it turns ArthasForever2 off for this character and offers a reload
        self.assertEqual(s.pyev('fake.disabled'), [['ArthasForever2']])
        self.assertIn('ForeverSquire takes over', s.pyev('fake.chat')[-1])
        self.assertTrue(s.ev('ForeverSquireTakeOver ~= nil'))
        s.run('ForeverSquireTakeOver.button.scripts.OnClick(ForeverSquireTakeOver.button)')
        self.assertEqual(s.ev('fake.reloads'), 1)

    def test_where_the_game_will_not_turn_it_off_he_is_told_to(self):
        s = self.make(before='fake.loaded.ArthasForever2 = true; C_AddOns.DisableAddOn = nil', start=None)
        s.module(INIT)
        s.login()
        self.assertEqual(s.ev('NS.test.heard'), 0)
        self.assertIn('ArthasForever2 is on', s.pyev('fake.chat')[-1])

    def test_arthasforever2_loading_after_us_halts_us_at_login(self):
        s = self.make()
        s.module(INIT)
        s.fire('ADDON_LOADED', 'ForeverSquire')
        s.run('fake.loaded.ArthasForever2 = true')
        s.fire('PLAYER_LOGIN')
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev('NS.test.heard'), 0)
        self.assertEqual(s.ev("NS.state('Second')"), 'halted')


if __name__ == '__main__':
    unittest.main()
