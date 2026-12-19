"""Travel's newer parts (squire/spec/travel.md): on a flight it waits and stands where the flight lands (UI-45, 45a, 45b),
the nearest out of a town by the walk (ROUTE-07), the flight-path rows (ROUTE-16, OTHER-08c) and the hearthstone's
advice and binding (QUEST-24, 24a)."""
import unittest

from harness import Squire, SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
EAR = '''
local _, FS = ...
FS.test = {changed = 0}
local E = FS.module('Ear', {})
E:listen('Travel.changed', function() FS.test.changed = FS.test.changed + 1 end)
E:listen('Travel.walks', function() FS.test.walks = (FS.test.walks or 0) + 1 end)
FS.test.bags = FS.module('Satchel', {})
'''
# the Stormwind flight master's spot on the flight map (fake.taxiMap 1453): Dungar Longdrink
TAXI = "fake.taxiMap = 1453; fake.taxi = {{'Sentinel Hill, Westfall', 'CURRENT', 0.10, 0.90}, {'Stormwind, Elwynn', 'REACHABLE', 0.7129, 0.7223}}"


class Base(SquireCase):
    spf = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        if self.spf:
            self.s.run('fake.installSpf({})')
        self.s.module(EAR)
        self.s.login()
        self.s.frame(2)

    def stand(self, map_id, x, y):
        self.s.run(f'fake.pos = {{map = {map_id}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)

    def needs(self):
        return {f"{e['owner']}:{e['key']}": e['need'] for e in self.s.pyev('NS.needs.list()') or []}


class MapBounds(Base):
    def test_the_box_of_a_map_he_stands_on_is_read_from_the_game_and_kept(self):     # DATA-21 (11-30)
        # Zephras Isle (2521), Forever's start isle: Shortest Path has no box for it, so the app placed nothing
        self.s.run('fake.maps[2521] = {2570, -1500, 2000, 1500, 5000}')
        self.stand(2521, 0.427, 0.241)
        self.assertEqual(self.s.pyev("ForeverSquireDB.modules.Travel.account.bounds[2521]"), [2570, -1500, 2000, 1500, 5000])
        self.assertEqual(self.s.pyev("NS.game.mapBounds(1429)"), [0, -10254, -1935, -7940, 1535])
        self.assertIsNone(self.s.pyev("NS.game.mapBounds(99999)"))


class OnAFlight(Base):
    def take_off(self):
        self.stand(1436, 0.5655, 0.5264)                                # by Thor, Sentinel Hill
        self.s.run(TAXI)
        self.s.run('fake.openTaxi()')
        self.s.run('TakeTaxiNode(2)')                                    # his click on Stormwind
        self.s.run('fake.onTaxi = true')
        self.s.fire('PLAYER_CONTROL_LOST')
        self.s.advance(1.2)

    def test_on_a_flight_he_stands_where_it_lands_and_nothing_moves(self):     # UI-45, UI-45b
        self.take_off()
        self.assertTrue(self.s.ev("NS.ask('Travel', 'flying')"))
        here = self.s.pyev("NS.ask('Travel', 'here')")
        self.assertEqual((here['map'], here['landing']), (1453, 'Stormwind, Elwynn'))
        self.assertTrue(self.s.ev("NS.ask('Travel', 'inTown')"))       # the landing's town, as if he stood there
        self.assertEqual(self.needs()['Travel:flying']['words'], 'On a flight: To do waits until you land')
        self.assertIsNone(self.s.ev("NS.ask('Travel', 'bearing', {map = 1453, x = 60, y = 60})"))   # the arrow hides
        before = self.s.ev('NS.test.changed')
        for x in (0.60, 0.65, 0.70):                                     # over Elwynn's towns
            self.s.run(f'fake.pos = {{map = 1429, x = {x}, y = 0.5}}')
            self.s.fire('ZONE_CHANGED_NEW_AREA')
            self.s.fire('PLAYER_STARTED_MOVING')
            self.s.advance(1)
        self.assertEqual(self.s.ev('NS.test.changed'), before)          # no town entered or left
        self.assertEqual(self.s.pyev('NS.sched.repeaterList()') or [], [])
        # landing catches up once
        self.s.run('fake.onTaxi = false; fake.pos = {map = 1453, x = 0.7129, y = 0.7223}')
        self.s.fire('PLAYER_CONTROL_GAINED')
        self.s.advance(1)
        self.assertFalse(self.s.ev("NS.ask('Travel', 'flying')"))
        self.assertNotIn('Travel:flying', self.needs())
        self.assertEqual(self.s.ev('NS.test.changed'), before + 1)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_reload_on_the_flight_still_knows_where_it_lands(self):           # UI-45b
        self.take_off()
        saved = self.s.logout()
        s = Squire(plugs=PLUGS, saved=saved)
        s.run('fake.onTaxi = true; fake.pos = {map = 1429, x = 0.5, y = 0.5}')
        s.login()
        s.frame(2)
        self.assertTrue(s.ev("NS.ask('Travel', 'flying')"))
        self.assertEqual(s.pyev("NS.ask('Travel', 'here')")['landing'], 'Stormwind, Elwynn')

    def test_nothing_is_asked_of_shortest_path_on_a_flight(self):               # UI-45a
        self.s.run('fake.installSpf({})')
        self.take_off()
        self.s.run('fake.spf.calls = {}')
        self.assertEqual(self.s.ev("NS.ask('Travel', 'walk', {map = 1429, x = 50, y = 50})") is None, False)
        self.s.advance(1)
        self.assertEqual(self.s.pyev('fake.spf.calls') or [], [])


class Walks(Base):
    spf = True
    A = '{map = 1429, x = 70, y = 81}'        # nearer in a straight line, but behind a mountain
    B = '{map = 1429, x = 74, y = 86}'

    def setUp(self):
        super().setUp()
        self.s.run("fake.spf.walkCost = function(from, to) if math.abs(to.y - 0.81) < 0.001 then return 5000 end return 320 end")
        self.stand(1429, 0.70, 0.85)                                    # the forest south-east: no town

    def test_out_of_a_town_the_nearest_goes_by_the_walk(self):                 # ROUTE-07
        first = self.s.pyev(f"(NS.ask('Travel', 'nearest', {{{self.A}, {self.B}}}))")
        self.assertEqual(first['y'], 81)                                 # the straight line until it answers
        self.s.frame(3)
        walks = [c for c in self.s.pyev('fake.spf.calls') if c[0] == 'EstimateWalks']
        self.assertEqual(walks, [['EstimateWalks', 'ForeverSquire:walks', 2]])   # one search for both
        self.assertGreaterEqual(self.s.ev('NS.test.walks or 0'), 1)
        best, straight, walk = self.s.pyev(f"{{NS.ask('Travel', 'nearest', {{{self.A}, {self.B}}})}}")
        self.assertEqual((best['y'], walk), (86, 320))
        self.assertLess(straight, 400)                                   # the straight line for the yard limits

    def test_a_few_nearest_only_and_never_again_while_he_stands(self):         # ROUTE-07b's 4
        many = ', '.join(f'{{map = 1429, x = {70 + i}, y = 80}}' for i in range(8))
        self.s.run(f"NS.ask('Travel', 'nearest', {{{many}}})")
        self.s.frame(3)
        self.s.run(f"NS.ask('Travel', 'nearest', {{{many}}})")
        self.s.frame(3)
        walks = [c for c in self.s.pyev('fake.spf.calls') if c[0] == 'EstimateWalks']
        self.assertEqual(walks, [['EstimateWalks', 'ForeverSquire:walks', 4]])

    def test_in_a_town_the_straight_line_and_nothing_asked(self):              # ROUTE-07
        self.stand(1453, 0.5, 0.5)
        self.s.run("NS.ask('Travel', 'nearest', {{map = 1453, x = 51, y = 50}, {map = 1453, x = 49, y = 52}})")
        self.s.frame(3)
        self.assertEqual([c for c in self.s.pyev('fake.spf.calls') or [] if c[0] == 'EstimateWalks'], [])

    def test_a_walk_between_two_places_is_kept_in_the_saved_file(self):
        self.s.run(f"NS.ask('Travel', 'walkBetween', {self.B}, {self.A})")
        self.s.frame(3)
        self.assertEqual(self.s.ev(f"NS.ask('Travel', 'walkBetween', {self.B}, {self.A})"), 5000)
        book = self.s.pyev("ForeverSquireDB.modules.Travel.account.walks")
        self.assertEqual(book['nav'], '1.50.4')
        self.assertIn('1429:0.7400:0.8600>1429:0.7000:0.8100', book['pairs'])


class FlightPaths(Base):
    def read_map(self, rows):
        self.s.run('fake.taxi = {' + ', '.join("{'%s', '%s'}" % r for r in rows) + '}')
        self.s.fire('TAXIMAP_OPENED')
        self.s.frame(2)

    def test_never_read_one_row_in_a_town_with_a_flight_master(self):          # ROUTE-16
        self.stand(1436, 0.531, 0.5334)                                  # Sentinel Hill's mailbox: a town
        n = self.needs()
        self.assertEqual(n['Travel:flightRead']['words'], 'Open the flight map at Thor once')
        self.read_map([('Sentinel Hill, Westfall', 'CURRENT'), ('Stormwind, Elwynn', 'DISTANT')])
        self.assertNotIn('Travel:flightRead', self.needs())

    def test_an_unlearned_flight_master_within_500_yd_is_a_row(self):          # ROUTE-16, 16a
        self.read_map([('Sentinel Hill, Westfall', 'DISTANT'), ('Stormwind, Elwynn', 'CURRENT')])
        self.stand(1436, 0.60, 0.60)                                     # out of town, ~200 yd from Thor
        n = self.needs()['Travel:flight:Sentinel Hill, Westfall']
        self.assertEqual(n['words'], 'Learn the flight path · Thor')
        self.assertEqual((n['urgency'], n['near'], n['place']['npc']), ('way', True, 523))
        self.stand(1436, 0.30, 0.30)                                     # far: no row
        self.assertNotIn('Travel:flight:Sentinel Hill, Westfall', self.needs())

    def test_learned_by_talking_the_row_goes(self):                            # OTHER-08c
        self.read_map([('Sentinel Hill, Westfall', 'DISTANT'), ('Stormwind, Elwynn', 'CURRENT')])
        self.stand(1436, 0.5655, 0.5264)
        self.assertIn('Travel:flight:Sentinel Hill, Westfall', self.needs())
        self.s.run("fake.npc(523, 'Thor')")
        self.s.fire('UI_INFO_MESSAGE', 0, 'New flight path discovered!')
        self.assertTrue(self.s.ev("NS.ask('Travel', 'knows', 'Sentinel Hill, Westfall')"))
        self.assertNotIn('Travel:flight:Sentinel Hill, Westfall', self.needs())

    def test_a_record_read_the_old_way_is_not_trusted(self):                    # ROUTE-16a
        s = self.make(plugs=PLUGS)
        s.module("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Travel = {flights = {['" + ME + "'] = "
                 "{at = 1, v = {known = {['Everlook, Winterspring'] = true}}}}}}}", name='Data/Import.lua')
        s.login()
        self.assertFalse(s.ev("NS.ask('Travel', 'knows', 'Everlook, Winterspring')"))
        self.assertFalse(s.ev("NS.ask('Travel', 'mapRead')"))


JOURNEY = ("NS.journeys = {['" + ME + "'] = {stamp = 7, to = 24, from = {level = 23}, visits = {{zone = 'Westfall', steps = {"
           "{kind = 'obj', q = 9999, what = 'Defias', title = 'A quest', map = 1436, x = 52.8, y = 53.6}}}}}}")


class Hearth(Base):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(JOURNEY)
        self.s.run("fake.bind = 'Goldshire'")
        self.s.module(EAR)
        self.s.login()
        self.stand(1436, 0.50, 0.50)
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.advance(5)

    def test_the_inn_that_saves_most_between_the_field_and_town(self):        # QUEST-24
        n = self.needs()['Travel:hearth']
        self.assertTrue(n['words'].startswith('Set your hearthstone at Innkeeper Heather · Westfall (saves about '), n['words'])
        self.assertEqual((n['place']['npc'], n['urgency']), (8931, 'way'))
        h = self.s.pyev("NS.ask('Travel', 'debug').hearth")
        self.assertEqual(h['bind'], 'Goldshire')
        self.assertGreaterEqual(h['gain'], 2)

    def test_talking_to_that_innkeeper_for_something_else_binds_nothing(self):   # QUEST-24c (12-02)
        # "you had me go sell junk at an innkeeper and it automatically bound me to the inn here"
        self.s.run("fake.npc(8931, 'Innkeeper Heather')")
        self.s.run("fake.gossipOptions = {{gossipOptionID = 77, name = 'Make this inn your home.', type = 'binder'}}")
        self.s.fire('GOSSIP_SHOW')
        self.assertNotIn(['selectOption', 77], self.s.pyev('fake.acts') or [])

    def test_at_the_innkeeper_it_is_made_his_home(self):                       # QUEST-24a, 24c: the row he goes by
        self.s.run("NS.bus.publish('Companion.pick', 'Travel:hearth')")
        self.s.frame(2)
        self.s.run("fake.npc(8931, 'Innkeeper Heather')")
        self.s.run("fake.gossipOptions = {{gossipOptionID = 77, name = 'Make this inn your home.', type = 'binder'}}")
        self.s.fire('GOSSIP_SHOW')
        self.assertIn(['selectOption', 77], self.s.pyev('fake.acts'))
        self.s.fire('CONFIRM_BINDER')
        self.s.frame(2)
        self.assertIn(['confirmInteraction', 20], self.s.pyev('fake.acts'))
        # the game says it is set: the row goes
        self.s.run("fake.bind = 'Sentinel Hill'; fake.pos = {map = 1436, x = 0.5286, y = 0.5371}")
        self.s.fire('HEARTHSTONE_BOUND')
        self.s.advance(3)
        self.assertNotIn('Travel:hearth', self.needs())

    def test_never_with_shift_held_or_in_the_gamepad_style(self):              # QUEST-24a
        self.s.run("fake.npc(8931, 'Innkeeper Heather')")
        self.s.run("fake.gossipOptions = {{gossipOptionID = 77, name = 'Make this inn your home.', type = 'binder'}}")
        self.s.run('fake.shift = true')
        self.s.fire('GOSSIP_SHOW')
        self.s.run('fake.shift = false; fake.style = 1')
        self.s.fire('GOSSIP_SHOW')
        self.assertNotIn(['selectOption', 77], self.s.pyev('fake.acts') or [])

    def test_another_innkeeper_is_left_alone(self):
        self.s.run("fake.npc(6740, 'Innkeeper Allison')")
        self.s.run("fake.gossipOptions = {{gossipOptionID = 77, name = 'Make this inn your home.', type = 'binder'}}")
        self.s.fire('GOSSIP_SHOW')
        self.assertNotIn(['selectOption', 77], self.s.pyev('fake.acts') or [])


if __name__ == '__main__':
    unittest.main()
