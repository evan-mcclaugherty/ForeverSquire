"""JOURNEY-18d (12-14: "i don't want to have to make a new leveling path every, single, time, i login or switch
characters that's rediculous"): the app keeps every character's leveling plan current from each save it reads, judged as
the game judges a plan at a login (Leveling.lua needsJourney), so a login or a switch of characters finds its plan
current and asks no Sync."""
import json
import sys
import time
import unittest
from unittest import mock

from harness import ROOT, Squire, SquireCase

sys.path.insert(0, str(ROOT))
from forever import savedvars, squire_journey, squire_link     # noqa: E402
from test_app_link import LinkFolders                            # noqa: E402
from test_leveling_journey import ME, PLUGS                      # noqa: E402

C = {'level': 25, 'map': 1437, 'zone': 'Wetlands', 'at': 1000}


def plan(**kw):
    j = {'stamp': 9000, 'route': squire_journey.ROUTE_RULES, 'to': 30,
         'from': {'level': 25, 'map': 1437, 'zone': 'Wetlands', 'at': 1000}}
    f = kw.pop('frm', None)
    if f:
        j['from'].update(f)
    j.update(kw)
    return j


class JudgedTests(unittest.TestCase):
    def why(self, j, c=None, lv=None):
        return squire_journey.out_of_date(j, dict(C, **(c or {})), lv or {})

    def test_a_current_plan_is_kept(self):
        self.assertIsNone(self.why(plan()))
        self.assertIsNone(self.why(None))                                   # never planned: asked in the game as before
        self.assertIsNone(self.why(plan(frm={'map': None})))               # an older app's plan: not judged

    def test_older_route_rules_and_the_last_level_reached(self):
        self.assertEqual(self.why(plan(route=None)), "it was made before the planner's latest route fixes")
        self.assertEqual(self.why(plan(route=squire_journey.ROUTE_RULES - 1)),
                         "it was made before the planner's latest route fixes")
        self.assertEqual(self.why(plan(), c={'level': 30}), 'the plan reached level 30')

    def test_an_older_save_counts_only_until_the_game_has_loaded_the_plan(self):
        self.assertIn('older save (level 24)', self.why(plan(frm={'level': 24})))
        # JOURNEY-10a: once loaded, a level up alone asks nothing
        self.assertIsNone(self.why(plan(frm={'level': 24}), lv={'judged': '9000|b'}))
        self.assertIn('this character is in Duskwood', self.why(plan(), c={'map': 1431, 'zone': 'Duskwood'}))
        # JOURNEY-18b: a plan made within 15 minutes of its save (a Sync's) is never stale by its zone
        self.assertIsNone(self.why(plan(stamp=1500), c={'map': 1431, 'zone': 'Duskwood'}))
        self.assertIsNone(self.why(plan(), c={'map': 1431, 'instance': True}))

    def test_the_zone_he_finishes_opening_more(self):                       # JOURNEY-33
        j = plan(focus={'map': 1437, 'zone': 'Wetlands', 'next': 25})
        self.assertEqual(self.why(j, lv={'focus': {'map': 1437}}), 'Wetlands opens more at level 25')
        self.assertIsNone(self.why(j, lv={'focus': {'map': 1431}}))

    def test_a_quest_set_aside_after_the_plan_was_made(self):                # JOURNEY-30d (12-15)
        # "when is it going to move me out of wetlands": Death to the Dragonmaw put off to 30 on a plan that did it at 28
        steps = [{'kind': 'obj', 'q': 98291, 'title': 'Death to the Dragonmaw', 'lvl': 25},
                 {'kind': 'turn', 'q': 98291, 'title': 'Death to the Dragonmaw', 'lvl': 26}]
        j = plan(visits=[{'map': 1437, 'steps': steps}])
        self.assertIsNone(squire_journey.out_of_date(j, C, {}, {}))
        hard = {'tooHard': {98291: 27}}
        self.assertEqual(squire_journey.out_of_date(j, C, {}, hard),
                         'you set Death to the Dragonmaw aside after it was made')
        self.assertIsNone(squire_journey.out_of_date(j, C, {}, {'tooHard': {98291: 25}}))   # its level came
        self.assertIsNone(squire_journey.out_of_date(j, C, {}, hard, {'done': {'ids': [98291]}}))
        later = plan(visits=[{'map': 1437, 'steps': [dict(s, lvl=27) for s in steps]}])
        self.assertIsNone(squire_journey.out_of_date(later, C, {}, hard))  # the plan already waits for 27
        self.assertEqual(squire_journey.out_of_date(j, C, {}, {'dropped': {98291: 1}}),
                         'you set Death to the Dragonmaw aside after it was made')

    def test_a_zone_put_off_reaching_its_level(self):                       # JOURNEY-33b (12-16)
        # "ask when i want to come back": Duskwood put off to 25 on a plan made at 24 (the game loaded it at 24)
        made = plan(frm={'level': 24})
        lv = {'judged': '9000|b', 'skipZones': {1431: {'zone': 'Duskwood', 'til': 25}}}
        self.assertEqual(self.why(made, lv=lv), 'Duskwood is back at level 25')
        self.assertEqual(self.why(made, lv={'judged': '9000|b', 'zoneBack': {1431: {'zone': 'Duskwood', 'til': 25}}}),
                         'Duskwood is back at level 25')                      # the game took the mark off already
        self.assertIsNone(self.why(plan(), lv=lv))                           # a plan made at 25 has it
        self.assertIsNone(self.why(made, lv={'judged': '9000|b', 'skipZones': {1431: {'zone': 'Duskwood', 'til': 26}}}))
        self.assertIsNone(self.why(made, lv={'judged': '9000|b', 'skipZones': {1431: 'Duskwood'}}))   # till taken back


SAVE = ('{modules = {Characters = {chars = {["Corwin Grimsby-Forever"] = {level = %d, map = 1437, zone = "Wetlands", at = 1000}, '
        '["Corwin Idlewood-Forever"] = {level = 34, map = 1453, zone = "Stormwind City", at = 2000}}}, '
        'Leveling = {chars = {["Corwin Idlewood-Forever"] = {judged = "9500|b"}}}}}')


class AppKeepsTests(unittest.TestCase):
    def setUp(self):
        self.f = LinkFolders()
        self.addCleanup(self.f.tmp.cleanup)
        self.f.install()
        store = {'Corwin Grimsby-Forever': plan(route=None),
                 'Corwin Idlewood-Forever': plan(stamp=9500, to=40, frm={'level': 34, 'map': 1453, 'at': 2000})}
        (self.f.base / 'squire-journeys.json').write_text(json.dumps(store), encoding='utf-8')
        self.asked = []

        def answer(request, db, ctx):
            self.asked.append(request['id'])
            return {'error': 'no Shortest Path here'} if self.fail else {'stamp': 1, 'seconds': 0.1}
        self.fail = False
        p = mock.patch.object(squire_journey, 'answer', answer)
        p.start()
        self.addCleanup(p.stop)

    def save(self, level=25, ago=100):
        self.f.save(SAVE % level, mtime=time.time() - ago)

    def test_a_plan_the_game_would_ask_again_is_made_at_the_save(self):
        self.save()
        did = self.f.run()
        self.assertEqual(self.asked, ['Corwin Grimsby-Forever#kept'])      # Idlewood's plan is current: left alone
        self.assertIn('1 leveling plans kept current', did)
        self.assertTrue(any('planned Corwin Grimsby-Forever again' in line and 'route fixes' in line
                            for line in self.f.logged), self.f.logged)

    def test_tried_once_for_a_characters_state(self):
        self.fail = True
        self.save(ago=100)
        self.f.run()
        self.save(ago=50)                                                   # another save, Grimsby as he was
        self.f.run()
        self.assertEqual(self.asked, ['Corwin Grimsby-Forever#kept'])
        self.save(level=26, ago=10)                                         # Grimsby changed: tried again
        self.f.run()
        self.assertEqual(len(self.asked), 2)

    def test_a_quest_set_aside_plans_again_once(self):                        # JOURNEY-30d (12-15)
        store = {'Corwin Grimsby-Forever': plan(visits=[{'map': 1437, 'steps': [
            {'kind': 'obj', 'q': 98291, 'title': 'Death to the Dragonmaw', 'lvl': 25}]}])}
        (self.f.base / 'squire-journeys.json').write_text(json.dumps(store), encoding='utf-8')
        marks = SAVE[:-2] + ', Director = {chars = {["Corwin Grimsby-Forever"] = {tooHard = {[98291] = 27}}}}}}'
        self.f.save(marks % 25, mtime=time.time() - 100)
        self.f.run()
        self.assertEqual(self.asked, ['Corwin Grimsby-Forever#kept'])
        self.assertTrue(any('Death to the Dragonmaw aside' in line for line in self.f.logged), self.f.logged)
        store['Corwin Grimsby-Forever']['stamp'] = 1                       # the app's plan came back still with it
        (self.f.base / 'squire-journeys.json').write_text(json.dumps(store), encoding='utf-8')
        self.f.save(marks % 25, mtime=time.time() - 50)
        self.f.run()
        self.assertEqual(self.asked, ['Corwin Grimsby-Forever#kept'])     # its best: not again


VISITS = [{'map': 1429, 'zone': 'Elwynn Forest', 'lvlIn': 2, 'lvlOut': 3, 'mins': 30, 'steps': [
    {'kind': 'turn', 'q': 783, 'title': 'A Threat Within', 'who': 'Marshal McBride', 'npc': 197, 'map': 1429, 'x': 48.92,
     'y': 41.61, 't': 20, 'lvl': 2},
    {'kind': 'obj', 'q': 7, 'title': 'Kobold Camp Cleanup', 'what': 'Kobold Vermin', 'okind': 'monster', 'bg': True,
     'mobName': 'Kobold Vermin', 'map': 1429, 'x': 50, 'y': 36.8, 't': 400, 'lvl': 2},
    {'kind': 'turn', 'q': 7, 'title': 'Kobold Camp Cleanup', 'who': 'Marshal McBride', 'npc': 197, 'map': 1429,
     'x': 48.92, 'y': 41.61, 't': 500, 'lvl': 3},
    {'kind': 'pick', 'q': 47, 'title': 'Gold Dust Exchange', 'who': 'Remy Two Times', 'npc': 241, 'map': 1429, 'x': 42.1,
     'y': 67.3, 't': 900, 'lvl': 3, 'elite': True}]}]


class LoginTests(SquireCase):
    """The game at a login: a plan the app made from the save he logged out with asks nothing; the plan it replaced
    asked a Sync."""
    SETUP = 'fake.me.level = 2; fake.me.xp = 100; fake.me.xpMax = 400; fake.pos = {map = 1429, x = 0.4892, y = 0.4170}'

    def session(self, saved, store):
        s = Squire(saved=saved, plugs=PLUGS, ui=True, start=None, before=self.SETUP)
        s.run(self.SETUP)
        s.run("fake.npc(197, 'Marshal McBride')")
        s.module(squire_journey.journey_lua(store), name='Data/Journey.lua')
        s.login()
        s.advance(4)
        s.frame(2)
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.fire('QUEST_LOG_UPDATE')
        s.frame(3)
        return s

    def asked(self, s):
        return s.pyev("NS.ask('Leveling', 'debug')").get('askedWhy')

    def syncs(self, s):
        return [n for n in s.pyev('NS.needs.list()') or [] if n['key'] == 'sync']

    def test_the_apps_plan_from_his_logout_asks_nothing_at_the_next_login(self):
        first = Squire(plugs=PLUGS, ui=True, before=self.SETUP)             # a session that never looked at a plan
        first.run(self.SETUP)
        first.login()
        first.advance(2)
        saved = first.logout()
        db = savedvars.load_text('ForeverSquireDB = ' + saved)['ForeverSquireDB']
        st = squire_journey.char_state(db, ME)
        old = {'stamp': 25, 'to': 4, 'from': {'level': 2, 'xp': 100, 'map': 1429, 'zone': 'Elwynn Forest', 'at': st['at']},
               'visits': VISITS}                                            # under no route rules: the game asks again
        s = self.session(saved, {ME: old})
        self.assertEqual(self.asked(s), "it was made before the planner's latest route fixes")
        self.assertTrue(self.syncs(s))
        # the app's plan from that save, made long after it (no Sync's): judged current at the login
        kept = {'stamp': int(st['at']) + 5000, 'route': squire_journey.ROUTE_RULES, 'to': 4, 'visits': VISITS,
                'from': {'level': st['level'], 'xp': 100, 'map': st['map'], 'zone': 'Elwynn Forest', 'at': st['at']}}
        self.assertIsNone(squire_journey.out_of_date(kept, db['modules']['Characters']['chars'][ME], {}))
        s = self.session(saved, {ME: kept})
        self.assertIsNone(self.asked(s))
        self.assertFalse(self.syncs(s))
        self.assertEqual(s.pyev('NS.errors') or [], [])


if __name__ == '__main__':
    unittest.main()
