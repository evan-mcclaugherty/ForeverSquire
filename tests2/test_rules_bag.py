"""Bags (RULES.md BAG-01..31): quest items, recipes, openables, bags by slot count, room for loot and
the bags-full destroy row, bound gear nobody buys. The bags builder's rules (Rules/Bag.lua, Sell.lua,
Bank.lua) are loaded fresh into each test, alone."""
import unittest

from base import CoreCase, ADDON

FILES = ['Rules/Bag.lua', 'Rules/Sell.lua', 'Rules/Bank.lua']
LOAD = '\n'.join(f'assert(loadfile("{(ADDON / f).as_posix()}"))("ArthasForever2", NS)' for f in FILES)

HELP = r"""
-- A container: size, a list of {item, count, bound} in slots 1.., and extra fields (bag, family, reagent).
T.box = function(size, list, extra)
    local items = {}
    for i, it in ipairs(list or {}) do if it[1] then items[i] = {item = it[1], count = it[2] or 1, bound = it[3]} end end
    local c = {size = size, family = 0, items = items}
    for k, v in pairs(extra or {}) do c[k] = v end
    return c
end
T.item = function(id, t) T.s:set('iteminfo', id, t) end
T.flags = function(id, t) T.s:set('item', id, t) end
T.fate = function(id) local s = T.p.stacks[id]; return s and s.parts[1].fate end
T.rule = function(id) local s = T.p.stacks[id]; return s and s.parts[1].rule end
T.value = function(id) local s = T.p.stacks[id]; return s and s.parts[1].value end
T.reminders = function(kind)
    local out = {}
    for _, r in ipairs(T.p.reminders) do
        if not kind or r.kind == kind then out[#out + 1] = r.text end
    end
    return table.concat(out, ' | ')
end
-- A town laid out on a line, as in test_errands.
T.dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
T.rows = function(extra)
    local o = {here = {wx = 0, wy = 0, map = 1453, zone = 'Stormwind City'}, dist = T.dist, town = 'Stormwind City'}
    for k, v in pairs(extra or {}) do o[k] = v end
    T.e = NS.Errands.build(T.p, T.view, o)
    local out = {}
    for _, r in ipairs(T.e.rows) do out[#out + 1] = (r.n and (r.n .. '. ') or '') .. r.title end
    return table.concat(out, ' | ')
end
T.town = function()
    T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}})
    T.s:set('vendor', 67, {name = 'Corina', place = {wx = 30, wy = 0, map = 1453}, items = {}})
    T.s:set('vendorsIn', 'Stormwind City', {67})
end
"""

# Items the tests share.
ITEMS = """
T.item('90201', {name = 'Broken Fang', quality = 0, sell = 5, class = 15, sub = 0})
T.item('2589', {name = 'Linen Cloth', quality = 1, sell = 13, class = 7, sub = 5, stack = 20})
T.item('723', {name = 'Goretusk Liver', quality = 1, sell = 6, class = 12, sub = 0, stack = 10})
T.item('6948', {name = 'Hearthstone', quality = 1, sell = 0, class = 15})
T.item('4496', {name = 'Small Brown Pouch', quality = 1, sell = 125, class = 1, sub = 0})
T.item('4245', {name = 'Small Silk Pack', quality = 1, sell = 750, class = 1, sub = 0})
T.item('5765', {name = 'Black Silk Pack', quality = 1, sell = 1000, class = 1, sub = 0})
T.item('856', {name = 'Blue Leather Bag', quality = 1, sell = 400, class = 1, sub = 0})
T.item('22233', {name = 'Small Reagent Pouch', quality = 1, sell = 500, class = 1, sub = 11})
T.s:addRef('guide.bags', {[4496] = 6, [4245] = 10, [5765] = 14, [856] = 8})
"""


class BagsCase(CoreCase):
    """The bags builder's rules alone, with the shared helpers and items."""
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD + HELP + ITEMS)

    def tearDown(self):
        # the planner reports a rule that raised in plan.errors instead of failing: none may
        errors = self.ev("(function() local o = {} for _, e in ipairs(T.p and T.p.errors or {}) do "
                         "o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end return table.concat(o, '\\n') end)()")
        self.assertEqual(errors, '')


class QuestTests(BagsCase):
    def test_quest_items_are_kept_to_the_logs_count_and_the_rest_sold(self):
        self.run_lua("""
            T.char('A', 0, {{'723', 10}})
            T.s:set('quests', 'A-R', {quests = {{title = 'Stew', items = {{name = 'Goretusk Liver', have = 10, need = 6}}}}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '6 keep; 4 vendor')

    def test_a_quest_item_in_the_bank_comes_out(self):
        self.run_lua("""
            T.char('A', 0, {}, {{'723', 5}})
            T.s:set('quests', 'A-R', {quests = {{title = 'Stew', items = {{name = 'Goretusk Liver', have = 0, need = 8}}}}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '5 keep take')

    def test_what_a_quest_asks_for_that_is_no_quest_item_waits_in_the_bank_until_the_quest_is_ready(self):
        # BAG-05b (11-17, Moonglow Vest: 5/5 Embossed Leather Cloak, 1/1 Gloves, 0/5 Boots still to make: "these are not
        # 'quest items' they don't say 'Quest Item' on them ... so stuff like this can go in the bank")
        setup = """
            T.item('4242', {name = 'Embossed Leather Cloak', quality = 1, sell = 50, class = 4, sub = 1})
            T.item('4239', {name = 'Embossed Leather Gloves', quality = 1, sell = 40, class = 4, sub = 2})
            T.item('2309', {name = 'Embossed Leather Boots', quality = 1, sell = 60, class = 4, sub = 2})
            T.s:set('quests', 'A-R', {quests = {{title = 'Moonglow Vest', items = {
                {name = 'Embossed Leather Gloves', have = 1, need = 1}, {name = 'Embossed Leather Boots', have = 0, need = 5},
                {name = 'Embossed Leather Cloak', have = 5, need = 5}}}}})
            local bags = {{'4239', 1}}
            for i = 1, 5 do bags[#bags + 1] = {'4242', 1} end
            T.char('A', 0, bags, %s)
            T.plan()
        """
        self.run_lua(setup % 'nil')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')          # the gloves
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '1 keep bank')          # a cloak
        self.assertIn('waits in the bank until the rest of the quest is ready', self.ev("T.p.stacks['A-R|bags|0|2'].parts[1].why"))
        # the 5 boots made and banked: the quest is ready, everything comes to the bags to turn it in
        self.run_lua(setup % "{{'2309', 1}, {'2309', 1}, {'2309', 1}, {'2309', 1}, {'2309', 1}}")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '1 keep')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_an_item_that_starts_a_quest_is_kept(self):
        self.run_lua("""
            T.item('1307', {name = 'Gold Pickup Schedule', quality = 1, sell = 0, class = 12})
            T.flags('1307', {questStart = true})
            T.char('A', 0, {{'1307', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')


class RecipeTests(BagsCase):
    PATTERN = "T.item('6272', {name = 'Pattern: Blue Linen Robe', quality = 2, sell = 250, class = 9, sub = 2})\n"

    def test_a_recipe_for_your_profession_waits_in_the_bank_to_learn(self):
        self.run_lua(self.PATTERN + """
            T.char('A', 0, {{'6272', 1}}); T.s:set('skills', 'A-R', {Tailoring = {rank = 40, max = 75}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')
        self.assertEqual(self.ev("T.p.wants[1].why"), 'A Tailoring recipe to learn')

    def test_a_recipe_already_learned_is_not_kept(self):
        self.run_lua(self.PATTERN + """
            T.char('A', 0, {{'6272', 1, true}}); T.s:set('skills', 'A-R', {Tailoring = {rank = 80, max = 150}})
            T.s:set('recipes', 'A-R', {Tailoring = {[7633] = {name = 'Blue Linen Robe', learned = true}}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')
        self.assertEqual(self.ev("T.rule('A-R|bags|0|1')"), 'SELL-04')

    def test_a_recipe_the_window_does_not_list_is_kept(self):
        self.run_lua(self.PATTERN + """
            T.char('A', 0, {{'6272', 1}}); T.s:set('skills', 'A-R', {Tailoring = {rank = 80, max = 150}})
            T.s:set('recipes', 'A-R', {Tailoring = {[2387] = {name = 'Linen Cloak', learned = true}}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_a_recipe_for_another_profession_is_not_kept(self):
        self.run_lua(self.PATTERN + "T.char('A', 0, {{'6272', 1}}); T.plan()")
        self.assertNotIn('keep', self.ev("T.parts('A-R|bags|0|1')"))

    def test_cooking_recipes_are_only_the_cooks(self):
        self.run_lua("""
            T.item('2697', {name = 'Recipe: Goretusk Liver Pie', quality = 1, sell = 25, class = 9, sub = 5})
            T.s:set('settings', 'account', {cook = 'B-R'})
            T.char('A', 0, {{'2697', 1}}); T.s:set('skills', 'A-R', {Cooking = {rank = 50, max = 75}})
            T.char('B', 0, {{'2697', 1}}); T.s:set('skills', 'B-R', {Cooking = {rank = 50, max = 75}})
            T.plan()
        """)
        self.assertNotIn('keep', self.ev("T.parts('A-R|bags|0|1')"))
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '1 keep bank')


class OpenTests(BagsCase):
    def test_right_click_to_open_is_opened_even_from_the_bank(self):
        self.run_lua("""
            T.item('5523', {name = 'Small Barnacled Clam', quality = 1, sell = 3, class = 15})
            T.flags('5523', {open = true})
            T.town(); T.char('A', 0, {}, {{'5523', 2}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '2 open')
        rows = self.ev("T.rows()").split(' | ')
        self.assertIn('Open Small Barnacled Clam', rows)
        self.assertIn('1. Take Small Barnacled Clam', rows)

    def test_a_sealed_writ_is_opened(self):
        # CRATE-02b (11-26: "3. yes"): opened into its Craftsman's Writ order, never sold
        self.run_lua("""
            T.item('262888', {name = "Sealed Journeyman's Writ", quality = 2, sell = 0, class = 15})
            T.char('A', 0, {{'262888', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.fate('A-R|bags|0|1')"), 'open')
        self.assertIn("Open Sealed Journeyman's Writ", self.ev("T.rows()"))

    def test_a_locked_box_is_not_opened(self):
        self.run_lua("""
            T.item('4632', {name = 'Ornate Bronze Lockbox', quality = 1, sell = 0, class = 15})
            T.flags('4632', {open = true, locked = true})
            T.char('A', 0, {{'4632', 1}}); T.plan()
        """)
        self.assertNotEqual(self.ev("T.fate('A-R|bags|0|1')"), 'open')


class BagTests(BagsCase):
    """Bags by slot count (BAG-10..17). Bag slots 1..4; an absent one is empty."""
    def chars(self, a, b, c=None, extra=''):
        code = f"""
            T.char('A', 0, {{}}); T.s:set('bags', 'A-R', {a})
            T.char('B', 0, {{}}); T.s:set('bags', 'B-R', {b})
        """
        if c:
            code += f"T.char('C', 0, {{}}); T.s:set('bags', 'C-R', {c})\n"
        self.run_lua(code + extra + 'T.plan()')

    TENS = "{[0] = T.box(16, %s), [1] = T.box(10, {}, {bag = '4245'}), [2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(10, {}, {bag = '4245'})}"
    SIXES = "{[0] = T.box(16, {}), [1] = T.box(6, {}, {bag = '4496'}), [2] = T.box(6, {}, {bag = '4496'}), [3] = T.box(6, {}, {bag = '4496'}), [4] = T.box(6, {}, {bag = '4496'})}"
    ONE_EMPTY = "{[0] = T.box(16, {}), [1] = T.box(10, {}, {bag = '4245'}), [2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'})}"

    def test_a_spare_bag_goes_to_whoever_gains_the_most_an_empty_slot_first(self):
        self.chars(self.TENS % "{{'856', 1}}", self.SIXES, self.ONE_EMPTY)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail C-R')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"), 'A bigger bag for C (8 more slots)')

    def test_the_higher_level_wins_a_tie(self):
        self.chars(self.TENS % "{{'856', 1}}", self.ONE_EMPTY, self.ONE_EMPTY,
                   "T.s:set('identity', 'B-R', {name = 'B', level = 30, money = 0})\n")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail B-R')

    def test_a_bag_on_its_way_fills_the_receivers_slot(self):
        self.chars(self.TENS % "{{'856', 1}}", self.SIXES, self.ONE_EMPTY,
                   "T.s:set('transit', 'C-R', {{item = '5765', count = 1, from = 'house'}})\n")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail B-R')

    def test_your_own_empty_slot_comes_first(self):
        self.chars("{[0] = T.box(16, {{'856', 1}}), [1] = T.box(10, {}, {bag = '4245'})}", self.ONE_EMPTY)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')
        self.assertEqual(self.ev("T.reminders('equip-bag')"), 'Put on Blue Leather Bag')
        self.assertEqual(self.ev("T.p.reminders[1].bag"), 2)

    SWAP = "(function() for _, r in ipairs(T.p.reminders) do if r.kind == 'swap-bag' then return r end end end)()"

    def test_a_bigger_bag_swaps_in_by_a_press(self):
        # BAG-17a (11-23, Ashgrove: "todo is never telling me to equiop it")
        a = "{[0] = T.box(16, {{'4245', 1}}), [1] = T.box(6, {}, {bag = '4496'}), [2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(10, {}, {bag = '4245'})}"
        self.chars(a, self.TENS % '{}')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')
        self.assertEqual(self.ev("T.reminders('swap-bag')"), 'Swap in Small Silk Pack')
        self.assertEqual(self.ev(self.SWAP + ".bag"), 1)
        self.assertIsNone(self.ev(self.SWAP + ".place"))                      # room enough: pressed anywhere
        self.assertEqual(self.ev(self.SWAP + ".why"), 'Bigger than your 6-slot bag: 4 more slots')

    def test_of_equal_smaller_bags_the_emptiest_is_swapped(self):
        # BAG-17a: Ashgrove's Green Silk Pack aimed at his full 8-slot bag while three 8-slot bags stood empty
        a = ("{[0] = T.box(16, {{'4245', 1}}), [1] = T.box(6, {{'2589', 1}, {'2589', 1}}, {bag = '4496'}), "
             "[2] = T.box(6, {}, {bag = '4496'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(10, {}, {bag = '4245'})}")
        self.chars(a, self.TENS % '{}')
        self.assertEqual(self.ev(self.SWAP + ".bag"), 2)

    def test_too_little_room_for_what_the_old_bag_holds_makes_it_a_bank_stop(self):
        self.run_lua("""T.full = function(size, bag)
            local l = {}
            for i = 1, size do l[i] = {'2589', 1} end
            return T.box(size, l, {bag = bag})
        end""")
        a = ("{[0] = T.box(2, {{'4245', 1}, {'2589', 1}}), [1] = T.full(6, '4496'), [2] = T.full(10, '4245'), "
             "[3] = T.full(10, '4245'), [4] = T.full(10, '4245')}")
        self.chars(a, self.TENS % '{}')
        self.assertEqual(self.ev(self.SWAP + ".place.kind"), 'bank')
        self.assertIn('the 6 things in it, so they go in the bank', self.ev(self.SWAP + ".why"))

    def test_a_bound_bag_nobody_can_use_is_vendored(self):
        self.chars(self.TENS % "{{'856', 1, true}}", self.SIXES)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')

    def test_bags_are_judged_by_slots_not_name(self):
        # Forever made the bag bigger: a worn copy says 12, the guide says 8 (Q-BAG-15)
        b = "{[0] = T.box(16, {}), [1] = T.box(10, {}, {bag = '4245'}), [2] = T.box(10, {}, {bag = '4245'}), [3] = T.box(10, {}, {bag = '4245'}), [4] = T.box(12, {}, {bag = '856'})}"
        self.chars(self.TENS % "{{'856', 1}}", b)
        ctx = "NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})"
        self.assertEqual(self.ev(f"NS.Bag.bagSize({ctx}, '856')"), 12)
        # 12 slots: A gains 2 over a 10, so it keeps it for its own slot
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')

    def test_a_reagent_bag_goes_in_the_reagent_slot(self):
        self.chars("{[0] = T.box(16, {{'22233', 1}})}",
                   "{[0] = T.box(16, {}), [5] = T.box(12, {}, {bag = '22233', reagent = true})}")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')
        self.assertEqual(self.ev("T.reminders('equip-bag')"), 'Put on Small Reagent Pouch')
        self.assertEqual(self.ev("T.p.reminders[1].bag"), 5)

    def test_an_unbound_bag_that_would_add_bank_slots_is_kept(self):
        self.chars(self.TENS % "{{'856', 1}}", self.TENS % '{}', extra="""
            T.s:set('bank', 'B-R', {[-1] = T.box(24, {}), slots = {owned = 1}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_a_spare_bag_nobody_gains_from_is_sold_its_normal_way(self):
        self.chars(self.TENS % "{{'856', 1}}", self.TENS % '{}')
        self.assertNotIn('keep', self.ev("T.parts('A-R|bags|0|1')"))
        self.assertNotIn('mail', self.ev("T.parts('A-R|bags|0|1')"))


class RoomTests(BagsCase):
    """Room for loot (BAG-23..25) and the bags-full row (BAG-28)."""
    def full(self, first, where="{zone = 'Elwynn Forest'}"):
        # sixteen stacks: the given ones, then Linen Cloth
        self.run_lua(f"""
            local list = {first}
            while #list < 16 do list[#list + 1] = {{'2589', 20}} end
            T.char('A', 0, list)
            T.s:set('where', 'A-R', {where})
            T.s:addRef('prices', {{['2589'] = {{low7 = 120}}}})
            T.plan()
        """)

    def test_the_cheapest_stack_nothing_needs_makes_room(self):
        self.full("{{'90201', 2}}")
        self.assertEqual(self.ev("NS.Room.candidate(T.p, T.view, 'A-R').stack"), 'A-R|bags|0|1')
        self.assertEqual(self.ev("NS.Room.candidate(T.p, T.view, 'A-R').value"), 10)

    def test_never_blue_tools_camp_openables_quest_items_or_what_no_vendor_buys(self):
        self.run_lua("""
            T.item('7000', {name = 'Blue Ring', quality = 3, sell = 1, class = 4})
            T.item('5956', {name = 'Blacksmith Hammer', quality = 1, sell = 4, class = 2})
            T.item('279981', {name = 'Basic Campfire', quality = 1, sell = 1, class = 15})
            T.item('5523', {name = 'Small Barnacled Clam', quality = 1, sell = 3, class = 15}); T.flags('5523', {open = true})
            T.item('7001', {name = 'Odd Rock', quality = 1, sell = 0, class = 15})
            T.char('A', 0, {{'7000', 1}, {'5956', 1}, {'279981', 2}, {'5523', 1}, {'723', 2}, {'7001', 1}})
            T.s:set('quests', 'A-R', {quests = {{title = 'Stew', items = {{name = 'Goretusk Liver', need = 8}}}}})
            T.plan()
        """)
        self.assertIsNone(self.ev("NS.Room.candidate(T.p, T.view, 'A-R')"))

    def test_never_from_the_reagent_bag(self):
        self.run_lua("""
            T.char('A', 0, {})
            T.s:set('bags', 'A-R', {[0] = T.box(1, {{'2589', 20}}), [5] = T.box(4, {{'90201', 1}}, {reagent = true})})
            T.plan()
        """)
        self.assertEqual(self.ev("NS.Room.candidate(T.p, T.view, 'A-R').stack"), 'A-R|bags|0|1')

    def test_never_what_a_plan_keeps(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-KEEP', title = 'a plan', wants = function(ctx) ctx:keep{item = '90201', count = 1, tier = 'prof'} end}
        """)
        self.full("{{'90201', 2}, {'2589', 1}}")
        self.assertEqual(self.ev("NS.Room.candidate(T.p, T.view, 'A-R').stack"), 'A-R|bags|0|2')

    def test_bags_full_out_of_town_the_first_row_destroys_the_cheapest(self):
        self.full("{{'90201', 2}}")
        self.assertEqual(self.ev("T.reminders('destroy')"), 'Destroy Broken Fang (bags full)')
        self.assertEqual(self.ev("T.rows({town = false})").split(' | ')[0], 'Destroy Broken Fang')

    def test_in_a_town_the_vendor_makes_room_instead(self):
        self.full("{{'90201', 2}}", "{zone = 'Stormwind City', town = 'Stormwind City'}")
        self.assertEqual(self.ev("T.reminders('destroy')"), '')

    def test_bags_with_room_destroy_nothing(self):
        self.run_lua("T.char('A', 0, {{'90201', 2}}); T.s:set('where', 'A-R', {zone = 'Elwynn Forest'}); T.plan()")
        self.assertEqual(self.ev("T.reminders('destroy')"), '')


class DeadGearTests(BagsCase):
    """BAG-29: soulbound gear nobody buys."""
    def test_bound_green_gear_no_vendor_buys_is_destroyed(self):
        self.run_lua("""
            T.item('7100', {name = 'Recruit Boots', quality = 2, sell = 0, class = 4})
            T.char('A', 0, {{'7100', 1, true}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 destroy')
        self.assertEqual(self.ev("T.rows()"), 'Destroy Recruit Boots')

    def test_never_blue_never_unbound_never_what_a_vendor_buys(self):
        self.run_lua("""
            T.item('7101', {name = 'Blue Boots', quality = 3, sell = 0, class = 4})
            T.item('7102', {name = 'Loose Boots', quality = 2, sell = 0, class = 4})
            T.item('7103', {name = 'Sold Boots', quality = 2, sell = 50, class = 4})
            T.char('A', 0, {{'7101', 1, true}, {'7102', 1}, {'7103', 1, true}}); T.plan()
        """)
        self.assertEqual(self.ev("T.fate('A-R|bags|0|1')"), 'hold')
        self.assertEqual(self.ev("T.fate('A-R|bags|0|2')"), 'bank')
        self.assertEqual(self.ev("T.fate('A-R|bags|0|3')"), 'vendor')



class DeadWeightTests(BagsCase):
    """BANK-23a (11-17: "maybe once its considered dead we have a pop up window that gives us the choices? one of them
    being just leave it alone?"): what the bank's popup lists."""
    DEAD = """
        T.item('7200', {name = 'Extra Quest Thing', quality = 1, sell = 0, class = 12})
        T.item('7201', {name = 'Odd Rock', quality = 1, sell = 0, class = 15})
        T.item('7202', {name = 'Blue Charm', quality = 3, sell = 0, class = 15})
        T.item('7203', {name = 'Old Key', quality = 1, sell = 0, class = 13})
        T.s:set('quests', 'A-R', {quests = {}, itemsKnown = true})            -- Questie knew every quest in the log
    """

    def dead(self):
        return self.ev("(function() local o = {} for _, e in ipairs(NS.Dead.list(T.p, T.view, 'A-R')) do "
                       "o[#o + 1] = e.name .. ' x' .. e.count end return table.concat(o, ', ') end)()")

    def test_nothing_uses_it_and_nothing_buys_it(self):
        self.run_lua(self.DEAD + """
            T.char('A', 0, {{'7200', 1, true}, {'6948', 1}}, {{'7201', 3}, {'7201', 2}, {'7202', 1, true}, {'7203', 1}})
            T.plan()
        """)
        self.assertEqual(self.dead(), 'Extra Quest Thing x1, Odd Rock x5')          # never blue, a key, a hearthstone kept
        self.assertIn('A quest item no quest in your log uses', self.ev("NS.Dead.list(T.p, T.view, 'A-R')[1].why"))
        self.assertIn('No vendor buys it, the house has no price', self.ev("NS.Dead.list(T.p, T.view, 'A-R')[2].why"))
        self.assertEqual(self.ev("#NS.Dead.list(T.p, T.view, 'A-R')[2].stacks"), 2)

    def test_one_he_left_alone_is_never_asked_again(self):
        self.run_lua(self.DEAD + """
            T.s:set('deadItems', 'account', {['7201'] = 1000})
            T.char('A', 0, {{'7200', 1, true}}, {{'7201', 3}}); T.plan()
        """)
        self.assertEqual(self.dead(), 'Extra Quest Thing x1')

    def test_a_quest_in_the_log_keeps_its_item_and_an_unknown_log_lists_no_quest_item(self):
        # BAG-05a (11-17: "the items you had me destory were for quests that say complete, meaning i STILL have to turn
        # them in with the quest item"): Verner's Note, handed over by The Price of Shoes (118, complete in the log)
        self.run_lua(self.DEAD + """
            T.item('1283', {name = "Verner's Note", quality = 1, sell = 0, class = 12, bind = 4})
            T.s:set('quests', 'A-R', {itemsKnown = true, quests = {{id = 118, title = 'The Price of Shoes', items = {},
                itemIds = {[1283] = true}}}})
            T.char('A', 0, {{'1283', 1, true}}, {{'7200', 1, true}}); T.plan()
        """)
        self.assertEqual(self.dead(), 'Extra Quest Thing x1')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')
        self.assertIn('For your quest The Price of Shoes', self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"))
        # a quest Questie does not know: no quest item is ever called unused
        self.run_lua("""
            T.s:set('quests', 'A-R', {itemsKnown = false, quests = {{id = 95161, title = 'Remember That I Love You', items = {}}}})
            T.plan()
        """)
        self.assertEqual(self.dead(), '')

    def test_what_a_rule_keeps_or_a_vendor_buys_is_not_dead(self):
        self.run_lua(self.DEAD + """
            NS.Rules.add{id = 'T-KEEP', title = 'kept', wants = function(ctx) ctx:keep{item = '7201', count = 5, tier = 'must'} end}
            T.char('A', 0, {{'90201', 2}}, {{'7201', 5}}); T.plan()
        """)
        self.assertEqual(self.dead(), '')

if __name__ == '__main__':
    unittest.main()


class GuideClaimTests(BagsCase):
    def test_the_guides_keep_takes_only_what_no_other_rule_keeps(self):
        # 11-19 (Ashgrove's Healing Potions banked for one rule and taken back for another): BAG-34 claims last
        self.run_lua("""
            T.item('929', {name = 'Healing Potion', quality = 1, sell = 100, class = 0, sub = 1, stack = 5})
            NS.Rules.add{id = 'T-FIGHT', title = 'potions', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '929', count = 5, where = 'bags', tier = 'fight'} end end}
            T.char('A', 0, {{'929', 5}, {'929', 1}})
            T.s:set('guideItems', 'A-R', {['929'] = {guide = '41-41 Badlands', quest = 715}})
            T.plan()
        """)
        short = self.ev("(function() local n = 0 for _, w in ipairs(T.p.wants) do if w.rule == 'T-FIGHT' and (w.unmet or 0) > 0 then n = n + 1 end end return n end)()")
        self.assertEqual(short, 0)


class BookTests(BagsCase):
    """BAG-35, BAG-36 (11-19: "there is like a bunch of books in the game that require collecting ... those items should
    never be in question about what to do with. they all go to the person in the top of the mage tower for turn in")."""
    BOOKS = """
        T.item('203755', {name = "Archmage Theocritus' Research Journal", quality = 1, sell = 0, class = 5, sub = 0, bind = 1})
        T.item('209845', {name = 'Bewitchments and Glamours', quality = 1, sell = 0, class = 5, sub = 0, bind = 1})
        T.item('203754', {name = 'Book Two', quality = 1, sell = 0, class = 5, sub = 0, bind = 1})
        T.item('208860', {name = 'Book Three', quality = 1, sell = 0, class = 5, sub = 0, bind = 1})
        T.item('209849', {name = 'Book Four', quality = 1, sell = 0, class = 5, sub = 0, bind = 1})
        T.s:set('quests', 'A-R', {quests = {}, itemsKnown = true})
        T.partsOf = function(item)
            local out = {}
            for id, s in pairs(T.p.stacks) do if s.stack.item == item then out[#out + 1] = T.parts(id) end end
            table.sort(out)
            return table.concat(out, ' / ')
        end
    """

    def dead(self):
        return self.ev("(function() local o = {} for _, e in ipairs(NS.Dead.list(T.p, T.view, 'A-R')) do "
                       "o[#o + 1] = e.name end return table.concat(o, ', ') end)()")

    def test_a_book_is_never_dead_weight_sold_or_room(self):
        self.run_lua(self.BOOKS + """
            T.char('A', 0, {{'203755', 1, true}}, {{'209845', 1, true}})
            T.s:set('where', 'A-R', {zone = 'Elwynn Forest'})
            T.plan()
        """)
        self.assertEqual(self.dead(), '')
        self.assertEqual(self.ev("T.partsOf('203755')"), '1 keep bank')            # BAG-36a: to the bank, for the room
        self.assertEqual(self.ev("T.partsOf('209845')"), '1 keep')                 # out of town: stays in the bank
        self.assertEqual(self.ev("NS.Bag.neverDestroy(NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'T'}, {}), '203755')"),
                         'a library book')
        self.assertEqual(self.ev("T.reminders()"), '')

    FIVE = "T.char('A', 0, {{'203755', 1, true}, {'203754', 1, true}, {'208860', 1, true}}, {{'209845', 1, true}, {'209849', 1, true}})"

    def test_in_stormwind_with_five_they_come_out_and_go_to_garion_wendell(self):
        # BAG-36a (11-25: "once i have 5 books that's when we actually go and turn them in no sooner")
        self.run_lua(self.BOOKS + self.FIVE + """
            T.s:set('where', 'A-R', {zone = 'Stormwind City'})
            T.plan()
        """)
        self.assertEqual(self.ev("T.reminders()"), 'Turn in 3 library books to Garion Wendell')
        self.assertIn('top of the Mage Tower', self.ev("T.p.reminders[1].why"))
        self.assertEqual(self.ev("T.p.reminders[1].place.name"), 'Garion Wendell')
        self.assertEqual(self.ev("T.p.reminders[1].kind"), 'goto')                 # UI-08b: the button leads there
        self.assertIn('take', self.ev("T.partsOf('209845')"))                     # the bank's comes out for it

    def test_fewer_than_five_wait_in_the_bank_even_in_stormwind(self):
        # BAG-36a (11-25: "they can just go in the bank until i'm actually in stormwind")
        self.run_lua(self.BOOKS + """
            T.char('A', 0, {{'203755', 1, true}, {'203754', 1, true}}, {{'209845', 1, true}, {'209849', 1, true}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City'})
            T.plan()
        """)
        self.assertEqual(self.ev("T.reminders()"), '')
        self.assertEqual(self.ev("T.partsOf('203755')"), '1 keep bank')
        self.assertEqual(self.ev("T.partsOf('209845')"), '1 keep')

    def test_where_he_talked_to_him_wins(self):
        self.run_lua(self.BOOKS + self.FIVE + """
            T.s:set('where', 'A-R', {zone = 'Stormwind City'})
            T.s:set('place', 'books', {{map = 1453, x = 0.378, y = 0.80, zone = 'Stormwind City', wx = 1, wy = 1}})
            T.plan()
        """)
        self.assertEqual(self.ev("T.p.reminders[1].place.x"), 0.378)

    def test_a_book_turned_in_already_gets_no_row_and_is_still_kept(self):
        self.run_lua(self.BOOKS + """
            T.char('A', 0, {{'203755', 1, true}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City'})
            T.s:set('booksDone', 'A-R', {[79092] = true})
            T.plan()
        """)
        self.assertEqual(self.ev("T.reminders()"), '')
        self.assertEqual(self.ev("T.partsOf('203755')"), '1 keep bank')            # BAG-36a: in the bank too
        self.assertEqual(self.dead(), '')
