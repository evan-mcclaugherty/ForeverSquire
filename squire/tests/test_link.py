"""Desktop link: the Sync across reloads, the app's answers and acks, and the one-time import
(squire/spec/foundation.md, Desktop link; Q-SV-01, Q-APP-02)."""
import unittest

from harness import SquireCase

WATCH = '''
local _, FS = ...
FS.test = {sync = {}, answered = {}}
local W = FS.module('Watcher', {})
W:listen('Desktop link.sync', function(s) table.insert(FS.test.sync, s.step) end)
W:listen('Desktop link.answered', function(kind, id) table.insert(FS.test.answered, kind .. ' ' .. id) end)
'''

ID = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE#1'


class SyncTests(SquireCase):
    def ask_once(self):
        s = self.make()
        s.module(WATCH)
        s.login()
        self.assertEqual(s.ev("NS.link.request('journey', 'plan your journey together', 'Party')"), ID)
        return s

    def test_a_question_asks_for_the_first_reload(self):
        s = self.ask_once()
        sync = s.pyev("NS.ask('Desktop link', 'sync')")
        self.assertEqual(sync['step'], 'reload1')
        self.assertEqual(sync['words'], 'Sync 1 of 2: reload so the app can plan your journey together')
        self.assertEqual(s.pyev('NS.test.sync'), ['reload1'])

    def test_after_the_first_reload_it_waits_for_the_app_then_asks_for_the_second(self):
        saved = self.ask_once().logout()
        s = self.make(saved=saved)
        s.module(WATCH)
        s.login()
        sync = s.pyev("NS.ask('Desktop link', 'sync')")
        self.assertEqual(sync['step'], 'waiting')
        self.assertEqual(sync['words'], 'The app is working on it: Sync 2 of 2 in about 45 s')
        s.advance(46)
        self.assertEqual(s.pyev("NS.ask('Desktop link', 'sync')")['step'], 'reload2')

    def test_the_wait_is_the_apps_own_measured_time(self):
        saved = self.ask_once().logout()
        s = self.make(saved=saved)
        s.module(WATCH)
        s.run('NS.fromApp = {took = {journey = 10}}')
        s.login()
        self.assertEqual(s.pyev("NS.ask('Desktop link', 'sync')")['seconds'], 10)
        s.advance(11)
        self.assertEqual(s.pyev("NS.ask('Desktop link', 'sync')")['step'], 'reload2')

    def test_the_answer_comes_in_and_the_question_closes(self):
        saved = self.ask_once().logout()
        s = self.make(saved=saved)
        s.module(WATCH)
        s.run(f"NS.fromApp = {{answered = {{['{ID}'] = true}}, answers = {{['{ID}'] = {{steps = 12}}}}}}")
        s.login()
        self.assertEqual(s.pyev('NS.test.answered'), [f'journey {ID}'])
        self.assertEqual(s.pyev("NS.ask('Desktop link', 'answer', '" + ID + "')"), {'steps': 12})
        self.assertEqual(s.pyev("NS.ask('Desktop link', 'sync')")['step'], 'idle')

    def test_no_answer_after_both_reloads_asks_whether_the_app_runs(self):
        saved = self.ask_once().logout()
        s = self.make(saved=saved)
        s.module(WATCH)
        s.login()
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.module(WATCH)
        s2.login()
        sync = s2.pyev("NS.ask('Desktop link', 'sync')")
        self.assertEqual(sync['step'], 'noApp')
        self.assertIn('Is it running', sync['words'])

    def test_a_debug_report_goes_once_the_app_has_it(self):
        s = self.make()
        s.login()
        s.run("SlashCmdList.FOREVERSQUIRE_FS('debug')")
        at = s.ev('ForeverSquireDB.modules.Debug.account.report.at')
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.run(f'NS.fromApp = {{acked = {{debug = {at}}}}}')
        s2.login()
        self.assertIsNone(s2.ev('ForeverSquireDB.modules.Debug.account.report'))

    def test_a_report_the_app_has_not_acked_stays(self):
        s = self.make()
        s.login()
        s.run("SlashCmdList.FOREVERSQUIRE_FS('debug')")
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.run('NS.fromApp = {acked = {debug = 1}}')
        s2.login()
        self.assertIsNotNone(s2.ev('ForeverSquireDB.modules.Debug.account.report'))


TAKER = '''
local _, FS = ...
FS.test = {}
local P = FS.module('Tinker', {init = function(m) FS.test.got = m:imported() end})
'''


class ImportTests(SquireCase):
    def test_arthasforever2s_data_is_taken_once_by_its_new_owner(self):
        s = self.make()
        s.module(TAKER)
        s.run("NS.imported = {stamp = 7, from = 'ArthasForever2', buckets = {Tinker = {flipStock = {gold = 846}}, Someday = {booksDone = {1, 2}}}}")
        s.login()
        self.assertEqual(s.pyev('NS.test.got'), {'flipStock': {'gold': 846}})
        db = s.pyev('ForeverSquireDB')
        self.assertEqual(db['importStamp'], 7)
        self.assertNotIn('Tinker', db['imported'])                     # taken
        self.assertIn('Someday', db['imported'])                     # waits for a module not built yet
        self.assertIn('Tinker', db['importTaken'])
        self.assertEqual([w['name'] for w in s.pyev('NS.saved.importWaiting()')], ['Someday'])

    def test_a_second_import_is_not_taken_over_the_first(self):
        s = self.make()
        s.module(TAKER)
        s.run("NS.imported = {stamp = 7, buckets = {Someday = {booksDone = {1}}}}")
        s.login()
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.module(TAKER)
        s2.run("NS.imported = {stamp = 8, buckets = {Someday = {booksDone = {1, 2, 3}}}}")
        s2.login()
        db = s2.pyev('ForeverSquireDB')
        self.assertEqual(db['importStamp'], 7)
        self.assertEqual(db['imported']['Someday']['booksDone'], [1])


if __name__ == '__main__':
    unittest.main()
