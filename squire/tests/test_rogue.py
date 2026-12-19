"""The rogue (squire/spec/characters.md): locked boxes picked, opened and mailed to the rogue (BAG-32, 32a, 32b),
Lockpicking for what it opens (SKILL-11, 11a, 11b, 11c), Poisons kept ahead of the lessons (SKILL-04), and the poison
chooser, hand by hand (FIELD-05, 08, 09, 10)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
BUMBLEWIT = 'Corwin Bumblewit-CAMWOW US2 Realm 3 PvE'
WALLET = 'Corwin Coinpurse-CAMWOW US2 Realm 3 PvE'
ROGUE = ("fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; fake.book = {{'Pick Lock', '', 1804}}; "
         "fake.skillLines = {{'Lockpicking', 80, 110}}; ")
BOX = ("fake.items[16882] = {'Battered Junkbox', 'l', 1, 20, 0, 'Miscellaneous', 'Junk', 1, '', 0, 5, 15, 0}; "
       "fake.slotTips[16882] = {'Locked', 'Requires Pick Lock (70)', '<Right Click to Open>'}; ")
TWO_BOXES = "fake.bags = {[0] = {size = 16, items = {[1] = {id = 16882, count = 1}, [2] = {id = 16882, count = 1}}}}"
OUT = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}; fake.zone = "Elwynn Forest"'


def carried(chars):
    """ArthasForever2's last reads of other characters: {key: (name, level, class, skills)}."""
    ident, skills = [], []
    for key, (name, level, cls, sk) in chars.items():
        ident.append(f"['{key}'] = {{at = 1, v = {{name = '{name}', level = {level}, class = '{cls}', faction = 'Alliance'}}}}")
        sks = ', '.join(f"['{p}'] = {{rank = {r}, max = {m}}}" for p, (r, m) in sk.items())
        skills.append(f"['{key}'] = {{at = 1, v = {{{sks}}}}}")
    return ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {identity = {" + ', '.join(ident)
            + "}, skills = {" + ', '.join(skills) + "}}}}")


class Base(SquireCase):
    before = ''
    others = None
    where = OUT
    ui = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=self.ui)
        if self.others:
            self.s.module(carried(self.others), name='Data/Import.lua')
        self.s.run(self.where)
        self.s.run(self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def needs(self, owner='Rogue'):
        return {n['key']: n['need'] for n in (self.s.pyev('NS.needs.list()') or []) if n['owner'] == owner}

    def claims(self, module='Rogue'):
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('{module}', 'claims')") or []}

    def stock(self, module='Rogue'):
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('{module}', 'stock')") or []}

    def crafts(self):
        return {c['key']: c for c in self.s.pyev(f"NS.ask('Rogue', 'crafts', '{ME}')") or []}

    def press(self, key, owner='Rogue'):
        self.s.run(f"NS.bus.publish('Director.pressed', '{owner}', '{key}')")
        self.s.frame(2)

    def chat(self, text):
        return any(text in c for c in self.s.pyev('fake.chat') or [])

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)

    def book(self, prof, recipes, skill=1, mx=75):
        self.s.run(f"local c = ForeverSquireDB.modules.Professions.chars; c['{ME}'] = c['{ME}'] or {{}}; "
                   f"c['{ME}'].books = c['{ME}'].books or {{}}; c['{ME}'].books['{prof}'] = {recipes}; "
                   f"c['{ME}'].books['{prof}']._skill = {skill}; c['{ME}'].books['{prof}']._max = {mx}")


############################################################################################################ BAG-32
class PickTests(Base):
    before = ROGUE + BOX + TWO_BOXES

    def test_the_first_locked_box_is_the_quick_buttons_pick(self):
        n = self.needs()['pick']
        self.assertEqual(n['words'], 'Pick the lock: Battered Junkbox')
        self.assertTrue(n['quick'])
        self.assertEqual(n['act'], {'type': 'spell', 'spell': 'Pick Lock', 'bag': 0, 'slot': 1})
        self.assertIn('needs Lockpicking 70; you have 80', n['why'])
        self.assertNotIn('open', self.needs('Bags'))                        # Bags leaves a box to the rogue
        c = self.claims()['16882']
        self.assertEqual(c['where'], 'bags')
        self.assertIn('mail', c['never'])
        self.assertIn('sell', c['never'])

    def test_a_picked_box_opens_and_the_next_one_is_picked(self):
        self.press('pick')
        self.s.run("fake.slotTipsAt['0:1'] = {'<Right Click to Open>'}")    # the lock gave: only the slot's tooltip says so
        self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 1804)
        self.s.advance(1)                                                    # BAG-32b: read again half a second later
        n = self.needs()
        self.assertEqual(n['openBox']['words'], 'Open Battered Junkbox')
        self.assertEqual(n['openBox']['act'], {'type': 'item', 'item': '0 1', 'itemId': 16882})    # BAG-32a: the picked one, never its twin
        self.assertEqual(n['pick']['act']['slot'], 2)

    def test_a_box_the_game_refuses_waits_in_the_bank_until_the_next_level(self):
        self.press('pick')
        self.s.fire('UNIT_SPELLCAST_FAILED', 'player', 'cast', 1804)
        self.s.fire('UI_ERROR_MESSAGE', 51, 'Skill not high enough.')
        self.s.frame(2)
        self.assertNotIn('pick', self.needs())
        self.assertEqual(self.claims()['16882']['where'], 'bank')
        self.assertIn('tried again at level 23', self.claims()['16882']['why'])
        self.assertTrue(self.chat('it is tried again at your next level'))
        self.s.run('fake.me.level = 23')
        self.s.fire('PLAYER_LEVEL_UP', 23)
        self.s.advance(1)
        self.s.frame(2)
        self.assertIn('pick', self.needs())
        self.assertEqual(self.claims()['16882']['where'], 'bags')


class TooHardTests(Base):
    before = ROGUE + BOX + TWO_BOXES + "; fake.skillLines = {{'Lockpicking', 60, 110}}"

    def test_a_box_his_lockpicking_cannot_open_waits_in_the_bank(self):
        self.assertNotIn('pick', self.needs())
        c = self.claims()['16882']
        self.assertEqual(c['where'], 'bank')
        self.assertIn('waits for Lockpicking 70', c['why'])


class MailToRogueTests(Base):
    others = {BUMBLEWIT: ('Corwin Bumblewit', 26, 'ROGUE', {'Lockpicking': (130, 130)}),
              WALLET: ('Corwin Coinpurse', 30, 'ROGUE', {'Lockpicking': (50, 150)})}
    before = "fake.me.class = {'Warrior', 'WARRIOR', 1}; " + BOX + TWO_BOXES

    def test_another_characters_boxes_are_mailed_to_the_rogue_whose_lockpicking_opens_them(self):
        c = self.claims()['16882']
        self.assertEqual((c['where'], c['count']), ('bags', 0))             # kept in the bags until the letter goes
        self.assertIn('Corwin Bumblewit picks it', c['why'])                   # his 130 opens it; Wallet's 50 does not
        self.assertIn('bank', c['never'])
        self.s.run("local _ = NS.ask('Mail', 'letters')")        # 11-29: the rows ask, the others' wants come in the
        self.s.frame(5)                                          # background, and the rows ask again
        letters = self.s.pyev("NS.ask('Mail', 'letters')")
        self.assertEqual(len(letters), 1)
        self.assertEqual(letters[0]['to'], BUMBLEWIT)
        self.assertEqual([p['item'] for p in letters[0]['parts']], ['16882', '16882'])
        self.assertEqual(self.needs(), {})                                  # no pick row for a warrior


######################################################################################################### SKILL-11
MAPS = ("fake.maps[1433] = {0, -10000, -3500, -9000, -2000}; fake.maps[1424] = {0, -1000, -2000, 0, -500}; "
        "fake.maps[1440] = {1, 1000, 1000, 3000, 3000}; ")
REDRIDGE = MAPS + "fake.pos = {map = 1433, x = 0.6, y = 0.75}; fake.zone = 'Redridge Mountains'"


class LockpickingTests(Base):
    where = REDRIDGE
    before = "fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 26; fake.skillLines = {{'Lockpicking', 100, 130}}"

    def skill(self, rank, level=26):
        self.s.run(f"fake.skillLines = {{{{'Lockpicking', {rank}, {level * 5}}}}}; fake.me.level = {level}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.fire('PLAYER_XP_UPDATE')                                      # his level read again
        self.s.advance(2)
        self.s.frame(2)

    def move(self, pos, zone):
        self.s.run(f"fake.pos = {pos}; fake.zone = '{zone}'")
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)
        self.s.frame(2)

    def test_at_lake_everstill_it_says_how_far_to_pick_there(self):
        n = self.needs()['lockpicking']                                      # SKILL-11b: Durnholde's boxes open at 110
        self.assertEqual(n['words'], 'Lockpicking to 125: Lake Everstill, Redridge Mountains up to 110')
        self.assertEqual((n['urgency'], n.get('near')), ('way', True))      # at a spot of his list: on the way
        self.assertEqual((n['place']['map'], n['place']['x'], n['place']['y']), (1433, 40.7, 60.4))
        self.assertIn('For Strong Iron Lockboxes: Lockpicking 100 of 125', n['why'])
        self.assertIn('Next: 150 at level 30', n['why'])

    def test_past_110_the_better_spot_of_his_continent_is_named(self):
        self.skill(112)
        n = self.needs()['lockpicking']
        self.assertEqual(n['words'], 'Lockpicking to 125 at Durnholde Keep, Hillsbrad Foothills')
        self.assertEqual(n['place']['map'], 1424)

    def test_between_targets_at_a_spot_it_says_done_for_now(self):
        self.skill(126)
        n = self.needs()['lockpicking']                                      # SKILL-11c
        self.assertEqual(n['words'], 'Lockpicking done for now: next 150 at level 30')

    def test_elsewhere_in_the_field_it_waits_until_nothing_else_does(self):
        self.move('{map = 1429, x = 0.70, y = 0.85}', 'Elwynn Forest')
        n = self.needs()['lockpicking']
        self.assertEqual(n['urgency'], 'someday')
        self.assertEqual(n['words'], 'Lockpicking to 125: Lake Everstill, Redridge Mountains up to 110')
        self.skill(126)
        self.assertNotIn('lockpicking', self.needs())                       # between targets: no line away from a spot

    def test_in_a_town_away_from_a_spot_there_is_no_line(self):
        self.move('{map = 1453, x = 0.5, y = 0.5}', 'Stormwind City')
        self.assertNotIn('lockpicking', self.needs())

    def test_under_the_spots_level_it_points_nowhere(self):
        self.move('{map = 1429, x = 0.70, y = 0.85}', 'Elwynn Forest')
        self.skill(1, level=15)
        n = self.needs()['lockpicking']
        self.assertEqual(n['words'], "Lockpicking to 70: Alther's Mill from level 16")
        self.assertIsNone(n.get('place'))


########################################################################################################## SKILL-04
POISON_ITEMS = ("fake.items[6947] = {'Instant Poison', 'l', 1, 20, 20, 'Consumable', 'Other', 20, '', 0, 5, 0, 8}; "
                "fake.items[2928] = {'Dust of Decay', 'l', 1, 5, 0, 'Reagent', 'Reagent', 20, '', 0, 5, 15, 0}; "
                "fake.items[3371] = {'Empty Vial', 'l', 1, 1, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}; ")
INSTANT = ("{[8681] = {name = 'Instant Poison', item = '6947', learned = true, diff = 'yellow', "
           "reagents = {{item = '2928', count = 1}, {item = '3371', count = 1}}}}")


class PoisonSkillTests(Base):
    before = POISON_ITEMS + "fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; fake.skillLines = {{'Poisons', 40, 110}}"

    def setUp(self):
        super().setUp()
        self.book('Poisons', INSTANT, skill=40, mx=110)

    def test_poisons_is_made_up_to_the_lesson_two_levels_ahead(self):
        self.bags('[1] = {id = 6947, count = 20}, [2] = {id = 6947, count = 5}, [3] = {id = 2928, count = 20}, '
                  '[4] = {id = 3371, count = 20}')
        c = self.crafts()['poisonSkill']                                      # the kit has its two stacks: the skill's own row
        self.assertEqual((c['count'], c['spell'], c['prof']), (20, 8681, 'Poisons'))   # PROF-07: 20 at most a visit
        self.assertTrue(c['skillOnly'])                                       # stops when it turns green (PROF-14a)
        self.assertEqual(c['why'], 'Poisons 40 of 100, for Mind-numbing Poison at level 24 (SKILL-04)')
        self.assertEqual(self.stock()['2928']['bags'], 20)

    def test_the_same_poison_rides_on_the_kits_row(self):
        self.bags('[1] = {id = 2928, count = 20}, [2] = {id = 2928, count = 20}, [3] = {id = 2928, count = 20}, '
                  '[4] = {id = 3371, count = 20}, [5] = {id = 3371, count = 20}, [6] = {id = 3371, count = 20}')
        c = self.crafts()
        self.assertNotIn('poisonSkill', c)
        self.assertEqual(c['poison:6947']['count'], 60)                       # 40 for the kit, 20 for the skill
        self.assertIn('SKILL-04', c['poison:6947']['why'])
        self.assertEqual(self.stock()['2928']['bags'], 60)

    def test_only_the_whole_makes_his_gold_covers(self):
        self.s.run('fake.me.money = 100')                                     # 1s: Dust of Decay 20c, a vial 4c (the guide's)
        self.s.fire('PLAYER_MONEY')
        self.bags('[1] = {id = 6947, count = 20}, [2] = {id = 6947, count = 5}')
        self.assertEqual(self.crafts()['poisonSkill']['count'], 4)
        self.s.run('fake.me.money = 10')
        self.s.fire('PLAYER_MONEY')
        self.s.frame(2)
        self.assertNotIn('poisonSkill', self.crafts())

    def test_at_the_lessons_skill_nothing(self):
        self.s.run("fake.skillLines = {{'Poisons', 100, 110}}")
        self.book('Poisons', INSTANT, skill=100, mx=110)
        self.bags('[1] = {id = 6947, count = 20}, [2] = {id = 6947, count = 5}, [3] = {id = 2928, count = 20}, '
                  '[4] = {id = 3371, count = 20}')
        self.assertNotIn('poisonSkill', self.crafts())


######################################################################################################### FIELD-08
CHOOSER = (POISON_ITEMS + "fake.items[3775] = {'Crippling Poison', 'l', 1, 20, 20, 'Consumable', 'Other', 20, '', 0, 5, 0, 8}; "
           "fake.items[2092] = {'Worn Dagger', 'l', 1, 2, 1, 'Weapon', 'Daggers', 1, 'INVTYPE_WEAPON', 0, 7, 2, 15}; "
           "fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; "
           "fake.bags = {[0] = {size = 16, items = {[1] = {id = 6947, count = 10}, [2] = {id = 3775, count = 5}}}}; "
           "fake.equip = {[16] = {id = 2092}, [17] = {id = 2092}}")


class ChooserTests(Base):
    before = CHOOSER

    def fight(self):
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(2)

    def armed(self, i):
        a = self.s.pyev(f"NS.game.armed('Poison {i}')")
        return a and a.get('macrotext')

    def view(self):
        return self.s.pyev("NS.ask('Rogue', 'chooser')")

    def test_after_a_fight_the_quick_button_asks_for_poison(self):
        self.assertNotIn('poison', self.needs())                           # FIELD-05: not before a fight
        self.fight()
        n = self.needs()['poison']
        self.assertEqual(n['words'], 'Poison your main hand and off hand')
        self.assertTrue(n['quick'])
        self.assertIsNone(n.get('act'))                                    # its press opens the chooser

    def test_the_chooser_asks_hand_by_hand_and_the_poison_goes_on_in_his_click(self):
        self.fight()
        self.press('poison')
        v = self.view()
        self.assertEqual(v['word'], 'main hand')
        self.assertEqual([c['name'] for c in v['choices']], ['Instant Poison', 'Crippling Poison'])
        self.assertEqual(self.armed(1), '/use Instant Poison\n/use 16')    # Q-SEC-18: a secure macro a poison
        self.assertEqual(self.armed(2), '/use Crippling Poison\n/use 16')
        self.s.run("fake.press('ForeverSquirePoison2Button')")
        self.assertEqual(self.s.pyev('fake.secureRuns')[-1]['macrotext'], '/use Crippling Poison\n/use 16')
        self.s.frame(2)
        self.assertEqual(self.view()['putting'], 'Crippling Poison')
        self.s.run('fake.enchant.main = true')
        self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 3420)
        self.s.advance(1)                                                   # FIELD-09: half a second after the cast
        v = self.view()
        self.assertEqual(v['word'], 'off hand')
        self.assertEqual(self.armed(1), '/use Instant Poison\n/use 17')
        self.s.run('fake.enchant.main = false')                             # it wears off: last time's pick is marked
        self.s.run('fake.enchant.off = false')
        self.s.run("NS.bus.publish('Poison chooser.later')")
        self.press('poison')
        v = self.view()
        self.assertEqual(v['word'], 'main hand')
        self.assertTrue(v['choices'][1].get('last'))

    def test_without_a_cast_the_next_hand_is_asked_5_s_later(self):
        self.fight()
        self.press('poison')
        self.s.run("fake.press('ForeverSquirePoison1Button')")
        self.s.run('fake.enchant.main = true')
        self.s.advance(3)
        self.assertEqual(self.view()['word'], 'main hand')
        self.s.advance(3)
        self.assertEqual(self.view()['word'], 'off hand')

    def test_skip_leaves_a_hand_bare_until_the_next_town(self):
        self.fight()
        self.press('poison')
        self.s.run("NS.bus.publish('Poison chooser.skip')")
        self.s.frame(2)
        self.assertEqual(self.view()['word'], 'off hand')
        self.s.run("NS.bus.publish('Poison chooser.skip')")
        self.s.frame(2)
        self.assertIsNone(self.view())
        self.assertNotIn('poison', self.needs())                           # both skipped: nothing asks
        self.assertIsNone(self.armed(1))
        self.s.run('fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = "Stormwind City"')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}; fake.zone = "Elwynn Forest"')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)
        self.fight()
        self.assertEqual(self.needs()['poison']['words'], 'Poison your main hand and off hand')

    def test_pressed_in_a_fight_it_asks_after(self):
        self.fight()
        self.s.run('fake.enterCombat()')
        self.press('poison')
        self.assertIsNone(self.view())
        self.assertTrue(self.chat('Poisons go on after this fight'))
        self.s.run('fake.leaveCombat()')
        self.s.frame(2)
        self.assertEqual(self.view()['word'], 'main hand')

    def test_later_closes_it_and_the_row_stays(self):
        self.fight()
        self.press('poison')
        self.s.run("NS.bus.publish('Poison chooser.later')")
        self.s.frame(2)
        self.assertIsNone(self.view())
        self.assertIn('poison', self.needs())

    def test_no_poison_in_the_bags_is_a_greyed_next_town_row(self):
        self.bags('')
        self.fight()
        n = self.needs()
        self.assertNotIn('poison', n)
        self.assertEqual((n['noPoison']['words'], n['noPoison']['wait']), ('Poisons: none in the bags', 'next town'))


class ChooserWindowTests(Base):
    before = CHOOSER
    ui = True

    def test_the_window_shows_the_hand_and_its_poisons_and_sends_skip(self):
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(2)
        self.press('poison')
        self.s.frame(2)
        self.assertEqual(self.s.pyev("NS.ask('Poison chooser', 'lines')"),
                         ['Your main hand: which poison?', 'Instant Poison', 'Crippling Poison'])
        skip = ("(function() for _, c in ipairs(ForeverSquirePoisons.children) do "
                "if c.text and c.text.text == 'Skip the main hand' then return c end end end)()")
        self.s.run(f'fake.click({skip})')
        self.s.frame(2)
        self.assertEqual(self.s.pyev("NS.ask('Poison chooser', 'lines')")[0], 'Your off hand: which poison?')


if __name__ == '__main__':
    unittest.main()
