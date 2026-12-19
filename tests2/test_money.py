"""Make Money's rules (RULES.md MONEY-03, MONEY-08..14, AH-58..62, PROF-41..43): flips at the house and from
a vendor, flip stock for sale only, and crafting to sell, in a Lua with no game and every rule file loaded
(as tests2/test_integration.py does); and the Make Money tab in the mock client."""
import unittest

from base import CoreCase, ROOT, ADDON
from replay import toc_files

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MARKET = 'US:R:Alliance'

# A level 20 warrior in Elwynn Forest with 5g; Linen Cloth sells fast at 1s, 240 a day.
SETUP = r"""
local function item(id, t) T.s:set('iteminfo', id, t) end
item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20})
item('2320', {name = 'Coarse Thread', quality = 1, class = 7, sub = 11, sell = 2, stack = 20})
item('2570', {name = 'Linen Cloak', quality = 1, class = 4, sub = 1, sell = 100, stack = 1, equip = 'INVTYPE_CLOAK'})
item('7777', {name = 'Sturdy Belt', quality = 2, class = 4, sub = 2, sell = 200, stack = 1, equip = 'INVTYPE_WAIST'})
item('118', {name = 'Minor Healing Potion', quality = 1, class = 0, sub = 1, sell = 2, stack = 5})
T.prices = {
    ['2589'] = {low7 = 100, ref = 100, normal = 100, lastday = 95, v = 1000, qty = 200, listings = 10, c = 2, s = 0},
    ['2570'] = {low7 = 500, ref = 500, normal = 500, lastday = 500, v = 100, qty = 5, listings = 5, c = 2, s = 4},
    ['7777'] = {low7 = 2400, ref = 2400, normal = 2400, lastday = 2400, v = 100, qty = 2, listings = 3, c = 2, s = 3},
    ['118'] = {low7 = 100, ref = 100, normal = 100, lastday = 100, v = 1000, qty = 50, listings = 10, c = 2, s = 5},
}
T.s:addRef('prices', T.prices, 'test')
T.who = function(name, money, bags, bank, level)
    local k = T.char(name, money, bags, bank)
    T.s:set('identity', k, {name = name, money = money, level = level or 20, class = 'WARRIOR', faction = 'Alliance',
        market = 'MARKET'})
    T.s:set('where', k, {zone = 'Elwynn Forest'})
    return k
end
-- The house's own answer for an item: other sellers' price levels.
T.check = function(item, levels, extra)
    local c = {at = T.now - 60, levels = levels, low = levels[1] and levels[1].price, count = 0, mine = 0, commodity = true}
    for k, v in pairs(extra or {}) do c[k] = v end
    T.s:set('houseCheck', 'MARKET|' .. item, c)
end
T.dip = function() T.check('2589', {{price = 50, qty = 30}, {price = 60, qty = 20}, {price = 100, qty = 100}}) end
-- The flip wants of the plan, as "rule item count status [source count cost]".
T.flips = function(char)
    local out = {}
    for _, w in ipairs(T.p.wants) do
        if w.flip and (not char or w.char == char) then
            local s = w.sources[1]
            out[#out + 1] = w.rule .. ' ' .. w.flip .. ' ' .. w.count .. ' ' .. w.status ..
                (s and (' ' .. s.kind .. ' ' .. s.count .. ' ' .. s.cost) or '')
        end
    end
    return table.concat(out, '; ')
end
T.wantOf = function(rule, item)
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule and (not item or w.items[1] == item or w.flip == item) then return w end
    end
end
T.ctx = function(char)
    char = char or 'A-R'
    return NS.Rules.context(T.view, char, char, {id = 'T', title = 'test'},
        {holdingsOf = function(c) return T.p.holdings[c] or {} end, want = function() end, remind = function() end,
         offer = function() end})
end
""".replace('MARKET', MARKET)


class MoneyCase(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SETUP)

    def plan(self, code='', current='A-R'):
        self.run_lua(code)
        # AH-59c: every price here has sales the scans confirmed, unless a test says none (noSales)
        self.run_lua("for _, v in pairs(T.prices) do if type(v) == 'table' and v.sales7 == nil and not v.noSales then "
                     "v.sales7, v.soldDays = 50, 7 end end")
        self.run_lua(f"T.plan('{current}')")
        errors = self.ev("(function() local o = {} for _, e in ipairs(T.p.errors) do o[#o+1] = e.rule .. ': ' .. e.err end "
                         "return table.concat(o, '; ') end)()")
        self.assertEqual(errors, '')


class FlipTests(MoneyCase):
    def test_a_dip_on_a_fast_seller_is_a_flip_at_the_house(self):
        # AH-58: 50 listed under 70% of the usual 1s; each resells near the usual after the cut and deposit
        self.plan("T.who('A', 50000); T.dip()")
        self.assertEqual(self.ev("T.flips()"), 'AH-58 2589 50 acquire house 50 2700')
        # the step reads as a buy of the real item, at the house
        steps = self.ev("(function() local o = {} for _, s in ipairs(NS.Errands.steps(T.p, T.view, 'A-R')) do "
                        "if s.rule == 'AH-58' then o[#o+1] = s.kind .. ' ' .. s.count .. ' ' .. s.name end end return table.concat(o, ' | ') end)()")
        self.assertEqual(steps, 'house-buy 50 Linen Cloth')

    def test_a_flip_never_claims_what_the_bags_hold_and_nothing_held_is_flipped(self):
        # AH-62: a held item is never bought again as a flip; the held stack keeps its own fate
        self.plan("T.who('A', 50000, {{'2589', 20}}); T.dip()")
        self.assertEqual(self.ev("T.flips()"), '')
        self.assertNotIn('keep', self.ev("T.parts('A-R|bags|0|1')"))

    def test_a_new_price_is_no_dip(self):
        # AH-58: the last day under 85% of normal is where the market went
        self.plan("T.who('A', 50000); T.dip(); T.prices['2589'].lastday = 80")
        self.assertEqual(self.ev("T.flips()"), '')
        self.assertEqual(self.ev("select(2, NS.Earn.newPrice(T.ctx(), '2589'))"), 'a new price: the last day sits at 80% of normal')

    def test_one_contributor_or_too_few_sellers_spend_nothing(self):
        # AH-59: 2 contributors and 3 sellers; the scan's 0 sellers leave the listings to stand in
        self.plan("T.who('A', 50000); T.dip(); T.prices['2589'].c = 1")
        self.assertEqual(self.ev("T.flips()"), '')
        # AH-59b (11-19: "scans from 2 different people really don't make sense"): one scanner's 10 scans in 48 h do
        self.plan("T.prices['2589'].scans = 10")
        self.assertIn('AH-58 2589', self.ev("T.flips()"))
        self.plan("T.prices['2589'].scans = 9")
        self.assertEqual(self.ev("T.flips()"), '')
        self.plan("T.prices['2589'].c = 2; T.prices['2589'].listings = 2")
        self.assertEqual(self.ev("T.flips()"), '')
        self.plan("T.prices['2589'].listings = 3")
        self.assertIn('AH-58 2589', self.ev("T.flips()"))

    def test_only_what_sells_fast(self):
        # MONEY-10: 600 listed against 240 sold a day is not a fast seller
        self.plan("T.who('A', 50000); T.dip(); T.prices['2589'].qty = 600")
        self.assertEqual(self.ev("T.flips()"), '')

    def test_never_more_than_two_days_of_sales(self):
        # MONEY-12: 240 a day, 470 of ours listed already: room for 10
        self.plan("T.who('A', 50000); T.check('2589', {{price = 50, qty = 30}}, {mine = 470})")
        self.assertEqual(self.ev("T.flips()"), 'AH-58 2589 10 acquire house 10 500')

    def test_no_item_takes_over_a_fifth_of_the_ball(self):
        # MONEY-11: 1g, less the 4s floor (no healing potions bought at the house, FIGHT-03b; was: and 5s of them):
        # 96s to work with, and a flip spends at most a fifth of it (19s 20c)
        self.plan("T.who('A', 10000); T.dip()")
        self.assertEqual(self.ev("T.flips()"), 'AH-58 2589 50 acquire house 37 1920')

    def test_a_flip_must_make_the_minimum_trade(self):
        # AH-60: 2 at 69c resell for about 22c profit each: under the 1s a trade must make
        self.plan("T.who('A', 50000); T.check('2589', {{price = 69, qty = 2}})")
        self.assertEqual(self.ev("T.flips()"), 'AH-58 2589 2 short')

    def test_a_reset_is_never_flipped(self):
        # AH-58, AH-18: a buyout reset marked on the check
        self.plan("T.who('A', 50000); T.check('2589', {{price = 50, qty = 30}}, {reset = T.now + 3600})")
        self.assertEqual(self.ev("T.flips()"), '')

    def test_a_reset_the_scan_found_is_never_flipped(self):
        # AH-18: the scan's houseReset fact, 6 h from its sighting
        self.plan("T.who('A', 50000); T.check('2589', {{price = 50, qty = 30}}); "
                  "T.s:set('houseReset', 'MARKET|2589', {at = T.now - 60, usual = 100, wall = 300})".replace('MARKET', MARKET))
        self.assertEqual(self.ev("T.flips()"), '')

    def test_an_old_check_is_no_flip(self):
        # CITY-20, AH-30: only the house's own check within the hour
        self.plan("T.who('A', 50000); T.dip(); local c = T.s:get('houseCheck', 'MARKET|2589'); local d = {} "
                  "for k, v in pairs(c) do d[k] = v end; d.at = T.now - 4000; T.s:set('houseCheck', 'MARKET|2589', d)"
                  .replace('MARKET', MARKET))
        self.assertEqual(self.ev("T.flips()"), '')

    def test_a_flip_skipped_this_visit_stays_off(self):
        # AH-51: a click on the tab passes it for this visit
        self.plan("T.who('A', 50000); T.dip(); T.s:set('houseVisit', 'A-R', {passed = {['2589'] = {kind = 'buy', why = 'skipped'}}})")
        self.assertEqual(self.ev("T.flips()"), '')

    def test_only_trade_goods_are_flipped(self):
        # ours: supplies are the fight rules' (a potion at a dip is not bought to resell)
        self.plan("T.who('A', 50000); T.check('118', {{price = 50, qty = 30}})")
        self.assertEqual(self.ev("T.flips()"), '')

    def test_whoever_is_playing_flips(self):
        # MONEY-14: the character being played; another one gets none
        self.plan("T.who('A', 50000); T.who('B', 50000); T.dip()")
        self.assertEqual(self.ev("T.flips('B-R')"), '')
        self.assertIn('AH-58', self.ev("T.flips('A-R')"))

    def test_flips_come_before_gear_when_gold_is_short(self):
        # MONEY-08: 25s to work with (29s less the floor; no potions bought at the house, FIGHT-03b, was 34s less both);
        # the flip takes its fifth first and the 24s belt waits a city visit
        code = """
            NS.Rules.add{id = 'T-GEAR', title = 'a belt', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '7777', count = 1, tier = 'gear', why = 'a belt'} end end}
            T.who('A', 2900)
        """
        self.plan(code)
        self.assertEqual(self.ev("T.want(T.wantOf('T-GEAR').n)"), 'acquire 0/1')     # no flip: the belt is bought
        self.plan("T.dip()")
        self.assertEqual(self.ev("T.flips()"), 'AH-58 2589 50 acquire house 10 500')
        self.assertEqual(self.ev("T.want(T.wantOf('T-GEAR').n)"), 'waiting 0/1')

    def test_the_feeds_dips_are_searched_at_the_house_unless_checked_lately(self):
        # for Game/House.lua's queue: the feed's fifth unit at 60c against the usual 1s; the live search decides
        self.plan("T.who('A', 50000); T.prices['2589'].p5 = 60")
        self.assertEqual(self.ev("table.concat(NS.Earn.toCheck(T.ctx()), ',')"), '2589')
        self.plan("T.dip()")                                                    # checked a minute ago
        self.assertEqual(self.ev("table.concat(NS.Earn.toCheck(T.ctx()), ',')"), '')

    def test_the_flips_limit_rides_on_the_house_row(self):
        # for Game/House.lua: a flip's row buys at the flip's own limit, never the 15% a need pays
        self.plan("T.who('A', 50000); T.dip()")
        self.run_lua("NS.plan = T.p; T.row = {steps = {{want = T.wantOf('AH-58').n, item = '2589'}}}")
        self.assertEqual(self.ev("NS.Earn.buyLimit(T.row, 115)"), 70)
        self.assertEqual(self.ev("NS.Earn.buyLimit({steps = {{item = '2589'}}}, 115)"), 115)
        # CRATE-04d: a step's own cap (a nearly free crate's) is the most the house pays
        self.assertEqual(self.ev("NS.Earn.buyLimit({steps = {{item = '2589', limit = 77}}}, 115)"), 77)


class VendorFlipTests(MoneyCase):
    def test_a_cheap_vendor_item_is_a_flip_one_stack_at_most(self):
        # AH-61: 30c at a vendor seen in this zone, 1s at the house: a tenth of a day's sales, one stack
        self.plan("""
            T.who('A', 50000)
            T.s:set('vendorsIn', 'Elwynn Forest', {101})
            T.s:set('vendor', 101, {name = 'Tharynn', items = {['2589'] = {price = 30}}})
        """)
        self.assertEqual(self.ev("T.flips()"), 'AH-61 2589 20 acquire vendor 20 600')
        self.assertEqual(self.ev("T.wantOf('AH-61').sources[1].npc"), 101)

    def test_a_vendor_price_over_60_percent_of_the_net_is_no_flip(self):
        self.plan("""
            T.who('A', 50000)
            T.s:set('vendorsIn', 'Elwynn Forest', {101})
            T.s:set('vendor', 101, {name = 'Tharynn', items = {['2589'] = {price = 60}}})
        """)
        self.assertEqual(self.ev("T.flips()"), '')


class ConfirmedSalesTests(MoneyCase):
    """AH-59c (11-19: "that should be collected from our own data with a higher value of probability")."""
    def test_a_dip_flip_needs_ten_sales_on_three_days(self):
        self.plan("T.who('A', 50000); T.dip(); T.prices['2589'].sales7, T.prices['2589'].soldDays = 9, 5")
        self.assertEqual(self.ev("T.flips()"), '')
        self.plan("T.prices['2589'].sales7, T.prices['2589'].soldDays = 12, 2")
        self.assertEqual(self.ev("T.flips()"), '')                                   # two days only: maybe cancels
        self.plan("T.prices['2589'].sales7, T.prices['2589'].soldDays = 12, 3")
        self.assertIn('AH-58 2589', self.ev("T.flips()"))
        self.plan("T.prices['2589'].sales7, T.prices['2589'].soldDays, T.prices['2589'].noSales = nil, nil, true")
        self.assertEqual(self.ev("T.flips()"), '')                                   # none confirmed yet: no gold spent

    def test_a_resale_is_valued_at_what_it_sold_at(self):
        code = """
            T.who('A', 50000)
            T.s:set('iteminfo', '8846', {name = 'Gromsblood', quality = 1, sell = 10, class = 7, stack = 20})
            T.prices['8846'] = {low7 = 2000, ref = 2000, normal = 2000, lastday = 1950, v = 2000, qty = 300, listings = 40, c = 1,
                scans = 30, sales7 = 40, soldDays = 6, soldP = %d}
            T.s:set('vendor', 4444, {name = 'Lhara', place = {zone = 'Elwynn Forest', map = 1429, x = 0.4, y = 0.7},
                items = {['8846'] = {price = 1000}}})
        """
        self.plan(code % 1900)
        self.assertIsNotNone(self.ev("T.wantOf('AH-61')"))
        self.plan(code % 1500)                                     # sold at 15s: 1000 is over 60% of its net
        self.assertIsNone(self.ev("T.wantOf('AH-61')"))


class VendorResaleTests(MoneyCase):
    """AH-61a, AH-59a (11-19, the auction house analysis, "do what you recommend"): every vendor he met, limited stock,
    any kind the house takes, on one scanner's prices."""
    def test_no_weapon_and_no_new_price_is_a_resale(self):
        # AH-61b (11-19: six white weapons bought at Dolman Steelfury: "why are you doing sketchy untrustworthy things?")
        base = """
            T.who('A', 50000)
            T.s:set('iteminfo', '8846', {name = 'X', quality = 1, sell = 10, class = %d, stack = 20})
            T.prices['8846'] = {low7 = 2000, ref = 2000, normal = 2000, lastday = %d, v = 2000, qty = 300, listings = 40, c = 1, scans = 30}
            T.s:set('vendor', 4444, {name = 'Lhara', place = {zone = 'Elwynn Forest', map = 1429, x = 0.4, y = 0.7},
                items = {['8846'] = {price = 1000}}})
        """
        self.plan(base % (7, 1950))
        self.assertGreater(self.ev("T.wantOf('AH-61').count"), 0)                  # a trade good, steady: yes
        self.plan(base % (2, 1950))
        self.assertIsNone(self.ev("T.wantOf('AH-61')"))                            # a weapon: no
        self.plan(base % (7, 797))
        self.assertIsNone(self.ev("T.wantOf('AH-61')"))                            # the last day far under normal: no

    def test_a_limited_vendor_item_anywhere_on_one_scanners_prices_is_a_resale(self):
        self.plan("""
            T.who('A', 50000)
            T.s:set('iteminfo', '8846', {name = 'Gromsblood', quality = 1, sell = 10, class = 7, stack = 20})
            T.prices['8846'] = {low7 = 2000, ref = 2000, normal = 2000, lastday = 1950, v = 2000, qty = 300, listings = 40, c = 1, scans = 30}
            T.s:set('vendor', 4444, {name = 'Lhara', place = {zone = 'Elwynn Forest', sub = 'Darkmoon Faire', map = 1429, x = 0.4, y = 0.7},
                items = {['8846'] = {price = 1000, limited = true, avail = 5}}})
        """)
        self.assertEqual(self.ev("T.wantOf('AH-61').count"), 5)                     # the limited stock caps it
        self.assertIn('Lhara (Darkmoon Faire)', self.ev("T.wantOf('AH-61').why"))
        self.assertIn('limited stock', self.ev("T.wantOf('AH-61').why"))

    def test_too_few_scans_behind_one_scanners_price_is_no_resale(self):
        self.plan("""
            T.who('A', 50000)
            T.s:set('iteminfo', '8846', {name = 'Gromsblood', quality = 1, sell = 10, class = 7, stack = 20})
            T.prices['8846'] = {low7 = 2000, ref = 2000, normal = 2000, lastday = 1950, v = 2000, qty = 300, listings = 40, c = 1, scans = 4}
            T.s:set('vendor', 4444, {name = 'Lhara', items = {['8846'] = {price = 1000}}})
        """)
        self.assertEqual(self.ev("T.flips()"), '')


class FlipStockTests(MoneyCase):
    def test_flip_stock_is_never_mailed_to_fill_another_characters_want(self):
        # AH-62: B needs 20 Linen Cloth; A's 20 are flip stock, so no mail from A
        code = """
            NS.Rules.add{id = 'T-NEED', title = 'linen', wants = function(ctx)
                if ctx.char == 'B-R' then ctx:want{item = '2589', count = 20, tier = 'prof', why = 'a cloak'} end end}
            T.who('A', 50000, {{'2589', 20}}); T.who('B', 50000)
        """
        self.plan(code)
        self.assertEqual(self.ev("T.source(T.wantOf('T-NEED').n)"), 'mail')         # spare linen goes by mail
        self.plan("T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 50, at = T.now}})")
        self.assertNotIn('mail', self.ev("T.source(T.wantOf('T-NEED').n)"))

    def test_flip_stock_is_never_claimed_by_the_characters_own_plans(self):
        # AH-62: "never taken by a plan": A's own want of Linen Cloth does not take its flip stock
        code = """
            NS.Rules.add{id = 'T-OWN', title = 'linen', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '2589', count = 5, tier = 'prof', why = 'a cloak'} end end}
            T.who('A', 50000, {{'2589', 20}})
        """
        self.plan(code)
        self.assertEqual(self.ev("T.wantOf('T-OWN').have"), 5)
        self.plan("T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 50, at = T.now}})")
        self.assertEqual(self.ev("T.wantOf('T-OWN').have"), 0)

    def test_flip_stock_waits_in_the_bank_until_the_house_pays_its_cost(self):
        # AH-62, AH-06: bought at 90c; the house's cheapest asks 80c: it waits rather than sell under cost
        code = """
            T.who('A', 50000, {{'2589', 20}})
            T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 90, at = T.now}})
            T.check('2589', {{price = 80, qty = 40}})
        """
        self.plan(code)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 bank')
        self.assertIn('Bought to resell', self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"))
        # bought at 50c it sells: the house nets more than it cost
        self.plan("T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 50, at = T.now}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 sell')

    def test_fresh_stock_the_house_has_not_checked_rides_in_the_bags(self):
        # AH-62a (11-19: a formula bought to resell was sent 217 yd back to the bank before the house saw it)
        self.plan("""
            T.who('A', 50000, {{'2589', 20}})
            T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 90, at = T.now}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 hold')
        self.assertIn('rides to the house', self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"))
        # bought two days ago: the bank, as before
        self.plan("T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 90, at = T.now - 2 * 86400}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 bank')

    def test_the_cost_floor_fades_after_two_weeks_and_is_gone_at_45_days(self):
        # AH-06: the cost part fades to the vendor floor after 14 to 45 days held
        self.assertEqual(self.ev("NS.Earn.fade(10)"), 1)
        self.assertEqual(self.ev("NS.Earn.fade(29.5)"), 0.5)
        self.assertEqual(self.ev("NS.Earn.fade(45)"), 0)
        code = """
            T.who('A', 50000, {{'2589', 20}})
            T.s:set('flipStock', 'A-R', {['2589'] = {count = 20, unit = 90, at = T.now - 50 * 86400}})
            T.check('2589', {{price = 80, qty = 40}})
        """
        self.plan(code)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '20 sell')


# A tailor who knows the Linen Cloak; Coarse Thread at a vendor, Linen Cloth at the house.
TAILOR = r"""
T.who('A', 50000)
T.s:set('skills', 'A-R', {Tailoring = {rank = 60, max = 75}})
T.s:set('recipes', 'A-R', {Tailoring = {[2387] = {name = 'Linen Cloak', item = '2570', qty = 1, learned = true, diff = 'yellow',
    reagents = {{item = '2589', count = 3}, {item = '2320', count = 1}}}}})
T.s:set('sells', '2320', {201})
T.s:set('vendor', 201, {name = 'Thread Seller', items = {['2320'] = {price = 10}}})
"""


class CraftToSellTests(MoneyCase):
    def board(self):
        self.run_lua("T.b = NS.Earn.board(T.ctx(), 50000)")

    def test_a_known_recipe_that_pays_is_on_the_board_at_three_levels(self):
        # PROF-41, PROF-42: the cloak's usual 5s after the cut and the deposit at risk, less 3 linen and a thread
        self.plan(TAILOR)
        self.board()
        self.assertEqual(self.ev("#T.b.rows"), 1)
        self.assertEqual(self.ev("T.b.rows[1].name"), 'Linen Cloak')
        self.assertEqual(self.ev("T.b.rows[1].levels[1].profit"), 115)
        self.assertEqual(self.ev("T.b.rows[1].levels[3].profit"), 115)               # gathered parts at their usual price
        # PROF-43: a batch is a fifth of a day's sales (24 a day: 4)
        self.assertEqual(self.ev("T.b.rows[1].batch"), 4)
        self.assertEqual(self.ev("T.b.rows[1].today"), 460)

    def test_a_craft_is_weighed_by_its_batch_whatever_his_gold(self):
        # PROF-43b (11-25 audit: with no spare gold every recipe counted none)
        self.plan(TAILOR)
        self.run_lua("T.b = NS.Earn.board(T.ctx(), 0)")
        self.assertEqual(self.ev("#T.b.rows"), 1)
        self.assertEqual(self.ev("T.b.rows[1].today"), 460)
        self.assertEqual(self.ev("T.b.rows[1].levels[1].afford"), 0)                # his gold covers none now

    def test_a_part_with_no_offer_today_is_valued_at_its_usual_price(self):
        # PROF-42a (11-25 audit: "a part has no price")
        self.plan(TAILOR)
        self.run_lua("""local orig = NS.Prof.buyPrice
            NS.Prof.buyPrice = function(ctx, item) if item == '2589' then return nil end return orig(ctx, item) end""")
        self.board()
        self.assertEqual(self.ev("#T.b.rows"), 1)
        self.assertIsNone(self.ev("T.b.rows[1].levels[1]"))                          # "Buy all" needs the offer
        self.assertEqual(self.ev("T.b.rows[1].levels[2].profit"), 115)

    def test_sales_a_day_are_the_confirmed_ones_where_his_scans_have_them(self):
        # DATA-04b (11-25 audit: "14964 sell a day" against 1807 confirmed in 7 days)
        self.plan(TAILOR + "T.prices['2570'].soldDay = 1200")
        self.assertEqual(self.ev("NS.HouseRules.perDay(T.ctx(), '2570')"), 12)

    def test_a_picked_craft_waits_for_the_push(self):
        # PROF-41b (11-25 audit)
        self.plan(TAILOR + """T.s:set('moneyPick', 'A-R', {item = '2570', spell = 2387, prof = 'Tailoring', level = 1, count = 2, made = 0})
            NS.Push.target = function() return {char = 'B-R', crafts = {}} end""")
        self.assertIsNone(self.ev("T.wantOf('PROF-41', '2589')"))
        grey = self.ev("(function() for _, r in ipairs(T.p.reminders) do if r.rule == 'PROF-41' then return r.grey end end end)()")
        self.assertIn('Waits for the 150 push', grey)

    def test_under_1s_a_craft_is_left_off(self):
        # PROF-43: at 4s the cloak makes under 1s a craft
        self.plan(TAILOR + "T.prices['2570'].low7 = 400")
        self.board()
        self.assertEqual(self.ev("#T.b.rows"), 0)

    def test_a_held_part_needs_no_gold(self):
        # the gold in for one craft counts only what nobody holds
        self.plan(TAILOR.replace("T.who('A', 50000)", "T.who('A', 50000, {{'2589', 20}})"))
        self.board()
        self.assertEqual(self.ev("T.b.rows[1].levels[1].gold"), 10)

    def test_a_picked_craft_becomes_the_makers_wants_and_craft_row(self):
        # PROF-41: picked at "buy all", 2 cloaks: the parts are money-tier wants and the craft a row
        self.plan(TAILOR + "T.s:set('moneyPick', 'A-R', {item = '2570', spell = 2387, prof = 'Tailoring', level = 1, count = 2, made = 0})")
        self.assertEqual(self.ev("T.wantOf('PROF-41', '2589').count"), 6)
        self.assertEqual(self.ev("T.wantOf('PROF-41', '2589').tier"), 'money')
        self.assertEqual(self.ev("T.source(T.wantOf('PROF-41', '2320').n)"), 'vendor')
        craft = self.ev("(function() for _, r in ipairs(T.p.reminders) do if r.rule == 'PROF-41' then return r.text .. ' ' .. r.tier end end end)()")
        self.assertEqual(craft, 'Make 2 Linen Cloak money')
        # a part bought for a craft to sell pays the plain usual price (AH-43)
        self.run_lua("NS.plan = T.p")
        self.assertEqual(self.ev("NS.Earn.buyLimit({steps = {{want = T.wantOf('PROF-41', '2589').n}}}, 115)"), 100)

    def test_also_gather_leaves_a_gathered_part_to_gathering(self):
        # PROF-41's third level: a part a node gives is gathered, never bought (MONEY-22's gathering answers it)
        code = TAILOR + """
            T.s:set('iteminfo', '2447', {name = 'Peacebloom', quality = 1, class = 7, sub = 9, sell = 5, stack = 20})
            T.s:addRef('guide.nodes', {zones = {['Elwynn Forest'] = {1, 10, 0, 'A'}},
                nodes = {['Elwynn Forest'] = {{'herb', 'Peacebloom', 1, 50, 10, 0, 0, {2447, 100}}}}}, 'test')
            T.s:set('recipes', 'A-R', {Tailoring = {[9999] = {name = 'Herb Cloak', item = '2570', qty = 1, learned = true,
                reagents = {{item = '2447', count = 2}, {item = '2320', count = 1}}}}})
            T.s:set('moneyPick', 'A-R', {item = '2570', spell = 9999, prof = 'Tailoring', level = 3, count = 1, made = 0})
        """
        self.plan(code)
        self.assertTrue(self.ev("T.wantOf('PROF-41', '2447').noBuy"))
        self.assertIsNone(self.ev("T.wantOf('PROF-41', '2320').noBuy"))

    def test_a_made_pick_asks_nothing_more(self):
        self.plan(TAILOR + "T.s:set('moneyPick', 'A-R', {item = '2570', spell = 2387, prof = 'Tailoring', level = 1, count = 2, made = 2})")
        self.assertIsNone(self.ev("T.wantOf('PROF-41')"))


class GoldBandTests(MoneyCase):
    def test_the_plan_keeps_how_close_each_can_he_pay_answer_was(self):
        # MONEY-30: a flip the gold covers with room to spare, the belt it cannot quite pay
        self.plan("""
            NS.Rules.add{id = 'T-GEAR', title = 'a belt', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '7777', count = 1, tier = 'gear', why = 'a belt'} end end}
            T.who('A', 3400)""")
        b = self.ev("T.p.goldBand['A-R']")
        self.assertIsNotNone(b)
        self.assertTrue(b['low'] is not None or b['high'] is not None)


class BallTests(MoneyCase):
    def test_the_ball_is_the_gold_left_at_the_money_tier(self):
        # MONEY-03: 5g less the floor (20 levels at 20c); healing potions are never bought at the house (FIGHT-03b, 11-27;
        # was: less the 5 the ready-to-fight tier bought first, 49100)
        self.plan("T.who('A', 50000); T.dip()")
        self.assertEqual(self.ev("NS.Earn.ballOf(T.p, 'A-R')"), 49600)


# The tab in the mock client.
MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
CLIENT = r"""
M.combat = false
InCombatLockdown = function() return M.combat end
GetPlayerFacing = function() return 0 end
STANDARD_TEXT_FONT = 'Fonts\\FRIZQT__.TTF'
GetRealZoneText = function() return M.zone or 'Elwynn Forest' end
GetZoneText = GetRealZoneText
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TabTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); "
                         "M.fire('PLAYER_ENTERING_WORLD'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_tab_is_registered_for_the_window(self):
        # BUILD-E's contract: key, title, order, build and refresh
        tab = "(function() for _, t in ipairs(NS2.WindowTabs) do if t.key == 'money' then return t end end end)()"
        self.assertEqual(self.ev(tab + ".title"), 'Make Money')
        self.assertEqual(self.ev(tab + ".order"), 2)
        self.lua.execute(f"local t = {tab}; T_frame = t.build(CreateFrame('Frame')); T_frame:Show(); t.refresh()")
        # MONEY-29 (11-24, "Make money A"): the board first; the full list behind "Details" (was: the list first)
        self.assertTrue(self.ev("NS2.MakeMoney.widgets.board.frame:IsShown()"))
        self.assertFalse(self.ev("NS2.MakeMoney.widgets.lines[1].row:IsShown()"))
        self.lua.execute("NS2.MakeMoney.setDetails(true)")
        self.assertTrue(self.ev("NS2.MakeMoney.widgets.lines[1].row:IsShown()"))
        self.assertFalse(self.ev("NS2.MakeMoney.widgets.board.frame:IsShown()"))
        self.assertEqual(self.ev("NS2.MakeMoney.widgets.toggle.t:GetText()"), 'Board')
        self.lua.execute("NS2.MakeMoney.setDetails(false)")
        self.assertEqual(self.ev("NS2.MakeMoney.widgets.toggle.t:GetText()"), 'Details')

    def test_four_lanes_in_order_and_go_farm_is_always_one_button(self):
        # MONEY-15 (11-19, after the auction house analysis): farming, vendor stock, crafts, the house's dips last; MONEY-16
        text = self.ev("NS2.MakeMoney.text()")
        farm, vendor = text.find(chr(10) + 'Farm'), text.find('Resell vendor stock')
        craft, flip = text.find('Craft to sell'), text.find('Flip at the house (dips)')
        self.assertTrue(0 < farm < vendor < craft < flip, text)
        self.assertIn('[Go farm] [Plan a run] [Start session]', text)

    def test_prices_line_up_in_columns(self):
        # the columns are right-justified cells at fixed places, the same on every line
        self.lua.execute("local f = NS2.MakeMoney.build(CreateFrame('Frame')); f:Show(); NS2.MakeMoney.refresh()")
        self.assertEqual(self.ev("#NS2.MakeMoney.widgets.lines[1].cols"), 4)

    def test_the_tab_draws_inside_the_big_window(self):
        # the window builder's host (UI/Window.lua) shows the tab's page; skipped while it is not there
        if not self.ev("NS2.Window and NS2.Window.show and true or false"):
            self.skipTest('the big window is not built yet')
        self.lua.execute("NS2.Window.show('money')")
        self.assertEqual(self.ev("NS2.Window.current()"), 'money')
        self.assertTrue(self.ev("NS2.MakeMoney.visible()"))
        self.assertTrue(self.ev("NS2.MakeMoney.widgets.board.frame:IsShown()"))       # MONEY-29: the board first
        self.lua.execute("NS2.MakeMoney.setDetails(true)")
        shown = self.ev("(function() local o = {} for _, w in ipairs(NS2.MakeMoney.widgets.lines) do "
                        "if w.row:IsShown() then o[#o+1] = w.label:GetText() end end return table.concat(o, '|') end)()")
        self.assertIn('Flip at the house', shown)

    def test_a_click_skips_a_flip_this_visit_and_the_line_stays_with_its_undo(self):
        # round 7 item 2: a click skips one this visit; UI-06: the line never vanishes on the click
        me = 'Corwin Idlewood-Normal'
        self.lua.execute(f"""
            NS2.store:set('iteminfo', '2589', {{name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20}})
            NS2.plan = {{wants = {{{{n = 1, char = '{me}', rule = 'AH-58', acquire = true, items = {{'flip:2589'}}, flip = '2589',
                flipKind = 'house', count = 50, have = 0, resale = 91, usual = 100, tier = 'money', why = 'To resell',
                sources = {{{{kind = 'house', item = '2589', count = 50, cost = 2700}}}}}}}}, holdings = {{}}}}
        """)
        self.assertIn('50 Linen Cloth | 54c | 1s | +18s 50c', self.ev("NS2.MakeMoney.text()"))
        self.lua.execute("NS2.MakeMoney.skipFlip('2589'); NS2.plan = {wants = {}, holdings = {}}")
        self.assertEqual(self.ev(f"(NS2.store:get('houseVisit', '{me}')).passed['2589'].kind"), 'buy')
        self.assertIn('50 Linen Cloth: skipped this visit (click to undo)', self.ev("NS2.MakeMoney.text()"))
        self.lua.execute("NS2.MakeMoney.skipFlip('2589')")
        self.assertIsNone(self.ev(f"(NS2.store:get('houseVisit', '{me}')).passed['2589']"))

    def board_data(self):
        me = 'Corwin Idlewood-Normal'
        self.lua.execute(f"""
            local MM = NS2.MakeMoney
            MM.spots = function() return {{
                {{key = 'a', kind = 'mob', label = 'Killing gnolls', perHour = 90000, trip = 4}},
                {{key = 'b', kind = 'herb', label = 'Herbs in Elwynn', perHour = 40000, trip = 0.5}},
                {{key = 'c', kind = 'mine', label = 'Ore in Westfall', perHour = 30000, trip = 12, estimate = true}},
                {{key = 'd', kind = 'mob', label = 'Nothing here', perHour = 0}},
            }} end
            MM.flips = function() return {{
                {{item = '2589', count = 50, profit = 1850, ready = true}},
                {{item = '2320', count = 20, profit = 9000, ready = true}},
                {{item = '118', count = 5, profit = 0, ready = false}},
            }} end
            MM.board = function() return {{rows = {{
                {{prof = 'Tailoring', name = 'Linen Cloak', levels = {{{{profit = 1200}}}}, best = 1}},
                {{prof = 'Tailoring', name = 'Linen Belt', levels = {{{{profit = 300}}}}, best = 1}},
            }}, learn = {{}}}} end
            NS2.store:set('iteminfo', '2589', {{name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20}})
            NS2.store:set('iteminfo', '2320', {{name = 'Coarse Thread', quality = 1, class = 7, sub = 11, sell = 2, stack = 20}})
            NS2.store:set('skills', '{me}', {{Tailoring = {{rank = 80, max = 150}}, Alchemy = {{rank = 40, max = 75}},
                Mining = {{rank = 60, max = 75}}}})
            NS2.plan = {{wants = {{}}, holdings = {{}}, stacks = {{
                s1 = {{stack = {{char = '{me}'}}, parts = {{{{fate = 'sell', value = 5000}}, {{fate = 'keep', value = 900}}}}}},
                s2 = {{stack = {{char = 'Other-Normal'}}, parts = {{{{fate = 'sell', value = 7000}}}}}},
            }}}}
        """)

    def test_the_board_cards_easiest_quickest_most(self):
        # MONEY-29: easiest = the best gathering spot, most = the best spot, quickest = the biggest ready flip
        self.board_data()
        d = "NS2.MakeMoney.summary()"
        self.assertEqual(self.ev(d + ".easiest.what"), 'Herbs in Elwynn')
        self.assertEqual(self.ev(d + ".easiest.gold"), '4g')
        self.assertEqual(self.ev(d + ".most.what"), 'Killing gnolls')
        self.assertEqual(self.ev(d + ".most.where"), '4 min away')
        self.assertEqual(self.ev(d + ".quickest.what"), 'Flip 20 Coarse Thread')
        self.assertEqual(self.ev(d + ".quickest.gold"), '+90s')
        # the house: his own posts only, the flips watched, the best ready ones first
        self.assertEqual(self.ev(d + ".house.posts"), 1)
        self.assertEqual(self.ev(d + ".house.postValue"), 5000)
        self.assertEqual(self.ev(d + ".house.flips"), 3)
        self.assertEqual(self.ev("#" + d + ".house.top"), 2)
        self.assertEqual(self.ev(d + ".house.top[1].item"), '2320')
        # crafting: each crafting profession one line, the best craft or nothing; gathering is no crafting line
        self.assertEqual(self.ev("#" + d + ".crafts"), 2)
        self.assertEqual(self.ev(d + ".crafts[1].prof"), 'Tailoring')
        self.assertEqual(self.ev(d + ".crafts[1].best.row.name"), 'Linen Cloak')
        self.assertEqual(self.ev(d + ".crafts[2].prof"), 'Alchemy')
        self.assertIsNone(self.ev(d + ".crafts[2].best"))
        # farming bars: the best spots that pay, best first
        self.assertEqual(self.ev("#" + d + ".farms"), 3)
        self.assertEqual(self.ev(d + ".farms[3].label"), 'Ore in Westfall')

    def test_no_ready_flip_the_quickest_is_the_next_visits_posts(self):
        self.board_data()
        self.lua.execute("NS2.MakeMoney.flips = function() return {} end")
        self.assertEqual(self.ev("NS2.MakeMoney.summary().quickest.what"), 'Post 1 stacks')
        self.assertEqual(self.ev("NS2.MakeMoney.summary().quickest.where"), 'Your next house visit')
        self.lua.execute("NS2.plan.stacks = {}")
        self.assertIsNone(self.ev("NS2.MakeMoney.summary().quickest"))

    def test_the_board_draws_its_cards_and_a_card_starts_farming(self):
        self.board_data()
        self.lua.execute("T_f = NS2.MakeMoney.build(CreateFrame('Frame')); T_f:Show(); NS2.MakeMoney.setDetails(false)")
        B = "NS2.MakeMoney.widgets.board"
        self.assertEqual(self.ev(B + ".cards.easiest.what:GetText()"), 'Herbs in Elwynn')
        self.assertEqual(self.ev(B + ".cards.most.gold:GetText()"), '9g')
        self.assertEqual(self.ev(B + ".cards.quickest.btn.t:GetText()"), 'At your next house visit')
        self.assertEqual(self.ev(B + ".craft.lines[2].r:GetText()"), 'Not making money right now')
        self.assertEqual(self.ev(B + ".craft.bars[1].r:GetText()"), '9g/h')
        self.assertFalse(self.ev(B + ".craft.bars[4].l:IsShown()"))
        self.lua.execute("T_picked = nil; NS2.Farming.pickSpot = function(r, send) T_picked = r.key end; "
                         + B + ".cards.easiest.btn:GetScript('OnClick')()")
        self.assertEqual(self.ev("T_picked"), 'b')

    def test_short_counts_and_gold(self):
        self.assertEqual(self.ev("NS2.MakeMoney.count(236400)"), '236k')
        self.assertEqual(self.ev("NS2.MakeMoney.count(950)"), '950')
        self.assertEqual(self.ev("NS2.MakeMoney.gold(21530)"), '2g 15s')
        self.assertEqual(self.ev("NS2.MakeMoney.gold(1530)"), '15s 30c')


if __name__ == '__main__':
    unittest.main()
