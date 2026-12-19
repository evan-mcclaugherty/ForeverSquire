"""Farming (squire/spec/farming.md): the farm log and each spot's measure (FARM-02, 03, 15, Q-LOOT-05..08), the spots for
gold ranked by measured gold an hour else the data's estimate (FARM-07..12), the pick (FARM-06, 13), the session
(FARM-04, 05, 28, 29) and what the plans need farmed, an hour at most (FARM-01, 17, 18, 20); Mob drops' estimates
(FARM-08, 09); the Drops plug's zones and nodes."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'FarmData', 'GatherData', 'GuideData', 'TaxiData', 'ItemList']
COPPER = ("fake.items[2770] = {'Copper Ore', 'l', 1, 5, 0, 'Trade Goods', 'Metal', 20, '', 0, 5}; "
          "fake.items[2835] = {'Rough Stone', 'l', 1, 5, 0, 'Trade Goods', 'Stone', 20, '', 0, 2}")
WANTS = '''
local _, FS = ...
FS.test = FS.test or {}
FS.test.wants = FS.test.wants or {}
local M = FS.module('Plan stub', {})
M:answer('farmWants', function(key) return FS.test.wants[key] or FS.test.wants.any end)
FS.test.want = function(w) FS.test.wants.any = w; M:announce('farmWants') end
FS.test.looted = {}
M:listen('Farming.looted', function(rec) table.insert(FS.test.looted, rec) end)
'''


class Base(SquireCase):
    skills = "{{'Mining', 50, 75}}"
    where = "fake.pos = {map = 1429, x = 0.207, y = 0.74}; fake.zone = 'Elwynn Forest'"
    ui = False
    stub = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=self.ui)
        if self.stub:
            self.s.module(WANTS, name='Plan stub')
        self.s.run(self.where + '; fake.skillLines = ' + self.skills + '; ' + COPPER)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def chat(self):
        return self.s.pyev('fake.chat') or []

    def loot_node(self, node='Copper Vein', items="{{id = 2770, name = 'Copper Ore', count = 2}}", spell=2575, money=0):
        s = self.s
        s.fire('UNIT_SPELLCAST_SENT', 'player', node, 'cast-1', spell)
        s.run("fake.lootGuid = 'GameObject-0-1-0-1-1731-0000AAAA'; fake.loot = " + items)
        s.fire('LOOT_OPENED')
        s.run(f'fake.me.money = fake.me.money + {money}; fake.loot = {{}}')
        s.fire('LOOT_CLOSED')

    def loot_mob(self, npc=3, name='Flesh Eater', level=23, spawn='0000ABCD', money=35,
                 items="{{id = 2589, name = 'Linen Cloth', count = 1}}"):
        s = self.s
        s.run(f"fake.units.target = {{name = '{name}', level = {level}, guid = 'Creature-0-1-0-1-{npc}-{spawn}'}}")
        s.fire('PLAYER_TARGET_CHANGED')
        s.run(f"fake.lootGuid = 'Creature-0-1-0-1-{npc}-{spawn}'; fake.loot = " + items)
        s.fire('LOOT_OPENED')
        s.run(f'fake.me.money = fake.me.money + {money}; fake.loot = {{}}')
        s.fire('LOOT_CLOSED')

    def needs(self, owner):
        return {x['key']: x['need'] for x in self.s.pyev('NS.needs.list()') or [] if x['owner'] == owner}


class DropsPlugTests(Base):
    def test_a_zone_names_its_map_and_a_node_its_skill(self):
        self.assertEqual(self.s.pyev("NS.ask('Drops', 'zone', 12)"), {'name': 'Elwynn Forest', 'map': 1429, 'l1': 1, 'l2': 10})
        tin = self.s.pyev("NS.ask('Drops', 'node', 'Tin Vein')")
        self.assertEqual((tin['kind'], tin['skill']), ('mine', 65))
        band = self.s.pyev("NS.ask('Drops', 'units', 19, 23)")
        self.assertTrue(band and all(19 <= u['l1'] and u['l2'] <= 23 for u in band))
        self.assertIsNone(self.s.ev("NS.ask('Drops', 'node', 'Atlantis Vein')"))


class LogTests(Base):
    stub = True

    def test_a_node_is_recorded_by_the_cast_that_opened_it(self):                         # Q-LOOT-06
        self.loot_node()
        spot = self.s.pyev("NS.ask('Farming', 'measured', 'mine:Copper Vein:Elwynn Forest')")
        self.assertEqual((spot['loots'], spot['items']['2770'], spot['map']), (1, 2, 1429))
        self.assertEqual(self.s.pyev('NS.test.looted')[-1]['kind'], 'mine')

    def test_coin_is_the_purse_difference_and_a_second_loot_is_the_skin(self):            # Q-LOOT-07, 08
        self.loot_mob(money=35)
        self.loot_mob(money=0, items="{{id = 2318, name = 'Light Leather', count = 1}}")
        spot = self.s.pyev("NS.ask('Farming', 'measured', 'mob:3:Elwynn Forest')")
        self.assertEqual((spot['coin'], spot['loots'], spot['skins']['2318']), (35, 1, 1))

    def test_loot_from_no_place_is_never_a_spot(self):                                     # FARM-15
        s = self.s
        s.run("fake.lootGuid = 'Item-0-1-0-1-6948-0000AAAA'; fake.loot = {{id = 2589, name = 'Linen Cloth', count = 1}}")
        s.fire('LOOT_OPENED')
        s.run('fake.loot = {}')
        s.fire('LOOT_CLOSED')
        self.assertEqual(s.pyev("NS.ask('Farming', 'debug')")['spots'], 0)

    def test_what_he_earned_replaces_the_estimate(self):                                   # FARM-03
        s = self.s
        estimate = [r for r in s.pyev("NS.ask('Farming', 'spots')") if r['kind'] == 'mob']
        self.assertTrue(estimate and all(r['estimate'] for r in estimate))
        mob = estimate[0]
        s.run(f"fake.zone = '{mob['zone']}'")
        for i in range(5):
            self.loot_mob(npc=mob['npc'], name=mob['name'], level=mob['level'], spawn=f'0000000{i}', money=500)
            s.advance(40, dt=1)
        rows = [r for r in s.pyev("NS.ask('Farming', 'spots')") if r['key'] == mob['key']]
        self.assertEqual(len(rows), 1)
        self.assertEqual(rows[0]['measured'], 'loot')
        self.assertNotIn('estimate', rows[0])


class SpotTests(Base):
    def test_mobs_stay_in_his_level_band_and_out_of_the_other_sides_lands(self):          # FARM-08, FARM-09
        rows = self.s.pyev("NS.ask('Mob drops', 'farmSpots', NS.game.me(), NS.ask('Farming', 'debug') and {level = 23, keepOut = {[14] = true, [215] = true, [85] = true, [130] = true, [17] = true}})")
        self.assertTrue(rows)
        self.assertTrue(all(r['level'] <= 23 for r in rows))
        self.assertFalse([r for r in rows if r['zone'] in ('Durotar', 'Mulgore', 'Tirisfal Glades', 'The Barrens')])

    def test_the_spots_are_ranked_by_gold_an_hour_over_the_trip(self):                    # FARM-07, 09, 12
        rows = self.s.pyev("NS.ask('Farming', 'spots')")
        scores = [r['score'] for r in rows]
        self.assertEqual(scores, sorted(scores, reverse=True))
        self.assertTrue(any(r['kind'] == 'mine' for r in rows))                           # his own ore too
        here = [r for r in rows if r['zone'] == 'Elwynn Forest']
        for r in here:
            self.assertTrue(r['here'])


class PickTests(Base):
    def pick_first(self):
        s = self.s
        s.ev("NS.ask('Farming', 'board')")
        spot = s.pyev("NS.ask('Farming', 'board').spots[1]")
        s.run(f"NS.bus.publish('Money board.pick', 'spot', '{spot['key']}')")
        s.frame(2)
        return spot

    def test_a_pick_is_his_own_errand_in_any_mode_and_the_step_in_farming(self):        # FARM-06, FARM-13
        s = self.s
        spot = self.pick_first()
        n = self.needs('Farming')['pick']
        self.assertEqual((n['urgency'], n['asked']), ('now', True))
        self.assertEqual(n['words'], 'Farm ' + spot['label'])
        self.assertEqual(s.pyev("NS.ask('Director', 'leading')")['id'], 'Farming:pick')    # it leads, even in No Mode
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.frame(2)
        self.assertNotIn('pick', self.needs('Farming'))
        rows = s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual(rows[0]['id'], 'Farming:pick')
        self.assertEqual(rows[0]['kind'], 'step')

    def test_without_a_pick_farming_suggests_and_never_leads_on_an_estimate(self):        # MONEY-16, trips on live checks
        s = self.s
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.frame(2)
        rows = [r for r in s.pyev("(NS.ask('Director', 'list'))") if r['kind'] == 'step']
        spot = [r for r in rows if r['key'] == 'suggest:spot'][0]
        self.assertTrue(spot['words'].startswith('Farm for gold: '))
        self.assertNotIn('place', spot)
        self.assertIn('an estimate', spot['why'])
        self.assertEqual(rows[-1]['words'], 'Open the Make Money board')
        s.run("NS.bus.publish('Director.pressed', 'Farming', 'suggest:spot')")
        s.frame(2)
        self.assertIsNotNone(s.pyev("NS.ask('Farming', 'pick')"))

    def test_stop_ends_the_session_and_the_pick(self):                                     # FARM-04a
        s = self.s
        self.pick_first()
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.run("NS.bus.publish('Money board.stop')")
        s.frame(2)
        self.assertIsNone(s.pyev("NS.ask('Farming', 'pick')"))

    def test_a_secret_is_checked_before_any_compare(self):                         # OTHER-14r (12-03)
        # Lenna's taint log: "An attempt to compare a secret value was blocked ... GamePlayer.lua:13 str()": the fake
        # game has no secrets, so the order is read in the source
        import re
        from pathlib import Path
        root = Path(__file__).resolve().parents[2] / 'AddOns' / 'ForeverSquire'
        found = 0
        for f in sorted(root.rglob('*.lua')):
            for line in f.read_text(encoding='utf-8').splitlines():
                m = re.match(r"\s*local function str\(v\)(.*)", line)
                if m and 'secret(v)' in m.group(1):
                    found += 1
                    body = m.group(1)
                    self.assertLess(body.index('secret(v)'), body.index("v ~= ''"), f.name)
        self.assertGreaterEqual(found, 2)
        farm = (root / 'Modes' / 'Farming.lua').read_text(encoding='utf-8')
        self.assertIn('target = FS.game.str(target)', farm)


class TownErrandTests(PickTests):
    """JOURNEY-19l (12-07, asked "Should Farming also stop putting town errands before the farm?": "yes farming should
    too"): in a town the farm row keeps the To do; the town's errands are the Quick button's."""
    where = "fake.pos = {map = 1453, x = 0.62, y = 0.72}; fake.zone = 'Stormwind City'"
    test_a_pick_is_his_own_errand_in_any_mode_and_the_step_in_farming = None
    test_without_a_pick_farming_suggests_and_never_leads_on_an_estimate = None
    test_stop_ends_the_session_and_the_pick = None
    test_a_secret_is_checked_before_any_compare = None

    def test_in_a_town_the_farm_keeps_the_to_do_and_errands_are_the_quick_buttons(self):
        s = self.s
        self.assertTrue(s.pyev("NS.ask('Travel', 'inTown')"))
        self.pick_first()
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.run("for m in NS.each() do if m.name == 'Vendor' then m:need('test', {words = 'Repair · Test Smith', "
              "urgency = 'soon', place = {map = 1453, x = 60, y = 70, name = 'Test Smith'}}) end end")
        s.advance(1)
        s.frame(3)
        farm = [r for r in s.pyev("(NS.ask('Director', 'list'))") if r['id'] == 'Farming:pick'][0]
        self.assertFalse(farm.get('wait'), farm)                               # no longer "the town's errands first"
        self.assertEqual(s.pyev("NS.ask('Director', 'leading')")['id'], 'Farming:pick')
        self.assertEqual((s.pyev("(select(3, NS.ask('Director', 'list')))") or {}).get('id'), 'Vendor:test')
        self.assertEqual(s.pyev('NS.errors'), [])


class SessionTests(Base):
    def pick_elwynn(self):
        # the board's Copper Vein spot (its zone is the one he loots in, out of a town)
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.s.run("NS.test = NS.test or {}; NS.test.r = nil; for _, r in ipairs(NS.ask('Farming', 'spots')) do "
                   "if r.name == 'Copper Vein' and not NS.test.r then NS.test.r = r end end")
        key, zone = self.s.ev('NS.test.r.key'), self.s.ev('NS.test.r.zone')
        self.s.run(f"fake.zone = '{zone}'")
        self.s.run(f"NS.bus.publish('Money board.pick', 'spot', '{key}')")
        self.s.frame(2)
        return key

    def test_the_first_loot_in_its_zone_starts_it_and_a_hearth_ends_it(self):            # FARM-29, FARM-05
        s = self.s
        key = self.pick_elwynn()
        self.loot_node(money=120)
        sess = s.pyev("NS.ask('Farming', 'session')")
        self.assertEqual((sess['key'], sess['coin'], sess['loot']['2770']), (key, 120, 2))
        self.assertIn('Farm session started with your first kill here.', self.chat()[-1])
        s.advance(60, dt=5)
        s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-2', 8690)
        self.assertIsNone(s.pyev("NS.ask('Farming', 'session')"))
        self.assertTrue(self.chat()[-1].startswith('|cff6fc3cdForeverSquire:|r Farm session ended (hearth): 1 min.'))

    def test_a_spots_sessions_measure_its_gold_an_hour(self):
        s = self.s
        key = self.pick_elwynn()
        self.loot_node(money=5000)
        s.advance(600, dt=10)
        self.assertIsNone(s.ev(f"NS.ask('Farming', 'rate', '{key}')"))                    # under 10 minutes: none yet
        s.run("NS.bus.publish('Money board.stop')")
        self.assertEqual(s.ev(f"NS.ask('Farming', 'rate', '{key}')"), s.ev(f"NS.ask('Farming', 'rate')"))
        rate = s.ev(f"NS.ask('Farming', 'rate', '{key}')")
        self.assertGreaterEqual(rate, 30000)                                              # 5000c + the ore in 10 min
        row = [r for r in s.pyev("NS.ask('Farming', 'spots')") if r['key'] == key][0]
        self.assertEqual((row['measured'], row['perHour']), ('session', rate))

    def test_the_step_shows_the_session(self):                                             # FARM-28
        s = self.s
        self.pick_elwynn()
        self.loot_node(money=120)
        s.frame(2)
        row = s.pyev("(NS.ask('Director', 'list'))")[0]
        self.assertTrue(row['words'].startswith('Farming 0 min: '))
        self.assertIn('Last: +2 Copper Ore, 1s 20c', row['why'])

    def test_a_session_kept_over_a_reload_that_was_a_logout_ends_there(self):            # FARM-05
        s = self.s
        self.pick_elwynn()
        self.loot_node(money=120)
        saved = s.logout()
        s2 = self.make(plugs=PLUGS, saved=saved)
        s2.run(self.where + '; fake.skillLines = ' + self.skills + '; fake.time = fake.time + 3600')
        s2.login()
        s2.advance(4)
        self.assertIsNone(s2.pyev("NS.ask('Farming', 'session')"))
        self.assertTrue(any('Farm session ended (logout)' in c for c in s2.pyev('fake.chat')))


class WantTests(Base):
    stub = True

    def test_an_ask_is_an_hour_of_its_quickest_way_at_most(self):                          # FARM-17
        s = self.s
        s.run("NS.test.want({{item = '2770', count = 500, why = 'Copper Bars'}})")
        w = s.pyev("NS.ask('Farming', 'wants')")[0]
        self.assertEqual((w['need'], w['count']), (500, 30))                              # Copper Vein: 20 nodes x 1.5 ore
        self.assertEqual(w['ways'][0]['text'], 'Mine Copper Vein in Elwynn Forest')

    def test_green_with_a_house_price_is_bought_never_farmed(self):                       # FARM-18
        s = self.s
        s.run("fake.items[2772] = {'Iron Ore', 'l', 2, 30, 0, 'Trade Goods', 'Metal', 20, '', 0, 150}; "
              "local real = NS.ask; NS.ask = function(m, a, ...) if m == 'House prices' and a == 'usual' then return 900 end "
              "return real(m, a, ...) end; NS.test.want({{item = '2772', count = 5}})")
        self.assertEqual(s.pyev("NS.ask('Farming', 'wants')"), [])

    def test_the_login_line_lists_them(self):                                              # FARM-25
        s = self.make(plugs=PLUGS)
        s.module(WANTS, name='Plan stub')
        s.run(self.where + '; fake.skillLines = ' + self.skills + '; ' + COPPER)
        s.run("NS.test.wants.any = {{item = '2770', count = 12}}")
        s.login()
        s.advance(4)
        self.assertIn('To gather or farm for your plans: 12 Copper Ore.', ' '.join(s.pyev('fake.chat')))


class CarriedTests(Base):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run("ForeverSquireDB = {imported = {Farming = {['log:farm'] = {"
                   "{at = 1, kind = 'mine', name = 'Copper Vein', npc = 1731, secs = 40, items = {{item = '2770', count = 2}}, "
                   "place = {map = 1429, x = 0.2, y = 0.75}}}}, "
                   "Gathering = {gatherSpots = {account = {at = 1, v = {herb = {[1429] = {Peacebloom = {91, 11}}}}}}}}}")
        self.s.run(self.where + '; fake.skillLines = ' + self.skills)
        self.s.login()
        self.s.advance(4)

    def test_arthasforever2s_farm_log_and_finds_are_taken_once(self):
        spot = self.s.pyev("NS.ask('Farming', 'measured', 'mine:Copper Vein:Elwynn Forest')")
        self.assertEqual((spot['loots'], spot['items']['2770'], spot['sx']), (1, 2, 20))
        self.assertEqual(self.s.pyev("ForeverSquireDB.modules.Gathering.account.found.herb[1429].Peacebloom"), [91, 11])


class TownRowTests(Base):
    def test_bags_full_in_the_field_leads_to_the_nearest_house(self):                 # FARM-56 (11-29)
        s = self.s
        s.run("NS.bus.publish('Director.mode', 'Farming')")
        s.run("fake.bags = {[0] = {size = 2, items = {[1] = {id = 2770, count = 20}, [2] = {id = 2835, count = 20}}}}")
        s.fire('BAG_UPDATE_DELAYED')
        s.advance(1)
        s.frame(2)
        s.run("local real = NS.ask; NS.ask = function(m, a, ...) if m == 'Characters' and a == 'free' then return 0 end "
              "return real(m, a, ...) end")
        steps = s.pyev("(NS.ask('Farming', 'steps'))") or []
        town = [r for r in steps if r.get('key') == 'town']
        self.assertTrue(town, steps)
        self.assertTrue(town[0]['words'].startswith('Bags full: to '), town[0]['words'])
        self.assertTrue(town[0]['place']['map'])
        s.run("NS.ask = (function(real) return function(m, a, ...) if m == 'Characters' and a == 'free' then return 3 end "
              "return real(m, a, ...) end end)(NS.ask)")
        steps = s.pyev("(NS.ask('Farming', 'steps'))") or []
        self.assertFalse([r for r in steps if r.get('key') == 'town'])               # room again: no trip


class FormPickTests(Base):
    skills = "{{'Herbalism', 50, 75}}"

    def test_a_herb_picked_under_another_spell_name_counts(self):                       # 11-29, Idlewood in form
        s = self.s
        self.loot_node(node='Peacebloom', spell=999999, items="{{id = 2447, name = 'Peacebloom', count = 2}}")
        spots = s.pyev("ForeverSquireDB.modules.Farming.account.spots") or {}
        self.assertTrue(any(k.startswith('herb:Peacebloom:') for k in spots), list(spots))
        self.assertTrue(any('Peacebloom' in c for c in s.pyev("NS.ask('Farming', 'castNames')") or []))


if __name__ == '__main__':
    unittest.main()
