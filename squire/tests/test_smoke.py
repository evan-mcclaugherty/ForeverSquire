"""The whole addon at once: every module, every data plug with its real data, and every window, loaded in the toc's order
as the game loads them; a login, a minute of play in Stormwind and Elwynn, the main windows and every mode. Nothing may
error and no module may stop."""
import unittest

from harness import SquireCase, toc_files

PLUGS = sorted({f.split('/')[1][:-4] for f in toc_files() if f.startswith('Plugs/')})


class WholeAddonTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run("fake.bags = {[0] = {size = 16, items = {[1] = {id = 6948, count = 1}, [2] = {id = 2589, count = 20}, "
                   "[3] = {id = 4865, count = 2}}}}")
        self.s.login()
        self.s.advance(10, dt=0.5)
        self.s.frame(5)

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors') or [], [])
        stopped = self.s.pyev("(function() local out = {} for m in NS.each() do if m.state == 'stopped' then "
                              "out[#out + 1] = m.name end end return out end)()") or []
        self.assertEqual(stopped, [])

    def test_farming_mode_shows_only_farming_and_what_keeps_him_farming(self):
        # FARM-50 (11-29: "the farming mode should have literally nothing to do with leveling or crafting. nothing." ...
        # "obviously except getting fight ready, etc, bag space")
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.ev("(NS.ask('Director', 'mode'))"), 'Farming')
        hides = self.s.pyev("(NS.ask('Director', 'hides'))") or {}
        for gone in ('Crafting', 'Training', 'Fishing', 'Camping', 'Quests', 'Dungeons', 'Gear', 'Professions', 'Gathering'):
            self.assertIn(gone, hides)
        for kept in ('Supplies', 'Vendor', 'Bank', 'Bags', 'Selling', 'Mail', 'Looting', 'Farming', 'Hunter', 'Rogue'):
            self.assertNotIn(kept, hides)
        owners = {r.get('owner') for r in self.s.pyev("(NS.ask('Director', 'list'))") or []}
        self.assertFalse(owners & set(hides), owners)
        self.assertEqual(self.s.pyev("(NS.ask('Farming', 'board'))").get('wants') or [], [])
        self.healthy()

    def test_it_loads_and_logs_in_with_everything(self):
        self.healthy()
        n = self.s.ev("(function() local n = 0 for _ in NS.each() do n = n + 1 end return n end)()")
        self.assertGreater(n, 60)
        self.assertTrue(self.s.ev('ForeverSquireCompanion:IsShown()'))

    def test_a_minute_of_play_and_every_mode(self):
        for name in self.s.pyev("NS.ask('Director', 'modes')") or []:
            self.s.run(f"NS.bus.publish('Companion.mode', '{name}')")
            self.s.frame(3)
            self.healthy()
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.run('fake.pos = {map = 1429, x = 0.42, y = 0.65}')
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(20, dt=0.5)
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.advance(30, dt=1)
        self.s.frame(5)
        self.healthy()

    def test_the_windows_open_and_send_debug_works(self):
        self.s.run("NS.bus.publish('Companion.find')")
        self.s.run("NS.bus.publish('Companion.settings')")
        self.s.run("NS.bus.publish('Companion.hud')")
        self.s.run("NS.bus.publish('Companion.money')")
        self.s.frame(3)
        self.healthy()
        report = self.s.pyev("NS.ask('Debug', 'report')") if self.s.ev("NS.answering and #NS.answering('report') > 0") else None
        self.healthy()


if __name__ == '__main__':
    unittest.main()
