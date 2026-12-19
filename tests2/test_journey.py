"""The journey (RULES.md JOURNEY-01..03; 11-27): the level plan made once a level, set in stone, its steps done and crossed
off, the main vein leading the To do, and the rest as side veins. With the real quest data (Data/QuestieData.lua)."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
DATA = (ADDON / 'Data' / 'QuestieData.lua').as_posix()

SETUP = r"""
UnitLevel = function() return T_level or 6 end
UnitXP = function() return T_xp or 0 end
UnitXPMax = function() return T_xpMax or 2800 end
"""


class JourneyCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute(SETUP)
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65")                           # Goldshire, Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        self.lua.execute("NS2.store:set('settings', NS2.Game.charKey(), {leveling = true})")
        for _ in range(3):
            self.lua.execute('M.settle()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        self.lua.execute(code)

    def build(self):
        """The plan built in the background, the ticks run until it is done."""
        self.run_lua("NS2.store:set('levelPlan', NS2.Game.charKey(), nil); NS2.LevelPlan.build('new')")
        for _ in range(400):
            if not self.ev('NS2.LevelPlan.state.co'):
                break
            self.run_lua('M.advance(0.05)')
        self.assertIsNone(self.ev('NS2.LevelPlan.state.err'))
        return self.ev("(NS2.store:get('levelPlan', NS2.Game.charKey()))")



@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class LevelPlanTests(JourneyCase):
    def test_a_plan_is_made_once_for_the_level(self):
        # JOURNEY-01 (11-27: "we should be able to plan at least for a WHOLE level")
        p = self.build()
        self.assertIsNotNone(p)
        self.assertEqual(p['level'], 6)
        self.assertGreater(self.ev("#NS2.store:get('levelPlan', NS2.Game.charKey()).steps"), 2)
        self.assertGreaterEqual(p['planned'], 1)
        # each quest's pickup before its objectives, and they before its turn-in
        bad = self.ev("""(function()
            local p = NS2.store:get('levelPlan', NS2.Game.charKey())
            local at = {}
            for i, s in ipairs(p.steps) do at[s.k] = i end
            for _, s in ipairs(p.steps) do
                local q = s.q
                local pk, ob, tu = at['pick:' .. q], at['obj:' .. q], at['turn:' .. q]
                if pk and ob and pk > ob then return 'pick after obj ' .. q end
                if ob and tu and ob > tu then return 'obj after turn ' .. q end
                if pk and tu and pk > tu then return 'pick after turn ' .. q end
            end
            return nil end)()""")
        self.assertIsNone(bad)
        self.assertIn('Level 6 to 8', self.ev('NS2.LevelPlan.info().header'))              # no arrow: the font has none
        self.assertEqual(p['levels'], 2)                                                   # JOURNEY-10: two levels
        self.assertIn('step 1 of', self.ev('NS2.LevelPlan.info().header'))

    def test_it_stays_put_as_he_moves(self):
        # JOURNEY-02 (11-27: "that path should not change, it should be sort of set in stone")
        self.build()
        self.run_lua("T_made = NS2.store:get('levelPlan', NS2.Game.charKey()).made; T_first = NS2.LevelPlan.info().first.k")
        self.run_lua("M.px, M.py = 0.50, 0.50; M.settle(); NS2.Sched.errands(); M.px, M.py = 0.30, 0.80; M.settle()")
        self.run_lua("for i = 1, 20 do M.advance(5) end")                                     # the 5 s ticks
        self.assertEqual(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).made"), self.ev('T_made'))
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), self.ev('T_first'))

    def test_a_new_level_makes_a_new_plan(self):
        self.build()
        self.run_lua("T_level = 7; M.fire('PLAYER_LEVEL_UP', 7); M.advance(10)")
        for _ in range(400):
            if not self.ev('NS2.LevelPlan.state.co') and self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).level") == 7:
                break
            self.run_lua('M.advance(0.05)')
        self.assertEqual(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).level"), 7)
        self.assertEqual(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).why"), 'level')

    def test_steps_done_and_crossed_off_never_reordered(self):
        # JOURNEY-02: a step that cannot be done is crossed off and the rest stays
        self.run_lua("""NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 2800, planned = 3000,
            steps = {
                {k = 'pick:90001', kind = 'pick', q = 90001, title = 'Gone Giver', map = 1429, x = 0.4, y = 0.6, npc = 99001},
                {k = 'obj:90001', kind = 'obj', q = 90001, title = 'Gone Giver', map = 1429, x = 0.4, y = 0.6},
                {k = 'turn:90001', kind = 'turn', q = 90001, title = 'Gone Giver', map = 1429, x = 0.4, y = 0.6, xp = 200},
                {k = 'pick:90002', kind = 'pick', q = 90002, title = 'Second', map = 1429, x = 0.45, y = 0.6, npc = 99002},
                {k = 'turn:90002', kind = 'turn', q = 90002, title = 'Second', map = 1429, x = 0.45, y = 0.6, xp = 300}},
            crossed = {}, picked = {}})""")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90001')
        self.assertEqual(self.ev('NS2.LevelPlan.order()["pick:90002"]'), 4)
        # its giver marked not here: its pickup, objectives and turn-in are crossed; the next leads, the order kept
        self.run_lua("NS2.store:set('notHere', 99001, {at = NS2.Game.now(), by = 'x'})")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        self.assertEqual(self.ev('NS2.LevelPlan.info().crossed'), 3)
        self.assertEqual(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).crossed['turn:90001']"), 'not here')
        self.assertEqual(self.ev('NS2.LevelPlan.order()["pick:90002"]'), 1)
        self.assertIn('step 4 of 5', self.ev('NS2.LevelPlan.info().header'))

    BG_STEPS = """{
        {k = 'pick:1138', kind = 'pick', q = 1138, title = 'Fruit of the Sea', map = 1439, x = 0.37, y = 0.40, npc = 10216},
        {k = 'turn:1138', kind = 'turn', q = 1138, title = 'Fruit of the Sea', map = 1439, x = 0.37, y = 0.40, xp = 900},
        {k = 'pick:90001', kind = 'pick', q = 90001, title = 'Next Door', map = 1439, x = 0.38, y = 0.41, npc = 99001},
        {k = 'turn:90001', kind = 'turn', q = 90001, title = 'Next Door', map = 1439, x = 0.38, y = 0.41, xp = 300},
        {k = 'pick:90002', kind = 'pick', q = 90002, title = 'Far Away', map = 1429, x = 0.45, y = 0.6, npc = 99002},
        {k = 'turn:90002', kind = 'turn', q = 90002, title = 'Far Away', map = 1429, x = 0.45, y = 0.6, xp = 300}}"""

    def keys(self):
        return self.ev("(function() local o = {} for _, s in ipairs(NS2.store:get('levelPlan', NS2.Game.charKey()).steps) "
                       "do o[#o + 1] = s.k end return table.concat(o, ' ') end)()")

    def test_a_background_objective_gets_its_step_and_its_turn_in_comes_after(self):
        # JOURNEY-01a (11-27, his debug: Fruit of the Sea's turn-in was step 2, straight after its pickup, before a single
        # crab): its crab chunks drop all over Darkshore's coast (QUEST-27a), so a step where most of them spawn after the
        # plan's other Darkshore steps, then its turn-in; a plan made before this is put right once, the rest kept
        self.run_lua("NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 1000, "
                     "planned = 1500, steps = " + self.BG_STEPS + ", crossed = {}, picked = {}})")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:1138')
        self.assertEqual(self.keys(), 'pick:1138 pick:90001 turn:90001 obj:1138 turn:1138 pick:90002 turn:90002')
        obj = self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).steps[4]")
        self.assertEqual((obj['map'], obj['title']), (1439, 'Fruit of the Sea'))        # where most of the crawlers are
        self.assertTrue(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).bgPlaced"))
        self.run_lua("NS2.LevelPlan.get()")
        self.assertEqual(self.keys(), 'pick:1138 pick:90001 turn:90001 obj:1138 turn:1138 pick:90002 turn:90002')  # once
        # picked up, the chunks not yet had: the plan goes on to the next step, never waits on the turn-in
        self.run_lua("NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 1138, title = 'Fruit of the Sea', "
                     "objs = {{kind = 'item', name = 'Fine Crab Chunks', have = 0, need = 6, done = false}}}}})")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90001')

    def test_a_plan_under_way_gets_the_step_after_what_is_done(self):
        # JOURNEY-01a (11-27, his plan at Lakeshire when Fruit of the Sea's crabs were in Darkshore): the crabs' step and
        # the turn-in go at the end, never back before the next step (The Defias Brotherhood's turn-in)
        self.run_lua("""NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 1000,
            planned = 1500, steps = {
                {k = 'pick:1138', kind = 'pick', q = 1138, title = 'Fruit of the Sea', map = 1439, x = 0.37, y = 0.40},
                {k = 'turn:1138', kind = 'turn', q = 1138, title = 'Fruit of the Sea', map = 1439, x = 0.37, y = 0.40, xp = 900},
                {k = 'turn:90001', kind = 'turn', q = 90001, title = 'Business', map = 1439, x = 0.38, y = 0.41, xp = 300},
                {k = 'turn:90002', kind = 'turn', q = 90002, title = 'Banner', map = 1432, x = 0.3, y = 0.7, xp = 300},
                {k = 'turn:65', kind = 'turn', q = 65, title = 'The Defias Brotherhood', map = 1433, x = 0.21, y = 0.45, xp = 1831},
                {k = 'turn:97914', kind = 'turn', q = 97914, title = 'Expanding Horizons', map = 1453, x = 0.57, y = 0.47, xp = 629}},
            crossed = {}, picked = {}})
            NS2.QuestsDone.set = function() return {[90001] = true, [90002] = true} end
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {
                {id = 1138, title = 'Fruit of the Sea', objs = {{kind = 'item', name = 'Fine Crab Chunks', have = 0, need = 6}}},
                {id = 65, title = 'The Defias Brotherhood', objs = {}},
                {id = 97914, title = 'Expanding Horizons', objs = {}}}})""")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'turn:65')
        self.assertEqual(self.keys(), 'pick:1138 turn:90001 turn:90002 turn:65 turn:97914 obj:1138 turn:1138')

    def test_the_objective_with_a_stop_shows_before_one_done_on_the_way(self):
        # QUEST-27c (11-27: Gathering Materials showed "Collect Linen Cloth 0/10 [On your way]" and its Charged Rift
        # Gems in Loch Modan, the plan's step there, never had a row)
        def row(gems_done):
            return self.ev(f"""(function()
                local lq = {{id = 1921, title = 'Gathering Materials', objs = {{
                    {{kind = 'item', name = 'Linen Cloth', have = 0, need = 10}},
                    {{kind = 'item', name = 'Charged Rift Gem', have = {6 if gems_done else 0}, need = 6, done = {str(gems_done).lower()}}}}}}}
                local L = NS2.QData.locate(lq)
                return NS2.QuestRows.rows(lq, L, false, 1432) end)()""")
        r = row(False)
        self.assertIn('Charged Rift Gem 0/6', r['text'])
        self.assertIsNone(r['background'])                                            # a stop of its own
        self.assertEqual(r['place']['map'], 1432)
        r = row(True)                                                                  # the gems had: the linen, on the way
        self.assertIn('Linen Cloth 0/10', r['text'])
        self.assertTrue(r['background']['item'])

    def test_a_turn_in_later_in_the_plan_stays_where_it_is(self):
        # JOURNEY-01a: only a turn-in before its work moves
        self.run_lua("""NS2.LevelPlan.backgroundSpot = function(q)
                if q == 90001 then return {map = 1439, x = 0.5, y = 0.5}, 'Crawlers' end end
            T_steps = {
                {k = 'pick:90001', kind = 'pick', q = 90001, map = 1439, x = 0.4, y = 0.4},
                {k = 'pick:90003', kind = 'pick', q = 90003, map = 1439, x = 0.4, y = 0.4},
                {k = 'pick:90002', kind = 'pick', q = 90002, map = 1429, x = 0.4, y = 0.4},
                {k = 'turn:90001', kind = 'turn', q = 90001, map = 1429, x = 0.4, y = 0.4}}
            NS2.LevelPlan.placeBackground(T_steps)""")
        self.assertEqual(self.ev("(function() local o = {} for _, s in ipairs(T_steps) do o[#o + 1] = s.k end "
                                 "return table.concat(o, ' ') end)()"), 'pick:90001 pick:90003 obj:90001 pick:90002 turn:90001')

    def test_its_row_waits_on_the_way_until_the_plan_reaches_it(self):
        # JOURNEY-01a: Q.planReached says when the background objective's step has come
        plan = ("{steps = {{k = 'pick:90001', kind = 'pick', q = 90001}, {k = 'obj:1138', kind = 'obj', q = 1138}, "
                "{k = 'turn:1138', kind = 'turn', q = 1138}}, crossed = {}}")
        self.assertFalse(self.ev(f"NS2.QuestRows.planReached({plan}, 1138, {{quests = {{}}}})"))
        self.assertTrue(self.ev(f"NS2.QuestRows.planReached({plan}, 1138, {{quests = {{{{id = 90001}}}}}})"))
        self.assertIsNone(self.ev(f"NS2.QuestRows.planReached({plan}, 777, {{quests = {{}}}})"))
        crossed = plan.replace('crossed = {}', "crossed = {['pick:90001'] = 'not here'}")
        self.assertTrue(self.ev(f"NS2.QuestRows.planReached({crossed}, 1138, {{quests = {{}}}})"))

    def test_each_level_is_logged_planned_against_real(self):
        # JOURNEY-01b (11-27: "once you've run a few levels I can compare its estimates with your real times")
        self.build()
        self.run_lua("local p = NS2.store:get('levelPlan', NS2.Game.charKey()); p.startedAt = NS2.Game.now() - 3000; "
                     "p.firstMins1 = 40; NS2.store:set('levelPlan', NS2.Game.charKey(), p)")      # JOURNEY-10: to the level's end
        self.run_lua("T_level = 7; M.fire('PLAYER_LEVEL_UP', 7); M.advance(10)")
        for _ in range(400):
            if not self.ev('NS2.LevelPlan.state.co') and self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).level") == 7:
                break
            self.run_lua('M.advance(0.05)')
        lines = self.ev('NS2.LevelPlan.logLines()')
        self.assertTrue(lines[1].startswith('Level 6: planned 40 min, took 50'), lines[1])
        texts = [l['text'] for l in self.ev('NS2.QuestsPage.planLines()').values()]
        self.assertIn('Last levels: planned against real', texts)                         # the Quests tab

    def test_a_quest_crossed_off_comes_back_once_it_is_in_his_log(self):
        # JOURNEY-02c (11-27: The Coastal Menace crossed off as not offered after a stuck window, then taken and done)
        self.run_lua("""NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 1000,
            planned = 1500, bgPlaced = true, steps = {
                {k = 'pick:90001', kind = 'pick', q = 90001, title = 'Coastal', map = 1436, x = 0.3, y = 0.86, npc = 99001},
                {k = 'obj:90001', kind = 'obj', q = 90001, title = 'Coastal', map = 1436, x = 0.29, y = 0.76},
                {k = 'turn:90001', kind = 'turn', q = 90001, title = 'Coastal', map = 1436, x = 0.3, y = 0.86, xp = 900},
                {k = 'pick:90002', kind = 'pick', q = 90002, title = 'Jitters', map = 1431, x = 0.18, y = 0.56, npc = 99002}},
            crossed = {['pick:90001'] = 'not offered', ['obj:90001'] = 'not offered', ['turn:90001'] = 'not offered'},
            picked = {}})""")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        self.run_lua("NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 90001, title = 'Coastal', complete = true, objs = {}}}})")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'turn:90001')          # done: its turn-in leads again
        self.assertIsNone(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).crossed['turn:90001']"))

    def test_a_turn_in_close_by_goes_before_the_plans_next_step(self):
        # JOURNEY-02b (11-27: "the turn in was about 50 steps behind me. yet its telling me to walk 1.6k yards back to
        # duskwood")
        self.run_lua("""T_out = {stops = {
                {key = 'jitters', n = 1, dist = 1666, place = {map = 1431}, steps = {{kind = 'quest-pickup', quest = 5}}},
                {key = 'grayson', n = 2, dist = 95, place = {map = 1436}, steps = {{kind = 'quest-turnin', quest = 104}}},
                {key = 'far-turn', n = 3, dist = 900, place = {map = 1436}, steps = {{kind = 'quest-turnin', quest = 132}}}}}
            NS2.Errands.veins(T_out, {questOrder = {['pick:5'] = 1, ['turn:132'] = 2}, levelPlan = {header = 'Level 23 to 24'}})""")
        order = self.ev("(function() local o = {} for _, st in ipairs(T_out.stops) do o[#o + 1] = st.key .. ':' .. st.vein end "
                        "return table.concat(o, ' ') end)()")
        self.assertEqual(order, 'grayson:main jitters:main far-turn:main')

    def test_leveling_mode_off_has_no_plan(self):
        self.build()
        self.run_lua("NS2.store:set('settings', NS2.Game.charKey(), {leveling = false})")
        self.assertIsNone(self.ev('NS2.LevelPlan.get()'))
        self.assertFalse(any(i['key'] == 'replan' for i in self.ev('NS2.Companion.menuItems()').values()))

    def test_while_his_replan_builds_the_button_says_so(self):
        # 11-27: "nothing happens when i hit it. would be nice to have the button text change to \"Replanning\" or
        # something with the waiting thing"
        self.build()
        self.run_lua("NS2.LevelPlan.state.co, NS2.LevelPlan.state.why = coroutine.create(function() end), 'replan'")
        self.assertEqual(self.ev('NS2.LevelPlan.busyText()'), 'Replanning...')
        text, state = self.ev("(function() local t, s = NS2.Act.label({kind = 'quest-obj', title = 'Kill'}); "
                              "return {t, s} end)()").values()
        self.assertEqual((text, state), ('Replanning...', 'grey'))
        self.run_lua("NS2.LevelPlan.state.co, NS2.LevelPlan.state.why = nil, nil")
        self.assertIsNone(self.ev('NS2.LevelPlan.busyText()'))
        # his press says so in chat, and the plan made says Replanned
        self.run_lua("M.printed = {}; NS2.LevelPlan.replan()")
        for _ in range(400):
            if not self.ev('NS2.LevelPlan.state.co'):
                break
            self.run_lua('M.advance(0.05)')
        said = self.ev("table.concat(M.printed, '|')")
        self.assertIn('Replanning from where you stand', said)
        self.assertIn('Replanned: level 6 to 8 plan', said)

    def test_the_menu_offers_replan(self):
        self.build()
        self.assertTrue(any(i['key'] == 'replan' for i in self.ev('NS2.Companion.menuItems()').values()))

    def test_the_main_vein_leads_the_to_do_and_the_rest_are_side_veins(self):
        # JOURNEY-01..03: the plan's pickup leads, everything else under "Side veins"
        self.build()
        self.run_lua("""M.settle(); NS2.Sched.errands()
            T_rows = NS2.errands.rows
            NS2.Companion.refresh()""")
        # GEAR-12's "Pick your spec" notice leads the list as before; past it the main vein
        first = self.ev("(function() for _, r in ipairs(NS2.errands.rows) do if not r.grey and r.kind ~= 'spec' then return r end end end)()")
        self.assertIsNotNone(first)
        self.assertEqual(first['vein'], 'main')
        self.assertTrue(str(first['kind']).startswith('quest'))
        self.assertIn('Level 6', self.ev('NS2.errands.header'))
        self.assertEqual(self.ev('NS2.Companion.headerText()'), self.ev('NS2.errands.header'))
        # every main row comes before the side-vein line, every side row after it
        kinds = self.ev("""(function() local o = {} for _, r in ipairs(NS2.errands.rows) do
            o[#o + 1] = (r.kind == 'section' and 'S') or (r.vein == 'main' and 'M') or (r.urgent and 'U') or 'x' end
            -- the plan's own pickups, never the route's (JOURNEY-01), and no "Quest in X" row (the plan goes there)
            return table.concat(o) end)()""")
        if 'S' in kinds:
            self.assertNotIn('M', kinds[kinds.index('S'):])
        self.assertEqual(self.ev("(function() local n = 0 for _, r in ipairs(NS2.plan.reminders) do "
                                 "if tostring(r.id):find('^quest%-pick:') or r.id == 'quest-next' or r.id == 'quest-new' then n = n + 1 end "
                                 "end return n end)()"), 0)
        self.assertGreater(self.ev("(function() local n = 0 for _, r in ipairs(NS2.plan.reminders) do "
                                   "if tostring(r.id):find('^plan%-pick:') then n = n + 1 end end return n end)()"), 0)

    def test_the_quests_tab_shows_the_whole_level(self):
        # JOURNEY-01: the Plan, its steps done, crossed off and to do
        LevelPlanTests.test_steps_done_and_crossed_off_never_reordered(self)
        text = self.ev('NS2.QuestsPage.text()')
        self.assertIn('[Level 6 to 7 plan: 5 steps]', text)
        self.assertIn('1. Pick up Gone Giver', text)
        self.assertIn('crossed off  not here', text)
        self.assertIn('4. Pick up Second  next', text)
        # JOURNEY-04: the budgets, as the planner held them
        self.assertIn('[Budgets]', text)
        self.assertIn('Training ', text)
        self.assertIn('Held gold is never spent on anything else.', text)

    def test_off_the_plan_for_ten_minutes_asks(self):
        # JOURNEY-02 (11-27: "the only thing that should maybe recalculate it is if idon't do that and go do a dungeon")
        self.run_lua("""NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 2800, planned = 3000,
            steps = {{k = 'pick:90002', kind = 'pick', q = 90002, title = 'Second', map = 1429, x = 0.45, y = 0.6, npc = 99002}},
            crossed = {}, picked = {}})""")
        self.run_lua("M.mapID = 1436; M.advance(0.1)")                                         # Westfall, away from it
        for _ in range(11):
            self.run_lua('NS2.LevelPlan.offTick(); local t = GetServerTime(); GetServerTime = function() return t + 60 end; '
                         'M.advance(0.1)')
        self.assertTrue(self.ev('NS2.Choice.shown()'))
        self.assertIn('new plan from here', self.ev("NS2.Choice.widgets.text:GetText()"))



@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class PitStopTests(JourneyCase):
    """JOURNEY-05 (11-27: "Pit stops happen out of plan and timing within the main quest vein ... keep us OUT questing")."""
    PLAN = """NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 2800, planned = 3000,
        steps = {{k = 'pick:90002', kind = 'pick', q = 90002, title = 'Second', map = 1429, x = 0.45, y = 0.6, npc = 99002}},
        crossed = {}, picked = {}})"""

    def readings(self, pairs):
        """The bags' free slots and the worst durability, one reading a minute."""
        lua = ', '.join('{free = %s, dur = %s}' % (f, d) for f, d in pairs)
        self.run_lua("T_reads = {" + lua + "}; T_i = 0; NS2.PitStop.read = function() return T_reads[math.min(T_i, #T_reads)] end")
        for _ in pairs:
            self.run_lua("T_i = T_i + 1; NS2.PitStop.sample(); local t = GetServerTime(); GetServerTime = function() return t + 60 end")

    FIELD = "M.px, M.py = 0.30, 0.80; M.advance(1)"                             # out of Goldshire: questing

    def test_the_runways_from_how_fast_they_run_down(self):
        self.run_lua(self.FIELD)
        self.readings([(32 - 2 * i, 1.0 - 0.02 * i) for i in range(11)])            # ten minutes out questing
        bags = self.ev('NS2.PitStop.runways().bags')
        self.assertAlmostEqual(bags, (12 - 1) / 2, places=3)                  # 2 slots a minute, down to 1 free
        self.assertAlmostEqual(self.ev('NS2.PitStop.runways().gear'), (0.80 - 0.25) / 0.02, places=2)
        # a sale (more room) starts the bags' rate again
        self.readings([(5, 0.9), (4, 0.9), (20, 0.9)])
        self.assertIsNone(self.ev('NS2.PitStop.runways().bags'))

    def test_a_rate_needs_ten_minutes_out_questing(self):
        # JOURNEY-05a (11-27: "bags: 20 free, about 13 min left" from a few minutes of samples)
        self.run_lua(self.FIELD)
        self.readings([(32 - 2 * i, 1.0) for i in range(5)])                     # four minutes: no rate yet
        self.assertIsNone(self.ev('NS2.PitStop.runways().bags'))
        self.run_lua("M.px, M.py = 0.42, 0.65; M.advance(1)")                       # Goldshire: the town's bag moves
        self.readings([(32 - 2 * i, 1.0) for i in range(11)])
        self.assertIsNone(self.ev('NS2.PitStop.runways().bags'))
        self.assertEqual(self.ev('#NS2.PitStop.samples'), 0)

    def test_supplies_at_half_make_a_pit_stop_at_the_place_that_serves_the_most(self):
        # JOURNEY-05b (11-27: "Pit stops for everything ... Lenna's ammo, the rogue's poisons, food, drink and spell
        # reagents"): ammo at half and the bags full: the ammo vendor, which buys the junk too, over the nearer general
        self.run_lua(self.PLAN + "; " + self.FIELD)
        self.run_lua("""NS2.PitStop.read = function()
                return {free = 2, dur = 1.0, sup = {ammo = {held = 200, count = 400}}, ['sup:ammo'] = 200} end
            NS2.Find.candidates = function(kind)
                local general = {name = 'Brother Danil', npc = 384, place = {map = 1429, x = 0.43, y = 0.65}}
                local ammo = {name = 'Rallic Finn', npc = 1323, place = {map = 1429, x = 0.40, y = 0.62}}
                if kind == 'ammo' then return {ammo} end
                if kind == 'anyvendor' then return {general, ammo} end
                return {}
            end
            M.printed = {}; NS2.PitStop.tick()""")
        ps = self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))")
        self.assertEqual(ps['name'], 'Rallic Finn')
        self.assertIn('ammo: 200 of 400', ps['why'])
        # bought back over half (and room in the bags): done
        self.run_lua("""NS2.PitStop.read = function()
                return {free = 20, dur = 1.0, sup = {ammo = {held = 400, count = 400}}, ['sup:ammo'] = 400} end
            M.printed = {}; NS2.PitStop.tick()""")
        self.assertIsNone(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))"))

    def test_the_supplies_are_read_from_the_plan(self):
        # JOURNEY-05b: what the plan holds of each supply it buys; a mage's conjured food (acquire false) is none
        self.run_lua("""local me = NS2.Game.charKey()
            NS2.plan = {wants = {
                {char = me, rule = 'FIGHT-16', acquire = true, count = 400, have = 150},
                {char = me, rule = 'FIGHT-07', acquire = false, count = 20, have = 3},
                {char = me, rule = 'FIGHT-36a', acquire = true, count = 20, have = 12},
                {char = me, rule = 'FIGHT-36a', acquire = true, count = 20, have = 20, topOff = true},
                {char = 'Other-R', rule = 'FIGHT-23', acquire = true, count = 20, have = 1}}}""")
        sup = self.ev('NS2.PitStop.supplies()')
        self.assertEqual((sup['ammo']['held'], sup['ammo']['count']), (150, 400))
        self.assertEqual((sup['reagent']['held'], sup['reagent']['count']), (12, 20))
        self.assertIsNone(sup['food'])
        self.assertIsNone(sup['poison'])

    def test_a_standing_pit_stop_is_weighed_again(self):
        # JOURNEY-05a (11-27: made for Stormwind's step of his level 20 plan, it still sent him 3,989 yd there from
        # Redridge; his gear at 90% kept a pit stop for the bags from ever being done)
        self.run_lua(self.PLAN + "; " + self.FIELD)
        self.run_lua("""NS2.store:set('pitStop', NS2.Game.charKey(), {at = 1, place = {map = 1453, x = 0.77, y = 0.53},
            name = 'Kendor Kabonka', npc = 340, kind = 'anyvendor', needs = {{key = 'bags', why = 'bags: 20 free'}}})""")
        self.readings([(20, 0.9)])
        self.run_lua("M.printed = {}; NS2.PitStop.tick()")
        self.assertIsNone(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))"))   # room in the bags: done
        self.assertIn('Pit stop done', self.ev("table.concat(M.printed, '|')"))
        # still due (2 free), far from his plan's step: another place on the way takes it
        self.run_lua("""NS2.store:set('pitStop', NS2.Game.charKey(), {at = 1, place = {map = 1453, x = 0.77, y = 0.53},
            name = 'Kendor Kabonka', npc = 340, kind = 'anyvendor', needs = {{key = 'bags', why = 'bags: 2 free'}}})""")
        self.readings([(2, 0.9)])
        self.run_lua("""NS2.Find.candidates = function() return {
                {name = 'Kendor Kabonka', npc = 340, place = {map = 1453, x = 0.77, y = 0.53}},
                {name = 'Brother Danil', npc = 384, place = {map = 1429, x = 0.43, y = 0.65}}} end
            M.printed = {}; NS2.PitStop.tick()""")
        self.assertEqual(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey())).name"), 'Brother Danil')
        self.assertIn('Pit stop moved', self.ev("table.concat(M.printed, '|')"))

    def test_a_pit_stop_when_the_bags_run_out_then_the_plan_again(self):
        self.run_lua(self.PLAN)
        self.readings([(6, 1.0), (4, 1.0), (2, 1.0)])                          # 2 free: due at once
        self.run_lua("M.printed = {}; NS2.PitStop.tick()")
        ps = self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))")
        self.assertIsNotNone(ps)
        self.assertEqual(ps['kind'], 'anyvendor')
        self.assertIn('bags: 2 free', ps['why'])
        self.assertIn('Pit stop:', self.ev("table.concat(M.printed, '|')"))
        # its row leads ahead of the plan
        self.run_lua("M.settle(); NS2.Sched.errands()")
        first = self.ev("(function() for _, r in ipairs(NS2.errands.rows) do if not r.grey and r.kind ~= 'spec' then return r end end end)()")
        self.assertEqual(first['kind'], 'pit-stop')
        self.assertTrue(self.ev("NS2.errands.header:find('^Pit stop:') ~= nil"))
        # room again: done, the plan leads
        self.readings([(12, 1.0)])
        self.run_lua("M.printed = {}; NS2.PitStop.tick()")
        self.assertIsNone(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))"))
        self.assertIn('back to your plan', self.ev("table.concat(M.printed, '|')"))

    def test_worn_gear_goes_to_a_repairer(self):
        self.run_lua(self.PLAN)
        self.readings([(20, 0.6), (20, 0.45), (20, 0.29)])
        self.run_lua("NS2.PitStop.tick()")
        self.assertEqual(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey())).kind"), 'repair')

    def test_no_pit_stop_without_a_plan_or_far_from_due(self):
        self.run_lua("NS2.store:set('settings', NS2.Game.charKey(), {leveling = false})")      # no plan: the old way
        self.readings([(6, 1.0), (4, 1.0), (2, 1.0)])
        self.run_lua("NS2.PitStop.tick()")
        self.assertIsNone(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))"))   # no plan: the old way
        self.run_lua("NS2.store:set('settings', NS2.Game.charKey(), {leveling = true})")
        self.run_lua(self.PLAN)
        self.readings([(30, 1.0), (30, 1.0), (29, 1.0)])
        self.run_lua("NS2.PitStop.tick()")
        self.assertIsNone(self.ev("(NS2.store:get('pitStop', NS2.Game.charKey()))"))   # an hour of room left


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class CraftModeTests(JourneyCase):
    """JOURNEY-06, JOURNEY-07 (11-27: "we can activate like 'Crafting Mode' on the companion ... when you log into that
    other character that companion says nothing for itsself its just helping"; "2. should say done log into to another
    character")."""
    STOPS = """T_out = {stops = {
        {key = 'a', kind = 'here', steps = {{kind = 'quest-obj', quest = 7, rule = 'QUEST-06b'}}},
        {key = 'b', kind = 'craft', steps = {{kind = 'craft', rule = 'PROF-01', forChar = 'Crafter-R'}}},
        {key = 'c', kind = 'house', steps = {{kind = 'house-buy', rule = 'GEAR-22'}, {kind = 'house-buy', rule = 'PROF-69'}}},
        {key = 'd', kind = 'mailbox', steps = {{kind = 'mail-send', to = 'Crafter-R', stack = 'S5', rule = 'MAIL-07'}}},
        {key = 'e', kind = 'bank', steps = {{kind = 'bank-take', stack = 'S5', why = 'for: mail-send'}, {kind = 'bank-take', stack = 'S9'}}},
        {key = 'f', kind = 'vendor', steps = {{kind = 'vendor-sell', rule = 'SELL-05'}}}}, nextCity = 3}"""

    def kinds(self):
        return self.ev("(function() local o = {} for _, st in ipairs(T_out.stops) do local k = {} for _, s in ipairs(st.steps) do "
                       "k[#k + 1] = s.kind end o[#o + 1] = st.key .. '=' .. table.concat(k, '+') end return table.concat(o, ' ') end)()")

    def test_the_crafters_list_is_its_craft_only(self):
        self.run_lua(self.STOPS + "; NS2.Errands.craftFilter(T_out, {craftMode = {crafter = 'Crafter-R', me = 'Crafter-R'}})")
        self.assertEqual(self.kinds(), 'b=craft c=house-buy d=mail-send e=bank-take+bank-take f=vendor-sell')
        self.assertEqual(self.ev('T_out.planHeader'), 'Crafting Mode')

    def test_a_helper_lists_only_its_jobs_for_the_crafter(self):
        self.run_lua(self.STOPS + "; NS2.Errands.craftFilter(T_out, {craftMode = {crafter = 'Crafter-R', me = 'Helper-R', "
                     "helper = true, crafterName = 'Crafter'}})")
        self.assertEqual(self.kinds(), 'b=craft d=mail-send e=bank-take')
        self.assertIn('Helping Crafter', self.ev('T_out.planHeader'))
        self.assertIn('3 jobs', self.ev('T_out.planHeader'))
        self.assertEqual(self.ev('T_out.nextCity'), 0)

    def test_with_nothing_left_it_says_whom_to_log_into(self):
        self.run_lua("""T_out = {stops = {{key = 'f', kind = 'vendor', steps = {{kind = 'vendor-sell', rule = 'SELL-05'}}}}}
            NS2.Errands.craftFilter(T_out, {craftMode = {crafter = 'Crafter-R', me = 'Helper-R', helper = true,
                crafterName = 'Crafter', next = 'Tidwell (2 jobs)'}})""")
        self.assertEqual(self.ev('T_out.stops[1].steps[1].text'), 'Done: log into another character (Tidwell (2 jobs))')

    def test_crafting_mode_on_and_off_and_one_at_a_time(self):
        self.build()
        self.assertIsNotNone(self.ev('NS2.LevelPlan.get()'))
        items = self.ev('NS2.Companion.menuItems()')
        self.assertTrue(any(i['key'] == 'craftmode' and 'start' in i['text'] for i in items.values()))
        self.run_lua("NS2.CraftMode.start()")
        self.assertEqual(self.ev('NS2.CraftMode.crafter()'), self.ev('NS2.Game.charKey()'))
        self.assertIsNone(self.ev('NS2.LevelPlan.get()'))                                   # no level plan meanwhile
        self.run_lua("NS2.CraftMode.start('Other-R')")                                      # one at a time: moved
        self.assertEqual(self.ev('NS2.CraftMode.crafter()'), 'Other-R')
        self.assertTrue(self.ev('NS2.CraftMode.opts(NS2.plan).helper'))
        self.run_lua("NS2.CraftMode.stop()")
        self.assertIsNone(self.ev('NS2.CraftMode.crafter()'))
        self.assertIsNotNone(self.ev('NS2.LevelPlan.get()'))

    def test_crafting_mode_ends_by_itself_at_150(self):
        # JOURNEY-06a (11-27: "go ahead with whatever is left to build", to "Crafting Mode stops itself at 150")
        self.run_lua("""NS2.store:set('identity', 'Other-R', {name = 'Other', level = 26, class = 'MAGE'})
            NS2.store:set('settings', 'account', {craftMode = {char = 'Other-R', at = 1}, levelers = {Engineering = 'Other-R'}})
            NS2.store:set('skills', 'Other-R', {Engineering = {rank = 120, max = 150}})""")
        self.assertFalse(self.ev('NS2.CraftMode.doneCheck()'))                              # 120: it goes on
        self.assertEqual(self.ev('NS2.CraftMode.crafter()'), 'Other-R')
        self.run_lua("NS2.store:set('skills', 'Other-R', {Engineering = {rank = 150, max = 225}}); M.printed = {}")
        self.assertTrue(self.ev('NS2.CraftMode.doneCheck()'))
        self.assertIsNone(self.ev('NS2.CraftMode.crafter()'))
        self.assertIn('Crafting Mode done: Other reached 150 in Engineering', self.ev("table.concat(M.printed, '|')"))
        # no skill read yet: never ended on a guess
        self.run_lua("""NS2.store:set('settings', 'account', {craftMode = {char = 'Other-R', at = 1}, levelers = {Engineering = 'Other-R'}})
            NS2.store:set('skills', 'Other-R', {})""")
        self.assertFalse(self.ev('NS2.CraftMode.doneCheck()'))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class PartyDungeonTests(JourneyCase):
    """JOURNEY-08 (11-27: "when we join party mode, waiting dungeons should take the priority")."""
    def test_together_the_waiting_dungeon_is_picked_once(self):
        self.run_lua("""NS2.Together.active = function() return true end
            NS2.Together.state = function() return {name = 'Lenna'} end
            T_went = {}
            NS2.DungeonRun.current = function() return nil end
            NS2.DungeonRun.go = function(name) T_went[#T_went + 1] = name end
            local r = NS2.store:get('questRoute', NS2.Game.charKey()) or {}
            r = NS2.U.copy(r); r.waiting = {{name = 'The Deadmines', carried = 2, missing = 1, best = 20},
                {name = 'Wailing Caverns', carried = 1, missing = 0, best = 18}, {name = 'Far Above', carried = 1, best = 40}}
            NS2.store:set('questRoute', NS2.Game.charKey(), r)
            T_level = 18
            M.printed = {}""")
        self.assertEqual(self.ev('NS2.PartyDungeon.pick()'), 'Wailing Caverns')       # the lowest within reach
        self.assertIn('Together with Lenna: Wailing Caverns waits for you both', self.ev("table.concat(M.printed, '|')"))
        self.assertEqual(self.ev('NS2.PartyDungeon.pick()'), 'The Deadmines')          # never the same one again
        self.assertIsNone(self.ev('NS2.PartyDungeon.pick()'))                           # Far Above: over his reach
        self.run_lua("NS2.Together.active = function() return false end")
        self.assertIsNone(self.ev('NS2.PartyDungeon.pick()'))                           # alone: nothing

if __name__ == '__main__':
    unittest.main()
