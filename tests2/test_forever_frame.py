"""Q-MAP-07 in ArthasForever2: the data builders move pfQuest's positions into Forever's map frame (11-16: "i'm
right next to my class trainer and its says its 291 yards away"). Only Stormwind and Redridge move."""
import sys
import unittest

from base import ROOT

sys.path.insert(0, str(ROOT))
import build_farmdata as F  # noqa: E402


class ForeverFrameTests(unittest.TestCase):
    def db(self):
        return {'units': {
            5504: {'coords': {1: {1: 20.9, 2: 55.5, 3: 1519, 4: 490}}},       # Sheldras Moontree, Stormwind
            423: {'coords': {1: {1: 28.5, 2: 71.7, 3: 44, 4: 300}}},          # Redridge Mongrel
            1000: {'coords': {1: {1: 34.3, 2: 47.4, 3: 38, 4: 300}}},         # Loch Modan: the same frame
            2000: {'coords': {1: {1: -1, 2: -1, 3: 1519, 4: 0}}},             # no position: left alone
        }, 'objects': {}}

    def test_stormwind_and_redridge_move_and_nothing_else(self):
        db = self.db()
        self.assertEqual(F.forever_frame(db), 2)
        sw = db['units'][5504]['coords'][1]
        self.assertAlmostEqual(sw[1], 35.92, places=1)          # where he stood beside him in the game
        self.assertAlmostEqual(sw[2], 67.42, places=1)
        rr = db['units'][423]['coords'][1]
        self.assertAlmostEqual(rr[1], 23.4, places=1)
        self.assertAlmostEqual(rr[2], 71.8, places=1)
        self.assertEqual(db['units'][1000]['coords'][1][1], 34.3)
        self.assertEqual(db['units'][2000]['coords'][1][1], -1)

    def test_the_old_addon_is_never_written(self):
        self.assertEqual([p.parts[-2] for p in F.OUTS], ['Data'])  # ArthasForever2/Data only (frozen since 11-15)


if __name__ == '__main__':
    unittest.main()
