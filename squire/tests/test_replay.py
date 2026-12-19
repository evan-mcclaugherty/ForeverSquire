"""Session replay on the PC (python squire/replay.py <report>, squire/spec/foundation.md, Recorder) and the quest notes the
app carries to the shared discoveries (QUEST-23, forever/squire_link.py). A session recorded in the test game is turned
into a report the way the app keeps one (JSON from the saved file), run again, and must say the same; a changed module
shows where. This is also how a replayed bug becomes its test: record, keep the report, assert what it should say."""
import json
import sqlite3
import sys
import tempfile
import unittest
from pathlib import Path

from harness import ROOT, SquireCase, foundation_files, py

sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / 'squire'))
import replay  # noqa: E402
from forever import squire_link, store  # noqa: E402

COUNTER = '''
local _, FS = ...
local M = FS.module('Counter', {})
local n = 0
M:listen('BAG_UPDATE', function(bag) n = n + 1; M:announce('counted', n, bag) end)
M:listen('Companion.stop', function() M:announce('stopped', n) end)
'''
CHANGED = COUNTER.replace('n = n + 1', 'n = n + 2')


def as_app_keeps_it(report):
    """The report as squire_link writes it: the saved file read by the app, then JSON (keys of digits are strings)."""
    return json.loads(json.dumps(py(report)))


class ReplayTests(SquireCase):
    def record(self):
        s = self.make(start=None)                                      # MODE-01: as the replay starts, on the switch
        s.module(COUNTER)
        s.login()
        for bag in (0, 2, 4):
            s.fire('BAG_UPDATE', bag)
            s.advance(1)
        s.run("NS.bus.publish('Companion.stop')")                     # his click on the UI: injected on replay
        s.advance(1)
        return as_app_keeps_it(s.ev('NS.debug.report()'))

    def run_replay(self, report, module):
        orig = replay.Squire

        def with_module(*a, **kw):
            sq = orig(*a, **kw)
            sq.module(module, 'Counter')
            return sq
        replay.Squire = with_module
        try:
            return replay.replay(report, files=foundation_files())        # what the recording ran with
        finally:
            replay.Squire = orig

    def test_a_replayed_report_says_the_same(self):
        report = self.record()
        self.assertTrue(report['session']['entries'])
        r = self.run_replay(report, COUNTER)
        self.assertEqual(r['differences'], [])
        self.assertIn(('Counter.counted', [3, 4]), r['replayed'])
        self.assertIn(('Counter.stopped', [3]), r['replayed'])          # the click came back
        self.assertGreaterEqual(r['injected'], 1)
        self.assertEqual(r['errors'], [])

    def test_a_changed_module_shows_where_it_differs(self):
        report = self.record()
        r = self.run_replay(report, CHANGED)
        self.assertTrue(r['differences'])
        self.assertEqual(r['differences'][0][0], 'changed')
        self.assertEqual(r['differences'][0][1], ('Counter.counted', [1, 0]))

    def test_the_starting_saved_file_is_the_copy_just_before_the_window(self):
        d = Path(tempfile.mkdtemp())
        for at in (100, 200, 300):
            (d / f'12345678#1-{at}.lua').write_text('ForeverSquireDB = {}', encoding='utf-8')
        report = d / '12345678#1-400.json'
        self.assertEqual(replay.saved_before(report, 250, d).name, '12345678#1-200.lua')
        self.assertIsNone(replay.saved_before(report, 50, d))
        self.assertEqual(replay.window_start({'wall': 1000, 'now': 60, 'entries': [{'t': 10}]}), 950)

    def test_the_character_is_who_the_report_was_made_on(self):
        self.assertIn('fake.first = "Corwin"', replay.identity_lua('Corwin Ashgrove-Forever'))
        self.assertIn('fake.realm = "Forever"', replay.identity_lua('Corwin Ashgrove-Forever'))
        self.assertEqual(replay.args_of({'a': {'n': 2, '1': 3, '2': True}}), [3, True])
        self.assertEqual(replay.args_of({'a': [5]}), [5])

    def test_a_preview_shows_the_to_do_a_saved_file_gives(self):
        s = self.make()
        s.module("local _, FS = ...; FS.module('Errand maker', {}):listen('Core.ready', function() end)")
        s.login()
        saved = 'ForeverSquireDB = ' + s.logout()
        me = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
        self.assertIn(me, replay.characters_in(saved))
        rows, waiting, mode = replay.preview(saved, me, files=foundation_files())
        self.assertEqual(mode, 'No Mode')
        self.assertIsInstance(rows, list)
        self.assertIsInstance(waiting, dict)


class QuestNoteTests(unittest.TestCase):
    DB = {'modules': {'Quests': {'logs': {'notes': [
        {'kind': 'notHere', 'at': 1795900000, 'char': 'Corwin Sparkwright-R', 'level': 12, 'map': 1429, 'x': 40.1,
         'y': 61.2, 'npc': 6774, 'quest': 106, 'title': 'Young Lovers'},
        {'kind': 'notOffered', 'at': 1795900100, 'quest': 107, 'npc': 241, 'by': 'click'},
        {'junk': True}]}}}}

    def test_the_notes_go_up_as_quest_note_facts(self):
        recs = squire_link.quest_note_records(self.DB)
        self.assertEqual(len(recs), 2)
        r = recs[0]
        self.assertEqual((r['kind'], r['ident']), ('fact', 'questNote:1795900000:notHere:106'))
        self.assertEqual(r['data']['kind'], 'questNote')
        self.assertEqual(r['data']['v']['title'], 'Young Lovers')
        self.assertEqual(r['data']['v']['addon'], 'ForeverSquire')

    def test_they_are_kept_once_for_the_next_upload(self):
        path = Path(tempfile.mkdtemp()) / 'app.sqlite3'
        db = store.connect(path)
        self.addCleanup(db.close)
        self.assertEqual(squire_link.keep_quest_notes(db, self.DB), 2)
        self.assertEqual(squire_link.keep_quest_notes(db, self.DB), 0)          # the same notes: nothing new
        rows = store.unsent_mine(db)
        self.assertEqual(sorted(r[1] for r in rows), ['questNote:1795900000:notHere:106', 'questNote:1795900100:notOffered:107'])
        other = sqlite3.connect(path)                                          # committed: another reader sees them
        self.addCleanup(other.close)
        self.assertEqual(other.execute('SELECT COUNT(*) FROM shared_mine').fetchone()[0], 2)


if __name__ == '__main__':
    unittest.main()
