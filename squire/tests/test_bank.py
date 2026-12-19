"""Bags and Bank (squire/spec/items.md): one fate for every stack, and at an open bank one press takes what the bags are
short of and puts away what waits, a stack a step; in a town the put-aways are an errand at its bank."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'PriceData']
# The house's usual price for Linen Cloth: nothing claims it, and the vendor's 13c is far under what the house nets, so
# it waits in the bank for the house's own check (BANK-07; with no price at all a vendor would take it, SELL-06).
PRICES = ("NS.PriceData = {fields = {'ref', 'low7'}, markets = {['US:CAMWOW US2 Realm 3 PvE:Alliance'] = "
          "{['2589'] = {120, 95}}}}")
ROGUE = ("fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; "
         "fake.items[6947] = {'Instant Poison', 'l', 1, 20, 20, 'Consumable', 'Other', 20, '', 0, 5}; "
         "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
         "fake.items[25] = {'Worn Shortsword', 'l', 1, 2, 1, 'Weapon', 'Swords', 1, 'INVTYPE_WEAPON', 0, 7, 2, 7}; "
         "fake.items[4865] = {'Ruined Pelt', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, 5}; "
         "fake.bags = {[0] = {size = 16, items = {[1] = {id = 6948, count = 1}, [2] = {id = 2589, count = 14}, "
         "[3] = {id = 25, count = 1}, [4] = {id = 4865, count = 2}, [5] = {id = 6947, count = 20}, [6] = {id = 6947, count = 8}}}}; "
         "fake.bank = {[-1] = {size = 28, items = {[1] = {id = 3775, count = 20}}}}; "
         "fake.items[3775] = {'Crippling Poison', 'l', 1, 20, 20, 'Consumable', 'Other', 20, '', 0, 5}")


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run(ROGUE)
        self.s.run(PRICES)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def fates(self):
        return {(f['bag'], f['slot']): (f['fate'], f.get('move')) for f in self.s.pyev("NS.ask('Bags', 'fates')")}

    def open_bank(self):
        self.s.run("fake.windows.bank = true; fake.npc(2455, 'Olivia Burnside')")
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.frame(2)

    def need(self):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Bank':
                return n['need']


class FateTests(Base):
    def test_every_stack_gets_one_fate(self):
        f = self.fates()
        self.assertEqual(f[(0, 1)][0], 'keep')          # Hearthstone: field kit
        self.assertEqual(f[(0, 2)][0], 'bank')          # Linen Cloth waits in the bank
        self.assertEqual(f[(0, 3)][0], 'wear')          # gear: Gear puts it on (it fills his empty main hand, GEAR-03)
        self.assertEqual(f[(0, 4)][0], 'sell')          # grey junk
        self.assertEqual(f[(0, 5)][0], 'keep')          # a stack of poison rides in the bags
        self.assertEqual(f[(0, 6)][0], 'bank')          # the extra poison waits in the bank (FIGHT-24)


class OneNeedTests(SquireCase):
    def test_one_modules_claim_and_stock_of_an_item_are_one_need_different_modules_add_up(self):
        s = self.make(plugs=PLUGS)
        s.module('''
local _, FS = ...
local A = FS.module('Pantry', {})
A:answer('claims', function() return {{item = 2589, count = 20, where = 'bags', why = 'kept'}} end)
A:answer('stock', function() return {{item = 2589, bags = 20, get = {'bank'}, why = 'stocked'}} end)
''')
        s.login()
        self.assertEqual(s.pyev("NS.ask('Bags', 'wants')")['2589']['bags'], 20)       # not 40
        s.module('''
local _, FS = ...
FS.module('Tailor', {}):answer('stock', function() return {{item = 2589, bags = 10, get = {'bank'}, why = 'a craft'}} end)
''')
        # 11-29: once something is said, the last answer is handed out while the new one is worked out in the background
        s.run("NS.bus.publish('Core.moduleSwitched', 'Tailor', true)")                # OTHER-11m: said, as a switch is
        said = s.ev("NS.bus.counts['Bags.wants'] or 0")
        self.assertEqual(s.pyev("NS.ask('Bags', 'wants')")['2589']['bags'], 20)
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Bags', 'wants')")['2589']['bags'], 30)       # two needs
        self.assertGreater(s.ev("NS.bus.counts['Bags.wants'] or 0"), said)             # and said, for who showed the old
        # what a press does gets the moment's own answer at once
        s.module('''
local _, FS = ...
FS.module('Cook', {}):answer('stock', function() return {{item = 2589, bags = 5, get = {'bank'}, why = 'a dish'}} end)
''')
        s.run("NS.bus.publish('Core.moduleSwitched', 'Cook', true)")                  # a change said on the bus
        self.assertEqual(s.pyev("NS.ask('Bags', 'wants', nil, true)")['2589']['bags'], 35)


class SettleTests(Base):
    """OTHER-11q (12-02, "keep going": at a vendor each sale's bag read made the bank's rows again): away from the bank a
    burst of bag changes is followed once, a second after it ends; at the bank at once."""
    def count_shows(self):
        self.s.run("SHOWS = 0; for m in NS.each() do if m.name == 'Bank' then BANK = m end end; "
                   "local o = BANK.show; BANK.show = function(...) SHOWS = SHOWS + 1; return o(...) end")

    def test_a_burst_away_from_the_bank_is_one_show(self):
        self.count_shows()
        for i in range(5):                                                       # a sale every 0.25 s
            self.s.run(f'fake.bags[0].items[1].count = {14 - i}')
            self.s.fire('BAG_UPDATE_DELAYED')
            self.s.advance(0.25)
        self.assertEqual(self.s.ev('SHOWS'), 0)
        self.s.advance(2)
        self.assertEqual(self.s.ev('SHOWS'), 1)

    def test_at_the_bank_at_once(self):
        self.open_bank()
        self.count_shows()
        self.s.run('fake.bags[0].items[1].count = 13')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)
        self.assertGreaterEqual(self.s.ev('SHOWS'), 1)


class BankTests(Base):
    def test_one_press_takes_and_puts_a_stack_at_a_time(self):
        self.open_bank()
        n = self.need()
        self.assertEqual(n['words'], 'Bank: take 1, put away 2')
        self.assertEqual(n['why'].split('\n'), ['Take 20 Crippling Poison', 'Put away 14 Linen Cloth', 'Put away 8 Instant Poison'])
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bank')")
        self.s.advance(2)
        bags = self.s.pyev("fake.bags[0].items")
        held = sorted((e['id'], e['count']) for e in (bags.values() if isinstance(bags, dict) else bags))
        self.assertIn((3775, 20), held)                 # taken
        self.assertNotIn((2589, 14), held)              # put away
        self.assertEqual(sum(c for i, c in held if i == 6947), 20)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertIsNone(self.need())                  # nothing left to do

    def test_a_closed_bank_stops_the_moves(self):
        self.open_bank()
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bank')")
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')      # 11-29: the game's own close event decides (Bagnon hides BankFrame while open)
        self.s.advance(2)
        self.assertEqual(sum(1 for a in self.s.pyev('fake.acts') or [] if a[0] in ('use', 'lay')), 1)   # the first only

    def test_in_town_the_put_aways_are_an_errand_at_the_bank(self):
        n = self.need()
        self.assertEqual(n['words'], 'Bank: put away 2 things')
        self.assertEqual(n['urgency'], 'soon')
        self.assertTrue(n['place']['npc'])

    def test_never_a_trip_from_the_field(self):
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)
        self.assertIsNone(self.need())


class FullBankTests(Base):
    """BANK-17, 17b (11-29: "bank full error again, stuck task"): the put-aways are planned against the bank's room."""
    bank = "fake.bank = {[-1] = {size = 1, items = {[1] = {id = 2589, count = 20}}}}"     # one full stack of Linen

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run(ROGUE)
        self.s.run(self.bank)
        self.s.run(PRICES)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def test_a_full_bank_is_never_a_stop(self):
        self.open_bank()                                     # read once, so its room is known
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertIsNone(self.need())

    def test_at_the_open_bank_the_row_is_greyed_and_a_press_moves_nothing(self):
        self.open_bank()
        n = self.need()
        self.assertEqual(n['words'], 'Bank: 2 things cannot go in')
        self.assertEqual(n['wait'], 'The bank is full: 2 things cannot go in (BANK-17)')
        before = len(self.s.pyev('fake.acts') or [])
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bank')")
        self.s.advance(2)
        self.assertEqual(len(self.s.pyev('fake.acts') or []), before)

    def test_a_put_the_open_bank_refuses_stops_the_run_and_greys(self):
        # the bank as read has room, but the game finds none: the run stops, the row greys, no error
        self.s.run("fake.bank[-1].size = 3")
        self.open_bank()
        self.s.run("fake.bank[-1].size = 1")                          # filled meanwhile, not read yet
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bank')")
        self.s.advance(2)
        self.s.frame(2)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])
        self.assertIn('cannot go in', self.need()['words'])

    def test_room_made_offers_the_put_away_again(self):            # BANK-17a
        self.open_bank()
        self.s.run("fake.bank[-1].size = 3")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(2)
        self.assertEqual(self.need()['words'], 'Bank: put away 2')


if __name__ == '__main__':
    unittest.main()
