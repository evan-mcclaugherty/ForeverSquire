"""The bank (RULES.md BANK-01..24): the field kit rides in the bags, the rest waits in the bank, and
the bank grows the cheapest way per slot once it fills."""
import unittest

from base import ADDON
from test_rules_bag import BagsCase


class FieldKitTests(BagsCase):
    def test_the_hearthstone_in_the_bank_comes_out(self):
        self.run_lua("T.town(); T.char('A', 0, {}, {{'6948', 1}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')
        self.assertEqual(self.ev("T.rows()"), '1. Take Hearthstone')

    def test_a_miners_pick_rides_in_the_bags_and_a_hammer_waits_in_the_bank(self):
        self.run_lua("""
            T.item('2901', {name = 'Mining Pick', quality = 1, sell = 4, class = 2, sub = 14})
            T.item('5956', {name = 'Blacksmith Hammer', quality = 1, sell = 4, class = 2, sub = 4})
            T.char('A', 0, {{'5956', 1}}, {{'2901', 1}})
            T.s:set('skills', 'A-R', {Mining = {rank = 30, max = 75}, Blacksmithing = {rank = 30, max = 75}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')
        self.assertEqual(self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"),
                         'Keep, put it in the bank: Your Blacksmithing tool: used in town, kept in the bank')

    def test_a_pick_without_mining_waits_in_the_bank(self):
        self.run_lua("""
            T.item('2901', {name = 'Mining Pick', quality = 1, sell = 4, class = 2, sub = 14})
            T.char('A', 0, {{'2901', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_a_worn_tool_is_the_one_kept(self):
        self.run_lua("""
            T.item('6219', {name = 'Arclight Spanner', quality = 1, sell = 5, class = 2, sub = 14})
            T.char('A', 0, {{'6219', 1}}); T.s:set('equipped', 'A-R', {[16] = {item = '6219'}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|worn|0|16')"), '1 keep')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')

    def test_keys_and_class_reagents_ride_in_the_bags(self):
        self.run_lua("""
            T.item('17031', {name = 'Rune of Teleportation', quality = 1, sell = 250, class = 15})
            T.item('5396', {name = 'Key to Searing Gorge', quality = 1, sell = 0, class = 13})
            T.char('A', 0, {}, {{'17031', 4}, {'5396', 1}})
            T.s:set('identity', 'A-R', {name = 'A', class = 'MAGE', level = 30, money = 0})
            T.char('B', 0, {{'17031', 4}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '4 keep take')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|2')"), '1 keep take')
        self.assertNotIn('keep', self.ev("T.parts('B-R|bags|0|1')"))          # not B's class

    def test_a_quiver_rides_with_a_bow(self):
        self.run_lua("""
            T.item('2101', {name = 'Light Quiver', quality = 1, sell = 1, class = 11, sub = 2})
            T.item('2504', {name = 'Worn Shortbow', quality = 1, sell = 7, class = 2, sub = 2})
            T.flags('2101', {bagSlots = 6})
            T.char('A', 0, {}, {{'2101', 1}}); T.s:set('equipped', 'A-R', {[18] = {item = '2504'}})
            T.char('B', 0, {}, {{'2101', 1}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')
        self.assertNotIn('keep', self.ev("T.parts('B-R|bank|0|1')"))


class WaitsTests(BagsCase):
    def test_things_for_the_house_wait_in_the_bank(self):
        self.run_lua("""
            T.s:addRef('prices', {['2589'] = {low7 = 120}})
            T.char('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 bank')
        self.assertEqual(self.ev("T.value('A-R|bags|0|1')"), 1140)
        self.assertEqual(self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"), 'Bank (11s 40c): Waits in the bank for the house')

    def test_in_the_bank_it_stays_for_the_house(self):
        self.run_lua("""
            T.s:addRef('prices', {['2589'] = {low7 = 120}})
            T.char('A', 0, {}, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 bank')

    def test_soulbound_items_never_wait_in_the_bank(self):
        self.run_lua("""
            T.item('7300', {name = 'Bound Charm', quality = 1, sell = 20, class = 15})
            T.s:addRef('prices', {['7300'] = {low7 = 900}})
            T.char('A', 0, {}, {{'7300', 1, true}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 vendor')

    def test_something_nothing_prices_waits_in_the_bank(self):
        self.run_lua("""
            T.item('7301', {name = 'Odd Rock', quality = 1, sell = 0, class = 15})
            T.char('A', 0, {{'7301', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 bank')
        self.assertEqual(self.ev("T.value('A-R|bags|0|1')"), 0)

    def test_a_sale_beats_waiting(self):
        self.run_lua("T.char('A', 0, {{'2589', 20}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 vendor')


class GrowthTests(BagsCase):
    """BANK-18..20: the bank grows only when needed, the cheapest way per slot gained."""
    TENS = "{[0] = T.box(16, %s), [1] = T.box(10, {}, {bag = '4245'}), [2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(10, {}, {bag = '4245'})}"

    def bank(self, used, slots, extra='', bags="{}", money=1000000):
        """A's bank: a 24-slot main bank with `used` stacks of linen, bank bag slots as given."""
        self.run_lua(f"""
            local list = {{}}
            for i = 1, {used} do list[i] = {{'2589', 20}} end
            T.char('A', {money}, {{}}); T.s:set('bags', 'A-R', {self.TENS % bags})
            local bank = {{[-1] = T.box(24, list), slots = {slots}}}
            {extra}
            T.s:set('bank', 'A-R', bank)
            T.plan()
        """)

    def test_a_filling_bank_puts_a_spare_bag_in_a_bank_bag_slot(self):
        self.bank(20, '{owned = 1}', bags="{{'856', 1}}")
        self.assertEqual(self.ev("T.reminders('bank-bag')"), 'Bank bag slot: Blue Leather Bag')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_a_bank_with_room_takes_no_bag(self):
        self.bank(2, '{owned = 1}', bags="{{'856', 1}}")
        self.assertEqual(self.ev("T.reminders('bank-bag')"), '')

    def test_the_next_slot_when_it_is_the_cheapest_per_slot(self):
        # the 1st slot is 10s; a 6-slot bag from a vendor 25s: 35s / 6 slots
        self.bank(20, '{owned = 0}', extra="""
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['4496'] = {price = 2500, lot = 1}}})
            T.s:set('sells', '4496', {66})
        """)
        self.assertEqual(self.ev("T.reminders('bank-grow')"), 'Buy a bank bag slot')
        self.assertEqual(self.ev("T.p.reminders[1].cost"), 1000)
        self.assertIn('5s 83c a slot gained', self.ev("T.p.reminders[1].why"))

    def test_a_bigger_bag_when_it_is_cheaper_per_slot(self):
        # one slot holds a 6-slot bag: a 10-slot for 50s adds 4 (12s 50c a slot); the 2nd slot is 1g
        self.bank(23, '{owned = 1}', extra="""
            bank[5] = T.box(6, {}, {bag = '4496'})
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['4245'] = {price = 5000, lot = 1}}})
            T.s:set('sells', '4245', {66})
        """)
        self.assertEqual(self.ev("T.reminders('bank-grow')"), 'Bigger bank bag: Small Silk Pack')
        self.assertEqual(self.ev("T.p.reminders[1].place.npc"), 66)
        self.assertEqual(self.ev("T.p.reminders[1].cost"), 5000)

    def test_a_bigger_bank_bag_only_the_house_sells_is_a_real_buy(self):
        # BANK-18b (11-23, the whole-process review: "Bigger bank bag" led to the house and nothing there bought it)
        self.bank(23, '{owned = 1}', extra="""
            bank[5] = T.box(6, {}, {bag = '4496'})
            T.s:addRef('prices', {['4245'] = {low7 = 5000}})
        """)
        self.assertEqual(self.ev("T.reminders('bank-grow')"), '')
        w = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'BANK-18' then return w end end end)()"
        self.assertEqual(self.ev(w + ".items[1]"), '4245')
        self.assertIn('for a bank bag slot', self.ev(w + ".why"))

    def test_on_a_tab_bank_its_bags_are_swapped_but_no_slot_is_bought(self):
        # BANK-18c (11-25: "it wouldn't auto manage and equip the bigger bank bags so i had to manually do it"): Forever's
        # tab bank: the tabs holding a bag are its bank bags; a bigger spare bag goes into the smallest
        self.bank(24, '{tabs = true}', bags="{{'4245', 1}}", extra="""
            bank[6] = T.box(8, {{'2589', 20}, {'2589', 20}}, {bag = '856'})
        """)                                                                   # 6 free: the bank is filling up
        self.assertEqual(self.ev("T.reminders('bank-bag')"), 'Bank bag slot: Small Silk Pack')
        self.assertEqual(self.ev("T.p.reminders[1].bag"), 6)
        # no bag in any tab: nothing is managed, and a tab bank's slots are never bought
        self.bank(20, '{tabs = true}', extra="""
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['4496'] = {price = 2500, lot = 1}}})
            T.s:set('sells', '4496', {66})
        """)
        self.assertEqual(self.ev("T.reminders('bank-grow') .. T.reminders('bank-bag')"), '')

    def test_no_growth_without_the_gold(self):
        self.bank(20, '{owned = 0}', money=500, extra="""
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['4496'] = {price = 2500, lot = 1}}})
            T.s:set('sells', '4496', {66})
        """)
        self.assertEqual(self.ev("T.reminders('bank-grow')"), '')

    def test_a_bank_never_read_asks_nothing(self):
        self.run_lua("T.char('A', 1000000, {{'856', 1}}); T.plan()")
        self.assertEqual(self.ev("T.reminders('bank-grow') .. T.reminders('bank-bag')"), '')

    def test_bank_bag_slots_wait_until_every_character_carries_the_biggest_bag_made(self):
        recipes = "T.s:set('recipes', 'A-R', {Tailoring = {[3758] = {item = '4245', learned = true}}})"
        self.bank(2, '{owned = 1}', bags="{{'856', 1}}", extra=recipes)
        self.assertEqual(self.ev("T.reminders('bank-bag')"), 'Bank bag slot: Blue Leather Bag')
        # a character still carrying an 8-slot bag waits for a 10 first
        self.run_lua("T.char('B', 0, {}); T.s:set('bags', 'B-R', {[0] = T.box(16, {}), [1] = T.box(8, {}, {bag = '856'}), "
                     "[2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(10, {}, {bag = '4245'})})")
        self.bank(2, '{owned = 1}', bags="{{'856', 1}}", extra=recipes)
        self.assertEqual(self.ev("T.reminders('bank-bag')"), '')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')      # kept, waiting in the bank


class DeadWeightTests(BagsCase):
    """BANK-23 (11-13: "these are the things i need you to find and get rid of"): the bank holds no dead
    weight. What won't sell is vendored, quest items only to the count, useless bound bags go; each comes
    out at the bank for the vendor (SELL-18). The house's rules are loaded too, for what it gave up on."""
    TENS = "{[0] = T.box(16, {}), [1] = T.box(10, {}, {bag = '4245'}), [2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(10, {}, {bag = '4245'})}"

    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{(ADDON / "Rules" / "House.lua").as_posix()}"))("ArthasForever2", NS)')
        self.run_lua("""
            function T.bankOf(list, extra)
                T.char('A', 0, {}, list)
                T.s:set('identity', 'A-R', {name = 'A', money = 0, level = 20, market = 'M'})
                if extra then extra() end
                T.plan()
            end
        """)

    def test_what_the_house_gave_up_on_comes_out_for_a_vendor(self):
        self.run_lua("""
            T.town()
            T.s:addRef('prices', {['2589'] = {low7 = 120, v = 500}})
            T.s:set('houseRecord', 'M|2589', {streak = 3, ask = 110})
            T.bankOf({{'2589', 20}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 vendor')
        rows = self.ev("T.rows()").split(' | ')
        self.assertIn('1. Take Linen Cloth', rows)
        self.assertIn('2. Sell Linen Cloth', rows)

    def test_quest_items_stay_only_to_the_count(self):
        self.run_lua("""
            T.bankOf({{'723', 10}}, function()
                T.s:set('quests', 'A-R', {quests = {{title = 'Stew', items = {{name = 'Goretusk Liver', have = 10, need = 6}}}}})
            end)
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '6 keep take; 4 vendor')

    def test_a_soulbound_bag_no_slot_needs_goes(self):
        self.run_lua(f"T.bankOf({{{{'856', 1, true}}}}, function() T.s:set('bags', 'A-R', {self.TENS}) end)")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 vendor')

    def test_bound_gear_no_vendor_buys_is_destroyed_from_the_bank(self):
        self.run_lua("""
            T.item('7400', {name = 'Bound Shoulders', quality = 2, sell = 0, class = 4, sub = 2})
            T.bankOf({{'7400', 1, true}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 destroy')

    def test_what_nothing_sells_or_uses_stays_never_destroyed_on_a_doubt(self):
        # a bound thing no vendor buys that is not gear: kept (BAG-29 destroys gear only); see "Questions for the player"
        self.run_lua("""
            T.item('7401', {name = 'Odd Bound Charm', quality = 1, sell = 0, class = 15})
            T.bankOf({{'7401', 1, true}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 hold')


if __name__ == '__main__':
    unittest.main()
