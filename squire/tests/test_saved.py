"""Saved data: each module's own section, versions, logs, size limits; never wiped (squire/spec/foundation.md)."""
import unittest

from harness import SquireCase

ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'

KEEPER = '''
local _, FS = ...
FS.test = FS.test or {}
FS.test.k = FS.module('Keeper', {saved = {version = 1, limit = 500}, logs = {trips = 10}})
'''


class SavedTests(SquireCase):
    def test_a_module_gets_its_own_section_and_a_section_for_each_character(self):
        s = self.make()
        s.module(KEEPER)
        s.login()
        s.run("NS.test.k:saved().x = 1; NS.test.k:charSaved().y = 2")
        db = s.pyev('ForeverSquireDB')
        self.assertEqual(db['schema'], 1)
        section = db['modules']['Keeper']
        self.assertEqual(section['v'], 1)
        self.assertEqual(section['account']['x'], 1)
        self.assertEqual(section['chars'][ME]['y'], 2)

    def test_saved_data_comes_back_after_a_reload(self):
        s = self.make()
        s.module(KEEPER)
        s.login()
        s.run("NS.test.k:saved().x = 'kept'")
        saved = s.logout()
        s2 = self.make(saved=saved)
        s2.module(KEEPER)
        s2.login()
        self.assertEqual(s2.ev("NS.test.k:saved().x"), 'kept')

    def test_a_new_version_migrates_the_old_data(self):
        old = '{["schema"]=1,["modules"]={["Keeper"]={["v"]=1,["account"]={["gold"]=5},["chars"]={},["logs"]={}}}}'
        s = self.make(saved=old)
        s.module('''
local _, FS = ...
FS.test = {}
FS.test.k = FS.module('Keeper', {saved = {version = 2, limit = 500,
    migrate = function(section, from) section.account.copper = section.account.gold * 10000; section.account.gold = nil end}})
''')
        s.login()
        self.assertEqual(s.ev("NS.test.k:saved().copper"), 50000)
        self.assertEqual(s.pyev('ForeverSquireDB')['modules']['Keeper']['v'], 2)

    def test_a_failed_migration_keeps_the_old_data_and_stops_the_module(self):
        old = '{["schema"]=1,["modules"]={["Keeper"]={["v"]=1,["account"]={["gold"]=5},["chars"]={},["logs"]={}}}}'
        s = self.make(saved=old)
        s.module('''
local _, FS = ...
FS.test = {}
FS.test.k = FS.module('Keeper', {saved = {version = 2, migrate = function() error('bad migration') end}})
''')
        s.login()
        self.assertEqual(s.ev("NS.state('Keeper')"), 'stopped')
        section = s.pyev('ForeverSquireDB')['modules']['Keeper']
        self.assertEqual(section['v'], 1)
        self.assertEqual(section['account']['gold'], 5)

    def test_data_saved_by_a_newer_build_is_kept_and_the_module_stops(self):
        old = '{["schema"]=1,["modules"]={["Keeper"]={["v"]=3,["account"]={["x"]=1},["chars"]={},["logs"]={}}}}'
        s = self.make(saved=old)
        s.module(KEEPER)
        s.login()
        self.assertEqual(s.ev("NS.state('Keeper')"), 'stopped')
        self.assertEqual(s.pyev('ForeverSquireDB')['modules']['Keeper']['account']['x'], 1)

    def test_what_no_module_knows_is_kept(self):
        old = '{["schema"]=1,["extra"]="mine",["modules"]={["Gone"]={["v"]=1,["account"]={["x"]=1}}}}'
        s = self.make(saved=old)
        s.login()
        db = s.pyev('ForeverSquireDB')
        self.assertEqual(db['extra'], 'mine')
        self.assertEqual(db['modules']['Gone']['account']['x'], 1)

    def test_a_log_keeps_its_newest_entries(self):
        s = self.make()
        s.module(KEEPER)
        s.login()
        s.run("for i = 1, 13 do NS.test.k:log('trips', i) end")
        trips = s.pyev("ForeverSquireDB.modules.Keeper.logs.trips")
        self.assertEqual(trips, list(range(4, 14)))

    def test_a_log_without_a_cap_is_a_bug_that_stops_the_module(self):
        s = self.make()
        s.module(KEEPER + '''
FS.test.k:listen('BAG_UPDATE', function() FS.test.k:log('nocap', 1) end)
''')
        s.login()
        s.fire('BAG_UPDATE', 0)
        self.assertEqual(s.ev("NS.state('Keeper')"), 'stopped')

    def test_a_section_over_its_limit_is_kept_and_reported(self):
        s = self.make()
        s.module(KEEPER)
        s.login()
        s.run("NS.test.k:saved().big = string.rep('x', 2000)")
        over = s.pyev('NS.saved.overLimit()')
        self.assertEqual([o['name'] for o in over], ['Keeper'])
        s.logout()
        self.assertEqual(s.pyev('ForeverSquireDB.modules.Core.account.overLimit')[0]['name'], 'Keeper')
        self.assertEqual(len(s.ev("NS.test.k:saved().big")), 2000)


if __name__ == '__main__':
    unittest.main()
