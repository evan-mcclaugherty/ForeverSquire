"""The big window (UI-15, UI-17, UI-28, UI-30), its Browse page (the house and the vendors in one list,
UI-32's places, UI-38's alt-click, DATA-12) and Settings drawn into it, in the mock client. The window's
harness (WindowCase) is shared with test_find.py."""
import re
import time
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
ME = 'Corwin Idlewood-Normal'
MARKET = 'US:Normal:Alliance'

# What the mock lacks (tests/wow_mock.lua is the old addon's, frozen): added before the addon loads.
EXTEND = r"""
M.combat = false
InCombatLockdown = function() return M.combat end
GetPlayerFacing = function() return 0 end
IsAltKeyDown = function() return M.alt or false end
HandleModifiedItemClick = function() return false end
STANDARD_TEXT_FONT = 'Fonts\\FRIZQT__.TTF'
M.mapID = 1429                      -- Elwynn Forest; the player stands at (50, 40)
-- Each map's continent (0 Eastern Kingdoms unless a test says otherwise); 1% of a map is 100 yd.
M.contOf = {}
C_Map.GetWorldPosFromMapPos = function(map, pos)
    return M.contOf[map] or 0, {x = (pos.x or 0) * 10000, y = (pos.y or 0) * 10000}
end
M.classToken = 'DRUID'
UnitClass = function() return M.classToken, M.classToken end
-- A small guide (the real one would move every "nearest"): Elwynn, Teldrassil, Stranglethorn.
TEST_GUIDE = {
    zones = {{'Elwynn Forest', 1429}, {'Teldrassil', 1438}, {'Stranglethorn Vale', 1434}},
    npcs = {
        [200] = {'Corina Steele', 'A', 1, 52, 40}, [201] = {'Brog Hamfist', 'A', 1, 58, 40},
        [202] = {'Gnoll Merchant', 'H', 1, 50, 41}, [203] = {'Kizzak Sparks', 'AH', 3, 27, 77},
        [300] = {'Goldshire Banker', 'A', 1, 55, 40},
        [301] = {'Auctioneer Far', 'A', 1, 70, 40}, [302] = {'Auctioneer Kresky', 'AH', 1, 51, 40},
        [303] = {'Auctioneer Horde', 'H', 1, 50, 42},
        [304] = {'Innkeeper Farley', 'A', 1, 53, 40}, [305] = {'Stable Kurt', 'A', 1, 54, 40},
        [400] = {'Kal the Druid', 'A', 1, 56, 40}, [401] = {'Mage Trainer', 'A', 1, 51, 40},
        [402] = {'Yarr Miner', 'A', 1, 57, 40}, [403] = {'Woo Ping', 'A', 1, 59, 40}, [404] = {'Pet Pal', 'A', 1, 60, 40},
        [405] = {'Far Miner', 'A', 2, 50, 50},
    },
    vendors = {[200] = {159, 2320}, [201] = {2320}, [202] = {159}, [203] = {159}},
    prices = {[159] = {25, 1}, [2320] = {10, 1}},
    places = {mailbox = {{1, 50, 45, 'A'}, {1, 60, 40, 'A'}, {1, 50, 40.5, 'H'}}, bank = {300},
        house = {301, 302, 303}, flight = {}, repair = {201}, inn = {304}, stable = {305}},
    trainers = {[400] = {'class:DRUID'}, [401] = {'class:MAGE'}, [402] = {'Mining', 1}, [403] = {'weapon'},
        [404] = {'pet'}, [405] = {'Mining', 1}},
    lessons = {{{'Apprentice Mining', 10, 0, 5, 0}}},
    kinds = {food = {200, 202, 203}, trade = {200, 201}, ammo = {}, poison = {}, reagent = {}, fishing = {},
        weapon = {201}, armor = {}, bag = {}},
    bags = {}, petfood = {},
}
"""

# After login: the errands and the actions as stand-ins (the companion's own tests do the same).
FIXTURES = r"""
T = {pressed = {}}
NS2.Sched.errands = function() return NS2.errands end
function T.row(id, title, extra)
    local r = {id = id, kind = 'remind', title = title, stop = 'here', steps = {}}
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
function T.show(rows)
    NS2.errands = {town = 'Stormwind City', inTown = true, rows = rows, stops = {}, nextCity = 0, left = #rows,
        caughtUp = #rows == 0, header = 'Stormwind City'}
    NS2.Companion.update(NS2.errands)
end
NS2.Act = {
    label = function(row) return 'Do: ' .. row.title, row.state or 'ready' end,
    secure = function(row) return row.secure end,
    press = function(row, secured) table.insert(T.pressed, {id = row.id, secured = secured}); return 'acting' end,
    list = function(row) return row.list or {} end,
}
B, Win, F = NS2.Browse, NS2.Window, NS2.Find
BW, CW = NS2.Browse.widgets, NS2.Companion.widgets
function T.printed() return table.concat(M.printed, '\n') end
function T.rowCols(i) local c = BW.rows[i].cols; return c[1]:GetText() .. '|' .. c[2]:GetText() .. '|' .. c[3]:GetText()
    .. '|' .. c[4]:GetText() .. '|' .. c[5]:GetText() end
function T.ids()
    local out = {}
    for _, i in ipairs(B.query().list) do out[#out + 1] = B.items.id[i] end
    return out
end
function T.has(id) for _, i in ipairs(B.query().list) do if B.items.id[i] == id then return true end end return false end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class WindowCase(unittest.TestCase):
    """The mock client with the addon loaded; login() fires the game's start."""
    guide = True

    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(EXTEND)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        if self.guide:
            self.lua.execute('NS2.GuideData = TEST_GUIDE')

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
        """)
        self.lua.execute(FIXTURES)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def feed(self, prices):
        """The desktop's price feed for his market, set before login."""
        rows = ', '.join(f"['{k}'] = {v}" for k, v in prices.items())
        return f"ArthasForever2Data = {{generated = 1, prices = {{['{MARKET}'] = {{{rows}}}}}}}"


class OpeningTests(WindowCase):
    def test_open_shows_the_big_window_and_hides_the_companion_until_it_closes(self):
        self.login()
        self.run_lua("NS2.Companion.openWindow()")
        self.assertTrue(self.ev('Win.isShown()'))                                   # UI-17
        self.assertFalse(self.ev('CW.frame:IsShown()'))
        self.run_lua("Win.hide()")
        self.assertFalse(self.ev('Win.isShown()'))
        self.assertTrue(self.ev('CW.frame:IsShown()'))

    def test_the_pages_are_house_browse_make_money_and_settings_in_that_order(self):
        self.login("table.insert(NS2.WindowTabs, {key = 'money-test', title = 'Make Money', order = 2, "
                   "build = function(p) T2 = p end, refresh = function() end})")
        keys = self.ev("(function() local t = {} for _, x in ipairs(NS2.Window.tabs()) do t[#t + 1] = x.key end "
                       "return table.concat(t, ',') end)()")
        self.assertTrue(keys.startswith('house,browse,'), keys)                      # UI-28, the House tab (11-16)
        self.assertTrue(keys.endswith(',settings'), keys)
        self.assertIn('money-test', keys)
        self.run_lua("Win.show('money-test')")
        self.assertEqual(self.ev('Win.current()'), 'money-test')
        self.assertIsNotNone(self.ev('T2'))                                        # its build drew into the page

    def test_af_settings_opens_the_window_at_settings(self):
        self.login()
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('settings')")
        self.assertTrue(self.ev('Win.isShown()'))
        self.assertEqual(self.ev('Win.current()'), 'settings')
        self.assertTrue(self.ev('NS2.SettingsPage.isShown()'))
        self.assertIn('Who levels what', self.ev('NS2.SettingsPage.text()'))
        self.assertTrue(self.ev('NS2.SettingsPage.widgets.chars[1].row:IsShown()'))      # UI-51: drawn in the window
        self.run_lua("Win.select('browse')")
        self.assertFalse(self.ev('NS2.SettingsPage.isShown()'))

    def test_af_alone_opens_the_big_window(self):
        self.login()
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('')")
        self.assertTrue(self.ev('Win.isShown()'))
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('')")
        self.assertFalse(self.ev('Win.isShown()'))

    def test_in_combat_it_waits_for_the_fights_end(self):
        # Q-SEC-13: the Settings page's secure "Send debug" button makes the window protected.
        self.login()
        self.run_lua("Win.show('settings'); rawset(Win.widgets.frame, 'IsProtected', function() return true end); M.combat = true")
        self.run_lua("Win.hide()")
        self.assertTrue(self.ev('Win.isShown()'))
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED')")
        self.assertFalse(self.ev('Win.isShown()'))
        self.assertTrue(self.ev('CW.frame:IsShown()'))

    def test_escape_closes_it(self):
        self.login()
        self.run_lua("Win.show()")
        self.assertTrue(self.ev("(function() for _, n in ipairs(UISpecialFrames) do if n == 'ArthasForever2Window' then "
                                "return true end end return false end)()"))       # Q-UI-05


class HouseTests(WindowCase):
    def test_at_the_house_it_opens_by_itself_and_the_companion_steps_aside(self):
        self.login()
        self.run_lua("T.show({T.row('h1', 'Post 4 Murloc Fin', {stop = 'house', kind = 'house-sell', "
                     "steps = {{kind = 'house-sell', item = '5784', name = 'Murloc Fin', count = 4, stack = 'x|bags|0|1'}}})})")
        self.run_lua("M.fire('AUCTION_HOUSE_SHOW')")
        self.assertTrue(self.ev('Win.isShown()'))                                   # UI-15
        self.assertFalse(self.ev('CW.frame:IsShown()'))
        self.assertEqual(self.ev('Win.current()'), 'house')                         # the House tab (11-16)
        # The big button comes along, for the house's own rows only (one an item).
        self.assertTrue(self.ev('Win.widgets.house:IsShown()'))
        self.assertEqual(self.ev('Win.widgets.houseText:GetText()'), 'Do: Post Murloc Fin')
        self.run_lua("M.click(Win.widgets.houseButton)")
        self.assertEqual(self.ev('T.pressed[1].id'), 'house-sell|5784')
        self.assertIs(self.ev('T.pressed[1].secured'), False)
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED')")
        self.assertFalse(self.ev('Win.isShown()'))
        self.assertTrue(self.ev('CW.frame:IsShown()'))

    def test_the_house_buttons_words_follow_the_actions(self):
        self.login()
        self.run_lua("NS2.store:addRef('prices', {['6531'] = {low7 = 20, v = 1000}})")
        self.run_lua("T.waiting = true; NS2.Act.label = function(row) if T.waiting then return 'Checking prices at the house...', "
                     "'grey' end return 'Buy 5 Heavy Linen Bandage for 1g', 'ready' end; T.show({T.row('b1', 'Buy 5 Heavy Linen Bandage', "
                     "{kind = 'house-buy', steps = {{kind = 'house-buy', item = '6531', name = 'Heavy Linen Bandage', count = 5}}})})")
        self.run_lua("M.fire('AUCTION_HOUSE_SHOW')")
        self.assertEqual(self.ev('Win.widgets.houseText:GetText()'), 'Checking prices at the house...')
        self.run_lua("T.waiting = false; M.advance(0.6)")
        self.assertEqual(self.ev('Win.widgets.houseText:GetText()'), 'Buy 5 Heavy Linen Bandage for 1g')

    def test_rows_that_are_not_the_houses_wait_for_the_companion(self):
        # 11-16: a vendor's buy showed on the house's button; only posts, buys and flips belong there
        self.login()
        self.run_lua("NS2.Scan.view = function() return nil end")                  # no scan due here
        self.run_lua("T.show({T.row('o1', 'Open 2 crates', {secure = {type = 'item', item = '0 5'}}), "
                     "T.row('v1', 'Buy 5 Refreshing Spring Water', {kind = 'vendor-buy'})}); M.fire('AUCTION_HOUSE_SHOW')")
        self.assertIn('Done at the house', self.ev('Win.widgets.houseText:GetText()'))
        self.run_lua("M.click(Win.widgets.houseButton)")
        self.assertIsNone(self.ev('T.pressed[1]'))
        self.assertIn('Nothing to press', self.ev('NS2.Companion.state.status'))

    def test_the_scan_shows_on_the_big_button_and_nothing_says_close_while_it_runs(self):
        # AH-37 (11-16: "i had no idea it was scanning the auction house or to wait for it to scan, didn't
        # get a progress bar at all, and so i left the auction house")
        self.login()
        self.run_lua("T.sv = {kind = 'waiting', text = 'Starting the scan...'}; NS2.Scan.view = function() return T.sv end")
        self.run_lua("T.show({}); M.fire('AUCTION_HOUSE_SHOW')")
        self.assertIn('Stay: the scan of the house starts', self.ev('Win.widgets.houseText:GetText()'))
        self.assertIn('Stay while the house is scanned', self.ev('NS2.HouseTab.widgets.foot:GetText()'))
        self.run_lua("T.sv = {kind = 'scanning', frac = 0.4, text = 'Scan: reading 80,000 of about 200,000 listings, 0:35'}; "
                     "Win.drawHouse(true)")
        # the small bar's numbers ride on the big button (11-16: "put those numbers on the big button as well")
        self.assertEqual(self.ev('Win.widgets.houseText:GetText()'),
                         'Scanning the house: 40% · reading 80,000 of about 200,000 listings, 0:35 · stay: closing it stops the scan')
        self.assertTrue(self.ev('Win.widgets.houseFill:IsShown()'))
        self.run_lua("T.sv = nil; Win.drawHouse(true); NS2.HouseTab.refresh()")
        self.assertIn('Done at the house', self.ev('Win.widgets.houseText:GetText()'))
        self.assertFalse(self.ev('Win.widgets.houseFill:IsShown()'))
        self.assertIn('close the house', self.ev('NS2.HouseTab.widgets.foot:GetText()'))

    def test_the_house_tab_lists_what_is_still_being_checked(self):
        # AH-28a (11-17: "when i'm at the auction house id like to know what it is searching for")
        self.login()
        self.run_lua("NS2.Scan.view = function() return nil end")
        self.run_lua("T.show({}); M.fire('AUCTION_HOUSE_SHOW')")
        self.run_lua("""
            local H = NS2.House
            NS2.store:set('iteminfo', '2589', {name = 'Linen Cloth', quality = 1, sell = 13, class = 7, stack = 20})
            H.queue = {{key = '2589', kind = 'sell', tries = 0, why = 'In your bags: is it worth posting?'},
                       {key = '2840', kind = 'buy', tries = 1, why = 'To buy: For 24 Patterned Bronze Bracers'}}
            H.query = {entry = H.queue[2], key = '2840'}
            Win.drawHouse(true); NS2.HouseTab.refresh()
        """)
        HT = 'NS2.HouseTab'
        line = lambda i, c: self.ev(f"{HT}.widgets.lines[{i}].cells.{c}:GetText()")
        self.assertEqual(line(1, 'verb'), 'Searching')                              # the one searched now first
        self.assertEqual(line(1, 'note'), 'To buy: For 24 Patterned Bronze Bracers')
        self.assertEqual(line(2, 'verb'), 'Check')
        self.assertEqual(line(2, 'name'), 'Linen Cloth')
        self.assertIsNone(self.ev(f"{HT}.current()"))                               # nothing to press yet
        self.assertIn('Checking prices first', self.ev(f"{HT}.widgets.foot:GetText()"))
        # never "Done at the house" while its checks run (11-17)
        self.assertEqual(self.ev('Win.widgets.houseText:GetText()'), 'Checking prices at the house... 2 left')
        self.run_lua(f"{HT}.click(2)")
        self.assertEqual(line(2, 'name'), 'Linen Cloth')                            # a click never removes it

    def test_the_house_tab_lists_one_line_an_item_and_a_click_skips_one_in_place(self):
        self.login()
        self.run_lua("T.show({T.row('h1', 'Post 2 at the house', {stop = 'house', kind = 'house-sell', steps = {"
                     "{kind = 'house-sell', item = '5784', name = 'Murloc Fin', count = 4, stack = 'x|bags|0|1'}, "
                     "{kind = 'house-sell', item = '2589', name = 'Linen Cloth', count = 20, stack = 'x|bags|0|2'}}}), "
                     "T.row('b1', 'Buy 9 Coarse Thread', {kind = 'house-buy', steps = {{kind = 'house-buy', item = '2320', "
                     "name = 'Coarse Thread', count = 9, cost = 90}}})}); M.fire('AUCTION_HOUSE_SHOW')")
        HT = 'NS2.HouseTab'
        self.assertEqual(self.ev(f'#{HT}.state.rows'), 3)
        self.assertEqual(self.ev(f"{HT}.widgets.lines[1].cells.name:GetText()"), 'Murloc Fin')
        self.assertEqual(self.ev(f"{HT}.widgets.lines[3].cells.verb:GetText()"), 'Buy')
        self.assertEqual(self.ev(f"{HT}.current().id"), 'house-sell|5784')
        self.run_lua(f"{HT}.click(1)")                                              # skipped: greyed in place
        self.assertEqual(self.ev(f"{HT}.widgets.lines[1].cells.name:GetText()"), 'Murloc Fin')
        self.assertIn('skipped by you', self.ev(f"{HT}.widgets.lines[1].cells.note:GetText()"))
        self.assertEqual(self.ev(f"{HT}.current().id"), 'house-sell|2589')
        self.run_lua(f"{HT}.click(1)")                                              # and back
        self.assertEqual(self.ev(f"{HT}.current().id"), 'house-sell|5784')

    def test_away_the_house_tab_lists_the_next_visits_posts_and_buys(self):
        # The player, 11-16: "house tab can show items yes for next visit both buy and sell"
        self.login()
        self.run_lua("""T.show({})
            NS2.plan = NS2.plan or {}; NS2.planView = NS2.planView or {}
            NS2.Errands.steps = function() return {
                {kind = 'house-sell', item = '5784', name = 'Murloc Fin', count = 4, stack = 'x|bags|0|1', why = 'spare'},
                {kind = 'house-buy', item = '2320', name = 'Coarse Thread', count = 9, cost = 90, why = 'For 10 Fine Leather Boots'},
                {kind = 'vendor-buy', item = '159', name = 'Refreshing Spring Water', count = 5}} end
            Win.show('house')""")
        HT = 'NS2.HouseTab'
        self.assertEqual(self.ev(f'#{HT}.state.rows'), 2)                          # never the vendor's
        self.assertEqual(self.ev(f"{HT}.widgets.lines[2].cells.total:GetText()"), '90c')
        self.assertIn('checked at the house', self.ev(f"{HT}.widgets.lines[1].cells.note:GetText()"))
        self.assertIn('next visit', self.ev(f"{HT}.widgets.head:GetText()"))
        self.assertIsNone(self.ev(f"{HT}.current()"))                               # nothing to press away

    def test_the_house_status_line_is_short_and_its_tooltip_holds_the_whole_sentence(self):
        # AH-38 (11-15: "bottom message of the auction house is just too long")
        self.login()
        self.run_lua("NS2.Scan.view = function() return nil end; T.show({}); M.fire('AUCTION_HOUSE_SHOW')")
        full = 'Mild Spices: the deposit is 1s 56c and you have 50c; left for this visit.'
        self.run_lua(f"NS2.Companion.say('{full}'); Win.drawHouse(true)")
        self.assertEqual(self.ev('Win.widgets.houseStatus:GetText()'), 'Mild Spices: the deposit is 1s 56c and you have 50c')
        self.run_lua("Win.widgets.houseStatusTip.scripts.OnEnter(Win.widgets.houseStatusTip)")
        self.assertEqual(self.ev('GameTooltip:GetText()'), full)
        # a sentence that fits stays whole; a long one with no clause to keep is cut at a word
        self.run_lua("NS2.Companion.say('Scan done: 200,860 listings in 0:39.'); Win.drawHouse(true)")
        self.assertEqual(self.ev('Win.widgets.houseStatus:GetText()'), 'Scan done: 200,860 listings in 0:39.')
        long = ("This one needs the companion's button: it comes back when the house closes, "
                "with every row it had")
        self.run_lua(f'NS2.Companion.say("{long}"); Win.drawHouse(true)')
        short = self.ev('Win.widgets.houseStatus:GetText()')
        self.assertTrue(short.endswith('...'))
        self.assertLessEqual(len(short), 60)
        self.assertTrue(long.startswith(short[:-3]))

    def test_never_at_a_neutral_house(self):
        self.login("M.npcName = 'Auctioneer Kresky'")
        self.run_lua("M.fire('AUCTION_HOUSE_SHOW')")
        self.assertFalse(self.ev('Win.isShown()'))                                  # AH-63: not tracked at all
        self.assertTrue(self.ev('CW.frame:IsShown()'))

    def test_opened_by_hand_it_stays_when_the_house_closes(self):
        self.login()
        self.run_lua("Win.show('browse'); M.fire('AUCTION_HOUSE_SHOW'); M.fire('AUCTION_HOUSE_CLOSED')")
        self.assertTrue(self.ev('Win.isShown()'))
        self.assertFalse(self.ev('Win.widgets.house:IsShown()'))


class GatherPickTests(WindowCase):
    def test_with_only_gathering_left_it_says_done_here(self):
        # CITY-03 (11-16: "it says ready to leave? and I am.... but how do i leave?")
        self.login()
        self.run_lua("T.show({T.row('g1', 'Gather 74 Light Leather', {kind = 'gather', stop = 'field'})})")
        self.assertEqual(self.ev('NS2.Companion.footText()'), 'Done here: leave whenever you like')

    def test_the_gather_rows_press_lists_spots_and_a_pick_points_the_arrow(self):
        # FARM-27 (11-16: "the arrow should obviously point me when i pick something")
        self.login()
        self.run_lua("""
            NS2.Farm.where = function(ctx, item, n, opts)
                T.order = opts.order
                return {{text = 'Skin Highland Lashtail (24-25) in Wetlands', zone = 'Wetlands', level = 25, perHour = 37,
                         trip = 12, place = {map = 1437, x = 0.39, y = 0.23, zone = 'Wetlands'}},
                        {text = 'Skin Black Ravager (24-25) in Duskwood', zone = 'Duskwood', level = 25, perHour = 37,
                         trip = 9, place = {map = 1431, x = 0.64, y = 0.34, zone = 'Duskwood'}}}
            end
            T.g = {id = 'g1', kind = 'gather', title = 'Gather 74 Light Leather', stop = 'field',
                steps = {{kind = 'gather', item = '2318', name = 'Light Leather', count = 74}}}
        """)
        self.assertEqual(self.ev("(NS2.GatherPick.show(T.g))"), True)
        self.assertEqual(self.ev('T.order'), 'level')
        GW = 'NS2.GatherPick.widgets'
        self.assertEqual(self.ev(f'{GW}.title:GetText()'), 'Where to get 74 Light Leather')
        self.assertEqual(self.ev(f'{GW}.lines[1].top:GetText()'), 'Skin Highland Lashtail (24-25) in Wetlands')
        self.assertEqual(self.ev(f'{GW}.lines[1].bottom:GetText()'), 'Wetlands 39, 23  ·  about 37 an hour  ·  12 min away')
        self.run_lua(f"M.click({GW}.lines[2].button)")
        self.assertFalse(self.ev('NS2.GatherPick.isShown()'))
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Skin Black Ravager (24-25) in Duskwood')
        self.assertTrue(self.ev('NS2.Arrow.state.pin.manual'))
        self.assertEqual(self.ev("NS2.Farming.picked().item"), '2318')


class ItemListTests(WindowCase):
    def test_the_item_list_loads_fast_and_files_items_as_the_client_does(self):
        self.login()
        start = time.perf_counter()
        self.run_lua('B.loadItems()')
        took = time.perf_counter() - start
        self.assertGreater(self.ev('B.items.n'), 9000)
        self.assertLess(took, 0.5, took)
        # Linen Cloth: Trade Goods / Cloth (7/5) as the live client files it, never 1.12's 7/0.
        self.assertEqual(self.ev('B.items.cls[B.items.at[2589]]'), 7)
        self.assertEqual(self.ev('B.items.sub[B.items.at[2589]]'), 5)
        self.assertEqual(self.ev('B.items.name[B.items.at[2589]]'), 'Linen Cloth')
        size = (ADDON / 'Data' / 'Items.lua').stat().st_size
        self.assertLess(size, 600 * 1024)                                          # small enough to load fast

    def test_an_item_is_found_by_name_away_from_town(self):
        self.login()
        self.run_lua("Win.show('browse'); B.setText('linen cloth'); B.draw()")
        self.assertTrue(self.ev('T.has(2589)'))
        self.assertFalse(self.ev('T.has(2840)'))

    def test_forevers_own_items_come_from_the_clients_cache(self):
        self.login()
        self.run_lua("NS2.store:set('iteminfo', '249427', {name = 'Zephran Fin', quality = 1, class = 7, sub = 8, req = 0})")
        self.run_lua("Win.show('browse'); B.setText('zephran'); B.draw()")
        self.assertTrue(self.ev('T.has(249427)'))

    def test_the_feeds_items_are_asked_of_the_client(self):
        self.login(self.feed({'249500': '{low7 = 500}'}) + "; M.items[249500] = {name = 'Riverglade Pearl', sell = 5, class = 7}"
                   "; M.uncached[249500] = true")
        self.run_lua("Win.show('browse')")
        self.assertIn(249500, list(self.ev('M.loadRequests').values()))           # Q-ITEM-02: asked, never a placeholder
        self.run_lua("M.fire('GET_ITEM_INFO_RECEIVED', 249500); B.setText('riverglade'); B.draw()")
        self.assertTrue(self.ev('T.has(249500)'))


class PriceTests(WindowCase):
    def test_the_price_is_the_cheaper_of_the_usual_and_a_vendors_tagged(self):
        self.login(self.feed({'2320': '{low7 = 30, ref = 40}', '2589': '{low7 = 80, v = 200}', '159': '{low7 = 5}'}))
        self.run_lua("Win.show('browse'); B.setText('coarse thread'); B.draw()")
        self.assertTrue(self.ev('T.has(2320)'))
        self.assertTrue(self.ev("T.rowCols(1):find('^10c|Both|Coarse Thread|') ~= nil"), self.ev('T.rowCols(1)'))
        self.run_lua("B.setText('linen cloth'); B.draw()")
        # The house only, its usual (DATA-03: the 7-day low) and how fast it sells (2 an hour: 48 a day).
        self.assertEqual(self.ev("T.rowCols(1)"), '80c|AH|Linen Cloth|1|48/day')
        self.run_lua("B.setText('refreshing spring'); B.draw()")
        self.assertTrue(self.ev("T.rowCols(1):find('^5c|Both|') ~= nil"), self.ev('T.rowCols(1)'))

    def test_a_guide_vendors_price_counts_only_on_his_continent(self):
        # DATA-12: Coarse Thread's guide sellers stand in Elwynn; he is on another continent.
        self.login(self.feed({'2320': '{low7 = 30}'}) + "; M.contOf[1429] = 1; M.mapID = 1438")
        self.run_lua("Win.show('browse'); B.setText('coarse thread'); B.draw()")
        self.assertEqual(self.ev("T.rowCols(1)"), '30c|AH|Coarse Thread|1|')

    def test_a_vendor_he_met_gives_its_own_price(self):
        self.login()
        self.run_lua("""
            NS2.store:set('vendor', 777, {name = 'Tharynn', place = {map = 1429, x = 0.5, y = 0.41}, items = {['2320'] = {price = 8}}})
            NS2.store:set('sells', '2320', {777})
            Win.show('browse'); B.setText('coarse thread'); B.draw()
        """)
        self.assertTrue(self.ev("T.rowCols(1):find('^8c|Vendor|') ~= nil"), self.ev('T.rowCols(1)'))


class BrowsingTests(WindowCase):
    def setUp(self):
        super().setUp()
        # The game's own kinds, as his client answered on 11-16 (the frozen mock leaves the subclass out).
        self.login(self.feed({'2589': '{low7 = 80}', '2592': '{low7 = 120}', '4306': '{low7 = 300}', '2318': '{low7 = 40}'})
                   + '; M.items[2589].sub = 5; M.items[4306].sub = 5')
        self.run_lua("Win.show('browse')")

    def node(self, *path):
        """The tree's key for a path of names ('Trade Goods', 'Cloth')."""
        return self.ev("(function(path) local list, key = B.TREE, nil "
                       "for _, name in ipairs(path) do for _, n in ipairs(list) do if n.text == name then key = n.key; "
                       "list = n.children or {} break end end end return key end)({" + ', '.join(f"'{p}'" for p in path) + "})")

    def test_a_category_lists_its_items(self):
        self.run_lua(f"B.selectNode('{self.node('Trade Goods', 'Cloth')}')")
        self.assertTrue(self.ev('T.has(2589)'))
        self.assertTrue(self.ev('T.has(4306)'))
        self.assertFalse(self.ev('T.has(2318)'))                                   # Light Leather is Leather
        self.run_lua(f"B.selectNode('{self.node('Armor', 'Plate', 'Chest')}')")
        ids = self.ev('T.ids()')
        self.assertTrue(len(ids) > 0)
        self.assertTrue(self.ev("(function() for _, i in ipairs(B.query().list) do if B.items.cls[i] ~= 4 or B.items.sub[i] ~= 4 "
                                "then return false end end return true end)()"))

    def test_a_click_on_a_header_sorts_and_again_reverses(self):
        self.run_lua(f"B.selectNode('{self.node('Trade Goods', 'Cloth')}')")
        self.assertEqual(self.ev('T.ids()[1]'), 2589)                               # the cheapest first (80c)
        self.assertIn('(low)', self.ev('BW.heads[1].text:GetText()'))
        self.run_lua("B.sortBy('price')")
        self.assertIn('(high)', self.ev('BW.heads[1].text:GetText()'))
        ids = self.ev('T.ids()')
        self.assertEqual(ids[1], 4306)                                             # 3s first
        self.run_lua("B.sortBy('name')")
        self.assertEqual(self.ev("B.items.name[B.query().list[1]]") <= self.ev("B.items.name[B.query().list[2]]"), True)

    def test_unknown_prices_come_last_either_way_round(self):
        self.run_lua(f"B.selectNode('{self.node('Trade Goods', 'Cloth')}'); B.sortBy('price')")
        n = self.ev('#B.query().list')
        self.assertEqual(self.ev(f"B.query().price[B.query().list[{n}]]"), False)

    def test_the_filter_level_range_rarity_and_usable_only(self):
        self.run_lua(f"B.selectNode('{self.node('Armor', 'Plate', 'Chest')}')")
        plate = self.ev('#B.query().list')
        self.run_lua("B.state.usable = true; B.draw()")
        self.assertEqual(self.ev('#B.query().list'), 0)                            # a druid wears no plate
        self.run_lua(f"B.selectNode('{self.node('Armor', 'Leather', 'Chest')}')")
        self.assertGreater(self.ev('#B.query().list'), 0)
        self.run_lua("B.state.usable = false; B.setLevels(20, 30); B.draw()")
        self.assertTrue(self.ev("(function() for _, i in ipairs(B.query().list) do local r = B.items.req[i] "
                                "if r < 20 or r > 30 then return false end end return true end)()"))
        self.run_lua("for q = 0, 5 do B.state.rarity[q] = nil end; B.state.rarity[2] = true; B.draw()")
        self.assertTrue(self.ev("(function() for _, i in ipairs(B.query().list) do if B.items.q[i] ~= 2 then return false end "
                                "end return true end)()"))
        self.assertGreater(plate, 0)

    def test_auction_house_and_vendors_boxes(self):
        self.run_lua("B.setText('coarse thread'); B.state.ah = false; B.draw()")
        self.assertTrue(self.ev('T.has(2320)'))                                    # a vendor sells it
        self.run_lua("B.setText('linen cloth'); B.draw()")
        self.assertFalse(self.ev('T.has(2589)'))                                   # only at the house
        self.run_lua("B.state.vendors = false; B.draw()")
        self.assertEqual(self.ev('#B.query().list'), 0)
        self.assertIn('Tick Auction house or Vendors', self.ev('BW.more:GetText()'))

    def test_the_filter_dropdown_boxes_light_up(self):
        self.run_lua("B.toggleFilter()")
        self.assertTrue(self.ev('BW.filter:IsShown()'))
        self.assertTrue(self.ev("NS2.Look.isChecked(BW.checks.ah)"))
        self.run_lua("M.click(BW.checks.ah)")
        self.assertFalse(self.ev('B.state.ah'))
        self.assertFalse(self.ev("NS2.Look.isChecked(BW.checks.ah)"))
        self.run_lua("B.resetFilter()")
        self.assertTrue(self.ev('B.state.ah'))

    def test_typing_waits_a_moment_before_the_list_follows(self):
        self.run_lua("BW.search:SetText('wool cloth'); BW.search.scripts.OnTextChanged(BW.search, true)")
        self.assertEqual(self.ev('B.state.text'), 'wool cloth')
        self.run_lua("M.advance(0.3)")
        self.assertEqual(self.ev("BW.rows[1].cols[3]:GetText()"), 'Wool Cloth')


class DetailsTests(WindowCase):
    def test_a_click_shows_the_usual_todays_cheapest_who_holds_it_the_plan_and_its_vendors(self):
        self.login(self.feed({'2320': '{low7 = 30}'}))
        self.run_lua(f"""
            NS2.store:set('houseCheck', '{MARKET}|2320', {{at = NS2.store:now() - 600, low = 25}})
            NS2.store:set('identity', 'Corwin Tidwell-Normal', {{name = 'Corwin Tidwell', class = 'ROGUE', level = 20}})
            NS2.store:set('bags', 'Corwin Tidwell-Normal', {{[0] = {{size = 16, items = {{[1] = {{item = '2320', count = 7}}}}}}}})
            NS2.store:set('bags', '{ME}', {{[0] = {{size = 16, items = {{[2] = {{item = '2320', count = 3}}}}}}}})
            NS2.plan = {{wants = {{}}, stacks = {{['{ME}|bags|0|2'] = {{stack = {{char = '{ME}', item = '2320', place = 'bags'}},
                parts = {{{{fate = 'keep', count = 3, why = 'For 3 Linen Bandage'}}}}}}}}}}
            Win.show('browse'); B.selectItem(2320)
        """)
        lines = '\n'.join(self.ev(f'BW.detail[{i}]:GetText()') for i in range(1, 9))
        self.assertIn('Coarse Thread', lines)
        self.assertIn('Usual at the house: 30c', lines)
        self.assertIn("Today's cheapest: 25c, checked 10 min ago", lines)
        self.assertIn('A vendor sells it for 10c', lines)
        self.assertIn('Corwin Tidwell 7 bags', lines)
        self.assertIn('Plan: Keep: For 3 Linen Bandage', lines)                   # UI-05: the tooltip's sentence
        # Its vendors nearest first: Corina (52, 40) before Brog (58, 40); a click pins one.
        self.assertTrue(self.ev("BW.vendorLines[1].text:GetText():find('^Corina Steele') ~= nil"))
        self.assertTrue(self.ev("BW.vendorLines[2].text:GetText():find('^Brog Hamfist') ~= nil"))
        self.run_lua("M.click(BW.vendorLines[2].frame)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Brog Hamfist')
        self.assertTrue(self.ev('NS2.Arrow.state.pin.manual'))                      # his own pin leads (UI-25)
        self.assertEqual(self.ev('M.waypoint.uiMapID or M.waypoint.mapID or 1429'), 1429)

    def test_alt_click_pins_its_nearest_vendor(self):
        self.login()
        self.run_lua("Win.show('browse'); B.setText('coarse thread'); B.draw(); M.alt = true; B.clickRow(1)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Corina Steele')     # UI-38
        self.assertIn('Corina Steele sells it', self.ev('T.printed()'))


class PlacesPageTests(WindowCase):
    def test_places_list_the_full_kind_with_distances_and_a_click_pins(self):
        self.login()
        self.run_lua("Win.show('browse'); B.selectNode('p:mailbox')")
        self.assertEqual(self.ev('#B.placeRows()'), 2)                              # this faction's two
        self.assertEqual(self.ev('BW.rows[1].cols[1]:GetText()'), '500 yd')
        self.assertEqual(self.ev('BW.rows[2].cols[1]:GetText()'), '1k yd')
        self.assertIn('Elwynn Forest', self.ev('BW.rows[1].cols[3]:GetText()'))
        self.run_lua("B.clickRow(2)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Mailbox')
        self.assertAlmostEqual(self.ev('NS2.Arrow.state.pin.x'), 0.60)

    def test_a_trainer_picker_by_profession(self):
        self.login()
        self.run_lua("Win.show('browse'); B.selectNode('p:trainers'); B.selectNode('p:profs'); B.selectNode('p:prof:Mining')")
        self.assertEqual(self.ev('#B.placeRows()'), 2)                              # UI-32
        self.assertTrue(self.ev("BW.rows[1].cols[3]:GetText():find('^Yarr Miner') ~= nil"))
        self.run_lua("B.clickRow(1)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Yarr Miner')

    def test_the_menu_shows_places_under_the_categories(self):
        self.login()
        self.run_lua("Win.show('browse')")
        texts = self.ev("(function() local t = {} for _, l in ipairs(B.menuLines()) do t[#t + 1] = l.node.text end "
                        "return table.concat(t, ',') end)()")
        self.assertTrue(texts.startswith('Weapons,Armor,'), texts)
        self.assertIn('Places,Places,Trainers,Vendors', texts)


class LookTests(unittest.TestCase):
    def test_no_arrow_or_check_glyphs_and_never_tomtom(self):
        for path in ('UI/Window.lua', 'UI/Browse.lua', 'UI/Find.lua', 'Game/Find.lua'):
            text = (ADDON / path).read_text(encoding='utf-8')
            code = '\n'.join(re.sub(r'--.*$', '', line) for line in text.splitlines())
            self.assertNotIn('TomTom', code, path)                                  # UI-22
            for glyph in '✓✔→←↑↓➜':
                self.assertNotIn(glyph, text, path)                                 # Q-UI-01


if __name__ == '__main__':
    unittest.main()


class WorkingTests(WindowCase):
    """UI-52 (11-24: "can you give some kind of animation or waiting visual after a button press until the next todo is
    calculated ... it literally took abut 15 seconds or so before it switched to mail")."""
    def test_a_press_shows_working_until_the_plan_after_it_is_built(self):
        self.login()
        self.run_lua("M.settle()")
        self.assertFalse(self.ev("NS2.Sched.working()"))
        self.run_lua("M.fire('MAIL_SHOW')")
        self.assertTrue(self.ev("NS2.Sched.working()"))
        self.run_lua("NS2.Companion.workTick(0.1)")
        self.assertTrue(self.ev("NS2.Companion.widgets.work:IsShown()"))
        self.assertEqual(self.ev("NS2.Companion.widgets.buttonText:GetText()"), 'Working...')   # UI-52a: the label itself
        self.run_lua("NS2.Sched.dirty('mailbox'); M.settle()")
        self.assertFalse(self.ev("NS2.Sched.working()"))                                 # the build after it is shown
        self.run_lua("NS2.Companion.workTick(0.1)")
        self.assertFalse(self.ev("NS2.Companion.widgets.work:IsShown()"))

    def test_a_press_that_changes_nothing_shows_working_a_moment_only(self):
        self.login()
        self.run_lua("M.settle(); NS2.Sched.hurry()")
        self.assertTrue(self.ev("NS2.Sched.working()"))
        self.run_lua("M.advance(2)")
        self.assertFalse(self.ev("NS2.Sched.working()"))
