"""Selling at the house (squire/spec/gold.md): what goes to the house, a vendor or the bank (BAG-02, AH-01, SELL-05..07),
the price rule (AH-06..19), the house's checks first and posting only inside his press (AH-27, Q-SEC-01), never under a
full scan (AH-34), what a post's answer does (AH-21, 21a, 22, Q-AH-24), how a listing ended by mail (AH-12, Q-AH-03,
Q-MAIL-17, 18), and a stuck listing cancelled on his press (AH-26)."""
import sys
import unittest

from harness import NO_POTION_BUYS, ROOT, SquireCase

sys.path.insert(0, str(ROOT))
from forever import store, sync          # noqa: E402

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'PriceData']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
EPOCH = 1795900000
ITEMS = ("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
         "fake.items[2592] = {'Wool Cloth', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 33, 7, 5}; "
         "fake.items[2838] = {'Heavy Stone', 'l', 1, 25, 0, 'Trade Goods', 'Parts', 20, '', 0, 15, 7, 7}; "
         "fake.items[4306] = {'Silk Cloth', 'l', 1, 25, 0, 'Trade Goods', 'Cloth', 20, '', 0, 38, 7, 5}; "
         "fake.items[6219] = {'Arclight Spanner', 'l', 1, 10, 0, 'Trade Goods', 'Parts', 1, '', 0, 30, 7, 1}")
# ref, low7 (the usual price, DATA-03), soldDay (units a day x 100 his scans confirmed, DATA-04b)
PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
          "['2589'] = {120, 100, 1200}, ['2592'] = {300, 250, 4800}, ['2838'] = {16, 16, false}, "
          "['4306'] = {160, 150, 1200}, ['6219'] = {5000, 4000, 100}}}}")
LINEN = "fake.bags = {[0] = {size = 16, items = {[2] = {id = 2589, count = 20}}}}"
LINEN_HOUSE = "fake.house.search[2589] = {commodity = true, rows = {{price = 110, qty = 40}, {price = 120, qty = 20}}}"
# Q-AH-05: the house was asked for a full scan just now, so none starts while these tests sell; Q-AH-02: the house has
# quoted a deposit under 1s, so the minimum is 1c (Forever's since 11-17)
NO_SCAN = ('{modules = {Auction = {v = 1, account = {scanState = {asked = {["' + MARKET + '"] = ' + str(EPOCH) + '}}}}, '
           '["House checks"] = {v = 1, account = {floor = {["' + MARKET + '"] = {value = 1, at = ' + str(EPOCH) + '}}}}}}')
KEEPER = '''
local _, FS = ...
FS.module('Keeper', {}):answer('claims', function()
    return {{item = 2592, where = 'bank', never = {'sell'}, why = 'kept for a test'}}
end)
'''


class Base(SquireCase):
    before = ''
    extra = None
    crafting = True
    saved = NO_SCAN

    def setUp(self):
        self.s = self.make(plugs=PLUGS, saved=self.saved)
        self.s.run(NO_POTION_BUYS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.house.floor = 1')
        self.s.run(ITEMS)
        self.s.run(PRICES)
        self.s.run(self.before)
        if self.crafting:                  # a Crafting module stands in: until one says what its routes need,
            self.s.module("local _, FS = ...; FS.module('Craft routes standin', {})")   # materials are never sold
        if self.extra:
            self.s.module(self.extra)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')")}

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']
        return None

    def press(self, owner='Selling', key='post'):
        self.s.run(f"NS.bus.publish('Director.pressed', '{owner}', '{key}')")
        self.s.frame(3)

    def open_house(self, answer=True):
        self.s.run('fake.openHouse()')
        self.s.advance(1.5)                                    # the house is read a beat after it opens
        if answer:
            for i in sorted(set(self.s.pyev('fake.house.searches') or [])):
                self.s.run(f'fake.house.answer({i})')
            self.s.frame(3)

    def posts(self):
        return self.s.pyev('fake.house.posts') or []

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def check(self, item, levels, commodity=True):
        """A check of the house's own, as if just searched."""
        lv = ', '.join(f'{{price = {p}, qty = {q}}}' for p, q in levels)
        self.s.run("local s = ForeverSquireDB.modules['House checks'].account; s.checks = s.checks or {}; "
                   f"s.checks['{MARKET}'] = s.checks['{MARKET}'] or {{}}; "
                   f"s.checks['{MARKET}']['{item}'] = {{at = time(), levels = {{{lv}}}, mine = 0, "
                   f"commodity = {'true' if commodity else 'false'}, low = {levels[0][0] if levels else 'nil'}}}")

    def quote(self, item, count, levels, commodity=True):
        lv = ', '.join(f'{{price = {p}, qty = {q}}}' for p, q in levels)
        return self.s.pyev("(function() for m in NS.each() do if m.name == 'House prices' then return m.quote('" + item + "', "
                           + str(count) + ", {at = time(), mine = 0, commodity = " + ('true' if commodity else 'false')
                           + ", levels = {" + lv + "}}) end end end)()")

    def record(self, item, fields):
        self.s.run(f"local s = ForeverSquireDB.modules.Selling.account; s.records = s.records or {{}}; "
                   f"s.records['{MARKET}'] = s.records['{MARKET}'] or {{}}; s.records['{MARKET}']['{item}'] = {fields}")


class WhiteGearTests(Base):
    """SELL-07b (11-30 later, his pick "vendor unless proven": "why are all these white armor pieces waiting on the bank?
    and why itsn't it selling the white weapons?")."""
    before = ("fake.items[14087] = {'Beaded Cuffs', 'l', 1, 8, 3, 'Armor', 'Cloth', 1, 'INVTYPE_WRIST', 0, 16, 4, 1}; "
              "fake.items[99001] = {'Fine Bracers', 'l', 2, 30, 20, 'Armor', 'Cloth', 1, 'INVTYPE_WRIST', 0, 200, 4, 1}; "
              "fake.equip[9] = {id = 99001}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 14087, count = 1}}}}; "
              "NS.PriceData = {fields = {'ref', 'low7', 'soldDay', 'sales7', 'soldDays'}, markets = {['" + MARKET + "'] = {"
              "['14087'] = {190, 190, 0, 0, 0}}}}")

    def test_white_gear_never_seen_to_sell_goes_to_a_vendor(self):
        f = self.fates()['14087']
        self.assertEqual((f['fate'], f['rule']), ('vendor', 'SELL-07b'))

    def test_white_gear_the_scans_saw_sell_keeps_the_house(self):
        self.s.run("NS.PriceData.markets['" + MARKET + "']['14087'] = {190, 190, 1200, 12, 4}")
        self.s.run("NS.bus.publish('Prices.indexed')")
        self.assertNotEqual(self.fates()['14087'].get('rule'), 'SELL-07b')


class FateTests(Base):
    before = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}, [2] = {id = 2838, count = 20}, "
              "[3] = {id = 2592, count = 20}, [4] = {id = 6219, count = 1}}}}")
    extra = KEEPER

    def test_nothing_goes_to_the_house_without_its_own_check(self):
        f = self.fates()['2589']
        self.assertEqual(f['fate'], 'bank')                        # BANK-07: it waits for the house's check
        self.assertTrue(f['free'])
        self.check('2589', [(110, 40)])
        self.s.run("NS.bus.publish('House checks.checked', '2589')")
        f = self.fates()['2589']
        self.assertEqual(f['fate'], 'house')                       # AH-01: the house's own check within the hour
        self.assertIn('matching the cheapest other listing', f['why'])
        self.s.run('fake.time = fake.time + 3601')                 # CITY-20: an hour old is no yes
        self.assertEqual(self.fates()['2589']['fate'], 'bank')

    def test_the_house_gets_a_week_of_sales_and_a_vendor_the_rest(self):                   # AH-66 (11-29)
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay', 'sales7', 'soldDays', 'sold7'}, markets = {['" + MARKET
                   + "'] = {['2589'] = {120, 100, 1200, 25, 5, 25}}}}")
        self.s.run("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}, [5] = {id = 2589, count = 20}, "
                   "[6] = {id = 2589, count = 20}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.check('2589', [(110, 40)])
        self.s.run("NS.bus.publish('House checks.checked', '2589')")
        self.s.frame(3)
        by = {f['slot']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") if f['item'] == '2589'}
        self.assertEqual(by[1]['fate'], 'house')                   # 0 before it: within the week's 25
        self.assertEqual(by[5]['fate'], 'house')                   # 20 before it
        self.assertEqual(by[6]['fate'], 'vendor')                  # 40 before it: past the week
        self.assertIn('AH-66', by[6]['why'])
        self.healthy()

    def test_farming_what_sells_often_goes_to_the_house_first(self):                     # FARM-57 (11-29)
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay', 'sales7', 'soldDays'}, markets = {['" + MARKET + "'] = {"
                   "['2589'] = {120, 100, 1200, 40, 5}}}}")
        self.assertEqual(self.fates()['2589']['fate'], 'bank')                       # not farming: the check first
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.s.frame(3)
        f = self.fates()['2589']
        self.assertEqual(f['fate'], 'house')                                        # proven: a stop at the house
        self.assertIn('FARM-57', f['why'])
        self.s.run("NS.PriceData.markets['" + MARKET + "']['2589'] = {120, 100, 1200, 4, 2}")
        self.s.run("NS.bus.publish('Prices.indexed')")                     # OTHER-11f: the feed read again
        self.s.frame(3)
        self.assertEqual(self.fates()['2589']['fate'], 'bank')                       # too few sales: the bank

    def test_a_vendor_paying_90_percent_of_the_house_net_takes_it(self):
        f = self.fates()['2838']                                   # 15c from a vendor, 16c usual: 15c 20 after the cut
        self.assertEqual(f['fate'], 'vendor')
        self.assertIn('SELL-05', f['why'])
        self.check('2838', [(16, 50)])                             # the house's own yes does not change it
        self.assertEqual(self.fates()['2838']['fate'], 'vendor')
        self.s.run("fake.windows.merchant = true; fake.npc(1257, 'Keldric Boucher')")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        listed = [j['item'] for j in self.s.pyev("NS.ask('Vendor', 'saleList')")]
        self.assertEqual(listed, ['2838'])                         # shown first, sold at the next press (SELL-09)
        self.assertEqual(self.need('Vendor', 'sell')['words'], 'Sell junk: Heavy Stone, 3s 0c')   # SELL-19

    def test_claimed_and_kept_things_are_never_sold(self):
        for item in ('2592', '6219'):
            self.check(item, [(260, 10)], commodity=item == '2592')
        f = self.fates()
        self.assertEqual(f['2592']['fate'], 'bank')                # claimed: its claim decides, never the house
        self.assertNotIn('free', f['2592'])
        self.assertEqual(f['6219']['fate'], 'bank')                # a crafting tool: never sold
        self.assertNotIn('6219', [c['item'] for c in self.s.pyev("NS.ask('Selling', 'houseChecks')")])

    def test_the_house_gives_up_after_three_returns_and_a_vendor_takes_it(self):
        self.record('2589', '{streak = 3, ask = 110}')
        self.check('2589', [(110, 40)])
        f = self.fates()['2589']
        self.assertEqual(f['fate'], 'vendor')                      # AH-12: the house's "no"
        self.assertEqual(f['why'], 'The house will not sell it at a profit (SELL-06)')


FOREVER = 'US:Forever:Alliance'
FOLD_SAVED = ('{modules = {Selling = {v = 1, account = {records = {["' + FOREVER + '"] = {["2589"] = {ask = 41, at = 5}, '
              '["2592"] = {ask = 9, at = 1}}, ["' + MARKET + '"] = {["2592"] = {ask = 28, at = 3}}}, '
              'listings = {["' + FOREVER + '"] = {{item = "2589", count = 2, at = 5}}, ["' + MARKET + '"] = '
              '{{item = "2592", count = 1, at = 6}}}}}}}')


class FoldTests(Base):
    saved = FOLD_SAVED

    def test_the_forever_realms_records_join_the_camwow_houses(self):                    # AH-71a (12-04)
        recs = self.s.pyev('ForeverSquireDB.modules.Selling.account.records')
        self.assertNotIn(FOREVER, recs)
        self.assertEqual(recs[MARKET]['2589']['ask'], 41)                                 # moved
        self.assertEqual(recs[MARKET]['2592']['ask'], 28)                                 # the newer kept
        lists = self.s.pyev('ForeverSquireDB.modules.Selling.account.listings')
        self.assertNotIn(FOREVER, lists)
        self.assertEqual(sorted(l['item'] for l in lists[MARKET]), ['2589', '2592'])


class NoPriceTests(Base):
    before = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}, [2] = {id = 4234, count = 5}}}}; "
              "fake.items[4234] = {'Heavy Leather', 'l', 1, 25, 0, 'Trade Goods', 'Leather', 20, '', 0, 60, 7, 6}")

    def test_an_item_the_feed_lacks_goes_to_a_vendor_but_never_on_a_missing_feed(self):
        self.assertEqual(self.fates()['4234']['fate'], 'vendor')               # SELL-06: the house has no price for it
        self.assertIn('The house has no price for it', self.fates()['4234']['why'])
        self.s.run('NS.PriceData = nil')                                       # the app has not written its prices
        self.s.frame(1)                  # 11-29: Bags shares its answer within a frame; the feed never vanishes mid-frame in game
        self.assertEqual(self.fates()['4234']['fate'], 'bank')                 # nothing on a guess
        self.assertEqual(self.fates()['2589']['fate'], 'bank')


class NoHouseTests(Base):
    """SELL-07a (11-30: "why are you keeping old gear and old food and water in my bags": a realm we have no house prices
    for)."""
    before = ("NS.PriceData = nil; fake.me.class = {'Hunter', 'HUNTER', 3}; fake.me.level = 6; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2092, count = 1}, [2] = {id = 159, count = 5}, "
              "[3] = {id = 2589, count = 1}, [4] = {id = 1179, count = 5}}}}; "
              "fake.items[1179] = {'Ice Cold Milk', 'l', 1, 15, 5, 'Consumable', 'Food & Drink', 20, '', 0, 6, 0, 5}; "
              "fake.items[2092] = {'Worn Dagger', 'l', 1, 2, 1, 'Weapon', 'Dagger', 1, 'INVTYPE_WEAPON', 0, 7, 2, 15}; "
              "fake.items[159] = {'Refreshing Spring Water', 'l', 1, 5, 1, 'Consumable', 'Food & Drink', 20, '', 0, 1, 0, 5}")

    def test_old_gear_and_drink_go_to_a_vendor_and_a_material_waits(self):
        f = self.fates()
        self.assertEqual(f['159']['fate'], 'vendor')
        self.assertIn('No house prices for your realm', f['159']['why'])
        self.assertEqual(f['2589']['fate'], 'bank')                             # a material: maybe worth more at the house
        self.assertNotEqual(f['2092']['fate'], 'bank')                          # gear: worn, judged or sold, never banked


class BinTests(Base):
    before = (LINEN + "; NS.imported = {stamp = 7, from = 'ArthasForever2', buckets = {Bags = {holdBin = {['" + ME + "'] = "
              "{at = 1, v = {['2589'] = {at = 1, by = 'him'}}}}}}}")

    def test_his_holding_bin_is_never_sold(self):
        self.check('2589', [(110, 40)])
        self.assertTrue(self.s.ev("NS.ask('Bags', 'binned', '2589')"))
        self.assertEqual(self.fates()['2589']['fate'], 'keep')     # BAG-33: where it is: never sold, never banked


class WonBinTests(Base):
    """BAG-33c (12-05: Brightwell's Shadow Wand and Azure Stormsewn Cord, bought by the addon, were taken from the mail
    three minutes later and went in his bin as buys of his own)."""
    def test_the_addons_buy_taken_late_stays_out_and_his_own_goes_in(self):
        self.s.run("NS.bus.publish('Buying.bought', {item = '2592', n = 1, by = 'Gear', want = 'Gear:2592', total = 300, "
                   "unit = 300})")
        self.s.advance(180)                                                     # taken 3 minutes after the buy
        self.s.run("NS.bus.publish('Mail.won', '2592')")
        self.assertFalse(self.s.ev("NS.ask('Bags', 'binned', '2592')"))
        self.s.run("NS.bus.publish('Mail.won', '4306')")                       # one he bought himself
        self.s.run("fake.bags = {[0] = {size = 16, items = {[2] = {id = 4306, count = 5}}}}")   # BAG-33d: once held
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertTrue(self.s.ev("NS.ask('Bags', 'binned', '4306')"))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def letters(self, *items):
        rows = ', '.join("{sender = 'Stormwind Auction House', subject = 'Auction won: x', items = {{id = %d, count = 5}}}" % i
                         for i in items)
        self.s.run("fake.inbox = {" + rows + "}; fake.windows.mail = true")
        self.s.fire('MAIL_SHOW')
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.advance(1)

    def test_his_own_letter_taken_by_hand_puts_it_in_the_bin_once_in_the_bags(self):   # BAG-33d (12-10)
        """BAG-33d (12-10, Brightwell's healing potions: "if i buy them for myself they should stay in my bags")."""
        self.s.run("NS.bus.publish('Buying.bought', {item = '2592', n = 5, by = 'Gear', want = 'Gear:2592', total = 300, "
                   "unit = 60})")
        self.letters(4306, 2592)                                                  # his silk, the addon's wool
        self.assertFalse(self.s.ev("NS.ask('Bags', 'binned', '4306')"))          # still in the mail: not held yet
        self.s.run("fake.inbox = {}; fake.windows.mail = false")                  # taken by hand, no Mail row press
        self.s.fire('MAIL_CLOSED')
        self.s.run("fake.bags = {[0] = {size = 16, items = {[2] = {id = 4306, count = 5}, [3] = {id = 2592, count = 5}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertTrue(self.s.ev("NS.ask('Bags', 'binned', '4306')"))
        self.assertFalse(self.s.ev("NS.ask('Bags', 'binned', '2592')"))          # BAG-33c: the addon's stays out
        self.assertEqual(self.fates()['4306']['fate'], 'keep')                    # never banked, mailed or sold
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class CarriedTests(Base):
    before = ("NS.imported = {stamp = 7, from = 'ArthasForever2', buckets = {Auction = {"
              "houseRecord = {['" + MARKET + "|2589'] = {at = 1, src = 'live', v = {streak = 2, ask = 115, lost = 40}}}, "
              "houseQuirks = {account = {at = 1, src = 'live', v = {copper = true}}}}}}")

    def test_arthasforever2s_records_of_how_listings_ended_are_carried(self):
        rec = self.s.pyev("NS.ask('Selling', 'record', '2589')")
        self.assertEqual((rec['streak'], rec['ask'], rec['lost']), (2, 115, 40))    # the give-up counts on
        self.assertTrue(self.s.ev("NS.ask('Selling', 'quirks').copper"))             # AH-19b answered already
        saved = self.s.logout()
        s2 = self.make(plugs=PLUGS, saved=saved)
        s2.module("local _, FS = ...; FS.module('Craft routes standin', {})")
        s2.run("NS.imported = nil")
        s2.login()
        self.assertEqual(s2.ev("NS.ask('Selling', 'record', '2589').streak"), 2)   # once, and kept


class PriceTests(Base):
    def test_a_slow_item_matches_the_cheapest_and_lists_what_sells_in_a_day(self):
        q = self.quote('2589', 20, [(110, 40), (120, 20)])
        self.assertEqual((q['action'], q['unit'], q['count'], q['code']), ('post', 110, 12, 'match'))   # AH-07a, AH-09a: a day's 12

    def test_a_busy_item_sits_up_to_8_percent_over_the_cheapest(self):
        q = self.quote('2592', 10, [(260, 10)])
        self.assertEqual((q['unit'], q['code']), (280, 'busy'))   # AH-08a: 48 a day
        self.record('2592', '{streak = 1}')
        self.assertEqual(self.quote('2592', 10, [(260, 10)])['unit'], 260)   # back unsold once: it matches

    def test_one_a_hair_above_a_listing_matches_it_and_bait_is_ignored(self):
        q = self.quote('2589', 5, [(15, 1), (105, 10)])
        self.assertTrue(q['bait'])                                 # AH-08: under 20% of usual, alone
        self.assertEqual(q['unit'], 105)

    def test_never_under_its_floor(self):
        q = self.quote('2589', 5, [(70, 10), (75, 5)])
        self.assertEqual((q['action'], q['code']), ('hold', 'below_floor'))   # AH-06: 80% of usual
        self.assertEqual(self.quote('2589', 5, [(200, 5)])['unit'], 130)     # at most 130% of usual

    def test_alone_115_percent_then_a_tenth_less_for_each_return(self):
        self.assertEqual(self.quote('2589', 5, [])['unit'], 115)            # AH-07, AH-14
        self.record('2589', '{streak = 1, ask = 115}')
        self.assertEqual(self.quote('2589', 5, [])['unit'], 90)
        self.record('2589', '{streak = 3}')
        self.assertEqual(self.quote('2589', 5, [])['code'], 'gave_up')      # AH-12

    def test_while_the_1s_minimum_deposit_stands_what_came_back_waits(self):
        self.s.run(f"ForeverSquireDB.modules['House checks'].account.floor['{MARKET}'].value = 100")
        self.assertEqual(self.quote('2589', 5, [])['action'], 'post')       # never back unsold: it lists
        self.record('2589', '{streak = 1, ask = 115}')
        self.assertEqual(self.quote('2589', 5, [])['code'], 'deposit_floor')   # AH-13

    def test_a_single_item_rounded_to_silver_past_the_cheapest_is_not_listed(self):
        self.s.run("ForeverSquireDB.modules.Selling.account.quirks = {copper = false}")   # AH-19b: copper refused
        q = self.quote('4306', 1, [(160, 3)], commodity=False)
        self.assertEqual((q['action'], q['code']), ('hold', 'no_silver_price'))          # AH-19a
        self.s.run("ForeverSquireDB.modules.Selling.account.quirks = {}")
        q = self.quote('4306', 1, [(160, 3)], commodity=False)
        self.assertEqual((q['unit'], q['copperTest']), (160, True))                      # the next single post tests it


class PostTests(Base):
    before = LINEN + '; ' + LINEN_HOUSE

    def test_checks_run_first_then_his_press_posts(self):
        self.s.run('fake.openHouse()')
        self.s.advance(1.5)
        n = self.need('Selling', 'post')
        self.assertEqual(n['words'], 'Checking prices at the house... 1 left')     # AH-28: nothing to press yet
        self.assertTrue(n['wait'])
        self.assertEqual(n['why'], 'Searching: Linen Cloth (In your bags: is it worth posting?)')   # AH-28a
        self.assertEqual(self.s.pyev('fake.house.searches'), [2589])
        self.assertEqual(self.s.ev("NS.ask('Auction', 'scanning')"), False)
        self.s.run('fake.house.answer(2589)')
        self.s.frame(3)
        n = self.need('Selling', 'post')
        self.assertEqual(n['words'], 'Post 12 Linen Cloth: 1s 10c each, 13s 20c')   # AH-24
        self.assertIsNone(n.get('wait'))
        self.s.advance(20)
        self.assertEqual(self.posts(), [])                         # Q-SEC-01: only inside his press
        self.press()
        [p] = self.posts()
        self.assertEqual((p['kind'], p['n'], p['unit'], p['duration']), ('PostCommodity', 12, 110, 3))   # AH-05: 24 h
        self.assertIn('Posted 12 Linen Cloth at 1s 10c each.', self.chat())
        [l] = self.s.pyev("NS.ask('Selling', 'listings')")
        self.assertEqual((l['item'], l['count'], l['unit'], l['auction']), ('2589', 12, 110, 501))
        self.s.advance(1)
        self.assertIsNone(self.need('Selling', 'post'))            # AH-09a: the 12 up cover what sells in a day
        self.assertIn('your 12 listed already cover', self.fates()['2589']['why'])   # banked for the next check
        self.healthy()

    def test_while_the_checks_run_the_row_waits(self):
        self.s.run('fake.house.search[2592] = {commodity = true, rows = {{price = 260, qty = 5}}}; '
                   'fake.bags[0].items[3] = {id = 2592, count = 10}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.check('2589', [(110, 40)])
        self.s.run('fake.openHouse()')
        self.s.advance(1.5)
        n = self.need('Selling', 'post')
        self.assertEqual(n['words'], 'Checking prices at the house... 1 left')     # AH-28
        self.assertTrue(n['wait'])
        self.assertEqual(n['working'], {'words': 'Checking prices at the house... 1 left', 'frac': 0})   # UI-28b
        self.press()
        self.assertEqual(self.posts(), [])                         # AH-27: checks first

    def test_a_confirm_the_house_wants_is_made_in_the_same_press(self):
        self.s.run("fake.house.postAnswer = 'confirm'")
        self.open_house()
        self.press()
        self.assertEqual([p['kind'] for p in self.posts()], ['PostCommodity', 'ConfirmPostCommodity'])   # Q-AH-24
        self.assertIn('Posted 12 Linen Cloth', self.chat())

    def test_a_warning_waits_for_the_next_press_to_confirm(self):
        self.s.run("fake.house.postAnswer = 'warning'")
        self.open_house()
        self.press()
        self.assertEqual(self.need('Selling', 'post')['words'], 'Confirm 12 Linen Cloth: 1s 10c each')   # AH-22
        self.s.run("fake.house.postAnswer = 'created'")
        self.press()
        self.assertEqual([p['kind'] for p in self.posts()], ['PostCommodity', 'ConfirmPostCommodity'])

    def test_a_post_with_no_answer_is_left_for_this_visit(self):
        self.s.run("fake.house.postAnswer = 'silent'")
        self.open_house()
        self.press()
        self.assertTrue(self.need('Selling', 'post')['words'].startswith('Waiting for the house: Linen Cloth'))   # AH-65
        self.press()
        self.assertEqual(len(self.posts()), 1)                     # one at a time
        self.s.advance(9)
        self.assertIsNone(self.need('Selling', 'post'))            # AH-21: let go after 8 s, AH-25: off until next visit
        self.assertEqual(self.s.pyev("NS.ask('Selling', 'passed', '2589')")['why'], 'no answer from the house')
        self.s.run('fake.closeHouse()')
        self.assertIn('Not done at the house this visit (1): Linen Cloth (not posted). Each row says why.', self.chat())   # AH-64
        self.healthy()

    def test_a_refusal_that_stays_gives_the_house_up_at_once(self):
        self.s.run("fake.house.postAnswer = 'refused'; fake.house.errorCode = 13")         # RepairItem
        self.open_house()
        self.press()
        rec = self.s.pyev("NS.ask('Selling', 'record', '2589')")
        self.assertEqual((rec['refused'], rec['refusedWhy']), (2, 'it must be repaired first'))   # AH-21a
        self.assertTrue(self.s.ev("NS.ask('House prices', 'gaveUp', '2589')"))
        self.assertEqual(self.fates()['2589']['fate'], 'vendor')

    def test_the_purse_never_counts_as_a_refusal(self):
        self.s.run("fake.house.postAnswer = 'refused'; fake.house.errorCode = 1")          # NotEnoughMoney
        self.open_house()
        self.press()
        self.assertIsNone(self.s.ev("NS.ask('Selling', 'record', '2589').refused"))
        self.assertTrue(self.s.pyev("NS.ask('Selling', 'passed', '2589')"))                # left for this visit

    def test_8_hours_only_for_a_moving_price_in_his_busy_hours(self):
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay', 'last'}, markets = {['" + MARKET + "'] = "
                   "{['2589'] = {120, 100, 1200, 160}}}}; fake.house.hour = 15")          # moved a third; 3 pm
        self.open_house()
        self.press()
        self.assertEqual(self.posts()[0]['duration'], 2)            # AH-05: 8 h, its deposit under the 24 h one
        self.s.run('fake.house.hour = 1; fake.bags[0].items[2] = {id = 2589, count = 20}; '
                   "ForeverSquireDB.modules.Selling.account.listings = {}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.press()
        self.assertEqual(self.posts()[1]['duration'], 3)            # at 1 am the 8 h would run to dawn: 24 h (Q-AH-39)

    def test_the_visits_checks_go_to_the_app_as_a_check_scan(self):
        self.open_house()
        self.s.run('fake.closeHouse()')
        [scan] = [x for x in self.s.pyev("NS.ask('Auction', 'scans')") if x.get('checks')]  # DATA-02a
        self.assertEqual(scan['rows'], ['2589,40,4400,0,0,0,0\n2589,20,2400,0,0,0,0'])   # DATA-30: packed
        self.assertTrue(scan['partial'])
        self.assertTrue(scan['id'].endswith(':checks'))
        db = store.connect(':memory:')                              # the app imports it as it did ArthasForever2's
        imported, _ = store.import_saved(db, sync.squire_scans({'ForeverSquireDB': self.s.pyev('ForeverSquireDB')}), now=scan['at'])
        self.assertIn(scan['id'], imported)

    def test_away_in_town_a_yes_within_the_hour_is_a_stop_at_the_house(self):
        self.open_house()
        self.s.run('fake.closeHouse()')
        self.s.frame(2)
        n = self.need('Selling', 'house')
        self.assertEqual((n['words'], n['urgency']), ('Post 1 thing at the house', 'soon'))   # CITY-20
        self.assertIn(n['place']['npc'], (8670, 8719, 15659))      # Stormwind's own, never a neutral house (AH-63)


class PostedHoldTests(Base):
    """12-04, AH-65a: "when its done the todo button just briefly shows what i had just posted then it changes to the new
    item to post ... would be great if when i posted, it grayed out until the next item was ready to post". The live house
    answers a post before the bags lose it: the row stays greyed until they do, then shows the next listing."""
    before = (LINEN + '; fake.bags[0].items[3] = {id = 2592, count = 10}; ' + LINEN_HOUSE
              + '; fake.house.search[2592] = {commodity = true, rows = {{price = 260, qty = 50}}}')

    def row(self):
        n = self.need('Selling', 'post') or {}
        return n.get('words'), bool(n.get('wait'))

    def ready(self):                                       # the house's checks, one search at a time, all answered
        self.open_house()
        for _ in range(4):
            if not (self.row()[0] or '').startswith('Checking'):
                return
            self.s.advance(1)
            for i in sorted(set(self.s.pyev('fake.house.searches') or [])):
                self.s.run(f'fake.house.answer({i})')
            self.s.frame(3)

    def test_greyed_from_the_press_to_the_next_listing(self):
        self.s.run('fake.house.bagsAfter = 0.6')
        self.ready()
        first, waiting = self.row()
        self.assertFalse(waiting)
        name = first.split(':')[0][len('Post '):].split(' ', 1)[1]
        self.press()
        self.assertEqual(len(self.posts()), 1)
        self.assertIn('Posted', self.chat())
        self.assertEqual(self.row(), (f'Waiting for the house: {name} (0 s)', True))   # never the posted item again
        self.press()
        self.assertEqual(len(self.posts()), 1)                                        # a press in the grey does nothing
        self.s.advance(2)                                                              # the bags lose it 0.6 s later
        self.s.frame(3)
        nxt, waiting = self.row()
        self.assertFalse(waiting)
        self.assertTrue(nxt.startswith('Post '), nxt)
        self.assertNotIn(name, nxt)                                                    # out of grey: the next one
        self.healthy()

    def test_bags_that_never_show_it_hold_only_a_moment(self):
        self.s.run('fake.house.bagsAfter = 30')
        self.ready()
        self.press()
        self.assertTrue(self.row()[1])
        self.s.advance(3.5)
        self.s.frame(3)
        self.assertFalse(self.row()[1])                                                # S.POSTED_HOLD: 3 s at most
        self.healthy()


class ScanTests(Base):
    saved = None                                                   # a full scan is due at this house
    before = LINEN + '; ' + LINEN_HOUSE

    def test_nothing_posts_while_a_scan_runs(self):
        self.open_house()
        self.assertEqual(self.s.ev('fake.house.asked'), 0)         # AH-33: the house's work first
        self.assertEqual(self.need('Selling', 'post')['words'], 'Post 12 Linen Cloth: 1s 10c each, 13s 20c')
        self.s.advance(95)                                         # 90 s with no press: the scan goes (AH-33, 33a)
        self.assertEqual(self.s.ev('fake.house.asked'), 1)
        self.assertTrue(self.s.ev("NS.ask('Auction', 'scanning')"))
        n = self.need('Selling', 'post')
        self.assertEqual(n['words'], 'Scanning the house...')      # AH-28, AH-34
        self.assertTrue(n['wait'])
        self.press()
        self.assertEqual(self.posts(), [])                         # Q-AH-11: nothing posts under a scan
        self.assertIn('Stay to finish it, or go: it scans on a later visit.', self.chat())
        self.healthy()


class ScanAfterLateListTests(Base):
    """AH-33a (12-11, "fix the auction house its takeing MINUTEs to just look up a handful of items... 11 items"): the
    checks a module knows only a few seconds after the house opens are searched before the full scan, never behind it."""
    saved = None                                                   # a full scan is due at this house
    before = "fake.house.search[4306] = {commodity = true, rows = {{price = 150, qty = 10}}}"
    extra = """
local _, FS = ...
FS.module('Late lister', {}):answer('houseChecks', function()
    if FS.lateList then return {{item = 4306, why = 'a list worked out late'}} end
    return {}
end)
"""

    def test_a_list_known_late_is_checked_before_the_scan(self):
        self.open_house(answer=False)                              # the first read: nothing yet
        self.assertEqual(self.s.pyev('fake.house.searches') or [], [])
        self.s.run('NS.lateList = true')                           # the module's list is worked out now
        self.s.advance(1)
        self.assertEqual(self.s.ev('fake.house.asked'), 0)         # no scan before the visit's second read
        self.s.advance(2)
        self.assertIn(4306, self.s.pyev('fake.house.searches') or [])
        self.assertEqual(self.s.ev('fake.house.asked'), 0)
        self.s.run('fake.house.answer(4306)')
        self.s.frame(3)
        self.s.advance(3)
        self.assertEqual(self.s.ev('fake.house.asked'), 1)         # then the scan
        self.assertTrue(self.s.ev("NS.ask('House checks', 'check', '4306')"))
        self.healthy()


class ScanNothingTests(Base):
    saved = None                                                   # a full scan is due at this house
    before = LINEN_HOUSE                                           # nothing in the bags to post

    def test_a_scan_with_nothing_to_post_still_says_so(self):              # UI-28a (12-06)
        self.open_house()
        self.s.advance(5)
        self.assertTrue(self.s.ev("NS.ask('Auction', 'scanning')"))
        n = self.need('Selling', 'post')
        self.assertEqual((n['words'], bool(n['wait'])), ('Scanning the house...', True))
        self.assertEqual(n['why'], '')                                     # nothing to post


class MailTests(Base):
    before = LINEN + '; ' + LINEN_HOUSE

    def expired(self, days):
        return (f"{{sender = 'Alliance Auction House', subject = 'Auction expired: Linen Cloth', daysLeft = {days}, "
                "items = {{id = 2589, count = 6}}}")

    def read_mail(self, inbox):
        self.s.run(f'fake.windows.mail = true; fake.inbox = {{{inbox}}}')
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.advance(0.5)

    def test_an_expiry_costs_its_deposit_and_three_in_a_row_give_the_house_up(self):
        self.open_house()
        self.press()
        self.read_mail(self.expired(30))
        self.read_mail(self.expired(30))                          # Q-MAIL-18: the same mail counts once
        rec = self.s.pyev("NS.ask('Selling', 'record', '2589')")
        self.assertEqual((rec['streak'], rec['lost'], rec['tried']), (1, 47, 110))   # Q-AH-03: the rate, 13c x 6 x 60%
        self.assertEqual(self.s.pyev("NS.ask('Selling', 'listings')"), [])
        self.read_mail(', '.join([self.expired(30), self.expired(29), self.expired(28)]))
        self.assertEqual(self.s.pyev("NS.ask('Selling', 'record', '2589')")['streak'], 3)
        self.assertTrue(self.s.ev("NS.ask('House prices', 'gaveUp', '2589')"))           # AH-12
        self.assertEqual(self.fates()['2589']['fate'], 'vendor')                     # SELL-06: a vendor takes it
        self.healthy()

    def test_a_sale_starts_the_count_again(self):
        self.open_house()
        self.press()
        self.read_mail(self.expired(30))
        self.read_mail("{sender = 'Alliance Auction House', subject = 'Auction successful: Linen Cloth', money = 627, "
                       "daysLeft = 30, invoice = {kind = 'seller', item = 'Linen Cloth', bid = 660, cut = 33, count = 6}}")
        rec = self.s.pyev("NS.ask('Selling', 'record', '2589')")
        self.assertEqual((rec['streak'], rec['lost'], rec['sold']), (0, 0, 1))
        self.assertNotIn('tried', rec)

    def sold(self, money=627):
        return ("{sender = 'Alliance Auction House', subject = 'Auction successful: Linen Cloth', money = " + str(money) + ", "
                "daysLeft = 30, invoice = {kind = 'seller', item = 'Linen Cloth', bid = 660, cut = 33, count = 6}}")

    def test_sales_alike_in_one_read_each_count_once(self):                             # AH-72a (12-04)
        self.open_house()
        self.press()
        self.read_mail(self.sold() + ', ' + self.sold())                                 # two sales alike, read together
        self.assertEqual(self.s.pyev("NS.ask('Selling', 'record', '2589')")['sold'], 2)
        self.s.run('fake.inbox[1].money = 0; fake.inbox[2].money = 0')                  # their gold taken
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.advance(0.5)
        self.s.run('table.remove(fake.inbox, 1)')                                       # one gone, one left
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.advance(0.5)
        self.assertEqual(self.s.pyev("NS.ask('Selling', 'record', '2589')")['sold'], 2)


class RelistTests(Base):
    # our 10 Linen Cloth at 1s 20c, posted 7 h ago with 12 h left; 52 cheaper ahead and 48 sell a day: stuck
    before = ("fake.house.search[2589] = {commodity = true, rows = {{price = 105, qty = 50}, {price = 115, qty = 2}}}; "
              "fake.house.owned = {{auction = 900, id = 2589, qty = 10, buyout = 1200, timeLeftSeconds = 43200}}; "
              "NS.PriceData.markets['" + MARKET + "']['2589'] = {120, 100, 4800}")

    def setUp(self):
        super().setUp()
        self.s.run(f"local s = ForeverSquireDB.modules.Selling.account; s.listings = {{['{MARKET}'] = {{{{item = '2589', "
                   "name = 'Linen Cloth', count = 10, unit = 120, deposit = 60, duration = 3, at = time() - 7 * 3600, "
                   f"auction = 900, char = '{ME}'}}}}}}")

    def test_a_stuck_listing_is_cancelled_on_his_press_to_relist_at_a_price_that_sells(self):
        self.s.run('fake.openHouse()')
        self.s.advance(1.5)
        self.assertEqual(self.s.ev('fake.house.ownedAsks'), 1)       # Q-AH-27: our auctions asked, no press
        self.s.run('fake.house.sendOwned()')
        self.s.advance(0.5)
        self.assertEqual(self.s.pyev('fake.house.searches'), [2589])   # AH-26: its live search, behind any press
        self.s.run('fake.house.answer(2589)')
        self.s.frame(3)
        n = self.need('Relisting', 'cancel')
        self.assertEqual(n['words'], 'Cancel 10 Linen Cloth: stuck, relists at 1s 5c each')
        self.assertIn('stuck behind 52 cheaper with 12 h left', n['why'])
        self.s.advance(10)
        self.assertEqual(self.s.pyev('fake.house.cancels'), [])     # Q-SEC-01: only inside his press
        self.press('Relisting', 'cancel')
        self.assertEqual(self.s.pyev('fake.house.cancels'), [900])
        rec = self.s.pyev("NS.ask('Selling', 'record', '2589')")
        self.assertEqual((rec['cancels'], rec['chainFirst'], rec['relist']['target']), (1, 120, 105))
        self.assertIn('Cancelled 10 Linen Cloth: it comes back by mail', '\n'.join(self.s.pyev('fake.chat')))
        self.assertIsNone(self.need('Relisting', 'cancel'))
        self.assertEqual(self.s.pyev("NS.ask('Selling', 'listings')"), [])
        self.healthy()

    def test_a_young_listing_runs_its_time(self):
        self.s.run(f"ForeverSquireDB.modules.Selling.account.listings['{MARKET}'][1].at = time() - 3600")
        self.s.run('fake.openHouse()')
        self.s.advance(1.5)
        self.s.run('fake.house.sendOwned()')
        self.s.advance(1)
        self.assertEqual(self.s.pyev('fake.house.searches'), [])     # under 6 h: not even searched
        self.assertIsNone(self.need('Relisting', 'cancel'))


class NoCraftingTests(Base):
    crafting = False
    # the real Craft routes module switched off stands for none at all
    before = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}}}}; "
              "NS.setEnabled('Craft routes', false)")

    def test_without_crafting_a_professions_materials_wait_in_the_bank(self):
        f = self.fates()['2589']                                       # Linen Cloth: a trade good
        self.assertEqual(f['fate'], 'bank')


class ParkTests(Base):
    before = "fake.items[9998] = {'Odd Trinket', 'l', 1, 20, 0, 'Misc', 'Junk', 1, '', 0, 0, 15, 0}"

    def park(self, days):
        self.s.run("local s = ForeverSquireDB.modules.Selling.account; s.records = s.records or {}; "
                   f"s.records['{MARKET}'] = s.records['{MARKET}'] or {{}}; "
                   f"s.records['{MARKET}']['9998'] = {{streak = 3, gaveUpAt = time() - {days} * 86400}}")

    def test_given_up_with_no_vendor_buyer_it_is_tried_again_after_a_week(self):
        self.park(2)
        self.assertTrue(self.s.ev("NS.ask('House prices', 'gaveUp', '9998', 1)"))     # parked
        self.park(8)
        self.assertFalse(self.s.ev("NS.ask('House prices', 'gaveUp', '9998', 1)"))    # a week on: tried once more


if __name__ == '__main__':
    unittest.main()
