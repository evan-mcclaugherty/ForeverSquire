"""Our legs (squire/spec/travel.md, JOURNEY-09): Shortest Path only works out a far trip's route and our compass, pin and
the To do lead each leg (UI-23, ROUTE-05a/b/d), the flight is taken at the flight master (ROUTE-17) and glows on its map
(ROUTE-23); our pin by itself where nobody stands (ROUTE-03b), off at 25 yd (ROUTE-04), the one it replaced given back
(ROUTE-03a); who leads is logged (ROUTE-15); the trip, the "he ended it" mark and the pin outlast a reload (UI-47)."""
import unittest

from harness import Squire, SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData']
THELSAMAR = "{map = 1432, x = 35, y = 48, name = 'Thelsamar'}"
MODE = '''
local _, FS = ...
FS.test = {}
FS.test.bags = FS.module('Satchel', {})
FS.module('Questing', {job = 'test', mode = {shows = {now = true, steps = true, way = 'near'}}})
'''
FM_SW = {'map': 1453, 'x': 0.7129, 'y': 0.7223}            # Dungar Longdrink
FM_TH = {'map': 1432, 'x': 0.3394, 'y': 0.5095}            # Thorgrum Borrelson
ROUTE = '''fake.spf.planFor = function(to)
    return {seconds = 470, legs = {
        {mode = 'walk', text = 'Walk to Dungar Longdrink', seconds = 140, from = {map = 1429, x = 0.40, y = 0.60}, to = {map = 1453, x = 0.7129, y = 0.7223}},
        {mode = 'flight', text = 'Fly to Thelsamar, Loch Modan', seconds = 300, from = {map = 1453, x = 0.7129, y = 0.7223}, to = {map = 1432, x = 0.3394, y = 0.5095}},
        {mode = 'walk', text = 'Walk to Thelsamar', seconds = 30, from = {map = 1432, x = 0.3394, y = 0.5095}, to = {map = 1432, x = to.x, y = to.y}}}}
end'''
HEARTH_ROUTE = '''fake.spf.planFor = function(to)
    return {seconds = 70, legs = {
        {mode = 'teleport', text = '|T134414:0|t Use Hearthstone', seconds = 10, from = {map = 1429, x = 0.40, y = 0.60}, to = {map = 1432, x = 0.35, y = 0.40}},
        {mode = 'walk', text = 'Walk to Thelsamar', seconds = 60, from = {map = 1432, x = 0.35, y = 0.40}, to = {map = 1432, x = to.x, y = to.y}}}}
end'''
TELE_ROUTE = HEARTH_ROUTE.replace('Use Hearthstone', 'Cast Teleport: Ironforge')


class Base(SquireCase):
    before = ''

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.run('fake.installSpf({})')
        self.s.run(ROUTE)
        if self.before:
            self.s.run(self.before)
        self.s.module(MODE)
        self.s.login()
        self.s.run("NS.setSetting('Wayfinding', 'compass', true)")          # UI-56c: off by default since 12-02
        self.s.advance(3)                                                # the bags and the spell book are read
        self.s.run("NS.bus.publish('Companion.mode', 'Questing')")
        self.stand(1429, 0.40, 0.60)

    def stand(self, map_id, x, y):
        self.s.run(f'fake.pos = {{map = {map_id}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)

    def need(self, key, place, urgency='now', **extra):
        more = ''.join(f", {k} = {v}" for k, v in extra.items())
        self.s.run(f"NS.test.bags:need('{key}', {{words = '{key}', urgency = '{urgency}', place = {place}{more}}})")
        self.s.frame(3)

    def pick(self, key):
        self.s.run(f"NS.bus.publish('Companion.pick', 'Satchel:{key}')")
        self.s.frame(3)

    def calls(self, name):
        return [c for c in (self.s.pyev('fake.spf.calls') or []) if c[0] == name]

    def way(self):
        return self.s.pyev("NS.ask('Trips', 'way')")

    def needs(self):
        return {f"{e['owner']}:{e['key']}": e['need'] for e in self.s.pyev('NS.needs.list()') or []}


class OurLegs(Base):
    def test_shortest_path_only_works_out_the_route(self):                     # JOURNEY-09
        self.need('mail', THELSAMAR)
        self.assertEqual(len(self.calls('PlanRoute')), 1)
        self.assertEqual(self.calls('Navigate'), [])                    # no journey of its own
        self.assertEqual(self.calls('SetArrowShown'), [['SetArrowShown', 'ForeverSquire', False]])
        self.assertEqual(self.calls('SuspendMapPins'), [['SuspendMapPins', 'ForeverSquire']])
        w = self.way()
        # ROUTE-20m (12-02, "Travel to Duskwood? where? how? there's nothing on my screen"): the walk to a flight master
        # names him and the flight; far off, his spot takes our pin
        self.assertEqual((w['words'], w['n'], w['of'], w['place']['map']), ('Fly from Dungar Longdrink to Thelsamar, Loch Modan', 1, 3, 1453))
        self.assertAlmostEqual(w['left'], 470 / 60)
        stop = self.s.pyev("NS.ask('Wayfinding', 'debug')")['stop']
        self.assertEqual(stop['title'], 'Fly from Dungar Longdrink to Thelsamar, Loch Modan')                  # the compass shows the leg (UI-23)
        self.assertEqual(self.s.pyev('fake.pin')['map'], 1453)          # ROUTE-20m: a far flight master, our pin
        self.assertEqual(self.s.pyev("NS.ask('Trips', 'pin')")['words'], 'Flight master: fly to Thelsamar, Loch Modan')   # ROUTE-20o
        t = self.s.pyev("NS.ask('Trips', 'trip')")
        self.assertEqual((t['mode'], t.get('guided')), ('legs', None))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_the_flight_master_gets_a_disc_and_the_to_do_names_the_leg(self):     # ROUTE-20m (12-02)
        self.need('mail', THELSAMAR)
        npc = self.way()['npc']
        self.assertIsNotNone(npc)
        marks = self.s.pyev("(function() for m in NS.each() do if m.name == 'Head marks' then return m.marks() end end end)()")
        self.assertIn(str(npc), {str(k) for k in (marks.get('byNpc') or {})})
        self.s.frame(3)
        text = self.s.ev('ForeverSquireTodoButton.label:GetText()')
        self.assertEqual(text, 'mail: Fly from Dungar Longdrink to Thelsamar, Loch Modan')   # where and how
        # ROUTE-20o (12-03, "the message gets cut off on the todo button"): a long trip gives way, the leg stays whole
        long = 'Pick up Seeking Caitlin · Llana, Ashenvale (Excavation Site: Wetlands)'
        got = self.s.ev("(function() for m in NS.each() do if m.name == 'Companion' then return m.legWords('%s', "
                        "'Fly from Sindrayl to Astranaar, Ashenvale', ForeverSquireTodoButton.label) end end end)()" % long)
        self.assertTrue(got.endswith(': Fly from Sindrayl to Astranaar, Ashenvale'), got)
        self.assertNotIn('(Excavation', got)

    def test_each_leg_leads_in_turn(self):
        self.need('mail', THELSAMAR)
        self.stand(1453, FM_SW['x'] + 0.0005, FM_SW['y'])               # at the flight master
        w = self.way()
        self.assertEqual((w['words'], w['mode'], w['n']), ('Fly from Dungar Longdrink to Thelsamar, Loch Modan', 'flight', 2))
        self.assertIsNone(self.s.pyev('fake.pin'))                      # at him: the disc over his head instead
        self.assertAlmostEqual(w['left'], 330 / 60)
        # the flight: nothing moves; landing, the last walk leads straight at the place, its pin with it
        self.s.run('fake.onTaxi = true')
        self.s.fire('PLAYER_CONTROL_LOST')
        self.s.advance(1)
        self.s.run(f"fake.onTaxi = false; fake.pos = {{map = 1432, x = {FM_TH['x']}, y = {FM_TH['y']}}}")
        self.s.fire('PLAYER_CONTROL_GAINED')
        self.s.advance(1)
        w = self.way()
        self.assertEqual((w['words'], w['n']), ('Walk to Thelsamar', 3))
        self.assertEqual((w['place']['x'], w['place']['y']), (35, 48))
        self.assertEqual(self.s.pyev('fake.pin')['map'], 1432)          # nobody stands there: our pin
        # within 25 yd of it: the trip ends there
        self.stand(1432, 0.3502, 0.4802)
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))
        self.assertEqual(self.calls('Navigate'), [])

    def test_while_it_works_out_the_way_the_compass_says_so(self):              # UI-14b
        self.s.run('fake.spf.planFor = nil')
        self.s.run(f"NS.test.bags:need('mail', {{words = 'mail', urgency = 'now', place = {THELSAMAR}}})")
        self.s.frame(1)
        self.s.run('NS.director.build()')
        self.s.run("NS.bus.publish('Travel.changed', false)")
        w = self.way()
        if w and w.get('finding'):
            self.assertEqual(w['words'], 'Shortest Path is finding the way...')
        self.s.frame(3)                                                  # no way found: straight at it, said once
        w = self.way()
        self.assertEqual((w['words'], w['noWay']), ('Thelsamar', 'unreachable'))
        self.assertTrue(any('found no way to Thelsamar' in c for c in self.s.pyev('fake.chat')))

    def test_a_new_route_when_he_goes_another_way(self):
        self.need('mail', THELSAMAR)
        self.s.advance(25)
        self.s.run("fake.maps[1457] = {1, 9000, 1000, 10000, 2000}")    # Darnassus, on the other continent
        self.stand(1457, 0.5, 0.5)
        self.assertEqual(len(self.calls('PlanRoute')), 2)

    def test_the_trip_ends_when_a_near_place_leads(self):                      # ROUTE-12i
        self.need('mail', THELSAMAR)
        self.need('near', "{map = 1429, x = 41, y = 61, name = 'Close by'}", urgency='now', minutes=-1)
        self.s.advance(1.1)                                              # UI-42a: a new place leads once it has for a second
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))
        self.assertIn(['SetArrowShown', 'ForeverSquire', True], self.calls('SetArrowShown'))
        self.assertIn(['ResumeMapPins', 'ForeverSquire'], self.calls('ResumeMapPins'))

    def test_without_plan_route_shortest_path_guides(self):
        s = self.make(plugs=PLUGS, ui=True)
        s.run('fake.installSpf({noPlan = true})')
        s.module(MODE)
        s.login()
        s.run("NS.bus.publish('Companion.mode', 'Questing')")
        s.run('fake.pos = {map = 1429, x = 0.40, y = 0.60}')
        s.fire('ZONE_CHANGED')
        s.frame(2)
        s.run(f"NS.test.bags:need('mail', {{words = 'mail', urgency = 'now', place = {THELSAMAR}}})")
        s.frame(3)
        self.assertEqual(s.pyev('fake.spf.route')['title'], 'Thelsamar')


class TheButton(Base):
    before = "fake.bags[0] = {size = 16, items = {[3] = {id = 6948, count = 1}}}; fake.book = {{'Teleport: Ironforge', nil, 3562}}"

    def test_a_hearth_leg_takes_the_to_do_over_his_pick(self):                 # ROUTE-05a
        self.s.run(HEARTH_ROUTE)
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.assertEqual(self.needs()['Trips:hearth']['words'], 'Use your Hearthstone')
        armed = self.s.pyev("NS.game.armed('To do')")
        self.assertEqual((armed['id'], armed['type'], armed['item']), ('Trips:hearth', 'item', 'item:6948'))   # OTHER-19: by its item
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['id'], 'Satchel:mail')   # the trip runs on
        self.assertIsNotNone(self.s.pyev("NS.ask('Trips', 'trip')"))
        # used: he lands at the inn, the next leg leads and the row goes
        self.stand(1432, 0.35, 0.40)
        self.assertNotIn('Trips:hearth', self.needs())
        self.assertEqual(self.way()['words'], 'Walk to Thelsamar')

    def test_its_row_gone_the_hearthstone_goes_too(self):                      # ROUTE-05e (12-05)
        self.s.run(HEARTH_ROUTE)
        self.need('mail', THELSAMAR)
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Trips:hearth')
        self.s.run("NS.test.bags:drop('mail')")                             # the row it was planned for goes
        self.s.frame(3)
        self.assertNotIn('Trips:hearth', self.needs())
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_on_its_cooldown_the_hearthstone_takes_nothing(self):              # ROUTE-05b
        self.s.run('fake.itemCooldowns[6948] = {GetTime() - 10, 3600}')
        self.s.run(HEARTH_ROUTE)
        self.need('mail', THELSAMAR)
        self.assertNotIn('Trips:hearth', self.needs())

    def test_a_teleport_leg_is_cast_by_the_to_do(self):                        # ROUTE-05d
        self.s.run(TELE_ROUTE)
        self.need('mail', THELSAMAR)
        n = self.needs()['Trips:teleport']
        self.assertEqual((n['words'], n['act']['spell']), ('Cast Teleport: Ironforge', 'Teleport: Ironforge'))
        self.assertEqual(self.s.pyev("NS.game.armed('To do')")['id'], 'Trips:teleport')


class Flights(Base):
    TAXI = ("fake.taxiMap = 1432; fake.taxi = {{'Stormwind, Elwynn', 'CURRENT', 0.0, 0.0}, "
            "{'Thelsamar, Loch Modan', 'REACHABLE', 0.3394, 0.5095}, {'Ironforge, Dun Morogh', 'REACHABLE', 0.01, 0.01}}")

    def at_the_flight_master(self):
        self.need('mail', THELSAMAR)
        self.stand(1453, FM_SW['x'], FM_SW['y'])
        self.s.run(self.TAXI)
        self.s.run('fake.openTaxi()')

    def test_the_flight_of_our_trip_is_taken(self):                           # ROUTE-17
        self.at_the_flight_master()
        self.s.advance(1)
        self.assertIn(['takeTaxi', 2], self.s.pyev('fake.acts'))
        log = [e['what'] for e in self.s.pyev("NS.ask('Trips', 'log')")]
        self.assertIn('flight taken', log)

    def test_never_with_shift_in_the_gamepad_style_or_switched_off(self):      # ROUTE-17, 17a
        for setup in ('fake.shift = true', 'fake.style = 1', "NS.setSetting('Trips', 'flights', false)"):
            self.s.run('fake.acts = {}; fake.shift = false; fake.style = 0')
            self.s.run(setup)
            self.at_the_flight_master()
            self.s.advance(1)
            self.assertNotIn(['takeTaxi', 2], self.s.pyev('fake.acts') or [], setup)

    def test_the_node_to_fly_to_glows(self):                                   # ROUTE-23
        self.s.run("NS.setSetting('Trips', 'flights', false)")
        self.at_the_flight_master()
        self.s.advance(0.5)
        g = self.s.pyev("NS.ask('Flight glow', 'debug')")
        self.assertEqual((g['slot'], g['why'], g['text']), (2, 'trip', 'Fly here · 5 min'))
        self.assertTrue(any('Fly to Thelsamar, Loch Modan (glowing' in c for c in self.s.pyev('fake.chat')))
        self.s.fire('TAXIMAP_CLOSED')
        self.assertEqual(self.s.pyev("NS.ask('Flight glow', 'debug')") or {}, {})

    def test_a_journeys_flight_leg_glows_its_node(self):                       # ROUTE-23a (12-03)
        # "when i got to the flight path it said to fly to lakeshire but the icon on the flight map wasn't highlighted":
        # the leg's place is the flight master he stands at
        self.s.run('ShortestPathForever = nil')
        here = "{map = 1453, x = 71.29, y = 72.23, name = 'Dungar Longdrink'}"
        self.need('leg', here, flyTo="'Thelsamar, Loch Modan'")
        self.stand(1453, FM_SW['x'], FM_SW['y'])
        self.s.run(self.TAXI)
        self.s.run('fake.openTaxi()')
        self.s.advance(0.5)
        g = self.s.pyev("NS.ask('Flight glow', 'debug')")
        self.assertEqual((g['slot'], g['text']), (2, 'Fly here'))
        self.assertTrue(any('Fly to Thelsamar, Loch Modan (glowing' in c for c in self.s.pyev('fake.chat')))

    def test_without_a_trip_the_node_nearest_a_far_stop_glows(self):           # ROUTE-23
        self.s.run('ShortestPathForever = nil')
        self.need('mail', THELSAMAR)
        self.s.run(self.TAXI)
        self.s.run('fake.openTaxi()')
        self.s.advance(0.5)
        g = self.s.pyev("NS.ask('Flight glow', 'debug')")
        self.assertEqual((g['slot'], g['text']), (2, 'Closest to Thelsamar'))


class OwnLegs(Base):                                                            # ROUTE-01c (12-03)
    """ "3. yes" to "Should I build our own flight legs for far trips when Shortest Path is off?" """
    KNOWN = ("fake.taxi = {{'Stormwind, Elwynn', 'CURRENT'}, {'Ironforge, Dun Morogh', 'REACHABLE'}, "
             "{'Thelsamar, Loch Modan', 'REACHABLE'}}")

    def setUp(self):
        super().setUp()
        self.s.run('ShortestPathForever = nil')                               # switched off (OTHER-14s)
        self.s.run(self.KNOWN)
        self.s.fire('TAXIMAP_OPENED')
        self.s.advance(1)
        self.s.fire('TAXIMAP_CLOSED')

    def test_a_far_trip_flies_through_the_points_he_knows(self):
        self.need('mail', THELSAMAR)
        t = self.s.pyev("NS.ask('Trips', 'trip')")
        self.assertTrue(t['own'])
        self.assertEqual((t['mode'], t['legs']), ('legs', 3))
        w = self.way()
        self.assertEqual(w['words'], 'Fly from Dungar Longdrink to Thelsamar, Loch Modan')
        self.assertEqual(w['place']['name'], 'Dungar Longdrink')
        self.assertEqual(self.calls('PlanRoute'), [])
        # at the flight master, the node glows
        self.s.run("NS.setSetting('Trips', 'flights', false)")
        self.stand(1453, FM_SW['x'], FM_SW['y'])
        self.s.run(Flights.TAXI)
        self.s.run('fake.openTaxi()')
        self.s.advance(0.5)
        self.assertEqual(self.s.pyev("NS.ask('Flight glow', 'debug')")['slot'], 2)
        # landed: on to the place
        self.s.fire('TAXIMAP_CLOSED')
        self.stand(1432, FM_TH['x'], FM_TH['y'])
        self.s.advance(1)
        self.assertEqual(self.way()['words'], 'On to Thelsamar')

    def test_no_flight_he_knows_no_legs(self):                                 # ROUTE-01a: the straight arrow
        self.s.run("fake.taxi = {{'Stormwind, Elwynn', 'CURRENT'}, {'Thelsamar, Loch Modan', 'DISTANT'}, "
                   "{'Ironforge, Dun Morogh', 'DISTANT'}}")
        self.s.fire('TAXIMAP_OPENED')
        self.s.advance(1)
        self.need('mail', THELSAMAR)
        self.assertIsNone(self.s.pyev("NS.ask('Trips', 'trip')"))


class FlyInstead(Base):                                                         # ROUTE-28 (12-15)
    """Grimsby in Ironforge, Shortest Path's way to the Wetlands a ride over the mountains: "why is it having me run out
    of iron forge to get to the wetlands when i have the flight path for the 1 millionth time" """
    KNOWN = OwnLegs.KNOWN

    def setUp(self):
        super().setUp()
        self.s.run(self.KNOWN)
        self.s.fire('TAXIMAP_OPENED')
        self.s.advance(1)
        self.s.fire('TAXIMAP_CLOSED')

    def walk_only(self, seconds):
        self.s.run('fake.spf.planFor = function(to) return {seconds = %d, legs = {{mode = \'walk\', text = '
                   '\'Walk to Loch Modan\', seconds = %d, from = {map = 1429, x = 0.40, y = 0.60}, '
                   'to = {map = to.map, x = to.x, y = to.y}}}} end' % (seconds, seconds))

    def test_a_walk_into_a_zone_whose_flight_point_he_knows_flies(self):
        self.walk_only(1200)
        self.need('mail', THELSAMAR)
        self.s.frame(3)
        self.assertEqual(len(self.calls('PlanRoute')), 1)                 # Shortest Path's way asked first
        t = self.s.pyev("NS.ask('Trips', 'trip')")
        self.assertTrue(t['own'])
        self.assertEqual((t['mode'], t['legs']), ('legs', 3))
        self.assertEqual(self.way()['words'], 'Fly from Dungar Longdrink to Thelsamar, Loch Modan')
        self.assertIn('flies instead', ' '.join(str(x) for x in self.s.pyev("NS.ask('Trips', 'debug')")['who']))

    def test_a_step_over_the_border_still_walks(self):
        self.walk_only(60)                                                 # far under half the flight's time
        self.need('mail', THELSAMAR)
        self.s.frame(3)
        t = self.s.pyev("NS.ask('Trips', 'trip')")
        self.assertFalse(t.get('own'))
        self.assertEqual(t['legs'], 1)

    def test_a_walk_on_his_own_map_is_left_alone(self):
        self.walk_only(1200)
        self.need('spot', "{map = 1429, x = 80, y = 80, name = 'Far in Elwynn'}")
        self.s.frame(3)
        self.assertFalse((self.s.pyev("NS.ask('Trips', 'trip')") or {}).get('own'))


class OurPin(Base):
    SPOT = "{map = 1429, x = 44, y = 60, name = 'A quest spot'}"

    def test_our_pin_goes_on_by_itself_where_nobody_stands(self):              # ROUTE-03b
        self.need('spot', self.SPOT)
        pin = self.s.pyev('fake.pin')
        self.assertEqual((pin['map'], pin['x']), (1429, 0.44))
        self.need('npc', "{map = 1429, x = 41, y = 60, name = 'Someone', npc = 1}", minutes=-1)
        self.s.run("fake.addPlate('nameplate1', 1)")
        self.s.advance(1.1)                                              # UI-42a: a new place leads once it has for a second
        self.assertIsNone(self.s.pyev('fake.pin'))                       # an NPC's stop, his disc in view: none (ROUTE-20n)

    def test_a_greyed_row_takes_no_pin_by_itself(self):                        # ROUTE-03a
        self.need('spot', self.SPOT, wait="'later'")
        self.need('spot2', "{map = 1429, x = 45, y = 61, name = 'Other'}", urgency='someday')
        self.assertIsNone(self.s.pyev('fake.pin'))

    def test_it_comes_off_within_25_yd(self):                                  # ROUTE-04
        self.need('spot', self.SPOT)
        self.assertIsNotNone(self.s.pyev('fake.pin'))
        self.s.run('fake.pos = {map = 1429, x = 0.4395, y = 0.60}')       # about 15 yd away
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(1)
        self.assertIsNone(self.s.pyev('fake.pin'))
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.frame(3)
        self.assertIsNone(self.s.pyev('fake.pin'))                       # not set again while it leads

    def test_the_waypoint_ours_replaced_is_given_back(self):                   # ROUTE-03a
        self.s.run('fake.pin = {map = 1436, x = 0.5, y = 0.5}')          # his own, before ours
        self.need('spot', self.SPOT)
        self.assertEqual(self.s.pyev('fake.pin')['map'], 1429)
        self.s.run("NS.bus.publish('Companion.stop')")
        self.s.frame(3)
        self.assertEqual(self.s.pyev('fake.pin'), {'map': 1436, 'x': 0.5, 'y': 0.5})

    def test_another_addons_waypoint_is_never_cleared(self):                   # ROUTE-13
        self.need('spot', self.SPOT)
        self.s.run('fake.pin = {map = 1436, x = 0.3, y = 0.3}')          # another addon's over ours
        self.s.run("NS.bus.publish('Companion.stop')")
        self.s.frame(3)
        self.assertEqual(self.s.pyev('fake.pin'), {'map': 1436, 'x': 0.3, 'y': 0.3})


class Kept(Base):
    def test_the_legs_outlast_a_reload(self):                                  # UI-47
        self.need('mail', THELSAMAR)
        self.stand(1453, FM_SW['x'] + 0.0005, FM_SW['y'])
        saved = self.s.logout()
        s = Squire(plugs=PLUGS, ui=True, saved=saved)
        s.run('fake.installSpf({})')
        s.module(MODE)
        s.run(f"fake.pos = {{map = 1453, x = {FM_SW['x'] + 0.0005}, y = {FM_SW['y']}}}")
        s.login()
        s.frame(2)
        s.run(f"NS.test.bags:need('mail', {{words = 'mail', urgency = 'now', place = {THELSAMAR}}})")
        s.frame(3)
        self.assertEqual([c for c in s.pyev('fake.spf.calls') if c[0] == 'PlanRoute'], [])   # not planned again
        self.assertEqual(s.pyev("NS.ask('Trips', 'way')")['words'], 'Fly from Dungar Longdrink to Thelsamar, Loch Modan')

    def test_a_trip_he_ended_there_is_not_sent_again_after_a_reload(self):     # UI-47
        self.s.run("NS.setSetting('Trips', 'legsOurs', false)")
        self.need('mail', THELSAMAR)
        self.pick('mail')
        self.assertEqual(len(self.calls('Navigate')), 1)
        self.s.run("fake.spf.clear('cleared')")
        self.s.frame(3)
        saved = self.s.logout()
        s = Squire(plugs=PLUGS, ui=True, saved=saved)
        s.run('fake.installSpf({})')
        s.module(MODE)
        s.run('fake.pos = {map = 1429, x = 0.40, y = 0.60}')
        s.login()
        s.frame(2)
        s.run(f"NS.test.bags:need('mail', {{words = 'mail', urgency = 'now', place = {THELSAMAR}}})")
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'leading')")['id'], 'Satchel:mail')
        self.assertEqual([c for c in s.pyev('fake.spf.calls') or [] if c[0] == 'Navigate'], [])


class WhoLeads(Base):
    def test_each_change_is_logged_with_where_he_stood(self):                  # ROUTE-15
        self.need('mail', THELSAMAR)
        self.need('near', "{map = 1429, x = 44, y = 60, name = 'Close by'}", minutes=-1)
        self.s.advance(1.1)                                              # UI-42a: a new place leads once it has for a second
        log = self.s.pyev("NS.ask('Trips', 'log')")
        whats = [e['what'] for e in log]
        for w in ('planning our legs', 'our legs lead', 'trip ends', 'our pin on'):
            self.assertIn(w, whats)
        self.assertEqual(log[0]['map'], 1429)
        self.assertTrue(self.s.pyev("NS.ask('Trips', 'debug')")['who'])


class ItsOwnGuidance(Base):
    def test_its_step_is_what_our_compass_shows(self):                       # UI-23, ROUTE-05
        self.s.run("NS.setSetting('Trips', 'legsOurs', false)")
        self.need('mail', THELSAMAR)
        self.assertEqual(self.s.pyev('fake.spf.route')['title'], 'Thelsamar')
        self.s.run("fake.spf.journey = {owner = 'ForeverSquire', secondsLeft = 240, goal = {map = 1432, x = 0.35, y = 0.48, title = 'Thelsamar'}, "
                   "legs = {{mode = 'walk', text = 'Walk to Dungar Longdrink', seconds = 60, from = {map = 1429, x = 0.4, y = 0.6}, "
                   "to = {map = 1453, x = 0.7129, y = 0.7223}}}}")
        self.s.run("fake.spf.guidance = {point = {map = 1429, x = 0.41, y = 0.58}}")
        self.s.advance(1)
        self.stand(1429, 0.4001, 0.60)
        w = self.way()
        self.assertEqual((w['words'], w['spf']), ('Walk to Dungar Longdrink', True))
        self.assertAlmostEqual(w['place']['y'], 58)
        self.assertEqual(self.s.pyev("NS.ask('Wayfinding', 'debug')")['stop']['title'], 'Walk to Dungar Longdrink')
        self.assertTrue(self.s.pyev("NS.ask('Trips', 'trip')")['guided'])


WALK_ROUTE = '''fake.spf.planFor = function(to)
    return {seconds = 400, legs = {
        {mode = 'walk', text = 'Walk to Thelsamar', seconds = 400, from = {map = 1429, x = 0.40, y = 0.60},
         to = {map = 1432, x = to.x, y = to.y},
         waypoints = {{map = 1429, x = 0.45, y = 0.60}, {map = 1429, x = 0.50, y = 0.50}, {map = 1432, x = to.x, y = to.y}}}}}
end'''


class WalkBends(Base):                                                            # ROUTE-26 (12-08)
    """"now that i'm in ironforge my marker is 1400 yards again???": a walk's bends lead the arc and the trail, never its
    end straight through the mountains; our pin stays at the walk's end."""
    before = WALK_ROUTE

    def test_the_bend_ahead_leads(self):
        self.need('mail', THELSAMAR)
        w = self.way()
        self.assertEqual((w['place']['map'], round(w['place']['x'], 2), round(w['place']['y'], 2)), (1429, 45, 60))
        self.assertEqual([(b['map'], round(b['x'], 2)) for b in w['bends']], [(1429, 50), (1432, 35), (1432, 35)])
        self.assertEqual(self.s.pyev('fake.pin')['map'], 1432)                          # the pin: the walk's end
        self.stand(1429, 0.4502, 0.60)                                                   # at the first bend
        self.s.advance(1)
        w = self.way()
        self.assertEqual((w['place']['map'], round(w['place']['x'], 2), round(w['place']['y'], 2)), (1429, 50, 50))
        # past the last bend but the end: the walk's end itself
        self.stand(1429, 0.5002, 0.50)
        self.s.advance(1)
        w = self.way()
        self.assertEqual((w['place']['map'], w['place']['x'], w['place']['y']), (1432, 35, 48))
        self.assertIsNone(w.get('bends'))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_the_bends_outlast_a_reload_as_one_string(self):                     # DATA-30: the saved file's limit
        self.need('mail', THELSAMAR)
        saved = self.s.logout()
        self.assertIn('bendsPacked', saved)
        self.assertNotIn('["bends"]', saved)
        s = Squire(plugs=PLUGS, ui=True, saved=saved)
        s.run('fake.installSpf({})')
        s.module(MODE)
        s.run('fake.pos = {map = 1429, x = 0.40, y = 0.60}')
        s.login()
        s.frame(2)
        s.run(f"NS.test.bags:need('mail', {{words = 'mail', urgency = 'now', place = {THELSAMAR}}})")
        s.frame(3)
        w = s.pyev("NS.ask('Trips', 'way')")
        self.assertEqual((w['place']['map'], round(w['place']['x'], 2)), (1429, 45))



STUB = "for m in NS.each() do if m.name == '%s' then m.answers['%s'] = %s end end"
ON_LEG = ("(function() for m in NS.each() do if m.name == 'HUD' then return m.onLeg({line1 = 'Turn in Stonegears Search', "
          "line2 = 'Pilot Stonegear', kind = 'turn', spots = {{map = 1426, x = 50, y = 50, n = 1}}, map = 1426, x = 50, y = 50}, "
          "'%s') end end end)()")


class HudLeg(Base):                                                               # UI-56f (12-08)
    """"its telling me to go 4.6k yards right when i landed": the To do said "Fly from Cedrik Prose to Ironforge", the
    HUD's arc pointed at Pilot Stonegear in Dun Morogh."""

    def lead(self, owner='Party'):
        self.s.run(STUB % ('Director', 'leading', "function() return {id = 'Party:along9', owner = '%s', "
                                                   "words = 'Turn in Stonegears Search · Pilot Stonegear'} end" % owner))

    def way(self, **more):
        extra = ''.join(f', {k} = {v}' for k, v in more.items())
        self.s.run(STUB % ('Trips', 'way', "function() return {id = 'Party:along9', place = {map = 1417, x = 45, y = 46}, "
                                           "words = 'Fly from Cedrik Prose to Ironforge, Dun Morogh', mode = 'walk', n = 1, "
                                           "of = 3%s} end" % extra))

    def test_the_arc_is_on_the_trips_leg(self):
        self.lead()
        self.way()
        q = self.s.pyev(ON_LEG % 'Party')
        self.assertEqual((q['spots'][0]['map'], q['spots'][0]['x'], q['map']), (1417, 45, 1417))
        self.assertEqual(q['line1'], "Turn in Stonegears Search")
        self.assertEqual(q['line2'], 'Fly from Cedrik Prose to Ironforge, Dun Morogh')

    def test_never_for_another_modes_row_or_the_last_walk_without_bends(self):
        self.lead('Bags')                                                         # not the HUD's mode's row
        self.way()
        self.assertEqual(self.s.pyev(ON_LEG % 'Party')['spots'][0]['map'], 1426)
        self.lead()
        self.way(n=3)                                                             # the last walk, straight: its own
        self.assertEqual(self.s.pyev(ON_LEG % 'Party')['spots'][0]['map'], 1426)
        self.way(n=3, bends='{{map = 1417, x = 50, y = 50}}')                     # with bends: the bend ahead
        q = self.s.pyev(ON_LEG % 'Party')
        self.assertEqual((q['spots'][0]['map'], q['line2']), (1417, 'Pilot Stonegear'))

ROAD = ("fake.spf.guidance = {owner = 'ForeverSquire', index = 1, waypoints = {{map = 1429, x = 0.41, y = 0.62}, "
        "{map = 1429, x = 0.44, y = 0.66}, {map = 1432, x = 0.30, y = 0.45}, {map = 1432, x = %s, y = %s}}}")


class RoadWalks(Base):                                                            # ROUTE-26a (12-08)
    """"why is shortest path so far off of the road? i have it set at 200 %" (his pick "3.a."): a walk borrows the road
    from its journey, run to the walk's end until its guidance gives it, then cancelled."""
    before = WALK_ROUTE + "\nShortestPathForeverDB = {followRoads = true}"

    def road_bends(self):
        w = self.way()
        return [(b['map'], round(b['x'], 2), round(b['y'], 2)) for b in [w['place']] + (w.get('bends') or [])]

    def test_the_walk_follows_its_roads(self):
        self.s.run(ROAD % ('0.35', '0.48'))
        self.need('mail', THELSAMAR)
        self.assertEqual(self.calls('Navigate'), [['Navigate', 'ForeverSquire', 1432, 0.35, 0.48, 'Walk to Thelsamar']])
        self.s.advance(1)
        self.assertIn(['Cancel', 'ForeverSquire'], self.calls('Cancel'))            # its journey ends once read
        self.assertIsNone(self.s.pyev('fake.spf.route'))
        got = self.road_bends()
        self.assertIn((1432, 30, 45), got)                                          # its road, not PlanRoute's bends
        self.assertNotIn((1429, 50, 50), got)
        self.assertEqual(self.s.pyev("NS.ask('Trips', 'trip')")['mode'], 'legs')
        legs = self.s.pyev("NS.ask('Trips', 'debug')")['trip']['legs']
        self.assertIn('road read', legs[0])
        self.stand(1429, 0.4102, 0.62)                                              # on: no second read of the walk
        self.s.advance(1)
        self.assertEqual(len(self.calls('Navigate')), 1)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_road_ending_elsewhere_leaves_the_bends(self):
        self.s.run(ROAD % ('0.10', '0.10'))                                         # another way: not this walk's
        self.need('mail', THELSAMAR)
        self.s.advance(1)
        self.assertIsNone(self.s.pyev('fake.spf.route'))
        self.assertIn((1429, 50, 50), self.road_bends())
        self.assertIn('road elsewhere', self.s.pyev("NS.ask('Trips', 'debug')")['trip']['legs'][0])

    def test_no_road_in_time_leaves_the_bends(self):
        self.need('mail', THELSAMAR)                                                # its guidance never comes
        self.s.advance(5)
        self.assertEqual(self.s.pyev('fake.spf.route')['owner'], 'ForeverSquire')  # still finding it
        self.s.advance(6)
        self.assertIsNone(self.s.pyev('fake.spf.route'))
        self.assertIn((1429, 50, 50), self.road_bends())
        self.s.advance(30)
        self.stand(1429, 0.4002, 0.60)
        self.assertEqual(len(self.calls('Navigate')), 1)                            # once a walk

    def test_roads_off_no_journey(self):
        self.s.run('ShortestPathForeverDB.followRoads = false')
        self.need('mail', THELSAMAR)
        self.s.advance(1)
        self.assertEqual(self.calls('Navigate'), [])

    def test_a_journey_of_ours_left_over_ends(self):                               # a reload mid-read: it resumes it
        self.s.run(ROAD % ('0.35', '0.48'))
        self.need('mail', THELSAMAR)
        self.s.advance(1)
        self.s.run("ShortestPathForever.API.Navigate('ForeverSquire', 1432, 0.35, 0.48, 'Walk to Thelsamar')")
        self.s.frame(2)
        self.assertIsNone(self.s.pyev('fake.spf.route'))
        self.assertEqual(self.s.pyev("NS.ask('Trips', 'trip')")['mode'], 'legs')


if __name__ == '__main__':
    unittest.main()
