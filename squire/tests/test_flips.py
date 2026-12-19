"""Flips (squire/spec/gold.md, "Flips"): the character switched to Banker buys at the house only goods his own scans saw sell
(AH-59c), where what a unit nets again beats its price by a fifth and by 1s (AH-74), on the house's own check; it buys nothing for its own
use? no: whoever is playing flips (MONEY-14; RULES.md retired the banker 11-15); what it bought rides to the house and Selling posts it again, never under its cost (AH-62, 62a)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'PriceData']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
EPOCH = 1795900000
ITEMS = ("fake.items[4306] = {'Solid Stone', 'l', 1, 25, 0, 'Trade Goods', 'Metal & Stone', 20, '', 0, 38, 7, 7}; "
         "fake.items[2592] = {'Wool Cloth', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 33, 7, 5}; "
         "fake.items[2840] = {'Copper Bar', 'l', 1, 10, 0, 'Trade Goods', 'Metal & Stone', 20, '', 0, 10, 7, 7}")
# Solid Stone: usual 15s, 25 sales on 5 days his scans confirmed (their median 14s 50c), 48 a day, 20 listed, the fifth
# unit at 9s (a dip). Wool Cloth dips too, but only 4 sales were confirmed.
PRICES = ("NS.PriceData = {fields = {'ref', 'normal', 'low7', 'lastday', 'qty', 'listings', 'sellers', 'scans', 'sales7', "
          "'soldDays', 'soldDay', 'soldP', 'p5', 'cls'}, markets = {['" + MARKET + "'] = {"
          "['4306'] = {1600, 1600, 1500, 1500, 20, 20, 5, 30, 25, 5, 4800, 1450, 900, 7}, "
          "['2592'] = {300, 300, 250, 250, 20, 20, 5, 30, 4, 2, 4800, 240, 150, 7}, "
          "['2840'] = {60, false, 50, false, 300, 20, 5, 30, false, false, 4800, false, 45, 7}}}}")
SILK = "fake.house.search[4306] = {commodity = true, rows = {{price = 950, qty = 10}, {price = 1000, qty = 10}, {price = 1500, qty = 40}}}"
WOOL = "fake.house.search[2592] = {commodity = true, rows = {{price = 150, qty = 10}}}"
COPPER = "fake.house.search[2840] = {commodity = true, rows = {{price = 45, qty = 40}}}"
NO_SCAN = ('{modules = {Auction = {v = 1, account = {scanState = {asked = {["' + MARKET + '"] = ' + str(EPOCH) + '}}}}, '
           '["House checks"] = {v = 1, account = {floor = {["' + MARKET + '"] = {value = 1, at = ' + str(EPOCH) + '}}}}}}')
# A module that wants something for the character itself: bought too (there is no banker).
SELF = '''
local _, FS = ...
FS.module('Wanter', {}):answer('houseBuys', function()
    return {{item = 2840, count = 20, maxUnit = 60, minutes = 30, why = 'For your own use'}}
end)
'''


class Base(SquireCase):
    before = SILK + '; ' + WOOL + '; ' + COPPER
    resting = False
    floor = 100       # the other gates are tested under AH-60's old 1s floor; AH-60b's 1g in SilverTests

    def setUp(self):
        self.s = self.make(plugs=PLUGS, saved=NO_SCAN)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.house.floor = 1; fake.house.autoAnswer = true; '
                   'fake.bags = {[0] = {size = 16, items = {}}}; fake.me.money = 500000')
        self.s.run(ITEMS)
        self.s.run(PRICES)
        self.s.run(self.before)
        self.s.module(SELF)
        self.s.login()
        if self.floor:
            self.s.run(f"for m in NS.each() do if m.name == 'Flips' then m.MIN_TRADE = {self.floor} end end")
        if self.resting:
            self.s.run("NS.setSetting('Characters', 'resting', true)")
        self.s.advance(4)
        self.s.frame(2)

    def rows(self, owner='Buying'):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == owner}

    def press(self, key='buy:Flips:4306', owner='Buying'):
        self.s.run(f"NS.bus.publish('Director.pressed', '{owner}', '{key}')")
        self.s.frame(3)

    def buys(self):
        return [b['kind'] for b in self.s.pyev('fake.house.buys') or []]

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')")}

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def check(self, item, levels):
        lv = ', '.join(f'{{price = {p}, qty = {q}}}' for p, q in levels)
        self.s.run("local s = ForeverSquireDB.modules['House checks'].account; s.checks = s.checks or {}; "
                   f"s.checks['{MARKET}'] = s.checks['{MARKET}'] or {{}}; "
                   f"s.checks['{MARKET}']['{item}'] = {{at = time(), levels = {{{lv}}}, mine = 0, commodity = true, "
                   f"low = {levels[0][0]}}}")
        self.s.run(f"NS.bus.publish('House checks.checked', '{item}')")
        self.s.frame(2)

    def buy_flip(self):
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        self.press()
        self.s.advance(0.5)
        self.press()
        self.s.advance(0.5)


class FlipTests(Base):
    def test_he_flips_only_what_his_scans_saw_sell_well_under_usual(self):
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        self.assertIn(4306, self.s.pyev('fake.house.searches'))                # AH-58: the feed's dip, after the gates
        gate = self.s.pyev("{NS.ask('Flips', 'gate', '2592')}")
        self.assertEqual(gate, [False, '4 sales confirmed in 7 days'])         # AH-59c: never on listings alone
        rows = self.rows()
        self.assertEqual(sorted(rows), ['buy:Flips:4306', 'buy:Wanter:2840'])  # his own want and the flip
        n = rows['buy:Flips:4306']
        self.assertEqual(n['words'], 'Price 20 Solid Stone')                    # AH-74: the 20 a fifth under, never the 40 at 15s
        self.assertIn('To resell: 20 at 10s or less, usually 15s: resold at the house', n['why'])
        self.press()
        self.s.advance(0.5)
        self.assertEqual(self.rows()['buy:Flips:4306']['words'], 'Buy 20 Solid Stone for 1g 95s')
        self.press()
        self.s.advance(0.5)
        self.assertEqual(self.buys()[:2], ['StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase'])   # then his own want's price (Q-SEC-04)
        self.assertTrue(self.s.ev("NS.ask('Flips', 'holds', '4306')"))       # AH-62: flip stock, at its cost
        self.assertEqual(self.s.ev("NS.ask('Flips', 'cost', '4306')"), 975)
        self.assertNotIn('buy:Flips:4306', self.rows())                        # never bought twice
        self.assertFalse(self.s.ev("NS.ask('Bought', 'boughtNow', '4306')"))  # SELL-20: a flip may be sold at once
        self.healthy()

    def test_no_flip_where_its_resale_is_not_a_fifth_over_its_price(self):                # AH-74 (12-04)
        # 12s: it nets about 13s 77c again, 15% over: no flip (was: 70% of usual, 10s 50c)
        self.s.run("fake.house.search[4306] = {commodity = true, rows = {{price = 1200, qty = 40}}}")
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        self.assertIn(4306, self.s.pyev('fake.house.searches'))
        self.assertNotIn('buy:Flips:4306', self.rows())
        self.assertEqual(self.s.pyev("NS.ask('Flips', 'flips')"), [])

    def test_the_flip_rides_to_the_house_and_selling_posts_it_again(self):
        self.buy_flip()
        self.s.run('fake.closeHouse()')
        self.s.advance(16)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.press(key='mail', owner='Mail')
        self.s.advance(2)
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.advance(2)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', '4306', 'bags')"), 20)
        self.assertTrue(self.s.ev("NS.ask('Flips', 'holds', '4306')"))       # held: still flip stock
        self.s.run('fake.time = fake.time + 3700')                             # its check is over an hour old now
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        f = self.fates()['4306']
        self.assertEqual(f['fate'], 'keep')                                    # AH-62a: it rides in the bags to the house
        self.assertIn('AH-62a', f['why'])
        self.check('4306', [(1500, 40)])                                       # the house's own check: a yes
        f = self.fates()['4306']
        self.assertEqual(f['fate'], 'house')
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        n = self.rows('Selling')['post']
        self.assertEqual(n['words'], 'Post 20 Solid Stone: 16s 20c each, 3g 24s')
        self.press(key='post', owner='Selling')
        [p] = self.s.pyev('fake.house.posts')
        self.assertEqual((p['kind'], p['id'], p['n'], p['unit']), ('PostCommodity', 4306, 20, 1620))
        self.healthy()


class GateTests(Base):
    def gate(self):
        return self.s.pyev("{NS.ask('Flips', 'gate', '4306')}")

    def row(self, **kw):
        cols = {'scans': 8, 'qty': 5}
        for k, v in kw.items():
            self.s.run(f"NS.PriceData.markets['{MARKET}']['4306'][{cols[k]}] = {v}")

    def test_no_count_of_scans_behind_its_price(self):                                    # AH-59d (12-04)
        self.row(scans=3)                                                                  # the sales proof is the bar
        self.assertTrue(self.gate()[0])

    def test_up_to_three_days_of_sales_may_be_listed(self):                               # MONEY-10a (12-04)
        self.row(qty=140)                                                                  # 48 sell a day: 3 days is 144
        self.assertTrue(self.gate()[0])
        self.row(qty=150)
        self.assertEqual(self.gate(), [False, '150 listed, 48 sell a day'])

    def test_the_1s_is_the_whole_trades(self):                                  # AH-74, AH-60, AH-60a (12-04)
        # usual 1s 50c, the fifth unit 90c: 95c and 1s are a fifth under what a unit nets again (about 1s 36c)
        self.s.run(f"NS.PriceData.markets['{MARKET}']['4306'] = {{160, 160, 150, 150, 20, 20, 5, 30, 25, 5, 4800, 145, 90, 7}}")
        self.check('4306', [(95, 10), (100, 10)])
        f = self.s.pyev("(function() for m in NS.each() do if m.name == 'Flips' then return m.houseFlip('4306') end end end)()")
        self.assertEqual(f['count'], 20)
        self.assertEqual(self.s.pyev("NS.ask('Flips', 'flips')"), [])   # 50g spare: AH-60's bar is 10s, it makes about 7s 70c
        self.s.run('fake.me.money = 48916')                                               # under 5g spare
        # AH-60a: no gold an hour measured: 5 minutes at 2g an hour (16s 66c) is the bar
        self.assertEqual(self.s.pyev("NS.ask('Flips', 'flips')"), [])
        # Thumpwell's measured 14s 51c an hour (12-04): 5 minutes of it is 1s 20c, and the 7s 70c flip is made
        self.s.run("NS.test = NS.test or {}; NS.test.patch = {['Gold.rate'] = function() return 1451 end}; "
                   + VendorMinutesTests.PATCH)
        [f] = self.s.pyev("NS.ask('Flips', 'flips')")
        self.assertEqual((f['item'], f['count']), ('4306', 20))


class SilverTests(Base):
    """AH-60b (12-09, "i don't wanna flip reagents for small amounts of silver"): a flip makes at least 1g."""
    floor = None

    def F(self, what):
        return self.s.pyev("(function() for m in NS.each() do if m.name == 'Flips' then return m end end end)()" + what)

    def test_a_flip_that_makes_only_silver_is_none(self):
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        self.assertIn(4306, self.s.pyev('fake.house.searches'))                # the dip is still checked
        self.assertNotIn('buy:Flips:4306', self.rows())                        # 20 Solid Stone a fifth under: about 80s
        self.assertEqual(self.s.pyev("NS.ask('Flips', 'flips')"), [])
        self.assertEqual(self.F('.minTrade(0)'), 10000)                        # no rate: 5 minutes at 2g an hour is 16s 66c

    def test_more_than_a_gold_of_his_minutes_still_raises_it(self):                       # AH-60a
        self.s.run("NS.test = NS.test or {}; NS.test.patch = {['Gold.rate'] = function() return 240000 end}; "
                   + VendorMinutesTests.PATCH)
        self.assertEqual(self.F('.minTrade(0)'), 20000)                        # 24g an hour: 5 minutes is 2g


class VendorMinutesTests(Base):
    PATCH = ("local real = NS.ask; NS.ask = function(m, a, x, ...) "
             "local p = NS.test.patch and NS.test.patch[m .. '.' .. a]; "
             "if p then local v = p(x, ...); if v ~= nil then return v end end "
             "return real(m, a, x, ...) end")

    def spend(self, rate):
        s = self.s
        s.run("NS.test = NS.test or {}; NS.test.patch = {['Travel.minutes'] = function() return 2 end, "
              f"['Gold.rate'] = function() return {rate or 'false'} end, "
              f"['Gold.minutes'] = function(c) return {rate or 'false'} and c / ({rate or 1}) * 60 end}}; " + self.PATCH)
        s.run("for m in NS.each() do if m.name == 'Flips' then m.vendorFlips = function() return {{item = '4306', "
              "count = 20, unit = 300, cost = 6000, resale = 1300, profit = 20000, place = {map = 1453, x = 0.5, y = 0.5}, "
              "vendorName = 'Someone', why = 'test'}} end end end; fake.time = fake.time + 5")
        return s.pyev("NS.ask('Flips', 'spend')")

    def test_with_no_gold_rate_a_vendor_flip_weighs_its_profit(self):                     # AH-61c (12-04)
        [a] = self.spend(None)
        self.assertAlmostEqual(a['minutes'], 20000 / 20000 * 60 - 2 - 1)                  # 2g an hour, less trip and post
        [a] = self.spend(10000)                                                            # a rate: Gold's own minutes
        self.assertAlmostEqual(a['minutes'], 20 * 1300 / 10000 * 60 - 2 - 1)


class CostTests(Base):
    before = SILK + "; fake.bags[0].items[3] = {id = 4306, count = 20}"

    def test_flip_stock_waits_until_the_house_pays_its_cost(self):
        self.s.run(f"ForeverSquireDB.modules.Flips.chars['{ME}'].stock = {{['4306'] = {{count = 20, unit = 1600, at = time()}}}}")
        self.check('4306', [(1500, 40)])                                       # the house nets about 15s 28c a unit
        f = self.fates()['4306']
        self.assertEqual(f['fate'], 'bank')                                    # AH-62: never under what it cost
        self.assertEqual(f['why'], 'Bought to resell at 16s each: it waits until the house pays more (AH-62)')
        self.s.run(f"ForeverSquireDB.modules.Flips.chars['{ME}'].stock['4306'].unit = 1200")
        self.s.run("NS.bus.publish('House checks.checked', '4306')")
        self.assertEqual(self.fates()['4306']['fate'], 'house')


class ClothTests(Base):
    def test_cloth_is_flipped_like_anything_else(self):
        # 11-28: only the cloth for bandages and the herbs for healing potions are never bought (FIGHT-03c, 04c)
        self.s.run("fake.items[4306][7] = 'Cloth'; fake.items[4306][13] = 5")
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        no = self.s.pyev("NS.ask('Buying', 'debug')")['rejected'] or {}
        self.assertFalse(isinstance(no, dict) and no.get('Flips:4306'))

    def test_cloth_for_the_bandages_is_never_bought(self):
        self.s.run("fake.items[4306][7] = 'Cloth'; fake.items[4306][13] = 5")
        no = self.s.pyev("NS.ask('Buying', 'refusal', {item = '4306', by = 'First Aid'})")
        self.assertIn('FIGHT-03c', no or '')
        self.assertIsNone(self.s.pyev("NS.ask('Buying', 'refusal', {item = '4306', by = 'Crafting'})"))


class RestingTests(Base):
    resting = True

    def test_a_resting_character_does_not_flip(self):
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        self.assertEqual(self.s.pyev('fake.house.searches'), [2840])          # his own buy only; no dips
        self.assertEqual(list(self.rows()), ['buy:Wanter:2840'])
        self.assertEqual(self.s.pyev("NS.ask('Flips', 'flips')"), [])


class CarriedTests(SquireCase):
    def test_arthasforever2s_flip_stock_is_carried(self):
        s = self.make(plugs=PLUGS, saved=NO_SCAN)
        s.run("NS.imported = {stamp = 7, from = 'ArthasForever2', buckets = {Flips = {flipStock = {['" + ME + "'] = "
              "{at = 1, src = 'live', v = {['4306'] = {count = 12, unit = 90, at = " + str(EPOCH) + "}}}}}}}")
        s.login()
        self.assertTrue(s.ev("NS.ask('Flips', 'holds', '4306')"))
        self.assertEqual(s.ev("NS.ask('Flips', 'cost', '4306')"), 90)


if __name__ == '__main__':
    unittest.main()
