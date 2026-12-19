"""Every action has one shape: check, one action, wait for the confirming event (with a timeout),
retry a set number of times, give up with a chat line (docs/history/REDESIGN.md round 2, item 4)."""
import unittest

from base import CoreCase

SETUP = """
NS.Exec.reset()
T.said, T.acts, T.gaveUp, T.after = {}, 0, {}, {}
NS.Exec.env = {now = T.clock, say = function(t) T.said[#T.said + 1] = t end,
               onGiveUp = function(name, step, why) T.gaveUp[#T.gaveUp + 1] = name .. ':' .. why end}
T.ok = true
NS.Exec.define{
    name = 'take', events = {'BAG_UPDATE_DELAYED', 'UI_ERROR_MESSAGE'}, timeout = 3, retries = 2,
    check = function(step) if T.ok then return true end return false, 'the bank is closed' end,
    act = function(step) T.acts = T.acts + 1; if step.boom then error('kaput') end end,
    confirm = function(step, event, msg)
        if event == 'UI_ERROR_MESSAGE' then return false, msg end
        return true
    end,
    after = function(step, result) T.after[#T.after + 1] = result end,
    say = function(step, why) return 'Could not take ' .. step.item .. ': ' .. why end,
}
"""


class ExecTests(CoreCase):
    def press(self, name='take', step="{item = 'Hearthstone'}"):
        return self.lua.eval(f"table.concat({{NS.Exec.press('{name}', {step})}}, '|')")

    def setUp(self):
        super().setUp()
        self.run_lua(SETUP)

    def test_a_check_that_fails_skips_without_acting(self):
        self.run_lua('T.ok = false')
        self.assertEqual(self.press(), 'skip|the bank is closed')
        self.assertEqual(self.ev('T.acts'), 0)
        self.assertIsNone(self.ev('NS.Exec.busy'))

    def test_one_action_then_the_confirming_event(self):
        self.assertEqual(self.press(), 'acting')
        self.assertEqual(self.ev('T.acts'), 1)
        self.assertEqual(self.ev("(NS.Exec.event('BAG_UPDATE_DELAYED'))"), 'done')
        self.assertIsNone(self.ev('NS.Exec.busy'))
        self.assertEqual(self.ev('T.after[1]'), 'done')

    def test_one_at_a_time(self):
        self.press()
        self.assertEqual(self.press(), 'busy')
        self.assertEqual(self.ev('T.acts'), 1)

    def test_events_it_does_not_listen_to_change_nothing(self):
        self.press()
        self.assertIsNone(self.ev("(NS.Exec.event('MAIL_SHOW'))"))
        self.assertIsNotNone(self.ev('NS.Exec.busy'))

    def test_silence_retries_then_gives_up_with_a_chat_line(self):
        self.press()
        for _ in range(3):
            self.run_lua('T.now = T.now + 3.5; NS.Exec.update()')
        self.assertEqual(self.ev('T.acts'), 3)                  # the first try and two retries
        self.assertEqual(self.ev('T.said[1]'), 'Could not take Hearthstone: no answer')
        self.assertEqual(self.ev('T.gaveUp[1]'), 'take:no answer')
        self.assertEqual(self.ev('T.after[1]'), 'gave up')
        self.assertIsNone(self.ev('NS.Exec.busy'))

    def test_a_refusal_retries_at_once(self):
        self.press()
        self.assertEqual(self.ev("(NS.Exec.event('UI_ERROR_MESSAGE', 'Item is locked'))"), 'acting')
        self.assertEqual(self.ev('T.acts'), 2)
        self.assertEqual(self.ev("(NS.Exec.event('BAG_UPDATE_DELAYED'))"), 'done')

    def test_a_retry_checks_again_first(self):
        self.press()
        self.run_lua('T.ok = false')
        self.assertEqual(self.ev("(NS.Exec.event('UI_ERROR_MESSAGE', 'x'))"), 'skip')
        self.assertEqual(self.ev('T.acts'), 1)

    def test_an_action_that_needs_a_press_waits_for_the_next_one(self):
        self.run_lua("NS.Exec.defs.take.press = true")
        self.press()
        self.assertEqual(self.ev("(NS.Exec.event('UI_ERROR_MESSAGE', 'x'))"), 'retry on press')
        self.run_lua('T.now = T.now + 10; NS.Exec.update()')    # no timeout while it waits for him
        self.assertEqual(self.ev('T.acts'), 1)
        self.assertEqual(self.press(), 'acting')
        self.assertEqual(self.ev('T.acts'), 2)

    def test_the_press_after_a_refusal_checks_again(self):
        self.run_lua("NS.Exec.defs.take.press = true")
        self.press()
        self.ev("(NS.Exec.event('UI_ERROR_MESSAGE', 'x'))")
        self.run_lua('T.ok = false')
        self.assertEqual(self.press(), 'skip|the bank is closed')
        self.assertEqual(self.ev('T.acts'), 1)
        self.assertIsNone(self.ev('NS.Exec.busy'))

    def test_an_error_in_the_action_gives_up(self):
        result = self.press(step="{item = 'X', boom = true}")
        self.assertTrue(result.startswith('gave up|error: '), result)
        self.assertIn('kaput', result)
        self.assertIn('kaput', self.ev('T.said[1]'))

    def test_leaving_the_place_cancels(self):
        self.press()
        self.assertEqual(self.ev("(NS.Exec.cancel('the mailbox closed'))"), 'cancelled')
        self.assertIsNone(self.ev('NS.Exec.busy'))


if __name__ == '__main__':
    unittest.main()
