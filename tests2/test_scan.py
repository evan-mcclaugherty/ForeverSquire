"""The full scan of the auction house (step E): when it runs (AH-32, AH-33), the house waiting while it
does (AH-34, AH-28), the party told (AH-35), its bar and the companion's line (AH-37), the reloads that
bring its prices (AH-36), its stops (AH-39), the saved file the desktop imports (docs/history/FACTS.md "scans"),
each roll its own good (AH-17) and resets marked (AH-18). Game/Scan.lua and UI/ScanBar.lua, in the
mock client."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'
MARKET = 'US:Normal:Alliance'

HELPERS = f"""
T = {{}}
function T.scans() return ArthasForever2DB.scans and ArthasForever2DB.scans.scans or {{}} end
function T.book() return ArthasForever2DB.scanState end
function T.said() return table.concat(M.printed, '\\n') end
function T.messages()
    local out = {{}}
    for _, m in ipairs(M.addonMessages) do out[#out + 1] = m[1] .. ' ' .. m[2]:gsub('\\t', ' ') .. ' ' .. m[3] end
    return table.concat(out, '\\n')
end
function T.fact(kind, key) local r = ArthasForever2DB.facts[kind] and ArthasForever2DB.facts[kind][key]; return r and r.v end
-- The house sends its list: rows of {{itemID, count, buyout, minBid, bid, owner, left, roll}}.
function T.list(rows) M.replicate = rows; M.fire('REPLICATE_ITEM_LIST_UPDATE') end
function T.answer()
    local q = NS2.House.query
    if not q then return false end
    if M.itemResults[q.id] then M.fire('ITEM_SEARCH_RESULTS_UPDATED', {{itemID = q.id}})
    else M.fire('COMMODITY_SEARCH_RESULTS_UPDATED', q.id) end
    return true
end
function T.checkAll()
    for _ = 1, 40 do
        if not T.answer() and #NS2.House.queue == 0 then break end
        M.advance(0.3)
    end
    M.advance(0.6)
end
function T.frames(secs) for _ = 1, secs * 2 do M.advance(0.5) end end
function T.hear(text, sender) M.fire('CHAT_MSG_ADDON', 'ArthasFvr', text, 'PARTY', sender or 'Wilma-Normal') end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ScanCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.load()

    def load(self):
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(HELPERS)

    def login(self, before=''):
        self.lua.execute(f"""
            M.mapID = 1453
            ArthasForever2Data = ArthasForever2Data or {{prices = {{['{MARKET}'] = {{
                ['2589'] = {{low7 = 100, v = 500}}, ['2840'] = {{low7 = 50, v = 500}}}}}}}}
        """ + before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
        """)

    def reload(self, before=''):
        """A /reload: the saved table stays, the session goes."""
        self.lua.execute("M.fire('PLAYER_LOGOUT'); M.frames = {}; M.timers = {}; M.printed = {}; M.addonMessages = {}")
        self.lua.execute("UIParent = CreateFrame('Frame'); GameTooltip = CreateFrame('GameTooltip')")
        self.load()
        self.login(before)

    def open_house(self, wait=6):
        """The house opens, and time passes half a second a frame (the plan builds on frames)."""
        self.lua.execute(f"M.fire('AUCTION_HOUSE_SHOW'); for _ = 1, {wait * 2} do M.advance(0.5) end")

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def scan_rows(self):
        self.run_lua("""
            M.items[4306] = {name = 'Silk Cloth', sell = 30, class = 7}
            T.list({{2589, 20, 2000, 1500, 0, nil, 3}, {2589, 5, 600, 500, 0, nil, 2}, {4306, 10, 5000, 4000, 0, nil, 4},
                {1234, 1, 9000, 8000, 0, nil, 3}})
            M.advance(0.1)
        """)


class WhenTests(ScanCase):
    def test_the_house_scans_when_it_opens_and_nothing_waits(self):
        self.login()
        self.open_house()
        self.assertEqual(self.ev('M.replicateCalled'), 1)
        self.assertEqual(self.ev(f"T.book().asked['{MARKET}']"), self.ev('NS2.Scan.state.at'))
        self.assertIn('Scanning the house', self.ev('T.said()'))

    def test_a_neutral_house_is_never_scanned(self):
        self.login()
        self.run_lua("M.npcName = 'Auctioneer Beardo'")
        self.open_house(120)
        self.assertIsNone(self.ev('M.replicateCalled'))

    def test_the_scan_waits_for_the_checks_then_for_the_posts_or_90_seconds_quiet(self):
        self.login('M.give(2589, 20)')
        self.run_lua("M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.3)")
        self.assertEqual(self.ev('NS2.House.checksLeft()'), 1)
        self.run_lua('M.advance(5)')                                           # the check is unanswered: no scan
        self.assertIsNone(self.ev('M.replicateCalled'))
        self.run_lua("M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}; T.checkAll(); M.settle()")
        self.assertEqual(self.ev('NS2.House.checksLeft()'), 0)
        self.assertTrue(self.ev('NS2.Scan.waitingRows()'))                    # the post waits for his press
        self.run_lua('M.advance(60)')
        self.assertIsNone(self.ev('M.replicateCalled'))
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'Scan after the selling and buying here')
        self.run_lua('M.advance(40)')                                          # 90 s with no press
        self.assertEqual(self.ev('M.replicateCalled'), 1)

    def test_a_press_at_the_house_holds_the_scan_another_90_seconds(self):
        self.login('M.give(2589, 20)')
        self.run_lua("""
            M.fire('AUCTION_HOUSE_SHOW'); M.advance(1.3)
            M.commodityResults[2589] = {{unitPrice = 110, quantity = 40}}; T.checkAll(); M.settle()
            M.advance(80)
            C_AuctionHouse.SendSearchQuery({itemID = 2840}, {}, true)          -- his own search in the house window
            M.advance(30)
        """)
        self.assertIsNone(self.ev('M.replicateCalled'))
        self.run_lua('M.advance(65)')
        self.assertEqual(self.ev('M.replicateCalled'), 1)

    def test_never_more_often_than_15_minutes_even_across_a_reload(self):
        self.login()
        self.open_house()
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED')")                          # left while waiting: nothing kept
        self.assertEqual(len(self.ev('T.scans()')), 0)
        self.reload()
        self.run_lua('M.advance(300)')
        self.open_house(10)
        self.assertEqual(self.ev('M.replicateCalled'), 1)                       # the house's own 15 minutes (Q-AH-05)
        self.assertIn('next scan in', self.ev('NS2.Scan.view().text').lower())
        self.run_lua('M.advance(620)')
        self.assertEqual(self.ev('M.replicateCalled'), 2)                       # it scans on a later visit

    def test_hourly_while_the_house_stays_open(self):
        self.login()
        self.open_house()
        self.scan_rows()
        self.assertEqual(len(self.ev('T.scans()')), 1)
        self.run_lua('M.advance(1800)')
        self.assertEqual(self.ev('M.replicateCalled'), 1)
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'Reload 1 of 2: send the scan')
        self.run_lua('M.advance(1810)')
        self.assertEqual(self.ev('M.replicateCalled'), 2)

    def test_the_interval_is_his_setting_never_under_15_minutes(self):
        self.login(f"ArthasForever2DB = {{facts = {{settings = {{account = {{v = {{scanMinutes = 5}}, at = 0}}}}}}}}")
        self.assertEqual(self.ev('NS2.Scan.interval()'), 900)
        self.run_lua("NS2.store:set('settings', 'account', {scanMinutes = 30})")
        self.assertEqual(self.ev('NS2.Scan.interval()'), 1800)


class HouseWaitsTests(ScanCase):
    def test_nothing_is_searched_while_a_full_scan_runs(self):
        self.login()
        self.open_house()
        self.assertTrue(self.ev('NS2.Scan.blocking()'))
        self.run_lua("M.searches = {}; NS2.House.searchNow('2589', 'sell'); M.advance(10)")
        self.assertEqual(self.ev('#M.searches'), 0)
        self.run_lua("NS2.House.requestQuote('2589', 5, 'press')")
        self.assertIsNone(self.ev('M.started'))
        row = "{kind = 'house-sell', steps = {}}"
        self.assertEqual(self.ev(f'(NS2.Act.label({row}))'), 'Scanning the house...')     # AH-28: every button
        self.assertEqual(self.ev(f'select(2, NS2.Act.label({row}))'), 'grey')
        self.assertEqual(self.ev(f'(NS2.House.press({row}))'), 'busy')
        self.scan_rows()
        self.assertFalse(self.ev('NS2.Scan.blocking()'))
        self.run_lua('M.advance(2)')
        self.assertEqual(list(self.ev('M.searches').values()), [2589])           # searched once the scan is done


class ReadTests(ScanCase):
    def test_the_rows_are_saved_in_the_desktops_shape_each_roll_its_own_key(self):
        self.login()
        self.open_house()
        at = self.ev('NS2.Scan.state.at')
        self.scan_rows()
        scan = 'T.scans()[1]'
        self.assertEqual(self.ev(f'{scan}.id'), f'{MARKET}:{at}')
        self.assertEqual(self.ev(f'{scan}.market'), MARKET)
        self.assertEqual(self.ev(f'{scan}.v'), 2)
        self.assertEqual(self.ev(f'{scan}.n'), 4)
        self.assertEqual(self.ev(f'{scan}.rows[1]'), '2589,20,2000,1500,0,3,0')
        self.assertEqual(self.ev(f'{scan}.rows[4]'), '1234:-17,1,9000,8000,0,3,0')        # AH-17: the roll is its own good
        self.assertEqual(self.ev(f"{scan}.items['1234:-17'].ilvl"), 22)
        self.assertEqual(self.ev(f"{scan}.items['1234:-17'].q"), 2)
        self.assertEqual(self.ev(f'{scan}.build'), self.ev('NS2.VERSION'))
        self.assertEqual(len(self.ev(f'{scan}.by')), 16)                                    # a token, never a name
        self.assertEqual(self.ev("T.fact('rollName', '-17')"), 'of the Bear')               # AH-17: the roll's name
        self.assertIn('Scan done: 4 listings', self.ev('T.said()'))
        self.assertIn(f'SCAN {MARKET}', self.ev('T.messages()'))

    def test_an_item_not_loaded_is_asked_for_and_looked_at_once_more_at_the_end(self):
        self.login()
        self.run_lua('M.uncached[2840] = true; C_Item.RequestLoadItemDataByID = function(id) M.loadRequests[#M.loadRequests + 1] = id end')
        self.open_house()
        self.run_lua("""
            local calls = 0
            debugprofilestop = function() calls = calls + 1; return calls * 20 end     -- one row a frame
            M.loadRequests = {}; T.list({{2840, 5, 400, 300, 0, nil, 3}})
            M.advance(0.1)
        """)
        self.assertEqual(list(self.ev('M.loadRequests').values()), [2840])      # asked as the row went by
        self.assertEqual(len(self.ev('T.scans()')), 0)
        self.run_lua('M.uncached[2840] = nil; M.advance(0.1)')                  # it came while the rest was read
        self.assertEqual(self.ev("T.scans()[1].items['2840'].cls"), 7)

    def test_a_list_event_firing_again_never_starts_the_read_over(self):
        self.login()
        self.open_house()
        self.run_lua("""
            local calls = 0
            debugprofilestop = function() calls = calls + 1; return calls * 4 end   -- about two rows a frame
            local rows = {}
            for i = 1, 20 do rows[i] = {2589, 1, 100 + i, 90, 0, nil, 3} end
            T.list(rows)
            M.advance(0.1); M.advance(0.1)
            M.fire('REPLICATE_ITEM_LIST_UPDATE'); M.fire('REPLICATE_ITEM_LIST_UPDATE')
            for _ = 1, 40 do M.advance(0.1) end
        """)
        self.assertEqual(self.ev('T.scans()[1].n'), 20)

    def test_the_list_is_read_a_slice_a_frame(self):
        self.login()
        self.open_house()
        self.run_lua("""
            local calls = 0
            debugprofilestop = function() calls = calls + 1; return calls * 2 end
            local rows = {}
            for i = 1, 60 do rows[i] = {2589, 1, 100 + i, 90, 0, nil, 3} end
            T.list(rows)
            M.advance(0.1)
        """)
        self.assertTrue(self.ev('NS2.Scan.state ~= nil'))
        read = self.ev('NS2.Scan.state.i')
        self.assertTrue(0 < read < 60, read)
        self.assertEqual(self.ev('NS2.Scan.progress().phase'), 'reading')
        self.run_lua('for _ = 1, 40 do M.advance(0.1) end')
        self.assertIsNone(self.ev('NS2.Scan.state'))
        self.assertEqual(self.ev('T.scans()[1].n'), 60)

    def test_a_list_past_the_cap_is_abandoned(self):
        self.login()
        self.open_house()
        self.run_lua("NS2.Scan.MAX_ROWS = 3")
        self.scan_rows()
        self.assertEqual(len(self.ev('T.scans()')), 0)
        self.assertIn('Scan abandoned', self.ev('T.said()'))


class StopTests(ScanCase):
    def test_closing_the_house_mid_read_keeps_a_partial_scan(self):
        self.login()
        self.open_house()
        self.run_lua("""
            local calls = 0
            debugprofilestop = function() calls = calls + 1; return calls * 2 end
            local rows = {}
            for i = 1, 60 do rows[i] = {2589, 1, 100 + i, 90, 0, nil, 3} end
            T.list(rows)
            M.advance(0.1)
            M.fire('AUCTION_HOUSE_CLOSED')
        """)
        self.assertTrue(self.ev('T.scans()[1].partial'))
        self.assertIsNone(self.ev(f"T.book().last['{MARKET}']"))               # a partial one never makes the next wait an hour
        self.assertNotIn(f'SCAN {MARKET}', self.ev('T.messages()'))

    def test_a_scan_nobody_answers_stops_after_10_minutes(self):
        self.login()
        self.open_house()
        self.run_lua('M.advance(590)')
        self.assertTrue(self.ev('NS2.Scan.blocking()'))
        self.run_lua('M.advance(15)')
        self.assertFalse(self.ev('NS2.Scan.blocking()'))
        self.assertIn('The house sent no list in 10 minutes', self.ev('T.said()'))
        self.run_lua('M.advance(2)')
        self.assertEqual(self.ev('M.replicateCalled'), 1)

    def test_a_scan_still_reading_after_20_minutes_is_kept_as_far_as_it_got(self):
        self.login()
        self.open_house()
        self.run_lua("""
            local calls = 0
            debugprofilestop = function() calls = calls + 1; return calls * 2 end
            local rows = {}
            for i = 1, 60 do rows[i] = {2589, 1, 100 + i, 90, 0, nil, 3} end
            M.advance(300)
            T.list(rows)
            M.advance(0.1)
            M.advance(1000)                                                 -- one frame read in all that time
        """)
        self.assertTrue(self.ev('T.scans()[1].partial'))


class PartyTests(ScanCase):
    def test_a_scans_start_is_told_to_the_party_at_once(self):
        self.login('M.inGroup = true; M.inGuild = true')
        self.run_lua('M.advance(10)')                                           # the quiet channel joined
        self.assertTrue(self.ev("M.prefixes['ArthasFvr']"))                       # QUEST-13a's own prefix beside it
        self.assertEqual(self.ev('M.channels[1]'), 'ArthasForeverScans')
        self.open_house()
        said = self.ev('T.messages()')
        at = self.ev('NS2.Scan.state.at')
        for where in ('GUILD', 'PARTY', 'CHANNEL'):
            self.assertIn(f'ArthasFvr START {MARKET} {at} {where}', said)

    def test_a_partners_start_holds_ours(self):
        self.login()
        self.run_lua(f"T.hear('START\\t{MARKET}\\t' .. M.server)")
        self.open_house(30)
        self.assertIsNone(self.ev('M.replicateCalled'))
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'Partner scanning now')

    def test_a_partners_finished_scan_is_kept_across_a_reload(self):
        self.login()
        self.run_lua(f"T.hear('SCAN\\t{MARKET}\\t' .. (M.server - 600))")
        self.reload()
        self.open_house(30)
        self.assertIsNone(self.ev('M.replicateCalled'))                        # not due for an hour after it
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'Scanned 10 min ago; next in 50 min')
        self.assertIn('by your partner', self.ev('NS2.Scan.view().tip'))
        self.run_lua('M.advance(3000)')
        self.assertEqual(self.ev('M.replicateCalled'), 1)

    def test_our_own_message_echoed_is_dropped(self):
        self.login()
        self.open_house()
        self.run_lua("T.hear((next(NS2.Scan.sent)), 'Corwin')")
        self.assertIsNone(self.ev(f"T.book().remoteStart['{MARKET}']"))

    def test_the_server_says_another_player_scanned_lately(self):
        self.login(f"ArthasForever2Data = {{prices = {{}}, feed = {{['{MARKET}'] = {{newest = M.server - 300}}}}}}")
        self.open_house(30)
        self.assertIsNone(self.ev('M.replicateCalled'))


class FirstPlanTests(ScanCase):
    def test_after_a_reload_with_nothing_changed_the_list_still_comes(self):
        # 11-16: "it stays like that until i get close enough to something to trigger it" (a fact read
        # again unchanged marks nothing, so no plan was built after a reload)
        self.login()
        self.run_lua('M.advance(3)')
        self.assertIsNotNone(self.ev('NS2.plan'))
        self.reload()
        self.run_lua('M.advance(3)')
        self.assertIsNotNone(self.ev('NS2.plan'))
        self.assertIsNotNone(self.ev('NS2.errands'))
        self.assertNotEqual(self.ev('NS2.Companion.headerText()'), 'Getting your list ready')


class BarTests(ScanCase):
    def test_a_progress_bar_shows_and_the_companion_says_stay_or_go(self):
        self.login()
        self.open_house()
        self.run_lua('M.advance(1)')
        # AH-37a: with the big window up its button is the bar, numbers and all; the small one steps aside
        # (11-16: "we don't need 2"; "put those numbers on the big button as well")
        self.assertTrue(self.ev('NS2.Window.isShown()'))
        self.assertFalse(self.ev('NS2.ScanBar.widgets.frame:IsShown()'))
        self.assertIn('the house is sending its list', self.ev('NS2.Window.widgets.houseText:GetText()'))
        self.run_lua('NS2.Window.hide(); M.advance(1)')                      # the big window closed: the small bar
        self.assertTrue(self.ev('NS2.ScanBar.widgets.frame:IsShown()'))
        self.assertIn('Scan: the house is sending its list', self.ev('NS2.ScanBar.widgets.text:GetText()'))
        self.assertEqual(self.ev('NS2.Companion.state.status'), 'Stay to finish it, or go: it scans on a later visit')
        self.run_lua('M.advance(120)')
        self.assertEqual(self.ev('NS2.Companion.state.status'), 'Stay to finish it, or go: it scans on a later visit')
        self.scan_rows()
        self.run_lua('M.advance(1)')
        self.assertEqual(self.ev('NS2.ScanBar.widgets.reloadText:GetText()'), 'Reload 1 of 2: send the scan')   # AH-36

    def test_the_bar_moves_under_the_auction_window_while_the_companion_hides(self):
        self.login()
        self.run_lua("AuctionHouseFrame = CreateFrame('Frame'); NS2.Window = {isShown = function() return true end}")
        self.open_house()
        self.run_lua('M.advance(1)')
        self.assertTrue(self.ev('NS2.ScanBar.anchoredTo == AuctionHouseFrame'))

    def test_the_reloads_that_bring_a_scans_prices(self):
        self.login()
        self.open_house()
        self.scan_rows()
        self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.advance(1)")
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'Reload 1 of 2: send the scan')
        self.assertEqual(self.ev('NS2.ScanBar.widgets.reload:GetAttribute("macrotext")'), '/reload')
        self.assertTrue(self.ev('NS2.ScanBar.widgets.reload:IsShown()'))
        self.reload()
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'The desktop app is reading your scan...')
        self.run_lua('M.advance(31)')
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'The desktop app is reading your scan...')    # Q-APP-02a: not yet
        self.run_lua('M.advance(15)')
        self.assertEqual(self.ev('NS2.Scan.view().text'), 'Reload 2 of 2: load its prices')
        sid = self.ev('T.scans()[1].id')
        self.reload(f"ArthasForever2Data = {{generated = M.server, prices = {{}}, importedScans = {{'{sid}'}}}}")
        self.assertEqual(len(self.ev('T.scans()')), 0)                          # imported: dropped (docs/history/FACTS.md "scans")
        self.run_lua('M.advance(31)')
        self.assertIsNone(self.ev('NS2.Scan.view()'))

    def test_a_partners_hand_over_offers_a_reload(self):
        self.login()
        self.run_lua(f"M.advance(46); T.hear('DATA\\t{MARKET}\\t' .. M.server)")
        self.assertEqual(self.ev('NS2.Scan.view().text'), "Reload: load your partner's prices")

    def test_scans_waiting_are_announced_after_a_reload(self):
        self.login('M.inGroup = true')
        self.open_house()
        self.scan_rows()
        at = self.ev('T.scans()[1].at')
        self.reload('M.inGroup = true')
        self.run_lua('M.advance(13)')
        said = self.ev('T.messages()')
        self.assertIn(f'SCAN {MARKET} {at} PARTY', said)
        self.assertIn(f'DATA {MARKET}', said)


class BlockedTests(ScanCase):
    def test_a_blocked_request_waits_for_his_click_on_the_bar(self):
        self.login()
        self.run_lua("""
            local real = C_AuctionHouse.ReplicateItems
            T.blockIt = true
            C_AuctionHouse.ReplicateItems = function()
                if T.blockIt then M.fire('ADDON_ACTION_BLOCKED', 'ArthasForever2', 'UNKNOWN()'); return end
                return real()
            end
        """)
        self.open_house()
        self.assertIsNone(self.ev('M.replicateCalled'))
        self.assertTrue(self.ev('T.book().pressOnly'))
        self.assertIsNone(self.ev(f"T.book().asked['{MARKET}']"))
        self.run_lua('T.frames(5)')
        self.assertIsNone(self.ev('M.replicateCalled'))                         # never again from the timer
        self.assertEqual(self.ev('NS2.Scan.view().kind'), 'press')
        self.assertTrue(self.ev('NS2.ScanBar.widgets.scan:IsShown()'))
        self.run_lua('T.blockIt = false; M.click(NS2.ScanBar.widgets.scan)')
        self.assertEqual(self.ev('M.replicateCalled'), 1)


class SavedFileTests(ScanCase):
    def test_only_a_couple_of_scans_a_market_wait_in_the_saved_file(self):
        self.login()
        for _ in range(3):
            self.open_house()
            self.scan_rows()
            self.run_lua("M.fire('AUCTION_HOUSE_CLOSED'); M.advance(3700)")
        self.assertEqual(self.ev('M.replicateCalled'), 3)
        self.assertEqual(len(self.ev('T.scans()')), 2)

    def test_a_run_away_or_week_old_scan_is_dropped_at_the_load(self):
        self.login(f"""ArthasForever2DB = {{scans = {{v = 1, scans = {{
            {{id = 'a', market = '{MARKET}', at = M.server - 100, n = 600000, rows = {{}}}},
            {{id = 'b', market = '{MARKET}', at = M.server - 8 * 86400, n = 1, rows = {{'2589,1,1,1,0,3,0'}}}},
            {{id = 'c', market = '{MARKET}', at = M.server - 200, n = 1, rows = {{'2589,1,1,1,0,3,0'}}}}}}}}}}""")
        self.assertEqual([s['id'] for s in self.ev('T.scans()').values()], ['c'])
        self.assertIn('Dropped 1 run-away scan', self.ev('T.said()'))


class ResetTests(ScanCase):
    def test_a_buyout_seen_in_the_scan_is_marked_six_hours(self):
        self.login(f"""ArthasForever2Data = {{prices = {{['{MARKET}'] = {{
            ['2589'] = {{low7 = 100, ref7 = 100, v = 500, h = '1:100:200;2:100:180;3:110:220'}},
            ['4306'] = {{low7 = 1000, ref7 = 1000, v = 500}}}}}}}}""")
        self.open_house()
        self.scan_rows()                                    # Linen Cloth now 1s a unit: 1x; Silk 5s: 0.5x
        self.assertIsNone(self.ev(f"T.fact('houseReset', '{MARKET}|2589')"))
        self.run_lua("""
            M.fire('AUCTION_HOUSE_CLOSED'); M.advance(3700); M.fire('AUCTION_HOUSE_SHOW'); T.frames(6)
            T.list({{2589, 20, 6000, 5000, 0, nil, 3}, {4306, 10, 5000, 4000, 0, nil, 4}})
            M.advance(0.1)
        """)
        r = f"T.fact('houseReset', '{MARKET}|2589')"
        self.assertEqual(self.ev(f'{r}.wall'), 300)        # 3x the 7-day price, 20 against a usual 200 a day
        self.assertEqual(self.ev(f'{r}.src'), 'scan')
        ctx = "NS2.Rules.context(NS2.store:view(), '{0}', '{0}', {{id = 'T'}}, {{}})".format(KEY)
        self.assertEqual(self.ev(f"{ctx}:houseReset('2589').wall"), 300)
        self.run_lua('M.advance(6 * 3600 + 60)')
        self.assertIsNone(self.ev(f"{ctx}:houseReset('2589')"))

    def test_a_reset_in_the_feed_is_marked_at_the_load_and_a_deep_supply_is_not_one(self):
        self.login(f"""ArthasForever2Data = {{prices = {{['{MARKET}'] = {{
            ['2589'] = {{low7 = 100, ref7 = 100, last = 400, qty = 3, listings = 1, at = M.server - 600}},
            ['2840'] = {{low7 = 50, ref7 = 50, last = 200, qty = 900, listings = 40, at = M.server - 600}},
            ['4306'] = {{low7 = 100, ref7 = 100, last = 1500, qty = 1, listings = 1, at = M.server - 600}}}}}}}}""")
        self.assertEqual(self.ev(f"T.fact('houseReset', '{MARKET}|2589').wall"), 400)
        self.assertEqual(self.ev(f"T.fact('houseReset', '{MARKET}|2589').src"), 'feed')
        self.assertIsNone(self.ev(f"T.fact('houseReset', '{MARKET}|2840')"))    # thick supply: a rise, not a buyout
        self.assertIsNone(self.ev(f"T.fact('houseReset', '{MARKET}|4306')"))    # 15x: a joke listing nobody pays


class RollTests(ScanCase):
    def test_a_roll_nobody_lists_is_priced_from_its_siblings_times_its_names_premium(self):
        prices = []
        # five items, each with three rolls: "of the Bear" (roll 7) always lists at twice its siblings
        for i in range(5):
            item = 5000 + i
            prices.append(f"['{item}:7'] = {{low7 = 2000}}, ['{item}:8'] = {{low7 = 1000}}, ['{item}:9'] = {{low7 = 1000}}")
        rows = ', '.join(prices)
        self.login(f"""ArthasForever2Data = {{prices = {{['{MARKET}'] = {{{rows},
            ['6000:8'] = {{low7 = 1200}}, ['6000:9'] = {{low7 = 800}}}}}}}}
            ArthasForever2DB = {{facts = {{rollName = {{['7'] = {{v = 'of the Bear', at = 0}}, ['8'] = {{v = 'of the Owl', at = 0}},
                ['9'] = {{v = 'of the Whale', at = 0}}}}}}}}""")
        ctx = "NS2.Rules.context(NS2.store:view(), '{0}', '{0}', {{id = 'T'}}, {{}})".format(KEY)
        self.assertEqual(self.ev(f"({ctx}:rollPrice('6000:7'))"), 2000)          # the siblings' 1000, x2.0
        how = f"select(2, {ctx}:rollPrice('6000:7'))"
        self.assertEqual(self.ev(f'{how}.name'), 'of the Bear')
        self.assertEqual(self.ev(f'{how}.from'), 2)
        self.assertEqual(self.ev(f"({ctx}:rollPrice('7000:7'))"), None)          # no sibling, no plain price: unknown
        self.assertEqual(self.ev(f"({ctx}:rollPrice('6000'))"), None)            # a plain item is no roll


# The feed's shared section, as the desktop writes it (the old addon's record shapes).
SHARED = """
ArthasForever2Data = {prices = {}, shared = {
    vendors = {
        [5000] = {name = 'Her Grocer', zone = 'Elwynn Forest', map = 1429, x = 0.4, y = 0.6, continent = 0, wx = 100, wy = 100, at = 10,
            seenBy = {Alliance = true}, items = {[159] = {price = 125, batch = 5}, [2512] = {price = 10, batch = 1, limited = true, avail = 3}}},
        [5001] = {name = 'Horde Grocer', zone = 'Durotar', map = 1411, x = 0.4, y = 0.6, seenBy = {Horde = true},
            items = {[159] = {price = 25, batch = 1}}},
        [5002] = {name = 'Reagent Bot', zone = 'Elwynn Forest', map = 1429, x = 0.4, y = 0.6, items = {[159] = {price = 1, batch = 1}}},
        [295] = {name = 'Innkeeper Firebrew', zone = 'Dun Morogh', map = 27, x = 0.5, y = 0.4, items = {[159] = {price = 1, batch = 1}}},
    },
    trainers = {[6000] = {name = 'Her Trainer', map = 1429, x = 0.5, y = 0.5, tradeskill = true,
        services = {{name = 'Journeyman Tailor', status = 'available', cost = 500, level = 10, skillReq = 50}}}},
    places = {
        mailbox = {{map = 1453, x = 0.5, y = 0.5, continent = 0, wx = 1010, wy = 1000, at = 5},
                   {map = 1453, x = 0.9, y = 0.9, continent = 0, wx = 3000, wy = 3000, at = 5}},
        house = {{map = 1446, x = 0.5, y = 0.5, continent = 1, wx = 7000, wy = 7000, zone = 'Tanaris', sub = 'Gadgetzan', at = 5}},
    },
}}
ArthasForever2DB = {facts = {
    vendor = {[295] = {v = {name = 'Innkeeper Firebrew', items = {['1179'] = {price = 25, lot = 1}}}, at = 1, src = 'live'}},
    place = {mailbox = {v = {{map = 1453, x = 0.5, y = 0.5, continent = 0, wx = 1000, wy = 1000, at = 1}}, at = 1, src = 'live'}},
}}
"""


class SharedTests(ScanCase):
    def test_other_players_discoveries_fill_in_and_ours_always_win(self):
        self.login(SHARED)
        v = "T.fact('vendor', 5000)"
        self.assertEqual(self.ev(f"{v}.items['159'].price"), 25)                   # a unit of the lot of 5
        self.assertEqual(self.ev(f"{v}.items['159'].lotPrice"), 125)
        self.assertTrue(self.ev(f"{v}.items['2512'].limited"))
        self.assertEqual(self.ev("ArthasForever2DB.facts.vendor[5000].src"), 'shared')
        self.assertEqual(list(self.ev("T.fact('sells', '159')").values()), [5000])
        self.assertEqual(list(self.ev("T.fact('vendorsIn', 'Elwynn Forest')").values()), [5000])
        self.assertIsNone(self.ev("T.fact('vendor', 5001)"))                        # the other faction's (DATA-09)
        self.assertIsNone(self.ev("T.fact('vendor', 5002)"))                        # a placed bot is never one (DATA-07)
        self.assertIsNone(self.ev("T.fact('vendor', 295).items['159']"))            # our own visit wins
        self.assertEqual(self.ev("T.fact('trainer', 6000).services[1].category"), 'available')
        self.assertEqual(self.ev("T.fact('trainer', 6000).services[1].skill"), 50)
        mail = "T.fact('place', 'mailbox')"
        self.assertEqual(self.ev(f'#{mail}'), 2)                                     # theirs within 30 yd of ours stays out
        self.assertEqual(self.ev(f'{mail}[2].wx'), 3000)
        self.assertTrue(self.ev(f'{mail}[2].shared'))
        self.assertIsNone(self.ev("T.fact('place', 'house')"))                      # a neutral house never (AH-63)

    def test_at_a_trade_camp_their_newer_sighting_counts_beside_ours(self):
        # DATA-08b (11-17): the camp's banker comes and goes; a sighting by his partner counts that day
        camp = "map = 1433, x = 0.097, y = 0.72, continent = 0, zone = 'Redridge Mountains', sub = 'Three Corners'"
        self.login(f"""
ArthasForever2Data = {{prices = {{}}, shared = {{vendors = {{}}, trainers = {{}}, places = {{
    bank = {{{{{camp}, wx = -9618, wy = -1891, at = 500}}}}}}}}}}
ArthasForever2DB = {{facts = {{place = {{bank = {{v = {{{{{camp}, wx = -9619, wy = -1892, at = 100}}}}, at = 1, src = 'live'}}}}}}}}
""")
        bank = "T.fact('place', 'bank')"
        self.assertEqual(self.ev(f'#{bank}'), 1)                                     # theirs stays out (ours is there)
        self.assertEqual(self.ev(f'{bank}[1].at'), 100)
        self.assertEqual(self.ev(f'{bank}[1].othersAt'), 500)                       # their sighting is carried

    def test_a_shared_record_the_others_no_longer_have_goes(self):
        self.login(SHARED)
        self.assertIsNotNone(self.ev("T.fact('vendor', 5000)"))
        self.reload("ArthasForever2Data = {prices = {}, shared = {vendors = {}, trainers = {}, places = {}}}")
        self.assertIsNone(self.ev("T.fact('vendor', 5000)"))
        self.assertIsNone(self.ev("T.fact('trainer', 6000)"))
        self.assertEqual(self.ev("#T.fact('place', 'mailbox')"), 1)                 # ours stays
        self.assertEqual(self.ev("T.fact('vendor', 295).name"), 'Innkeeper Firebrew')



# DATA-14a (11-18: "is her data all prepopulated? for example she has nothing in Three Corners"; "yes, but also whatever
# else she is missing that i have"): the Favor prices of the vendors shared, flight masters and the world facts.
CORNERS = "zone = 'Redridge Mountains', sub = 'Three Corners', map = 1433, x = 0.1, y = 0.72, continent = 0, wx = -9618, wy = -1891"
WORLD = f"""
ArthasForever2Data = {{prices = {{}}, shared = {{
    vendors = {{
        [256732] = {{name = 'Alynsia', {CORNERS}, at = 20, items = {{
            [249496] = {{price = 0, cls = 9, costs = {{{{value = 120, currency = "Merchant's Favor"}}}}}},
            [271624] = {{price = 0, cls = 15, costs = {{{{value = 1000, currency = "Merchant's Favor"}}}}}},
            [4471] = {{price = 135, batch = 1}}}}}},
        [256389] = {{name = 'Tamelyn Aldridge', {CORNERS}, at = 20, items = {{
            [262765] = {{price = 0, cls = 4, costs = {{{{value = 200, currency = "Merchant's Favor"}}}}}}}}}},
    }},
    trainers = {{}},
    flights = {{
        [1571] = {{name = 'Shellei Brondir', zone = 'Wetlands', sub = 'Menethil Harbor', map = 1437, x = 0.09, y = 0.6, continent = 0,
            wx = -3791, wy = -781, at = 30, node = 'Menethil Harbor, Wetlands'}},
        [352] = {{name = 'Dungar Longdrink', zone = 'Stormwind City', map = 1453, x = 0.66, y = 0.62, continent = 0,
            wx = -8835, wy = 481, at = 30, node = 'Stormwind, Elwynn'}},
        [2409] = {{name = 'Felicia Maline', zone = 'Duskwood', map = 1431, x = 0.77, y = 0.44, continent = 0,
            wx = -10513, wy = -1258, at = 30, seenBy = {{Horde = 30}}}},
    }},
    places = {{}},
    facts = {{
        deSeen = {{['armor:15'] = {{n = 19, mats = {{[10938] = 4, [10940] = 20}}}}, ['weapon:15'] = {{n = 2, mats = {{[10938] = 1}}}}}},
        rollName = {{[13013] = 'of the Whale', [13021] = 'of Strength'}},
        bands = {{Tailoring = {{[2964] = {{greyMin = 89}}, [6521] = {{yellowMin = 98, yellowMax = 103, orangeMax = 90}}}}}},
        campItems = {{account = {{[279943] = true, [279973] = true}}}},
    }},
}}}}
ArthasForever2DB = {{facts = {{
    favorCost = {{[256389] = {{v = {{['262765'] = {{favor = 250}}}}, at = 1, src = 'live'}}}},
    place = {{flight = {{v = {{{{map = 1453, x = 0.66, y = 0.62, continent = 0, wx = -8836, wy = 480, npc = 352, name = 'Dungar Longdrink', at = 1}}}},
        at = 1, src = 'live'}}}},
    deSeen = {{['weapon:15'] = {{v = {{n = 1, mats = {{['10940'] = 2}}}}, at = 1, src = 'live'}}}},
    bands = {{Tailoring = {{v = {{[6521] = {{yellowMin = 95, yellowMax = 99}}, [2393] = {{greyMin = 70}}}}, at = 1, src = 'live'}}}},
    campItems = {{account = {{v = {{['279940'] = true}}, at = 1, src = 'live'}}}},
}}}}
"""


class SharedWorldTests(ScanCase):
    def test_the_favor_prices_of_a_shared_vendor_fill_her_three_corners(self):
        self.login(WORLD)
        fc = "T.fact('favorCost', 256732)"
        self.assertEqual(self.ev(f"{fc}['249496'].favor"), 120)
        self.assertTrue(self.ev(f"{fc}['249496'].recipe"))
        self.assertEqual(self.ev(f"{fc}['271624'].favor"), 1000)
        self.assertIsNone(self.ev(f"{fc}['271624'].recipe"))
        self.assertIsNone(self.ev(f"{fc}['4471']"))                                 # sold for gold
        self.assertEqual(self.ev("ArthasForever2DB.facts.favorCost[256732].src"), 'shared')
        self.assertEqual(self.ev("T.fact('favorCost', 256389)['262765'].favor"), 250)  # her own read wins
        names = self.ev("(function() local o = {} for _, v in ipairs(NS2.ThreeCorners.vendors()) do o[#o + 1] = v.name end "
                        "table.sort(o) return table.concat(o, ', ') end)()")
        self.assertEqual(names, 'Alynsia, Tamelyn Aldridge')

    def test_shared_flight_masters_fill_in_and_name_her_node(self):
        self.login(WORLD)
        fl = "T.fact('place', 'flight')"
        self.assertEqual(self.ev(f'#{fl}'), 2)                                       # the Horde one stays out
        self.assertEqual(self.ev(f'{fl}[1].node'), 'Stormwind, Elwynn')               # hers, its node from theirs
        self.assertIsNone(self.ev(f'{fl}[1].shared'))
        self.assertEqual(self.ev(f'{fl}[2].name'), 'Shellei Brondir')
        self.assertEqual(self.ev(f'{fl}[2].npc'), 1571)
        self.assertTrue(self.ev(f'{fl}[2].shared'))

    def test_the_world_facts_fill_in_merge_or_join_and_hers_win(self):
        self.login(WORLD)
        self.assertEqual(self.ev("T.fact('deSeen', 'armor:15').mats['10940']"), 20)
        self.assertEqual(self.ev("T.fact('deSeen', 'weapon:15').n"), 1)               # her own
        self.assertEqual(self.ev("T.fact('rollName', '13013')"), 'of the Whale')
        b = "T.fact('bands', 'Tailoring')"
        self.assertEqual(self.ev(f'{b}[6521].yellowMin'), 95)                          # the lowest "from"
        self.assertEqual(self.ev(f'{b}[6521].yellowMax'), 103)                         # the highest "to"
        self.assertEqual(self.ev(f'{b}[6521].orangeMax'), 90)
        self.assertEqual(self.ev(f'{b}[2964].greyMin'), 89)
        self.assertEqual(self.ev(f'{b}[2393].greyMin'), 70)
        self.assertEqual(self.ev("ArthasForever2DB.facts.bands.Tailoring.src"), 'live')
        camp = "T.fact('campItems', 'account')"
        self.assertEqual(sorted(self.ev(camp).keys()), ['279940', '279943', '279973'])
        self.run_lua("NS2.Professions.campItems()")                                    # her windows read again
        self.assertTrue(self.ev(f"{camp}['279943']"))

    def test_what_the_others_no_longer_have_goes_and_hers_stays(self):
        self.login(WORLD)
        self.reload("ArthasForever2Data = {prices = {}, shared = {vendors = {}, trainers = {}, places = {}, facts = {}}}")
        self.assertIsNone(self.ev("T.fact('favorCost', 256732)"))
        self.assertEqual(self.ev("T.fact('favorCost', 256389)['262765'].favor"), 250)
        self.assertIsNone(self.ev("T.fact('deSeen', 'armor:15')"))
        self.assertIsNone(self.ev("T.fact('rollName', '13013')"))
        self.assertEqual(self.ev("T.fact('deSeen', 'weapon:15').n"), 1)


if __name__ == '__main__':
    unittest.main()
