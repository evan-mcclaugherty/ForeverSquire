"""Recorder: the last 15 minutes of events, actions and announcements, and a replay that says the same
(squire/spec/foundation.md, Recorder)."""
import unittest

from harness import SquireCase, py

COUNTER = '''
local _, FS = ...
local M = FS.module('Counter', {})
local n = 0
M:listen('BAG_UPDATE', function(bag) n = n + 1; M:announce('counted', n, bag) end)
'''


class RecorderTests(SquireCase):
    def test_events_actions_and_announcements_are_kept_with_their_times(self):
        s = self.make()
        s.module(COUNTER)
        s.login()
        s.fire('BAG_UPDATE', 3)
        s.run("NS.game.arm('To do', {id = 'x'})")
        kinds = [(e['k'], e['e']) for e in s.pyev('NS.recorder.dump().entries')]
        self.assertIn(('event', 'BAG_UPDATE'), kinds)
        self.assertIn(('said', 'Counter.counted'), kinds)
        self.assertIn(('action', 'arm'), kinds)

    def test_only_the_last_15_minutes_are_kept(self):
        s = self.make()
        s.module(COUNTER)
        s.login()
        s.fire('BAG_UPDATE', 1)
        s.run('fake.time = fake.time + 16 * 60')
        s.fire('BAG_UPDATE', 2)
        bags = [e['a'][1] if isinstance(e['a'], list) else e['a'].get(1)
                for e in s.pyev('NS.recorder.dump().entries') if e['e'] == 'BAG_UPDATE']
        self.assertEqual(bags, [2])

    def test_zero_minutes_keeps_nothing(self):
        s = self.make()
        s.login()
        s.run("NS.setSetting('Core', 'recordMinutes', 0)")
        s.run('NS.recorder.clear()')
        s.fire('BAG_UPDATE', 1)
        self.assertEqual(s.ev('NS.recorder.count()'), 0)

    def test_the_count_is_capped(self):
        s = self.make()
        s.login()
        s.run('NS.recorder.MAX = 50')
        s.module("local _, FS = ...; FS.module('Satchel', {}):listen('BAG_UPDATE', function() end)")
        for i in range(80):
            s.fire('BAG_UPDATE', i)
        self.assertEqual(s.ev('NS.recorder.count()'), 50)

    def test_a_replayed_session_says_the_same(self):
        s = self.make(start=None)                         # MODE-01: as the replay starts, on the switch
        s.module(COUNTER)
        s.login()
        for bag in (0, 2, 4):
            s.fire('BAG_UPDATE', bag)
            s.advance(1)
        recorded = s.said()
        dump = py(s.ev('NS.recorder.dump()'))

        r = self.make(start=None)                         # on the PC: the same modules, the recorded events, no game
        r.module(COUNTER)
        r.run(f"fake.time = {dump['entries'][0]['t']}")
        for e in dump['entries']:
            if e['k'] != 'event':
                continue
            args = e.get('a') or {}
            n = args.get('n', 0) if isinstance(args, dict) else len(args)
            vals = [args.get(i) if isinstance(args, dict) else args[i - 1] for i in range(1, n + 1)]
            gap = e['t'] - r.ev('fake.time')               # the time between, frame by frame: tasks run as they did
            if gap > 0:
                r.run(f'fake.advance({gap})')
            r.run(f"fake.time = {e['t']}")
            r.fire(e['e'], *vals)
        r.advance(1)
        self.assertEqual(r.said(), recorded)
        self.assertIn(('Counter.counted', [3, 4]), recorded)


if __name__ == '__main__':
    unittest.main()
