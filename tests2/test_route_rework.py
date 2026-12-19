"""The quest route rework (RULES.md JOURNEY-10..15; 11-27: "questing needs reworked ... we have to be able to do this
better"): two levels a plan, quests ahead, zone by zone, flights and teleports with their gold, the whole route
rearranged, and the row options. With the real quest data (Data/QuestieData.lua)."""
import unittest

from test_journey import JourneyCase, LuaRuntime

# A small flight network in the mock's world (its C_Map gives x * 10000, y * 10000 on continent 0).
TAXI = """NS2.TaxiData = {
    nodes = {[1] = {0, 1000, 1000, 'West Point, Here', 'A'}, [2] = {0, 9000, 9000, 'East Point, There', 'A'},
             [3] = {0, 5000, 5000, 'Mid Point, Between', 'A'}, [4] = {0, 9100, 9100, 'Horde Point, There', 'H'}},
    paths = {{1, 3, 50}, {3, 2, 50}, {1, 4, 10}, {3, 1, 50}, {2, 3, 50}},
    teleports = {[3561] = {0, 8900, 8900, 17031, 10}}}
NS2.store:set('flights', NS2.Game.charKey(), {known = {['West Point, Here'] = true, ['East Point, There'] = true,
    ['Mid Point, Between'] = true, ['Horde Point, There'] = true}, v = 2})
NS2.Travel.fresh()"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TwoLevelPlanTests(JourneyCase):
    def test_a_plan_covers_his_next_level_and_the_one_after(self):
        # JOURNEY-10 ("i'm noticing i'm doing a lot of running back to quest givers i was just at a level ago"; "8. yes")
        p = self.build()
        self.assertEqual(p['levels'], 2)
        self.assertEqual(p['need1'], 2800)
        self.assertEqual(p['need'], 5600)                                  # his bar now stands for the level after
        self.assertGreaterEqual(p['planned'], 5600)
        self.assertLessEqual(p['mins1'], p['mins'])
        self.assertIn('Level 6 to 8 · step 1 of', self.ev('NS2.LevelPlan.info().header'))

    def test_the_bar_of_the_level_after_is_the_one_measured(self):
        self.run_lua("NS2.Pace.levelXp = function(l) if l == 7 then return 4500 end end")
        self.assertEqual(self.ev('NS2.LevelPlan.needAll(6)'), 2800 + 4500)
        self.assertEqual(self.ev('NS2.LevelPlan.nextBar(59)'), 0)          # none past the top level

    def test_quests_over_his_level_do_their_work_after_the_plan_reaches_it(self):
        # JOURNEY-11 ("pick quests up that are like 1 to 2 levels ahead of us"; "7. 2"): QUEST-06j kept
        self.build()
        bad = self.ev("""(function()
            local p = NS2.store:get('levelPlan', NS2.Game.charKey())
            local cum, split = 0, nil
            for i, s in ipairs(p.steps) do
                if s.kind == 'turn' then cum = cum + (s.xp or 0); if not split and cum >= p.need1 then split = i end end
            end
            local over = 0
            for i, s in ipairs(p.steps) do
                local q = NS2.QData.quest(s.q)
                if q and (q.l or 6) > 6 then over = over + 1 end
                if s.kind == 'obj' and q and (q.l or 6) > 6 and split and i <= split then return 'early ' .. s.k end
                if s.ahead and (s.kind ~= 'pick' or (q and q.l ~= 8)) then return 'ahead ' .. s.k end
            end
            if over == 0 then return 'none over his level' end
            return nil end)()""")
        self.assertIsNone(bad)

    def test_a_quest_two_levels_up_is_a_pickup_at_a_giver_the_plan_stands_at(self):
        # JOURNEY-11: picked up while he is at that giver, its work the next plan's
        self.run_lua("""T_steps = {
                {k = 'pick:1', kind = 'pick', q = 1, title = 'Here', map = 1429, x = 0.40, y = 0.60},
                {k = 'turn:1', kind = 'turn', q = 1, title = 'Here', map = 1429, x = 0.40, y = 0.60, xp = 100},
                {k = 'pick:2', kind = 'pick', q = 2, title = 'There', map = 1429, x = 0.60, y = 0.60}}
            T_ahead = {
                {q = 10, title = 'Same Giver', lvl = 8, place = {map = 1429, x = 0.4002, y = 0.6002}, giver = 'A', rate = 5},
                {q = 11, title = 'Far Giver', lvl = 8, place = {map = 1429, x = 0.90, y = 0.10}, giver = 'B', rate = 9}}
            T_n = NS2.LevelPlan.aheadPicks(T_steps, T_ahead, 25, 0)""")
        self.assertEqual(self.ev('T_n'), 1)
        self.assertEqual(self.ev("T_steps[2].k"), 'pick:10')
        self.assertEqual(self.ev("T_steps[2].ahead"), 8)
        # a full log keeps no room for it
        self.run_lua("T_steps = {{k = 'pick:1', kind = 'pick', q = 1, map = 1429, x = 0.40, y = 0.60}}; "
                     "T_n = NS2.LevelPlan.aheadPicks(T_steps, {{q = 10, lvl = 8, place = {map = 1429, x = 0.4, y = 0.6}}}, 25, 24)")
        self.assertEqual(self.ev('T_n'), 0)

    def test_an_objective_over_his_level_waits_never_the_plans_next(self):
        # QUEST-06j kept: reached before he is its level, the plan's next is the step after it
        self.run_lua("""NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 1000,
            planned = 1500, bgPlaced = true, levels = 2, steps = {
                {k = 'obj:90001', kind = 'obj', q = 90001, title = 'Up', map = 1429, x = 0.4, y = 0.6, lv = 7},
                {k = 'pick:90002', kind = 'pick', q = 90002, title = 'Next', map = 1429, x = 0.45, y = 0.6}},
            crossed = {}, picked = {}})
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 90001, title = 'Up', level = 7, objs = {}}}})""")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        self.assertEqual(self.ev("NS2.LevelPlan.status().steps[1].why"), 'level 7')
        self.run_lua('T_level = 7')                                                   # his level now: it is to do
        self.assertEqual(self.ev("""(function() local p = NS2.store:get('levelPlan', NS2.Game.charKey())
            return NS2.LevelPlan.stepState(p, p.steps[1], {[90001] = {id = 90001, level = 7, objs = {}}}, {}) end)()"""), 'todo')

    def test_the_steps_gate_moves_an_early_objective_after_the_level(self):
        self.run_lua("""T_steps = {
                {k = 'pick:1', kind = 'pick', q = 1}, {k = 'obj:1', kind = 'obj', q = 1, lv = 7},
                {k = 'turn:2', kind = 'turn', q = 2, xp = 3000}, {k = 'turn:1', kind = 'turn', q = 1, xp = 500}}
            NS2.LevelPlan.gateSteps(T_steps, 2800)""")
        self.assertEqual(self.ev("(function() local o = {} for _, s in ipairs(T_steps) do o[#o + 1] = s.k end "
                                 "return table.concat(o, ' ') end)()"), 'pick:1 turn:2 obj:1 turn:1')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ZoneTests(JourneyCase):
    def pick(self, evals):
        return self.ev(f"(function() local e = NS2.LevelPlan.zonePick({evals}, {{[1]=true}}, 1); return e and e.c.q end)()")

    def test_another_zone_comes_in_only_when_it_pays_a_quarter_more(self):
        # JOURNEY-12 ("you have me traveling most of the level across like 3 different zones"; "9. yes")
        here = "{c = {q = 1, zone = 1, xp = 100, mins = 1}, add = 60, rate = 100}"
        # the other zone: its first quest's trip makes it 50 a minute, its next ones 200 a minute on their own
        def away(next_xp):
            return (f"{{c = {{q = 2, zone = 2, xp = 100, mins = 1}}, add = 120, rate = 50}}, "
                    f"{{c = {{q = 3, zone = 2, xp = {next_xp}, mins = 1}}, add = 600, rate = 10}}")
        self.assertEqual(self.pick(f"{{{here}, {away(150)}}}"), 1)          # (100 + 150) / 3 min = 83: stays
        self.assertEqual(self.pick(f"{{{here}, {away(260)}}}"), 1)          # 120 a minute: under 125% of 100
        self.assertEqual(self.pick(f"{{{here}, {away(400)}}}"), 2)          # 167: leaves, its best quest first
        self.assertEqual(self.pick(f"{{{away(400)}}}"), 2)                  # nothing left here

    def test_a_hub_is_stood_at_once(self):
        # JOURNEY-12: a pickup to the first stay at its giver, a turn-in to the first stay after its objectives
        self.run_lua("""local T = NS2.QuestTour
            T_tour = T.new({map = 1429, x = 0.1, y = 0.1})
            local A, B = {map = 1429, x = 0.5, y = 0.5}, {map = 1429, x = 0.9, y = 0.9}
            local function nd(q, kind, p) return {pt = T.point(p), q = q, kind = kind} end
            for _, n in ipairs({nd(1, 'pick', A), nd(1, 'obj', B), nd(2, 'pick', B), nd(2, 'obj', B), nd(1, 'turn', A),
                    nd(3, 'pick', A), nd(2, 'turn', A)}) do T_tour.nodes[#T_tour.nodes + 1] = n end
            T_moved = NS2.LevelPlan.hubMerge(T_tour)""")
        order = self.ev("(function() local o = {} for i = 2, #T_tour.nodes do local n = T_tour.nodes[i] "
                        "o[#o + 1] = n.kind .. n.q end return table.concat(o, ' ') end)()")
        self.assertEqual(order, 'pick1 pick3 obj1 pick2 obj2 turn1 turn2')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TravelTests(JourneyCase):
    def setUp(self):
        super().setUp()
        self.run_lua(TAXI)

    def leg(self, a, b):
        return self.ev(f"(function() local T = NS2.QuestTour; return T.legSecs(T.point({a}), T.point({b})) end)()")

    def test_a_flight_between_his_flight_points_beats_the_walk(self):
        # JOURNEY-13 ("lots of gold wasted on flights and stuff"; "11. yes, and teleportation cost")
        walk = 8000 * 2 ** 0.5 / 7
        secs = self.leg('{map = 1429, x = 0.1, y = 0.1}', '{map = 1429, x = 0.9, y = 0.9}')
        self.assertAlmostEqual(secs, 20 + 100 + 20, delta=1)                # no farming rate: the gold counts nothing
        self.assertLess(secs, walk)
        # the other side's flight point is never his
        self.assertIsNone(self.ev("NS2.Travel.net().byName['Horde Point, There']"))

    def test_the_flights_gold_counts_at_his_farming_rate(self):
        self.run_lua("NS2.store:set('pantry', NS2.Game.charKey(), {goldHour = 36000}); "
                     "NS2.Travel.notePrices('West Point, Here', {['East Point, There'] = 500}); NS2.Travel.fresh()")
        self.assertEqual(self.ev("NS2.store:get('flightCosts', 'account')['West Point, Here>East Point, There']"), 500)
        secs = self.leg('{map = 1429, x = 0.1, y = 0.1}', '{map = 1429, x = 0.9, y = 0.9}')
        self.assertAlmostEqual(secs, 140 + 50, delta=1)                     # 500 copper at 10 copper a second
        # one not priced yet: at the copper a second of those priced (500 / 100 s), from the middle point
        self.assertEqual(self.ev("(function() local n = NS2.Travel.net() return NS2.Travel.price(n, n.byName['Mid Point, Between'], "
                                 "n.byName['East Point, There']) end)()"), 250)

    def test_a_teleport_counts_only_when_it_saves_the_minimum(self):
        # JOURNEY-13 with JOURNEY-09's teleport minimum: a mage's Teleport, its rune's price as time
        self.run_lua("IsPlayerSpell = function(id) return id == 3561 end; NS2.store:set('flights', NS2.Game.charKey(), "
                     "{known = {}, v = 2}); NS2.Travel.fresh()")
        walk = 8000 * 2 ** 0.5 / 7
        secs = self.leg('{map = 1429, x = 0.1, y = 0.1}', '{map = 1429, x = 0.9, y = 0.9}')
        self.assertLess(secs, walk - 600)                                    # cast and the walk from where it lands
        self.run_lua("NS2.SettingsPage.teleportMin = function() return 60 end; NS2.Travel.fresh()")
        secs = self.leg('{map = 1429, x = 0.1, y = 0.1}', '{map = 1429, x = 0.9, y = 0.9}')
        self.assertAlmostEqual(secs, walk, delta=1)                          # saves under an hour: walked

    def test_the_flight_map_records_its_prices(self):
        self.run_lua("""NumTaxiNodes = function() return 2 end
            TaxiNodeName = function(i) return ({'West Point, Here', 'East Point, There'})[i] end
            TaxiNodeGetType = function(i) return ({'CURRENT', 'REACHABLE'})[i] end
            TaxiNodeCost = function(i) return ({0, 730})[i] end
            NS2.Readers.npc = function() return nil end
            NS2.Find.readTaxi()""")
        self.assertEqual(self.ev("NS2.store:get('flightCosts', 'account')['West Point, Here>East Point, There']"), 730)
        self.assertEqual(self.ev("NS2.Travel.debug().priced"), 1)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class FlightStepTests(JourneyCase):
    """JOURNEY-16 ("if there is a flight path nearby we don't know that we go and get it?"; "2. yes. 3. yes.")."""
    EAST = ("{{name = 'East Point, There', npc = 990001, who = 'Flyer East', place = {map = 1429, x = 0.9, y = 0.9}, "
            "pt = NS2.QuestTour.point({map = 1429, x = 0.9, y = 0.9})}}")

    def setUp(self):
        super().setUp()
        self.run_lua(TAXI)
        self.run_lua("NS2.store:set('flights', NS2.Game.charKey(), {known = {['West Point, Here'] = true, "
                     "['Mid Point, Between'] = true}, v = 2}); NS2.Travel.fresh()")

    def keys(self, var='T_steps'):
        return self.ev(f"(function() local o = {{}} for _, s in ipairs({var}) do o[#o + 1] = s.k end "
                       "return table.concat(o, ' ') end)()")

    def test_his_sides_flight_masters_he_has_not_learned(self):
        self.run_lua("""local bit = NS2.QuestieData.flags.FLIGHT_MASTER
            NS2.QuestieData.npcs[990001] = {'Flyer East', '', 'A', 1429, 90, 90, bit}
            NS2.QuestieData.npcs[990002] = {'Flyer Horde', '', 'H', 1429, 91, 91, bit}
            NS2.QuestieData.npcs[990003] = {'Flyer West', '', 'A', 1429, 10, 10, bit}""")
        names = self.ev("(function() local o = {} for _, f in ipairs(NS2.Travel.unlearned()) do o[#o + 1] = f.name .. '=' .. f.npc end "
                        "return table.concat(o, ' ') end)()")
        self.assertIn('East Point, There=990001', names)
        self.assertNotIn('Horde', names)                                   # the other side's
        self.assertNotIn('West Point', names)                              # learned
        # his flight map never read: none (ROUTE-16 asks him to open it once first)
        self.run_lua("NS2.store:set('flights', NS2.Game.charKey(), nil)")
        self.assertEqual(self.ev('#NS2.Travel.unlearned()'), 0)

    def test_one_on_the_way_is_a_step_where_it_adds_least(self):
        self.run_lua(f"""NS2.Travel.unlearned = function() return {self.EAST} end
            T_steps = {{
                {{k = 'pick:1', kind = 'pick', q = 1, map = 1429, x = 0.85, y = 0.85}},
                {{k = 'turn:1', kind = 'turn', q = 1, map = 1429, x = 0.95, y = 0.95, xp = 100}}}}
            T_n = NS2.LevelPlan.flightSteps(T_steps, NS2.QuestTour.point({{map = 1429, x = 0.5, y = 0.5}}))""")
        self.assertEqual(self.ev('T_n'), 1)
        self.assertEqual(self.keys(), 'pick:1 learn:East Point, There turn:1')
        self.assertEqual(self.ev('T_steps[2].npc'), 990001)

    def test_one_further_off_when_it_saves_more_than_the_trip(self):
        far = ("{k = 'a', kind = 'pick', q = 1, map = 1429, x = 0.8, y = 0.8}, {k = 'b', kind = 'turn', q = 1, map = 1429, x = 0.12, y = 0.12}, "
               "{k = 'c', kind = 'pick', q = 2, map = 1429, x = 0.8, y = 0.8}, {k = 'd', kind = 'turn', q = 2, map = 1429, x = 0.12, y = 0.12}")
        self.run_lua(f"""NS2.Travel.unlearned = function() return {self.EAST} end
            T_steps = {{{far}}}
            T_n = NS2.LevelPlan.flightSteps(T_steps, NS2.QuestTour.point({{map = 1429, x = 0.1, y = 0.1}}))""")
        self.assertEqual(self.ev('T_n'), 1)
        self.assertIn('learn:East Point, There', self.keys())
        # one leg only: the trip there costs more than it saves
        self.run_lua(f"""T_steps = {{{{k = 'a', kind = 'pick', q = 1, map = 1429, x = 0.8, y = 0.8}}}}
            T_n = NS2.LevelPlan.flightSteps(T_steps, NS2.QuestTour.point({{map = 1429, x = 0.1, y = 0.1}}))""")
        self.assertEqual(self.ev('T_n'), 0)

    def test_the_step_leads_like_any_and_is_done_once_learned(self):
        self.run_lua("""NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 1000,
            planned = 1500, bgPlaced = true, levels = 2, steps = {
                {k = 'learn:East Point, There', kind = 'learn', node = 'East Point, There', title = 'the flight path',
                 map = 1429, x = 0.9, y = 0.9, npc = 990001, giver = 'Flyer East'},
                {k = 'pick:90002', kind = 'pick', q = 90002, title = 'Next', map = 1429, x = 0.45, y = 0.6, npc = 99002}},
            crossed = {}, picked = {}})""")
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'learn:East Point, There')
        self.assertEqual(self.ev("NS2.LevelPlan.order()['learn:East Point, There']"), 1)
        # its row, anywhere, and the main vein's rank for it
        self.run_lua('M.settle()')
        row = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'flight-plan:East Point, There' then "
                      "return r end end end)()")
        self.assertIsNotNone(row)
        self.assertEqual(row['tier'], 'must')
        self.assertEqual(self.ev("NS2.Errands.loopRank({steps = {{kind = 'flight', node = 'East Point, There'}}}, "
                                 "NS2.LevelPlan.order())"), 1)
        self.assertTrue(self.ev("NS2.Errands.planFlight({steps = {{kind = 'flight', node = 'East Point, There'}}})"))
        # learned (the game's "New flight path discovered!" while he talks to it): done, the next step leads
        self.run_lua("NS2.store:set('flights', NS2.Game.charKey(), {known = {}, v = 2}); "
                     "NS2.Readers.npc = function() return 990001 end; NS2.Find.learnedHere()")
        self.assertTrue(self.ev("NS2.store:get('flights', NS2.Game.charKey()).known['East Point, There']"))
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        # its flight master marked not here: crossed off, nothing else with it
        self.run_lua("NS2.store:set('flights', NS2.Game.charKey(), {known = {}, v = 2}); "
                     "NS2.store:set('notHere', 990001, {at = NS2.Game.now(), by = 'x'})")
        self.assertEqual(self.ev('NS2.LevelPlan.status().steps[1].state'), 'crossed')
        self.assertEqual(self.ev('NS2.LevelPlan.status().steps[2].state'), 'todo')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class RearrangeTests(JourneyCase):
    def test_the_whole_route_is_rearranged_keeping_each_quests_order(self):
        # JOURNEY-14 ("any combination of routing between all possible quests and each of their start, quest, and end")
        self.run_lua("""local T = NS2.QuestTour
            T_tour = T.new({map = 1429, x = 0.0, y = 0.0})
            local function nd(q, kind, x, y) return {pt = T.point({map = 1429, x = x, y = y}), q = q, kind = kind} end
            for _, n in ipairs({nd(1, 'pick', 0.9, 0.9), nd(2, 'pick', 0.1, 0.1), nd(1, 'turn', 0.95, 0.95),
                    nd(2, 'turn', 0.15, 0.15), nd(3, 'pick', 0.5, 0.5), nd(3, 'obj', 0.55, 0.55), nd(3, 'turn', 0.5, 0.5)}) do
                T_tour.nodes[#T_tour.nodes + 1] = n end
            T_before = T.length(T_tour)
            T_moves = T.improve(T_tour)
            T_after = T.length(T_tour)""")
        self.assertGreater(self.ev('T_moves'), 0)
        self.assertLess(self.ev('T_after'), self.ev('T_before') * 0.8)
        bad = self.ev("""(function()
            local at = {}
            for i, n in ipairs(T_tour.nodes) do if n.q then at[n.kind .. n.q] = i end end
            for q = 1, 3 do
                if at['pick' .. q] > at['turn' .. q] then return 'turn before pick ' .. q end
                if at['obj' .. q] and (at['obj' .. q] < at['pick' .. q] or at['obj' .. q] > at['turn' .. q]) then return 'obj ' .. q end
            end end)()""")
        self.assertIsNone(bad)

    def test_a_gated_objective_never_moves_before_its_gate(self):
        self.run_lua("""local T = NS2.QuestTour
            T_tour = T.new({map = 1429, x = 0.0, y = 0.0})
            local function nd(q, kind, x, y) return {pt = T.point({map = 1429, x = x, y = y}), q = q, kind = kind} end
            for _, n in ipairs({nd(1, 'pick', 0.1, 0.1), nd(2, 'pick', 0.9, 0.9), nd(2, 'turn', 0.9, 0.9), nd(1, 'obj', 0.12, 0.12),
                    nd(1, 'turn', 0.1, 0.1)}) do T_tour.nodes[#T_tour.nodes + 1] = n end
            T.improve(T_tour, function(nodes)
                local g, o
                for i, n in ipairs(nodes) do
                    if n.q == 2 and n.kind == 'turn' then g = i end
                    if n.q == 1 and n.kind == 'obj' then o = i end
                end
                return o > g end)""")
        order = self.ev("(function() local o = {} for i = 2, #T_tour.nodes do local n = T_tour.nodes[i] "
                        "o[#o + 1] = n.kind .. n.q end return table.concat(o, ' ') end)()")
        self.assertLess(order.index('turn2'), order.index('obj1'))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class RowOptionTests(JourneyCase):
    PLAN = """NS2.store:set('levelPlan', NS2.Game.charKey(), {level = 6, made = 1, why = 'new', need = 3000,
        planned = 3000, bgPlaced = true, levels = 2, steps = {
            {k = 'pick:90001', kind = 'pick', q = 90001, title = 'Wolves', map = 1429, x = 0.40, y = 0.60, npc = 99001},
            {k = 'obj:90001', kind = 'obj', q = 90001, title = 'Wolves', map = 1429, x = 0.50, y = 0.50},
            {k = 'pick:90002', kind = 'pick', q = 90002, title = 'Boars', map = 1429, x = 0.45, y = 0.60, npc = 99002},
            {k = 'obj:90002', kind = 'obj', q = 90002, title = 'Boars', map = 1429, x = 0.30, y = 0.30},
            {k = 'turn:90002', kind = 'turn', q = 90002, title = 'Boars', map = 1429, x = 0.45, y = 0.60, xp = 500},
            {k = 'pick:90003', kind = 'pick', q = 90003, title = 'West', map = 1436, x = 0.50, y = 0.50, npc = 99003},
            {k = 'turn:90003', kind = 'turn', q = 90003, title = 'West', map = 1436, x = 0.50, y = 0.50, xp = 500},
            {k = 'turn:90001', kind = 'turn', q = 90001, title = 'Wolves', map = 1436, x = 0.52, y = 0.52, xp = 900}},
        crossed = {}, picked = {}})
        NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 90001, title = 'Wolves', objs = {
            {kind = 'monster', name = 'Wolf slain', have = 2, need = 8}}}}})"""

    def keys(self):
        return self.ev("(function() local o = {} for _, s in ipairs(NS2.store:get('levelPlan', NS2.Game.charKey()).steps) "
                       "do o[#o + 1] = s.k end return table.concat(o, ' ') end)()")

    def test_in_the_background_the_plan_moves_on_and_its_turn_in_comes_back(self):
        # JOURNEY-15 ("Do this quest in the background" so i can move on to the next row"; "10. all three")
        self.run_lua(self.PLAN)
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'obj:90001')
        self.assertTrue(self.ev('NS2.LevelPlan.background(90001, true)'))
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        self.assertIsNone(self.ev("NS2.LevelPlan.order()['obj:90001']"))
        # its work done: its turn-in goes into the steps to come where it adds the least walk, once
        self.run_lua("NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 90001, title = 'Wolves', complete = true, objs = {}}}})")
        self.run_lua("NS2.LevelPlan.status()")
        self.assertEqual(self.keys(), 'pick:90001 obj:90001 pick:90002 obj:90002 turn:90002 turn:90001 pick:90003 turn:90003')
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        # back in the plan
        self.assertTrue(self.ev('NS2.LevelPlan.background(90001, false)'))
        self.assertFalse(self.ev('NS2.LevelPlan.isBackground(90001)'))

    def test_its_row_greys_in_the_background_with_its_mobs_marked(self):
        # a real quest (Wolves Across the Border, Elwynn): its row as the planner makes it
        plan = self.PLAN.replace('90001', '33')
        plan = plan.replace("{kind = 'monster', name = 'Wolf slain', have = 2, need = 8}",
                            "{kind = 'item', name = 'Tough Wolf Meat', have = 2, need = 8}")
        self.run_lua(plan)
        self.run_lua('M.settle()')
        find = """(function()
            for _, r in ipairs(NS2.plan.reminders or {}) do if r.quest == 33 and r.kind == 'quest-obj' then return r end end
            end)()"""
        row = self.ev(find)
        self.assertIsNotNone(row)
        self.assertFalse(row['grey'])
        self.run_lua("NS2.LevelPlan.background(33, true); M.settle()")
        row = self.ev(find)
        self.assertTrue(row['grey'].startswith('In the background: '), row['grey'])
        self.assertIsNotNone(row['bgMobs'])                                   # its wolves marked as he passes

    def test_later_moves_the_step_after_this_stay(self):
        self.run_lua(self.PLAN)
        self.assertTrue(self.ev("NS2.LevelPlan.later('pick:90002')"))
        # its quest's steps all in this stay, nothing else after them: after the next stay
        self.assertEqual(self.keys(), 'pick:90001 obj:90001 pick:90003 turn:90003 turn:90001 pick:90002 obj:90002 turn:90002')
        self.run_lua(self.PLAN)
        self.assertTrue(self.ev("NS2.LevelPlan.later('obj:90001')"))
        self.assertEqual(self.keys(), 'pick:90001 pick:90002 obj:90002 turn:90002 obj:90001 pick:90003 turn:90003 turn:90001')
        # the last of its stay: after the next stay
        self.run_lua(self.PLAN)
        self.assertTrue(self.ev("NS2.LevelPlan.later('turn:90002')"))
        self.assertEqual(self.keys(), 'pick:90001 obj:90001 pick:90002 obj:90002 pick:90003 turn:90003 turn:90001 turn:90002')

    def test_drop_crosses_it_off_and_leaves_it_out_of_the_next_plans(self):
        self.run_lua(self.PLAN)
        self.assertTrue(self.ev('NS2.LevelPlan.drop(90001)'))
        self.assertEqual(self.ev('NS2.LevelPlan.info().first.k'), 'pick:90002')
        self.assertEqual(self.ev("NS2.store:get('levelPlan', NS2.Game.charKey()).crossed['turn:90001']"), 'dropped')
        # in his log it stays crossed off (JOURNEY-02c), and the next plan leaves it out
        self.run_lua("NS2.LevelPlan.status()")
        self.assertEqual(self.ev("NS2.LevelPlan.status().crossed"), 3)
        self.assertIsNotNone(self.ev("NS2.store:get('planDropped', NS2.Game.charKey())[90001]"))

    def test_the_menu_offers_the_plans_choices(self):
        self.run_lua(self.PLAN)
        obj = "{id = 'quest:90001', kind = 'quest-obj', title = 'Wolf slain 2/8', steps = {{kind = 'quest-obj', quest = 90001, questTitle = 'Wolves'}}}"
        self.run_lua(f"NS2.Companion.click({obj}, 'RightButton')")
        texts = [e['text'] for e in self.ev('NS2.Companion.widgets.qMenu.entries').values()]
        self.assertEqual(texts, ['In the background', 'Later', 'Drop', 'Drop and abandon'])
        self.run_lua("NS2.Companion.widgets.qMenu.entries[1].act()")
        self.assertTrue(self.ev('NS2.LevelPlan.isBackground(90001)'))
        # a turn-in's: Not here and Later, never marked at once
        turn = ("{id = 'quest:90002', kind = 'quest-turnin', title = 'Turn in Boars', placeName = 'Bob', "
                "steps = {{kind = 'quest-turnin', quest = 90002, questTitle = 'Boars', giverNpc = 99002}}}")
        self.run_lua(f"NS2.Companion.widgets.qMenu:Hide(); NS2.Companion.click({turn}, 'RightButton')")
        texts = [e['text'] for e in self.ev('NS2.Companion.widgets.qMenu.entries').values()]
        self.assertEqual(texts, ['Not here', 'Later'])
        self.assertIsNone(self.ev("NS2.store:get('notHere', 99002)"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class LootStutterTests(JourneyCase):
    """OTHER-14 (11-27, StutterAlert: "its mostly right when i loot")."""

    def test_a_weighing_the_same_but_its_time_starts_no_build(self):
        self.run_lua("NS2.store:set('pantry', NS2.Game.charKey(), {items = {}, why = 'x', at = 1}); T_rev = NS2.store:rev()")
        self.assertFalse(self.ev("NS2.store:setLoose('pantry', NS2.Game.charKey(), {items = {}, why = 'x', at = 2})"))
        self.assertEqual(self.ev('NS2.store:rev()'), self.ev('T_rev'))
        self.assertTrue(self.ev("NS2.store:setLoose('pantry', NS2.Game.charKey(), {items = {}, why = 'y', at = 3})"))
        self.assertEqual(self.ev("NS2.store:get('pantry', NS2.Game.charKey()).why"), 'y')

    def test_the_route_waits_while_only_his_quests_counts_move(self):
        self.run_lua("""T_runs = 0
            local orig = NS2.QuestRoute.compute
            NS2.QuestRoute.compute = function(...) T_runs = T_runs + 1; return orig(...) end
            NS2.QuestRoute.lastRun, NS2.QuestRoute.lastLogSig = nil, nil
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 33, title = 'Wolves', objs = {
                {kind = 'item', name = 'Tough Wolf Meat', have = 1, need = 8}}}}})
            NS2.QuestRoute.soon(0); M.advance(0.1)""")
        self.assertEqual(self.ev('T_runs'), 1)
        # a wolf later: the same quests, a count moved: no weighing now
        self.run_lua("""NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 33, title = 'Wolves', objs = {
                {kind = 'item', name = 'Tough Wolf Meat', have = 2, need = 8}}}}})
            NS2.QuestRoute.soon(0); M.advance(0.1)""")
        self.assertEqual(self.ev('T_runs'), 1)
        # a quest taken: at once
        self.run_lua("""NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 33, title = 'Wolves', objs = {}},
                {id = 47, title = 'Gold Dust Exchange', objs = {}}}})
            NS2.QuestRoute.soon(0); M.advance(0.1)""")
        self.assertEqual(self.ev('T_runs'), 2)


if __name__ == '__main__':
    unittest.main()
