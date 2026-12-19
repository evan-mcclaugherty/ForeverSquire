"""UI-48 (11-17, over Brawler's Leather Boots in his Leatherworking window: "in my crafted gear i would like to
hover over my crafted items and get the total price to make the item from its parts in the tooltip"): an item one
of our recipes makes shows the parts' cost, each at the cheaper of a vendor's price and the house's usual."""
import unittest

from test_ui import UICase, ME

BUMBLEWIT = 'Corwin Bumblewit-Normal'

SETUP = r"""
local function info(id, name) NS2.store:set('iteminfo', id, {name = name, quality = 1, class = 7, sub = 0, sell = 1, stack = 20}) end
info('252439', "Brawler's Leather Boots"); info('2318', 'Light Leather'); info('4231', 'Cured Light Hide')
info('249427', 'Pristine Leather'); info('2321', 'Fine Thread'); info('1210', 'Shadowgem')
T.boots = function(char, learned, extra)
    local r = {item = '252439', learned = learned, qty = 1, reagents = {
        {item = '2318', count = 14}, {item = '4231', count = 4}, {item = '249427', count = 3},
        {item = '2321', count = 1}, {item = '1210', count = 3}}}
    for _, g in ipairs(extra or {}) do table.insert(r.reagents, g) end
    NS2.store:set('recipes', char, {Leatherworking = {_skill = 110, _max = 150, ['1255121'] = r}})
end
NS2.store:addRef('prices', {['2318'] = {low7 = 12}, ['4231'] = {low7 = 210}, ['249427'] = {low7 = 410},
    ['1210'] = {low7 = 265}, ['2321'] = {low7 = 150}})
NS2.store:set('vendor', 77, {name = 'Kathrena', items = {['2321'] = {price = 100}}})
NS2.store:set('sells', '2321', {77})
T.cost = function(key) local l = NS2.Tip.costLines(key); if not l then return nil end
    local out = {}; for _, x in ipairs(l) do out[#out + 1] = x.text end; return table.concat(out, '\n') end
"""


class CostToMakeTests(UICase):
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua(SETUP)

    def test_the_parts_add_up_each_at_the_cheaper_of_the_vendor_and_the_house(self):
        self.run_lua(f"T.boots('{ME}', true)")
        text = self.ev("T.cost('252439')")
        lines = text.split('\n')
        # 14 x 12 + 4 x 210 + 3 x 410 + 1 x 100 (the vendor under the house's 150) + 3 x 265 = 3133
        self.assertEqual(lines[0], 'Make or buy')                                   # UI-50
        self.assertEqual(lines[1], 'Make: 31s 33c')
        self.assertEqual(lines[2], 'Buy: nobody sells it')
        self.assertIn('14 Light Leather: 1s 68c  house', lines)
        self.assertIn('1 Fine Thread: 1s  vendor', lines)
        self.assertIn('3 Shadowgem: 7s 95c  house', lines)
        self.assertNotIn('Made by', text)                       # his own recipe

    def test_a_bag_is_bought_as_any_bag_of_its_size(self):
        # UI-50 with BAG-11 (11-20, his Red Woolen Bag: "i want to see a Craft vs Buy prices"): a 10-slot bag at the house
        self.run_lua(f"""
            NS2.store:set('iteminfo', '5763', {{name = 'Red Woolen Bag', quality = 1, class = 1, sub = 0, sell = 700, stack = 1}})
            NS2.store:set('iteminfo', '4499', {{name = 'Heavy Brown Bag', quality = 1, class = 1, sub = 0, sell = 2500, stack = 1}})
            NS2.store:addRef('guide.bags', {{[5763] = 10, [4499] = 10}})
            NS2.store:set('recipes', '{ME}', {{Tailoring = {{_skill = 103, _max = 150, ['6688'] = {{item = '5763', learned = true,
                qty = 1, reagents = {{{{item = '2321', count = 1}}}}}}}}}})
            NS2.store:addRef('prices', {{['4499'] = {{low7 = 10000}}, ['2321'] = {{low7 = 150}}}})""")
        lines = self.ev("T.cost('5763')").split(chr(10))
        self.assertIn('Buy: 1g at the house: Heavy Brown Bag', lines)
        self.assertIn('  Make it: 99s cheaper', lines)

    def test_make_or_buy_says_which_is_cheaper(self):
        # UI-50 (11-20: "i want to see a Craft vs Buy prices. not just cost to make")
        self.run_lua(f"T.boots('{ME}', true); NS2.store:addRef('prices', {{['252439'] = {{low7 = 2000}}, ['2318'] = {{low7 = 12}}, "
                     "['4231'] = {low7 = 210}, ['249427'] = {low7 = 410}, ['1210'] = {low7 = 265}, ['2321'] = {low7 = 150}})")
        lines = self.ev("T.cost('252439')").split('\n')
        self.assertIn('Buy: 20s at the house', lines)
        self.assertIn('  Buy it: 11s 33c cheaper', lines)

    def test_a_part_we_make_cheaper_than_we_buy_says_make(self):
        # UI-50 (11-20: "the bag that has the cloth that could be made or bought... show that in a cool way")
        self.run_lua(f"""T.boots('{ME}', true)
            NS2.store:set('iteminfo', '2934', {{name = 'Ruined Leather Scraps', quality = 0, class = 7, sell = 1, stack = 20}})
            local rec = NS2.store:get('recipes', '{ME}')
            rec.Leatherworking['2881'] = {{item = '2318', learned = true, qty = 1, reagents = {{{{item = '2934', count = 3}}}}}}
            NS2.store:set('recipes', '{ME}', rec)
            NS2.store:addRef('prices', {{['2934'] = {{low7 = 2}}, ['2318'] = {{low7 = 12}}, ['4231'] = {{low7 = 210}},
                ['249427'] = {{low7 = 410}}, ['1210'] = {{low7 = 265}}, ['2321'] = {{low7 = 150}}}})""")
        lines = self.ev("T.cost('252439')").split('\n')
        self.assertIn('14 Light Leather: 84c  make  (house 1s 68c)', lines)       # 14 x 3 scraps at 2c, not 12c bought
        self.assertIn('Make: 30s 49c', lines)

    def test_a_part_with_no_price_makes_the_total_at_least(self):
        self.run_lua("NS2.store:set('iteminfo', '99901', {name = 'Odd Bit', quality = 1, class = 7, sell = 0, stack = 20})")
        self.run_lua(f"T.boots('{ME}', true, {{{{item = '99901', count = 2}}}})")
        lines = self.ev("T.cost('252439')").split('\n')
        self.assertEqual(lines[1], 'Make: at least 31s 33c')
        self.assertIn('2 Odd Bit: no price', lines)

    def test_another_characters_recipe_names_the_crafter(self):
        self.run_lua(f"T.boots('{BUMBLEWIT}', true)")
        self.assertIn('Made by Corwin Bumblewit', self.ev("T.cost('252439')"))

    def test_a_recipe_not_learned_yet_says_so(self):
        self.run_lua(f"T.boots('{BUMBLEWIT}', false)")
        self.assertIn('Recipe not learned yet (Corwin Bumblewit, Leatherworking)', self.ev("T.cost('252439')"))

    def test_nothing_we_make_gets_no_cost(self):
        self.run_lua(f"T.boots('{ME}', true)")
        self.assertIsNone(self.ev("T.cost('2589')"))

    def test_a_new_recipe_read_is_used_at_once(self):
        self.run_lua(f"T.boots('{ME}', true)")
        self.ev("T.cost('252439')")
        self.run_lua(f"T.boots('{ME}', true, {{{{item = '2318', count = 1}}}})")   # the window read again
        self.assertEqual(self.ev("T.cost('252439')").split('\n')[1], 'Make: 31s 45c')

    def test_hovering_the_crafted_item_shows_the_cost(self):
        self.run_lua(f"T.boots('{ME}', true)")
        self.run_lua("""M.items[252439] = {name = "Brawler's Leather Boots", sell = 883, class = 4}
            GameTooltip.item = {"Brawler's Leather Boots", M.link(252439)}; GameTooltip.primary = nil
            TooltipDataProcessor.posts[1](GameTooltip, {id = 252439})""")
        lines = list(self.ev('GameTooltip.lines').values())
        self.assertIn('  Make | 31s 33c', lines)                                  # UI-50: label and value
        self.assertIn('    3 Pristine Leather | 12s 30c  |cff66ccffhouse|r', lines)


if __name__ == '__main__':
    unittest.main()


class SalesLineTests(UICase):
    # UI-36a (11-18, his Lesser Magic Wands: "the tooltip doesn't say how many sell daily ... i can't see any numbers")
    def setUp(self):
        super().setUp()
        self.login()

    def test_the_feed_s_sales_a_day_and_listings_with_how_long_yours_take(self):
        # the feed's row for Lesser Magic Wand at 23:21: v 869 (8.69 an hour), 277 listed
        self.run_lua("NS2.store:addRef('prices', {['11287'] = {low7 = 130, v = 869, qty = 277}})")
        self.assertEqual(self.ev("NS2.Tip.salesLine('11287', 1)"), 'At the house: about 209 sold a day, 277 listed')
        self.assertTrue(self.ev("NS2.Tip.salesLine('11287', 9)").endswith('; your 9: about 1 h of sales'))

    def test_unknown_and_slow_sellers_say_so(self):
        self.run_lua("NS2.store:addRef('prices', {['1'] = {low7 = 10, qty = 4}, ['2'] = {low7 = 10, v = 2, qty = 1}})")
        self.assertEqual(self.ev("NS2.Tip.salesLine('1', 1)"), 'At the house: sales a day unknown, 4 listed')
        self.assertEqual(self.ev("NS2.Tip.salesLine('2', 1)"), 'At the house: under 1 sold a day, 1 listed')
        self.assertIsNone(self.ev("NS2.Tip.salesLine('3', 1)"))
