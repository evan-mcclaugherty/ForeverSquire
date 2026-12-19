"""Fishing and cooking as money makers (FARM-26, squire/spec/farming.md): fishing estimates from the data's pools in
waters his Fishing lands every catch in and from his own catches too few to measure, at his own catch pace once it is
measured; cooking to sell only on the sales our own scans saw (AH-59c, buys-need-sales-proof), with PROF-42, 43, 43a's
numbers, made in a city from what he holds."""
import unittest

from harness import SquireCase, foundation_files
import test_crafting as C
import test_farm as F


class FishBase(F.Base):
    skills = "{{'Fishing', 230, 300}}"

    def estimates(self):
        return {r['label']: r for r in self.s.pyev("NS.ask('Fishing', 'farmSpots', NS.game.me())") or []}

    def catch(self, i, money=0, secs=None):
        s = self.s
        s.run("fake.fishing = true; fake.loot = {{id = 6358, name = 'Oily Blackmouth', count = 1}}")
        s.fire('LOOT_OPENED')
        s.run(f'fake.me.money = fake.me.money + {money}; fake.loot = {{}}')
        s.fire('LOOT_CLOSED')
        s.run('fake.fishing = false')
        if secs:
            s.advance(secs, dt=1)


class PoolTests(FishBase):
    def test_the_pools_in_waters_he_lands_are_estimates(self):                            # FARM-26
        e = self.estimates()
        self.assertIn('Fish Oily Blackmouth School in Darkshore', e)                     # Darkshore's water: 75
        self.assertNotIn('Fish Oily Blackmouth School in Tanaris', e)                    # Tanaris: 300, over his 230
        self.assertNotIn('Fish School of Deviate Fish in The Barrens', e)                # the other side's land
        spots = {r['label']: r for r in self.s.pyev("NS.ask('Farming', 'spots')") if r['kind'] == 'fish'}
        self.assertTrue(spots['Fish Oily Blackmouth School in Darkshore']['estimate'])   # marked as one (FARM-10)
        where = [w['text'] for w in self.s.pyev("NS.ask('Farming', 'where', '6358', 10)")]
        self.assertIn('Fish Oily Blackmouth School in Darkshore', where)

    def test_his_own_catches_set_the_pace_and_his_unmeasured_water(self):
        before = self.estimates()['Fish Oily Blackmouth School in Darkshore']['perHour']
        for i in range(6):
            self.catch(i, secs=40)                                                        # a catch every 40 s, not 20
        e = self.estimates()
        self.assertAlmostEqual(e['Fish Oily Blackmouth School in Darkshore']['perHour'], before / 2, delta=before * 0.05)
        self.assertNotIn('Fish in Elwynn Forest', e)                                      # measured: Farming's own now
        mine = [r for r in self.s.pyev("NS.ask('Farming', 'spots')") if r['key'] == 'fish:0:Elwynn Forest']
        self.assertEqual(mine[0]['measured'], 'loot')

    def test_two_catches_are_an_estimate_from_his_own_water(self):
        self.catch(1, money=50, secs=30)
        self.catch(2, money=50)
        e = self.estimates()['Fish in Elwynn Forest']
        self.assertEqual((e['kind'], e['catches']), ('fish', 2))
        self.assertGreater(e['perHour'], 0)


COOK_PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay', 'sales7', 'sold7', 'soldDays', 'soldP'}, markets = {['"
               + C.MARKET + "'] = {['6290'] = {300, 300, 1000, %s, 70, 5, 300}, ['6291'] = {20, 20, 500}}}}")
FISH = ("fake.items[6290] = {'Brilliant Smallfish', 'l', 1, 5, 0, 'Consumable', 'Food', 20, '', 0, 1, 0, 5}; "
        "fake.items[6291] = {'Raw Brilliant Smallfish', 'l', 1, 5, 0, 'Trade Goods', 'Meat', 20, '', 0, 1, 7, 8}")
WINDOW = ("fake.craft.prof = {name = 'Cooking', id = 185, skill = 50, max = 75}; fake.craft.ids = {7751}; "
          "fake.craft.recipes = {[7751] = {name = 'Brilliant Smallfish', item = 6290, diff = 2, reagents = {{6291, 1}}}}")
FILES = foundation_files() + ['Plugs/RecipeData.lua', 'Plugs/GuideData.lua', 'Plugs/PriceData.lua', 'Plugs/ItemList.lua']


class CookBase(SquireCase):
    sales = 30

    def setUp(self):
        s = self.s = self.make(files=list(FILES))
        s.run(C.RECIPES)
        s.run(COOK_PRICES % self.sales)
        s.run(C.ITEMS)
        s.run(FISH)
        s.run(C.SETUP.replace("{{'Alchemy', 1, 75}}", "{{'Cooking', 50, 75}}")
              .replace('[3] = {id = 3371, count = 20}', '[3] = {id = 6291, count = 7}'))
        s.run(WINDOW)
        s.login()
        s.advance(4)
        s.frame(3)
        s.run('fake.openCraft()')
        s.advance(1.6)
        s.frame(2)

    def row(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Professions' and n['key'] == 'craft:Fishing:cook:6290':
                return n['need']


class CookTests(CookBase):
    def test_a_dish_our_scans_saw_sell_is_cooked_to_sell(self):                          # FARM-26, PROF-42, 43
        d = self.s.pyev("NS.ask('Fishing', 'cookToSell')")[0]
        self.assertEqual((d['item'], d['net'], d['parts'], d['profit']), ('6290', 285, 20, 265))   # 300 less the 5%
        self.assertEqual(d['batch'], 2)                                                   # a fifth of 10 a day
        self.assertEqual(self.row()['words'], 'Make 2 Brilliant Smallfish')               # in a city, on his press
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Fishing', 'claims')")}
        self.assertIn('sell', claims['6291']['never'])                                    # its fish kept for it
        board = self.s.pyev("NS.ask('Farming', 'board')")
        self.assertEqual(board['cooks'][0]['name'], 'Brilliant Smallfish')

    def test_crafting_mode_holds_it(self):                                                 # PROF-41b
        # 11-29: switched on as he does (account-wide); with no legacy push in this world it ends itself once the routes
        # are worked out (JOURNEY-06a), so it is asked while on
        self.s.run("NS.setSetting('Crafting', 'on', true)")
        self.assertTrue(self.s.ev("NS.ask('Crafting', 'on')"))
        self.assertEqual(self.s.pyev("NS.ask('Fishing', 'crafts')"), [])
        self.assertEqual(self.s.pyev("NS.ask('Fishing', 'stock')"), [])                  # SKILL-08d: no lures bought


class NoProofTests(CookBase):
    sales = 4                                                                              # under AH-59c's 10 sales

    def test_without_sales_proof_nothing_is_cooked_to_sell(self):                          # buys-need-sales-proof
        self.assertEqual(self.s.pyev("NS.ask('Fishing', 'cookToSell')"), [])
        self.assertIsNone(self.row())


if __name__ == '__main__':
    unittest.main()
