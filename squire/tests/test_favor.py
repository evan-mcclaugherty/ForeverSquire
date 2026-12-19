"""Merchant's Favor (squire/spec/gold.md): Favor and standing read per character; Favor items never sold; sealed crates
wait in the bank and at five go to Marcy Baker; a crate is filled with its cheapest bundle, never with what another module
claims, on To do with the bags opened, at the bank in a city; crates are bought only as far as the gold-first recipes are
short of Favor, each with its fill, through Gold's needs by value; Favor prices are read at the vendor and named on the
tooltip; Favor recipes are bought at their vendor."""
import unittest

from harness import SquireCase, foundation_files

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
EPOCH = 1795900000
FAVOR = "Merchant's Favor"
ITEMS = ("fake.items[248684] = {'Waylaid Crate: Apprentice Textiles', 'l', 1, 10, 0, 'Misc', 'Other', 1, '', 0, 0}; "
        "fake.items[248765] = {'Sealed Apprentice Crate', 'l', 1, 10, 0, 'Misc', 'Other', 20, '', 0, 0}; "
        "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
        "fake.items[2318] = {'Light Leather', 'l', 1, 10, 0, 'Trade Goods', 'Leather', 20, '', 0, 50, 7, 6}; "
        "fake.slotTips[248684] = {'Use: Fill the crate with any bundle from the following list:', '- 20 Light Leather', '- 40 Linen Cloth'}; ")
BAGS = (ITEMS + "fake.bags = {[0] = {size = 16, items = {[1] = {id = 248684, count = 1}, [2] = {id = 2589, count = 20}, "
        "[3] = {id = 2589, count = 20}, [4] = {id = 248765, count = 2}}}}; "
        "fake.bank = {[-1] = {size = 28, items = {[1] = {id = 248765, count = 3}}}}; "
        "fake.currencies = {{\"Merchant's Favor\", 85}}; fake.factions = {{'Azeroth Commerce Authority', 5, 3200}}")
# A module of the test's own that claims what NS.test.claims lists.
CLAIMER = '''
local _, FS = ...
FS.test = FS.test or {}
FS.test.claims = FS.test.claims or {}
FS.module('Claimer', {}):answer('claims', function() return FS.test.claims end)
'''


class Base(SquireCase):
    pos = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}'      # in the field
    extra = ''
    claimer = False
    read_bank = True

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(self.pos)
        self.s.run(BAGS)
        self.s.run(self.extra)
        if self.claimer:
            self.s.module(CLAIMER)
        self.s.run('NS.fieldRest = function() return false end')   # OTHER-11e: town planning, not where
        self.s.login()
        self.s.advance(4)
        if self.read_bank:
            self.s.run('fake.windows.bank = true')
            self.s.fire('BANKFRAME_OPENED')
            self.s.advance(1)
            self.s.run('fake.windows.bank = false')
            self.s.fire('BANKFRAME_CLOSED')
        self.s.frame(2)

    def needs(self):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == FAVOR}

    def claims(self):
        out = {}
        for c in self.s.pyev(f'NS.ask("{FAVOR}", "claims")') or []:
            out.setdefault(c['item'], []).append(c)
        return out

    def bags_changed(self):
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)                       # OTHER-11p: the gold plan settles a second after the last change
        self.s.frame(2)

    def press(self, key):
        self.s.run(f"NS.bus.publish('Director.pressed', \"{FAVOR}\", '{key}')")
        self.s.frame(2)

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors'), [])


class FavorTests(Base):
    def test_favor_and_standing_are_read(self):
        self.assertEqual(self.s.ev(f"NS.ask(\"{FAVOR}\", 'favor')"), (85, 5))

    def test_the_standing_is_read_by_the_factions_id_when_its_name_is_not_in_the_list(self):
        # CRATE-18a (12-13): every character's standing unread, the name never found in the list the game walks
        self.s.run("fake.factions = {}; fake.factionsById[2586] = {'Azeroth Commerce Authority', 6, 9100}")
        self.s.fire('UPDATE_FACTION')
        self.s.advance(2)
        self.assertEqual(self.s.ev(f"NS.ask(\"{FAVOR}\", 'favor')"), (85, 6))
        self.healthy()

    def test_favor_items_are_never_sold_and_sealed_crates_wait_in_the_bank(self):
        claims = self.claims()
        self.assertIn('sell', claims['248684'][0]['never'])
        self.assertIn('mail', claims['248765'][0]['never'])                  # CRATE-02: never mailed either
        # CRATE-15a: while a crate is still to be filled the sealed ones stay where they are
        self.assertEqual(claims['248765'][0]['where'], 'any')
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['248765'], 'keep')
        # the crate filled: every sealed crate goes in the bank together
        self.s.run('fake.bags[0].items[1] = nil; fake.bags[0].items[2] = nil; fake.bags[0].items[3] = nil; '
                   'fake.bags[0].items[4] = nil; fake.bags[0].items[5] = {id = 248765, count = 1}')   # 4 sealed: under five
        self.bags_changed()
        self.assertEqual(self.claims()['248765'][0]['where'], 'bank')
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['248765'], 'bank')
        self.healthy()

    def test_its_bundle_in_the_bags_fills_the_crate_on_to_do_with_the_bags_opened(self):
        n = self.needs()['fill']
        self.assertEqual(n['words'], 'Fill Waylaid Crate: Apprentice Textiles (40 Linen Cloth)')
        self.assertFalse(n.get('quick'))                                       # UI-61: the fill stays To do's
        self.assertEqual(n['urgency'], 'now')
        self.assertEqual(n['act'], {'type': 'item', 'item': 'item:248684'})   # CRATE-14e: by its item
        self.assertEqual(self.s.ev('fake.bagsOpened'), 1)                      # CRATE-14b: once for the crate
        self.bags_changed()
        self.assertEqual(self.s.ev('fake.bagsOpened'), 1)
        self.s.advance(2)
        self.press('fill')
        self.assertEqual(self.s.ev('fake.bagsOpened'), 2)                      # CRATE-14d: each press opens them
        claims = self.claims()
        self.assertEqual([(c['count'], c['where']) for c in claims['2589']], [(40, 'bags')])   # CRATE-10: the bundle rides
        self.assertEqual([(c.get('count'), c['where']) for c in claims['248684']], [(1, 'bags')])
        self.healthy()

    def test_in_gamepad_style_a_chat_line_asks_him_to_open_the_bags(self):
        self.s.run('fake.style = 1')
        self.s.advance(2)
        self.press('fill')
        self.assertEqual(self.s.ev('fake.bagsOpened'), 1)                      # only the first, before gamepad style
        chat = '\n'.join(self.s.pyev('fake.chat') or [])
        self.assertIn('Open your bags to fill Waylaid Crate: Apprentice Textiles', chat)   # OTHER-14f

    def stock(self):
        return {st['item']: st['bags'] for st in self.s.pyev(f"NS.ask(\"{FAVOR}\", 'stock')") or []}

    def test_five_sealed_crates_come_out_of_a_bank_then_send_him_to_marcy_baker(self):
        # DATA-08b, CRATE-16: no camp banker seen today: 2 in the bags, 3 in the bank: they come out of a real bank first
        self.assertNotIn('turnIn', self.needs())
        self.assertEqual(self.stock(), {'248765': 5})
        self.s.run('fake.bank[-1].items[1] = nil; fake.bags[0].items[4].count = 5')
        self.bags_changed()
        n = self.needs()['turnIn']
        self.assertEqual(n['words'], 'Turn in 5 sealed crates · Marcy Baker')
        self.assertEqual(n['urgency'], 'soon')
        # CRATE-16a: the camp's Marcy Baker (Inventory Intake, Three Corners), never the Supply Officer in Darnassus
        self.assertEqual((n['place']['npc'], n['place']['map']), (256390, 1433))

    def test_with_the_camp_banker_there_today_they_wait_in_the_bank_next_door(self):
        self.s.run("local s = ForeverSquireDB.modules.World.account; s.met = s.met or {}; s.met.place = s.met.place or {}; "
                   "s.met.place.bank = {v = {{sub = 'Three Corners', zone = 'Redridge Mountains', at = time()}}}")
        self.assertTrue(self.s.ev("NS.ask('World', 'campToday', 'bank')"))
        self.bags_changed()
        n = self.needs()['turnIn']                                             # the trip at once, 2 in the bags
        self.assertEqual(n['words'], 'Turn in 5 sealed crates · Marcy Baker')
        self.assertIn('the bank next door holds them', n['why'])
        self.assertEqual(self.stock(), {})                                     # nothing out of the bank away from it

    def test_the_crate_kinds_their_favor_and_who_opens_them(self):
        c = self.s.pyev(f"NS.ask(\"{FAVOR}\", 'crate', 248708)")                 # not loaded: the crate table
        self.assertEqual((c['name'], c['favor'], c['level']), ('Waylaid Crate: Expert Fabrics', 30, 20))   # CRATE-08, 09
        c = self.s.pyev(f"NS.ask(\"{FAVOR}\", 'crate', 248697)")
        self.assertEqual((c['favor'], c['level']), (20, 35))                  # Artisan white
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'crate', 248684)")['favor'], 5)


class CheapestTests(Base):
    extra = 'fake.bags[0].items[6] = {id = 2318, count = 20}'                # both bundles in the bags

    def test_the_cheaper_bundle_alone_goes_in_the_other_is_banked_first(self):
        n = self.needs()['fill']
        # CRATE-11: 40 Linen sells for 5s 20c, 20 Light Leather for 10s: the linen; CRATE-13: the leather is banked first
        self.assertEqual(n['words'], 'Fill Waylaid Crate: Apprentice Textiles (40 Linen Cloth)')
        self.assertIn('Bank the 20 Light Leather first', n['wait'])
        self.assertNotIn('act', n)
        self.assertEqual([c['where'] for c in self.claims()['2318']], ['bank'])
        fates = {(f['bag'], f['slot']): f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates[(0, 6)], 'bank')
        self.healthy()


class LevelTests(Base):
    extra = 'fake.me.level = 8'

    def test_a_crate_waits_in_the_bank_for_the_level_that_opens_it(self):
        self.assertNotIn('fill', self.needs())                                 # CRATE-08: Apprentice opens at 10
        c = self.claims()['248684']
        self.assertEqual(c[0]['where'], 'bank')
        self.assertIn('opens at level 10', c[0]['why'])
        self.assertNotIn('2589', self.claims())


class ClaimedTests(Base):
    claimer = True
    extra = "NS.test = {claims = {{item = 2589, count = 40, where = 'bank', why = 'A route uses it'}}}"

    def test_a_crate_never_takes_what_another_module_claims(self):
        self.assertNotIn('fill', self.needs())                                 # CRATE-12: the route's 40 linen stay
        self.assertNotIn('2589', self.claims())
        self.s.run('fake.bags[0].items[6] = {id = 2589, count = 20}; fake.bags[0].items[7] = {id = 2589, count = 20}')
        self.bags_changed()                                                    # 80 held: 40 spare
        self.assertEqual(self.needs()['fill']['words'], 'Fill Waylaid Crate: Apprentice Textiles (40 Linen Cloth)')
        self.assertEqual([c['count'] for c in self.claims()['2589']], [40])
        self.healthy()


class CityTests(Base):
    pos = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'                       # Stormwind, away from its bank
    read_bank = False

    def test_in_a_city_the_crate_is_filled_at_the_bank(self):
        n = self.needs()['fill']
        self.assertEqual(n['urgency'], 'soon')                                 # CRATE-14a: an errand at the bank
        self.assertNotIn('act', n)
        self.assertTrue(n['place']['npc'])
        self.assertEqual(self.s.ev('fake.bagsOpened'), 0)
        self.s.run("fake.windows.bank = true; fake.npc(2455, 'Olivia Burnside')")
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.frame(2)
        n = self.needs()['fill']
        self.assertEqual(n['urgency'], 'now')
        self.assertEqual(n['act'], {'type': 'item', 'item': 'item:248684'})   # CRATE-14e: by its item
        self.assertEqual(self.s.ev('fake.bagsOpened'), 1)                      # CRATE-14c: at the bank it opens them
        self.healthy()


# ------------------------------------------------------------------------------------------ the vendor's Favor prices
RECIPE_ITEMS = ("fake.items[250367] = {'Recipe: Elixir of Testing', 'l', 1, 20, 0, 'Recipe', 'Alchemy', 1, '', 0, 0, 9, 6}; "
                "fake.items[250369] = {'Recipe: Better Elixir', 'l', 1, 25, 0, 'Recipe', 'Alchemy', 1, '', 0, 0, 9, 6}; "
                "fake.items[250370] = {'Recipe: Best Elixir', 'l', 1, 30, 0, 'Recipe', 'Alchemy', 1, '', 0, 0, 9, 6}; "
                "fake.items[271621] = {'Alchemy Certification', 'l', 1, 1, 0, 'Misc', 'Other', 1, '', 0, 0, 15, 0}; "
                "fake.items[250368] = {'Elixir of Testing', 'l', 1, 20, 0, 'Consumable', 'Elixir', 20, '', 0, 40, 0, 2}")
MERCHANT = ("fake.merchant = {{id = 250367, name = 'Recipe: Elixir of Testing', price = 0, currency = true, cost = 45}, "
            "{id = 250369, name = 'Recipe: Better Elixir', price = 0, currency = true, cost = 120}, "
            "{id = 250370, name = 'Recipe: Best Elixir', price = 0, currency = true, cost = 240}, "
            "{id = 271621, name = 'Alchemy Certification', price = 0, currency = true, cost = 1000}, "
            "{id = 3371, name = 'Empty Vial', price = 4}}")


class VendorTests(Base):
    extra = RECIPE_ITEMS

    def open_vendor(self):
        self.s.run("fake.windows.merchant = true; fake.npc(256729, 'Nina Surefire'); " + MERCHANT)
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)

    def test_favor_prices_are_read_at_the_vendor_with_the_standing_each_asks(self):
        self.open_vendor()
        offers = self.s.pyev(f"NS.ask(\"{FAVOR}\", 'offers', '250369')")
        self.assertEqual([(o['npc'], o['name'], o['favor'], o['standing']) for o in offers],
                         [(256729, 'Nina Surefire', 120, 5)])                 # CRATE-20: the second price tier, Friendly
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'offers', '250367')")[0]['standing'], 4)
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'offers', '250370')")[0]['standing'], 6)
        self.assertIsNone(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'offers', '271621')")[0].get('standing'))   # no recipe
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'offers', '3371')"), [])          # sold for gold
        # CRATE-22: the tooltip's words
        self.assertEqual(self.s.ev(f"NS.ask(\"{FAVOR}\", 'tip', '250369')"), '120 at Nina Surefire (Friendly); you have 85')
        # kept over a reload, in Favor's own saved data
        saved = self.s.logout()
        s2 = self.make(plugs=PLUGS, saved=saved)
        s2.login()
        self.assertEqual(s2.ev(f"NS.ask(\"{FAVOR}\", 'costAt', '250367', 256729)"), 45)

    def test_a_placed_vendor_is_never_recorded(self):
        self.s.run("fake.windows.merchant = true; fake.npc(1, 'Reagent Bot'); " + MERCHANT)
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'offers', '250367')"), [])

    def test_carried_favor_prices_count_too(self):
        self.s.run(f"ForeverSquireDB.modules[\"{FAVOR}\"].account.carried = " +
                   "{favorCost = {[256732] = {at = 1, src = 'live', v = {['249483'] = {favor = 45, recipe = true}}}}}")
        self.open_vendor()                                                     # another vendor read: all read again
        self.assertEqual(self.s.ev(f"NS.ask(\"{FAVOR}\", 'costAt', '249483')"), 45)


class TooltipTests(SquireCase):
    def test_the_tooltip_names_the_favor_cost(self):
        files = foundation_files() + [f'Data/{p}.lua' for p in ('QuestieData', 'GuideData', 'TaxiData', 'ItemList')] + \
            [f'Plugs/{p}.lua' for p in PLUGS] + ['UI/Tooltip.lua']
        s = self.make(files=files)
        s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')
        s.run(BAGS)
        s.run(RECIPE_ITEMS)
        s.login()
        s.advance(4)
        s.run("fake.windows.merchant = true; fake.npc(256729, 'Nina Surefire'); " + MERCHANT)
        s.fire('MERCHANT_SHOW')
        s.advance(1)
        lines = s.pyev("fake.hoverItem('|cffffffff|Hitem:250369::::::::|h[Recipe: Better Elixir]|h|r')") or []
        self.assertTrue(any("Merchant's Favor:" in l and '120 at Nina Surefire (Friendly); you have 85' in l for l in lines), lines)
        self.assertEqual(s.pyev('NS.errors'), [])


# ----------------------------------------------------------------------------------------- crates bought at the house
RECIPES = """NS.RecipeData = {stamp = 'test', profs = {Alchemy = {
  {s = 2330, i = 118, n = 'Minor Healing Potion', req = 1, y = 55, g = 75, gr = 95, start = true,
   r = {{2447, 1, 'Peacebloom'}, {765, 1, 'Silverleaf'}, {3371, 1, 'Empty Vial'}}},
  {s = 900001, i = 250368, n = 'Elixir of Testing', req = 60, y = 80, g = 90, gr = 100, fav = true, ri = 250367,
   r = {{2447, 1, 'Peacebloom'}, {3371, 1, 'Empty Vial'}}},
  {s = 900002, i = 250371, n = 'Alchemy Certification', req = 1, fav = true, ri = 271621, r = {}}}}}"""
# ref, low7 (the usual), normal (the feed's 2-week middle), sales7, soldDays, soldP, soldDay (units a day x 100)
PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'normal', 'sales7', 'soldDays', 'soldP', 'soldDay'}, markets = {['" + MARKET
          + "'] = {['248684'] = {300, 280, 300, false, false, false, false}, ['248702'] = {3000, 2800, 3000, false, false, false, false}, "
          "['2589'] = {12, 10, 10, false, false, false, false}, ['2318'] = {60, 50, 50, false, false, false, false}, "
          "['4231'] = {60, 50, 50, false, false, false, false}, "
          "['250368'] = {600, 500, 500, 20, 5, 500, 1000}, ['2447'] = {12, 10, 10, false, false, false, false}, "
          "['3371'] = {5, 4, 4, false, false, false, false}}}}")
COSTS = ("{['256729'] = {at = " + str(EPOCH) + ", name = 'Nina Surefire', v = {['250367'] = {favor = 45, recipe = true}, "
         "['250369'] = {favor = 120, recipe = true}, ['250370'] = {favor = 240, recipe = true}, ['271621'] = {favor = 1000}}}}")
SAVED = ('{modules = {'
         '["Merchant\'s Favor"] = {v = 1, account = {costs = ' + COSTS + '}}, '
         '["Craft routes"] = {v = 1, account = {levelers = {Alchemy = "' + ME + '"}}}, '
         'Professions = {v = 1, chars = {["' + ME + '"] = {books = {Alchemy = {[2330] = {learned = true, item = 118}, _skill = 60}}}}}, '
         'Gold = {v = 1, chars = {["' + ME + '"] = {log = {{t = ' + str(EPOCH - 7200) + ', p = -7200, d = 36000, src = "loot"}}}}}, '
         'Auction = {v = 1, account = {scanState = {asked = {["' + MARKET + '"] = ' + str(EPOCH) + '}}}}, '
         '["House checks"] = {v = 1, account = {floor = {["' + MARKET + '"] = {value = 1, at = ' + str(EPOCH) + '}}}}}}')
HOUSE_FILES = foundation_files() + [f'Data/{p}.lua' for p in ('QuestieData', 'GuideData', 'TaxiData', 'ItemList')] + \
    [f'Plugs/{p}.lua' for p in PLUGS] + ['Plugs/RecipeData.lua', 'Plugs/PriceData.lua']


class HouseBase(SquireCase):
    favor = 30
    money = 48916
    pos = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}'
    recipes = RECIPES
    prices = PRICES
    saved = SAVED
    skills = '{{"Alchemy", 60, 75}}'

    def setUp(self):
        self.s = self.make(files=HOUSE_FILES, saved=self.saved)
        self.s.run(self.pos)
        self.s.run('fake.house.floor = 1; fake.house.autoAnswer = true; fake.bags = {[0] = {size = 16, items = {}}}; '
                   f'fake.skillLines = {self.skills}; fake.me.money = {self.money}; '
                   f'fake.currencies = {{{{"Merchant\'s Favor", {self.favor}}}}}')
        self.s.run(ITEMS)
        self.s.run(RECIPE_ITEMS)
        self.s.run("fake.items[2447] = {'Peacebloom', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 1, 7, 9}; "
                   "fake.items[3371] = {'Empty Vial', 'l', 1, 1, 0, 'Trade Goods', 'Parts', 20, '', 0, 1, 7, 1}; "
                   "fake.items[4231] = {'Cured Light Hide', 'l', 1, 10, 0, 'Trade Goods', 'Leather', 20, '', 0, 25, 7, 6}")
        self.s.run(self.recipes)
        self.s.run(self.prices)
        self.s.run('NS.fieldRest = function() return false end')   # OTHER-11e: town planning, not where
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def plan(self):
        return {a['id']: a for a in self.s.pyev("NS.ask('Gold', 'plan')") or []}

    def debug(self):
        return self.s.pyev(f"NS.ask(\"{FAVOR}\", 'debug')")

    def buys(self):
        return {w['item']: w for w in self.s.pyev(f"NS.ask(\"{FAVOR}\", 'houseBuys')") or []}

    def rows(self, owner='Buying'):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == owner}

    def open_house(self):
        self.s.run('fake.openHouse()')
        self.s.advance(3)
        self.s.frame(2)

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors'), [])


class DemandTests(HouseBase):
    def test_crates_are_bought_only_as_far_as_the_gold_first_recipes_are_short(self):
        recipes = self.s.pyev(f"NS.ask(\"{FAVOR}\", 'recipes')")
        self.assertEqual([r['item'] for r in recipes], ['250367'])            # CRATE-21: never the Certification
        r = recipes[0]
        self.assertTrue(r['ready'])
        self.assertEqual(r['favor'], 45)
        self.assertEqual(r['day'], 461)                                        # 475 a craft after the cut, less 14 of parts
        d = self.debug()
        self.assertEqual(d['short'], 15)                                       # CRATE-04a: 45 asked, 30 held
        self.assertEqual(d['gpf'], 90)                                         # CRATE-07a: (3s + 4s - 2s 50c) / 5
        # MONEY-27: Gold weighs the crates and their fill: 3 crates (15 Favor) and 120 Linen at the limit
        ask = self.plan()['favor:crate:248684']
        self.assertEqual(ask['cost'], 900 + 120 * 11)
        self.assertTrue(ask['paid'])
        self.assertGreater(ask['minutes'], ask['costMinutes'])
        # CRATE-24: not near the house: no trip of its own
        self.assertEqual(self.buys(), {})
        self.healthy()

    def test_at_the_house_the_fill_is_bought_then_the_crate(self):
        self.s.run("fake.pos = {map = 1453, x = 0.6, y = 0.6}; "
                   "fake.house.search[248684] = {commodity = false, rows = {{price = 280, qty = 1, auction = 81}, "
                   "{price = 285, qty = 1, auction = 82}, {price = 290, qty = 1, auction = 83}, {price = 400, qty = 1, auction = 84}}}; "
                   "fake.house.search[2589] = {commodity = true, rows = {{price = 9, qty = 200}}}")
        self.open_house()
        searched = self.s.pyev('fake.house.searches') or []
        self.assertIn(248684, searched)                                        # the best crate checked live
        self.assertIn(2589, searched)                                          # and its fill
        self.assertEqual(self.plan()['favor:crate:248684']['cost'], 280 + 285 + 290 + 120 * 9)
        buys = self.buys()
        self.assertEqual(buys['2589']['count'], 120)                           # CRATE-05: the fill first
        self.assertTrue(buys['2589']['funds'])
        self.assertNotIn('248684', buys)
        self.assertIn(f"buy:{FAVOR}:2589", self.rows())
        # the fill bought: on its way, so the crate is bought next and the fill never again (CRATE-10b, 11a)
        self.s.run("NS.bus.publish('Buying.bought', {item = '2589', n = 120, total = 1080, unit = 9, by = \"" + FAVOR + "\", "
                   "want = \"" + FAVOR + ":2589\"})")
        self.s.frame(3)
        buys = self.buys()
        self.assertEqual(buys['248684']['count'], 3)
        self.assertEqual(buys['248684']['maxUnit'], 345)                       # CRATE-06: 15% over its normal price
        self.assertEqual(buys['2589']['count'], 120)                           # asked with what is on its way: none bought
        self.assertIn(f"buy:{FAVOR}:248684", self.rows())
        self.assertEqual([w['count'] for w in self.s.pyev("NS.ask('Buying', 'wants')") or [] if w['item'] == '2589'], [])
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'keptAll')"), [])  # nothing of it held yet
        # it lands: the crates' (CRATE-11a, 11b): no route counts it as its own, and the crate is still bought
        self.s.run('for i = 1, 6 do fake.bags[0].items[i] = {id = 2589, count = 20} end')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'keptAll')"), {'2589': 120})
        self.assertEqual(self.buys()['248684']['count'], 3)
        self.healthy()


class EnoughFavorTests(HouseBase):
    favor = 100

    def test_no_crate_is_bought_while_favor_covers_the_recipes(self):
        self.assertEqual(self.debug()['short'], 0)
        self.assertNotIn('favor:crate:248684', self.plan())
        self.healthy()


class PoorTests(HouseBase):
    money = 100
    pos = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'

    def test_at_the_house_with_no_crate_to_buy_one_greyed_line_says_why(self):
        self.s.run("fake.house.search[248684] = {commodity = false, rows = {{price = 280, qty = 1, auction = 81}, "
                   "{price = 280, qty = 1, auction = 82}, {price = 280, qty = 1, auction = 83}}}; "
                   "fake.house.search[2589] = {commodity = true, rows = {{price = 9, qty = 200}}}")
        self.open_house()
        n = {x['key']: x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == FAVOR}['none']
        self.assertTrue(n['words'].startswith('Waylaid Crates: waits for gold'))   # CRATE-23
        self.assertTrue(n['wait'])
        self.assertIn('Best now: Waylaid Crate: Apprentice Textiles', n['why'])
        self.assertIn('your spare gold: 1s', n['why'])
        self.healthy()


class NearlyFreeTests(HouseBase):
    favor = 1000
    pos = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'

    def test_a_nearly_free_crate_is_bought_every_one_listed_at_its_price(self):
        # Apprentice Fabrics pays 10 Favor (5s back); its 2 Cured Light Hide cost 1s: a crate at 3s is 90% back or more
        self.s.run("fake.house.search[248702] = {commodity = false, rows = {{price = 300, qty = 1, auction = 91}, "
                   "{price = 350, qty = 1, auction = 92}, {price = 900, qty = 1, auction = 93}}}; "
                   "fake.house.search[4231] = {commodity = true, rows = {{price = 50, qty = 40}}}")
        self.open_house()
        self.assertIn(248702, self.s.pyev('fake.house.searches') or [])      # CRATE-04e: watched at every visit
        self.assertEqual(self.debug()['short'], 0)
        ask = self.plan()['favor:crate:248702']
        self.assertEqual(ask['cost'], 300 + 350 + 4 * 50)                      # CRATE-04d: the two at or under its cap
        self.assertTrue(ask['paid'])
        self.assertEqual(self.buys()['4231']['count'], 4)
        self.healthy()


class FavorBuyTests(HouseBase):
    favor = 60
    pos = ('fake.maps[1433] = {0, -10023, -3852, -8575, -1681}; '            # Redridge's box, as Shortest Path keeps it
           'fake.pos = {map = 1433, x = 0.107, y = 0.722}')                    # Three Corners

    def test_a_ready_favor_recipe_is_bought_at_its_vendor_on_his_press(self):
        self.s.run("fake.windows.merchant = true; fake.npc(256729, 'Nina Surefire'); " + MERCHANT)
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        n = {x['key']: x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == FAVOR}['favorBuy']
        self.assertEqual(n['words'], 'Buy Recipe: Elixir of Testing for 45 Favor')     # CRATE-19a
        self.assertIn('paying its Favor back in', n['why'])
        self.s.run(f"NS.bus.publish('Director.pressed', \"{FAVOR}\", 'favorBuy')")
        self.s.frame(2)
        self.assertIn(['buy', 250367, 1], self.s.pyev('fake.acts'))
        self.healthy()

    def test_at_the_commerce_authority_the_row_leads_to_the_recipes_vendor(self):
        # CRATE-19c (12-13, "are we still recommending what the most profitable picks are for each profession?"): the
        # pick showed only once its vendor's window was open; at Three Corners it now leads there
        self.s.run("fake.windows.merchant = true; fake.npc(256729, 'Nina Surefire'); " + MERCHANT)
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.run('fake.windows.merchant = nil')
        self.s.fire('MERCHANT_CLOSED')
        self.s.advance(1)
        self.s.frame(2)
        n = self.rows(FAVOR)['favorBuy']
        self.assertEqual(n['words'], 'Buy Recipe: Elixir of Testing for 45 Favor · Nina Surefire')
        self.assertEqual(n['place']['npc'], 256729)
        self.assertIn('sells it here at the Commerce Authority (CRATE-19c)', n['why'])
        self.healthy()


class FavorAwayTests(HouseBase):
    favor = 60

    def test_away_from_the_commerce_authority_no_row_sends_him_there(self):
        self.s.run("fake.windows.merchant = true; fake.npc(256729, 'Nina Surefire'); " + MERCHANT)
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.run('fake.windows.merchant = nil')
        self.s.fire('MERCHANT_CLOSED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertNotIn('favorBuy', self.rows(FAVOR))
        self.healthy()


# CRATE-25: a Favor recipe far above his skill (Alchemy 150, 240 Favor, Honored by its price) whose product sells for more
PUSH_RECIPES = RECIPES.replace(
    "  {s = 900002, i = 250371",
    "  {s = 900003, i = 250372, n = 'Best Elixir', req = 150, fav = true, ri = 250370, "
    "r = {{2447, 2, 'Peacebloom'}, {3371, 1, 'Empty Vial'}}},\n  {s = 900002, i = 250371")
PUSH_PRICES = PRICES.replace("['250368'] = {600, 500, 500, 20, 5, 500, 1000}, ",
                             "['250368'] = {600, 500, 500, 20, 5, 500, 1000}, ['250372'] = {2000, 1800, 1800, 20, 5, 2000, 1000}, ")
PUSH_ITEM = "fake.items[250372] = {'Best Elixir', 'l', 1, 40, 0, 'Consumable', 'Elixir', 20, '', 0, 400, 0, 2}"


class FavorPushTests(HouseBase):
    recipes = PUSH_RECIPES
    prices = PUSH_PRICES

    def setUp(self):
        super().setUp()
        self.s.run(PUSH_ITEM)
        self.s.run('NS.bus.publish("Core.settingChanged")')
        self.s.advance(1)
        self.s.frame(2)

    def push(self, on=True):
        self.s.run(f"NS.ask(\"{FAVOR}\", 'setPush', {'true' if on else 'false'})")
        self.s.advance(2)
        self.s.frame(3)

    def test_the_push_buys_crates_for_the_recipe_that_earns_the_most_whatever_its_skill(self):
        self.assertEqual(self.debug()['short'], 15)                            # off: only the near recipe (CRATE-04a)
        self.push()
        d = self.debug()
        self.assertEqual(d['push'], {'target': '250370', 'short': 210})        # 240 asked, 30 held
        ask = self.plan()['favor:crate:248684']
        self.assertEqual(ask['cost'], 42 * 300 + 42 * 40 * 11)                 # 42 crates of 5 Favor, with their linen
        self.assertTrue(ask['always'])
        self.assertTrue(ask['paid'])
        self.assertIn('the Favor push, for Recipe: Best Elixir', ask['why'])
        chat = '\n'.join(self.s.pyev('fake.chat') or [])
        self.assertIn("Favor push on: saving 240 Merchant's Favor for Recipe: Best Elixir", chat)
        self.assertIn('it asks Alchemy 150', chat)
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'push')"),
                         {'on': True, 'name': 'Recipe: Best Elixir', 'favor': 240, 'short': 210})
        # its Favor is kept: the near recipe is not bought with it, and the tooltips say so
        self.assertIsNone(self.s.pyev(f"(function() local F; for m in NS.each() do if m.name == \"{FAVOR}\" then F = m end end "
                                      "return F.favorPick() end)()"))
        self.assertIn('The Favor push is saving 240 Favor for Recipe: Best Elixir',
                      self.s.pyev(f"NS.ask(\"{FAVOR}\", 'tip', '250367')"))
        # off again: as before
        self.push(False)
        self.assertEqual(self.debug()['short'], 15)
        self.assertIsNone(self.debug().get('push'))
        self.assertIn('Favor push off', '\n'.join(self.s.pyev('fake.chat') or []))
        self.healthy()


class FavorPushNothingSellsTests(HouseBase):
    prices = PRICES.replace("['250368'] = {600, 500, 500, 20, 5, 500, 1000}", "['250368'] = {600, 500, 500, 4, 2, 500, 1000}")

    def test_with_nothing_proven_to_sell_the_push_buys_nothing_and_says_why(self):
        self.s.run(f"NS.ask(\"{FAVOR}\", 'setPush', true)")
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.debug()['push'], {'target': False, 'short': 0})
        self.assertNotIn('favor:crate:248684', self.plan())
        chat = '\n'.join(self.s.pyev('fake.chat') or [])
        self.assertIn('none of your Alchemy Favor recipes makes something our scans saw sell', chat)
        self.assertIn('closest: Elixir of Testing 4 sales on 2 days; nothing is bought until one does (CRATE-25a)', chat)
        self.assertEqual(self.s.pyev(f"NS.ask(\"{FAVOR}\", 'push')"), {'on': True, 'short': 0})
        self.healthy()


# CRATE-25a: a character with no Favor craft; another of ours, an alchemist, would have a recipe to save for
OTHER = 'Corwin Ashgrove-CAMWOW US2 Realm 3 PvE'
NO_CRAFT_SAVED = SAVED.replace(
    'Professions = {v = 1, chars = {["' + ME + '"]', 'Professions = {v = 1, chars = {["' + OTHER + '"]').replace(
    '["Craft routes"] = {v = 1, account = {levelers = {Alchemy = "' + ME + '"}}}, ',
    '["Craft routes"] = {v = 1, account = {levelers = {Alchemy = "' + OTHER + '"}}}, '
    'Characters = {v = 1, chars = {["' + OTHER + '"] = {key = "' + OTHER + '", name = "Corwin Ashgrove", level = 25, '
    'side = "A", skills = {Alchemy = {rank = 60, max = 75}}}}}, ')


class FavorPushNoCraftTests(HouseBase):
    saved = NO_CRAFT_SAVED
    skills = '{}'

    def test_a_character_with_no_favor_craft_says_so_and_names_who_the_push_would_save_for(self):
        self.s.run(f"NS.ask(\"{FAVOR}\", 'setPush', true)")
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.debug()['push'], {'target': False, 'short': 0})
        self.assertNotIn('favor:crate:248684', self.plan())
        chat = '\n'.join(self.s.pyev('fake.chat') or [])
        self.assertIn("has no craft that Merchant's Favor recipes are for, so nothing is bought on it (CRATE-25a)", chat)
        self.assertIn('It would save for: Corwin Ashgrove (Recipe: Elixir of Testing); turn it on there.', chat)
        self.healthy()


if __name__ == '__main__':
    unittest.main()
