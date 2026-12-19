"""Bus: delivery order, the queue, storms, and game events registered only when wanted (squire/spec/foundation.md)."""
import unittest

from harness import SquireCase


class BusTests(SquireCase):
    def test_announcements_made_during_a_delivery_wait_their_turn(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {log = {}}
local X = FS.module('Xray', {})
FS.test.x = X
local A = FS.module('Able', {})
A:listen('Xray.go', function() table.insert(FS.test.log, 'A heard go'); A:announce('next') end)
local B = FS.module('Baker', {})
B:listen('Xray.go', function() table.insert(FS.test.log, 'B heard go') end)
local C = FS.module('Charlie', {})
C:listen('Able.next', function() table.insert(FS.test.log, 'C heard next') end)
''')
        s.login()
        s.run("NS.test.x:announce('go')")
        self.assertEqual(s.pyev('NS.test.log'), ['A heard go', 'B heard go', 'C heard next'])

    def test_a_storm_is_cut_and_the_rest_waits_for_the_next_frame(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {n = 0}
local L = FS.module('Looper', {})
FS.test.l = L
L:listen('Looper.ping', function() FS.test.n = FS.test.n + 1; L:announce('ping') end)
''')
        s.login()
        s.run("NS.test.l:announce('ping')")
        first = s.ev('NS.test.n')
        self.assertLessEqual(first, 1000)
        self.assertGreaterEqual(len(s.pyev('NS.bus.storms')), 1)
        s.frame()
        self.assertGreater(s.ev('NS.test.n'), first)              # it goes on, a frame at a time
        s.run("NS.setEnabled('Looper', false)")
        s.frame(3)

    def test_a_game_event_is_registered_only_once_a_module_listens(self):
        s = self.make()
        s.login()
        self.assertIsNone(s.ev("NS.game.registered['GUILDBANKFRAME_OPENED']"))
        s.module("local _, FS = ...; FS.module('Mailer', {}):listen('GUILDBANKFRAME_OPENED', function() end)")
        self.assertTrue(s.ev("NS.game.registered['GUILDBANKFRAME_OPENED']"))

    def test_the_combat_log_is_never_registered(self):
        s = self.make()
        s.module("local _, FS = ...; FS.module('Fights', {}):listen('COMBAT_LOG_EVENT_UNFILTERED', function() end)")
        s.login()
        self.assertIsNone(s.ev("NS.game.registered['COMBAT_LOG_EVENT_UNFILTERED']"))
        self.assertEqual(s.pyev('fake.forbidden'), [])

    def test_an_event_name_the_client_lacks_does_not_stop_the_rest(self):
        s = self.make(before="fake.knownEvents = {ADDON_LOADED = true, PLAYER_LOGIN = true, PLAYER_LOGOUT = true, "
                             "PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true, BAG_UPDATE = true}")
        s.module('''
local _, FS = ...
FS.test = {bags = 0}
local M = FS.module('Picky', {})
M:listen('NOT_AN_EVENT', function() end)
M:listen('BAG_UPDATE', function() FS.test.bags = FS.test.bags + 1 end)
''')
        s.login()
        self.assertFalse(s.ev("NS.game.registered['NOT_AN_EVENT']"))
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev('NS.test.bags'), 1)


if __name__ == '__main__':
    unittest.main()
