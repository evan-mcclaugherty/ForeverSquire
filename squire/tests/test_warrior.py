"""The warrior's stance macros (FIGHT-44, 44a, 44b): character macros made and kept for each ability as he learns it,
the stance first, the enemy under the cursor before the target; his own pasted ones taken over in place, put where the
spell sits on his bars once, never touched in a fight, left alone once he changes one himself."""
import unittest

from harness import SquireCase

# Thumpwell at 14 (his saved spellbook, 12-04): the stances, and the abilities a macro is or is not made for
BOOK = [('Battle Stance', '', 2457), ('Defensive Stance', '', 71), ('Charge', 'Rank 1', 100), ('Rend', 'Rank 2', 6546),
        ('Hamstring', 'Rank 1', 1715), ('Sunder Armor', 'Rank 1', 7386), ('Taunt', '', 355), ('Shield Bash', 'Rank 1', 72),
        ('Revenge', 'Rank 1', 6572), ('Overpower', 'Rank 1', 7384), ('Thunder Clap', 'Rank 1', 6343),
        ('Heroic Strike', 'Rank 2', 284), ('Bloodrage', '', 2687)]
LATER = [('Berserker Stance', '', 2458), ('Pummel', 'Rank 1', 6552)]
NAMES = {i: n for n, _, i in BOOK + LATER}
CHAR = 121                                   # the first character macro (fakemacros: 120 General ones before it)

HAMSTRING = '#showtooltip Hamstring\n/cast [nostance:1] Battle Stance\n/cast [@mouseover,harm,nodead][] Hamstring'
CHARGE = ('#showtooltip Charge\n/cast [nostance:1] Battle Stance\n/target [@mouseover,harm,nodead]\n/cast Charge\n'
          '/startattack')
SUNDER = ('#showtooltip Sunder Armor\n/cast [nostance:2] Defensive Stance\n/cast [@mouseover,harm,nodead][] Sunder Armor\n'
          '/startattack')
REND = '#showtooltip Rend\n/cast [@mouseover,harm,nodead][] Rend\n/startattack'
TAUNT = '#showtooltip Taunt\n/cast [nostance:2] Defensive Stance\n/cast [@mouseover,harm,nodead][] Taunt'


def lua_book(book):
    return '{' + ', '.join(f"{{'{n}', '{r}', {i}}}" for n, r, i in book) + '}'


class Base(SquireCase):
    book = BOOK
    forms = (2457, 71)
    klass = "{'Warrior', 'WARRIOR', 1}"
    spec = 3                                  # his Settings pick: Protection
    before = ''

    def setUp(self):
        self.s = self.make()
        names = ', '.join(f"[{i}] = '{n}'" for i, n in NAMES.items())
        self.s.run(f"fake.me.class = {self.klass}; fake.me.level = 14; fake.book = {lua_book(self.book)}; "
                   f"fake.forms = {{{', '.join(str(f) for f in self.forms)}}}; "
                   f"for k, v in pairs({{{names}}}) do fake.spellNames[k] = v end; " + self.before)
        self.s.login()
        if self.spec:
            self.s.run(f"NS.setSetting('Gear', 'spec', {self.spec})")
        self.settle()

    def settle(self, seconds=4):
        self.s.advance(seconds)
        self.s.frame(3)

    def macros(self):
        """The character macros: {name: (index, body)}."""
        out = {}
        for i in range(CHAR, CHAR + 18):
            m = self.s.pyev(f'fake.macros[{i}]')
            if m:
                out[m[0]] = (i, m[2])
        return out

    def chat(self):
        return self.s.pyev('fake.chat') or []


class MadeTests(Base):
    def test_each_ability_he_knows_gets_its_macro_and_the_spell_alone_none(self):
        m = self.macros()
        self.assertEqual(sorted(m), ['Charge', 'Hamstring', 'Overpower', 'Rend', 'Revenge', 'Shield Bash', 'Sunder Armor',
                                     'Taunt'])
        self.assertEqual(m['Hamstring'][1], HAMSTRING)                    # Battle first, the cursor's enemy else his target
        self.assertEqual(m['Charge'][1], CHARGE)                          # the charged enemy becomes his target
        self.assertEqual(m['Sunder Armor'][1], SUNDER)                    # a tank's home: Sunder takes him back
        self.assertEqual(m['Rend'][1], REND)                              # works in both his stances: no switch
        self.assertEqual(m['Taunt'][1], TAUNT)
        self.assertEqual(m['Shield Bash'][1], '#showtooltip Shield Bash\n/cast [@mouseover,harm,nodead][] Shield Bash')
        self.assertTrue(any('Warrior macros: made' in line for line in self.chat()))

    def test_a_second_look_changes_nothing(self):
        before = self.macros()
        self.s.fire('SPELLS_CHANGED')
        self.settle()
        self.assertEqual(self.macros(), before)
        self.assertEqual(sum('Warrior macros' in line for line in self.chat()), 1)


class NotAWarriorTests(Base):
    klass = "{'Mage', 'MAGE', 8}"
    spec = 0

    def test_no_macros(self):
        self.assertEqual(self.macros(), {})


class NotProtectionTests(Base):
    spec = 1                                  # Arms: no home pull on Sunder

    def test_sunder_stays_in_his_stance(self):
        self.assertEqual(self.macros()['Sunder Armor'][1],
                         '#showtooltip Sunder Armor\n/cast [@mouseover,harm,nodead][] Sunder Armor\n/startattack')


class TakenOverTests(Base):
    # his own pasted Charge (target first), on his bar in slot 1
    before = ("fake.macros[121] = {'Charge', 134400, '#showtooltip Charge\\n/cast [harm,nodead][@mouseover,harm,nodead] "
              "Charge\\n/startattack'}; fake.actions[1] = {'macro', 121}")

    def test_his_macro_is_rewritten_in_place(self):
        m = self.macros()
        self.assertEqual(m['Charge'], (121, CHARGE))
        self.assertEqual(sum(1 for n in m if n == 'Charge'), 1)
        self.assertEqual(self.s.pyev('fake.macros[121][2]'), 134400)      # his icon kept
        self.assertEqual(self.s.pyev('fake.actions[1]'), ['macro', 121])   # still on his bar
        self.assertTrue(any('updated Charge' in line for line in self.chat()))

    def test_once_he_changes_it_himself_it_is_left_alone(self):
        self.s.run("fake.macros[121][3] = '#showtooltip Charge\\n/cast Charge'")
        self.s.fire('SPELLS_CHANGED')
        self.settle()
        self.assertEqual(self.macros()['Charge'][1], '#showtooltip Charge\n/cast Charge')
        self.assertEqual(self.s.pyev("NS.ask('Warrior', 'debug').plan.Charge.state"), 'his own')


class OnTheBarsTests(Base):
    # raw Hamstring in slot 5, and a General-tab copy of the Taunt macro in slot 7
    before = ("fake.actions[5] = {'spell', 1715}; "
              "fake.macros[3] = {'Taunt', 134400, '#showtooltip Taunt\\n/cast [@mouseover,harm,nodead][] Taunt'}; "
              "fake.actions[7] = {'macro', 3}")

    def test_the_spell_and_a_general_copy_become_his_macro(self):
        m = self.macros()
        self.assertEqual(self.s.pyev('fake.actions[5]'), ['macro', m['Hamstring'][0]])
        self.assertEqual(self.s.pyev('fake.actions[7]'), ['macro', m['Taunt'][0]])
        self.assertEqual(self.s.pyev('fake.macros[3][1]'), 'Taunt')          # the General copy itself is kept
        self.assertIsNone(self.s.pyev('fake.cursor'))
        self.assertTrue(any('on your bars where the spell was: Taunt, Hamstring' in line for line in self.chat()))

    def test_once_placed_a_spell_he_puts_back_stays(self):
        self.s.run("fake.actions[9] = {'spell', 1715}")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 9)
        self.settle()
        self.assertEqual(self.s.pyev('fake.actions[9]'), ['spell', 1715])


class LaterOnTheBarTests(Base):
    def test_a_spell_dragged_to_the_bar_later_becomes_the_macro(self):
        self.s.run("fake.actions[12] = {'spell', 355}")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 12)
        self.settle()
        self.assertEqual(self.s.pyev('fake.actions[12]'), ['macro', self.macros()['Taunt'][0]])


class FightTests(Base):
    spec = 0

    def setUp(self):
        self.s = self.make()
        names = ', '.join(f"[{i}] = '{n}'" for i, n in NAMES.items())
        self.s.run(f"fake.me.class = {self.klass}; fake.book = {lua_book(self.book)}; fake.forms = {{2457, 71}}; "
                   f"for k, v in pairs({{{names}}}) do fake.spellNames[k] = v end")
        self.s.login()
        self.s.run('fake.enterCombat()')
        self.settle()

    def test_nothing_in_a_fight_then_all_after_it(self):
        self.assertEqual(self.macros(), {})
        self.s.run('fake.leaveCombat()')
        self.settle()
        self.assertIn('Hamstring', self.macros())


class TooltipTests(Base):
    # FIGHT-44a: the game's own Requires line wins over the plan
    before = "fake.tooltips[1715] = {'Hamstring', '10 Rage', 'Requires Battle Stance, Defensive Stance'}"

    def test_the_tooltip_stances_are_used(self):
        self.assertEqual(self.macros()['Hamstring'][1], '#showtooltip Hamstring\n/cast [@mouseover,harm,nodead][] Hamstring')
        plan = self.s.pyev("NS.ask('Warrior', 'debug').plan")
        self.assertEqual((plan['Hamstring']['source'], plan['Taunt']['source']), ('game', 'plan'))


class BerserkerTests(Base):
    book = BOOK + LATER
    forms = (2457, 71, 2458)

    def test_berserker_joins_the_stance_lines_and_shield_bash_pummels_there(self):
        m = self.macros()
        self.assertEqual(m['Hamstring'][1],
                         '#showtooltip Hamstring\n/cast [nostance:1/3] Battle Stance\n/cast [@mouseover,harm,nodead][] Hamstring')
        self.assertEqual(m['Shield Bash'][1], '#showtooltip Shield Bash\n/cast [stance:3,@mouseover,harm,nodead][stance:3] '
                                              'Pummel; [@mouseover,harm,nodead][] Shield Bash')
        self.assertEqual(m['Rend'][1], '#showtooltip Rend\n/cast [nostance:1/2] Defensive Stance\n'
                                       '/cast [@mouseover,harm,nodead][] Rend\n/startattack')
        self.assertIn('Thunder Clap', m)                                   # now a stance it does not work in is known


class ShootTests(Base):
    # FIGHT-44c: Shoot Gun (his Cheap Blunderbuss) and Shoot Bow
    book = BOOK + [('Shoot Gun', '', 7918), ('Shoot Bow', '', 2480), ('Shoot Crossbow', '', 7919)]

    def test_a_shot_lands_on_the_cursor_enemy_which_becomes_his_target_then_attack(self):
        m = self.macros()
        for spell in ('Shoot Gun', 'Shoot Bow'):
            self.assertEqual(m[spell][1], f'#showtooltip {spell}\n/cast [@mouseover,harm,nodead][] {spell}\n'
                                          '/target [@mouseover,harm,nodead]\n/startattack')
        self.assertNotIn('Shoot Crossbow', m)                              # only the two he asked for


class NoRoomTests(Base):
    before = ' '.join(f"fake.macros[{CHAR + i}] = {{'Mine {i}', 1, '/say {i}'}};" for i in range(18))

    def test_he_is_told_once(self):
        self.assertEqual(sum('No room for the' in line for line in self.chat()), 1)
        self.s.fire('SPELLS_CHANGED')
        self.settle()
        self.assertEqual(sum('No room for the' in line for line in self.chat()), 1)


if __name__ == '__main__':
    unittest.main()
