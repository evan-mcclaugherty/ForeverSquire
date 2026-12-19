"""Gear (squire/spec/gear.md): held upgrades put on from the Quick button, gear for a later level banked, spares let go,
another character's spare mailed, the spec, a quest reward's gain, gear's minutes, and the house's best piece a slot."""
import unittest

from harness import SquireCase

PLUGS = ['ItemList', 'GearWeights']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
TIDWELL = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
FROST = 'OneForAll = {TalentPointsPerTree = function() return {0, 0, 21} end}'
# {name, link, quality, ilvl, req, type, subtype, stack, equipLoc, texture, sellPrice, classId, subclassId}
ITEMS = """
fake.items[100] = {'Worn Robe', 'l', 1, 10, 5, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 50, 4, 1}
fake.items[101] = {'Silk Robe', 'l', 2, 25, 22, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 900, 4, 1}
fake.items[102] = {'Mageweave Robe', 'l', 2, 32, 26, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 1500, 4, 1}
fake.items[103] = {'Thin Robe', 'l', 1, 8, 4, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 40, 4, 1}
fake.items[104] = {'Linen Robe', 'l', 2, 22, 20, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 600, 4, 1}
fake.items[105] = {'Brocade Robe', 'l', 2, 27, 21, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 800, 4, 1}
fake.stats[104] = {ITEM_MOD_INTELLECT_SHORT = 7, ITEM_MOD_STAMINA_SHORT = 4}
fake.stats[105] = {ITEM_MOD_INTELLECT_SHORT = 16, ITEM_MOD_STAMINA_SHORT = 11}
fake.items[110] = {'Gold Ring', 'l', 2, 20, 15, 'Armor', 'Miscellaneous', 1, 'INVTYPE_FINGER', 0, 300, 4, 0}
fake.items[111] = {'Tin Ring', 'l', 1, 5, 1, 'Armor', 'Miscellaneous', 1, 'INVTYPE_FINGER', 0, 10, 4, 0}
fake.items[112] = {'Silver Ring', 'l', 2, 15, 10, 'Armor', 'Miscellaneous', 1, 'INVTYPE_FINGER', 0, 100, 4, 0}
fake.items[120] = {'Lesser Magic Wand', 'l', 2, 13, 8, 'Weapon', 'Wands', 1, 'INVTYPE_RANGEDRIGHT', 0, 300, 2, 19}
fake.items[130] = {'Red Defias Mask', 'l', 2, 20, 15, 'Armor', 'Cloth', 1, 'INVTYPE_HEAD', 0, 200, 4, 1}
fake.items[131] = {'Cloth Hood', 'l', 2, 20, 15, 'Armor', 'Cloth', 1, 'INVTYPE_HEAD', 0, 200, 4, 1}
fake.items[132] = {'Flying Tiger Goggles', 'l', 2, 25, 18, 'Armor', 'Cloth', 1, 'INVTYPE_HEAD', 0, 500, 4, 1}
fake.stats[100] = {ITEM_MOD_INTELLECT_SHORT = 2}
fake.stats[101] = {ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_STAMINA_SHORT = 5}
fake.stats[102] = {ITEM_MOD_INTELLECT_SHORT = 12, ITEM_MOD_STAMINA_SHORT = 8}
fake.stats[103] = {ITEM_MOD_INTELLECT_SHORT = 1}
fake.stats[110] = {ITEM_MOD_INTELLECT_SHORT = 6}
fake.stats[111] = {ITEM_MOD_INTELLECT_SHORT = 1}
fake.stats[112] = {ITEM_MOD_INTELLECT_SHORT = 3}
fake.stats[120] = {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 11.3}
fake.stats[130] = {ITEM_MOD_INTELLECT_SHORT = 9}
fake.stats[131] = {ITEM_MOD_INTELLECT_SHORT = 4}
fake.stats[132] = {ITEM_MOD_INTELLECT_SHORT = 10}
fake.itemTips[130] = {'Classes: Rogue'}
fake.itemTips[132] = {'Requires Engineering (100)'}
fake.skillLines = {{'Engineering', 46, 75}}
"""


class Base(SquireCase):
    before = ''
    where = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'
    plugs = PLUGS

    def setUp(self):
        self.s = self.make(plugs=self.plugs)
        self.s.run(self.where)
        self.s.run(ITEMS)
        self.s.run(self.before)
        self.s.login()
        self.s.advance(5)
        self.s.frame(3)

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')")}

    def needs(self, owner='Gear'):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == owner}

    def claims(self, key=None):
        arg = f"'{key}'" if key else 'nil'
        return {c['item']: c for c in self.s.pyev(f"NS.ask('Gear', 'claims', {arg})") or []}


HUNTER_ITEMS = """
fake.me.class = {'Hunter', 'HUNTER', 3}; fake.me.level = 24
fake.items[140] = {'Iron Star', 'l', 2, 24, 19, 'Weapon', 'Thrown', 1, 'INVTYPE_THROWN', 0, 2531, 2, 16}
fake.items[141] = {"Merrick's Bow", 'l', 2, 18, 13, 'Weapon', 'Bows', 1, 'INVTYPE_RANGED', 0, 500, 2, 2}
fake.stats[140] = {ITEM_MOD_AGILITY_SHORT = 3, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 12.5}
fake.stats[141] = {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 6}
"""


GUN = """
fake.items[142] = {'Hunting Rifle', 'l', 2, 22, 17, 'Weapon', 'Guns', 1, 'INVTYPE_RANGEDRIGHT', 0, 600, 2, 3}
fake.items[2515] = {'Sharp Arrow', 'l', 1, 15, 10, 'Projectile', 'Arrow', 200, 'INVTYPE_AMMO', 0, 1, 6, 2}
fake.items[2519] = {'Heavy Shot', 'l', 1, 15, 10, 'Projectile', 'Bullet', 200, 'INVTYPE_AMMO', 0, 1, 6, 3}
fake.stats[142] = {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 9}
"""


class GunWaitsForAmmoTests(Base):
    # FIGHT-15a (12-12): Lenna out questing with an upgrade gun and arrows only, its Put on asked again and again:
    # "probably should wait for ammo"
    before = FROST + '; ' + HUNTER_ITEMS + GUN + '; fake.equip = {[18] = {id = 141}, [0] = {id = 2515, count = 200}}'

    def stock(self):
        return [str(s['item']) for s in self.s.pyev("NS.ask('Hunter', 'stock')") or []]

    def test_the_gun_waits_for_shot_and_shot_is_what_is_bought(self):
        self.bags('[1] = {id = 142, count = 1}, [2] = {id = 2515, count = 200}')
        self.assertNotIn('puton', self.needs())
        self.assertEqual(self.claims()['142']['where'], 'bags')                     # kept for later, never sold
        self.assertEqual(self.stock(), ['2519'])                                   # Heavy Shot, no more arrows
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        self.assertNotIn(18, [a[2] for a in self.s.pyev('fake.acts') or [] if a[0] == 'equip'])
        self.bags('[1] = {id = 142, count = 1}, [2] = {id = 2515, count = 200}, [3] = {id = 2519, count = 200}')
        self.assertEqual(self.needs()['puton']['words'], 'Put on Hunting Rifle')
        self.assertEqual(self.stock(), ['2519'])                                   # still the gun's, until it is on

    def test_with_the_bow_out_of_arrows_the_gun_goes_on(self):
        self.bags('[1] = {id = 142, count = 1}')
        self.assertEqual(self.needs()['puton']['words'], 'Put on Hunting Rifle')


class ListReadTests(Base):                                                        # OTHER-11y (12-03)
    def test_what_the_item_list_calls_no_gear_is_never_loaded(self):
        # "why is ironforge so bad?": 964 items asked of the game by Gear, 285 of them no gear by the item list
        self.s.run("C_Item.IsItemDataCachedByID = function() return false end; ASKED = {}; local og = GetItemInfo; GetItemInfo = function(x, ...) ASKED[#ASKED + 1] = tostring(x); return og(x, ...) end; local oc = C_Item.GetItemInfo; if oc then C_Item.GetItemInfo = function(x, ...) ASKED[#ASKED + 1] = tostring(x); return oc(x, ...) end end; local orq = C_Item.RequestLoadItemDataByID; C_Item.RequestLoadItemDataByID = function(x, ...) ASKED[#ASKED + 1] = tostring(x); if orq then return orq(x, ...) end end")
        inf = self.s.pyev("(function() for m in NS.each() do if m.name == 'Gear' then return m.info('2589') end end end)()")
        self.assertEqual((inf['class'], inf['name']), (7, 'Linen Cloth'))                 # the list's row
        self.assertNotIn('2589', self.s.pyev('ASKED') or [])
        self.s.pyev("(function() for m in NS.each() do if m.name == 'Gear' then return m.info('2580') end end end)()")
        self.assertIn('2580', self.s.pyev('ASKED') or [])                                 # gear: the game's (Reinforced Linen Cape)


class HunterThrownTests(Base):
    # GEAR-06a (12-02): "none of my spells work with this thrown weapon. it says requires a ranged weapon": Farstride wore
    # an Iron Star with Merrick's Bow in his bags
    before = FROST + '; ' + HUNTER_ITEMS + '; fake.equip = {[18] = {id = 140}}'

    def test_a_worn_thrown_counts_as_nothing_and_the_held_bow_goes_on(self):
        self.bags('[1] = {id = 141, count = 1}')
        self.assertEqual(self.needs()['puton']['words'], "Put on Merrick's Bow")

    def test_a_thrown_is_never_a_hunters_pick(self):
        self.s.run('fake.equip = {[18] = {id = 141}}')
        self.s.fire('PLAYER_EQUIPMENT_CHANGED', 18)
        self.bags('[1] = {id = 140, count = 1}')
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn('puton', self.needs())
        self.assertNotEqual(self.fates().get('140', {}).get('fate'), 'wear')


STAVES = """
fake.items[150] = {'Worn Dagger', 'l', 1, 10, 5, 'Weapon', 'Daggers', 1, 'INVTYPE_WEAPON', 0, 50, 2, 15}
fake.items[151] = {'Sturdy Quarterstaff', 'l', 2, 18, 8, 'Weapon', 'Staves', 1, 'INVTYPE_2HWEAPON', 0, 631, 2, 10}
fake.items[152] = {'Cracked Staff', 'l', 0, 5, 1, 'Weapon', 'Staves', 1, 'INVTYPE_2HWEAPON', 0, 5, 2, 10}
fake.items[153] = {'Tome of Lore', 'l', 2, 20, 10, 'Armor', 'Miscellaneous', 1, 'INVTYPE_HOLDABLE', 0, 200, 4, 0}
fake.stats[150] = {ITEM_MOD_INTELLECT_SHORT = 2, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 4.4}
fake.stats[151] = {ITEM_MOD_INTELLECT_SHORT = 9, ITEM_MOD_STAMINA_SHORT = 6, ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 6.8}
fake.stats[152] = {ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1}
fake.stats[153] = {ITEM_MOD_INTELLECT_SHORT = 12, ITEM_MOD_STAMINA_SHORT = 8}
"""


class CasterFormTests(Base):
    # GEAR-16a (12-05, "how long have i been sitting on this!!?!?!?!??!? massive upgrade why not equip?": Brightwell, a
    # Shadow priest with a Solid Metal Club on, held a Sturdy Quarterstaff of Healing filed for the bank): a caster weighs
    # a staff against the one-hander (and off hand) it wears
    before = FROST + '; ' + STAVES + '; fake.equip = {[16] = {id = 150}}'

    def test_a_held_staff_beats_the_one_hander_worn(self):
        self.bags('[1] = {id = 151, count = 1}')
        n = self.needs()['puton']
        self.assertEqual(n['words'], 'Put on Sturdy Quarterstaff')
        self.assertTrue(n['why'].startswith('Upgrade for your main hand'), n['why'])
        self.assertEqual(self.fates()['151']['fate'], 'wear')
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        self.assertIn(('equip', 151, 16), [tuple(a) for a in self.s.pyev('fake.acts')])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_weaker_staff_leaves_the_one_hander_on(self):
        self.bags('[1] = {id = 152, count = 1}')
        self.assertNotIn('puton', self.needs())
        self.assertNotEqual(self.fates().get('152', {}).get('fate'), 'wear')

    def test_the_staff_worn_stays_against_a_weaker_pair(self):
        self.s.run('fake.equip = {[16] = {id = 151}}')
        self.s.fire('PLAYER_EQUIPMENT_CHANGED', 16)
        self.bags('[1] = {id = 150, count = 1}')
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn('puton', self.needs())

    def test_a_better_pair_replaces_the_staff(self):
        self.s.run('fake.equip = {[16] = {id = 152}}')
        self.s.fire('PLAYER_EQUIPMENT_CHANGED', 16)
        self.bags('[1] = {id = 150, count = 1}, [2] = {id = 153, count = 1}')
        self.s.advance(2)
        self.s.frame(3)
        self.assertIn(self.needs()['puton']['words'], ('Put on Worn Dagger', 'Put on Tome of Lore'))
        self.assertEqual(self.fates()['150']['fate'], 'wear')
        self.assertEqual(self.fates()['153']['fate'], 'wear')


class PutOnTests(Base):
    before = FROST + '; fake.equip = {[5] = {id = 100}, [11] = {id = 110}, [12] = {id = 111}}'

    def test_a_better_piece_held_goes_on_from_the_quick_button(self):
        self.bags('[1] = {id = 101, count = 1}')
        n = self.needs()['puton']
        self.assertEqual(n['words'], 'Put on Silk Robe')
        self.assertTrue(n['quick'])
        self.assertEqual(self.fates()['101']['fate'], 'wear')                  # kept in the bags to be put on
        self.assertEqual(set(self.claims()['101']['never']), {'sell', 'mail', 'destroy'})
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        self.assertIn(('equip', 101, 5), [tuple(a) for a in self.s.pyev('fake.acts')])
        self.assertEqual(self.s.ev('fake.equip[5].id'), 101)
        self.assertTrue(any('Put on Silk Robe' in c for c in self.s.pyev('fake.chat')))

    def test_a_ring_replaces_the_weaker_ring(self):
        self.bags('[1] = {id = 112, count = 1}')
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        self.assertIn(('equip', 112, 12), [tuple(a) for a in self.s.pyev('fake.acts')])   # Q-ITEM-21: not over the gold one

    def test_a_wand_goes_on_before_any_other_piece(self):
        self.bags('[1] = {id = 101, count = 1}, [2] = {id = 120, count = 1}')
        self.assertEqual(self.needs()['puton']['words'], 'Put on Lesser Magic Wand')    # GEAR-17a

    def test_never_in_a_fight(self):
        self.bags('[1] = {id = 101, count = 1}')
        self.s.run('fake.enterCombat()')
        self.assertEqual(self.needs()['puton']['wait'], 'After the fight')

    def test_the_press_answers_the_bind_box_for_that_piece(self):
        self.s.run('fake.bindOnEquip[101] = true')
        self.bags('[1] = {id = 101, count = 1}')
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        acts = [tuple(a) for a in self.s.pyev('fake.acts')]
        self.assertIn(('equipPending', 5), acts)                               # UI-10: his press is the answer
        self.assertEqual(self.s.ev('fake.equip[5].id'), 101)
        self.assertFalse(self.s.ev('StaticPopup1.shown'))
        self.assertTrue(any('bound to you now' in c for c in self.s.pyev('fake.chat')))
        trace = ' '.join(self.s.pyev("NS.ask('Gear', 'debug').bindTrace"))
        self.assertIn('box shown', trace)                                      # UI-10a: the box's life for Send debug
        self.assertIn('answered', trace)
        self.assertIn('box hidden', trace)

    def test_an_answer_the_game_did_not_take_leaves_the_box_and_never_a_piece_in_hand(self):
        # UI-10b (11-30 later: "equipping items now make my spell bars look like this and it doesn't actually equip it")
        self.s.run('fake.bindOnEquip[101] = true; EquipPendingItem = function(slot) fake.acts[#fake.acts + 1] = '
                   "{'refused', slot} end")
        self.bags('[1] = {id = 101, count = 1}')
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        self.assertTrue(self.s.ev('StaticPopup1.shown'))                       # his Okay is still there
        chat = ' '.join(self.s.pyev('fake.chat'))
        self.assertNotIn('bound to you now', chat)
        self.assertIn('click Okay', chat)
        self.s.run("StaticPopup_Hide('EQUIP_BIND')")                         # he closes it, the piece still in hand
        self.s.advance(2)
        self.assertIsNone(self.s.ev('fake.cursor'))                           # back in its bag: no empty bar grid
        self.assertTrue(any('did not go on' in c for c in self.s.pyev('fake.chat')))

    def test_in_the_gamepad_style_the_box_waits_for_his_answer(self):
        self.s.run('fake.style = 1; fake.bindOnEquip[101] = true')             # OTHER-14f
        self.bags('[1] = {id = 101, count = 1}')
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'puton')")
        self.assertIsNotNone(self.s.ev('fake.cursor'))                        # Q-ITEM-28a: left on the cursor for the box
        self.assertTrue(self.s.ev('StaticPopup1.shown'))
        self.assertTrue(any('binds to you' in c for c in self.s.pyev('fake.chat')))
        self.assertTrue(self.s.ev("NS.ask('Gear', 'moving')"))                 # UI-10a: no bag sort meanwhile


class QuietTests(Base):                                                          # OTHER-11h (12-01)
    # his Stormwind visit: 'Gear.changed' 42 times in five minutes as house items loaded, each one making every
    # module's claims again
    def test_nothing_changed_says_nothing(self):
        self.s.advance(3)
        before = self.s.ev("NS.bus.counts['Gear.changed'] or 0")
        for _ in range(3):
            self.s.fire('PLAYER_EQUIPMENT_CHANGED', 1)              # worn the same: weighed again, the same claims
            self.s.advance(2)
        self.assertEqual(self.s.ev("NS.bus.counts['Gear.changed'] or 0"), before)


class FateTests(Base):
    before = FROST + '; fake.equip = {[5] = {id = 101}, [1] = {id = 131}}'

    def test_a_piece_for_a_later_level_waits_in_the_bank(self):
        self.bags('[1] = {id = 102, count = 1}')
        c = self.claims()['102']
        self.assertEqual(c['where'], 'bank')                                   # BANK-21
        self.assertEqual(self.fates()['102']['fate'], 'bank')

    def test_a_worse_piece_is_a_spare_and_goes_its_way_out(self):
        self.bags('[1] = {id = 103, count = 1}, [2] = {id = 100, count = 1, bound = true}')
        f = self.fates()
        self.assertNotIn('103', self.claims())
        self.assertNotEqual(f['103']['fate'], 'wait')
        self.assertTrue(f['103'].get('free'))                                  # Selling's to decide (BAG-02)
        self.assertEqual(f['100']['fate'], 'vendor')                           # bound: a vendor takes it (SELL-06)

    def test_another_class_piece_is_never_his(self):
        self.bags('[1] = {id = 130, count = 1}')
        self.assertNotIn('130', self.claims())                                 # GEAR-05b: "Classes: Rogue"
        self.assertTrue(self.s.ev("NS.ask('Gear', 'spare', '130')"))

    def test_a_piece_his_profession_does_not_reach_yet_is_kept_for_later(self):
        self.bags('[1] = {id = 132, count = 1}')
        c = self.claims()['132']
        self.assertEqual(c['where'], 'bank')                                   # GEAR-05c: Engineering 46 of 100
        self.assertIn('Engineering 100', c['why'])

    def test_a_reward_is_weighed_against_what_he_wears(self):
        self.assertGreater(self.s.ev("NS.ask('Gear', 'rewardGain', 'item:101')"), -1)
        better = self.s.ev("NS.ask('Gear', 'rewardGain', 'item:130')")     # another class's: not his
        self.assertIsNone(better)
        robe = self.s.ev("NS.ask('Gear', 'rewardGain', 'item:103')")
        self.assertLess(robe, 0)                                               # a downgrade gains nothing

    def test_a_class_quests_rare_piece_fits_his_spec_only_when_it_beats_what_he_wears(self):   # QUEST-29g (12-04)
        self.assertEqual(self.s.pyev("NS.ask('Gear', 'spec')")['mode'], 'value')
        self.assertTrue(self.s.ev("NS.ask('Gear', 'fitsMe', 105)"))                   # beats the robe he wears
        self.assertFalse(self.s.ev("NS.ask('Gear', 'fitsMe', 101)"))                  # the one he wears
        self.assertFalse(self.s.ev("NS.ask('Gear', 'fitsMe', 103)"))                  # a downgrade
        self.assertFalse(self.s.ev("NS.ask('Gear', 'fitsMe', 130)"))                  # a rogue's


class NoProfessionTests(Base):                                                    # GEAR-05d (12-14)
    before = FROST + "; fake.equip = {[5] = {id = 101}, [1] = {id = 131}}; fake.skillLines = {}"

    def test_goggles_asking_engineering_are_never_his_without_engineering(self):
        self.bags('[1] = {id = 132, count = 1}')
        self.assertNotIn('puton', self.needs())                                # Grimsby: no profession read at all
        c = self.claims().get('132')
        self.assertFalse(c and c.get('where') in ('wear', 'bank'), c)
        self.assertNotEqual(self.fates().get('132', {}).get('fate'), 'wear')


class SpecTests(Base):
    def test_no_talents_and_no_pick_asks_for_a_spec_and_buys_nothing(self):
        spec = self.s.pyev("NS.ask('Gear', 'spec')")
        self.assertFalse(spec['known'])
        self.assertIn('spec', self.needs())
        self.assertEqual(self.needs()['spec']['urgency'], 'someday')

    def test_the_settings_pick_wins(self):
        self.s.run("FS_ok = NS.setSetting('Gear', 'spec', 2)")
        self.s.frame(3)
        spec = self.s.pyev("NS.ask('Gear', 'spec')")
        self.assertEqual((spec['name'], spec['picked'], spec['known']), ('Fire', True, True))
        self.assertNotIn('spec', self.needs())


class SpecFromTalents(Base):
    before = FROST

    def test_the_tree_with_the_most_points(self):
        spec = self.s.pyev("NS.ask('Gear', 'spec')")
        self.assertEqual((spec['name'], spec['picked'], spec['known'], spec['mode']), ('Frost', False, True, 'value'))


class MailTests(Base):
    before = FROST + '; fake.equip = {[5] = {id = 100}}'

    def test_another_characters_spare_is_mailed_to_the_one_it_fits(self):
        self.s.run("NS.saved.db().modules.Characters.chars['%s'] = {name = 'Corwin Tidwell', level = 26, class = 'PALADIN', "
                   "side = 'A', equipped = {}, bags = {[0] = {size = 16, items = {[1] = {item = '101', count = 1}}}}}" % TIDWELL)
        self.s.run("NS.bus.publish('Characters.bags')")                     # another character's record came in
        self.s.frame(3)
        st = {e['item']: e for e in self.s.pyev("NS.ask('Gear', 'stock')")}
        self.assertEqual(st['101']['get'], ['mail'])                           # MAIL-09: my upgrade, his bags
        held = self.claims(TIDWELL)['101']
        self.assertEqual((held['count'], held['where']), (0, 'bags'))          # kept from sale, free to mail
        self.assertIn('bank', held['never'])


class MinutesTests(Base):
    before = FROST

    def test_minutes_saved_are_the_fighting_share_of_two_levels(self):
        played = self.s.ev("NS.ask('Pace', 'played')")
        self.s.run("local s = NS.saved.db().modules.Gear.chars['%s']; s.rate = 6000; "
                   "s.fights = {{p = %d - 3000, d = 600}, {p = %d, d = 300}}" % (self.s.ev('NS.game.me()'), played, played))
        # 28,400 + 29,400 + 29,400 xp at 6,000 an hour: 872 minutes; a quarter of the time fighting; nothing worn
        self.assertAlmostEqual(self.s.ev("NS.ask('Gear', 'minutes', 10)"), 218.0, places=3)
        # a piece for level 25 is worn only for that level
        self.assertAlmostEqual(self.s.ev("NS.ask('Gear', 'minutes', 10, 25)"), 29400 / 6000 * 60 * 0.25, places=3)


class HouseTests(Base):
    before = FROST + '; fake.equip = {[5] = {id = 100}}'
    plugs = PLUGS + ['PriceData']
    prices = "{['101'] = {3000, 3000, 3000, 1, 0, 22, 25, 2, 4}, ['103'] = {500, 500, 500, 1, 0, 4, 8, 1, 4}}"

    def setUp(self):
        super().setUp()
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'last', 'qty', 'at', 'lvl', 'ilvl', 'q', 'cls'}, "
                   "markets = {['%s'] = %s}}" % (MARKET, self.prices.replace(', 0, ', ', %d, ' % self.s.ev('time()'))))
        self.s.run("NS.dataStamps = NS.dataStamps or {}; NS.dataStamps['PriceData.lua'] = 'test feed'")
        self.s.run("NS.bus.publish('Characters.equipped')")                  # the pass runs again with the feed (OTHER-11k)
        self.s.advance(2)
        self.s.frame(3)

    def buys(self):
        return {b['item']: b for b in self.s.pyev("NS.ask('Gear', 'houseBuys')") or []}

    def test_the_best_piece_for_a_slot_with_its_share_of_the_gold(self):
        b = self.buys()['101']
        spendable = self.s.ev("NS.ask('Gold', 'spendable')")
        self.assertEqual(b['maxUnit'], spendable // 2)       # his robe is 5+ levels under him: half, not a quarter (GEAR-22b)
        self.assertEqual((b['count'], b['urgency']), (1, 'soon'))
        self.assertIn('Gear for your level', b['why'])
        self.assertNotIn('103', self.buys())                                   # no upgrade over what he wears

    def test_never_bought_twice(self):
        self.s.run("NS.bus.publish('Buying.bought', {item = '101', n = 1, by = 'Gear', want = 'Gear:101'})")
        self.s.frame(3)
        self.assertNotIn('101', self.buys())                                   # GEAR-29: the slot rests
        rec = self.s.pyev("NS.saved.db().modules.Gear.chars['%s'].bought['101']" % self.s.ev('NS.game.me()'))
        self.assertEqual(rec['slots'], [5])

    def test_a_held_piece_covers_its_slot(self):
        self.bags('[1] = {id = 101, count = 1}')
        self.assertEqual(self.buys(), {})                                      # GEAR-28


class UnloadedFeedTests(HouseTests):
    """GEAR-22c (11-30, his town entry: ~3,700 auction items the feed could not name were loaded in 15 seconds): the house
    pass reads what it can without the client loading anything; the feed's unnamed rows ask for nothing."""
    prices = ("{['101'] = {3000, 3000, 3000, 1, 0, 22, 25, 2, 4}, "
              + ", ".join("['%d'] = {900, 900, 900, 1, 0, false, false, false, false}" % i for i in range(250001, 250041))
              + "}")

    def test_the_unnamed_rows_load_nothing(self):
        asked = self.s.pyev("fake.itemAsks") or []
        self.assertEqual([i for i in asked if i > 250000], [])
        self.assertIn('101', self.buys())                                      # the named piece is still found


class HouseThresholds(HouseTests):
    before = FROST + '; fake.equip = {[5] = {id = 104}}'
    prices = "{['101'] = {3000, 3000, 3000, 1, 0, 22, 25, 2, 4}, ['105'] = {4000, 4000, 4000, 1, 0, 21, 27, 2, 4}}"

    def test_the_best_piece_for_a_slot_with_its_share_of_the_gold(self):
        b = self.buys()
        self.assertNotIn('101', b)                                             # under 50% over his Linen Robe (GEAR-02)
        self.assertEqual(b['105']['maxUnit'], self.s.ev("NS.ask('Gold', 'spendable')") // 4)   # a quarter
        self.assertGreater(b['105']['minutes'], -1)

    def test_never_bought_twice(self):
        pass

    def test_a_held_piece_covers_its_slot(self):
        pass


class NoSpecNoBuys(HouseTests):
    before = 'fake.equip = {[5] = {id = 100}}'

    def test_the_best_piece_for_a_slot_with_its_share_of_the_gold(self):
        self.assertEqual(self.buys(), {})                                      # GEAR-09a: no talents, no pick

    def test_never_bought_twice(self):
        pass

    def test_a_held_piece_covers_its_slot(self):
        pass


if __name__ == '__main__':
    unittest.main()
