"""12-04, CRATE-02c: Idlewood held a Journeyman Ingots crate with no Favor recipe to buy, and the plan would fill it for
nothing but the turn-in's coin. "mail them to another character who can actulaly use them?" A crate held by a character
with no Favor recipe to buy is not filled: it waits in the bags and goes, unfilled, to the one of ours with Favor recipes
to buy (the best gold a day first) that can open it; with nobody to take it, it is filled as before."""
import unittest

from harness import SquireCase
from test_mail import CARRIED, PLUGS, TIDWELL

FAVOR = "Merchant's Favor"
ITEMS = ("fake.items[248684] = {'Waylaid Crate: Apprentice Textiles', 'l', 1, 10, 0, 'Misc', 'Other', 1, '', 0, 0}; "
         "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
         "fake.items[2318] = {'Light Leather', 'l', 1, 10, 0, 'Trade Goods', 'Leather', 20, '', 0, 50, 7, 6}; "
         "fake.slotTips[248684] = {'Use: Fill the crate with any bundle from the following list:', '- 20 Light Leather', '- 40 Linen Cloth'}")
# Tidwell has a Favor recipe to buy (the recipes' own reading is test_favor's); he has none
RECIPES_FOR = ("local F; for m in NS.each() do if m.name == \"Merchant's Favor\" then F = m end end; "
               "local o = F.recipes; F.recipes = function(key, gpf) if key == '%s' then "
               "return {{day = %d, favor = 45, item = '250367', able = true, ready = true}} end return {} end")


class CrateMailBase(SquireCase):
    bags = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 248684, count = 1}, [2] = {id = 2589, count = 20}, "
            "[3] = {id = 2589, count = 20}}}}")
    tidwell_day = 500
    tidwell_level = 22
    tidwell_skills = "['First Aid'] = {rank = 80, max = 150}"
    my_skills = None
    plugs = PLUGS

    def setUp(self):
        self.s = self.make(plugs=self.plugs)
        carried = CARRIED.replace('level = 22', f'level = {self.tidwell_level}').replace(
            "['First Aid'] = {rank = 80, max = 150}", self.tidwell_skills)
        self.s.module(carried, name='Data/Import.lua')
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        if self.my_skills:
            self.s.run('fake.skillLines = ' + self.my_skills)
        self.s.run(ITEMS)
        self.s.run(self.bags)
        self.s.run('NS.fieldRest = function() return false end')
        self.s.login()
        self.s.advance(4)
        if self.tidwell_day:
            self.s.run(RECIPES_FOR % (TIDWELL, self.tidwell_day))
        self.s.run(f"NS.bus.publish(\"{FAVOR}.changed\")")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(2)

    def crate_claims(self):
        return [c for c in self.s.pyev(f'NS.ask("{FAVOR}", "claims")') or [] if str(c['item']) == '248684']

    def letters(self):
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        return [(L['name'], p['item'], p['count']) for L in self.s.pyev("NS.ask('Mail', 'letters')") or [] for p in L['parts']]

    def fill_row(self):
        return any(n['owner'] == FAVOR and 'fill' in n['key'] for n in self.s.pyev('NS.needs.list()') or [])


class GoesToTidwellTests(CrateMailBase):
    def test_the_crate_is_mailed_to_the_one_who_can_use_its_favor(self):
        claims = self.crate_claims()
        self.assertEqual(len(claims), 1)
        self.assertEqual((claims[0]['where'], claims[0]['mail']), ('bags', 1))
        self.assertNotIn('mail', claims[0]['never'])
        self.assertIn('sell', claims[0]['never'])
        self.assertIn('Corwin Tidwell', claims[0]['why'])
        self.assertFalse(self.fill_row())                                  # never filled here
        self.assertIn(('Corwin Tidwell', '248684', 1), self.letters())
        self.assertEqual(self.s.pyev('NS.errors'), [])


class NobodyTests(CrateMailBase):
    tidwell_day = 0

    def test_with_nobody_to_take_it_it_is_filled_as_before(self):
        claims = self.crate_claims()
        self.assertTrue(claims)
        self.assertIn('mail', claims[0]['never'])
        self.assertNotIn(('Corwin Tidwell', '248684', 1), self.letters())


class TooLowTests(CrateMailBase):
    tidwell_level = 8                                                      # CRATE-08: Apprentice opens at 10

    def test_one_who_cannot_open_it_is_not_sent_it(self):
        self.assertIn('mail', self.crate_claims()[0]['never'])
        self.assertNotIn(('Corwin Tidwell', '248684', 1), self.letters())


class NearRecipesTests(CrateMailBase):
    # no recipe on the gold-first list, but Tidwell's Tailoring has Favor recipes within reach (Forever's recipe list)
    tidwell_day = 0
    tidwell_skills = "['Tailoring'] = {rank = 150, max = 150}"
    my_skills = "{{'Cooking', 65, 75}, {'Mining', 149, 150}}"         # Idlewood: the cook, and a gatherer
    plugs = PLUGS + ['RecipeData']

    def test_a_cook_sends_it_to_the_one_with_favor_recipes_in_reach(self):
        self.assertIn(('Corwin Tidwell', '248684', 1), self.letters())
        self.assertEqual(self.s.pyev('NS.errors'), [])


class CrafterKeepsTests(CrateMailBase):
    tidwell_skills = "['Tailoring'] = {rank = 150, max = 150}"
    my_skills = "{{'Leatherworking', 120, 150}}"                     # Favor recipes of his own: he fills it
    plugs = PLUGS + ['RecipeData']

    def test_one_with_favor_recipes_of_its_own_keeps_and_fills_it(self):
        self.assertIn('mail', self.crate_claims()[0]['never'])
        self.assertNotIn(('Corwin Tidwell', '248684', 1), self.letters())


# CRATE-02d (12-13, Idlewood with a Sealed Expert's Writ: "why aren't we sending these to our crafters? ... they need to go
# to the crafter who make the most gold from whatever they can buy or allow you to buy")
WRIT = ("fake.items[262889] = {\"Sealed Expert's Writ\", 'l', 3, 1, 10, 'Misc', 'Other', 20, '', 0, 0}; "
        "fake.bags = {[0] = {size = 16, items = {[1] = {id = 262889, count = 1}}}}")


class WritGoesToTidwellTests(CrateMailBase):
    bags = WRIT

    def writ_claims(self):
        return [c for c in self.s.pyev(f'NS.ask("{FAVOR}", "claims")') or [] if str(c['item']) == '262889']

    def test_a_sealed_writ_is_mailed_to_the_crafter_earning_most_from_favor_recipes(self):
        claims = self.writ_claims()
        self.assertEqual(len(claims), 1, claims)
        self.assertEqual((claims[0]['where'], claims[0]['mail']), ('bags', 1))
        self.assertNotIn('mail', claims[0]['never'])
        self.assertIn('sell', claims[0]['never'])
        self.assertIn('Corwin Tidwell', claims[0]['why'])
        self.assertIn('CRATE-02d', claims[0]['why'])
        self.assertIn(('Corwin Tidwell', '262889', 1), self.letters())
        self.assertEqual(self.s.pyev('NS.errors'), [])


class WritKeptTests(WritGoesToTidwellTests):
    tidwell_level = 8                                                        # under the writ's level 10

    def test_a_sealed_writ_is_mailed_to_the_crafter_earning_most_from_favor_recipes(self):
        claims = self.writ_claims()
        self.assertIn('mail', claims[0]['never'])
        self.assertNotIn(('Corwin Tidwell', '262889', 1), self.letters())


if __name__ == '__main__':
    unittest.main()
