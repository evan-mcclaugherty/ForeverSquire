"""Supplies and the hunter's ammo (squire/spec/items.md): the right kinds for the class and level, bought at a vendor
that sells them, topped up to full in a city and at half out in the field."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']


class Base(SquireCase):
    before = ''
    where = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(self.where)
        self.s.run(self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def stock(self, module='Supplies'):
        return {e['kind'] if 'kind' in e else e['item']: e for e in self.s.pyev(f"NS.ask('{module}', 'stock')") or []}

    def open_vendor(self, goods):
        self.s.run('fake.merchant = ' + goods + "; fake.windows.merchant = true; fake.npc(1257, 'Keldric Boucher')")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(2)

    def buys(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or []) if a[0] == 'buy']


class RogueSupplies(Base):
    before = "fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22"

    def test_a_rogue_carries_food_of_its_tier_and_potions_but_no_drink(self):
        st = self.stock()
        self.assertEqual(set(st), {'food', 'potion'})
        self.assertEqual(st['food']['item'], 422)                # Dwarven Mild: the level-15 tier (the next is 25)
        self.assertEqual((st['food']['bags'], st['food']['bank']), (20, 20))
        self.assertEqual(st['potion']['item'], 1710)              # Greater Healing Potion (21)
        self.assertEqual(st['potion']['bags'], 5)

    def test_the_vendors_own_food_of_that_tier_is_bought(self):
        self.open_vendor("{{id = 3770, name = 'Mutton Chop', price = 100, lot = 1, maxStack = 20}}")
        self.assertIn(('buy', 3770, 20), self.buys())

    def test_his_food_stays_in_the_bags(self):
        self.s.run("fake.bags = {[0] = {size = 16, items = {[1] = {id = 422, count = 20}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Supplies', 'claims')")}
        self.assertIn('sell', claims[422]['never'])
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['422'], 'keep')


class FieldTopUp(Base):
    before = ("fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 422, count = 15}}}}")
    where = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}'

    def test_out_in_the_field_it_tops_up_only_at_half(self):
        self.open_vendor("{{id = 422, name = 'Dwarven Mild', price = 100, lot = 1, maxStack = 20}}")
        self.assertEqual(self.buys(), [])


class MageSupplies(Base):
    before = "fake.me.class = {'Mage', 'MAGE', 8}; fake.me.level = 22"

    def test_a_mage_buys_no_food_or_drink(self):
        self.assertEqual(set(self.stock()), {'potion'})


class GatheringTools(Base):                                                    # PROF-51a (12-03)
    # "i picked up mining but you nver had me buy a mining pick"
    before = ("fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.me.level = 7; "
              "fake.skillLines = {{'Mining', 3, 75}, {'Cooking', 1, 75}}")

    def tools(self):
        return [e for e in self.s.pyev("NS.ask('Supplies', 'stock')") or [] if e.get('kind') == 'tool']

    def test_a_miner_with_no_pick_gets_one_from_a_vendor(self):
        t = self.tools()
        self.assertEqual([(e['item'], e['bags']) for e in t], [(2901, 1)])
        self.assertEqual(t[0]['get'], ['bank', 'vendor'])
        self.open_vendor("{{id = 2901, name = 'Mining Pick', price = 82, lot = 1, maxStack = 1}}")
        self.assertIn(('buy', 2901, 1), self.buys())

    def test_a_pick_in_the_bags_is_enough(self):
        self.s.run("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2901, count = 1}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.open_vendor("{{id = 2901, name = 'Mining Pick', price = 82, lot = 1, maxStack = 1}}")
        self.assertNotIn(('buy', 2901, 1), self.buys())

    def test_a_worn_pick_counts(self):
        self.s.run("fake.items[2901] = {'Mining Pick', 'l', 1, 4, 1, 'Weapon', 'Axe', 1, 'INVTYPE_WEAPON', 0, 16, 2, 0}; "
                   "fake.equip = {[16] = {id = 2901}}")
        self.s.fire('PLAYER_EQUIPMENT_CHANGED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.tools(), [])


class HunterAmmo(Base):
    before = ("fake.me.class = {'Hunter', 'HUNTER', 3}; fake.me.level = 22; "
              "fake.items[2504] = {'Worn Shortbow', 'l', 1, 2, 1, 'Weapon', 'Bows', 1, 'INVTYPE_RANGED', 0, 7, 2, 2}; "
              "fake.equip = {[18] = {id = 2504}}")

    def test_the_best_arrows_for_his_level_fill_400(self):
        st = self.stock('Hunter')
        self.assertEqual((list(st)[0], list(st.values())[0]['bags']), (2515, 400))   # Sharp Arrow (10); Razor is 25
        self.open_vendor("{{id = 2515, name = 'Sharp Arrow', price = 10, lot = 200, maxStack = 1000}}")
        self.assertIn(('buy', 2515, 400), self.buys())

    def test_when_her_food_fills_her_pet_one_stack_is_both(self):
        self.s.run("fake.units.pet = {name = 'Wolfie', level = 22}; GetPetFoodTypes = function() return 'Meat' end; "
                   "UnitCreatureFamily = function() return 'Wolf' end")
        self.s.fire('UNIT_PET', 'player')
        self.s.advance(1)
        own = self.stock()['food']['item']                             # her food: of its tier, one the wolf eats
        pf = self.s.pyev("NS.ask('World', 'petFood')")
        kind, level = pf[own]
        self.assertEqual(kind, 1)                                      # meat
        self.assertGreaterEqual(level, 22 - 5)                         # fills a level-22 pet (FIGHT-32)
        self.assertEqual([e for e in self.stock('Hunter').values() if 'pet eats' in e['why']], [])   # one stack is both

    def test_a_quiver_sets_full(self):
        self.s.run("fake.bags = {[0] = {size = 16, items = {}}, [1] = {size = 8, family = 1, items = {}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.assertEqual(list(self.stock('Hunter').values())[0]['bags'], 1600)


class SoonPotion(Base):
    before = ("fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 31; "
              "fake.items[3928] = {'Superior Healing Potion', 'l', 1, 45, 35, 'Consumable', 'Potion', 5, '', 0, 250, 0, 1}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 3928, count = 3}}}}")

    def test_a_potion_for_a_few_levels_on_waits_in_the_bank(self):
        c = {x['item']: x for x in self.s.pyev("NS.ask('Supplies', 'claims')")}[3928]
        self.assertEqual((c['where'], c['count']), ('bank', 3))                # FIGHT-42: one stack at most
        self.assertIn('mail', c['never'])
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['3928'], 'bank')

    def test_one_further_off_is_left_to_trickle_down_or_be_sold(self):
        self.s.run('fake.me.level = 28')
        self.s.fire('PLAYER_LEVEL_UP', 28)
        self.s.advance(1)
        self.assertNotIn(3928, [x['item'] for x in self.s.pyev("NS.ask('Supplies', 'claims')")])


class NoVendorFood(Base):
    """FIGHT-08: with no vendor food known for his level, the best held counts."""
    before = ("fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; "
              "fake.itemSpells[422] = 'Food'; fake.itemSpells[117] = 'Food'; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 117, count = 20}, [2] = {id = 422, count = 4}}}}")

    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'TaxiData', 'ItemList'])     # no guide: no vendor food is known
        self.s.run(self.where)
        self.s.run(self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def test_the_best_held_food_is_his_kind(self):
        self.assertEqual(self.stock()['food']['item'], 422)                    # Dwarven Mild (15) over Tough Jerky


class HealerDrink(Base):
    """FIGHT-07n (12-16: "for healers that are spec'd for healing or a hybrid healing (like brightwell) keep 2 stacks of
    water in the bags for dungeons")."""
    before = ("fake.me.class = {'Priest', 'PRIEST', 5}; fake.me.level = 28; fake.itemSpells[1205] = 'Drink'; "
              "fake.itemSpells[1708] = 'Drink'; fake.bags = {[0] = {size = 16, items = {[1] = {id = 1708, count = 20}}}}")

    def pick(self, n):
        self.s.run(f"NS.setSetting('Training', 'talentBuild', {n})")
        self.s.advance(1)
        self.s.frame(2)

    def test_a_discipline_or_healing_priest_keeps_two_stacks_of_drink(self):
        self.assertEqual(self.stock()['drink']['bags'], 20)                          # unpicked, no talents: one stack
        for n in (3, 2):
            self.pick(n)
            d = self.stock()['drink']
            self.assertEqual((d['bags'], d['refill'], d['bank']), (40, 20, 20), n)    # bought again at 20, bank one stack
            self.assertIn('07n: a healer keeps 2 stacks for dungeons', d['why'])
        self.pick(1)                                                                   # Shadow: one stack, as before
        d = self.stock()['drink']
        self.assertEqual((d['bags'], d['refill']), (20, 10))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_at_a_vendor_a_healer_with_one_stack_buys_the_second(self):
        self.pick(3)
        item = self.stock()['drink']['item']
        self.open_vendor("{{id = %d, name = 'Sweet Nectar', price = 50, lot = 1, maxStack = 20}}" % item)
        self.s.advance(1)
        self.assertEqual(sum(a[2] for a in self.buys() if a[1] == item) if self.buys() else 0, 20, self.buys())
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class FoodForNow(Base):
    """FIGHT-07j, 11a (12-12, Grimsby at 15: his bread sold once Dwarven Mild became his food, none sold in Loch Modan:
    "he had bread and i think you had it vendored? now i have none.. why didn't he pick up more?")."""
    SPELLS = ("fake.itemSpells[4541] = 'Food'; fake.itemSpells[4540] = 'Food'; fake.itemSpells[422] = 'Food'; "
              "fake.itemSpells[1179] = 'Drink'; fake.itemSpells[1205] = 'Drink'; fake.itemSpells[159] = 'Drink'; ")
    before = "fake.me.class = {'Warlock', 'WARLOCK', 9}; fake.me.level = 15; " + SPELLS
    where = 'fake.pos = {map = 1432, x = 0.83, y = 0.63}'                       # Farstrider Lodge, out of a town

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')")}

    def test_the_bread_and_milk_he_holds_stay_until_his_kind_is_bought(self):
        self.bags('[1] = {id = 4541, count = 12}, [2] = {id = 1179, count = 18}')
        st = self.stock()
        self.assertEqual((st['food']['item'], st['drink']['item']), (422, 1205))     # Dwarven Mild, Melon Juice
        self.assertEqual(st['food for now']['item'], 4541)
        self.assertEqual(st['drink for now']['item'], 1179)
        self.assertEqual(st['food for now']['refill'], 10)                            # topped up at half, as his kind
        f = self.fates()
        self.assertEqual((f['4541']['fate'], f['1179']['fate']), ('keep', 'keep'))
        self.bags('[1] = {id = 4541, count = 12}, [2] = {id = 1179, count = 18}, [3] = {id = 422, count = 20}, '
                  '[4] = {id = 1205, count = 20}')
        st = self.stock()
        self.assertNotIn('food for now', st)
        self.assertNotIn('drink for now', st)
        f = self.fates()
        self.assertNotEqual(f['4541']['fate'], 'keep')                              # FIGHT-07: then it goes
        self.assertNotEqual(f['1179']['fate'], 'keep')

    def test_holding_none_the_vendors_best_is_bought(self):
        self.open_vendor("{{id = 4540, name = 'Tough Hunk of Bread', price = 6, lot = 1, maxStack = 20}, "
                         "{id = 4541, name = 'Freshly Baked Bread', price = 25, lot = 1, maxStack = 20}, "
                         "{id = 159, name = 'Refreshing Spring Water', price = 6, lot = 1, maxStack = 20}, "
                         "{id = 1179, name = 'Ice Cold Milk', price = 25, lot = 1, maxStack = 20}}")
        self.s.advance(1)
        self.s.frame(2)
        b = self.buys()
        self.assertIn(('buy', 4541, 20), b)                                          # FIGHT-11a: the best here
        self.assertIn(('buy', 1179, 20), b)
        self.assertNotIn(4540, [x[1] for x in b])

    def test_where_his_kind_is_sold_only_his_kind_is_bought(self):
        self.open_vendor("{{id = 4541, name = 'Freshly Baked Bread', price = 25, lot = 1, maxStack = 20}, "
                         "{id = 422, name = 'Dwarven Mild', price = 100, lot = 1, maxStack = 20}}")
        self.s.advance(1)
        self.s.frame(2)
        b = self.buys()
        self.assertIn(('buy', 422, 20), b)
        self.assertNotIn(4541, [x[1] for x in b])

    def test_where_his_kind_is_sold_the_food_for_now_is_not_topped_up_too(self):
        # FIGHT-07l (12-13, Grimsby at the Lakeshire inn: "why are you buying 2 different types of food?")
        self.bags('[1] = {id = 4541, count = 7}')
        self.assertEqual(self.stock()['food for now']['item'], 4541)
        self.open_vendor("{{id = 4541, name = 'Freshly Baked Bread', price = 25, lot = 1, maxStack = 20}, "
                         "{id = 422, name = 'Dwarven Mild', price = 100, lot = 1, maxStack = 20}}")
        self.s.advance(1)
        self.s.frame(2)
        b = self.buys()
        self.assertIn(('buy', 422, 20), b)
        self.assertNotIn(4541, [x[1] for x in b])
        self.assertEqual(self.fates()['4541']['fate'], 'keep')                     # held until his kind is in the bags


class WarriorDrink(Base):
    before = ("fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.me.level = 22; fake.itemSpells[159] = 'Drink'; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 159, count = 10}}}}")

    def test_drink_on_a_class_without_mana_is_sold(self):
        f = {x['item']: x for x in self.s.pyev("NS.ask('Bags', 'fates')")}['159']
        self.assertEqual(f['fate'], 'vendor')                                  # FIGHT-10: never waits in the bank
        self.assertIn('FIGHT-10', f['why'])
        self.assertIn('159', [j['item'] for j in self.s.pyev("NS.ask('Vendor', 'saleList')") or []])

    def test_his_supplies_trickle_down(self):
        st = self.stock()
        self.assertTrue(st['food']['trickle'])                                 # FIGHT-40, 41: the stamp decides
        self.assertIn('mail', st['food']['get'])


class BuffFoodAtTheCap(Base):
    before = ("fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.me.level = 60; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2680, count = 10}}}}")

    def test_at_60_a_stack_of_buff_food_is_kept(self):
        self.assertIn(2680, [x['item'] for x in self.s.pyev("NS.ask('Supplies', 'claims')")])   # FIGHT-05

    def test_below_60_it_is_the_experience_foods(self):
        self.s.run('fake.me.level = 30')
        self.s.fire('PLAYER_LEVEL_UP', 30)
        self.s.advance(1)
        self.assertNotIn(2680, [x['item'] for x in self.s.pyev("NS.ask('Supplies', 'claims')")])  # FIGHT-05a


class PotionForNow(Base):
    """FIGHT-04e (12-15, Sparkwright at 25 in Ironforge: his 5 Healing Potions waited in the bank while he held none of his
    best, Greater Healing Potion: "why did the healing potion stay in the bank and not in my bags?")."""
    POTIONS = ("fake.items[929] = {'Healing Potion', 'l', 1, 22, 12, 'Consumable', 'Potion', 5, '', 0, 75, 0, 1}; "
               "fake.items[858] = {'Lesser Healing Potion', 'l', 1, 13, 3, 'Consumable', 'Potion', 5, '', 0, 25, 0, 1}; "
               "fake.items[1710] = {'Greater Healing Potion', 'l', 1, 31, 21, 'Consumable', 'Potion', 5, '', 0, 125, 0, 1}; ")
    before = "fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; fake.installBankBags(); " + POTIONS

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def fates(self):
        return {f['item'] + ':' + str(f['count']): f for f in self.s.pyev("NS.ask('Bags', 'fates')")}

    def for_now(self):
        return {e['item']: e for e in self.s.pyev("NS.ask('Supplies', 'stock')") or [] if e['kind'] == 'potion for now'}

    def test_the_weaker_potions_ride_in_the_bags_until_five_of_the_best(self):
        self.bags('[1] = {id = 929, count = 3}, [2] = {id = 858, count = 4}')
        self.assertEqual(self.stock()['potion']['item'], 1710)
        fn = self.for_now()
        self.assertEqual((fn[929]['bags'], fn[858]['bags']), (3, 2))                  # the best of them first, up to 5
        self.assertEqual(fn[929]['get'], ['bank'])                                    # never bought or sent for
        self.assertIn('FIGHT-04e', fn[929]['why'])
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Supplies', 'claims')")}
        self.assertIn('sell', claims[929]['never'])
        self.assertIn('mail', claims[929]['never'])
        f = self.fates()
        self.assertEqual(f['929:3']['fate'], 'keep')
        self.assertEqual(f['858:4']['fate'], 'bank')                                  # two stay, the rest are banked
        self.assertEqual(f['858:4']['move'], 2)
        self.bags('[1] = {id = 929, count = 3}, [2] = {id = 858, count = 4}, [3] = {id = 1710, count = 5}')
        self.assertEqual(self.for_now(), {})
        self.assertNotEqual(self.fates()['929:3']['fate'], 'keep')                    # then FIGHT-04d's

    def test_the_banked_ones_come_out(self):
        self.s.run("fake.bank = {[-1] = {size = 28, items = {[1] = {id = 929, count = 5}}}}")
        self.s.run("fake.windows.bank = true; fake.npc(2455, 'Olivia Burnside')")
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.for_now()[929]['bags'], 5)
        why = [n['need']['why'] for n in self.s.pyev('NS.needs.list()') or []
               if n['owner'] == 'Bank' and n['key'] == 'bank']
        self.assertTrue(why and 'Take 5 Healing Potion' in why[0], why)


if __name__ == '__main__':
    unittest.main()
