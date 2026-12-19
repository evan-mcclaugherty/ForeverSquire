"""Farm circuits (squire/spec/travel.md, FARM-33, ROUTE-09): a herb or ore pick's circuit through its node spots, our
waypoint and compass round it from the point nearest him, the next within 25 yd, lap after lap, learning the spots he
never reaches; Shortest Path's trip ends once it leads, and a far trip to it ends at its spot nearest him."""
import unittest

from test_farm_run import PlannerBase


class Circuits(PlannerBase):
    def setUp(self):
        super().setUp()
        self.s.run("NS.setSetting('Wayfinding', 'compass', true)")          # UI-56c: off by default since 12-02

    def circuit(self):
        for _ in range(200):
            c = self.s.pyev("NS.ask('Circuits', 'circuit')")
            if c:
                return c
            self.s.frame(1)
        return None

    def stand_at(self, p, dx=0.0):
        self.s.run(f"fake.pos = {{map = {p['map']}, x = {p['x'] / 100 + dx}, y = {p['y'] / 100}}}")
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(0.6)
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.frame(2)

    def way(self):
        return self.s.pyev("NS.ask('Trips', 'way')")

    def start(self):
        self.open()
        self.go()
        c = self.circuit()
        self.assertIsNotNone(c)
        pts = [p for p in c['points'] if not p.get('bend')]
        self.assertGreaterEqual(len(pts), 3)
        return c, pts

    def test_a_runs_circuit_goes_through_its_spots(self):                         # FARM-33
        c, pts = self.start()
        self.assertTrue(all(p['node'] == 'Copper Vein' for p in pts))
        keys = {(round(p['x'], 2), round(p['y'], 2)) for p in pts}
        self.assertEqual(len(keys), len(pts))                                         # one waypoint a spot, merged

    def test_at_the_spot_our_pin_and_compass_lead_round_it(self):                    # ROUTE-09
        c, pts = self.start()
        self.stand_at(pts[0], dx=0.004)
        w = self.way()
        self.assertTrue(w['circuit'])
        n = len(c['points'])
        self.assertTrue(w['words'].startswith(f"Copper Vein · {w['n']} of {n}"), w['words'])
        self.assertEqual(self.s.pyev("NS.ask('Wayfinding', 'debug')")['stop']['title'], w['words'])
        pin = self.s.pyev('fake.pin')
        self.assertAlmostEqual(pin['x'] * 100, w['place']['x'], places=3)
        first = w['place']
        self.stand_at(first)                                                         # reached: the next leads
        w2 = self.way()
        self.assertEqual(w2['n'], w['n'] % n + 1)
        self.assertNotEqual((w2['place']['x'], w2['place']['y']), (first['x'], first['y']))
        mine = [e for e in self.s.pyev('NS.errors') or [] if e['module'] in ('Circuits', 'Trips', 'Travel', 'Wayfinding')]
        self.assertEqual(mine, [])

    def test_a_whole_lap_says_so_and_goes_round_again(self):                         # ROUTE-09
        c, pts = self.start()
        self.stand_at(pts[0], dx=0.004)
        n = len(c['points'])
        for _ in range(n + 1):
            if any('lap 1 done' in m for m in self.chat()):
                break
            self.stand_at(self.way()['place'])
        self.assertTrue(any('lap 1 done, round again' in m for m in self.chat()))
        self.assertIn('lap 2', self.way()['words'])

    def walk_index(self):
        return self.s.pyev("NS.ask('Circuits', 'debug')")['walk']['i']

    def test_a_spot_passed_by_on_two_laps_is_left_out(self):                         # FARM-33
        c, pts = self.start()
        points = c['points']
        n = len(points)
        far = self.s.pyev("""(function()
            local c = NS.ask('Circuits', 'circuit')
            local function w(p) local _, x, y = NS.game.toWorld(p.map, p.x, p.y); return x, y end
            for i = 1, #c.points do
                local a, b = c.points[i], c.points[i % #c.points + 1]
                local ax, ay = w(a); local bx, by = w(b)
                if math.sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) > 80 then return i end
            end
        end)()""")
        self.assertIsNotNone(far)
        skipped = points[far - 1]
        self.stand_at(pts[0], dx=0.004)
        for lap in range(2):
            for _ in range(n + 2):                                                    # on to the spot before it
                if self.walk_index() == far:
                    break
                self.stand_at(self.way()['place'])
            self.stand_at(points[far % n])                                            # straight on past it
            for _ in range(n + 2):                                                    # the rest of the lap
                if any(f'lap {lap + 1} done' in m for m in self.chat()):
                    break
                self.stand_at(self.way()['place'])
        saved = self.s.pyev("NS.saved.db().modules.Circuits.account.circuits")
        self.assertIn(2, list(saved.values())[0]['missed'].values())
        for _ in range(60):
            self.s.frame(1)
        c2 = self.s.pyev("NS.ask('Circuits', 'circuit')")
        self.assertEqual(len(c2['points']), n - 1)
        self.assertNotIn((skipped['x'], skipped['y']), {(p['x'], p['y']) for p in c2['points']})

    def test_his_stop_holds_it_until_he_leaves(self):                                # ROUTE-09, ROUTE-21
        c, pts = self.start()
        self.stand_at(pts[0], dx=0.004)
        self.assertIsNotNone(self.way())
        self.s.run("NS.bus.publish('Companion.stop')")
        self.s.frame(3)
        self.assertIsNone(self.way())

    def test_a_far_trip_to_it_ends_at_its_spot_nearest_him(self):                    # FARM-33
        c, pts = self.start()
        e = self.s.pyev("NS.ask('Circuits', 'entry')")
        self.assertIn((e['x'], e['y']), {(p['x'], p['y']) for p in pts})

    def test_a_node_pick_has_a_circuit_too(self):                                    # FARM-33
        me = self.s.ev('NS.game.me()')
        self.s.run("NS.saved.db().modules.Farming.chars['" + me + "'].pick = {kind = 'spot', key = 'mine:Copper Vein:Elwynn Forest', "
                   "zone = 'Elwynn Forest', label = 'Mine Copper Vein in Elwynn Forest', place = {map = 1429, x = 40, y = 70}, "
                   "at = NS.game.time()}")
        self.assertEqual(self.s.pyev("NS.ask('Farming', 'pick')")['kind'], 'spot')
        c = self.circuit()
        self.assertIsNotNone(c)
        self.assertEqual(c['key'], 'Copper Vein|Elwynn Forest')
        self.assertGreaterEqual(len(c['points']), 3)


if __name__ == '__main__':
    unittest.main()
