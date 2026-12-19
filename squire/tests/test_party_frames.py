"""UI-69 (12-05: "ina party use the raid frames in the screenshot top left and hide the single character health/mana/name/
character icon that is next to the chat box"): in a party or raid his portrait frame hides by the game's own secure
driver; out of one it shows. Put on only out of a fight; the module switched off takes it away."""
import unittest

from harness import Squire

FAKES = ("PlayerFrame = CreateFrame('Frame', 'PlayerFrame'); fake.drivers = {}; "
         "function RegisterStateDriver(f, k, v) if f == PlayerFrame then fake.drivers[k] = v end end; "
         "function UnregisterStateDriver(f, k) if f == PlayerFrame then fake.drivers[k] = nil end end")
HIDE = '[group] hide; show'


class PartyFramesTests(unittest.TestCase):
    def make(self, fight=False):
        s = Squire(before=FAKES, ui=True)
        if fight:
            s.run('fake.enterCombat()')
        s.login()
        s.advance(1)
        s.frame(2)
        return s

    def test_the_switch_is_the_first_line_of_the_settings_screen_tab(self):     # UI-69a, UI-70 (12-05)
        # "ok, the personal character health bar/mana/character icon we made disappear in party lenna wants it back now so can you just make it an optional setting somewhere appropriate? you might need to redesign the menu and options"
        s = self.make()
        s.run("NS.bus.publish('Companion.settings')")
        s.run('(function() for _, c in ipairs(ForeverSquireSettings.children) do if c.text and c.text:GetText() == "Screen" then fake.click(c) end end end)()')
        lines = s.pyev("NS.ask('Settings', 'screen')")
        self.assertEqual((lines[0]['kind'], lines[0]['words']), ('head', 'In a party'))
        self.assertEqual((lines[1]['kind'], lines[1]['module'], lines[1]['value']), ('module', 'Party frames', 'ready'))
        self.assertTrue(lines[1]['words'].startswith('Hide your own frame by the chat'))
        heads = [l['words'] for l in lines if l['kind'] == 'head']
        self.assertEqual(heads, ['In a party', 'Showing the way', 'The flight map', 'Your action bars'])   # UI-72
        keys = [l['key'] for l in lines if l['kind'] == 'setting']
        self.assertEqual(keys, ['compass', 'beacon', 'heads', 'trail', 'mapRoute', 'partyPins', 'partyPinHide', 'headSize',
                                'trailSize', 'glow', 'size'])
        button = ('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.line and c:IsShown() and '
                  'c.line.module == "Party frames" and c.line.kind == "module" then return c end local r = walk(c) if r then '
                  'return r end end end return walk(ForeverSquireSettings) end)()')
        self.assertEqual(s.ev(button + '.a.text:GetText()'), 'On')
        s.run('PlayerFrame:Hide()')                                      # the game's driver hid it in a party
        s.run('fake.click(' + button + '.a)')                            # Lenna: Off
        self.assertEqual(s.ev("NS.state('Party frames')"), 'off')
        self.assertIsNone(s.pyev('fake.drivers.visibility'))
        self.assertTrue(s.pyev('PlayerFrame:IsShown()'))                 # her frame back
        self.assertEqual(s.ev(button + '.a.text:GetText()'), 'Off')
        s.run('fake.click(' + button + '.a)')                            # and On again
        self.assertEqual(s.ev("NS.state('Party frames')"), 'ready')
        self.assertEqual(s.pyev('fake.drivers.visibility'), HIDE)
        compass = ('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.line and c:IsShown() and '
                   'c.line.kind == "setting" and c.line.s.key == "compass" then return c end local r = walk(c) if r then '
                   'return r end end end return walk(ForeverSquireSettings) end)()')
        s.run('fake.click(' + compass + '.a)')
        self.assertTrue(s.pyev("NS.setting('Wayfinding', 'compass')"))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_his_frame_hides_in_a_group_and_the_switch_takes_it_away(self):
        s = self.make()
        self.assertEqual(s.pyev('fake.drivers.visibility'), HIDE)
        s.run('PlayerFrame:Hide()')                                      # the game's driver hid it in a party
        s.run("NS.setEnabled('Party frames', false)")
        self.assertIsNone(s.pyev('fake.drivers.visibility'))
        self.assertTrue(s.pyev('PlayerFrame:IsShown()'))                 # back as the game keeps it
        s.run("NS.setEnabled('Party frames', true)")
        self.assertEqual(s.pyev('fake.drivers.visibility'), HIDE)
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_login_in_a_fight_puts_it_on_after_the_fight(self):
        s = self.make(fight=True)
        self.assertIsNone(s.pyev('fake.drivers.visibility'))              # never in a fight (Q-SEC-13)
        s.run('fake.leaveCombat()')
        s.frame(2)
        self.assertEqual(s.pyev('fake.drivers.visibility'), HIDE)
        self.assertEqual(s.pyev('NS.errors'), [])


if __name__ == '__main__':
    unittest.main()
