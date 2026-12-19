"""SKILL-08b (11-22: "in the fishing tournament will you alert me the second i have the 40 winning fish? like a very
obvious alert even with a sound or something and pop up"): at 40 Speckled Tastyfish during the tournament, the raid
warning, the alarm three times, the taskbar flash and a big box until he presses it or hands them in."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()

CLIENT = """
M.items[90900] = {name = 'Speckled Tastyfish', sell = 0, class = 15}
T_flash, T_warn = 0, {}
function FlashClientIcon() T_flash = T_flash + 1 end
RaidWarningFrame = CreateFrame('Frame', 'RaidWarningFrame')
function RaidNotice_AddMessage(frame, text) T_warn[#T_warn + 1] = text end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class FishAlertTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("""M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')
            M.settle()
            NS2.store:set('calendar', 'account', {offset = 0, events = {{title = 'Stranglethorn Fishing Extravaganza',
                start = M.server - 60, finish = M.server + 7200}}})
            M.sounds = {}; M.printed = {}""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def catch(self, n):
        self.lua.execute(f"M.give(90900, {n}); M.fire('BAG_UPDATE_DELAYED'); M.advance(3)")

    def test_at_40_the_whole_alert_at_once(self):
        self.catch(39)
        self.assertEqual(self.ev('#M.sounds'), 0)
        self.assertFalse(self.ev("NS2.Field.fishBox() and NS2.Field.fishBox():IsShown() or false"))
        self.catch(1)
        self.assertEqual(self.ev('#M.sounds'), 3)                                       # the alarm three times
        self.assertEqual(self.ev('T_flash'), 1)
        self.assertIn('40 Speckled Tastyfish: to Riggle Bassbait, NOW!', self.ev('T_warn[1]'))
        self.assertTrue(self.ev('NS2.Field.fishBox():IsShown()'))

    def test_it_comes_again_until_pressed_and_goes_when_handed_in(self):
        self.catch(40)
        self.lua.execute('M.advance(16)')
        self.assertEqual(self.ev('#M.sounds'), 6)                                       # again 15 s on
        self.lua.execute("NS2.Field.fish.dismissed = true; NS2.Field.fishBox():Hide(); M.advance(20)")
        self.assertEqual(self.ev('#M.sounds'), 6)                                       # pressed: quiet
        self.lua.execute("M.bags[0] = {}; M.fire('BAG_UPDATE_DELAYED'); M.advance(2)")    # handed in
        self.assertIsNone(self.ev('NS2.Field.fish.at'))

    def test_outside_the_tournament_nothing(self):
        self.lua.execute("NS2.store:set('calendar', 'account', {offset = 0, events = {{title = 'Stranglethorn Fishing "
                         "Extravaganza', start = M.server + 3600, finish = M.server + 10800}}})")
        self.catch(40)
        self.assertEqual(self.ev('#M.sounds'), 0)

    def test_a_try_shows_it_now(self):
        self.lua.execute("NS2.commands.fishalert('')")
        self.assertTrue(self.ev('NS2.Field.fishBox():IsShown()'))
        self.assertGreaterEqual(self.ev('#M.sounds'), 1)


if __name__ == '__main__':
    unittest.main()
