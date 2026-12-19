"""Text inside its windows (11-28, his first session): the Companion's title ran under its menu, the rows and the scan line
past the window, the Settings labels carried ": false" into the On/Off column, the mode menu drew through the list, and
Find showed no box to type in ("there's nothing in find")."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {}
local L = FS.module('Questing', {mode = {}})
L:answer('steps', function() return {} end)
FS.test.bags = FS.module('Satchel', {settings = {
    {key = 'tracking', default = false, scope = 'character',
     words = 'On the HUD: flight masters, innkeepers and other tracking from the minimap (FARM-40e)'},
    {key = 'hours', default = 2, min = 1, max = 8, words = 'Hours a farm pick lasts after it was picked or last looted at (FARM-06)'}}})
'''
LONG = 'Scan: the house is sending its list, 0:29 of about 5:00, and every price is read as it comes in'

FONTS = ('ForeverSquireCompanion', 'ForeverSquireCompanionRows', 'ForeverSquireModeMenu', 'ForeverSquireFind',
         'ForeverSquireSettings', 'ForeverSquireSale', 'ForeverSquireLoot', 'ForeverSquireMoneyBoard',
         'ForeverSquireHudMenu', 'ForeverSquireArrow', 'ForeverSquireCompass', 'ForeverSquireBeacon',
         'ForeverSquireMapRouteList')


class LayoutCase(SquireCase):
    def setUp(self):
        self.s = self.make(ui=True)
        self.s.module(WORLD)
        self.s.login()
        self.s.run(f"NS.test.bags:need('scan', {{words = '{LONG}', urgency = 'now'}})")
        self.s.run("NS.test.bags:need('mail', {words = 'Mail 10 Briarthorn to Corwin Tidwell', urgency = 'now'})")
        self.s.frame(2)

    def header(self, label):
        return (f'(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == '
                f'"{label}" then return c end end end)()')


class CompanionTests(LayoutCase):
    def test_the_title_is_the_mode_and_ends_before_the_menu(self):
        s = self.s
        title = 'ForeverSquireCompanion.regions[2]'
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'No Mode')
        self.assertEqual(s.ev(f'{title}:GetText()'), 'Free play')         # the mode alone, in its words (MODE-04)
        width = s.ev(f'{title}.w')
        mode_x = s.ev(f'{self.header("Menu")}.point[4]')                  # the Mode button's right edge, from the right
        mode_w = s.ev(f'{self.header("Menu")}.w')
        left_of_menu = s.ev('ForeverSquireCompanion.w') + mode_x - mode_w   # where the menu's first button starts
        self.assertLessEqual(8 + width, left_of_menu)
        self.assertFalse(s.ev(f'{title}:IsTruncated()'))

    def draw_long(self):
        self.s.run("NS.companion.draw({{id = 'a', words = '%s', kind = 'now'}, {id = 'b', words = 'Mail 10 Briarthorn to "
                   "Corwin Tidwell', kind = 'now'}}, {}, 'a', nil)" % LONG)

    def test_a_long_row_wraps_inside_the_window_and_the_next_one_moves_down(self):
        s = self.s
        self.draw_long()
        rows = ('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                'if c.text and c.rowId and c:IsShown() then out[#out + 1] = c end end return out end)()')
        first, second = f'{rows}[1]', f'{rows}[2]'
        self.assertEqual(s.ev(f'{first}.text:GetText()'), LONG)
        self.assertLessEqual(s.ev(f'{first}.text.w'), s.ev('ForeverSquireCompanionRows.w') - 12)
        self.assertEqual(s.ev(f'{first}.text:GetNumLines()'), 2)
        h = s.ev(f'{first}.h')
        self.assertGreater(h, 18)
        self.assertEqual(-s.ev(f'{second}.point[5]'), -s.ev(f'{first}.point[5]') + h)   # right under it
        self.assertGreaterEqual(s.ev('ForeverSquireCompanionRows.h'), h + s.ev(f'{second}.h'))

    def test_the_to_do_button_wraps_its_words_inside_itself(self):
        s = self.s
        self.draw_long()
        self.assertEqual(s.ev('ForeverSquireTodoButton.label:GetText()'), LONG)
        self.assertLessEqual(s.ev('ForeverSquireTodoButton.label.w'), s.ev('ForeverSquireTodoButton.w') - 8)
        self.assertGreaterEqual(s.ev('ForeverSquireTodoButton.h'), s.ev('ForeverSquireTodoButton.label:GetStringHeight()'))

    def test_the_mode_menu_is_over_everything_and_closes_on_a_click_outside(self):
        s = self.s
        s.run(f'fake.click({self.header("Menu")})')
        self.assertTrue(s.ev('ForeverSquireModeMenu:IsShown()'))
        self.assertEqual(s.ev('ForeverSquireModeMenu.strata'), 'DIALOG')
        self.assertTrue(s.ev('(function() for _, n in ipairs(UISpecialFrames) do if n == "ForeverSquireModeMenu" then return true end end end)()'))
        widest = s.ev('(function() local w = 0 for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() then '
                      'w = math.max(w, c.text:GetStringWidth()) end end return w end)()')
        self.assertGreaterEqual(s.ev('ForeverSquireModeMenu.w'), widest + 8)
        # a click on its own button is the button's (it toggles), a click on the world closes it
        s.run(f'{self.header("Menu")}.mouseOver = true')
        s.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')
        self.assertTrue(s.ev('ForeverSquireModeMenu:IsShown()'))
        s.run(f'{self.header("Menu")}.mouseOver = false')
        s.fire('GLOBAL_MOUSE_DOWN', 'LeftButton')
        self.assertFalse(s.ev('ForeverSquireModeMenu:IsShown()'))


class FindTests(LayoutCase):
    def box(self):
        return '(function() for _, c in ipairs(ForeverSquireFind.children) do if c.kind == "EditBox" then return c end end end)()'

    def test_find_opens_with_a_box_to_see_its_words_and_what_to_type(self):
        s = self.s
        s.run(f"fake.click({self.header('Find')})")
        self.assertTrue(s.ev('ForeverSquireFind:IsShown()'))
        self.assertEqual(s.ev('ForeverSquireFind.strata'), 'HIGH')
        self.assertTrue(s.ev(f'{self.box()}.field ~= nil and {self.box()}.field.colorTexture ~= nil'))
        self.assertIn('An item, a name or a place', s.ev(f'{self.box()}.hint:GetText()'))
        self.assertTrue(s.ev(f'{self.box()}:HasFocus()'))                        # UI-44f: the cursor is in it at once
        self.assertFalse(s.ev(f'{self.box()}.hint:IsShown()'))                   # typing: the words are gone
        note = '(function() for _, r in ipairs(ForeverSquireFind.regions) do if r.kind == "FontString" and r.text and r.text:find("two letters") then return r end end end)()'
        self.assertTrue(s.ev(f'{note}:IsShown()'))
        self.assertTrue(s.ev('(function() for _, n in ipairs(UISpecialFrames) do if n == "ForeverSquireFind" then return true end end end)()'))
        # let go (Escape): the words come back
        s.run(f'{self.box()}:ClearFocus(); {self.box()}.scripts.OnEditFocusLost({self.box()})')
        self.assertTrue(s.ev(f'{self.box()}.hint:IsShown()'))


class SettingsTests(LayoutCase):
    def test_a_label_never_carries_its_value_and_ends_before_the_value_column(self):
        s = self.s
        s.run(f"fake.click({self.header('Set')})")
        s.run('(function() for _, c in ipairs(ForeverSquireSettings.children) do if c.text and c.text:GetText() == "Modules" then fake.click(c) end end end)()')
        cell = ('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.mod == "Satchel" then return c end '
                'local r = walk(c) if r then return r end end end return walk(ForeverSquireSettings) end)()')
        s.run(f'fake.click({cell})')
        lines = ('(function() local out = {} local function walk(f) for _, c in ipairs(f.children or {}) do '
                 'if c.line and c:IsShown() then out[#out + 1] = c end walk(c) end end walk(ForeverSquireSettings) return out end)()')
        n = s.ev(f'#{lines}')
        seen = 0
        for i in range(1, n + 1):
            w = f'{lines}[{i}]'
            text = s.ev(f'{w}.label:GetText()')
            self.assertNotRegex(text, r': (true|false|-?\d+(\.\d+)?)$')
            self.assertLessEqual(s.ev(f'{w}.label.w') + 14, s.ev(f'{w}.w') - 104)
            self.assertGreaterEqual(s.ev(f'{w}.h'), s.ev(f'{w}.label:GetStringHeight()'))
            if s.ev(f'{w}.line.kind') == 'setting' and s.ev(f"{w}.line.module") == 'Satchel':
                seen += 1
                if s.ev(f"{w}.line.s.key") == 'hours':
                    self.assertEqual(s.ev(f'{w}.val:GetText()'), '2')
                else:
                    self.assertEqual(s.ev(f'{w}.a.text:GetText()'), 'Off')
        self.assertEqual(seen, 2)

    def test_both_pages_fit_the_window(self):
        """UI-51: two panels side by side that fit the window, no scrolling: nothing drawn past the window's edge."""
        s = self.s
        s.run(f"fake.click({self.header('Set')})")
        for page in ('Who does what', 'Modules'):
            s.run('(function() for _, c in ipairs(ForeverSquireSettings.children) do if c.text and c.text:GetText() == "%s" then fake.click(c) end end end)()' % page)
            # every shown cell or line lies inside the window (its offset from the top-left, its size)
            out = s.pyev('(function() local W, H = ForeverSquireSettings.w, ForeverSquireSettings.h local bad = {} '
                         'local function walk(f, ox, oy) for _, c in ipairs(f.children or {}) do if c:IsShown() then '
                         'local x, y = ox, oy if c.point and c.point[1] == "TOPLEFT" and c.point[2] == f then x, y = ox + (c.point[4] or 0), oy - (c.point[5] or 0) end '
                         'if x + (c.w or 0) > W + 1 or y + (c.h or 0) > H + 1 then bad[#bad + 1] = tostring(c.mod or (c.text and c.text.GetText and c.text:GetText()) or c.kind) end '
                         'walk(c, x, y) end end end walk(ForeverSquireSettings, 0, 0) return bad end)()') or []
            self.assertEqual(out, [], page)


class EveryTextTests(LayoutCase):
    def test_no_text_without_a_width_is_wider_than_its_frame(self):
        s = self.s
        for e in ("Companion.find", "Companion.settings", "Companion.hud", "Companion.money"):
            s.run(f"NS.bus.publish('{e}')")
        s.frame(2)
        names = ', '.join(f'"{n}"' for n in FONTS)
        bad = s.pyev('(function() local out = {} local seen = {} '
                     'local function walk(f) if not f or seen[f] then return end seen[f] = true '
                     '  for _, r in ipairs(f.regions or {}) do '
                     '    if r.kind == "FontString" and r.text and r.text ~= "" and not r.w and f.w and r:GetStringWidth() > f.w then '
                     '      out[#out + 1] = tostring(r.text) end end '
                     '  for _, c in ipairs(f.children or {}) do walk(c) end end '
                     f'for _, n in ipairs({{{names}}}) do walk(_G[n]) end return out end)()') or []
        self.assertEqual(bad, [])


if __name__ == '__main__':
    unittest.main()
