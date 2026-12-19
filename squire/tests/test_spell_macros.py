"""A priest's mouseover macros (FIGHT-45): each spell on his bars becomes a character macro in its place, aimed by what the
game says of the spell: a friend's spell at the one under the cursor, else his friendly target, else himself; a harmful
one at the enemy under the cursor, else his target; Resurrection at the dead; the wand's Shoot as FIGHT-44c's shots; a
spell with no range left as it is."""
import unittest

from harness import SquireCase

# id: (name, helpful, harmful, range); Dispel Magic as Forever's client answers (FIGHT-45e, 12-09: neither)
SPELLS = {585: ('Smite', False, True, 30), 2050: ('Lesser Heal', True, False, 40), 17: ('Power Word: Shield', True, False, 40),
          589: ('Shadow Word: Pain', False, True, 30), 1243: ('Power Word: Fortitude', True, False, 40),
          588: ('Inner Fire', True, False, 0), 2006: ('Resurrection', True, False, 30), 527: ('Dispel Magic', False, False, 30),
          5019: ('Shoot', False, True, 30), 8092: ('Mind Blast', False, True, 30),
          172: ('Corruption', False, True, 30), 755: ('Health Funnel', True, False, 20), 5740: ('Rain of Fire', False, True, 30),
          5697: ('Unending Breath', True, False, 30), 1454: ('Life Tap', False, False, 0), 5782: ('Fear', False, True, 20),
          635: ('Holy Light', True, False, 40), 19740: ('Blessing of Might', True, False, 30),
          20271: ('Judgement', False, True, 10), 853: ('Hammer of Justice', False, True, 10),
          21084: ('Seal of Righteousness', False, False, 0), 465: ('Devotion Aura', False, False, 0),
          7328: ('Redemption', True, False, 30), 7812: ('Sacrifice', True, False, 50000),
          139: ('Renew', True, False, 40), 47540: ('Penance', False, False, 30)}
CHAR = 121                                   # the first character macro (fakemacros: 120 General ones before it)
GAME = """
C_Spell = C_Spell or {}
C_Spell.IsSpellHelpful = function(id) return fake.aims[id] and fake.aims[id][1] or false end
C_Spell.IsSpellHarmful = function(id) return fake.aims[id] and fake.aims[id][2] or false end
C_Spell.GetSpellInfo = function(id) return fake.aims[id] and {maxRange = fake.aims[id][3]} or nil end
"""


class Base(SquireCase):
    bars = {1: 585, 2: 2050, 3: 17, 4: 589, 5: 1243, 6: 588, 7: 2006, 8: 527, 9: 5019, 10: 47540}
    klass = "{'Priest', 'PRIEST', 5}"

    def setUp(self):
        self.s = self.make()
        names = ', '.join(f"[{i}] = '{v[0]}'" for i, v in SPELLS.items())
        aims = ', '.join(f"[{i}] = {{{str(v[1]).lower()}, {str(v[2]).lower()}, {v[3]}}}" for i, v in SPELLS.items())
        book = ', '.join(f"{{'{v[0]}', '', {i}}}" for i, v in SPELLS.items())
        acts = ', '.join(f"[{s}] = {{'spell', {i}}}" for s, i in self.bars.items())
        self.s.run(f"fake.me.class = {self.klass}; fake.me.level = 12; fake.book = {{{book}}}; "
                   f"for k, v in pairs({{{names}}}) do fake.spellNames[k] = v end; fake.aims = {{{aims}}}; "
                   f"fake.actions = {{{acts}}}" + GAME)
        self.s.login()
        self.settle()

    def settle(self, seconds=4):
        self.s.advance(seconds)
        self.s.frame(3)

    def macros(self):
        out = {}
        for i in range(CHAR, CHAR + 18):
            m = self.s.pyev(f'fake.macros[{i}]')
            if m:
                out[m[0]] = (i, m[2])
        return out


class MadeTests(Base):
    def test_each_spell_on_his_bars_gets_its_aim(self):
        # FIGHT-45g (12-16, Brightwell healing as Discipline): a priest's friendly spells at the friend under the cursor,
        # else himself, never his target; Penance and Dispel Magic at whoever is under the cursor, else an enemy target,
        # else himself; his damage spells and the wand stay the spell, on his target
        m = self.macros()
        self.assertEqual(m['Lesser Heal'][1], '#showtooltip Lesser Heal\n/cast [@mouseover,help,nodead][@player] Lesser Heal')
        self.assertEqual(m['Power Word: Shie'][1], '#showtooltip Power Word: Shield\n'
                                                   '/cast [@mouseover,help,nodead][@player] Power Word: Shield')
        self.assertEqual(m['Resurrection'][1], '#showtooltip Resurrection\n/cast [@mouseover,help,dead][help,dead][@none] Resurrection')
        self.assertEqual(m['Dispel Magic'][1],
                         '#showtooltip Dispel Magic\n/cast [@mouseover,exists,nodead][harm,nodead][@player] Dispel Magic')
        self.assertEqual(m['Penance'][1], '#showtooltip Penance\n/cast [@mouseover,exists,nodead][harm,nodead][@player] Penance')
        for spell in ('Smite', 'Shadow Word: Pai', 'Shoot', 'Inner Fire', 'Pet Attack'):
            self.assertNotIn(spell, m)                                        # the spell itself; no pet
        self.assertEqual(self.s.pyev('fake.actions[1]'), ['spell', 585])
        self.assertEqual(self.s.pyev('fake.actions[9]'), ['spell', 5019])
        self.assertEqual(self.s.pyev('fake.actions[2]'), ['macro', m['Lesser Heal'][0]])   # in the spell's place
        self.assertEqual(self.s.pyev('fake.actions[6]'), ['spell', 588])
        self.assertTrue(any('Mouseover macros: made' in c for c in self.s.pyev('fake.chat') or []))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_spell_put_on_his_bars_later_becomes_its_macro_once(self):
        self.s.run("fake.actions[11] = {'spell', 1243}")                      # a second Fortitude
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 11)
        self.settle()
        self.assertEqual(self.s.pyev('fake.actions[11]'), ['spell', 1243])  # once each: the copy stays
        self.s.run("fake.macros[%d] = nil" % self.macros()['Lesser Heal'][0])  # he deletes ours: not made again
        self.s.run("fake.actions[12] = {'spell', 2050}")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 12)
        self.settle()
        self.assertNotIn('Lesser Heal', self.macros())
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_never_in_a_fight(self):
        self.s.run("fake.enterCombat(); fake.actions[13] = {'spell', 139}")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 13)
        self.settle()
        self.assertNotIn('Renew', self.macros())
        self.s.run('fake.leaveCombat()')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.settle()
        self.assertEqual(self.s.pyev('fake.actions[13]'), ['macro', self.macros()['Renew'][0]])


OLD = {'Smite': '#showtooltip Smite\n/cast [@mouseover,harm,nodead][] Smite',
       'Shoot': '#showtooltip Shoot\n/cast [@mouseover,harm,nodead][] Shoot\n/target [@mouseover,harm,nodead]',
       'Lesser Heal': '#showtooltip Lesser Heal\n/cast [@mouseover,help,nodead][help,nodead][@player] Lesser Heal'}


class PriestOldMacrosTests(Base):
    """FIGHT-45g (12-16): Brightwell's macros made the old way: his damage spells' and the wand's taken off (the spell
    back in its place), his heals' rewritten in place to the friend under the cursor, else himself."""
    bars = {}

    def test_old_damage_macros_go_and_heals_never_take_his_target(self):
        s = self.s
        ids = {'Smite': 585, 'Shoot': 5019, 'Lesser Heal': 2050}
        for slot, (name, body) in enumerate(OLD.items(), start=1):
            s.run("local i = CreateMacro(%r, 'INV_MISC_QUESTIONMARK', %r, true); fake.actions[%d] = {'macro', i}; "
                  "local M; for m in NS.each() do if m.name == 'Spell macros' then M = m end end; "
                  "local c = M:charSaved(); c.written[%r] = %r; c.placed[%r] = true; c.ids[%r] = %d; "
                  "c.aims[%r] = nil" % (name, body, slot, name, body, name, name, ids[name], name))
        s.fire('ACTIONBAR_SLOT_CHANGED', 1)
        self.settle()
        m = self.macros()
        self.assertNotIn('Smite', m)
        self.assertNotIn('Shoot', m)
        self.assertEqual(s.pyev('fake.actions[1]'), ['spell', 585])
        self.assertEqual(s.pyev('fake.actions[2]'), ['spell', 5019])
        self.assertEqual(m['Lesser Heal'][1], '#showtooltip Lesser Heal\n/cast [@mouseover,help,nodead][@player] Lesser Heal')
        self.assertEqual(s.pyev('fake.actions[3]'), ['macro', m['Lesser Heal'][0]])   # rewritten in its place
        self.assertTrue(any('Shoot, Smite need none; the spells are back on your bars' in c for c in s.pyev('fake.chat') or []))
        self.assertEqual(s.pyev('NS.errors'), [])


class WarlockTests(Base):
    """FIGHT-45a (12-07, "WHAT About all his maccros"): the warlock's spells become mouseover macros too; Health Funnel
    (his demon's) and Rain of Fire (the ground's) stay the spell."""
    klass = "{'Warlock', 'WARLOCK', 9}"
    bars = {1: 172, 2: 755, 3: 5740, 4: 5697, 5: 1454, 6: 5782, 7: 5019}

    def test_each_warlock_spell_on_his_bars_gets_its_aim(self):
        m = self.macros()
        self.assertEqual(m['Corruption'][1], '#showtooltip Corruption\n/cast [@mouseover,harm,nodead][] Corruption')
        self.assertEqual(m['Fear'][1], '#showtooltip Fear\n/cast [@mouseover,harm,nodead][] Fear')
        self.assertEqual(m['Unending Breath'][1],
                         '#showtooltip Unending Breath\n/cast [@mouseover,help,nodead][help,nodead][@player] Unending Breath')
        self.assertIn('Shoot', m)
        for spell in ('Health Funnel', 'Rain of Fire', 'Life Tap'):
            self.assertNotIn(spell, m)
        self.assertEqual(self.s.pyev('fake.actions[1]'), ['macro', m['Corruption'][0]])
        self.assertEqual(self.s.pyev('fake.actions[2]'), ['spell', 755])
        self.assertEqual(self.s.pyev('fake.actions[3]'), ['spell', 5740])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_pet_attack_macro_at_the_mouseover_else_his_target_never_placed_for_him(self):
        # FIGHT-45b (12-07): "a macro for my pet attack for current target or mousever as well? that way i can send him
        # to another mob to get aggro"
        i = self.macros()['Pet Attack'][0]
        self.assertEqual(self.s.pyev(f'fake.macros[{i}]'),
                         ['Pet Attack', 'Ability_GhoulFrenzy', '/petattack [@mouseover,harm,nodead][]'])
        on = self.s.pyev(f"(function() for _, a in pairs(fake.actions) do if a[1] == 'macro' and a[2] == {i} then "
                         f"return true end end return false end)()")
        self.assertFalse(on)                                                  # he places it himself
        said = [c for c in self.s.pyev('fake.chat') or [] if 'Pet Attack macro made' in c]
        self.assertEqual(len(said), 1, said)
        self.assertIn('/macro', said[0])
        # kept up once: another look makes no second one; one he changed stays his; one he deleted is not made again
        self.s.run("fake.actions[20] = {'spell', 5782}")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 20)
        self.settle()
        self.assertEqual(sum(1 for n in self.macros() if n == 'Pet Attack'), 1)
        self.s.run(f"fake.macros[{i}][3] = '/petattack [@mouseover,harm][]'")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 20)
        self.settle()
        self.assertEqual(self.s.pyev(f'fake.macros[{i}][3]'), '/petattack [@mouseover,harm][]')
        self.s.run(f"fake.macros[{i}] = nil")
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 20)
        self.settle()
        self.assertNotIn('Pet Attack', self.macros())
        self.assertEqual(self.s.pyev('NS.errors'), [])


class SacrificeTests(Base):
    """FIGHT-45f (12-13, "sacrifice is for me only, no macro needed": the Voidwalker's Sacrifice, "Unlimited range")."""
    klass = "{'Warlock', 'WARLOCK', 9}"
    bars = {1: 172, 8: 7812}
    BODY = '#showtooltip Sacrifice\n/cast [@mouseover,help,nodead][help,nodead][@player] Sacrifice'

    def old_macro(self):
        # one of ours as 0.7.647 made and placed it
        self.s.run("local i = CreateMacro('Sacrifice', 'INV_MISC_QUESTIONMARK', %r, true); fake.actions[8] = {'macro', i}; "
                   "local M; for m in NS.each() do if m.name == 'Spell macros' then M = m end end; "
                   "local c = M:charSaved(); c.written['Sacrifice'] = %r; c.placed['Sacrifice'] = true; "
                   "c.ids['Sacrifice'] = 7812" % (self.BODY, self.BODY))
        self.s.fire('ACTIONBAR_SLOT_CHANGED', 8)
        self.settle()

    def test_sacrifice_stays_the_spell(self):
        self.assertNotIn('Sacrifice', self.macros())
        self.assertEqual(self.s.pyev('fake.actions[8]'), ['spell', 7812])
        self.assertIn('Corruption', self.macros())

    def test_an_old_macro_of_it_goes_and_the_spell_is_back(self):
        self.old_macro()
        self.assertNotIn('Sacrifice', self.macros())
        self.assertEqual(self.s.pyev('fake.actions[8]'), ['spell', 7812])
        m = self.macros()['Corruption']                                      # the others keep their places
        self.assertEqual(self.s.pyev('fake.actions[1]'), ['macro', m[0]])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_when_the_game_hands_nothing_over_the_macro_stays_and_he_is_told(self):
        self.s.run('fake.noPickup = true')
        self.old_macro()
        self.assertIn('Sacrifice', self.macros())
        self.assertTrue(any('drag the spell' in c for c in self.s.pyev('fake.chat') or []))


class HunterTests(Base):
    """FIGHT-45b: a hunter's pet gets the Pet Attack macro; his spells stay as they are (FIGHT-45 is the priest's and
    the warlock's)."""
    klass = "{'Hunter', 'HUNTER', 3}"
    bars = {1: 5019}

    def test_only_the_pet_attack_macro(self):
        m = self.macros()
        self.assertEqual(sorted(m), ['Pet Attack'])
        self.assertEqual(m['Pet Attack'][1], '/petattack [@mouseover,harm,nodead][]')
        self.assertEqual(self.s.pyev('fake.actions[1]'), ['spell', 5019])
        self.assertEqual(self.s.pyev('NS.errors'), [])


class PaladinTests(Base):
    """FIGHT-45c (12-07, "we need for macros for paladin as well"): the paladin's spells become mouseover macros too;
    Redemption at the dead; Seals and Auras stay the spell."""
    klass = "{'Paladin', 'PALADIN', 2}"
    bars = {1: 635, 2: 19740, 3: 20271, 4: 853, 5: 21084, 6: 465, 7: 7328}

    def test_each_paladin_spell_on_her_bars_gets_its_aim(self):
        m = self.macros()
        self.assertEqual(m['Holy Light'][1],
                         '#showtooltip Holy Light\n/cast [@mouseover,help,nodead][help,nodead][@player] Holy Light')
        self.assertEqual(m['Blessing of Migh'][1], '#showtooltip Blessing of Might\n'
                                                   '/cast [@mouseover,help,nodead][help,nodead][@player] Blessing of Might')
        self.assertEqual(m['Judgement'][1], '#showtooltip Judgement\n/cast [@mouseover,harm,nodead][] Judgement')
        self.assertEqual(m['Hammer of Justic'][1],
                         '#showtooltip Hammer of Justice\n/cast [@mouseover,harm,nodead][] Hammer of Justice')
        self.assertEqual(m['Redemption'][1], '#showtooltip Redemption\n/cast [@mouseover,help,dead][help,dead][@none] Redemption')
        for spell in ('Seal of Righteou', 'Devotion Aura', 'Pet Attack'):
            self.assertNotIn(spell, m)
        self.assertEqual(self.s.pyev('fake.actions[1]'), ['macro', m['Holy Light'][0]])   # in the spell's place
        self.assertEqual(self.s.pyev('fake.actions[5]'), ['spell', 21084])
        self.assertEqual(self.s.pyev('fake.actions[6]'), ['spell', 465])
        self.assertEqual(self.s.pyev('NS.errors'), [])


class OtherClassTests(Base):
    klass = "{'Mage', 'MAGE', 8}"

    def test_not_for_a_class_not_asked_for(self):
        self.assertEqual(self.macros(), {})


if __name__ == '__main__':
    unittest.main()
