"""The switch from ArthasForever2 (11-28): the two never run together, and his old To do key presses ours."""
import unittest

from harness import SquireCase

BINDINGS = """
fake.bindings = {['F'] = 'CLICK ArthasForever2Button:LeftButton', ['G'] = 'CLICK ArthasForever2Button:LeftButton'}
fake.bindingsSaved = 0
function GetBindingKey(cmd)
    local out = {}
    for key, c in pairs(fake.bindings) do if c == cmd then out[#out + 1] = key end end
    table.sort(out)
    return unpack(out)
end
function SetBinding(key, cmd) fake.bindings[key] = cmd; return true end
function GetCurrentBindingSet() return 2 end
function SaveBindings(set) fake.bindingsSaved = fake.bindingsSaved + 1 end
"""


class SwitchTests(SquireCase):
    def test_his_old_to_do_keys_press_ours_once(self):
        s = self.make()
        s.run(BINDINGS)
        s.login()
        self.assertEqual(s.ev("fake.bindings['F']"), 'CLICK ForeverSquireTodoButton:LeftButton')
        self.assertEqual(s.ev("fake.bindings['G']"), 'CLICK ForeverSquireTodoButton:LeftButton')
        self.assertEqual(s.ev('fake.bindingsSaved'), 1)
        self.assertTrue(any('F, G now presses' in (t or '') for t in s.pyev('fake.chat') or []))
        # once ours has a key, nothing moves again (a key he set himself stays his)
        s.run("fake.bindings['H'] = 'CLICK ArthasForever2Button:LeftButton'")
        self.assertEqual(s.pyev('NS.game.takeOldKeys()'), [])
        self.assertEqual(s.ev("fake.bindings['H']"), 'CLICK ArthasForever2Button:LeftButton')

    def test_with_arthasforever2_on_nothing_runs_and_no_key_moves(self):
        s = self.make()
        s.run(BINDINGS)
        s.run("fake.loaded['ArthasForever2'] = true")
        s.login()
        self.assertEqual(s.ev("fake.bindings['F']"), 'CLICK ArthasForever2Button:LeftButton')
        # OTHER-17 (11-29): ForeverSquire turns ArthasForever2 off and waits for a reload; nothing of it runs meanwhile
        self.assertTrue(any('takes over' in (t or '') for t in s.pyev('fake.chat') or []))


if __name__ == '__main__':
    unittest.main()
