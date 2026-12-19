"""Bags and Bank, the rest of the blueprint (squire/spec/items.md): the bag rules (BAG-14, 15, 17), bound gear nothing can
sell destroyed (BAG-29), the bank judged as the bags are (SELL-18, BANK-16, BANK-23) with its dead weight asked about
(BANK-23a), the bank growing (BANK-18, 18a, 19), a take alone making a town bank stop, the game's Clean Up kept calm
(BAG-18, 18a), and the To do key pressing the Quick row first (UI-61)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'PriceData', 'GearWeights']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
# {name, link, quality, ilvl, req, type, subtype, stack, equipLoc, texture, sellPrice, classId, subclassId}
ITEMS = ("fake.items[4496] = {'Small Brown Pouch', 'l', 1, 5, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 25, 1, 0}; "
         "fake.items[4500] = {'Travelers Backpack', 'l', 1, 45, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 1000, 1, 0}; "
         "fake.items[804] = {'Large Blue Sack', 'l', 1, 25, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 200, 1, 0}; "
         "fake.items[4865] = {'Ruined Pelt', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, 5, 15, 0}; "
         "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
         "fake.items[6948] = {'Hearthstone', 'l', 1, 1, 0, 'Miscellaneous', 'Junk', 1, '', 0, 0, 15, 0}; "
         "fake.items[5523] = {'Small Barnacled Clam', 'l', 1, 10, 0, 'Miscellaneous', 'Junk', 1, '', 0, 0, 15, 0}; "
         "fake.items[9001] = {'Bound Rag Hood', 'l', 1, 5, 1, 'Armor', 'Cloth', 1, 'INVTYPE_HEAD', 0, 0, 4, 1}; "
         "fake.items[9002] = {'Dull Keepsake', 'l', 1, 5, 0, 'Trade Goods', 'Parts', 20, '', 0, 0, 7, 11}; "
         "fake.items[159] = {'Refreshing Spring Water', 'l', 1, 5, 0, 'Consumable', 'Food & Drink', 20, '', 0, 1, 0, 5}; "
         "fake.itemTips[9001] = {'Classes: Rogue'}; "
         "fake.itemTips[4496] = {'6 Slot Bag'}; fake.itemTips[4500] = {'16 Slot Bag'}; fake.itemTips[804] = {'10 Slot Bag'}; "
         "fake.bagSizes[4496] = 6; fake.bagSizes[4500] = 16; fake.bagSizes[804] = 10; "
         "fake.slotTips[5523] = {'<Right Click to Open>'}")
# his four bag slots hold 16-slot bags: no bag slot of his takes anything here
WORN = "for b = 1, 4 do fake.bags[b] = {size = 16, items = {}}; fake.equip[30 + b] = {id = 4500} end"
# the bank's six bank bag slots: `n` of them hold 16-slot bags, the rest are empty
def bank_bags(n):
    return f"for b = 6, {5 + n} do fake.bank[b] = {{size = 16, items = {{}}}}; fake.equip[30 + b] = {{id = 4500}} end"
# every bank bag full of cloth (an empty bank bag is free bank room)
FILL = "for b = 6, 11 do if fake.bank[b] then for i = 1, fake.bank[b].size do fake.bank[b].items[i] = {id = 2589, count = 20} end end end"


class Base(SquireCase):
    bag0 = "[1] = {id = 6948, count = 1}"
    bank0 = ''
    bank_full = 0
    extra = ''
    ui = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=self.ui)
        self.s.run('fake.installBankBags()')
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run(ITEMS)
        self.s.run("fake.bags = {[0] = {size = 16, items = {" + self.bag0 + "}}}; " + WORN)
        self.s.run("fake.bank = {[-1] = {size = 28, items = {" + self.bank0 + "}}}; " + bank_bags(self.bank_full))
        self.s.run("NS.PriceData = {fields = {'ref', 'low7'}, markets = {['" + MARKET + "'] = {['2589'] = {120, 95}}}}")
        self.s.run(self.extra)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']

    def open_bank(self):
        self.s.run("fake.windows.bank = true; fake.npc(2455, 'Olivia Burnside')")
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.frame(2)

    def close_bank(self):
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.frame(2)

    def bags_changed(self):
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def acts(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or [])]


class ItemLoadTests(Base):                                                         # OTHER-11h (12-01)
    # his Stormwind visit: 603 items loaded for the house's gear in 10 s, each one worked every stack's fate out again
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 4496, count = 1}"

    def same_fates_after(self, item):
        self.s.run("FATES1 = NS.ask('Bags', 'fates')")
        self.s.run(f"NS.bus.publish('Item data.loaded', {item})")
        return self.s.ev("NS.ask('Bags', 'fates') == FATES1")

    def test_an_item_he_does_not_hold_changes_no_fate(self):
        self.assertTrue(self.same_fates_after(2589))

    def test_an_item_he_holds_is_weighed_again(self):
        self.assertFalse(self.same_fates_after(4496))


class SoulboundBagTests(Base):
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 4496, count = 1, bound = true}"

    def test_a_bag_smaller_than_every_worn_bag_goes_before_the_bank_is_read(self):   # BAG-15b (11-30 later)
        # "its a 6 slot bag, its worthless, and we make bags for cheap like 10 or 12 slot bags. so get rid of it"
        f = self.fates()['4496']
        self.assertEqual((f['fate'], f['rule']), ('vendor', 'BAG-15'))

    def test_a_bag_as_big_as_his_waits_while_the_bank_bag_slots_are_not_known(self):
        self.s.run("fake.bags[0].items[3] = {id = 4500, count = 1, bound = true}")
        self.bags_changed()
        self.assertEqual(self.fates()['4500']['fate'], 'wait')                # Q-BANK-08: never read is not empty

    def test_it_is_kept_while_a_bank_bag_slot_is_smaller(self):
        self.open_bank()                                                     # six bank bag slots, all empty
        f = self.fates()['4496']
        self.assertEqual((f['fate'], f['rule']), ('bank', 'BAG-17'))          # BAG-15: kept for the bank bag slot

    def test_it_is_vendored_once_every_slot_is_as_big(self):
        self.s.run(bank_bags(6))
        self.open_bank()
        f = self.fates()['4496']
        self.assertEqual((f['fate'], f['rule']), ('vendor', 'BAG-15'))
        self.assertIn('4496', [str(x['item']) for x in self.s.pyev("NS.ask('Vendor', 'saleList')")])


class UnboundBagTests(Base):
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 4496, count = 1}"

    def test_an_unbound_bag_nothing_takes_sells_as_anything_else(self):
        self.s.run(bank_bags(6))
        self.open_bank()
        self.assertTrue(self.s.ev("NS.ask('Bags', 'givenUp', '4496')"))
        f = self.fates()['4496']
        self.assertEqual(f['fate'], 'vendor')                                # SELL-06: the house has no price for it
        self.assertTrue(f.get('free'))


class TrashTests(Base):
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 9001, count = 1, bound = true}"

    def test_bound_gear_no_vendor_buys_is_destroyed_one_a_press(self):
        f = self.fates()['9001']
        self.assertEqual((f['fate'], f['rule']), ('destroy', 'BAG-29'))
        n = self.need('Bags', 'destroy')
        self.assertEqual(n['words'], 'Destroy Bound Rag Hood')
        self.assertTrue(n['quick'])
        self.s.run("NS.bus.publish('Director.pressed', 'Bags', 'destroy')")
        self.assertIn(('destroy', 9001), self.acts())

    def test_opening_comes_first(self):
        self.s.run('fake.bags[0].items[3] = {id = 5523, count = 1}')
        self.bags_changed()
        self.assertIsNotNone(self.need('Bags', 'open'))
        self.assertIsNone(self.need('Bags', 'destroy'))                       # BAG-09
        self.s.run("NS.bus.publish('Director.pressed', 'Bags', 'destroy')")
        self.assertNotIn(('destroy', 9001), self.acts())


class BankJudgedTests(Base):
    bank0 = "[1] = {id = 4865, count = 3}, [2] = {id = 2589, count = 20}"

    def test_junk_in_the_bank_comes_out_for_the_vendor(self):
        self.open_bank()
        n = self.need('Bank', 'bank')
        self.assertIn('Take 3 Ruined Pelt: Junk: out of the bank for the next vendor (SELL-18)', n['why'])
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bank')")
        self.s.advance(2)
        held = [e['id'] for e in (self.s.pyev('fake.bags[0].items') or {}).values()] \
            if isinstance(self.s.pyev('fake.bags[0].items'), dict) else [e['id'] for e in self.s.pyev('fake.bags[0].items')]
        self.assertIn(4865, held)
        self.assertNotIn(2589, held)                                         # the cloth waits for the house (BANK-07)

    def test_what_comes_out_to_be_sold_is_never_a_trip(self):
        self.open_bank()
        self.close_bank()
        self.assertIsNone(self.need('Bank', 'bank'))                          # SELL-18: while at the bank only


class TownTakeTests(Base):
    bank0 = "[1] = {id = 2589, count = 20}"
    extra = ("NS.test = {}; local _, FS = 'x', NS; local A = FS.module('Pantry', {}); "
             "A:answer('stock', function() return {{item = 2589, bags = 5, get = {'bank'}, why = 'For a craft'}} end)")

    def test_a_take_alone_makes_a_town_bank_stop(self):
        self.open_bank()
        self.close_bank()
        n = self.need('Bank', 'bank')
        self.assertEqual(n['words'], 'Bank: take 1 thing')
        self.assertEqual(n['urgency'], 'soon')
        self.assertTrue(n['place']['npc'])


SHARD = "fake.items[6265] = {'Soul Shard', 'l', 1, 10, 0, 'Miscellaneous', 'Reagent', 1, '', 0, 0, 15, 0}; "


class SoulShardTests(Base):
    # FIGHT-36 (12-12, "soul shards on a lock stay in bags"): Grimsby's 14 shards, one of them gone to the bank
    bag0 = ("[1] = {id = 6948, count = 1}, [2] = {id = 6265, count = 1, bound = true}, "
            "[3] = {id = 6265, count = 1, bound = true}, [4] = {id = 6265, count = 1, bound = true}")
    bank0 = "[1] = {id = 6265, count = 1, bound = true}"
    extra = SHARD + "fake.me.class = {'Warlock', 'WARLOCK', 9}"

    def test_every_shard_stays_in_the_bags(self):
        shards = [f for f in self.s.pyev("NS.ask('Bags', 'fates')") or [] if str(f['item']) == '6265']
        self.assertEqual(len(shards), 3)
        self.assertEqual({f['fate'] for f in shards}, {'keep'})

    def test_the_banked_shard_comes_back_out(self):
        self.open_bank()
        n = self.need('Bank', 'bank')
        self.assertIn('Take 1 Soul Shard', n['why'])
        self.assertNotIn('Put', n['why'])


class HealthstoneTests(Base):
    # FIGHT-36b (12-12, 'i think you put my healthstone in the bank, created healthstones and anything created by the warlock himself needs to stay in his bags.'):
    # Grimsby's Minor Healthstone went to the bank as "not field kit" (BANK-05)
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 5512, count = 1}"
    bank0 = "[1] = {id = 5512, count = 1}"
    extra = ("fake.items[5512] = {'Minor Healthstone', 'l', 1, 10, 1, 'Consumable', 'Consumable', 1, '', 0, 0, 0, 0}; "
             "fake.me.class = {'Warlock', 'WARLOCK', 9}")

    def test_his_healthstone_stays_in_the_bags(self):
        stones = [f for f in self.s.pyev("NS.ask('Bags', 'fates')") or [] if str(f['item']) == '5512']
        self.assertEqual(len(stones), 1)
        self.assertEqual(stones[0]['fate'], 'keep')

    def test_the_banked_healthstone_comes_back_out(self):
        self.open_bank()
        n = self.need('Bank', 'bank')
        self.assertIn('Take 1 Minor Healthstone', n['why'])
        self.assertNotIn('Put', n['why'])


GRIMOIRE = ("fake.items[16357] = {'Grimoire of Consume Shadows (Rank 1)', 'l', 1, 18, 18, 'Recipe', 'Book', 1, '', 0, "
            "375, 9, 0}; fake.itemTips[16357] = {'Binds when picked up', 'Unique', "
            "'Use: Teaches Voidwalker Consume Shadows (Rank 1).', 'Classes: Warlock', 'Requires Level 18'}; "
            "fake.items[3108] = {'Tome of Arcane Missiles', 'l', 1, 8, 8, 'Recipe', 'Book', 1, '', 0, 100, 9, 0}; "
            "fake.itemTips[3108] = {'Classes: Mage', 'Requires Level 8'}; ")


class ClassOnlyTests(Base):
    # FIGHT-36c (12-12, 'why are you constantly putting my warlock stuff in the banks?? stop!'): his Grimoire of Consume Shadows
    # (Requires Level 18) banked at 17 as "not field kit" (BANK-05)
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 16357, count = 1, bound = true}, [3] = {id = 3108, count = 1}"
    bank0 = "[1] = {id = 16357, count = 1, bound = true}"
    extra = GRIMOIRE + "fake.me.class = {'Warlock', 'WARLOCK', 9}; fake.me.level = 17"

    def test_his_grimoire_stays_in_the_bags(self):
        fates = {str(f['item']): f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}
        self.assertEqual(fates['16357']['fate'], 'keep')
        self.assertIn('FIGHT-36c', fates['16357']['why'])
        self.assertNotIn('FIGHT-36c', fates['3108']['why'])                       # a mage's book is not his

    def test_the_banked_grimoire_comes_back_out(self):
        self.open_bank()
        n = self.need('Bank', 'bank')
        self.assertIn('Take 1 Grimoire of Consume Shadows (Rank 1)', n['why'])
        self.assertNotIn('Put 1 Grimoire', n['why'])


class OpenableInTheBankTests(Base):
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 5523, count = 1}"

    def test_an_openable_in_the_bank_comes_out(self):
        self.s.run('fake.bags[0].items[2] = nil; fake.bank[-1].items[5] = {id = 5523, count = 1}')
        self.bags_changed()
        self.open_bank()
        self.assertIn('Take 1 Small Barnacled Clam', self.need('Bank', 'bank')['why'])     # BANK-16


class BankBagTests(Base):
    # the bank is filling up: 4 free of 28 (BANK-19), its six bank bag slots empty; a 10-slot sack nothing else takes
    # rides in his bags
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 804, count = 1}"
    bank0 = ', '.join(f'[{i}] = {{id = 2589, count = 20}}' for i in range(1, 25))

    def test_a_spare_bag_goes_in_the_empty_bank_bag_slot(self):
        self.open_bank()
        n = self.need('Bank', 'bankBag')
        self.assertEqual(n['words'], 'Bank bag slot: Large Blue Sack')
        self.assertIn('The bank is filling up (4 free, BANK-19)', n['why'])
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bankBag')")
        self.s.advance(1)
        self.assertIn(('putBankBag', 804, 6), self.acts())
        self.assertEqual(self.s.ev('fake.bank[6].size'), 10)
        self.assertIsNone(self.s.ev('fake.bags[0].items[2]'))

    def test_never_while_the_bank_has_room_and_no_character_carries_the_biggest_bag(self):
        self.s.run('for i = 1, 24 do fake.bank[-1].items[i] = nil end')
        self.open_bank()
        self.assertIsNone(self.need('Bank', 'bankBag'))                      # BANK-20: no tailor makes one
        self.assertEqual(self.fates()['804']['fate'], 'bank')                # it waits in the bank


class BankBagSwapTests(Base):
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 804, count = 1}"
    bank0 = ', '.join(f'[{i}] = {{id = 2589, count = 20}}' for i in range(1, 28))        # 1 free of 28
    bank_full = 6
    # the first bank bag slot holds a 6-slot pouch with a stack in it; the other five are full 16-slot bags
    extra = FILL + "; fake.bank[6] = {size = 6, items = {[1] = {id = 4865, count = 2}}}; fake.equip[36] = {id = 4496}"

    def test_a_bigger_bag_is_swapped_over_a_smaller_bank_bag_in_one_press(self):
        self.open_bank()
        n = self.need('Bank', 'bankBag')
        self.assertIn('Over your 6-slot bank bag: 4 more bank slots (BANK-18a)', n['why'])
        self.s.run("NS.bus.publish('Director.pressed', 'Bank', 'bankBag')")
        self.s.advance(2)
        acts = self.acts()
        self.assertIn(('lay', 4865, 2, -1, 28), acts)                       # what it held: to a free bank slot
        self.assertIn(('bankBagOff', 4496, 0, 3), acts)                     # the empty old bag: the bank is full, the bags
        self.assertIn(('putBankBag', 804, 6), acts)                         # the new bag in its place
        self.assertEqual(self.s.ev('fake.bank[6].size'), 10)


BIG_BAGS = ("; fake.items[14155] = {'Mooncloth Bag', 'l', 2, 50, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 5000, 1, 0}; "
            "fake.itemTips[14155] = {'18 Slot Bag'}; NS.PriceData.markets['" + MARKET + "']['14155'] = {7000, 7000}; "
            "fake.items[10050] = {'Mageweave Bag', 'l', 1, 35, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 1250, 1, 0}; "
            "fake.itemTips[10050] = {'12 Slot Bag'}; NS.PriceData.markets['" + MARKET + "']['10050'] = {6500, 6500}")


class GrowthTests(Base):
    bank0 = ', '.join(f'[{i}] = {{id = 2589, count = 20}}' for i in range(1, 25))
    bank_full = 6
    # the first bank bag slot holds a full 6-slot pouch; the other five are full 16-slot bags
    extra = (FILL + "; fake.bank[6] = {size = 6, items = {}}; for i = 1, 6 do fake.bank[6].items[i] = {id = 2589, count = 20} end; "
             "fake.equip[36] = {id = 4496}" + BIG_BAGS)

    def test_a_full_bank_with_no_spare_bag_grows_the_cheapest_way_per_slot(self):
        self.open_bank()
        grow = self.s.pyev("(NS.ask('Bank', 'growth'))")
        # BAG-12b (12-08): a bag counts for at most 12 slots: the 18-slot Mooncloth (7000 for 12 more) is never weighed,
        # the 12-slot Mageweave goes over the 6-slot pouch
        self.assertEqual((grow['kind'], grow['item'], grow['gain']), ('bag', '10050', 6))
        self.assertIn('The bank is filling up (4 free)', grow['why'])
        self.assertEqual(grow['how'], 'house')
        # BANK-18b: his own bag slots hold 16s, so they take nothing: the bank buys it
        self.assertEqual([b['item'] for b in self.s.pyev("NS.ask('Bank', 'houseBuys')")], ['10050'])
        self.assertEqual(self.s.pyev("NS.ask('Bank', 'spend')"), [])            # a house buy is Buying's ask, not ours


class GrowthPastTwelveTests(Base):
    # BAG-12b (12-08: "i don't think our characters need more than 12 slot bags for bags and bank"): every bank bag slot
    # holds a 16: a bigger bag sold at the house is no growth
    bank0 = ', '.join(f'[{i}] = {{id = 2589, count = 20}}' for i in range(1, 25))
    bank_full = 6
    extra = FILL + BIG_BAGS

    def test_no_bank_bag_past_12_slots(self):
        self.open_bank()
        self.assertIsNone(self.s.pyev("(NS.ask('Bank', 'growth'))"))
        self.assertEqual(self.s.pyev("NS.ask('Bank', 'houseBuys')"), [])


class DeadWeightTests(Base):
    ui = True
    bank0 = "[1] = {id = 9002, count = 5, bound = true}, [2] = {id = 9002, count = 3, bound = true}"
    bag0 = "[1] = {id = 6948, count = 1}"

    def popup(self):
        return 'ForeverSquireDeadWeight'

    def test_dead_weight_is_asked_about_once_each_bank_opening(self):
        self.open_bank()
        self.assertTrue(self.s.ev('ForeverSquireDeadWeight:IsShown()'))
        line = self.s.ev('ForeverSquireDeadWeight.children[1].regions[1].text')
        self.assertEqual(line, 'Dull Keepsake x8 (bank)')
        self.s.run('fake.click(ForeverSquireDeadWeight.children[1].children[3])')       # Destroy: one stack
        self.assertEqual(self.acts()[-1], ('destroy', 9002))
        self.assertIn('click Destroy for the next stack', self.s.ev('ForeverSquireDeadWeight.children[1].regions[1].text'))
        self.close_bank()
        self.assertFalse(self.s.ev('ForeverSquireDeadWeight:IsShown()'))

    def test_leave_it_is_never_asked_again_and_greys_in_place(self):
        self.open_bank()
        self.s.run('fake.click(ForeverSquireDeadWeight.children[1].children[2])')       # Leave it
        text = self.s.ev('ForeverSquireDeadWeight.children[1].regions[1].text')
        self.assertIn('left alone: never asked again', text)                  # greyed in place, not gone
        self.assertEqual(self.s.ev('ForeverSquireDeadWeight.children[1].children[2].text.text'), 'Undo')
        self.close_bank()
        self.assertEqual(self.s.pyev("NS.ask('Bags', 'dead')"), [])
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.assertFalse(self.s.ev('ForeverSquireDeadWeight:IsShown()'))      # nothing left to ask


class ConjuredTests(Base):
    # FIGHT-07o (12-17, Brightwell, a priest, at the Stormwind bank: a mage's Conjured Purified and Spring Water offered for
    # Destroy as dead weight: "conjured water should never be destroyed or put in a bank, same with conjured food")
    ui = True
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 2136, count = 9}, [3] = {id = 3772, count = 20}"
    bank0 = "[1] = {id = 1113, count = 4}"
    extra = ("fake.me.class = {'Priest', 'PRIEST', 5}; "
             "fake.items[2136] = {'Conjured Purified Water', 'l', 1, 25, 15, 'Consumable', 'Food & Drink', 20, '', 0, 0, 0, 5}; "
             "fake.items[3772] = {'Conjured Spring Water', 'l', 1, 35, 25, 'Consumable', 'Food & Drink', 20, '', 0, 0, 0, 5}; "
             "fake.items[1113] = {'Conjured Bread', 'l', 1, 15, 5, 'Consumable', 'Food & Drink', 20, '', 0, 0, 0, 5}")

    def test_conjured_food_and_water_stay_in_the_bags_never_dead_weight(self):
        fates = self.fates()
        self.assertEqual(fates['2136']['fate'], 'keep')
        self.assertEqual(fates['3772']['fate'], 'keep')
        self.assertIn('FIGHT-07o', fates['3772']['why'])
        wants = self.s.pyev("NS.ask('Bags', 'wants')")
        self.assertIn('destroy', wants['2136']['never'])
        self.assertIn('bank', wants['2136']['never'])
        self.open_bank()
        self.assertEqual(self.s.pyev("NS.ask('Bags', 'dead')"), [])
        self.assertFalse(self.s.ev('ForeverSquireDeadWeight:IsShown()'))
        takes = {t['item']: t for t in self.s.pyev("NS.ask('Bank', 'takes')") or []}
        self.assertEqual(takes[1113]['count'], 4)                             # the bank's conjured bread comes out


class CleanUpTests(Base):
    def test_a_counter_closing_sorts_only_when_the_contents_changed(self):
        self.s.run("fake.windows.merchant = true")
        self.s.fire('MERCHANT_SHOW')
        self.s.run("fake.windows.merchant = false")
        self.s.fire('MERCHANT_CLOSED')
        self.s.advance(1)
        self.assertEqual(self.s.ev('fake.sorts'), 0)                         # nothing changed since login
        self.s.run('fake.bags[0].items[2] = {id = 2589, count = 4}')
        self.bags_changed()
        self.s.fire('MERCHANT_SHOW')
        self.s.fire('MERCHANT_CLOSED')
        self.s.advance(1)
        self.assertEqual(self.s.ev('fake.sorts'), 1)

    def test_opening_the_bags_ten_times_with_nothing_changed_sorts_nothing(self):
        for _ in range(10):
            self.s.run('fake.openBags()')
            self.s.advance(0.5)
        self.assertEqual(self.s.ev('fake.sorts'), 0)                         # Q-BAG-12

    def test_part_stacks_that_fit_fewer_slots_sort_once(self):
        self.s.run('for i = 2, 9 do fake.bags[0].items[i] = {id = 159, count = 2} end')
        self.bags_changed()
        self.s.advance(2)
        self.assertEqual(self.s.ev('fake.sorts'), 1)                         # BAG-18a: 8 stacks of 2 water
        self.bags_changed()
        self.s.advance(2)
        self.assertEqual(self.s.ev('fake.sorts'), 1)                         # once for the same contents

    def test_never_in_a_fight(self):
        self.s.run('fake.bags[0].items[2] = {id = 2589, count = 4}')
        self.bags_changed()
        self.s.run('fake.enterCombat()')
        self.s.fire('MERCHANT_SHOW')
        self.s.fire('MERCHANT_CLOSED')
        self.s.advance(8)
        self.assertEqual(self.s.ev('fake.sorts'), 0)


class QuickKeyTests(Base):
    extra = ("local _, FS = 'x', NS; local A = FS.module('Satchel', {}); NS.test = {a = A}; "
             "A:listen('Director.pressed', function(o, k) NS.test.pressed = o .. ':' .. k end)")

    def setUp(self):
        super().setUp()
        self.s.run("NS.test.a:need('room', {words = 'Make room', urgency = 'now', act = {type = 'item', item = '0 5'}})")
        self.s.run("NS.test.a:need('open', {words = 'Open the clam', urgency = 'now', quick = true, "
                   "act = {type = 'item', item = '1 3'}})")
        self.s.frame(2)

    def test_his_key_on_to_do_presses_the_quick_row_first(self):
        self.s.run("fake.press('ForeverSquireTodoButton')")
        runs = self.s.pyev('fake.secureRuns')
        self.assertEqual([r['item'] for r in runs], ['1 3'])                 # one press, the quick row's
        self.assertEqual(self.s.ev('NS.test.pressed'), 'Satchel:open')
        self.assertEqual(self.s.ev('ForeverSquireTodoButton:GetAttribute("item")'), '0 5')   # its own aim back
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:room')

    def test_his_key_shows_the_press_on_the_button_that_acted(self):              # UI-62a (11-30)
        # "its making the top todo button sort of flash ... why doesn't it highlight the button i'm actually pushing"
        self.s.run("NS.test.flashes = {}; NS.bus.subscribe = NS.bus.subscribe; "
                   "local old = NS.bus.publish; NS.bus.publish = function(e, ...) "
                   "if e == 'Game.flash' then table.insert(NS.test.flashes, (...)) end return old(e, ...) end")
        self.s.run("fake.press('ForeverSquireTodoButton')")
        self.assertEqual(self.s.pyev('NS.test.flashes'), ['Quick'])

    def test_a_mouse_click_on_to_do_does_its_own(self):
        self.s.run('ForeverSquireTodoButton.mouseOver = true; fake.mouseHeld = true')
        self.s.run("fake.press('ForeverSquireTodoButton')")
        self.assertEqual([r['item'] for r in self.s.pyev('fake.secureRuns')], ['0 5'])
        self.assertEqual(self.s.ev('NS.test.pressed'), 'Satchel:room')

    def test_his_key_with_the_pointer_resting_on_to_do_is_still_his_key(self):    # UI-61a (11-30)
        # "1st todo button is taking priority over the bottom todo when i hit the keybind. won't put on the wolfhide belt"
        self.s.run('ForeverSquireTodoButton.mouseOver = true')                      # the pointer there, no button held
        self.s.run("fake.press('ForeverSquireTodoButton')")
        self.assertEqual([r['item'] for r in self.s.pyev('fake.secureRuns')], ['1 3'])
        self.assertEqual(self.s.ev('NS.test.pressed'), 'Satchel:open')
        self.s.run("fake.secureRuns = {}; fake.mouselook = true; fake.mouseHeld = true")   # hidden while he steers
        self.s.run("fake.press('ForeverSquireTodoButton')")
        self.assertEqual([r['item'] for r in self.s.pyev('fake.secureRuns')], ['1 3'])

    def bind(self):
        self.s.run("fake.bindings['CLICK ForeverSquireTodoButton:LeftButton'] = {'F'}")
        self.s.fire('UPDATE_BINDINGS')
        self.s.frame(2)

    def test_his_key_presses_only_the_quick_button(self):                        # UI-61b (11-30 later)
        # "when the small todo button the 2nd one has an item then the keybind should ONLY press that button. when i
        # press it now both buttons act like they are pressed"
        self.bind()
        self.s.run("NS.test.flashes = {}; local old = NS.bus.publish; NS.bus.publish = function(e, ...) "
                   "if e == 'Game.flash' then table.insert(NS.test.flashes, (...)) end return old(e, ...) end; "
                   "NS.test.todo = 0; local pc = ForeverSquireTodoButton.scripts.PreClick; "
                   "ForeverSquireTodoButton.scripts.PreClick = function(...) NS.test.todo = NS.test.todo + 1; return pc(...) end")
        self.s.run("fake.key('F')")
        self.assertEqual([r['item'] for r in self.s.pyev('fake.secureRuns')], ['1 3'])   # the quick row's, once
        self.assertEqual(self.s.ev('NS.test.pressed'), 'Satchel:open')
        self.assertEqual(self.s.pyev('NS.test.flashes'), ['Quick'])
        self.assertEqual(self.s.ev('NS.test.todo'), 0)                              # the To do button never pressed
        self.assertEqual(self.s.ev('ForeverSquireTodoButton:GetAttribute("item")'), '0 5')

    def test_with_no_quick_row_his_key_does_the_to_do(self):                         # UI-61b
        self.bind()
        self.s.run("NS.test.a:drop('open')")
        self.s.frame(3)
        self.s.run("fake.key('F')")
        self.assertEqual([r['item'] for r in self.s.pyev('fake.secureRuns')], ['0 5'])
        self.assertEqual(self.s.ev('NS.test.pressed'), 'Satchel:room')

    def test_in_a_fight_his_key_does_the_to_do(self):                                # UI-61, 61b
        self.bind()
        self.s.run('fake.enterCombat()')
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.run("fake.key('F')")
        self.assertEqual({r['item'] for r in self.s.pyev('fake.secureRuns')}, {'0 5'})     # the To do's own
        self.s.run('fake.leaveCombat()')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(2)
        self.s.run("fake.secureRuns = {}; fake.key('F')")
        self.assertEqual([r['item'] for r in self.s.pyev('fake.secureRuns')], ['1 3'])     # after it, the Quick's


class UnwantedTests(Base):
    """BAG-29a (11-29: "gather 20 to combine but i'm not doing that anymore so we can destroy them")."""
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 279276, count = 3}"
    bank0 = "[1] = {id = 279276, count = 2}"
    extra = "fake.items[279276] = {'Mathystral Amulet Fragment', 'l', 1, 25, 0, 'Miscellaneous', 'Junk', 20, 'INVTYPE_NON_EQUIP_IGNORE', 0, 0, 15, 0}"

    def test_the_fragments_are_destroyed_and_taken_out_of_the_bank_for_it(self):
        f = self.fates()['279276']
        self.assertEqual(f['fate'], 'destroy')
        self.assertIn('BAG-29a', f['why'])
        self.open_bank()                                                              # the bank read once open
        takes = self.s.pyev("NS.ask('Bags', 'bankTakes')") or []
        self.assertTrue(any(t['item'] == '279276' and t['sale'] == 'destroy' for t in takes), takes)
        self.s.frame(3)
        self.assertEqual(self.need('Bags', 'destroy')['words'], 'Destroy Mathystral Amulet Fragment')


class TorchTests(Base):
    """BANK-04b (11-30 later, Lenna: "she wants her torch to be lefti in her bags, the nights watch torch")."""
    bag0 = "[1] = {id = 6948, count = 1}, [2] = {id = 280612, count = 1}"
    extra = "fake.items[280612] = {\"Night Watchman's Torch\", 'l', 1, 1, 0, 'Miscellaneous', 'Other', 1, '', 0, 0, 15, 4}"

    def test_the_night_watchmans_torch_stays_in_the_bags(self):
        f = self.fates()['280612']
        self.assertEqual(f['fate'], 'keep')
        self.assertIn('BANK-04b', f['why'])


class ReadScrollTests(Base):
    # FIGHT-36d (12-15, Sparkwright at 25: "why are we holding onto all the scrolls"): what Comprehend Scroll left him, marked
    # "Classes: Mage", rode in his bags by FIGHT-36c; BAG-37c keeps only Scroll of Liminal Passage
    bag0 = ("[1] = {id = 6948, count = 1}, [2] = {id = 217495, count = 5}, [3] = {id = 277999, count = 3}, "
            "[4] = {id = 16357, count = 1, bound = true}")
    extra = (GRIMOIRE + "fake.items[217495] = {'Scroll of Cryoblast', 'l', 1, 25, 16, 'Consumable', 'Scroll', 5, '', 0, 200, 0, 4}; "
             "fake.itemTips[217495] = {'Classes: Mage'}; "
             "fake.items[277999] = {'Scroll of Liminal Passage', 'l', 1, 25, 16, 'Consumable', 'Scroll', 20, '', 0, 50, 0, 4}; "
             "fake.itemTips[277999] = {'Classes: Mage'}; "
             "fake.itemTips[16357] = {'Classes: Mage'}; "
             "fake.me.class = {'Mage', 'MAGE', 8}; fake.me.level = 25")

    def test_a_read_scroll_is_no_class_item(self):
        fates = {str(f['item']): f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}
        self.assertEqual(fates['217495']['fate'], 'vendor')
        self.assertNotIn('FIGHT-36', fates['217495']['why'])
        self.assertEqual(fates['277999']['fate'], 'keep')                            # BAG-37c
        self.assertIn('BAG-37c', fates['277999']['why'])
        self.assertIn('FIGHT-36c', fates['16357']['why'])                            # a class book still rides


if __name__ == '__main__':
    unittest.main()
