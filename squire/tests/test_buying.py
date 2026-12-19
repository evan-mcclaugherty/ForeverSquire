"""Buying at the house (squire/spec/gold.md, "Buying at the house"): what a module wants is bought only on the house's own
live check (trips on live checks only), within its max (AH-43, Q-AH-28), inside his press (Q-SEC-02), never twice and
counted on its way by mail until collected (AH-48, Q-MAIL-21); nothing under a full scan (AH-34); Gold decides which buys
are paid; the fight kit is never bought here (FIGHT-03b), healing potions are at the house only (FIGHT-04d); an item is bid on by its auction (Q-AH-31..35)."""
import unittest

from harness import NO_POTION_BUYS, SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'PriceData']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
EPOCH = 1795900000
ITEMS = ("fake.items[2840] = {'Copper Bar', 'l', 1, 10, 0, 'Trade Goods', 'Metal & Stone', 20, '', 0, 10, 7, 7}; "
         "fake.items[2838] = {'Heavy Stone', 'l', 1, 25, 0, 'Trade Goods', 'Parts', 20, '', 0, 15, 7, 7}; "
         "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
         "fake.items[851] = {'Cutlass', 'l', 1, 15, 10, 'Weapon', 'One-Handed Swords', 1, 'INVTYPE_WEAPON', 0, 300, 2, 7}; "
         "fake.items[118] = {'Minor Healing Potion', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, 5, 0, 1}")
# ref, low7 (the usual price, DATA-03), soldDay (units a day x 100 his scans confirmed, DATA-04b)
PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
          "['2840'] = {60, 50, 4800}, ['2838'] = {30, 25, 4800}, ['2589'] = {120, 100, 1200}, ['851'] = {2000, 1800, 300}, "
          "['118'] = {100, 80, 2400}}}}")
COPPER = "fake.house.search[2840] = {commodity = true, rows = {{price = 45, qty = 10}, {price = 55, qty = 30}, {price = 90, qty = 50}}}"
STONE = "fake.house.search[2838] = {commodity = true, rows = {{price = 20, qty = 40}}}"
CUTLASS = ("fake.house.search[851] = {commodity = false, rows = {{price = 1500, qty = 1, auction = 71}, "
           "{price = 1700, qty = 1, auction = 72}}}")
NO_SCAN = ('{modules = {Auction = {v = 1, account = {scanState = {asked = {["' + MARKET + '"] = ' + str(EPOCH) + '}}}}, '
           '["House checks"] = {v = 1, account = {floor = {["' + MARKET + '"] = {value = 1, at = ' + str(EPOCH) + '}}}}}}')
# A module that wants things bought at the house: what its list asks less what the bags hold.
WANTER = '''
local _, FS = ...
FS.test = FS.test or {}
FS.test.wants = FS.test.wants or {}
FS.module('Wanter', {}):answer('houseBuys', function()
    local out = {}
    for _, w in ipairs(FS.test.wants) do
        local n = w.count - (FS.ask('Characters', 'count', tostring(w.item), 'bags') or 0)
        if n > 0 then
            local c = {}
            for k, v in pairs(w) do c[k] = v end
            c.count = n
            out[#out + 1] = c
        end
    end
    return out
end)
'''
COPPER_WANT = "{item = 2840, count = 20, maxUnit = 60, minutes = 30, why = 'For a test craft'}"


class Base(SquireCase):
    before = ''
    wants = COPPER_WANT
    saved = NO_SCAN
    crafting = False
    potions = False                        # FIGHT-04d's want, only where the test is about it
    ui = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, saved=self.saved, ui=self.ui)
        if not self.potions:
            self.s.run(NO_POTION_BUYS)
        # his four bag slots hold bags as big as any the guide knows (30 slots), so Tailoring buys him none (BAG-12a)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.house.floor = 1; fake.house.autoAnswer = true; '
                   'fake.bags = {[0] = {size = 16, items = {}}}; '
                   'for b = 1, 4 do fake.bags[b] = {size = 30, items = {}} end')
        self.s.run(ITEMS)
        self.s.run(PRICES)
        self.s.run('NS.test = {wants = {' + self.wants + '}}')
        self.s.run(self.before)
        if self.crafting:
            self.s.module("local _, FS = ...; FS.module('Craft routes standin', {})")
        self.s.module(WANTER)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def rows(self, owner='Buying'):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == owner}

    def row(self, key='buy:Wanter:2840', owner='Buying'):
        return self.rows(owner).get(key)

    def press(self, key='buy:Wanter:2840', owner='Buying'):
        self.s.run(f"NS.bus.publish('Director.pressed', '{owner}', '{key}')")
        self.s.frame(3)

    def open_house(self, wait=3):
        self.s.run('fake.openHouse()')
        self.s.advance(wait)

    def buys(self):
        return [b['kind'] for b in self.s.pyev('fake.house.buys') or []]

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def check(self, item, levels, commodity=True, age=0):
        lv = ', '.join(f'{{price = {p}, qty = {q}}}' for p, q in levels)
        self.s.run("local s = ForeverSquireDB.modules['House checks'].account; s.checks = s.checks or {}; "
                   f"s.checks['{MARKET}'] = s.checks['{MARKET}'] or {{}}; "
                   f"s.checks['{MARKET}']['{item}'] = {{at = time() - {age}, levels = {{{lv}}}, mine = 0, "
                   f"commodity = {'true' if commodity else 'false'}, low = {levels[0][0] if levels else 'nil'}}}")


class SilentAnswerTests(Base):
    # AH-65b (12-13, "will you please look again at how we can improve the searching when i first show up to the auction house? its still taking a long time to search through like 22 items"): 7 gear pieces at 11 s each,
    # the house holding their list but sending no event for it
    before = COPPER + "; fake.house.autoAnswer = false; fake.house.search[2840].sent = true"

    def test_a_list_the_house_sends_no_event_for_is_read_at_once(self):
        self.open_house()
        self.assertEqual(self.s.pyev('fake.house.searches'), [2840])          # once: never asked again
        self.assertEqual(self.row()['words'], 'Price 20 Copper Bar')            # read within the 3 s, not after 10
        self.healthy()


class BuyTests(Base):
    before = COPPER

    def test_a_want_is_bought_on_the_houses_live_check_inside_his_press(self):
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit', '2840')"), 0)
        self.open_house()
        self.assertEqual(self.s.pyev('fake.house.searches'), [2840])          # AH-27: checked with the visit's checks
        n = self.row()
        self.assertEqual(n['words'], 'Price 20 Copper Bar')                    # AH-52: the price is asked first
        self.assertIsNone(n.get('wait'))
        self.assertIn('Your limit: 57c each, usually 50c', n['why'])           # AH-43: 15% over the usual
        self.s.advance(20)
        self.assertEqual(self.buys(), [])                                      # Q-SEC-02: only inside his press
        self.press()
        self.assertEqual(self.buys(), ['StartCommoditiesPurchase'])
        self.assertEqual(self.s.pyev('fake.house.buys')[0]['n'], 20)
        self.assertTrue(self.row()['wait'])                                    # getting the price
        self.s.advance(0.5)
        self.assertEqual(self.row()['words'], 'Buy 20 Copper Bar for 10s')
        self.press()
        self.assertEqual(self.buys(), ['StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase'])
        self.s.advance(0.5)
        self.assertIn('Bought 20 Copper Bar for 10s. It arrives by mail.', self.chat())
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit', '2840')"), 20)   # AH-48: held, on its way by mail
        self.assertIsNone(self.row())                                          # never bought twice
        self.press()
        self.s.advance(2)
        self.assertEqual(len(self.buys()), 2)
        self.assertTrue(self.s.ev("NS.ask('Bought', 'boughtNow', '2840')"))   # SELL-20: never sold back for 2 h
        self.healthy()

    def test_the_mail_collected_ends_its_way(self):
        self.open_house()
        self.press()
        self.s.advance(0.5)
        self.press()
        self.s.advance(0.5)
        self.s.run('fake.closeHouse()')
        self.s.advance(16)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit', '2840')"), 20)   # Q-MAIL-21: it waits in the mailbox
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")
        self.s.advance(2)
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit', '2840')"), 0)    # taken: in the bags now
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', '2840', 'bags')"), 20)
        self.assertEqual(self.s.pyev("NS.ask('Buying', 'wants')"), [])
        self.healthy()

    def test_a_price_over_the_limit_is_cancelled_with_nothing_spent(self):
        self.s.run('fake.house.quotes[2840] = 70')                             # Q-AH-30: the list showed cheaper
        self.open_house()
        money = self.s.ev('fake.me.money')
        self.press()
        self.s.advance(0.5)
        self.assertEqual(self.buys(), ['StartCommoditiesPurchase', 'CancelCommoditiesPurchase'])   # Q-AH-28
        self.assertEqual(self.s.ev('fake.house.dialogHidden'), 1)
        self.assertEqual(self.s.ev('fake.me.money'), money)
        n = self.row()
        self.assertEqual(n['words'], 'Buy Copper Bar: too dear, next visit')    # AH-29, AH-57
        self.assertTrue(n['wait'])
        self.assertIn('Cheapest 70c, usually 50c, your limit 57c (40% over usual)', n['why'])   # AH-44
        self.press()
        self.assertEqual(len(self.buys()), 2)                                  # passed for the visit
        self.s.run('fake.closeHouse()')
        self.assertIn('Not done at the house this visit (1): Copper Bar (too dear).', self.chat())   # AH-64

    def test_a_house_listing_only_over_the_limit_is_too_dear(self):
        self.s.run("fake.house.search[2840] = {commodity = true, rows = {{price = 90, qty = 50}}}")
        self.open_house()
        self.assertEqual(self.row()['words'], 'Buy Copper Bar: too dear, next visit')
        self.press()
        self.assertEqual(self.buys(), [])

    def test_away_in_town_a_listing_at_the_price_within_the_hour_is_a_stop_at_the_house(self):
        self.open_house()
        self.s.run('fake.closeHouse()')
        self.s.frame(2)
        self.assertIsNone(self.row())
        n = self.row(key='house')
        self.assertEqual((n['words'], n['urgency']), ('Buy 1 thing at the house', 'soon'))   # CITY-20
        self.assertIn(n['place']['npc'], (8670, 8719, 15659))                  # Stormwind's own (AH-63)
        self.s.run('fake.time = fake.time + 3601')                             # an hour on: no trip on a guess
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1.5)                                                     # OTHER-11q: a second after the change
        self.assertIsNone(self.row(key='house'))

    def test_in_crafting_mode_the_pushs_part_is_a_trip_with_no_check_yet(self):         # CITY-21c (11-29)
        self.s.run("NS.test.wants = {{item = 2840, count = 4, maxUnit = 60, minutes = 30, part = true, "
                   "why = 'For 1 Bronze Shortsword'}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.assertIsNone(self.row(key='house'))                               # Leveling: no trip on a guess
        self.s.run("ForeverSquireDB.modules.Crafting.account.cm = {char = NS.game.me(), mark = 150, prof = 'Alchemy', at = 1}")
        # the stand-in wanter is the push here (in Crafting Mode only the push buys at the house)
        self.s.run("for m in NS.each() do if m.name == 'Crafting' then m:answer('housePaused', function() return false end) end end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        n = self.row(key='house')
        self.assertIsNotNone(n)
        self.assertEqual(n['words'], 'Buy 1 thing at the house')
        self.assertIn('CITY-21c', n['why'])

    def test_in_crafting_mode_the_pushs_part_is_bought_whatever_its_price(self):       # CITY-21d (11-29)
        # "in crafting mode just buy it. find it and buy it. stop worrying about the price."
        self.s.run("NS.test.wants = {{item = 2840, count = 10, maxUnit = 60, minutes = 30, part = true, funds = true, "
                   "why = 'For the push'}}; fake.house.search[2840] = {commodity = true, rows = {{price = 400, qty = 30}}}")
        self.s.run("ForeverSquireDB.modules.Crafting.account.cm = {char = NS.game.me(), mark = 150, prof = 'Alchemy', at = 1}")
        # the hand-set push stays (this test world has no route for a rebuild to find it again)
        self.s.run("for m in NS.each() do if m.name == 'Crafting' then m:answer('housePaused', function() return false end); "
                   "m.advance = function() end end end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.open_house()
        n = self.row()
        self.assertIsNotNone(n)
        self.assertNotIn('too dear', n['words'])                                     # 8x the usual: still bought
        self.press()
        self.s.advance(2)
        self.press()
        self.s.advance(2)
        self.assertTrue(self.buys(), self.row())
        self.healthy()

    def test_no_live_check_no_buy(self):
        self.check('2840', [(45, 40)], age=2 * 3600)                           # two hours old: no buy on it
        self.s.run('fake.house.autoAnswer = false')
        self.open_house(wait=40)                                               # the house never answers its search
        self.assertEqual(self.s.pyev('fake.house.searches'), [2840, 2840, 2840])
        n = self.row()
        self.assertEqual(n['words'], 'Buy Copper Bar: the house gave no answer, next visit')   # AH-39
        self.press()
        self.assertEqual(self.buys(), [])
        self.healthy()


class ScanTests(Base):
    saved = None                                                               # a full scan is due at this house
    before = COPPER

    def test_nothing_is_bought_while_a_scan_runs(self):
        self.open_house()
        self.assertEqual(self.s.ev('fake.house.asked'), 0)                     # AH-33: the house's work first
        self.assertEqual(self.row()['words'], 'Price 20 Copper Bar')
        self.s.advance(92)                                                     # 90 s with no press: the scan goes
        self.assertTrue(self.s.ev("NS.ask('Auction', 'scanning')"))
        self.assertIn('Scanning the house', self.row()['wait'])
        self.press()
        self.assertEqual(self.buys(), [])                                      # AH-34, Q-AH-11
        self.assertIn('Stay to finish it, or go: it scans on a later visit.', self.chat())
        self.healthy()


class SkipTests(Base):
    # AH-25a (12-17: "we need to be able in the auction house to like skip buying things you recommend like bags or
    # weapons, temporarily. maybe a right click option > skip?")
    before = COPPER
    ROW = "{owner = 'Buying', key = 'buy:Wanter:2840'}"

    def menu(self):
        m = self.s.pyev(f"NS.ask('Buying', 'rowMenu', {self.ROW})")
        return [(i['words'], i['id']) for i in (m or {}).get('items', [])]

    def pick(self, choice):
        self.s.run(f"NS.bus.publish('Companion.rowMenuPick', 'Buying', 'Buying', 'buy:Wanter:2840', '{choice}')")
        self.s.frame(3)

    def test_a_right_click_skips_a_buy_this_visit_greyed_in_place_and_brings_it_back(self):
        self.assertIsNone(self.s.pyev(f"NS.ask('Buying', 'rowMenu', {self.ROW})"))   # away from the house: no row, no menu
        self.open_house()
        self.assertIn('Right-click: Skip this visit', self.row()['why'])
        self.assertEqual(self.menu(), [('Skip this visit', 'skip')])
        self.assertEqual([a['id'] for a in self.s.pyev("NS.ask('Buying', 'spend')")], ['house:Wanter:2840'])
        self.pick('skip')
        self.assertEqual(self.s.pyev("NS.ask('Buying', 'passed', '2840')")['why'], 'skipped by you')
        n = self.row()                                                         # rows never vanish on a click
        self.assertEqual(n['words'], 'Buy Copper Bar: skipped by you, next visit')
        self.assertTrue(n['wait'])
        self.assertIn('Right-click: Buy it after all', n['why'])
        self.assertIn('Skipped: Copper Bar, until your next visit to the house (AH-25a)', self.chat())
        self.assertEqual(self.s.pyev("NS.ask('Buying', 'spend')"), [])         # no gold held for it
        self.assertNotIn('2840', [c['item'] for c in self.s.pyev("NS.ask('Buying', 'houseChecks')") or []])
        self.press()
        self.s.advance(1)
        self.assertEqual(self.buys(), [])
        self.assertEqual(self.menu(), [('Buy it after all', 'unskip')])
        self.pick('unskip')
        self.assertIsNone(self.s.pyev("NS.ask('Buying', 'passed', '2840')"))
        self.assertIn('Copper Bar: back on your buys.', self.chat())
        self.assertNotIn('skipped', self.row()['words'])
        self.healthy()

    def test_the_skip_ends_with_the_visit(self):
        self.open_house()
        self.pick('skip')
        self.s.run('fake.closeHouse()')
        self.s.frame(2)
        self.assertEqual(self.s.pyev("NS.ask('Buying', 'passed', '2840')")['why'], 'skipped by you')   # still this visit
        self.s.run("NS.bus.publish('Travel.changed', false)")                  # CITY-08g: he left town
        self.s.frame(2)
        self.assertIsNone(self.s.pyev("NS.ask('Buying', 'passed', '2840')"))
        self.healthy()


class SkipCompanionTests(Base):
    # AH-25a on the Companion itself: his right-click on the buy row opens the menu, its pick greys the row in place
    before = COPPER
    ui = True
    ROWS = ('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
            'if c.rowId and c:IsShown() then out[#out + 1] = c end end return out end)()')

    def texts(self):
        return self.s.pyev('(function() local out = {} for _, c in ipairs(' + self.ROWS + ') do '
                           'out[#out + 1] = c.text:GetText() end return out end)()') or []

    def test_right_click_on_the_buy_row_skips_it(self):
        self.open_house()
        self.s.frame(3)
        i = next(n for n, t in enumerate(self.texts(), 1) if 'Copper Bar' in t)
        self.s.run(f"fake.click({self.ROWS}[{i}], 'RightButton')")
        self.assertTrue(self.s.ev('ForeverSquireRowMenu:IsShown()'))
        entries = self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireRowMenu.children) do '
                              'if c:IsShown() and c.text then out[#out + 1] = c.text:GetText() end end return out end)()')
        self.assertEqual(entries, ['Skip this visit'])
        self.s.run('(function() for _, c in ipairs(ForeverSquireRowMenu.children) do if c:IsShown() and c.text and '
                   'c.text:GetText() == "Skip this visit" then fake.click(c) end end end)()')
        self.s.frame(3)
        self.assertTrue(any('Copper Bar: skipped by you, next visit' in t for t in self.texts()))
        self.healthy()


class GoldTests(Base):
    before = COPPER
    wants = "{item = 2840, count = 20, maxUnit = 60, minutes = 0, why = 'For a test craft'}"

    def test_gold_decides_which_buys_are_paid(self):
        plan = {a['id']: a for a in self.s.pyev("NS.ask('Gold', 'plan')")}
        ask = plan['house:Wanter:2840']
        self.assertEqual(ask['cost'], 1140)                                    # no check yet: 20 at the limit
        self.assertFalse(ask['paid'])                                          # saves no time: never paid
        self.open_house()
        n = self.row()
        self.assertEqual(n['words'], 'Buy 20 Copper Bar: waits for gold')      # MONEY-20
        self.assertIn('it saves less time than the gold took to earn', n['wait'])
        self.press()
        self.assertEqual(self.buys(), [])
        self.s.run('NS.test.wants[1].minutes = 30')                            # now it is worth his gold
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1.5)                                                     # OTHER-11p: the plan settles a second
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Gold', 'plan')")[0]['cost'], 1000)   # Gold weighs the live check
        self.assertEqual(self.row()['words'], 'Price 20 Copper Bar')
        self.press()
        self.assertEqual(self.buys(), ['StartCommoditiesPurchase'])
        self.healthy()


class KitTests(Base):
    before = COPPER + "; fake.items[1251] = {'Linen Bandage', 'l', 1, 5, 0, 'Consumable', 'Bandage', 20, '', 0, 5, 0, 7}"
    wants = ("{item = 1251, count = 5, maxUnit = 200, minutes = 30, why = 'Bandages'}, "
             "{item = 2589, count = 20, maxUnit = 200, minutes = 30, kit = true, why = 'Cloth for bandages'}")

    def test_the_fight_kit_is_never_bought_at_the_house(self):
        self.s.run("fake.house.search[1251] = {commodity = true, rows = {{price = 10, qty = 50}}}; "
                   "fake.house.search[2589] = {commodity = true, rows = {{price = 10, qty = 50}}}")
        self.open_house()
        self.assertEqual({k: v for k, v in self.rows().items() if 'Wanter' in k}, {})   # FIGHT-03b
        self.assertNotIn(1251, self.s.pyev('fake.house.searches') or [])      # never even searched
        no = self.s.pyev("NS.ask('Buying', 'debug')")['rejected']
        self.assertIn('a bandage: never bought at the house (FIGHT-03b)', no['Wanter:1251'])
        self.assertIn('the fight kit: never bought at the house (FIGHT-03b)', no['Wanter:2589'])


POTIONS = ("fake.me.level = 10; "
           "fake.items[858] = {'Lesser Healing Potion', 'l', 1, 13, 3, 'Consumable', 'Potion', 5, '', 0, 20, 0, 1}; "
           "fake.items[929] = {'Healing Potion', 'l', 1, 22, 12, 'Consumable', 'Potion', 5, '', 0, 100, 0, 1}; "
           "NS.PriceData.markets['" + MARKET + "']['858'] = {200, 150, 2400}; "
           "fake.house.search[858] = {commodity = true, rows = {{price = 150, qty = 20}}}; "
           "fake.house.search[118] = {commodity = true, rows = {{price = 80, qty = 20}}}")


class PotionTests(Base):
    """FIGHT-04d (12-14: "i think we need to go back to getting 5 healing potions, the highest we can buy when we are at
    the AH, just top off to 5 in our bags"): at the house, the best potion he can use, up to 5; never a trip."""
    before = POTIONS
    wants = ''
    potions = True

    def want(self):
        return [(w['item'], w['count'], w.get('atHouseOnly')) for w in self.s.pyev("NS.ask('Supplies', 'houseBuys')") or []]

    def test_the_best_he_can_use_topped_off_to_five_at_the_house_only(self):
        self.assertEqual(self.want(), [('858', 5, True)])                    # level 10: Lesser (3), not Healing (12)
        self.check('858', [(150, 20)])                                         # a live check: still no trip for it
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn('Lesser Healing Potion', str((self.row(key='house') or {}).get('why')))   # FIGHT-12b
        self.s.run('fake.bags[0].items[1] = {id = 858, count = 2}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.want(), [('858', 3, True)])                    # topped off: 3 more
        self.open_house()
        self.assertIsNotNone(self.row(key='buy:Supplies:858'))
        self.press(key='buy:Supplies:858')
        self.s.advance(1)
        self.press(key='buy:Supplies:858')
        self.assertIn('StartCommoditiesPurchase', self.buys())
        self.healthy()

    def test_none_listed_the_next_best(self):
        self.s.run('fake.house.search[858] = {commodity = true, rows = {}}')
        self.open_house()
        self.assertEqual(self.want(), [('118', 5, True)])                    # the house has no Lesser: Minor
        self.healthy()

    def test_five_held_of_a_better_one_wants_none(self):
        self.s.run('fake.bags[0].items[1] = {id = 858, count = 5}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.want(), [])
        self.healthy()


class SellFirstTests(Base):
    before = COPPER + ("; fake.bags[0].items[2] = {id = 2589, count = 20}; "
                       "fake.house.search[2589] = {commodity = true, rows = {{price = 110, qty = 40}, {price = 120, qty = 20}}}")
    crafting = True

    def test_at_the_house_selling_comes_before_buying(self):
        self.open_house()
        self.assertEqual(self.row(key='post', owner='Selling')['words'], 'Post 12 Linen Cloth: 1s 10c each, 13s 20c')   # AH-09a: a day's sales
        self.assertEqual(self.row()['wait'], 'Posting first: the sales pay for the buys (AH-04)')
        self.press()
        self.assertEqual(self.buys(), [])
        self.press(key='post', owner='Selling')
        self.assertEqual(len(self.s.pyev('fake.house.posts')), 1)
        self.s.advance(1)
        self.assertIsNone(self.row().get('wait'))
        self.press()
        self.assertEqual(self.buys(), ['StartCommoditiesPurchase'])


class ChainTests(Base):
    before = COPPER + '; ' + STONE
    wants = COPPER_WANT + ", {item = 2838, count = 10, maxUnit = 30, minutes = 30, why = 'For another craft'}"

    def test_one_request_a_press_the_next_price_on_its_own_press(self):
        self.open_house()
        self.press()
        self.s.advance(0.5)
        self.assertEqual(self.row(key='buy:Wanter:2838')['wait'], 'Buy Copper Bar first: its price is held')   # Q-AH-29
        self.press()
        # Q-SEC-04 (answered 11-29): the confirm alone on its press; a second request on the same click lost the purchase
        self.assertEqual(self.buys(), ['StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase'])
        self.s.advance(0.5)
        self.press(key='buy:Wanter:2838')                                       # the next one's price
        self.s.advance(0.5)
        self.assertEqual(self.row(key='buy:Wanter:2838')['words'], 'Buy 10 Heavy Stone for 2s')
        self.press(key='buy:Wanter:2838')
        self.s.advance(0.5)
        self.assertEqual(self.buys()[-1], 'ConfirmCommoditiesPurchase')
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit')"), 30)
        self.healthy()


class BidTests(Base):
    before = CUTLASS
    wants = "{item = 851, count = 1, maxUnit = 2000, minutes = 60, why = 'A sword to wear'}"

    def test_an_item_is_bid_on_by_its_auction(self):
        self.check('851', [(1500, 1), (1700, 1)], commodity=False)             # checked minutes ago: not searched again
        self.open_house()
        self.assertEqual(self.s.pyev('fake.house.searches'), [])
        self.assertEqual(self.row(key='buy:Wanter:851')['words'], 'Search Cutlass')    # AH-53: its auctions first
        self.press(key='buy:Wanter:851')
        self.s.advance(1)
        self.assertEqual(self.s.pyev('fake.house.searches'), [851])
        self.assertEqual(self.row(key='buy:Wanter:851')['words'], 'Buy 1 Cutlass for 15s')
        self.press(key='buy:Wanter:851')
        [bid] = self.s.pyev('fake.house.buys')
        self.assertEqual((bid['kind'], bid['auction'], bid['amount']), ('PlaceBid', 71, 1500))   # Q-AH-31
        self.press(key='buy:Wanter:851')
        self.assertEqual(len(self.buys()), 1)                                  # Q-AH-33: one in flight
        self.s.advance(0.5)
        self.assertIn('Bought 1 Cutlass for 15s.', self.chat())
        self.assertIsNone(self.row(key='buy:Wanter:851'))
        self.healthy()

    def test_an_error_waits_for_its_win(self):
        self.s.run("fake.house.bidAnswer = 'error'")
        self.open_house()
        self.press(key='buy:Wanter:851')
        self.s.advance(1)
        self.s.fire('CHAT_MSG_SYSTEM', 'You won an auction for Cutlass')     # Q-AH-34: the win after the error
        self.s.advance(4)
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit', '851')"), 1)   # counted once
        self.assertIsNone(self.row(key='buy:Wanter:851'))

    def test_a_refused_bid_moves_to_the_next_auction(self):
        self.s.run("fake.house.bidAnswer = 'error'")
        self.open_house()
        self.press(key='buy:Wanter:851')
        self.s.advance(4)                                                      # no win in 3 s: refused (Q-AH-35)
        self.assertEqual(self.row(key='buy:Wanter:851')['words'], 'Buy 1 Cutlass for 17s')   # Q-AH-32: never twice
        self.s.run("fake.house.bidAnswer = 'completed'")
        self.press(key='buy:Wanter:851')
        self.assertEqual(self.s.pyev('fake.house.buys')[-1]['auction'], 72)
        self.s.advance(0.5)
        self.assertEqual(self.s.pyev("NS.ask('Bought', 'transit', '851')"), 1)
        self.healthy()


class BidNotBuyoutTests(Base):
    before = CUTLASS
    wants = "{item = 851, count = 2, maxUnit = 2000, minutes = 60, why = 'A sword to wear'}"

    def test_a_purchase_the_house_took_as_a_bid_stops_item_auctions_this_visit(self):
        # 11-29 ("at the auction house you are bidding on items for crafting instead of buying them out")
        self.s.run("fake.house.bidAnswer = 'silent'")
        self.open_house()
        self.press(key='buy:Wanter:851')
        self.s.advance(1)
        self.press(key='buy:Wanter:851')
        self.s.fire('CHAT_MSG_SYSTEM', 'Bid accepted.')                       # the house's word: a bid, no win
        self.s.advance(16)                                                     # no win within the bid's wait
        self.assertIn('went in as a BID', self.chat())
        n = len(self.s.pyev('fake.house.buys'))
        self.press(key='buy:Wanter:851')
        self.s.advance(1)
        self.assertEqual(len(self.s.pyev('fake.house.buys')), n)              # no second bid this visit
        log = self.s.pyev("(NS.ask('Buying', 'debug'))")['bids'][-1]
        self.assertEqual((log['item'], log['auction'], log['sent']), ('851', 71, 1500))
        self.assertIn('Bid accepted.', log['said'])
        self.assertTrue(log['outcome'])


class GearReachTests(Base):
    before = COPPER + '; ' + CUTLASS
    wants = COPPER_WANT + ", {item = 851, count = 1, maxUnit = 2500, minutes = 60, why = 'To wear', gear = true}"

    def at(self, x, y):
        self.s.run(f'fake.pos = {{map = 1453, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def test_gear_is_bought_only_a_short_walk_from_the_house(self):
        self.check('2840', [(45, 40)])
        self.check('851', [(1500, 1)], commodity=False)
        self.at(0.6, 0.3)                                                      # about 475 yd from the house
        n = self.row(key='house')
        self.assertEqual(n['words'], 'Buy 1 thing at the house')
        self.assertIn('Copper Bar', n['why'])
        self.assertNotIn('Cutlass', n['why'])                                  # GEAR-32: 400 yd at most
        self.at(0.6, 0.6)
        self.assertIn('Cutlass', self.row(key='house')['why'])


CHECKER = """
local _, FS = ...
FS.test = FS.test or {}
FS.test.checks = {}
local M = FS.module('Checker stub', {})
M:answer('houseChecks', function() return FS.test.checks end)
"""


class AskAgainTests(Base):
    """11-29 (Idlewood at Ironforge: only the buys were searched, never his herbs): what a module knows only after the
    house opened is asked for once the first list is done."""
    before = COPPER

    def setUp(self):
        super().setUp()
        self.s.module(CHECKER, name='Checker stub')
        self.s.frame(2)

    def test_a_check_asked_after_the_house_opened_is_searched(self):
        self.open_house(wait=2)
        self.assertEqual(self.s.pyev('fake.house.searches'), [2840])
        self.s.run("NS.test.checks = {{item = '2835', why = 'late', order = 1}}")
        self.s.advance(6)
        self.assertEqual(self.s.pyev('fake.house.searches'), [2840, 2835])
        got = self.s.pyev("NS.ask('House checks', 'debug').collected")
        self.assertEqual(got.get('Checker stub'), 1)                          # what each module asked, for Send debug


class HeldPriceTests(Base):
    """AH-52b (12-02, his Stormwind visit): Tin Bar's price came back, the gold plan let the Tin Bar go, and its price
    stayed held with no row to press; every other buy waited behind it."""
    before = COPPER + '; ' + STONE
    wants = COPPER_WANT + ", {item = 2838, count = 10, maxUnit = 40, minutes = 30, why = 'For a second test craft'}"

    def test_a_held_price_whose_want_is_gone_is_let_go(self):
        self.open_house()
        self.press('buy:Wanter:2838')
        self.s.advance(0.5)
        self.assertEqual(self.row('buy:Wanter:2840')['wait'], 'Buy Heavy Stone first: its price is held')
        self.s.run("NS.test.wants = {" + COPPER_WANT + "}")                   # the stone is no longer wanted
        self.s.run("NS.bus.publish('Gold.plan', {})")
        self.s.frame(3)
        self.assertIsNone(self.row('buy:Wanter:2838'))
        self.assertIsNone(self.row('buy:Wanter:2840').get('wait'))           # the copper's turn at once
        self.healthy()


if __name__ == '__main__':
    unittest.main()
