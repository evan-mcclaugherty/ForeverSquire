"""DATA-22 (11-30 later, his "can we research these quests online ... as many as i can without it leading to dead ends"):
what QuestieDB's Forever build lacks, filled from the game data outof.games publishes (Data/QuestFixes.lua). QuestieDB's
own facts always win; the fixes only fill what it lacks."""
import unittest

from harness import SquireCase

FIXES = """NS.QuestFixes = {
  npcs = {[999001] = {'Maerion Test', 1452, 63.3, 25.9, {}, {999003}},
          [197] = {'Not McBride', 1440, 1.0, 1.0, {}, {}}},
  starts = {[999003] = {999004}},
  ends = {[783] = {999001}},
  quests = {[999002] = {n = 'A Lost Link', l = 12, r = 8, sn = {999001}, fn = {999001}, ra = 77}},
}"""


class FixesTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=['QuestieData'], before=FIXES)
        self.s.login()
        self.s.advance(2)

    def test_an_npc_with_no_place_takes_the_game_datas(self):
        n = self.s.pyev("NS.ask('Quest data', 'npc', 999001)")
        self.assertEqual((n['name'], n['map'], n['x'], n['y']), ('Maerion Test', 1452, 63.3, 25.9))

    def test_questiedbs_own_place_always_wins(self):
        n = self.s.pyev("NS.ask('Quest data', 'npc', 197)")                      # Marshal McBride, placed already
        self.assertNotEqual(n['name'], 'Not McBride')
        self.assertNotEqual(n['map'], 1440)

    def test_a_quest_the_data_lacks_is_there_for_its_chain(self):
        q = self.s.pyev("NS.ask('Quest data', 'quest', 999002)")
        self.assertEqual((q['n'], q['sn'], q['fn']), ('A Lost Link', [999001], [999001]))
        self.assertIn(999002, self.s.pyev("NS.ask('Quest data', 'allIds')"))

    def test_a_turn_in_is_never_put_over_questiedbs_own(self):
        q = self.s.pyev("NS.ask('Quest data', 'quest', 783)")                     # A Threat Within: McBride ends it
        self.assertNotIn(999001, q['fn'])


if __name__ == '__main__':
    unittest.main()
