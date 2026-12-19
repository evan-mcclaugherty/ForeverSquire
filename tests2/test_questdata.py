"""The quest data from QuestieDB (Data/QuestieData.lua by build_questiedata.py; Core/QuestData.lua; Game/QuestsDone.lua;
RULES.md QUEST-05, QUEST-05b, QUEST-17a), read from the real data file: quests, mobs, items, dungeons and stories
unpacked when first asked for; each character's finished quests read from the game and kept for the account."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
DATA = (ADDON / 'Data' / 'QuestieData.lua').as_posix()


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class QuestDataCase(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lua = LuaRuntime(unpack_returned_tuples=True)
        cls.lua.execute(f'M = dofile("{MOCK}")')
        cls.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        cls.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2); QD = NS2.QData')

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        return self.lua.execute(code)


class DataTests(QuestDataCase):
    def test_a_quest_is_unpacked_when_first_asked_for_and_kept(self):
        """QUEST-05: The Defias Brotherhood's last step, level 22, 2600 experience, given and taken by Gryan Stoutmantle."""
        self.assertTrue(self.ev('QD.loaded()'))
        self.assertEqual(self.ev('QD.quest(166).n'), 'The Defias Brotherhood')
        self.assertEqual(self.ev('QD.quest(166).l'), 22)
        self.assertEqual(self.ev('QD.quest(166).x'), 2600)
        self.assertEqual(self.ev('QD.quest(166).p1[1]'), 155)
        self.assertTrue(self.ev('QD.quest(166) == QD.quest(166)'))
        self.assertIsNone(self.ev('QD.quest(999999)'))

    def test_only_what_is_asked_for_is_unpacked(self):
        self.run_lua('T_n0 = QD.unpacked("quests"); QD.quest(176); QD.quest(176); T_n1 = QD.unpacked("quests")')
        self.assertLessEqual(self.ev('T_n1 - T_n0'), 1)
        self.assertLess(self.ev('T_n1'), self.ev('QD.counts().quests'))
        self.assertGreater(self.ev('QD.counts().quests'), 4000)

    def test_race_and_class(self):
        """Open to a Human warrior; not to an orc (Alliance only)."""
        self.assertTrue(self.ev('QD.fits(166, 1, 1)'))
        self.assertFalse(self.ev('QD.fits(166, 2, 1)'))

    def test_the_dungeon_a_quest_belongs_to(self):
        """QUEST-09: 166's zone is the Deadmines."""
        self.assertEqual(self.ev('(QD.dungeonOf(166))'), 'The Deadmines')
        self.assertIsNone(self.ev('(QD.dungeonOf(155))'))

    def test_forevers_own_quests(self):
        """QUEST-17a: ids from 90000."""
        self.assertTrue(self.ev('QD.isNew(92682)'))
        self.assertFalse(self.ev('QD.isNew(166)'))
        self.assertGreater(self.ev('(function() local n = 0 for id in pairs(NS2.QuestieData.quests) do if QD.isNew(id) then n = n + 1 end end return n end)()'), 900)

    def test_a_zone_story_and_its_finale(self):
        """QUEST-17a: Westfall's Defias Brotherhood, 7 steps ending in 166."""
        self.run_lua("""T_st = nil
            for _, st in ipairs(QD.stories(40)) do if st.finale == 166 then T_st = st end end""")
        self.assertEqual(self.ev('#T_st.steps'), 7)
        self.assertEqual(self.ev('T_st.xp'), 8700)
        self.assertEqual(self.ev('QD.zone(40).name'), 'Westfall')
        self.assertEqual(self.ev('QD.storiesOf(155)[1].finale'), 166)
        self.assertGreater(self.ev('#QD.allStories()'), 100)

    def test_mobs_have_spots_on_a_map(self):
        """The first kill quest in the data: its mob stands somewhere on a client map."""
        self.run_lua("""T_spot = nil
            for id = 1, 2000 do local q = QD.quest(id)
                if q and q.k then local s = QD.spots('mob', q.k[1]); if s[1] and s[1].map > 0 then T_spot = s[1]; break end end
            end""")
        self.assertIsNotNone(self.ev('T_spot'))
        self.assertGreater(self.ev('T_spot.n'), 0)
        self.assertTrue(0 <= self.ev('T_spot.x') <= 100)

    def test_elite_quests(self):
        """QUEST-02: a quest with an elite mob to kill is elite; 166 (an item from a boss) by its droppers."""
        self.run_lua("""T_el, T_norm = nil, nil
            for id = 1, 3000 do local q = QD.quest(id)
                if q and q.k then
                    local m = QD.mob(q.k[1])
                    if m and QD.ELITE[m.rk] and not T_el then T_el = id end
                    if m and (m.rk or 0) == 0 and not T_norm then T_norm = id end
                end
            end""")
        self.assertTrue(self.ev('QD.elite(T_el)'))
        self.assertFalse(self.ev('QD.elite(T_norm)'))

    def test_an_item_and_its_droppers(self):
        """Quest items know the mobs that drop them, or that too many do to list."""
        self.run_lua("""T_it = nil
            for id, _ in pairs(NS2.QuestieData.items) do local it = QD.item(id)
                if it and it.nd and #it.nd > 0 then T_it = it; break end
            end""")
        self.assertIsNotNone(self.ev('QD.mob(T_it.nd[1])'))

    def locate(self, qid, objs, title='Q'):
        self.run_lua(f"""T_L = QD.locate({{id = {qid}, title = '{title}', objs = {objs}}}, function(n)
            local r = NS2.QuestieData.npcs[n]
            if r then return {{map = r[4], x = r[5] / 100, y = r[6] / 100}}, r[1] end
        end)""")

    def test_a_kill_objective_is_located_at_its_mobs(self):
        """QUEST-06a: Kobold Camp Cleanup (7): Kobold Vermin in Elwynn (map 1429); the turn-in at Marshal McBride."""
        self.locate(7, "{{kind = 'monster', name = 'Kobold Vermin slain', have = 4, need = 10}}")
        self.assertEqual(self.ev('T_L.objectives[1].target'), 'Kobold Vermin')
        self.assertEqual(self.ev('T_L.objectives[1].spots[1].map'), 1429)
        self.assertTrue(0 < self.ev('T_L.objectives[1].spots[1].x') < 1)
        self.assertEqual(self.ev('T_L.turnInName'), 'Marshal McBride')
        self.assertEqual(self.ev('T_L.turnIn[1].map'), 1429)

    def test_each_objective_finds_its_own_mob_by_name(self):
        """The Coast Isn't Clear (152): four murlocs; the log's order need not be the data's."""
        self.locate(152, "{{kind = 'monster', name = 'Murloc Oracle slain', have = 0, need = 7}, "
                         "{kind = 'monster', name = 'Murloc Coastrunner slain', have = 7, need = 7, done = true}}")
        self.assertEqual(self.ev('T_L.objectives[1].target'), 'Murloc Oracle')
        self.assertEqual(self.ev('T_L.objectives[2].target'), 'Murloc Coastrunner')
        self.assertTrue(self.ev('T_L.objectives[2].done'))

    def test_an_item_objective_is_located_at_the_mobs_that_drop_it(self):
        """Westfall Stew (38): its items' droppers stand in Westfall (map 1436)."""
        self.locate(38, "{{kind = 'item', name = 'Murloc Eye', have = 1, need = 3}}")
        self.assertEqual(self.ev('T_L.objectives[1].target'), 'Murloc Eye')
        self.assertGreater(self.ev('#T_L.objectives[1].spots'), 0)
        self.assertTrue(self.ev('(function() for _, s in ipairs(T_L.objectives[1].spots) do if s.map == 1436 then return true end end '
                                'return false end)()'))           # murlocs drop them in the Wetlands too: the nearest wins
        self.assertTrue(self.ev("(function() for _, s in ipairs(T_L.objectives[1].spots) do if s.map == 1436 and "
                                "tostring(s.name):find('Murloc') then return true end end return false end)()"))   # droppers named

    def test_a_quest_not_in_the_data_is_unknown(self):
        self.locate(999999, "{{kind = 'monster', name = 'X slain', have = 0, need = 1}}")
        self.assertFalse(self.ev('T_L.known'))

    def test_names(self):
        self.assertEqual(self.ev("QD.prettyName('SWAMP_OF_SORROWS')"), 'Swamp of Sorrows')
        self.assertEqual(self.ev("QD.prettyName('THE_DEADMINES')"), 'The Deadmines')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class DoneTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')

    def ev(self, expr):
        return self.lua.eval(expr)

    def login(self, client):
        self.lua.execute(client)
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.advance(3.5)")

    def test_finished_quests_are_read_at_login_and_kept(self):
        """QUEST-05b: the classic table; which call answered is kept."""
        self.login('GetQuestsCompleted = function() return {[65] = true, [132] = true, [135] = true, [155] = true} end')
        self.assertTrue(self.ev('NS2.QuestsDone.done(155)'))
        self.assertFalse(self.ev('NS2.QuestsDone.done(166)'))
        self.assertEqual(self.ev("ArthasForever2DB.questsDone[NS2.Game.charKey()].via"), 'GetQuestsCompleted')
        self.assertEqual(self.ev("ArthasForever2DB.questsDone[NS2.Game.charKey()].n"), 4)

    def test_the_modern_list_first(self):
        self.login('C_QuestLog = C_QuestLog or {}; C_QuestLog.GetAllCompletedQuestIDs = function() return {155, 166} end')
        self.assertTrue(self.ev('NS2.QuestsDone.done(166)'))
        self.assertEqual(self.ev("ArthasForever2DB.questsDone[NS2.Game.charKey()].via"), 'GetAllCompletedQuestIDs')

    def test_one_question_a_quest_when_no_list_answers(self):
        self.login('C_QuestLog = C_QuestLog or {}; C_QuestLog.IsQuestFlaggedCompleted = function(id) return id == 155 end')
        self.assertTrue(self.ev('NS2.QuestsDone.done(155)'))
        self.assertEqual(self.ev("ArthasForever2DB.questsDone[NS2.Game.charKey()].via"), 'IsQuestFlaggedCompleted')

    def test_a_turn_in_adds_its_quest_at_once(self):
        self.login('GetQuestsCompleted = function() return {[155] = true} end')
        self.lua.execute("M.fire('QUEST_TURNED_IN', 166, 2600, 0)")
        self.assertTrue(self.ev('NS2.QuestsDone.done(166)'))

    def test_send_debug_shows_the_story_progress(self):
        """QUEST-17c's read-out: Westfall's Defias Brotherhood, 4 of 7 steps done."""
        self.login('GetQuestsCompleted = function() return {[65] = true, [132] = true, [135] = true, [155] = true} end')
        self.lua.execute("""R = NS2.Debug.collect('test'); T_w = nil
            for _, s in ipairs(R.questData.stories) do if s.finale == 'The Defias Brotherhood' then T_w = s end end""")
        self.assertEqual(self.ev('R.questData.done'), 4)
        self.assertGreater(self.ev('R.questData.counts.quests'), 4000)
        self.assertEqual(self.ev('T_w.zone'), 'Westfall')
        self.assertEqual(self.ev('T_w.steps'), 7)
        self.assertGreaterEqual(self.ev('T_w.done'), 3)


if __name__ == '__main__':
    unittest.main()
