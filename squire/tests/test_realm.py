"""OTHER-15 (11-28, his first session): the game gave no realm all session and ForeverSquire filed him as
"Corwin Ashgrove-Forever" beside the carried "Corwin Ashgrove-CAMWOW US2 Realm 3 PvE", so To do had him mail his own
materials to himself. The realm his saved characters give his name stands in, and the fallback's records fold in."""
import unittest

from harness import SquireCase

REAL = 'Corwin Ashgrove-CAMWOW US2 Realm 3 PvE'
BAD = 'Corwin Ashgrove-Forever'
OTHER = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'

SAVED = """{schema = 1, modules = {
    Characters = {v = 1, account = {}, chars = {
        ['%(real)s'] = {level = 25, money = 100, carriedOnly = true},
        ['%(bad)s'] = {level = 26, money = 900, fromSession = true},
        ['%(other)s'] = {level = 25}}},
    Crafting = {v = 1, account = {cm = {char = '%(bad)s', at = 5, mark = 150}}, chars = {}},
    ['Desktop link'] = {v = 1, account = {asked = {['%(bad)s#1'] = 'journey'}}, chars = {}},
}}""" % {'real': REAL, 'bad': BAD, 'other': OTHER}


class RealmTests(SquireCase):
    def setUp(self):
        self.s = self.make(saved=SAVED)
        self.s.run("fake.first = 'Corwin'; fake.last = 'Ashgrove'; fake.realm = ''")
        self.s.login()

    def test_his_saved_realm_stands_in_when_the_game_gives_none(self):
        self.assertEqual(self.s.ev('NS.game.me()'), REAL)

    def test_the_fallback_records_fold_into_the_real_character(self):
        chars = self.s.pyev('ForeverSquireDB.modules.Characters.chars')
        self.assertNotIn(BAD, chars)
        self.assertEqual((chars[REAL].get('fromSession'), chars[REAL].get('carriedOnly')), (True, True))
        self.assertIn(OTHER, chars)
        self.assertEqual(self.s.ev('ForeverSquireDB.modules.Crafting.account.cm.char'), REAL)
        asked = self.s.pyev("ForeverSquireDB.modules['Desktop link'].account.asked") or {}
        self.assertIn(REAL + '#1', asked)
        self.assertGreater(self.s.ev('ForeverSquireDB.realmsFixed'), 0)


class NoRealmAtAllTests(SquireCase):
    def test_a_new_character_with_nothing_saved_gets_the_fallback(self):
        s = self.make()
        s.run("fake.first = 'Corwin'; fake.last = 'Newbie'; fake.realm = ''")
        s.login()
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin Newbie-Forever')



class NoRealmSpeedTests(SquireCase):
    """OTHER-11am (12-14, his vendor visit: each ask of who he is took ~0.2 ms on Grimsby, filed under the fallback realm:
    his client gives no realm name, and every ask walked every module's saved characters again)."""
    COUNT = ("SCANS = 0; local f = NS.game.savedRealm; "
             "NS.game.savedRealm = function(...) SCANS = SCANS + 1; return f(...) end")

    def make_newbie(self):
        s = self.make()
        s.run("fake.first = 'Corwin'; fake.last = 'Newbie'; fake.realm = ''")
        s.login()
        s.run(self.COUNT)
        return s

    def test_who_he_is_is_worked_out_once_while_the_game_gives_no_realm(self):
        s = self.make_newbie()
        s.run("for i = 1, 200 do assert(NS.game.me() == 'Corwin Newbie-Forever') end")
        self.assertEqual(s.ev('SCANS'), 0)

    def test_the_saved_files_realm_for_a_name_is_looked_for_once_a_session(self):
        s = self.make(saved=SAVED)
        s.run("fake.first = 'Corwin'; fake.last = 'Ashgrove'; fake.realm = ''")
        s.login()
        realm = REAL.split('-', 1)[1]
        self.assertEqual(s.ev("NS.game.savedRealm('Corwin Ashgrove')"), realm)
        s.run("ForeverSquireDB.modules.Characters.chars = {}")             # the answer is not walked for again
        self.assertEqual(s.ev("NS.game.savedRealm('Corwin Ashgrove')"), realm)
        self.assertEqual(s.ev("NS.game.savedRealm('Corwin Nobody')"), None)

    def test_a_realm_the_game_gives_later_is_taken_at_once(self):
        s = self.make_newbie()
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin Newbie-Forever')
        s.run("fake.realm = 'Elsewhere'")
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin Newbie-Elsewhere')
        s.run("fake.realm = ''")                                              # once given, it stands (OTHER-15)
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin Newbie-Elsewhere')

    def test_another_name_is_another_key(self):
        s = self.make_newbie()
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin Newbie-Forever')
        s.run("fake.last = 'Other'")
        self.assertEqual(s.ev('NS.game.me()'), 'Corwin Other-Forever')


if __name__ == '__main__':
    unittest.main()
