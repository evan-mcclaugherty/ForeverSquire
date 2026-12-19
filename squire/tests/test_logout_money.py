"""11-29: Sparkwright logged out to switch characters with about 3g and was saved with none, so the 150 push asked the
others for gold he had. A logout never reads the gold; every change of it does."""
import unittest

from harness import SquireCase


class LogoutMoneyTests(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.run('fake.me.money = 31605')
        self.s.login()
        self.s.advance(2)

    def money(self):
        return self.s.ev("NS.saved.db().modules.Characters.chars[NS.game.me()].money")

    def test_a_logout_keeps_the_gold_last_read(self):
        self.assertEqual(self.money(), 31605)
        self.s.run('fake.me.money = 0')                 # what the game answered as he logged out
        self.s.fire('PLAYER_LOGOUT')
        self.assertEqual(self.money(), 31605)

    def test_gold_really_spent_is_read(self):
        self.s.run('fake.me.money = 0')
        self.s.fire('PLAYER_MONEY')
        self.assertEqual(self.money(), 0)

    def test_a_login_reads_it(self):
        self.s.run('fake.me.money = 777')
        self.s.fire('PLAYER_ENTERING_WORLD', True, False)
        self.assertEqual(self.money(), 777)


if __name__ == '__main__':
    unittest.main()
