"""The gathering run planner (11-20: "1. run planner"): FARM-31's questions, FARM-32's runs, FARM-34's "while you're
there", FARM-35's mid-run row and FARM-36's laps (Rules/RunPlan.lua, pure)."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

# Two zones in reach of a level 20 Alliance character with Herbalism 60 and Mining 30: Westfall (its herbs and ore
# around one corner) and Loch Modan (Briarthorn, needing 70, out of his herbs' reach), spots in map percent; a zone a
# map is 1000 x 1000 yards here.
WORLD = """
NS.GuideData = {zones = {{'Westfall', 1436}, {'Loch Modan', 1432}, {'Durotar', 1411}}}
T.s:addRef('guide.nodes', {
    zones = {['Westfall'] = {10, 20, 'EK'}, ['Loch Modan'] = {12, 20, 'EK', 'A'}, ['Durotar'] = {1, 10, 'K', 'H'}},
    nodes = {
        ['Westfall'] = {{'herb', 'Mageroyal', 50, 50, 10, 50, 50, {785, 100}},
                        {'mine', 'Copper Vein', 1, 1, 10, 50, 50, {2770, 100, 774, 5}}},
        ['Loch Modan'] = {{'herb', 'Briarthorn', 70, 70, 10, 50, 50, {2450, 100}},
                          {'herb', 'Silverleaf', 1, 1, 10, 50, 50, {765, 100}}},
        ['Durotar'] = {{'herb', 'Peacebloom', 1, 1, 10, 50, 50, {2447, 100}}},
    },
    lockpicking = {{1, 100, false, 'Westfall chests', {{'the Jangolode Mine', 'Westfall', 1436, 44, 20, 15}}}},
}, 'nodes')
NS.FarmLoops = {nodes = {
    ['Mageroyal|Westfall'] = {40, 40, 42, 41, 44, 40, 41, 44, 43, 45},
    ['Copper Vein|Westfall'] = {45, 42, 46, 44, 70, 70},
    ['Briarthorn|Loch Modan'] = {50, 50, 52, 51, 54, 52},
    ['Silverleaf|Loch Modan'] = {20, 20, 22, 21, 24, 22, 21, 25},
    ['Peacebloom|Durotar'] = {50, 50, 51, 51},
}}
T.s:set('identity', 'A-R', {name = 'A', level = 20, faction = 'Alliance', money = 0})
T.s:set('skills', 'A-R', {Herbalism = {rank = 60, max = 75}, Mining = {rank = 30, max = 75}})
T.s:set('iteminfo', '785', {name = 'Mageroyal', quality = 1, stack = 20, sell = 5})
T.s:set('iteminfo', '2770', {name = 'Copper Ore', quality = 1, stack = 20, sell = 5})
T.s:set('iteminfo', '765', {name = 'Silverleaf', quality = 1, stack = 20, sell = 5})
T.s:addRef('prices', {['785'] = {low7 = 400, v = 1000, qty = 10}, ['2770'] = {low7 = 100, v = 1000, qty = 10},
    ['765'] = {low7 = 50, v = 1000, qty = 10}})
function T.locate(p) return {wx = p.x * 1000, wy = p.y * 1000, map = p.map, x = p.x, y = p.y} end
function T.ctx() return NS.Rules.context(T.s:view(), 'A-R', 'A-R', {id = 'T'}, {holdingsOf = function() return {} end}) end
function T.runs(o)
    o = o or {}
    o.locate = T.locate
    return NS.RunPlan.runs(T.ctx(), o)
end
function T.zones(list)
    local out = {}
    for _, r in ipairs(list) do out[#out + 1] = r.zone end
    return table.concat(out, ',')
end
"""


class RunPlanTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(WORLD)

    def test_the_gathering_colours(self):
        # FARM-32: orange to 25 over the node's skill, yellow to 50, green to 100, grey after
        cols = [self.ev(f'NS.RunPlan.colour({r}, 50)') for r in (49, 50, 74, 75, 99, 100, 149, 150)]
        self.assertEqual(cols, [None, 'orange', 'orange', 'yellow', 'yellow', 'green', 'green', 'grey'])
        self.assertEqual(self.ev('NS.RunPlan.chance(T.ctx(), "Herbalism", 60, 50)'), 1)
        self.assertAlmostEqual(self.ev('NS.RunPlan.chance(T.ctx(), "Herbalism", 100, 50)'), 50 / 75)

    def test_the_questions_ask_herbs_or_ore_only_of_one_with_both(self):
        self.assertIsNotNone(self.ev('NS.RunPlan.questions(T.ctx(), {}).kinds'))
        self.run_lua("T.s:set('skills', 'A-R', {Herbalism = {rank = 60, max = 75}})")
        self.assertIsNone(self.ev('NS.RunPlan.questions(T.ctx(), {}).kinds'))

    def test_runs_go_where_his_skills_gather_and_never_the_other_sides_land(self):
        # Briarthorn (70) is beyond his 60; Durotar is the Horde's
        self.run_lua('T.r = T.runs({goal = "mix"})')
        zones = self.ev('T.zones(T.r)')
        self.assertIn('Westfall', zones)
        self.assertNotIn('Durotar', zones)
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.r) do if r.zone == 'Loch Modan' then "
                                 "return table.concat(r.nodes, ',') end end end)()"), 'Silverleaf')

    def test_herbs_only_leaves_the_ore_out(self):
        self.run_lua('T.r = T.runs({goal = "gold", kinds = "herb"})')
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.r) do if r.zone == 'Westfall' then "
                                 "return table.concat(r.nodes, ',') end end end)()"), 'Mageroyal')

    def test_the_plans_items_lead_a_plan_run(self):
        # FARM-31 (1): his plans need Silverleaf: Loch Modan first
        self.run_lua('T.r = T.runs({goal = "needs", needs = {{item = "765", count = 10}}})')
        self.assertEqual(self.ev('T.r[1].zone'), 'Loch Modan')
        self.assertEqual(self.ev('T.r[1].plan[1].item'), '765')
        self.assertEqual(self.ev('T.r[1].plan[1].need'), 10)

    def test_a_skill_run_counts_points_and_stops_at_the_cap(self):
        self.run_lua('T.r = T.runs({goal = "skill", kinds = "mine", minutes = 60})')
        self.assertEqual(self.ev('T.r[1].zone'), 'Westfall')
        self.assertEqual(self.ev("T.r[1].skillTo.Mining.from"), 30)
        self.assertGreater(self.ev("T.r[1].skillTo.Mining.to"), 30)
        self.assertLessEqual(self.ev("T.r[1].skillTo.Mining.to"), 75)

    def test_the_trip_is_part_of_the_time(self):
        self.run_lua("""NS.Farm.trip = function() return 20 end
            T.r = T.runs({goal = "gold", minutes = 15})""")
        self.assertEqual(self.ev('T.r[1].runMinutes'), 0)                      # 20 minutes away: nothing left of 15
        self.assertEqual(self.ev('T.r[1].gold'), 0)

    def test_his_laps_replace_the_guess(self):
        # FARM-36: two laps of his own on the Westfall run
        self.run_lua('T.a = T.runs({goal = "gold", kinds = "herb"})[1]')
        guess = self.ev('T.a.nodesExpected')
        self.assertFalse(self.ev('T.a.measured'))
        self.run_lua("""T.c = {[NS.RunPlan.runKey('Westfall', 'herb')] = {laps = {{nodes = 5, spots = 5}, {nodes = 5, spots = 5}}}}
            T.b = T.runs({goal = "gold", kinds = "herb", circuits = T.c})[1]""")
        self.assertTrue(self.ev('T.b.measured'))
        self.assertAlmostEqual(self.ev('T.b.nodesExpected'), guess / 0.25)     # every spot gave: 4x the 25% guess

    def test_while_youre_there(self):
        # FARM-34: his quests in the zone, the plans' drops near the circuit, chests with Lockpicking
        self.run_lua("""
            T.s:set('quests', 'A-R', {quests = {{title = 'The Killing Fields', zone = 'Westfall', items = {}},
                {title = 'Elsewhere', zone = 'Elwynn Forest', items = {}}}})
            NS.Farm.override = {zones = {[40] = {'Westfall', 1436, 10, 20}}, sources = {[2589] = {{'m', 'Defias Thug', 10, 11, 40, 50, 50, 30}}}}
            T.run = T.runs({goal = "gold", kinds = "herb"})[1]
            T.w = NS.RunPlan.whileThere(T.ctx(), T.run, {needs = {{item = '2589', count = 5}}, locate = T.locate})
            T.text = function() local o = {} for _, e in ipairs(T.w) do o[#o + 1] = e.text end return table.concat(o, ' | ') end
        """)
        t = self.ev('T.text()')
        self.assertIn('Quest: The Killing Fields', t)
        self.assertNotIn('Elsewhere', t)
        self.assertIn('Kill Defias Thug (10-11)', t)
        self.assertNotIn('Chests', t)
        self.run_lua("T.s:set('skills', 'A-R', {Herbalism = {rank = 60, max = 75}, Lockpicking = {rank = 20, max = 300}})"
                     "; T.w = NS.RunPlan.whileThere(T.ctx(), T.run, {locate = T.locate})")
        self.assertIn('Chests: the Jangolode Mine', self.ev('T.text()'))

    def test_a_run_notice_is_a_row_to_plan_the_next(self):
        # FARM-35: the game's notice becomes a row; it never switches by itself
        self.run_lua("T.s:set('runNotice', 'A-R', {reason = 'time', text = 'your 30 minutes are up'}); T.plan('A-R')")
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.p.reminders) do if r.rule == 'FARM-35' then "
                                 "return r.text .. '|' .. r.kind end end end)()"), 'Plan the next run: your 30 minutes are up|runplan')

    def test_kept_runs_newest_first(self):
        self.run_lua("T.k = NS.RunPlan.kept({['Westfall (herbs)'] = {run = {zone = 'Westfall'}, perHour = 5000, at = 10},"
                     " ['Loch Modan (ore)'] = {run = {zone = 'Loch Modan'}, at = 20}})")
        self.assertEqual(self.ev('T.k[1].name'), 'Loch Modan (ore)')
        self.assertEqual(self.ev('T.k[2].perHour'), 5000)


if __name__ == '__main__':
    unittest.main()
