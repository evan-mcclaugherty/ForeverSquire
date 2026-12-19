"""Mail (squire/spec/gold.md): at the mailbox one press takes what waits, a mail a step from the last to the first;
cash on delivery is never taken; a mail the game will not hand over is tried twice, then left; house sales are booked."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
INBOX = ("fake.bags = {[0] = {size = 16, items = {}}}; fake.inbox = {"
         "{sender = 'Corwin Tidwell', subject = 'Linen', items = {{id = 2589, count = 20}}}, "
         "{sender = 'Alliance Auction House', subject = 'Auction successful: Wool Cloth', money = 1500, "
         "invoice = {kind = 'seller', item = 'Wool Cloth', bid = 1600, buyout = 0, deposit = 60, cut = 80, count = 20}}, "
         "{sender = 'Shady Dealer', subject = 'Pay me', cod = 5000, items = {{id = 4306, count = 1}}}}")


class MailTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run(INBOX)
        self.s.login()
        self.s.advance(4)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def need(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Mail':
                return n['need']

    def press(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")

    def test_one_press_takes_every_mail_but_cash_on_delivery(self):
        self.assertEqual(self.need()['words'], 'Mail: take 2 letters (15s 0c, 1 item)')
        self.press()
        self.s.advance(3)
        takes = [a[1] for a in self.s.pyev('fake.acts') if a[0] == 'takeMail']
        self.assertEqual(takes, [2, 1])                                   # the last first
        self.assertEqual([m['subject'] for m in self.s.pyev('fake.inbox')], ['Pay me'])
        self.assertIsNone(self.need())

    def test_a_house_sale_is_booked(self):
        sale = self.s.pyev("NS.ask('Mail', 'sales')")[0]
        self.assertEqual((sale['name'], sale['gross'], sale['net'], sale['count']), ('Wool Cloth', 1600, 1500, 20))

    def reread(self, wait=0):
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.advance(wait or 1)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def sales(self, s=None):
        return (s or self.s).pyev("NS.ask('Mail', 'sales')") or []

    def test_a_sale_read_again_later_or_after_a_reload_is_booked_once(self):            # AH-72 (12-04)
        self.assertEqual(len(self.sales()), 1)
        self.reread(wait=300)                                    # five minutes on: its days left ran down
        self.assertEqual(len(self.sales()), 1)
        saved = self.s.logout()
        s2 = self.make(plugs=PLUGS, saved=saved)
        s2.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        s2.run(INBOX)
        s2.run('fake.time = fake.time + 310; fake.inbox[2].daysLeft = 30 - 310 / 86400')   # the same mail, next session
        s2.login()
        s2.advance(4)
        s2.run('fake.windows.mail = true')
        s2.fire('MAIL_SHOW')
        s2.advance(1)
        self.assertEqual(len(self.sales(s2)), 1)

    def test_a_sale_read_before_and_after_its_gold_is_taken_is_booked_once(self):       # AH-72 (12-04)
        # his saved file: 53 of 155 sales booked again at nothing, seconds after the paid one
        self.assertEqual(len(self.sales()), 1)
        self.s.run('fake.inbox[2].money = 0')                    # the gold taken, the invoice still in the box
        self.reread()
        [sale] = self.sales()
        self.assertEqual(sale['net'], 1500)

    def test_sales_alike_are_each_booked_once(self):                                   # AH-72 (12-04)
        self.s.run("local m = fake.inbox[2]; table.insert(fake.inbox, 2, {sender = m.sender, subject = m.subject, "
                   "money = m.money, invoice = m.invoice})")            # the same sale again, a moment later
        self.reread()
        self.assertEqual(len(self.sales()), 2)
        self.reread(wait=200)
        self.assertEqual(len(self.sales()), 2)
        self.press()
        self.s.advance(4)
        self.assertEqual(len(self.sales()), 2)                    # taking them books nothing more

    def test_a_mail_that_will_not_come_is_left_after_two_tries(self):
        self.s.run('fake.inbox[1].stuck = true')
        self.press()
        self.s.advance(5)
        takes = [a[1] for a in self.s.pyev('fake.acts') if a[0] == 'takeMail']
        self.assertEqual(takes.count(1), 2)

    def test_a_closed_mailbox_stops_it(self):
        self.press()
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.advance(3)
        self.assertEqual(len([a for a in self.s.pyev('fake.acts') if a[0] == 'takeMail']), 1)


class TwinSaleTests(SquireCase):
    """AH-72 (12-04): Red Woolen Bag x2, Fine Leather Pants x5 - real sales alike, read together."""
    SALE = ("{sender = 'Alliance Auction House', subject = 'Auction successful: Wool Cloth', money = 1500, "
            "invoice = {kind = 'seller', item = 'Wool Cloth', bid = 1600, buyout = 0, deposit = 60, cut = 80, count = 20}}, ")

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run(INBOX.replace(self.SALE, self.SALE + self.SALE))
        self.s.login()
        self.s.advance(4)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    reread = MailTests.reread
    sales = MailTests.sales
    press = MailTests.press

    def test_two_sales_alike_in_one_read_are_booked_twice(self):
        self.assertEqual(len(self.sales()), 2)
        self.reread(wait=200)
        self.assertEqual(len(self.sales()), 2)
        self.press()
        self.s.advance(5)
        self.assertEqual(len(self.sales()), 2)                    # taken, read again: nothing more


class SlowLetterTests(SquireCase):
    """Q-MAIL-12 (11-29: "both tidwell and idlewood didn't fully collect all the mail"): a letter giving its stacks one a
    server round trip is never counted as one the game will not hand over, and two letters alike keep their own tries."""

    def test_letters_that_give_their_stacks_slowly_are_all_taken(self):
        s = self.make(plugs=PLUGS)
        s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        s.run("fake.bags = {[0] = {size = 16, items = {}}}; fake.inbox = {"
              "{sender = 'Corwin Tidwell', subject = 'From Corwin Tidwell', daysLeft = 30, slow = true, "
              "items = {{id = 2589, count = 20}, {id = 2589, count = 20}, {id = 2589, count = 20}}}, "
              "{sender = 'Corwin Tidwell', subject = 'From Corwin Tidwell', daysLeft = 30, slow = true, "
              "items = {{id = 2592, count = 20}, {id = 2592, count = 20}}}}")
        s.login()
        s.advance(4)
        s.run('fake.windows.mail = true')
        s.fire('MAIL_SHOW')
        s.advance(1)
        s.frame(2)
        s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")
        s.advance(10)
        self.assertEqual(s.pyev('fake.inbox'), [])
        held = s.pyev("(function() local n = 0 for _, e in pairs(fake.bags[0].items) do n = n + 1 end return n end)()")
        self.assertEqual(held, 5)

    def test_a_letter_that_gives_nothing_is_still_left_after_two_tries(self):
        s = self.make(plugs=PLUGS)
        s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        s.run("fake.bags = {[0] = {size = 16, items = {}}}; fake.inbox = {"
              "{sender = 'Corwin Tidwell', subject = 'Stuck', stuck = true, items = {{id = 2589, count = 20}}}}")
        s.login()
        s.advance(4)
        s.run('fake.windows.mail = true')
        s.fire('MAIL_SHOW')
        s.advance(1)
        s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")
        s.advance(5)
        self.assertEqual(len([a for a in s.pyev('fake.acts') if a[0] == 'takeMail']), 2)


TIDWELL = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
CARRIED = ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {"
           "identity = {['" + TIDWELL + "'] = {at = 1, v = {name = 'Corwin Tidwell', level = 22, class = 'WARRIOR', faction = 'Alliance'}}}, "
           "skills = {['" + TIDWELL + "'] = {at = 1, v = {['First Aid'] = {rank = 80, max = 150}}}}}}}")


class SendTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS + ['PriceData'])
        self.s.module(CARRIED, name='Data/Import.lua')
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        # FIGHT-41: bandages he has no use for trickle down when what Tidwell would pay (5s each at the house) beats their
        # sale (1s each to a vendor) and the stamp
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['US:CAMWOW US2 Realm 3 PvE:Alliance'] = "
                   "{['3531'] = {500, 500, 0}}}}")
        self.s.run("fake.items[3531] = {'Heavy Wool Bandage', 'l', 1, 20, 0, 'Consumable', 'Bandage', 20, '', 0, 100}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 3531, count = 10}, [2] = {id = 2589, count = 20, bound = true}}}}")
        self.s.login()
        self.s.advance(4)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def need(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Mail':
                return n

    def press(self, key):
        self.s.run(f"NS.bus.publish('Director.pressed', 'Mail', '{key}')")

    def test_a_sent_letter_leaves_the_row_at_once(self):                              # UI-65 (11-30 later)
        # "when it finally does send it stays up what it just did for a while"
        self.press('send')
        self.press('send')
        self.s.fire('MAIL_SEND_SUCCESS')                                  # the bags not read again yet
        self.assertIsNone(self.need())                                   # the row goes at once
        self.assertIn(['Mail.allSent', [1]], [[n, a] for n, a in self.s.said()])

    def test_what_another_character_is_short_of_is_shown_then_sent_once(self):
        n = self.need()
        self.assertEqual((n['key'], n['need']['words']), ('send', 'Mail: 1 letter to send'))
        self.assertEqual(n['need']['why'], 'To Corwin Tidwell: 10 Heavy Wool Bandage')
        self.press('send')
        self.assertEqual(self.need()['need']['words'], 'Mail: send 1 letter')
        self.press('send')
        sent = [a for a in self.s.pyev('fake.acts') if a[0] == 'sendMail']
        self.assertEqual(sent, [['sendMail', 'Corwin Tidwell', '3531x10']])
        self.assertEqual(self.s.ev('fake.cod'), 0)                        # never cash on delivery
        self.s.fire('MAIL_SEND_SUCCESS')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.s.pyev("NS.ask('Mail', 'transit', '" + TIDWELL + "')")[0]['count'], 10)
        self.assertIsNone(self.need())                                   # on its way: never sent twice



class LowLevelSendTests(SendTests):
    def reopen(self):
        # OTHER-11p (12-02): the letters are planned again when the mailbox opens (a level never goes down in the game,
        # so nothing else says this one changed)
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def test_under_level_15_only_a_full_stack_is_mailed(self):                          # MAIL-32 (11-30)
        # "at this level its too expensive to be mailing s*** all the time, only full stacks until like level 15"
        self.s.run('fake.me.level = 10')
        self.s.fire('PLAYER_LEVEL_UP', 10)
        self.s.advance(1)
        self.reopen()
        self.assertIsNone(self.need())                                   # 10 of a stack of 20: it stays
        self.s.run('fake.me.level = 15')
        self.s.fire('PLAYER_LEVEL_UP', 15)
        self.s.advance(1)
        self.reopen()
        self.assertIn('10 Heavy Wool Bandage', self.need()['need']['why'])          # from level 15: as before


class MailListTests(SendTests):
    def setUp(self):
        real = self.make
        self.make = lambda **kw: real(ui=True, **kw)
        super().setUp()

    def test_the_list_shows_and_a_click_keeps_a_stack_back_this_visit(self):           # MAIL-20, 20a (11-29)
        self.press('send')
        self.s.frame(2)
        lines = self.s.pyev("NS.ask('Mail panel', 'lines')")
        self.assertTrue(lines[0]['head'] and lines[0]['text'].startswith('To Corwin Tidwell: 1 stack'))
        self.assertEqual(lines[1]['item'], '3531')
        self.s.run("NS.bus.publish('Mail panel.skip', '3531')")
        self.s.frame(2)
        lines = self.s.pyev("NS.ask('Mail panel', 'lines')")
        self.assertTrue(lines[1]['out'])                                              # greyed in place, still listed
        n = self.need()['need']
        self.assertEqual(n['words'], 'Mail: everything kept back')
        self.assertTrue(n.get('wait'))
        self.s.run("NS.bus.publish('Mail panel.skip', '3531')")                       # a second click puts it back
        self.s.frame(2)
        self.assertEqual(self.need()['need']['words'], 'Mail: send 1 letter')


class FarmGoldTests(SquireCase):
    """FARM-58 (11-29: "mailed to whoever needs it by whatever standard we use whether its training, regents, gear, saving
    money for mounts, whatever"): farming on the switch's Leveling side, his spare gold goes to whoever is short."""

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.module(CARRIED, name='Data/Import.lua')
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.me.money = 50000; '
                   'fake.bags = {[0] = {size = 16, items = {}}}')
        self.s.login()
        self.s.advance(4)

    def short(self, copper):
        self.s.run("local g = NS.saved.db().modules['Gold']; g.chars = g.chars or {}; "
                   f"g.chars['{TIDWELL}'] = {{short = {{total = {copper}, needs = {copper}}}}}")

    def open_box(self):
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def gold(self):
        return [(l['to'], l.get('money')) for l in self.s.pyev("NS.ask('Mail', 'letters')") or [] if l.get('money')]

    def test_farming_sends_the_short_character_its_gold_and_only_while_farming_for_leveling(self):
        self.short(20000)
        self.open_box()
        self.assertEqual(self.gold(), [])                                        # not farming: each keeps its own
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.open_box()
        self.assertEqual(self.gold(), [(TIDWELL, 20000)])                          # 2g: all it is short
        self.s.run("NS.bus.publish('Companion.switch', 'Crafting')")             # the push's job board has the gold
        self.s.frame(2)
        self.open_box()
        self.assertEqual(self.gold(), [])

    def test_gold_on_its_way_comes_off_and_a_small_rest_waits(self):
        self.short(20000)
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.s.run(f"local m = NS.saved.db().modules['Mail']; m.account = m.account or {{}}; "
                   f"m.account.transit = {{['{TIDWELL}'] = {{{{money = 19500, at = 1}}}}}}")
        self.open_box()
        self.assertEqual(self.gold(), [(TIDWELL, 500)])                            # 5s, all that is left of it (MAIL-26)
        self.short(250000)                                                       # 25g short, 5g in hand: what he spares
        self.open_box()
        spare = self.s.ev("NS.ask('Gold', 'spareForOthers')")
        self.assertGreater(spare, 10000)
        self.assertEqual(self.gold(), [(TIDWELL, spare - 30)])                     # a stamp's worth stays back


ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
COOK_CARRIED = CARRIED.replace("['First Aid'] = {rank = 80, max = 150}",
                               "['First Aid'] = {rank = 80, max = 150}, ['Cooking'] = {rank = 50, max = 75}")
# A module standing in for Tidwell's needs by mail: FS.test.stock (his stock entries) and FS.test.claims (this one's).
STAND_INS = '''
local _, FS = ...
FS.test = FS.test or {stock = {}, claims = {}}
local m = FS.module('Standin needs', {})
m:answer('stock', function(key) if key == FS.test.tidwell then return FS.test.stock end return {} end)
m:answer('claims', function(key) if key == nil or key == FS.game.me() then return FS.test.claims end return {} end)
'''


class LetterBase(SquireCase):
    """What goes by mail to Tidwell, planned at the mailbox."""
    bags = '{}'
    prices = ''
    carried = CARRIED

    def setUp(self):
        self.s = self.make(plugs=PLUGS + ['PriceData'])
        self.s.module(self.carried, name='Data/Import.lua')
        self.s.module(STAND_INS)
        self.s.run("NS.test.tidwell = '" + TIDWELL + "'")
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {" + self.prices + "}}}")
        self.s.run("fake.items[990010] = {'Cheap Bread', 'l', 1, 1, 0, 'Consumable', 'Food & Drink', 20, '', 0, 1, 0, 5}; "
                   "fake.items[990011] = {'Fine Bread', 'l', 1, 1, 0, 'Consumable', 'Food & Drink', 20, '', 0, 1, 0, 5}; "
                   "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
                   "fake.items[990001] = {'Recipe: Test Stew', 'l', 1, 10, 0, 'Recipe', 'Cooking', 1, '', 0, 25, 9, 5}")
        self.s.run('fake.bags = {[0] = {size = 16, items = ' + self.bags + '}}')
        self.s.login()
        self.s.advance(4)

    def letters(self):
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        out = []
        for L in self.s.pyev("NS.ask('Mail', 'letters')") or []:
            for p in L['parts']:
                out.append((L['name'], p['item'], p['count']))
        return out


class TrickleTests(LetterBase):
    bags = '{[1] = {id = 990010, count = 20}, [2] = {id = 990011, count = 20}, [3] = {id = 422, count = 20}}'
    prices = "['990010'] = {2, 2, 0}, ['990011'] = {50, 50, 0}"

    def stock(self, entries):
        self.s.run("NS.test.stock = {" + entries + "}")

    def test_an_outgrown_stack_goes_only_when_the_stamp_is_worth_it(self):
        self.stock("{item = 990010, bags = 20, bank = 20, get = {'mail'}, trickle = true, why = 'its food'}, "
                   "{item = 990011, bags = 20, bank = 20, get = {'mail'}, trickle = true, why = 'its food'}")
        sent = self.letters()
        self.assertIn(('Corwin Tidwell', '990011', 20), sent)          # 50c a piece to buy: worth the 30c stamp
        self.assertNotIn(('Corwin Tidwell', '990010', 20), sent)       # 2c a piece: sold, he buys his own (FIGHT-41)

    def test_trickle_down_may_mail_what_a_vendor_sells(self):
        self.assertEqual([x for x in self.letters() if x[1] == '422'], [('Corwin Tidwell', '422', 20)])   # MAIL-06's exception

    def test_a_need_goes_whatever_its_value(self):
        self.stock("{item = 990010, bags = 20, get = {'mail'}, why = 'for a craft'}")
        self.assertIn(('Corwin Tidwell', '990010', 20), self.letters())  # MAIL-03: not trickle-down


class BankKeepTests(LetterBase):
    bags = '{[1] = {id = 2589, count = 20}}'

    def test_what_his_own_plan_keeps_in_the_bank_is_never_mailed(self):
        self.s.run("NS.test.stock = {{item = 2589, bags = 20, get = {'mail'}, why = 'another plan'}}")
        self.s.run("NS.test.claims = {{item = 2589, count = 20, where = 'bank', never = {'sell'}, why = 'his routes'}}")
        self.assertEqual(self.letters(), [])                          # BANK-13
        self.s.run("NS.test.claims = {{item = 2589, count = 20, where = 'bank', never = {'sell'}, why = 'his routes'}}; "
                   "fake.bank = {[-1] = {size = 28, items = {[1] = {id = 2589, count = 20}}}}")
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.advance(1)
        self.assertEqual(self.letters(), [('Corwin Tidwell', '2589', 20)])   # the bank holds what the plan keeps


class RecipeTests(LetterBase):
    bags = '{[1] = {id = 990001, count = 1}}'
    carried = COOK_CARRIED

    def setUp(self):
        super().setUp()
        self.s.run("local c = ForeverSquireDB.modules.Professions.chars; c['" + TIDWELL + "'] = c['" + TIDWELL + "'] or {}; "
                   "c['" + TIDWELL + "'].books = {Cooking = {[880001] = {name = 'Test Stew', learned = false, item = '990002'}, "
                   "_skill = 50, _max = 75}}")

    def test_a_recipe_goes_to_whoever_can_learn_it(self):
        self.assertEqual(self.s.pyev("{NS.ask('Mail', 'recipeHome', '990001')}")[0], TIDWELL)    # MAIL-07
        self.assertEqual(self.letters(), [('Corwin Tidwell', '990001', 1)])
        c = {x['item']: x for x in self.s.pyev("NS.ask('Mail', 'claims')")}
        self.assertIn('bank', c['990001']['never'])                   # it rides in the bags for the letter

    def test_one_he_knows_already_stays(self):
        self.s.run("ForeverSquireDB.modules.Professions.chars['" + TIDWELL + "'].books.Cooking[880001].learned = true")
        self.assertEqual(self.letters(), [])

    def not_ours(self):
        return self.s.pyev("(function() for m in NS.each() do if m.name == 'Selling' then "
                           "return m.notOurs('990001', NS.ask('Item data', 'item', 990001)) end end end)()")

    def test_a_recipe_none_of_his_characters_can_use_sells(self):                        # SELL-04a (12-04)
        self.assertTrue(self.s.ev("NS.ask('Mail', 'canLearn', '990001')"))
        self.assertIn('the crafters judge it (SELL-04)', self.not_ours())                # Tidwell can learn it
        self.s.run("ForeverSquireDB.modules.Professions.chars['" + TIDWELL + "'].books.Cooking[880001].learned = true")
        cooks = self.s.pyev("(function() local out = {} for k in pairs(NS.ask('Characters', 'all') or {}) do "
                            "if (NS.ask('Professions', 'skill', 'Cooking', k) or 0) > 0 then out[#out + 1] = k end end "
                            "return out end)()") or []
        self.assertEqual(cooks, [TIDWELL])                                                  # the only cook knows it
        self.assertFalse(self.s.ev("NS.ask('Mail', 'canLearn', '990001')"))
        self.assertIsNone(self.not_ours())                                                # it sells as anything else


class LettersRowTests(SquireCase):
    """FARM-55a, UI-65: in a town, the letters to the crafters are a stop at the nearest mailbox."""

    def setUp(self):
        self.s = self.make(plugs=PLUGS + ['PriceData'])
        self.s.module(CARRIED, name='Data/Import.lua')
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['US:CAMWOW US2 Realm 3 PvE:Alliance'] = "
                   "{['3531'] = {500, 500, 0}}}}")
        self.s.run("fake.items[3531] = {'Heavy Wool Bandage', 'l', 1, 20, 0, 'Consumable', 'Bandage', 20, '', 0, 100}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 3531, count = 10}}}}")
        self.s.login()
        self.s.advance(4)
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.advance(2)
        self.s.frame(3)

    def rows(self):
        return {n['key']: n['need']['words'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Mail'}

    def test_walking_up_to_the_mailbox_says_to_open_it(self):                         # UI-65
        self.assertEqual(self.rows(), {'letters': 'Mail 10 things to Corwin Tidwell'})
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.run('fake.pos = {map = 1453, x = 0.5468, y = 0.5742}')                  # Stormwind's nearest mailbox
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.rows(), {'letters': 'Open the mailbox: Mail 10 things to Corwin Tidwell'})

    def test_the_walks_row_ends_at_the_open_mailbox_and_never_outlives_the_letter(self):   # 12-01
        # "getting stuck mailing, the last mail gets stuck": "Mail 1 things to Corwin Idlewood" stayed after "Sent 1 stack
        # to Corwin Idlewood"
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.rows(), {'send': 'Mail: 1 letter to send'})            # the walk's row is gone
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'send')")
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'send')")
        self.s.fire('MAIL_SEND_SUCCESS')
        self.assertEqual(self.rows(), {})                                              # sent: nothing left
        self.s.run('fake.bags = {[0] = {size = 16, items = {}}}; fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(20)
        self.s.frame(3)
        self.assertEqual(self.rows(), {})                                              # closed: still nothing


class AwayTests(SquireCase):
    """MAIL-22, 23, 23a, BAG-31a: "Collect your mail" away from the mailbox."""
    where = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(self.where)
        self.s.run("fake.bags = {[0] = {size = 16, items = {}}}; fake.inbox = {}")
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def need(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Mail' and n['key'] == 'mail':
                return n['need']

    def flag(self, on=True):
        self.s.run(f"fake.newMail = {'true' if on else 'false'}; fake.senders = {{'Alliance Auction House'}}")
        self.s.fire('UPDATE_PENDING_MAIL')
        self.s.advance(1)
        self.s.frame(2)

    def sent_to_me(self, item='2589', count=20, money=None):
        part = f"{{money = {money}, at = 1}}" if money else f"{{item = '{item}', count = {count}, at = 1}}"
        self.s.run("local a = ForeverSquireDB.modules.Mail.account; a.transit = a.transit or {}; "
                   f"a.transit['{ME}'] = {{{part}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)


class CityAway(AwayTests):
    def test_the_new_mail_flag_points_at_the_nearest_mailbox(self):
        self.assertIsNone(self.need())
        self.flag()
        n = self.need()
        self.assertEqual((n['words'], n['place']['name']), ('Collect your mail', 'Mailbox'))   # MAIL-23
        self.assertIn('from Alliance Auction House', n['why'])
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")
        self.assertEqual([a for a in self.s.pyev('fake.acts') or [] if a[0] == 'takeMail'], [])   # MAIL-22: it only points

    def test_after_the_box_was_seen_empty_the_inbox_is_believed_for_3_minutes(self):
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.flag()                                                  # Q-MAIL-11: the flag lags the empty box
        self.assertIsNone(self.need())
        self.s.run('fake.epoch = fake.epoch + 181')
        self.s.advance(185)
        self.assertEqual(self.need()['words'], 'Collect your mail')

    def test_with_the_bags_full_the_things_wait(self):
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
                   "fake.bags = {[0] = {size = 1, items = {[1] = {id = 2589, count = 20}}}}")
        self.sent_to_me('2589', 20)
        n = self.need()
        self.assertEqual(n['wait'], 'Bags full: make room first')     # BAG-31a
        self.assertIn('Linen Cloth', n['why'])


class FieldAway(AwayTests):
    where = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}'

    def test_out_of_a_city_what_simply_waits_waits_for_the_next(self):
        self.flag()
        self.assertIsNone(self.need())                                # MAIL-23a: the flag is no stop here
        self.sent_to_me(money=5000)
        self.assertIsNone(self.need())                                # nor gold
        self.sent_to_me('2589', 20)
        self.assertEqual(self.need()['words'], 'Collect your mail')   # what a plan collects still is


class RoomGoneTests(SquireCase):
    """BAG-31b (12-14, Sparkwright in Ironforge: "forced to get mail with n o bag space"; 7 takes refused "Inventory is
    full." while the bags read a slot still free): a take refused for room ends the taking of things until the bags are
    read again; a letter's gold comes alone."""
    def open(self, bags, inbox):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
                   "fake.items[2592] = {'Wool Cloth', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 33, 7, 5}; "
                   + bags + '; fake.inbox = {' + inbox + '}')
        self.s.login()
        self.s.advance(4)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def need(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Mail' and n['key'] == 'mail':
                return n['need']

    def acts(self, kind):
        return [a[1] for a in self.s.pyev('fake.acts') or [] if a[0] == kind]

    def test_a_refusal_for_room_ends_the_taking_until_the_bags_are_read(self):
        self.open("fake.bags = {[0] = {size = 2, items = {[1] = {id = 2589, count = 20}}}}",
                  "{sender = 'Corwin Tidwell', subject = 'Cloth', items = {{id = 2589, count = 20}, {id = 2592, count = 20}}}, "
                  "{sender = 'Corwin Tidwell', subject = 'Linen', items = {{id = 2589, count = 20}}}")
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")
        self.s.advance(5)
        self.assertEqual(self.acts('takeMail'), [2, 1])                   # the refused one is never asked for again
        self.assertEqual(len(self.s.pyev('fake.inbox')), 1)
        self.s.fire('BAG_UPDATE_DELAYED')                                  # the bags read again: full
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.need()['wait'], 'Bags full: make room first')
        self.assertEqual(self.acts('takeMail'), [2, 1])

    def test_with_no_room_a_letters_gold_comes_alone(self):
        self.open("fake.bags = {[0] = {size = 1, items = {[1] = {id = 2589, count = 20}}}}",
                  "{sender = 'Corwin Tidwell', subject = 'Cloth and gold', money = 500, items = {{id = 2592, count = 20}}}")
        self.assertEqual(self.need()['words'], 'Mail: take 1 letter (5s 0c, 1 item)')
        self.s.run("NS.bus.publish('Director.pressed', 'Mail', 'mail')")
        self.s.advance(3)
        self.assertEqual(self.acts('takeMoney'), [1])                      # BAG-31a: the gold alone
        self.assertEqual(self.acts('takeMail'), [])
        self.assertEqual(self.s.pyev('fake.inbox')[0]['items'], [{'id': 2592, 'count': 20}])
        self.assertEqual(self.need()['wait'], 'Bags full: make room first')


class FullAtTheBox(SquireCase):
    def test_with_the_bags_full_the_mails_things_are_greyed_and_the_gold_still_comes(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
                   "fake.bags = {[0] = {size = 1, items = {[1] = {id = 2589, count = 20}}}}; "
                   "fake.inbox = {{sender = 'Corwin Tidwell', subject = 'Linen', items = {{id = 2589, count = 20}}}}")
        self.s.login()
        self.s.advance(4)
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        n = [x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == 'Mail' and x['key'] == 'mail'][0]
        self.assertEqual(n['wait'], 'Bags full: make room first')     # BAG-31a
        self.s.run("table.insert(fake.inbox, {sender = 'Alliance Auction House', subject = 'Auction successful', money = 900})")
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.advance(1)
        self.s.frame(2)
        n = [x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == 'Mail' and x['key'] == 'mail'][0]
        self.assertEqual(n['words'], 'Mail: take 1 letter (9s 0c)')
        self.assertIn('the items wait', n['why'])


if __name__ == '__main__':
    unittest.main()
