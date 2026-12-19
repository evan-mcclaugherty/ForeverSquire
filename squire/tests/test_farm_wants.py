"""What the plans want farmed (squire/spec/farming.md): the crafter's routes' gathered parts and the 150 push's "buy then
farm" (Craft routes' `farmWants`, FARM-19, MONEY-22), a short purse at the house (Gold's unpaid material buys gathered
in full, MONEY-22, FARM-19), and a quest's crafts (PROF-22). Each sized to now: two stretches of a route, an hour of its
quickest way (FARM-17)."""
import unittest

from harness import SquireCase, foundation_files
import test_crafting as C
import test_farm as F

# The crafting tests' Alchemy, Silverleaf with no house price (so our own Herbalism is its source, PROF-63), and the
# Drops plug's herb data with its zones (where it grows).
CRAFT_FILES = foundation_files() + ['Plugs/RecipeData.lua', 'Plugs/GuideData.lua', 'Plugs/PriceData.lua', 'Plugs/ItemList.lua',
                                    'Data/FarmData.lua', 'Plugs/FarmData.lua', 'Plugs/QuestieData.lua']
RECIPES = C.RECIPES.replace("['765'] = {8, 8, 500}, ", '')
SETUP = (C.SETUP.replace("{{'Alchemy', 1, 75}}", "{{'Alchemy', 1, 75}, {'Herbalism', 40, 75}}")
         .replace('[2] = {id = 765, count = 20}, ', ''))
QUEST = "{n='Potions for the Front',l=10,i={118},ic={[118]=5}}"


def points(route):
    """A route's points by skill (a list from 1 when it starts at 1)."""
    p = route['perAt']
    return dict(enumerate(p, 1)) if isinstance(p, list) else {int(k): v for k, v in p.items()}


class CraftBase(SquireCase):
    before = None

    def setUp(self):
        s = self.s = self.make(files=list(CRAFT_FILES))
        s.run(RECIPES)
        s.run("NS.QuestieData = {quests = {[99990] = [[" + QUEST + "]]}}")
        s.run(C.ITEMS)
        s.run(SETUP)
        s.run(C.WINDOW)
        if self.before:
            s.run(self.before)
        s.login()
        s.advance(4)
        s.frame(3)
        s.run('fake.openCraft()')
        s.advance(1.6)
        s.frame(2)

    def level(self):
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        self.s.advance(2)
        self.s.frame(3)

    def start(self):
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)

    def farm_wants(self):
        return {w['item']: w for w in self.s.pyev(f"NS.ask('Craft routes', 'farmWants', '{C.ME}')") or []}


class RouteWantTests(CraftBase):
    def test_leveling_mode_asks_for_the_pace_catch_up_only(self):
        # 11-29 (crafting design): out of Crafting Mode a profession behind the legacy pace asks its catch-up's gathered
        # parts, this visit's one stretch; switched off, nothing
        self.level()
        w = self.farm_wants()
        self.assertIn('765', w)
        self.assertIn('behind the legacy pace', w['765']['why'])
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', false)")
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.farm_wants(), {})

    def test_a_part_our_own_gathering_gives_is_asked_for_the_next_two_stretches(self):  # FARM-19
        self.start()
        r = self.s.pyev(f"NS.ask('Craft routes', 'route', '{C.ME}', 'Alchemy')")
        self.assertEqual(r['sources']['765']['how'], 'gather')
        segs = [x for x in r['segments'] if x['to'] > 1]
        end = segs[1]['to']                                                             # two stretches from the skill now
        need = sum(e['raw'].get('765', 0) * e['crafts'] for t, e in points(r).items() if 1 <= t < end)
        w = self.farm_wants()['765']
        self.assertEqual(w['count'], int(-(-need // 1)))
        self.assertIn('Alchemy 1 to %d' % end, w['why'])
        self.assertNotIn('2447', self.farm_wants())                                     # the house's, while the gold covers it
        wants = {x['item']: x for x in self.s.pyev("NS.ask('Farming', 'wants')")}
        self.assertEqual(wants['765']['by'], 'Craft routes')
        self.assertLessEqual(wants['765']['count'], wants['765']['need'])                 # FARM-17: an hour at most

    def test_past_the_accounts_gold_the_push_farms_its_house_parts_in_full(self):     # MONEY-22, FARM-19
        self.start()
        self.s.run('fake.me.money = 200')
        self.s.run("NS.bus.publish('Craft routes.built')")
        w = self.farm_wants()
        self.assertIn('2447', w)                                                         # Peacebloom: house, past the gold
        self.assertIn("past the account's gold", w['2447']['why'])
        r = self.s.pyev(f"NS.ask('Craft routes', 'route', '{C.ME}', 'Alchemy')")
        need = sum(e['raw'].get('2447', 0) * e['crafts'] for t, e in points(r).items() if t < 75)
        self.assertGreaterEqual(w['2447']['count'], int(need) - 20)                       # from the skill now: none bought
        self.assertIn('765', w)


class FarmingForThePushTests(CraftBase):
    def test_farming_on_the_crafting_side_gathers_for_the_push_first(self):          # FARM-50b (11-29)
        self.start()
        # a Silverleaf spot he farmed himself (Farming's own measured spots are a way)
        self.s.run("local f = NS.saved.db().modules['Farming']; f.account = f.account or {}; f.account.spots = {['herb:sl'] = "
                   "{kind = 'herb', name = 'Silverleaf', zone = 'Elwynn Forest', map = 1429, items = {['765'] = 1}, skins = {}, "
                   "timed = 20, secs = 1200, loots = 20, coin = 0, ln = 0, lv = 0, np = 1, sx = 0.4, sy = 0.6}}")
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.s.advance(31)
        self.s.frame(3)
        self.assertEqual((self.s.ev("NS.ask('Director', 'goal')"), self.s.ev("NS.ask('Director', 'mode')")), ('Crafting', 'Farming'))
        first = self.s.pyev("NS.ask('Farming', 'steps')")[0]
        self.assertTrue(first['words'].startswith('Gather ') and 'Silverleaf for the push' in first['words'], first['words'])
        self.assertFalse((self.s.pyev("NS.ask('Director', 'hides')") or {}).get('Job board'))   # its jobs stay
        self.s.run("NS.bus.publish('Companion.switch', 'Leveling')")                 # FARM-50: gold only there
        self.s.advance(31)
        self.s.frame(3)
        words = [r['words'] for r in self.s.pyev("NS.ask('Farming', 'steps')")]
        self.assertFalse(any(w.startswith('Gather ') for w in words), words)
        self.assertTrue((self.s.pyev("NS.ask('Director', 'hides')") or {}).get('Job board'))


class QuestCraftTests(CraftBase):
    before = ("fake.questLog = {{header = true, title = 'Westfall'}, {id = 99990, title = 'Potions for the Front', level = 10, "
              "objs = {{type = 'item', text = 'Minor Healing Potion: 1/5', numRequired = 5, numFulfilled = 1}}}}")

    def test_a_quests_craft_farms_what_nothing_sells(self):                            # PROF-22
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', false)")           # 11-29: else the pace asks too
        self.s.advance(2)
        self.s.frame(3)
        wants = {w['item']: w for w in self.s.pyev("NS.ask('Farming', 'wants')")}
        w = wants['765']                                                                  # 4 potions: 4 Silverleaf, none held
        self.assertEqual((w['need'], w['by']), (4, 'Quests'))
        self.assertIn('For the quest Potions for the Front: 4 Minor Healing Potion to make', w['why'])
        self.assertNotIn('2447', wants)                                                  # Peacebloom: 20 held
        self.assertNotIn('3371', wants)                                                  # a vendor's vial


BUYERS = '''
local _, FS = ...
FS.test = FS.test or {}
local A = FS.module('Buyer A', {})
A:answer('houseBuys', function() return FS.test.a or {} end)
local B = FS.module('Buyer B', {})
B:answer('houseBuys', function() return FS.test.b or {} end)
'''


class PurseTests(SquireCase):
    def setUp(self):
        s = self.s = self.make(plugs=F.PLUGS + ['PriceData'])
        s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + C.MARKET + "'] = {['2770'] = {50, 50, 900}}}}")
        s.module(BUYERS, name='Buyers')
        s.run(F.Base.where + '; fake.skillLines = ' + F.Base.skills + '; ' + F.COPPER + '; fake.me.money = 300')
        s.run('NS.fieldRest = function() return false end')       # OTHER-11e: the gold plan's logic, not where
        s.login()
        s.advance(4)
        s.frame(3)

    def buy(self, a, b):
        self.s.run(f"NS.test.a = {{{{item = '2770', count = {a}, part = true, minutes = 1000000, why = 'a'}}}}; "
                   f"NS.test.b = {{{{item = '2770', count = {b}, part = true, minutes = 1000000, why = 'b'}}}}")
        self.s.run("NS.bus.publish('Characters.bags')")
        self.s.advance(1 + self.s.ev('NS.FIELD_CALM'))                  # 11-30: out of a town a bags rebuild waits (FS.calm)

    def plan(self):
        return {a['id']: a for a in self.s.pyev("NS.ask('Gold', 'plan')") or []}

    def test_a_short_purse_gathers_a_material_and_every_buy_of_it(self):               # MONEY-22, FARM-19
        self.buy(4, 10)                                                                   # 4 fit his 300c, 10 do not
        p = self.plan()
        for id_ in ('house:Buyer A:2770', 'house:Buyer B:2770'):
            self.assertFalse(p[id_]['paid'])
            self.assertTrue(p[id_]['gathered'])
        self.assertFalse(self.s.ev("NS.ask('Gold', 'funded', 'house:Buyer A:2770')"))
        w = self.s.pyev("NS.ask('Farming', 'wants')")[0]
        self.assertEqual((w['item'], w['need'], w['by']), ('2770', 14, 'Gold'))
        self.assertIn('MONEY-22', w['why'])

    def test_what_the_gold_covers_is_bought(self):
        self.buy(1, 1)
        p = self.plan()
        self.assertTrue(p['house:Buyer A:2770']['paid'] and p['house:Buyer B:2770']['paid'])
        self.assertEqual(self.s.pyev("NS.ask('Farming', 'wants')"), [])

    def test_a_material_he_cannot_farm_waits_for_its_gold(self):                       # FARM-18
        self.s.run("fake.items[2772] = {'Iron Ore', 'l', 2, 30, 0, 'Trade Goods', 'Metal', 20, '', 0, 150}; "
                   "NS.PriceData.markets['" + C.MARKET + "']['2772'] = {900, 900, 900}")
        self.s.run("NS.test.a = {{item = '2772', count = 3, part = true, minutes = 1000000, why = 'a'}}")
        self.s.run("NS.bus.publish('Characters.bags')")
        self.s.advance(1 + self.s.ev('NS.FIELD_CALM'))                  # 11-30: out of a town a bags rebuild waits (FS.calm)
        a = self.plan()['house:Buyer A:2772']
        self.assertFalse(a['paid'])
        self.assertIsNone(a.get('gathered'))
        self.assertIn('waits for gold', a['waits'])


if __name__ == '__main__':
    unittest.main()
