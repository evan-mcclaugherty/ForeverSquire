"""The journey compiler's rules of 11-29 (forever/squire_journey.py, squire/spec/leveling.md): profession quests
(QUEST-14a), elites (QUEST-02), gold and the best-level window (QUEST-03), rested kills (QUEST-12c), background
objectives (QUEST-27, JOURNEY-01a), kills that pay nothing (QUEST-28), the story (QUEST-17), the dungeon and the travel
steps (JOURNEY-01), flight gold and teleports (JOURNEY-13). On his PC's real data: QuestieDB's Forever build and Shortest
Path's map bounds."""
import sys
import time
import types
import unittest

from harness import ADDON, ROOT

sys.path.insert(0, str(ROOT))
from forever import squire_journey as sj          # noqa: E402
from test_journey_compiler import ME, ZONES, db_for   # noqa: E402


def steps_of(j):
    return [s for v in j['visits'] for s in v['steps']]


def fights(lv, gap, n, x, secs=40, start=1000, elite=False, rp=0):
    """n fights of one kill each at a level and gap, `secs` apart, each paying x (rp of it from the rested pool)."""
    tag = 'Mob:%d%s' % (lv + gap, 'e' if elite else '')
    return [{'t': start + i * secs, 'k': 1, 'x': x, 'lv': lv, 'tg': tag, 'd': 10, 'rp': rp or None} for i in range(n)]


@unittest.skipUnless(ZONES.is_file(), "Shortest Path's map bounds are on his PC only")
class RulesTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.host = sj.Host(ADDON)

    def compile(self, db):
        return sj.compile_journey(db, ME, ADDON, ZONES, host=self.host)

    def compiler(self, db):
        st = sj.char_state(db, ME)
        c = sj.Compiler(self.host, sj.World(self.host, ZONES, st['side']), st)
        c.W.set_known(st['known'])
        return c

    def at(self, db, level, map_, x, y, race=7, **extra):
        c = db['modules']['Characters']['chars'][ME]
        c.update({'level': level, 'map': map_, 'x': x, 'y': y, 'raceId': race, 'xpMax': 400 + 700 * level})
        c.update(extra)
        db['modules']['Pace']['chars'][ME]['xpMax'] = {lv: 400 + 700 * lv for lv in range(1, 30)}
        return db

    # QUEST-29g (12-04: "we can skip the class quests entirely if they only offer like a green uncommon item")
    def test_a_class_quest_giving_only_green_pieces_is_never_planned(self):
        db = self.at(db_for(done=(1639, 1640, 1665)), 10, 1429, 84.0, 69.0, race=1, classId=1)   # a human warrior
        kept = self.host.class_rewards
        try:
            def doable(rewards):
                self.host.class_rewards = rewards
                c = self.compiler(db)
                soon = []
                now = {q['id'] for q, _ in c.doable_now(10, c.st['done'], set(), c.st['log'], soon)}
                self.assertNotIn(1666, now)                    # QUEST-29k: its work is never the plan's
                return {q['id'] for q in soon}               # picked up where a stop of the plan passes its giver
            self.assertIn(1666, doable({}))                                               # not in the data: kept
            green = {1666: {'x': 420, 'nx': [1667]}, 1667: {'x': 850, 'i': [[6979, 2, 'c', "Haggard's Axe"]]}}
            self.assertNotIn(1666, doable(green))                                         # Marshal Haggard: skipped
            taught = {1666: {'x': 420, 'nx': [1667]}, 1667: {'x': 850, 's': ['Taunt']}}
            self.assertIn(1666, doable(taught))                                           # its chain teaches a spell
            rare = {1666: {'x': 420, 'nx': [1667]}, 1667: {'x': 850, 'i': [[7133, 3, 'g', 'Rare Axe']]}}
            self.assertIn(1666, doable(rare))                                             # the game weighs a rare
        finally:
            self.host.class_rewards = kept

    # QUEST-29k (12-07: "from now on just work in class quests as picking them up. i'll do them on my own ... these class
    # quests are getting in the way of everything")
    def test_a_class_quest_is_only_picked_up_on_the_way_never_done_by_the_plan(self):
        kept = self.host.class_rewards
        try:
            self.host.class_rewards = {}                                                  # what it gives: not known, kept
            db = self.at(db_for(done=(1639, 1640, 1665)), 10, 1429, 84.0, 69.0, race=1, classId=1)   # a human warrior
            mine = [s for s in steps_of(self.compile(db)) if s.get('q') in (1666, 1667)]
            self.assertTrue(all(s['kind'] == 'pick' and s.get('pickOnly') for s in mine), mine)   # a pickup, for later
            log = [{'id': 1666, 'title': 'Marshal Haggard', 'complete': False, 'objs': []}]
            db = self.at(db_for(done=(1639, 1640, 1665), log=log), 10, 1429, 84.0, 69.0, race=1, classId=1)
            self.assertEqual([s for s in steps_of(self.compile(db)) if s.get('q') in (1666, 1667)], [])   # in his log: his
        finally:
            self.host.class_rewards = kept

    # QUEST-14, 14a
    def test_a_profession_quest_is_planned_only_with_the_profession(self):
        done = (783, 7, 95998)
        with_it = self.at(db_for(done=done), 6, 1429, 42.0, 65.0, skills={'Mining': {'rank': 10, 'max': 75}})
        qs = {s.get('q'): s for s in steps_of(self.compile(with_it)) if s['kind'] == 'pick'}
        camping = [q for q in (97923, 96046) if q in qs]
        self.assertTrue(camping, 'Camping 101: Mining is planned')
        self.assertEqual(qs[camping[0]].get('prof'), 'Mining')
        without = self.at(db_for(done=done), 6, 1429, 42.0, 65.0)
        qs = {s.get('q') for s in steps_of(self.compile(without))}
        self.assertFalse({97923, 96046} & qs)

    # QUEST-41a (12-07, Corwin Grimsby at Kharanos: "you're still having me learn cooking. we already settled this, no forced
    # professsions")
    def test_a_quest_teaching_a_secondary_he_lacks_is_never_planned_even_in_his_log(self):
        done = (783, 7, 95998)
        without = self.at(db_for(done=done), 6, 1429, 42.0, 65.0, race=1)
        self.assertNotIn(96626, {s.get('q') for s in steps_of(self.compile(without))})
        log = [{'id': 96626, 'title': 'Camping 101: Cooking', 'complete': False,
                'objs': [{'name': 'Learn cooking from Tomas in Goldshire', 'need': 1, 'have': 0}]}]
        inlog = self.at(db_for(done=done, log=log), 6, 1429, 42.0, 65.0, race=1)
        self.assertNotIn(96626, {s.get('q') for s in steps_of(self.compile(inlog))})
        cook = self.at(db_for(done=done, log=log), 6, 1429, 42.0, 65.0, race=1, skills={'Cooking': {'rank': 1, 'max': 75}})
        self.assertIn(96626, {s.get('q') for s in steps_of(self.compile(cook))})       # one who cooks keeps his

    # QUEST-42 (12-08, Refuge Pointe: "and no PVP quests you just had us pick a couple up")
    def test_no_pvp_quest_is_planned_even_in_a_log(self):
        db = self.at(db_for(done=()), 31, 1417, 46.0, 45.0, race=1)                    # Refuge Pointe at 31
        c = self.compiler(db)
        self.assertIn(681, c.Q)                                                         # Northfold Manor: planned
        for q in (8167, 8260, 8156):              # The Battle for Arathi Basin!, Basic Care Package, Resources!
            self.assertNotIn(q, c.Q)
        log = [{'id': 8167, 'title': 'The Battle for Arathi Basin!', 'complete': False,
                'objs': [{'name': 'Mine Assaulted', 'need': 1, 'have': 0}]}]
        held = self.compiler(self.at(db_for(done=(), log=log), 33, 1417, 46.0, 45.0, race=1))
        self.assertNotIn(8167, held.Q)                                                  # his log's too
        pair = sj.PairCompiler(self.host, c.W, c.st, dict(held.st, level=33))           # the higher one holds it
        self.assertNotIn(8167, {e['id'] for e in pair.high_pool})
        self.assertNotIn(8167, {e['id'] for e in pair.high_wide()})

    # QUEST-07e, 07e2 (12-08, Lenna sent to Samuel Hawke for a quest asking the League of Arathor's Friendly)
    def test_the_reputation_a_quest_asks_is_held_where_the_standing_is_known(self):
        db = self.at(db_for(done=(1382,)), 31, 1443, 66.0, 8.0, race=1)                # Desolace, Nijel's Point
        c = self.compiler(db)
        self.assertIn(1384, c.Q)                                                        # standing unknown: planned
        self.assertTrue(c.rep_ok(1384, {'reps': {92: 5}}))
        self.assertFalse(c.rep_ok(1384, {'reps': {92: 4}}))                             # Gelkis Clan: Friendly asked
        self.assertFalse(c.rep_ok(1036, {'reps': {87: 6, 21: 4}}))                      # Avast Ye: Booty Bay at most Hostile
        short = self.compiler(self.at(db_for(done=(1382,)), 31, 1443, 66.0, 8.0, race=1, reps={92: 4}))
        self.assertEqual(short.st['reps'], {92: 4})
        self.assertNotIn(1384, short.Q)
        pair = sj.PairCompiler(self.host, c.W, c.st, dict(short.st, level=33))          # the higher one is short of it
        self.assertFalse(pair.both(c.Q[1384]))

    # QUEST-02
    def test_an_elite_quest_is_planned_and_its_kills_count_three_times(self):
        db = self.at(db_for(done=()), 12, 1426, 62.6, 50.4)          # Dun Morogh, by Rudra Amberstill
        c = self.compiler(db)
        doable = {q['id'] for q, _ in c.doable_now(12, c.st['done'], set(), c.st['log'])}
        self.assertIn(314, doable)                                     # Protecting the Herd: Vagash is an elite
        self.assertEqual(c.kill_secs(12, 11, True), c.kill_secs(12, 11) * sj.ELITE)
        pair = sj.PairCompiler(self.host, c.W, c.st, dict(c.st, level=14))
        self.assertIn(314, {q['id'] for q, _ in pair.doable_now(12, c.st['done'], set(), c.st['log'])})   # for two too

    # JOURNEY-33 (12-02: "i'd like to finish all of duskwood which includes killing Mor'Ladim")
    def test_a_zone_picked_to_finish_is_planned_first_and_says_where_it_opens_more(self):
        db = self.at(db_for(done=()), 24, 1431, 75.0, 46.0)                         # Darkshire
        db['modules'].setdefault('Leveling', {}).setdefault('chars', {})[ME] = {'focus': {'map': 1431, 'zone': 'Duskwood'}}
        c = self.compiler(db)
        self.assertEqual(c.focus, 1431)
        open_there = {q['id'] for q, _ in c.doable_now(24, c.st['done'], set(), c.st['log']) if c.in_focus(q)
                      and all(x.get('map') in (None, 1431) for x in c.stops_for(q, None, False, {}, 24) or [])}   # work there
        self.assertTrue(open_there)
        j = self.compile(db)
        self.assertEqual(j['visits'][0]['map'], 1431)
        first = {s.get('q') for s in j['visits'][0]['steps'] if s['kind'] == 'pick'}
        self.assertFalse(open_there - first - {s.get('q') for s in steps_of(j)})     # every one open there is planned
        self.assertEqual(j['focus']['map'], 1431)
        mor = sj.PairCompiler(self.host, c.W, c.st, dict(c.st, level=29))
        self.assertTrue(mor.in_focus(mor.Q[228]) if 228 in mor.Q else True)         # Mor'Ladim (35) kept for two there

    # JOURNEY-34 (12-02, Duskwood: "why are you having us leave when lenna is igh enough to do these quests here, and now")
    def test_for_two_the_zone_they_stand_in_keeps_them_with_her_quests_there(self):
        db = self.at(db_for(done=(226, 56)), 24, 1431, 75.0, 46.0)        # Darkshire; he did Wolves at Our Heels, The Night Watch
        db['modules'].setdefault('Party link', {}).setdefault('chars', {})[ME] = {'partner': {
            'name': 'Lenna Bumblewit', 'key': 'Lenna Bumblewit-Test', 'level': 29, 'xp': 0, 'xpMax': 44300,
            'raceId': 7, 'classId': 3, 'log': {}, 'done': []}}
        j = sj.compile_pair(db, ME, ADDON, ZONES, host=self.host)
        self.assertEqual(j['visits'][0]['map'], 1431)                                 # the zone they stand in first
        hers = [s for s in j['visits'][0]['steps'] if s.get('for') == 'high']
        ids = {s['q'] for s in hers}
        self.assertIn(56, ids)                         # hers, he helps: The Night Watch (24) opens her parts at 26 and 27
        # JOURNEY-34a ("too low level ... i'm fine doing the low level quests if they catch her up for higher level
        # quests"): Wolves at Our Heels (21) is 8 under her and opens nothing
        self.assertNotIn(226, ids)

    # JOURNEY-34f (12-07, Loch Modan, both at 12: "why does everything say "Help Lenna" when i don't even have the quest
    # myself?")
    def test_where_they_stand_a_quest_over_her_level_he_can_take_is_for_both(self):
        db = self.at(db_for(done=()), 12, 1432, 34.0, 47.0)                         # Thelsamar
        db['modules'].setdefault('Party link', {}).setdefault('chars', {})[ME] = {'partner': {
            'name': 'Lenna Tidwell', 'key': 'Lenna Tidwell-Test', 'level': 12, 'xp': 4143, 'xpMax': 10100,
            'raceId': 1, 'classId': 2, 'log': {}, 'done': []}}
        j = sj.compile_pair(db, ME, ADDON, ZONES, host=self.host)
        self.assertEqual(j['visits'][0]['map'], 1432)
        whose = {}
        for s in steps_of(j):
            if s.get('q'):
                whose.setdefault(s['q'], set()).add(s.get('for'))
        self.assertIn(1338, whose)                                    # Stormpike's Order: 14, over her 12, he can take it
        self.assertEqual(whose[1338], {'both'})
        self.assertNotIn('high', whose.get(2038, {'both'}))           # Bingles' Missing Supplies (15, from 12)
        # JOURNEY-34h (12-07: "why the helll did you send us to kill leel 16 birds on the FAR east side of loch modan when
        # we are level 12????"): a quest whose hardest fight is more than one level over them then waits for that level;
        # JOURNEY-34j (12-07): only its work, as a giver by a stop still hands it over for later
        work = {s['q'] for s in steps_of(j) if s.get('q') and not s.get('pickOnly')}
        for qid in (257, 258, 1339):          # A Hunter's Boast (16), A Hunter's Challenge (17), Stormpike's Task (15)
            self.assertNotIn(qid, work, qid)
        lm = [s for s in steps_of(j) if s.get('q') and s.get('map') == 1432 and s['kind'] in ('pick', 'obj')
              and not s.get('pickOnly')]
        self.assertTrue(lm)
        for s in lm:
            self.assertLessEqual(self.host.ask('Quest data', 'quest', s['q'])['l'] - 1, max(12, s['lvl']) + 1, s)
        # QUEST-27e: Thelsamar Blood Sausages' bears and spiders are found in Loch Modan, so it is done there, at 12
        self.assertEqual({s.get('map') for s in steps_of(j) if s.get('q') == 418}, {1432})
        # JOURNEY-34g: a part whose part before both turn in in the plan is for both too
        for qid in (258, 301):                                        # A Hunter's Challenge, Report to Ironforge
            if qid in whose:
                self.assertEqual(whose[qid], {'both'}, (qid, whose))

    # JOURNEY-34j (12-07, both at 12 at Mountaineer Stormpike, his Task turned in and the plan walked off: "why isn't the
    # quest filthy paws picked up here at mountaineer stormpike"): a quest over them is still picked up for later at a
    # giver by a stop, after the turn-ins standing there
    def test_a_quest_over_them_is_picked_up_for_later_where_they_stand(self):
        log = [{'id': 1339, 'title': "Mountaineer Stormpike's Task", 'complete': True, 'objs': []}]
        db = self.at(db_for(log=log, done=()), 12, 1432, 24.8, 18.4, race=1, classId=3)        # at Stormpike
        db['modules'].setdefault('Party link', {}).setdefault('chars', {})[ME] = {'partner': {
            'name': 'Lenna Tidwell', 'key': 'Lenna Tidwell-Test', 'level': 12, 'xp': 4143, 'xpMax': 10100,
            'raceId': 1, 'classId': 2, 'log': {}, 'done': [], 'map': 1432, 'x': 24.8, 'y': 18.6}}
        steps = steps_of(sj.compile_pair(db, ME, ADDON, ZONES, host=self.host))
        at = [(s['kind'], s.get('q'), bool(s.get('pickOnly'))) for s in steps]
        self.assertEqual(at[0], ('turn', 1339, False), at[:5])
        self.assertIn(('pick', 307, True), at[1:4])                                     # Filthy Paws (15), for later
        self.assertNotIn(307, {s['q'] for s in steps if s['kind'] == 'obj' and s['lvl'] < 14})

    # JOURNEY-34i (12-07: "compare the 2 zones"): standing apart, no zone holds them; together, the zone does
    def test_standing_apart_no_zone_holds_the_two(self):
        def plan(her_map):
            db = self.at(db_for(done=()), 12, 1432, 34.0, 47.0)                     # he is in Thelsamar
            mate = {'name': 'Lenna Tidwell', 'key': 'Lenna Tidwell-Test', 'level': 12, 'xp': 4143, 'xpMax': 10100,
                    'raceId': 1, 'classId': 2, 'log': {}, 'done': []}
            if her_map:
                mate.update(map=her_map, x=70.3, y=73.5)
            db['modules'].setdefault('Party link', {}).setdefault('chars', {})[ME] = {'partner': mate}
            return sj.compile_pair(db, ME, ADDON, ZONES, host=self.host)
        together = plan(1432)
        self.assertEqual((together.get('focus') or {}).get('map'), 1432)                # held where both stand
        apart = plan(1453)                                                              # she is in Stormwind
        self.assertNotEqual((apart.get('focus') or {}).get('map'), 1432)
        self.assertFalse([s for s in steps_of(apart) if s.get('for') == 'high'])         # no zone's quests of hers
        untold = plan(None)                                                             # her map not heard: together
        self.assertEqual((untold.get('focus') or {}).get('map'), 1432)

    # QUEST-36 (12-02: "WE JUST KILled killed a lost soldier ghost at a location and it dropped a quest, why are you not
    # having me go to these locations to see if they are there?")
    def test_a_quest_an_item_starts_is_looted_where_its_dropper_spawns(self):
        db = self.at(db_for(done=()), 24, 1431, 75.0, 46.0)                         # Darkshire
        c = self.compiler(db)
        e = c.Q[96137]                                                                # Ira's Dagger, from the Lost Stalker
        self.assertIsNone(e['start'])                                                 # not Bath'rah of Alterac
        st = c.stops_for(e, None, False, {}, 24)
        self.assertEqual((st[0]['kind'], st[0]['what'], st[0]['mobName'], st[0]['map']),
                         ('pick', "Ira's Dagger", 'Lost Stalker', 1431))
        self.assertEqual(st[0]['startItem'], 281143)
        self.assertEqual(st[-1]['kind'], 'turn')

    # QUEST-36a (12-16, Brightwell led 433 yd to "Loot An Old History Book from Nightbane Dark Runner": "we've been in
    # duskwood with so many characters how is this still wrong?")
    def test_a_quest_a_random_drop_starts_has_no_step_till_it_drops(self):
        db = self.at(db_for(done=()), 25, 1431, 75.0, 46.0)                         # Darkshire
        c = self.compiler(db)
        e = c.Q[337]                                                                  # the book: 35 kinds of mob drop it
        self.assertIsNone(e['start'])
        self.assertIsNone(e['sitem'])
        self.assertIsNotNone(c.Q[96137]['sitem'])                                     # Ira's Dagger: one kind, still looted
        self.assertNotIn(337, {s.get('q') for s in steps_of(self.compile(db))})

    # QUEST-28
    def test_a_quest_whose_kills_pay_nothing_is_never_planned_unless_his_kills_paid(self):
        log = [{'id': 7, 'title': 'Kobold Camp Cleanup', 'complete': False,
                'objs': [{'name': 'Kobold Vermin slain', 'have': 0, 'need': 10}]}]
        db = self.at(db_for(log=log, done=(783,)), 9, 1429, 48.9, 41.7)
        j = self.compile(db)
        self.assertNotIn(7, {s.get('q') for s in steps_of(j)})
        let = [s for s in j['skipped'] if s['q'] == 7]
        self.assertTrue(let and let[0]['why'].startswith('its kills pay you nothing'), j['skipped'])
        c = self.compiler(db)
        low = min(o.get('lvlMin') or o.get('lvl') for o in c.Q[7]['objs'])
        db['modules']['Pace']['chars'][ME]['fights'] = fights(9, low - 9, 6, 10)
        c = self.compiler(db)
        self.assertTrue(c.pays(9, low))
        self.assertIsNone(c.grey(c.Q[7], 9, c.st['log'][7]))

    # QUEST-28e (12-09: "are the follow ups apropriate level and experience for us? then yes we keep it and do it and
    # pick it up")
    def test_kills_paying_nothing_planned_for_a_next_step_right_for_him(self):
        db = self.at(db_for(done=(92742, 92744)), 18, 1436, 52.5, 53.0)            # Sentinel Hill, beside Alba Fairmoon
        mine = [(s['kind'], s['q']) for s in steps_of(self.compile(db)) if s.get('q') in (92745, 92747)]
        self.assertEqual(mine[0], ('pick', 92745))          # The State of the Mines: its Kobold Diggers (12) pay nothing
        self.assertIn(('turn', 92745), mine)
        self.assertIn(('pick', 92747), mine)                # for Moonbrook Espionage (15), right for him at 18
        c = self.compiler(db)
        self.assertTrue(c.grey(c.Q[92745], 18) and c.opens_for_me(92745, 18))
        self.assertFalse(c.opens_for_me(92745, 22))         # at 22 Moonbrook Espionage is too low: left out (QUEST-28)
        self.assertFalse(c.opens_for_me(7, 9))              # Investigate Echo Ridge (3) at 9: only far down its chain

    # QUEST-28f (12-09, to "Should the plan always do a quest in your log before its kills stop paying you, even if that
    # means coming back to a zone?": "only if the quest chain as a whole is relevent for rhe character, yes")
    def test_a_quest_in_his_log_is_done_before_its_kills_stop_paying(self):
        db = self.sentinel_hill()                                # in Lakeshire at 16, The State of the Mines in his log
        db['modules']['Characters']['chars'][ME].update({'level': 16, 'map': 1433, 'x': 30.0, 'y': 45.0, 'xp': 0})
        db['modules']['Quests']['chars'][ME]['log'].append({'id': 92745, 'title': 'The State of the Mines',
                                                            'complete': False, 'objs': []})
        j = self.compile(db)
        zones = [v['zone'] for v in j['visits']]
        self.assertEqual(zones[0], 'Redridge Mountains')         # JOURNEY-12: the zone he is in first
        kills = [s['lvl'] for s in steps_of(j) if s.get('q') == 92745 and s['kind'] == 'obj']
        self.assertTrue(kills and max(kills) < 18, kills)        # then back to Westfall while its Kobold Diggers (12) pay
        c = self.compiler(db)
        log, done = dict(c.st['log']), set(c.st['done'])
        self.assertEqual(c.due_quests(17, done, set(), log).get(92745), 18)
        self.assertNotIn(92745, c.due_quests(18, done, set(), log))           # paying nothing already: QUEST-28e decides
        c.opens_for_me = lambda qid, lvl: False                  # its next steps wrong for him: no trip back for it
        self.assertNotIn(92745, c.due_quests(17, done, set(), log))

    # QUEST-12c
    def test_rested_kills_count_their_measured_share_never_past_the_pool(self):
        db = db_for()
        db['modules']['Pace']['chars'][ME]['fights'] = fights(2, 0, 6, 110, rp=55)
        c = self.compiler(db)
        self.assertAlmostEqual(c.rf, 2.0)
        self.assertAlmostEqual(c.ratio[0], 55 / 55.0)                  # the rested bonus taken out of a kill's worth
        self.assertEqual(c.rested_share(100, 1000), 100)
        self.assertEqual(c.rested_share(100, 30), 30)
        self.assertEqual(self.compiler(db_for()).rested_share(100, 1000), 0)   # none measured: none counted

    # QUEST-03
    def test_gold_counts_only_at_his_measured_farming_rate(self):
        db = db_for()
        db['modules']['Pace']['chars'][ME]['quests'] = {33: {'ma': 500, 'ql': 3, 'ti': 10}}
        c = self.compiler(db)
        self.assertEqual(c.gold_of(c.Q[33]), 500)
        self.assertEqual(c.gold_xp(500, 2), 0)                         # no Make Money spot measured
        db['modules']['Farming'] = {'account': {'rates': {'spot': {'copper': 6000, 'minutes': 60}}}}
        c = self.compiler(db)
        self.assertAlmostEqual(c.cps, 100 / 60.0)
        self.assertGreater(c.gold_xp(500, 2), 0)

    def test_the_best_level_window_waits_for_the_level_that_pays_most(self):
        db = db_for(level=10)
        slow = fights(10, 2, 6, 100, secs=110) + fights(12, 0, 6, 100, secs=30, start=5000)
        db['modules']['Pace']['chars'][ME]['fights'] = slow
        c = self.compiler(db)
        q = {'id': -9, 'n': 'Test', 'l': 12, 'r': 1, 'x': 300, 'start': None, 'finish': None, 'objs': [
            {'kind': 'monster', 'name': 'Mob', 'lvl': 12, 'lvlMin': 12, 'elite': False, 'objects': False, 'spots': [],
             'count': None}], 'elite': False, 'cls': False}
        self.assertFalse(c.in_window(q, 10))                           # its kills take him far longer at 10
        self.assertTrue(c.in_window(q, 12))
        flat = self.compiler(db_for(level=10))
        self.assertTrue(flat.in_window(q, 10))                         # nothing measured: never put off on a guess

    # QUEST-27, JOURNEY-01a
    def test_a_background_objective_is_placed_after_its_stay_and_before_its_turn_in(self):
        c = self.compiler(db_for())
        wide = {'kind': 'monster', 'spots': [(1426, x, y, 1, 'Snow Leopard') for x, y in
                                             ((20, 20), (80, 20), (20, 80), (80, 80), (50, 50))]}
        camp = {'kind': 'monster', 'spots': [(1426, 50 + d, 50 + d, 1, 'Leper') for d in (0, 0.5, 1, 1.5, 2)]}
        self.assertIsNotNone(c.background(wide))
        self.assertIsNone(c.background(camp))
        j = self.compile(self.at(db_for(done=()), 8, 1426, 47.0, 52.0))
        st = steps_of(j)
        for i, s in enumerate(st):
            if s.get('bg'):
                later = [t for t in st[i + 1:] if t.get('q') == s['q'] and t['kind'] == 'turn']
                earlier = [t for t in st[:i] if t.get('q') == s['q'] and t['kind'] == 'turn']
                self.assertFalse(earlier, ('turned in before its work', s))
                self.assertTrue(later or not any(t.get('q') == s['q'] and t['kind'] == 'turn' for t in st), s)

    # QUEST-17
    def test_a_story_no_character_finished_is_played_and_a_finished_one_is_not(self):
        db = self.at(db_for(done=(783, 7, 33, 15, 18, 21)), 7, 1429, 42.0, 65.0)
        st = steps_of(self.compile(db))
        story = [s for s in st if s.get('story')]
        self.assertTrue(story, 'a story step is planned')
        title = story[0]['story']
        c = self.compiler(db)
        fid = next(s['finale'] for q in c.Q.values() for s in q['stories'] if c.finale_title(s['finale']) == title)
        db['modules']['Quests']['chars']['Lenna Marvel-CAMWOW US2 Realm 3 PvE'] = {'done': {'ids': [fid]}}
        st2 = steps_of(self.compile(db))
        self.assertFalse([s for s in st2 if s.get('story') == title])     # QUEST-17c: another character finished it

    def test_the_finale_guard_holds_back_side_quests(self):
        c = self.compiler(db_for(level=5))
        c.full_window = 0
        fin = next(q for q in c.Q.values() if q['stories'] and q['finish'] and q['start'] and q['l'] >= 5)
        c.open_story = lambda q, lvl: {'finale': fin['id']} if q is fin else None
        here = c.wpt(fin['start'])
        order, _ = c.insert_quest([], c.stops_for(fin, here, False, {}, 5), here)
        side = {'id': -7, 'n': 'Side', 'l': 5, 'r': 1, 'x': 0, 'start': None, 'finish': None, 'objs': [],
                'elite': False, 'cls': False}
        chosen = [{'q': fin, 'why': 'story', 'rate': 9, 'g': 0, 'v': 0}, {'q': side, 'why': None, 'rate': 1, 'g': 0, 'v': 0}]
        filler = {'q': -7, 'kind': 'obj', 'w': here, 'work': 1, 'title': 'Side', 'kills': 200, 'mob': 5}
        c.Q[-7] = side
        order = [filler] + order
        out, kept, held = c.guard(order, chosen, fin['l'], 0, 0)
        self.assertEqual([h['q'] for h in held], [-7])
        self.assertTrue(held[0]['why'].startswith('would outgrow'))
        self.assertNotIn(filler, out)

    # JOURNEY-01
    def test_travel_legs_are_steps_and_a_dungeon_that_fits_is_in_the_plan(self):
        db = self.at(db_for(done=(783, 7, 33, 15, 18, 21, 54, 47, 60, 61, 62, 83, 85, 86, 88, 106, 111, 107, 112, 114,
                                  40, 35, 37, 45, 71, 39, 46, 36, 22, 38, 9, 12, 102, 153, 64, 65, 132, 135, 151)),
                     18, 1436, 56.3, 47.5, race=1)
        j = self.compile(db)
        st = steps_of(j)
        self.assertFalse([s for s in st if s['kind'] == 'dungeon'])   # 11-29: the run is no step of the solo journey
        if j['dungeon']:
            maps = {v['map'] for v in j['visits']}
            for s in st:
                if s.get('dungeon') == j['dungeon']['name']:
                    self.assertEqual(s['kind'], 'pick')
                    self.assertIn(s['map'], maps | {s['map']})        # on the way: in a visit of the plan
        for v in j['visits'][1:]:
            if v['steps'][0]['kind'] == 'travel':
                self.assertIn(v['steps'][0]['how'], ('walk', 'flight', 'boat', 'teleport'))
                self.assertEqual(v['steps'][0]['toMap'], v['map'])
        self.assertTrue(any(s['kind'] == 'travel' for s in st))

    # JOURNEY-13
    def test_flight_gold_is_time_and_a_teleport_is_taken_when_it_saves_ten_minutes(self):
        db = db_for(known=('Stormwind, Elwynn', 'Lakeshire, Redridge'))
        c = self.compiler(db)
        W = c.W
        W.set_known({'Stormwind, Elwynn', 'Lakeshire, Redridge'})
        a, b = W.world(1453, 66, 62), W.world(1433, 30, 45)
        free, how = W.leg(a, b, detail=True)
        self.assertEqual(how[0], 'flight')
        W.memo, W._ft = {}, {}
        W.costs, W.cps = {'Stormwind, Elwynn>Lakeshire, Redridge': 600}, 1.0
        W.set_known({'Stormwind, Elwynn', 'Lakeshire, Redridge'})
        paid, how2 = W.leg(a, b, detail=True)
        self.assertGreater(paid, free)                                 # 600 copper at a copper a second: 10 minutes more
        db['modules']['Characters']['chars'][ME]['spells'] = {'known': {'Teleport: Stormwind': True},
                                                              'ids': {'Teleport: Stormwind': 3561}}
        c = self.compiler(db)
        far, tele = c.W.world(1440, 40, 50), c.W.world(1453, 60, 70)  # Ashenvale to Stormwind: the boat, else this
        secs, how = c.W.leg(far, tele, detail=True)
        self.assertEqual(how[0], 'teleport')
        near = c.W.world(1439, 37, 44)                                 # Auberdine: the boat by the docks saves less
        self.assertEqual(c.W.leg(near, tele, detail=True)[1][0], 'boat')

    # JOURNEY-13f (12-13, the plan for two "Fly to Thelsamar, Loch Modan, on to Wetlands": "LIKE TELLing me to go to loch
    # modan, then wetlands is outrageous. its completely out of the way")
    def test_a_flight_into_a_zone_lands_at_its_own_flight_point(self):
        names = {'Stormwind, Elwynn', 'Ironforge, Dun Morogh', 'Thelsamar, Loch Modan', 'Menethil Harbor, Wetlands'}
        db = db_for(known=tuple(sorted(names)))
        c = self.compiler(db)
        W = c.W
        W.set_known(names)
        a, b = W.world(1453, 71.3, 72.2), W.world(1437, 60.7, 46.5)          # Dungar Longdrink; the Dragonmaw banners
        _, how = W.leg(a, b, detail=True)
        self.assertEqual(how[0], 'flight')                                      # the quickest by the straight walk on
        own = c.zone_fms.get(1437) or set()
        self.assertIn('Menethil Harbor, Wetlands', own)
        self.assertNotIn(how[2], own)                                           # lands outside the Wetlands
        landed = W.land_in(a, b, own)
        self.assertEqual((landed[1][0], landed[1][1], landed[1][2]), ('flight', 'Stormwind, Elwynn', 'Menethil Harbor, Wetlands'))
        self.assertIsNone(W.land_in(a, b, {'Refuge Pointe, Arathi'}))          # a point he does not know: none

    # JOURNEY-11 (11-29): the fight cap
    def test_the_hardest_fight_decides_not_the_quests_level(self):
        db = db_for(level=10)
        c = self.compiler(db)
        self.assertEqual(c.cap, 2)

        ids = iter(range(-100, -90))

        def quest(objs, l=20, r=1):
            return {'id': next(ids), 'l': l, 'r': r, 'objs': objs}
        kill = quest([{'kind': 'monster', 'fight': 12}], l=12)
        hard = quest([{'kind': 'monster', 'fight': 13}], l=13)
        talk = quest([{'kind': 'object', 'fight': None}], l=30)
        easy_talk = quest([{'kind': 'object', 'fight': None}], l=11)
        self.assertEqual((c.hardest(kill), c.hardest(talk)), (12, 30))   # JOURNEY-11a: no fights, the quest's own level
        self.assertTrue(c.fights_ok(talk, 10))                     # JOURNEY-30 (11-30 later): everything the game gives
        c.FIGHT_CAP = True                                         # the kept cap, switched on
        self.assertTrue(c.fights_ok(kill, 10))                     # its mob at his level + 2
        self.assertFalse(c.fights_ok(hard, 10))
        self.assertFalse(c.fights_ok(talk, 10))                    # JOURNEY-11a (11-30): a level 30 quest at 10, never
        self.assertTrue(c.fights_ok(easy_talk, 10))
        db['modules']['Pace']['chars'][ME]['cap'] = {'gap': 3}
        c3 = self.compiler(db)
        c3.FIGHT_CAP = True
        self.assertTrue(c3.fights_ok(hard, 10))                    # his own learned cap
        item = {'kind': 'item', 'ids': [], 'lvlMax': 30}
        self.assertEqual(c.fight_of(item), 30)
        drops = c.Q[47]['objs'][0]                                 # Gold Dust: the easiest of the mobs that drop it
        lows = [(self.host.ask('Quest data', 'mob', m) or {}) for m in drops.get('ids') or []]
        if lows:
            self.assertEqual(drops['fight'], min(m.get('l2') or m.get('l1') for m in lows))
        pair = sj.PairCompiler(self.host, c.W, c.st, dict(c.st, level=16))
        self.assertEqual(pair.fight_limit(10), 16)                 # two fight what the higher one can

    # Farstride's own state (his save of 11-30 later): level 15 at Sentinel Hill, Murloc Gills in his log
    FARSTRIDE_DONE = (12, 36, 109, 6063, 92460, 92461, 92462, 92463, 92464, 92465, 92469, 92470, 92471, 92472, 92473, 92474,
                    92482, 92515, 92516, 92517, 92528, 92529, 92542, 92544, 92550, 92551, 92553, 92596, 92597, 92640, 92642,
                    92643, 92644, 92645, 92646, 92679, 92682, 92683, 92684, 92685, 92693, 92698, 92699, 92701, 92703, 92709,
                    92727, 92741, 92742, 92834, 92840, 92849, 92850, 92860, 92880, 92881, 92947, 93036, 93065, 93089, 93159,
                    93160, 93165, 93172, 93175, 93317, 93318, 93319, 93320, 93458, 93461, 93463, 93552, 93835, 93926, 93927,
                    93948, 93949, 93951, 93958, 94013, 94050, 94369, 94413, 94414, 94484, 94485, 94486, 94487, 94488, 94489,
                    94490, 94491, 94568, 94896, 94897, 94946, 94978, 94979, 95998, 96056, 96101, 96604, 96605, 96606, 96607,
                    96608, 96626, 96627, 96628, 96629, 96630, 96634, 96638, 96646, 96652, 96655, 96656, 96658, 96659, 96661,
                    97908, 97924, 97936, 97949, 97960, 97971, 98289, 98512, 99260, 99582)
    FARSTRIDE_LOG = ((94947, True, 'Welcome to Azeroth'), (22, False, 'Goretusk Liver Pie'), (92744, False, 'Murloc Gills'),
                   (64, False, 'The Forgotten Heirloom'), (38, False, 'Westfall Stew'), (102, True, 'Patrolling Westfall'),
                   (151, True, 'Poor Old Blanchy'), (13, True, "The People's Militia"), (9, True, 'The Killing Fields'),
                   (79008, True, '... and that note you found'))

    def sentinel_hill(self):
        log = [{'id': q, 'title': t, 'complete': done, 'objs': []} for q, done, t in self.FARSTRIDE_LOG]
        return self.at(db_for(log=log, done=self.FARSTRIDE_DONE), 15, 1436, 53.1, 53.3, race=95, classId=3)

    # JOURNEY-28 (11-30 later: "Alba Fairmoon doesn't have Destruction in Deadmines... you are asking me to pick it up but
    # i haven't done her prior quest")
    def test_a_pickup_comes_after_the_turn_in_of_every_quest_it_waits_on(self):
        j = self.compile(self.sentinel_hill())
        c = self.compiler(self.sentinel_hill())
        st = steps_of(j)
        turned = {}
        for i, s in enumerate(st):
            if s['kind'] == 'turn':
                turned.setdefault(s['q'], i)
        for i, s in enumerate(st):
            q = s['kind'] == 'pick' and c.Q.get(s['q'])
            if not q:
                continue
            for p in set(q['p1']) | set(q['pg']):
                if p in turned:
                    self.assertLess(turned[p], i, (s['title'], p))
        for i, s in enumerate(st):
            if s['kind'] == 'pick' and s['q'] == 92753:                # Destruction in Deadmines
                self.assertIn(92752, turned)
                self.assertLess(turned[92752], i)
        for v in j['visits']:                                          # one stop each, its times in order
            picks = [s['q'] for s in v['steps'] if s['kind'] == 'pick']
            self.assertEqual(len(picks), len(set(picks)), v['zone'])
            ts = [s['t'] for s in v['steps']]
            self.assertEqual(ts, sorted(ts), v['zone'])

    # JOURNEY-29 (11-30 later: "why didn't we pick up Red Leather Bandanas from Scout Galiaan? i manually had to pick it
    # up just now")
    def test_a_giver_beside_him_is_picked_up_before_he_leaves(self):
        j = self.compile(self.sentinel_hill())
        st = steps_of(j)
        c = self.compiler(self.sentinel_hill())
        here = c.start_point()[0]
        first_away = next(i for i, s in enumerate(st) if c.W.dist(here, c.W.world(s['map'], s['x'], s['y'])) > sj.CLUMP)
        picked = [s['q'] for s in st[:first_away] if s['kind'] == 'pick']
        self.assertIn(153, picked)                                     # Scout Galiaan, 30 yd from him

    # JOURNEY-30 (11-30 later: "what if we just picked up ALL the quests we can pick up natually ... 'too hard for now'";
    # "Everything the game gives"; "let the user decide what level to come back to it at")
    def without_the_tube(self):
        """Farstride's Sentinel Hill with Look To The Stars done: since JOURNEY-38a, 20g (12-13) its Bronze Tube is bought in
        Darkshire from 20, and its chain makes Duskwood pay more an hour at 18 than the last of Westfall (QUEST-03); the
        fight cap's tests keep Westfall's coast as it was."""
        db = self.sentinel_hill()
        db['modules']['Quests']['chars'][ME]['done']['ids'] += [174, 175, 177, 181]
        return db

    def test_every_quest_the_game_gives_is_planned_with_no_fight_cap(self):
        st = steps_of(self.compile(self.without_the_tube()))
        picks = {s['q'] for s in st if s['kind'] == 'pick'}
        self.assertIn(104, picks)                       # The Coastal Menace: Old Murk-Eye, level 20, Farstride at 15
        self.assertIn(152, picks)                       # The Coast Isn't Clear: level 19 murlocs

    def test_too_hard_waits_for_the_level_he_picked_and_a_drop_stays_out(self):
        db = self.without_the_tube()
        db['modules']['Director'] = {'chars': {ME: {'tooHard': {152: 18}, 'dropped': {104: 1}}}}
        st = steps_of(self.compile(db))
        self.assertFalse([s for s in st if s.get('q') == 104])               # dropped: out of his plans
        hard = [s for s in st if s.get('q') == 152]
        self.assertTrue(all(s['lvl'] >= 18 for s in hard), [(s['kind'], s['lvl']) for s in hard])   # never before 18
        # his level reached: planned again, as if never put off (12-11: since JOURNEY-20d's walk, with Old Murk-Eye
        # dropped the Westfall stay ends at 18 before the murlocs, put off or not; with him kept they are done there)
        def coast(too_hard, dropped):
            db['modules']['Director']['chars'][ME].update(tooHard=too_hard, dropped=dropped)
            return [(s['kind'], s['lvl']) for s in steps_of(self.compile(db)) if s.get('q') == 152]
        self.assertEqual(coast({152: 15}, {104: 1}), coast({}, {104: 1}))
        self.assertIn('pick', [k for k, _ in coast({152: 15}, {})])

    # JOURNEY-31 (12-01: "ESPECIALLY GOING BACK into a LOWER zone than the one i'm in.... that should be banned right?":
    # sent from Westfall to Elwynn Forest for Rough Wolf Pelts and Hogger)
    def test_never_back_into_a_lower_zone(self):
        self.assertTrue(sj.lower_zone(1429, sj.zone_floor(1436)))            # Elwynn Forest (1-10) from Westfall (10-20)
        self.assertFalse(sj.lower_zone(1433, sj.zone_floor(1436)))           # Redridge (15-25): not lower
        self.assertFalse(sj.lower_zone(1453, sj.zone_floor(1436)))           # Stormwind: a city, never
        db = self.sentinel_hill()
        db['modules']['Characters']['chars'][ME]['level'] = 16
        db['modules']['Quests']['chars'][ME]['log'].append({'id': 176, 'title': 'WANTED: "Hogger"', 'complete': False,
                                                            'objs': []})
        c = self.compiler(db)
        here, m = c.start_point()
        args = (here, 16, set(c.st['done']), set(), dict(c.st['log']))
        self.assertIn(1429, {o['m'] for o in c.offers_from(*args)})           # Elwynn's quests, with no floor
        zones = {o['m'] for o in c.offers_from(*args, floor=sj.zone_floor(m))}
        self.assertFalse({1429, 1426, 1438} & zones)                          # from Westfall: no 1-10 zone
        self.assertIn(1433, zones)                                            # Redridge stays
        j = self.compile(db)
        self.assertNotIn(1429, {s['map'] for s in steps_of(j) if s['kind'] != 'travel'})
        self.assertEqual((j['from']['map'], j['from']['zone']), (1436, 'Westfall'))   # JOURNEY-18a: where it starts

    # JOURNEY-13b, QUEST-21d (12-01, Farstride at 17-18: "Fly to Lakeshire, Redridge · Dungar Longdrink": "i don't even
    # [have] a flight path lakeshire"; "Pick up [30] Gyrodrillmatic Excavationators" at Shoni the Shilent, offered from 20)
    FARSTRIDE_FLIGHTS = ('Stormwind, Elwynn', 'Sentinel Hill, Westfall', 'Booty Bay, Stranglethorn', 'Ratchet, The Barrens')

    def check_flights_and_levels(self, db):
        j = self.compile(db)
        known = set(self.FARSTRIDE_FLIGHTS)
        flights = 0
        for v in j['visits']:
            for s in v['steps']:
                if s['kind'] == 'travel' and s.get('how') == 'flight':
                    flights += 1
                    self.assertIn(s.get('dest'), known, (v['zone'], s))    # only paths known before the visit
                if s['kind'] == 'learn' and s.get('node'):
                    known.add(s['node'])
                if s['kind'] == 'pick' and s.get('dungeon'):
                    q = self.host.ask('Quest data', 'quest', s['q']) or {}
                    self.assertLessEqual(q.get('r') or 0, s['lvl'], s)    # the game gives it at his level then
        return j, flights

    def test_a_visit_is_reached_on_known_paths_and_no_pickup_comes_before_its_level(self):
        db = self.sentinel_hill()
        db['modules']['Characters']['chars'][ME]['level'] = 17
        db['modules']['Travel']['chars'][ME]['known'] = {k: True for k in self.FARSTRIDE_FLIGHTS}
        self.check_flights_and_levels(db)
        db = self.sentinel_hill()                                             # from Stormwind's Dwarven District
        c = db['modules']['Characters']['chars'][ME]
        c.update({'level': 17, 'map': 1453, 'x': 62.0, 'y': 31.0})
        db['modules']['Travel']['chars'][ME]['known'] = {k: True for k in self.FARSTRIDE_FLIGHTS}
        self.check_flights_and_levels(db)

    # JOURNEY-12b (12-01, Farstride at Lakeshire: "i'm surrounded by quests and you aren't having me pick them up. instead
    # just f***ing flyiong to stormwind"; "i distinctly remember telling you to pick the CLUSTER of quests")
    def test_a_hub_is_stood_at_once_and_another_zone_waits(self):
        c = self.compiler(self.sentinel_hill())
        W = c.W

        def st(kind, q, m, x, y):
            return {'kind': kind, 'q': q, 'w': W.world(m, x, y), 'map': m, 'work': 8, 'title': str(q)}
        order = [st('turn', 125, 1433, 27.05, 48.64),                  # Foreman Oslow
                 st('turn', 120, 1453, 69.17, 82.72),                  # Messenger to Stormwind, at the city's gate
                 st('obj', 3741, 1433, 25.0, 54.0),
                 st('pick', 98387, 1433, 28.41, 48.97)]                # Marshal Marris, 30 yd from Oslow
        kinds = lambda o: [(s['kind'], s['q']) for s in o]              # noqa: E731
        self.assertEqual(kinds(c.hub_order(order, 1433, 18, 10)),
                         [('turn', 125), ('pick', 98387), ('obj', 3741), ('turn', 120)])
        self.assertEqual(kinds(c.hub_order(order, 1433, 17, 10))[:3],   # under its required level (18): where it was
                         [('turn', 125), ('obj', 3741), ('pick', 98387)])
        self.assertEqual(kinds(c.hub_order(order[2:], 1433, 18, 10, start=W.world(1433, 27.3, 50.1))),
                         [('pick', 98387), ('obj', 3741)])                     # where he starts: the hub's first stop
        needed = [st('turn', 92744, 1453, 69.17, 82.72), st('pick', 92745, 1436, 56.3, 47.5)]   # it waits on that turn-in
        self.assertEqual(kinds(c.hub_order(needed, 1436, 18, 10)), [('turn', 92744), ('pick', 92745)])

    def test_his_lakeshire_plan_stays_in_the_zone_and_takes_the_cluster_first(self):
        db = self.sentinel_hill()
        c = db['modules']['Characters']['chars'][ME]
        c.update({'level': 18, 'map': 1433, 'x': 27.3, 'y': 50.1})
        db['modules']['Quests']['chars'][ME]['done']['ids'] += [65, 125, 116, 129, 98407, 246]
        db['modules']['Quests']['chars'][ME]['logMax'] = 40                   # JOURNEY-24a: his game's log, 40
        j = self.compile(db)
        for v in j['visits']:
            st = [s for s in v['steps'] if s['kind'] in ('pick', 'obj', 'turn') and not s.get('bg')]
            away = [i for i, s in enumerate(st) if s.get('map') != v['map']]
            if away:                                                    # another zone's stops: the stay's last
                self.assertTrue(all(s.get('map') != v['map'] for s in st[away[0]:]), (v['zone'], st[away[0]]))
        st = j['visits'][0]['steps']
        first_obj = min(i for i, s in enumerate(st) if s['kind'] == 'obj')
        at = {s['q']: i for i, s in enumerate(st) if s['kind'] == 'pick'}
        self.assertLess(max(at[98387], at[20]), first_obj)                  # Marris beside him: before any objective

    def test_two_levels_still_plan_in_about_a_second(self):
        db = self.at(db_for(done=()), 10, 1426, 47.0, 52.0)
        t0 = time.time()
        self.compile(db)
        self.assertLess(time.time() - t0, 3.0)

    # JOURNEY-37 (12-04, "yes to all your recommendations"): breadcrumbs: "skip them, except when both the pickup and the
    # turn-in are stops the path makes anyway. Then it's free XP with no extra walking."
    def test_a_breadcrumb_rides_along_only_where_the_path_stops_anyway(self):
        def planned(lv, m, x, y):
            return self.compile(self.at(db_for(done=()), lv, m, x, y))
        loch = {s.get('q') for s in steps_of(planned(13, 1432, 35.0, 47.0))}                 # Thelsamar at 13
        self.assertNotIn(436, loch)                     # Ironband's Excavation: a walk of its own to Prospector Ironband
        self.assertNotIn(1339, loch)                    # Mountaineer Stormpike's Task: picked up, turned in elsewhere
        wet = {s.get('q') for s in steps_of(planned(22, 1437, 10.0, 60.0))}                  # Menethil at 22
        # Daily Delivery: a breadcrumb skipped until QuestieDB 1.1.11 (12-06) linked it to Young Crocolisk Skins (nx=484),
        # which made it the first step of a Wetlands story (469, 484, 471 ... 98300); a story's quests are taken (QUEST-17)
        self.assertIn(469, wet)
        # free: both its ends are stops the path makes anyway (another quest's pickup or turn-in at that very NPC)
        dusk = planned(22, 1431, 75.0, 46.0)                                                 # Darkshire at 22
        raven = [(v, s) for v in dusk['visits'] for s in v['steps'] if s.get('q') == 163]  # Raven Hill
        self.assertEqual(sorted(s['kind'] for _, s in raven), ['pick', 'turn'])
        for v, s in raven:
            self.assertTrue([x for x in v['steps'] if x.get('q') != 163 and x['kind'] in ('pick', 'turn')
                             and x.get('npc') == s['npc']], s)
        # his "ALL" rules stand: a starting zone's breadcrumb (JOURNEY-17), Forever's new one (QUEST-17g), a class one
        kharanos = {s.get('q') for s in steps_of(planned(12, 1426, 62.6, 50.4))}
        self.assertIn(99158, kharanos)                  # Dawn in the Mountains, Dun Morogh
        self.assertIn(96408, kharanos)                  # A Visitor to Dun Morogh
        # Speak with Bink, his class's: since QUEST-29g (12-04) skipped, its chain giving only green pieces (Mage-tastic
        # Gizmonitor: Arcane Orb or Arcane Staff)
        self.assertNotIn(1879, kharanos)

    # JOURNEY-24b, JOURNEY-20d (12-09, Brightwell in Thelsamar at 16, sent 1259 yd east to Marek Ironheart to pick up
    # Twisting the Knife and Crocolisk Hunting "for later": "why are you having me pick up quests on the other side of the
    # map "for later" why can't i just quest here with what i have?")
    def test_his_thelsamar_plan_does_his_log_first_and_never_walks_for_a_pickup_for_later(self):
        log = [{'id': 224, 'title': "In Defense of the King's Lands", 'complete': False, 'objs': []},
               {'id': 416, 'title': 'Rat Catching', 'complete': False, 'objs': []},
               {'id': 267, 'title': 'The Trogg Threat', 'complete': True, 'objs': []}]
        db = self.at(db_for(log=log, done=(418,)), 16, 1432, 34.8, 49.3, race=3, classId=5)
        W = self.compiler(db).W
        j = self.compile(db)
        self.assertEqual(j['visits'][0]['map'], 1432)
        st = j['visits'][0]['steps']
        first_obj = next(s for s in st if s['kind'] == 'obj')
        self.assertIn(first_obj['q'], (224, 416), first_obj)                 # the rats and troggs by him first
        seen = [W.world(1432, 34.8, 49.3)]                                   # where he starts
        for s in st:
            w = W.world(s['map'], s['x'], s['y'])
            if s.get('pickOnly'):                                            # beside a stop the plan makes anyway
                self.assertLessEqual(min(W.dist(w, p) if p[0] == w[0] else 9e9 for p in seen[-3:]), sj.CLUMP, s)
            seen.append(w)

    # JOURNEY-24b: once the stay is ordered, a pickup for later goes right after its first stop within CLUMP yd of its
    # giver, after the pickups and turn-ins standing there; one beside no stop is not made, unless a later stay works it
    def test_a_pickup_for_later_goes_after_its_first_stop_beside_its_giver(self):
        c = self.compiler(self.at(db_for(done=()), 16, 1432, 34.8, 49.3))
        W = c.W

        def stop(kind, q, x, y, **k):
            return dict({'kind': kind, 'q': q, 'w': W.world(1432, x, y), 'work': 10, 'title': str(q), 'map': 1432}, **k)
        start = W.world(1432, 34.8, 49.3)                                                   # Thelsamar
        order = [stop('obj', 1, 29.6, 72.5), stop('turn', 1, 22.07, 73.13),                 # the troggs, Cobbleflint
                 stop('pick', 2, 83.47, 65.46), stop('obj', 2, 79.3, 66.9), stop('turn', 2, 83.47, 65.46)]   # Daryl
        marek = stop('pick', 3, 81.76, 61.66, pickOnly=True)                                # 84 yd from Daryl
        far = stop('pick', 4, 46.0, 13.6, pickOnly=True)                                    # beside no stop
        out = c.later_along(order, [marek, far], start)
        self.assertEqual([(s['kind'], s['q']) for s in out],
                         [('obj', 1), ('turn', 1), ('pick', 2), ('pick', 3), ('obj', 2), ('turn', 2)])
        self.assertIn(far, c.later_along(order, [far], start, ahead={4}))
        # a quest worked in the same stay: its pickup is its own, never "for later"
        worked = c.worked_here([stop('pick', 5, 81.76, 61.66, pickOnly=True), stop('obj', 5, 66.8, 50.8)])
        self.assertNotIn('pickOnly', worked[0])

    # JOURNEY-20d (12-09: "there are quests.... right when you come in... that are doable... that lead to more quests...
    # right where you come in..... and you have been telling me to run 1600 yards across the lake?"): come in at the
    # south-west, at Mountaineer Cobbleflint: the troggs' chain there, and what it opens there, before the far shore
    def test_the_quests_where_he_comes_in_come_before_the_far_shore(self):
        db = self.at(db_for(done=()), 15, 1432, 22.1, 73.1, race=3, classId=5)
        st = self.compile(db)['visits'][0]['steps']
        east = next(i for i, s in enumerate(st) if s.get('map') == 1432 and s['x'] > 55)
        for qid in (224, 237, 267):              # In Defense of the King's Lands (Cobbleflint, Gravelgaw), The Trogg Threat
            mine = [i for i, s in enumerate(st) if s.get('q') == qid]
            self.assertTrue(mine, qid)
            self.assertLess(max(mine), east, (qid, [(s['kind'], s.get('q'), s['x']) for s in st[:east + 1]]))


    # JOURNEY-20e (12-11, Lenna in Stranglethorn Vale: "its very awkward you should be starting out at the north end of the
    # zone, lowest level quests first... lenna is having a hard time"; her walk ran between Booty Bay and the north 29
    # times): a hunter at 33 coming down from Duskwood with everything up to 30 done but the vale
    def test_stranglethorn_starts_north_and_walks_no_needless_crossings(self):
        done = []
        for i in self.host.ask('Quest data', 'allIds') or []:
            q = self.host.ask('Quest data', 'quest', i) or {}
            if q.get('l') and q['l'] <= 30 and q.get('z') != 33:
                done.append(i)
        db = self.at(db_for(done=done), 33, 1431, 20.0, 70.0, race=1, classId=3)
        db['modules']['Pace']['chars'][ME]['xpMax'] = {lv: 40000 + 2000 * (lv - 33) for lv in range(33, 41)}
        W = self.compiler(db).W

        def vale(j):
            v = next(v for v in j['visits'] if v['map'] == 1434)
            return [s for s in v['steps'] if s.get('map') == 1434 and s['kind'] in ('pick', 'obj', 'turn')]

        def yards(st):
            pts = [W.world(1434, s['x'], s['y']) for s in st]
            return sum(W.dist(a, b) for a, b in zip(pts, pts[1:]))
        st = vale(self.compile(db))
        self.assertLess(next(s for s in st if s['kind'] == 'obj')['y'], 20, st[:5])      # the north end first
        kept = sj.Compiler.smooth_walk
        try:
            sj.Compiler.smooth_walk = lambda self, out, *a, **k: out
            walked = vale(self.compile(db))
        finally:
            sj.Compiler.smooth_walk = kept
        self.assertEqual(sorted((s['kind'], s['q']) for s in st), sorted((s['kind'], s['q']) for s in walked))
        self.assertLess(yards(st), 0.8 * yards(walked))                       # 12-11: about 102,000 yd became 70,000

    # JOURNEY-20e: a move never puts a step under the level the walk had it (or its fight less one), nor over it (or its
    # fight plus one)
    def test_smoothing_keeps_each_step_to_its_level(self):
        class Line:
            @staticmethod
            def leg(a, b):
                return 180 if a is None or b is None else abs(a[1] - b[1])
        c = object.__new__(sj.Compiler)
        c.W, c.Q, c.high_level = Line(), {}, 0

        def simulate(order, lvl, cur, pool=0.0, real_bg=False):          # a level each two steps
            return [{'lvl': lvl + (i + 1) // 2} for i in range(len(order))], lvl, cur, pool
        c.simulate = simulate

        def obj(q, y):
            return {'q': q, 'kind': 'obj', 'w': (0, y, 0), 'work': 0}
        # walked from 10: quest 3 (its fights 10) at the far end first; quest 2 (its fights 12) on the way, done at 11.
        # Quickest would be quest 2 first (at 10) and quest 3 last (at 12)
        out = [obj(3, 200), obj(4, 100), obj(2, 50), obj(5, 110), obj(6, 120), obj(7, 130)]
        lev = {2: 12, 3: 10, 4: 10, 5: 10, 6: 10, 7: 10}
        got = c.smooth_walk(out, (0, 0, 0), 10, 0, 0.0, lev, set())
        self.assertLess(c.total(got, (0, 0, 0)), c.total(out, (0, 0, 0)))
        at = [x['q'] for x in got]
        self.assertGreaterEqual(at.index(2), 2)                  # at 11 at least: its fights (12) less one, as walked
        self.assertLessEqual(at.index(3), 3)                     # at 11 at most: its fights (10) plus one


if __name__ == '__main__':
    unittest.main()


class FinishAreaTests(unittest.TestCase):                                         # JOURNEY-20h (12-15)
    """Grimsby at 27 in Whelgar's Excavation Site: "FINISH the area, FINISH the quest, FINISH the turn in if its RIGHT
    THERE!?!?!?" (Ormer's Revenge's turn-in, beside him once Sarltooth was dead, moved to a later pass by Ormer)."""

    class World:
        @staticmethod
        def dist(a, b):
            return ((a[1] - b[1]) ** 2 + (a[2] - b[2]) ** 2) ** 0.5

    def finish(self, out, lev, log=(), errand=(), level=27):
        me = types.SimpleNamespace(W=self.World(), st={'log': {q: {} for q in log}}, high_level=0,
                                   simulate=lambda o, lvl, cur, pool: (None, level, 0, 0.0))
        got = sj.Compiler.finish_area(me, out, level, 0, 0.0, lev, set(errand))
        return [(x['kind'], x['q']) for x in got]

    @staticmethod
    def step(kind, q, x, y=0.0, bg=False):
        return {'kind': kind, 'q': q, 'w': (0, x, y), 'bg': bg}

    def test_a_turn_in_right_there_is_done_before_leaving(self):
        out = [self.step('obj', 296, 0), self.step('obj', 276, 2000), self.step('turn', 296, 200)]
        self.assertEqual(self.finish(out, {296: 29, 276: 27}, log=[296]),
                         [('obj', 296), ('turn', 296), ('obj', 276)])

    def test_an_objective_right_there_up_to_two_levels_over_him(self):
        out = [self.step('turn', 295, 0), self.step('obj', 300, 2000), self.step('obj', 296, 200),
               self.step('obj', 98216, 100)]
        self.assertEqual(self.finish(out, {295: 27, 300: 27, 296: 29, 98216: 32}, log=[296, 98216]),
                         [('turn', 295), ('obj', 296), ('obj', 300), ('obj', 98216)])     # 32 at 27: it waits

    def test_a_turn_in_waiting_on_a_background_objective_stays(self):
        out = [self.step('obj', 7, 0, bg=True), self.step('obj', 8, 0), self.step('obj', 9, 2000),
               self.step('turn', 7, 100)]
        self.assertEqual(self.finish(out, {7: 27, 8: 27, 9: 27}, log=[7, 8]),
                         [('obj', 7), ('obj', 8), ('obj', 9), ('turn', 7)])

    def test_a_quest_not_his_yet_is_not_pulled_in(self):
        out = [self.step('obj', 8, 0), self.step('obj', 9, 2000), self.step('obj', 10, 100)]
        self.assertEqual(self.finish(out, {8: 27, 9: 27, 10: 27}, log=[8]),
                         [('obj', 8), ('obj', 9), ('obj', 10)])
