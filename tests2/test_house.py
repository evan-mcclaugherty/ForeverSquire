"""The auction house (step C): what a spare stack is worth there and what it can supply (Rules/House.lua,
in the bare core), and the house's checks, posts and purchases (Game/House.lua, in the mock client).
AH-01..31 and AH-43..57 as far as basic selling and buying need, CITY-20/21, DATA-02..05."""
import unittest

from base import CoreCase, ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

def load(*names):
    """Rule files again after the base's clean book, in toc order."""
    return '\n'.join(f'assert(loadfile("{(ADDON / "Rules" / n).as_posix()}"))("ArthasForever2", NS)' for n in names)
MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'
MARKET = 'US:Normal:Alliance'

# Characters in one market, and the items the tests sell and buy.
SETUP = f"""
T.market = 'M'
function T.who(name, money, bags, bank)
    local key = T.char(name, money, bags, bank)
    local id = NS.U.copy(T.s:get('identity', key)); id.market = T.market
    T.s:set('identity', key, id)
    return key
end
function T.check(item, c) c.at = c.at or (T.now - 60); T.s:set('houseCheck', T.market .. '|' .. item, c) end
function T.record(item, r) T.s:set('houseRecord', T.market .. '|' .. item, r) end
T.feed = {{}}
function T.price(item, p) T.feed[item] = p; T.s:addRef('prices', T.feed) end
function T.ctx(char) return NS.Rules.context(T.s:view(), char or 'A-R', char or 'A-R', {{id = 'T'}},
    {{holdingsOf = function() return {{}} end}}) end
function T.quote(item, n) local q = NS.HouseRules.quote(T.ctx(), item, n, T.ctx():houseCheck(item)); T.q = q; return q end
function T.value(id) local s = T.p.stacks[id]; return s and s.parts[1].value end
T.s:set('iteminfo', '2589', {{name = 'Linen Cloth', quality = 1, sell = 13, class = 7, stack = 20}})
T.s:set('iteminfo', '2840', {{name = 'Copper Bar', quality = 1, sell = 20, class = 7, stack = 20}})
T.s:set('iteminfo', '8000', {{name = 'Cheap Dust', quality = 1, sell = 2, class = 7, stack = 20}})
T.s:set('iteminfo', '8001', {{name = 'Odd Trinket', quality = 1, sell = 1, class = 15, stack = 20}})
T.s:set('iteminfo', '8002', {{name = 'Rusty Hook', quality = 1, sell = 0, class = 15, stack = 20}})
T.s:set('iteminfo', '7000', {{name = 'Jagged Sword', quality = 2, sell = 500, class = 2, stack = 1, ilvl = 20}})
T.s:set('iteminfo', '95003', {{name = 'Pattern: Red Linen Robe', quality = 2, sell = 100, class = 9, stack = 1}})
T.s:set('iteminfo', '90201', {{name = 'Broken Fang', quality = 0, sell = 5, class = 15, stack = 20}})
T.s:set('iteminfo', '9100', {{name = 'Bound Thing', quality = 1, sell = 5, class = 15, stack = 1, bind = 1}})
"""

# A vendor that buys what it can, as the selling area offers it (SELL-05 compares the two).
VEND = """
NS.Rules.add{id = 'T-VEND', title = 'a vendor buys it', fate = function(ctx, st)
    local v = ctx:vendorPrice(st.item); if v > 0 then ctx:offer{fate = 'vendor', value = v * st.count} end end}
"""

NEED = """
NS.Rules.add{id = 'T-NEED', title = 'Copper Bars for the gloves', wants = function(ctx)
    if ctx.char == 'A-R' then ctx:want{item = T.needItem or '2840', count = T.needCount or 5, tier = 'gear'} end end}
"""


class HouseRuleCase(CoreCase):
    """The house's rules alone, with a plain vendor beside them."""
    def setUp(self):
        super().setUp()
        self.run_lua(SETUP + load('House.lua') + VEND)

    def parts(self, stack='A-R|bags|0|1'):
        return self.ev(f"T.parts('{stack}')")


class SellTests(HouseRuleCase):
    def test_a_check_within_the_hour_sells_at_90_percent_of_its_net(self):
        self.run_lua("""
            NS.HouseRules.BUSY_OVER = 0                                     -- AH-08a's premium has its own test
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, mine = 0, commodity = true})
            T.who('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.parts(), '20 sell')
        # 20 at 1s 10c, after the 5% cut 2090; half the 1s 56c deposit at risk: 2012 net; x 0.9
        self.assertEqual(self.ev("T.value('A-R|bags|0|1')"), 1810)

    def test_a_vendor_paying_90_percent_of_the_house_net_wins(self):
        check = """
            NS.HouseRules.BUSY_OVER = 0
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            NS.Rules.byId['T-VEND'].fate = function(ctx, st) ctx:offer{fate = 'vendor', value = T.vend} end
            T.who('A', 0, {{'2589', 20}})
        """
        self.run_lua(check + "T.vend = 1811; T.plan()")                  # 90% of 2012 is 1810.8
        self.assertEqual(self.parts(), '20 vendor')
        self.run_lua("T.vend = 1810; T.plan()")
        self.assertEqual(self.parts(), '20 sell')

    def test_under_the_minimum_listing_it_goes_to_the_vendor(self):
        # AH-02a: 25c since the deposit fell to 1c; one at 20c nets 19c
        self.run_lua("""
            T.price('2589', {low7 = 20, v = 500})
            T.s:set('house', 'M', {floor = {value = 1, at = 0}})             -- the 1s deposit minimum dropped
            T.check('2589', {levels = {{price = 20, qty = 40}}, low = 20, commodity = true})
            T.who('A', 0, {{'2589', 1}}); T.plan()
        """)
        self.assertEqual(self.parts(), '1 vendor')
        self.assertEqual(self.ev("T.quote('2589', 1).code"), 'under_minimum')

    def test_the_minimum_listing_is_his_setting(self):
        self.run_lua("""
            T.price('2589', {low7 = 30, v = 500})
            T.s:set('house', 'M', {floor = {value = 1, at = 0}})
            T.s:set('settings', 'account', {minListing = 20})
            T.check('2589', {levels = {{price = 30, qty = 40}}, low = 30, commodity = true})
            T.who('A', 0, {{'2589', 2}}); T.plan()
        """)
        self.assertEqual(self.parts(), '2 sell')

    def test_a_deposit_that_eats_the_profit_goes_to_a_vendor_not_the_bank(self):
        self.run_lua("""
            T.s:set('iteminfo', '8003', {name = 'Heavy Thing', quality = 1, sell = 90, class = 7, stack = 20})
            T.price('8003', {low7 = 100})
            T.check('8003', {levels = {{price = 100, qty = 5}}, low = 100, commodity = true})
            T.who('A', 0, {{'8003', 10}}); T.plan()
        """)
        self.assertEqual(self.ev("T.quote('8003', 10).code"), 'deposit')
        self.assertEqual(self.parts(), '10 vendor')

    def test_a_lone_listing_far_under_usual_is_bait(self):
        self.run_lua("""
            NS.HouseRules.BUSY_OVER = 0
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 10, qty = 1}, {price = 110, qty = 40}}, low = 10, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 110)
        self.assertTrue(self.ev('T.q.bait'))

    def test_the_asking_ladder_115_then_100_then_match(self):
        self.run_lua("""
            T.price('8000', {low7 = 1000, v = 5000})                        -- busy: the ladder is for busy items (AH-07a)
            T.check('8000', {levels = {{price = 1050, qty = 3}}, low = 1050, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 1150)
        self.run_lua("T.record('8000', {streak = 1, ask = 1150})")
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 1050)
        self.run_lua("T.record('8000', {streak = 2, ask = 1050})")
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 1050)

    def test_no_premium_when_the_deposit_is_over_2_percent(self):
        self.run_lua("""
            T.price('2589', {low7 = 100})
            T.check('2589', {levels = {{price = 105, qty = 3}}, low = 105, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 105)

    def test_matching_never_undercuts_and_just_above_a_listing_matches_it(self):
        self.run_lua("""
            T.price('8000', {low7 = 1000})
            T.record('8000', {streak = 2})
            T.check('8000', {levels = {{price = 990, qty = 2}, {price = 1000, qty = 5}}, low = 990, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 990)

    def test_a_lone_listing_steps_down_a_tenth_and_never_back_up(self):
        self.run_lua("T.price('8000', {low7 = 1000}); T.check('8000', {levels = {}, commodity = true}); T.who('A', 0, {})")
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 1150)
        self.run_lua("T.record('8000', {streak = 1, ask = 1150})")
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 900)
        self.run_lua("T.record('8000', {streak = 2, ask = 900})")
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 810)
        self.run_lua("T.record('8000', {streak = 1, ask = 850})")
        self.assertEqual(self.ev("T.quote('8000', 20).unit"), 850)

    def test_three_returns_in_a_row_a_vendor_takes_it(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.record('2589', {streak = 3, ask = 110})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.who('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.parts(), '20 vendor')

    def test_lost_deposits_a_quarter_of_the_ask_give_up(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.record('2589', {streak = 1, lost = 600, ask = 110})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).code"), 'gave_up')

    def test_under_its_floor_on_3_visits_running_the_house_is_given_up(self):
        # AH-12a (11-17, BANK-23's question, settled from his "give up after 3": a vendor takes it)
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 50, qty = 40}}, low = 50, commodity = true})
            T.record('2589', {underFloor = 2})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).code"), 'below_floor')     # waits in the bank
        self.run_lua("T.record('2589', {underFloor = 3})")
        self.assertEqual(self.ev("T.quote('2589', 20).code"), 'gave_up')
        self.assertIn('under its floor on 3 visits running', self.ev('T.q.why'))

    def test_cheap_returns_wait_while_the_1s_deposit_minimum_binds(self):
        self.run_lua("""
            T.price('8001', {low7 = 100})
            T.record('8001', {streak = 1, ask = 100})
            T.check('8001', {levels = {{price = 100, qty = 3}}, low = 100, commodity = true})
            T.who('A', 0, {{'8001', 5}}); T.plan()
        """)
        self.assertEqual(self.ev("T.quote('8001', 5).code"), 'deposit_floor')
        self.assertEqual(self.parts(), '5 vendor')

    def test_green_gear_nobody_buys_is_priced_by_item_level_in_whole_silver(self):
        self.run_lua("T.check('7000', {levels = {}, commodity = false}); T.who('A', 0, {})")
        self.run_lua("T.s:set('houseQuirks', 'account', {copper = false})")     # AH-19b: whole silver
        self.assertEqual(self.ev("T.quote('7000', 1).unit"), 10000)        # alone: 5s an item level
        self.assertEqual(self.ev('T.q.bid'), 8500)
        self.run_lua("T.check('7000', {levels = {{price = 30150, qty = 1}}, commodity = false})")
        self.assertEqual(self.ev("T.quote('7000', 1).unit"), 20000)        # at most 10s an item level
        self.run_lua("T.check('7000', {levels = {{price = 5050, qty = 1}}, commodity = false})")
        self.assertEqual(self.ev("T.quote('7000', 1).unit"), 5000)         # matched, in whole silver
        self.run_lua("T.check('7000', {levels = {}, commodity = false}); T.record('7000', {streak = 1, tried = 10000})")
        self.assertEqual(self.ev("T.quote('7000', 1).unit"), 6000)         # 3x after a return
        self.run_lua("T.record('7000', {streak = 1, tried = 6000})")
        self.assertEqual(self.ev("T.quote('7000', 1).unit"), 4000)         # a failed price is never asked again
        self.run_lua("T.record('7000', {streak = 3, tried = 2000})")
        self.assertEqual(self.ev("T.quote('7000', 1).code"), 'gave_up')

    def test_a_roll_nobody_lists_starts_from_its_other_rolls(self):
        # AH-17: the siblings' median (14s) instead of 5s an item level (10s).
        self.run_lua("""
            T.s:addRef('rolls.byId', {['7000'] = {rolls = {['7000:5'] = 12000, ['7000:6'] = 16000}}})
            T.check('7000:7', {levels = {}, commodity = false}); T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('7000:7', 1).unit"), 14000)
        self.assertIn('other rolls', self.ev('T.q.why'))
        self.run_lua("T.check('7000', {levels = {}, commodity = false})")
        self.assertEqual(self.ev("T.quote('7000', 1).unit"), 10000)         # a plain item: no roll, 5s a level

    def test_a_reset_lists_halfway_down_the_jump_and_15_percent_under(self):
        # AH-18: usual 1s, someone relisted at 3s: halfway is 2s, 15% under the wall 2s 55c; the lower.
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 300, qty = 2}}, low = 300, mine = 0, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 130)          # no reset: 130% of usual at most
        self.run_lua("T.s:set('houseReset', 'M|2589', {at = T.now - 60, usual = 100, wall = 300})")
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 200)
        self.assertEqual(self.ev('T.q.code'), 'reset')
        self.run_lua("T.now = T.now + 7 * 3600")                            # marked 6 h only
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 130)

    def test_a_single_item_posts_in_whole_silver(self):
        self.run_lua("""
            T.price('95003', {low7 = 1234, v = 500})
            T.check('95003', {levels = {{price = 1234, qty = 1}}, commodity = false})
            T.s:set('houseQuirks', 'account', {copper = false})            -- AH-19b: the house refused copper
            NS.HouseRules.BUSY_OVER = 0
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('95003', 1).unit"), 1200)

    def test_no_whole_silver_price_between_floor_and_ceiling_is_not_listed(self):
        # AH-19a (11-19: Ashgrove's 21 Lesser Magic Wands posted at 2s came back: "all those wands didn't sell")
        self.run_lua("""
            T.s:set('iteminfo', '11287', {name = 'Lesser Magic Wand', quality = 2, sell = 110, class = 2, stack = 1, ilvl = 15})
            T.price('11287', {low7 = 130, v = 2608})
            T.check('11287', {levels = {{price = 127, qty = 184}}, commodity = false})
            T.s:set('houseQuirks', 'account', {copper = false})
            T.who('A', 0, {})
        """)
        q = self.ev("T.quote('11287', 1)")
        self.assertEqual(self.ev('T.q.action'), 'hold')
        self.assertEqual(self.ev('T.q.code'), 'no_silver_price')
        self.assertIn('whole silver only', self.ev('T.q.why'))

    def test_a_busy_item_sits_up_to_8_percent_over_the_cheapest_and_a_slow_one_matches(self):
        # AH-07a, AH-08a (11-19, the auction house analysis: "do what you recommend")
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})                          -- 120 a day: busy
            T.check('2589', {levels = {{price = 100, qty = 40}, {price = 120, qty = 10}}, low = 100, commodity = true})
            T.price('8000', {low7 = 1000, v = 50})                          -- 12 a day: slow
            T.check('8000', {levels = {{price = 1050, qty = 3}}, low = 1050, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 108)
        self.assertEqual(self.ev('T.q.code'), 'busy')
        self.assertEqual(self.ev("T.quote('8000', 2).unit"), 1050)          # no 115% first ask
        self.run_lua("T.record('2589', {streak = 1, ask = 108})")
        self.assertEqual(self.ev("T.quote('2589', 20).unit"), 100)          # back unsold once: it matches

    def test_single_items_take_copper_once_the_house_has(self):
        # AH-19b (11-19: others list single wands at 1s 27c)
        self.run_lua("""
            T.price('95003', {low7 = 1234, v = 500})
            T.check('95003', {levels = {{price = 1234, qty = 1}}, commodity = false})
            NS.HouseRules.BUSY_OVER = 0
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('95003', 1).unit"), 1234)         # unknown: this post is the test
        self.assertTrue(self.ev('T.q.copperTest'))
        self.run_lua("T.s:set('houseQuirks', 'account', {copper = true})")
        self.assertEqual(self.ev("T.quote('95003', 1).unit"), 1234)
        self.assertIsNone(self.ev('T.q.copperTest'))
        self.run_lua("T.s:set('houseQuirks', 'account', {copper = false})")
        self.assertEqual(self.ev("T.quote('95003', 1).unit"), 1200)

    def test_what_should_sell_in_a_day_counting_ours_up_first(self):
        self.run_lua("""
            T.price('8000', {low7 = 1000, v = 50})                          -- 12 a day, 6 trusted
            T.check('8000', {levels = {{price = 1050, qty = 3}}, low = 1050, mine = 2, commodity = true})
            T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.quote('8000', 20).count"), 4)
        self.run_lua("T.check('8000', {levels = {{price = 1050, qty = 3}}, low = 1050, mine = 6, commodity = true})")
        self.assertEqual(self.ev("T.quote('8000', 20).code"), 'enough_listed')

    def test_grey_bound_and_unloaded_things_never_go_to_the_house(self):
        self.run_lua("""
            T.price('90201', {low7 = 100, v = 500}); T.price('9100', {low7 = 100, v = 500}); T.price('5555', {low7 = 100, v = 500})
            T.who('A', 0, {{'90201', 5}, {'9100', 1}, {'5555', 1}, {'2589', 20, true}}); T.plan()
        """)
        for slot in (1, 2, 3, 4):
            self.assertNotIn('sell', self.parts(f'A-R|bags|0|{slot}'))

    def test_a_check_saying_yes_takes_it_out_of_the_bank_for_the_house(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-KIT', title = 'kit', wants = function(ctx) end}
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.who('A', 0, {}, {{'2589', 20}}); T.plan()
            T.s:set('place', 'house', {{wx = 0, wy = 0}}); T.s:set('place', 'bank', {{wx = 0, wy = 0}})
            T.e = NS.Errands.build(T.p, T.view, {here = {wx = 0, wy = 0}, dist = function() return 10 end, town = 'Stormwind City'})
            T.kinds = {}
            for _, r in ipairs(T.e.rows) do T.kinds[#T.kinds + 1] = r.kind end
        """)
        self.assertEqual(self.parts('A-R|bank|0|1'), '20 sell')
        kinds = list(self.ev('T.kinds').values())
        self.assertIn('house-sell', kinds)
        self.assertIn('bank-take', kinds)


class WithTheSellingRulesTests(HouseRuleCase):
    """The house's rules beside the real bag, selling and bank rules, so one rule decides each stack:
    the house sells only on its own check, BANK-07 banks for a check, SELL-* give the vendor its own."""
    def setUp(self):
        CoreCase.setUp(self)
        self.run_lua(SETUP + load('Bag.lua', 'Sell.lua', 'Bank.lua', 'House.lua'))

    def test_no_check_means_it_waits_in_the_bank_for_one(self):
        self.run_lua("T.price('2589', {low7 = 100, v = 500}); T.who('A', 0, {{'2589', 20}}); T.plan()")
        self.assertEqual(self.parts(), '20 bank')

    def test_an_hour_old_check_is_no_yes(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {at = T.now - 3700, levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.who('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.parts(), '20 bank')

    def test_a_yes_within_the_hour_sells(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.who('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.parts(), '20 sell')

    def test_the_cheapest_under_the_floor_waits_in_the_bank(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 50, qty = 40}}, low = 50, commodity = true})
            T.who('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.ev("T.quote('2589', 20).code"), 'below_floor')
        self.assertEqual(self.parts(), '20 bank')

    def test_three_returns_in_a_row_a_vendor_takes_it(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.record('2589', {streak = 3, ask = 110})
            T.who('A', 0, {{'2589', 20}}); T.plan()
        """)
        self.assertEqual(self.parts(), '20 vendor')

    def test_given_up_with_no_vendor_it_waits_in_the_bank(self):
        self.run_lua("""
            T.price('8002', {low7 = 500, v = 500})
            T.record('8002', {streak = 3, ask = 500})
            T.who('A', 0, {{'8002', 20}}); T.plan()
        """)
        self.assertEqual(self.parts(), '20 bank')

    def test_cheap_returns_go_to_a_vendor_while_the_1s_deposit_minimum_binds(self):
        self.run_lua("""
            T.price('8001', {low7 = 100})
            T.record('8001', {streak = 1, ask = 100})
            T.check('8001', {levels = {{price = 100, qty = 3}}, low = 100, commodity = true})
            T.who('A', 0, {{'8001', 5}}); T.plan()
        """)
        self.assertEqual(self.parts(), '5 vendor')

    def test_a_post_passed_this_visit_waits_in_the_bank(self):
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.who('A', 0, {{'2589', 20}})
            T.s:set('houseVisit', 'A-R', {passed = {['2589'] = {kind = 'sell', why = 'no answer from the house'}}})
            T.plan()
        """)
        self.assertEqual(self.parts(), '20 bank')

    def test_a_damaged_piece_goes_to_a_vendor_never_the_house(self):
        # AH-21b (11-17: a Notched Shortsword refused with error 13 on every visit)
        self.run_lua("""
            T.price('7000', {low7 = 3000, v = 500})
            T.check('7000', {levels = {{price = 3000, qty = 1}}, low = 3000})
            T.who('A', 0, {{'7000', 1}}); T.plan()
            T.whole = T.parts('A-R|bags|0|1')
            local b = NS.U.copy(T.s:get('bags', 'A-R')); b[0].items[1].damaged = true; T.s:set('bags', 'A-R', b)
            T.plan()
        """)
        self.assertEqual(self.ev('T.whole'), '1 sell')
        self.assertEqual(self.parts(), '1 vendor')

    def test_refused_on_two_visits_running_a_vendor_takes_it(self):
        # AH-21a: like AH-12's three unsold returns
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.record('2589', {refused = 1, refusedWhy = 'error 13'})
            T.who('A', 0, {{'2589', 20}}); T.plan()
            T.once = T.parts('A-R|bags|0|1')
            T.record('2589', {refused = 2, refusedWhy = 'error 13'}); T.plan()
        """)
        self.assertEqual(self.ev('T.once'), '20 sell')
        self.assertEqual(self.parts(), '20 vendor')
        self.assertIn('refused it on 2 visits running (error 13)', self.ev("T.quote('2589', 20).why"))

    def test_a_grey_with_a_usual_price_is_still_junk(self):
        self.run_lua("""
            T.price('90201', {low7 = 100, v = 500})
            T.check('90201', {levels = {{price = 100, qty = 5}}, low = 100, commodity = true})
            T.who('A', 0, {{'90201', 5}}); T.plan()
        """)
        self.assertEqual(self.parts(), '5 vendor')

    # BANK-08 (11-11: "if something comes up we can actually post to the auction THEN you have me go and get
    # the item"): out of the bank on the house's yes within the hour; never a bank-house-bank loop
    def bank_stack(self, age, trip):
        self.run_lua(f"""
            T.price('2589', {{low7 = 100, v = 500}})
            T.check('2589', {{at = T.now - {age}, levels = {{{{price = 110, qty = 40}}}}, low = 110, commodity = true}})
            {"T.record('2589', {bankTrip = T.now - 600})" if trip else ''}
            T.who('A', 0, {{}}, {{{{'2589', 20}}}}); T.plan()
        """)
        return self.parts('A-R|bank|0|1')

    def test_a_bank_stack_the_house_said_yes_to_within_the_hour_comes_out_for_it(self):
        self.assertEqual(self.bank_stack(1200, False), '20 sell')

    def test_one_that_went_bank_house_bank_for_nothing_comes_out_only_on_a_fresh_yes(self):
        self.assertEqual(self.bank_stack(1200, True), '20 bank')               # a 20-minute-old yes: it waits
        self.assertEqual(self.bank_stack(300, True), '20 sell')                # one the house still reuses

    def test_the_banks_stacks_follow_the_bags_rules(self):
        # BANK-09: the same things, one character's in the bags, the other's in the bank, get the same ends
        self.run_lua("""
            T.price('2589', {low7 = 100, v = 500})
            T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})
            T.s:set('iteminfo', '2488', {name = 'Gladius', quality = 1, sell = 100, class = 2, sub = 7})
            T.price('2488', {low7 = 5000})
            T.s:set('iteminfo', '8004', {name = 'Odd Stone', quality = 1, sell = 90, class = 7, stack = 20})
            T.price('8004', {low7 = 100, v = 500})
            T.record('8004', {streak = 3, ask = 100})
            local list = {{'2589', 20}, {'90201', 3}, {'2488', 1}, {'8004', 5}, {'9100', 1, true}}
            T.who('A', 0, list); T.who('B', 0, {}, list); T.plan()
        """)
        for slot in range(1, 6):
            self.assertEqual(self.parts(f'B-R|bank|0|{slot}'), self.parts(f'A-R|bags|0|{slot}'), f'slot {slot}')
        self.assertEqual(self.parts('B-R|bank|0|1'), '20 sell')
        self.assertEqual(self.parts('B-R|bank|0|2'), '3 vendor')
        self.assertEqual(self.parts('B-R|bank|0|4'), '5 vendor')               # the house gave up on it (AH-12)

    def test_a_white_stack_under_the_junk_limit_is_still_junk(self):
        self.run_lua("T.price('2589', {low7 = 100, v = 500}); T.who('A', 100000, {{'2589', 2}}); T.plan()")
        self.assertEqual(self.parts(), '2 vendor')                          # 1s 90c under the 5s junk limit
        self.run_lua("T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true}); T.plan()")
        self.assertEqual(self.parts(), '2 vendor')                          # even with the house's yes


class BuyTests(HouseRuleCase):
    def setUp(self):
        super().setUp()
        self.run_lua(NEED)

    def test_a_need_is_bought_at_the_house_on_its_usual_price(self):
        self.run_lua("T.price('2840', {low7 = 50, v = 500}); T.who('A', 1000, {}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'house')
        self.assertEqual(self.ev('T.p.wants[1].sources[1].cost'), 250)
        self.assertTrue(self.ev('T.p.wants[1].sources[1].guess'))           # CITY-21: no trip on it from far

    def test_a_check_within_the_hour_prices_the_buy_from_its_listings_up_to_15_percent(self):
        self.run_lua("""
            T.price('2840', {low7 = 50, v = 500})
            T.check('2840', {levels = {{price = 45, qty = 3}, {price = 55, qty = 5}, {price = 60, qty = 10}}, low = 45, commodity = true})
            T.who('A', 1000, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].sources[1].cost'), 3 * 45 + 2 * 55)
        self.assertIsNone(self.ev('T.p.wants[1].sources[1].guess'))         # the house's own check
        self.run_lua("T.needCount = 10; T.plan()")
        self.assertEqual(self.ev('T.p.wants[1].sources[1].count'), 8)       # 60c is over the 57c limit
        self.assertEqual(self.ev('T.p.wants[1].status'), 'acquire')

    def test_none_at_its_price_means_no_trip_back_for_a_day(self):
        self.run_lua("""
            T.price('2840', {low7 = 50, v = 500})
            T.check('2840', {at = T.now - 7200, levels = {{price = 80, qty = 10}}, low = 80, commodity = true})
            T.who('A', 1000, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')
        self.run_lua("T.check('2840', {at = T.now - 2 * 86400, levels = {{price = 80, qty = 10}}, low = 80, commodity = true}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'house')

    def test_the_15_percent_sits_on_the_normal_price_never_under_the_usual(self):
        # AH-43a (11-18, asked: "Normal price"): Silverleaf usual 14c, normal 15c, 17c at the house
        self.run_lua("""
            T.price('2840', {low7 = 14, normal = 15, v = 500})
            T.check('2840', {levels = {{price = 17, qty = 40}}, low = 17, commodity = true})
            T.who('A', 1000, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.source(1)'), 'house')                   # 15c x 1.15 = 17c: bought
        self.assertEqual(self.ev('T.p.wants[1].sources[1].cost'), 5 * 17)
        # Peacebloom: usual 33c over a normal of 29c: the limit stays on the usual (37c), 55c waits
        self.run_lua("""
            T.price('2840', {low7 = 33, normal = 29, v = 500})
            T.check('2840', {levels = {{price = 55, qty = 40}}, low = 55, commodity = true})
            T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')
        self.assertEqual(self.ev("NS.HouseRules.buyLimit(T.ctx and T.ctx() or NS.Rules.context(T.s:view(), 'A', 'A', {id = 'X'}), '2840')"), 37)

    def test_a_quote_over_the_limit_stands_for_the_check(self):
        self.run_lua("""
            T.price('2840', {low7 = 50, v = 500})
            T.check('2840', {levels = {{price = 45, qty = 10}}, low = 45, commodity = true, quoted = {unit = 70, qty = 5}})
            T.who('A', 1000, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')

    def test_a_rarely_sold_item_is_never_bought_on_a_guess(self):
        self.run_lua("T.price('2840', {low7 = 50, v = 2}); T.who('A', 1000, {}); T.plan()")
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')

    def test_a_recipe_may_cost_twice_its_usual(self):
        self.run_lua("""
            T.needItem, T.needCount = '95003', 1
            T.price('95003', {low7 = 1000, v = 500})
            T.check('95003', {levels = {{price = 1900, qty = 1}}, low = 1900, commodity = false})
            T.who('A', 5000, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.source(1)'), 'house')
        self.assertEqual(self.ev('T.p.wants[1].sources[1].cost'), 1900)

    def test_a_buy_passed_this_visit_is_not_offered_again(self):
        self.run_lua("""
            T.price('2840', {low7 = 50, v = 500})
            T.who('A', 1000, {})
            T.s:set('houseVisit', 'A-R', {passed = {['2840'] = {kind = 'buy', why = 'refused twice'}}})
            T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')

    def test_bind_on_pickup_is_never_bought(self):
        self.run_lua("T.needItem = '9100'; T.price('9100', {low7 = 50, v = 500}); T.who('A', 1000, {}); T.plan()")
        self.assertEqual(self.ev('T.p.wants[1].status'), 'short')

    def test_nothing_is_bought_during_a_reset(self):
        # AH-18
        self.run_lua("""
            T.price('2840', {low7 = 50, v = 500})
            T.s:set('houseReset', 'M|2840', {at = T.now - 60, usual = 50, wall = 200})
            T.who('A', 1000, {}); T.plan()
        """)
        self.assertNotIn('house', self.ev('T.source(1)'))

    def test_at_the_same_price_a_vendor_wins_over_the_house(self):
        # 11-16: 9 Coarse Thread at 10c each from the house or a vendor went to the house (by name)
        self.run_lua("""
            NS.Rules.add{id = 'T-SELLER', title = 'a vendor sells it', source = function(ctx, w)
                ctx:offer{kind = 'vendor', npc = 1, item = w.items[1], count = w.unmet, cost = 10 * w.unmet} end}
            T.price('2840', {low7 = 10, v = 500})
            T.check('2840', {levels = {{price = 10, qty = 50}}, low = 10, commodity = true})
            T.who('A', 1000, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.source(1)'), 'vendor')

    def test_a_buy_waits_for_gold(self):
        self.run_lua("T.price('2840', {low7 = 50, v = 500}); T.who('A', 100, {}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'house waiting')


class WorthTests(HouseRuleCase):
    def test_reliable_worth_sells_once_a_day_capped_at_todays_cheapest(self):
        self.run_lua("T.price('2589', {low7 = 100, v = 500, lastday = 90}); T.who('A', 0, {})")
        self.assertEqual(self.ev("T.ctx():worth('2589')"), 90)
        self.run_lua("T.check('2589', {levels = {{price = 80, qty = 5}}, low = 80, commodity = true})")
        self.assertEqual(self.ev("T.ctx():worth('2589')"), 80)
        self.run_lua("T.price('2589', {low7 = 100, v = 3})")                  # under one a day
        self.assertEqual(self.ev("T.ctx():worth('2589')"), 0)
        self.run_lua("T.price('2589', {low7 = 100})")                         # sales unknown
        self.assertEqual(self.ev("T.ctx():worth('2589')"), 0)
        self.run_lua("T.price('2589', {low7 = 6000 * 10000, v = 500})")       # over 5,000g
        self.assertEqual(self.ev("T.ctx():worth('2589')"), 0)

    def test_a_held_item_is_worth_the_vendor_price_when_the_vendor_wins(self):
        self.run_lua("NS.HouseRules.BUSY_OVER = 0")
        self.run_lua("""
            T.s:set('iteminfo', '8003', {name = 'Heavy Thing', quality = 1, sell = 90, class = 7, stack = 20})
            T.price('8003', {low7 = 100, v = 500}); T.who('A', 0, {})
        """)
        self.assertEqual(self.ev("T.ctx():heldWorth('8003', 10)"), 900)
        self.run_lua("T.price('2589', {low7 = 100, v = 500}); T.check('2589', {levels = {{price = 110, qty = 40}}, low = 110, commodity = true})")
        self.assertEqual(self.ev("T.ctx():heldWorth('2589', 20)"), 2012)


class StuckTests(HouseRuleCase):
    """AH-26, with AH-15 (never loosened): a stuck listing is cancelled and relisted at the highest price that
    clears in 8 h. Cheap Dust: 96 sold a day, 2 an hour trusted (AH-09); our 5 listed at 11s 50c."""
    def setUp(self):
        super().setUp()
        self.run_lua("""
            T.price('8000', {low7 = 1000, v = 400})
            T.check('8000', {levels = {{price = 1000, qty = 10}, {price = 1050, qty = 30}, {price = 1100, qty = 5}},
                low = 1000, mine = 5, commodity = true})
            T.who('A', 0, {})
            function T.stuck(l)
                local c = T.ctx()
                T.d = NS.HouseRules.stuck(c, l, c:houseCheck(l.item, NS.HouseRules.REUSE))
                return T.d
            end
        """)

    def stuck(self, age=10, left=14, deposit=6, unit=1150, qty=5):
        self.run_lua(f"T.stuck({{item = '8000', qty = {qty}, unit = {unit}, age = {age}, left = {left}, deposit = {deposit}}})")
        return self.ev('T.d.code')

    def test_stuck_behind_cheaper_stock_it_is_cancelled_at_the_highest_price_that_clears_in_8_hours(self):
        # 45 cheaper ahead with 14 h left sells 35 at most; 10 at 10s and 30 at 10s 50c clear with ours in 8 h
        self.assertEqual(self.stuck(), 'stuck')
        self.assertEqual(self.ev('T.d.action'), 'cancel')
        self.assertEqual(self.ev('T.d.target'), 1050)
        self.assertEqual(self.ev('T.d.ahead'), 45)
        self.assertEqual(self.ev('T.d.why'), 'stuck behind 45 cheaper with 14 h left: relisted at 10s 50c, which sells within 8 hours')

    def test_not_in_its_first_6_hours(self):
        self.assertEqual(self.stuck(age=5.9), 'young')
        self.assertEqual(self.ev('T.d.action'), 'run')

    def test_not_when_the_deposit_is_over_20_percent_of_its_worth(self):
        # AH-26 (11-17, AH-15 asked him: "Up to 20%"; his deposits run 5-46% of worth, so 2% never relisted)
        self.assertEqual(self.stuck(deposit=1151), 'deposit')                  # 20% of 57s 50c is 11s 50c
        self.assertIn('over 20% of its worth', self.ev('T.d.why'))
        self.assertEqual(self.stuck(deposit=1150), 'stuck')
        self.assertEqual(self.stuck(deposit=116), 'stuck')                     # was held at 2%

    def test_never_twice_in_24_hours(self):
        self.run_lua("T.record('8000', {cancelAt = T.now - 23 * 3600, cancels = 1, chainFirst = 1200})")
        self.assertEqual(self.stuck(), 'again')

    def test_never_after_2_cancels_in_a_row(self):
        self.run_lua("T.record('8000', {cancelAt = T.now - 30 * 3600, cancels = 2, chainFirst = 1150})")
        self.assertEqual(self.stuck(), 'chased')

    def test_never_more_than_15_percent_under_the_first_price(self):
        # the chain started at 12s 50c: 10s 63c at the lowest, so 10s 50c is too far down
        self.run_lua("T.record('8000', {cancelAt = T.now - 30 * 3600, cancels = 1, chainFirst = 1250})")
        self.assertEqual(self.stuck(), 'floor')

    def test_never_under_the_floor(self):
        self.run_lua("T.price('8000', {low7 = 1400, v = 400})")                 # 80% of 14s is 11s 20c
        self.assertEqual(self.stuck(), 'floor')

    def test_one_that_sells_in_its_time_runs(self):
        self.assertEqual(self.stuck(left=20), 'sells')                          # 50 within 20 h x 2 x 1.25

    def test_with_nothing_cheaper_that_clears_it_runs(self):
        # 40 at the cheapest price: nothing sells them within 8 h, so a relist only pays the deposit again
        self.assertEqual(self.stuck(unit=1000, qty=40, deposit=6), 'nohelp')

    def test_unknown_sales_speed_or_a_listing_not_ours_runs(self):
        self.run_lua("T.price('8000', {low7 = 1000})")
        self.assertEqual(self.stuck(), 'unknown')
        self.run_lua("T.price('8000', {low7 = 1000, v = 400}); T.stuck({item = '8000', qty = 5, unit = 1150, left = 14})")
        self.assertEqual(self.ev('T.d.code'), 'unknown')                        # no age: not posted by the addon

    def test_with_no_live_check_it_waits_for_one(self):
        self.run_lua("T.check('8000', {at = T.now - 1000, levels = {}, commodity = true})")
        self.assertEqual(self.stuck(), 'unchecked')

    def test_the_relist_asks_the_price_that_clears_not_the_premium(self):
        self.run_lua("""
            T.check('8000', {levels = {{price = 1100, qty = 4}, {price = 1200, qty = 30}}, low = 1100, commodity = true})
        """)
        self.assertEqual(self.ev("T.quote('8000', 5).unit"), 1150)              # AH-07: 115% first
        self.run_lua("T.record('8000', {cancels = 1, chainFirst = 1150, cancelAt = T.now - 3600, relist = {stuck = 1150, target = 1100}})")
        self.assertEqual(self.ev("T.quote('8000', 5).unit"), 1100)
        self.assertEqual(self.ev("T.q.code"), 'relist')

    def test_the_relist_never_goes_more_than_15_percent_under_the_first_price(self):
        self.run_lua("""
            T.check('8000', {levels = {{price = 900, qty = 4}, {price = 1200, qty = 30}}, low = 900, commodity = true})
            T.record('8000', {cancels = 1, chainFirst = 1150, relist = {stuck = 1150, target = 900}})
        """)
        self.assertEqual(self.ev("T.quote('8000', 5).unit"), 978)               # 85% of 11s 50c, up


# ---------------------------------------------------------------------------------------------------
# The game side, in the mock client.

GAME_HELPERS = f"""
T = {{}}
function T.answer()
    local q = NS2.House.query
    if not q then return false end
    if M.itemResults[q.id] then M.fire('ITEM_SEARCH_RESULTS_UPDATED', {{itemID = q.id}})
    else M.fire('COMMODITY_SEARCH_RESULTS_UPDATED', q.id) end
    return true
end
function T.checkAll()
    for _ = 1, 40 do
        if not T.answer() and #NS2.House.queue == 0 then break end
        M.advance(0.3)
    end
    M.advance(0.6)
end
function T.fact(kind, key) local r = ArthasForever2DB.facts[kind] and ArthasForever2DB.facts[kind][key]; return r and r.v end
function T.check(item) return T.fact('houseCheck', '{MARKET}|' .. item) end
-- AH-64: a failure is the visit's note (said in one line at closing), the rest is chat
function T.said()
    local o = {{table.concat(M.printed, '\\n')}}
    for _, n in ipairs(NS2.House.visitNotes or {{}}) do o[#o + 1] = n.full end
    return table.concat(o, '\\n')
end
function T.chat() return table.concat(M.printed, '\\n') end
function T.sellRow(item, slot, count)
    return {{id = 'house|house-sell', kind = 'house-sell', title = 'Post',
        steps = {{{{stack = '{KEY}|bags|0|' .. slot, item = item, count = count, from = 'bags', bag = 0, slot = slot}}}}}}
end
function T.buyRow(item, count)
    return {{id = 'house|house-buy:' .. item, kind = 'house-buy', title = 'Buy',
        steps = {{{{item = item, count = count, name = item}}}}}}
end
function T.label(row) local text, state = NS2.House.label(row); return text .. ' [' .. state .. ']' end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GameCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(GAME_HELPERS)

    def login(self, before=''):
        self.lua.execute(f"""
            M.mapID = 1453
            M.items[95003] = {{name = 'Pattern: Red Linen Robe', sell = 100, class = 9, stack = 1, q = 2}}
            ArthasForever2Data = {{prices = {{['{MARKET}'] = {{
                ['2589'] = {{low7 = 100, v = 500}}, ['2840'] = {{low7 = 50, v = 500}},
                ['4306'] = {{low7 = 200, v = 500}}, ['95003'] = {{low7 = 4000, v = 500}}}}}}}}
        """ + before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
        """)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def need(self, item, count):
        self.run_lua(f"""
            NS2.Rules.add{{id = 'T-NEED', title = 'for the test', wants = function(ctx)
                ctx:want{{item = '{item}', count = {count}, tier = 'gear', why = 'for the test'}} end}}
            NS2.Readers.readInfo({item}); M.settle()
        """)

    def open_house(self):
        self.run_lua("M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.3)")


class CheckTests(GameCase):
    def test_every_check_runs_first_one_at_a_time_bags_then_buys_then_bank(self):
        self.login('M.give(2589, 20)')
        self.need(2840, 5)
        self.run_lua(f"""
            NS2.store:set('bank', '{KEY}', {{[-1] = {{size = 24, family = 0, items = {{[1] = {{item = '4306', count = 10}}}}}}}})
            NS2.Readers.readInfo(4306); M.settle()
        """)
        self.open_house()
        self.assertEqual(list(self.ev('M.searches').values()), [2589])         # one at a time
        self.assertEqual(self.ev("T.label({kind = 'house-sell', steps = {}})"), 'Checking prices at the house... 3 left [busy]')
        self.run_lua("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}, {unitPrice = 120, quantity = 5, containsOwnerItem = true}}")
        self.run_lua('T.checkAll()')
        self.assertEqual(list(self.ev('M.searches').values()), [2589, 2840, 4306])
        self.assertEqual(self.ev('NS2.House.checksLeft()'), 0)

    # DATA-02a (11-17: "all scans are valuable and count"): the visit's searches go to the desktop as a scan
    SCANS = 'ArthasForever2DB.scans.scans'

    def visit(self, results):
        self.open_house()
        self.run_lua(results + "; T.checkAll()")

    def test_a_visits_searches_are_one_partial_scan_when_the_house_closes(self):
        self.login('M.give(2589, 20)')
        self.visit("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}, {unitPrice = 120, quantity = 5, containsOwnerItem = true}}")
        self.assertEqual(self.ev(f'#{self.SCANS}'), 0)                          # written when the house closes
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED')")
        sc = f'{self.SCANS}[1]'
        self.assertTrue(self.ev(f'{sc}.checks'))
        self.assertTrue(self.ev(f'{sc}.partial'))
        self.assertTrue(self.ev(f'{sc}.id').endswith(':checks'))
        self.assertEqual(self.ev(f'{sc}.market'), MARKET)
        self.assertEqual(list(self.ev(f'{sc}.rows').values()), ['2589,40,4400,0,0,0,0', '2589,5,600,0,0,0,1'])

    def test_searched_twice_the_newest_answer_is_kept(self):
        self.login('M.give(2589, 20)')
        self.visit("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}")
        self.run_lua("M.commodityResults[2589] = {{unitPrice = 150, quantity = 2}}; NS2.House.searchNow('2589', 'sell'); T.checkAll()")
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED')")
        self.assertEqual(list(self.ev(f'{self.SCANS}[1].rows').values()), ['2589,2,300,0,0,0,0'])

    def test_a_check_scan_keeps_over_a_minute_from_a_full_scan(self):
        # the server keeps one scan a contributor a minute
        self.login('M.give(2589, 20)')
        self.visit("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}")
        self.run_lua(f"table.insert({self.SCANS}, {{id = 'full', market = '{MARKET}', at = M.server, n = 1, rows = {{}}}})")
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED')")
        self.assertEqual(self.ev(f'{self.SCANS}[2].at'), self.ev('M.server') - 61)

    def test_two_visits_a_minute_apart_are_one_scan(self):
        self.login('M.give(2589, 20)')
        self.visit("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}")
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.advance(20)")
        self.run_lua("NS2.House.recordCheck('2840', {rows = {{price = 50, qty = 10}}}); NS2.House.flushChecks()")
        self.assertEqual(self.ev(f'#{self.SCANS}'), 1)
        self.assertEqual(list(self.ev(f'{self.SCANS}[1].rows').values()), ['2589,40,4400,0,0,0,0', '2840,10,500,0,0,0,0'])

    def test_check_scans_never_push_out_a_full_scan_nor_ask_for_a_reload(self):
        self.login()
        self.run_lua(f"""
            local S = NS2.Scan
            for i = 1, 2 do table.insert({self.SCANS}, {{id = 'f' .. i, market = '{MARKET}', at = M.server - i * 1000, n = 1, rows = {{}}}}) end
            for i = 1, 3 do table.insert({self.SCANS}, {{id = 'c' .. i, market = '{MARKET}', at = M.server - i * 100, n = 1, rows = {{}},
                checks = true, partial = true}}) end
            S.prune()
            T.told = {{}}
            S.tell = function(kind) T.told[#T.told + 1] = kind end
            for _, sc in ipairs({self.SCANS}) do sc.announced = sc.checks and nil or true end
            S.announceData()
        """)
        self.assertEqual(self.ev(f'#{self.SCANS}'), 5)
        self.assertEqual(self.ev('#T.told'), 0)                                    # no "DATA", no reload asked

    def test_every_answer_is_saved_as_the_newest_price(self):
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("""
            M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}, {unitPrice = 125, quantity = 5},
                {unitPrice = 120, quantity = 5, containsOwnerItem = true}}
            T.checkAll()
        """)
        self.assertEqual(self.ev("T.check('2589').low"), 110)
        self.assertEqual(self.ev("T.check('2589').count"), 45)                  # ours left out
        self.assertEqual(self.ev("T.check('2589').mine"), 5)
        self.assertTrue(self.ev("T.check('2589').commodity"))
        self.assertEqual(self.ev("T.check('2589').deposit[3]"), 10)            # the house's own figure
        self.assertEqual(self.ev(f"T.fact('house', '{MARKET}').floor.value"), 1)   # under 1s: the minimum dropped

    def test_a_check_is_reused_for_15_minutes(self):
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}; T.checkAll()")
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.searches = {}; M.advance(600); M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.5)")
        self.assertEqual(self.ev('#M.searches'), 0)
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.advance(400); M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.5)")
        self.assertEqual(self.ev('#M.searches'), 1)

    def test_a_mail_only_want_is_never_searched(self):
        # AH-27a (11-22, Idlewood's check list of eleven foods trickling down from another character)
        self.login()
        self.run_lua("""
            NS2.Rules.add{id = 'T-DOWN', title = 'trickle-down', wants = function(ctx)
                ctx:want{item = '2840', count = 5, tier = 'ahead', onlyMail = true, why = 'Buff food another character has outgrown'} end}
            NS2.Readers.readInfo(2840); M.settle(); M.searches = {}""")
        self.open_house()
        self.run_lua('M.advance(3)')
        self.assertNotIn(2840, list(self.ev('M.searches').values()))

    def test_a_commodity_buy_check_is_reused_for_the_hour(self):
        # AH-30a (11-22: "can we make this shorter"; "go ahead with whatever you recommend")
        self.login()
        self.need(2840, 5)
        self.open_house()
        self.run_lua("M.commodityResults[2840] = {{unitPrice = 52, quantity = 40}}; T.checkAll()")
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.searches = {}; M.advance(1800); M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.5)")
        self.assertEqual(self.ev('#M.searches'), 0)                              # half an hour on: not again
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.advance(1900); M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.5)")
        self.assertEqual(self.ev('#M.searches'), 1)                              # past the hour: searched

    def test_an_unanswered_search_is_sent_again_then_left_for_the_visit(self):
        self.login('M.give(2589, 20); M.give(4306, 5)')
        self.open_house()
        self.run_lua('M.advance(10.3)')                                         # AH-65: 10 s (was 5)
        self.assertEqual(list(self.ev('M.searches').values())[:2], [2589, 2589])
        self.run_lua('M.advance(22)')
        self.assertEqual(self.ev("NS2.House.isPassed('sell', '2589').why"), 'the house gave no answer')
        self.assertEqual(self.ev('M.searches[4]'), 4306)                       # the next one goes

    def test_an_answer_naming_no_item_counts_when_a_list_is_filled(self):
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("""
            M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}
            M.fire('AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED')
        """)
        self.assertEqual(self.ev("T.check('2589').low"), 110)

    def test_searches_wait_for_the_throttle_but_not_for_ever(self):
        self.login('M.give(2589, 20)')
        self.run_lua('C_AuctionHouse.IsThrottledMessageSystemReady = function() return false end')
        self.open_house()
        self.run_lua('M.advance(1.5)')
        self.assertEqual(self.ev('#M.searches'), 0)
        self.run_lua('M.advance(2)')
        self.assertEqual(self.ev('#M.searches'), 1)

    def test_his_own_use_of_the_house_window_pauses_the_addon_8_seconds(self):
        self.login('M.give(2589, 20)')
        self.run_lua("""
            debugstack = function() return 'Interface/AddOns/Blizzard_AuctionHouseUI/Blizzard_AuctionHouseFrame.lua:120' end
            C_AuctionHouse.SendSearchQuery({itemID = 1}, {}, true)
            debugstack = nil
            M.searches = {}
        """)
        self.open_house()
        self.run_lua('M.advance(3)')
        self.assertEqual(self.ev('#M.searches'), 0)
        self.run_lua('M.advance(5)')
        self.assertEqual(self.ev('#M.searches'), 1)

    def test_other_rolls_are_not_competitors(self):
        self.login("""
            M.items[727] = {name = 'Notched Shortsword', sell = 50, class = 2, cls = 2, q = 2, ilvl = 8, stack = 1, rolls = {[12759] = 'of the Monkey', [12760] = 'of the Bear'}}
            M.give(727, 1, 0, 12759)
        """)
        self.open_house()
        self.run_lua("""
            M.itemResults[727] = {
                {auctionID = 1, buyoutAmount = 900, quantity = 1, itemLink = M.link(727, 12760)},
                {auctionID = 2, buyoutAmount = 1500, quantity = 1, itemLink = M.link(727, 12759)}}
            T.checkAll()
        """)
        self.assertEqual(self.ev("T.check('727:12759').low"), 1500)
        self.assertFalse(self.ev("T.check('727:12759').commodity"))

    def test_a_row_of_like_auctions_prices_each_one(self):
        self.login("M.give(95003, 1)")
        self.open_house()
        self.run_lua("M.itemResults[95003] = {{auctionID = 1, buyoutAmount = 400, quantity = 12}}; T.checkAll()")
        self.assertEqual(self.ev("T.check('95003').low"), 400)


class PostTests(GameCase):
    def ready(self, before=''):
        self.login('M.give(2589, 20)' + before)
        self.run_lua('M.printed = {}')
        self.open_house()
        self.run_lua("""
            M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}
            T.checkAll()
            T.row = T.sellRow('2589', 1, 20)
            C_AuctionHouse.ConfirmPostCommodity = function(...) M.confirmedPosts = (M.confirmedPosts or 0) + 1; M.confirmArgs = {...} end
        """)

    def test_the_post_button_says_the_price_each_and_the_total(self):
        self.ready()
        self.assertEqual(self.ev("NS2.plan.stacks['%s|bags|0|1'].parts[1].fate" % KEY), 'sell')
        self.assertEqual(self.ev('T.label(T.row)'), 'Post 20 Linen Cloth: 1s 15c each, 23s [ready]')

    def test_one_press_posts_what_the_bags_hold_and_the_house_confirms_it(self):
        self.ready()
        self.assertEqual(self.ev('(NS2.House.press(T.row))'), 'acting')
        self.assertEqual(list(self.ev('M.posts[1]').values()), [0, 1, 3, 20, 115])
        self.assertEqual(self.ev('M.confirmedPosts'), 1)                       # Post* answered true: confirmed in the press
        self.assertTrue(self.ev('T.label(T.row)').startswith('Waiting for the house: '))   # AH-65: names what
        self.run_lua("M.fire('AUCTION_HOUSE_AUCTION_CREATED', 77)")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Posted 20 Linen Cloth at 1s 15c each.', self.ev('T.said()'))
        self.assertEqual(self.ev(f"T.fact('house', '{MARKET}').listings[1].count"), 20)
        self.assertEqual(self.ev(f"T.fact('houseRecord', '{MARKET}|2589').ask"), 115)
        self.assertEqual(self.ev("T.check('2589').mine"), 20)

    def test_a_deposit_the_purse_cannot_pay_leaves_it_for_this_visit(self):
        self.ready('; M.money = 5')
        self.assertEqual(self.ev('T.label(T.row)'), 'Nothing to post now [grey]')
        self.assertEqual(self.ev('#M.posts'), 0)
        self.assertIn('the deposit is 10c and you have 5c; left for this visit', self.ev('T.said()'))
        self.run_lua('M.settle()')
        self.assertEqual(self.ev("NS2.plan.stacks['%s|bags|0|1'].parts[1].fate" % KEY), 'bank')

    def test_a_refusal_during_the_post_leaves_it_at_once(self):
        self.ready()
        self.run_lua("""
            C_AuctionHouse.PostCommodity = function() M.fire('UI_ERROR_MESSAGE', 0, 'Not enough items'); return false end
            NS2.House.press(T.row)
        """)
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Linen Cloth was not posted (Not enough items); left for this visit.', self.ev('T.said()'))
        self.assertEqual(self.ev("NS2.House.isPassed('sell', '2589').why"), 'Not enough items')

    def test_a_refusal_counts_once_a_visit_and_two_visits_give_the_house_up(self):
        # AH-21a (11-17: "bank > AH > bank when nothing changed in my inventory")
        self.ready()
        self.run_lua("NS2.House.press(T.row); M.fire('AUCTION_HOUSE_SHOW_ERROR', 99); M.advance(0.5)")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Linen Cloth was not posted (the house refused it: error 99); left for this visit.', self.ev('T.said()'))
        self.assertEqual(self.ev(f"T.fact('houseRecord', '{MARKET}|2589').refused"), 1)
        # the next visit
        self.run_lua(f"""
            NS2.store:set('houseVisit', '{KEY}', {{}}); M.settle(); M.printed = {{}}
            T.row = T.sellRow('2589', 1, 20)
            NS2.House.press(T.row); M.fire('AUCTION_HOUSE_SHOW_ERROR', 99); M.advance(0.5)
        """)
        self.assertIn('refused it on 2 visits running, so it goes to a vendor', self.ev('T.said()'))
        self.assertEqual(self.ev(f"T.fact('houseRecord', '{MARKET}|2589').refused"), 2)

    def test_a_refusal_that_stays_gives_the_house_up_at_once(self):
        self.ready('; Enum = Enum or {}; Enum.AuctionHouseError = {NotEnoughMoney = 0, RepairItem = 13}')
        self.run_lua("NS2.House.press(T.row); M.fire('AUCTION_HOUSE_SHOW_ERROR', 13); M.advance(0.5)")
        self.assertIn('(the house refused it: it must be repaired first): the house refused it on 2 visits running', self.ev('T.said()'))

    def test_under_its_floor_counts_once_a_visit_and_a_post_starts_again(self):
        # AH-12a (11-17): counted at the visit's end, once a visit
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("M.commodityResults[2589] = {{unitPrice = 40, quantity = 40}}; T.checkAll()")
        rec = f"(T.fact('houseRecord', '{MARKET}|2589') or {{}}).underFloor"
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.settle()")
        self.assertEqual(self.ev(rec), 1)
        self.open_house()
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.settle()")
        self.assertEqual(self.ev(rec), 1)                                          # the same visit: once
        self.run_lua(f"NS2.House.recordListing({{key = '2589', n = 20, unit = 110, deposit = 100, duration = 3, name = 'Linen Cloth'}})")
        self.assertIsNone(self.ev(rec))                                            # posted: the count starts again

    def test_a_short_purse_never_counts_as_a_refusal(self):
        self.ready('; Enum = Enum or {}; Enum.AuctionHouseError = {NotEnoughMoney = 0, RepairItem = 13}')
        self.run_lua("NS2.House.press(T.row); M.fire('AUCTION_HOUSE_SHOW_ERROR', 0); M.advance(0.5)")
        self.assertIsNone(self.ev(f"(T.fact('houseRecord', '{MARKET}|2589') or {{}}).refused"))

    def test_no_answer_in_8_seconds_leaves_it_for_this_visit(self):
        self.ready()
        self.run_lua('NS2.House.press(T.row); M.advance(8.5)')
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('not posted (no answer from the house)', self.ev('T.said()'))

    def test_when_the_house_asks_to_confirm_the_next_press_confirms(self):
        self.ready()
        self.run_lua("""
            C_AuctionHouse.PostCommodity = function(...) M.posts[#M.posts + 1] = {...}; return false end
            NS2.House.press(T.row)
            M.fire('AUCTION_HOUSE_POST_WARNING')
        """)
        self.assertEqual(self.ev('T.label(T.row)'), 'Confirm 20 Linen Cloth: 1s 15c each [ready]')
        self.assertIsNone(self.ev('M.confirmedPosts'))
        self.run_lua('NS2.House.press(T.row)')
        self.assertEqual(self.ev('M.confirmedPosts'), 1)
        self.assertEqual(self.ev('M.confirmArgs[4]'), 115)
        self.run_lua("M.fire('AUCTION_HOUSE_AUCTION_CREATED', 77)")
        self.assertIn('Posted 20 Linen Cloth', self.ev('T.said()'))

    def test_only_the_spare_copy_is_posted_never_the_one_kept(self):
        self.login("""
            M.items[7000] = {name = 'Jagged Sword', sell = 500, class = 2, cls = 2, q = 2, ilvl = 20, stack = 1}
            M.bags[0][1] = {itemID = 7000, count = 1}; M.bags[0][2] = {itemID = 7000, count = 1}
            NS2.Rules.add{id = 'T-WEAR', title = 'worn later', wants = function(ctx)
                ctx:keep{item = '7000', count = 1, tier = 'gear', where = 'bags'} end}
        """)
        self.open_house()
        self.run_lua("M.itemResults[7000] = {{auctionID = 1, buyoutAmount = 3000, quantity = 1}}; T.checkAll(); M.settle()")
        self.assertEqual(self.ev("NS2.House.sellCount('7000')"), 1)
        self.run_lua("""
            for _, r in ipairs(NS2.errands.rows) do if r.kind == 'house-sell' then T.row = r end end
        """)
        self.assertEqual(self.ev('T.label(T.row)'), 'Post 1 Jagged Sword: 30s each, 30s [ready]')   # matched, by item level
        self.run_lua("NS2.House.press(T.row); M.fire('AUCTION_HOUSE_AUCTION_CREATED', 9)")
        self.assertEqual(list(self.ev('M.posts[1]').values()), [0, 2, 3, 1, 3000, 2500])        # its own slot, a bid at 85%
        self.assertEqual(self.ev('T.label(T.row)'), 'Nothing to post now [grey]')
        self.run_lua('NS2.House.press(T.row)')
        self.assertEqual(self.ev('#M.posts'), 1)

    def test_a_house_row_away_from_the_house_only_points_the_way(self):
        self.login('M.give(2589, 20)')
        self.run_lua("T.row = T.sellRow('2589', 1, 20); T.row.title = 'Post Linen Cloth'")
        self.assertEqual(self.ev('T.label(T.row)'), 'Post Linen Cloth [ready]')
        self.assertEqual(self.ev('(NS2.House.press(T.row))'), 'away')
        self.assertEqual(self.ev('#M.posts'), 0)

    def test_the_plan_puts_a_post_row_at_the_house_stop(self):
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}; T.checkAll(); M.settle()")
        titles = [r for r in self.ev("(function() local o = {} for _, r in ipairs(NS2.errands.rows) do o[#o+1] = r.kind .. ':' .. r.title end return o end)()").values()]
        self.assertIn('house-sell:Post Linen Cloth', titles)


class BuyGameTests(GameCase):
    def ready(self):
        self.login()
        self.need(2840, 5)
        self.open_house()
        self.run_lua("""
            M.commodityResults[2840] = {{unitPrice = 48, quantity = 3}, {unitPrice = 52, quantity = 10}}
            T.checkAll(); M.settle()
            T.row = T.buyRow('2840', 5)
            M.printed = {}
            NS2.House.press(T.row)                    -- Q-SEC-02: on Forever the first press asks the price
        """)

    def test_a_buy_the_check_finds_too_dear_says_so(self):
        # AH-29a (11-17: Bronze Bars at 3x usual left the list and nothing said why)
        self.login()
        self.need(2840, 5)
        self.open_house()
        self.run_lua("M.printed = {}; M.commodityResults[2840] = {{unitPrice = 150, quantity = 40}}; T.checkAll(); M.settle()")
        self.assertIn('Copper Bar: 1s 50c each at the house now, usually 50c (your limit 57c): too dear, not bought.',
                      self.ev('T.said()'))

    def test_a_crafts_part_may_cost_a_few_copper_over_the_limit(self):
        # AH-43b (11-22, his partner's Clam Meat at 39c over a 37c limit: "6. yes"): 5c a unit over, the screen's check alike
        self.login()
        self.need(2840, 5)
        self.assertEqual(self.ev("NS2.HouseRules.buyLimit(NS2.House.ctx(), '2840')"), 57)
        self.assertEqual(self.ev("NS2.HouseRules.buyLimit(NS2.House.ctx(), '2840', true)"), 62)
        self.assertEqual(self.ev("NS2.House.buyPlan({steps = {{item = '2840', count = 5, rule = 'PROF-01'}}}).limit"), 62)
        self.assertEqual(self.ev("NS2.House.buyPlan({steps = {{item = '2840', count = 5, rule = 'T-NEED'}}}).limit"), 57)

    def test_a_buy_the_gold_cannot_make_is_checked_but_says_nothing(self):
        # AH-29b (11-18: Silverleaf, Peacebloom and Empty Vials "too dear" while Bumblewit's gold waited for level 26)
        self.login()
        self.run_lua("""
            NS2.Rules.add{id = 'T-NEED', title = 'for the test', wants = function(ctx)
                ctx:want{item = '2840', count = 5, tier = 'prof', noBuy = true, why = 'for the test'} end}
            NS2.Readers.readInfo(2840); M.settle()
        """)
        self.open_house()
        self.run_lua("M.printed = {}; M.commodityResults[2840] = {{unitPrice = 150, quantity = 40}}; T.checkAll(); M.settle()")
        self.assertIn(2840, list(self.ev('M.searches').values()))             # still checked: its price is learned
        self.assertNotIn('too dear', self.ev('T.said()'))

    def test_the_first_press_asks_the_price_and_the_next_buys(self):
        self.ready()
        self.assertEqual(list(self.ev('M.started').values()), [2840, 5])      # asked by his press (Q-SEC-02)
        self.assertTrue(self.ev('T.label(T.row)').startswith('Waiting for the house: '))   # AH-65: names what
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 50, 248)")
        self.assertEqual(self.ev('T.label(T.row)'), 'Buy 5 Copper Bar for 2s 48c [ready]')
        self.assertEqual(self.ev('(NS2.House.press(T.row))'), 'acting')
        self.assertEqual(list(self.ev('M.confirmed').values()), [2840, 5])

    def chained(self):
        # Q-SEC-04 (11-19, Ashgrove: "had to press some buttons at the auction house a bunch of times")
        self.login()
        self.run_lua("""
            NS2.Rules.add{id = 'T-NEED', title = 'for the test', wants = function(ctx)
                ctx:want{item = '2840', count = 5, tier = 'gear', why = 'for the test'}
                ctx:want{item = '2589', count = 10, tier = 'gear', why = 'for the test'} end}
            NS2.Readers.readInfo(2840); NS2.Readers.readInfo(2589); M.settle()
        """)
        self.open_house()
        self.run_lua("""
            M.commodityResults[2840] = {{unitPrice = 48, quantity = 3}, {unitPrice = 52, quantity = 10}}
            M.commodityResults[2589] = {{unitPrice = 100, quantity = 40}}
            T.checkAll(); M.settle()
            T.rows = {}
            for _, r in ipairs(NS2.errands.rows) do
                if r.kind == 'house-buy' then T.rows[#T.rows + 1] = r end
            end
            T.first, T.second = T.rows[1], T.rows[2]
            T.firstKey, T.secondKey = tostring(T.first.steps[1].item), tostring(T.second.steps[1].item)
            NS2.House.press(T.first)
        """)
        first = self.ev('T.firstKey')
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 50, 248)" if first == '2840' else
                     "M.fire('COMMODITY_PRICE_UPDATED', 100, 1000)")
        self.run_lua("M.cancelled = nil; M.started = nil; NS2.House.press(T.first)")
        return first

    def test_the_press_that_buys_asks_the_next_buys_price(self):
        first = self.chained()
        second = self.ev('T.secondKey')
        self.assertEqual(self.ev('M.confirmed[1]'), int(first))
        self.assertEqual(self.ev('M.started[1]'), int(second))                 # the same press asked the next price
        self.assertIsNone(self.ev('M.cancelled'))                               # Q-AH-29: no Cancel during the confirm
        self.run_lua("M.fire('COMMODITY_PURCHASE_SUCCEEDED')")
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 100, 1000)" if second == '2589' else
                     "M.fire('COMMODITY_PRICE_UPDATED', 50, 248)")
        self.assertIn('[ready]', self.ev('T.label(T.second)'))                  # its next press buys
        self.assertEqual(self.ev('(NS2.House.press(T.second))'), 'acting')
        self.assertEqual(self.ev('M.confirmed[1]'), int(second))

    def test_a_purchase_failing_right_after_a_chained_ask_stops_chaining_for_good(self):
        self.chained()
        self.run_lua("M.fire('COMMODITY_PURCHASE_FAILED'); M.settle()")
        self.assertTrue(self.ev("T.fact('houseQuirks', 'account').noChain"))
        self.assertIn('one price a press from now on', self.ev('T.said()'))
        self.assertIsNone(self.ev('NS2.House.quote'))
        self.run_lua("M.started = nil; NS2.House.chainedAt = nil; NS2.House.quoteNext({key = 'none', total = 0})")
        self.assertIsNone(self.ev('M.started'))

    def test_a_buy_is_recorded_as_the_rule_it_was_for(self):
        # CRATE-11a, BAG-34a (11-19: house buys were recorded with no rule, so a crate's bought fill never counted as its)
        self.ready()
        self.run_lua("T.row.steps[1].rule = 'T-NEED'; M.fire('COMMODITY_PRICE_UPDATED', 50, 248); NS2.House.press(T.row); M.fire('COMMODITY_PURCHASE_SUCCEEDED')")
        self.assertEqual(self.ev("T.fact('planBuys', '%s')['2840'].rule" % KEY), 'T-NEED')

    def test_a_win_is_held_at_once_on_its_way_by_mail(self):
        self.ready()
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 50, 248); NS2.House.press(T.row); M.fire('COMMODITY_PURCHASE_SUCCEEDED')")
        transit = f"T.fact('transit', '{KEY}')[1]"
        self.assertEqual(self.ev(f'{transit}.item'), '2840')
        self.assertEqual(self.ev(f'{transit}.count'), 5)
        self.assertEqual(self.ev(f'{transit}.how'), 'bought')
        self.assertIn('Bought 5 Copper Bar for 2s 48c. It arrives by mail.', self.ev('T.said()'))
        self.assertEqual(self.ev('T.label(T.row)'), 'Bought: counting it... [grey]')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev("(function() for _, w in ipairs(NS2.plan.wants) do if w.items[1] == '2840' then return w.status end end end)()"), 'move')          # counted: nothing more to buy
        kinds = list(self.ev("(function() local o = {} for _, r in ipairs(NS2.errands.rows) do o[#o+1] = r.kind end return o end)()").values())
        self.assertNotIn('house-buy', kinds)

    def test_a_buy_landing_in_the_bags_at_the_house_is_no_longer_on_its_way(self):
        self.ready()
        self.run_lua("""
            M.fire('COMMODITY_PRICE_UPDATED', 50, 248); NS2.House.press(T.row); M.fire('COMMODITY_PURCHASE_SUCCEEDED')
            M.give(2840, 5); M.bagChanged(); M.advance(0.5)
        """)
        self.assertEqual(self.ev(f"#T.fact('transit', '{KEY}')"), 0)
        self.assertEqual(self.ev("ArthasForever2DB.observed['Q-UNSURE-07'].v"), 'bags')

    def test_a_failure_is_one_line_at_closing_never_a_chat_line_each(self):
        # AH-64 (11-20: "just saw error after error in the chat message")
        self.ready()
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 70, 350)")
        self.assertNotIn('too dear', self.ev('T.chat()'))
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED')")
        self.assertIn('Not done at the house this visit (1): Copper Bar (too dear). Each row says why.', self.ev('T.chat()'))
        self.assertEqual(self.ev('#NS2.House.visitNotes'), 0)

    def test_a_price_over_the_limit_is_cancelled_before_anything_is_spent(self):
        self.ready()
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 70, 350)")
        self.assertTrue(self.ev('M.cancelled'))
        self.assertIsNone(self.ev('M.confirmed'))
        self.assertIn('Copper Bar: too dear. Cheapest 70c, usually 50c, your limit 57c (40% over usual). Next visit.', self.ev('T.said()'))
        self.assertEqual(self.ev('T.label(T.row)'), 'too dear: next visit [grey]')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev("(function() for _, w in ipairs(NS2.plan.wants) do if w.items[1] == '2840' then return w.status end end end)()"), 'short')   # the bars' want (BAG-12a's bags may come first)

    def test_two_price_asks_have_a_cancel_between_them(self):
        self.ready()
        self.run_lua("""
            T.log = {}
            C_AuctionHouse.StartCommoditiesPurchase = function(id, n) T.log[#T.log + 1] = 'start ' .. n end
            C_AuctionHouse.CancelCommoditiesPurchase = function() T.log[#T.log + 1] = 'cancel' end
            NS2.House.quote = nil
            NS2.House.requestQuote('2840', 5, 'press'); NS2.House.requestQuote('2840', 4, 'press')
        """)
        self.assertEqual(list(self.ev('T.log').values()), ['start 5', 'cancel', 'start 4'])

    def test_a_price_gone_twice_is_left_for_the_next_visit(self):
        self.ready()
        self.run_lua("""
            M.fire('COMMODITY_PRICE_UNAVAILABLE')
            NS2.House.press(T.row)                                           -- searched again
            T.answer(); M.advance(0.3)
            NS2.House.press(T.row)                                           -- priced again
            M.fire('COMMODITY_PRICE_UNAVAILABLE')
        """)
        self.assertEqual(self.ev("NS2.House.isPassed('buy', '2840').why"), 'the price shown is gone each time')

    def test_short_of_gold_the_buy_waits(self):
        self.ready()
        self.run_lua("M.fire('COMMODITY_PRICE_UPDATED', 50, 248); M.money = 100")
        self.assertEqual(self.ev('T.label(T.row)'), 'Not enough gold yet [grey]')
        self.assertIsNone(self.ev("NS2.House.isPassed('buy', '2840')"))


class BidTests(GameCase):
    def ready(self):
        self.login()
        self.need(95003, 1)
        self.open_house()
        self.run_lua("""
            M.itemResults[95003] = {{auctionID = 5, buyoutAmount = 4000, quantity = 1}, {auctionID = 8, buyoutAmount = 4200, quantity = 1}}
            T.checkAll(); M.settle()
            T.row = T.buyRow('95003', 1)
            M.printed = {}
        """)

    def test_a_bid_buys_the_cheapest_auction_at_the_limit(self):
        self.ready()
        self.assertEqual(self.ev('T.label(T.row)'), 'Buy 1 Pattern: Red Linen Robe for 40s [ready]')
        self.run_lua('NS2.House.press(T.row)')
        self.assertEqual(list(self.ev('M.bids[1]').values()), [5, 4000])

    def test_a_double_press_makes_one_bid(self):
        self.ready()
        self.run_lua('NS2.House.press(T.row); NS2.House.press(T.row)')
        self.assertEqual(self.ev('#M.bids'), 1)

    def test_an_error_then_you_won_counts_one_win(self):
        self.ready()
        self.run_lua("""
            NS2.House.press(T.row)
            M.fire('AUCTION_HOUSE_SHOW_ERROR', 3); M.advance(1)
            M.fire('CHAT_MSG_SYSTEM', 'You won an auction for Pattern: Red Linen Robe')
            M.fire('AUCTION_HOUSE_PURCHASE_COMPLETED', 5)
        """)
        self.assertEqual(self.ev(f"#T.fact('transit', '{KEY}')"), 1)
        self.assertIsNone(self.ev('NS2.Exec.busy'))

    def test_item_not_found_frees_the_button_and_the_next_buy_takes_the_next_auction(self):
        self.ready()
        self.run_lua("NS2.House.press(T.row); M.fire('UI_ERROR_MESSAGE', 0, 'Item not found'); M.advance(3.1)")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIsNone(self.ev(f"T.fact('transit', '{KEY}')"))
        self.run_lua('NS2.House.press(T.row)')
        self.assertEqual(list(self.ev('M.bids[2]').values()), [8, 4200])

    def test_a_late_win_after_the_bid_was_let_go_still_counts(self):
        self.ready()
        self.run_lua("""
            NS2.House.press(T.row); M.fire('UI_ERROR_MESSAGE', 0, 'Item not found'); M.advance(3.1)
            M.fire('CHAT_MSG_SYSTEM', 'You won an auction for Pattern: Red Linen Robe')
        """)
        self.assertEqual(self.ev(f"T.fact('transit', '{KEY}')[1].count"), 1)


STUCK = """
M.items[8000] = {name = 'Cheap Dust', sell = 2, class = 7, stack = 20}
ArthasForever2Data.prices['%(market)s']['8000'] = {low7 = 1000, v = 400}
C_AuctionHouse.CancelAuction = function(id) M.cancels = M.cancels or {}; M.cancels[#M.cancels + 1] = id end
"""
LISTED = """
NS2.Readers.readInfo(8000); M.settle()
NS2.store:set('house', '%(market)s', {listings = {{item = '8000', name = 'Cheap Dust', count = 5, unit = 1150,
    deposit = 6, duration = 3, at = M.server - 10 * 3600, auction = 501, char = '%(key)s'}}})
M.owned = {{auctionID = 501, itemKey = {itemID = 8000}, quantity = 5, buyoutAmount = 1150, status = 0, timeLeftSeconds = 14 * 3600}}
M.commodityResults[8000] = {{unitPrice = 1000, quantity = 10}, {unitPrice = 1050, quantity = 30}, {unitPrice = 1100, quantity = 5},
    {unitPrice = 1150, quantity = 5, containsOwnerItem = true}}
M.printed = {}
"""


class StuckGameTests(GameCase):
    """AH-26 in the mock: our own auctions read at the house (Q-AH-27), each one past its first 6 h searched
    live behind any press (AH-41), and a stuck one cancelled only by his press (Q-SEC-01, Q-SEC-02)."""
    def ready(self, before='', owned=True):
        self.login(STUCK % {'market': MARKET} + before)
        self.run_lua(LISTED % {'market': MARKET, 'key': KEY})
        self.open_house()
        if owned:
            self.run_lua("M.fire('OWNED_AUCTIONS_UPDATED'); M.advance(0.3); T.checkAll()")

    def cancel_row(self):
        self.run_lua("T.c = NS2.House.cancelRows()[1]")
        return self.ev('T.c')

    def test_a_stuck_listing_is_searched_then_offered_and_cancelled_only_by_his_press(self):
        self.ready()
        self.assertIn(8000, list(self.ev('M.searches').values()))               # the house's own check decides
        self.assertIsNotNone(self.cancel_row())
        self.assertEqual(self.ev('T.c.steps[1].target'), 1050)
        self.assertEqual(self.ev('table.concat({NS2.Act.label(T.c)}, " ")'), 'Cancel 5 Cheap Dust: stuck, relists at 10s 50c each ready')
        self.run_lua('M.advance(10)')
        self.assertIsNone(self.ev('M.cancels'))                                 # never from a timer (Q-SEC-01)
        self.assertEqual(self.ev('(NS2.Act.press(T.c))'), 'acting')
        self.assertEqual(list(self.ev('M.cancels').values()), [501])
        self.run_lua("M.fire('AUCTION_CANCELED', 501)")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Cancelled 5 Cheap Dust: it comes back by mail, and the next visit relists it at about 10s 50c each.',
                      self.ev('T.said()'))
        rec = f"T.fact('houseRecord', '{MARKET}|8000')"
        self.assertEqual(self.ev(f'{rec}.cancels'), 1)
        self.assertEqual(self.ev(f'{rec}.chainFirst'), 1150)
        self.assertEqual(self.ev(f'{rec}.relist.stuck'), 1150)
        transit = f"T.fact('transit', '{KEY}')[1]"
        self.assertEqual(self.ev(f'{transit}.how'), 'cancelled')               # held at once, on its way by mail
        self.assertEqual(self.ev(f'{transit}.count'), 5)
        self.assertEqual(self.ev(f"#T.fact('house', '{MARKET}').listings"), 0)
        self.assertIsNone(self.cancel_row())

    def test_its_rows_wait_after_the_posts_and_a_click_leaves_it_to_run(self):
        self.ready()
        self.run_lua("NS2.HouseTab.rows()")
        ids = [r.row.id for r in self.ev('NS2.HouseTab.state.rows').values()]
        self.assertEqual(ids, ['cancel|501'])
        self.assertEqual(self.ev('NS2.HouseTab.current().kind'), 'house-cancel')
        self.run_lua("NS2.HouseTab.click(1)")                                    # left to run: greyed in place
        self.assertEqual(self.ev('NS2.HouseTab.state.rows[1].row.id'), 'cancel|501')
        self.assertEqual(self.ev('NS2.HouseTab.state.rows[1].d.state'), 'grey')
        self.assertIsNone(self.ev('NS2.HouseTab.current()'))
        self.run_lua("NS2.HouseTab.click(1)")                                    # and back
        self.assertEqual(self.ev('NS2.HouseTab.current().kind'), 'house-cancel')

    def test_nothing_is_searched_behind_a_post_waiting_for_its_press(self):
        # AH-41 (11-13: the bank's checks ran one a second under a ready Post); AH-26: only when nothing else
        # waits to sell
        self.ready("M.give(2589, 20)", owned=False)
        self.run_lua("""
            M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}
            T.checkAll(); M.settle()
            M.fire('OWNED_AUCTIONS_UPDATED'); M.advance(3)
        """)
        self.assertNotIn(8000, list(self.ev('M.searches').values()))
        self.assertEqual(self.ev('#NS2.House.later'), 1)
        self.assertIsNone(self.cancel_row())
        self.run_lua("""
            for _, r in ipairs(NS2.errands.rows) do if r.kind == 'house-sell' then T.row = r end end
            NS2.House.press(T.row); M.fire('AUCTION_HOUSE_AUCTION_CREATED', 77)
            M.bags[0][1] = nil; M.bagChanged(); M.settle()
            T.checkAll()
        """)
        self.assertIn(8000, list(self.ev('M.searches').values()))               # the post done, it goes
        self.assertIsNotNone(self.cancel_row())

    def test_the_full_scan_waits_while_a_cancel_waits_for_his_press(self):
        # AH-33: the house's work is done only once nothing waits for his press (Game/Scan.lua asks H.idle)
        self.ready()
        self.run_lua("M.settle(); M.advance(5)")
        self.assertFalse(self.ev('NS2.Scan.houseIdle()'))
        self.run_lua("NS2.House.leave(501); M.advance(2)")
        self.assertTrue(self.ev('NS2.Scan.houseIdle()'))

    def test_a_cancel_the_house_does_not_answer_is_left_and_counts(self):
        self.ready()
        self.cancel_row()
        self.run_lua("NS2.Act.press(T.c); M.advance(8.5)")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('did not answer the cancel', self.ev('T.said()'))
        self.assertTrue(self.ev('NS2.House.isLeft(501)'))
        self.assertEqual(self.ev(f"T.fact('houseRecord', '{MARKET}|8000').cancels"), 1)   # it may have gone: never twice
        self.run_lua('NS2.Act.press(T.c)')
        self.assertEqual(self.ev('#M.cancels'), 1)

    def test_a_refused_cancel_is_left_to_run(self):
        self.ready()
        self.cancel_row()
        self.run_lua("NS2.Act.press(T.c); M.fire('UI_ERROR_MESSAGE', 0, 'You cannot cancel that auction'); M.advance(0.5)")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Cheap Dust: not cancelled (You cannot cancel that auction); left to run.', self.ev('T.said()'))
        self.assertIsNone(self.ev(f"(T.fact('houseRecord', '{MARKET}|8000') or {{}}).cancels"))

    def test_gone_from_our_auctions_counts_as_cancelled(self):
        self.ready()
        self.cancel_row()
        self.run_lua("NS2.Act.press(T.c); M.owned = {}; M.advance(1.1); M.fire('OWNED_AUCTIONS_UPDATED')")
        self.assertIsNone(self.ev('NS2.Exec.busy'))
        self.assertIn('Cancelled 5 Cheap Dust', self.ev('T.said()'))

    def test_a_listing_the_addon_did_not_post_is_left_to_run(self):
        self.ready(owned=False)
        self.run_lua(f"NS2.store:set('house', '{MARKET}', {{listings = {{}}}}); M.searches = {{}}; M.fire('OWNED_AUCTIONS_UPDATED'); M.advance(2)")
        self.assertEqual(self.ev('#NS2.House.later'), 0)
        self.assertEqual(self.ev('#M.searches'), 0)

    def test_under_6_hours_old_it_is_not_even_searched(self):
        self.ready(owned=False)
        self.run_lua(f"""
            local h = NS2.store:get('house', '{MARKET}'); h = NS2.U.copy(h); h.listings[1].at = M.server - 5 * 3600
            NS2.store:set('house', '{MARKET}', h); M.searches = {{}}
            M.fire('OWNED_AUCTIONS_UPDATED'); M.advance(2)
        """)
        self.assertEqual(self.ev('#M.searches'), 0)

    def test_time_left_reads_seconds_or_bands(self):
        # Q-AH-27: a value over 4 is seconds left at the reading; 1-4 are the bands 0.25, 1, 6 and 18 h
        self.ready(owned=False)
        self.run_lua("""
            M.owned = {{auctionID = 1, itemKey = {itemID = 8000}, quantity = 1, buyoutAmount = 1, timeLeft = 3},
                       {auctionID = 2, itemKey = {itemID = 8000}, quantity = 1, buyoutAmount = 1, timeLeft = 3600}}
            M.fire('OWNED_AUCTIONS_UPDATED')
        """)
        self.assertEqual(self.ev('NS2.House.owned.list[1].left'), 6)
        self.assertEqual(self.ev('NS2.House.owned.list[2].left'), 1)

    def test_a_refusal_of_the_own_auctions_ask_stops_it_for_good(self):
        # Q-SEC-02: "UNKNOWN()" right after the ask is the ask's
        self.ready(owned=False)
        self.run_lua("M.fire('ADDON_ACTION_BLOCKED', 'ArthasForever2', 'UNKNOWN()')")
        self.assertTrue(self.ev('ArthasForever2DB.houseOwnedOff'))
        self.assertIn('stuck listings are left to run', self.ev('T.said()'))

    def test_a_posted_listing_remembers_its_auction(self):
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("""
            M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}; T.checkAll()
            NS2.House.press(T.sellRow('2589', 1, 20)); M.fire('AUCTION_HOUSE_AUCTION_CREATED', 77)
        """)
        self.assertEqual(self.ev(f"T.fact('house', '{MARKET}').listings[1].auction"), 77)
        self.assertEqual(self.ev(f"T.fact('house', '{MARKET}').listings[1].char"), KEY)

    def test_a_sale_passed_after_it_came_out_of_the_bank_is_remembered(self):
        # BANK-08: bank, house and back for nothing is never a loop (Rules/House.lua asks a fresh yes next time)
        self.login('M.give(2589, 20)')
        self.open_house()
        self.run_lua("""
            NS2.Act.visit.bankMoves = {['2589'] = {turns = 0, last = 'take'}}
            NS2.House.pass('sell', '2589', 'the deposit is 1s and you have 50c')
        """)
        self.assertIsNotNone(self.ev(f"T.fact('houseRecord', '{MARKET}|2589').bankTrip"))
        self.run_lua(f"""NS2.store:set('houseRecord', '{MARKET}|2589', {{}}); NS2.store:set('houseVisit', '{KEY}', {{}})
            NS2.House.pass('sell', '2589', 'skipped by you')""")
        self.assertIsNone(self.ev(f"T.fact('houseRecord', '{MARKET}|2589').bankTrip"))   # his own skip is his


class MailTests(GameCase):
    def mail(self, *mails):
        self.run_lua(f"NS2.store:set('mailbox', '{KEY}', {{mails = {{{', '.join(mails)}}}}})")

    def test_a_return_counts_once_and_loses_its_deposit_at_the_formula_rate(self):
        self.login('NS2 = NS2')
        self.run_lua('NS2.Readers.readInfo(2589)')
        expired = "{sender = 'Alliance Auction House', subject = 'Auction expired: Linen Cloth', days = %s, items = {{item = '2589', count = 20}}}"
        self.mail(expired % '30')
        rec = f"T.fact('houseRecord', '{MARKET}|2589')"
        self.assertEqual(self.ev(f'{rec}.streak'), 1)
        self.assertEqual(self.ev(f'{rec}.lost'), 156)                          # 13c x 20 x 60%
        self.mail(expired % '29.9999')                                        # the same mail read again
        self.assertEqual(self.ev(f'{rec}.streak'), 1)

    def test_a_sale_ends_the_streak(self):
        self.login()
        self.run_lua(f"""
            NS2.store:set('houseRecord', '{MARKET}|2589', {{streak = 2, lost = 300, ask = 110}})
            NS2.store:set('house', '{MARKET}', {{listings = {{{{item = '2589', name = 'Linen Cloth', count = 20, unit = 110, deposit = 10, duration = 3, at = 0}}}}}})
        """)
        self.mail("{sender = 'Alliance Auction House', subject = 'Auction successful: Linen Cloth', money = 2090, days = 30, items = {}}")
        rec = f"T.fact('houseRecord', '{MARKET}|2589')"
        self.assertEqual(self.ev(f'{rec}.streak'), 0)
        self.assertEqual(self.ev(f'{rec}.lost'), 0)
        self.assertEqual(self.ev(f"#T.fact('house', '{MARKET}').listings"), 0)

    def test_a_sale_ends_the_chain_of_cancels(self):
        # AH-26: "never after 2 cancels in a row" counts since the last sale
        self.login()
        self.run_lua(f"""
            NS2.store:set('houseRecord', '{MARKET}|2589', {{cancels = 2, chainFirst = 150, relist = {{stuck = 150, target = 120}}}})
            NS2.store:set('house', '{MARKET}', {{listings = {{{{item = '2589', name = 'Linen Cloth', count = 20, unit = 120, deposit = 10, duration = 3, at = 0}}}}}})
        """)
        self.mail("{sender = 'Alliance Auction House', subject = 'Auction successful: Linen Cloth', money = 2090, days = 30, items = {}}")
        rec = f"T.fact('houseRecord', '{MARKET}|2589')"
        self.assertIsNone(self.ev(f'{rec}.cancels'))
        self.assertIsNone(self.ev(f'{rec}.relist'))

    def test_a_cancelled_listing_coming_back_by_mail_is_noted(self):
        self.login()
        self.mail("{sender = 'Alliance Auction House', subject = 'Auction cancelled: Linen Cloth', days = 30, items = {{item = '2589', count = 20}}}")
        self.assertEqual(self.ev("ArthasForever2DB.observed['Q-UNSURE-08'].v"), 'mail')

    def test_a_bought_items_mail_stays_on_its_way_until_collected(self):
        self.login()
        self.run_lua(f"NS2.store:set('transit', '{KEY}', {{{{item = '2840', count = 5, from = 'house', how = 'bought', at = M.server, id = 'x'}}}})")
        self.mail("{sender = 'Alliance Auction House', subject = 'Auction won: Copper Bar', days = 30, items = {{item = '2840', count = 5}}}")
        self.assertEqual(self.ev(f"T.fact('transit', '{KEY}')[1].count"), 5)     # the collect takes it (Act.lua)
        self.assertEqual(self.ev("ArthasForever2DB.observed['Q-UNSURE-07'].v"), 'mail')

if __name__ == '__main__':
    unittest.main()
