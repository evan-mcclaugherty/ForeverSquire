"""OTHER-11s (12-02, "go for it": the windows he opens in a town). A vendor, the bank, the mailbox and a trainer each
made work no window changes: every bag count walked every slot (273 at one vendor), the kill pace trimmed a long list
one gap at a time (6 times a gold plan), a trainer's window said Crafting changed to some fifteen modules, the bank
weighed every quest in his log, and every vendor priced the account's bags again."""
import unittest

from harness import SquireCase
import test_tailoring as tl


def module(s, name, var):
    s.run(f"for m in NS.each() do if m.name == \"{name}\" then {var} = m end end")


class CountTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}, [2] = {id = 2589, count = 3}}}}")
        self.s.login()
        self.s.advance(5)

    def count(self, item, where='bags'):
        return self.s.ev(f"NS.ask('Characters', 'count', {item}, '{where}')")

    def test_a_count_follows_every_bag_read(self):
        self.assertEqual(self.count(2589), 23)                       # by id
        self.assertEqual(self.count("'2589'"), 23)                   # by its key
        self.assertEqual(self.count(2590), 0)
        self.s.run("fake.bags[0].items[2] = nil")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.count(2589), 20)                       # the next read's own
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2589)"), 20)   # everywhere


class PaceCycleTests(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.login()
        self.s.advance(2)
        module(self.s, 'Pace', 'PACE')

    def cycle(self):
        return self.s.ev("NS.ask('Pace', 'cycle')")

    def test_kept_until_a_fight_is_counted(self):
        self.s.run("local d = PACE.db(); d.fights = {{t = 100, k = 1}, {t = 200, k = 1}}")
        self.assertEqual(self.cycle(), 100)
        self.s.run("local d = PACE.db(); d.fights[#d.fights + 1] = {t = 220, k = 1}")   # a fight recorded
        self.assertEqual(self.cycle(), 20)
        self.s.run("local d = PACE.db(); d.fights[#d.fights].g = true")                  # it was a group's after all
        self.assertEqual(self.cycle(), 100)

    def test_the_last_300_gaps(self):
        self.s.run("local d = PACE.db(); d.fights = {}; local t = 0; "
                   "for i = 1, 101 do t = t + 50; d.fights[#d.fights + 1] = {t = t, k = 1} end; "
                   "for i = 1, 300 do t = t + 10; d.fights[#d.fights + 1] = {t = t, k = 1} end")
        self.assertEqual(self.cycle(), 10)                           # the older 50 s gaps are out


class TrainerTests(SquireCase):
    def test_a_trainer_says_the_steps_not_a_change(self):
        s = self.make()
        s.run("fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        s.login()
        s.advance(5)
        s.frame(3)

        def said(name):
            return sum(1 for n, _ in s.said() if n == name)
        changed, steps = said('Crafting.changed'), said('Crafting.steps')
        s.fire('TRAINER_SHOW')
        s.frame(2)
        s.fire('TRAINER_CLOSED')
        s.frame(2)
        self.assertEqual(said('Crafting.changed'), changed)
        self.assertGreaterEqual(said('Crafting.steps') - steps, 2)


class BankQuestRowsTests(SquireCase):
    def test_the_bank_makes_the_item_rows_not_the_quests_to_let_go(self):
        s = self.make()
        s.run("fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        s.login()
        s.advance(5)
        s.frame(5)
        module(s, 'Quests', 'QM')
        s.run("WEIGHS, ROWS = 0, 0; local w, r = QM.weigh, QM.leftoverRow; "
              "QM.weigh = function(...) WEIGHS = WEIGHS + 1; return w(...) end; "
              "QM.leftoverRow = function(...) ROWS = ROWS + 1; return r(...) end")
        s.fire('BANKFRAME_OPENED')
        s.frame(3)
        s.fire('BANKFRAME_CLOSED')
        s.frame(3)
        self.assertGreater(s.ev('ROWS'), 0)                         # the bank's leftovers looked at
        self.assertEqual(s.ev('WEIGHS'), 0)                         # his log did not change
        s.run("NS.bus.publish('Leveling.steps', 'aim')")              # OTHER-11u: the sweep's next spot only
        s.frame(3)
        self.assertEqual(s.ev('WEIGHS'), 0)
        s.run("NS.bus.publish('Quests.logChanged')")
        s.advance(1)                                                # OTHER-11v: a burst settles half a second
        s.frame(3)
        self.assertGreater(s.ev('WEIGHS'), 0)


class VendorBagPriceTests(tl.Base):
    guide_bags = "[4496] = 6, [5762] = 6, [4497] = 10"
    vendors = ("vendors = {[1387] = {2321, 2604, 2320, 4497}}, "
               "prices = {[2321] = {100, 1}, [2604] = {50, 1}, [2320] = {10, 1}, [4497] = {200, 1}}")

    def read(self, ids):
        goods = ', '.join("{index = %d, id = %d, price = 100, lot = 1, available = -1}" % (i + 1, x) for i, x in enumerate(ids))
        self.s.run("NS.bus.publish('Vendor.read', 1387, {" + goods + "})")
        self.s.frame(4)

    def test_only_a_vendor_selling_a_priced_bag_prices_them_again(self):
        module(self.s, 'Tailoring', 'TM')
        self.s.run("BUILDS = 0; local o = TM.build; TM.build = function(...) BUILDS = BUILDS + 1; return o(...) end")
        self.read([2321])                          # the first read of the session prices them (the discount unseen)
        first = self.s.ev('BUILDS')
        self.assertGreater(first, 0)
        self.read([2321, 2604])                    # thread and dye: no bag
        self.s.run("NS.ask('Tailoring', 'crafts')")
        self.assertEqual(self.s.ev('BUILDS'), first)
        self.read([2321, 4497])                    # this vendor sells a bag priced
        self.assertGreater(self.s.ev('BUILDS'), first)


class BankReadTests(SquireCase):
    """OTHER-11t: a bank read the same as the last says only that the bank was read."""
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
                   "fake.bank = {[-1] = {size = 28, items = {[1] = {id = 2589, count = 20}}}}; "
                   "fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        self.s.login()
        self.s.advance(5)

    def said(self, name):
        return sum(1 for n, _ in self.s.said() if n == name)

    def visit(self, change=None):
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(2)
        if change:
            self.s.run(change)
            self.s.fire('PLAYERBANKSLOTS_CHANGED')
            self.s.advance(2)
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.advance(1)

    def test_the_same_bank_is_read_not_changed(self):
        self.visit()
        bank, read = self.said('Characters.bank'), self.said('Characters.bankRead')
        self.s.run("HELD = ForeverSquireDB.modules.Characters.chars[NS.game.me()].bank")
        self.visit()                                                     # nothing moved since
        self.assertEqual(self.said('Characters.bank'), bank)
        self.assertEqual(self.said('Characters.bankRead'), read + 1)
        self.assertTrue(self.s.ev("ForeverSquireDB.modules.Characters.chars[NS.game.me()].bank == HELD"))   # kept
        self.visit("fake.bank[-1].items[1].count = 15")                  # something moved
        self.assertGreater(self.said('Characters.bank'), bank)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2589, 'bank')"), 15)


class BankWindowPlansTests(tl.Base):
    """OTHER-11t: the bank's opening and closing show the rows again from the plans there are."""
    def test_tailoring_favor_and_the_quest_crafts_stand(self):
        for e in ('BANKFRAME_OPENED', 'BANKFRAME_CLOSED'):              # the first visit learns where the bank is
            self.s.fire(e)
            self.s.frame(4)
        self.s.advance(2)
        self.s.frame(4)
        module(self.s, 'Tailoring', 'TM')
        module(self.s, "Merchant's Favor", 'FM')
        self.s.run("TB, FB = 0, 0; local t, f = TM.build, FM.plan; "
                   "TM.build = function(...) TB = TB + 1; return t(...) end; "
                   "FM.plan = function(...) FB = FB + 1; return f(...) end")
        crafts = sum(1 for n, _ in self.s.said() if n == 'Quests.crafts')
        for e in ('BANKFRAME_OPENED', 'BANKFRAME_CLOSED'):
            self.s.fire(e)
            self.s.frame(4)
        self.assertEqual(self.s.ev('TB'), 0)
        self.assertEqual(self.s.ev('FB'), 0)
        self.assertEqual(sum(1 for n, _ in self.s.said() if n == 'Quests.crafts'), crafts)


class BackgroundPassTests(SquireCase):
    """OTHER-11u (12-02): on the game's own clock (debugprofilestop moves between any two reads) a module that once took more
    than a frame's budget never ran again in the background, and his bag plan's pass never ended."""
    def test_a_pass_ends_on_a_fine_clock(self):
        s = self.make(plugs=['ItemList'])
        s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}}}}")
        s.login()
        s.advance(5)
        s.frame(60)
        module(s, 'Bags', 'BG')
        s.run("local n = 0; debugprofilestop = function() n = n + 0.01; return n end")       # a clock that always moves
        s.run("for k in pairs(BG.stepCost) do BG.stepCost[k] = 5 end")                      # each step once over 2 ms
        self.assertGreater(s.ev("(function() local n = 0; for _ in pairs(BG.stepCost) do n = n + 1 end; return n end)()"), 0)
        s.run("NS.bus.publish('Gear.kept')")                                                # something it reads was said
        s.advance(2)
        s.run("NS.ask('Bags', 'wants')")                                                    # worked out in the background
        self.assertTrue(s.ev("NS.ask('Bags', 'passing')"))
        s.frame(120)                                                                         # a step a frame at least
        self.assertFalse(s.ev("NS.ask('Bags', 'passing')"))


class GearGoldTests(SquireCase):
    """OTHER-11x (12-02, his Stormwind visit): Buying's rows, the gold plan and Gear's picks worked each other out again
    in a loop; the picks read only the gold he may spend."""
    def test_a_gold_plan_that_leaves_his_gold_keeps_the_picks(self):
        s = self.make(plugs=['ItemList'])
        s.login()
        s.advance(5)
        module(s, 'Gear', 'GR')
        s.run("SPEND = 123456; local a = NS.ask; NS.ask = function(m, q, ...) "
              "if m == 'Gold' and q == 'spendable' then return SPEND end return a(m, q, ...) end")
        s.run("NS.bus.publish('Gold.plan', {}); PREV = GR.picks()")
        s.run("NS.bus.publish('Gold.plan', {})")                                     # the same gold
        self.assertTrue(s.ev("GR.picks() == PREV"))
        s.run("SPEND = 223456; NS.bus.publish('Gold.plan', {})")                     # ten gold more
        self.assertFalse(s.ev("GR.picks() == PREV"))


if __name__ == '__main__':
    unittest.main()
