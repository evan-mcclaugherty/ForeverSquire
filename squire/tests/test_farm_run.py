"""The run planner (squire/spec/farming.md): three questions answered already (FARM-31), up to 3 runs best first with
their lap, spots and what the time brings (FARM-32, 32a, 32b), what else the zone holds (FARM-34), the next goal or area
suggested mid-run and never switched by itself (FARM-35), and each lap kept with its run, runs kept by name and the
better gatherer named (FARM-36); its window draws what the planner answers."""
import unittest

from test_farm import Base, WANTS

HELPER = 'Corwin Idlewood-CAMWOW US2 Realm 3 PvE'


class PlannerBase(Base):
    ui = True
    stub = True

    def open(self, how="NS.bus.publish('Money board.plan')"):
        self.s.run(how)
        for _ in range(500):
            if not self.s.ev("NS.ask('Run planner', 'working')"):
                break
            self.s.frame(1)
        return self.s.pyev("NS.ask('Run planner', 'view')")

    def go(self, i=1):
        self.s.run(f"NS.bus.publish('Run window.go', {i})")
        self.s.frame(2)
        return self.s.pyev("NS.ask('Farming', 'pick')")


class QuestionTests(PlannerBase):
    def test_answered_already_up_to_three_runs_best_first(self):                         # FARM-31, FARM-32
        v = self.open()
        self.assertEqual((v['goal'], v['kinds'], v['minutes']), ('mix', 'mine', 30))     # one skill: his ore
        self.assertIsNone(v.get('both'))
        runs = v['runs']
        self.assertTrue(1 <= len(runs) <= 3)
        scores = [r['score'] for r in runs]
        self.assertEqual(scores, sorted(scores, reverse=True))
        top = runs[0]
        self.assertEqual((top['zone'], top['nodes'][0]), ('Elwynn Forest', 'Copper Vein'))
        self.assertGreaterEqual(top['lap'], 5)                                            # FARM-32a: never under 5 minutes
        self.assertEqual(top['runMinutes'], 30 - top['trip'])                              # the trip is in the time
        self.assertTrue(top['lines'][0].startswith('Elwynn Forest · '))
        self.assertIn('Mining 50 to ', top['lines'][1])
        self.assertIn(': about ', top['lines'][1])                                      # the gold first
        self.assertIn('estimated', top['lines'][2])
        self.assertTrue(self.s.ev("ForeverSquireRunPlanner:IsShown()"))                   # the window opened and drew it
        self.assertEqual(self.s.ev('NS.ask("Run window", "shown")'), True)

    def test_a_question_changed_works_the_runs_out_again(self):
        self.open()
        self.s.run("NS.bus.publish('Run window.set', 'minutes', 60)")
        v = self.open('local _ = 1')
        self.assertEqual(v['minutes'], 60)
        self.assertEqual(v['runs'][0]['minutes'], 60)

    def test_the_gathering_colours(self):                                                 # FARM-32, FARM-32b
        c = lambda rank, skill: self.s.ev(f"NS.ask('Run planner', 'colour', {rank}, {skill})")
        self.assertEqual((c(20, 1), c(30, 1), c(60, 1), c(100, 1)), ('orange', 'yellow', 'green', 'grey'))
        self.assertEqual((c(140, 65), c(165, 65)), ('green', 'grey'))
        self.assertIsNone(c(50, 65))


class KillRunTests(PlannerBase):
    """FARM-51 (11-29: "while i'm killing i can farm ore and herbs ... pair it with monsters that drop high value auction
    house loot"): the gold lap with the fights along it worth their time."""

    def test_gold_and_kills_adds_the_fights_worth_their_time(self):
        self.s.run('fake.me.level = 9')                                           # Elwynn's mobs are his band
        self.s.fire('PLAYER_LEVEL_UP', 9)
        self.s.advance(1)
        # Linen Cloth dear (5s): a kill of a mob that drops it beats the copper lap's own gold a second
        self.s.run("for m in NS.each() do if m.name == 'Farming' then local old = m.answers.worth; "
                   "m:answer('worth', function(i, ...) if tostring(i) == '2589' then return 500 end return old(i, ...) end) end end")
        self.open()
        self.s.run("NS.bus.publish('Run window.set', 'goal', 'gold')")
        gold = self.open('local _ = 1')['runs'][0]
        self.s.run("NS.bus.publish('Run window.set', 'goal', 'kills')")
        v = self.open('local _ = 1')
        self.assertEqual(v['goal'], 'kills')
        top = [r for r in v['runs'] if r['zone'] == gold['zone']][0]
        self.assertTrue(top.get('kills'), top)                                    # mobs stand along the lap
        dull = [k for k in top['kills'] if k['perKill'] < 50]
        self.assertEqual(dull, [])                                                # only the fights worth their time
        self.assertGreater(top['gold'], gold['gold'])                             # and only those that add gold
        self.assertGreater(top['lap'], gold['lap'])                               # the fights take their time
        self.assertIn(' from kills)', top['lines'][1])
        for k in top['kills']:
            self.assertLessEqual(k['l1'], self.s.ev('NS.game.level()') + 2)       # never over his level + 2

    def kills_run(self):
        self.s.run('fake.me.level = 9')
        self.s.fire('PLAYER_LEVEL_UP', 9)
        self.s.advance(1)
        self.open()
        self.s.run("NS.bus.publish('Run window.set', 'goal', 'kills')")
        return self.open('local _ = 1')

    def test_the_route_has_the_monsters_even_when_the_nodes_pay_more(self):            # FARM-51a (11-29)
        # "the route should include the nodes + monsters": no dear cloth, the nodes' estimate beats every fight
        v = self.kills_run()
        runs = [r for r in v['runs'] if r.get('kills')]
        self.assertTrue(runs, v['runs'])
        for r in runs:
            best = max(k['perKill'] for k in r['kills'])
            self.assertTrue(all(k['perKill'] >= best * 0.5 for k in r['kills']))     # trash left off

    def test_what_he_made_there_leaves_a_poor_fight_off(self):                           # FARM-51a
        self.s.run("for m in NS.each() do if m.name == 'Farming' then local old = m.answers.rate; "
                   "m:answer('rate', function(k, ...) if k then return 10000000 end return old(k, ...) end) end end")
        v = self.kills_run()
        self.assertEqual([r for r in v['runs'] if r.get('kills')], [])                  # he makes more gathering

    def test_what_he_made_on_a_run_replaces_its_estimate(self):                        # FARM-03a (11-29)
        self.s.run("for m in NS.each() do if m.name == 'Farming' then local old = m.answers.rate; "
                   "m:answer('rate', function(k, ...) if tostring(k):find('^run:') then return 7000 end return old(k, ...) end) end end")
        v = self.kills_run()
        run = v['runs'][0]
        self.assertTrue(run.get('made'))
        self.assertAlmostEqual(run['gold'], 7000 * run['runMinutes'] / 60, delta=1)
        self.assertIn('what you made there', run['lines'][1])

    def test_measured_picks_price_a_node(self):
        # the account's own picks (10 or more) price a node, Bountiful Harvest's Scarce finds in them
        self.s.run("local a = ForeverSquireDB.modules.Gathering.account; a.picks = a.picks or {}; "
                   "a.picks['Copper Vein'] = {n = 10, items = {['2770'] = 20, ['2836'] = 10}}")
        per = self.s.pyev("(NS.ask('Gathering', 'picked', 'Copper Vein'))")
        self.assertEqual(per, {'2770': 2.0, '2836': 1.0})


class RunInfoTests(PlannerBase):
    def test_a_picked_run_says_its_nodes_and_its_fights(self):                     # FARM-54 (11-29)
        self.open()
        self.go()
        steps = {r['key']: r for r in self.s.pyev("(NS.ask('Farming', 'steps'))") or []}
        self.assertIn('pick', steps)
        self.assertTrue(steps['info:nodes']['words'].startswith('Best nodes: Copper Vein '))
        self.assertTrue(steps['info:mobs']['words'].startswith('Worth killing: '))
        self.assertIn('run', steps['info:mobs']['why'])
        self.assertTrue(steps['info:nodes'].get('wait'))                           # information: greyed, never pressed


class ItemRunTests(PlannerBase):
    def setUp(self):
        super().setUp()
        self.s.run("NS.test.want({{item = '2770', count = 40, why = 'Copper Bars'}})")
        self.s.frame(2)

    def test_a_gather_rows_press_opens_it_with_that_item_ticked(self):                   # FARM-31
        self.s.run("NS.bus.publish('Director.pressed', 'Gathering', 'want:2770')")
        v = self.open('local _ = 1')
        self.assertEqual(v['goal'], 'needs')
        self.assertEqual([(n['item'], n['on']) for n in v['needs']], [('2770', True)])
        self.assertEqual(v['runs'][0]['plan'][0]['item'], '2770')
        self.assertIn('Copper Ore', v['runs'][0]['lines'][1])

    def test_go_picks_the_run_and_its_session_counts_the_first_item(self):              # FARM-32, FARM-28
        self.open("NS.bus.publish('Gathering.planRun', '2770')")
        p = self.go()
        self.assertEqual((p['kind'], p['zone'], p['item']), ('run', 'Elwynn Forest', '2770'))
        self.assertIn('Run: Elwynn Forest · ', self.chat()[-1])
        self.loot_node()                                                                   # his first ore there starts it
        s = self.s.pyev("NS.ask('Farming', 'session')")
        self.assertEqual(s['goal']['item'], '2770')
        self.assertEqual(self.s.pyev("NS.ask('Farming', 'target')")['item'], '2770')       # FARM-46: the HUD shows it


class MidRunTests(PlannerBase):
    def start_run(self):
        self.open()
        p = self.go()
        self.loot_node()
        return p['run']

    def notice(self):
        return self.needs('Run planner').get('next')

    def lap(self, run, n, first=0):
        c = run['center']
        for i in range(first, first + n):
            self.s.run(f"NS.bus.publish('Gathering.checked', {{id = 'spot{i}', node = 'Copper Vein', wx = {c['wx']}, "
                       f"wy = {c['wy']}}})")

    def test_a_lap_is_kept_with_its_run_and_a_thin_one_suggests_the_next(self):         # FARM-36, FARM-35
        run = self.start_run()
        self.lap(run, run['spotCount'] - 1)
        self.lap(run, 1)                                                                   # one seen twice counts once
        self.assertEqual(self.s.pyev("NS.ask('Run planner', 'debug')")['laps'], 0)
        self.lap(run, 1, first=run['spotCount'] - 1)
        laps = self.s.pyev("NS.saved.db().modules['Run planner'].account.circuits")[run['key']]['laps']
        self.assertEqual((len(laps), laps[0]['nodes'], laps[0]['spots']), (1, 1, run['spotCount']))
        n = self.notice()
        self.assertTrue(n['quick'])                                                        # never the farm row's To do
        self.assertIn('under half', n['words'])
        self.assertIsNotNone(self.s.pyev("NS.ask('Farming', 'pick')"))                    # nothing switched by itself

    def test_the_minutes_up_suggest_the_next_once_and_its_press_opens_the_planner(self):  # FARM-35
        self.start_run()
        self.s.advance(31 * 60, dt=30)
        self.assertEqual(self.notice()['words'], 'Plan the next run: your 30 minutes are up')
        said = [c for c in self.chat() if 'your 30 minutes are up' in c]
        self.loot_node()
        self.assertEqual(len([c for c in self.chat() if 'your 30 minutes are up' in c]), len(said))   # once
        self.s.run("NS.bus.publish('Director.pressed', 'Run planner', 'next')")
        self.assertTrue(self.s.ev('ForeverSquireRunPlanner:IsShown()'))

    def test_a_kept_run_is_offered_first_with_what_it_brought(self):                    # FARM-36
        self.start_run()
        self.s.advance(5 * 60, dt=30)
        self.s.run("NS.bus.publish('Run window.keep')")
        kept = self.s.pyev("NS.ask('Run planner', 'kept')")
        self.assertEqual(kept[0]['name'], 'Elwynn Forest (ore)')
        self.assertGreater(kept[0]['perHour'], 0)
        v = self.open()
        self.assertIn('Elwynn Forest (ore) · about ', v['kept'][0]['line'])

    def test_measured_laps_replace_the_guess(self):                                       # FARM-36
        run = self.start_run()
        laps = "{laps = {{nodes = 20, spots = 40}, {nodes = 20, spots = 40}}}"
        self.s.run("NS.saved.db().modules['Run planner'].account.circuits = {['" + run['key'] + "'] = " + laps + "}")
        v = self.open()
        top = [r for r in v['runs'] if r['key'] == run['key']][0]
        self.assertTrue(top['measured'])
        self.assertIn('from your 2 laps', top['lines'][2])
        self.assertAlmostEqual(self.s.ev(f"NS.ask('Run planner', 'measuredYield', '{run['key']}')")[0], 0.5)


class ThereTests(PlannerBase):
    skills = "{{'Mining', 50, 75}, {'Lockpicking', 60, 75}}"

    def test_while_there_his_quests_and_for_a_lockpicker_the_chests(self):              # FARM-34
        self.s.run("fake.questLog = {{header = true, title = 'Redridge Mountains'}, {id = 20, title = 'Blackrock Menace', "
                   "level = 18, objs = {}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(2)
        there = self.s.pyev("NS.ask('Run planner', 'whileThere', {zone = 'Redridge Mountains'})")
        texts = [t['text'] for t in there]
        self.assertIn('Quest: Blackrock Menace', texts)
        self.assertTrue(any(t.startswith("Chests: Alther's Mill practice lockboxes") for t in texts))


class GathererTests(PlannerBase):
    skills = "{{'Mining', 200, 225}}"
    saved = None

    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'FarmData', 'GatherData', 'GuideData', 'TaxiData', 'ItemList'], ui=False,
                           saved='{modules = {Characters = {v = 1, account = {}, chars = {["' + HELPER + '"] = {name = '
                                 '"Corwin Idlewood", key = "' + HELPER + '", level = 20, side = "A", skills = {Mining = '
                                 '{rank = 60, max = 75}}}}}}}')
        self.s.module(WANTS, name='Plan stub')
        self.s.run(self.where + '; fake.skillLines = ' + self.skills)
        self.s.login()
        self.s.advance(4)

    def test_a_grey_node_names_the_one_it_still_gives_skill(self):                       # FARM-36, FARM-32c
        who = self.s.ev("NS.ask('Run planner', 'betterGatherer', {plan = {{item = '2770'}}})")
        self.assertEqual(who, HELPER)


if __name__ == '__main__':
    unittest.main()
