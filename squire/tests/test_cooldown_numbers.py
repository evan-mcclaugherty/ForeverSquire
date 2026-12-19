"""UI-72 (12-16: "is there anyway to get a big number countdown for spells on cooldown in my action bars? I looked at
bartender but i don't see options"; "build it in the addon which option to turn off and on"): the game's own countdown
setting turned on and its numbers made big on every action button, the game's bars and Bartender's, one made later too;
off, the setting back to his and each font back. A line of the Settings page's Screen tab, with the numbers' size."""
import unittest

from harness import Squire

FAKES = r"""
fake.cvars.countdownForCooldowns = '0'
fake.cdfs = {}
function fake.cdButton(name, w, b)
    b = b or CreateFrame('Button', name)
    b.w = w
    if not b.GetWidth then b.GetWidth = function(self) return self.w end end
    local cd = CreateFrame('Cooldown', name and (name .. 'Cooldown') or nil)
    local fs = cd:CreateFontString()
    fs.font = {'Fonts\\ARIALN.TTF', 12, ''}
    function fs:GetFont() return self.font[1], self.font[2], self.font[3] end
    function cd:GetCountdownFontString() return fs end
    function cd:SetHideCountdownNumbers(v) self.hidden = v end
    b.cooldown = cd
    fake.cdfs[name or tostring(b)] = fs
    return b
end
fake.cdButton('ActionButton1', 36)
fake.cdButton('MultiBarBottomLeftButton3', 30)
fake.barsOn('Default', 'hotkey')
fake.bt1 = fake.cdButton('BT4Button1', 40, fake.button(116))
fake.bt1.config.cooldownCount = nil
"""


class CooldownNumbersTests(unittest.TestCase):
    def make(self, fight=False, saved=None):
        s = Squire(before=FAKES, ui=True, saved=saved)
        if fight:
            s.run('fake.enterCombat()')
        s.login()
        s.advance(1)
        s.frame(2)
        return s

    def font(self, s, name):
        return s.pyev(f"fake.cdfs['{name}'].font")

    def test_on_at_first_the_numbers_show_big_on_every_bar(self):
        s = self.make()
        self.assertEqual(s.ev('fake.cvars.countdownForCooldowns'), '1')            # the game's own numbers shown
        self.assertEqual(self.font(s, 'ActionButton1'), ['Fonts\\ARIALN.TTF', 20, 'OUTLINE'])     # 36 x 0.55
        self.assertEqual(self.font(s, 'MultiBarBottomLeftButton3')[1], 17)
        self.assertEqual(self.font(s, 'BT4Button1')[1], 22)                         # Bartender's too
        self.assertIs(s.ev('fake.bt1.cooldown.hidden'), False)                      # its own unset: it follows the game's
        d = s.pyev("NS.ask('Cooldown numbers', 'debug')")
        self.assertEqual((d['on'], d['big'], d['setting'], d['settingWas']), (True, 3, '1', '0'))

    def test_a_button_bartender_makes_later_gets_them_too(self):
        s = self.make()
        s.run("fake.late = fake.cdButton(nil, 36, {icon = {SetVertexColor = function() end}, config = {}}); "
              "fake.lab.buttons[fake.late] = true; "
              "for _, fn in ipairs(fake.lab.callbacks.OnButtonCreated or {}) do fn('OnButtonCreated', fake.late) end")
        self.assertEqual(s.ev('fake.late.cooldown:GetCountdownFontString().font[2]'), 20)

    def test_switched_off_the_setting_and_each_font_go_back(self):
        s = self.make()
        s.run("NS.setEnabled('Cooldown numbers', false)")
        s.frame(2)
        self.assertEqual(s.ev('fake.cvars.countdownForCooldowns'), '0')            # his own, as he had it
        self.assertEqual(self.font(s, 'ActionButton1'), ['Fonts\\ARIALN.TTF', 12, ''])
        self.assertEqual(self.font(s, 'BT4Button1'), ['Fonts\\ARIALN.TTF', 12, ''])
        self.assertIs(s.ev('fake.bt1.cooldown.hidden'), True)
        s.run("NS.setEnabled('Cooldown numbers', true)")
        s.frame(2)
        self.assertEqual(self.font(s, 'ActionButton1')[1], 20)
        self.assertEqual(s.ev('fake.cvars.countdownForCooldowns'), '1')

    def test_the_size_setting_makes_them_bigger(self):
        s = self.make()
        s.run("NS.setSetting('Cooldown numbers', 'size', 70)")
        s.frame(2)
        self.assertEqual(self.font(s, 'ActionButton1')[1], 25)                      # 36 x 0.70

    def test_in_a_fight_it_waits_for_the_end(self):
        s = self.make(fight=True)
        self.assertEqual(s.ev('fake.cvars.countdownForCooldowns'), '0')
        self.assertEqual(self.font(s, 'ActionButton1')[1], 12)
        s.run('fake.leaveCombat()')
        s.frame(2)
        self.assertEqual(s.ev('fake.cvars.countdownForCooldowns'), '1')
        self.assertEqual(self.font(s, 'ActionButton1')[1], 20)

    def test_its_switch_and_size_are_on_the_settings_screen_tab(self):
        s = self.make()
        lines = s.pyev("NS.ask('Settings', 'screen')")
        heads = [l['words'] for l in lines if l['kind'] == 'head']
        self.assertIn('Your action bars', heads)
        i = next(n for n, l in enumerate(lines) if l['kind'] == 'head' and l['words'] == 'Your action bars')
        self.assertEqual((lines[i + 1]['kind'], lines[i + 1]['module']), ('module', 'Cooldown numbers'))
        self.assertTrue(lines[i + 1]['words'].startswith('Big countdown numbers on your action buttons'))
        self.assertEqual((lines[i + 2]['kind'], lines[i + 2]['key']), ('setting', 'size'))


if __name__ == '__main__':
    unittest.main()
