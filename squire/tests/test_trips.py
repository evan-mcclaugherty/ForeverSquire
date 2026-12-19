"""Trips and flights (squire/spec/travel.md), with Shortest Path's own guidance (the legsOurs setting off; our legs,
JOURNEY-09, are test_trips2.py): a far trip goes to Shortest Path Forever, a near one stays ours; his Stop holds; one he
cleared there is not sent again; in its town ours takes over; arriving ends it; the game's pin marks a near place with
nobody there. Travel's minutes fly through the points he knows."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'

THELSAMAR = "{map = 1432, x = 35, y = 48, name = 'Thelsamar'}"           # Loch Modan: another map, far
ELWYNN_FAR = "{map = 1429, x = 90, y = 90, name = 'Far corner'}"         # his own map, however far
# Elwynn just outside Stormwind's gate, and a Stormwind spot 100 yd from it (world -9200,500 and -9100,500)
GATE = (1429, 0.2983, 0.5445)
INSIDE = "{map = 1453, x = 70.37, y = 95.3, name = 'Inside the gate'}"

MODE = '''
local _, FS = ...
FS.test = {}
FS.test.bags = FS.module('Satchel', {})
FS.module('Questing', {job = 'test', mode = {shows = {now = true, steps = true}}})
'''


class Base(SquireCase):
    spf = True
    spf_opts = ''
    guides = True                  # Shortest Path's own guidance leads far trips (the setting off, JOURNEY-09's other part)

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        if self.spf:
            self.s.run(f'fake.installSpf({{{self.spf_opts}}})')
        self.s.module(MODE)
        self.s.login()
        self.s.run("NS.setSetting('Wayfinding', 'compass', true)")          # UI-56c: off by default since 12-02
        if self.guides:
            self.s.run("NS.setSetting('Trips', 'legsOurs', false)")
        self.stand(1429, 0.40, 0.60)

    def stand(self, map_id, x, y):
        self.s.run(f'fake.pos = {{map = {map_id}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)

    def need(self, key, place, urgency='now', **extra):
        more = ''.join(f", {k} = {v}" for k, v in extra.items())
        self.s.run(f"NS.test.bags:need('{key}', {{words = '{key}', urgency = '{urgency}', place = {place}{more}}})")
        self.s.frame(2)

    def pick(self, key):
        self.s.run(f"NS.bus.publish('Companion.pick', 'Satchel:{key}')")
        self.s.frame(2)

    def route(self):
        return self.s.pyev('fake.spf.route')

    def calls(self, name):
        return [c for c in (self.s.pyev('fake.spf.calls') or []) if c[0] == name]


class FarAndNear(Base):
    def test_a_far_pick_goes_to_shortest_path(self):
        self.need('mail', THELSAMAR)
        self.assertIsNone(self.route())                                      # No Mode: quiet until a pick
        self.pick('mail')
        r = self.route()
        self.assertEqual((r['owner'], r['map'], r['title']), ('ForeverSquire', 1432, 'Thelsamar'))
        self.assertAlmostEqual(r['x'], 0.35)
        self.assertEqual(self.s.pyev("NS.ask('Trips', 'trip')")['id'], 'Satchel:mail')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_his_own_map_is_ours_however_far(self):
        self.need('far', ELWYNN_FAR)
        self.pick('far')
        self.assertEqual(self.calls('Navigate'), [])
        self.assertEqual(self.s.pyev("NS.ask('Wayfinding', 'debug')")['stop']['title'], 'Far corner')   # the compass leads

    def test_near_on_another_map_is_ours_and_pinned_when_nobody_is_there(self):
        self.stand(*GATE)
        self.need('in', INSIDE)
        self.pick('in')
        self.assertEqual(self.calls('Navigate'), [])
        pin = self.s.pyev('fake.pin')
        self.assertEqual(pin['map'], 1453)
        self.assertAlmostEqual(pin['x'], 0.7037)
        self.assertTrue(self.s.ev('fake.superTracked'))

    def test_no_pin_where_someone_stands_once_his_disc_shows(self):              # ROUTE-20n (12-02)
        # "my todo doesn't do anything" (Councilman Millstipe indoors in Darkshire: no nameplate, so no disc)
        self.stand(*GATE)
        self.need('npc', "{map = 1453, x = 70.37, y = 95.3, name = 'Someone', npc = 1}")
        self.pick('npc')
        self.assertIsNotNone(self.s.pyev('fake.pin'))                                 # his disc unseen: our pin
        self.s.run("fake.addPlate('nameplate1', 1)")                                  # his nameplate in view: the disc
        self.s.advance(1)
        self.s.frame(3)
        self.assertIsNone(self.s.pyev('fake.pin'))

    def test_a_far_npc_gets_our_pin_until_he_is_near(self):                      # ROUTE-20l (12-02)
        # "give me a direction please for where to turn this in" (Innkeeper Farley, Goldshire, from Darkshire)
        self.need('farnpc', "{map = 1429, x = 90, y = 20, name = 'Someone', npc = 1}")
        self.pick('farnpc')
        pin = self.s.pyev('fake.pin')
        self.assertIsNotNone(pin)                                                     # far: the game's waypoint shows the way
        self.assertAlmostEqual(pin['x'], 0.90)
        self.stand(1429, 0.89, 0.21)                                                  # near and in view: the disc instead
        self.s.run("fake.addPlate('nameplate1', 1)")
        self.s.advance(1)
        self.s.frame(3)
        self.assertIsNone(self.s.pyev('fake.pin'))

    def test_our_pin_comes_off_before_a_far_trip(self):
        self.stand(*GATE)
        self.need('in', INSIDE)
        self.pick('in')
        self.assertIsNotNone(self.s.pyev('fake.pin'))
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.assertIsNone(self.s.pyev('fake.pin'))
        self.assertEqual(self.route()['title'], 'Thelsamar')

    def test_a_near_place_leading_ends_the_far_trip(self):
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.need('far', ELWYNN_FAR)
        self.pick('far')
        self.assertIsNone(self.route())
        self.assertEqual(len(self.calls('Cancel')), 1)


class Lifecycle(Base):
    def test_in_a_mode_the_top_row_leads_and_stop_holds_until_he_picks(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Questing')")
        self.need('mail', THELSAMAR)
        self.assertEqual(self.route()['title'], 'Thelsamar')                 # the top row leads in a mode
        self.s.run("NS.bus.publish('Companion.stop')")
        self.s.frame(2)
        self.assertIsNone(self.route())
        self.stand(1429, 0.41, 0.60)                                         # he walks on: nothing starts by itself
        self.need('more', THELSAMAR)
        self.assertIsNone(self.route())
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'leading')"))
        self.pick('mail')
        self.assertEqual(self.route()['title'], 'Thelsamar')

    def test_a_trip_he_cleared_there_is_not_sent_again(self):
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.s.run("fake.spf.clear('cleared')")
        self.s.frame(2)
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))
        self.stand(1429, 0.42, 0.60)
        self.assertEqual(len(self.calls('Navigate')), 1)
        self.need('bank', "{map = 1432, x = 40, y = 40, name = 'Elsewhere'}")
        self.pick('bank')
        self.assertEqual(self.route()['title'], 'Elsewhere')                 # the way moved on: a new trip goes

    def test_refused_in_a_fight_it_goes_when_the_fight_ends(self):
        self.s.run('fake.combat = true')
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.assertIsNone(self.route())
        self.s.run('fake.combat = false')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(2)
        self.assertEqual(self.route()['title'], 'Thelsamar')

    def test_switching_trips_off_ends_its_trip(self):
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.s.run("NS.setEnabled('Trips', false)")
        self.assertIsNone(self.route())

    def test_without_shortest_path_nothing_breaks(self):
        self.s.run('ShortestPathForever = nil')
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_its_journeys_switched_off_count_as_no_shortest_path(self):
        self.s.run('ShortestPathForeverDB = {journey = false}')
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.assertEqual(self.calls('Navigate'), [])


class InItsTown(Base):
    def test_in_the_destination_town_its_guidance_pauses_and_ours_leads(self):
        self.stand(1436, 0.50, 0.50)                                         # Westfall
        self.need('in', INSIDE)
        self.pick('in')
        self.assertEqual(self.route()['title'], 'Inside the gate')
        self.stand(1453, 0.75, 0.90)                                         # in Stormwind now
        self.assertEqual(len(self.calls('Pause')), 1)
        self.assertTrue(self.s.pyev("NS.ask('Trips', 'trip')")['handed'])
        self.assertIsNotNone(self.route())                                   # paused, not ended
        self.s.run('fake.spf.resume()')                                      # its guidance came back on
        self.s.advance(3)
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(1)
        self.assertGreaterEqual(len(self.calls('Pause')), 2)

    def test_arriving_ends_it(self):
        self.stand(1436, 0.50, 0.50)
        self.need('in', INSIDE)
        self.pick('in')
        self.stand(1453, 0.7037, 0.9530)
        self.assertIsNone(self.route())
        self.stand(1453, 0.7038, 0.9531)
        self.assertEqual(len(self.calls('Navigate')), 1)


class WillNotPause(Base):
    spf_opts = 'noPause = true'

    def test_one_that_will_not_pause_ends_and_ours_leads(self):
        self.stand(1436, 0.50, 0.50)
        self.need('in', INSIDE)
        self.pick('in')
        self.stand(1453, 0.75, 0.90)
        self.assertIsNone(self.route())
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))


class Flights(SquireCase):
    TAXI = ("fake.taxi = {{'Sentinel Hill, Westfall', 'CURRENT'}, {'Stormwind, Elwynn', 'REACHABLE'}, "
            "{'Ironforge, Dun Morogh', 'REACHABLE'}, {'Thelsamar, Loch Modan', 'REACHABLE'}, "
            "{'Lakeshire, Redridge', 'DISTANT'}}")

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.login()
        self.s.run('fake.pos = {map = 1436, x = 0.56, y = 0.47}')               # Westfall, by Sentinel Hill
        self.s.fire('ZONE_CHANGED')

    def minutes(self, place):
        return self.s.ev(f"NS.ask('Travel', 'minutes', {place})")

    def test_the_flight_map_teaches_what_he_knows_distant_is_not_learned(self):
        self.s.run(self.TAXI)
        self.s.fire('TAXIMAP_OPENED')
        self.assertTrue(self.s.ev("NS.ask('Travel', 'knows', 'Thelsamar, Loch Modan')"))
        self.assertFalse(self.s.ev("NS.ask('Travel', 'knows', 'Lakeshire, Redridge')"))

    def test_a_flight_through_known_points_beats_the_walk(self):
        walk = self.minutes(THELSAMAR)
        self.s.run(self.TAXI)
        self.s.fire('TAXIMAP_OPENED')
        fly = self.minutes(THELSAMAR)
        self.assertLess(fly, walk / 2)
        self.assertGreater(fly, (86 + 259 + 101) / 60)                        # at least the flights themselves
        near = "{map = 1436, x = 56, y = 49}"
        self.assertAlmostEqual(self.minutes(near), self.s.ev(f"NS.ask('Travel', 'yards', {near})") * 1.25 / 7 / 60)

    def test_a_point_he_does_not_know_breaks_the_chain(self):
        walk = self.minutes(THELSAMAR)
        self.s.run(self.TAXI)
        self.s.fire('TAXIMAP_OPENED')
        every = self.minutes(THELSAMAR)
        self.s.run("fake.taxi[3][2] = 'DISTANT'")                              # Ironforge not learned after all
        self.s.fire('TAXIMAP_OPENED')
        self.assertFalse(self.s.ev("NS.ask('Travel', 'knows', 'Ironforge, Dun Morogh')"))
        partial = self.minutes(THELSAMAR)                                     # to Stormwind by air, then on foot
        self.assertLess(every, partial)
        self.assertLessEqual(partial, walk)


class CarriedFlights(SquireCase):
    def test_arthasforever2s_record_is_carried_over(self):
        s = self.make(plugs=PLUGS)
        s.module("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Travel = {flights = {['" + ME + "'] = "
                 "{at = 1, v = {v = 2, known = {['Thelsamar, Loch Modan'] = true, ['Stormwind, Elwynn'] = true}}}}}}}",
                 name='Data/Import.lua')
        s.login()
        self.assertTrue(s.ev("NS.ask('Travel', 'knows', 'Thelsamar, Loch Modan')"))
        self.assertFalse(s.ev("NS.ask('Travel', 'knows', 'Ironforge, Dun Morogh')"))
        self.assertIsNone(s.pyev('ForeverSquireDB.imported.Travel'))           # taken


class ContinentPinTests(SquireCase):
    """ROUTE-03d (12-02, "Travel to Kharanos": the Deeprun Tram leg's spot came on the Eastern Kingdoms map and the game
    showed no way there)."""
    def test_a_continents_spot_is_pinned_on_the_zone_there(self):
        s = self.make()
        s.login()
        s.run("fake.mapInfo = fake.mapInfo or {}; fake.mapInfo[1415] = {mapType = 2}; fake.mapInfo[1453] = {mapType = 3}; "
              "C_Map.GetMapInfoAtPosition = function(map, x, y) if map == 1415 then return {mapID = 1453} end end; "
              "local w = C_Map.GetWorldPosFromMapPos; "
              "C_Map.GetWorldPosFromMapPos = function(map, v) if map == 1415 then return 0, CreateVector2D(-8700, 600) end "
              "return w(map, v) end; "
              "C_Map.GetMapPosFromWorldPos = function(cont, v, map) return cont, CreateVector2D(0.70, 0.95) end")
        self.assertTrue(s.ev("NS.game.setWaypoint(1415, 43.99, 67.39)"))
        pin = s.pyev('fake.pin')
        self.assertEqual(pin['map'], 1453)
        self.assertAlmostEqual(pin['x'], 0.70)
        self.assertTrue(s.ev('fake.superTracked'))


if __name__ == '__main__':
    unittest.main()
