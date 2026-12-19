"""The game adapter: who the character is, the client's facts, and the secure buttons with Forever's quirks
(squire/spec/foundation.md, Game adapter; QUIRKS.md Q-SEC-11..22, OTHER-15)."""
import unittest

from harness import SquireCase, toc_field

ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'


class WhoTests(SquireCase):
    def test_the_character_is_filed_as_arthasforever2_files_it(self):
        s = self.make()
        s.login()
        self.assertEqual(s.ev('NS.game.me()'), ME)

    def test_an_empty_realm_is_never_a_realm(self):
        s = self.make()
        s.login()
        s.ev('NS.game.me()')
        s.run("fake.realm = ''")
        self.assertEqual(s.ev('NS.game.me()'), ME)                   # the last one this session gave
        saved = s.logout()
        s2 = self.make(saved=saved, before="fake.realm = ''")
        s2.login()
        self.assertEqual(s2.ev('NS.game.me()'), ME)                  # the one saved for this name
        s3 = self.make(before="fake.realm = ''")
        s3.login()
        self.assertEqual(s3.ev('NS.game.me()'), 'Corwin Sparkwright-Forever')

    def test_a_character_without_a_last_name(self):
        s = self.make(before="fake.last = nil")
        s.login()
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin-CAMWOW US2 Realm 3 PvE')

    def test_the_version_comes_from_the_toc(self):
        s = self.make()
        self.assertEqual(s.ev('NS.game.version()'), toc_field('Version'))

    def test_gamepad_style_means_no_game_windows_opened(self):
        s = self.make(before='fake.style = 1')
        self.assertTrue(s.ev('NS.game.gamepad()'))
        self.assertFalse(s.ev('NS.game.mayOpenWindows()'))
        s2 = self.make()
        self.assertTrue(s2.ev('NS.game.mayOpenWindows()'))


PRESSES = '''
local _, FS = ...
FS.test = {pressed = {}, waiting = {}}
local M = FS.module('Presser', {})
M:listen('Game.pressed', function(id, name) table.insert(FS.test.pressed, tostring(id) .. '@' .. name) end)
M:listen('Game.armWaiting', function(name) table.insert(FS.test.waiting, name) end)
'''

BUTTON = 'ForeverSquireTodoButton'


class ButtonTests(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.module(PRESSES)
        self.s.login()
        self.s.run("NS.game.button('To do')")

    def test_a_button_takes_both_halves_of_a_press(self):
        self.assertEqual(self.s.pyev(f'{BUTTON}.clicks'), ['AnyUp', 'AnyDown'])
        self.assertTrue(self.s.ev(f'{BUTTON}.secure'))

    def test_one_press_acts_once_though_the_template_runs_on_both_halves(self):
        s = self.s
        s.run("NS.game.arm('To do', {id = 'open-1', type = 'item', item = '0 5'})")
        self.assertEqual(s.ev(f"{BUTTON}:GetAttribute('item')"), '0 5')
        s.run(f"fake.press('{BUTTON}')")
        runs = s.pyev('fake.secureRuns')
        self.assertEqual(len(runs), 1)
        self.assertTrue(runs[0]['down'])                              # ActionButtonUseKeyDown on: the down acts
        self.assertEqual(s.pyev('NS.test.pressed'), ['open-1@To do'])

    def test_a_slot_that_lost_its_item_uses_the_item_never_what_is_there(self):   # OTHER-19a (12-16)
        # "5x bad argument #1 to '?' (Usage: local result = C_Item.IsEquippableItem(itemInfo))": the Quick button aimed
        # at bag 0 slot 11 after the item had left it
        s = self.s
        s.run("fake.bags = {[0] = {size = 16, items = {[5] = {id = 16882, count = 1}}}}")
        s.run("NS.game.arm('To do', {id = 'openBox', type = 'item', item = '0 5', itemId = 16882})")
        s.run(f"fake.press('{BUTTON}')")
        self.assertEqual(s.pyev('fake.secureRuns')[-1]['item'], '0 5')               # still there: that very box
        s.run("fake.bags = {[0] = {size = 16, items = {[2] = {id = 16882, count = 1}, [5] = {id = 858, count = 3}}}}")
        s.run(f"fake.press('{BUTTON}')")
        self.assertEqual(s.pyev('fake.secureRuns')[-1]['item'], 'item:16882')       # moved: by its item, not the potion
        s.run("fake.bags = {[0] = {size = 16, items = {}}}")
        s.run("NS.game.arm('To do', {id = 'openBox2', type = 'item', item = '0 5', itemId = 16882})")
        s.run(f"fake.press('{BUTTON}')")
        self.assertEqual(s.pyev('fake.secureRuns')[-1]['item'], 'item:16882')       # gone: nothing at the slot is used

    def test_with_key_down_off_the_up_acts(self):
        s = self.s
        s.run("fake.cvars.ActionButtonUseKeyDown = false")
        s.run("NS.game.arm('To do', {id = 'cast', type = 'spell', spell = 'Disenchant'})")
        s.run(f"fake.press('{BUTTON}')")
        runs = s.pyev('fake.secureRuns')
        self.assertEqual(len(runs), 1)
        self.assertFalse(runs[0]['down'])

    def test_a_held_type_never_comes_back_once_disarmed(self):
        s = self.s
        s.run("NS.game.arm('To do', {id = 'kit', type = 'macro', macrotext = '/use Armor Kit'})")
        s.run(f"fake.press('{BUTTON}')")
        s.run("NS.game.disarm('To do')")
        s.run(f"fake.press('{BUTTON}')")
        self.assertEqual(len(s.pyev('fake.secureRuns')), 1)
        for key in ('type', 'item', 'spell', 'macrotext', 'unit', 'target-bag', 'target-slot'):
            self.assertIsNone(s.ev(f"{BUTTON}:GetAttribute('{key}')"))

    def test_an_arm_in_a_fight_waits_for_the_end(self):
        s = self.s
        s.run('fake.enterCombat()')
        self.assertFalse(s.ev("NS.game.arm('To do', {id = 'drink', type = 'item', item = 'Morning Glory Dew'})"))
        self.assertIsNone(s.ev(f"{BUTTON}:GetAttribute('type')"))
        self.assertEqual(s.pyev('NS.test.waiting'), ['To do'])
        s.run('fake.leaveCombat()')
        self.assertEqual(s.ev(f"{BUTTON}:GetAttribute('item')"), 'Morning Glory Dew')

    def test_the_addons_own_press_is_reported_without_a_secure_action(self):
        s = self.s
        s.run("NS.game.arm('To do', {id = 'go-mailbox'})")
        s.run(f"fake.press('{BUTTON}')")
        self.assertEqual(s.pyev('fake.secureRuns'), [])
        self.assertEqual(s.pyev('NS.test.pressed'), ['go-mailbox@To do'])

    def test_no_such_secure_action(self):
        with self.assertRaises(Exception):
            self.s.run("NS.game.arm('To do', {id = 'x', type = 'click'})")


if __name__ == '__main__':
    unittest.main()
