"""12-04, Q-CRAFT-11a: Idlewood learned Heavy Linen Bandage at the trainer, so his First Aid book marked it learned with no
reagents (an unlearned recipe's book entry keeps none). Every craft check then read it as made from nothing, and the Quick
button opened First Aid again and again with no Linen Cloth in his bags ("its constantly having me open first aid to make
bandages but i have no material to make it with"). A recipe marked learned away from its window takes its reagents from
Forever's recipe list at once, books saved before are mended at login, and the next open of the window reads it again."""
import unittest

from harness import SquireCase

BOOK = ("local c = NS.saved.db().modules.Professions.chars[NS.game.me()] or {}; "
        "NS.saved.db().modules.Professions.chars[NS.game.me()] = c; c.books = c.books or {}; "
        "c.books['First Aid'] = {_skill = 46, _max = 75, "
        "[3275] = {name = 'Linen Bandage', item = '1251', learned = true, diff = 'green', reagents = {{item = '2589', count = 1}}}, "
        "[3276] = {name = 'Heavy Linen Bandage', item = '2581', learned = %s, diff = 'orange'}}")
ENTRY = "NS.saved.db().modules.Professions.chars[NS.game.me()].books['First Aid'][3276]"
REQ = ("{key = 'pace:make:First Aid:Heavy Linen Bandage', spell = 3276, prof = 'First Aid', count = 2, item = '2581', "
       "skillOnly = true, colour = 'orange', name = 'Heavy Linen Bandage'}")


class LearnedReagentsTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=['RecipeData', 'ItemList'])
        self.s.login()
        self.s.advance(2)

    def reagents(self):
        return self.s.pyev(f"(function() local r = {ENTRY}; local out = {{}} "
                           f"for _, g in ipairs(r.reagents or {{}}) do out[#out + 1] = g.item .. 'x' .. g.count end "
                           f"return {{learned = r.learned, guessed = r.guessed, reagents = out, none = r.reagents == nil}} end)()")

    def test_a_lesson_bought_at_the_trainer_brings_its_reagents(self):
        self.s.run(BOOK % 'false')
        self.s.run("fake.classTrainer = {{'Heavy Linen Bandage', 'available', 1, 100}, tradeskill = true}; "
                   "fake.windows.trainer = true")
        self.s.fire('TRAINER_SHOW')
        self.s.run("table.remove(fake.classTrainer, 1)")
        self.s.fire('TRAINER_UPDATE')
        got = self.reagents()
        self.assertTrue(got['learned'])
        self.assertEqual(got['reagents'], ['2589x2'])
        self.assertTrue(got['guessed'])

    def test_the_learn_message_brings_its_reagents(self):
        self.s.run(BOOK % 'false')
        self.s.fire('NEW_RECIPE_LEARNED', 3276)
        self.assertEqual(self.reagents()['reagents'], ['2589x2'])

    def test_a_book_saved_without_them_is_mended_at_login(self):
        s = self.make(plugs=['RecipeData', 'ItemList'])
        s.login()
        s.run(BOOK % 'true')
        self.assertTrue(s.pyev(f"{ENTRY}.reagents == nil"))
        s.advance(6)                                               # P.LOGIN_RELEARN: 5 s after entering the world
        self.assertEqual(s.pyev(f"(function() local r = {ENTRY}; return r.reagents and r.reagents[1].item .. 'x' .. r.reagents[1].count end)()"),
                         '2589x2')

    def test_no_linen_in_the_bags_waits_instead_of_opening_first_aid(self):
        self.s.run(BOOK % 'true')
        self.s.run("local P; for m in NS.each() do if m.name == 'Professions' then P = m end end; P.mendBooks()")
        row = self.s.pyev(f"(function() local r = NS.ask('Professions', 'row', {REQ}); return {{state = r.state, wait = r.wait, act = r.act ~= nil}} end)()")
        self.assertEqual(row['state'], 'wait')
        self.assertEqual(row['wait'], 'Its reagents are not in your bags')
        self.assertFalse(row['act'])

    def test_the_next_open_reads_the_window_own_reagents(self):
        self.s.run(BOOK % 'true')
        self.s.run("local P; for m in NS.each() do if m.name == 'Professions' then P = m end end; P.mendBooks()")
        self.assertTrue(self.reagents()['guessed'])
        self.s.run("fake.craft.ids = {3275, 3276}; "
                   "fake.craft.recipes[3275] = {name = 'Linen Bandage', item = 1251, diff = 2, reagents = {{2589, 1}}}; "
                   "fake.craft.recipes[3276] = {name = 'Heavy Linen Bandage', item = 2581, diff = 0, reagents = {{2589, 2}}}; "
                   "fake.openCraft({name = 'First Aid', id = 129, skill = 46, max = 75})")
        self.s.advance(3)
        got = self.reagents()
        self.assertEqual(got['reagents'], ['2589x2'])
        self.assertIsNone(got.get('guessed'))


if __name__ == '__main__':
    unittest.main()
