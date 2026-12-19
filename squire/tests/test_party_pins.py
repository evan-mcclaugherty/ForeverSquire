"""OTHER-02e (12-03, ForeverTogether taken out of the game: "i like the party icons on the maps can we fit that in
somewhere else?"): the party's portraits on the minimap and the world map, through the map library (HereBeDragons)."""
import unittest

from harness import SquireCase

# the map library as another addon carries it (RareScanner on his PC): what it was asked to show, by icon
HBD = """
PINS = {mini = {}, world = {}, adds = 0}
LibStub = function(name, quiet)
    if name ~= 'HereBeDragons-Pins-2.0' then return nil end
    return {
        AddMinimapIconMap = function(self, ref, icon, map, x, y, parent, edge)
            PINS.mini[icon] = {map = map, x = x, y = y, edge = edge}; PINS.adds = PINS.adds + 1; icon:Show() end,
        RemoveMinimapIcon = function(self, ref, icon) PINS.mini[icon] = nil end,
        AddWorldMapIconMap = function(self, ref, icon, map, x, y) PINS.world[icon] = {map = map, x = x, y = y} end,
        RemoveWorldMapIcon = function(self, ref, icon) PINS.world[icon] = nil end,
    }
end
function PINCOUNT(t) local n = 0 for _ in pairs(PINS[t]) do n = n + 1 end return n end
function PINAT(t) for _, p in pairs(PINS[t]) do return p end end
"""


class PartyPinsTests(SquireCase):
    def setUp(self):
        self.s = self.make(ui=True)
        self.s.run(HBD)
        self.s.run('fake.pos = {map = 1429, x = 0.40, y = 0.50}')
        self.s.login()
        self.s.advance(2)

    def join(self, x=0.45, y=0.50):
        self.s.run("fake.joinParty('Lenna', 'Bumblewit', {pos = {map = 1429, x = %f, y = %f}})" % (x, y))
        self.s.fire('GROUP_ROSTER_UPDATE')
        self.s.advance(1)

    def test_her_portrait_is_on_the_minimap_and_the_world_map_in_a_party(self):
        self.assertEqual(self.s.ev("PINCOUNT('mini')"), 0)
        self.join()
        self.assertEqual(self.s.ev("PINCOUNT('mini')"), 1)
        self.assertEqual(self.s.ev("PINCOUNT('world')"), 1)
        p = self.s.pyev("PINAT('mini')")
        self.assertEqual((p['map'], round(p['x'], 2), round(p['y'], 2), p['edge']), (1429, 0.45, 0.5, True))
        self.s.run("fake.leaveParty()")
        self.s.fire('GROUP_ROSTER_UPDATE')
        self.s.advance(1)
        self.assertEqual((self.s.ev("PINCOUNT('mini')"), self.s.ev("PINCOUNT('world')")), (0, 0))

    def test_close_by_the_minimap_portrait_steps_aside(self):
        self.join(x=0.4005, y=0.50)                                      # a few yards off: off his own arrow
        self.assertEqual(self.s.ev("PINCOUNT('mini')"), 0)
        self.assertEqual(self.s.ev("PINCOUNT('world')"), 1)

    def test_off_in_settings_nothing_shows(self):
        self.s.run("NS.setSetting('Wayfinding', 'partyPins', false)")
        self.join()
        self.assertEqual((self.s.ev("PINCOUNT('mini')"), self.s.ev("PINCOUNT('world')")), (0, 0))


if __name__ == '__main__':
    unittest.main()
