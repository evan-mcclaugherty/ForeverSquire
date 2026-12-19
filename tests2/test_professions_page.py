"""PROF-68 (11-20, the overhaul): the big window's Professions page: each leveled profession's route to 300, its
lessons, materials, patterns hunted and blockers."""
import unittest

from test_window import WindowCase, ME


class ProfessionsPageTests(WindowCase):
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua('PR = NS2.ProfessionsPage')

    def test_with_no_leveler_it_says_how_to_fill_it(self):
        self.assertIn('switch one on in Settings', self.ev('PR.text()'))
        self.run_lua("Win.show('professions')")
        self.assertEqual(self.ev('Win.current()'), 'professions')

    def test_a_leveled_profession_shows_its_route(self):
        self.run_lua(f"""
            local s = NS2.store
            s:set('settings', 'account', {{levelers = {{Engineering = '{ME}', Mining = '{ME}'}}}})
            s:set('skills', '{ME}', {{Engineering = {{rank = 1, max = 75}}, Mining = {{rank = 30, max = 75}}}})
            s:set('recipes', '{ME}', {{Engineering = {{_skill = 1,
                [3918] = {{name = 'Rough Blasting Powder', item = '4357', learned = true, diff = 'orange', qty = 1,
                    reagents = {{{{item = '2835', count = 1}}}}}}}}}})
            NS2.Routes.forget()
        """)
        t = self.ev("PR.text('Engineering')")
        self.assertIn('[Engineering · Corwin Idlewood 1 → 300]', t)
        self.assertIn('[The route]', t)
        self.assertIn('levels Mining by gathering', self.ev("PR.text('Mining')"))
        self.run_lua("Win.show('professions')")
        self.assertEqual(self.ev('Win.current()'), 'professions')
        self.assertTrue(self.ev('PR.widgets.rows[1].row:IsShown()'))


if __name__ == '__main__':
    unittest.main()
