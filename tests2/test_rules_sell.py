"""Selling at the vendor (RULES.md SELL-01..19): what goes to a vendor and why, what waits for the
house instead, and what is never sold."""
import unittest

from test_rules_bag import BagsCase
from test_act import ActCase


class JunkTests(BagsCase):
    def test_grey_items_go_to_the_vendor(self):
        self.run_lua("T.char('A', 0, {{'90201', 3}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 vendor')
        self.assertEqual(self.ev("T.value('A-R|bags|0|1')"), 15)
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-01')
        self.assertEqual(self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"), 'Vendor (15c): Grey: junk')

    def test_junk_joins_the_nearest_vendor(self):
        self.run_lua("T.town(); T.char('A', 0, {{'90201', 3}}); T.plan()")
        self.assertEqual(self.ev("T.rows()"), '1. Sell Broken Fang')
        self.assertEqual(self.ev("T.e.rows[1].placeName"), 'Corina')

    def test_junk_in_the_bank_comes_out_for_the_vendor(self):
        self.run_lua("T.town(); T.char('A', 0, {}, {{'90201', 3}}); T.plan()")
        rows = self.ev("T.rows()").split(' | ')
        self.assertIn('1. Take Broken Fang', rows)              # out of the bank first (SELL-18)
        self.assertIn('2. Sell Broken Fang', rows)

    def test_white_gear_nobody_wears_goes_to_the_vendor_even_with_a_house_price(self):
        self.run_lua("""
            T.item('2488', {name = 'Gladius', quality = 1, sell = 100, class = 2, sub = 7})
            T.s:addRef('prices', {['2488'] = {low7 = 5000}})
            T.char('A', 0, {{'2488', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-02')

    def test_bound_gear_that_is_no_upgrade_is_vendored(self):
        self.run_lua("""
            T.item('7200', {name = 'Bound Boots', quality = 2, sell = 80, class = 4, sub = 2})
            T.s:addRef('prices', {['7200'] = {low7 = 9000}})
            T.char('A', 0, {{'7200', 1, true}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-03')


class HouseOrVendorTests(BagsCase):
    """SELL-05..07: the vendor when it pays about as much as the house, else the bank waits for the house."""
    ITEM = "T.item('818', {name = 'Tigerseye', quality = 2, sell = %d, class = 7, sub = 7})\n"

    def test_the_vendor_wins_at_90_percent_of_the_house_net(self):
        self.run_lua(self.ITEM % 90 + """
            T.s:addRef('prices', {['818'] = {low7 = 100}})
            T.char('A', 0, {{'818', 5}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-05')

    def test_under_90_percent_it_waits_in_the_bank_for_the_house(self):
        self.run_lua(self.ITEM % 80 + """
            T.s:addRef('prices', {['818'] = {low7 = 100}})
            T.char('A', 0, {{'818', 5}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 bank')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'BANK-07')
        self.assertEqual(self.ev("T.value('A-R|bags|0|1')"), 237)      # 5 x 95 net x 0.5

    def test_a_house_check_that_pays_more_wins(self):
        self.run_lua(self.ITEM % 80 + """
            T.s:addRef('prices', {['818'] = {low7 = 100}})
            NS.Rules.add{id = 'T-HOUSE', title = 'the house said yes', fate = function(ctx, st)
                if st.item == '818' then ctx:offer{fate = 'sell', value = math.floor(st.count * 95 * 0.9)} end end}
            T.char('A', 0, {{'818', 5}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 sell')

    def test_the_house_has_no_price_so_the_vendor(self):
        self.run_lua("T.char('A', 0, {{'2589', 20}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-06')

    def test_what_the_house_will_not_sell_at_a_profit_goes_to_the_vendor(self):
        self.run_lua(self.ITEM % 10 + """
            T.s:addRef('prices', {['818'] = {low7 = 900}})
            NS.Sell.houseSays = function(ctx, item) if item == '818' then return 'no' end end
            T.char('A', 0, {{'818', 5}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 vendor')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"), 'The house will not sell it at a profit')

    def test_after_three_unsold_returns_a_vendor_takes_it(self):
        # AH-12, AH-13: the house rules' record of how its listings ended
        self.run_lua(self.ITEM % 10 + """
            T.s:addRef('prices', {['818'] = {low7 = 900}})
            T.char('A', 0, {{'818', 5}}); T.s:set('identity', 'A-R', {name = 'A', level = 20, money = 0, market = 'US:R:Alliance'})
            T.s:set('houseRecord', 'US:R:Alliance|818', {streak = 3})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-06')

    def test_under_the_minimum_listing_goes_to_the_vendor(self):
        self.run_lua(self.ITEM % 2 + """
            T.s:addRef('prices', {['818'] = {low7 = 2}})
            T.char('A', 0, {{'818', 10}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '10 vendor')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"), 'Under the minimum listing at the house')

    def test_gear_is_listed_a_piece_at_a_time(self):
        # two green rings at 24c each: one listing nets 22c, under the 25c minimum (AH-02a), so the vendor
        self.run_lua("""
            T.item('7400', {name = 'Green Ring', quality = 2, sell = 5, class = 4, sub = 0, stack = 1})
            T.s:addRef('prices', {['7400'] = {low7 = 24}})
            T.char('A', 0, {{'7400', 1}, {'7400', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"), 'Under the minimum listing at the house')

    def test_cheap_whites_under_the_junk_limit_are_junk_weighed_on_everything_held(self):
        # 100g: the junk limit is 50s. Linen nets 114c each: 40 held is 45.6s, junk; 60 held is not.
        self.run_lua("""
            T.s:addRef('prices', {['2589'] = {low7 = 120}})
            T.char('A', 1000000, {{'2589', 20}}, {{'2589', 20}})
            T.char('B', 1000000, {{'2589', 20}, {'2589', 20}}, {{'2589', 20}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-07')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 vendor')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 bank')

    def test_the_junk_limit_is_never_under_20c(self):
        self.run_lua("NS.T = NS.Rules.context(T.s:view(), 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})"
                     "; T.char('A', 100, {})")
        self.assertEqual(self.ev("NS.Sell.junkLimit(NS.T)"), 20)


class NeverSoldTests(BagsCase):
    def test_what_was_just_bought_is_never_sold_back(self):
        # SELL-20 (11-17: Mild Spices bought at Edna Mullby and a stack sold back two minutes later)
        self.run_lua(HouseOrVendorTests.ITEM % 300 + """
            T.char('A', 0, {{'818', 5}})
            T.s:set('recentBuys', 'A-R', {['818'] = {at = T.now - 600, rule = 'PROF-01'}})
            T.plan()
        """)
        self.assertNotIn('vendor', self.ev("T.parts('A-R|bags|0|1')"))
        self.assertNotIn('sell', self.ev("T.parts('A-R|bags|0|1')"))
        self.run_lua("T.s:set('recentBuys', 'A-R', {['818'] = {at = T.now - 7300, rule = 'PROF-01'}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 vendor')        # two hours on: the rules again

    def test_a_flip_bought_to_sell_still_sells(self):
        self.run_lua(HouseOrVendorTests.ITEM % 300 + """
            T.char('A', 0, {{'818', 5}})
            T.s:set('recentBuys', 'A-R', {['818'] = {at = T.now - 600, rule = 'AH-58'}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 vendor')

    def test_a_refused_item_is_never_junk_again(self):
        self.run_lua("""
            T.flags('90201', {refuse = true})
            T.char('A', 0, {{'90201', 3}}); T.plan()
        """)
        self.assertNotEqual(self.ev("T.fate('A-R|bags|0|1')"), 'vendor')

    def test_an_item_taken_out_of_the_vendor_list_stays_this_visit(self):
        self.run_lua("""
            T.char('A', 0, {{'90201', 3}})
            T.s:set('visit', 'A-R', {skip = {sell = {['90201'] = true}}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 hold')

    def test_camp_items_poisons_favor_items_flint_and_totems_are_never_vendored(self):
        self.run_lua("""
            T.item('279981', {name = 'Basic Campfire', quality = 1, sell = 10, class = 15})
            T.item('6947', {name = 'Instant Poison', quality = 1, sell = 5, class = 0, sub = 8})
            T.item('248640', {name = 'Waylaid Crate', quality = 1, sell = 50, class = 15})
            T.item('4471', {name = 'Flint and Tinder', quality = 1, sell = 6, class = 15})
            T.item('5175', {name = 'Earth Totem', quality = 1, sell = 10, class = 15})
            T.char('A', 0, {{'279981', 9}, {'6947', 40}, {'248640', 1}, {'4471', 1}, {'5175', 2}}); T.plan()
        """)
        for slot in range(1, 6):
            self.assertNotEqual(self.ev(f"T.fate('A-R|bags|0|{slot}')"), 'vendor', slot)

    def test_a_second_copy_of_a_tool_may_go(self):
        self.run_lua("""
            T.item('5956', {name = 'Blacksmith Hammer', quality = 1, sell = 4, class = 2, sub = 4})
            T.char('A', 0, {{'5956', 1}, {'5956', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '1 vendor')
        # PROF-50 (11-21, her two Arclight Spanners): the spare says it is one, so it never reads as the only one
        self.assertEqual(self.ev("NS.Why.stack(T.p, 'A-R|bags|0|2')"),
                         'Vendor (4c): A second one (2 held, one stays as your tool): The house has no price for it')

    def test_the_only_tool_is_never_vendored(self):
        self.run_lua("""
            T.item('6219', {name = 'Arclight Spanner', quality = 1, sell = 5, class = 2, sub = 14})
            T.char('A', 0, {{'6219', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_worn_things_are_never_offered(self):
        self.run_lua("""
            T.char('A', 0, {}); T.s:set('equipped', 'A-R', {[16] = {item = '90201'}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|worn|0|16')"), '1 hold')

    def test_a_rogue_keeps_locked_boxes_for_lockpicking(self):
        self.run_lua("""
            T.item('4632', {name = 'Ornate Bronze Lockbox', quality = 1, sell = 10, class = 15})
            T.flags('4632', {locked = true})
            T.char('A', 0, {{'4632', 1}}); T.s:set('identity', 'A-R', {name = 'A', class = 'ROGUE', level = 20, money = 0})
            T.char('B', 0, {{'4632', 1}})
            T.plan()
        """)
        self.assertNotEqual(self.ev("T.fate('A-R|bags|0|1')"), 'vendor')
        self.assertEqual(self.ev("T.fate('B-R|bags|0|1')"), 'mail')          # BAG-32: to the rogue (11-16)

    def test_the_pets_food_is_never_vendored_or_banked(self):
        self.run_lua("""
            T.item('769', {name = 'Chunk of Boar Meat', quality = 1, sell = 4, class = 7, sub = 8})
            T.s:addRef('guide.petfood', {[769] = {1, 5}})
            T.char('A', 0, {{'769', 5}}); T.s:set('identity', 'A-R', {name = 'A', class = 'HUNTER', level = 20, money = 0})
            T.s:set('pet', 'A-R', {name = 'Bear', level = 20, diet = {'Meat', 'Fish'}})
            T.char('B', 0, {{'769', 5}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 hold')
        self.assertEqual(self.ev("T.fate('B-R|bags|0|1')"), 'vendor')

    def test_an_unloaded_item_decides_nothing(self):
        self.run_lua("T.char('A', 0, {{'99999', 3}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 hold')


class SellJunkMovesOnTests(ActCase):
    """SELL-16 (11-11: "after i hit sell junk, the big button did not move on to the next todo"), checked in
    the mock: the companion's big button at an open vendor, junk to sell and water to buy there after it."""
    BUTTON = ("(function() local r = NS2.Companion.buttonRow(); if not r then return 'none' end "
              "local t, s = NS2.Act.label(r); return r.kind .. '|' .. tostring(t) .. '|' .. tostring(s) end)()")

    def sell(self):
        self.login("""
            for i = 1, 3 do M.bags[0][i] = {itemID = 90202, count = i} end
            T.fates['90202'] = {fate = 'vendor'}
            M.merchant = {{name = 'Refreshing Spring Water', price = 25, qty = 1, itemID = 159, stack = 20}}
            M.money = 10000
        """)
        self.vendor()
        self.run_lua("""
            T.wants[1] = {item = '159', count = 5, tier = 'fight', why = 'water'}
            T.sources['159'] = {kind = 'vendor', npc = 295, unit = 25}
            NS2.Sched.buildNow()
        """)
        self.assertEqual(self.ev(self.BUTTON), 'vendor-sell|Sell 3 for 42c|ready')
        self.run_lua("NS2.Companion.press(NS2.Companion.buttonRow())")

    def test_after_junk_sells_the_button_goes_on_to_the_next_row(self):
        self.sell()
        rev = None
        for _ in range(40):
            self.run_lua('M.advance(0.1)')
            if self.ev('#M.sold') == 3 and not self.ev('NS2.Act.cur'):
                rev = rev or self.ev('NS2.store:rev()')
                if self.ev('NS2.planRev') >= rev:
                    break
        self.assertEqual(self.ev('#M.sold'), 3)
        # once the plan has counted the sale, the next row is the button's
        self.assertEqual(self.ev(self.BUTTON).split('|')[0], 'vendor-buy')

    def test_the_moment_the_sale_ends_the_button_moves_on(self):
        self.sell()
        for _ in range(40):
            self.run_lua('M.advance(0.05)')
            if self.ev('#M.sold') == 3 and not self.ev('NS2.Act.cur'):
                break
        self.assertNotEqual(self.ev(self.BUTTON).split('|')[0], 'vendor-sell')


if __name__ == '__main__':
    unittest.main()
