"""Scheduler: tasks within a frame budget, never in a fight, and nothing on a clock unseen (squire/spec/foundation.md)."""
import unittest

from harness import SquireCase

# Every repeating timer ForeverSquire may run, by owner and label. A module that wants one adds it here, so nothing
# runs on a clock unseen. 11-28: "2. keep it": the tracking switcher.
ALLOWED_REPEATERS = {('Travel', 'moving'),     # his position twice a second, only while he moves (11-28)
                     ('Gathering', 'tracking')}  # FARM-45: Find Minerals and Find Herbs every 3 s, only while the HUD
                                                 # shows and he moves, never in a fight


class TaskTests(SquireCase):
    def test_nothing_runs_every_frame_at_rest(self):
        s = self.make()
        s.login()
        s.advance(30)
        self.assertEqual(s.ev('fake.onUpdateCount()'), 0)
        self.assertFalse(s.ev('NS.game.frameRunning()'))

    def test_nothing_runs_on_a_clock_that_is_not_on_the_list(self):
        s = self.make()
        s.login()
        s.advance(60)
        repeaters = s.pyev('NS.sched.repeaterList()') or []
        self.assertEqual({(r['owner'], r['label']) for r in repeaters} - ALLOWED_REPEATERS, set())
        self.assertEqual(s.ev('fake.liveTimers()'), 0)

    def test_a_task_runs_once_a_frame_until_it_is_done(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {calls = 0}
local M = FS.module('Worker', {})
FS.test.m = M
''')
        s.login()
        s.module('''
local _, FS = ...
FS.test.m:task(function() FS.test.calls = FS.test.calls + 1; return FS.test.calls < 3 end, {label = 'three'})
''', name='add task')
        self.assertTrue(s.ev('NS.game.frameRunning()'))
        s.frame(5)
        self.assertEqual(s.ev('NS.test.calls'), 3)
        self.assertFalse(s.ev('NS.game.frameRunning()'))         # off again once nothing waits

    def test_work_stays_within_the_frame_budget(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {ran = {}}
local M = FS.module('Heavy', {})
for _, name in ipairs({'one', 'two', 'three'}) do
    M:task(function() table.insert(FS.test.ran, name); FS.test.cost() end, {label = name})
end
''', name='heavy')
        s.run("NS.test.cost = function() fake.ms = fake.ms + 3 end")
        s.login()
        s.frame()
        self.assertEqual(s.pyev('NS.test.ran'), ['one', 'two'])  # 3 ms each against 4 ms: the third waits
        s.frame()
        self.assertEqual(s.pyev('NS.test.ran'), ['one', 'two', 'three'])

    # OTHER-11h (12-01: "when i press the todo button.... it takes so long before it changes to the next thing": the
    # house's gear pass, queued first, had the budget every frame and the bags' claims waited seconds behind it)
    def test_a_long_task_no_longer_starves_the_ones_behind_it(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {ran = {}}
local M = FS.module('Heavy', {})
M:task(function() table.insert(FS.test.ran, 'long'); FS.test.cost(); return true end, {label = 'long'})
M:task(function() table.insert(FS.test.ran, 'other'); FS.test.cost(); return true end, {label = 'other'})
''', name='turns')
        s.run("NS.test.cost = function() fake.ms = fake.ms + 5 end")
        s.login()
        s.run('NS.test.ran = {}')
        s.frame(4)
        self.assertEqual(s.pyev('NS.test.ran'), ['long', 'other', 'long', 'other'])     # they take turns

    def test_what_the_to_do_waits_on_runs_first(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {ran = {}}
local M = FS.module('Heavy', {})
M:task(function() table.insert(FS.test.ran, 'long'); FS.test.cost(); return true end, {label = 'long'})
M:task(function() table.insert(FS.test.ran, 'claims'); FS.test.cost(); return true end, {label = 'claims', first = true})
''', name='first')
        s.run("NS.test.cost = function() fake.ms = fake.ms + 5 end")
        s.login()
        s.run('NS.test.ran = {}')
        s.frame(2)
        self.assertEqual(s.pyev('NS.test.ran'), ['claims', 'claims'])

    def test_no_task_runs_in_a_fight_unless_it_may(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {ran = {}}
FS.test.m = FS.module('Careful', {})
''')
        s.login()
        s.run('fake.enterCombat()')
        s.module('''
local _, FS = ...
FS.test.m:task(function() table.insert(FS.test.ran, 'calm') end, {label = 'calm'})
FS.test.m:task(function() table.insert(FS.test.ran, 'fight') end, {label = 'fight', combat = true})
''', name='tasks')
        s.frame(3)
        self.assertEqual(s.pyev('NS.test.ran'), ['fight'])
        self.assertFalse(s.ev('NS.game.frameRunning()'))         # only calm work waits: no frame handler meanwhile
        s.run('fake.leaveCombat()')
        s.frame(2)
        self.assertEqual(s.pyev('NS.test.ran'), ['fight', 'calm'])

    def test_a_stopped_modules_work_goes_with_it(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {ran = 0}
local M = FS.module('Doomed', {})
M:task(function() FS.test.ran = FS.test.ran + 1; return true end, {label = 'forever'})
M:listen('BAG_UPDATE', function() error('broken') end)
''')
        s.login()
        s.frame(2)
        s.fire('BAG_UPDATE', 0)
        before = s.ev('NS.test.ran')
        s.frame(3)
        self.assertEqual(s.ev('NS.test.ran'), before)
        self.assertFalse(s.ev('NS.game.frameRunning()'))


class TimerTests(SquireCase):
    def test_after_runs_once_later(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {n = 0}
FS.module('Later', {}):after(2, function() FS.test.n = FS.test.n + 1 end, 'once')
''')
        s.login()
        s.advance(1)
        self.assertEqual(s.ev('NS.test.n'), 0)
        s.advance(2)
        self.assertEqual(s.ev('NS.test.n'), 1)
        s.advance(5)
        self.assertEqual(s.ev('NS.test.n'), 1)

    def test_a_repeating_timer_is_listed_and_ends_with_its_module(self):
        s = self.make()
        s.module('''
local _, FS = ...
FS.test = {n = 0}
FS.module('Ticky', {}):every(3, function() FS.test.n = FS.test.n + 1 end, 'tick')
''')
        s.login()
        self.assertEqual(s.pyev('NS.sched.repeaterList()'), [{'owner': 'Ticky', 'label': 'tick', 'seconds': 3}])
        s.advance(7)
        self.assertEqual(s.ev('NS.test.n'), 2)
        s.run("NS.setEnabled('Ticky', false)")
        s.advance(7)
        self.assertEqual(s.ev('NS.test.n'), 2)
        self.assertEqual(s.pyev('NS.sched.repeaterList()') or [], [])
        self.assertEqual(s.ev('fake.liveTimers()'), 0)


if __name__ == '__main__':
    unittest.main()
