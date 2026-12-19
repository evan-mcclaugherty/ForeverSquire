"""The hunter's ammo (squire/spec/characters.md): better ammo put in the ammo slot (FIGHT-20), weaker ammo to a vendor
whatever the house pays, or destroyed when no vendor buys it (FIGHT-21, 21a), the best kind held kept (FIGHT-19), and
"Ammo: 1 stack left" out in the world (FIGHT-18a, FIELD-02); the pet's food bought where it is cheapest (FIGHT-33)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
ARROWS = ("fake.items[2504] = {'Worn Shortbow', 'l', 1, 2, 1, 'Weapon', 'Bows', 1, 'INVTYPE_RANGED', 0, 7, 2, 2}; "
          "fake.items[2512] = {'Rough Arrow', 'l', 1, 5, 1, 'Projectile', 'Arrow', 200, 'INVTYPE_AMMO', 0, 0, 6, 2}; "
          "fake.items[2515] = {'Sharp Arrow', 'l', 1, 15, 10, 'Projectile', 'Arrow', 200, 'INVTYPE_AMMO', 0, 1, 6, 2}; "
          "fake.items[3030] = {'Razor Arrow', 'l', 1, 30, 25, 'Projectile', 'Arrow', 200, 'INVTYPE_AMMO', 0, 1, 6, 2}; "
          "fake.items[9990] = {'Test Arrow', 'l', 2, 33, 28, 'Projectile', 'Arrow', 200, 'INVTYPE_AMMO', 0, 3, 6, 2}; "
          "fake.me.class = {'Hunter', 'HUNTER', 3}; fake.me.level = 30; ")
OUT = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}; fake.zone = "Elwynn Forest"'
TOWN = 'fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = "Stormwind City"'


class Base(SquireCase):
    before = ''
    where = OUT

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(self.where)
        self.s.run(ARROWS + self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def needs(self):
        return {n['key']: n['need'] for n in (self.s.pyev('NS.needs.list()') or []) if n['owner'] == 'Hunter'}

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}

    def claims(self):
        return {str(c['item']): c for c in self.s.pyev("NS.ask('Hunter', 'claims')") or []}

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)


class SlotTests(Base):
    before = ("fake.equip = {[18] = {id = 2504}, [0] = {id = 2515, count = 200}}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 3030, count = 200}, [2] = {id = 2515, count = 200}}}}")

    def test_better_ammo_in_the_bags_is_put_in_the_ammo_slot(self):
        n = self.needs()['ammoSlot']
        self.assertEqual(n['words'], 'Put Razor Arrow in your ammo slot')            # FIGHT-20
        self.assertTrue(n['quick'])
        self.assertEqual(n['act'], {'type': 'item', 'item': 'item:3030'})     # OTHER-19: by its item
        self.s.run('fake.equip[0] = {id = 3030, count = 200}')
        self.s.fire('PLAYER_EQUIPMENT_CHANGED')
        self.s.frame(3)
        self.assertNotIn('ammoSlot', self.needs())

    def test_the_best_kind_held_is_kept(self):
        self.bags('[1] = {id = 9990, count = 200}, [2] = {id = 2515, count = 200}')
        c = self.claims()['9990']                                                    # FIGHT-19: not the vendor's kind
        self.assertEqual(c['where'], 'bags')
        self.assertIn('sell', c['never'])
        self.assertEqual(self.needs()['ammoSlot']['words'], 'Put Test Arrow in your ammo slot')


class WeakerTests(Base):
    where = TOWN
    before = ("fake.equip = {[18] = {id = 2504}, [0] = {id = 3030, count = 200}}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 3030, count = 200}, [2] = {id = 2515, count = 200}, "
              "[3] = {id = 2512, count = 200}}}}")

    def test_weaker_ammo_goes_to_a_vendor_whatever_the_house_pays(self):
        f = self.fates()['2515']
        self.assertEqual((f['fate'], f['by'], f['rule']), ('vendor', 'Hunter', 'FIGHT-21a'))
        self.assertIsNone(self.s.pyev("NS.ask('Selling', 'sells', {item = '2515', count = 200, place = 'bags'})"))
        self.assertEqual(self.fates()['3030']['fate'], 'keep')                       # the slot's kind stays

    def test_weaker_ammo_no_vendor_buys_is_destroyed_in_town_by_his_press(self):
        n = self.needs()['destroyAmmo']                                              # FIGHT-21: Rough Arrow pays nothing
        self.assertEqual(n['words'], 'Destroy Rough Arrow x200')
        self.assertTrue(n['quick'])
        self.s.run("NS.bus.publish('Director.pressed', 'Hunter', 'destroyAmmo')")
        self.assertIn(['destroy', 2512], self.s.pyev('fake.acts'))

    def test_out_in_the_world_it_is_destroyed_too_and_never_banked(self):            # FIGHT-21b (11-30 later)
        # "why isn't the addon deleting old arrows taht can't be vendored": Farstride's Rough Arrows were "Waits in the
        # bank: it is not field kit", and the row came only in a town
        self.s.run(OUT)
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)
        self.assertEqual(self.needs()['destroyAmmo']['words'], 'Destroy Rough Arrow x200')
        f = self.fates()['2512']
        self.assertEqual((f['fate'], f['rule']), ('destroy', 'FIGHT-21b'))
        self.assertIsNone(self.s.pyev("(function() for _, e in ipairs(NS.needs.list()) do "
                                      "if e.owner == 'Bags' and e.key == 'destroy' then return e end end end)()"))   # one row

    def test_a_house_listing_of_it_changes_nothing(self):                             # FIGHT-21b (11-30 later)
        # his realm's feed lists Rough Arrows at 1c, never seen to sell: "destroyed if they can't be vendored"
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['US:CAMWOW US2 Realm 3 PvE:Alliance'] = "
                   "{['2512'] = {1, 1, 0}}}}")
        self.s.run("NS.bus.publish('Prices.indexed')")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.fates()['2512']['fate'], 'destroy')
        self.assertEqual(self.needs()['destroyAmmo']['words'], 'Destroy Rough Arrow x200')


class LowTests(Base):
    before = ("fake.equip = {[18] = {id = 2504}, [0] = {id = 3030, count = 150}}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 3030, count = 150}}}}")

    def test_one_stack_left_out_in_the_world_leads(self):
        n = self.needs()['ammoLow']                                                  # FIGHT-18a, FIELD-02's exception
        self.assertEqual((n['words'], n['urgency']), ('Ammo: 1 stack left', 'now'))
        self.assertTrue(n['why'].startswith('150 arrows left: '))
        self.bags('[1] = {id = 3030, count = 200}, [2] = {id = 3030, count = 50}')
        self.assertNotIn('ammoLow', self.needs())

    def test_no_red_row_before_level_10(self):                                          # FIGHT-18d (11-30)
        # "dude, level 2, enough with the god dam arrows"
        self.assertIn('ammoLow', self.needs())
        self.s.run('fake.me.level = 9')
        self.s.fire('PLAYER_LEVEL_UP', 9)
        self.s.advance(1)
        self.bags('[1] = {id = 2512, count = 150}')
        self.assertNotIn('ammoLow', self.needs())
        self.s.run('fake.me.level = 10')
        self.s.fire('PLAYER_LEVEL_UP', 10)
        self.s.advance(1)
        self.bags('[1] = {id = 2512, count = 149}')
        self.assertIn('ammoLow', self.needs())

    def test_no_line_while_his_gold_cannot_buy_a_lot(self):                              # FIGHT-18b (11-29)
        self.assertIn('ammoLow', self.needs())
        self.s.run('fake.me.money = 0')                                              # a new hunter: no copper yet
        self.s.fire('PLAYER_MONEY')
        self.bags('[1] = {id = 3030, count = 150}')
        self.assertNotIn('ammoLow', self.needs())

    def buys(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or []) if a[0] == 'buy']

    def test_a_list_that_comes_late_is_still_bought_from_once(self):                    # Q-VEND-14 (11-29)
        self.s.run("fake.merchant = {}; fake.windows.merchant = true; fake.npc(251537, 'Uualia Suncrest')")
        self.s.fire('MERCHANT_SHOW')                                                  # a new character: nothing read yet
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.buys(), [])
        self.s.run("fake.merchant = {{id = 3030, name = 'Razor Arrow', price = 10, lot = 200, available = -1, maxStack = 200}}")
        self.s.fire('MERCHANT_UPDATE')                                                # its goods come in
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(len(self.buys()), 1)
        self.s.fire('MERCHANT_UPDATE')                                                # the second lot (one a purchase)
        self.s.advance(1)
        self.s.frame(2)
        n = len(self.buys())
        self.s.fire('MERCHANT_UPDATE')                                                # full now: nothing more
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(len(self.buys()), n)
        self.assertTrue(self.s.pyev("NS.ask('Vendor', 'debug')")['lastBuy'])

    def test_the_ammo_rows_press_at_a_vendor_buys_there(self):                          # FIGHT-18c (11-29)
        self.s.run("fake.merchant = {}; fake.windows.merchant = true; fake.npc(251537, 'Uualia Suncrest')")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        self.s.run("fake.merchant = {{id = 3030, name = 'Razor Arrow', price = 10, lot = 200, available = -1, maxStack = 200}}")
        self.s.run("for m in NS.each() do if m.name == 'Vendor' then end end")
        self.s.run("NS.bus.publish('Director.pressed', 'Hunter', 'ammoLow')")
        self.s.frame(2)
        self.assertEqual(self.buys(), [])                                             # the list not read again yet
        self.s.fire('MERCHANT_UPDATE')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(len(self.buys()), 1)

    def test_in_a_town_no_line(self):
        self.s.run(TOWN)
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)
        self.assertNotIn('ammoLow', self.needs())


class QuiverBuyTests(Base):
    """FIGHT-17b, 17c rebuilt (11-30: "over buying arrows": Lenna at 2,111 Razor Arrows in a 2,000 quiver, Farstride at 1,319
    Rough Arrows; a buy rounded up to the vendor's lot of 200 and spilled into bag slots)."""
    before = "fake.equip = {[18] = {id = 2504}, [0] = {id = 3030, count = 1}}"

    def quiver(self, counts):
        items = ', '.join('[%d] = {id = 3030, count = %d}' % (i + 1, c) for i, c in enumerate(counts))
        self.s.run('fake.bags = {[0] = {size = 16, items = {}}, [1] = {size = 10, family = 1, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)

    def at_vendor(self):
        self.s.run("fake.windows.merchant = true; fake.npc(227, 'Gavin Gnarltree'); fake.merchant = "
                   "{{id = 3030, name = 'Razor Arrow', price = 10, lot = 200, available = -1, maxStack = 200}}")
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(2)
        self.s.fire('MERCHANT_UPDATE')
        self.s.advance(1)
        self.s.frame(2)
        return [tuple(a) for a in (self.s.pyev('fake.acts') or []) if a[0] == 'buy']

    def test_a_quiver_89_short_buys_nothing(self):
        self.quiver([200] * 9 + [111])                                                  # 1,911 of 2,000
        self.assertEqual(self.at_vendor(), [])

    def test_less_than_a_lot_short_is_no_vendor_stop(self):                          # FIGHT-17e (11-30 later)
        # "had me get arrows but when i open it it goes blank": 113 short of a full quiver, the seller's lots are 200
        self.s.run(TOWN)
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.quiver([200] * 9 + [87])                                                   # 1,887 of 2,000: 113 short
        self.s.advance(1)
        self.s.frame(3)
        wants = [w for w in self.s.pyev("(function() for m in NS.each() do if m.name == 'Vendor' then return m.wants() end end end)()") or []
                 if str(w['item']) == '3030']
        self.assertEqual(wants, [])
        shop = [n for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Vendor' and n['key'] == 'shop'
                and 'Razor Arrow' in (n['need'].get('why') or '')]
        self.assertEqual(shop, [])                                                      # no stop for the arrows
        self.quiver([200] * 8 + [87])                                                   # 1,687: one whole lot fits
        self.s.advance(1)
        self.s.frame(3)
        wants = [w for w in self.s.pyev("(function() for m in NS.each() do if m.name == 'Vendor' then return m.wants() end end end)()") or []
                 if str(w['item']) == '3030']
        self.assertEqual([w['short'] for w in wants], [200])

    def test_a_quiver_with_two_free_slots_takes_two_lots(self):
        self.quiver([200] * 8)                                                          # 1,600 of 2,000
        buys = self.at_vendor()
        self.assertEqual(sum(b[2] for b in buys), 400)

    def test_without_a_quiver_never_past_400(self):
        self.bags('[1] = {id = 3030, count = 150}')                                    # 250 short of 400
        buys = self.at_vendor()
        self.assertEqual(sum(b[2] for b in buys), 200)                                  # one lot: 350, never 550


class PetFoodTests(Base):
    # two meat foods a wolf eats: the one World prices cheaper wins, though a vendor pays more for it (FIGHT-33)
    before = ("fake.items[90001] = {'Cheap Sold Jerky', 'l', 1, 25, 0, 'Consumable', 'Food & Drink', 20, '', 0, 1, 0, 5}; "
              "fake.items[90002] = {'Dear Sold Jerky', 'l', 1, 25, 0, 'Consumable', 'Food & Drink', 20, '', 0, 9, 0, 5}; "
              "fake.equip = {[18] = {id = 2504}}")
    WORLD = ("local real = NS.ask; NS.ask = function(name, ask, ...) "
             "if name == 'World' and ask == 'foodSold' then return {90001, 90002} end "
             "if name == 'World' and ask == 'petFood' then return {[90001] = {1, 30}, [90002] = {1, 30}} end "
             "if name == 'World' and ask == 'vendorPrice' then local id = ...; "
             "local p = (PRICES or {})[tonumber(id)]; return p and {unit = p} or nil end "
             "if name == 'Supplies' and ask == 'stock' then return {} end "
             "return real(name, ask, ...) end")

    def food(self):
        for e in self.s.pyev("NS.ask('Hunter', 'stock')") or []:
            if 'pet eats' in e['why']:
                return e['item']

    def setUp(self):
        super().setUp()
        self.s.run("fake.units.pet = {name = 'Wolfie', level = 30}; GetPetFoodTypes = function() return 'Meat' end; "
                   "UnitCreatureFamily = function() return 'Wolf' end")
        self.s.fire('UNIT_PET', 'player')
        self.s.advance(1)
        self.s.run(self.WORLD)

    def test_the_pet_food_world_prices_cheapest_is_bought(self):
        self.s.run('PRICES = {[90001] = 80, [90002] = 30}')
        self.assertEqual(self.food(), 90002)

    def test_with_no_world_price_the_old_order_stands(self):
        self.s.run('PRICES = {}')
        self.assertEqual(self.food(), 90001)                                     # the lower sell price

    def stock(self):
        return [e for e in self.s.pyev("NS.ask('Hunter', 'stock')") or [] if 'pet eats' in e['why']]

    def test_none_held_a_few_are_bought(self):                                      # FIGHT-31a (12-02)
        self.s.run('PRICES = {[90001] = 80, [90002] = 30}')
        [st] = self.stock()
        self.assertEqual((st['item'], st['bags']), (90002, 5))                       # not a stack

    def test_looted_meat_it_eats_is_its_food_and_kept(self):                       # FIGHT-31a (12-02)
        self.s.run("fake.items[90003] = {'Gooey Spider Leg', 'l', 1, 25, 0, 'Trade Goods', 'Meat', 10, '', 0, 2, 7, 8}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 90003, count = 3}}}}; PRICES = {[90001] = 80, [90002] = 30}")
        real = "local w = NS.ask; NS.ask = function(name, ask, ...) if name == 'World' and ask == 'petFood' then "                "return {[90001] = {1, 30}, [90002] = {1, 30}, [90003] = {1, 30}} end return w(name, ask, ...) end"
        self.s.run(real)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.stock(), [])                                           # 3 held: nothing bought
        claim = [c for c in self.s.pyev("NS.ask('Hunter', 'claims')") or [] if str(c['item']) == '90003']
        self.assertEqual(len(claim), 1)
        self.assertEqual(claim[0]['where'], 'bags')
        self.assertEqual(claim[0]['count'], 10)                                      # one stack (FIGHT-31b)
        self.assertIn('sell', claim[0]['never'])

    def pet_claims(self):
        return [c for c in self.s.pyev("NS.ask('Hunter', 'claims')") or [] if 'FIGHT-31' in c['why']]

    def test_of_two_kinds_held_only_the_most_held_is_kept(self):                  # FIGHT-31b (12-13, Lenna)
        self.s.run("fake.items[90003] = {'Gooey Spider Leg', 'l', 1, 25, 0, 'Trade Goods', 'Meat', 10, '', 0, 2, 7, 8}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 90003, count = 3}, [2] = {id = 90001, count = 7}}}}; "
                   "PRICES = {[90001] = 80, [90002] = 30}")
        self.s.run("local w = NS.ask; NS.ask = function(name, ask, ...) if name == 'World' and ask == 'petFood' then "
                   "return {[90001] = {1, 30}, [90002] = {1, 30}, [90003] = {1, 30}} end return w(name, ask, ...) end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual([(str(c['item']), c['count']) for c in self.pet_claims()], [('90001', 20)])
        self.assertEqual(self.stock(), [])

    def test_her_own_food_it_eats_is_the_only_one(self):                          # FIGHT-31b (12-13, Lenna)
        self.s.run("fake.items[90003] = {'Gooey Spider Leg', 'l', 1, 25, 0, 'Trade Goods', 'Meat', 10, '', 0, 2, 7, 8}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 90003, count = 3}, [2] = {id = 90001, count = 20}}}}; "
                   "PRICES = {[90001] = 80, [90002] = 30}")
        self.s.run("local w = NS.ask; NS.ask = function(name, ask, ...) if name == 'World' and ask == 'petFood' then "
                   "return {[90001] = {1, 30}, [90002] = {1, 30}, [90003] = {1, 30}} end "
                   "if name == 'Supplies' and ask == 'stock' then return {{kind = 'food', item = 90001}} end "
                   "return w(name, ask, ...) end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.pet_claims(), [])                                      # her food's stack is both
        self.assertEqual(self.stock(), [])


if __name__ == '__main__':
    unittest.main()
