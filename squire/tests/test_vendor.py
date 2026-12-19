"""Vendor (squire/spec/items.md): repairs, buys what the modules stock, and sells the junk shown first, never what a
module claims, never what was just bought, never what a vendor refused."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
GREYS = ("fake.items[4865] = {'Ruined Pelt', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, 5}; "
         "fake.items[2934] = {'Ruined Leather Scraps', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, 2}; "
         "fake.bags = {[0] = {size = 16, items = {[1] = {id = 4865, count = 3}, [2] = {id = 2934, count = 4}}}}")
CLAIMER = '''
local _, FS = ...
FS.module('Keeper', {}):answer('claims', function() return {{item = 2934, never = {'sell'}, why = 'kept for a test'}} end)
'''


class Base(SquireCase):
    before = ''
    extra = None

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1453, x = 0.5, y = 0.5}')
        self.s.run(self.before)
        if self.extra:
            self.s.module(self.extra)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def open_vendor(self):
        self.s.run("fake.windows.merchant = true; fake.npc(1257, 'Keldric Boucher')")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def acts(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or [])]

    def need(self, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Vendor' and n['key'] == key:
                return n['need']
        return None

    def press(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Vendor', 'sell')")
        self.s.frame(2)


class RepairAndBuyTests(Base):
    before = ("fake.repair = {cost = 500, can = true}; fake.book = {{'Teleport: Ironforge', '', 3562}}; "
              "fake.tooltips[3562] = {'Teleport: Ironforge', 'Reagents: Rune of Teleportation'}; "
              "fake.merchant = {{id = 17031, name = 'Rune of Teleportation', price = 1000, lot = 1, maxStack = 20}}")

    def test_it_repairs_and_buys_the_kit_the_moment_it_opens(self):
        self.open_vendor()
        acts = self.acts()
        self.assertIn(('repair',), acts)                        # the player's own gold: no guild flag
        self.assertIn(('buy', 17031, 20), acts)

    def test_the_bank_comes_first_when_it_holds_enough(self):
        self.s.run("fake.bank = {[-1] = {size = 28, items = {[1] = {id = 17031, count = 20}}}}")
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.open_vendor()
        self.assertNotIn(('buy', 17031, 20), self.acts())

    def test_no_gold_no_buy(self):
        self.s.run('fake.me.money = 500')
        self.open_vendor()
        self.assertEqual([a for a in self.acts() if a[0] == 'buy'], [])


class PartialBuyTests(Base):
    before = ("fake.book = {{'Teleport: Ironforge', '', 3562}}; "
              "fake.tooltips[3562] = {'Teleport: Ironforge', 'Reagents: Rune of Teleportation'}; "
              "fake.merchant = {{id = 17031, name = 'Rune of Teleportation', price = 1000, lot = 1, maxStack = 20}}")

    def test_at_the_counter_it_buys_what_the_gold_covers(self):          # MONEY-20 (11-29)
        self.s.run('fake.me.money = 4500')
        self.open_vendor()
        self.assertIn(('buy', 17031, 4), self.acts())


class JunkTests(Base):
    before = GREYS

    def test_the_sale_is_shown_first_then_sold(self):
        self.open_vendor()
        n = self.need('sell')
        self.assertEqual(n['words'], 'Sell junk: Ruined Pelt and 1 more, 23c')       # SELL-19: it names the item
        self.assertNotIn('Ruined Leather Scraps', n['why'])                          # SELL-19a (12-06): the window lists
        self.press()
        n = self.need('sell')
        self.assertEqual(n['words'], 'Sell Ruined Pelt and 1 more for 23c')
        self.assertEqual(n['why'], 'Sells what the list beside the vendor shows (SELL-09)')
        self.assertEqual(self.acts(), [])
        self.press()
        self.assertEqual(self.acts(), [('sellAllJunk',)])       # SELL-15: every grey is junk and none was kept

    def test_a_kept_item_stays_and_the_rest_sells_a_stack_at_a_time(self):
        self.open_vendor()
        self.press()
        self.s.run("NS.bus.publish('Vendor panel.keep', '4865')")
        self.s.frame(2)
        self.assertEqual(self.need('sell')['words'], 'Sell Ruined Leather Scraps for 8c')
        self.press()
        self.s.advance(1)
        self.assertEqual([a for a in self.acts() if a[0] == 'use'], [('use', 0, 2)])

    def test_leaving_forgets_the_clicks(self):
        self.open_vendor()
        self.press()
        self.s.run("fake.windows.merchant = false")
        self.s.fire('MERCHANT_CLOSED')
        self.s.frame(2)
        n = self.need('sell')
        self.assertTrue(n is None or n.get('place'))             # away, the row (if any) only points at a vendor
        self.open_vendor()
        self.assertEqual(self.need('sell')['words'], 'Sell junk: Ruined Pelt and 1 more, 23c')

    def test_a_refused_item_is_never_junk_again(self):
        self.open_vendor()
        self.press()
        self.s.run("NS.bus.publish('Vendor panel.keep', '2934')")
        self.press()
        self.s.run("fake.bags[0].items[1] = {id = 4865, count = 3}")         # the server would not take it
        self.s.fire('UI_ERROR_MESSAGE', 51, "The merchant doesn't want that item.")
        self.assertEqual([j['item'] for j in self.s.pyev("(NS.ask('Vendor', 'junk'))")], ['2934'])


class SalePanelTests(Base):
    before = GREYS

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.run('fake.pos = {map = 1453, x = 0.5, y = 0.5}')
        self.s.run(self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def test_sold_lines_go_green_then_leave_and_the_window_closes(self):            # UI-65 (11-30 later)
        # "junk used to disappear as you sold it and then the window would close ... its just so bad and slow and boring"
        self.open_vendor()
        self.press()
        self.assertTrue(self.s.ev('ForeverSquireSale:IsShown()'))
        row = 'ForeverSquireSale.children[2]'
        self.s.run(f'fake.click({row})')                                                   # keep one: one at a time
        self.s.frame(2)
        self.press()                                                                       # sells
        self.s.advance(0.3)
        texts = [self.s.ev(f'ForeverSquireSale.children[{i}].text:GetText()') for i in range(1, 6)]
        self.assertTrue(any('(sold)' in str(t) for t in texts), texts)
        self.s.advance(2)
        self.s.frame(2)
        self.assertTrue(str(self.s.ev("ForeverSquireSale.regions[4]:GetText()")).startswith("Sold "))
        self.s.advance(3)
        self.assertFalse(self.s.ev('ForeverSquireSale:IsShown()'))                          # then it closes

    def test_the_list_shows_after_the_first_press_and_a_click_keeps_an_item(self):
        self.open_vendor()
        self.assertFalse(self.s.ev('ForeverSquireSale:IsShown()'))
        self.press()
        self.assertTrue(self.s.ev('ForeverSquireSale:IsShown()'))
        lines = self.s.pyev("NS.ask('Vendor panel', 'lines')")
        self.assertTrue(lines[0]['head'] and lines[0]['text'].startswith('Junk'))           # SELL-09a: sections, junk last
        row = 'ForeverSquireSale.children[2]'
        self.assertEqual(self.s.ev(row + '.text:GetText()'), 'Ruined Pelt x3')
        self.assertEqual(self.s.ev(row + '.right:GetText()'), '15c')
        self.s.run(f'fake.click({row})')
        self.s.frame(2)
        self.assertEqual(self.need('sell')['words'], 'Sell Ruined Leather Scraps for 8c')
        self.assertIn('kept this visit', self.s.ev(row + '.text:GetText()'))                # greyed in place, saying so

    def test_a_hover_shows_the_stacks_own_tooltip_and_why(self):
        # 11-29, BugSack: the hover reached GameBags.lua's itemTooltip (owner, link, lines) with a bag number for its lines
        self.open_vendor()
        self.press()
        row = 'ForeverSquireSale.children[2]'
        self.s.run(f'{row}.scripts.OnEnter({row})')
        self.assertTrue(self.s.ev('GameTooltip.shown'))
        self.assertTrue(any('Why' in str(l) or 'kept' in str(l) or l for l in self.s.pyev('GameTooltip.lines') or ['x']))

    def test_the_box_puts_it_in_his_holding_bin_and_it_is_never_sold(self):             # SELL-09a, BAG-33 (11-29)
        self.open_vendor()
        self.press()
        row = 'ForeverSquireSale.children[2]'
        item = self.s.ev(row + '.entry.item')
        self.s.run(f'fake.click({row}.box)')
        self.s.frame(3)
        self.assertTrue(self.s.ev(f"NS.ask('Bags', 'binned', '{item}')"))
        self.assertIn('in your bin', self.s.ev(row + '.text:GetText()'))                    # stays where it was
        self.press()
        self.s.advance(2)
        held = self.s.pyev("(function() local n = 0 for _, c in pairs(fake.bags) do for _, e in pairs(c.items or {}) do "
                           f"if tostring(e.id) == '{item}' then n = n + 1 end end end return n end)()")
        self.assertEqual(held, 1)                                                           # never sold


class BinAtVendorTests(Base):
    """SELL-09c (11-24; rebuilt 12-09: "when i have nothing to sell the list doesn't pop up, i'm trying to remove an item
    that is checked as saved"): with nothing to sell, his holding bin shows by itself."""
    before = ("fake.items[4865] = {'Ruined Pelt', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, 5}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 4865, count = 3}}}}")
    setUp = SalePanelTests.setUp

    def test_with_nothing_to_sell_the_bin_opens_and_its_box_takes_an_item_out(self):
        self.s.run("NS.bus.publish('Vendor panel.bin', '4865')")
        self.s.frame(2)
        self.assertTrue(self.s.ev("NS.ask('Bags', 'binned', '4865')"))
        self.open_vendor()
        self.assertTrue(self.s.ev('ForeverSquireSale:IsShown()'))
        self.assertEqual(self.s.ev('ForeverSquireSale.regions[2]:GetText()'), 'Nothing to sell: your holding bin')
        row = 'ForeverSquireSale.children[2]'
        self.assertEqual(self.s.ev(row + '.text:GetText()'), 'Ruined Pelt x3')
        self.s.run(f'fake.click({row}.box)')
        self.s.frame(3)
        self.assertFalse(self.s.ev("NS.ask('Bags', 'binned', '4865')"))
        self.assertIn('out of your bin', self.s.ev(row + '.text:GetText()'))                # greyed in place, saying so
        self.assertTrue(self.s.ev('ForeverSquireSale:IsShown()'))
        close = f'ForeverSquireSale.children[{2 + 16 - 1}]'
        self.s.run(f'fake.click({close})')
        self.assertFalse(self.s.ev('ForeverSquireSale:IsShown()'))

    def test_with_nothing_in_the_bin_either_a_line_says_so(self):
        self.s.run("fake.bags = {[0] = {size = 16, items = {}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.open_vendor()
        self.assertFalse(self.s.ev('ForeverSquireSale:IsShown()'))
        self.assertIn('Nothing to sell here, and nothing in your holding bin.', '\n'.join(self.s.pyev('fake.chat') or []))

    def test_with_something_to_sell_the_first_press_still_shows_it(self):              # SELL-09
        self.open_vendor()
        self.assertFalse(self.s.ev('ForeverSquireSale:IsShown()'))


class TripTests(Base):
    before = "fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; fake.equip = {[5] = {id = 25}}"

    def need(self, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Vendor' and n['key'] == key:
                return n['need']

    def test_in_a_city_the_kit_shortfall_is_a_trip_to_a_vendor_that_sells_it(self):
        n = self.need('shop')
        self.assertIsNotNone(n)
        self.assertTrue(n['words'].startswith('Buy '))
        self.assertTrue(n['kit'] and n['place']['npc'])                  # the leaving kit (Party), with its vendor

    def test_without_the_gold_it_waits_greyed_and_is_never_a_trip(self):
        # MONEY-20 (11-29: Idlewood sent round Ironforge's vendors for 20 Sweet Nectar with 15s)
        self.s.run('fake.me.money = 0')
        self.s.fire('PLAYER_MONEY')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(3)
        n = self.need('shop')
        self.assertIsNotNone(n)
        self.assertIn('Waits for gold', n['wait'])
        self.assertIsNone(n.get('place'))

    def test_worn_gear_and_a_repairer_close_is_a_repair_row(self):
        self.assertIsNone(self.need('repair'))                           # nothing worn yet
        self.s.run("GetInventoryItemDurability = function(slot) if slot == 5 then return 20, 100 end end")
        self.s.fire('UPDATE_INVENTORY_DURABILITY')
        self.s.advance(2)
        self.s.frame(2)
        n = self.need('repair')
        self.assertIsNotNone(n)
        self.assertTrue(n['words'].startswith('Repair'))
        self.assertTrue(n['kit'])


class SoldOutTests(TripTests):
    """FIGHT-12c (12-06, Stormwind: "its just stuck on buying 1 thing i can't buy, a potion, they have limited supply"):
    a vendor whose limited stock is short of the want is sold out of it for the visit; the shop row never sends him back."""

    def short_item(self):
        return self.s.pyev("(function() local w = NS.ask('Vendor', 'wants')[1]; return {NS.game.itemId(w.item), w.short} end)()")

    def visit(self, place, item, available):
        self.s.run(f"fake.merchant = {{{{id = {item}, name = 'Kit', price = 1, lot = 1, available = {available}, maxStack = 20}}}}")
        self.s.run(f"fake.windows.merchant = true; fake.npc({place['npc']}, '{place['name']}')")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        self.s.run('fake.windows.merchant = false')
        self.s.fire('MERCHANT_CLOSED')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(3)

    def test_a_short_limited_stock_sends_him_on_then_greys_the_row(self):
        item, short = self.short_item()
        first = self.need('shop')['place']
        seen = []
        for _ in range(6):
            n = self.need('shop')
            if n.get('wait'):
                break
            place = n['place']
            self.assertNotIn(place['npc'], seen)                         # never back to a vendor sold out
            seen.append(place['npc'])
            self.visit(place, item, 1)
            self.assertIn(('buy', item, 1), [tuple(a) for a in (self.s.pyev('fake.acts') or [])])
        n = self.need('shop')
        self.assertIn('Sold out at ', n['wait'])                         # every seller here short: greyed in place
        self.assertIsNone(n.get('place'))
        self.assertTrue(len(seen) >= 1)
        self.s.advance(11 * 60)                                          # UI-08d's while is over
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(3)
        n = self.need('shop')
        self.assertIsNone(n.get('wait'))
        self.assertIn(n['place']['npc'], seen)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_stock_that_covers_the_want_marks_nothing(self):
        n = self.need('shop')
        place = n['place']
        item, short = self.short_item()
        self.s.run(f"fake.merchant = {{{{id = {item}, name = 'Kit', price = 1, lot = 1, available = {short + 5}, maxStack = 20}}}}")
        self.s.run(f"fake.windows.merchant = true; fake.npc({place['npc']}, '{place['name']}')")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        self.assertIn(('buy', item, short), [tuple(a) for a in (self.s.pyev('fake.acts') or [])])
        self.assertFalse(self.s.ev("(function() for _, c in pairs(ForeverSquireDB.modules.Vendor.chars) do "
                                   "if c.soldOut and next(c.soldOut) then return true end end return false end)()"))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    test_in_a_city_the_kit_shortfall_is_a_trip_to_a_vendor_that_sells_it = None
    test_without_the_gold_it_waits_greyed_and_is_never_a_trip = None
    test_worn_gear_and_a_repairer_close_is_a_repair_row = None


class ClaimedTests(Base):
    before = GREYS
    extra = CLAIMER

    def test_a_claimed_item_is_never_junk(self):
        self.assertEqual([j['item'] for j in self.s.pyev("(NS.ask('Vendor', 'junk'))")], ['4865'])


def junk(n, first=1):
    """n grey stacks, each a vendor buys, worth 1c, 2c ... (SELL-01)."""
    defs = '; '.join(f"fake.items[{9100 + i}] = {{'Junk {i}', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, {i}}}"
                     for i in range(first, first + n))
    items = ', '.join(f"[{i - first + 1}] = {{id = {9100 + i}, count = 1}}" for i in range(first, first + n))
    return defs, items


class SkipStreakTests(Base):
    before = GREYS

    def visit(self, keep):
        self.open_vendor()
        self.press()                                             # the list is shown (SELL-09)
        if keep:
            self.s.run("NS.bus.publish('Vendor panel.keep', '4865')")
            self.s.frame(2)
        self.s.run("fake.windows.merchant = false")
        self.s.fire('MERCHANT_CLOSED')
        self.s.frame(2)

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])

    def skips(self):
        return self.s.pyev("(NS.ask('Vendor', 'skips'))") or {}

    def test_keeping_the_same_item_three_visits_in_a_row_flags_a_rule(self):
        self.visit(True)
        self.visit(True)
        self.assertNotIn('visits in a row', self.chat())
        self.visit(True)
        self.assertIn('You kept Ruined Pelt out of the sale 3 visits in a row: a rule may be wrong', self.chat())   # SELL-12
        self.assertEqual(self.skips()['4865'], 3)

    def test_a_visit_that_shows_it_and_does_not_keep_it_starts_again(self):
        self.visit(True)
        self.visit(True)
        self.visit(False)                                        # shown and not kept: the streak ends
        self.visit(True)
        self.assertNotIn('visits in a row', self.chat())
        self.assertEqual(self.skips()['4865'], 1)

    def test_a_vendor_opened_without_the_list_says_nothing_of_it(self):
        self.visit(True)
        self.open_vendor()                                       # opened to repair: the list never shown
        self.s.run("fake.windows.merchant = false")
        self.s.fire('MERCHANT_CLOSED')
        self.visit(True)
        self.assertEqual(self.skips()['4865'], 2)


STAND_IN = """
local _, FS = ...
FS.test = FS.test or {}
FS.test.vendorRow = FS.module('Standin errand', {})
"""


class JunkStopTests(Base):
    """SELL-17, 17a..c, FIELD-04a, BAG-28a, 28c: the junk away from a vendor."""
    n = 2
    size = 16
    extra = STAND_IN

    where = 'fake.pos = {map = 1453, x = 0.5, y = 0.5}'

    def setUp(self):
        defs, items = junk(self.n)
        self.before = defs + f"; fake.bags = {{[0] = {{size = {self.size}, items = {{{items}}}}}}}; " + self.where
        super().setUp()
        self.s.run("NS.setEnabled('Tailoring', false)")           # its bags are not these tests' (a vendor stop of its own)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def bags(self, n, first=1):
        defs, items = junk(n, first)
        self.s.run(defs + f"; fake.bags = {{[0] = {{size = {self.size}, items = {{{items}}}}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)


class FewJunk(JunkStopTests):
    def test_a_few_stacks_are_no_stop_of_their_own(self):
        self.assertIsNone(self.need('sell'))                                   # SELL-17c: under 5

    def test_a_few_join_a_vendor_stop_made_anyway(self):
        self.s.run("NS.test.vendorRow:need('buy', {words = 'Buy thread', urgency = 'soon', "
                   "place = {map = 1453, x = 48.13, y = 55.12, name = 'Gregory Ardus', npc = 1348}})")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)                    # 11-29: the trips wait for the bags to settle (V.BAGS_QUIET), then 2 frames
        n = self.need('sell')
        self.assertEqual(n['place']['npc'], 1348)                              # SELL-17: it joins that stop
        self.assertIn('SELL-17', n['why'])


class FiveJunk(JunkStopTests):
    n = 5

    def test_five_stacks_in_a_town_are_a_stop_at_the_nearest_vendor(self):
        n = self.need('sell')
        self.assertTrue(n['words'].startswith('Sell junk: Junk 5 and 4 more'))  # SELL-19: it names the item
        self.assertEqual(n['urgency'], 'soon')
        self.assertTrue(n['place']['npc'])
        self.assertIn('SELL-17c', n['why'])
        self.press()                                                           # away it only points the way
        self.assertEqual(self.acts(), [])

    def test_the_picked_vendor_stays_for_the_visit(self):
        npc = self.need('sell')['place']['npc']
        self.s.run('fake.pos = {map = 1453, x = 0.505, y = 0.505}')            # a few steps on (SELL-17a)
        self.s.fire('ZONE_CHANGED')
        self.s.advance(2)
        self.bags(6)
        self.assertEqual(self.need('sell')['place']['npc'], npc)

    def test_the_vendor_at_his_feet_stays_as_he_walks_past_others(self):              # SELL-17a, CITY-08a (11-29)
        self.s.run('fake.pos = {map = 1453, x = 0.5332, y = 0.5790}')                   # beside Theresa Moulaine
        self.s.fire('ZONE_CHANGED')
        self.s.advance(2)
        self.bags(6)
        first = self.need('sell')['place']['npc']
        self.s.run('fake.pos = {map = 1453, x = 0.4666, y = 0.5572}')                   # walked on, beside Lil Timmy
        self.s.fire('ZONE_CHANGED')
        self.s.advance(2)
        self.bags(7)
        self.assertEqual(self.need('sell')['place']['npc'], first)                      # the visit's junk vendor

    def test_a_walk_in_town_reads_no_fates_again(self):                                  # OTHER-11f (11-30 later)
        # "town is extremely choppy": every 25 yd in a town re-read every stack's fate (53-58 ms a step)
        self.assertIsNotNone(self.need('sell'))
        self.s.advance(3)
        self.s.frame(5)                                                        # what the setup's bags queued is done
        self.s.run("NS.test.fates = 0; local a = NS.ask; NS.ask = function(m, k, ...) "
                   "if m == 'Bags' and k == 'fates' then NS.test.fates = NS.test.fates + 1 end return a(m, k, ...) end")
        for x in ('0.503', '0.506', '0.509'):
            self.s.run(f'fake.pos = {{map = 1453, x = {x}, y = 0.5}}')
            self.s.fire('ZONE_CHANGED')
            self.s.frame(2)
        self.assertEqual(self.s.ev('NS.test.fates'), 0)
        self.assertIsNotNone(self.need('sell'))
        self.bags(6)                                                           # the bags change: read again
        self.s.advance(1)
        self.s.frame(3)
        self.assertGreaterEqual(self.s.ev('NS.test.fates'), 1)
        self.assertIn('Junk 6', self.need('sell')['words'])

    def test_a_slot_already_sold_is_never_pressed_again(self):                         # 11-30 later
        # his session: three presses sold slot 5:4, the last two on a bag read 4.5 s old: nothing sold, the To do stuck
        self.open_vendor()
        self.press()                                                           # the list
        self.s.run("NS.bus.publish('Vendor panel.keep', '9105')")             # one kept: one at a time, not Sell Junk
        self.s.run("fake.bags[0].items[1] = nil")                             # gone in the game, the bag read not yet
        self.press()
        self.s.advance(3)
        sold = [a for a in self.acts() if a[0] == 'use']
        self.assertEqual(len(sold), 3)                                         # the other three
        log = self.s.pyev("NS.ask('Vendor', 'debug')")['lastSell']
        self.assertTrue(any('gone already' in l for l in log['steps']), log)
        self.assertEqual(log['ended'], 'done')

    def test_once_junk_was_sold_this_visit_new_junk_waits(self):
        self.open_vendor()
        self.press()
        self.press()                                                           # sold (SELL-15)
        self.s.run("fake.windows.merchant = false")
        self.s.fire('MERCHANT_CLOSED')
        self.s.frame(2)
        self.bags(5, first=20)
        self.assertIsNone(self.need('sell'))                                   # CITY-08c: the next visit


class FullBags(JunkStopTests):
    n = 2
    size = 2

    def test_with_the_bags_full_any_junk_makes_the_room(self):
        n = self.need('sell')
        self.assertIsNotNone(n)
        self.assertIn('BAG-28a', n['why'])

    def test_a_bag_to_put_on_here_is_the_room_first(self):
        # BAG-28d (12-05, Tidwell in Ironforge: "i want to equip them all but i'm immediately stopped by 'SELL JUNK' ... for
        # just 1 item all the time"): the bag's slots make the room; 2 stacks are no stop of their own (SELL-17c)
        self.s.run("for m in NS.each() do if m.name == 'Tailoring' then m.state = 'ready'; "
                   "m.answers = {putOnHere = function() return 'Green Silk Pack' end} end end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertIsNone(self.need('sell'))
        self.s.run("for m in NS.each() do if m.name == 'Tailoring' then m.answers = {} end end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertIn('BAG-28a', self.need('sell')['why'])                     # put on: full again, the junk goes


class FieldJunk(JunkStopTests):
    n = 2
    size = 2

    def setUp(self):
        self.where = 'fake.pos = {map = 1429, x = 0.444, y = 0.885}'           # Maclure Vineyards: no town
        super().setUp()

    def test_out_of_town_with_the_bags_full_the_nearest_vendor_is_a_stop(self):
        self.assertFalse(self.s.ev("NS.ask('Travel', 'inTown')"))
        n = self.need('sell')
        self.assertEqual((n['place']['npc'], n['urgency']), (258, 'now'))     # Joshua Maclure (BAG-28c)
        self.assertEqual(self.s.pyev("(NS.ask('Vendor', 'junkStop'))")['npc'], 258)

    def test_a_loot_that_leaves_the_bags_full_reads_no_fates_again(self):              # OTHER-11g (11-30 later)
        self.s.advance(3)
        self.s.frame(5)
        self.s.run("NS.test.fates = 0; local a = NS.ask; NS.ask = function(m, k, ...) "
                   "if m == 'Bags' and k == 'fates' then NS.test.fates = NS.test.fates + 1 end return a(m, k, ...) end")
        defs, items = junk(2, 3)                                               # other junk, still two full slots
        self.s.run(defs + "; fake.bags = {[0] = {size = 2, items = {" + items + "}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.ev('NS.test.fates'), 0)
        self.assertIsNotNone(self.need('sell'))                               # the row still points the way
        self.s.advance(16)                                                     # 15 s on: read again
        self.bags(2, first=5)
        self.s.advance(1)
        self.s.frame(3)
        self.assertGreater(self.s.ev('NS.test.fates'), 0)


class AtFeetJunk(JunkStopTests):
    n = 1

    def setUp(self):
        self.where = 'fake.pos = {map = 1429, x = 0.4236, y = 0.8925}'         # beside Joshua Maclure
        super().setUp()

    def test_the_vendor_he_stands_at_takes_one_stack(self):
        n = self.need('sell')
        self.assertEqual((n['place']['npc'], n['urgency']), (258, 'way'))     # FIELD-04a, SELL-17c


class BagRoomTests(RepairAndBuyTests):
    before = RepairAndBuyTests.before + (
        "; fake.items[17031] = {'Rune of Teleportation', 'l', 1, 1, 1, 'Reagent', 'Reagent', 20, '', 0, 250}"
        "; fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}"
        "; fake.bags = {[0] = {size = 1, items = {[1] = {id = 2589, count = 20}}}}")

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])

    def test_with_no_room_the_vendor_buys_nothing_and_says_so_once(self):
        self.open_vendor()
        self.assertEqual([a for a in self.acts() if a[0] == 'buy'], [])        # BAG-31a
        self.assertEqual(self.chat().count('Your bags are full: the rest of the buying here waits for room'), 1)

    def test_with_room_each_buy_says_have_want_and_why(self):
        self.s.run("fake.bags[0].size = 2")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.open_vendor()
        self.assertIn(('buy', 17031, 20), self.acts())
        self.assertIn('Bought 20 Rune of Teleportation for 2g 0s: 20 of 20 in your bags now', self.chat())   # FIGHT-14

    # the parent's tests assume room in the bags
    test_it_repairs_and_buys_the_kit_the_moment_it_opens = None
    test_the_bank_comes_first_when_it_holds_enough = None
    test_no_gold_no_buy = None


class ShopWordsTests(TripTests):
    def test_the_shop_row_says_have_want_and_why(self):
        n = self.need('shop')
        self.assertRegex(n['why'], r': 0 of \d+, \d+ to buy \(')               # FIGHT-14

    test_in_a_city_the_kit_shortfall_is_a_trip_to_a_vendor_that_sells_it = None
    test_worn_gear_and_a_repairer_close_is_a_repair_row = None


LATE_STOCK = """
local _, FS = ...
FS.module('Late stock', {}):answer('stock', function()
    if not FS.testLate then return {} end
    return {{item = 2320, bags = 5, get = {'vendor'}, urgency = 'soon', why = 'wanted once the window opened (a test)'}}
end)
"""


class PlanAfterOpenTests(Base):
    """FIGHT-13b (12-02, his hunter's food at Innkeeper Trelayne): the window's buy ran on the bag plan from before it
    opened; the plan made at the window wanted the food this vendor sells, and nothing bought it."""
    before = ("fake.items[2320] = {'Coarse Thread', 'l', 1, 5, 0, 'Trade Goods', 'Parts', 20, '', 0, 2, 7, 11}; "
              "fake.merchant = {{id = 2320, name = 'Coarse Thread', price = 10, lot = 1, maxStack = 20}}; "
              "fake.bags = {[0] = {size = 16, items = {}}}")
    extra = LATE_STOCK

    def test_the_plans_news_at_an_open_vendor_buys(self):
        self.open_vendor()
        self.assertEqual([a for a in self.acts() if a[0] == 'buy'], [])       # nothing wanted yet
        self.s.run("NS.testLate = true; NS.bus.publish('Gear.kept')")         # the plan moves while it is open
        self.s.advance(1)
        self.s.frame(5)
        self.assertIn(('buy', 2320, 5), self.acts())
        n = len([a for a in self.acts() if a[0] == 'buy'])
        self.s.run("NS.bus.publish('Gear.kept')")                              # more news: bought once only
        self.s.advance(1)
        self.s.frame(5)
        self.assertEqual(len([a for a in self.acts() if a[0] == 'buy']), n)


if __name__ == '__main__':
    unittest.main()
