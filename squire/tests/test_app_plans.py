"""The app plans, the game follows (OTHER-18, 12-01: "we move crafting to the app the same way", "we need to just stick to
the plan unless something changes"): the crafting routes worked out on the PC from the saved file (forever/squire_plans.py)
are what the game reads at its next load (Data/Plans.lua), and the game builds none of its own while it holds them."""
import sys
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from forever import savedvars, squire_link, squire_plans  # noqa: E402
from harness import ADDON, Squire, SquireCase, toc_field  # noqa: E402
from test_crafting import FILES, ITEMS, ME, RECIPES, SETUP, WINDOW  # noqa: E402

VERSION = toc_field('Version')
ACCOUNT = '12345#1'


def game(saved=None, plans=None):
    s = Squire(files=list(FILES), saved=saved)
    s.run(RECIPES)
    s.run(ITEMS)
    s.run(SETUP)
    s.run(WINDOW)
    if plans:
        s.module(plans, 'Data/Plans.lua')
    s.login()
    s.advance(4)
    s.frame(3)
    return s


def plan_of(s, version=VERSION, keys=(ME,)):
    """The Data/Plans.lua the app would write from this game's routes."""
    craft = s.lua.eval("(NS.ask('Craft routes', 'forApp'))")
    return squire_plans.HEADER + squire_plans.plan_text(s.lua, ACCOUNT, {
        'version': version, 'stamp': 1796100000, 'saved': 1796099990, 'me': ME, 'keys': list(keys), 'craft': craft})


def debug(s):
    return s.pyev("(NS.ask('Craft routes', 'debug'))")


class PlannedOnce:
    """One game that built its routes (the app's run), its saved file and the plan the app writes from it."""
    _cache = None

    @classmethod
    def get(cls):
        if cls._cache is None:
            s = game()
            s.run('fake.openCraft()')
            s.advance(1.6)
            s.frame(2)
            s.advance(3)
            s.frame(3)
            assert ME + '|Alchemy' in (s.pyev("NS.ask('Craft routes', 'routes')") or {})
            cls._cache = {'routes': s.pyev("NS.ask('Craft routes', 'routes')"), 'saved': s.logout(), 'plan': plan_of(s),
                          'old': plan_of(s, version='0.0.1'), 'other': plan_of(s, keys=('Someone Else-Realm',))}
        return cls._cache


class TakesThePlanTests(SquireCase):
    def setUp(self):
        self.once = PlannedOnce.get()
        self.s = game(saved=self.once['saved'], plans=self.once['plan'])

    def test_the_game_takes_the_apps_routes_and_builds_none(self):
        self.assertEqual(self.s.pyev("NS.ask('Craft routes', 'fromApp')")['me'], ME)
        self.assertTrue(self.s.ev("NS.ask('Craft routes', 'built') == true"))
        self.assertEqual(self.s.pyev("NS.ask('Craft routes', 'routes')"), self.once['routes'])
        self.assertIsNone(debug(self.s).get('builds'))                           # no build of its own

    def test_nothing_he_does_in_play_builds_them_again(self):
        # "stick to the plan": a crafting loot, the bank, a skill point, a trainer, a town, a level
        self.s.run("fake.bags[0].items[5] = {id = 2450, count = 5}")
        self.s.fire('BAG_UPDATE_DELAYED')
        for e in ('Characters.profSkills', 'Professions.read', 'Characters.levelUp', 'Characters.bank',
                  'Characters.spells', 'Professions.trainer', 'Bought.changed', 'Travel.town', 'Gear.kept'):
            self.s.run(f"NS.bus.publish('{e}')")
        self.s.advance(5)
        self.s.frame(3)
        self.assertIsNone(debug(self.s).get('builds'))
        self.assertIsNotNone(self.s.pyev("NS.ask('Craft routes', 'fromApp')"))
        self.assertEqual(self.s.pyev("NS.ask('Craft routes', 'routes')"), self.once['routes'])

    def test_what_is_kept_follows_the_bags_at_once(self):
        # PROF-64 between reloads: more Peacebloom looted is kept too (the routes use more than he holds)
        self.s.advance(2)
        self.s.frame(3)
        kept = lambda: {c['item']: c['count'] for c in self.s.pyev(f"NS.ask('Craft routes', 'claims', '{ME}')")}
        self.assertEqual(kept()['2447'], 20)
        self.s.run("fake.bags[0].items[5] = {id = 2447, count = 10}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)
        self.assertEqual(kept()['2447'], 30)

    def test_his_own_switch_still_plans_again(self):
        # "unless something changes": who levels what is his to switch; the game plans that at once
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', false)")
        self.s.advance(3)
        self.s.frame(3)
        self.assertNotIn(ME + '|Alchemy', self.s.pyev("NS.ask('Craft routes', 'routes')") or {})
        self.assertEqual(debug(self.s).get('builds'), 1)
        self.s.run("NS.bus.publish('Characters.profSkills')")                    # and then sticks to that plan
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(debug(self.s).get('builds'), 1)

    def test_a_trainer_taking_a_lesson_out_of_the_plan_plans_again(self):
        # DATA-13b (12-09, Lenna Mendwell: "there is no heavy woolen gloves available at the trainer"): Rogvar's own list
        # asks Alchemy 80 for a lesson the plan learns at 55: "something changes", the game plans that at once
        self.s.run("fake.openTrainer(1386, 'Rogvar', {{'Lesser Healing Potion', 'unavailable', 0, 150, 80, 'Alchemy'}, "
                   "tradeskill = true})")
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(debug(self.s).get('builds'), 1)
        lesson = [l for l in self.s.pyev("NS.ask('Craft routes', 'routes')")[ME + '|Alchemy']['learns']
                  if l['name'] == 'Lesser Healing Potion']
        self.assertTrue(lesson and lesson[0]['at'] >= 80, lesson)

    def test_a_trainer_read_that_keeps_the_plan_builds_nothing(self):
        self.s.run("fake.openTrainer(1386, 'Rogvar', {{'Lesser Healing Potion', 'unavailable', 0, 150, 55, 'Alchemy'}, "
                   "tradeskill = true})")
        self.s.advance(3)
        self.s.frame(3)
        self.assertIsNone(debug(self.s).get('builds'))


class OthersBagsTests(SquireCase):
    """OTHER-18a (12-02, "go on next"): the other characters' bag plans come from the app; the game works none of them
    out, his own still is."""
    def test_anothers_bag_plan_is_the_apps(self):
        s = game()
        s.run("NS.saved.db().modules.Characters.chars['Corwin Tidwell-CAMWOW US2 Realm 3 PvE'] = "
              "{key = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE', name = 'Corwin Tidwell', level = 27, side = 'A', "
              "bags = {[0] = {size = 16, items = {[1] = {item = '2447', count = 7}}}}}")
        s.frame(2)
        craft = s.lua.eval("(NS.ask('Craft routes', 'forApp'))")
        bags = s.lua.eval("(NS.ask('Bags', 'forApp'))")
        tidwell = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
        self.assertIn(tidwell, s.pyev("(NS.ask('Bags', 'forApp'))"))
        plan = squire_plans.HEADER + squire_plans.plan_text(s.lua, ACCOUNT, {
            'version': VERSION, 'stamp': 1796100000, 'saved': 1796099990, 'me': ME, 'keys': [ME, tidwell],
            'craft': craft, 'bags': bags})
        g = game(saved=s.logout(), plans=plan)
        self.assertEqual(g.pyev("(NS.ask('Bags', 'fromApp'))")['n'], 1)
        g.run("""PASSES = {}
            for m in NS.each() do if m.name == 'Bags' then BAGS = m end end
            local orig = BAGS.newPass
            BAGS.newPass = function(key, ...) PASSES[#PASSES + 1] = key; return orig(key, ...) end""")
        w = g.pyev(f"(NS.ask('Bags', 'wants', '{tidwell}'))")
        self.assertEqual(w, s.pyev(f"(NS.ask('Bags', 'wants', '{tidwell}'))"))       # the app's, as worked out there
        g.pyev(f"(NS.ask('Bags', 'lists', '{tidwell}'))")
        g.advance(3)
        self.assertEqual(g.pyev('PASSES') or [], [])                                # none worked out here


class LeavesThePlanTests(SquireCase):
    def test_another_versions_plan_is_left_and_the_game_plans(self):
        once = PlannedOnce.get()
        s = game(saved=once['saved'], plans=once['old'])
        s.run('fake.openCraft()')
        s.advance(3)
        s.frame(3)
        self.assertIsNone(s.pyev("NS.ask('Craft routes', 'fromApp')"))
        self.assertGreaterEqual(debug(s).get('builds') or 0, 1)

    def test_another_accounts_plan_is_left(self):
        once = PlannedOnce.get()
        s = game(saved=once['saved'], plans=once['other'])
        self.assertIsNone(s.pyev("NS.ask('Craft routes', 'fromApp')"))


class PlanFileTests(unittest.TestCase):
    def test_tables_met_twice_stay_one_and_numbers_stay_exact(self):
        s = Squire(files=[])
        s.run("""
            SHARED = {name = 'Fire Oil', src = {map = 1453}}
            BIG = {}
            for i = 1, 400 do BIG[i] = {i = i, half = i / 3} end
            ROOT = {a = SHARED, b = {SHARED, SHARED.src}, third = 1 / 3, big = 2 ^ 40 + 0.5, neg = -7, list = {1, 2, 3},
                    ['end'] = true, [5] = 'five', [1.5] = 'one and a half', words = 'say "hi"\\\\ and\\nnext line \\195\\188',
                    nested = BIG, [true] = 'yes'}
        """)
        text = squire_plans.plan_text(s.lua, ACCOUNT, {'craft': s.lua.eval('ROOT')}, big=100)
        text.encode('ascii')                                                    # the game reads it as plain ASCII
        s.run('FS = {appPlans = {}}')
        s.lua.execute('local f = assert(loadstring(...)); setfenv(f, {FS = FS}); f()', text)
        self.assertTrue(s.ev(f"FS.appPlans['{ACCOUNT}'].craft.a == FS.appPlans['{ACCOUNT}'].craft.b[1]"))
        self.assertTrue(s.ev(f"FS.appPlans['{ACCOUNT}'].craft.b[2] == FS.appPlans['{ACCOUNT}'].craft.a.src"))
        same = s.lua.eval("""function(a, b)
            local function eq(x, y)
                if type(x) ~= 'table' or type(y) ~= 'table' then return x == y end
                for k, v in pairs(x) do if not eq(v, y[k]) then return false end end
                for k in pairs(y) do if x[k] == nil then return false end end
                return true
            end
            return eq(a, b)
        end""")
        self.assertTrue(same(s.lua.eval('ROOT'), s.lua.eval(f"FS.appPlans['{ACCOUNT}'].craft")))


class DeskTests(unittest.TestCase):
    def test_the_app_plans_from_his_saved_file_and_the_game_takes_it(self):
        once = PlannedOnce.get()
        with tempfile.TemporaryDirectory() as tmp:
            sv = Path(tmp) / 'ForeverSquire.lua'
            sv.write_text('ForeverSquireDB = ' + once['saved'], encoding='utf-8')
            db = savedvars.load_file(sv)['ForeverSquireDB']
            self.assertEqual(squire_plans.last_played(db), ME)
            t0 = time.time()
            chunk = squire_plans.plan_account(sv, db, ADDON, ACCOUNT, log=lambda *_: None)
            self.assertIsNotNone(chunk)
            self.assertLess(time.time() - t0, 60)
            target = squire_plans.write_plans(Path(tmp) / 'addon', Path(tmp) / 'base', ACCOUNT, chunk)
            text = target.read_text(encoding='ascii')
        s = game(saved=once['saved'], plans=text)
        taken = s.pyev("NS.ask('Craft routes', 'fromApp')")
        self.assertEqual(taken and taken['me'], ME)
        self.assertIn(ME + '|Alchemy', s.pyev("NS.ask('Craft routes', 'routes')") or {})


class LinkPlansTests(unittest.TestCase):
    """The app's pass plans once for each save and each installed version (an update plans again at once)."""

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        root = Path(self.tmp.name)
        self.game = root / 'game'
        self.base = root / 'base'
        self.base.mkdir()
        sv = self.game / 'WTF' / 'Account' / ACCOUNT / 'SavedVariables'
        sv.mkdir(parents=True)
        (sv / 'ForeverSquire.lua').write_text('ForeverSquireDB = {}\n', encoding='utf-8')
        self.addon = self.game / 'Interface' / 'AddOns' / 'ForeverSquire'
        (self.addon / 'Services').mkdir(parents=True)
        (self.addon / 'Services' / 'CraftRoutes.lua').write_text('-- routes\n')
        self.toc('0.7.500')
        self.calls = []
        self.orig = squire_plans.plan_account
        squire_plans.plan_account = lambda f, db, adir, account, **kw: (self.calls.append(account)
                                                                         or f'FS.appPlans["{account}"] = {{}}\n')

    def tearDown(self):
        squire_plans.plan_account = self.orig
        self.tmp.cleanup()

    def toc(self, version):
        (self.addon / 'ForeverSquire.toc').write_text(f'## Version: {version}\nData\\Plans.lua\n', encoding='utf-8')

    def run_pass(self):
        return squire_link.pass_once(self.game, lambda *_: None, base=self.base)

    def test_once_a_save_and_again_after_an_update(self):
        self.assertIn('crafting planned', self.run_pass())
        self.assertIn(f'FS.appPlans["{ACCOUNT}"]', (self.addon / 'Data' / 'Plans.lua').read_text(encoding='ascii'))
        self.run_pass()
        self.assertEqual(self.calls, [ACCOUNT])                                  # the same save: no second plan
        self.toc('0.7.501')
        self.run_pass()
        self.assertEqual(self.calls, [ACCOUNT, ACCOUNT])                         # the app updated the addon

    def test_an_older_addon_without_the_plans_file_is_never_planned_for(self):
        (self.addon / 'ForeverSquire.toc').write_text('## Version: 0.7.400\n', encoding='utf-8')
        self.run_pass()
        self.assertEqual(self.calls, [])


if __name__ == '__main__':
    unittest.main()
