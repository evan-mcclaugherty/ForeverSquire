"""Mail rules (RULES.md MAIL-01..30) and the gold a character keeps (MONEY-19, MONEY-21): what may go by
mail, to whom, and when gold waits in the mailbox. Each test loads only this area's rule files on a
clean rule book, so another area's rules never decide here."""
import unittest

from base import CoreCase, ADDON

MINE = ('Rules/Mail.lua', 'Rules/Train.lua', 'Rules/Crate.lua')
LOAD = '\n'.join('assert(loadfile("%s"))("ArthasForever2", NS)' % (ADDON / f).as_posix() for f in MINE)

HELP = """
T.dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
T.rows = function(extra)
    local o = {here = {wx = 0, wy = 0, map = 1453, zone = 'Stormwind City'}, dist = T.dist, town = 'Stormwind City'}
    for k, v in pairs(extra or {}) do o[k] = v end
    T.e = NS.Errands.build(T.p, T.view, o)
    local out = {}
    for _, r in ipairs(T.e.rows) do
        out[#out + 1] = (r.n and (r.n .. '. ') or '') .. r.title .. (r.grey and (' [' .. r.grey .. ']') or '')
    end
    return table.concat(out, ' | ')
end
T.rems = function()
    local o = {}
    for _, r in ipairs(T.p.reminders) do o[#o + 1] = r.rule .. ': ' .. r.text end
    return table.concat(o, ' | ')
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, ' | ')
end
-- A want of `count` of `item` for A, from a made-up plan (tier prof), so the mail source is tried.
T.need = function(item, count, who)
    NS.Rules.add{id = 'T-NEED', title = 'For the plan', wants = function(ctx)
        if ctx.char == (who or 'A-R') then ctx:want{item = item, count = count, tier = 'prof'} end end}
end
T.s:set('iteminfo', '2589', {name = 'Linen Cloth', class = 7, sub = 5, stack = 20, sell = 13, quality = 1})
T.s:set('iteminfo', '2840', {name = 'Copper Bar', class = 7, sub = 7, stack = 20, sell = 10, quality = 1})
T.s:set('iteminfo', '2318', {name = 'Light Leather', class = 7, sub = 6, stack = 20, sell = 15, quality = 1})
T.s:set('iteminfo', '2320', {name = 'Coarse Thread', class = 7, sub = 0, stack = 20, sell = 2, quality = 1})
T.s:set('iteminfo', '4536', {name = 'Shiny Red Apple', class = 0, sub = 5, stack = 20, sell = 1, quality = 1})
T.s:set('iteminfo', '6947', {name = 'Instant Poison', class = 0, sub = 0, stack = 20, sell = 5, quality = 1})
T.s:set('iteminfo', '5060', {name = "Thieves' Tools", class = 15, sub = 0, stack = 1, sell = 0, quality = 1})
T.s:set('iteminfo', '7071', {name = 'Iron Buckle', class = 7, sub = 0, stack = 20, sell = 10, quality = 1, bind = 1})
T.s:set('iteminfo', '2598', {name = 'Pattern: Red Linen Robe', class = 9, sub = 2, stack = 1, sell = 50, quality = 1, bind = 2})
"""


class Case(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD + HELP)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup + "\nT.plan('%s')" % current)
        self.assertEqual(self.ev('T.errs()'), '')


class FullStackTests(Case):
    def test_a_full_stack_of_cloth_goes_whole_when_four_are_needed(self):
        self.plan("T.need('2589', 4); T.char('A', 5000, {}); T.char('B', 1000, {{'2589', 20}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 mail A-R')
        self.assertEqual(self.ev('T.source(1)'), 'mail')

    def test_a_part_stack_of_cloth_waits(self):
        self.plan("T.need('2589', 4); T.char('A', 5000, {}); T.char('B', 1000, {{'2589', 12}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '12 hold')
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')

    def test_what_the_sender_keeps_of_a_full_stack_leaves_a_part_that_waits(self):
        self.plan("""
            NS.Rules.add{id = 'T-KEEPB', title = 'B keeps 5', wants = function(ctx)
                if ctx.char == 'B-R' then ctx:keep{item = '2589', count = 5, tier = 'ahead'} end end}
            T.need('2589', 4); T.char('A', 5000, {}); T.char('B', 1000, {{'2589', 20}})""")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '5 keep; 15 hold')

    def test_thirty_needed_two_full_stacks_go_and_the_part_stack_waits(self):
        self.plan("T.need('2318', 30); T.char('A', 5000, {}); T.char('B', 1000, {{'2318', 20}, {'2318', 20}, {'2318', 7}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 mail A-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|2')"), '20 mail A-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|3')"), '7 hold')

    def test_a_bar_a_recipe_makes_moves_as_needed(self):
        self.plan("T.need('2840', 4); T.char('A', 5000, {}); T.char('B', 1000, {{'2840', 20}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '4 mail A-R; 16 hold')


class GatheredForTests(Case):
    """MAIL-05a (11-16): Idlewood picked the 10 Peacebloom asked of it for Bumblewit's potions, and nothing sent
    them: "Send 10 now"."""
    def setUp(self):
        super().setUp()
        self.run_lua('assert(loadfile("%s"))("ArthasForever2", NS)' % (ADDON / 'Rules/Gather.lua').as_posix())
        self.run_lua("""
            T.s:set('iteminfo', '2447', {name = 'Peacebloom', class = 7, sub = 9, stack = 20, sell = 5, quality = 1})
            T.s:addRef('guide.nodes', {zones = {['Elwynn Forest'] = {1, 12, 'EK'}},
                nodes = {['Elwynn Forest'] = {{'herb', 'Peacebloom', 1, 1, 70, 46, 53, {2447, 100}}}}}, 'nodes')
            T.craftNeed = function(item, count)
                NS.Rules.add{id = 'T-CRAFT', title = 'For 10 Minor Healing Potion', wants = function(ctx)
                    if ctx.char == 'A-R' then ctx:want{item = item, count = count, tier = 'prof', craft = 'A-R:potion'} end end}
            end
            T.herbalist = function() T.s:set('skills', 'B-R', {Herbalism = {rank = 95, max = 150}}) end
        """)

    def test_a_gatherers_part_stack_that_covers_a_craft_goes_now(self):
        self.plan("T.craftNeed('2447', 10); T.char('A', 5000, {}); T.char('B', 1000, {{'2447', 10}}); T.herbalist()")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 mail A-R')
        self.assertEqual(self.ev('T.source(1)'), 'mail')

    def test_a_part_stack_short_of_the_craft_still_waits(self):
        self.plan("T.craftNeed('2447', 10); T.char('A', 5000, {}); T.char('B', 1000, {{'2447', 7}}); T.herbalist()")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '7 hold')

    def test_without_the_skill_to_gather_it_a_part_stack_waits(self):
        self.plan("T.craftNeed('2447', 10); T.char('A', 5000, {}); T.char('B', 1000, {{'2447', 10}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 hold')

    def test_a_need_that_is_no_craft_keeps_full_stacks(self):
        self.plan("T.need('2447', 10); T.char('A', 5000, {}); T.char('B', 1000, {{'2447', 10}}); T.herbalist()")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 hold')


class NeverMailedTests(Case):
    def test_a_vendor_item_without_a_limit_is_bought_not_mailed(self):
        self.plan("""
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['2320'] = {price = 9, lot = 1}}})
            T.s:set('sells', '2320', {66})
            T.need('2320', 5); T.char('A', 5000, {}); T.char('B', 1000, {{'2320', 10}})""")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 hold')

    def test_the_guides_vendor_counts_too(self):
        self.plan("""
            T.s:addRef('guide.sells', {[2320] = {{npc = 1250, name = 'Drake'}}})
            T.need('2320', 5); T.char('A', 5000, {}); T.char('B', 1000, {{'2320', 10}})""")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 hold')

    def test_a_vendor_item_in_limited_stock_may_be_mailed(self):
        self.plan("""
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['2320'] = {price = 9, lot = 1, limited = true}}})
            T.s:set('sells', '2320', {66})
            T.need('2320', 5); T.char('A', 5000, {}); T.char('B', 1000, {{'2320', 10}})""")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '5 mail A-R; 5 hold')

    def test_bind_on_pickup_is_never_mailed(self):
        self.plan("T.need('7071', 1); T.char('A', 5000, {}); T.char('B', 1000, {{'7071', 5}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '5 hold')

    def test_own_food_and_the_rogue_kit_stay(self):
        for item in ('4536', '6947', '5060'):
            with self.subTest(item=item):
                self.run_lua('T.fresh()\n' + LOAD + HELP)
                self.plan("T.need('%s', 1); T.char('A', 5000, {}); T.char('B', 1000, {{'%s', 5}})" % (item, item))
                self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '5 hold')

    def test_outgrown_food_may_trickle_down(self):
        # MAIL-12 (11-16): what B no longer uses goes to a trickle-down want (FIGHT-40); its own stays
        # claimed by its own wants, so only the spare reaches here.
        self.plan("""
            NS.Rules.add{id = 'FIGHT-40', title = 'Outgrown supplies trickle down', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '4536', count = 5, where = 'bank', tier = 'ahead', onlyMail = true} end end}
            NS.Rules.add{id = 'T-OWN', title = 'B eats 3', wants = function(ctx)
                if ctx.char == 'B-R' then ctx:keep{item = '4536', count = 3, tier = 'fight'} end end}
            T.char('A', 5000, {}); T.char('B', 1000, {{'4536', 8}})""")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '3 keep; 5 mail A-R')


class RestingTests(Case):
    def test_nothing_is_mailed_to_a_resting_character_being_played(self):
        self.plan("T.need('2840', 4); T.char('A', 5000, {}, nil, {resting = true}); T.char('B', 1000, {{'2840', 20}})")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 hold')

    def test_a_resting_character_being_played_is_asked_for_nothing(self):
        self.plan("T.need('2840', 4); T.char('A', 5000, {}); T.char('B', 1000, {{'2840', 20}}, nil, {resting = true})",
                  current='B-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 hold')
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')


RECIPE = """
T.char('A', 5000, {{'2598', 1}}); T.char('B', 0, {}); T.char('C', 0, {})
T.s:set('skills', 'B-R', {Tailoring = {rank = 50, max = 75}})
T.s:set('skills', 'C-R', {Tailoring = {rank = 120, max = 150}})
"""


class RecipeTests(Case):
    def test_a_recipe_goes_to_the_one_leveler_who_can_learn_it(self):
        self.plan(RECIPE + """
            T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
            T.s:set('recipes', 'B-R', {Tailoring = {{name = 'Brown Linen Robe', learned = true}}})
            T.s:set('recipes', 'C-R', {Tailoring = {}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail B-R')
        self.assertIn('B can learn Red Linen Robe', self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"))

    def test_a_recipe_a_vendor_sells_dear_still_goes_to_the_leveler(self):
        # MAIL-07a (11-16: Blood Sausage, 4s at Kendor Kabonka: "why not send this to my cook instead right?")
        self.plan(RECIPE + """
            T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
            T.s:set('recipes', 'B-R', {Tailoring = {}})
            T.s:set('vendor', 66, {name = 'Kendor Kabonka', items = {['2598'] = {price = 400, lot = 1}}})
            T.s:set('sells', '2598', {66})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail B-R')

    def test_a_recipe_a_vendor_sells_for_less_than_the_stamp_stays(self):
        self.plan(RECIPE + """
            T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
            T.s:set('recipes', 'B-R', {Tailoring = {}})
            T.s:set('vendor', 66, {name = 'Kendor Kabonka', items = {['2598'] = {price = 25, lot = 1}}})
            T.s:set('sells', '2598', {66})""")
        self.assertNotIn('mail', self.ev("T.parts('A-R|bags|0|1')"))

    def test_one_the_leveler_knows_is_stock_to_sell(self):
        self.plan(RECIPE + """
            T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
            T.s:set('recipes', 'B-R', {Tailoring = {{name = 'Red Linen Robe', learned = true}}})
            T.s:set('recipes', 'C-R', {Tailoring = {}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 hold')

    def test_without_a_leveler_the_highest_skill_that_can_learn_it(self):
        self.plan(RECIPE + """
            T.s:set('recipes', 'B-R', {Tailoring = {}})
            T.s:set('recipes', 'C-R', {Tailoring = {}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail C-R')

    def test_never_on_a_doubt_a_window_never_read(self):
        self.plan(RECIPE)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 hold')

    def test_a_bound_recipe_stays(self):
        self.plan("""
            T.char('A', 5000, {{'2598', 1, true}}); T.char('B', 0, {})
            T.s:set('skills', 'B-R', {Tailoring = {rank = 50, max = 75}})
            T.s:set('recipes', 'B-R', {Tailoring = {}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 hold')

    def test_never_to_a_resting_leveler(self):
        self.plan(RECIPE + """
            T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
            T.s:set('settings', 'B-R', {resting = true})
            T.s:set('recipes', 'B-R', {Tailoring = {}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 hold')

    def test_the_recipe_rides_in_a_mail_row(self):
        self.plan(RECIPE + """
            T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
            T.s:set('recipes', 'B-R', {Tailoring = {}})
            T.s:set('place', 'mailbox', {{wx = 50, wy = 0, map = 1453}})""")
        self.assertEqual(self.ev('T.rows()'), '1. Mail B (1)')


class GoldTests(Case):
    def test_the_floor_is_twenty_copper_a_level(self):
        self.assertEqual(self.ev('NS.Money.floor(20)'), 400)
        self.assertEqual(self.ev('NS.Money.floor(0)'), 20)

    def test_gold_in_the_mailbox_is_collected(self):
        self.plan("""
            T.char('A', 100, {})
            T.s:set('place', 'mailbox', {{wx = 50, wy = 0, map = 1453}})
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', money = 5000, cod = 0, items = {}}}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true})""")
        self.assertEqual(self.ev('T.rems()'), 'MONEY-21: Collect your mail')
        self.assertEqual(self.ev('T.rows()'), '1. Collect your mail')
        self.assertIn('50s', self.ev('T.e.rows[1].why'))
        self.assertEqual(self.ev('NS.Money.purse(T.p and NS.Rules.context(T.view, "A-R", "A-R", {id = "x"}, {}))'), 5100)

    def test_cash_on_delivery_gold_is_not_ours(self):
        self.plan("""
            T.char('A', 100, {})
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Someone', money = 5000, cod = 300, items = {}}}})""")
        self.assertEqual(self.ev('T.rems()'), '')


class CollectTests(Case):
    def test_something_bought_or_sent_and_not_collected_says_collect_your_mail(self):
        # MAIL-23 (11-16: "it had me buy 5 rough stone, but then it didn't tell me after to get the mail")
        self.plan("""
            T.char('A', 100, {}); T.char('B', 100, {})
            T.s:set('place', 'mailbox', {{wx = 50, wy = 0, map = 1453}})
            T.s:set('transit', 'A-R', {{item = '2589', count = 20, from = 'B-R', how = 'mail'},
                                       {item = '2840', count = 5, from = 'house', how = 'bought'}, {money = 300, from = 'B-R'}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true})""")
        self.assertEqual(self.ev('T.rems()'), 'MAIL-23: Collect your mail')
        self.assertEqual(self.ev('T.rows()'), '1. Collect your mail')
        self.assertIn('Linen Cloth, Copper Bar, 3s', self.ev('T.e.rows[1].why'))

    def test_the_games_new_mail_flag_says_collect_your_mail(self):
        # MAIL-23 (11-17: "logged in and didn't check my mail on purpose ... todo never had me go get my mail")
        self.plan("""
            T.char('A', 100, {})
            T.s:set('place', 'mailbox', {{wx = 50, wy = 0, map = 1453}})
            T.s:set('mailFlag', 'A-R', {new = true, from = {'Stormwind Auction House'}})
            T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true})""")
        self.assertEqual(self.ev('T.rems()'), 'MAIL-23: Collect your mail')
        self.assertEqual(self.ev('T.rows()'), '1. Collect your mail')
        self.assertIn('from Stormwind Auction House', self.ev('T.e.rows[1].why'))

    def test_out_of_a_city_only_an_upgrade_to_wear_is_a_stop(self):
        # MAIL-23a (11-27: "yes if its just money coming in - if i can wear an upgrade go get it if its sitting in the mail")
        setup = """
            T.char('A', 100, {})
            T.s:set('place', 'mailbox', {{wx = 50, wy = 0, map = 1453}})
            T.s:set('where', 'A-R', {zone = 'Redridge Mountains', town = 'Lakeshire'})
            T.s:set('mailFlag', 'A-R', {new = true, from = {'Alliance Auction House'}})
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', money = 5000, cod = 0, items = {}}}})"""
        self.plan(setup)
        self.assertEqual(self.ev('T.rems()'), '')                                       # money, the flag: wait for a city
        self.plan(setup + """
            T.s:set('transit', 'A-R', {{item = '2840', count = 1, from = 'house', how = 'bought'}})
            T.oldUp = T.oldUp or NS.Gear.lootUpgrade
            NS.Gear.lootUpgrade = function(view, char, item) if item == '2840' then return 'Head' end end""")
        self.assertEqual(self.ev('T.rems()'), 'MAIL-23: Collect your mail')
        self.assertIn('An upgrade to wear waits in your mailbox', self.ev("(function() for _, r in ipairs(T.p.reminders) do "
                      "if r.rule == 'MAIL-23' then return r.why end end end)()"))
        self.run_lua("NS.Gear.lootUpgrade = T.oldUp")

    def test_no_flag_no_row(self):
        self.plan("""
            T.char('A', 100, {})
            T.s:set('mailFlag', 'A-R', {new = false})""")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_only_the_character_played_is_told(self):
        self.plan("""
            T.char('A', 100, {}); T.char('B', 100, {})
            T.s:set('transit', 'B-R', {{item = '2589', count = 20, from = 'A-R', how = 'mail'}})""")
        self.assertEqual(self.ev('T.rems()'), '')


if __name__ == '__main__':
    unittest.main()
