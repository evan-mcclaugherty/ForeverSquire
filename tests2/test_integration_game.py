"""The integration pass's game side, in the mock client: an unknown event, the crate bundles, the bag
sort, the vendor's lot price, and the button greyed while the house checks prices."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GameCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)


class WiringTests(GameCase):
    def test_an_event_the_client_lacks_breaks_nothing_else(self):
        # Q-EVT-01: Forever has no LEARNED_SPELL_IN_TAB; everything after it is still wired.
        self.login("M.badEvents = {LEARNED_SPELL_IN_TAB = true}; M.give(6948, 1)")
        self.assertTrue(self.ev("NS2.Game.unknownEvents.LEARNED_SPELL_IN_TAB"))
        self.assertIsNotNone(self.ev(f"ArthasForever2DB.facts.bags['{KEY}']"))
        self.assertIsNotNone(self.ev("NS2.Exec.env.onGiveUp"))      # the rest of ADDON_LOADED ran
        self.assertIsNotNone(self.ev('NS2.plan'))


class BundleTests(GameCase):
    def test_a_crate_tooltip_gives_its_bundles(self):
        self.login("""
            M.items[248684] = {name = 'Waylaid Crate: Apprentice Textiles', sell = 0, class = 15}
            M.items[4231] = {name = 'Cured Light Hide', sell = 30, class = 7}
            local info = C_Item.GetItemInfo
            C_Item.GetItemInfo = function(x)
                if x == 'Cured Light Hide' then return 'Cured Light Hide', '|Hitem:4231|h[Cured Light Hide]|h' end
                if type(x) == 'string' and not x:find('item:') and not tonumber(x) then return nil end
                return info(x)
            end
            C_TooltipInfo = {GetItemByID = function(id)
                if id == 248684 then return {lines = {{leftText = 'Waylaid Crate: Apprentice Textiles'},
                    {leftText = 'Use: Fill the crate with any bundle from the following list: - 2 Cured Light Hide - 20 Bolt of Linen Cloth'}}} end
            end}
            M.give(248684, 1)
        """)
        b = "ArthasForever2DB.facts.item['248684'].v.bundles"
        self.assertEqual(self.ev(f'#{b}'), 2)
        self.assertEqual(self.ev(f'{b}[1].qty'), 2)
        self.assertEqual(self.ev(f'{b}[1].item'), '4231')
        self.assertEqual(self.ev(f'{b}[2].name'), 'Bolt of Linen Cloth')
        self.assertIsNone(self.ev(f'{b}[2].item'))                    # not cached yet: resolved later


class ClassLineTests(GameCase):
    def test_the_classes_a_piece_is_for_are_read_from_its_tooltip(self):
        # GEAR-05b (11-23: "Classes: Rogue" on the Red Defias Mask Ashgrove was told to put on; "there can be multiple
        # classes listed")
        self.login("""
            M.items[7997] = {name = 'Red Defias Mask', sell = 81, class = 4, sub = 2, equip = 'INVTYPE_HEAD'}
            M.items[7998] = {name = 'Knight Helm', sell = 81, class = 4, sub = 4, equip = 'INVTYPE_HEAD'}
            C_TooltipInfo = {GetItemByID = function(id)
                if id == 7997 then return {lines = {{leftText = 'Red Defias Mask'}, {leftText = 'Soulbound'},
                    {leftText = '|cffff2020Classes: Rogue|r'}}} end
                if id == 7998 then return {lines = {{leftText = 'Knight Helm'}, {leftText = 'Classes: Warrior, Paladin'}}} end
            end}
            M.give(7997, 1); M.give(7998, 1)
        """)
        self.assertTrue(self.ev("ArthasForever2DB.facts.item['7997'].v.classes.ROGUE"))
        self.assertTrue(self.ev("ArthasForever2DB.facts.iteminfo['7997'].v.classes.ROGUE"))
        self.assertEqual(self.ev("NS2.Readers.classSig(ArthasForever2DB.facts.iteminfo['7998'].v.classes)"), 'PALADIN,WARRIOR')
        self.assertIsNone(self.ev("NS2.Readers.classesOf('Requires Level 20')"))

    def test_the_profession_skill_a_piece_asks_goes_on_its_info(self):
        # GEAR-05c (11-27, Flying Tiger Goggles: "Requires Engineering (100)" in red)
        self.login("""
            M.items[4368] = {name = 'Flying Tiger Goggles', sell = 408, class = 4, sub = 1, equip = 'INVTYPE_HEAD'}
            C_TooltipInfo = {GetItemByID = function(id)
                if id == 4368 then return {lines = {{leftText = 'Flying Tiger Goggles'}, {leftText = 'Head'},
                    {leftText = '|cffff2020Requires Engineering (100)|r'}}} end
            end}
            M.give(4368, 1)
        """)
        self.assertEqual(self.ev("ArthasForever2DB.facts.iteminfo['4368'].v.reqProf"), 'Engineering')
        self.assertEqual(self.ev("ArthasForever2DB.facts.iteminfo['4368'].v.reqSkill"), 100)
        # 11-27 ("still asking me to put on the goggles i can't wear"): a tooltip read before the copy existed catches up
        self.lua.execute("""
            local ii = NS2.U.copy(NS2.store:get('iteminfo', '4368')); ii.reqProf, ii.reqSkill = nil, nil
            NS2.store:set('iteminfo', '4368', ii)
            NS2.Readers.ensureInfo({[4368] = true})
        """)
        self.assertEqual(self.ev("NS2.store:get('iteminfo', '4368').reqProf"), 'Engineering')
        self.assertEqual(self.ev("NS2.store:get('iteminfo', '4368').reqSkill"), 100)


class ReagentReadTests(GameCase):
    def test_a_spells_reagents_are_read_from_its_tooltip(self):
        # FIGHT-36a: "Reagents: Rune of Teleportation" (red when he has none)
        self.login()
        self.lua.execute("""C_TooltipInfo = C_TooltipInfo or {}
            C_TooltipInfo.GetSpellByID = function(id)
                if id == 3562 then return {lines = {{leftText = 'Teleport: Ironforge'},
                    {leftText = 'Reagents: |cffff2020Rune of Teleportation|r'}}} end
                if id == 25 then return {lines = {{leftText = 'Gift'}, {leftText = 'Reagents: Wild Berries (2), Holy Candle'}}} end
                return {lines = {{leftText = 'Fireball'}, {leftText = '30 yd range'}}}
            end""")
        self.assertEqual(self.ev("NS2.Readers.reagentsOf(3562)[1]"), 'Rune of Teleportation')
        self.assertEqual(self.ev("table.concat(NS2.Readers.reagentsOf(25), '|')"), 'Wild Berries|Holy Candle')
        self.assertIsNone(self.ev("NS2.Readers.reagentsOf(133)"))
        self.assertEqual(self.ev("NS2.U.idByName('Rune of Teleportation')"), 17031)


class SideLessonTests(GameCase):
    def test_a_mages_teleports_are_named_and_known_by_their_ids(self):
        # TRAIN-16, TRAIN-17 (11-27: "teleport: darnassus is available at level 30")
        self.login("""UnitClass = function() return 'Mage', 'MAGE' end
            C_Spell = C_Spell or {}
            C_Spell.GetSpellName = function(id)
                return ({[3561] = 'Teleport: Stormwind', [3562] = 'Teleport: Ironforge', [3565] = 'Teleport: Darnassus'})[id]
            end
            IsPlayerSpell = function(id) return id == 3562 end""")
        self.lua.execute("NS2.Readers.spells()")
        sl = f"ArthasForever2DB.facts.spells['{KEY}'].v.sideLessons"
        self.assertEqual(self.ev(f"{sl}[3565].name"), 'Teleport: Darnassus')
        self.assertTrue(self.ev(f"{sl}[3562].known"))
        self.assertIsNone(self.ev(f"{sl}[3565].known"))
        self.assertIsNone(self.ev(f"{sl}[133]"))                         # a lesson for every side is not one
        self.assertEqual(self.ev("NS2.TrainingData.MAGE[3565][1]"), 30)

    def test_his_class_lessons_he_lacks_are_named(self):
        # TRAIN-10 (11-27: "5. yes"): what the spell book lacks of Forever's data, by spell id, and the needs it has
        self.login("""UnitClass = function() return 'Mage', 'MAGE' end
            C_Spell = C_Spell or {}
            C_Spell.GetSpellName = function(id) return ({[133] = 'Fireball', [143] = 'Fireball', [10] = 'Blizzard',
                [3561] = 'Teleport: Stormwind'})[id] end
            IsPlayerSpell = function(id) return id == 133 end""")
        self.lua.execute("""NS2.TrainingData = {MAGE = {[133] = {1, 10}, [143] = {6, 100, false, {133}},
            [10] = {20, 2000, false, {999}}, [3561] = {20, 2000, 'A'}}}
            NS2.Readers.spells()""")
        sp = f"ArthasForever2DB.facts.spells['{KEY}'].v"
        self.assertEqual(self.ev(f"{sp}.lessons[143]"), 'Fireball')                  # rank 2, not known yet
        self.assertEqual(self.ev(f"{sp}.lessons[10]"), 'Blizzard')
        self.assertIsNone(self.ev(f"{sp}.lessons[133]"))                              # known
        self.assertIsNone(self.ev(f"{sp}.lessons[3561]"))                             # a portal trainer's (TRAIN-16)
        self.assertTrue(self.ev(f"{sp}.lessonsHave[133]"))                             # a need he has
        self.assertIsNone(self.ev(f"{sp}.lessonsHave[999]"))


class TeleportButtonTests(GameCase):
    def test_the_big_button_casts_the_teleport_its_row_names(self):
        # ROUTE-05d (11-27: "when todo says cast teleport its not casting the teleport i need"): the real action module
        # and the real big button carry the cast
        self.login()
        self.lua.execute("""T_row = {id = 'route:teleport', kind = 'teleport', title = 'Cast Teleport: Ironforge',
                spell = 'Teleport: Ironforge', stop = 'here', steps = {}}
            NS2.Companion.applySecure(T_row)""")
        self.assertEqual(self.ev("NS2.Act.secure(T_row).spell"), 'Teleport: Ironforge')
        self.assertEqual(self.ev("NS2.Companion.widgets.button:GetAttribute('type')"), 'spell')
        self.assertEqual(self.ev("NS2.Companion.widgets.button:GetAttribute('spell')"), 'Teleport: Ironforge')


class LandingTests(GameCase):
    def test_on_a_flight_the_to_do_is_built_from_where_it_lands(self):
        # UI-45b (11-27, Ironforge to Stormwind: reloaded on the flight, the To do led to Redridge and Westfall)
        self.login("""TakeTaxiNode = function(slot) M.tookTaxi = slot end
            GetTaxiMapID = function() return 1415 end
            TaxiNodePosition = function(slot) return 0.4, 0.7 end
            TaxiNodeName = function(slot) return 'Stormwind, Elwynn' end
            C_Map.GetMapInfoAtPosition = function(map, x, y) return {mapID = 1453, name = 'Stormwind City'} end
            C_Map.GetMapPosFromWorldPos = function(cont, v, map) return cont, {x = 0.6, y = 0.5} end""")
        self.lua.execute("TakeTaxiNode(3)")
        self.assertEqual(self.ev("M.tookTaxi"), 3)                                  # his click still flies
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.flightTo['{KEY}'].v.name"), 'Stormwind, Elwynn')
        self.assertIsNone(self.ev("NS2.Sched.landing()"))                           # not in the air yet
        self.lua.execute("UnitOnTaxi = function() return true end")
        self.assertEqual(self.ev("NS2.Sched.landing().map"), 1453)
        self.assertEqual(self.ev("NS2.Sched.landing().zone"), 'Stormwind City')
        self.lua.execute("NS2.Sched.errands()")
        self.assertTrue(self.ev("NS2.errands.inTown"))                             # Stormwind's stops, as if there
        # a reload on the flight: the landing is kept
        self.lua.execute("NS2.Sched.errands()")
        self.assertEqual(self.ev("NS2.Sched.landing().x"), 0.6)
        self.lua.execute("UnitOnTaxi = function() return false end")
        self.assertIsNone(self.ev("NS2.Sched.landing()"))                           # landed
        # a flight read over an hour ago is no guide
        self.lua.execute(f"UnitOnTaxi = function() return true end; NS2.store:set('flightTo', {KEY!r}, "
                         "{name = 'Old', map = 1415, x = 0.4, y = 0.7, at = NS2.Game.now() - 3601})")
        self.assertIsNone(self.ev("NS2.Sched.landing()"))


class GoldLineTests(GameCase):
    def test_gold_alone_rebuilds_only_across_a_line_the_plan_drew(self):
        # MONEY-30 (11-27: "5 yes"; 58 of his 255 plan builds were his gold alone)
        self.login()
        k = "NS2.Game.charKey()"
        self.lua.execute(f"NS2.plan = NS2.plan or {{}}; NS2.plan.goldBand = {{[{k}] = {{low = 500, high = 1000}}}}"
                         "; NS2.Sched.openWindow = function() return nil end")
        start = self.ev(f"NS2.store:get('identity', {k}).money")
        self.lua.execute("M.setMoney(M.money + 300); M.advance(1)")
        self.assertEqual(self.ev(f"NS2.store:get('identity', {k}).money"), start)          # inside the lines: held
        self.lua.execute("M.setMoney(M.money + 900); M.advance(1)")
        self.assertEqual(self.ev(f"NS2.store:get('identity', {k}).money"), start + 1200)   # 1200 up: a buy he now can
        self.lua.execute(f"NS2.plan.goldBand = {{[{k}] = {{low = 500, high = 1000}}}}; M.setMoney(M.money - 100); M.advance(1)")
        self.assertEqual(self.ev(f"NS2.store:get('identity', {k}).money"), start + 1200)
        self.lua.execute("M.advance(301)")                                                  # 5 minutes: caught up
        self.assertEqual(self.ev(f"NS2.store:get('identity', {k}).money"), start + 1100)
        self.lua.execute("NS2.Sched.openWindow = function() return 'merchant' end; M.setMoney(M.money - 50); M.advance(1)")
        self.assertEqual(self.ev(f"NS2.store:get('identity', {k}).money"), start + 1050)   # at a counter: every change


class NameTests(GameCase):
    def test_an_item_the_game_has_not_loaded_is_named_from_the_item_list(self):
        # DATA-18 (11-22: "20 item 765" on his partner's Farm tab)
        self.login()
        self.assertEqual(self.ev("NS2.U.itemName('765')"), 'Silverleaf')
        self.assertEqual(self.ev("NS2.U.itemName('999999')"), 'item 999999')      # not in the list: as before

    def test_what_the_plan_names_unloaded_is_asked_of_the_game_once(self):
        self.login("M.loadRequests = {}; M.uncached[765] = true")
        plan = "{wants = {{items = {'765'}}}, reminders = {{item = '765'}}}"
        self.assertEqual(self.ev(f"NS2.Sched.askNames({plan})"), 1)
        self.assertIn(765, list(self.ev('M.loadRequests').values()))
        self.assertEqual(self.ev(f"NS2.Sched.askNames({plan})"), 0)               # once a session


class SortTests(GameCase):
    def setup_sort(self):
        self.login("M.sorts = 0; C_Container.SortBags = function() M.sorts = M.sorts + 1 end; M.give(2589, 5)")
        self.lua.execute('M.advance(5)')

    def test_a_counter_closing_sorts_only_when_the_bags_changed(self):
        self.setup_sort()
        self.lua.execute("M.fire('MERCHANT_SHOW'); M.fire('MERCHANT_CLOSED'); M.settle()")
        self.assertEqual(self.ev('M.sorts'), 0)                       # nothing changed since login
        self.lua.execute("M.fire('MERCHANT_SHOW'); M.give(2770, 3); M.bagChanged(); M.settle(); M.fire('MERCHANT_CLOSED'); M.settle()")
        self.assertEqual(self.ev('M.sorts'), 1)

    def test_bag_opens_sort_at_most_once_a_minute(self):
        self.setup_sort()
        self.lua.execute("M.give(2770, 3); M.bagChanged(); M.settle(); NS2.BagSort.maybe('open')")
        self.lua.execute("M.give(2770, 1); M.bagChanged(); M.settle(); NS2.BagSort.maybe('open')")
        self.assertEqual(self.ev('M.sorts'), 1)

    def test_part_stacks_that_would_fit_fewer_slots_sort_once_after_the_bags_change(self):
        # BAG-18a (11-22, his partner on the gamepad: 18 Refreshing Spring Water in 8 stacks of 2, never sorted: "the bag
        # cleanup function stacks things that can be stacked")
        self.setup_sort()
        self.lua.execute("M.bags[0][5] = {itemID = 2770, count = 2}; M.bags[0][6] = {itemID = 2770, count = 2}; "
                         "M.bagChanged(); M.settle()")
        self.assertEqual(self.ev('M.sorts'), 1)
        self.lua.execute("M.advance(120); M.bagChanged(); M.settle()")
        self.assertEqual(self.ev('M.sorts'), 1)                       # once for the same contents

    def test_a_stack_and_a_part_stack_that_cannot_merge_do_not_sort(self):
        self.setup_sort()
        self.lua.execute("M.bags[0][5] = {itemID = 2770, count = 20}; M.bags[0][6] = {itemID = 2770, count = 2}; "
                         "M.bagChanged(); M.settle()")
        self.assertEqual(self.ev('M.sorts'), 0)

    def test_a_counter_closing_while_a_job_runs_sorts_once_it_is_done(self):
        # BAG-18a: the close found a job moving things; 2 s later the sort runs
        self.setup_sort()
        self.lua.execute("M.fire('MERCHANT_SHOW'); M.give(2770, 3); M.bagChanged(); M.settle(); NS2.Act.cur = {}; "
                         "M.fire('MERCHANT_CLOSED'); M.advance(1)")
        self.assertEqual(self.ev('M.sorts'), 0)
        self.lua.execute("NS2.Act.cur = nil; M.advance(2)")
        self.assertEqual(self.ev('M.sorts'), 1)

    def test_never_in_combat(self):
        self.setup_sort()
        self.lua.execute("InCombatLockdown = function() return true end; M.give(2770, 3); M.bagChanged(); M.settle(); NS2.BagSort.maybe('counter')")
        self.assertEqual(self.ev('M.sorts'), 0)


class VisitTests(GameCase):
    def test_closing_the_vendor_forgets_the_clicks_and_counts_the_streak(self):
        # SELL-09: leaving the vendor forgets the clicks; SELL-12: three in a row is said once.
        self.login()
        for _ in range(3):
            self.lua.execute("M.fire('MERCHANT_SHOW'); NS2.Visit.skip('sell', '2589', true); M.fire('MERCHANT_CLOSED'); M.settle()")
        self.assertFalse(self.ev("NS2.Visit.isSkipped('sell', '2589')"))
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.skips['{KEY}'].v['sell:2589']"), 3)
        printed = ' | '.join(self.ev('M.printed').values())
        self.assertIn('3 visits in a row', printed)

    def test_a_mail_click_stays_through_a_vendor_visit(self):
        self.login()
        self.lua.execute("NS2.Visit.skip('mail', '2589', true); M.fire('MERCHANT_SHOW'); M.fire('MERCHANT_CLOSED'); M.settle()")
        self.assertTrue(self.ev("NS2.Visit.isSkipped('mail', '2589')"))


class VendorTests(GameCase):
    def test_a_cheap_lot_keeps_its_price(self):
        self.login("M.items[2512] = {name = 'Rough Arrow', sell = 0, class = 6}; M.merchant = {{name = 'Rough Arrow', price = 10, qty = 200, itemID = 2512}}")
        self.lua.execute("M.fire('MERCHANT_SHOW'); M.settle()")
        v = "ArthasForever2DB.facts.vendor[295].v.items['2512']"
        self.assertEqual(self.ev(f'{v}.price'), 0)
        self.assertEqual(self.ev(f'{v}.lotPrice'), 10)


class HouseGreyTests(GameCase):
    def test_every_button_greys_while_the_house_checks(self):
        self.login()
        self.lua.execute("NS2.House.status = function() return {open = true, checking = 3, text = 'Checking prices at the house... 3 left'} end")
        text, state = self.ev("NS2.Act.label({kind = 'vendor-sell', title = 'Sell junk'})")
        self.assertEqual(state, 'grey')
        self.assertIn('Checking prices', text)


if __name__ == '__main__':
    unittest.main()
