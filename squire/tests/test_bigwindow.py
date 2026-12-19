"""The Big window (squire/spec/bigwindow.md): its pages build and draw (House, Professions, Vendors, Three Corners, Make
money, Dungeons); a buy skipped greys in place like a post (AH-25, AH-57); Three Corners by craft (UI-47); the Make money
page's crafts to sell, vendor flips and run planner;
the House page lists only the house's work, one line an item, the line To do presses next lit (UI-28), prices in
columns (UI-30), a click greying a post in place (AH-25, rows never vanish); it opens by itself at the auction house and
closes with it (UI-15); the Vendors page's trainer picker by profession and a click that pins the place (UI-32); every
text inside its window (11-28); opened by hand from the Companion's menu and /fs window; no timer of its own."""
import unittest

from harness import SquireCase, foundation_files, toc_files

ALL_PLUGS = sorted({f.split('/')[1][:-4] for f in toc_files() if f.startswith('Plugs/')})
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
EPOCH = 1795900000
NO_SCAN = ('{modules = {Auction = {v = 1, account = {scanState = {asked = {["' + MARKET + '"] = ' + str(EPOCH) + '}}}}, '
           '["House checks"] = {v = 1, account = {floor = {["' + MARKET + '"] = {value = 1, at = ' + str(EPOCH) + '}}}}}}')
WIN = 'NS.bigWindow.widgets'
PAGES = ('house', 'browse', 'professions', 'vendors', 'corners', 'money', 'dungeons')


class WindowCase(SquireCase):
    def tab(self, key):
        self.s.run(f'fake.click({WIN}.tabs.{key})')
        self.s.frame(2)

    def lines(self, page='house', cols=None):
        """The shown lines of a page's list: {column: words, lit}."""
        return self.s.pyev('(function() local out = {} for _, r in ipairs(' + WIN + '.' + page + '.list.rows) do '
                           'if r:IsShown() then local c = {} for k, t in pairs(r.cells) do c[k] = t:GetText() end '
                           'c.lit = r.bg:IsShown() out[#out + 1] = c end end return out end)()') or []

    def click_line(self, page, i):
        self.s.run(f'fake.click({WIN}.{page}.list.rows[{i}])')
        self.s.frame(3)

    def shown(self):
        return self.s.ev('ForeverSquireBigWindow:IsShown()')

    def healthy(self):
        self.assertEqual(self.s.pyev('NS.errors') or [], [])
        stopped = self.s.pyev("(function() local out = {} for m in NS.each() do if m.state == 'stopped' then "
                              "out[#out + 1] = m.name end end return out end)()") or []
        self.assertEqual(stopped, [])

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']
        return None

    def chat(self):
        return '\n'.join(self.s.pyev('fake.chat') or [])


# ---------------------------------------------------------------------------------------------- every page, and fit
class PageTests(WindowCase):
    def setUp(self):
        self.s = self.make(plugs=ALL_PLUGS, ui=True)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.login()
        self.s.advance(4, dt=0.5)
        self.s.frame(3)

    def test_it_opens_by_hand_from_the_companion_and_each_page_builds(self):
        s = self.s
        self.assertFalse(self.shown())
        mode = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Menu" then return c end end end)()'
        s.run(f'fake.click({mode})')
        item = ('(function() for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() and c.text:GetText() == '
                '"Big window" then return c end end end)()')
        s.run(f'fake.click({item})')
        s.frame(2)
        self.assertTrue(self.shown())
        self.assertEqual(s.ev('ForeverSquireBigWindow.strata'), 'HIGH')
        self.assertTrue(s.ev('(function() for _, n in ipairs(UISpecialFrames) do if n == "ForeverSquireBigWindow" then return true end end end)()'))
        for key in PAGES:
            self.tab(key)
            self.assertEqual(s.ev('NS.bigWindow.current()'), key)
            self.assertTrue(s.ev(f'{WIN}.pages.{key}:IsShown()'))
            others = [k for k in PAGES if k != key]
            self.assertFalse(any(s.ev(f'{WIN}.pages.{k}:IsShown()') for k in others))
            self.assertTrue(s.ev(f'{WIN}.tabs.{key}.bg.colorTexture[1]') > 0.4)       # its tab lit
        self.assertIn('next visit', s.ev(f'{WIN}.house.head:GetText()'))              # away from the house
        self.assertIn('Make Money board', s.ev(f'{WIN}.money.board.text:GetText()'))
        self.healthy()
        s.run(f'fake.click({WIN}.close)')
        self.assertFalse(self.shown())

    def test_slash_fs_window_opens_it_on_a_page_and_it_keeps_the_page(self):
        s = self.s
        s.run("SlashCmdList.FOREVERSQUIRE_FS('window vendors')")
        s.frame(2)
        self.assertTrue(self.shown())
        self.assertEqual(s.ev('NS.bigWindow.current()'), 'vendors')
        s.run("SlashCmdList.FOREVERSQUIRE_FS('window')")
        self.assertFalse(self.shown())
        saved = s.logout()
        s2 = self.make(plugs=['QuestieData', 'GuideData'], ui=True, saved=saved)
        s2.login()
        s2.frame(2)
        s2.run("NS.bus.publish('Companion.window')")
        self.assertEqual(s2.ev('NS.bigWindow.current()'), 'vendors')                  # its own looks: the page open

    def test_the_make_money_page_opens_the_board(self):
        s = self.s
        s.run("NS.bus.publish('Companion.window')")
        self.tab('money')
        self.assertFalse(s.ev('ForeverSquireMoneyBoard:IsShown()'))
        s.run(f'fake.click({WIN}.money.board)')
        self.assertTrue(s.ev('ForeverSquireMoneyBoard:IsShown()'))
        self.assertIn('Your gold an hour', s.ev(f'{WIN}.money.rate:GetText()'))
        self.healthy()

    def test_every_text_is_inside_its_window_and_heads_are_never_cut(self):
        s = self.s
        s.run("NS.bus.publish('Companion.window')")
        for key in PAGES:
            self.tab(key)
            # every font string has its width, inside the frame that holds it; a text set at x from its frame's left
            # ends inside it
            bad = s.pyev('(function() local out = {} local seen = {} '
                         'local function walk(f) if not f or seen[f] then return end seen[f] = true '
                         '  for _, r in ipairs(f.regions or {}) do if r.kind == "FontString" then '
                         '    local p = r.point or {} '
                         '    if not r.w then out[#out + 1] = "no width: " .. tostring(r.text) '
                         '    elseif f.w and r.w > f.w then out[#out + 1] = "wider than its frame: " .. tostring(r.text) '
                         '    elseif f.w and (p[1] == "TOPLEFT" or p[1] == "LEFT") and type(p[4]) == "number" and p[4] + r.w > f.w then '
                         '      out[#out + 1] = "past its frame: " .. tostring(r.text) end end end '
                         '  for _, c in ipairs(f.children or {}) do walk(c) end end '
                         'walk(ForeverSquireBigWindow) return out end)()') or []
            self.assertEqual(bad, [], key)
            # every frame on a page sits inside the page
            past = s.pyev('(function() local out = {} local p = ' + WIN + '.pages.' + key + ' '
                          'for _, c in ipairs(p.children or {}) do local pt = c.point or {} '
                          '  if pt[1] == "TOPLEFT" and pt[2] == p and type(pt[4]) == "number" and c.w and pt[4] + c.w > p.w then '
                          '    out[#out + 1] = pt[4] + c.w end '
                          '  if pt[1] == "TOPLEFT" and pt[2] == p and type(pt[5]) == "number" and c.h and -pt[5] + c.h > p.h then '
                          '    out[#out + 1] = -pt[5] + c.h end end return out end)()') or []
            self.assertEqual(past, [], key)
        # the bar: the title, the tabs and Close whole, side by side
        cut = s.pyev('(function() local out = {} local function check(t) if t and t:IsTruncated() then out[#out + 1] = t:GetText() end end '
                     f'check({WIN}.title) check({WIN}.close.text) for _, b in pairs({WIN}.tabs) do check(b.text) end '
                     'return out end)()') or []
        self.assertEqual(cut, [])
        ends = sorted((s.ev(f'{WIN}.tabs.{k}.point[4]'), s.ev(f'{WIN}.tabs.{k}.w')) for k in PAGES)
        for (x1, w1), (x2, _) in zip(ends, ends[1:]):
            self.assertLessEqual(x1 + w1, x2)
        self.assertLessEqual(ends[-1][0] + ends[-1][1], s.ev('ForeverSquireBigWindow.w') - 8 - s.ev(f'{WIN}.close.w'))
        # UI-30: the columns never overlap, and stay inside the line
        for cols in ('HOUSE_COLS', 'PLACE_COLS', 'MONEY_COLS', 'LINE_COLS', 'CORNER_COLS'):
            spans = sorted((c['x'], c['w']) for c in s.pyev(f'NS.bigWindow.{cols}'))
            for (x1, w1), (x2, _) in zip(spans, spans[1:]):
                self.assertLessEqual(x1 + w1, x2, cols)
        self.assertLessEqual(max(c['x'] + c['w'] for c in s.pyev('NS.bigWindow.HOUSE_COLS')), s.ev('NS.bigWindow.PAGE_W'))
        self.assertLessEqual(max(c['x'] + c['w'] for c in s.pyev('NS.bigWindow.PLACE_COLS')), s.ev('NS.bigWindow.RIGHT_W'))
        self.healthy()

    def test_it_runs_no_timer_of_its_own(self):
        s = self.s
        s.run("NS.bus.publish('Companion.window')")
        for key in PAGES:
            self.tab(key)
        owners = [r['owner'] for r in s.pyev('NS.sched.repeaterList()') or []]
        self.assertNotIn('Big window', owners)
        self.tab('house')
        drawn = s.ev(f'{WIN}.house.head:GetText()')
        s.run(f'{WIN}.house.head:SetText("untouched")')
        self.tab('house')
        self.assertEqual(s.ev(f'{WIN}.house.head:GetText()'), drawn)         # a page drawn again when shown
        s.run(f'{WIN}.house.head:SetText("untouched")')
        s.advance(30, dt=1)
        self.assertEqual(s.ev(f'{WIN}.house.head:GetText()'), 'untouched')
        s.run("NS.bus.publish('Characters.bags')")                        # an announcement redraws it
        s.frame(2)
        self.assertEqual(s.ev(f'{WIN}.house.head:GetText()'), drawn)


# ------------------------------------------------------------------------------------------------- the House page
SELL_ITEMS = ("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
              "fake.items[2840] = {'Copper Bar', 'l', 1, 10, 0, 'Trade Goods', 'Metal & Stone', 20, '', 0, 10, 7, 7}")
SELL_PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
               "['2589'] = {120, 100, 1200}, ['2840'] = {60, 50, 4800}}}}")
LINEN = ("fake.bags = {[0] = {size = 16, items = {[2] = {id = 2589, count = 20}}}}; "
         "fake.house.search[2589] = {commodity = true, rows = {{price = 110, qty = 40}, {price = 120, qty = 20}}}")
WANTER = '''
local _, FS = ...
FS.test = FS.test or {}
FS.test.wants = FS.test.wants or {}
FS.module('Wanter', {}):answer('houseBuys', function()
    local out = {}
    for _, w in ipairs(FS.test.wants) do
        local n = w.count - (FS.ask('Characters', 'count', tostring(w.item), 'bags') or 0)
        if n > 0 then
            local c = {}
            for k, v in pairs(w) do c[k] = v end
            c.count = n
            out[#out + 1] = c
        end
    end
    return out
end)
'''


class HouseCase(WindowCase):
    wants = ''
    before = LINEN

    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'PriceData'], saved=NO_SCAN, ui=True)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.house.floor = 1')
        self.s.run(SELL_ITEMS)
        self.s.run(SELL_PRICES)
        self.s.run('NS.test = {wants = {' + self.wants + '}}')
        self.s.run(self.before)
        self.s.module("local _, FS = ...; FS.module('Craft routes standin', {})")
        self.s.module(WANTER)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def open_house(self, answer=True):
        self.s.run('fake.openHouse()')
        self.s.advance(1.5)
        self.s.frame(2)
        if answer:
            for i in sorted(set(self.s.pyev('fake.house.searches') or [])):
                self.s.run(f'fake.house.answer({i})')
            self.s.frame(3)


class HouseTests(HouseCase):
    def test_the_window_opens_at_the_house_on_its_page_and_closes_with_it(self):
        s = self.s
        self.assertFalse(self.shown())
        self.open_house(answer=False)
        self.assertTrue(self.shown())                                       # UI-15
        self.assertEqual(s.ev('NS.bigWindow.current()'), 'house')
        self.assertTrue(s.ev('NS.ask("Big window", "debug").byHouse'))
        s.run('fake.closeHouse()')
        self.assertFalse(self.shown())                                      # the house opened it: it goes with it
        self.healthy()

    def test_a_move_at_the_house_is_kept_there_and_away_keeps_its_own(self):
        # UI-15a (12-05: "keep this auction house tab where i put it ... it goes right back on the right")
        s = self.s
        s.run("NS.bus.publish('Companion.window')")                         # away, by hand: his own place
        s.run(f"local f = ForeverSquireBigWindow; f:ClearAllPoints(); f:SetPoint('TOPLEFT', UIParent, 'TOPLEFT', 40, -50); "
              f"{WIN}.bar.scripts.OnDragStart({WIN}.bar); {WIN}.bar.scripts.OnDragStop({WIN}.bar)")
        s.run('NS.bigWindow.hide()')
        self.open_house(answer=False)
        s.run(f"local f = ForeverSquireBigWindow; f:ClearAllPoints(); f:SetPoint('TOPLEFT', UIParent, 'TOPLEFT', 300, -700); "
              f"{WIN}.bar.scripts.OnDragStart({WIN}.bar); {WIN}.bar.scripts.OnDragStop({WIN}.bar)")
        s.run('fake.closeHouse()')
        self.assertFalse(self.shown())
        self.open_house(answer=False)
        self.assertEqual(s.pyev('{select(4, ForeverSquireBigWindow:GetPoint())}'), [300, -700])     # where he put it there
        s.run('fake.closeHouse()')
        s.run("NS.bus.publish('Companion.window')")
        self.assertEqual(s.pyev('{select(4, ForeverSquireBigWindow:GetPoint())}'), [40, -50])       # away: his own place
        self.assertEqual(s.pyev('NS.ask("Big window", "debug")')['byHouse'], False)
        self.healthy()

    def test_the_house_page_is_a_shorter_window(self):
        # UI-15b: the House page a dozen lines; the other pages the whole height
        s = self.s
        self.open_house(answer=False)
        short = s.ev('ForeverSquireBigWindow:GetHeight()')
        self.assertEqual(short, s.ev('NS.bigWindow.HOUSE_HEIGHT'))
        self.assertLess(short, 360)
        self.assertEqual(s.ev(f'#{WIN}.house.list.rows'), 12)
        self.tab('professions')
        self.assertEqual(s.ev('ForeverSquireBigWindow:GetHeight()'), s.ev('NS.bigWindow.HEIGHT'))
        self.tab('house')
        self.assertEqual(s.ev('ForeverSquireBigWindow:GetHeight()'), short)
        self.healthy()

    def test_the_checks_are_said_once_and_the_to_do_shows_them_working(self):
        # UI-28b (12-06, at the Stormwind house: "i dont need to see "Every check of the visit runs..." everywhere a
        # thousand times... And the todo button being grayed out would be nice to see a waiting action on the button")
        s = self.s
        s.run("fake.bags[0].items[3] = {id = 2840, count = 20}; "
              "fake.house.search[2840] = {commodity = true, rows = {{price = 55, qty = 40}}}")
        s.fire('BAG_UPDATE_DELAYED')
        s.advance(1)
        self.open_house(answer=False)
        self.assertEqual(s.ev('ForeverSquireTodoButton.label:GetText()'), 'Checking prices at the house... 2 left')
        self.assertTrue(s.ev('ForeverSquireTodoButton.isWorking'))
        self.assertEqual(s.ev('ForeverSquireTodoButton.workFrac'), 0)
        first = s.pyev('fake.house.searches')[0]
        s.run(f'fake.house.answer({first})')
        s.frame(3)
        self.assertEqual(s.ev('ForeverSquireTodoButton.label:GetText()'), 'Checking prices at the house... 1 left')
        self.assertEqual(s.ev('ForeverSquireTodoButton.workFrac'), 0.5)                  # half the checks run
        self.assertTrue(s.ev('ForeverSquireTodoButton.workFill:IsShown()'))
        self.assertIn('Checking prices first: 1 left', s.ev(f'{WIN}.house.head:GetText()'))   # said once, here
        [post] = [l for l in self.lines() if l['verb'] == 'Post']
        self.assertNotIn('Every check', post['note'])                                    # its own why
        self.assertNotEqual(post['note'], '')
        for i in sorted(set(s.pyev('fake.house.searches') or [])):
            s.run(f'fake.house.answer({i})')
        s.frame(3)
        self.assertFalse(s.ev('ForeverSquireTodoButton.isWorking'))                      # a post to press: no bar
        self.assertFalse(s.ev('ForeverSquireTodoButton.workFill:IsShown()'))
        self.assertEqual(s.ev("NS.game.armed('To do').id"), 'Selling:post')
        self.healthy()

    def test_a_neutral_house_never_opens_it(self):
        self.s.run("fake.openHouse('Auctioneer Beardo')")                  # AH-63
        self.s.frame(2)
        self.assertFalse(self.shown())

    def test_the_checks_come_first_then_the_post_lined_up_and_lit(self):
        s = self.s
        self.open_house(answer=False)
        [line] = self.lines()
        self.assertEqual((line['verb'], line['name']), ('Searching', 'Linen Cloth'))     # AH-28a
        self.assertIn('worth posting', line['note'])
        self.assertIn('Checking prices first: 1 left', s.ev(f'{WIN}.house.head:GetText()'))
        s.run('fake.house.answer(2589)')
        s.frame(3)
        [line] = self.lines()
        self.assertEqual((line['verb'], line['name'], line['n'], line['unit'], line['total']),
                         ('Post', 'Linen Cloth', '12', '1s 10c', '13s 20c'))     # UI-28, UI-30: AH-24's words in columns
        self.assertTrue(line['lit'])                                         # the next press
        self.assertEqual(s.ev("NS.game.armed('To do').id"), 'Selling:post')
        # the columns: the price right-aligned in its own column (UI-30)
        row = f'{WIN}.house.list.rows[1]'
        self.assertEqual(s.ev(f'{row}.cells.unit.justify'), 'RIGHT')
        self.assertFalse(s.ev(f'{row}.cells.total:IsTruncated()'))
        self.healthy()

    def test_a_click_skips_a_post_greyed_in_place_and_a_second_brings_it_back(self):
        s = self.s
        self.open_house()
        self.click_line('house', 1)
        self.assertEqual(s.pyev("NS.ask('Selling', 'passed', '2589')")['why'], 'skipped by you')   # AH-25
        [line] = self.lines()                                                # rows never vanish on a click
        self.assertEqual((line['verb'], line['name']), ('Post', 'Linen Cloth'))
        self.assertEqual(line['note'], 'skipped by you: click to bring it back')
        self.assertFalse(line['lit'])
        self.assertIn('Linen Cloth: skipped this visit (click it again to bring it back).', self.chat())
        self.assertIsNone(self.need('Selling', 'post'))
        self.click_line('house', 1)
        self.assertIsNone(s.pyev("NS.ask('Selling', 'passed', '2589')"))
        [line] = self.lines()
        self.assertTrue(line['lit'])
        self.assertIn('Linen Cloth: back on the list.', self.chat())
        self.healthy()

    def test_away_it_lists_the_next_visit(self):
        s = self.s
        self.open_house()
        s.run('fake.closeHouse()')
        s.frame(2)
        s.run("NS.bus.publish('Companion.window')")
        s.frame(2)
        self.assertIn('next visit', s.ev(f'{WIN}.house.head:GetText()'))
        [line] = self.lines()
        self.assertEqual((line['verb'], line['name'], line['n']), ('Post', 'Linen Cloth', '12'))   # yes within the hour
        self.assertFalse(line['lit'])                                        # nothing is pressed away from the house


class BuyTests(HouseCase):
    wants = "{item = 2840, count = 20, maxUnit = 60, minutes = 30, why = 'For a test craft'}"
    before = ("fake.bags = {[0] = {size = 16, items = {}}}; fake.house.autoAnswer = true; "
              "fake.house.search[2840] = {commodity = true, rows = {{price = 45, qty = 10}, {price = 55, qty = 30}}}")

    def test_a_buy_is_one_line_with_its_price_and_lit_as_the_next_press(self):
        s = self.s
        s.run('fake.openHouse()')
        s.advance(3)
        s.frame(3)
        self.assertEqual(self.need('Buying', 'buy:Wanter:2840')['words'], 'Price 20 Copper Bar')
        [line] = self.lines()
        self.assertEqual((line['verb'], line['name'], line['n'], line['total']), ('Buy', 'Copper Bar', '20', '10s'))
        self.assertEqual(line['unit'], '50c')
        self.assertTrue(line['lit'])
        self.assertIn('price is asked first', line['note'])                 # AH-52
        self.healthy()

    def test_a_click_skips_a_buy_greyed_in_place_and_a_second_brings_it_back(self):
        s = self.s
        s.run('fake.openHouse()')
        s.advance(3)
        s.frame(3)
        self.click_line('house', 1)                                          # AH-25, AH-57: Buying panel.skip
        self.assertEqual(s.pyev("NS.ask('Buying', 'passed', '2840')")['why'], 'skipped by you')
        [line] = self.lines()                                                # rows never vanish on a click
        self.assertEqual((line['verb'], line['name']), ('Buy', 'Copper Bar'))
        self.assertEqual(line['note'], 'skipped by you: click to bring it back')
        self.assertFalse(line['lit'])
        self.assertIn('Copper Bar: skipped this visit (click it again to bring it back).', self.chat())
        self.assertTrue(self.need('Buying', 'buy:Wanter:2840')['wait'])     # greyed on To do too, never the button's
        self.assertNotEqual(s.ev("NS.game.armed('To do') and NS.game.armed('To do').id"), 'Buying:buy:Wanter:2840')
        s.run('fake.closeHouse()')
        self.assertNotIn('Copper Bar (skipped by you)', self.chat())        # his own skip is not said again (AH-64)
        s.run('fake.openHouse()')
        s.advance(3)
        s.frame(3)
        self.click_line('house', 1)
        self.assertIsNone(s.pyev("NS.ask('Buying', 'passed', '2840')"))
        [line] = self.lines()
        self.assertNotEqual(line['note'], 'skipped by you: click to bring it back')
        self.assertIn('Copper Bar: back on the list.', self.chat())
        self.healthy()


# ----------------------------------------------------------------------------------------------- the Vendors page
class VendorTests(WindowCase):
    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'GuideData', 'DungeonData', 'ItemList'], ui=True,
                           before='fake.pos = {map = 1429, x = 0.42, y = 0.66}')        # Goldshire
        self.s.login()
        self.s.frame(2)
        self.s.run("NS.bus.publish('Companion.window')")
        self.tab('vendors')

    def menu(self, words):
        self.s.run('(function() for _, r in ipairs(' + WIN + '.vendors.menu.rows) do if r:IsShown() and '
                   'r.cells.words:GetText():find("' + words + '", 1, true) then fake.click(r) return end end end)()')
        self.s.frame(2)

    def test_a_kind_lists_nearest_first_and_a_click_pins_it_as_his_errand(self):
        s = self.s
        self.menu('Bank')
        lines = self.lines('vendors')
        self.assertTrue(lines)
        self.assertIn('Bank:', s.ev(f'{WIN}.vendors.head:GetText()'))
        near = s.pyev(f'(function() local out = {{}} for _, e in ipairs({WIN}.vendors.list.entries) do out[#out + 1] = e.cells.yd end return out end)()')
        self.assertNotEqual(near[0], 'far')
        name = lines[0]['name']
        self.click_line('vendors', 1)                                        # UI-32: a click pins the place
        rows = s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual((rows[0]['owner'], rows[0]['words']), ('Find', 'Go to ' + name))
        self.assertTrue(self.need('Find', 'go')['asked'])
        self.assertIn(name + ':', self.chat())
        self.assertIn(name, s.ev(f'{WIN}.vendors.status:GetText()'))
        self.healthy()

    def test_the_trainer_picker_by_profession(self):
        s = self.s
        self.menu('Profession trainer')
        picker = f'{WIN}.vendors.picker'
        self.assertEqual(s.ev(f'#{picker}'), 12)
        self.assertTrue(all(s.ev(f'{picker}[{i}]:IsShown()') for i in range(1, 13)))
        s.run(f'(function() for _, b in ipairs({picker}) do if b.prof == "Tailoring" then fake.click(b) end end end)()')
        s.frame(2)
        self.assertTrue(s.ev(f'(function() for _, b in ipairs({picker}) do if b.prof == "Tailoring" then return b.bg.colorTexture[1] > 0.4 end end end)()'))
        self.assertTrue(s.ev(f'{WIN}.vendors.head:GetText()').startswith('Tailoring trainer: '))
        lines = self.lines('vendors')
        self.assertTrue(lines)
        self.click_line('vendors', 1)
        self.assertEqual(self.need('Find', 'go')['words'], 'Go to ' + lines[0]['name'])
        self.menu('Bank')
        self.assertFalse(s.ev(f'{picker}[1]:IsShown()'))                    # the picker is the trainers' only
        self.healthy()


# ------------------------------------------------------------------------------------------- the Professions page
FILES = foundation_files() + ['Plugs/RecipeData.lua', 'Plugs/GuideData.lua', 'Plugs/PriceData.lua', 'Plugs/ItemList.lua']
RECIPES = """NS.RecipeData = {stamp = 'test', profs = {Alchemy = {
  {s = 2330, i = 118, n = 'Minor Healing Potion', req = 1, y = 55, g = 75, gr = 95, start = true,
   r = {{2447, 1, 'Peacebloom'}, {765, 1, 'Silverleaf'}, {3371, 1, 'Empty Vial'}}},
  {s = 7183, i = 5997, n = 'Elixir of Minor Defense', req = 1, y = 55, g = 75, gr = 95, start = true,
   r = {{765, 3, 'Silverleaf'}, {3371, 1, 'Empty Vial'}}},
  {s = 2337, i = 858, n = 'Lesser Healing Potion', req = 55, y = 85, g = 105, gr = 125,
   r = {{118, 1, 'Minor Healing Potion'}, {2450, 1, 'Briarthorn'}}}}}}
NS.GuideData = {zones = {{'Stormwind City', 1453}}, npcs = {[1386] = {'Rogvar', 'A', 1, 50, 50},
  [1387] = {'Vendy', 'A', 1, 52, 50}}, vendors = {[1387] = {3371}},
  prices = {[3371] = {20, 5}}, trainers = {[1386] = {'Alchemy', 13}},
  lessons = {[13] = {{'Lesser Healing Potion', 150, 55, 1, 858}, {'Journeyman Alchemist', 500, 50, 10, 0}}},
  places = {bank = {1388}, mailbox = {{1, 51, 51, 'A'}}}}
NS.GuideData.npcs[1388] = {'Banker', 'A', 1, 51, 50}
NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['""" + MARKET + """'] = {
  ['2447'] = {10, 10, 500}, ['765'] = {8, 8, 500}, ['2450'] = {30, 30, 500}, ['118'] = {5, 5, 100}}}}"""
ITEMS = ("fake.items[2447] = {'Peacebloom', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 2, 7, 9}; "
         "fake.items[765] = {'Silverleaf', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 2, 7, 9}; "
         "fake.items[2450] = {'Briarthorn', 'l', 1, 15, 0, 'Trade Goods', 'Herb', 20, '', 0, 5, 7, 9}; "
         "fake.items[3371] = {'Empty Vial', 'l', 1, 1, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}; "
         "fake.items[118] = {'Minor Healing Potion', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, 5, 0, 1}")
CRAFT = ("fake.craft.prof = {name = 'Alchemy', id = 171, skill = 1, max = 75}; fake.craft.ids = {2330, 7183}; "
         "fake.craft.recipes = {[2330] = {name = 'Minor Healing Potion', item = 118, diff = 0, "
         "reagents = {{2447, 1}, {765, 1}, {3371, 1}}}, [7183] = {name = 'Elixir of Minor Defense', item = 5997, diff = 0, "
         "reagents = {{765, 3}, {3371, 1}}, learned = false}}")
SETUP = ("fake.me.level = 25; fake.me.class = {'Shaman', 'SHAMAN', 7}; fake.skillLines = {{'Alchemy', 1, 75}}; "
         "fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.resting = true; "
         "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2447, count = 20}, [2] = {id = 765, count = 20}, "
         "[3] = {id = 3371, count = 20}}}}")


class ProfessionTests(WindowCase):
    def setUp(self):
        self.s = self.make(files=FILES + [f for f in toc_files() if f.startswith('UI/')])
        for code in (RECIPES, ITEMS, SETUP, CRAFT):
            self.s.run(code)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def level(self):
        self.s.run('fake.openCraft()')
        self.s.advance(1.6)
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        self.s.advance(2)
        self.s.frame(3)

    def left(self):
        return self.s.pyev('(function() local out = {} for _, b in ipairs(' + WIN + '.professions.left.buttons) do '
                           'if b:IsShown() then out[#out + 1] = {b.label:GetText(), b.sub:GetText()} end end return out end)()') or []

    def test_nothing_to_level_says_so(self):
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', false)")    # each switched off (PROF-02 retired 11-29)
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Companion.window')")
        self.tab('professions')
        self.assertEqual(self.left(), [])
        self.assertIn('No profession to level yet', self.lines('professions')[0]['label'])

    def test_each_craft_its_route_and_the_150_push(self):
        s = self.s
        self.level()
        s.run("NS.bus.publish('Companion.window')")
        self.tab('professions')
        self.assertEqual(self.left(), [['Alchemy', 'Corwin Sparkwright · 1']])
        labels = [l['label'] for l in self.lines('professions')]
        self.assertTrue(labels[0].startswith('Alchemy  ·  Corwin Sparkwright  1 to 150'))   # its push route (PROF-70)
        self.assertEqual(labels.count('Parts and lessons to 150'), 1)
        self.assertIn('The 150 push would take this character first: Alchemy 1 to 150', labels[1])   # MONEY-02b, JOURNEY-06
        self.assertIn('The route', labels)
        self.assertTrue(any(l.startswith('1-') and 'Minor Healing Potion' in l for l in labels))       # PROF-68: stretch by stretch
        self.assertTrue(any('train Journeyman Alchemy' in l for l in labels))
        self.assertTrue(any(l.startswith('  Learn Lesser Healing Potion') for l in labels))
        s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")      # Crafting Mode: the push itself
        s.advance(2)
        s.frame(3)
        labels = [l['label'] for l in self.lines('professions')]
        self.assertIn('The 150 push: this route is ranked by the gold it takes up front (PROF-70)', labels)
        self.assertIn('the 150 push', self.left()[0][1])
        self.healthy()


# ---------------------------------------------------------------------------------------------- the Dungeons page
class DungeonTests(WindowCase):
    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'GuideData', 'DungeonData', 'ItemList'], ui=True,
                           before='fake.pos = {map = 1429, x = 0.42, y = 0.66}')
        self.s.login()
        self.s.frame(2)
        self.s.run("NS.bus.publish('Companion.window')")
        self.tab('dungeons')

    def test_the_dungeons_in_reach_and_the_entrance_pinned(self):
        s = self.s
        names = s.pyev('(function() local out = {} for _, b in ipairs(' + WIN + '.dungeons.left.buttons) do '
                       'if b:IsShown() then out[#out + 1] = b.label:GetText() end end return out end)()') or []
        self.assertIn('The Deadmines', names)                                # QUEST-10b: in reach at 23
        s.run('(function() for _, b in ipairs(' + WIN + '.dungeons.left.buttons) do if b.key == "The Deadmines" then fake.click(b) end end end)()')
        s.frame(2)
        labels = [l['label'] for l in self.lines('dungeons')]
        self.assertTrue(labels[0].startswith('The Deadmines  ·  levels'))
        self.assertTrue(any(l.startswith('Entrance: ') for l in labels))
        self.assertTrue(any(l.startswith('Quests (') for l in labels))
        s.run(f'fake.click({WIN}.dungeons.go)')
        s.frame(2)
        self.assertEqual(self.need('Find', 'go')['words'], 'Go to The Deadmines entrance')
        self.healthy()


# ------------------------------------------------------------------------------------------ the Three Corners page
CORNER_PLUGS = ['RecipeData', 'QuestieData', 'GuideData', 'ItemList']
FIRST_FAV = ("(function() for _, p in ipairs(NS.ask('Recipe data', 'professions')) do for _, r in ipairs(NS.ask('Recipe data', "
             "'recipes', p)) do if r.fav and r.ri then return {p, r.ri, r.rn or '', r.n or ''} end end end end)()")


class CornerTests(WindowCase):
    def setUp(self):
        probe = self.make(plugs=CORNER_PLUGS)
        self.prof, self.ri, self.rn, self.makes = probe.pyev(FIRST_FAV)        # a recipe Forever sells for Favor
        saved = ('{modules = {["Merchant\'s Favor"] = {v = 1, account = {costs = {["54"] = {at = ' + str(EPOCH) + ', '
                 'name = "Stondry Darkhammer", v = {["' + str(self.ri) + '"] = {favor = 30, recipe = true}}}}}, '
                 'chars = {["' + ME + '"] = {favor = 45, standing = 5}}}}}')
        self.s = self.make(plugs=CORNER_PLUGS, ui=True, saved=saved, before='fake.pos = {map = 1429, x = 0.42, y = 0.66}')
        self.s.login()
        self.s.frame(2)
        self.s.run("NS.bus.publish('Companion.window')")
        self.tab('corners')

    def test_what_favor_buys_by_craft_with_its_cost_and_whether_he_can_buy_it(self):
        s = self.s
        self.assertIn("Corwin Sparkwright: 45 Merchant's Favor  ·  Friendly", s.ev(f'{WIN}.corners.head:GetText()'))
        left = s.pyev('(function() local out = {} for _, b in ipairs(' + WIN + '.corners.left.buttons) do '
                      'if b:IsShown() then out[b.label:GetText()] = b.sub:GetText() end end return out end)()')
        craft = self.prof if self.prof in left else 'Other'
        self.assertEqual(left[craft], '1 for Favor')                         # UI-47: by craft
        self.assertTrue(s.ev(f'(function() for _, b in ipairs({WIN}.corners.left.buttons) do if b.key == "{craft}" '
                             'then return b.bg.colorTexture[1] > 0.4 end end end)()'))    # the one with items is shown
        lines = self.lines('corners')
        self.assertEqual(len(lines), 2)
        head, row = lines
        self.assertRegex(head['name'], r'\(1\)$')                            # its group, by what it makes
        self.assertEqual((row['favor'], row['standing'], row['you']), ('30', 'Neutral', 'Can buy'))   # CRATE-20, 18
        self.assertEqual(row['who'], 'No ' + self.prof + ' here')
        self.assertIn(self.rn or str(self.ri), row['name'])
        s.run(f'fake.enter({WIN}.corners.list.rows[2])')
        tip = s.pyev('GameTooltip.lines')
        self.assertIn("30 Merchant's Favor at Stondry Darkhammer", tip)
        self.healthy()

    def test_ctrl_click_tries_on_what_it_makes(self):
        s = self.s                                                           # UI-28d
        s.run("DressUpItemLink = function(l) fake.dressed = l end; IsModifiedClick = function(a) return a == 'DRESSUP' end")
        self.click_line('corners', 2)
        product = s.ev(f'{WIN}.corners.list.rows[2].entry.row.product')
        self.assertTrue(product)
        self.assertEqual(s.ev('fake.dressed'), 'item:' + str(product))      # what the recipe makes, by id
        self.assertNotIn('30 at Stondry Darkhammer', self.chat())           # its own click did not run
        self.healthy()

    def test_a_click_says_where_and_alt_click_leads_to_its_vendor(self):
        s = self.s
        self.click_line('corners', 2)
        self.assertIn('30 at Stondry Darkhammer', self.chat())               # Merchant's Favor's own tip words
        self.assertIsNone(self.need('Find', 'go'))
        s.run('IsAltKeyDown = function() return true end')
        self.click_line('corners', 2)                                        # UI-38: Alt-click leads there
        self.assertEqual(self.need('Find', 'go')['words'], 'Go to Stondry Darkhammer')
        self.healthy()


# ------------------------------------------------------------------------------------------------ the Browse page
BROWSE_PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
                 "['2589'] = {120, 95, 500}, ['2589:12'] = {300, 280, 10}, ['2320'] = {80, 60, 100}}}}; "
                 "NS.dataStamps = NS.dataStamps or {}; NS.dataStamps['PriceData.lua'] = 'test feed'")


class BrowseTests(WindowCase):
    """UI-28c (12-07, "i used to be able to search through vendors for items like the auction house do you rmember? like
    find all vendor items had an auction like click and search?"): ArthasForever2's Browse, back on the big window."""

    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'GuideData', 'ItemList', 'PriceData'], ui=True,
                           before='fake.pos = {map = 1429, x = 0.42, y = 0.66}')        # Goldshire
        self.s.run(BROWSE_PRICES)
        self.s.login()
        self.s.frame(2)
        self.s.run("NS.bus.publish('Companion.window')")
        self.tab('browse')
        for _ in range(200):
            if self.s.ev('NS.bigWindow.browseItems.ready'):
                break
            self.s.frame(1)
        self.s.frame(2)
        self.assertTrue(self.s.ev('NS.bigWindow.browseItems.ready'))

    def search(self, words):
        self.s.run(f"fake.type({WIN}.browse.search, '{words}')")
        self.s.advance(1)
        self.s.frame(2)
        return self.lines('browse')

    def toggle(self, key):
        self.s.run(f'fake.click({WIN}.browse.toggles.{key})')
        self.s.frame(2)

    def every(self, field):
        """A column of every line that passes (the list makes only the lines shown)."""
        return self.s.pyev('(function() local U = NS.bigWindow.browseItems local out = {} '
                           'for _, i in ipairs(NS.bigWindow.browseQuery().list) do out[#out + 1] = U.' + field + '[i] end '
                           'return out end)()') or []

    def test_vendor_items_and_house_prices_searchable_with_who_sells_them(self):
        s = self.s
        lines = self.search('coarse thread')
        self.assertEqual([l['name'] for l in lines], ['Coarse Thread'])
        row = lines[0]
        self.assertEqual(row['from'], 'Both')                        # a vendor sells it and the house has a price
        vendor = s.ev("(NS.ask('World', 'vendorPrice', 2320) or {}).unit")
        self.assertEqual(row['price'], s.ev(f'NS.bigWindow.money({min(vendor, 60)})'))   # the cheaper
        self.assertEqual(row['sells'], '1')                          # a day
        lines = self.search('linen cloth')
        self.assertEqual([l['name'] for l in lines], ['Linen Cloth'])
        self.assertEqual((lines[0]['from'], lines[0]['price'], lines[0]['sells']), ('AH', '95c', '5'))   # the plain key's
        self.assertIn('1 item', s.ev(f'{WIN}.browse.count:GetText()'))
        self.healthy()

    def test_the_vendors_and_house_switches_the_tree_and_the_sort(self):
        s = self.s
        self.toggle('ah')                                            # vendors only: no Linen Cloth
        self.assertEqual(self.search('linen cloth'), [])
        self.assertEqual(s.ev(f'{WIN}.browse.more:GetText()'), 'Nothing matches.')
        self.toggle('ah')
        self.toggle('vendors')                                       # the house only: Coarse Thread is the house's
        self.assertEqual(self.search('coarse thread')[0]['from'], 'AH')
        self.toggle('vendors')
        self.search('')
        everything = s.ev(f'{WIN}.browse.list.entries.n')
        self.assertEqual(len([r for r in self.lines('browse')]), 13)  # only the lines shown are made
        self.assertGreater(everything, 100)                          # every vendor item of his side, and the feed's
        # the tree: Trade Goods > Cloth holds Linen Cloth, not Coarse Thread
        s.run('(function() for _, r in ipairs(' + WIN + '.browse.menu.rows) do if r:IsShown() and '
              'r.cells.words:GetText():find("Trade Goods", 1, true) then fake.click(r) return end end end)()')
        s.frame(2)
        s.run('(function() for _, r in ipairs(' + WIN + '.browse.menu.rows) do if r:IsShown() and '
              'r.cells.words:GetText():find("Cloth", 1, true) then fake.click(r) return end end end)()')
        s.frame(2)
        names = self.every('name')
        self.assertIn('Linen Cloth', names)
        self.assertNotIn('Coarse Thread', names)
        self.assertLess(len(names), everything)
        # a click on Price sorts high first, again low first
        s.run(f'fake.click({WIN}.browse.heads.price)')
        s.frame(2)
        self.assertIn('(high)', s.ev(f'{WIN}.browse.heads.price.text:GetText()'))
        self.healthy()

    def test_usable_and_the_level_range(self):
        s = self.s
        s.run(f"fake.type({WIN}.browse.lo, '20')")
        self.s.advance(1)
        self.s.frame(2)
        levels = self.every('req')
        self.assertTrue(levels and all(l >= 20 for l in levels))
        s.run(f"fake.type({WIN}.browse.lo, '')")
        self.toggle('usable')                                        # level 1: nothing over his level
        self.s.advance(1)
        self.s.frame(2)
        levels = self.every('req')
        self.assertTrue(levels and all(l <= s.ev('UnitLevel("player")') for l in levels))
        self.healthy()

    def test_a_click_shows_its_vendors_nearest_first_and_one_leads_there(self):
        s = self.s
        self.search('coarse thread')
        self.click_line('browse', 1)
        self.assertTrue(self.lines('browse')[0]['lit'])
        self.assertEqual(s.ev(f'{WIN}.browse.detail[1]:GetText()'), 'Coarse Thread')
        self.assertIn('Usual at the house: 60c', s.ev(f'{WIN}.browse.detail[3]:GetText()'))
        sellers = s.pyev(f'(function() local out = {{}} for _, e in ipairs({WIN}.browse.sellers.entries) do out[#out + 1] = e.cells end return out end)()')
        self.assertEqual(sellers[0]['name'], 'Tharynn Bouden')       # Goldshire's, nearest
        s.run(f'fake.click({WIN}.browse.sellers.rows[1])')
        s.frame(2)
        self.assertEqual(self.need('Find', 'go')['words'], 'Go to Tharynn Bouden')
        self.assertIn('Tharynn Bouden', s.ev(f'{WIN}.browse.status:GetText()'))
        self.healthy()

    def test_alt_click_leads_to_its_nearest_vendor(self):
        s = self.s
        self.search('coarse thread')
        s.run('IsAltKeyDown = function() return true end')
        self.click_line('browse', 1)                                 # UI-38
        self.assertEqual(self.need('Find', 'go')['words'], 'Go to Tharynn Bouden')
        self.healthy()

    def test_ctrl_click_tries_it_on_and_shift_click_links_it(self):
        # UI-28d (12-07): "like ctrl + click to view it in the dressing room?"
        s = self.s
        self.search('coarse thread')
        s.run("DressUpItemLink = function(l) fake.dressed = l end; ChatEdit_InsertLink = function(l) fake.linked = l end; "
              "IsModifiedClick = function(a) return a == 'DRESSUP' end")
        self.click_line('browse', 1)
        self.assertIn('2320', s.ev('fake.dressed'))
        self.assertIsNone(s.ev('NS.bigWindow.browse.selected'))       # the line's own click did not run
        self.assertIsNone(self.need('Find', 'go'))
        s.run("fake.dressed = nil; IsModifiedClick = function(a) return a == 'CHATLINK' end")
        self.click_line('browse', 1)
        self.assertIsNone(s.ev('fake.dressed'))
        self.assertIsNone(s.ev('NS.bigWindow.browse.selected'))
        s.run("IsModifiedClick = function() return false end")
        self.click_line('browse', 1)                                 # a plain click shows it
        self.assertEqual(s.ev('NS.bigWindow.browse.selected'), 2320)
        self.healthy()

    def test_finds_last_line_opens_browse_at_the_words(self):
        s = self.s
        s.run(f'fake.click({WIN}.close)')
        s.run("NS.bus.publish('Find panel.search', 'coarse thread')")
        res = s.pyev("(NS.ask('Find', 'results'))")
        self.assertEqual(res[-1]['kind'], 'browse')
        self.assertIn('Browse', res[-1]['words'])
        s.run(f"NS.bus.publish('Find panel.pick', {len(res)})")
        s.frame(3)
        self.assertTrue(self.shown())
        self.assertEqual(s.ev('NS.bigWindow.current()'), 'browse')
        self.assertEqual(s.ev(f'{WIN}.browse.search:GetText()'), 'coarse thread')
        self.assertEqual([l['name'] for l in self.lines('browse')], ['Coarse Thread'])
        self.healthy()


# ---------------------------------------------------------------------------- the Make money page's crafts and runs
class MoneyTests(WindowCase):
    def setUp(self):
        self.s = self.make(plugs=ALL_PLUGS, ui=True)
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.login()
        self.s.advance(4, dt=0.5)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Companion.window')")
        self.tab('money')

    def whats(self):
        return [l['what'] for l in self.lines('money')]

    def test_a_line_for_each_crafting_profession_and_the_flips(self):
        s = self.s
        whats = self.whats()
        self.assertIn('What gold pays for, the most minutes saved a copper first; the reserve is never spent', whats)
        board = s.pyev("NS.ask('Crafts to sell', 'board')")
        profs = sorted(board['profs']) if isinstance(board.get('profs'), dict) else []
        if profs:                                                             # MONEY-29b: one line a profession
            i = next(n for n, w in enumerate(whats) if w.startswith('Crafts to sell'))
            self.assertEqual([w.split(':')[0] for w in whats[i + 1:i + 1 + len(profs)]], profs)
        else:
            self.assertTrue(any(w.startswith('Crafts to sell') for w in whats))
        # AH-61: a vendor flip is a line, and a click leads to its vendor
        s.run("NS.test_vflip = {{item = '2589', count = 5, unit = 10, cost = 50, resale = 30, profit = 100, npc = 54, "
              "vendorName = 'Corina Steele', place = {map = 1429, x = 41.7, y = 65.9, name = 'Corina Steele', npc = 54}, "
              "why = 'a test'}}")
        s.run("(function() for m in NS.each() do if m.name == 'Flips' then m.answers.vendorFlips = function() return NS.test_vflip end end end end)()")
        s.run("NS.bus.publish('Flips.vendorFlips')")
        s.frame(2)
        whats = self.whats()
        i = whats.index('Vendor flips: bought from a vendor under what the house pays, and sold there (AH-61)')
        self.assertEqual(whats[i + 1], 'Buy 5 Linen Cloth from Corina Steele')
        self.click_line('money', i + 2)
        self.assertEqual(self.need('Find', 'go')['words'], 'Go to Corina Steele')
        self.healthy()

    def test_the_run_planner_opens_from_the_page(self):
        s = self.s
        self.assertFalse(s.ev("NS.ask('Run window', 'shown')"))
        s.run(f'fake.click({WIN}.money.plan)')                               # FARM-31, as /fsrun
        s.frame(2)
        self.assertTrue(s.ev("NS.ask('Run window', 'shown')"))
        self.healthy()


if __name__ == '__main__':
    unittest.main()
