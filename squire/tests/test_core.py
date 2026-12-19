"""Core: modules, asks, state, settings (squire/spec/foundation.md, Core)."""
import unittest

from harness import SquireCase

TWO = '''
local _, FS = ...
FS.test = FS.test or {}
local A = FS.module('Alpha', {job = 'breaks'})
A:listen('BAG_UPDATE', function() error('boom') end)
A:answer('hello', function() return 'hi' end)
local B = FS.module('Beta', {job = 'counts'})
FS.test.heard = 0
B:listen('BAG_UPDATE', function() FS.test.heard = FS.test.heard + 1 end)
B:answer('plus', function(n) return n + 1 end)
FS.test.stopped = {}
B:listen('Core.moduleStopped', function(name, msg) table.insert(FS.test.stopped, name) end)
'''


class CoreTests(SquireCase):
    def test_a_module_answers_what_it_is_asked(self):
        s = self.make()
        s.module(TWO)
        s.login()
        self.assertEqual(s.ev("NS.ask('Beta', 'plus', 2)"), 3)
        self.assertIsNone(s.ev("NS.ask('Beta', 'nothing')"))
        self.assertIsNone(s.ev("NS.ask('Nobody', 'plus', 2)"))

    def test_an_error_stops_only_its_own_module(self):
        s = self.make()
        s.module(TWO)
        s.login()
        s.fire('BAG_UPDATE', 0)
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev("NS.state('Alpha')"), 'stopped')
        self.assertEqual(s.ev("NS.state('Beta')"), 'ready')
        self.assertEqual(s.ev('NS.test.heard'), 2)
        self.assertEqual(s.pyev('NS.test.stopped'), ['Alpha'])
        errors = s.pyev('NS.errors')
        self.assertEqual(len(errors), 1)
        self.assertEqual(errors[0]['module'], 'Alpha')
        self.assertIn('boom', errors[0]['message'])
        self.assertIsNone(s.ev("NS.ask('Alpha', 'hello')"))       # a stopped module answers nothing

    def test_a_module_announces_only_under_its_own_name(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {got = {}}
local B = FS.module('Satchel', {})
FS.test.bags = B
local L = FS.module('Listener', {})
L:listen('Satchel.changed', function(n) table.insert(FS.test.got, n) end)
''')
        s.login()
        s.run("NS.test.bags:announce('changed', 7)")
        self.assertEqual(s.pyev('NS.test.got'), [7])

    def test_names_are_checked(self):
        s = self.make()
        with self.assertRaises(Exception):
            s.module("local _, FS = ...; FS.module('Core', {})")
        with self.assertRaises(Exception):
            s.module("local _, FS = ...; FS.module('lowercase', {})")
        s.module("local _, FS = ...; FS.module(\"Ashgrove's Ledger\", {})")          # an apostrophe is fine
        self.assertEqual(s.ev('''NS.state("Ashgrove's Ledger")'''), 'ready')


SETTINGS = '''
local _, FS = ...
FS.test = {changed = {}}
local M = FS.module('Tuning', {settings = {
    {key = 'n', default = 5, min = 1, max = 10, words = 'how many'},
    {key = 'mine', default = 'a', choices = {'a', 'b'}, scope = 'character', words = 'which'},
}})
M:listen('Core.settingChanged', function(name, key, value) table.insert(FS.test.changed, name .. ':' .. key .. '=' .. tostring(value)) end)
'''


class BlockTests(SquireCase):
    """OTHER-14d, 14e, 14j, 14l rebuilt (11-30: "when lenna abandons quests it causes oneforall to causes errors and force
    to disable")."""
    def test_a_forbidden_action_in_gamepad_style_is_kept_with_what_we_did_before(self):
        s = self.make()
        s.run('fake.style = 1')                                                # her gamepad interface
        s.login()
        s.advance(2)
        s.run("NS.recorder.note('action', 'abandon', 226)")
        s.advance(3)
        s.fire('ADDON_ACTION_FORBIDDEN', 'OneForAll', 'SetPreferredGamepadInteractTarget()')
        blocks = s.pyev('ForeverSquireDB.modules.Debug.account.blocks')
        self.assertEqual((blocks[0]['addon'], blocks[0]['kind']), ('OneForAll', 'ADDON_ACTION_FORBIDDEN'))
        self.assertTrue(any('abandon 226' in t for t in blocks[0]['ours']), blocks[0]['ours'])
        self.assertEqual(s.ev('fake.cvars.taintLog'), '1')
        self.assertIn('press Ignore, not Disable', ' '.join(s.pyev('fake.chat') or []))
        self.assertTrue(s.pyev("NS.debug.report()")['blocks'])


    def test_shortest_path_blocked_in_gamepad_style_is_switched_off(self):         # OTHER-14s (12-03)
        # "lennas computer keeps forcing her to disable shortest path addon ... it gets stuck in this loop"
        s = self.make()
        s.run('fake.style = 1')                                                # her gamepad interface
        s.login()
        s.advance(2)
        s.fire('ADDON_ACTION_FORBIDDEN', 'ForeverCore', 'SetPreferredGamepadInteractTarget()')
        self.assertEqual([d[0] for d in s.pyev('fake.disabled')], ['ShortestPathForever', 'ForeverCore'])
        chat = ' '.join(s.pyev('fake.chat') or [])
        self.assertIn('Shortest Path and ForeverCore are switched off from your next reload', chat)
        self.assertNotIn('not Disable', chat)                                  # one line, not two
        s.fire('ADDON_ACTION_FORBIDDEN', 'ShortestPathForever', 'SetPreferredGamepadInteractTarget()')
        self.assertEqual(len(s.pyev('fake.disabled')), 2)                      # once
        self.assertEqual(s.pyev('NS.debug.report()')['spfOff']['off'], ['ShortestPathForever', 'ForeverCore'])

    def test_with_mouse_and_keys_shortest_path_stays(self):                     # OTHER-14s: gamepad play only
        s = self.make()
        s.login()
        s.advance(2)
        s.fire('ADDON_ACTION_FORBIDDEN', 'ShortestPathForever', 'CastSpellByName()')
        self.assertFalse(s.pyev('fake.disabled'))


class SettingTests(SquireCase):
    def test_a_setting_starts_at_its_default_and_keeps_a_value_in_range(self):
        s = self.make()
        s.module(SETTINGS)
        self.assertEqual(s.ev("NS.setting('Tuning', 'n')"), 5)      # before the saved data is read
        s.login()
        self.assertTrue(s.ev("NS.setSetting('Tuning', 'n', 7)"))
        self.assertEqual(s.ev("NS.setting('Tuning', 'n')"), 7)
        self.assertEqual(s.pyev('NS.test.changed'), ['Tuning:n=7'])

    def test_a_value_out_of_range_or_of_another_kind_is_never_stored(self):
        s = self.make()
        s.module(SETTINGS)
        s.login()
        s.run("NS.setSetting('Tuning', 'n', 7)")
        ok, why = s.ev("NS.setSetting('Tuning', 'n', 11)")
        self.assertFalse(ok)
        self.assertEqual(why, 'out of range')
        ok, why = s.ev("NS.setSetting('Tuning', 'n', 'x')")
        self.assertFalse(ok)
        ok, why = s.ev("NS.setSetting('Tuning', 'mine', 'c')")
        self.assertFalse(ok)
        self.assertEqual(s.ev("NS.setting('Tuning', 'n')"), 7)

    def test_a_character_setting_belongs_to_that_character(self):
        s = self.make()
        s.module(SETTINGS)
        s.login()
        s.run("NS.setSetting('Tuning', 'mine', 'b')")
        self.assertEqual(s.ev("NS.setting('Tuning', 'mine')"), 'b')
        s.run("fake.last = 'Ashgrove'")
        self.assertEqual(s.ev("NS.setting('Tuning', 'mine')"), 'a')

    def test_settings_survive_a_reload(self):
        s = self.make()
        s.module(SETTINGS)
        s.login()
        s.run("NS.setSetting('Tuning', 'n', 9)")
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.module(SETTINGS)
        s2.login()
        self.assertEqual(s2.ev("NS.setting('Tuning', 'n')"), 9)


SWITCH = '''
local _, FS = ...
FS.test = {heard = 0}
local M = FS.module('Tinker', {})
M:listen('BAG_UPDATE', function() FS.test.heard = FS.test.heard + 1 end)
M:answer('on', function() return true end)
'''


class SwitchTests(SquireCase):
    def test_a_switched_off_module_hears_and_answers_nothing(self):
        s = self.make()
        s.module(SWITCH)
        s.login()
        self.assertTrue(s.ev("NS.setEnabled('Tinker', false)"))
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev('NS.test.heard'), 0)
        self.assertIsNone(s.ev("NS.ask('Tinker', 'on')"))
        s.run("NS.setEnabled('Tinker', true)")
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev('NS.test.heard'), 1)
        self.assertTrue(s.ev("NS.ask('Tinker', 'on')"))

    def test_off_stays_off_after_a_reload(self):
        s = self.make()
        s.module(SWITCH)
        s.login()
        s.run("NS.setEnabled('Tinker', false)")
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.module(SWITCH)
        s2.login()
        self.assertEqual(s2.ev("NS.state('Tinker')"), 'off')

    def test_the_foundation_cannot_be_switched_off(self):
        s = self.make()
        s.login()
        for name in ('Core', 'Debug', 'Boot'):
            self.assertFalse(s.ev(f"NS.setEnabled('{name}', false)"))
            self.assertEqual(s.ev(f"NS.state('{name}')"), 'ready')

    def test_switching_a_stopped_module_back_on_starts_it_again(self):
        s = self.make()
        s.module(TWO)
        s.login()
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev("NS.state('Alpha')"), 'stopped')
        s.run("NS.setEnabled('Alpha', false)")
        s.run("NS.setEnabled('Alpha', true)")
        self.assertEqual(s.ev("NS.state('Alpha')"), 'ready')


class DebugKeepTests(SquireCase):
    """OTHER-14q (11-30 later: Lenna pressed Send debug twice, for the leather and for the gizmos; one report was kept,
    the second over the first, before her app took it)."""
    def test_two_presses_keep_both_reports_and_the_app_reads_both(self):
        import sys
        from harness import ROOT
        sys.path.insert(0, str(ROOT))
        from forever import savedvars, sync
        s = self.make()
        s.login()
        s.advance(2)
        s.run('NS.debug.send()')
        s.advance(5)
        s.run('NS.debug.send()')
        db = savedvars.load_text('ForeverSquireDB = ' + s.logout())
        reps = sync.squire_debug(db)
        self.assertEqual(len(reps), 2)
        self.assertLess(reps[0]['at'], reps[1]['at'])
        for _ in range(3):
            s.advance(5)
            s.run('NS.debug.send()')
        db = savedvars.load_text('ForeverSquireDB = ' + s.logout())
        self.assertEqual(len(sync.squire_debug(db)), 3)                       # the last three wait for the app



class SettleTests(SquireCase):
    """OTHER-11p (12-02): work that follows a burst (a sale every 0.25 s) runs once it has been quiet, FS.SETTLE_MAX at most
    after the first; inside a press at once."""
    def test_a_burst_is_one_run_after_it_and_a_press_runs_at_once(self):
        s = self.make()
        s.login()
        s.run("NS.test = {m = NS.module('Settler', {})}; RUNS = 0")
        for _ in range(8):
            s.run("NS.settle(NS.test.m, 'x', 1, function() RUNS = RUNS + 1 end)")
            s.advance(0.25)
        self.assertEqual(s.ev('RUNS'), 0)                                          # still selling
        s.advance(1.2)
        self.assertEqual(s.ev('RUNS'), 1)                                          # once, after the last
        for _ in range(30):                                                        # a burst that never stops
            s.run("NS.settle(NS.test.m, 'y', 1, function() RUNS = RUNS + 1 end)")
            s.advance(0.25)
        self.assertGreaterEqual(s.ev('RUNS'), 2)                                   # FS.SETTLE_MAX: it ran meanwhile
        s.run("NS.act(function() NS.settle(NS.test.m, 'z', 1, function() RUNS = 100 end) end)")
        self.assertEqual(s.ev('RUNS'), 100)                                        # a press: at once


if __name__ == '__main__':
    unittest.main()
