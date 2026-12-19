"""Step 13 (squire/spec/party.md): the Calendar: Forever's holidays read in the realm's time (SKILL-08a, Q-OTHER-11,
Q-EVT-15), only to show what is on; the Darkmoon Faire makes no job (retired 11-15)."""
import unittest

from harness import SquireCase

# fake.epoch 1795900000 is 2026-11-28 21:06:40 UTC; the realm's clock reads 16:06 (5 hours behind, rounded).
REALM = "fake.realmClock = {year = 2026, month = 11, monthDay = 28, hour = 16, minute = 6}"
HOLIDAYS = """
fake.calendar = {[0] = {numDays = 30, days = {
  [23] = {{calendarType = 'HOLIDAY', title = 'Darkmoon Faire: Elwynn Forest',
           startTime = {year = 2026, month = 11, monthDay = 23, hour = 0, minute = 1},
           endTime = {year = 2026, month = 11, monthDay = 29, hour = 23, minute = 59}}},
  [24] = {{calendarType = 'HOLIDAY', title = 'Darkmoon Faire: Elwynn Forest',
           startTime = {year = 2026, month = 11, monthDay = 23, hour = 0, minute = 1},
           endTime = {year = 2026, month = 11, monthDay = 29, hour = 23, minute = 59}},
          {calendarType = 'PLAYER', title = 'A raid night'}},
  [29] = {{calendarType = 'HOLIDAY', title = 'Stranglethorn Fishing Extravaganza',
           startTime = {year = 2026, month = 11, monthDay = 29, hour = 14, minute = 0},
           endTime = {year = 2026, month = 11, monthDay = 29, hour = 16, minute = 0}}},
}}}
"""


class CalendarTests(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.run(REALM)
        self.s.run(HOLIDAYS)
        self.s.login()
        self.s.advance(5)

    def test_the_holidays_are_read_in_the_realms_time_once_each(self):
        self.assertEqual(self.s.ev('fake.calendarAsked'), 1)
        self.assertEqual(self.s.ev("NS.ask('Calendar', 'realmOffset')"), -5 * 3600)
        titles = [e['title'] for e in self.s.pyev("NS.ask('Calendar', 'holidays')")]
        self.assertEqual(titles, ['Darkmoon Faire: Elwynn Forest', 'Stranglethorn Fishing Extravaganza'])
        fishing = self.s.pyev("NS.ask('Calendar', 'holiday', 'Fishing Extravaganza')")
        self.assertFalse(fishing['on'])
        # 2 pm realm time is 7 pm UTC (Q-OTHER-11: the tournament shifted by the realm's own hours)
        self.assertEqual(fishing['start'], 1795900000 - (21 * 3600 + 6 * 60 + 40) + 86400 + 19 * 3600)
        self.assertEqual([e['title'] for e in self.s.pyev("NS.ask('Calendar', 'on')")], ['Darkmoon Faire: Elwynn Forest'])

    def test_find_shows_what_is_on_and_nothing_is_a_job(self):
        found = self.s.pyev("NS.ask('Calendar', 'find', 'holiday')")
        self.assertEqual(found[0]['words'], 'Darkmoon Faire: Elwynn Forest · on now, until Sun 29 at 23:59')
        self.assertEqual(found[1]['words'], 'Stranglethorn Fishing Extravaganza · from Sun 29 at 14:00')
        self.assertIsNone(found[0].get('place'))
        self.assertEqual([r for r in self.s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Calendar'], [])

    def test_never_while_the_calendar_window_is_up_and_nothing_left_running(self):
        s = self.make()
        s.run(REALM)
        s.run(HOLIDAYS)
        s.run('fake.windows.calendar = true')
        s.login()
        s.advance(6)
        self.assertEqual(s.pyev("NS.ask('Calendar', 'holidays')"), [])          # Q-EVT-15
        self.assertEqual(s.ev('fake.liveTimers()'), 0)
        s.run('fake.windows.calendar = false')
        s.fire('CALENDAR_UPDATE_EVENT_LIST')
        s.advance(3)
        self.assertEqual(len(s.pyev("NS.ask('Calendar', 'holidays')")), 2)


if __name__ == '__main__':
    unittest.main()
