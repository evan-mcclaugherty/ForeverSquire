"""Every rule area together on one character: no rule errors, and the areas agree on each stack.
The area tests load their own rules alone; this one loads all of them, as the game does."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

ITEMS = """
local function item(id, t) T.s:set('iteminfo', id, t) end
item('6948', {name = 'Hearthstone', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('4471', {name = 'Flint and Tinder', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('279981', {name = 'Basic Campfire', quality = 1, class = 15, sub = 0, sell = 0, stack = 20})
item('90201', {name = 'Broken Fang', quality = 0, class = 15, sub = 0, sell = 5, stack = 20})
item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20})
item('6947', {name = 'Instant Poison', quality = 1, class = 0, sub = 0, sell = 5, stack = 20, req = 20})
item('5140', {name = 'Flash Powder', quality = 1, class = 0, sub = 0, sell = 6, stack = 20})
item('5060', {name = "Thieves' Tools", quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
item('4540', {name = 'Tough Hunk of Bread', quality = 1, class = 0, sub = 5, sell = 1, stack = 20, req = 5, use = true})
item('723', {name = 'Goretusk Liver', quality = 1, class = 12, sub = 0, sell = 0, stack = 20})
T.s:set('item', '279981', {tooltip = true, camp = true})
"""


class IntegrationCase(CoreCase):
    def setUp(self):
        super().setUp()
        # every rule file, as the game loads them
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(ITEMS)

    def rogue(self, bags, bank=None):
        self.run_lua(f"""
            T.char('A', 50000, {bags}, {bank or 'nil'})
            T.s:set('identity', 'A-R', {{name = 'A', money = 50000, level = 22, class = 'ROGUE'}})
            T.s:set('spells', 'A-R', {{known = {{['Pick Lock'] = true, ['Vanish'] = false}}}})
            T.s:set('quests', 'A-R', {{quests = {{{{title = 'Stew', items = {{{{name = 'Goretusk Liver', have = 5, need = 8}}}}}}}}}})
            T.plan('A-R')
        """)

    def errors(self):
        return self.ev("(function() local o = {} for _, e in ipairs(T.p.errors) do o[#o+1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end return table.concat(o, '\\n') end)()")

    def test_no_rule_errors_with_every_area_together(self):
        self.rogue("{{'6948', 1}, {'90201', 4}, {'2589', 20}, {'6947', 20}, {'5060', 1}, {'4540', 10}, {'723', 5}}",
                   "{{'6947', 20}, {'4471', 1}}")
        self.assertEqual(self.errors(), '')

    def test_each_stack_gets_one_sensible_fate(self):
        self.rogue("{{'6948', 1}, {'90201', 4}, {'6947', 20}, {'5060', 1}, {'723', 5}}", "{{'6947', 20}}")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')            # hearthstone rides along
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '4 vendor')          # junk
        self.assertEqual(self.ev("T.parts('A-R|bags|0|3')"), '20 keep')           # poison: the bags' stack
        self.assertEqual(self.ev("T.parts('A-R|bags|0|4')"), '1 keep')            # Thieves' Tools
        self.assertEqual(self.ev("T.parts('A-R|bags|0|5')"), '5 keep')            # quest item, to the log's count
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 keep')           # poison: the bank's stack

    def test_flint_and_tinder_waits_in_the_bank(self):
        # CAMP-10: Flint and Tinder lives in the bank; no bag rule pulls it out for the field kit.
        self.rogue("{{'6948', 1}}", "{{'4471', 1}}")
        self.assertNotIn('take', self.ev("T.parts('A-R|bank|0|1')"))


class ClassItemTests(IntegrationCase):
    def test_a_mages_mana_gem_rides_in_the_bags(self):
        # FIGHT-36 / BANK-04, the player's list (11-16): class items ride in the bags; the bank's come out.
        self.run_lua("""
            T.s:set('iteminfo', '5513', {name = 'Mana Jade', quality = 1, class = 0, sub = 0, sell = 0, stack = 1})
            T.char('M', 5000, {{'6948', 1}}, {{'5513', 1}})
            T.s:set('identity', 'M-R', {name = 'M', money = 5000, level = 40, class = 'MAGE'})
            T.plan('M-R')
        """)
        self.assertEqual(self.ev("T.parts('M-R|bank|0|1')"), '1 keep take')


if __name__ == '__main__':
    unittest.main()
