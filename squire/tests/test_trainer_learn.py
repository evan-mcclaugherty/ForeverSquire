"""11-29: he learned Rough Copper Bomb at the trainer and To do kept saying "Learn Rough Copper Bomb" until he opened his
Engineering window. A profession trainer's own list says what he just learned (Q-SPELL-06: a lesson bought leaves the
list), so it is marked at once. Also: with Bagnon the game's BankFrame stays hidden while the bank is open, and the bank
still works (the bank's own events decide, Q-BANK-04)."""
import unittest

from harness import SquireCase


class TrainerLearnTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=['RecipeData', 'ItemList'])
        self.s.login()
        self.s.advance(2)
        self.s.run("local c = NS.saved.db().modules.Professions.chars[NS.game.me()] "
                   "or {}; NS.saved.db().modules.Professions.chars[NS.game.me()] = c; c.books = c.books or {}; "
                   "c.books.Engineering = {[3923] = {name = 'Rough Copper Bomb', learned = false}, "
                   "[3922] = {name = 'Handful of Copper Bolts', learned = true}}")

    def learned(self):
        return self.s.pyev("NS.saved.db().modules.Professions.chars[NS.game.me()].books.Engineering[3923].learned")

    def test_a_lesson_bought_at_the_trainer_is_learned_at_once(self):
        self.s.run("fake.classTrainer = {{'Rough Copper Bomb', 'available', 1, 130}, {'Arclight Spanner', 'available', 1, 50}, "
                   "tradeskill = true}; fake.windows.trainer = true")
        self.s.fire('TRAINER_SHOW')
        self.assertFalse(self.learned())
        self.s.run("table.remove(fake.classTrainer, 1)")                 # Q-SPELL-06: the bought lesson leaves the list
        self.s.fire('TRAINER_UPDATE')
        self.assertTrue(self.learned())
        self.assertTrue(any('learned Rough Copper Bomb' in c for c in self.s.pyev('fake.chat') or []))

    FILTERS = ("fake.filters = {available = true, unavailable = true, used = true}; "
               "function GetTrainerServiceTypeFilter(k) return fake.filters[k] and 1 or 0 end; "
               "function SetTrainerServiceTypeFilter(k, v) fake.filters[k] = (v == 1) end")

    def test_a_lesson_his_filter_hides_is_not_learned(self):                      # TRAIN-15b (11-30)
        # "i had the trainer filtered to show only unavailable"
        self.s.run(self.FILTERS)
        self.s.run("fake.classTrainer = {{'Rough Copper Bomb', 'available', 1, 130}, {'Arclight Spanner', 'unavailable', 1, 50}, "
                   "tradeskill = true}; fake.windows.trainer = true")
        self.s.fire('TRAINER_SHOW')
        self.s.run("fake.filters.available = false; table.remove(fake.classTrainer, 1)")
        self.s.fire('TRAINER_UPDATE')
        self.assertFalse(self.learned())
        self.s.run("table.remove(fake.classTrainer, 1)")                 # then a lesson really bought: still seen
        self.s.fire('TRAINER_UPDATE')
        self.assertFalse(self.learned())

    def test_a_read_with_every_filter_on_puts_his_back(self):                       # TRAIN-15b (11-30)
        self.s.run(self.FILTERS)
        self.s.run("fake.filters.available = false")
        got = self.s.pyev("(function() local seen; local n = NS.game.craftTrainerWithAll(function() "
                          "seen = {fake.filters.available, fake.filters.unavailable}; return 2 end); "
                          "return {seen[1], seen[2], fake.filters.available, n} end)()")
        self.assertEqual(got, [True, True, False, 2])

    def test_a_class_trainer_marks_nothing(self):
        self.s.run("fake.classTrainer = {{'Rough Copper Bomb', 'available', 1, 130}}; fake.windows.trainer = true")
        self.s.fire('TRAINER_SHOW')
        self.s.run("table.remove(fake.classTrainer, 1)")
        self.s.fire('TRAINER_UPDATE')
        self.assertFalse(self.learned())


class BagnonBankTests(SquireCase):
    def test_the_bank_works_with_the_games_bank_window_hidden(self):
        s = self.make()
        s.run('BankFrame = {IsShown = function() return false end}')     # Bagnon hides it
        s.login()
        s.advance(2)
        self.assertIsNone(s.ev('NS.game.bankShown()'))                    # unknown: the events decide
        s.run('BankFrame = {IsShown = function() return true end}')
        self.assertTrue(s.ev('NS.game.bankShown()'))


if __name__ == '__main__':
    unittest.main()
