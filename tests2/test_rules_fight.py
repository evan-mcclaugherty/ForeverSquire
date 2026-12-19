"""Ready to fight (RULES.md FIGHT-01..37): food, drink, bandages, potions, buff food, ammo, the rogue's
kit, pet food, totems and the repair reminder, as the player would see them in the plan."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

FIGHT = (ADDON / 'Rules' / 'Fight.lua').as_posix()

HELP = r"""
T.me = function(name, class, level, money, bags, bank)
    local k = T.char(name, money or 5000, bags or {}, bank)
    T.s:set('identity', k, {name = name, class = class, level = level or 20, money = money or 5000, faction = 'Alliance'})
    return k
end
T.info = function(id, name, class, sub, req, stack, sell)
    T.s:set('iteminfo', tostring(id), {name = name, class = class, sub = sub, req = req, stack = stack or 20, sell = sell or 1})
end
T.vendor = function(npc, name, zone, items, repair)
    local list = {}
    for k, price in pairs(items) do list[tostring(k)] = {price = price, lot = 1} end
    T.s:set('vendor', npc, {name = name, place = {zone = zone}, items = list, repair = repair})
    for k in pairs(list) do
        local l = NS.U.copy(T.s:get('sells', k) or {})
        l[#l + 1] = npc
        T.s:set('sells', k, l)
    end
    local z = NS.U.copy(T.s:get('vendorsIn', zone) or {})
    z[#z + 1] = npc
    T.s:set('vendorsIn', zone, z)
end
T.at = function(name, zone, town) T.s:set('where', name .. '-R', {zone = zone, town = town}) end
T.wantOf = function(rule, label, item)
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule and (label == nil or w.label == label) and (item == nil or w.items[1] == item) then return w end
    end
end
-- "item status have/count: source count item@npc, ..."
T.desc = function(rule, label, item)
    local w = T.wantOf(rule, label, item)
    if not w then return 'none' end
    local src = {}
    for _, s in ipairs(w.sources) do
        src[#src + 1] = s.kind .. ' ' .. s.count .. ' ' .. tostring(s.item) .. (s.npc and ('@' .. s.npc) or '') .. (s.waiting and ' waiting' or '')
    end
    return w.items[1] .. ' ' .. w.status .. ' ' .. w.have .. '/' .. w.count .. (#src > 0 and (': ' .. table.concat(src, ', ')) or '')
end
T.reminder = function(rule)
    for _, r in ipairs(T.p.reminders) do if r.rule == rule then return r end end
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, '\n')
end
"""

# Breads (Q-ITEM-24: consumable 0, food and drink 5) and their guide kinds (GuideData.petfood).
BREAD = """
T.info(4540, 'Tough Hunk of Bread', 0, 5, 1, 20, 1)
T.info(4541, 'Freshly Baked Bread', 0, 5, 5, 20, 4)
T.info(4542, 'Moist Cornbread', 0, 5, 15, 20, 10)
T.info(4544, 'Mulgore Spice Bread', 0, 5, 25, 20, 40)
T.info(422, 'Dwarven Mild', 0, 5, 15, 20, 10)
T.s:addRef('guide.petfood', {[4540] = {4, 5}, [4541] = {4, 15}, [4542] = {4, 25}, [4544] = {4, 35}, [422] = {3, 25}})
T.vendor(66, 'Thomas Miller', 'Stormwind City', {[4540] = 25, [4541] = 50, [4542] = 100, [4544] = 200})
"""

DRINK = """
T.info(159, 'Refreshing Spring Water', 0, 5, 1, 20, 1)
T.info(1179, 'Ice Cold Milk', 0, 5, 5, 20, 4)
T.info(1205, 'Melon Juice', 0, 5, 15, 20, 10)
T.info(2136, 'Conjured Purified Water', 0, 5, 15, 20, 0)
T.vendor(67, 'Innkeeper Allison', 'Stormwind City', {[159] = 25, [1179] = 62, [1205] = 100})
"""

AMMO = """
T.info(2504, 'Worn Shortbow', 2, 2, 1, 1, 1)
T.info(2508, 'Old Blunderbuss', 2, 3, 1, 1, 1)
T.info(2512, 'Rough Arrow', 6, 2, 1, 200, 0)
T.info(2515, 'Sharp Arrow', 6, 2, 10, 200, 0)
T.info(3030, 'Razor Arrow', 6, 2, 25, 200, 0)
T.info(2516, 'Light Shot', 6, 3, 1, 200, 0)
T.vendor(80, 'Frederick Stover', 'Stormwind City', {[2512] = 1, [2515] = 1, [3030] = 2, [2516] = 1})
"""

ROGUE = """
T.info(6947, 'Instant Poison', 0, 8, 20, 20, 0)
T.info(6949, 'Instant Poison II', 0, 8, 28, 20, 0)
T.info(3775, 'Crippling Poison', 0, 8, 20, 20, 0)
T.info(2928, 'Dust of Decay', 5, 0, 0, 20, 5)
T.info(2930, 'Essence of Pain', 5, 0, 0, 20, 12)
T.info(3371, 'Empty Vial', 7, 0, 0, 20, 1)
T.info(5140, 'Flash Powder', 5, 0, 0, 20, 6)
T.info(5060, "Thieves' Tools", 15, 0, 0, 1, 375)
T.vendor(90, 'Jasper Fel', 'Stormwind City', {[2928] = 20, [2930] = 50, [3371] = 4, [5140] = 25, [5060] = 1500})
"""


class FightCase(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{FIGHT}"))("ArthasForever2", NS)')
        self.run_lua(HELP)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


class FoodAndDrinkTests(FightCase):
    def test_food_over_half_a_stack_is_kept_and_bought_again_at_half(self):
        # FIGHT-12a (11-17: "top up only once you're down to 10" - "yes")
        self.plan(BREAD + "T.me('A', 'WARRIOR', 20, 5000, {{'4542', 15}}); T.at('A', 'Stormwind City', 'Stormwind City')")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 met 15/15')
        self.plan(BREAD + "T.me('A', 'WARRIOR', 20, 5000, {{'4542', 10}}); T.at('A', 'Stormwind City', 'Stormwind City')")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 10/20: vendor 10 4542@66')

    def test_a_warrior_buys_a_stack_of_the_best_food_a_vendor_sells_for_its_level(self):
        self.plan(BREAD + "T.me('A', 'WARRIOR', 20); T.at('A', 'Stormwind City', 'Stormwind City')")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 0/20: vendor 20 4542@66')
        self.assertEqual(self.ev("T.wantOf('FIGHT-07', 'food').sources[1].cost"), 2000)
        self.assertEqual(self.ev("T.wantOf('FIGHT-07', 'food').where"), 'bags')
        self.assertEqual(self.ev("T.wantOf('FIGHT-07', 'food').tier"), 'fight')
        self.assertIsNone(self.ev("T.wantOf('FIGHT-07', 'drink')"))          # a warrior has no mana

    def test_lower_food_does_not_count_and_is_left_to_the_selling_rules(self):
        self.plan(BREAD + "T.me('A', 'WARRIOR', 20, 5000, {{'4540', 10}, {'4542', 5}})")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 5/20: vendor 15 4542@66')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '10 hold')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '5 keep')

    def test_one_kind_of_food_only_the_other_leaves_the_bags(self):
        # FIGHT-07 (11-24: "end the mixed food rule its just too much bag space. only the best food, and only 1 stack")
        self.plan(BREAD + "T.me('A', 'ROGUE', 20, 5000, {{'4542', 12}, {'422', 8}})")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 met 12/12')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '8 hold')                 # the Dwarven Mild goes

    def test_a_held_kind_over_half_a_stack_is_the_one_and_at_the_top_up_the_vendors(self):
        self.plan(BREAD + "T.me('A', 'ROGUE', 20, 5000, {{'422', 15}})")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '422 met 15/15')        # nothing bought beside it
        self.plan(BREAD + "T.me('A', 'ROGUE', 20, 5000, {{'422', 6}})")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 0/20: vendor 20 4542@66')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '6 hold')

    def test_the_banks_food_comes_out(self):
        self.plan(BREAD + "T.me('A', 'WARRIOR', 20, 5000, {}, {{'4542', 20}})")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 keep take')
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 move 20/20')

    def test_one_extra_stack_waits_in_the_bank_and_more_is_left_to_the_selling_rules(self):
        self.plan(BREAD + "T.me('A', 'WARRIOR', 20, 5000, {{'4542', 20}, {'4542', 20}, {'4542', 5}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 keep')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '20 keep bank')   # FIGHT-39
        self.assertEqual(self.ev("T.parts('A-R|bags|0|3')"), '5 hold')

    def test_a_priest_wants_drink_and_no_food(self):
        self.plan(BREAD + DRINK + "T.me('A', 'PRIEST', 20)")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'drink')"), '1205 acquire 0/20: vendor 20 1205@67')
        self.assertIsNone(self.ev("T.wantOf('FIGHT-07', 'food')"))

    def test_a_hunter_wants_both(self):
        self.plan(BREAD + DRINK + "T.me('A', 'HUNTER', 20)")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 0/20: vendor 20 4542@66')
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'drink')"), '1205 acquire 0/20: vendor 20 1205@67')

    def test_a_mage_keeps_its_own_water_and_buys_none(self):
        self.plan(DRINK + "T.me('A', 'MAGE', 20, 5000, {{'2136', 10}})")
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'drink')"), '2136 missing 10/20')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '10 keep')

    def test_a_mage_buys_no_water_even_when_the_vendors_is_better(self):
        # FIGHT-07a (11-27: "i no longer want to buy food on the mage. mage only gets what it can conjur"; was: bought
        # while a vendor's beat his conjured, 11-20)
        self.plan(DRINK + "T.me('A', 'MAGE', 6, 5000, {})")
        self.assertNotIn('vendor', str(self.ev("T.desc('FIGHT-07', 'drink')")))
        self.plan(DRINK + "T.me('A', 'MAGE', 16, 5000, {{'1205', 10}})")          # Melon Juice held: not his to keep
        self.assertNotIn('vendor', str(self.ev("T.desc('FIGHT-07', 'drink')")))
        self.assertNotIn('keep', self.ev("T.parts('A-R|bags|0|1')"))

    def test_at_the_next_rank_he_conjures_again(self):
        self.plan(DRINK + "T.me('A', 'MAGE', 10, 5000, {})")                     # Conjured Fresh Water: as good as the milk
        self.assertNotIn('vendor', str(self.ev("T.desc('FIGHT-07', 'drink')")))

    def conjurer(self, level, bags, cast=None):
        self.plan(DRINK + f"""T.me('A', 'MAGE', {level}, 5000, {bags})
            T.s:set('spells', 'A-R', {{known = {{['Conjure Water'] = true, ['Conjure Food'] = true}}}})
            T.remindOf = function(id) for _, r in ipairs(T.p.reminders) do if r.id == id then return r end end end
            {cast or ''}""")

    def test_at_five_or_fewer_conjure_up_to_a_stack(self):
        # FIGHT-07c (11-20: "it conjures multiples ... 3 conjures isn't gonna work anymore")
        self.conjurer(20, "{{'2136', 4}}")                                    # Conjured Purified Water: his rank's
        self.assertEqual(self.ev("T.remindOf('conjure-drink').text"), 'Conjure Water (about 8 casts)')   # 2 a cast
        self.conjurer(20, "{{'2136', 6}}")
        self.assertIsNone(self.ev("T.remindOf('conjure-drink')"))

    def test_every_conjured_water_counts_whatever_its_rank(self):
        # FIGHT-07d (11-20: "i have 60 and its still asking me to conjure more")
        self.run_lua("T.s:set('iteminfo', '5350', {name = 'Conjured Water', class = 0, sub = 5, req = 1, stack = 20, sell = 0, spell = 'Drink'})")
        self.conjurer(10, "{{'5350', 20}, {'5350', 20}, {'5350', 6}}")       # first rank's water at level 10
        self.assertIsNone(self.ev("T.remindOf('conjure-drink')"))

    def test_the_casts_come_from_what_his_cast_made(self):
        self.conjurer(20, "{{'2136', 4}}", "T.s:set('conjured', 'A-R', {drink = {at = T.now - 1000, n = 1, yield = 6}})")
        self.assertEqual(self.ev("T.remindOf('conjure-drink').text"), 'Conjure Water (about 3 casts)')    # 16 to go
        self.assertIn('6 a cast', self.ev("T.remindOf('conjure-drink').why"))

    def test_a_cast_under_way_goes_on_to_the_stack_and_a_full_one_ends_it(self):
        self.conjurer(20, "{{'2136', 12}}", "T.s:set('conjured', 'A-R', {drink = {at = T.now - 10, n = 2, yield = 4}})")
        self.assertEqual(self.ev("T.remindOf('conjure-drink').text"), 'Conjure Water (about 2 casts)')    # 12: going on
        self.conjurer(20, "{{'2136', 20}}", "T.s:set('conjured', 'A-R', {drink = {at = T.now - 10, n = 4, yield = 4}})")
        self.assertIsNone(self.ev("T.remindOf('conjure-drink')"))           # a full stack

    def test_he_conjures_even_when_a_vendors_water_is_better(self):
        # FIGHT-07a (11-27: "mage only gets what it can conjur"; was: Ice Cold Milk bought over his Conjured Water)
        self.conjurer(6, "{}")
        self.assertIsNotNone(self.ev("T.remindOf('conjure-drink')"))

    def test_the_rank_he_knows_is_what_he_conjures_and_no_milk_is_bought(self):
        # FIGHT-07e: the rank he knows decides the tier (11-27: nothing bought for it any more, FIGHT-07a)
        ranks = "T.s:set('spells', 'A-R', {known = {['Conjure Water'] = true, ['Conjure Food'] = true}, ranks = {['Conjure Water'] = 1}})"
        self.conjurer(10, "{}", ranks)
        self.assertIsNotNone(self.ev("T.remindOf('conjure-drink')"))
        self.assertFalse(self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'FIGHT-07' then "
                                 "for _, it in ipairs(w.items) do if it == '1179' then return true end end end end return false end)()"))

    def test_old_rank_water_is_destroyed_once_the_new_is_conjured(self):
        # FIGHT-07f (11-20: "when i learn a new water i need you to destory all the old water and have me conjure")
        known = ("T.info(5350, 'Conjured Water', 0, 5, 1, 20, 0); T.info(2288, 'Conjured Fresh Water', 0, 5, 5, 20, 0); "
                 "T.s:set('spells', 'A-R', {known = {['Conjure Water'] = true}, ranks = {['Conjure Water'] = 2}})")
        self.conjurer(10, "{{'5350', 20}, {'5350', 20}}", known)
        self.assertIsNotNone(self.ev("T.remindOf('conjure-drink')"))        # the old does not count: conjure the new
        self.conjurer(10, "{{'5350', 20}, {'2288', 20}}", known)
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].fate"), 'destroy')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|2'].parts[1].fate"), 'keep')

    def test_the_best_conjured_he_holds_is_a_rank_he_knows(self):
        # FIGHT-07g (11-20: "it had me create new water but not destroy the old water in my bags")
        held = "T.info(5350, 'Conjured Water', 0, 5, 1, 20, 0); T.info(2288, 'Conjured Fresh Water', 0, 5, 5, 20, 0)"
        self.conjurer(10, "{{'5350', 19}, {'2288', 20}}", held)              # the book says no rank
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].fate"), 'destroy')

    def test_the_old_waters_destroy_beats_waiting_in_the_bank(self):
        # FIGHT-07h (11-20: "not asking me to destroy water": "Waits in the bank" had outbid it)
        known = ("T.info(5350, 'Conjured Water', 0, 5, 1, 20, 0); "
                 "T.s:set('spells', 'A-R', {known = {['Conjure Water'] = true}, ranks = {['Conjure Water'] = 2}})")
        self.conjurer(10, "{{'5350', 19}}", known)
        self.run_lua("""T.o = {}
            local rule = NS.Rules.byId['FIGHT-07f']
            rule.fate(NS.Rules.context(T.view, 'A-R', 'A-R', rule, {holdingsOf = function() return {} end,
                offer = function(o) T.o[#T.o + 1] = o end}), {id = 'A-R|bags|0|1', char = 'A-R', place = 'bags', item = '5350', count = 19})""")
        self.assertEqual(self.ev('T.o[1].fate'), 'destroy')
        self.assertGreaterEqual(self.ev('T.o[1].value'), 1e8)              # above any bank or sale

    def test_his_own_conjured_food_stays_in_his_bags_when_better_food_is_held(self):
        # FIGHT-07i (11-20: "its putting all my conjured food in the bank and telling me to go to the bank constantly"):
        # Moist Cornbread (level 15) outranks rank 1's muffins; the muffins stay in his bags all the same
        known = ("T.info(5349, 'Conjured Muffin', 0, 5, 1, 20, 0); "
                 "local i = NS.U.copy(T.s:get('iteminfo', '5349')); i.spell = 'Food'; T.s:set('iteminfo', '5349', i); "
                 "T.s:set('spells', 'A-R', {known = {['Conjure Food'] = true}, ranks = {['Conjure Food'] = 1}})")
        self.plan(BREAD + f"""T.me('A', 'MAGE', 20, 5000, {{{{'5349', 20}}, {{'5349', 4}}, {{'4542', 20}}}})
            {known}""")
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].fate"), 'keep')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|2'].parts[1].fate"), 'keep')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].rule"), 'FIGHT-07i')

    def test_a_rogues_drink_is_left_to_the_selling_rules(self):
        self.plan(DRINK + "T.me('A', 'ROGUE', 20, 5000, {{'1205', 10}})")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-07', 'drink')"))
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '10 hold')

    def test_at_equal_level_the_seller_in_this_zone_wins(self):
        self.plan(BREAD + """
            T.vendor(68, 'Farmer Saldean', 'Westfall', {[4542] = 90})
            T.me('A', 'WARRIOR', 20); T.at('A', 'Stormwind City', 'Stormwind City')
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 0/20: vendor 20 4542@66')

    def test_elsewhere_the_cheapest_seller_wins(self):
        self.plan(BREAD + """
            T.vendor(68, 'Farmer Saldean', 'Westfall', {[4542] = 90})
            T.me('A', 'WARRIOR', 20); T.at('A', 'Duskwood')
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '4542 acquire 0/20: vendor 20 4542@68')

    def test_food_not_loaded_decides_nothing(self):
        self.plan("""
            T.s:addRef('guide.petfood', {[4542] = {4, 25}})
            T.vendor(66, 'Thomas Miller', 'Stormwind City', {[4542] = 100})
            T.me('A', 'WARRIOR', 20, 5000, {{'4542', 5}})
        """)
        self.assertIsNone(self.ev("T.wantOf('FIGHT-07', 'food')"))

    def test_the_food_buy_joins_its_vendors_stop(self):
        self.plan(BREAD + """
            T.s:set('vendor', 66, {name = 'Thomas Miller', place = {zone = 'Stormwind City', wx = 50, wy = 0, map = 1453},
                items = {['4542'] = {price = 100, lot = 1}}})
            T.me('A', 'WARRIOR', 20); T.at('A', 'Stormwind City', 'Stormwind City')
        """)
        self.run_lua("""
            T.e = NS.Errands.build(T.p, T.view, {here = {wx = 0, wy = 0, map = 1453}, town = 'Stormwind City',
                dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
                    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end})
        """)
        self.assertEqual(self.ev('T.e.rows[1].title'), 'Buy 20 Moist Cornbread')
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Thomas Miller')
        self.assertIn('0 of 20', self.ev('T.e.rows[1].why'))


class TopOffTests(FightCase):
    # FIGHT-12b (11-18: "i just don't want to run around every time i come in for bandages and wondering about health
    # pots too"; "Trip at half, top off free")
    def setup(self, held):
        self.plan(f"""
            T.info(3530, 'Wool Bandage', 0, 7, 0, 20, 28)
            T.s:addRef('prices', {{['3530'] = {{low7 = 60}}}})
            T.s:set('vendor', 66, {{name = 'Shaina Fuller', place = {{zone = 'Stormwind City', wx = 50, wy = 0, map = 1453}},
                items = {{['3530'] = {{price = 50, lot = 1}}}}}})
            T.s:set('sells', '3530', {{66}})
            T.me('A', 'WARRIOR', 20, 5000, {{{{'3530', {held}}}}}); T.at('A', 'Stormwind City', 'Stormwind City')
            T.s:set('skills', 'A-R', {{['First Aid'] = {{rank = 60, max = 75}}}})
        """)

    def rows(self, x):
        self.run_lua(f"""
            T.e = NS.Errands.build(T.p, T.view, {{here = {{wx = {x}, wy = 0, map = 1453}}, town = 'Stormwind City',
                dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
                    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end}})
            T.titles = {{}}; for _, r in ipairs(T.e.rows) do T.titles[#T.titles + 1] = r.title end""")
        return self.ev("table.concat(T.titles, ' | ')")

    def test_above_half_no_trip_but_standing_at_the_seller_it_tops_off(self):
        # FIGHT-03 (11-27): five bandages; half is 2
        self.setup(4)
        self.assertNotIn('Wool Bandage', self.rows(0))                 # 50 yd off: no trip, and no "Next city"
        self.assertEqual(self.ev('T.e.nextCity'), 0)
        self.assertIn('Buy 1 Wool Bandage', self.rows(45))             # at his feet: topped off
        top = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'FIGHT-03' and w.topOff then return w end end end)()"
        self.assertIn('topped off where you already are', self.ev(top + '.why'))
        self.assertEqual(self.ev(top + '.tier'), 'ahead')                 # never takes gold from anything else

    def test_at_half_it_is_a_trip_back_to_a_stack(self):
        self.setup(2)
        self.assertIn('Buy 3 Wool Bandage', self.rows(0))


class KitTests(FightCase):
    def test_a_warrior_with_first_aid_carries_a_stack_of_the_best_bandage_it_can_use(self):
        # FIGHT-03 (11-27: "they only need 5 bandages per character, not a full stack"; was a stack of 20, 11-18)
        self.plan("""
            T.info(1251, 'Linen Bandage', 0, 7, 0, 20, 10); T.info(3530, 'Wool Bandage', 0, 7, 0, 20, 28)
            T.info(6450, 'Silk Bandage', 0, 7, 0, 20, 100)
            T.s:addRef('prices', {['1251'] = {low7 = 20}, ['3530'] = {low7 = 60}, ['6450'] = {low7 = 150}})
            T.me('A', 'WARRIOR', 20); T.s:set('skills', 'A-R', {['First Aid'] = {rank = 60, max = 75}})
            T.vendor(71, 'Shaina Fuller', 'Stormwind City', {[3530] = 50})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-03')"), '3530 acquire 0/5: vendor 5 3530@71')   # a vendor sells it

    def test_bandages_and_potions_are_never_bought_at_the_house(self):
        # FIGHT-03b (11-27: "the bandage buying was fine until Lenna went to the AH and told her to spend i think over 1
        # gold on 20 bandages. this should never be the case ... stop buying bandages from the AH and potions")
        self.plan("""
            T.info(3530, 'Wool Bandage', 0, 7, 0, 20, 28); T.info(929, 'Healing Potion', 0, 1, 12, 5, 250)
            T.s:addRef('prices', {['3530'] = {low7 = 60}, ['929'] = {low7 = 900}})
            T.me('A', 'WARRIOR', 20); T.s:set('skills', 'A-R', {['First Aid'] = {rank = 60, max = 75}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-03')"), 'none')                       # the house's only: none
        self.assertEqual(self.ev("T.desc('FIGHT-04')"), 'none')
        self.plan("""
            T.info(3530, 'Wool Bandage', 0, 7, 0, 20, 28); T.info(929, 'Healing Potion', 0, 1, 12, 5, 250)
            T.s:addRef('prices', {['3530'] = {low7 = 60}, ['929'] = {low7 = 900}})
            T.me('A', 'WARRIOR', 20, 5000, {{'3530', 3}, {'929', 2}})
            T.s:set('skills', 'A-R', {['First Aid'] = {rank = 60, max = 75}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-03')"), '3530 met 3/3')                # held: kept, nothing bought
        self.assertEqual(self.ev("T.desc('FIGHT-04')"), '929 met 2/2')
        self.assertIn('never bought at the house', self.ev("T.wantOf('FIGHT-03').why"))

    def test_first_aid_crafting_this_visit_counts_for_the_bandage(self):
        # FIGHT-03a (11-17, Bumblewit, First Aid 44 to 75 in one Stormwind visit: Heavy Linen sold, Wool bought, Heavy Wool
        # bought 7 minutes later): by the First Aid it needs to be used, at the skill this visit's crafting reaches
        setup = """
            T.info(2581, 'Heavy Linen Bandage', 0, 7, 0, 20, 20); T.info(3530, 'Wool Bandage', 0, 7, 0, 20, 28)
            T.info(3531, 'Heavy Wool Bandage', 0, 7, 0, 20, 55)
            T.s:addRef('prices', {['2581'] = {low7 = 20}, ['3530'] = {low7 = 30}, ['3531'] = {low7 = 55}})
            T.me('A', 'ROGUE', 23); T.s:set('skills', 'A-R', {['First Aid'] = {rank = 44, max = 75}})
            T.vendor(71, 'Shaina Fuller', 'Stormwind City', {[2581] = 20, [3530] = 30, [3531] = 55})   -- FIGHT-03b
            T.at('A', 'Stormwind City', 'Stormwind City')
            T.oldPlan = T.oldPlan or NS.Prof.plan
            NS.Prof.plan = function() return {crafts = T.crafts} end
        """
        self.plan("T.crafts = {}" + setup)
        self.assertEqual(self.ev("T.desc('FIGHT-03')"), '2581 acquire 0/5: vendor 5 2581@71')   # Heavy Linen: 20 of 44
        self.plan("T.crafts = {{prof = 'First Aid', purpose = 'skill', learned = true, k = 24, n = 24, skillTo = 75}}" + setup)
        self.assertEqual(self.ev("T.desc('FIGHT-03')"), '3531 acquire 0/5: vendor 5 3531@71')   # Heavy Wool: 75, this visit
        self.run_lua("NS.Prof.plan = T.oldPlan")

    def test_a_stack_of_each_reagent_a_known_spell_asks(self):
        # FIGHT-36a (11-27: "he now needs reagents to teleport so why do we already not have this ..."; "3 yes to topping off
        # but only buy the reagants for the spells we know, when we learn them")
        setup = """
            NS.ItemData = NS.ItemData or {rows = '17031;1;20;0;5;0;0;250;0;Rune of Teleportation' .. string.char(10)}
            T.info(17031, 'Rune of Teleportation', 0, 5, 0, 20, 10)
            T.me('A', 'MAGE', 20, 5000, %s)
            T.s:set('spells', 'A-R', {known = {['Teleport: Ironforge'] = true},
                reagents = {['Teleport: Ironforge'] = {'Rune of Teleportation'}}})
            %s"""
        vendor = "T.vendor(73, 'Thistleheart', 'Ironforge', {[17031] = 10})"
        self.plan(setup % ('{}', ''))                                               # no vendor known: nothing bought
        self.assertEqual(self.ev("T.desc('FIGHT-36a')"), 'none')
        self.plan(setup % ('{}', vendor))
        self.assertEqual(self.ev("T.desc('FIGHT-36a')"), '17031 acquire 0/20: vendor 20 17031@73')
        self.assertIn('A reagent for Teleport: Ironforge', self.ev("T.wantOf('FIGHT-36a').why"))
        self.plan(setup % ("{{'17031', 15}}", vendor))                              # above half: kept, a top-off only
        self.assertEqual(self.ev("T.desc('FIGHT-36a')"), '17031 met 15/15')
        self.plan(setup.replace("reagents = {['Teleport: Ironforge'] = {'Rune of Teleportation'}}", "reagents = nil")
                  % ('{}', vendor))                                                 # a spell not known: nothing
        self.assertEqual(self.ev("T.desc('FIGHT-36a')"), 'none')

    def test_spell_reagents_wait_for_the_gold_his_spells_need(self):
        # MONEY-02g (11-27: "we might not have the 2g to get a full stack right now"; "2. yes"): after training
        setup = """
            NS.ItemData = NS.ItemData or {rows = '17031;1;20;0;5;0;0;250;0;Rune of Teleportation' .. string.char(10)}
            T.info(17031, 'Rune of Teleportation', 0, 5, 0, 20, 10)
            T.me('A', 'MAGE', 20, 5000, {})
            T.s:set('spells', 'A-R', {known = {['Teleport: Ironforge'] = true},
                reagents = {['Teleport: Ironforge'] = {'Rune of Teleportation'}}})
            T.vendor(73, 'Thistleheart', 'Ironforge', {[17031] = 10})
            NS.Rules.byId['T-SPELLS'] = nil
            for i, r in ipairs(NS.Rules.list) do if r.id == 'T-SPELLS' then table.remove(NS.Rules.list, i); break end end
            NS.Rules.add{id = 'T-SPELLS', title = 'spells', wants = function(ctx)
                ctx:remind{id = 'train-class', kind = 'train', tier = 'training', cost = %d, text = 'Train level 20 spells'} end}"""
        self.plan(setup % 0)
        self.assertEqual(self.ev("T.wantOf('FIGHT-36a').tier"), 'reagents')
        self.assertEqual(self.ev("T.desc('FIGHT-36a')"), '17031 acquire 0/20: vendor 20 17031@73')
        self.plan(setup % 4990)                                                     # his spells take the purse
        self.assertNotEqual(self.ev("T.desc('FIGHT-36a')"), '17031 acquire 0/20: vendor 20 17031@73')
        self.run_lua("NS.Rules.byId['T-SPELLS'] = nil; for i, r in ipairs(NS.Rules.list) do if r.id == 'T-SPELLS' then "
                     "table.remove(NS.Rules.list, i); break end end")

    def test_no_bandages_for_a_class_that_heals(self):
        self.plan("""
            T.info(1251, 'Linen Bandage', 0, 7, 0, 20, 10); T.s:addRef('prices', {['1251'] = {low7 = 20}})
            T.me('A', 'PRIEST', 20); T.s:set('skills', 'A-R', {['First Aid'] = {rank = 60, max = 75}})
        """)
        self.assertIsNone(self.ev("T.wantOf('FIGHT-03')"))

    def test_everyone_carries_5_of_the_best_healing_potion(self):
        self.plan("""
            T.info(118, 'Minor Healing Potion', 0, 1, 1, 5, 5); T.info(929, 'Healing Potion', 0, 1, 12, 5, 250)
            T.info(1710, 'Greater Healing Potion', 0, 1, 21, 5, 500)
            T.s:addRef('prices', {['929'] = {low7 = 900}, ['1710'] = {low7 = 2500}})
            T.me('A', 'PRIEST', 20, 5000, {{'118', 3}, {'929', 2}})
            T.vendor(72, 'Brother Kristoff', 'Stormwind City', {[929] = 300})              -- FIGHT-03b: a vendor's
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-04')"), '929 acquire 2/5: vendor 3 929@72')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '2 keep')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 hold')         # outgrown: trickles down or sold

    def test_more_than_5_of_the_best_potion_waits_in_the_bank(self):
        self.plan("""
            T.info(929, 'Healing Potion', 0, 1, 12, 5, 250); T.s:addRef('prices', {['929'] = {low7 = 900}})
            T.me('A', 'PRIEST', 20, 5000, {{'929', 5}, {'929', 3}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-04')"), '929 met 5/5')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '3 keep bank')

    def test_one_stack_of_buff_food_at_the_level_cap(self):
        self.plan("""
            T.info(2680, 'Spiced Wolf Meat', 0, 5, 1, 20, 6); T.info(724, 'Goretusk Liver Pie', 0, 5, 5, 20, 25)
            T.s:addRef('prices', {['724'] = {low7 = 80}})
            T.me('A', 'WARLOCK', 60, 5000, {{'2680', 5}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-05')"), '724 short 0/20')
        self.assertIn('for its buff', self.ev("T.wantOf('FIGHT-05').why"))

    def test_a_leveling_character_carries_experience_food(self):
        # FIGHT-05a (11-17): "change all leveling characters to use the experience buff food instead": food the game
        # marks Nutritious, a vendor's fish among it; a Well Fed food it does not mark is not experience food
        self.plan("""
            T.nut = function(id, name, req, sell)
                T.s:set('iteminfo', tostring(id), {name = name, class = 0, sub = 5, req = req, stack = 20, sell = sell, spell = 'Nutritious Food'})
            end
            T.info(724, 'Goretusk Liver Pie', 0, 5, 5, 20, 25)
            T.nut(2680, 'Spiced Wolf Meat', 1, 6); T.nut(4593, 'Bristle Whisker Catfish', 15, 4)
            T.s:addRef('guide.petfood', {[4593] = {2, 25}})
            T.vendor(70, 'Harold Riggs', 'Stormwind City', {[4593] = 80})
            T.s:addRef('prices', {['724'] = {low7 = 80}})
            T.me('A', 'WARRIOR', 20, 5000, {{'2680', 5}})
        """)
        # no spec: the highest level; FIGHT-05f: the 5 Spiced Wolf Meat (under half) are another kind, not counted
        self.assertEqual(self.ev("T.desc('FIGHT-05')"), '4593 acquire 0/20: vendor 20 4593@70')
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05').items[2]"))
        self.assertIn('Experience food', self.ev("T.wantOf('FIGHT-05').why"))
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), 'none')        # the fish is no everyday food now


XP = """
T.nut = function(id, name, req, drink)
    T.s:set('iteminfo', tostring(id), {name = name, class = 0, sub = 5, req = req, stack = 20, sell = 1,
        spell = drink and 'Nutritious Drink' or 'Nutritious Food'})
    T.s:addRef('prices', T.feed); T.feed[tostring(id)] = {low7 = 100}
end
T.feed = {}
T.nut(2680, 'Spiced Wolf Meat', 1); T.nut(724, 'Goretusk Liver Pie', 5); T.nut(1017, 'Seasoned Wolf Kabob', 15)
T.nut(3726, 'Big Bear Steak', 15); T.nut(5525, 'Boiled Clams', 15); T.nut(2683, 'Crab Cake', 5)
T.nut(249865, 'Peace Tea', 5, true); T.nut(4592, 'Longjaw Mud Snapper', 5)
T.spec = function(char, spec) T.s:set('settings', char, {spec = spec}) end
"""


class XpFoodTests(FightCase):
    # FIGHT-05a/b (11-17): "theres nine different sections of food that give experience" (Wowhead's list,
    # Data/XpFood.lua); "how are we correctly applying it to different classes?"
    def setUp(self):
        super().setUp()
        for rel in ('Data/XpFood.lua', 'Rules/Gear.lua'):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(XP)

    def test_a_rogue_eats_for_agility_a_retribution_paladin_for_strength(self):
        self.plan("T.me('A', 'ROGUE', 20, 5000, {}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '1017')     # Seasoned Wolf Kabob, +5 Agility
        self.plan("T.me('A', 'PALADIN', 20, 5000, {}); T.spec('A-R', 'Retribution')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '3726')     # Big Bear Steak, +3 Strength
        self.plan("T.me('A', 'PRIEST', 20, 5000, {}); T.spec('A-R', 'Holy')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '249865')   # Peace Tea, +2 Healing Power: a drink
        self.plan("T.me('A', 'WARLOCK', 20, 5000, {}); T.spec('A-R', 'Affliction')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '2683')     # no Spell Damage food: Crab Cake, Intellect
        # FIGHT-05g (11-27: "i meant food for health not food for experience"): a mage's experience food as anyone's
        self.plan("T.me('A', 'MAGE', 20, 5000, {}); T.spec('A-R', 'Frost')")
        self.assertIsNotNone(self.ev("T.wantOf('FIGHT-05')"))

    def test_a_second_stat_when_the_first_has_none_to_eat(self):
        # a level 8 rogue: no Agility food it can eat but the +1 Spiced Wolf Meat; Attack Power comes after Agility
        self.plan("T.me('A', 'ROGUE', 8, 5000, {}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '2680')
        self.run_lua("T.s:set('iteminfo', '2680', nil)")
        self.plan("T.me('A', 'ROGUE', 8, 5000, {}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '4592')     # Longjaw Mud Snapper, +10 Attack Power

    def test_what_it_holds_of_another_stat_counts_and_is_never_sold(self):
        # the same experience from any of it: 12 Crab Cake count toward the rogue's stack; 8 Kabob to get
        # (the house's source rules are not loaded here: short)
        self.plan("T.me('A', 'ROGUE', 20, 5000, {{'2683', 12}}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.desc('FIGHT-05')"), '2683 met 12/12')          # FIGHT-05f: the one held, over half
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '12 keep')

    def test_one_kind_of_experience_food_the_one_held_most(self):
        # FIGHT-05f (11-24: "only 1 stack, same food at a time in the bags. that's it.")
        self.plan("T.me('A', 'ROGUE', 20, 5000, {{'2683', 12}, {'724', 5}}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '2683')
        self.assertEqual(self.ev("#T.wantOf('FIGHT-05').items"), 1)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '5 hold')               # the other leaves the bags
        self.plan("T.me('A', 'ROGUE', 20, 5000, {{'2683', 6}}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.wantOf('FIGHT-05').items[1]"), '1017')           # at half: the best for his spec

    def test_food_is_bought_again_only_at_half_then_to_full(self):
        # FIGHT-12a (11-17: one Redridge Goulash bought at 19 of 20: "top up only once you're down to 10" - "yes")
        self.plan("T.me('A', 'ROGUE', 20, 5000, {{'2683', 19}}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.desc('FIGHT-05')"), '2683 met 19/19')            # FIGHT-05f: the one he holds
        self.plan("T.me('A', 'ROGUE', 20, 5000, {{'2683', 10}}); T.spec('A-R', 'Combat')")
        self.assertEqual(self.ev("T.desc('FIGHT-05')"), '1017 short 0/20')         # down to half: the best, a full stack

    COOK = """
        T.nut(2681, 'Roasted Boar Meat', 1); T.nut(3220, 'Blood Sausage', 5)
        T.info(769, 'Chunk of Boar Meat', 7, 8, 0, 20, 3); T.info(3172, 'Boar Intestines', 7, 8, 0, 20, 18)
        T.info(3173, 'Bear Meat', 7, 8, 0, 20, 10)
        T.s:set('recipes', 'A-R', {Cooking = {
            [2795] = {item = '2681', name = 'Roasted Boar Meat', learned = true, reagents = {{item = '769', count = 1}}},
            [3371] = {item = '3220', name = 'Blood Sausage', learned = true,
                reagents = {{item = '3173', count = 1}, {item = '3172', count = 1}}}}})
        if not NS.Rules.byId['T-JUNK'] then
            NS.Rules.add{id = 'T-JUNK', title = 'a vendor buys it', fate = function(ctx, st) ctx:offer{fate = 'vendor', value = 1} end}
        end
    """

    def test_what_it_cooks_experience_food_from_is_never_sold(self):
        # FIGHT-05c (11-17, Lakeshire: the Chunk of Boar Meat on the junk list)
        self.plan(self.COOK + "T.me('A', 'PALADIN', 20, 5000, {{'769', 1}, {'3172', 1}}); T.spec('A-R', 'Retribution')")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')            # the boar meat: it cooks it alone
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '1 vendor')          # intestines without the bear meat: sold
        self.assertIn('Roasted Boar Meat', self.ev("T.wantOf('FIGHT-05c').why"))

    def test_with_a_cook_chosen_only_the_cook_keeps_what_it_cooks_from(self):
        # FIGHT-05e (11-23, Ashgrove keeping 20 Chunks of Boar Meat: "no, no other cook is designated for this. if that is
        # what he needs then tidwell has to make it, or we buy it from the AH")
        self.plan(self.COOK + "T.s:set('settings', 'account', {cook = 'B-R'}); "
                  "T.me('A', 'PALADIN', 20, 5000, {{'769', 1}}); T.spec('A-R', 'Retribution')")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05c')"))
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')
        self.plan(self.COOK + "T.s:set('settings', 'account', {cook = 'A-R'}); "
                  "T.me('A', 'PALADIN', 20, 5000, {{'769', 1}}); T.spec('A-R', 'Retribution')")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')            # the cook: as before

    def test_a_quests_meat_or_a_character_at_the_cap_keeps_none(self):
        self.plan(self.COOK + """T.me('A', 'PALADIN', 20, 5000, {{'769', 1}})
            T.s:set('quests', 'A-R', {quests = {{title = 'Boar Hunt', items = {{name = 'Chunk of Boar Meat', need = 1}}}}})""")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05c')"))
        self.run_lua("T.s:set('quests', 'A-R', nil)")
        self.plan(self.COOK + "T.me('A', 'PALADIN', 60, 5000, {{'769', 1}})")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05c')"))

    SPICE = """
        T.nut(724, 'Goretusk Liver Pie', 13)
        T.info(723, 'Goretusk Liver', 7, 8, 0, 10, 8); T.info(2678, 'Mild Spices', 7, 8, 0, 20, 1)
        T.s:set('recipes', 'A-R', {Cooking = {
            [2542] = {item = '724', name = 'Goretusk Liver Pie', learned = true,
                reagents = {{item = '723', count = 1}, {item = '2678', count = 1}}}}})
    """

    def test_no_mild_spices_are_carried_or_kept(self):
        # FIGHT-05d (11-25: "just drop the mild spices from needing them at all in our  bags and topped off")
        self.plan(self.SPICE + "T.me('A', 'PALADIN', 20, 5000, {}); T.spec('A-R', 'Retribution')")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05d')"))                       # nothing bought to carry
        self.plan(self.SPICE + "T.me('A', 'PALADIN', 20, 5000, {{'2678', 12}, {'723', 3}}); T.spec('A-R', 'Retribution')")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05d')"))
        self.assertIsNone(self.ev("T.wantOf('FIGHT-05c')"))                       # the pie takes spices: nothing kept for it
        self.assertNotIn('keep', str(self.ev("T.parts('A-R|bags|0|1')")))

    def test_at_the_cap_it_is_buff_food_again(self):
        self.plan("T.me('A', 'ROGUE', 60, 5000, {}); T.spec('A-R', 'Combat')")
        self.assertIn('for its buff', self.ev("T.wantOf('FIGHT-05').why"))


class AmmoTests(FightCase):
    BOW = "T.s:set('equipped', 'A-R', {[18] = {item = '2504'}, [0] = {item = '2515', count = 150}})"

    def test_a_hunter_tops_up_to_400_of_the_best_arrows_a_vendor_sells(self):
        self.plan(AMMO + "T.me('A', 'HUNTER', 20, 5000, {{'2515', 150}}); " + self.BOW)
        self.assertEqual(self.ev("T.desc('FIGHT-16')"), '2515 acquire 150/400: vendor 250 2515@80')

    def test_a_full_quiver_is_its_slots_times_a_stack(self):
        self.plan(AMMO + """
            T.me('A', 'HUNTER', 20)
            T.s:set('bags', 'A-R', {[0] = {size = 16, family = 0, items = {}},
                [1] = {size = 6, family = 1, items = {[1] = {item = '2515', count = 200}}}})
        """ + self.BOW)
        self.assertEqual(self.ev("T.wantOf('FIGHT-16').count - T.wantOf('FIGHT-16').have"), 1000)

    def test_a_pouch_is_filled_only_in_whole_lots_of_the_seller(self):
        # FIGHT-17b (11-21, his partner's pouch of 8 at 1236 of 1600: the vendor sells shot in lots of 200, a buy of 164
        # brought 200 and 36 went into an ordinary bag slot)
        def pouch(held):
            stacks = {}
            n, slot = held, 1
            while n > 0:
                stacks[slot] = min(200, n); n -= stacks[slot]; slot += 1
            items = ', '.join(f"[{s}] = {{item = '2515', count = {c}}}" for s, c in stacks.items())
            return f"""
                T.me('A', 'HUNTER', 20)
                local v = NS.U.copy(T.s:get('vendor', 80)); v.items['2515'] = {{price = 1, lot = 200}}; T.s:set('vendor', 80, v)
                T.s:set('bags', 'A-R', {{[0] = {{size = 16, family = 0, items = {{}}}},
                    [1] = {{size = 8, family = 1, items = {{{items}}}}}}})
                T.s:set('equipped', 'A-R', {{[18] = {{item = '2504'}}, [0] = {{item = '2515', count = {held}}}}})"""
        self.plan(AMMO + pouch(1236))
        self.assertEqual(self.ev("T.desc('FIGHT-16')"), '2515 acquire 1236/1436: vendor 200 2515@80')   # one lot fits
        self.assertIn('1236 of 1600', self.ev("T.wantOf('FIGHT-16').why"))
        self.plan(AMMO + pouch(1436))
        self.assertEqual(self.ev("T.wantOf('FIGHT-16').status"), 'met')                    # 164 of room: no whole lot
        self.plan(AMMO + pouch(1400))
        self.assertEqual(self.ev("T.desc('FIGHT-16')"), '2515 acquire 1400/1600: vendor 200 2515@80')

    def test_a_buy_fills_only_the_room_the_quiver_has_now(self):
        # FIGHT-17c (11-24: "Had me buy WAY too many arrows, i only had 1 slot letf in my quiever")
        self.plan(AMMO + """
            T.info(2512, 'Rough Arrow', 6, 2, 1, 200, 1)
            T.me('A', 'HUNTER', 20)
            T.s:set('bags', 'A-R', {[0] = {size = 16, family = 0, items = {}},
                [1] = {size = 6, family = 1, items = {[1] = {item = '2515', count = 200}, [2] = {item = '2515', count = 150},
                    [3] = {item = '2512', count = 200}, [4] = {item = '2512', count = 200}, [5] = {item = '2512', count = 200}}}})
            T.s:set('equipped', 'A-R', {[18] = {item = '2504'}, [0] = {item = '2515', count = 350}})
        """)
        w = "T.wantOf('FIGHT-16')"
        self.assertEqual(self.ev(f"{w}.count - {w}.have"), 250)          # one free slot and 50 short: not 850
        self.assertIn('350 of 1200', self.ev(f"{w}.why"))

    def test_a_gun_fires_shot_and_a_non_hunter_carries_one_stack(self):
        # FIGHT-17a (11-19: "for classes that don't have a quiver or ammo pouch only 1 extra stack of ammo is needed")
        self.plan(AMMO + "T.me('A', 'WARRIOR', 20); T.s:set('equipped', 'A-R', {[18] = {item = '2508'}})")
        self.assertEqual(self.ev("T.desc('FIGHT-16')"), '2516 acquire 0/200: vendor 200 2516@80')

    def test_a_rogue_with_900_shots_keeps_one_stack_the_rest_is_free(self):
        # FIGHT-17a (11-19, Bumblewit with 916 Heavy Shot in five bag slots)
        self.plan(AMMO + "T.me('A', 'ROGUE', 20, 5000, {{'2516', 200}, {'2516', 200}, {'2516', 200}, {'2516', 200}, {'2516', 116}}); "
                  "T.s:set('equipped', 'A-R', {[18] = {item = '2508'}})")
        self.assertEqual(self.ev("T.wantOf('FIGHT-16').count"), 200)
        self.assertEqual(self.ev("T.wantOf('FIGHT-16').status"), 'met')

    def test_no_ranged_weapon_no_ammo(self):
        self.plan(AMMO + "T.me('A', 'HUNTER', 20, 5000, {{'2515', 150}})")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-16')"))

    def test_the_ammo_in_use_is_kept_and_the_banks_comes_out(self):
        self.plan(AMMO + """
            T.me('A', 'HUNTER', 20, 5000, {{'2512', 100}}, {{'2512', 50}})
            T.s:set('equipped', 'A-R', {[18] = {item = '2504'}, [0] = {item = '2512', count = 100}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '100 keep')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '50 keep take')
        self.assertEqual(self.ev("T.desc('FIGHT-16', 'ammo')"), '2515 acquire 0/400: vendor 400 2515@80')

    def test_the_ammo_in_the_slot_is_kept_while_the_weapon_is_not_loaded(self):
        self.plan(AMMO + """
            T.me('A', 'HUNTER', 20, 5000, {{'2515', 120}})
            T.s:set('equipped', 'A-R', {[18] = {item = '99999'}, [0] = {item = '2515', count = 120}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '120 keep')
        self.assertIsNone(self.ev("T.wantOf('FIGHT-16', 'ammo')"))          # nothing bought on a doubt

    def test_better_ammo_in_the_bags_goes_in_the_slot(self):
        self.plan(AMMO + """
            T.me('A', 'HUNTER', 20, 5000, {{'2512', 100}, {'2515', 200}})
            T.s:set('equipped', 'A-R', {[18] = {item = '2504'}, [0] = {item = '2512', count = 100}})
        """)
        r = 'T.reminder("FIGHT-20")'
        self.assertEqual(self.ev(f'{r}.text'), 'Put Sharp Arrow in your ammo slot')
        self.assertEqual(self.ev(f'{r}.kind'), 'ammo-slot')
        self.assertEqual(self.ev(f'{r}.stack'), 'A-R|bags|0|2')

    def test_weaker_ammo_than_the_slots_is_vendored(self):
        self.plan(AMMO + """
            T.info(2512, 'Rough Arrow', 6, 2, 1, 200, 1)
            T.me('A', 'HUNTER', 20, 5000, {{'2515', 200}, {'2512', 80}}); T.s:set('equipped', 'A-R',
                {[18] = {item = '2504'}, [0] = {item = '2515', count = 200}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '80 vendor')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|2'].parts[1].value"), 80)

    def test_weaker_ammo_goes_to_the_vendor_whatever_the_house_offers(self):
        # FIGHT-21a (11-24: her Sharp Arrows banked "for the house" while they filled her quiver)
        self.plan(AMMO + """
            T.info(2512, 'Rough Arrow', 6, 2, 1, 200, 1)
            NS.Rules.add{id = 'T-HOUSE', title = 'the house', fate = function(ctx, st)
                if st.item == '2512' then ctx:offer{fate = 'bank', value = 9500, why = 'Waits in the bank for the house'} end end}
            T.me('A', 'HUNTER', 20, 5000, {{'2515', 200}, {'2512', 80}}); T.s:set('equipped', 'A-R',
                {[18] = {item = '2504'}, [0] = {item = '2515', count = 200}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '80 vendor')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|2'].parts[1].value"), 80)        # its true worth

    def test_weaker_ammo_no_vendor_buys_is_destroyed_in_town(self):
        self.plan(AMMO + """
            T.me('A', 'HUNTER', 20, 5000, {{'2515', 200}, {'2512', 80}}); T.s:set('equipped', 'A-R',
                {[18] = {item = '2504'}, [0] = {item = '2515', count = 200}})
            T.at('A', 'Stormwind City', 'Stormwind City')
        """)
        self.assertEqual(self.ev("T.reminder('FIGHT-21').kind"), 'destroy')
        self.assertEqual(self.ev("T.reminder('FIGHT-21').stack"), 'A-R|bags|0|2')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '80 hold')

    def test_down_to_one_stack_out_of_town_the_urgent_row_leads(self):
        self.plan(AMMO + "T.me('A', 'HUNTER', 20, 5000, {{'2515', 150}}); T.at('A', 'Elwynn Forest'); " + self.BOW)
        r = "T.p.reminders[1]"
        self.assertEqual(self.ev(f'{r}.rule'), 'FIGHT-18a')
        self.assertEqual(self.ev(f'{r}.text'), 'Ammo: 1 stack left')
        self.assertTrue(self.ev(f'{r}.urgent'))
        self.assertEqual(self.ev(f'{r}.where'), 'field')
        self.assertEqual(self.ev(f'{r}.place.npc'), 80)
        self.run_lua("T.e = NS.Errands.build(T.p, T.view, {here = {wx = 0, wy = 0}, dist = function() return nil end})")
        self.assertEqual(self.ev('T.e.rows[1].title'), 'Ammo: 1 stack left')

    def test_no_urgent_row_in_town_or_with_more_than_a_stack(self):
        self.plan(AMMO + "T.me('A', 'HUNTER', 20, 5000, {{'2515', 150}}); T.at('A', 'Stormwind City', 'Stormwind City'); " + self.BOW)
        self.assertIsNone(self.ev("T.reminder('FIGHT-18a')"))
        self.run_lua("T.fresh(); " + f'assert(loadfile("{FIGHT}"))("ArthasForever2", NS)')
        self.run_lua(HELP)
        self.plan(AMMO + "T.me('A', 'HUNTER', 20, 5000, {{'2515', 200}, {'2515', 10}}); T.at('A', 'Elwynn Forest'); " + self.BOW)
        self.assertIsNone(self.ev("T.reminder('FIGHT-18a')"))


class RogueTests(FightCase):
    def rogue(self, level=22, bags='{}', bank='nil', extra=''):
        self.plan(ROGUE + f"""
            T.me('A', 'ROGUE', {level}, 5000, {bags}, {bank})
            T.s:set('skills', 'A-R', {{Poisons = {{rank = 10, max = 110}}}})
            {extra}
        """)

    def test_a_level_22_rogue_makes_a_stack_of_each_poison_for_the_bags_and_the_bank(self):
        self.rogue()
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bags', '6947')"), '6947 acquire 0/20: craft 20 6947')
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bank', '6947')"), '6947 acquire 0/20: craft 20 6947')
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bags', '3775')"), '3775 acquire 0/20: craft 20 3775')
        self.assertEqual(self.ev("T.wantOf('FIGHT-23', 'bags', '6947').sources[1].cost"), 0)
        # FIGHT-27: the reagents from the rogue supplier, into the bags
        self.assertEqual(self.ev("T.desc('FIGHT-27', nil, '2928')"), '2928 acquire 0/40: vendor 40 2928@90')
        self.assertEqual(self.ev("T.desc('FIGHT-27', nil, '2930')"), '2930 acquire 0/40: vendor 40 2930@90')
        self.assertEqual(self.ev("T.desc('FIGHT-27', nil, '3371')"), '3371 acquire 0/80: vendor 80 3371@90')
        self.assertEqual(self.ev("T.wantOf('FIGHT-27', nil, '3371').where"), 'bags')

    def test_the_bags_refill_from_the_bank_and_nothing_is_made_until_the_banks_is_used_up(self):
        self.rogue(bags="{{'6947', 5}}", bank="{{'6947', 25}}")
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bags', '6947')"), '6947 move 20/20')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '15 keep take; 10 keep')
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bank', '6947')"), '6947 missing 10/20')
        self.assertIsNone(self.ev("T.wantOf('FIGHT-27', nil, '2928')"))     # no Instant made, so no Dust

    def test_extras_go_in_the_bank(self):
        self.rogue(bags="{{'6947', 50}}")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 keep; 20 keep bank; 10 keep bank')

    def test_a_poison_rank_not_in_the_poisons_window_is_not_made(self):
        self.rogue(extra="T.s:set('recipes', 'A-R', {Poisons = {[8681] = {item = 6947, learned = true}}})")
        self.assertNotEqual(self.ev("T.desc('FIGHT-23', 'bags', '6947')"), 'none')
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bags', '3775')"), 'none')

    def test_the_best_rank_learned_is_made_and_a_lower_rank_is_still_never_sold(self):
        self.rogue(level=30, bags="{{'6947', 7}}", extra="""
            T.s:set('recipes', 'A-R', {Poisons = {[8681] = {item = 6947, learned = true}, [8687] = {item = 6949, learned = true}}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-23', 'bags', '6949')"), '6949 acquire 0/20: craft 20 6949')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '7 keep')
        self.assertIn('never sold', self.ev("T.p.wants[T.p.stacks['A-R|bags|0|1'].parts[1].want].why"))

    def test_poisons_are_never_mailed(self):
        self.rogue()
        self.assertEqual(self.ev("NS.Rules.byId['FIGHT-26'].mailable({}, {}, {item = '6947'}, 5)"), 0)
        self.assertEqual(self.ev("NS.Rules.byId['FIGHT-26'].mailable({}, {}, {item = '2589'}, 5)"), 5)

    def test_a_non_rogue_never_sells_a_poison_either(self):
        self.plan(ROGUE + "T.me('A', 'WARRIOR', 30, 5000, {{'6947', 3}, {'5140', 2}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 keep')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '2 keep')

    def test_flash_powder_once_vanish_is_known(self):
        self.rogue(extra="T.s:set('spells', 'A-R', {known = {Vanish = true}})")
        self.assertEqual(self.ev("T.desc('FIGHT-25', 'bags')"), '5140 acquire 0/20: vendor 20 5140@90')
        self.assertEqual(self.ev("T.desc('FIGHT-25', 'bank')"), '5140 acquire 0/20: vendor 20 5140@90')

    def test_thieves_tools_once_it_can_pick_locks(self):
        self.rogue(bank="{{'5060', 1}}", extra="T.s:set('spells', 'A-R', {known = {['Pick Lock'] = true}})")
        self.assertEqual(self.ev("T.desc('FIGHT-22')"), '5060 move 1/1')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_a_reagent_no_vendor_is_known_to_sell_names_a_likely_supplier(self):
        self.plan(ROGUE + """
            T.s:set('sells', '2930', {}); T.s:set('vendor', 90, {name = 'Jasper Fel', place = {zone = 'Stormwind City'},
                items = {['2928'] = {price = 20}, ['3371'] = {price = 4}, ['5140'] = {price = 25}}})
            T.me('A', 'ROGUE', 22); T.s:set('skills', 'A-R', {Poisons = {rank = 10, max = 110}})
        """)
        r = "T.reminder('FIGHT-27')"
        self.assertEqual(self.ev(f'{r}.text'), 'Buy Essence of Pain (likely)')
        self.assertEqual(self.ev(f'{r}.place.npc'), 90)

    def test_no_poisons_before_the_skill(self):
        self.plan(ROGUE + "T.me('A', 'ROGUE', 22); T.s:set('skills', 'A-R', {})")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-23')"))


class PetTests(FightCase):
    PET = """
        T.info(117, 'Tough Jerky', 0, 5, 1, 20, 1); T.info(2287, 'Haunch of Meat', 0, 5, 5, 20, 4)
        T.info(3770, 'Mutton Chop', 0, 5, 15, 20, 10); T.info(4540, 'Tough Hunk of Bread', 0, 5, 1, 20, 1)
        T.s:addRef('guide.petfood', {[117] = {1, 5}, [2287] = {1, 15}, [3770] = {1, 25}, [4540] = {4, 5}})
        T.vendor(70, 'Kendor Kabonka', 'Stormwind City', {[117] = 25, [2287] = 100, [3770] = 200, [4540] = 25})
    """

    def test_the_hunter_buys_one_stack_she_and_her_pet_both_eat(self):
        # FIGHT-31 (11-24: "if a hunter and pet can eat and share the same food, only keep 1 stack in the bags")
        self.plan(self.PET + """
            T.me('A', 'HUNTER', 20, 10000, {{'117', 10}})
            T.s:set('pet', 'A-R', {name = 'Wolf', level = 20, diet = {'Meat'}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '3770 acquire 0/20: vendor 20 3770@70')
        self.assertIsNone(self.ev("T.wantOf('FIGHT-31')"))
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '10 hold')    # FIGHT-32: too low for the pet

    def test_a_pet_that_cannot_eat_her_food_gets_its_own_stack(self):
        self.plan(self.PET + """
            T.info(787, 'Slitherskin Mackerel', 0, 5, 5, 20, 1)
            T.s:addRef('guide.petfood', {[117] = {1, 5}, [2287] = {1, 15}, [3770] = {1, 25}, [4540] = {4, 5}, [787] = {2, 20}})
            T.vendor(72, 'Harold Riggs', 'Stormwind City', {[787] = 20})
            T.me('A', 'HUNTER', 20, 10000, {})
            T.s:set('pet', 'A-R', {name = 'Turtle', level = 20, diet = {'Fish'}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-31')"), '787 acquire 0/20: vendor 20 787@72')
        self.assertIn('it eats fish', self.ev("T.wantOf('FIGHT-31').why"))

    def test_food_the_hunter_and_her_pet_both_eat_is_one_stack(self):
        # FIGHT-31 (11-24: "if a hunter and pet can eat and share the same food, only keep 1 stack in the bags")
        self.plan(self.PET + """
            T.me('A', 'HUNTER', 20, 5000, {{'3770', 20}})
            T.s:set('pet', 'A-R', {name = 'Wolf', level = 20, diet = {'Meat'}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '3770 met 20/20')
        self.assertIn('your pet eats it too', self.ev("T.wantOf('FIGHT-07', 'food').why"))
        self.assertIsNone(self.ev("T.wantOf('FIGHT-31')"))

    def test_of_two_foods_as_good_the_hunter_buys_the_one_her_pet_eats(self):
        self.plan(self.PET + """
            T.info(4542, 'Moist Cornbread', 0, 5, 15, 20, 10)
            T.s:addRef('guide.petfood', {[117] = {1, 5}, [2287] = {1, 15}, [3770] = {1, 25}, [4540] = {4, 5}, [4542] = {4, 25}})
            T.vendor(71, 'Thomas Miller', 'Stormwind City', {[4542] = 150})
            T.me('A', 'HUNTER', 20, 5000, {{'4542', 12}, {'3770', 12}})
            T.s:set('pet', 'A-R', {name = 'Wolf', level = 20, diet = {'Meat'}})
        """)
        self.assertEqual(self.ev("T.desc('FIGHT-07', 'food')"), '3770 met 12/12')    # the Mutton Chop: both eat it
        self.assertIsNone(self.ev("T.wantOf('FIGHT-31')"))

    def test_the_pets_food_in_the_bank_comes_out(self):
        self.plan(self.PET + """
            T.info(787, 'Slitherskin Mackerel', 0, 5, 5, 20, 1)
            T.s:addRef('guide.petfood', {[117] = {1, 5}, [2287] = {1, 15}, [3770] = {1, 25}, [4540] = {4, 5}, [787] = {2, 20}})
            T.me('A', 'HUNTER', 20, 5000, {}, {{'787', 20}})
            T.s:set('pet', 'A-R', {name = 'Turtle', level = 20, diet = {'Fish'}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 keep take')
        self.assertEqual(self.ev("T.wantOf('FIGHT-31').rule"), 'FIGHT-31')

    def test_no_pet_no_pet_food(self):
        self.plan(self.PET + "T.me('A', 'HUNTER', 20)")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-31')"))


class TotemAndRepairTests(FightCase):
    def test_a_shamans_totem_comes_out_of_the_bank(self):
        self.plan("T.info(5175, 'Earth Totem', 15, 0, 0, 1, 0); T.me('A', 'SHAMAN', 20, 5000, {}, {{'5175', 1}})")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')
        self.assertEqual(self.ev("NS.Rules.byId['FIGHT-35'].mailable({class = function() return 'SHAMAN' end}, {}, {item = '5175'}, 1)"), 0)

    def test_a_second_totem_in_the_mail_is_never_asked_for(self):
        # FIGHT-35a (11-16: the game mails a banked totem back and will not hand over a second; "can we do a
        # work around so that its not always sending me to constantly collect my mail")
        self.plan("""
            T.info(5175, 'Earth Totem', 15, 0, 0, 1, 0); T.me('A', 'SHAMAN', 10, 5000, {{'5175', 1}})
            T.s:set('mailbox', 'A-R', {mails = {
                {sender = 'Steamwheedle Lost and Found', subject = 'Lost Item', cod = 0, money = 0, items = {{item = '5175', count = 1}}},
                {sender = 'Steamwheedle Lost and Found', subject = 'Lost Item', cod = 0, money = 0, items = {{item = '5175', count = 1}}}}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')
        self.assertEqual(self.ev("T.parts('A-R|mail|1|1')"), '1 keep')            # stays where it is: no collect
        self.assertEqual(self.ev("T.parts('A-R|mail|2|1')"), '1 keep')
        self.assertEqual(self.ev('#(T.p.violations or {})'), 0)

    def test_with_none_in_the_bags_the_one_in_the_mail_is_collected(self):
        self.plan("""
            T.info(5175, 'Earth Totem', 15, 0, 0, 1, 0); T.me('A', 'SHAMAN', 10, 5000, {})
            T.s:set('mailbox', 'A-R', {mails = {
                {sender = 'Steamwheedle Lost and Found', subject = 'Lost Item', cod = 0, money = 0, items = {{item = '5175', count = 1}}}}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|mail|1|1')"), '1 keep collect')

    def test_repair_when_gear_is_worn_and_a_repairer_is_in_this_zone(self):
        self.plan("""
            T.me('A', 'WARRIOR', 20); T.at('A', 'Stormwind City', 'Stormwind City')
            T.s:set('equipped', 'A-R', {[5] = {item = '100', dur = 30, durMax = 100}, [7] = {item = '101', dur = 40, durMax = 40}})
            T.vendor(71, 'Smith Argus', 'Stormwind City', {}, true)
            T.vendor(72, 'Corina', 'Stormwind City', {})
        """)
        r = "T.reminder('FIGHT-37')"
        self.assertEqual(self.ev(f'{r}.text'), 'Repair')
        self.assertEqual(self.ev(f'{r}.kind'), 'repair')
        self.assertEqual(self.ev(f'{r}.place.npc'), 71)
        self.assertEqual(self.ev(f'{r}.why'), 'Your gear is down to 30%')

    def test_every_repairer_of_the_zone_is_named(self):
        # FIGHT-37 (11-27: "Only near or on the way"): the errands take the one near him or on his way
        self.plan("""
            T.me('A', 'WARRIOR', 20); T.at('A', 'Stormwind City', 'Stormwind City')
            T.s:set('equipped', 'A-R', {[5] = {item = '100', dur = 90, durMax = 100}})
            T.vendor(71, 'Smith Argus', 'Stormwind City', {}, true)
            T.vendor(73, 'Lisbeth', 'Stormwind City', {}, true)
            T.vendor(72, 'Corina', 'Stormwind City', {})
        """)
        npcs = self.ev("(function() local o = {} for _, n in ipairs(T.reminder('FIGHT-37').place.npcs) do o[#o + 1] = n end "
                       "return table.concat(o, ' ') end)()")
        self.assertEqual(npcs, '71 73')

    def test_the_guides_repairer_of_this_faction_when_none_is_seen(self):
        self.plan("""
            T.me('A', 'WARRIOR', 20); T.at('A', 'Elwynn Forest')
            T.s:set('equipped', 'A-R', {[5] = {item = '100', dur = 30, durMax = 100}})
            T.s:addRef('guide.places', {repair = {54, 60, 74}})
            T.s:addRef('guide.zones', {[1] = {'Elwynn Forest', 1429}, [9] = {'Dun Morogh', 1426}})
            T.s:addRef('guide.npcs', {[54] = {'Corina Steele', 'A', 1, 41, 65}, [60] = {'Grunt', 'H', 1, 40, 60},
                [74] = {'Kurran Steele', 'A', 9, 47, 52}})
        """)
        self.assertEqual(self.ev("T.reminder('FIGHT-37').place.npc"), 54)

    def test_a_guide_repairer_he_read_that_does_not_repair_is_passed(self):
        # DATA-09a (11-23, the whole-process review)
        self.plan("""
            T.me('A', 'WARRIOR', 20); T.at('A', 'Elwynn Forest')
            T.s:set('equipped', 'A-R', {[5] = {item = '100', dur = 30, durMax = 100}})
            T.s:set('vendor', 54, {name = 'Corina Steele', items = {['159'] = {price = 5}}})
            T.s:addRef('guide.places', {repair = {54, 60, 74, 80}})
            T.s:addRef('guide.zones', {[1] = {'Elwynn Forest', 1429}, [9] = {'Dun Morogh', 1426}})
            T.s:addRef('guide.npcs', {[54] = {'Corina Steele', 'A', 1, 41, 65}, [60] = {'Grunt', 'H', 1, 40, 60},
                [74] = {'Kurran Steele', 'A', 9, 47, 52}, [80] = {'Argus Smith', 'A', 1, 42, 66}})
        """)
        self.assertEqual(self.ev("T.reminder('FIGHT-37').place.npc"), 80)

    def test_no_repair_when_nothing_is_worn_down(self):
        self.plan("""
            T.me('A', 'WARRIOR', 20); T.at('A', 'Stormwind City', 'Stormwind City')
            T.s:set('equipped', 'A-R', {[5] = {item = '100', dur = 100, durMax = 100}})
            T.vendor(71, 'Smith Argus', 'Stormwind City', {}, true)
        """)
        self.assertIsNone(self.ev("T.reminder('FIGHT-37')"))

    def test_reminders_are_for_the_character_being_played(self):
        self.plan("""
            T.me('A', 'WARRIOR', 20); T.me('B', 'WARRIOR', 20); T.at('B', 'Stormwind City', 'Stormwind City')
            T.s:set('equipped', 'B-R', {[5] = {item = '100', dur = 30, durMax = 100}})
            T.vendor(71, 'Smith Argus', 'Stormwind City', {}, true)
        """)
        self.assertIsNone(self.ev("T.reminder('FIGHT-37')"))


class PlainWordsTests(FightCase):
    def test_no_row_says_postage_fate_or_tier(self):
        self.plan(BREAD + DRINK + AMMO + ROGUE + """
            T.me('A', 'ROGUE', 22, 5000, {{'6947', 50}}); T.s:set('skills', 'A-R', {Poisons = {rank = 10, max = 110}})
            T.s:set('spells', 'A-R', {known = {Vanish = true, ['Pick Lock'] = true}})
            T.s:set('equipped', 'A-R', {[18] = {item = '2504'}})
        """)
        text = self.ev("""(function() local o = {}
            for _, w in ipairs(T.p.wants) do o[#o + 1] = w.why end
            for _, r in ipairs(T.p.reminders) do o[#o + 1] = r.text .. ' ' .. r.why end
            return table.concat(o, ' | ') end)()""").lower()
        for word in ('postage', 'fate', 'tier'):
            self.assertNotIn(word, text)


# Trickle-down (FIGHT-39..41, MAIL-12) with every rule file loaded, as the game loads them.
POTIONS = """
T.info(858, 'Lesser Healing Potion', 0, 1, 3, 5, 25)
T.info(929, 'Healing Potion', 0, 1, 12, 5, 100)
T.me('Bumblewit', 'WARRIOR', 30, 5000, %s)
T.me('Tidwell', 'ROGUE', 22, 5000, %s)
"""


class TrickleTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(HELP)

    def plan(self, bumblewit, tidwell, extra='', usual=200, current='Bumblewit-R'):
        self.run_lua(POTIONS % (bumblewit, tidwell) + f"T.s:addRef('prices', {{['858'] = {{low7 = {usual}}}}})\n" + extra)
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')

    def sold(self, stack):
        """The fate the selling rules gave a stack's part: sold at a vendor or the house, or banked
        for the house's check (BANK-07); never kept or mailed."""
        return self.ev(f"T.p.stacks['{stack}'].parts[#T.p.stacks['{stack}'].parts].fate")

    def test_outgrown_potions_go_to_the_bank_of_one_that_still_uses_them_up_to_carry_and_a_stack(self):
        self.plan("{{'929', 10}, {'858', 20}}", '{}')
        self.assertEqual(self.ev("T.desc('FIGHT-40', 'potion')"), '858 acquire 10/10: mail 10 nil')
        self.assertEqual(self.ev("T.wantOf('FIGHT-40').where"), 'bank')
        self.assertEqual(self.ev("T.wantOf('FIGHT-40').char"), 'Tidwell-R')
        self.assertTrue(self.ev("T.p.stacks['Bumblewit-R|bags|0|2'].parts[1].fate == 'mail'"))
        self.assertEqual(self.ev("T.p.stacks['Bumblewit-R|bags|0|2'].parts[1].count"), 10)
        self.assertEqual(self.ev("T.p.stacks['Bumblewit-R|bags|0|2'].parts[1].to"), 'Tidwell-R')

    def test_the_surplus_beyond_that_is_sold(self):
        self.plan("{{'929', 10}, {'858', 20}}", '{}')
        self.assertEqual(self.ev("#T.p.stacks['Bumblewit-R|bags|0|2'].parts"), 2)
        self.assertEqual(self.ev("T.p.stacks['Bumblewit-R|bags|0|2'].parts[2].count"), 10)
        self.assertIn(self.sold('Bumblewit-R|bags|0|2'), ('vendor', 'sell', 'bank'))

    def test_a_vendor_sold_potion_trickles_down_too(self):
        # MAIL-06 (never mail what a vendor sells) makes way for trickle-down: FIGHT-41's stamp check decides.
        self.plan("{{'929', 10}, {'858', 20}}", '{}', extra="""
            T.s:set('vendor', 3000, {name = 'Alchemist', items = {['858'] = {price = 300, lot = 1}}})   -- dearer than the house's 200
            T.s:set('sells', '858', {3000})""")
        self.assertEqual(self.ev("T.desc('FIGHT-40', 'potion')"), '858 acquire 10/10: mail 10 nil')

    def test_sold_instead_when_the_stamp_makes_mailing_dearer(self):
        self.plan("{{'929', 10}, {'858', 20}}", '{}', usual=3)
        self.assertEqual(self.ev("T.desc('FIGHT-40', 'potion')"), '858 short 0/10')
        self.assertEqual(self.ev("#T.p.stacks['Bumblewit-R|bags|0|2'].parts"), 1)
        self.assertIn(self.sold('Bumblewit-R|bags|0|2'), ('vendor', 'sell', 'bank'))

    def test_the_current_kinds_extra_stack_stays_in_the_bank(self):
        self.plan("{{'929', 12}}", '{}')
        parts = self.ev("T.parts('Bumblewit-R|bags|0|1')")
        self.assertTrue(parts.startswith('5 keep; 5 keep bank'), parts)
        self.assertNotIn('mail', parts)          # no house price: Tidwell would not buy it, so it is sold

    def test_a_receiver_that_has_enough_gets_nothing(self):
        self.plan("{{'929', 10}, {'858', 20}}", "{{'858', 10}}")
        self.assertIsNone(self.ev("T.wantOf('FIGHT-40')"))
        self.assertEqual(self.ev("#T.p.stacks['Bumblewit-R|bags|0|2'].parts"), 1)
        self.assertNotEqual(self.sold('Bumblewit-R|bags|0|2'), 'mail')

    def test_the_highest_level_is_served_first_when_two_can_use_them(self):
        self.plan("{{'929', 10}, {'858', 12}}", '{}', usual=1000, extra="T.me('Ashgrove', 'PRIEST', 15, 5000, {})")
        bumblewit = "T.p.stacks['Bumblewit-R|bags|0|2'].parts"
        self.assertEqual(self.ev(f"{bumblewit}[1].to .. ' ' .. {bumblewit}[1].count"), 'Tidwell-R 10')
        self.assertEqual(self.ev(f"{bumblewit}[2].to .. ' ' .. {bumblewit}[2].count"), 'Ashgrove-R 2')

    def test_a_potion_to_use_within_5_levels_waits_in_the_bank_one_stack(self):
        self.run_lua("""
            T.info(1710, 'Greater Healing Potion', 0, 1, 21, 5, 250); T.info(3928, 'Superior Healing Potion', 0, 1, 30, 5, 500)
            T.me('Low', 'WARRIOR', 18, 5000, {{'1710', 8}, {'3928', 4}})
            T.plan('Low-R')
        """)
        self.assertEqual(self.ev('T.errs()'), '')
        parts = self.ev("T.parts('Low-R|bags|0|1')")
        self.assertTrue(parts.startswith('5 keep bank; 3 '), parts)              # the other 3 go their way
        self.assertNotIn('keep', parts.split('; ')[1])
        self.assertNotIn('keep', self.ev("T.parts('Low-R|bags|0|2')"))        # req 30 at 18: not kept

    def test_another_character_never_takes_the_copy_kept_to_use_soon(self):
        self.run_lua("""
            T.info(1710, 'Greater Healing Potion', 0, 1, 21, 5, 250)
            T.s:addRef('prices', {['1710'] = {low7 = 5000}})
            T.me('Low', 'WARRIOR', 18, 5000, {{'1710', 5}})
            T.me('High', 'WARRIOR', 25, 50000, {})
            T.plan('Low-R')
        """)
        self.assertEqual(self.ev('T.errs()'), '')
        self.assertEqual(self.ev("T.parts('Low-R|bags|0|1')"), '5 keep bank')

    def test_what_a_character_still_uses_is_never_sent(self):
        self.plan("{{'929', 10}}", '{}', extra="T.s:addRef('prices', {['929'] = {low7 = 5000}, ['858'] = {low7 = 200}})")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|1')"), '5 keep; 5 keep bank')


# OTHER-08: the best version of the level. Weapons (Q-ITEM-24: 2 weapon; 7 sword, 4 mace, 5 two-handed mace, 13 fist,
# 15 dagger), stones (0/8) and kits (0/6) with the levels the client gives, his saved file's (11-17).
BEST = r"""
T.info(2131, 'Shiny Sword', 2, 7, 10, 1, 100); T.info(2132, 'Heavy Mace', 2, 4, 10, 1, 100)
T.info(6093, 'Orc Crusher', 2, 5, 18, 1, 500); T.info(2133, 'Iron Knuckles', 2, 13, 10, 1, 100)
T.info(2134, 'Worn Dagger', 2, 15, 1, 1, 5)
T.info(2862, 'Rough Sharpening Stone', 0, 8, 1, 20, 1); T.info(2863, 'Coarse Sharpening Stone', 0, 8, 5, 20, 2)
T.info(2871, 'Heavy Sharpening Stone', 0, 8, 15, 20, 10); T.info(7964, 'Solid Sharpening Stone', 0, 8, 25, 20, 20)
T.info(3239, 'Rough Weightstone', 0, 8, 1, 20, 1); T.info(3240, 'Coarse Weightstone', 0, 8, 5, 20, 2)
T.info(3241, 'Heavy Weightstone', 0, 8, 15, 20, 10)
T.info(2835, 'Rough Stone', 7, 7, 0, 20, 2); T.info(2318, 'Light Leather', 7, 6, 0, 20, 5)
T.info(2304, 'Light Armor Kit', 0, 6, 1, 10, 3); T.info(2313, 'Medium Armor Kit', 0, 6, 5, 10, 10)
T.info(6042, 'Iron Shield Spike', 0, 6, 0, 5, 300); T.info(3575, 'Iron Bar', 7, 7, 0, 20, 50)
T.info(10938, 'Lesser Magic Essence', 7, 12, 0, 10, 20); T.info(10940, 'Strange Dust', 7, 12, 0, 20, 10)
T.info(6218, 'Runed Copper Rod', 15, 0, 0, 1, 0)
-- armor (4): a chest, legs, hands, feet; a shield; bracers. T.armor(id, name, sub, equip)
T.armor = function(id, name, sub, equip, bind)
    T.s:set('iteminfo', tostring(id), {name = name, class = 4, sub = sub, req = 10, stack = 1, sell = 50, equip = equip, bind = bind})
end
T.armor(3000, 'Brood Mother Carapace', 2, 'INVTYPE_CHEST'); T.armor(3001, 'Light Leather Pants', 2, 'INVTYPE_LEGS')
T.armor(3002, 'Hunting Boots', 2, 'INVTYPE_FEET'); T.armor(3003, 'Prospector Mitts', 2, 'INVTYPE_HAND')
T.armor(3004, 'Buckler', 6, 'INVTYPE_SHIELD'); T.armor(3005, 'Laced Bracers', 2, 'INVTYPE_WRIST', 2)
T.armor(3006, 'Fine Bracers', 2, 'INVTYPE_WRIST', 2)
-- A link with an enchant (or none), as the client writes it (his saved file: "item:1211:41::::")
T.link = function(id, enchant) return '|cnIQ2:|Hitem:' .. id .. ':' .. (enchant and tostring(enchant) or '') .. '::::::::23:1486:::::::::|h[x]|h|r' end
-- What a character wears: {[slot] = {id, enchant}}
T.wear = function(name, worn)
    local eq = {}
    for slot, w in pairs(worn) do eq[slot] = {item = tostring(w[1]), link = T.link(w[1], w[2])} end
    T.s:set('equipped', name .. '-R', eq)
end
T.spec = function(name, spec) T.s:set('settings', name .. '-R', {spec = spec}) end
T.recipe = function(name, prof, spell, rname, item, reagents, extra)
    local k = name .. '-R'
    local rec = NS.U.copy(T.s:get('recipes', k) or {})
    rec[prof] = rec[prof] or {}
    local r = {name = rname, item = item, learned = true, diff = 'grey', reagents = {}, tools = {}}
    for _, g in ipairs(reagents) do r.reagents[#r.reagents + 1] = {item = tostring(g[1]), count = g[2]} end
    for kk, v in pairs(extra or {}) do r[kk] = v end
    rec[prof][spell] = r
    T.s:set('recipes', k, rec)
end
T.wantsOf = function(rule)
    local o = {}
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule then
            o[#o + 1] = w.char:match('^[^-]+') .. ' ' .. tostring(w.label) .. ' ' .. w.items[1] .. ' ' .. w.status .. ' '
                .. w.have .. '/' .. w.count .. (w.onlyMail and ' mail' or '')
        end
    end
    return table.concat(o, ' | ')
end
T.texts = function(rule)
    local o = {}
    for _, r in ipairs(T.p.reminders) do if r.rule == rule then o[#o + 1] = r.text end end
    return table.concat(o, ' | ')
end
"""


HOUSE_RULES = (ADDON / 'Rules' / 'House.lua').as_posix()


class BestCase(FightCase):
    def setUp(self):
        super().setUp()
        self.run_lua(BEST)


class StoneTests(BestCase):
    """OTHER-08: a melee character carries the best stone its weapons take, five a hand, to full."""

    def test_a_warrior_carries_five_of_the_best_sharpening_stone_a_vendor_sells(self):
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2862] = 3, [2863] = 10, [2871] = 40})
            T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}})""")
        self.assertEqual(self.ev("T.desc('OTHER-08', 'stone-edged')"), '2871 acquire 0/5: vendor 5 2871@70')
        w = "T.wantOf('OTHER-08', 'stone-edged')"
        self.assertEqual(self.ev(f'{w}.tier'), 'fight')
        self.assertEqual(self.ev(f'{w}.where'), 'bags')
        self.assertIn('Sharpening stones for your main hand: 0 of 5', self.ev(f'{w}.why'))
        self.assertIn('30 minutes', self.ev(f'{w}.why'))

    def test_the_level_the_client_gives_decides_the_best(self):
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2862] = 3, [2863] = 10, [2871] = 40})
            T.me('A', 'WARRIOR', 12); T.wear('A', {[16] = {2131}})""")
        self.assertEqual(self.ev("T.wantOf('OTHER-08', 'stone-edged').items[1]"), '2863')

    def test_a_mace_takes_weightstones_and_each_hand_counts(self):
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2863] = 10, [3240] = 10})
            T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}, [17] = {2132}})""")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A stone-edged 2863 acquire 0/5 | A stone-blunt 3240 acquire 0/5')
        self.plan("T.wear('A', {[16] = {2131}, [17] = {2131}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A stone-edged 2863 acquire 0/10')
        self.assertIn('main hand and off hand', self.ev("T.wantOf('OTHER-08', 'stone-edged').why"))

    def test_a_fist_weapon_takes_none_never_a_guess(self):
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2863] = 10, [3240] = 10})
            T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2133}})""")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')

    def test_better_stones_held_count_and_lower_ones_do_not(self):
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2862] = 3, [2863] = 10})
            T.me('A', 'WARRIOR', 30, 5000, {{'2862', 4}, {'2871', 3}}); T.wear('A', {[16] = {2131}})""")
        # Heavy (held, 15) beats Coarse (the best sold): Heavy is the one it uses; the Rough ones are not counted
        self.assertEqual(self.ev("T.desc('OTHER-08', 'stone-edged')"), '2871 short 3/5')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '3 keep')
        self.assertNotIn('keep', self.ev("T.parts('A-R|bags|0|1')"))

    def test_who_carries_stones(self):
        sold = "T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2863] = 10, [3240] = 10})\n"
        # a rogue that poisons: its poisons hold that place (FIGHT-23); below 20 it takes stones
        self.plan(sold + "T.me('A', 'ROGUE', 23); T.s:set('skills', 'A-R', {Poisons = {rank = 115, max = 115}}); T.wear('A', {[16] = {2134}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')
        self.plan("T.me('A', 'ROGUE', 18); T.s:set('skills', 'A-R', {}); T.wear('A', {[16] = {2134}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A stone-edged 2863 acquire 0/5')
        # a paladin by its spec: none picked, nothing (never a guess); Retribution, stones
        self.plan("T.me('A', 'PALADIN', 20); T.wear('A', {[16] = {6093}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')
        self.plan("T.spec('A', 'Retribution')")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A stone-blunt 3240 acquire 0/5')
        self.plan("T.spec('A', 'Holy')")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')
        # a shaman's imbues hold the weapon: Enhancement carries no stone (a kit, below); a mage none at all
        self.plan("T.me('A', 'SHAMAN', 20); T.spec('A', 'Enhancement'); T.wear('A', {[16] = {6093}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')
        self.plan("T.me('A', 'MAGE', 20); T.wear('A', {[16] = {2134}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')

    def test_a_tool_in_the_hand_takes_none(self):
        # the smith's hammer is a mace to the game (Q-ITEM-20): never a weightstone for it
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[3240] = 10})
            T.info(5956, 'Blacksmith Hammer', 2, 4, 1, 1, 4)
            T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {5956}})""")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')

    def test_nothing_it_can_get_asks_nothing(self):
        self.plan("T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')

    def test_its_own_recipe_makes_them_when_cheaper(self):
        # PROF-21: a paladin blacksmith with Rough Stone in the bags makes its weightstones (2c of stone each, held,
        # against 10c each at the vendor)
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[3239] = 10})
            T.me('A', 'PALADIN', 20, 5000, {{'2835', 8}}); T.spec('A', 'Retribution'); T.wear('A', {[16] = {6093}})
            T.at('A', 'Stormwind City', 'Stormwind City')
            T.recipe('A', 'Blacksmithing', 3115, 'Rough Weightstone', '3239', {{2835, 1}})""")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A stone-blunt 3239 missing 0/5 | A part 2835 met 5/5')
        r = "T.reminder('OTHER-08')"
        self.assertEqual(self.ev(f'{r}.text'), 'Make 5 Rough Weightstone')
        self.assertEqual(self.ev(f'{r}.kind'), 'craft')
        self.assertEqual(self.ev(f'{r}.spell'), 3115)
        self.assertEqual(self.ev(f'{r}.profession'), 'Blacksmithing')
        self.assertEqual(self.ev(f'{r}.parts[1].item'), '2835')
        self.assertIn('for you, made in your Blacksmithing window', self.ev(f'{r}.why'))
        self.assertEqual(self.ev("T.wantOf('OTHER-08', 'part').where"), 'bags')          # BANK-11: made this visit

    def test_bought_when_buying_is_cheaper_than_making(self):
        # no Rough Stone held or sold: the part counts 5g (PROF-19), the vendor's 10c wins
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[3239] = 10})
            T.me('A', 'PALADIN', 20); T.spec('A', 'Retribution'); T.wear('A', {[16] = {6093}})
            T.recipe('A', 'Blacksmithing', 3115, 'Rough Weightstone', '3239', {{2835, 1}})""")
        self.assertEqual(self.ev("T.desc('OTHER-08', 'stone-blunt')"), '3239 acquire 0/5: vendor 5 3239@70')
        self.assertIsNone(self.ev("T.reminder('OTHER-08')"))

    def test_another_of_ours_makes_them_and_mails_them(self):
        # PROF-23: the paladin blacksmith B makes the warrior A's stones; A's come only by mail, never bought twice
        setup = """T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}})
            T.me('B', 'PALADIN', 20, 5000, {{'2835', 9}}); T.spec('B', 'Holy')
            T.recipe('B', 'Blacksmithing', 2660, 'Rough Sharpening Stone', '2862', {{2835, 1}})"""
        self.plan(setup, 'B-R')
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A stone-edged 2862 short 0/5 mail | B part 2835 met 5/5')
        self.assertEqual(self.ev("T.texts('OTHER-08')"), 'Make 5 Rough Sharpening Stone')
        self.assertIn('for A, made in your Blacksmithing window', self.ev("T.reminder('OTHER-08').why"))
        # made: B's spare goes to A by mail, and nothing more is made
        self.plan("T.me('B', 'PALADIN', 20, 5000, {{'2835', 4}, {'2862', 5}})", 'B-R')
        self.assertEqual(self.ev("T.texts('OTHER-08')"), '')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|2')"), '5 mail A-R')
        self.assertEqual(self.ev("T.desc('OTHER-08', 'stone-edged')"), '2862 acquire 5/5: mail 5 nil')

    def test_a_vendors_item_each_buys_its_own(self):
        # MAIL-06: what a vendor sells is never made by another and mailed
        self.plan("""T.vendor(70, 'Brother Kristoff', 'Stormwind City', {[2862] = 30})
            T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}})
            T.me('B', 'PALADIN', 20, 5000, {{'2835', 9}}); T.spec('B', 'Holy')
            T.recipe('B', 'Blacksmithing', 2660, 'Rough Sharpening Stone', '2862', {{2835, 1}})""", 'B-R')
        self.assertEqual(self.ev("T.desc('OTHER-08', 'stone-edged')"), '2862 acquire 0/5: vendor 5 2862@70')
        self.assertEqual(self.ev("T.texts('OTHER-08')"), '')

    def test_the_stamp_counts_against_a_make_for_another(self):
        # the house has them at 4c each: 20c for five beats 10c of stone plus a 30c stamp
        self.run_lua(f'assert(loadfile("{HOUSE_RULES}"))("ArthasForever2", NS)')        # AH-43: the house's offer
        self.plan("""T.s:addRef('prices', {['2862'] = {low7 = 4, v = 10}, ['2835'] = {low7 = 2, v = 10}})
            T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}})
            T.me('B', 'PALADIN', 20, 5000, {{'2835', 9}}); T.spec('B', 'Holy')
            T.recipe('B', 'Blacksmithing', 2660, 'Rough Sharpening Stone', '2862', {{2835, 1}})""", 'B-R')
        self.assertEqual(self.ev("T.desc('OTHER-08', 'stone-edged')"), '2862 acquire 0/5: house 5 2862')
        self.assertEqual(self.ev("T.texts('OTHER-08')"), '')

    def test_a_resting_character_makes_nothing(self):
        self.plan("""T.me('A', 'WARRIOR', 20); T.wear('A', {[16] = {2131}})
            T.me('B', 'PALADIN', 20, 5000, {{'2835', 9}}); T.s:set('settings', 'B-R', {spec = 'Holy', resting = true})
            T.recipe('B', 'Blacksmithing', 2660, 'Rough Sharpening Stone', '2862', {{2835, 1}})""")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')


class ArmorKitTests(BestCase):
    """OTHER-08: an armor kit for each chest, legs, hands and feet piece worn with nothing on it."""

    def test_a_kit_for_each_bare_piece_the_enchanted_one_left_alone(self):
        self.plan("""T.vendor(71, 'Gerik', 'Stormwind City', {[2304] = 20, [2313] = 60})
            T.me('A', 'WARRIOR', 20); T.wear('A', {[5] = {3000, 41}, [7] = {3001}, [8] = {3002}, [16] = {2133}})""")
        self.assertEqual(self.ev("T.desc('OTHER-08', 'kit')"), '2313 acquire 0/2: vendor 2 2313@71')
        why = self.ev("T.wantOf('OTHER-08', 'kit').why")
        self.assertIn('Armor kits for your legs and feet: 0 of 2', why)
        self.assertIn('the button beside To do puts it on', why)             # the missing-buffs bar's kit button (11-17)

    def test_worn_gear_without_a_link_decides_nothing(self):
        self.plan("""T.vendor(71, 'Gerik', 'Stormwind City', {[2304] = 20})
            T.me('A', 'WARRIOR', 20); T.s:set('equipped', 'A-R', {[5] = {item = '3000'}})""")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')

    def test_a_shaman_and_a_feral_druid_carry_kits_but_no_stones(self):
        sold = "T.vendor(71, 'Gerik', 'Stormwind City', {[2304] = 20, [3240] = 10})\n"
        self.plan(sold + "T.me('A', 'SHAMAN', 20); T.spec('A', 'Enhancement'); T.wear('A', {[5] = {3000}, [16] = {6093}})")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A kit 2304 acquire 0/1')
        self.plan("T.me('A', 'DRUID', 20); T.spec('A', 'Feral Combat')")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A kit 2304 acquire 0/1')
        self.plan("T.spec('A', 'Balance')")
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')

    def test_our_leatherworker_makes_them(self):
        self.plan("""T.me('A', 'WARRIOR', 20); T.wear('A', {[5] = {3000}, [10] = {3003}})
            T.me('W', 'ROGUE', 23, 5000, {{'2318', 6}}); T.wear('W', {})
            T.recipe('W', 'Leatherworking', 2152, 'Light Armor Kit', '2304', {{2318, 1}})""", 'W-R')
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), 'A kit 2304 short 0/2 mail | W part 2318 met 2/2')
        self.assertEqual(self.ev("T.texts('OTHER-08')"), 'Make 2 Light Armor Kit')


class SpikeTests(BestCase):
    """OTHER-08: shield spikes are planned only: a greyed suggestion, never put on."""
    SHIELD = """T.me('A', 'WARRIOR', 30, 100000); T.wear('A', {[17] = {3004}}); T.at('A', 'Ironforge', 'Ironforge')
        T.recipe('A', 'Blacksmithing', 7221, 'Iron Shield Spike', '6042', {{3575, 6}}, {station = 'Anvil'})"""

    def test_a_bare_shield_gets_a_greyed_suggestion_when_our_smith_makes_one(self):
        self.plan(self.SHIELD + "\nT.s:set('bags', 'A-R', T.container({{'3575', 6}}))")
        r = "T.reminder('OTHER-08-spike')"
        self.assertEqual(self.ev(f'{r}.text'), 'Shield spike: Iron Shield Spike')
        self.assertEqual(self.ev(f'{r}.grey'), 'A suggestion: done by hand')
        self.assertEqual(self.ev(f'{r}.tier'), 'ahead')
        self.assertIn('the addon never does', self.ev(f'{r}.why'))
        self.assertEqual(self.ev("T.wantsOf('OTHER-08')"), '')                  # nothing bought or made for it

    def test_nothing_when_spiked_dear_out_of_town_or_not_melee(self):
        self.plan(self.SHIELD)                                                   # no Iron Bar, none priced
        self.assertIsNone(self.ev("T.reminder('OTHER-08-spike')"))
        held = "\nT.s:set('bags', 'A-R', T.container({{'3575', 6}}))"
        self.plan(self.SHIELD + held + "\nT.wear('A', {[17] = {3004, 43}})")      # a spike on it already
        self.assertIsNone(self.ev("T.reminder('OTHER-08-spike')"))
        self.plan(self.SHIELD + held + "\nT.at('A', 'Dun Morogh')")
        self.assertIsNone(self.ev("T.reminder('OTHER-08-spike')"))
        self.plan(self.SHIELD + held + "\nT.me('A', 'PALADIN', 30, 100000); T.spec('A', 'Holy')")
        self.assertIsNone(self.ev("T.reminder('OTHER-08-spike')"))


class EnchantTests(BestCase):
    """OTHER-08: enchants are planned and suggested only, never put on, never traded."""
    ENCHANTER = """T.me('E', 'SHAMAN', 13, 4307, {{'6218', 1}, {'10938', 1}}); T.at('E', 'Ironforge', 'Ironforge')
        T.wear('E', {[5] = {3000, 41}, [9] = {3005}})
        T.recipe('E', 'Enchanting', 7428, 'Enchant Bracer - Minor Deflect', nil, {{10938, 1}}, {diff = 'orange', tools = {6218}})
        T.recipe('E', 'Enchanting', 7418, 'Enchant Bracer - Inferior Stamina', nil, {{10940, 1}}, {tools = {6218}})
        T.recipe('E', 'Enchanting', 7420, 'Enchant Chest - Inferior Stamina', nil, {{10940, 1}}, {diff = 'orange', tools = {6218}})"""

    def test_the_enchanters_own_bare_piece_gets_a_greyed_suggestion(self):
        self.plan(self.ENCHANTER, 'E-R')
        self.assertEqual(self.ev("T.texts('OTHER-08-enchant')"), 'Enchant Laced Bracers: Minor Deflect')
        r = "T.reminder('OTHER-08-enchant')"
        self.assertEqual(self.ev(f'{r}.grey'), 'A suggestion: done by hand')
        self.assertEqual(self.ev(f'{r}.kind'), 'enchant')
        why = self.ev(f'{r}.why')
        self.assertIn('Enchant Bracer - Minor Deflect', why)
        self.assertIn('1 Lesser Magic Essence (held)', why)
        self.assertIn('never enchants or trades', why)

    def test_materials_neither_held_nor_cheap_suggest_nothing(self):
        self.plan(self.ENCHANTER + "\nT.s:set('bags', 'E-R', T.container({{'6218', 1}}))", 'E-R')
        self.assertEqual(self.ev("T.texts('OTHER-08-enchant')"), '')
        # priced at the house at 4c, a tenth of its spare gold covers it: suggested, with its price
        self.plan("T.s:addRef('prices', {['10938'] = {low7 = 4, v = 10}})", 'E-R')
        self.assertEqual(self.ev("T.texts('OTHER-08-enchant')"), 'Enchant Laced Bracers: Minor Deflect')
        self.assertIn('about 4c to buy', self.ev("T.reminder('OTHER-08-enchant').why"))

    def test_nothing_without_the_rod_out_of_town_or_for_another_character(self):
        self.plan(self.ENCHANTER + "\nT.s:set('bags', 'E-R', T.container({{'10938', 1}}))", 'E-R')
        self.assertEqual(self.ev("T.texts('OTHER-08-enchant')"), '')             # its tool is not held
        self.plan(self.ENCHANTER + "\nT.at('E', 'Dun Morogh')", 'E-R')
        self.assertEqual(self.ev("T.texts('OTHER-08-enchant')"), '')
        self.plan(self.ENCHANTER + "\nT.me('X', 'WARRIOR', 20)", 'X-R')
        self.assertEqual(self.ev("T.texts('OTHER-08-enchant')"), '')

    def test_a_bind_on_equip_piece_for_another_of_ours_before_it_is_mailed(self):
        # the gear rules: the warrior X wears worse bracers; E holds Fine Bracers, unbound, that X will get by mail
        self.run_lua("NS.Gear.register()")
        self.plan(self.ENCHANTER + """
            T.s:set('bags', 'E-R', {[0] = {size = 16, family = 0, items = {{item = '6218', count = 1}, {item = '10938', count = 1},
                {item = '3006', count = 1, link = T.link(3006)}}}})
            T.me('X', 'WARRIOR', 20); T.wear('X', {[9] = {3005, 5}})
            T.s:set('settings', 'X-R', {spec = 'Arms'}); T.s:set('settings', 'E-R', {spec = 'Enhancement'})
            T.s:set('gearWeights', 'account', {loaded = true})
            for _, c in ipairs({'X', 'E'}) do
                local scale = NS.Gear.wearer(T.s:view(), c .. '-R').scale
                T.s:set('score', c .. '-R|3005', {value = 10, scale = scale})
                T.s:set('score', c .. '-R|3006', {value = c == 'X' and 20 or 5, scale = scale})
            end""", 'E-R')
        texts = self.ev("T.texts('OTHER-08-enchant')")
        self.assertIn('Enchant Fine Bracers: Minor Deflect', texts)
        r = "(function() for _, r in ipairs(T.p.reminders) do if r.text == 'Enchant Fine Bracers: Minor Deflect' then return r end end end)()"
        self.assertIn('for X, before you mail it and it binds', self.ev(f'{r}.why'))


if __name__ == '__main__':
    unittest.main()
