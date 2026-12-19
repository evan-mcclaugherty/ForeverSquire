"""Travel and Wayfinding (squire/spec/travel.md): in a town, near, minutes, arrived; read on zone changes and only while
moving; nothing inside an instance; the arrow turned toward what the button is on."""
import math
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData']


def mailbox_spot(s):
    """A Goldshire mailbox of the guide, as fake.pos takes it (0-1)."""
    return s.pyev("(function() for _, p in ipairs(NS.ask('World', 'places', 'mailbox')) do "
                  "if p.map == 1429 and p.side ~= 'H' then return {p.x / 100, p.y / 100} end end end)()")


class TravelTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.login()

    def stand(self, map_id, x, y):
        self.s.run(f'fake.pos = {{map = {map_id}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')

    def test_in_the_open_is_not_a_town_beside_a_mailbox_is(self):
        self.stand(1429, 0.70, 0.85)                                  # the forest south-east (30, 30 is beside Stormwind)
        self.assertFalse(self.s.ev("NS.ask('Travel', 'inTown')"))
        x, y = mailbox_spot(self.s)
        self.stand(1429, x + 0.002, y)
        self.assertTrue(self.s.ev("NS.ask('Travel', 'inTown')"))

    def test_a_capital_is_a_town(self):
        self.stand(1453, 0.5, 0.5)
        self.assertTrue(self.s.ev("NS.ask('Travel', 'inTown')"))

    def test_yards_near_and_minutes(self):
        self.stand(1429, 0.40, 0.60)
        place = '{map = 1429, x = 40, y = 64}'                         # 4% of Elwynn south: about 139 yd
        yd = self.s.ev(f"NS.ask('Travel', 'yards', {place})")
        self.assertAlmostEqual(yd, 0.04 * (-7940 + 10254), places=1)
        self.assertTrue(self.s.ev(f"NS.ask('Travel', 'near', {place})"))
        self.assertAlmostEqual(self.s.ev(f"NS.ask('Travel', 'minutes', {place})"), yd * 1.25 / 7 / 60, places=4)
        self.assertFalse(self.s.ev("NS.ask('Travel', 'near', {map = 1429, x = 90, y = 90})"))
        self.assertIsNone(self.s.ev("NS.ask('Travel', 'yards', {map = 1999, x = 1, y = 1})"))   # no such map

    def test_inside_an_instance_there_is_no_position_and_nothing_breaks(self):
        self.s.run("fake.instance = 'party'")
        self.s.fire('PLAYER_ENTERING_WORLD', False, False)
        self.assertFalse(self.s.ev("NS.ask('Travel', 'inTown')"))
        self.assertIsNone(self.s.ev("NS.ask('Travel', 'yards', {map = 1429, x = 40, y = 64})"))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_it_reads_while_moving_and_stops_when_he_stops(self):
        self.stand(1429, 0.40, 0.60)
        self.s.fire('PLAYER_STARTED_MOVING')
        self.assertEqual([(r['owner'], r['label']) for r in self.s.pyev('NS.sched.repeaterList()')], [('Travel', 'moving')])
        self.s.run('fake.pos.y = 0.70')
        self.s.advance(1)
        self.assertAlmostEqual(self.s.ev("NS.ask('Travel', 'here').y"), 70, places=3)
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.assertEqual(self.s.pyev('NS.sched.repeaterList()') or [], [])
        self.s.advance(5 + self.s.ev('NS.FIELD_CALM'))               # the login's one-time reads come due (FS.calm too)
        self.assertEqual(self.s.ev('fake.liveTimers()'), 0)          # nothing keeps running

    def test_on_a_sub_map_with_no_world_place_the_zone_above_is_read(self):      # DATA-23 (11-30 later)
        self.s.run("fake.mapInfo = {[1463] = {mapType = 6, parentMapID = 1429}, [1429] = {mapType = 3, parentMapID = 1415}}; "
                   "fake.pos = {map = 1463, x = 0.4, y = 0.75, above = {map = 1429, x = 0.42, y = 0.65}}")
        p = self.s.pyev('NS.game.position(true)')
        self.assertEqual(p['map'], 1463)
        self.assertEqual((p['zmap'], round(p['zx']), round(p['zy'])), (1429, 42, 65))
        self.assertEqual(p['continent'], 0)                                       # placed in the world by the zone

    def test_the_position_is_read_once_a_frame(self):
        self.stand(1429, 0.40, 0.60)
        self.s.run('NS.test_calls = 0; local f = C_Map.GetBestMapForUnit; C_Map.GetBestMapForUnit = function(u) NS.test_calls = NS.test_calls + 1; return f(u) end')
        self.s.run('for i = 1, 100 do NS.game.position() end')
        self.assertLessEqual(self.s.ev('NS.test_calls'), 1)


class WithTheDirector(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.module('''
local _, FS = ...
FS.test = {}
local B = FS.module('Satchel', {})
FS.test.bags = B
''')
        self.s.login()
        self.s.run("NS.setSetting('Wayfinding', 'compass', true)")          # UI-56c: off by default since 12-02
        self.s.frame()

    def stand(self, map_id, x, y):
        self.s.run(f'fake.pos = {{map = {map_id}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame()

    def test_soon_needs_show_in_a_town_by_travels_word(self):
        self.s.run("NS.bus.publish('Companion.mode', 'No Mode')")
        self.s.run("NS.test.bags:need('junk', {words = 'Sell junk', urgency = 'way', place = {map = 1429, x = 41, y = 66}})")
        self.stand(1429, 0.70, 0.85)
        self.assertEqual(self.s.pyev("(NS.ask('Director', 'list'))") or [], [])        # far: it waits
        self.stand(1429, 0.41, 0.655)
        self.assertEqual([r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))")], ['Sell junk'])   # near now

    def test_arriving_ends_the_find_errand(self):
        self.stand(1429, 0.40, 0.60)
        self.s.run("NS.bus.publish('Find panel.search', 'corina')")
        self.s.run("(function() for i, r in ipairs(NS.ask('Find', 'results')) do if r.place.npc == 54 then NS.bus.publish('Find panel.pick', i) end end end)()")
        self.s.frame()
        self.assertEqual(self.s.pyev("(NS.ask('Director', 'list'))")[0]['owner'], 'Find')
        spot = self.s.pyev("NS.ask('Quest data', 'npc', 54)")
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.run(f"fake.pos = {{map = 1429, x = {spot['x'] / 100}, y = {spot['y'] / 100 + 0.0005}}}")
        self.s.advance(1)
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.frame()
        self.assertEqual(self.s.pyev("(NS.ask('Director', 'list'))") or [], [])

    def test_the_compass_points_at_what_he_picked(self):                               # UI-56
        self.stand(1429, 0.40, 0.70)
        self.s.run("NS.test.bags:need('repair', {words = 'Repair', urgency = 'now', place = {map = 1429, x = 40, y = 60, name = 'Corina Steele'}})")
        self.s.frame()
        way = lambda: self.s.pyev("NS.ask('Wayfinding', 'debug')")
        self.assertTrue(way()['compass'])                                                # the bar always shows
        self.assertIsNone(way().get('stop'))                                             # No Mode: quiet, until a pick
        self.s.run("NS.bus.publish('Companion.pick', 'Satchel:repair')")
        self.s.frame()
        stop = way()['stop']
        self.assertAlmostEqual(stop['x'], 280, places=3)                                 # due north, facing north: the middle
        self.assertIn('Corina Steele', stop['label'])
        self.s.run('fake.facing = math.pi / 2')                                          # he turns to face west
        self.s.fire("ZONE_CHANGED")
        self.assertAlmostEqual(way()['stop']['x'], 560, places=3)                        # north is at his right hand
        self.assertFalse(self.s.ev('ForeverSquireArrow:IsShown()'))                      # the compass replaces the arrow

    def test_with_the_compass_off_nothing_is_drawn_up_there(self):                     # UI-56c (12-02)
        # "what if we just got rid of the compass and put the icons on the screen like they are now": no bar, no arrow;
        # the disc over the next stop and the discs over NPCs show the way
        self.stand(1429, 0.40, 0.70)
        self.s.run("NS.test.bags:need('repair', {words = 'Repair', urgency = 'now', place = {map = 1429, x = 40, y = 60, name = 'Corina Steele'}})")
        self.s.frame()
        self.s.run("NS.setSetting('Wayfinding', 'compass', false)")
        self.s.run("NS.bus.publish('Companion.pick', 'Satchel:repair')")
        self.s.frame()
        self.assertFalse(self.s.ev('ForeverSquireCompass:IsShown()'))
        self.assertFalse(self.s.ev('ForeverSquireArrow:IsShown()'))


class SpfRoadTests(SquireCase):
    """ROUTE-01b (11-30, his "4b": "i'll try 4b to make sure it stays on roads")."""
    def test_shortest_path_keeps_to_the_roads_once(self):
        s = self.make()
        s.run("ShortestPathForeverDB = {followRoads = false, roadDetour = 50}")
        s.login()
        s.advance(2)
        self.assertEqual((s.ev('ShortestPathForeverDB.followRoads'), s.ev('ShortestPathForeverDB.roadDetour')), (True, 200))
        self.assertIn('road detour 200%', ' '.join(s.pyev('fake.chat') or []))
        s.run("ShortestPathForeverDB.roadDetour = 100")                     # his own change after it
        s.fire('PLAYER_ENTERING_WORLD')
        s.run("NS.bus.publish('Core.ready')")
        s.advance(1)
        self.assertEqual(s.ev('ShortestPathForeverDB.roadDetour'), 100)    # stands

if __name__ == '__main__':
    unittest.main()
