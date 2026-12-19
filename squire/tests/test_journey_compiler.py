"""The app's journey compiler (forever/squire_journey.py, squire/spec/leveling.md): a level-2 gnome mage in Elwynn gets
his next two levels planned from his own saved state, the answer writes Data/Journey.lua, and the game's Leveling mode
follows it."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

from harness import ADDON, ROOT, SquireCase

sys.path.insert(0, str(ROOT))
from forever import squire_journey          # noqa: E402
from forever.sync import lua_exact          # noqa: E402

GAME = Path(r'C:\Program Files (x86)\World of Warcraft\_forever_')
ZONES = GAME / 'Interface' / 'AddOns' / 'ShortestPathForever' / 'Data' / 'Zones.lua'
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'


def db_for(level=2, xp=100, log=None, done=(), known=()):
    return {'modules': {
        'Characters': {'chars': {ME: {'level': level, 'xp': xp, 'xpMax': 900, 'raceId': 7, 'classId': 8, 'side': 'A',
                                      'map': 1429, 'x': 48.9, 'y': 41.7}}},
        'Quests': {'chars': {ME: {'log': log or [], 'done': {'ids': list(done)}}}},
        'Pace': {'chars': {ME: {'fights': [], 'xpMax': {2: 900, 3: 1400}}}},
        'Travel': {'chars': {ME: {'known': {k: True for k in known}}}},
    }}


@unittest.skipUnless(ZONES.is_file(), "Shortest Path's map bounds are on his PC only")
class CompilerTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.host = squire_journey.Host(ADDON)

    def compile(self, db):
        return squire_journey.compile_journey(db, ME, ADDON, ZONES, host=self.host)

    # JOURNEY-41 (12-15: "should the plan fly you to the Wetlands first for those 4 ready turn-ins?" "yes")
    def test_another_zones_ready_turn_ins_are_a_stop_first_where_they_pay_more(self):
        log = [{'id': 305, 'title': 'In Search of the Excavation Team', 'complete': True, 'objs': []},
               {'id': 161, 'title': 'A Dark Threat Looms', 'complete': True, 'objs': []}]
        db = db_for(level=25, xp=100, log=log)
        db['modules']['Characters']['chars'][ME].update({'map': 1455, 'x': 50.0, 'y': 50.0, 'xpMax': 34000})  # Ironforge
        db['modules']['Pace']['chars'][ME]['xpMax'] = {lv: 34000 + 1800 * (lv - 25) for lv in range(25, 34)}
        real, real_xp = squire_journey.Compiler.offers_from, squire_journey.Compiler.quest_xp
        seen = []

        def offers(c, *a, **k):
            out = real(c, *a, **k)
            seen.extend(sorted(x['q'] for x in o['order']) for o in out if o.get('readyOnly') and o['m'] == 1437)
            return out

        def paying(c, q, lvl):                                                     # as if they paid a level's worth
            return 30000 if q['id'] in (161, 305) else real_xp(c, q, lvl)
        with mock.patch.object(squire_journey.Compiler, 'offers_from', offers):
            plain = self.compile(db)
        self.assertEqual(seen[0], [161, 305])                                      # the stop: its turn-ins alone
        self.assertTrue(plain['visits'])
        with mock.patch.object(squire_journey.Compiler, 'quest_xp', paying):
            j = self.compile(db)
        first = j['visits'][0]
        self.assertEqual(first['map'], 1437)
        self.assertEqual(sorted(s['q'] for s in first['steps'] if s['kind'] == 'turn'), [161, 305])
        self.assertNotIn('obj', [s['kind'] for s in first['steps']])                 # a stop: no work there
        self.assertNotEqual(j['visits'][1]['map'], 1437)                             # then on to the visit

    # JOURNEY-10e (12-11: "ok but then does that mean all our journeys are old"; "yes"): each plan carries the route
    # rules it was made under, the number the game asks again below
    def test_a_plan_carries_its_route_rules_and_the_game_knows_the_number(self):
        log = [{'id': 783, 'title': 'A Threat Within', 'complete': True, 'objs': []}]
        self.assertEqual(self.compile(db_for(log=log))['route'], squire_journey.ROUTE_RULES)
        lua = (ADDON / 'Modes' / 'Leveling.lua').read_text(encoding='utf-8')
        self.assertIn('\nL.ROUTE = %d\n' % squire_journey.ROUTE_RULES, lua)

    # QUEST-21f (12-13: "didn't i just tell you that the Kek'rosh's Gambit was NOT THERE? why is it showing up again after
    # a new route calculation?")
    def test_a_quest_found_not_offered_stays_out_until_his_next_level(self):
        log = [{'id': 783, 'title': 'A Threat Within', 'complete': True, 'objs': []}]

        def planned(mark_lvl):
            db = db_for(log=log)
            db['modules']['Quests']['chars'][ME]['notOffered'] = {7: {'at': 1, 'npc': 197, 'lvl': mark_lvl}}
            j = self.compile(db)
            return {s.get('q') for v in j['visits'] for s in v['steps']}

        self.assertNotIn(7, planned(2))                                             # Kobold Camp Cleanup, marked at 2
        self.assertIn(7, planned(1))                                                # a level later: asked again

    # JOURNEY-33a (12-13, the Wetlands at 33: "we are stuck with you sending us to wetlands why do we not have OPTIONS,
    # there is nothing in wetlands"): a zone he picked to skip is no visit, and no step of the plan is there
    def test_a_zone_he_skips_is_never_visited(self):
        log = [{'id': 783, 'title': 'A Threat Within', 'complete': True, 'objs': []}]

        def maps(skip):
            db = db_for(log=log)
            if skip:
                db['modules'].setdefault('Leveling', {}).setdefault('chars', {}).setdefault(ME, {})['skipZones'] = \
                    {1429: skip}
            j = self.compile(db)
            return {s.get('map') for v in j['visits'] for s in v['steps']}, j

        self.assertIn(1429, maps(None)[0])
        self.assertNotIn(1429, maps('Elwynn Forest')[0])
        # JOURNEY-33b (12-16: "change 'skip this zone' for 'come back to this zone, too hard' and ask when i want to come
        # back"): put off till a level, skipped while he is under it; at it, planned again
        level = maps(None)[1]['from']['level']
        self.assertNotIn(1429, maps({'zone': 'Elwynn Forest', 'til': level + 1})[0])
        self.assertIn(1429, maps({'zone': 'Elwynn Forest', 'til': level})[0])

    # QUEST-30d (12-13, From the Ashes: "you know all the quests, you know their pre requisites, why didn't we know this for
    # all quests in the game?"): a quest the quest data has no objectives for, its log showing some left, is no instant
    # turn-in: unplanned (and what needs it waits) until a log has shown where its work is, then an objective step there
    def test_a_quest_whose_objectives_only_the_log_knows_is_no_instant_turn_in(self):
        log = [{'id': 783, 'title': 'A Threat Within', 'complete': False,
                'objs': [{'name': 'Plans found', 'kind': 'object', 'need': 4, 'have': 1, 'done': False}]}]

        def steps(learned):
            db = db_for(log=log)
            if learned:
                db['modules']['Quests'].setdefault('account', {})['learned'] = {
                    783: {'objs': [{'n': 'Plans found', 'k': 'object', 'need': 4}], 'map': 1429, 'x': 45.0, 'y': 50.0}}
            j = self.compile(db)
            return [s for v in j['visits'] for s in v['steps']]

        got = [(s['kind'], s.get('q')) for s in steps(False)]
        self.assertNotIn(('turn', 783), got)
        self.assertNotIn(('pick', 7), got)                                          # Kobold Camp Cleanup needs it
        st = steps(True)
        got = [(s['kind'], s.get('q')) for s in st]
        self.assertIn(('obj', 783), got)
        self.assertLess(got.index(('obj', 783)), got.index(('turn', 783)))
        self.assertIn(('pick', 7), got)
        obj = st[got.index(('obj', 783))]
        self.assertEqual((obj['map'], obj.get('what')), (1429, 'Plans found'))
        self.assertAlmostEqual(obj['x'], 45.0, delta=1)

    def test_his_next_two_levels_are_planned_from_where_he_stands(self):
        log = [{'id': 783, 'title': 'A Threat Within', 'complete': True, 'objs': []}]
        j = self.compile(db_for(log=log))
        self.assertEqual((j['from']['level'], j['to']), (2, 10))                  # JOURNEY-10a: eight levels ahead (12-02)
        first = j['visits'][0]
        self.assertEqual(first['zone'], 'Elwynn Forest')
        steps = [s for v in j['visits'] for s in v['steps']]
        self.assertEqual((steps[0]['kind'], steps[0]['q'], steps[0]['npc']), ('turn', 783, 197))      # McBride, beside him
        for s in steps:
            self.assertTrue(0 <= s['x'] <= 100 and 0 <= s['y'] <= 100, s)
            self.assertIn(s['kind'], ('pick', 'obj', 'turn', 'learn'))
        picks = [s['q'] for s in steps if s['kind'] == 'pick']
        self.assertIn(7, picks)                                       # Kobold Camp Cleanup, open once 783 is in
        # a pickup comes before its objectives, its objectives before its turn-in
        for q in {s['q'] for s in steps if s.get('q')}:
            kinds = [s['kind'] for s in steps if s.get('q') == q]
            order = [k for k in ('pick', 'obj', 'turn') if k in kinds]
            self.assertEqual([k for k in kinds if k in order], sorted(kinds, key=order.index), (q, kinds))

    def test_a_click_far_under_the_quests_own_level_is_no_grey_kill(self):      # QUEST-28b (11-30)
        c = object.__new__(squire_journey.Compiler)
        c.memo_grey, c.paid = {}, {}
        wardrobe = {'kind': 'monster', 'name': 'wardrobe', 'lvl': 1}
        q = {'id': 92528, 'l': 8, 'elite': False, 'objs': [wardrobe]}
        self.assertIsNone(c.grey(q, 10))                              # Among the Faithful at 10: no kill of it is grey
        gnomes = {'id': 1, 'l': 10, 'elite': False, 'objs': [{'kind': 'monster', 'name': 'leper gnome', 'lvl': 8}]}
        self.assertEqual(c.grey(gnomes, 14), {'name': 'leper gnome', 'lvl': 8})   # QUEST-28 still: his 11-25 case

    def test_the_lower_quests_first_always(self):                       # JOURNEY-20 (11-30), 20b (12-03), 20d (12-09)
        class Line:
            @staticmethod
            def leg(a, b):
                return abs(a[1] - b[1])

            @staticmethod
            def dist(a, b):
                return abs(a[1] - b[1])
        c = object.__new__(squire_journey.Compiler)
        c.W, c.Q = Line(), {1: {'l': 9}, 2: {'l': 13}}
        c.simulate = lambda order, lvl, cur, pool=0.0, real_bg=False: ([], lvl, cur, pool)    # he stays at his level

        def stops(q, ys):
            return [{'q': q, 'kind': k, 'w': (0, y, 0), 'work': 0} for k, y in zip(('pick', 'turn'), ys)]
        quick = stops(2, (1000, 1100)) + stops(1, (-1000, -1100))
        # from just past the middle the level-13 quests are a bit nearer: the level-9 ones still go first
        got = c.low_first(quick, (0, 100, 0), 9)
        self.assertEqual([x['q'] for x in got], [1, 1, 2, 2])
        # 12-03 ("always do the quests in order"): standing among the level-13 quests, the level-9 ones still first (the
        # 13's pickup beside him may be taken where he stands, JOURNEY-24)
        got = c.low_first(quick, (0, 900, 0), 9)
        self.assertEqual([x['q'] for x in got if x['kind'] == 'turn'], [1, 2])

    def test_a_background_objective_is_on_the_quests_own_map(self):              # QUEST-27d (12-03)
        # Stocking Jetsteam (Dun Morogh): Chunk of Boar Meat drops from boars on six maps, most in Durotar; its step
        # went to Kalimdor and the quest fell out of Thumpwell's plan with only its pickup
        class Flat:
            @staticmethod
            def world(m, x, y):
                return (0 if m == 1426 else 1, x * 30.0, y * 30.0)
        c = object.__new__(squire_journey.Compiler)
        c.W = Flat()
        spread = [(m, x, y, 1.0, who) for m, who, n in ((1426, 'Crag Boar', 10), (1411, 'Mottled Boar', 30))
                  for x, y in [(i * 9 % 100, i * 37 % 100) for i in range(n)]]
        o = {'kind': 'item', 'spots': spread}
        got = c.background(dict(o), 1426)
        self.assertEqual((got['spot'][0], got['who']), (1426, 'Crag Boar'))
        got = c.background(dict(o))                                     # no home: where most of them spawn
        self.assertEqual(got['spot'][0], 1411)

    def test_a_background_step_goes_to_its_spawn_area_nearest_the_step_before(self):     # QUEST-27b (12-03, "3.A.")
        # Wetlands: Highland Razormaws spawn in the east (66-70, 30-38, the most) and the northwest (32-40, 13-18); from a
        # pickup on the west edge (13.9, 34.8) the step was 66.5, 30.0
        class Flat:
            @staticmethod
            def world(m, x, y):
                return (0, x * 30.0, y * 30.0)

            @staticmethod
            def dist(a, b):
                return ((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5
        c = object.__new__(squire_journey.Compiler)
        c.W = Flat()
        spots = [(1437, 66.5, 30.0, 9.0, 'Highland Razormaw'), (1437, 69.6, 30.1, 8.0, 'Highland Razormaw'),
                 (1437, 34.8, 18.5, 3.0, 'Highland Razormaw'), (1437, 20.0, 34.0, 1.0, 'Highland Razormaw'),
                 (1437, 33.6, 13.4, 3.0, 'Highland Razormaw')]
        bg = {'q': 1, 'kind': 'obj', 'bg': True, 'map': 1437, 'w': Flat.world(1437, 66.5, 30.0), 'bgSpots': spots}
        before = {'q': 2, 'kind': 'pick', 'map': 1437, 'w': Flat.world(1437, 13.9, 34.8)}
        got = c.nearest_area(bg, before)
        self.assertEqual(got['w'], Flat.world(1437, 34.8, 18.5))        # the lone spawn at 20, 34 is no area
        self.assertEqual(bg['w'], Flat.world(1437, 66.5, 30.0))         # the plan's own stop is left as it was
        self.assertIs(c.nearest_area(bg, None), bg)                     # nothing before it: where most spawn
        # placed after the visit's steps on its map, it is weighed from the last of them
        c.needs_first = lambda x: ()
        order = [dict(before), {'q': 1, 'kind': 'pick', 'map': 1437, 'w': Flat.world(1437, 13.9, 34.8)}, bg,
                 {'q': 3, 'kind': 'turn', 'map': 1437, 'w': Flat.world(1437, 66.0, 31.0)}]
        out = c.place_background(order)
        step = [s for s in out if s.get('bg')][0]
        self.assertEqual(step['w'], Flat.world(1437, 66.5, 30.0))       # after the turn-in in the east: the east's

    def test_the_clusters_nearest_his_level_first(self):                           # JOURNEY-20b (12-03)
        # "when i say "in order" i mean the clusters of quests that are nearest my level" (Thumpwell at 5 in Kharanos, led
        # to Frosthowl and The Perfect Stout, level 9, before the 5s, 6s and 7s)
        class Line:
            @staticmethod
            def leg(a, b):
                return ((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5
            dist = leg
        c = object.__new__(squire_journey.Compiler)
        c.W = Line()
        c.Q = {1: {'l': 5}, 2: {'l': 6}, 3: {'l': 9}, 4: {'l': 9}, 5: {'l': 7}, 6: {'l': 6, 'p1': [1]}}
        c.simulate = lambda order, lvl, cur, pool=0.0, real_bg=False: ([], lvl, cur, pool)    # he stays at his level

        def quest(q, x, y):
            return [{'q': q, 'kind': 'pick', 'w': (0, 0, 0), 'work': 0},
                    {'q': q, 'kind': 'obj', 'w': (0, x, y), 'work': 60},
                    {'q': q, 'kind': 'turn', 'w': (0, 0, 0), 'work': 0}]
        # the level-9 pair right beside the hub, the 5, 6 and 7 farther out; 6 is a follow-up of 1
        quick = quest(3, 100, 0) + quest(4, 150, 0) + quest(1, 600, 0) + quest(2, 650, 0) + quest(5, 1200, 0) + quest(6, 620, 0)
        got = c.low_first(quick, (0, 0, 0), 5)
        order = []
        for x in got:
            if x['kind'] == 'obj' and x['q'] not in order:            # the work (the hub's pickups are taken at once)
                order.append(x['q'])
        # the 5 with the 6 beside it (one level up), then its follow-up, then the 7, the 9s last
        self.assertEqual(order[:2], [1, 2])
        self.assertLess(order.index(1), order.index(6))
        self.assertLess(order.index(6), order.index(3))
        self.assertLess(order.index(5), order.index(3))
        self.assertEqual(set(order[-2:]), {3, 4})

    def test_only_the_mobs_he_can_fight_lead_an_objective(self):                       # QUEST-20c (12-04)
        # Thumpwell at 13 at the Gold Coast Quarry: Murloc Gills's gills drop from murlocs of 11 to 19; the coast by the
        # quarry is the 15-19s', the north coast the 11-13s'
        c = object.__new__(squire_journey.Compiler)
        lv = {'Murloc Raider': 12, 'Murloc Coastrunner': 13, 'Murloc Minor Oracle': 14, 'Murloc Hunter': 17,
              'Murloc Warrior': 16, 'Murloc Tidehunter': 19}
        spots = [(1436, 25.6, 47.0, 2.0, 'Murloc Hunter'), (1436, 25.3, 48.9, 8.0, 'Murloc Warrior'),
                 (1436, 54.1, 9.7, 9.0, 'Murloc Raider'), (1436, 53.9, 9.6, 7.0, 'Murloc Coastrunner'),
                 (1436, 34.0, 17.0, 10.0, 'Murloc Minor Oracle'), (1436, 26.6, 73.5, 8.0, 'Murloc Tidehunter'),
                 (1436, 40.0, 40.0, 1.0, 'A Crate')]                    # an object's spot is no fight
        o = {'kind': 'item', 'spots': spots, 'lv': lv}
        self.assertEqual(c.fit_cap(o, 13), 14)
        self.assertEqual({s[4] for s in c.fit_spots(o, 14)},
                         {'Murloc Raider', 'Murloc Coastrunner', 'Murloc Minor Oracle', 'A Crate'})
        self.assertIsNone(c.fit_cap(o, 18))                                # at 18 all of them fit
        self.assertEqual(c.fit_cap(o, 5), 12)                               # far under: the easiest of them
        self.assertEqual({s[4] for s in c.fit_spots(o, 12)}, {'Murloc Raider', 'A Crate'})
        self.assertIsNone(c.fit_cap({'kind': 'item', 'spots': spots, 'lv': {'Murloc Raider': 12}}, 13))   # one mob

    def test_an_objective_goes_by_its_biggest_zone(self):                              # QUEST-20g (12-18)
        # Singing Blue Shards: the shards drop from five basilisks; the easiest, the Stone Maws (31-32), spawn four at the
        # north edge. "at first when i get the quest i should be going to the biggest zone if there are multiple", then
        # "quests go by biggest zone mob level": the Thrashtail and Ironjaw camp in the south, 41 to 44
        class Stv:
            @staticmethod
            def world(m, x, y):
                minX, minY, maxX, maxY = -15423, -4160, -11169, 2221                  # Stranglethorn, Shortest Path's
                return (0, maxX - y / 100.0 * (maxX - minX), maxY - x / 100.0 * (maxY - minY))
        c = object.__new__(squire_journey.Compiler)
        c.host, c.W = self.host, Stv()
        o = next(x for x in self.host.ask('Quest data', 'objectives', 605) if x.get('name') == 'Singing Crystal Shard')
        sp = [(int(x['map']), float(x['x']), float(x['y']), float(x.get('n') or 1), x.get('name') or '')
              for x in o['spots'] if x.get('map')]
        self.assertEqual(c.fight_of(o), 32)                                          # was: the Stone Maws
        self.assertEqual(c.zone_fight(o, sp, {1434}), 44)                            # the Ironjaws' camp
        zs = c.zones(o, sp, (1434,))
        names = {s[4] for _, s in zs[0]['pts']}
        self.assertEqual(names, {'Thrashtail Basilisk', 'Ironjaw Basilisk'})
        self.assertGreater(zs[0]['n'], zs[1]['n'])
        stone = [z for z in zs if {s[4] for _, s in z['pts']} == {'Stone Maw Basilisk'}]
        self.assertTrue(stone and all(z['n'] <= 4 for z in stone))
        one = {'kind': 'item', 'ids': [o['ids'][0]], 'spots': o['spots']}               # one mob: as before
        self.assertEqual(c.zone_fight(one, sp, {1434}), c.fight_of(one))

    def test_a_background_objective_is_done_with_its_cluster(self):                # JOURNEY-20c (12-04)
        # "if there are quests todo right when i pick them up, my level, right next to the quest giver and nearby ...
        # we should do those first and foremost": the at-level kills beside the giver right after its pickups there;
        # one farther off before the next cluster's work; a higher cluster's pickup at the hub waits for its cluster
        class Flat:
            @staticmethod
            def world(m, x, y):
                return (0, x * 30.0, y * 30.0)

            @staticmethod
            def dist(a, b):
                return ((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5
        c = object.__new__(squire_journey.Compiler)
        c.W = Flat()
        c.needs_first = lambda x: ()
        w = lambda x, y: Flat.world(1436, x, y)                           # noqa: E731

        def st(kind, q, x, y, band, **more):
            return dict({'q': q, 'kind': kind, 'map': 1436, 'w': w(x, y), 'band': band, 'work': 10}, **more)
        near = [(1436, 58.0, 31.0, 5.0, 'Young Goretusk')]                 # 50 yd from Salma
        far = [(1436, 54.1, 9.7, 9.0, 'Murloc Raider')]
        order = [st('pick', 22, 56.4, 30.5, 0),                            # Goretusk Liver Pie at Salma
                 st('pick', 38, 56.4, 30.5, 0),                            # Westfall Stew, the same giver
                 st('pick', 9, 56.0, 31.2, 1),                             # The Killing Fields (15), a higher cluster
                 st('obj', 64, 49.3, 19.3, 0),                             # the Heirloom: the cluster's own stop
                 st('obj', 92745, 30.2, 46.3, 1),                          # the miners (15)
                 st('obj', 22, 58.0, 31.0, 0, bg=True, bgSpots=near),
                 st('obj', 38, 54.1, 9.7, 0, bg=True, bgSpots=far),
                 st('obj', 9, 53.8, 33.4, 1, bg=True, bgSpots=[(1436, 53.8, 33.4, 5.0, 'Harvest Watcher')]),
                 st('turn', 22, 56.4, 30.5, 0), st('turn', 38, 56.4, 30.5, 0), st('turn', 9, 56.0, 31.2, 1)]
        got = [(s['kind'], s['q']) for s in c.place_background(order)]
        self.assertEqual(got[:4], [('pick', 22), ('pick', 38), ('pick', 9), ('obj', 22)])   # beside the giver: at once
        self.assertLess(got.index(('obj', 38)), got.index(('obj', 92745)))   # farther off: before the 15s' work
        self.assertGreater(got.index(('obj', 9)), got.index(('obj', 92745)))  # the 15's kills with the 15s

    def test_a_finished_quest_the_data_lacks_is_turned_in_where_its_npc_ends_it(self):   # JOURNEY-17e (11-30)
        # Farstride on Zephras Isle, "sitting next to a s*** ton of quest turn ins": The Missing Scholar (92850), done in his
        # log, is in no quest list; Fillion Flamebreeze's own record ends it, and the chain after it waited on it
        class Host:
            @staticmethod
            def ask(module, what, *a):
                if what == 'endersOf':
                    return [253285] if a[0] == 92850 else None
                if what == 'npc':
                    return {'map': 2521, 'x': 66.22, 'y': 79.93, 'name': 'Fillion Flamebreeze'} if a[0] == 253285 else None
                return None
        c = object.__new__(squire_journey.Compiler)
        c.host, c.level, c.target = Host(), 13, 15
        c.st = {'raceId': 95, 'classId': 3, 'done': set(), 'log': {92850: {'complete': True, 'title': 'The Missing Scholar'},
                                                                   92851: {'complete': False, 'title': 'Not done'}}}
        c._quests()
        self.assertIn(92850, c.Q)
        self.assertEqual(c.Q[92850]['finish'][:2], (2521, 66.22))
        self.assertEqual(c.Q[92850]['n'], 'The Missing Scholar')
        self.assertNotIn(92851, c.Q)                                      # its objectives unknown: nothing planned
        # a follow-up opens once it is turned in, never before (the game offers it after the turn-in)
        q = {'pg': [], 'p1': [92850], 'ex': [], 'bf': None}
        self.assertFalse(c.prereq_ok(q, set(), c.st['log']))
        self.assertTrue(c.prereq_ok(q, {92850}, {}))

    def test_a_quest_npc_to_recruit_is_a_talk_not_a_fight(self):                     # JOURNEY-22 (11-30 later)
        # Desperate Times: "recruit the Windshapers" (Ayessa Dawnsinger) and "recruit the High Order" (Elaadrin Evengale),
        # filed as kills of level-9999 elites, held the quest as too hard and shut the rest of Zephras Isle's story
        class Host:
            @staticmethod
            def ask(module, what, *a):
                if what == 'objectives':
                    return [{'kind': 'monster', 'name': 'Ayessa Dawnsinger', 'ids': [251968], 'lvl': 9999, 'elite': True,
                             'spots': [{'map': 2521, 'x': 59.1, 'y': 79.8, 'n': 1}]},
                            {'kind': 'monster', 'name': 'Cultist', 'ids': [5], 'lvl': 12,
                             'spots': [{'map': 2521, 'x': 50, 'y': 50, 'n': 1}]}]
                if what == 'npc':
                    return {'map': 2521, 'x': 59.1, 'y': 79.8, 'name': 'Ayessa', 'starts': [1]} if a[0] == 251968 else None
                return None
        c = object.__new__(squire_journey.Compiler)
        c.host = Host()
        e = c._entry(92640, {'n': 'Desperate Times', 'l': 11, 'r': 6})
        talk, kill = e['objs']
        self.assertEqual((talk['kind'], talk['fight'], talk['elite'], talk['oi']), ('talk', None, False, 1))
        self.assertEqual((kill['kind'], kill['oi']), ('monster', 2))
        lq = {'objs': [{'name': 'recruit the windshapers', 'done': True}, {'name': 'cultist slain', 'done': False}]}
        self.assertTrue(c.done_in(lq, 'Ayessa Dawnsinger', 1))                  # by its place in the log
        self.assertFalse(c.done_in(lq, 'Cultist', 2))

    def test_a_chain_is_the_quests_linked_by_their_turn_ins(self):                     # JOURNEY-23 (11-30 later)
        c = object.__new__(squire_journey.Compiler)
        c.raw = [{'id': 1, 'pg': [], 'p1': []}, {'id': 2, 'pg': [], 'p1': [1]}, {'id': 3, 'pg': [2], 'p1': []},
                 {'id': 9, 'pg': [], 'p1': []}]
        c._chains()
        self.assertEqual(c.chain, {1, 2, 3})                                      # 9 leads nowhere: a side quest

    def test_his_zones_chains_are_followed_before_another_zone(self):                 # JOURNEY-23, 24 (11-30 later)
        # "the goal is to complete all of the CHAIN quests in a zone"; "you have to get ALLLLLLll the quests in the area"
        j = self.compile(db_for(level=6, xp=100, done=(783, 7, 33, 15, 18, 21, 54, 47, 60, 61, 62, 5261)))
        zones = [v['zone'] for v in j['visits']]
        self.assertEqual(zones[0], 'Elwynn Forest')
        c = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, 'A', {}),
                                    squire_journey.char_state(db_for(level=6, done=(783, 7, 33, 15, 18, 21, 54, 47, 60, 61, 62, 5261)), ME))
        steps = [s for s in j['visits'][0]['steps'] if s.get('q') in c.chain]
        self.assertTrue(steps)                                                    # its chains lead the visit

    def test_the_zone_page_draws_its_chains_clumps_and_side_quests(self):            # JOURNEY-27 (11-30 later)
        from forever import zone_map
        html, zone = zone_map.build(self.host, db_for(level=4, done=(783, 7, 33)), ME, ZONES)
        self.assertEqual(zone, 'Elwynn Forest')
        self.assertIn('A Threat Within', html)                                  # the first link of Northshire's chain
        self.assertIn('class="chain"', html)
        self.assertIn('class="clump"', html)                                    # Northshire Abbey's givers
        self.assertIn('<h2>Side quests</h2>', html)

    def test_a_worthless_offer_in_his_home_zone_never_empties_the_plan(self):      # JOURNEY-17b, 23 (11-30 later)
        # Farstride in Dalaran: the other side's "In Service of Zephras" (worth nothing) was all his home zone offered,
        # the home rule kept only it, the worth filter then emptied the list: "no quest to plan"
        src = Path(squire_journey.__file__).read_text(encoding='utf-8')
        run = src[src.index('    def run(self):'):]
        self.assertLess(run.index("offers = [o for o in offers if o['score'] > 0]"), run.index('home = [o for o in offers'))

    def test_his_starting_zone_is_known_long_after_he_left_its_levels(self):      # JOURNEY-17d (11-30)
        # at level 13 the plan's own list holds none of the isle's level 1-2 quests: they are counted before that filter
        c = object.__new__(squire_journey.Compiler)
        isle, barrens = 2500, 1413
        c.low_starts = {isle: squire_journey.START_MIN + 5}
        c.raw = [{'id': 1, 'start': (isle, 50, 50), 'r': 10}, {'id': 2, 'start': (barrens, 50, 50), 'r': 10}]
        c.st = {'done': {1}, 'map': isle}
        c._start_zones()
        self.assertIn(isle, c.start_maps)
        self.assertEqual(c.home_start, isle)

    def test_a_quest_with_no_real_fights_goes_by_its_own_level(self):             # JOURNEY-11a (11-30)
        # "if there are no levels of mobs on quests we have to go by the quest level itsself ... you had her pick up a
        # quest that was SEVEN LEVELS ABOVE HER" (My Little Friends, level 35, its specimens level-1 critters, at 28)
        c = object.__new__(squire_journey.Compiler)
        c.memo_fight, c.cap = {}, 2
        critters = {'id': 93176, 'l': 35, 'objs': [{'fight': 1}, {'fight': 1}, {'fight': 1}]}
        self.assertEqual(c.hardest(critters), 35)
        self.assertTrue(c.fights_ok(critters, 28))                          # JOURNEY-30 (11-30 later): no cap, his pick
        c.FIGHT_CAP = True                                                   # the kept cap, switched on
        self.assertFalse(c.fights_ok(critters, 28))
        self.assertTrue(c.fights_ok(critters, 33))
        talk = {'id': 2, 'l': 12, 'objs': []}
        self.assertEqual(c.hardest(talk), 12)                                # no fights at all: its level too
        gnomes = {'id': 3, 'l': 10, 'objs': [{'fight': 8}, {'fight': 1}]}
        self.assertEqual(c.hardest(gnomes), 8)                               # its real fights decide, as before
        self.assertIsNone(c.hardest({'id': 4, 'l': 0, 'objs': []}))

    def test_the_zone_he_is_in_is_finished_first(self):                            # JOURNEY-12 (11-30)
        # "you are having her leave the zone she's in where there are still plenty of quests. stop doing that"
        duskwood = {'m': 1431, 'score': 100, 'xp': 900}                               # three turn-ins left: small
        stv = {'m': 1434, 'score': 120, 'xp': 9000}
        wetlands = {'m': 1437, 'score': 130, 'xp': 9000}
        offers = [duskwood, stv, wetlands]
        big = [stv, wetlands]                                                         # Duskwood under the visit share
        got = squire_journey.Compiler.zone_first(offers, big, 1431)
        self.assertEqual([o['m'] for o in got], [1431, 1437])                         # Duskwood stays; 30% more may come
        self.assertEqual(squire_journey.Compiler.zone_first(offers, big, 1417), big)  # nothing left where he is

    def test_an_optional_objective_of_his_log_is_done(self):                     # QUEST-31 (11-30)
        log = [{'id': 92679, 'title': 'Blood Tithe', 'objs': [
            {'name': 'Find Aamelia Windfield', 'have': 0, 'need': 1},
            {'name': "Listen to Alvarion Windfield's Story (Optional)", 'have': 0, 'need': 1}]}]
        st = squire_journey.char_state(db_for(log=log), ME)
        objs = st['log'][92679]['objs']
        self.assertEqual([o['done'] for o in objs], [False, True])

    def test_a_quest_he_finished_is_never_planned(self):
        j = self.compile(db_for(done=(783, 7)))
        qs = {s.get('q') for v in j['visits'] for s in v['steps']}
        self.assertNotIn(783, qs)
        self.assertNotIn(7, qs)

    def test_a_new_characters_level_table_saved_as_a_list_is_read(self):          # JOURNEY-01c (11-30)
        # a Lua table keyed 1..n is saved as a list: Corwin Farstride's Pace xpMax {[1] = 400, [2] = 900} came as [400, 900]
        # and the app answered "'list' object has no attribute 'items'"
        db = db_for()
        db['modules']['Pace']['chars'][ME]['xpMax'] = [400, 900, 1400]
        db['modules']['Travel']['chars'][ME]['known'] = []
        j = self.compile(db)
        self.assertEqual((j['from']['level'], j['to']), (2, 10))                  # JOURNEY-10a: eight levels ahead (12-02)

    def test_a_map_shortest_path_has_no_box_for_is_placed_by_the_games_box(self):  # DATA-21 (11-30)
        # Corwin Farstride on Zephras Isle (map 2521), Forever's own start isle: "no position for this character yet"
        isle = squire_journey.World(self.host, ZONES, 'A').bounds.get(2521)
        db = db_for()
        c = db['modules']['Characters']['chars'][ME]
        c['map'], c['x'], c['y'] = 2521, 42.7, 24.1
        c['raceId'], c['classId'] = 95, 3                                 # a Skyborne hunter, as Farstride is
        if isle is None:
            with self.assertRaises(ValueError):
                self.compile(db)
        db['modules']['Travel']['account'] = {'bounds': {2521: [2570, -1500.0, 2000.0, 1500.0, 5000.0]}}
        j = self.compile(db)
        self.assertEqual(j['visits'][0]['zone'], 'Zephras Isle')
        steps = [s for v in j['visits'] for s in v['steps']]
        self.assertTrue(steps)
        self.assertTrue(all(s.get('map') in (2521, None) or s['kind'] == 'travel' for s in steps[:5]), steps[:5])

    def test_a_crossing_to_a_continent_of_forevers_own_is_counted_not_looped(self):   # DATA-21 (11-30)
        W = squire_journey.World(self.host, ZONES, 'A', {2521: [2570, -1500.0, 2000.0, 1500.0, 5000.0]})
        a, b = W.world(2521, 50, 50), W.world(1429, 50, 50)
        secs, how = W.leg(a, b, detail=True)
        self.assertEqual(how, ('crossing',))
        self.assertGreaterEqual(secs, squire_journey.CROSSING)

    def test_no_holiday_quest_and_no_visit_worth_nothing(self):                       # JOURNEY-17a, 17b (11-30)
        # "its telling me to run to loch modan right now": the Lunar Festival's Elders (level 60 holiday quests) and
        # Legacy Rewards worth nothing made visits across the world
        j = self.compile(db_for(level=5, xp=100, done=(783, 7, 15, 18, 33, 21, 54)))
        steps = [s for v in j['visits'] for s in v['steps'] if s.get('q', -1) > 0]
        for s in steps:
            self.assertFalse(self.host.ask('Quest data', 'isEvent', s['q']), s)
            q = self.host.ask('Quest data', 'quest', s['q'])
            self.assertFalse((q.get('l') or 0) >= 50 and not q.get('x'), s)

    def test_a_merchants_favor_turn_in_is_never_planned(self):                        # JOURNEY-17f (12-03)
        # "not sure why you are having her pick up crate return? she doesn't have one either"
        self.assertTrue(self.host.ask('Quest data', 'favorQuest', 93862))
        self.assertFalse(self.host.ask('Quest data', 'favorQuest', 7))
        st = squire_journey.char_state(db_for(level=26), ME)
        c = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        self.assertNotIn(93862, c.Q)
        log = [{'id': 93862, 'title': 'Crate Return', 'complete': False, 'objs': []}]
        st = squire_journey.char_state(db_for(level=26, log=log), ME)
        c = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        self.assertIn(93862, c.Q)                                                  # in his log: his

    def test_a_quest_needing_what_nothing_places_is_left_out(self):                     # JOURNEY-38 (12-05)
        # "is there anyway you could have determined this before hand so we didn't just waste our time?": An Apple Treat
        # needs a Thunder Applejack, which no mob, object or vendor in the data gives
        def compiler(**kw):
            db = db_for(level=9, xp=100, **kw)
            st = squire_journey.char_state(db, ME)
            return squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        c = compiler()
        self.assertNotIn(91738, c.Q)
        self.assertEqual(c.skipped[91738]['why'], 'no place known to get Thunder Applejack (JOURNEY-38)')
        self.assertIsNone(c.nowhere(116, self.host.ask('Quest data', 'quest', 116)))   # Dry Times: its drinks are sold
        log = [{'id': 91738, 'title': 'An Apple Treat', 'complete': False, 'objs': []}]
        self.assertIn(91738, compiler(log=log).Q)                                      # in his log: his
        db = db_for(level=9, xp=100)
        db['modules']['Characters']['chars'][ME]['bags'] = {0: {'items': {3: {'item': '247824', 'count': 1}}}}
        st = squire_journey.char_state(db, ME)
        c = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        self.assertIn(91738, c.Q)                                                      # held: it can be turned in

    def test_a_quest_item_a_vendor_sells_is_bought_from_him(self):                      # JOURNEY-38a, 20g (12-13)
        # "all the characters didn't pick up the quest to simply get a bronze tube and turn it in for 2K experience. why
        # has this NEVER been done on my characters": Look To The Stars' Bronze Tube was led to the parts boxes of
        # Westfall and the Barrens, and the quest held for 26 (its own level 25, then its best-level window)
        st = squire_journey.char_state(db_for(level=21), ME)
        c = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        q = c.Q[174]
        o = q['objs'][0]
        self.assertEqual((o['kind'], o['spots'][0][0], o['spots'][0][4]), ('buy', 1431, 'Herble Baubbletump'))
        self.assertIsNone(o['fight'])
        self.assertEqual(c.hardest(q), 20)                                         # offered at 20: no fight at all
        self.assertEqual(c.forced_why(q, 21), 'bought')                            # taken whenever the game offers it
        self.assertIn(174, [x['id'] for x, _ in c.doable_now(21, set(), set(), {})])
        db = db_for(level=21)
        db['modules']['Characters']['chars'][ME].update({'map': 1431, 'x': 75.0, 'y': 46.0})   # Darkshire
        j = self.compile(db)
        steps = [s for v in j['visits'] for s in v['steps'] if s.get('q') == 174]
        self.assertEqual([s['kind'] for s in steps], ['pick', 'obj', 'turn'])
        self.assertEqual((steps[1]['okind'], steps[1]['mobName'], steps[1]['map']), ('buy', 'Herble Baubbletump', 1431))
        self.assertEqual(squire_journey.ROUTE_RULES, 4)                             # JOURNEY-10e: every plan asked again

    def test_a_quest_item_only_the_house_sells_is_bought_there_when_the_quest_pays_for_it(self):   # JOURNEY-38a (12-13)
        def compiler(house, gold=38587):
            db = db_for(level=21)
            if gold:
                db['modules']['Quests']['chars'][ME]['pantry'] = {'goldHour': gold}     # the game's QUEST-11b gold an hour
            st = squire_journey.char_state(db, ME)
            st['house'] = house
            return squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        c = compiler({})
        self.assertEqual(c.skipped[92749]['why'], 'no place known to get Rough Dynamite (JOURNEY-38)')
        c = compiler({4358: (62, 36)})                                             # A Dynamite Plan: 10 at 36c
        self.assertNotIn(92749, c.skipped)
        q = c.Q[92749]
        self.assertTrue(q['objs'][0]['bought'])
        self.assertEqual(c.hardest(q), q['r'])
        self.assertTrue(q['bought'])                                               # (a starting zone's: JOURNEY-17 first)
        self.assertIn(92749, compiler({4358: (2, 36)}).skipped)                        # sold twice in a week: no place
        self.assertIn(92749, compiler({4358: (62, 10 ** 6)}).skipped)                  # dearer than the quest pays
        self.assertIn(92749, compiler({4358: (62, 36)}, gold=None).skipped)            # no gold an hour: nothing bought

    def test_the_house_sales_come_from_the_price_feed_of_his_realm_and_side(self):      # JOURNEY-38a (12-13)
        tmp = Path(tempfile.mkdtemp())
        try:
            (tmp / 'Data').mkdir()
            (tmp / 'Data' / 'PriceData.lua').write_text(
                'local _, FS = ...\nFS.PriceData = {["stamp"]="x",["fields"]={"ref","normal","low7","lastday","trend",'
                '"last","qty","listings","sellers","at","c","sales7"},["markets"]={["US:CAMWOW US2 Realm 3 PvE:Alliance"]='
                '{["4371"]={700,650,598,0,0,0,0,0,0,0,2,50},["2589"]={10,10,false,0,0,0,0,0,0,0,2,0},'
                '["4358"]={36,40,false,0,0,0,0,0,0,0,2,62}},["US:CAMWOW US2 Realm 3 PvE:Horde"]={["4371"]='
                '{900,900,900,0,0,0,0,0,0,0,2,9}}},["candidates"]={}}\n', encoding='utf-8')
            self.assertEqual(squire_journey.house_sales(tmp, 'Corwin Thumpwell-Forever', 'A'),   # Forever: CAMWOW's house
                             {4371: (50, 598), 4358: (62, 36)})
            self.assertEqual(squire_journey.house_sales(tmp, ME, 'H'), {4371: (9, 900)})
            self.assertEqual(squire_journey.house_sales(tmp / 'none', ME, 'A'), {})
        finally:
            shutil.rmtree(tmp, ignore_errors=True)

    def test_a_starting_zones_quests_are_all_taken_before_he_leaves_it(self):           # JOURNEY-17 (11-30)
        # "in a starting zone, i want to do ALL the quests. not just some, ALL."
        st = squire_journey.char_state(db_for(level=3, xp=100, done=(783, 7)), ME)
        W = squire_journey.World(self.host, ZONES, st['side'])
        c = squire_journey.Compiler(self.host, W, st)
        self.assertIn(1429, c.start_maps)                                                  # Elwynn Forest
        self.assertEqual(c.home_start, 1429)
        j = c.run()
        first = j['visits'][0]
        self.assertEqual(first['zone'], 'Elwynn Forest')
        planned = {s.get('q') for v in j['visits'] for s in v['steps']}
        fin = set(st['done']) | {s['q'] for v in j['visits'] for s in v['steps'] if s['kind'] == 'turn'}
        left = [q['id'] for q, inlog in c.doable_now(3, fin, planned, {})
                if c.anchor_of(q, inlog, None) == 1429 and q['id'] not in planned]
        if left:                                       # the next plan's (two levels a plan): he has not left yet
            self.assertEqual({v['zone'] for v in j['visits'] if v['steps'] and v['steps'][0]['kind'] != 'travel'},
                             {'Elwynn Forest'}, left)

    def test_a_new_quest_far_over_him_is_not_right_for_his_level(self):                 # QUEST-17g (11-30)
        st = squire_journey.char_state(db_for(level=5), ME)
        c = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, st['side']), st)
        far = {'id': 96383, 'l': 60, 'new': True, 'prof': None, 'stories': [], 'start': None}
        self.assertIsNone(c.forced_why(far, 5))
        near = dict(far, l=6)
        self.assertEqual(c.forced_why(near, 5), 'new')

    def test_no_position_is_said_not_guessed(self):
        db = db_for()
        c = db['modules']['Characters']['chars'][ME]
        c['map'] = c['x'] = c['y'] = None
        with self.assertRaises(ValueError):
            self.compile(db)

    def test_on_a_map_with_no_box_the_zone_above_places_him(self):              # DATA-23 (11-30 later)
        # "Not planned: ValueError: no position for this character yet": Farstride on map 1463 in Elwynn Forest
        db = db_for(level=5, done=(783, 7, 33))
        c = db['modules']['Characters']['chars'][ME]
        c.update({'map': 1463, 'x': 40.7, 'y': 75.5, 'zone': 'Elwynn Forest'})
        j = self.compile(db)                                                     # the zone's middle, by its name
        self.assertEqual(j['visits'][0]['zone'], 'Elwynn Forest')
        c.update({'zmap': 1429, 'zx': 42.0, 'zy': 65.0})                         # the game's read on the zone above
        st = squire_journey.char_state(db, ME)
        comp = squire_journey.Compiler(self.host, squire_journey.World(self.host, ZONES, 'A', {}), st)
        here, m = comp.start_point()
        self.assertEqual(m, 1429)
        self.assertEqual(here, comp.W.world(1429, 42.0, 65.0))


@unittest.skipUnless(ZONES.is_file(), "Shortest Path's map bounds are on his PC only")
class AnswerTests(SquireCase):
    def test_the_answer_writes_the_journey_and_the_game_follows_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            addon = Path(tmp) / 'ForeverSquire'
            for rel in ('Data/QuestieData.lua', 'Data/TaxiData.lua', 'Plugs/QuestieData.lua', 'Plugs/TaxiData.lua'):
                (addon / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(ADDON / rel, addon / rel)
            log = [{'id': 783, 'title': 'A Threat Within', 'complete': True, 'objs': []}]
            ctx = {'game': str(GAME), 'addon_dir': addon, 'base': Path(tmp)}
            ans = squire_journey.answer({'id': ME + '#3', 'kind': 'journey'}, db_for(log=log), ctx)
            self.assertNotIn('error', ans)
            self.assertGreater(ans['steps'], 5)
            text = (addon / 'Data' / 'Journey.lua').read_text(encoding='utf-8')
            self.assertTrue((Path(tmp) / 'squire-journeys.json').is_file())
        s = self.make(plugs=['QuestieData', 'GuideData', 'TaxiData'])
        s.module(text, name='Data/Journey.lua')
        s.run('fake.me.level = 2; fake.pos = {map = 1429, x = 0.489, y = 0.417}')
        s.run("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}}")
        s.login()
        s.advance(4)
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.frame(3)
        rows = s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual(rows[0]['words'], 'Turn in [1] A Threat Within · Marshal McBride')
        self.assertEqual(s.pyev("NS.ask('Desktop link', 'debug').open"), [])     # it has a journey: nothing asked

    def test_an_answer_that_cannot_be_made_says_why(self):
        ans = squire_journey.answer({'id': ME + '#1'}, {'modules': {}}, {'game': str(GAME), 'addon_dir': ADDON, 'base': None})
        self.assertIn('error', ans)


HER = 'Lenna Marvel-CAMWOW US2 Realm 3 PvE'


def pair_db(my_level=9, her_level=6, her_done=(783, 7), my_done=(783, 7, 15, 18, 33, 21, 54, 47, 60, 61, 62, 83, 85, 86, 88)):
    """His saved file as the leading copy writes it: his own state, and hers as the party link heard it."""
    db = db_for(level=my_level, done=my_done)
    db['modules']['Characters']['chars'][ME].update({'xpMax': 6000, 'x': 42.0, 'y': 65.0})
    db['modules']['Pace']['chars'][ME]['xpMax'] = {lv: 400 + 700 * lv for lv in range(1, 20)}
    db['modules']['Party link'] = {'chars': {ME: {'partner': {
        'name': 'Lenna Marvel', 'key': HER, 'level': her_level, 'xp': 50, 'xpMax': 3600, 'raceId': 1, 'classId': 1,
        'map': 1429, 'x': 42.0, 'y': 65.0, 'log': {}, 'done': list(her_done)}}}}
    return db


@unittest.skipUnless(ZONES.is_file(), "Shortest Path's map bounds are on his PC only")
class PairCompilerTests(unittest.TestCase):
    """The journey for two (squire/spec/party.md, 11-28)."""

    @classmethod
    def setUpClass(cls):
        cls.host = squire_journey.Host(ADDON)

    def compile(self, db):
        return squire_journey.compile_pair(db, ME, ADDON, ZONES, host=self.host)

    def test_it_plans_the_lower_ones_levels_never_above_the_higher_ones(self):
        j = self.compile(pair_db())
        self.assertEqual((j['low'], j['high']), (HER, ME))
        self.assertEqual((j['from']['level'], j['from']['high']['level'], j['to']), (6, 9, 9))   # JOURNEY-10a: catches up
        steps = [s for v in j['visits'] for s in v['steps']]
        self.assertGreater(len(steps), 10)
        for s in steps:
            self.assertIn(s['for'], ('both', 'low', 'high'))                    # JOURNEY-34 (12-02): hers there too
            q = self.host.ask('Quest data', 'quest', s['q']) if s.get('q') else None
            if q and s['for'] != 'high' and not (s['for'] == 'both' and q.get('z') == 12):  # JOURNEY-34f: Elwynn
                self.assertLessEqual(q['l'], 9, s)                              # never above his level
        # JOURNEY-34f (12-07): where they stand, one the higher one's plan takes that the lower one can take is for both
        self.assertEqual({s['for'] for s in steps if s.get('q') == 91724}, {'both'})       # Delicate Instruments, 10
        done_by_her = {783, 7}
        self.assertFalse(done_by_her & {s.get('q') for s in steps})                            # hers finished stay out
        # JOURNEY-36 (12-03): 3 levels apart they are together: a quest he finished and she has not is hers alone, only
        # riding along where it adds little (JOURNEY-36b)
        for s in steps:
            if s.get('q') in (15, 18, 33, 62, 60):
                self.assertEqual(s['for'], 'low', s)
        self.assertTrue(any(s['for'] == 'both' for s in steps))                              # and some for both
        self.assertFalse(any(s['kind'] == 'travel' and s.get('how') == 'teleport' for s in steps))   # JOURNEY-13d

    def test_five_levels_apart_the_lower_one_catches_up(self):                    # JOURNEY-36 (12-03)
        j = self.compile(pair_db(my_level=11, her_level=6))
        steps = [s for v in j['visits'] for s in v['steps']]
        # a quest he finished and she has not is hers, and he helps: 'low'
        mine_done = [s for s in steps if s.get('q') in (15, 18, 33, 62, 60)]
        self.assertTrue(mine_done)
        for s in mine_done:
            self.assertEqual(s['for'], 'low', s)

    def test_together_each_ones_own_quests_ride_along_where_they_add_little(self):   # JOURNEY-36b (12-04)
        # "yes to all your recommendations": "mix in each one's own quests when they add at most 3 minutes to the path,
        # the same limit dungeon pickups use. Most of the speed comes back, and you stay together."
        def by_whom(j):
            out = {}
            for v in j['visits']:
                for s in v['steps']:
                    if (s.get('q') or 0) > 0:
                        out.setdefault(s['for'], set()).add(s['q'])
            return out
        j = self.compile(pair_db())
        got = by_whom(j)
        self.assertTrue(got.get('low', set()) & {62, 85}, got)          # hers he finished: on the path both walk
        self.assertIn(3905, got.get('high', set()), got)                # JOURNEY-34's for him stay his, never hers
        self.assertIn(111, got.get('both', set()), got)     # JOURNEY-34g: Young Lovers turned in together, its next both
        self.assertTrue(got.get('both'))
        self.assertEqual([v['zone'] for v in j['visits']], ['Elwynn Forest'])     # never a visit of their own
        with mock.patch.object(squire_journey.Compiler, 'OWN_ADD', 0):
            alone = by_whom(self.compile(pair_db()))
        self.assertFalse(alone.get('low', set()) & {15, 18, 33, 62, 60, 85}, alone)   # nothing adds 0 s: none ride

    def test_a_profession_quest_is_never_in_the_plan_for_two(self):                 # JOURNEY-36a (12-03)
        c = object.__new__(squire_journey.PairCompiler)
        c.host = self.host
        self.assertTrue(c.prof_quest({'id': 97919}))                    # Camping 101: First Aid
        self.assertTrue(c.prof_quest({'id': 97943}))                    # Camping 101: Fishing
        self.assertFalse(c.prof_quest({'id': 783}))                     # A Threat Within

    def test_her_state_must_have_been_heard(self):
        db = pair_db()
        del db['modules']['Party link']
        with self.assertRaises(ValueError):
            self.compile(db)


@unittest.skipUnless(ZONES.is_file(), "Shortest Path's map bounds are on his PC only")
class PairAnswerTests(SquireCase):
    def test_the_answer_writes_the_journey_for_two_beside_his_own_and_party_follows_it(self):
        with tempfile.TemporaryDirectory() as tmp:
            addon = Path(tmp) / 'ForeverSquire'
            for rel in ('Data/QuestieData.lua', 'Data/TaxiData.lua', 'Plugs/QuestieData.lua', 'Plugs/TaxiData.lua'):
                (addon / rel).parent.mkdir(parents=True, exist_ok=True)
                shutil.copy(ADDON / rel, addon / rel)
            ctx = {'game': str(GAME), 'addon_dir': addon, 'base': Path(tmp)}
            solo = squire_journey.answer({'id': ME + '#1', 'kind': 'journey'}, db_for(level=9, done=(783,)), ctx)
            self.assertNotIn('error', solo)
            ans = squire_journey.answer_pair({'id': ME + '#2', 'kind': 'journey2'}, pair_db(), ctx)
            self.assertNotIn('error', ans)
            self.assertEqual(ans['pair'], squire_journey.pair_key(ME, HER))
            text = (addon / 'Data' / 'Journey.lua').read_text(encoding='utf-8')
            self.assertIn('FS.journeys = ', text)                                  # his own kept beside it
            self.assertIn('FS.journeys2 = ', text)
            self.assertTrue((Path(tmp) / 'squire-journeys2.json').is_file())
        s = self.make(plugs=['QuestieData', 'GuideData', 'TaxiData'])
        s.module(text, name='Data/Journey.lua')
        s.run("fake.me.level = 9; fake.pos = {map = 1429, x = 0.42, y = 0.65}")
        s.run("fake.joinParty('Lenna', 'Marvel', {level = 6, class = {'Warrior', 'WARRIOR', 1}, race = {'Human', 'Human', 1}})")
        s.login()
        s.run("NS.setEnabled('Vendor', false)")            # Vendor's own trips (supplies, repair) are not this test's
        s.advance(4)
        hello = '	'.join(['H', '1', 'WARRIOR', '1', '1', '6', '50', '3600', '1429', '42.0', '65.0', '0', '2', '0', HER, '0'])
        s.fire('CHAT_MSG_ADDON', 'FSQ1', hello, 'PARTY', 'Lenna Marvel')
        s.fire('CHAT_MSG_ADDON', 'FSQ1', 'L	1	1	1	', 'PARTY', 'Lenna Marvel')
        s.fire('CHAT_MSG_ADDON', 'FSQ1', 'D	1	1	1	783,7', 'PARTY', 'Lenna Marvel')
        s.frame(4)
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'Party')
        j = s.pyev("NS.ask('Party', 'debug').journey")
        self.assertEqual((j['source'], j['interim'], j['low']), ('app', False, HER))
        # in Goldshire, a town: no meeting there, the journey's first stop leads, where they meet (QUEST-13m2)
        first = s.pyev("NS.ask('Party', 'journey').steps[1]")
        listed = {r['key']: r['words'] for r in s.pyev("(NS.ask('Director', 'list'))")}
        self.assertEqual(first['map'], 1429)
        self.assertNotIn('meet', listed)
        self.assertEqual(s.ev("NS.ask('Party', 'phase')"), 'go')


if __name__ == '__main__':
    unittest.main()
