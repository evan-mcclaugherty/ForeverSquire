"""World (Plugs/GuideData.lua; squire/spec/data-plugs.md): what he meets is recorded where he meets it and wins over the
data (DATA-06), placed vendors never (DATA-07), an NPC's mail window is no mailbox and /fsnothere forgets (DATA-08), a
trade camp's bank only on its day (DATA-08b), a vendor he read is its own list and only his side's count (DATA-09,
09a), a guide price only on his continent (DATA-12), Forever's own bankers and auctioneers (DATA-19), and his vendor
rate measured, never assumed (11-29)."""
import unittest

from harness import SquireCase

PLUGS = ['GuideData', 'QuestieData']
GOLDSHIRE = "fake.pos = {map = 1429, x = 0.4182, y = 0.6716}; fake.zone = 'Elwynn Forest'; fake.sub = 'Goldshire'"
# Tharynn Bouden's (66) guide list at a 5% discount: Weak Flux 100c, Copper Rod 124c, Shadow Oil recipe 400c, and a lot
THARYNN = ("{{id = 2880, name = 'Weak Flux', price = 95, lot = 1}, {id = 6217, name = 'Copper Rod', price = 118, lot = 1}, "
           "{id = 6328, name = 'Recipe', price = 380, lot = 1}, {id = 2678, name = 'Mild Spices', price = 10, lot = 5}}")
# a vendor's guide list at a rate, as the merchant window would show it
GOODS_AT = '''
function goodsAt(npc, rate)
    local out = {}
    for _, it in ipairs(NS.GuideData.vendors[npc]) do
        local p = it > 0 and NS.GuideData.prices[it]
        if p then out[#out + 1] = {id = it, name = 'item ' .. it, price = math.floor(p[1] * rate + 0.5), lot = p[2] or 1} end
    end
    return out
end
'''


class Base(SquireCase):
    before = GOLDSHIRE

    def setUp(self):
        self.s = self.make(plugs=PLUGS, before=self.before)
        self.s.run(GOODS_AT)
        self.s.login()
        self.s.advance(1)

    def ask(self, *args):
        lua = ', '.join(repr(a) if isinstance(a, str) else str(a) for a in args)
        return self.s.pyev(f"(NS.ask('World', {lua}))")

    def open_vendor(self, npc, name, goods, repair=False):
        s = self.s
        s.run(f"fake.merchant = {goods}; fake.repair = {'{cost = 0, can = true}' if repair else 'nil'}; "
              f"fake.windows.merchant = true; fake.npc({npc}, '{name}')")
        s.fire('MERCHANT_SHOW')
        s.advance(1)
        s.run('fake.windows.merchant = false; fake.units.npc = nil')
        s.fire('MERCHANT_CLOSED')

    def at(self, x, y, map_id=1429, sub='Goldshire'):
        self.s.run(f"fake.pos = {{map = {map_id}, x = {x}, y = {y}}}; fake.sub = '{sub}'")

    def mailbox(self, npc=None, name=None):
        self.s.run(f"fake.npc({npc}, '{name}')" if npc else 'fake.units.npc = nil')
        self.s.fire('MAIL_SHOW')
        self.s.run('fake.units.npc = nil')
        self.s.fire('MAIL_CLOSED')

    def mets(self, kind):
        return [p for p in self.ask('places', kind) or [] if isinstance(p, dict) and p.get('from') == 'met']


class RecordTests(Base):
    def test_a_vendor_read_is_kept_with_unit_prices_where_he_stood(self):
        self.open_vendor(66, 'Tharynn Bouden', THARYNN)
        items = self.ask('sells', 66)
        self.assertEqual((items['2678']['price'], items['2678']['lotPrice'], items['2678']['lot']), (2, 10, 5))   # a unit's
        self.assertEqual(items['2880']['price'], 95)
        n = self.ask('npc', 66)
        self.assertEqual((n['from'], round(n['x'], 2), round(n['y'], 2)), ('met', 41.82, 67.16))
        self.assertEqual(self.ask('vendorsOf', 2880)[0], 66)
        p = self.ask('vendorPrice', 2880)
        self.assertEqual((p['unit'], p['from'], p['npc']), (95, 'met', 66))

    def test_a_placed_vendor_is_never_recorded(self):
        self.open_vendor(99001, 'Reagent Bot', THARYNN)
        self.assertIsNone(self.ask('sells', 99001))
        self.assertIsNone(self.ask('npc', 99001))

    def test_a_crafted_station_by_its_item_name_is_never_recorded(self):
        s = self.make(plugs=PLUGS, before=GOLDSHIRE)
        s.module("local _, FS = ...; FS.module('Item data', {}):answer('idByName', function(n) if n == 'Goblin Supply Crate' then return 5555 end end); "
                 "FS.module('Recipe data', {}):answer('madeBy', function(id) if id == 5555 then return {{spell = 1}} end end)")
        s.login()
        s.run("fake.merchant = {{id = 2880, name = 'Weak Flux', price = 95, lot = 1}}; fake.windows.merchant = true; "
              "fake.npc(99002, 'Goblin Supply Crate')")
        s.fire('MERCHANT_SHOW')
        s.advance(1)
        self.assertIsNone(s.pyev("NS.ask('World', 'sells', 99002)"))

    def test_a_mailbox_opened_is_recorded_and_an_npcs_mail_window_never(self):
        self.at(0.30, 0.50)
        self.mailbox()
        mine = self.mets('mailbox')
        self.assertEqual(len(mine), 1)
        self.assertEqual((round(mine[0]['x']), round(mine[0]['y']), mine[0]['side']), (30, 50, 'A'))
        self.assertEqual(self.ask('places', 'mailbox')[0]['from'], 'met')                # his first
        self.at(0.60, 0.50)
        self.mailbox(256390, 'Marcy Baker')                                               # Q-MAIL-16
        self.assertEqual(len(self.mets('mailbox')), 1)
        self.at(0.3001, 0.5001)
        self.mailbox()                                                                    # the same box: one record
        self.assertEqual(len(self.mets('mailbox')), 1)

    def test_a_bank_and_his_house_are_recorded_by_their_npc_and_a_neutral_house_never(self):
        s = self.s
        s.run("fake.npc(2455, 'Olivia Burnside')")
        s.fire('BANKFRAME_OPENED')
        self.assertEqual(self.ask('places', 'bank')[0], 2455)
        self.assertEqual(self.ask('npc', 2455)['from'], 'met')
        s.run("fake.openHouse('Auctioneer Kresky')")                                     # AH-63: neutral, never his
        s.advance(1)
        s.run('fake.closeHouse()')
        self.assertEqual(self.ask('met', 'house'), [])
        s.run("fake.openHouse('Auctioneer Fitch')")
        s.advance(1)
        s.run('fake.closeHouse()')
        self.assertEqual([p['npc'] for p in self.ask('met', 'house')], [8719])
        self.assertEqual(self.ask('places', 'house')[0], 8719)

    def test_a_flight_master_is_kept_with_its_point_and_a_trainer_where_he_stands(self):
        s = self.s
        s.run("fake.taxi = {{'Goldshire, Elwynn', 'CURRENT'}}; fake.npc(300100, 'Wings Westwind')")
        s.fire('TAXIMAP_OPENED')
        s.advance(1)
        self.assertEqual(self.ask('places', 'flight')[0], 300100)
        self.assertEqual(self.ask('npc', 300100)['name'], 'Wings Westwind')
        node = s.ev("(function() for _, p in ipairs(ForeverSquireDB and NS.ask('World', 'met', 'flight') or {}) do return p.npc end end)()")
        self.assertEqual(node, 300100)
        s.run("fake.taxi = nil; fake.npc(300101, 'Teacher Newman')")
        s.fire('TRAINER_SHOW')
        self.assertEqual(self.ask('npc', 300101)['from'], 'met')
        self.assertIn(300101, [t['npc'] for t in self.ask('met', 'trainer')])


class CampTests(Base):
    before = ("fake.maps[1433] = {0, -10000, -2500, -9000, -1000}; fake.pos = {map = 1433, x = 0.0969, y = 0.7211}; "
              "fake.zone = 'Redridge Mountains'; fake.sub = 'Three Corners'")

    def bank(self):
        self.s.run("fake.npc(300200, 'Camp Banker')")
        self.s.fire('BANKFRAME_OPENED')
        self.s.run('fake.units.npc = nil')

    def test_a_camp_bank_counts_only_on_the_day_it_was_seen(self):
        self.bank()
        self.assertTrue(self.ask('campToday', 'bank'))
        self.assertIn(300200, self.ask('places', 'bank'))
        self.s.run('fake.time = fake.time + 86400')                                       # the next day
        self.assertFalse(self.ask('campToday', 'bank'))
        self.assertNotIn(300200, self.ask('places', 'bank'))
        self.assertFalse(any(p.get('npc') == 300200 for p in self.ask('spots', 'bank')))
        self.bank()                                                                       # seen again: today's
        self.assertIn(300200, self.ask('places', 'bank'))

    def test_every_sighting_is_kept_one_a_half_hour(self):
        self.bank()
        self.s.run('fake.time = fake.time + 60')
        self.bank()
        self.s.run('fake.time = fake.time + 1900')
        self.bank()
        camps = self.ask('debug')['camps']
        self.assertEqual(len(camps), 1)
        self.assertIn('2 sightings', camps[0])
        self.assertIn('today', camps[0])


class NotHereTests(Base):
    before = "fake.pos = {map = 1429, x = 0.4292, y = 0.6552}; fake.zone = 'Elwynn Forest'; fake.sub = 'Goldshire'"

    def near_here(self):
        return [p for p in self.ask('places', 'mailbox') if p['map'] == 1429 and abs(p['x'] - 42.92) < 1 and abs(p['y'] - 65.52) < 1]

    def test_nothere_forgets_what_was_recorded_and_passes_the_data_until_he_opens_one_again(self):
        self.assertEqual([p['from'] for p in self.near_here()], ['QuestieDB'])          # Goldshire's, QUEST-05b
        self.mailbox()
        self.assertEqual([p['from'] for p in self.near_here()], ['met'])                 # his wins, one box
        self.s.run("SlashCmdList.FOREVERSQUIRE_FSNOTHERE('')")
        self.assertEqual(self.near_here(), [])
        self.assertIn('Forgot the mailbox', self.s.pyev('fake.chat')[-1])
        self.mailbox()
        self.assertEqual([p['from'] for p in self.near_here()], ['met'])                 # a mailbox here again
        self.assertEqual(self.ask('debug')['notHere'], 1)                                # no bank or house still


class GuideTests(Base):
    before = GOLDSHIRE + '; fake.maps[1440] = {1, 0, 0, 3000, 3000}'

    def test_a_vendor_he_read_is_offered_only_for_what_its_own_list_holds(self):
        self.assertIn(66, self.ask('vendorsOf', 2320))                                    # the guide's Coarse Thread
        self.open_vendor(66, 'Tharynn Bouden', THARYNN)                                   # its list lacks it
        self.assertNotIn(66, self.ask('vendorsOf', 2320))
        self.assertIn(66, self.ask('vendorsOf', 2880))

    def test_a_repairer_he_read_that_does_not_repair_is_passed(self):
        self.assertIn(54, self.ask('places', 'repair'))
        self.open_vendor(54, 'Corina Steele', '{}')
        self.open_vendor(54, 'Corina Steele', "goodsAt(54, 1)")
        self.assertNotIn(54, self.ask('places', 'repair'))
        self.open_vendor(54, 'Corina Steele', "goodsAt(54, 1)", repair=True)
        self.assertEqual(self.ask('places', 'repair')[0], 54)
        self.assertEqual(self.ask('spots', 'repair')[0]['id'], 54)

    def test_the_other_factions_vendors_never_count(self):
        self.assertIsNone(self.ask('vendorsOf', 1835))                                    # sold by the Horde only
        self.assertIsNone(self.ask('vendorPrice', 1835))

    def test_a_guide_price_counts_only_on_his_continent(self):
        self.assertIsNone(self.ask('vendorPrice', 7361))                                  # sold only in Ashenvale
        self.assertIsNotNone(self.ask('vendorPrice', 2488))
        self.s.run("fake.pos = {map = 1440, x = 0.2, y = 0.6}; fake.zone = 'Ashenvale'; fake.sub = ''")
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        p = self.ask('vendorPrice', 7361)
        self.assertEqual(p['from'], 'guide')
        self.assertEqual(p['unit'], self.s.ev('NS.GuideData.prices[7361][1]'))

    def test_forevers_own_bankers_are_banks_and_a_neutral_house_never_his(self):
        self.assertIn(257036, self.ask('places', 'bank'))                                 # Baelann Favorbreeze, Valanaar
        houses = self.ask('places', 'house')
        self.assertNotIn(257037, houses)                                                  # Zelena Favorbreeze: neutral
        self.assertNotIn(9858, houses)                                                    # Kresky, Booty Bay
        self.assertIn(8719, houses)
        banks = [r['name'] for r in self.ask('find', 'bank')]
        self.assertIn('Baelann Favorbreeze', banks)

    def test_find_matches_questiedb_titles(self):
        found = self.s.pyev("NS.ask('Quest data', 'find', 'shaman trainer')")
        self.assertIn('Ingrid Dunwald', [r['name'] for r in found])


class FoodTests(Base):                                                            # OTHER-11y (12-03)
    def setUp(self):
        self.s = self.make(plugs=PLUGS + ['ItemList'], before=GOLDSHIRE)
        self.s.run(GOODS_AT)
        self.s.run("fake.items[990001] = {'Forever Biscuit', 'item:990001', 1, 5, 1, 'Consumable', 'Food & Drink', 20, "
                   "'', 134400, 1, 0, 5}; C_Item.IsItemDataCachedByID = function() return false end")
        self.s.login()
        self.s.advance(1)

    def test_the_food_sold_reads_the_item_list_and_asks_the_game_once_for_what_it_lacks(self):
        # "why is ironforge so bad?": every item a vendor of his side sells (1,419) was asked of the game to find the food
        self.open_vendor(990002, 'Forever Baker', "{{id = 4540, name = 'Tough Hunk of Bread', price = 25, lot = 1}, "
                         "{id = 990001, name = 'Forever Biscuit', price = 30, lot = 1}}")
        self.s.run("ASKED = {}; local og = GetItemInfo; GetItemInfo = function(x, ...) ASKED[#ASKED + 1] = tostring(x); return og(x, ...) end; local oc = C_Item.GetItemInfo; if oc then C_Item.GetItemInfo = function(x, ...) ASKED[#ASKED + 1] = tostring(x); return oc(x, ...) end end; local orq = C_Item.RequestLoadItemDataByID; C_Item.RequestLoadItemDataByID = function(x, ...) ASKED[#ASKED + 1] = tostring(x); if orq then return orq(x, ...) end end")
        food = self.ask('foodSold')
        self.assertIn(4540, food)                                                         # the list's row says it
        self.assertIn(990001, food)                                                       # Forever's own: the game's
        self.s.run("ASKED = {}")
        self.assertIsNotNone(self.s.pyev("(NS.ask('Item data', 'lean', 4540))"))
        self.assertEqual(self.s.pyev('ASKED') or [], [])                               # never loaded
        self.s.pyev("(NS.ask('Item data', 'lean', 990001))")
        self.assertIn('990001', self.s.pyev('ASKED') or [])                   # the list lacks it
        kept = self.s.pyev("(function() for m in NS.each() do if m.name == 'World' then return m:saved().foodOf end end end)()")
        self.assertEqual(kept, {'990001': 1})                                             # never asked again


class RateTests(Base):
    def test_his_rate_is_measured_at_a_vendor_and_the_guides_prices_follow_it(self):
        self.assertIsNone(self.ask('rate'))
        self.assertEqual(self.ask('vendorPrice', 2488)['unit'], 536)                      # not measured: the list price
        self.open_vendor(66, 'Tharynn Bouden', THARYNN)
        self.assertEqual(self.ask('rate'), 0.95)
        self.assertIn('5.0%', self.ask('debug')['discount'])
        p = self.ask('vendorPrice', 2488)                                                 # Corina's, never read
        self.assertEqual((p['unit'], p['base'], p['rate'], p['from']), (509, 536, 0.95, 'guide'))
        self.assertEqual(self.ask('sells', 54)['2488']['price'], 509)
        self.assertEqual(self.ask('priceAt', 54, 2488), 509)
        self.assertEqual(self.ask('priceAt', 66, 2880), 95)                               # as he read it
        self.assertIsNone(self.ask('priceAt', 66, 2320))                                  # his read lacks it

    def test_a_faction_vendor_is_left_out_of_his_rate(self):
        self.open_vendor(300300, 'Quartermaster', "{{id = 20115, name = 'x', price = 33366, lot = 1}, "
                                                    "{id = 2880, name = 'Weak Flux', price = 80, lot = 1}}")
        self.assertIsNone(self.ask('rate'))
        self.assertIn('a faction vendor', self.ask('debug')['rateReads'][0])

    def test_a_read_made_at_another_rate_is_scaled_to_his_rate_today(self):
        self.open_vendor(66, 'Tharynn Bouden', THARYNN)                                   # 5% off
        for npc, name in ((54, 'Corina Steele'), (74, 'Kurran Steele'), (78, 'Janos Hammerknuckle')):
            self.open_vendor(npc, name, f'goodsAt({npc}, 0.9)')                           # the discount rose to 10%
        rate = self.ask('rate')
        self.assertAlmostEqual(rate, 0.9, places=2)
        want = int(95 * rate / 0.95 + 0.5)                                                # 95 read at 0.95, at 0.90 now
        self.assertEqual(want, 90)
        self.assertEqual(self.ask('vendorPrice', 2880)['unit'], want)
        self.assertEqual(self.ask('sells', 66)['2880']['price'], want)

    def test_the_rate_is_each_characters_own(self):
        self.open_vendor(66, 'Tharynn Bouden', THARYNN)
        me = self.s.ev('NS.game.me()')
        self.assertEqual(self.s.ev(f"NS.ask('World', 'rate', '{me}')"), 0.95)
        self.assertIsNone(self.s.ev("NS.ask('World', 'rate', 'Someone Else-Realm')"))


class SavedTests(Base):
    def test_what_he_met_survives_a_reload_and_a_late_import_keeps_it(self):
        self.open_vendor(66, 'Tharynn Bouden', THARYNN)
        self.at(0.30, 0.50)
        self.mailbox()
        saved = self.s.logout()
        s = self.make(plugs=PLUGS, saved=saved, before=GOLDSHIRE)
        s.run("NS.imported = {stamp = 7, buckets = {World = {vendor = {[66] = {at = 1, src = 'import', v = {name = 'Old', "
              "items = {['2320'] = {price = 10}}}}, [54] = {at = 1, src = 'import', v = {name = 'Corina Steele', "
              "place = {map = 1429, x = 0.415, y = 0.659}, items = {['2488'] = {price = 509}}}}}}}}")
        s.login()
        self.assertEqual(s.pyev("NS.ask('World', 'npc', 66)")['name'], 'Tharynn Bouden')      # his newer read wins
        self.assertIn('2880', s.pyev("(NS.ask('World', 'sells', 66))"))
        self.assertEqual(s.pyev("NS.ask('World', 'npc', 54)")['from'], 'met')                  # the import's own
        mine = [p for p in s.pyev("NS.ask('World', 'places', 'mailbox')") if p.get('from') == 'met']
        self.assertEqual(len(mine), 1)
        self.assertEqual(s.ev("NS.ask('World', 'rate')"), 0.95)


class TownTests(Base):
    before = "fake.pos = {map = 1429, x = 0.85, y = 0.75}; fake.zone = 'Elwynn Forest'; fake.sub = ''"     # east Elwynn: no town

    def test_a_mailbox_he_opened_makes_a_town_at_once(self):
        self.assertFalse(self.s.ev("NS.ask('Travel', 'inTown')"))
        self.mailbox()
        self.assertTrue(self.s.ev("NS.ask('Travel', 'inTown')"))
        self.s.run("SlashCmdList.FOREVERSQUIRE_FSNOTHERE('')")                            # DATA-08: and unmakes it
        self.assertFalse(self.s.ev("NS.ask('Travel', 'inTown')"))

    def test_a_bank_he_opened_without_its_npc_still_counts_for_the_town(self):
        self.s.run('fake.units.npc = nil')
        self.s.fire('BANKFRAME_OPENED')
        spots = [p for p in self.ask('spots', 'bank') if p['from'] == 'met']
        self.assertEqual(len(spots), 1)
        self.assertTrue(self.s.ev("NS.ask('Travel', 'inTown')"))


class RepairRowTests(Base):
    before = GOLDSHIRE + '; fake.equip = {[5] = {id = 25}}'

    def test_the_repair_row_never_names_a_repairer_he_read_that_does_not_repair(self):
        self.open_vendor(54, 'Corina Steele', 'goodsAt(54, 1)')                           # no repair
        s = self.s
        s.run("GetInventoryItemDurability = function(slot) if slot == 5 then return 20, 100 end end")
        s.fire('UPDATE_INVENTORY_DURABILITY')
        s.advance(2)
        s.frame(2)
        rows = [n['need'] for n in s.pyev('NS.needs.list()') or [] if n['owner'] == 'Vendor' and n['key'] == 'repair']
        self.assertTrue(rows)
        self.assertNotEqual(rows[0]['place']['npc'], 54)


if __name__ == '__main__':
    unittest.main()
