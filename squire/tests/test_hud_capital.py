"""12-04, FARM-49i: "the only time you have to KEEP the HUD on but turn OFF the blots and the tracker switching is in major
cities. i like the HUD ON but i don't want to track anything and i don't want to see dark spots." In a capital the HUD
draws none of Gathering's spots (the dark dots, rings, the next spot) and the ore/herb switcher rests; out of it both
come back."""
import unittest

from test_farm import Base

STORMWIND = "fake.pos = {map = 1453, x = 0.62, y = 0.72}; fake.zone = 'Stormwind City'"    # by the park's herbs
ELWYNN = "fake.pos = {map = 1429, x = 0.207, y = 0.74}; fake.zone = 'Elwynn Forest'"


class CapitalSpotsTests(Base):
    skills = "{{'Herbalism', 186, 225}}"                               # Idlewood's: Stormwind's herbs give no skill

    def marks(self):
        out = None
        for _ in range(12):                                             # the spots are built a frame at a time
            out = self.s.pyev("NS.ask('Gathering', 'hudMarks', {hud = true})") or []
            built = self.s.pyev("(function() for m in NS.each() do if m.name == 'Gathering' then "
                                "return m.spotsOn(NS.game.position().map) ~= nil end end end)()")
            if built:
                return self.s.pyev("NS.ask('Gathering', 'hudMarks', {hud = true})") or []
            self.s.frame(10)
            self.s.advance(0.5)
        return out

    def go(self, where):
        self.s.run(where)
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)

    def test_no_dark_dots_on_the_hud_in_a_capital(self):
        s = self.s
        s.run("fake.tracking[2].active = true")
        s.fire('MINIMAP_UPDATE_TRACKING')
        self.go(STORMWIND)
        self.assertEqual(self.marks(), [])
        s.run("fake.pos = {map = 1429, x = 0.40, y = 0.80}; fake.zone = 'Elwynn Forest'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.advance(1)
        self.assertIn('dot', [m.get('shape') for m in self.marks()])   # out of it, the dark dots are back


class CapitalSwitcherTests(Base):
    skills = "{{'Mining', 50, 75}, {'Herbalism', 30, 75}}"

    def test_the_switcher_rests_in_a_capital(self):
        s = self.s
        s.run("fake.tracking[2].active = true")                       # Find Herbs on
        s.fire('MINIMAP_UPDATE_TRACKING')
        s.run("local o = NS.game.setTracking; SETS = {}; "
              "NS.game.setTracking = function(n, v) SETS[#SETS + 1] = tostring(n); return o(n, v) end")
        s.run(STORMWIND)
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.advance(1)
        s.fire('PLAYER_STARTED_MOVING')
        s.run("NS.bus.publish('HUD.shown', true)")
        s.advance(7, dt=0.05)
        self.assertEqual(s.pyev('SETS') or [], [])                      # nothing switched
        self.assertTrue(s.ev("fake.trackingOn('Find Herbs')"))
        s.run(ELWYNN)
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.advance(3.5, dt=0.05)
        self.assertIn('Find Minerals', s.pyev('SETS') or [])             # out of it, switching again


if __name__ == '__main__':
    unittest.main()
