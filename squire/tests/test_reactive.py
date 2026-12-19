"""Reactive abilities light up on the action bars while the game lets him use them (UI-68), and only a ranged ability's
button turns red out of range of his target; Bartender's whole-button look goes to the key's look once a profile
(UI-68a, "just ranged")."""
import unittest

from harness import SquireCase

BOOK = "{{'Defensive Stance', '', 71}, {'Revenge', 'Rank 1', 6572}, {'Overpower', 'Rank 1', 7384}, {'Sunder Armor', '', 7386}}"
REVENGE = [6572, 6574, 7379, 11600, 11601]


class Base(SquireCase):
    bars = ('Corwin Thumpwell', 'hotkey')        # Bartender loaded, his profile's look
    before = ''

    def setUp(self):
        self.s = self.make()
        bars = f"fake.barsOn('{self.bars[0]}', '{self.bars[1]}'); " if self.bars else ''
        self.s.run(f"fake.me.class = {{'Warrior', 'WARRIOR', 1}}; fake.book = {BOOK}; {bars}{self.before}")
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def glows(self):
        return sorted(int(k) for k in (self.s.pyev('fake.glows') or {}) or [])

    def usable(self, spell_id, usable, short=False):
        self.s.run(f"fake.usable[{spell_id}] = {{{'true' if usable else 'false'}, {'true' if short else 'false'}}}")
        self.s.fire('ACTIONBAR_UPDATE_USABLE')
        self.s.frame()


class GlowTests(Base):
    def test_revenge_glows_while_usable_and_stops_after(self):
        self.assertEqual(self.glows(), [])
        self.usable(6572, True)                                   # he blocked: Revenge can be used
        self.assertEqual(self.glows(), REVENGE)                   # every rank's buttons (a macro shows the one it casts)
        self.usable(6572, False)
        self.assertEqual(self.glows(), [])

    def test_short_of_rage_or_in_the_wrong_stance_no_glow(self):
        self.usable(7384, False, True)                            # only rage short
        self.usable(7384, False, False)                           # not up, or not his stance
        self.assertEqual(self.glows(), [])

    def test_a_spell_he_does_not_know_never_glows(self):
        self.usable(5308, True)                                   # Execute: not in his book
        self.assertEqual(self.glows(), [])


class KeyLookTests(Base):
    bars = ('Corwin Thumpwell', 'button')        # the first UI-68a turned his profiles to the whole button

    def test_whole_button_goes_back_to_the_key_once(self):
        self.assertEqual(self.s.pyev('Bartender4.db.profile.outofrange'), 'hotkey')
        self.assertEqual((self.s.pyev('fake.btUpdates'), self.s.pyev('fake.btLast')), (1, 'UpdateButtonConfig'))
        self.assertTrue(any('only a ranged ability turns red' in l for l in self.s.pyev('fake.chat') or []))

    def test_set_back_by_him_it_stays(self):
        self.s.run("Bartender4.db.profile.outofrange = 'button'")
        self.s.fire('PLAYER_ENTERING_WORLD', False, True)
        self.s.run("NS.bus.publish('Core.ready')")
        self.s.frame(3)
        self.assertEqual(self.s.pyev('Bartender4.db.profile.outofrange'), 'button')


class AlreadyKeyTests(Base):
    def test_nothing_said_nothing_changed(self):
        self.assertEqual(self.s.pyev('fake.btUpdates'), 0)
        self.assertFalse(any('Bartender' in l for l in self.s.pyev('fake.chat') or []))


class RangedTintTests(Base):
    # Charge reaches 25 yards, Sunder Armor is melee (the game's 5); both on his bars before he logs in
    before = 'fake.reach[100] = 25; fake.reach[7386] = 5; charge = fake.button(100); sunder = fake.button(7386); '

    def color(self, b):
        return self.s.pyev(f'fake.color({b})')

    def test_only_the_ranged_button_turns_red_and_back(self):
        self.s.run('fake.inRange(charge, false); fake.inRange(sunder, false)')
        self.assertEqual((self.color('charge'), self.color('sunder')), ('0.8,0.1,0.1', '1.0,1.0,1.0'))
        self.s.run('fake.inRange(charge, true)')
        self.assertEqual(self.color('charge'), '1.0,1.0,1.0')

    def test_the_librarys_recolouring_keeps_the_red_and_its_own_colour_comes_back(self):
        self.s.run('fake.inRange(charge, false); fake.usableLook(charge, false)')    # short of rage while far
        self.assertEqual(self.color('charge'), '0.8,0.1,0.1')
        self.s.run('fake.inRange(charge, true)')
        self.assertEqual(self.color('charge'), '0.4,0.4,0.4')                       # the library's grey again

    def test_a_button_made_later_is_followed_too(self):
        self.s.run('fake.reach[2480] = 30; bow = fake.button(2480, true); fake.inRange(bow, false)')
        self.assertEqual(self.color('bow'), '0.8,0.1,0.1')

    def test_his_none_look_is_left_alone(self):
        self.s.run("Bartender4.db.profile.outofrange = 'none'; Bartender4.Bar:ForAll('UpdateButtonConfig')")
        self.s.run('fake.inRange(charge, false)')
        self.assertEqual(self.color('charge'), '1.0,1.0,1.0')

    def test_debug_counts_the_red(self):
        self.s.run('fake.inRange(charge, false)')
        self.assertEqual(self.s.pyev("NS.ask('Reactive glow', 'debug').ranged.red"), 1)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class NoBartenderTests(Base):
    bars = None

    def test_no_glow_library_no_error(self):
        self.usable(6572, True)
        self.assertEqual(self.s.pyev("NS.ask('Reactive glow', 'debug').bars"), 'no action button library')
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


if __name__ == '__main__':
    unittest.main()
