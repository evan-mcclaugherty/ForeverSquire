"""Stutters.

11-28, his first session: after a login 1,500 items arrived and every one made the gear weigh everything again
(77 times); a craft-route build asked the same prices ~26,000 times.

11-29, his 03:11 freeze in Stormwind: the price search asked the item data about each of the feed's 55,871 keys, which
asked the client to load every item it had not (64 item loads a frame for 15 s), and gear weighed again every few
seconds while they came.
"""
import unittest

from harness import SquireCase

ROBE = "{'%s', 'l', 2, 25, 22, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 900, 4, 1}"


def gear_changes(s):
    return sum(1 for name, _ in s.said() if name == 'Gear.changed')


class ItemBurstTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.login()
        self.s.advance(5)

    def test_items_gear_never_asked_for_change_nothing(self):
        before = gear_changes(self.s)
        for i in range(100):                      # the house, other addons: 100 items over 3 seconds
            self.s.fire('GET_ITEM_INFO_RECEIVED', 2000 + i, True)
            self.s.fire('ITEM_DATA_LOAD_RESULT', 2000 + i, True)
            self.s.advance(0.03, dt=0.03)
        self.s.advance(5)
        self.assertEqual(gear_changes(self.s), before)

    def hold_unloaded(self, ids):
        """Pieces in his bags the client has not loaded: gear waits for them."""
        self.s.run('fake.bags = {[0] = {size = 16, items = {' +
                   ', '.join('[%d] = {id = %d, count = 1}' % (i + 1, x) for i, x in enumerate(ids)) + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)

    def test_its_own_items_weigh_once_they_settle(self):
        ids = list(range(3000, 3010))
        self.hold_unloaded(ids)
        before = gear_changes(self.s)
        for x in ids:                             # they arrive over a second and a half
            self.s.run('fake.items[%d] = %s' % (x, ROBE % ('Robe %d' % x)))
            self.s.fire('GET_ITEM_INFO_RECEIVED', x, True)
            self.s.advance(0.15, dt=0.05)
        self.s.advance(5)
        self.assertGreaterEqual(gear_changes(self.s) - before, 1)
        self.assertLessEqual(gear_changes(self.s) - before, 2)

    def test_a_long_burst_of_its_own_still_weighs_every_few_seconds(self):
        ids = list(range(4000, 4016))
        self.hold_unloaded(ids)
        before = gear_changes(self.s)
        for x in ids:                             # one every 0.75 s for 12 seconds
            self.s.run('fake.items[%d] = %s' % (x, ROBE % ('Robe %d' % x)))
            self.s.fire('GET_ITEM_INFO_RECEIVED', x, True)
            self.s.advance(0.75, dt=0.05)
        mid = gear_changes(self.s) - before
        self.assertGreaterEqual(mid, 1)           # not held back for the whole burst
        self.assertLessEqual(mid, 4)


FEED = ("NS.PriceData = {fields = {'ref', 'qty', 'at', 'cls'}, markets = {[NS.game.market()] = {"
        "['101'] = {3000, 2, 1, 4}, ['120'] = {500, 1, 1, 2}, ['2589'] = {10, 40, 1, 7}, ['777'] = {50, 1, 1, false}}}}; "
        "NS.dataStamps = NS.dataStamps or {}; NS.dataStamps['PriceData.lua'] = 'test feed'")


class PriceKeysTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=['ItemList', 'PriceData'])
        self.s.login()
        self.s.advance(2)
        self.s.run('ASKED = {}; C_Item.RequestLoadItemDataByID = function(id) ASKED[#ASKED + 1] = id end')
        self.s.run(FEED)

    def keys(self, cls):
        return self.s.pyev("(NS.ask('Prices', 'keys', %s))" % cls)

    def test_the_classes_come_from_the_feed_and_no_item_is_asked_for(self):
        self.assertIs(self.keys(4), False)                     # being built: asked again in a moment
        self.s.frame(3)
        self.assertEqual(sorted(self.keys(4)), ['101', '777'])  # 777 has no class: in every class
        self.assertEqual(sorted(self.keys(2)), ['120', '777'])
        self.assertEqual(sorted(self.keys('nil')), ['101', '120', '2589', '777'])
        self.assertEqual(self.s.pyev('ASKED') or [], [])
        self.assertIn('Prices.indexed', [n for n, _ in self.s.said()])

    def test_a_new_feed_is_built_again(self):
        self.keys(4)
        self.s.frame(3)
        self.s.run("NS.PriceData.markets[NS.game.market()]['130'] = {200, 1, 1, 4}; "
                   "NS.dataStamps['PriceData.lua'] = 'newer feed'")
        self.assertIs(self.keys(4), False)
        self.s.frame(3)
        self.assertEqual(sorted(self.keys(4)), ['101', '130', '777'])

    def test_fields_are_plain_values(self):
        self.assertEqual(list(self.s.lua.eval("NS.ask('Prices', 'fields', '101', nil, 'qty', 'at', 'cls')")), [2, 1, 4])
        self.assertIsNone(self.s.ev("NS.ask('Prices', 'fields', '999', nil, 'qty')"))


class RouteLookupTests(SquireCase):
    def test_prices_are_live_outside_a_build(self):
        s = self.make()
        s.login()
        s.advance(5)
        self.assertIsNone(s.ev("NS.ask('Craft routes', 'debug') and nil"))
        # the lookups are only kept while a build runs
        s.run("NS.bus.publish('Characters.profSkills')")
        s.advance(10)
        self.assertEqual(s.pyev('NS.errors') or [], [])


SLOW = """
local _, FS = ...
local M = FS.module('Slow test', {})
M:listen('Test.slow', function() FS.testSlow(60) end)
M:listen('Test.quick', function() FS.testSlow(2) end)
M:listen('Test.slowGc', function() FS.testSlow(60); FS.testFreed = true end)
"""


class SlowFrameTests(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.run('NS.testSlow = function(ms) fake.ms = fake.ms + ms end')
        self.s.module(SLOW, name='slow test')
        self.s.login()
        self.s.advance(2)
        self.s.run('NS.slowFrames = {}')

    def test_a_slow_frame_is_kept_with_what_took_the_time(self):
        self.s.run("NS.bus.publish('Test.quick')")
        self.s.frame(2)
        self.assertEqual(self.s.pyev('NS.slowFrames') or [], [])
        self.s.run("NS.bus.publish('Test.slow')")
        self.s.frame(2)
        frames = self.s.pyev('NS.slowFrames')
        self.assertEqual(len(frames), 1)
        self.assertGreaterEqual(frames[0]['ms'], 60)
        self.assertEqual(frames[0]['top'][0]['what'], 'Slow test | Test.slow')

    def test_a_frame_where_memory_fell_says_a_collection_ran(self):
        # OTHER-11aa (12-05): Lua's memory fell inside the call: a collection step ran there
        self.s.run("local og = NS.game.memKb; NS.game.memKb = function() local v = og(); if NS.testFreed then "
                   "NS.testFreed = false; return v - 500 end; return v end")
        self.s.run("NS.bus.publish('Test.slow')")
        self.s.frame(2)
        self.assertNotIn('gc', self.s.pyev('NS.slowFrames')[0])
        self.s.run("NS.bus.publish('Test.slowGc')")
        self.s.frame(2)
        f = self.s.pyev('NS.slowFrames')[-1]
        self.assertEqual(f['gc'], 1)
        self.assertEqual(f['top'][0]['gc'], 1)

    def test_send_debug_carries_them_across_the_reload(self):
        self.s.run("NS.bus.publish('Test.slow')")
        self.s.frame(2)
        self.assertEqual(len(self.s.pyev('NS.debug.report().slowFrames')), 1)
        saved = self.s.logout()
        s2 = self.make(saved=saved)
        s2.login()
        s2.advance(1)
        kept = s2.pyev('NS.debug.report().slowFrames')
        self.assertEqual(len(kept), 1)
        self.assertEqual(kept[0]['top'][0]['what'], 'Slow test | Test.slow')


TIDWELL = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
CARRIED = ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {"
           "identity = {['" + TIDWELL + "'] = {at = 1, v = {name = 'Corwin Tidwell', level = 22, class = 'WARRIOR', faction = 'Alliance'}}}}}}")


class FatesKeptTests(SquireCase):
    """OTHER-11f (11-30 later, "town is extremely choppy"; "the game is unplayable"): every stack's fate (50 ms in his game)
    was worked out again after anything at all was said: a step in a town, the town's edge, a hover on an item."""
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.module(CARRIED, name='Data/Import.lua')
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}}}}; "
                   "fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        self.s.login()
        self.s.advance(5)
        self.s.frame(5)
        self.s.run("NS.test = {sells = 0, wants = {}}; local a = NS.ask; NS.ask = function(m, k, ...) "
                   "if k == 'sells' then NS.test.sells = NS.test.sells + 1 end return a(m, k, ...) end")

    def test_the_fates_stand_until_something_they_read_changes(self):
        self.s.pyev("NS.ask('Bags', 'fates')")                                   # worked out (or kept from the login)
        n = self.s.ev('NS.test.sells')
        for x in ('0.601', '0.602', '0.603'):                                    # steps in a town, things said
            self.s.run(f"fake.pos = {{map = 1453, x = {x}, y = 0.6}}")
            self.s.fire('ZONE_CHANGED')
            self.s.frame(2)
            self.s.pyev("NS.ask('Bags', 'fates')")
        self.assertEqual(self.s.ev('NS.test.sells'), n)                         # not worked out again
        self.s.run("fake.bags[0].items[2] = {id = 2589, count = 5}")
        self.s.fire('BAG_UPDATE_DELAYED')                                          # the bags move: again
        self.s.advance(1)
        self.s.frame(3)
        fates = self.s.pyev("NS.ask('Bags', 'fates')")
        self.assertGreater(self.s.ev('NS.test.sells'), n)
        self.assertEqual(len([f for f in fates if f['item'] == '2589']), 2)

    def test_the_fates_are_never_older_than_ten_seconds(self):
        self.s.pyev("NS.ask('Bags', 'fates')")
        n = self.s.ev('NS.test.sells')
        self.s.advance(11)
        self.s.pyev("NS.ask('Bags', 'fates')")
        self.assertGreater(self.s.ev('NS.test.sells'), n)

    def test_another_characters_claims_stand_while_his_bags_move(self):
        # at a vendor each sale worked the five others out again, and his own bag read waited 4.5 s behind them
        self.s.run("NS.test.tidwell = 0; local a = NS.ask; NS.ask = function(m, k, key, ...) "
                   "if k == 'claims' and key == '" + TIDWELL + "' then NS.test.tidwell = NS.test.tidwell + 1 end "
                   "return a(m, k, key, ...) end")
        self.s.pyev("NS.ask('Bags', 'wants', '" + TIDWELL + "')")
        self.s.advance(1)
        self.s.frame(60)                                                           # Tidwell's first, in the background
        first = self.s.ev('NS.test.tidwell')
        self.assertGreater(first, 0)
        self.s.run("fake.bags[0].items[2] = {id = 2589, count = 5}")
        self.s.fire('BAG_UPDATE_DELAYED')                                          # his bags move
        self.s.advance(2)
        self.s.frame(5)
        self.s.pyev("NS.ask('Bags', 'wants', '" + TIDWELL + "')")
        self.s.frame(60)
        self.assertEqual(self.s.ev('NS.test.tidwell'), first)                        # Tidwell's stand
        self.s.advance(31)
        self.s.pyev("NS.ask('Bags', 'wants', '" + TIDWELL + "')")
        self.s.frame(60)
        self.assertGreater(self.s.ev('NS.test.tidwell'), first)                      # 30 s on: worked out again


class TownSaidOnceTests(SquireCase):
    """OTHER-11f (11-30 later): a sub-zone or a door in a town said 'Travel.town' again, and every town planner listening
    (Selling, Mail, Bank, Crafting, the gold plan...) worked itself out again."""
    def test_a_door_or_a_district_says_nothing_of_the_town(self):
        s = self.make(plugs=['ItemList'])
        s.run("fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        s.login()
        s.advance(5)
        s.frame(3)
        n = sum(1 for name, _ in s.said() if name == 'Travel.town')
        for e in ('ZONE_CHANGED', 'ZONE_CHANGED_INDOORS', 'ZONE_CHANGED'):
            s.run("fake.pos.x = fake.pos.x + 0.002")
            s.fire(e)
            s.frame(2)
        self.assertEqual(sum(1 for name, _ in s.said() if name == 'Travel.town'), n)
        s.run("fake.pos = {map = 1429, x = 0.40, y = 0.60}; fake.zone = 'Elwynn Forest'")
        s.fire('ZONE_CHANGED_NEW_AREA')                                           # leaving: said
        s.frame(2)
        self.assertEqual(sum(1 for name, _ in s.said() if name == 'Travel.town'), n + 1)


if __name__ == '__main__':
    unittest.main()

class FieldLootTests(SquireCase):
    """11-30, his stutter questing on Zephras Isle: every kill's grey junk and every fight made the craft plans again
    (Potions, First Aid and Tailoring's crafts, the craft rows, the bag plan), 40-95 ms a frame."""
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.run("fake.pos = {map = 1429, x = 0.40, y = 0.60}; fake.zone = 'Elwynn Forest'")
        self.s.run("fake.items[4865] = {'Ruined Pelt', 'l', 0, 1, 1, 'Miscellaneous', 'Junk', 20, '', 0, 5, 15, 0}")
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 1, 1, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}")
        self.s.login()
        self.s.advance(5)
        self.s.frame(3)

    def said(self, name):
        return sum(1 for n, _ in self.s.said() if n == name)

    def loot(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)

    def test_grey_junk_in_the_field_makes_no_craft_plan_again(self):
        self.assertFalse(self.s.ev("NS.ask('Travel', 'inTown')"))
        before = (self.said('Potions.crafts'), self.said('First Aid.crafts'))
        self.loot('[1] = {id = 4865, count = 1}')
        self.loot('[1] = {id = 4865, count = 2}')
        self.assertEqual((self.said('Potions.crafts'), self.said('First Aid.crafts')), before)

    def test_cloth_in_the_field_waits_and_many_loots_make_one(self):
        before = self.said('First Aid.crafts')
        for n in range(1, 5):
            self.loot('[1] = {id = 2589, count = %d}' % n)
        self.assertEqual(self.said('First Aid.crafts'), before)                     # not at once out there
        self.s.advance(self.s.ev('NS.FIELD_CALM') + 1)
        n = self.said('First Aid.crafts') - before                                  # one for all four (and Craft
        self.assertTrue(1 <= n <= 2, n)                                             # routes' own, built then)

    def test_a_fight_only_shows_the_bag_rows_again(self):
        plans = lambda: self.s.pyev("NS.sched.used['Tailoring'] or 0")
        tasks = []
        self.s.run("NS.test = NS.test or {}; NS.test.labels = {}; local orig = NS.sched.task; "
                   "NS.sched.task = function(m, fn, opts) if m.name == 'Tailoring' then "
                   "table.insert(NS.test.labels, opts and opts.label or 'task') end return orig(m, fn, opts) end")
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.frame(2)
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(2)
        self.assertNotIn('bags', self.s.pyev('NS.test.labels') or [])


class SkillSignalTests(SquireCase):
    """11-30: a weapon or defence point every few blows while questing made every craft plan again."""
    def setUp(self):
        self.s = self.make()
        self.s.run("fake.skillLines = {{'Bows', 30, 30}, {'Defense', 28, 30}, {'Skinning', 5, 75}}")
        self.s.login()
        self.s.advance(5)

    def said(self, name):
        return sum(1 for n, _ in self.s.said() if n == name)

    def change(self, lines):
        self.s.run('fake.skillLines = ' + lines)
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)

    def test_weapon_and_defence_skills_are_never_read_and_nothing_moved_is_nothing_said(self):
        # "you should not be even looking at my weapon and defense skills, like at all"
        self.assertEqual(sorted(self.s.pyev("NS.ask('Characters', 'skills')")), ['Skinning'])
        skills, prof = self.said('Characters.skills'), self.said('Characters.profSkills')
        self.change("{{'Bows', 31, 35}, {'Defense', 29, 30}, {'Skinning', 5, 75}}")
        self.assertEqual((self.said('Characters.skills'), self.said('Characters.profSkills')), (skills, prof))
        self.change("{{'Bows', 31, 35}, {'Defense', 29, 30}, {'Skinning', 6, 75}}")
        self.assertEqual((self.said('Characters.skills'), self.said('Characters.profSkills')), (skills + 1, prof + 1))


class FieldRestTests(SquireCase):
    """OTHER-11e (11-30: "FIX THE STUTTER NOW"): out of a town the town's work rests until he enters one."""
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.run("fake.pos = {map = 1429, x = 0.40, y = 0.60}; fake.zone = 'Elwynn Forest'")
        self.s.login()
        self.s.advance(5)
        self.s.frame(3)

    def test_the_town_work_waits_out_there_and_runs_in_a_town(self):
        self.assertTrue(self.s.ev('NS.fieldRest()'))
        before = self.s.pyev("NS.sched.used['Professions'] or 0")
        self.s.run("for m in NS.each() do if m.name == 'Professions' then m.showSoon() end end")
        self.s.frame(3)
        self.assertGreaterEqual(self.s.ev('NS.sched.parked()'), 1)                     # it waits
        self.s.run("fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.ev('NS.sched.parked()'), 0)                            # in a town: done
        self.assertFalse(self.s.ev('NS.fieldRest()'))

    def test_a_hub_rests_until_a_counter_opens(self):                                   # 11-30 later
        # his "massive stutter" walking into a quest hub with a bank: only a capital, or a counter open, ends the rest
        self.s.run("NS.inCapital = NS.inCapital; fake.inTownHere = true")
        self.s.run("for m in NS.each() do if m.name == 'Professions' then m.showSoon() end end")
        self.s.frame(3)
        self.assertGreaterEqual(self.s.ev('NS.sched.parked()'), 1)
        self.assertTrue(self.s.ev('NS.fieldRest()'))                                    # not a capital: it rests
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.s.ev('NS.sched.parked()'), 0)                             # the bank open: done
        self.assertFalse(self.s.ev('NS.fieldRest()'))
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.advance(1)
        self.assertTrue(self.s.ev('NS.fieldRest()'))

    def test_a_counter_left_behind_never_keeps_the_town_awake(self):               # 11-30 later
        # "town is extremely choppy": a window read open while he walked away
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.assertFalse(self.s.ev('NS.fieldRest()'))
        self.s.run("fake.pos = {map = 1429, x = 0.40, y = 0.64}; fake.zone = 'Elwynn Forest'")   # ~90 yd off
        self.s.fire('ZONE_CHANGED')
        self.s.advance(1)
        self.assertTrue(self.s.ev('NS.fieldRest()'))

    def test_the_first_town_after_a_load_wakes_nothing(self):                    # 11-30 later
        self.s.run("for m in NS.each() do if m.name == 'Professions' then m.showSoon() end end")
        self.s.frame(3)
        n = self.s.ev('NS.sched.parked()')
        self.assertGreaterEqual(n, 1)
        self.s.run("NS.bus.publish('Travel.town', true)")                              # a hub, no capital
        self.s.frame(3)
        self.assertGreaterEqual(self.s.ev('NS.sched.parked()'), 1)                    # still waiting

    def test_a_window_event_out_of_order_never_keeps_the_town_awake(self):          # 11-30 later
        # "out of control stutter": his trainer's TRAINER_CLOSED came before its TRAINER_SHOW, and the rest stayed off
        self.s.fire('TRAINER_CLOSED')
        self.s.fire('TRAINER_SHOW')                                                     # no window shown after it
        self.s.advance(1)
        self.assertTrue(self.s.ev('NS.fieldRest()'))


class TownStepTests(SquireCase):
    """OTHER-11ab (12-05, "stuttter, its bad in the big city": each 25 yd step in Stormwind, about every 4 s, worked his
    whole bag plan, the house's rows and the vendor trips out again, 60-130 ms frames as he walked)."""
    def setUp(self):
        self.s = self.make(plugs=['ItemList'])
        self.s.module(CARRIED, name='Data/Import.lua')
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 20}}}}; "
                   "fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'")
        self.s.login()
        self.s.advance(5)
        self.s.frame(60)
        self.s.run("NS.test = {claims = 0, houseBuys = 0, all = 0, trips = 0}; local a = NS.ask; "
                   "NS.ask = function(m, k, ...) if NS.test[k] then NS.test[k] = NS.test[k] + 1 end return a(m, k, ...) end; "
                   "for m in NS.each() do if m.name == 'Vendor' then local f = m.trips; "
                   "m.trips = function(...) NS.test.trips = NS.test.trips + 1; return f(...) end end "
                   "if m.name == 'Bags' then local g = m.step; NS.test.steps = 0; "
                   "m.step = function(...) NS.test.steps = NS.test.steps + 1; return g(...) end end end")

    def step(self):
        self.s.run('fake.pos.x = fake.pos.x + 0.02')                                  # ~35 yd
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(4)
        self.s.frame(60)

    def test_his_bag_plan_stands_on_a_town_step(self):
        self.s.pyev("NS.ask('Bags', 'wants')")
        self.s.frame(60)
        n = self.s.ev('NS.test.steps')
        for _ in range(3):
            self.step()
            self.s.pyev("NS.ask('Bags', 'wants')")
            self.s.frame(60)
        self.assertEqual(self.s.ev('NS.test.steps'), n)                           # nothing on the watch list said
        self.s.run("fake.bags[0].items[2] = {id = 2589, count = 5}")
        self.s.fire('BAG_UPDATE_DELAYED')                                          # the bags move: again
        self.s.advance(1)
        self.s.frame(60)
        self.s.pyev("NS.ask('Bags', 'wants')")
        self.s.frame(60)
        m = self.s.ev('NS.test.steps')
        self.assertGreater(m, n)
        self.s.advance(31)                                                         # 30 s on: again
        self.s.pyev("NS.ask('Bags', 'wants')")
        self.s.frame(60)
        self.assertGreater(self.s.ev('NS.test.steps'), m)

    def test_a_town_step_shows_the_house_rows_only_when_the_house_moved(self):
        self.step()
        n = self.s.ev('NS.test.houseBuys')
        for _ in range(3):
            self.step()
        self.assertEqual(self.s.ev('NS.test.houseBuys'), n)                       # the same house, the same reach
        self.s.run("fake.pos = {map = 1429, x = 0.40, y = 0.60}; fake.zone = 'Elwynn Forest'")
        self.s.fire('ZONE_CHANGED_NEW_AREA')                                       # out of the town: shown again
        self.s.advance(1)
        self.s.frame(60)
        self.assertGreater(self.s.ev('NS.test.houseBuys'), n)

    def test_a_town_step_weighs_the_vendor_trips_every_ten_seconds(self):
        self.s.advance(11)
        self.step()                                                                # the first step in 11 s: weighed
        n = self.s.ev('NS.test.trips')
        self.assertGreater(n, 0)
        self.step()
        self.step()                                                                # 8 s on: kept
        self.assertEqual(self.s.ev('NS.test.trips'), n)
        self.step()                                                                # 12 s on: again
        self.assertGreater(self.s.ev('NS.test.trips'), n)

    def test_the_leveler_is_worked_out_once_a_frame(self):
        n = self.s.ev('NS.test.all')
        self.s.run("NS.test.a = NS.ask('Craft routes', 'leveler', 'Enchanting'); "
                   "NS.ask('Craft routes', 'leveler', 'Enchanting'); NS.ask('Craft routes', 'leveler', 'Enchanting')")
        self.assertEqual(self.s.ev('NS.test.all'), n + 1)                          # three asks in a frame: once
        self.s.run("NS.setSetting('Characters', 'resting', true); NS.ask('Craft routes', 'leveler', 'Enchanting')")
        self.assertEqual(self.s.ev('NS.test.all'), n + 2)                          # a switch lets it go at once
