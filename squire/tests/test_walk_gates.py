"""ROUTE-27a (12-15: "no just start tracking where i walk"): the ways in the app learns from his recorded walks
(forever/walk_gates.py) and hands the game (FromApp's data 'waysIn')."""
import math
import sys
import unittest

from harness import ROOT

sys.path.insert(0, str(ROOT))
from forever import squire_link, walk_gates          # noqa: E402

T = (500.0, 500.0)                                   # the place: a pit whose one way in runs north from (500, 650)


class FakeWorld:
    def __init__(self, m=1437):
        self.m = m

    def map_of(self, w):
        return self.m

    def onmap(self, m, w):
        return (round(w[1] / 10, 2), round(w[2] / 10, 2))


def walk(*corners):
    """Points every 8 yd along the corners."""
    pts = [corners[0]]
    for a, b in zip(corners, corners[1:]):
        n = max(1, int(math.hypot(b[0] - a[0], b[1] - a[1]) // 8))
        for k in range(1, n + 1):
            pts.append((a[0] + (b[0] - a[0]) * k / n, a[1] + (b[1] - a[1]) * k / n))
    return pts


def chunk(seq, pts, target=T, key='Corwin Grimsby-Realm'):
    return {'seq': seq, 'key': key, 'c': 0, 'map': 1437, 't0': 0, 'tx': target[0], 'ty': target[1], 'z': False,
            'pts': [(i * 1.0, x, y, None, '') for i, (x, y) in enumerate(pts)]}


EAST = walk((700, 500), (700, 650), (500, 650), T)     # round the pit's wall from the east, in at its mouth
WEST = walk((300, 500), (300, 650), (500, 650), T)     # the same from the west


class LearnTests(unittest.TestCase):
    def test_walks_from_two_sides_through_one_mouth_teach_its_way_in(self):
        ways = walk_gates.learn([chunk(1, EAST), chunk(2, WEST)], FakeWorld())
        self.assertEqual(len(ways), 1)
        w = ways[0]
        self.assertLessEqual(math.hypot(w['x'] * 10 - 500, w['y'] * 10 - 650), walk_gates.SAME_GATE)
        self.assertEqual((w['map'], w['to'], w['n']), (1437, {'map': 1437, 'x': 50.0, 'y': 50.0}, 2))

    def test_a_walk_split_in_chunks_is_one_trip(self):
        ways = walk_gates.learn([chunk(1, EAST[:30]), chunk(2, EAST[30:]), chunk(3, WEST)], FakeWorld())
        self.assertEqual(len(ways), 1)

    def test_open_ground_teaches_nothing(self):
        straight = [chunk(1, walk((700, 500), T)), chunk(2, walk((300, 500), T))]
        self.assertEqual(walk_gates.learn(straight, FakeWorld()), [])

    def test_two_walks_from_one_side_teach_nothing(self):
        other = walk((700, 520), (700, 650), (500, 650), T)
        self.assertEqual(walk_gates.learn([chunk(1, EAST), chunk(2, other)], FakeWorld()), [])

    def test_a_walk_that_never_got_there_teaches_nothing(self):
        short = WEST[:-25]                              # stopped well short of the place
        self.assertEqual(walk_gates.learn([chunk(1, EAST), chunk(2, short)], FakeWorld()), [])

    def test_cities_teach_nothing(self):
        self.assertEqual(walk_gates.learn([chunk(1, EAST), chunk(2, WEST)], FakeWorld(1453)), [])

    def test_the_game_gets_them_through_from_app(self):
        st = {'answered': {}, 'took': {}, 'acked': {}, 'waysIn': [{'map': 1437, 'x': 50.0, 'y': 65.0, 'n': 2, 'id': 'w',
                                                                     'to': {'map': 1437, 'x': 50.0, 'y': 50.0}}]}
        text = squire_link.from_app_text(st)
        self.assertIn('["data"]={["waysIn"]=', text)


if __name__ == '__main__':
    unittest.main()
