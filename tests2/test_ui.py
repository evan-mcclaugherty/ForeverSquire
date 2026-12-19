"""The companion, its arrow, the row and item tooltips, the vendor and mail popups and the Settings page
(UI-01..27, UI-33..38, CITY-02/03/18, SELL-09/10, MAIL-20, GEAR-08), in the mock client."""
import math
import re
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
ME = 'Corwin Idlewood-Normal'

# What the mock lacks, added before the addon loads (tests/wow_mock.lua is the old addon's, frozen).
EXTEND = r"""
M.combat = false
InCombatLockdown = function() return M.combat end
GetPlayerFacing = function() return M.facing end
IsAltKeyDown = function() return M.alt or false end
HandleModifiedItemClick = function(link) return false end
STANDARD_TEXT_FONT = 'Fonts\\FRIZQT__.TTF'
Enum.TooltipDataType = {Item = 0}
TooltipDataProcessor = {posts = {}}
function TooltipDataProcessor.AddTooltipPostCall(kind, fn) table.insert(TooltipDataProcessor.posts, fn) end
ItemRefTooltip = CreateFrame('GameTooltip')
-- Tooltips keep their lines and their hooks.
for _, t in ipairs({GameTooltip, ItemRefTooltip}) do
    t.lines, t.hooks = {}, {}
    t.SetOwner = function(self, owner) self.owner = owner end
    t.ClearLines = function(self) self.lines = {} end
    t.SetText = function(self, text) self.lines = {text} end
    t.AddLine = function(self, text) table.insert(self.lines, text) end
    t.AddDoubleLine = function(self, l, r) table.insert(self.lines, l .. ' | ' .. r) end
    t.HookScript = function(self, name, fn) self.hooks[name] = self.hooks[name] or {}; table.insert(self.hooks[name], fn) end
    t.GetItem = function(self) if self.item then return self.item[1], self.item[2] end end
    t.GetPrimaryTooltipInfo = function(self) return self.primary end
    t.GetOwner = function(self) return self.owner end
end
function M.clearTip(t) t.lines = {}; for _, fn in ipairs(t.hooks.OnTooltipCleared or {}) do fn(t) end end
"""

# Fixtures: errands as Core/Errands.lua makes them, and NS.Act as the actions builder gives it.
FIXTURES = r"""
T = {pressed = {}}
NS2.Sched.errands = function() return NS2.errands end      -- the tests hand the companion its errands
function T.row(id, title, extra)
    local r = {id = id, kind = 'remind', title = title, stop = 'here', steps = {}}
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
function T.errands(rows, extra)
    local e = {town = 'Stormwind City', inTown = true, rows = rows, stops = {}, nextCity = 0}
    for k, v in pairs(extra or {}) do e[k] = v end
    local left, catchUp = 0, 0
    for _, r in ipairs(rows) do
        if not r.grey then left = left + 1; if not r.ahead then catchUp = catchUp + 1 end end
    end
    e.left, e.caughtUp = left, catchUp == 0
    e.header = (e.inTown and e.town or 'On your journey') .. ' · ' .. left .. ' left' .. (e.caughtUp and ' · Caught up ✓' or '')
    return e
end
function T.show(rows, extra)
    NS2.errands = T.errands(rows, extra)
    NS2.Companion.update(NS2.errands)
end
NS2.Act = {
    label = function(row) return 'Do: ' .. row.title, row.state or 'ready' end,
    secure = function(row) return row.secure end,
    press = function(row, secured) table.insert(T.pressed, {id = row.id, secured = secured}); return 'acting' end,
    list = function(row) return row.list or {} end,
}
W = NS2.Companion.widgets
function T.shown()
    local out = {}
    for _, w in ipairs(W.rows) do if w.row then out[#out + 1] = w.row.id end end
    return table.concat(out, ',')
end
function T.click(i) M.click(W.rows[i].frame) end
function T.printed() return table.concat(M.printed, '\n') end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class UICase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(EXTEND)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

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


class FarmButtonTests(UICase):
    # FARM-28 (11-17, his "1 through 6"): while farming, a box takes the button and gives it back to the farm row;
    # after a /reload (no pick) the farm row is the button
    def farm_rows(self, box=True):
        rows = "T.row('gather', 'Gather 27 Medium Leather', {kind = 'gather'}), "
        if box:
            rows += "T.row('box', 'Pick the lock: Battered Junkbox', {kind = 'pick'}), "
        rows += "T.row('farm', 'Skin Servant of Ilgalar', {kind = 'farm-spot', stop = 'field'})"
        return "{" + rows + "}"

    def test_while_farming_a_box_takes_the_button_and_the_farm_has_it_back(self):
        self.login()
        self.run_lua("NS2.Farming.session = function() return {start = 0} end")
        self.run_lua(f"T.show({self.farm_rows()}, {{inTown = false}})")
        # UI-61 (11-26): the box is the quick button's; the farm row keeps the To do
        self.assertEqual(self.ev("NS2.Companion.quickRow().id"), 'box')
        self.assertEqual(self.ev("NS2.Companion.buttonRow().id"), 'farm')
        self.run_lua(f"T.show({self.farm_rows(box=False)}, {{inTown = false}})")
        self.assertEqual(self.ev("NS2.Companion.buttonRow().id"), 'farm')
        self.assertIsNone(self.ev("NS2.Companion.quickRow()"))

    def test_a_farm_pick_keeps_the_button_only_against_rows_that_are_no_quick_job(self):
        self.login()
        self.run_lua("NS2.Farming.session = function() return {start = 0} end")
        self.run_lua(f"T.show({self.farm_rows(box=False)}, {{inTown = false}}); NS2.Companion.state.pick = 'farm'")
        self.assertEqual(self.ev("NS2.Companion.buttonRow().id"), 'farm')
        self.run_lua(f"T.show({self.farm_rows()}, {{inTown = false}})")
        self.assertEqual(self.ev("NS2.Companion.buttonRow().id"), 'farm')               # UI-61: the box is the quick one's
        self.assertEqual(self.ev("NS2.Companion.quickRow().id"), 'box')

    def test_while_farming_the_poison_row_takes_the_button_and_pulses(self):
        # FIELD-05 with FARM-28 (11-18: "i'm farming but its not popping up to put poisons on")
        self.login()
        self.run_lua("NS2.Farming.session = function() return {start = 0} end")
        rows = ("{T.row('poison', 'Poison your main hand', {kind = 'poison', urgent = true}), "
                "T.row('farm', 'Skin Highland Scytheclaw', {kind = 'farm-spot', stop = 'field'})}")
        self.run_lua(f"T.show({rows}, {{inTown = false}}); NS2.Companion.state.pick = 'farm'")
        # UI-61 (11-26): the poison is the quick button's, pulsing orange; the farm row keeps the To do
        self.assertEqual(self.ev("NS2.Companion.quickRow().id"), 'poison')
        self.assertEqual(self.ev("NS2.Companion.buttonRow().id"), 'farm')
        self.run_lua("NS2.Companion.refresh()")
        self.assertEqual(self.ev("NS2.Companion.state.quickGlow"), 'orange')

    def test_with_no_session_the_list_order_stands(self):
        self.login()
        self.run_lua("NS2.Farming.session = function() return nil end")
        self.run_lua(f"T.show({self.farm_rows(box=False)}, {{inTown = false}})")
        self.assertEqual(self.ev("NS2.Companion.buttonRow().id"), 'gather')

    def test_the_farm_panel_shows_only_while_farming(self):
        self.login()
        self.run_lua("NS2.Farming.session = function() return nil end")
        self.run_lua(f"T.show({self.farm_rows(box=False)}, {{inTown = false}})")
        self.assertFalse(self.ev("W.farm:IsShown()"))
        self.run_lua("""NS2.Farming.session = function() return {start = 0} end
            NS2.Farming.panel = function() return {'Medium Leather: 6 of 27, 21 to go', '32 min', 'Last: +1 Medium Leather'}, false end""")
        self.run_lua(f"T.show({self.farm_rows(box=False)}, {{inTown = false}})")
        self.assertTrue(self.ev("W.farm:IsShown()"))
        self.assertEqual(self.ev("W.farmLines[1]:GetText()"), 'Medium Leather: 6 of 27, 21 to go')


class CompanionRowTests(UICase):
    def test_a_flash_is_no_trip_and_the_arrow_waits_a_second_to_move(self):
        # 11-17: after a buy the plan catches up a moment later; the arrow flicked to the house and back
        self.login()
        bank = "T.row('b', 'Take Linen Cloth', {stop = 'bank', n = 1, placeName = 'the bank'})"
        house = "T.row('h', 'Buy 11 Crawler Claw', {stop = 'house', n = 1, placeName = 'the auction house'})"
        self.run_lua(f"T.show({{{bank}, {house}}}); M.advance(2)")
        self.run_lua(f"T.show({{{house}, {bank}}}); M.advance(0.5)")             # the house leads for half a second
        self.assertEqual(self.ev('NS2.Arrow.state.row.id'), 'b')                   # the arrow still on the bank
        self.run_lua(f"T.show({{{bank}, {house}}}); M.advance(2)")
        places = [e['place'] for e in self.ev("NS2.store:log('trips')").values()]
        self.assertEqual(places, ['the bank'])                                      # the flash never logged
        self.run_lua(f"T.show({{{house}, {bank}}}); M.advance(2)")                  # a real move: after a second
        self.assertEqual(self.ev('NS2.Arrow.state.row.id'), 'h')

    def test_at_a_place_whose_row_is_done_the_arrow_waits_for_the_plan(self):
        # UI-42d (11-19: a crate filled at the bank, the arrow to the house, then back to the bank for the sealed crate)
        self.login()
        self.run_lua("T.here = NS2.Pos.read()")
        bank = "T.row('b', 'Fill Waylaid Crate', {stop = 'bank', n = 1, placeName = 'the bank', place = T.here})"
        house = "T.row('h', 'Post Copper Ore', {stop = 'house', n = 2, placeName = 'the auction house', place = {map = 1, x = 0.9, y = 0.9}})"
        self.run_lua(f"T.show({{{bank}, {house}}}); M.advance(2)")
        self.run_lua(f"NS2.planRev = NS2.store:rev() - 1; T.show({{{house}}}); M.advance(2)")      # done; the plan behind
        self.assertEqual(self.ev('NS2.Arrow.state.row.id'), 'b')                                  # stays at the bank
        self.run_lua("NS2.planRev = NS2.store:rev(); NS2.Companion.update(NS2.errands); M.advance(2)")  # caught up
        self.assertEqual(self.ev('NS2.Arrow.state.row.id'), 'h')

    def test_each_new_place_the_arrow_leads_to_is_logged(self):
        # UI-42, 11-17: "look at my trip history. its like bank > ah > bank > vendor > bank > trainer"
        self.login()
        bank = "T.row('b', 'Take Linen Cloth', {stop = 'bank', n = 1, placeName = 'the bank', rule = 'PROF-01', why = 'For the kilts'})"
        bank2 = "T.row('b2', 'Bank 1 stack', {stop = 'bank', n = 1, placeName = 'the bank'})"
        house = "T.row('h', 'Post Copper Ore', {stop = 'house', n = 2, placeName = 'the auction house'})"
        self.run_lua(f"T.show({{{bank}, {house}}}); M.advance(2); T.show({{{bank2}, {house}}}); M.advance(2); "
                     f"T.show({{{house}}}); M.advance(2); T.show({{{bank}}}); M.advance(2)")
        log = "NS2.store:log('trips')"
        self.assertEqual(self.ev(f'#{log}'), 3)                                   # the bank, the house, the bank again
        self.assertEqual(self.ev(f'{log}[1].place'), 'the bank')
        self.assertEqual(self.ev(f'{log}[1].why'), 'For the kilts')
        self.assertEqual(self.ev(f'{log}[2].place'), 'the auction house')
        self.assertEqual(self.ev(f'{log}[3].place'), 'the bank')

    def test_the_header_shows_the_town_the_rows_left_and_caught_up(self):
        self.login()
        self.run_lua("T.show({T.row('a', 'Sell junk (3)', {stop = 'vendor:66', n = 1, placeName = 'Corina'})})")
        title = self.ev('W.title:GetText()')
        self.assertEqual(title, 'Stormwind City · 1 left')
        self.run_lua("T.show({T.row('a', 'Craft ahead', {ahead = true})})")
        title = self.ev('W.title:GetText()')
        self.assertIn('Caught up', title)
        self.assertNotIn('✓', title)                                   # Q-UI-01: a texture, not the glyph
        self.assertIn('ReadyCheck-Ready', title)

    def test_ten_rows_show_then_the_line_under_says_how_many_more(self):
        self.login()
        self.run_lua("""
            local rows = {}
            for i = 1, 14 do rows[i] = T.row('r' .. i, 'Row ' .. i) end
            T.show(rows)
        """)
        self.assertEqual(self.ev('T.shown()'), ','.join(f'r{i}' for i in range(1, 11)))
        self.assertEqual(self.ev('W.moreText:GetText()'), '4 more below: scroll')
        self.run_lua("W.rows[1].frame.scripts.OnMouseWheel(W.rows[1].frame, -1)")   # the wheel scrolls (UI-18)
        self.assertEqual(self.ev('T.shown()'), ','.join(f'r{i}' for i in range(2, 12)))
        self.assertEqual(self.ev('W.moreText:GetText()'), '1 above, 3 below')

    def test_the_button_follows_its_label_without_a_new_plan(self):
        # 11-16: the button kept "Waiting for the house..." after the price came; a press bought
        self.login()
        self.run_lua("T.waiting = true; NS2.Act.label = function(row) if T.waiting then return 'Waiting for the house...', 'busy' end "
                     "return 'Buy 1 Crawler Claw for 20c', 'ready' end; T.show({T.row('r1', 'Buy 1 Crawler Claw')})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Waiting for the house...')
        self.run_lua("T.waiting = false; M.advance(0.6)")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Buy 1 Crawler Claw for 20c')

    def test_a_click_picks_a_row_and_a_second_click_does_it(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'first'), T.row('r2', 'second')})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: first')
        self.run_lua("T.click(2)")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: second')
        self.assertEqual(self.ev('#T.pressed'), 0)
        self.run_lua("T.click(2)")
        self.assertEqual(self.ev('T.pressed[1].id'), 'r2')
        self.assertEqual(self.ev('T.shown()'), 'r1,r2')                 # a click never removes a row (UI-06)

    def test_a_done_row_returns_the_button_to_the_first_row(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'first'), T.row('r2', 'second'), T.row('r3', 'third')}); T.click(2)")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: second')
        self.run_lua("T.show({T.row('r1', 'first'), T.row('r3', 'third')})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: first')

    def test_a_greyed_row_is_never_the_buttons_but_a_click_points_the_arrow(self):
        self.login()
        self.run_lua("""
            T.show({T.row('g1', 'Buy 5 Flash Powder', {grey = 'Not in Stormwind City: done in the next town that has it',
                        place = {wx = 5100, wy = 4000, map = 1453, x = 0.51, y = 0.4}, placeName = 'Jasper Fel', stop = 'vendor:5'}),
                    T.row('r2', 'Take Hearthstone', {stop = 'bank'})})
        """)
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Take Hearthstone')
        self.assertEqual(self.ev('W.rows[1].right:GetText()'), 'Not in Stormwind City')
        self.run_lua("T.click(1)")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Take Hearthstone')
        self.assertEqual(self.ev('NS2.Arrow.state.row.id'), 'g1')
        self.assertEqual(self.ev('W.status:GetText()'), 'Not in Stormwind City: done in the next town that has it')
        self.assertIsNone(self.ev('M.waypoint'))                       # ROUTE-20g: an NPC's stop has no pin (11-26)
        self.run_lua("T.click(1)")
        self.assertEqual(self.ev('#T.pressed'), 0)                    # one press does one thing, never a grey row

    def test_a_row_whose_press_can_do_nothing_now_is_passed_over(self):
        # UI-08 (11-16: "Make 1 Cooked Crab Claw" held the button with "Its reagents are not in your bags",
        # then "Log into Corwin Idlewood", while a vendor's buy waited)
        self.login()
        self.run_lua("""
            NS2.Act.kinds = {craft = {label = function(row) return 'Its reagents are not in your bags', 'grey' end},
                login = {label = function(row) return row.title, 'grey' end}}
            T.show({T.row('c1', 'Make 1 Cooked Crab Claw', {kind = 'craft'}), T.row('l1', 'Log into Corwin Idlewood', {kind = 'login'}),
                    T.row('v1', 'Buy 20 Bright Baubles', {kind = 'vendor-buy', stop = 'vendor:5'})})
        """)
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Buy 20 Bright Baubles')
        self.assertEqual(self.ev('T.shown()'), 'c1,l1,v1')                 # the rows stay as they are
        self.run_lua("T.show({T.row('c1', 'Make 1 Cooked Crab Claw', {kind = 'craft'})})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Make 1 Cooked Crab Claw')   # nothing else: as before

    def test_a_mail_row_kept_back_greys_in_place_and_the_button_goes_on(self):
        # MAIL-20a (11-16: "when i clicked to skip it and closed the mail it stayed on Mail Corwin tidwell and
        # the todo's didn't continue")
        self.login()
        self.run_lua("""
            NS2.Act.kinds = {['mail-send'] = {label = function(row) return 'Kept back this visit: press to see the list', 'grey' end,
                skipped = function(row) return 'kept back' end}}
            T.show({T.row('m', 'Mail Corwin Tidwell (1)', {kind = 'mail-send', stop = 'mailbox'}),
                    T.row('b', 'Take 2 from the bank', {kind = 'bank-take', stop = 'bank'})})
            M.fire('MAIL_SHOW')
        """)
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Take 2 from the bank')   # the open box's row gives way
        self.assertEqual(self.ev('T.shown()'), 'm,b')                                    # greyed in place, never gone
        self.assertEqual(self.ev('W.rows[1].right:GetText()'), 'kept back')
        self.assertEqual(self.ev('NS2.Companion.footText()'), 'Ready to leave? 1 first')

    def test_go_now_keeps_only_what_a_fight_needs(self):
        # UI-40 (11-16: "maybe i got invited to a dungeon and i need to go NOW but i don't want to go unprepared")
        self.login()
        self.run_lua("""
            T.show({T.row('c', 'Make 3 Basic Campfire Kit', {kind = 'craft', steps = {{kind = 'craft', tier = 'fight', rule = 'PROF-01'}}}),
                    T.row('f', 'Buy 1 Flint and Tinder', {kind = 'house-buy', stop = 'house', steps = {{tier = 'fight', rule = 'CAMP-10'}}}),
                    T.row('d', 'Buy 20 Refreshing Spring Water', {kind = 'vendor-buy', stop = 'vendor:9', steps = {{tier = 'fight', rule = 'FIGHT-05'}}}),
                    T.row('r', 'Repair', {kind = 'repair', stop = 'vendor:9'}),
                    T.row('t', 'Train level 14 spells', {kind = 'train', stop = 'trainer:5', steps = {{tier = 'training', rule = 'TRAIN-01'}}}),
                    T.row('j', 'Sell junk (10)', {kind = 'vendor-sell', stop = 'vendor:9', steps = {{tier = 'ahead', rule = 'SELL-05'}}})})
        """)
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Make 3 Basic Campfire Kit')
        # UI-55b: Ready to leave town, a line of the companion's menu (was the rail's icon, before that "Go now")
        ready = "(function() for _, it in ipairs(NS2.Companion.menuItems()) do if it.key == 'ready' then return it.text end end end)()"
        self.assertEqual(self.ev(ready), 'Ready to leave town: off')
        self.run_lua("NS2.Companion.toggleMenu(); for _, ln in ipairs(W.menu.lines) do if ln.item and ln.item.key == 'ready' then "
                     "ln.button.scripts.OnClick(ln.button) end end")
        self.assertEqual(self.ev(ready), 'Ready to leave town: on')
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Buy 20 Refreshing Spring Water')
        self.assertEqual(self.ev('T.shown()'), 'c,f,d,r,t,j')                        # nothing vanishes
        self.assertEqual(self.ev('W.rows[1].right:GetText()'), 'next visit')
        self.assertEqual(self.ev('W.rows[5].right:GetText()'), 'next visit')         # training waits too
        self.assertNotEqual(self.ev('W.rows[6].right:GetText()'), 'next visit')      # UI-40a: junk sells for the room
        self.assertEqual(self.ev('NS2.Companion.headerText()'), 'Getting ready to leave · 3 left')
        self.assertEqual(self.ev('NS2.Companion.footText()'), 'Getting ready: 3 before you go')
        self.run_lua("T.show({T.row('c', 'Make 3 Basic Campfire Kit', {kind = 'craft', steps = {{kind = 'craft', tier = 'fight', rule = 'PROF-01'}}})})")
        self.assertIn('ready: go', self.ev('NS2.Companion.headerText()'))
        self.run_lua("T.show({T.row('x', 'Gather 10 Peacebloom', {kind = 'gather'})}, {inTown = false})")
        self.assertFalse(self.ev('NS2.Companion.state.goNow'))                        # it ends on leaving town
        self.assertFalse(self.ev('NS2.Companion.goGrey(NS2.errands.rows[1])'))

    def test_the_right_column_reads_the_stop_and_name_or_here(self):
        self.login()
        # The mock stands him at world (5000, 4000).
        self.run_lua("""
            T.show({T.row('r1', 'Sell junk', {stop = 'vendor:67', n = 2, placeName = 'Corina', place = {wx = 5100, wy = 4000}}),
                    T.row('r2', 'Collect your mail', {stop = 'mailbox', n = 1, placeName = 'the mailbox', place = {wx = 5003, wy = 4002}}),
                    T.row('r3', 'Open Battered Junkbox', {stop = 'here'})})
        """)
        self.assertEqual(self.ev('W.rows[1].right:GetText()'), '2 · Corina')
        self.assertEqual(self.ev('W.rows[2].right:GetText()'), 'here')
        self.assertEqual(self.ev('W.rows[3].right:GetText()'), 'here')

    def test_an_urgent_row_turns_the_border_red(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Ammo: 1 stack left', {urgent = true})}, {inTown = false})")
        self.assertTrue(self.ev('NS2.Companion.state.urgent'))
        self.assertTrue(self.ev('W.glow:IsShown()'))

    def test_catching_up_comes_before_getting_ahead(self):
        self.login()
        self.run_lua("T.show({T.row('a1', 'Make 4 Camp Tents', {ahead = true}), T.row('r2', 'Sell junk (3)')})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Sell junk (3)')     # CITY-02
        self.run_lua("T.show({T.row('a1', 'Make 4 Camp Tents', {ahead = true})})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Make 4 Camp Tents')

    def test_the_next_and_previous_keys_move_the_pick_over_doable_rows(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'first'), T.row('g', 'far', {grey = 'Waits for gold'}), T.row('r3', 'third')})")
        self.run_lua("ArthasForever2Step(1)")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: third')
        self.run_lua("ArthasForever2Step(1)")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: first')

    def test_nothing_to_do_and_caught_up(self):
        self.login()
        self.run_lua("T.show({})")
        self.assertIn('Caught up', self.ev('W.buttonText:GetText()'))
        self.run_lua("T.show({}, {inTown = false})")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Nothing to do')

    def test_an_old_status_line_clears_after_a_minute(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'first')}); NS2.Companion.say('Sold 3 stacks')")
        self.assertEqual(self.ev('W.status:GetText()'), 'Sold 3 stacks')
        self.run_lua("M.clock = M.clock + 61; NS2.Companion.tick()")
        self.assertEqual(self.ev('W.status:GetText()'), '')


class BigButtonTests(UICase):
    def test_the_secure_aim_is_set_out_of_combat_only(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Open Battered Junkbox', {secure = {type = 'item', item = '0 5'}})})")
        self.assertEqual(self.ev('W.button:GetAttribute("type")'), 'item')
        self.assertEqual(self.ev('W.button:GetAttribute("item")'), '0 5')
        # A fight starting: the aim comes off while it still can (Q-SEC-14).
        self.run_lua("M.fire('PLAYER_REGEN_DISABLED'); M.combat = true")
        self.assertIsNone(self.ev('W.button:GetAttribute("type")'))
        self.run_lua("W.button.scripts.PreClick(W.button, 'LeftButton', true)")
        self.assertIsNone(self.ev('W.button:GetAttribute("type")'))   # never touched in combat (Q-SEC-13)
        self.run_lua("M.combat = false; M.fire('PLAYER_REGEN_ENABLED')")
        self.assertEqual(self.ev('W.button:GetAttribute("item")'), '0 5')

    def test_the_aim_follows_the_row_and_clears_for_a_plain_row(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Learn Pincer Bites', {secure = {type = 'item', item = '0 5'}}), T.row('r2', 'Sell junk')})")
        self.run_lua("T.click(2); W.button.scripts.PreClick(W.button, 'LeftButton', true)")
        self.assertIsNone(self.ev('W.button:GetAttribute("type")'))
        self.assertIsNone(self.ev('W.button:GetAttribute("item")'))

    def test_one_press_acts_once(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Sell junk')})
            W.button.scripts.PostClick(W.button, 'LeftButton', true)
            W.button.scripts.PostClick(W.button, 'LeftButton', false)
        """)
        self.assertEqual(self.ev('#T.pressed'), 1)                    # Q-SEC-15

    def test_the_press_is_told_when_the_template_acted(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Open Battered Junkbox', {secure = {type = 'item', item = '0 5'}})})
            W.button.scripts.PreClick(W.button, 'LeftButton', true)
            W.button.scripts.PostClick(W.button, 'LeftButton', true)
        """)
        self.assertEqual(self.ev('T.pressed[1].id'), 'r1')
        self.assertTrue(self.ev('T.pressed[1].secured'))               # Q-SEC-16

    def test_the_up_half_of_a_press_never_acts_on_another_row(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Open Battered Junkbox', {secure = {type = 'item', item = '0 5'}}),
                    T.row('r2', 'Learn Pincer Bites', {secure = {type = 'item', item = '0 9'}})})
            W.button.scripts.PreClick(W.button, 'LeftButton', true)
            W.button.scripts.PostClick(W.button, 'LeftButton', true)
            T.show({T.row('r2', 'Learn Pincer Bites', {secure = {type = 'item', item = '0 9'}})})
            W.button.scripts.PreClick(W.button, 'LeftButton', false)
        """)
        # its row is done: the up runs nothing (Q-SEC-15b: only the down acts, the up's type is held back)
        self.assertIsNone(self.ev('W.button:GetAttribute("type")'))
        self.run_lua("W.button.scripts.PostClick(W.button, 'LeftButton', false)")
        self.assertEqual(self.ev('#T.pressed'), 1)

    def test_a_click_on_a_picked_secure_row_asks_for_the_button(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Open Battered Junkbox', {secure = {type = 'item', item = '0 5'}})}); T.click(1); T.click(1)")
        self.assertEqual(self.ev('#T.pressed'), 0)                    # UI-09: only his press on the button
        self.assertIn('big button', self.ev('W.status:GetText()'))

    def test_the_binding_names_are_set(self):
        self.login()
        self.assertEqual(self.ev("_G['BINDING_NAME_CLICK ArthasForever2Button:LeftButton']"), 'Do the picked to-do')
        self.assertEqual(self.ev("W.button.name"), 'ArthasForever2Button')


class CounterTests(UICase):
    def test_at_a_vendor_the_button_follows_its_row_and_closing_returns_to_to_do(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Take Hearthstone', {stop = 'bank'}),
                    T.row('r2', 'Buy 20 Refreshing Spring Water', {stop = 'vendor:66', kind = 'vendor-buy'}),
                    T.row('r3', 'Sell junk (3)', {stop = 'vendor:66', kind = 'vendor-sell'})})
            M.npcGUID = 'Creature-0-1-2-3-67-4'
            NS2.Companion.counterOpened('vendor', 67)
        """)
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Sell junk (3)')   # junk sells at any vendor; a buy at its own
        self.run_lua("M.fire('MERCHANT_CLOSED')")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Take Hearthstone')
        self.run_lua("M.npcGUID = 'Creature-0-1-2-3-66-4'; M.fire('MERCHANT_SHOW')")
        self.assertEqual(self.ev('W.buttonText:GetText()'), 'Do: Buy 20 Refreshing Spring Water')


class ReadyToLeaveTests(UICase):
    def test_ready_to_leave_says_what_is_left_and_keeps_a_snapshot(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Take Hearthstone', {stop = 'bank'}), T.row('r2', 'Make 4 Camp Tents', {ahead = true}),
                    T.row('g', 'Buy Flash Powder', {grey = 'Not in Stormwind City: done in the next town that has it'})})
            M.printed = {}
            SlashCmdList.ARTHASFOREVERTWO('ready')
        """)
        printed = self.ev('T.printed()')
        self.assertIn('Not yet: 1 before you leave.', printed)
        self.assertIn('  Take Hearthstone', printed)
        self.assertIn('Getting ahead: 1 more, if you like.', printed)
        self.assertIn('Not here: 1 for another town.', printed)
        self.assertEqual(self.ev('W.footText:GetText()'), 'Ready to leave? 1 first')
        self.assertEqual(self.ev('ArthasForever2DB.snaps[1].reason'), 'ready to leave')
        self.run_lua("T.show({T.row('r2', 'Make 4 Camp Tents', {ahead = true})})")
        self.assertTrue(self.ev('W.footText:GetText()').startswith('Ready to leave |T'))
        self.run_lua("M.printed = {}; M.click(W.foot)")
        self.assertIn('Ready to leave: caught up.', self.ev('T.printed()'))

    def test_entering_a_town_says_once_and_leaving_says_what_is_left(self):
        self.login()
        self.run_lua("""
            M.printed = {}
            T.show({T.row('r1', 'Take Hearthstone', {stop = 'bank', n = 1})}, {stops = {{n = 1, key = 'bank'}, {n = 2, key = 'mailbox'}}})
            T.show({T.row('r1', 'Take Hearthstone', {stop = 'bank', n = 1})}, {stops = {{n = 1, key = 'bank'}}})
        """)
        self.assertEqual(self.ev('T.printed()').count('Stormwind City: 2 stops, the nearest first.'), 1)
        self.run_lua("T.show({}, {inTown = false, town = nil})")
        self.assertIn('Left Stormwind City with 1 errand for the next town.', self.ev('T.printed()'))
        self.run_lua("""
            T.show({}, {town = 'Ironforge', stops = {}})
            T.show({}, {inTown = false, town = nil})
        """)
        self.assertIn('Ironforge done.', self.ev('T.printed()'))


class MovingTests(UICase):
    def setUp(self):
        super().setUp()
        self.login("""
            M.stops, M.starts = 0, 0
        """)
        self.run_lua("""
            local f = W.frame
            f.StartMoving = function() M.starts = M.starts + 1 end
            f.StopMovingOrSizing = function() if M.combat then M.blocked = true end; M.stops = M.stops + 1 end
            f.GetPoint = function() return 'TOPLEFT', UIParent, 'TOPLEFT', 120, -80 end
            T.show({T.row('r1', 'first')})
        """)

    def test_it_drags_by_its_header_and_keeps_its_place_for_all_characters(self):
        self.run_lua("W.head.scripts.OnDragStart(W.head); W.head.scripts.OnDragStop(W.head)")
        self.assertEqual(self.ev('M.stops'), 1)
        pos = 'ArthasForever2DB.facts.settings.account.v.companion.pos'
        self.assertEqual(self.ev(f'{pos}[1]'), 'TOPLEFT')
        self.assertEqual(self.ev(f'{pos}[3]'), 120)
        self.assertEqual(self.ev(f'{pos}[4]'), -80)

    def test_it_never_moves_in_combat(self):
        self.run_lua("W.head.scripts.OnDragStart(W.head); M.fire('PLAYER_REGEN_DISABLED'); M.combat = true")
        self.assertEqual(self.ev('M.stops'), 1)                       # ended before the lock (Q-SEC-14)
        self.run_lua("W.head.scripts.OnDragStop(W.head); W.head.scripts.OnDragStart(W.head)")
        self.assertEqual(self.ev('M.stops'), 1)
        self.assertEqual(self.ev('M.starts'), 1)                      # no drag begins in combat
        self.assertIsNone(self.ev('M.blocked'))

    def test_a_locked_companion_does_not_drag(self):
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('companion lock'); W.head.scripts.OnDragStart(W.head)")
        self.assertEqual(self.ev('M.starts'), 0)

    def test_it_folds_to_the_button(self):
        self.run_lua("NS2.Companion.fold()")
        self.assertFalse(self.ev('W.rows[1].frame:IsShown()'))
        self.assertTrue(self.ev('W.button:IsShown()'))
        self.assertTrue(self.ev('ArthasForever2DB.facts.settings.account.v.companion.folded'))

    def test_open_hides_it_until_the_big_window_closes(self):
        self.run_lua("NS2.Companion.openWindow()")
        self.assertFalse(self.ev('W.frame:IsShown()'))
        self.run_lua("NS2.SettingsPage.hide()")
        self.assertTrue(self.ev('W.frame:IsShown()'))


class ArrowTests(UICase):
    def test_the_bearing_follows_the_games_axes(self):
        self.login()
        aim = lambda here, dest, facing: self.ev(f'NS2.Arrow.aim({here}, {dest}, {facing}).rel')
        # Q-MAP-05: world x is north, world y is west; facing 0 is north, left positive.
        self.assertAlmostEqual(aim('{wx = 0, wy = 0}', '{wx = 0, wy = 100}', 0), math.pi / 2)       # due west
        self.assertAlmostEqual(aim('{wx = 0, wy = 0}', '{wx = 0, wy = -100}', 0), -math.pi / 2)     # due east
        self.assertAlmostEqual(aim('{wx = 0, wy = 0}', '{wx = 100, wy = 0}', 0), 0)                 # ahead
        self.assertAlmostEqual(aim('{wx = 0, wy = 0}', '{wx = 0, wy = 100}', math.pi / 2), 0)       # facing west
        self.assertAlmostEqual(abs(aim('{wx = 0, wy = 0}', '{wx = -100, wy = 0}', 0)), math.pi)     # behind

    def test_green_ahead_gold_to_the_side_red_behind(self):
        self.login()
        self.assertEqual(self.ev('NS2.Arrow.color(0.1)[1]'), 0.25)
        self.assertEqual(self.ev('NS2.Arrow.color(1.2)[1]'), 1)
        self.assertEqual(self.ev('NS2.Arrow.color(1.2)[2]'), 0.82)
        self.assertEqual(self.ev('NS2.Arrow.color(3.0)[2]'), 0.35)

    def test_yards_minutes_here_a_long_trip_and_across_the_sea(self):
        self.login()
        text = lambda dest, here='{wx = 0, wy = 0, continent = 0}': self.lua.eval(
            f'function() local d = {dest}; local a, b = NS2.Arrow.text(d, NS2.Arrow.aim({here}, d, 0)); return a .. " / " .. b end')()
        self.assertEqual(text("{title = 'Corina', wx = 3, wy = 2, continent = 0}"), 'Corina / Here')
        self.assertEqual(text("{title = 'Corina', wx = 100, wy = 0, continent = 0}"), 'Corina / 100 yd, under a minute')
        self.assertEqual(text("{title = 'Tharynn', wx = 5000, wy = 0, continent = 0, zone = 'Elwynn Forest', x = 0.42, y = 0.65}"),
                         'Tharynn / Elwynn Forest (42, 65), about 12 min')
        self.assertEqual(text("{title = 'Kyrai', wx = 50, wy = 0, continent = 1, zone = 'Orgrimmar'}"),
                         'Kyrai / Across the sea: Orgrimmar')

    def test_the_arrow_points_at_the_picked_row_and_says_here_within_six_yards(self):
        self.login()
        self.run_lua("""
            M.facing = 0
            T.show({T.row('r1', 'Sell junk', {stop = 'vendor:67', n = 1, placeName = 'Corina', place = {wx = 5100, wy = 4000}}),
                    T.row('r2', 'Collect your mail', {stop = 'mailbox', n = 2, placeName = 'the mailbox', place = {wx = 5004, wy = 4000}})})
        """)
        self.assertEqual(self.ev('NS2.Arrow.shown.top'), 'Corina')
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), '100 yd, under a minute')
        self.run_lua("T.click(2)")
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), 'Here')

    def test_at_a_crafts_station_the_arrow_waits_before_leading_away(self):
        # UI-42e (11-22, his partner at Therum Deepforge: the arrow to the bank 500 yd off and back, three times in a minute)
        self.login()
        self.run_lua("""
            T.near = {wx = 5002, wy = 4000}; T.far = {wx = 5500, wy = 4000}
            T.show({T.row('c1', 'Make 2 Copper Modulator', {kind = 'craft', stop = 'trainer:1', place = T.near}),
                    T.row('b1', 'Bank 2 stacks', {kind = 'bank-put', stop = 'bank', place = T.far})})
            T.a = NS2.Companion.steadyRow()
        """)
        self.assertEqual(self.ev('T.a.id'), 'c1')
        self.run_lua("""                                             -- a moment between casts: the craft greys
            T.show({T.row('c1', 'Make 2 Copper Modulator', {kind = 'craft', stop = 'trainer:1', place = T.near, grey = 'Its reagents are not in your bags'}),
                    T.row('b1', 'Bank 2 stacks', {kind = 'bank-put', stop = 'bank', place = T.far})})
            NS2.Companion.steadyRow(); M.advance(3); T.a = NS2.Companion.steadyRow()""")
        self.assertEqual(self.ev('T.a.id'), 'c1')                                    # 3 s on: still the station
        self.run_lua("M.advance(6); T.a = NS2.Companion.steadyRow()")
        self.assertEqual(self.ev('T.a.id'), 'b1')                                    # past 8 s: it leads away

    def test_no_pin_says_why(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Open Battered Junkbox', {stop = 'here'})})")
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), 'Done where you stand')     # UI-14

    def test_his_own_pin_leads_until_a_pick_or_thirty_minutes(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Sell junk', {stop = 'vendor:67', placeName = 'Corina', place = {wx = 5100, wy = 4000}})})
            NS2.Arrow.pin({wx = 6000, wy = 4000, map = 1453, x = 0.6, y = 0.4}, 'Tharynn', true)
        """)
        self.assertEqual(self.ev('NS2.Arrow.destination(W.rows[1].row).title'), 'Tharynn')
        self.run_lua("M.server = M.server + 31 * 60")
        self.assertEqual(self.ev('NS2.Arrow.destination(W.rows[1].row).title'), 'Corina')
        self.run_lua("NS2.Arrow.pin({wx = 6000, wy = 4000}, 'Tharynn', true); T.click(1)")
        self.assertEqual(self.ev('NS2.Arrow.destination(W.rows[1].row).title'), 'Corina')   # a pick ends it (UI-25)

    def test_a_row_with_no_place_shows_a_pin_only_while_it_is_fresh(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Bank 3 stacks', {stop = 'bank#put'})})
            NS2.Arrow.pin({wx = 6000, wy = 4000}, 'the bank')
        """)
        self.assertEqual(self.ev('NS2.Arrow.destination(W.rows[1].row).title'), 'the bank')
        self.run_lua("M.server = M.server + 6 * 60")
        self.assertIsNone(self.ev('(NS2.Arrow.destination(W.rows[1].row))'))
        self.assertEqual(self.ev('select(2, NS2.Arrow.destination(W.rows[1].row))'), 'No place known for this yet')

    def test_never_tomtom_and_no_arrow_or_check_glyphs(self):
        for name in ('Companion', 'Arrow', 'Tooltip', 'Popups', 'Settings'):
            text = (ADDON / 'UI' / f'{name}.lua').read_text(encoding='utf-8')
            code = '\n'.join(re.sub(r'--.*$', '', line) for line in text.splitlines())
            self.assertNotIn('TomTom', code, name)                                      # UI-22
            for glyph in '✓✔→←↑↓➜':
                self.assertNotIn(glyph, text, name)                                     # Q-UI-01


class RowTooltipTests(UICase):
    def test_hovering_a_row_explains_why_and_the_bigger_plan(self):
        # UI-03a (11-16: "i don't need the 'what' because that is already on the line in the companion. i just
        # need a clean deeper understand of why we are doing what we are doing, and how it is connected to our
        # bigger plan ... i don't need how or where")
        self.login()
        self.run_lua(f"""
            NS2.plan = {{wants = {{}}, reminders = {{}}, stacks = {{['{ME}|bags|0|1'] = {{stack = {{char = '{ME}', item = '90201', place = 'bags'}},
                parts = {{{{count = 3, fate = 'vendor', value = 15, why = 'Grey items are junk'}}}}}}}}}}
            T.show({{T.row('r1', 'Sell junk (2)', {{stop = 'vendor:67', n = 1, placeName = 'Corina', place = {{wx = 5100, wy = 4000}},
                kind = 'vendor-sell', why = 'Grey items are junk', steps = {{
                    {{kind = 'vendor-sell', item = '90201', name = 'Broken Fang', count = 3, stack = '{ME}|bags|0|1', why = 'Grey items are junk', value = 15}},
                    {{kind = 'vendor-sell', item = '2589', name = 'Linen Cloth', count = 1, why = 'Grey items are junk', value = 5}}}}}})}})
            W.rows[1].frame.scripts.OnEnter(W.rows[1].frame)
        """)
        lines = list(self.ev('GameTooltip.lines').values())
        text = '\n'.join(lines)
        self.assertEqual(lines, ['Sell junk (2)', 'Why', '   Grey items are junk.', 'The bigger plan',
                                 '   Nothing in your plans needs these, so they become gold and bag room.',
                                 'Good to know', '   It brings in about 20c.'], text)

    def test_a_buy_for_a_craft_names_the_craft_and_the_money_list(self):
        self.login()
        self.run_lua(f"""
            NS2.plan = {{stacks = {{}}, wants = {{[4] = {{craft = 'k1', why = 'For 5 Enchanted Lute: a camp item'}}}},
                reminders = {{{{id = 'craft:k1', text = 'Make 5 Enchanted Lute', why = 'A camp item'}}}}}}
            T.show({{T.row('b1', 'Buy 5 Simple Wood', {{kind = 'vendor-buy', stop = 'vendor:9', steps = {{
                {{kind = 'vendor-buy', item = '4470', name = 'Simple Wood', count = 5, cost = 304, want = 4, tier = 'fight',
                  why = 'For 5 Enchanted Lute: a camp item'}}}}}})}})
            W.rows[1].frame.scripts.OnEnter(W.rows[1].frame)
        """)
        lines = list(self.ev('GameTooltip.lines').values())
        self.assertIn('   For 5 Enchanted Lute: a camp item.', lines)
        self.assertIn('   Then: Make 5 Enchanted Lute.', lines)
        self.assertTrue(any('first on your money list' in l for l in lines), lines)
        self.assertIn('   It costs about 3s 4c in all.', lines)
        for gone in ('What', 'How', 'Where'):
            self.assertNotIn(gone, lines)

    def test_a_greyed_row_says_why_not_now(self):
        self.login()
        self.run_lua("""
            T.show({T.row('g', 'Train your level 20 spells', {grey = 'Waits for gold', stop = 'trainer:5', placeName = 'Wu Shen'})})
            W.rows[1].frame.scripts.OnEnter(W.rows[1].frame)
        """)
        self.assertIn('   Not now: Waits for gold.', list(self.ev('GameTooltip.lines').values()))


class ItemTooltipTests(UICase):
    def setUp(self):
        super().setUp()
        self.login('M.give(2589, 20)')
        self.run_lua(f"""
            NS2.store:addRef('prices', {{['2589'] = {{low7 = 25}}}})
            NS2.plan = {{wants = {{{{char = 'Corwin Tidwell-Normal', items = {{'2589'}}, count = 40, have = 0, unmet = 40,
                    why = 'Tailoring materials'}}}},
                stacks = {{['{ME}|bags|0|1'] = {{stack = {{char = '{ME}', item = '2589', place = 'bags'}},
                    parts = {{{{count = 20, fate = 'mail', to = 'Corwin Tidwell-Normal', why = 'Tailoring materials'}}}}}}}}}}
            GameTooltip.item = {{'Linen Cloth', M.link(2589)}}
            GameTooltip.primary = {{getterName = 'GetBagItem', getterArgs = {{0, 1}}}}
        """)

    def hover(self):
        # UI-50: the label's colour taken off, so the words are read
        import re
        self.run_lua("TooltipDataProcessor.posts[1](GameTooltip, {})")
        return [re.sub(r'\|c[0-9a-fA-F]{8}|\|r', '', l) for l in self.ev('GameTooltip.lines').values()]

    def test_hovering_a_stack_shows_the_plan_and_its_worth(self):
        lines = self.hover()
        sentence = self.ev(f"NS2.Why.stack(NS2.plan, '{ME}|bags|0|1')")
        self.assertIn('Plan: ' + sentence, lines)                                     # UI-05
        self.assertIn('Vendor pays | 13c each, 2s 60c for 20', lines)                 # UI-33, UI-50: label | value
        self.assertIn('Likely sells | 25c each, 5s for 20 (checked there)', lines)    # UI-36
        self.assertIn('Held: Corwin Idlewood 20 bags', lines)
        self.assertIn('Needs: Corwin Tidwell 40 more: Tailoring materials', lines)
        self.assertEqual(lines[0], ' ')                                              # UI-50: set apart from the game's

    def test_hovering_a_while_adds_the_lines_once(self):
        first = len(self.hover())
        again = len(self.hover())
        self.assertEqual(first, again)                                               # Q-ITEM-08
        self.run_lua("M.clearTip(GameTooltip)")
        self.assertEqual(len(self.hover()), first)

    def test_a_soulbound_stack_is_never_shown_as_mail_to(self):
        self.run_lua("M.bags[0][1].bound = true")
        lines = self.hover()
        self.assertFalse(any(l.startswith('Plan: Mail') for l in lines))             # UI-35
        self.assertTrue(any(l.startswith('Soulbound') for l in lines))

    def test_a_bag_says_whom_it_would_add_slots_to(self):
        self.run_lua("""
            M.items[4245] = {name = 'Small Silk Pack', sell = 250, class = 1}
            NS2.Readers.readInfo(4245)
            NS2.store:set('bags', 'Corwin Tidwell-Normal', {[0] = {size = 16, items = {}}, [1] = {size = 6, items = {}},
                [5] = {size = 12, reagent = true, items = {}}})
            NS2.store:set('identity', 'Corwin Tidwell-Normal', {name = 'Corwin Tidwell', level = 20})
        """)
        self.run_lua("NS2.store:addRef('guide.bags', {[4245] = 10})")
        lines = list(self.ev("NS2.Tip.itemLines('4245', 1)").values())
        texts = [l['text'] for l in lines]
        fits = next(t for t in texts if t.startswith('Fits: '))
        self.assertIn('Corwin Tidwell 3 empty, over 6', fits)                          # UI-34, UI-50: one line


class AltClickTests(UICase):
    def test_alt_click_pins_the_nearest_vendor(self):
        self.login()
        self.run_lua("""
            NS2.store:set('vendor', 66, {name = 'Tharynn', place = {wx = 5200, wy = 4000, map = 1453, x = 0.52, y = 0.4},
                items = {['2589'] = {price = 25}}})
            NS2.store:set('vendor', 67, {name = 'Corina', place = {wx = 9000, wy = 4000, map = 1453, x = 0.9, y = 0.4},
                items = {['2589'] = {price = 20}}})
            NS2.store:set('sells', '2589', {66, 67})
            M.alt = true; M.printed = {}
            HandleModifiedItemClick(M.link(2589))
        """)
        self.assertIn('Linen Cloth: Tharynn sells it for 25c.', self.ev('T.printed()'))
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Tharynn')
        self.assertTrue(self.ev('NS2.Arrow.state.pin.manual'))
        self.assertEqual(self.ev('M.waypoint.uiMapID'), 1453)

    def test_no_seller_names_who_holds_it_and_pins_the_house(self):
        self.login('M.give(2770, 5)')
        self.run_lua("""
            NS2.store:set('place', 'house', {{wx = 5300, wy = 4000, map = 1453, x = 0.53, y = 0.4}})
            M.alt = true; M.printed = {}
            HandleModifiedItemClick(M.link(2770))
        """)
        printed = self.ev('T.printed()')
        self.assertIn('Copper Ore: no vendor seen sells it. Held by Corwin Idlewood 5.', printed)
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'The auction house')

    def test_a_plain_click_pins_nothing(self):
        self.login()
        self.run_lua("M.alt = false; HandleModifiedItemClick(M.link(2589))")
        self.assertIsNone(self.ev('NS2.Arrow.state.pin'))


class PopupTests(UICase):
    def test_the_vendor_sale_is_shown_most_worth_first_and_a_click_keeps_one_this_visit(self):
        self.login()
        self.run_lua("""
            T.show({T.row('r1', 'Sell junk (2)', {kind = 'vendor-sell', stop = 'vendor:67', list = {
                {item = '90201', name = 'Broken Fang', count = 3, value = 15},
                {item = '2770', name = 'Copper Ore', count = 5, value = 50}}})})
            NS2.Popups.show('sell', W.rows[1].row)
            P = NS2.Popups.widgets
        """)
        # SELL-09a: in sections (Crafting materials before Other), most worth first in each
        self.assertEqual(self.ev('P.rows[1].label:GetText()'), 'Crafting materials · 1')
        self.assertEqual(self.ev('P.rows[2].label:GetText()'), 'Copper Ore x5')
        self.assertEqual(self.ev('P.rows[2].value:GetText()'), '50c')
        self.assertEqual(self.ev('P.rows[3].label:GetText()'), 'Other · 1')
        self.assertEqual(self.ev('P.total:GetText()'), 'Sells 2 stacks for 65c')
        self.run_lua("M.click(P.rows[2].frame)")
        self.assertTrue(self.ev("NS2.Visit.isSkipped('sell', '2770')"))
        self.assertEqual(self.ev('P.rows[2].label:GetText()'), 'Copper Ore x5  (kept this visit)')   # greyed in place
        self.assertEqual(self.ev('P.total:GetText()'), 'Sells 1 stack for 15c')
        self.run_lua("M.click(P.rows[2].frame)")
        self.assertFalse(self.ev("NS2.Visit.isSkipped('sell', '2770')"))           # a second click puts it back
        self.run_lua("M.click(P.go)")
        self.assertEqual(self.ev('T.pressed[1].id'), 'r1')                         # Sell sells the rest
        self.assertFalse(self.ev('NS2.Popups.isShown()'))

    def test_the_mail_shows_every_letter_who_each_stack_and_the_gold(self):
        self.login()
        self.run_lua("""
            T.show({T.row('m', 'Mail Corwin Tidwell (2)', {kind = 'mail-send', stop = 'mailbox', list = {
                {item = '2589', name = 'Linen Cloth', count = 20, to = 'Corwin Tidwell-Normal', value = 100},
                {to = 'Corwin Tidwell-Normal', money = 10000},
                {item = '2770', name = 'Copper Ore', count = 5, to = 'Corwin Ashgrove-Normal', value = 100}}})})
            NS2.Popups.show('mail', W.rows[1].row)
            P = NS2.Popups.widgets
        """)
        rows = [self.ev(f'P.rows[{i}].label:GetText()') for i in range(1, 6)]
        self.assertEqual(rows, ['To Corwin Tidwell: 1 stack and 1g', '   Gold', '   Linen Cloth x20',
                                'To Corwin Ashgrove: 1 stack', '   Copper Ore x5'])
        self.assertEqual(self.ev('P.total:GetText()'), '2 letters, 2 stacks, 1g')
        self.run_lua("M.click(P.rows[3].frame)")
        self.assertTrue(self.ev("NS2.Visit.isSkipped('mail', '2589')"))
        self.assertEqual(self.ev('P.rows[1].label:GetText()'), 'To Corwin Tidwell: 0 stacks and 1g')
        self.assertEqual(self.ev('P.goText:GetText()'), 'Send')

    def test_the_actions_may_name_the_popup_by_the_rows_kind(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Sell junk', {kind = 'vendor-sell', list = {{item = '90201', name = 'Broken Fang', value = 5}}})})")
        self.assertTrue(self.ev("NS2.Popups.show('vendor-sell', W.rows[1].row)"))
        self.assertEqual(self.ev('NS2.Popups.widgets.title:GetText()'), 'Sell to the vendor')
        self.assertTrue(self.ev("NS2.Popups.show('mail-send', W.rows[1].row)"))
        self.assertEqual(self.ev('NS2.Popups.widgets.title:GetText()'), 'Mail to send')

    def test_leaving_the_vendor_closes_its_list(self):
        self.login()
        self.run_lua("T.show({T.row('r1', 'Sell junk', {list = {{item = '90201', name = 'Broken Fang', value = 5}}})}); NS2.Popups.show('sell', W.rows[1].row)")
        self.assertTrue(self.ev('NS2.Popups.isShown()'))
        self.run_lua("M.fire('MERCHANT_CLOSED')")
        self.assertFalse(self.ev('NS2.Popups.isShown()'))


class SettingsTests(UICase):
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua(f"""
            NS2.store:set('identity', 'Corwin Tidwell-Normal', {{name = 'Corwin Tidwell', class = 'ROGUE', level = 20}})
            NS2.store:set('skills', '{ME}', {{Tailoring = {{rank = 100, max = 150}}, Fishing = {{rank = 10, max = 75}}}})
            NS2.store:set('skills', 'Corwin Tidwell-Normal', {{Tailoring = {{rank = 40, max = 75}}, Skinning = {{rank = 1, max = 75}}}})
            SP = NS2.SettingsPage
            SlashCmdList.ARTHASFOREVERTWO('settings')
        """)

    def account(self, field):
        return self.ev(f'(ArthasForever2DB.facts.settings.account or {{v = {{}}}}).v.{field}')

    def test_the_wayfinding_switches_are_on_the_page_and_a_click_switches_one(self):
        # UI-62 (11-26: "there is no beacon settings in /af settings")
        names = self.ev("(function() local o = {} for _, b in ipairs(SP.widgets.ways) do o[#o + 1] = b.t:GetText() end "
                        "return table.concat(o, '|') end)()")
        self.assertEqual(names, 'Compass on|Beacon on|Map route on|Fly glow on|Trail on')
        self.assertTrue(self.ev('SP.widgets.ways[2].b:IsShown()'))
        self.run_lua("SP.widgets.ways[2].b.scripts.OnClick(SP.widgets.ways[2].b)")
        self.assertEqual(self.ev('SP.widgets.ways[2].t:GetText()'), 'Beacon off')
        self.assertTrue(self.account('noBeacon'))

    def test_af_settings_opens_the_page_stating_who_does_what(self):
        self.assertTrue(self.ev('SP.isShown()'))
        text = self.ev('SP.text()')
        self.assertIn('Tailoring: nobody', text)
        self.assertIn('Skinning: nobody', text)
        self.assertNotIn('Alchemy', text)                                         # nobody knows it
        self.assertIn('Upgrade minimum: 50%', text)
        self.assertIn('Corwin Tidwell: playing, First Aid not set, spec not picked', text)

    def test_one_leveler_a_profession_picked_from_its_list(self):
        # UI-51 (11-20: "honestly this is horribly designed, not easy to see or read"): the name opens a pick list
        self.run_lua("""
            for i, w in ipairs(SP.widgets.profs) do if w.data and w.data.label == 'Tailoring' then T.line = i end end
            T.pill = SP.widgets.profs[T.line].pill
            M.click(T.pill.b)
        """)
        self.assertEqual(self.ev('T.pill.t:GetText()'), 'Nobody')
        self.assertTrue(self.ev('SP.pickShown()'))
        P = 'SP.widgets.pick'
        self.assertEqual(self.ev(f'{P}.lines[1].t:GetText()'), 'Corwin Idlewood')       # who knows Tailoring
        self.assertEqual(self.ev(f'{P}.lines[2].t:GetText()'), 'Corwin Tidwell')
        self.assertEqual(self.ev(f'{P}.lines[3].t:GetText()'), 'Nobody')
        self.assertFalse(self.ev(f'{P}.lines[4].b:IsShown()'))
        self.run_lua(f"M.click({P}.lines[1].b)")
        self.assertEqual(self.account("levelers['Tailoring']"), ME)
        self.assertFalse(self.ev('SP.pickShown()'))
        self.assertEqual(self.ev('T.pill.t:GetText()'), 'Corwin Idlewood')
        self.run_lua(f"M.click(T.pill.b); M.click({P}.lines[2].b)")
        self.assertEqual(self.account("levelers['Tailoring']"), 'Corwin Tidwell-Normal')
        self.assertIn('Tailoring: Corwin Tidwell', self.ev('SP.text()'))
        self.run_lua(f"M.click(T.pill.b); M.click({P}.lines[3].b)")
        self.assertIsNone(self.account("levelers['Tailoring']"))
        self.assertEqual(self.ev(f"NS2.Rules.Ctx.leveler(setmetatable({{view = NS2.store:view()}}, NS2.Rules.Ctx), 'Tailoring')"), None)

    def test_a_gathering_profession_may_have_several_levelers(self):
        # PROF-02a (11-20: "wteckless is going to level mining as well while he levels")
        self.run_lua(f"""
            NS2.store:set('skills', '{ME}', {{Tailoring = {{rank = 100, max = 150}}, Skinning = {{rank = 10, max = 75}}}})
            SP.redraw()
            for i, w in ipairs(SP.widgets.profs) do if w.data and w.data.label == 'Skinning' then T.line = i end end
            T.pill = SP.widgets.profs[T.line].pill
            T.pick = function(name)
                M.click(T.pill.b)
                for _, b in ipairs(SP.widgets.pick.lines) do if b.t:GetText() == name then M.click(b.b); return end end
            end
            T.pick('Corwin Tidwell'); T.pick('Corwin Idlewood')
        """)
        self.assertEqual(self.account("levelers['Skinning']"), 'Corwin Tidwell-Normal')
        self.assertTrue(self.account(f"alsoLevel.Skinning['{ME}']"))
        self.assertEqual(self.ev('T.pill.t:GetText()'), 'Corwin Tidwell +1')
        view = "NS2.store:view()"
        self.assertTrue(self.ev(f"NS2.Prof.levels({view}, '{ME}', 'Skinning')"))
        self.assertTrue(self.ev(f"NS2.Prof.levels({view}, 'Corwin Tidwell-Normal', 'Skinning')"))
        self.run_lua("T.pick('Corwin Tidwell')")                                   # the first ticked off: the next is first
        self.assertEqual(self.account("levelers['Skinning']"), ME)
        self.assertIsNone(self.account("alsoLevel.Skinning"))
        self.assertFalse(self.ev(f"NS2.Prof.levels({view}, 'Corwin Tidwell-Normal', 'Skinning')"))

    def test_the_cook_and_the_fisherman(self):
        self.run_lua("SP.cycleCook(); SP.cycleFisherman()")
        self.assertEqual(self.account('cook'), ME)                               # everyone knows Cooking
        self.assertEqual(self.account('fisherman'), ME)                          # only he has Fishing
        self.run_lua("SP.cycleFisherman()")
        self.assertIsNone(self.account('fisherman'))

    def test_resting_and_first_aid_per_character(self):
        self.run_lua("SP.toggle('Corwin Tidwell-Normal', 'resting'); SP.toggle('Corwin Tidwell-Normal', 'firstAid')")
        s = "ArthasForever2DB.facts.settings['Corwin Tidwell-Normal'].v"
        self.assertTrue(self.ev(f'{s}.resting'))
        self.assertTrue(self.ev(f'{s}.firstAid'))
        self.assertIn('Corwin Tidwell: resting, First Aid on', self.ev('SP.text()'))
        self.run_lua("SP.toggle('Corwin Tidwell-Normal', 'resting'); SP.toggle('Corwin Tidwell-Normal', 'firstAid')")
        self.assertIsNone(self.ev(f'{s}.resting'))
        self.assertIs(self.ev(f'{s}.firstAid'), False)                # off is written, never left unset
        self.assertIn('Corwin Tidwell: playing, First Aid off', self.ev('SP.text()'))

    def test_the_spec_pick_and_pressing_it_again_clears_it(self):
        self.run_lua("SP.setSpec('Corwin Tidwell-Normal', 'Combat')")
        s = "ArthasForever2DB.facts.settings['Corwin Tidwell-Normal'].v"
        self.assertEqual(self.ev(f'{s}.spec'), 'Combat')                           # GEAR-08
        self.run_lua("SP.setSpec('Corwin Tidwell-Normal', 'Combat')")
        self.assertIsNone(self.ev(f'{s}.spec'))
        self.run_lua("""
            for i, w in ipairs(SP.widgets.chars) do if w.char == 'Corwin Tidwell-Normal' then T.line = i end end
            M.click(SP.widgets.chars[T.line].spec[3].b)
        """)
        self.assertEqual(self.ev(f'{s}.spec'), 'Subtlety')                        # a rogue's three
        self.assertEqual(self.ev('SP.widgets.chars[T.line].spec[3].t:GetText()'), 'Subtlety')
        # The names are the gear rules' own, so the pick reaches their weights.
        self.assertEqual(self.ev("NS2.SettingsPage.specsOf('DRUID')[2]"), 'Feral Combat')

    def test_the_upgrade_minimum(self):
        self.run_lua("SP.stepUpgrade(1)")
        self.assertEqual(self.account('minUpgrade'), 55)
        self.run_lua("SP.stepUpgrade(-2)")
        self.assertEqual(self.account('minUpgrade'), 45)

    def test_a_switch_rebuilds_the_plan_and_keeps_the_companions_own_settings(self):
        rev = self.ev('NS2.store:rev()')
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('companion lock'); SP.cycleLeveler('Tailoring')")
        self.assertGreater(self.ev('NS2.store:rev()'), rev)
        self.assertTrue(self.account('companion.locked'))
        self.assertEqual(self.account("levelers['Tailoring']"), ME)


    def test_a_profession_nobody_levels_is_asked_once_yes_or_no(self):
        # PROF-03a (11-20: "when they learn a profession they should just get a notification that if they want it
        # auto leveled they have to turn it on with a popup window, which would allow them to hit yes or no")
        self.run_lua("SP.checkAsk()")
        Q = 'SP.askLevelWidgets'
        self.assertTrue(self.ev('SP.askShown()'))
        self.assertEqual(self.ev(f'{Q}.title:GetText()'), 'Level Tailoring on Corwin Idlewood?')
        self.run_lua(f"{Q}.yes.scripts.OnClick({Q}.yes)")
        self.assertEqual(self.account("levelers['Tailoring']"), ME)
        self.assertEqual(self.ev(f'{Q}.title:GetText()'), 'Fishing on Corwin Idlewood?')   # the next one
        self.run_lua(f"{Q}.no.scripts.OnClick({Q}.no)")
        self.assertIsNone(self.account('fisherman'))
        self.assertTrue(self.ev(f"ArthasForever2DB.facts.settings['{ME}'].v.noLevel.Fishing"))
        self.assertFalse(self.ev('SP.askShown()'))
        self.run_lua("SP.checkAsk()")
        self.assertFalse(self.ev('SP.askShown()'))                                # never asked again

    def test_no_question_in_a_fight_or_on_a_resting_character(self):
        self.assertTrue(self.ev('SP.askShown()'))                                 # asked as his skills came in
        self.run_lua("SP.askLevelWidgets.frame:Hide()")
        self.run_lua("M.combat = true; InCombatLockdown = function() return true end; SP.checkAsk()")
        self.assertFalse(self.ev('SP.askShown()'))
        self.run_lua("InCombatLockdown = function() return false end")
        self.run_lua(f"SP.toggle('{ME}', 'resting'); SP.checkAsk()")
        self.assertFalse(self.ev('SP.askShown()'))

    def test_each_character_once_in_its_class_colour(self):
        # UI-51 (11-20: "Sparkwright is on here twice")
        self.run_lua("""RAID_CLASS_COLORS = {ROGUE = {r = 1, g = 0.96, b = 0.41}}
            for _, w in ipairs(SP.widgets.chars) do function w.name:SetTextColor(r, g, b) self.color = {r, g, b} end end
            SP.redraw()""")
        names = sorted(self.ev(f'SP.widgets.chars[{i}].name:GetText()') for i in (1, 2))
        self.assertEqual(names, ['Corwin Idlewood', 'Corwin Tidwell'])
        self.assertFalse(self.ev('SP.widgets.chars[3].row:IsShown()'))
        self.assertEqual(self.ev("(function() for _, w in ipairs(SP.widgets.chars) do "
                                 "if w.char == 'Corwin Tidwell-Normal' then return w.name.color[3] end end end)()"), 0.41)


class WiringTests(UICase):
    def test_af_still_answers_its_own_words(self):
        self.login()
        self.run_lua("M.printed = {}; SlashCmdList.ARTHASFOREVERTWO('plan')")
        self.assertIn('wants (', self.ev('T.printed()'))

    def test_the_companion_redraws_with_each_new_errands(self):
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
            NS2.Rules.reset()
            NS2.Rules.add{id = 'T-REMIND', title = 'a field reminder', wants = function(ctx)
                ctx:remind{text = 'Gather 5 Peacebloom', where = 'field', tier = 'prof'} end}
            NS2.Sched.dirty(); M.settle()
        """)
        self.lua.execute(FIXTURES.replace("NS2.Sched.errands = function() return NS2.errands end", ""))
        self.assertIn('Gather 5 Peacebloom', self.ev('W.rows[1].label:GetText()'))
        self.assertEqual(self.ev('W.title:GetText()'), 'On your journey · 1 left')

class SetupCheckTests(UICase):
    """OTHER-16 (11-22: "9 setup list yes")."""
    BEFORE = """
        T_cv = {nameplateShowFriendlyNPCs = '0', SoftTargetIconInteract = '1'}
        GetCVar = function(k) return T_cv[k] end
        SetCVar = function(k, v) T_cv[k] = tostring(v) end
        T_on = {Sparkles_Forever = true, GatherMate2 = true, ShortestPathForever = true, OneForAll = true, WaypointUI = true}
        C_AddOns = C_AddOns or {}
        C_AddOns.IsAddOnLoaded = function(n) return T_on[n] == true end
        GatherMate2 = {db = {profile = {showMinimap = true}}}
        ShortestPathForeverDB = {restedxp = false}
    """

    def lines(self):
        return self.ev("""(function() local o = {}
            for _, l in ipairs(NS2.SettingsPage.setupLines()) do o[#o + 1] = (l.ok and 'OK ' or 'Check ') .. l.text end
            return table.concat(o, ' | ') end)()""")

    def test_each_thing_it_counts_on_is_ok_or_to_check(self):
        self.login(self.BEFORE)
        got = self.lines()
        self.assertIn('Check Game: friendly NPC nameplates on', got)
        self.assertIn('Check Sparkles_Forever off', got)
        self.assertIn("Check GatherMate2's own minimap icons off", got)
        self.assertNotIn('RestedXP', got)                                     # its item gone with it (11-24)
        self.assertIn("Check Shortest Path's journey tracker off", got)           # QUEST-18e
        self.assertIn("Check Shortest Path's own arrow off", got)                 # ROUTE-05c
        self.assertIn('OK OneForAll on', got)
        self.assertIn('Check Waypoint UI out', got)                               # ROUTE-20a: our own beacon now
        self.assertNotIn('TrackingSwitch_X', got)

    def test_a_game_setting_is_fixed_by_his_click_another_addons_is_a_step(self):
        self.login(self.BEFORE)
        self.run_lua("NS2.SettingsPage.showSetup()")
        self.run_lua("""for _, l in ipairs(NS2.SettingsPage.setupLines()) do
            if l.text:find('nameplates') then l.fix() end end""")
        self.assertEqual(self.ev("T_cv.nameplateShowFriendlyNPCs"), '1')
        steps = self.ev("""(function() for _, l in ipairs(NS2.SettingsPage.setupLines()) do
            if l.text:find('Sparkles') then return l.step end end end)()""")
        self.assertIn('untick Sparkles_Forever', steps)

    def test_once_a_session_a_chat_line_when_something_is_to_check(self):
        self.login(self.BEFORE)
        self.run_lua("M.advance(25)")
        said = self.ev("table.concat(M.printed, '|')")
        # QUEST-18e: Shortest Path's own journey column (unset = its default, on) is one more (was: 4); ROUTE-05c its
        # own arrow one more (was: 5); ROUTE-20a: Waypoint UI still loaded one more (was: 6); JOURNEY-09: its minimap trail
        # and its trips to map pins two more (was: 7)
        self.assertIn('Setup: 9 things to check: /af setup', said)


class FillBagsTests(UICase):
    def test_the_bags_open_once_when_the_button_turns_to_a_crates_fill(self):
        # CRATE-14b (11-19: "when you have me fill a waylaid crate, automatically open my bags for me")
        self.login()
        self.run_lua("""
            T.opened = 0
            OpenAllBags = function() T.opened = T.opened + 1 end
            T.show({T.row('f1', 'Fill Waylaid Crate', {kind = 'fill', steps = {{stack = 'A|bags|0|3'}}})})
            T.show({T.row('f1', 'Fill Waylaid Crate', {kind = 'fill', steps = {{stack = 'A|bags|0|3'}}})})
        """)
        self.assertEqual(self.ev('T.opened'), 1)                                   # once, not each redraw
        self.run_lua("T.show({T.row('s1', 'Sell junk')})")
        self.assertEqual(self.ev('T.opened'), 1)


    def test_a_fill_row_where_he_stands_opens_them_whatever_the_button_shows(self):
        # CRATE-14c (11-19: "click to fill a crate, which didn't open my bags automatically")
        self.login()
        self.run_lua("""
            T.opened = 0
            OpenAllBags = function() T.opened = T.opened + 1 end
            T.show({T.row('b1', 'Bank 1 stack', {kind = 'bank-put'}),
                    T.row('f1', 'Fill Waylaid Crate', {kind = 'fill', steps = {{stack = 'A|bags|0|3'}}})})
        """)
        self.assertEqual(self.ev('T.opened'), 1)

    def test_each_press_on_a_fill_opens_the_bags_too(self):
        # CRATE-14d (11-27: "the todo button for filling waylaid crates is not opening my bags at the same time for me")
        self.login()
        self.run_lua("""
            T.opened = 0
            OpenAllBags = function() T.opened = T.opened + 1 end
            T.show({T.row('f1', 'Fill Waylaid Crate', {kind = 'fill', steps = {{stack = 'A|bags|0|3'}}})})
            local b = NS2.Companion.widgets.button
            function T.press(b) b.scripts.PreClick(b, 'LeftButton', true); b.scripts.PostClick(b, 'LeftButton', true)
                b.scripts.PreClick(b, 'LeftButton', false); b.scripts.PostClick(b, 'LeftButton', false) end
        """)
        self.assertEqual(self.ev('T.opened'), 1)                                   # CRATE-14b: when it came up
        self.run_lua("M.advance(2); T.press(NS2.Companion.widgets.button)")
        self.assertEqual(self.ev('T.opened'), 2)                                   # the press: once, down and up as one
        self.run_lua("M.advance(2); T.press(NS2.Companion.widgets.button)")
        self.assertEqual(self.ev('T.opened'), 3)                                   # and again, though he closed them

    def test_in_gamepad_style_he_opens_them_himself(self):
        # OTHER-14f (11-22: his partner's addon switched off by the game's "blocked from an action" box, her interface in
        # gamepad style: the bags opened by the addon run Forever's gamepad bindings in its name)
        self.login()
        self.run_lua("""
            T.opened = 0
            OpenAllBags = function() T.opened = T.opened + 1 end
            Enum = Enum or {}; Enum.InputDeviceInterfaceType = {Mkb = 0, Gamepad = 1}
            C_InputInterfaceStyle = {GetCurrentStyle = function() return 1 end}
            M.printed = {}
            T.show({T.row('f1', 'Fill Waylaid Crate', {kind = 'fill', steps = {{stack = 'A|bags|0|3'}}})})
        """)
        self.assertEqual(self.ev('T.opened'), 0)
        self.assertIn('Open your bags to fill Waylaid Crate', self.ev("table.concat(M.printed, '|')"))


class GateTests(UICase):
    """Q-SEC-15b (11-18: "after i click one and it installs it asks me if i want to replace the one i just put on"): one
    press, one run of a secure button's macro."""

    def setUp(self):
        super().setUp()
        self.login()
        self.lua.execute("""
            T.b = {attrs = {type = 'macro', macrotext = '/use Medium Armor Kit'}}
            function T.b:GetAttribute(k) return self.attrs[k] end
            function T.b:SetAttribute(k, v) self.attrs[k] = v end
        """)

    def test_with_key_down_on_the_down_acts_and_the_up_does_not(self):
        self.lua.execute("C_CVar = {GetCVarBool = function() return true end}")
        self.assertTrue(self.lua.eval("NS2.Game.secureGate(T.b, true)"))
        self.assertEqual(self.lua.eval("T.b.attrs.type"), 'macro')
        self.assertFalse(self.lua.eval("NS2.Game.secureGate(T.b, false)"))
        self.assertIsNone(self.lua.eval("T.b.attrs.type"))                       # the up runs nothing
        self.assertTrue(self.lua.eval("NS2.Game.secureGate(T.b, true)"))          # the next press acts again
        self.assertEqual(self.lua.eval("T.b.attrs.type"), 'macro')

    def test_with_key_down_off_the_up_acts(self):
        self.lua.execute("C_CVar = {GetCVarBool = function() return false end}")
        self.assertFalse(self.lua.eval("NS2.Game.secureGate(T.b, true)"))
        self.assertTrue(self.lua.eval("NS2.Game.secureGate(T.b, false)"))
        self.assertEqual(self.lua.eval("T.b.attrs.type"), 'macro')

    def test_never_in_combat(self):
        self.lua.execute("InCombatLockdown = function() return true end")
        self.assertIsNone(self.lua.eval("NS2.Game.secureGate(T.b, false)"))
        self.assertEqual(self.lua.eval("T.b.attrs.type"), 'macro')

    def test_a_held_cast_never_comes_back_once_the_row_stops_casting(self):
        # Q-SEC-15c (11-19: "window correctly opens but hitting it to actually craft closes the window and does nothing")
        self.lua.execute("""
            C_CVar = {GetCVarBool = function() return true end}
            T.pressed = {}
            local C = NS2.Companion
            T.show({T.row('r1', 'Make 2 Lesser Magic Wand', {secure = {type = 'spell', spell = 'Enchanting'}})})
            C.preClick(W.button, 'LeftButton', true); C.postClick(W.button, 'LeftButton', true)     -- the cast opens it
            C.preClick(W.button, 'LeftButton', false); C.postClick(W.button, 'LeftButton', false)   -- the up: held back
            T.show({T.row('r1', 'Make 2 Lesser Magic Wand')})                                      -- open: no cast now
            C.preClick(W.button, 'LeftButton', true)
        """)
        self.assertIsNone(self.lua.eval("W.button:GetAttribute('type')"))
        self.assertIsNone(self.lua.eval("W.button:GetAttribute('spell')"))
        self.lua.execute("NS2.Companion.postClick(W.button, 'LeftButton', true)")
        self.assertFalse(self.lua.eval("T.pressed[#T.pressed].secured"))                          # the press crafts

    def test_every_secure_button_with_a_macro_is_gated(self):
        import re
        from base import ADDON
        for rel in ('UI/Companion.lua', 'UI/Poisons.lua'):
            text = (ADDON / rel).read_text(encoding='utf-8')
            self.assertIn('secureGate(', text, rel)



class DungeonPrepTests(UICase):
    """DUNGEON-01 (11-21: "can we add a 'going to dungeon' type button ... except for fighting so we can go to a dungeon
    with as much bag space as possible?"; "ask which dungeon")."""
    OFA = """
        OneForAll = {DUNGEONS = {
            {name = 'Ragefire Chasm', level = '13-18', mapZone = 'Orgrimmar', quests = {{id = 5722}}},
            {name = 'The Deadmines', level = '17-26', mapZone = 'Westfall', mapX = 42, mapY = 72, quests = {{id = 214}, {id = 168}}},
            {name = 'Wailing Caverns', level = '17-24', mapZone = 'The Barrens', quests = {{id = 914}}},
            {name = 'Molten Core', level = '60-60', raid = true, mapZone = 'Blackrock Mountain'}}}
        UnitLevel = function() return 20 end
    """
    ROWS = ("T.show({T.row('b', 'Bank 3 stacks', {kind = 'bank-put', stop = 'bank', steps = {{tier = 'must', rule = 'CAMP-04'}}}),"
            " T.row('t', 'Train level 20 spells', {kind = 'train', stop = 'trainer:5', steps = {{tier = 'training', rule = 'TRAIN-01'}}})}"
            "@EXTRA@)")

    def right_click(self):
        # UI-55: Go to a Dungeon, its own icon on the rail (was Go now's right-click)
        # UI-55b: Go to a dungeon, a line of the companion's menu (was the rail's icon)
        self.run_lua("NS2.Companion.toggleMenu(); for _, ln in ipairs(W.menu.lines) do if ln.button:IsShown() and ln.item "
                     "and ln.item.key == 'dungeon' then ln.button.scripts.OnClick(ln.button); break end end")

    def lines(self):
        return self.ev("(function() local o = {} for _, ln in ipairs(NS2.FindMenu.widgets.dLines) do "
                       "if ln.frame:IsShown() then o[#o + 1] = ln.left:GetText() end end return table.concat(o, '|') end)()")

    def pick(self, start):
        self.lua.globals().T_start = start
        self.run_lua("for _, ln in ipairs(NS2.FindMenu.widgets.dLines) do local t = ln.left:GetText() or '' "
                     "if ln.frame:IsShown() and t:sub(1, #T_start) == T_start then ln.frame.scripts.OnClick(ln.frame); break end end")

    def test_go_to_a_dungeon_lists_every_dungeon_by_level_and_the_raids_then_banks_for_it(self):
        # DUNGEON-01b (11-25: "why is wailing caverns not on the dungeon list? why not just put all the dungeons on the
        # list? organiszed by level and then raids are a differnt group?")
        self.login(self.OFA)
        self.run_lua("UnitLevel = function() return 26 end")                                # Wailing Caverns outgrown
        self.run_lua(self.ROWS.replace('@EXTRA@', ''))
        self.right_click()
        self.assertTrue(self.ev('NS2.FindMenu.dungeonsShown("go")'))
        t = self.lines().split('|')
        self.assertEqual(t[:2], ['Your trip', 'Another one (every quest item to the bank)'])
        self.assertIn('Wailing Caverns', t)                                                  # listed all the same
        self.assertEqual(t[t.index('Raids') + 1], 'Molten Core')                             # the raids their own group
        self.assertLess(t.index('Wailing Caverns'), t.index('Raids'))
        self.assertNotIn('Ragefire Chasm', t)                                                # in the other side's capital
        self.pick('The Deadmines')
        prep = "NS2.store:get('dungeonPrep', NS2.Game.charKey())"
        self.assertEqual(self.ev(prep + '.name'), 'The Deadmines')
        self.assertTrue(self.ev(prep + '.quests[214]'))
        self.assertFalse(self.ev('NS2.FindMenu.dungeonsShown()'))
        self.assertIn('Stop going to The Deadmines', self.ev("(function() local o = {} for _, it in "
                      "ipairs(NS2.Companion.menuItems()) do o[#o + 1] = it.text end return table.concat(o, '|') end)()"))
        self.assertEqual(self.ev('NS2.Companion.headerText()'), 'The Deadmines · 1 left')     # the put-away is getting ready
        self.assertNotEqual(self.ev('W.rows[1].right:GetText()'), 'next visit')
        self.assertEqual(self.ev('W.rows[2].right:GetText()'), 'next visit')
        self.assertIn('The Deadmines: 1 before you go', self.ev('NS2.Companion.footText()'))
        self.right_click()                                                                    # pressed again: it ends
        self.assertIsNone(self.ev(prep))

    def test_another_one_banks_every_quest_item(self):
        self.login(self.OFA)
        self.run_lua(self.ROWS.replace('@EXTRA@', ''))
        self.right_click()
        self.pick('Another one')
        self.assertEqual(self.ev("NS2.store:get('dungeonPrep', NS2.Game.charKey()).name"), 'the dungeon')
        self.assertIsNone(self.ev("next(NS2.store:get('dungeonPrep', NS2.Game.charKey()).quests)"))

    def test_leaving_town_ends_it(self):
        self.login(self.OFA)
        self.run_lua(self.ROWS.replace('@EXTRA@', ''))
        self.right_click()
        self.pick('The Deadmines')
        self.run_lua("T.show({T.row('x', 'Gather 10 Peacebloom', {kind = 'gather'})}, {inTown = false})")
        self.assertIsNone(self.ev("NS2.store:get('dungeonPrep', NS2.Game.charKey())"))
        self.assertIn('Stop going to The Deadmines', self.ev("(function() local o = {} for _, it in "
                      "ipairs(NS2.Companion.menuItems()) do o[#o + 1] = it.text end return table.concat(o, '|') end)()"))

    def test_out_of_town_it_says_where(self):
        self.login(self.OFA)
        self.run_lua(self.ROWS.replace('@EXTRA@', ', {inTown = false}'))
        self.right_click()
        self.pick('The Deadmines')
        self.assertIsNone(self.ev("NS2.store:get('dungeonPrep', NS2.Game.charKey())"))
        self.assertIn('a town with a bank', self.ev('NS2.Companion.state.status'))


if __name__ == '__main__':
    unittest.main()


class QuickButtonTests(UICase):
    """UI-61 (11-26: "basically anything outside of the path or journey that just requires a quick click"; "2. no the
    button should be for just a 'right here right now' thing"; "4. ... the current key binding should do the 2nd todo if
    there is one before the 1st todo")."""
    def test_quick_things_leave_the_list_and_the_button_and_the_key_presses_them_first(self):
        self.login()
        self.run_lua("function T.press(b) b.scripts.PreClick(b, 'LeftButton', true); b.scripts.PostClick(b, 'LeftButton', true); "
                     "b.scripts.PostClick(b, 'LeftButton', false) end")
        self.run_lua("""T.show({T.row('q1', 'Collect Gnoll Paw 6/8', {kind = 'quest-obj', stop = 'place:x', place = {map = 1436, x = 0.5, y = 0.5}}),
            T.row('o1', 'Open Small Barnacled Clam', {kind = 'open', item = '5523'}),
            T.row('o2', 'Read Scroll: TOPAZ YORAK', {kind = 'comprehend'})}, {inTown = false})""")
        self.assertEqual(self.ev('T.shown()'), 'q1')                                    # the list: no quick ones
        self.assertEqual(self.ev('NS2.Companion.buttonRow().id'), 'q1')                 # the To do: the journey's
        self.assertTrue(self.ev('W.quick:IsShown()'))
        self.assertEqual(self.ev('W.quick.text:GetText()'), 'Do: Open Small Barnacled Clam')
        self.assertEqual(self.ev('W.quick.more:GetText()'), '+1')
        # the key (the mouse not over the To do): the quick one first
        self.run_lua("W.button.IsMouseOver = function() return false end; T.press(W.button)")
        self.assertEqual(self.ev('T.pressed[#T.pressed].id'), 'o1')
        # a mouse click on the To do: its own
        self.run_lua("W.button.IsMouseOver = function() return true end; T.press(W.button)")
        self.assertEqual(self.ev('T.pressed[#T.pressed].id'), 'q1')
        # a click on the quick button: the quick one
        self.run_lua("T.press(W.quick)")
        self.assertEqual(self.ev('T.pressed[#T.pressed].id'), 'o1')
        # nothing quick left: it is gone, and the key presses the To do
        self.run_lua("T.show({T.row('q1', 'Collect Gnoll Paw 6/8', {kind = 'quest-obj', stop = 'place:x', place = {map = 1436, x = 0.5, y = 0.5}})}, {inTown = false})")
        self.assertFalse(self.ev('W.quick:IsShown()'))
        self.run_lua("W.button.IsMouseOver = function() return false end; T.press(W.button)")
        self.assertEqual(self.ev('T.pressed[#T.pressed].id'), 'q1')

    def test_a_crate_fill_stays_the_to_do_buttons(self):
        self.login()
        self.run_lua("T.show({T.row('f1', 'Fill Waylaid Crate', {kind = 'fill'})})")
        self.assertEqual(self.ev('NS2.Companion.buttonRow().id'), 'f1')
        self.assertFalse(self.ev('W.quick:IsShown()'))
