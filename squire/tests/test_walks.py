"""ROUTE-27 (12-14, "yes build the recorder": the pit at Whelgar's Excavation Site, the Angerfang Encampment up in the
hills): where he walks is kept, packed a chunk a string, for the app to learn the ways in; the app keeps every chunk
(forever/squire_link.py keep_walks, forever/walks.py)."""
import sys
import unittest

from harness import ROOT, SquireCase
from test_app_link import LinkFolders

sys.path.insert(0, str(ROOT))
from forever import walks  # noqa: E402

# Elwynn Forest (1429): x (north) -10254..-7940 for its map's y 1..0, y (west) -1935..1535 for its map's x 1..0
NORTH = 2314                                     # yd in the map's y from 0 to 1


class Base(SquireCase):
    before = ''

    def setUp(self):
        self.s = self.make()
        self.s.run('fake.pos = {map = 1429, x = 0.40, y = 0.60}')
        self.s.run(self.before)
        self.s.login()
        self.s.advance(2)
        self.s.fire('PLAYER_STARTED_MOVING')

    def walk(self, steps, dy=0.005):
        """North-ward (the map's y falls), a Travel read each step."""
        for _ in range(steps):
            self.s.run(f'fake.pos.y = fake.pos.y - {dy}')
            self.s.advance(0.5)

    def chunks(self):
        return [walks.decode(c) for c in self.s.pyev('ForeverSquireDB.modules.Walks.account.chunks') or []]

    def close(self):
        self.s.fire('PLAYER_LOGOUT')


class RecordTests(Base):
    def test_a_walk_is_kept_a_point_every_few_yards_in_world_yards(self):
        self.walk(10)                                                         # 10 steps of 11.6 yd
        self.close()
        ch = self.chunks()
        self.assertEqual(len(ch), 1)
        c = ch[0]
        self.assertEqual((c['seq'], c['c'], c['map']), (1, 0, 1429))
        self.assertTrue(c['key'].startswith('Corwin Sparkwright-'))
        self.assertGreaterEqual(len(c['pts']), 10)
        first, last = c['pts'][0], c['pts'][-1]
        self.assertAlmostEqual(last[1] - first[1], 10 * 0.005 * NORTH, delta=2)    # north by the yards walked
        self.assertEqual(last[2], first[2])                                          # not west or east
        self.assertAlmostEqual(last[0] - c['pts'][1][0], 4.5, delta=0.6)           # seconds (the first: where he stood)
        self.assertFalse(c['z'])                                                     # the fake game gives no height
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_the_height_the_game_gives_is_kept_in_tenths(self):
        self.close()                                              # the walk from here on: a height from its first point
        self.s.run('fake.z = 30.0; UnitPosition = function() return 0, 0, fake.z, 0 end')
        for i in range(6):
            self.s.run(f'fake.z = {30 + i * 1.5}')
            self.walk(1)
        self.close()
        c = self.chunks()[0]
        self.assertTrue(c['z'])
        self.assertEqual([p[3] for p in c['pts']][-1], 37.5)

    def test_a_flight_and_a_ghost_are_no_walk_and_a_jump_breaks_it(self):
        self.walk(4)
        self.s.run('fake.onTaxi = true')
        self.walk(6)                                                          # flown, not walked
        self.s.run('fake.onTaxi = false')
        self.walk(4)
        self.s.run('fake.pos.y = fake.pos.y - 0.2')                            # a hearth: 460 yd in one read
        self.s.advance(0.5)
        self.walk(4)
        self.close()
        ch = self.chunks()
        self.assertEqual(len(ch), 3)
        self.assertTrue(all(len(c['pts']) <= 6 for c in ch))

    def test_a_full_chunk_goes_on_from_its_last_point(self):
        self.walk(60)
        self.close()
        a, b = self.chunks()
        self.assertEqual(len(a['pts']), 50)
        self.assertEqual((a['pts'][-1][1], a['pts'][-1][2]), (b['pts'][0][1], b['pts'][0][2]))
        self.assertEqual(b['seq'], 2)

    def test_where_he_is_led_starts_a_chunk_and_is_kept_with_it(self):
        self.walk(3)
        self.s.run("NS.test_arrival = {map = 1429, x = 40, y = 30}; "
                   "for m in NS.each() do if m.name == 'Director' then "
                   "m.answers.arrival = function() return 'row1', 'Leveling', 'k', NS.test_arrival end end end")
        self.walk(3)
        self.close()
        a, b = self.chunks()
        self.assertIsNone(a['tx'])
        self.assertAlmostEqual(b['tx'], -10254 + (1 - 0.30) * NORTH, delta=1)

    def test_the_game_keeps_only_the_newest_chunks(self):
        self.s.run("NS.test_walks = nil; for m in NS.each() do if m.name == 'Walks' then NS.test_walks = m end end")
        self.s.run('NS.test_walks.def.saved.limit = 700000')
        self.s.run("local s = ForeverSquireDB.modules.Walks.account; s.chunks = {}; "
                   "for i = 1, 600 do s.chunks[i] = 'old' .. i end")
        self.walk(3)
        self.close()
        kept = self.s.pyev('ForeverSquireDB.modules.Walks.account.chunks')
        self.assertEqual(len(kept), 600)
        self.assertEqual(kept[0], 'old2')


class AppKeepsTests(SquireCase):
    def test_the_app_keeps_each_chunk_once(self):
        f = LinkFolders()
        self.addCleanup(f.tmp.cleanup)
        s = self.make()
        s.run('fake.pos = {map = 1429, x = 0.40, y = 0.60}')
        s.login()
        s.advance(2)
        s.fire('PLAYER_STARTED_MOVING')
        for _ in range(8):
            s.run('fake.pos.y = fake.pos.y - 0.005')
            s.advance(0.5)
        saved = s.logout()
        f.save(saved, mtime=1795000000)
        self.assertIn('1 walks kept', f.run())
        f.save(saved, mtime=1795000100)                                     # the same chunks again: none kept twice
        self.assertNotIn('1 walks kept', f.run())
        kept = walks.load(f.base / 'squire-walks' / '12345678#1.txt')
        self.assertEqual(len(kept), 1)
        self.assertGreaterEqual(len(kept[0]['pts']), 8)


if __name__ == '__main__':
    unittest.main()
