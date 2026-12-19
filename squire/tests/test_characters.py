"""Step 7 (squire/spec/characters.md): what each character holds and knows, its switches, and the class modules' claims,
stock and rows."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']


class Base(SquireCase):
    before = ''

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')                 # out in Elwynn, no town
        self.s.run(self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def needs(self):
        return {n['key']: n['need'] for n in (self.s.pyev('NS.needs.list()') or [])}


class HoldingsTests(Base):
    before = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 6948, count = 1}, [2] = {id = 2288, count = 15}}}, "
              "[1] = {size = 10, items = {[1] = {id = 2288, count = 5}}}, [5] = {size = 12, items = {}}}; "
              "fake.equip = {[16] = {id = 25}, [0] = {id = 2512, count = 200}}; "
              "fake.book = {{'Conjure Water', 'Rank 2', 5505}, {'Frostbolt', 'Rank 1', 116}}; "
              "fake.skillLines = {{'Cooking', 45, 75}}")

    def test_bags_gear_spells_and_skills_are_read(self):
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2288, 'bags')"), 20)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'free')"), 16 - 2 + 10 - 1)          # the reagent bag is not counted
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2512, 'worn')"), 200)
        self.assertTrue(self.s.ev("NS.ask('Characters', 'knows', 'Conjure Water')"))
        self.assertEqual(self.s.ev("NS.ask('Characters', 'skill', 'Cooking')"), (45, 75))

    def test_whether_the_game_lets_a_profession_be_unlearned_is_kept(self):
        """OTHER-22 (12-05: "you can't unlearn cooking and fishing ever? there's no way at all?"): the skill list's own
        flag, kept with the rank."""
        self.s.run("fake.skillLines = {{'Cooking', 45, 75, false}, {'Fishing', 10, 75, true}, {'First Aid', 5, 75}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)
        self.s.frame(3)
        skills = self.s.pyev("NS.ask('Characters', 'me').skills")
        self.assertIs(skills['Cooking']['unlearn'], False)
        self.assertIs(skills['Fishing']['unlearn'], True)
        self.assertNotIn('unlearn', skills['First Aid'])                     # the game said nothing
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_bag_change_is_read_a_frame_later(self):
        self.s.run("fake.bags[0].items[3] = {id = 2288, count = 4}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2288, 'bags')"), 24)

    def test_the_bank_is_read_only_while_it_is_open(self):
        self.s.run("fake.bank = {[-1] = {size = 28, items = {[1] = {id = 2288, count = 7}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2288, 'bank')"), 0)
        self.s.run('fake.windows.bank = true')
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2288, 'bank')"), 7)
        self.s.run('fake.windows.bank = false')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.run("fake.bank = {}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2288, 'bank')"), 7)          # as last seen

    def test_resting_is_each_characters_own_switch(self):
        self.s.run("NS.setSetting('Characters', 'resting', true)")
        self.assertTrue(self.s.ev("NS.ask('Characters', 'resting')"))
        self.assertTrue(self.s.ev("NS.ask('Characters', 'resting', NS.game.me())"))
        self.assertFalse(self.s.ev("NS.ask('Characters', 'resting', 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE')"))


class WornGearTests(Base):
    """OTHER-11k (12-01, his hunter's Duskwood ride: every arrow shot said the worn gear changed and Gear planned all his
    gear again): the worn gear is kept at every read, said only when what is worn changes or whether it needs repair."""
    before = ("fake.equip = {[16] = {id = 25, dur = 40, durMax = 40}, [0] = {id = 2512, count = 200}}; "
              "GetInventoryItemDurability = function(slot) local e = fake.equip[slot]; "
              "if e and e.dur then return e.dur, e.durMax end end")

    def said(self):
        return self.s.ev("NS.bus.counts['Characters.equipped'] or 0")

    def read(self, event='UNIT_INVENTORY_CHANGED'):
        self.s.fire(event, 'player')
        self.s.advance(1)
        self.s.frame(2)

    def test_arrows_shot_and_wear_are_kept_quietly(self):
        n = self.said()
        self.s.run('fake.equip[0].count = 150')                                   # arrows shot
        self.read()
        self.assertEqual(self.said(), n)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2512, 'worn')"), 150)        # kept all the same
        self.s.run('fake.equip[16].dur = 39')                                    # now it needs a repair (Vendor's)
        self.read('UPDATE_INVENTORY_DURABILITY')
        self.assertEqual(self.said(), n + 1)
        self.s.run('fake.equip[16].dur = 30')                                    # still worn: nothing new
        self.read('UPDATE_INVENTORY_DURABILITY')
        self.assertEqual(self.said(), n + 1)
        self.s.run('fake.equip[0] = {id = 3030, count = 200}')                   # other ammo in the slot (Hunter's)
        self.read()
        self.assertEqual(self.said(), n + 2)
        self.s.run('fake.equip[16] = {id = 26}')                                  # another weapon
        self.read('PLAYER_EQUIPMENT_CHANGED')
        self.assertEqual(self.said(), n + 3)


class BagReadTests(Base):
    """OTHER-11n (12-02, "continue on"): a bag read keeps what did not change (a slot's record, a whole bag), and only the
    bags that changed are compared; a new kind is one he held none of in any bag (OTHER-11m)."""
    before = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2589, count = 10}, [2] = {id = 2512, count = 200}}}, "
              "[1] = {size = 10, items = {[1] = {id = 2592, count = 5}}}}")

    def read(self, code):
        self.s.run(code)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        return self.s.pyev("NS.ask('Characters', 'bagsChanged')") or {}

    def test_an_unchanged_bag_is_the_last_reads_own(self):
        self.s.run("B0, B1 = NS.saved.db().modules.Characters.chars[NS.game.me()].bags[0], "
                   "NS.saved.db().modules.Characters.chars[NS.game.me()].bags[1]")
        ch = self.read('fake.bags[0].items[2].count = 199')                           # an arrow shot
        self.assertTrue(ch.get('2512'))
        self.assertFalse(ch.get('kinds'))
        self.assertTrue(self.s.ev("NS.saved.db().modules.Characters.chars[NS.game.me()].bags[1] == B1"))
        self.assertFalse(self.s.ev("NS.saved.db().modules.Characters.chars[NS.game.me()].bags[0] == B0"))
        self.assertTrue(self.s.ev("NS.saved.db().modules.Characters.chars[NS.game.me()].bags[0].items[1] == B0.items[1]"))
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 2512, 'bags')"), 199)

    def test_a_new_kind_is_one_he_held_none_of_anywhere(self):
        k = self.s.ev("NS.ask('Characters', 'bagKinds')")
        ch = self.read('fake.bags[1].items[2] = {id = 2589, count = 3}')               # linen, held in bag 0 already
        self.assertTrue(ch.get('2589'))
        self.assertFalse(ch.get('kinds'))
        self.assertEqual(self.s.ev("NS.ask('Characters', 'bagKinds')"), k)
        ch = self.read('fake.bags[1].items[3] = {id = 4306, count = 1}')               # silk: new to him
        self.assertTrue(ch.get('kinds'))
        ch = self.read('fake.bags[1].items[1] = nil')                                   # the last wool gone
        self.assertTrue(ch.get('kinds'))
        self.assertEqual(self.s.ev("NS.ask('Characters', 'bagKinds')"), k + 2)


# Ashgrove away 10 h at an inn with 1.5 bars (Classic's cap), the inn's growth measured 0.625% of a bar an hour
ASHGROVE = '''
for m in NS.each() do if m.name == 'Characters' then
    m:charsSaved()['Ashgrove-Forever'] = {name = 'Ashgrove', key = 'Ashgrove-Forever', level = 25, xpMax = 34000, rested = 51000,
        restAt = time() - 36000, inRest = true, class = 'SHAMAN'}
    m:saved().restRates = {inn = {0.00625}, out = {0.0015}}
end end
'''
LEFT_SINCE = "for m in NS.each() do if m.name == 'Characters' then m.WELL_RESTED_SINCE = 0 end end"
SEEN_STOP = "for m in NS.each() do if m.name == 'Characters' then m:saved().restAway = {cap = 'base', at = 0} end end"


class WellRestedTests(Base):
    """QUEST-12f (12-05: "now i also have this, can we account for this when we calculate rested eperience for characters
    and how much they have?"): Well Rested from his Settings switch (Forever shows no legacy perk to an addon): logged in
    the cap is 20% higher (1.8 bars); a pool left before the perk stops at Classic's 1.5 away (Ashgrove came back from 37 h
    at an inn with 1.5, 12-05), one left since grows to 1.8 unless one was seen stopping at 1.5; growth 20% faster."""

    def rest(self):
        return self.s.pyev("NS.ask('Characters', 'debug').rest")

    def ashgrove(self):
        return self.s.pyev("NS.ask('Characters', 'restedNow', 'Ashgrove-Forever')")

    def test_his_switch_says_he_has_it(self):
        r = self.rest()
        self.assertAlmostEqual(r['wellRested']['faster'], 0.2)
        self.assertAlmostEqual(r['capAway'], 1.8)
        self.assertAlmostEqual(r['capIn'], 1.8)
        self.s.run("NS.setSetting('Characters', 'wellRested', false)")
        r = self.rest()
        self.assertIsNone(r.get('wellRested'))
        self.assertAlmostEqual(r['capIn'], 1.5)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_pool_left_before_the_perk_stops_at_classics_cap(self):
        self.s.run(ASHGROVE)
        r = self.ashgrove()
        self.assertAlmostEqual(r['cap'], 1.5)
        self.assertAlmostEqual(r['share'], 1.5)                               # full: play it
        self.assertIsNone(r.get('fullIn'))
        self.assertTrue(r['perk'])

    def test_a_pool_left_since_grows_faster_to_the_higher_cap(self):
        self.s.run(ASHGROVE)
        self.s.run(LEFT_SINCE)
        r = self.ashgrove()
        self.assertAlmostEqual(r['cap'], 1.8)
        self.assertAlmostEqual(r['share'], 1.5 + 0.0075 * 10, places=3)      # 0.625% an hour, 20% faster, 10 h
        self.assertAlmostEqual(r['fullIn'], (1.8 - 1.575) / 0.0075, places=0)  # about 30 h
        self.assertTrue(r['measured'])

    def test_one_left_since_seen_stopping_at_classics_cap_brings_it_back(self):
        self.s.run(ASHGROVE)
        self.s.run(LEFT_SINCE)
        self.s.run(SEEN_STOP)
        r = self.ashgrove()
        self.assertAlmostEqual(r['cap'], 1.5)
        self.assertAlmostEqual(r['share'], 1.5)

    def test_without_the_perk_growth_is_as_measured(self):
        self.s.run(ASHGROVE)
        self.s.run("for m in NS.each() do if m.name == 'Characters' then m:charsSaved()['Ashgrove-Forever'].rested = 40800 end end")
        self.assertAlmostEqual(self.ashgrove()['share'], 1.2 + 0.0075 * 10, places=3)
        self.s.run("NS.setSetting('Characters', 'wellRested', false)")
        r = self.ashgrove()
        self.assertAlmostEqual(r['share'], 1.2 + 0.00625 * 10, places=3)
        self.assertIsNone(r.get('perk'))


class RestMeasureTests(Base):
    """QUEST-12b: across a logout the pool's growth is measured, a share of its bar an hour, resting or out."""

    def test_a_growth_is_measured_across_a_logout(self):
        self.s.run('fake.me.rested = 10000; fake.resting = true')
        self.s.fire('PLAYER_UPDATE_RESTING')
        self.s.fire('PLAYER_LOGOUT')
        # ten hours later (the kept read moved back), 0.625% of a 29,400 bar an hour grew
        self.s.run("for m in NS.each() do if m.name == 'Characters' then local s = m:charSaved(); s.restAt = s.restAt - 36000 end end")
        self.s.run('fake.me.rested = 10000 + 29400 * 0.00625 * 10')
        self.s.fire('PLAYER_ENTERING_WORLD', True, False)
        rest = self.s.pyev("NS.ask('Characters', 'debug').rest")
        self.assertAlmostEqual(rest['inn'], 0.00625, places=5)
        self.assertEqual(len(rest['measured']['inn']), 1)
        self.assertIsNone(rest['measured'].get('out'))
        self.assertTrue(rest['inRest'])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def away(self, before, after, hours):
        self.s.run('for m in NS.each() do if m.name == "Characters" then m.WELL_RESTED_SINCE = 0; '
                   'm:saved().restRates = {inn = {0.00625}} end end')
        self.s.run('fake.me.rested = 29400 * %s; fake.resting = true' % before)
        self.s.fire('PLAYER_UPDATE_RESTING')
        self.s.fire('PLAYER_LOGOUT')
        self.s.run("for m in NS.each() do if m.name == 'Characters' then local s = m:charSaved(); s.restAt = s.restAt - %d end end"
                   % (hours * 3600))
        self.s.run('fake.me.rested = 29400 * %s' % after)
        self.s.fire('PLAYER_ENTERING_WORLD', True, False)
        return self.s.pyev("NS.ask('Characters', 'debug').rest")

    def test_a_pool_back_past_classics_cap_from_a_logout_with_the_perk_proves_the_higher_cap_away(self):   # QUEST-12f
        rest = self.away(1.49, 1.55, 10)
        self.assertEqual(rest['away']['cap'], 'perk')
        self.assertAlmostEqual(rest['capAway'], 1.8)
        self.assertEqual(len(rest['measured']['inn']), 2)                    # it grew freely: measured
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_pool_stopped_at_classics_cap_away_says_so(self):              # QUEST-12f
        rest = self.away(1.45, 1.5, 20)                                       # would have grown to 1.575
        self.assertEqual(rest['away']['cap'], 'base')
        self.assertAlmostEqual(rest['capAway'], 1.5)
        self.assertEqual(len(rest['measured']['inn']), 1)                    # stopped: no growth measured

    def test_a_reload_measures_nothing(self):
        self.s.run('fake.me.rested = 10000; fake.resting = true')
        self.s.fire('PLAYER_UPDATE_RESTING')
        self.s.fire('PLAYER_LOGOUT')
        self.s.run('fake.me.rested = 10010')
        self.s.fire('PLAYER_ENTERING_WORLD', False, True)
        self.assertIsNone(self.s.pyev("NS.ask('Characters', 'debug').rest.measured"))


class CarriedTests(SquireCase):
    def test_arthasforever2s_characters_are_known_before_they_log_in(self):
        s = self.make(plugs=PLUGS)
        key = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
        s.module("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {"
                 "identity = {['" + key + "'] = {at = 1, v = {name = 'Corwin Tidwell', level = 27, class = 'PALADIN', faction = 'Alliance'}}}, "
                 "bags = {['" + key + "'] = {at = 1, v = {[0] = {size = 16, items = {[1] = {item = '2589', count = 12}}}}}}}}}",
                 name='Data/Import.lua')
        s.login()
        everyone = s.pyev("NS.ask('Characters', 'all')")
        self.assertEqual(everyone[key]['level'], 27)
        self.assertTrue(everyone[key]['carried'])
        self.assertEqual(s.ev(f"NS.ask('Characters', 'count', '2589', 'bags', '{key}')"), 12)


class KitTests(Base):
    # a warrior: FIGHT-36 gives him no class items, so only what the spell's tooltip names is claimed
    before = ("fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.book = {{'Teleport: Ironforge', '', 3562}}; "
              "fake.tooltips[3562] = {'Teleport: Ironforge', 'Reagents: Rune of Teleportation'}")

    def test_a_known_spells_reagents_are_claimed_and_stocked(self):
        claims = self.s.pyev("NS.ask('Class kit', 'claims')")
        self.assertEqual([(c['item'], c['where']) for c in claims], [(17031, 'bags')])
        self.assertIn('sell', claims[0]['never'])
        stock = self.s.pyev("NS.ask('Class kit', 'stock')")
        self.assertEqual((stock[0]['item'], stock[0]['bags']), (17031, 20))


class ClassItemTests(Base):
    # FIGHT-36 (12-12, "soul shards on a lock stay in bags"): his list, whatever the tooltips say (on Forever the
    # warlock's named none)
    before = "fake.me.class = {'Warlock', 'WARLOCK', 9}"

    def test_a_warlocks_class_items_ride_in_the_bags_without_a_spell_naming_them(self):
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Class kit', 'claims')")
                  if 'FIGHT-36)' in c['why']}
        self.assertEqual(sorted(claims), [5565, 6265, 16583])
        for c in claims.values():
            self.assertEqual(c['where'], 'bags')
            self.assertIsNone(c.get('count'))                                   # all of each
            for n in ('sell', 'mail', 'bank', 'destroy'):
                self.assertIn(n, c['never'])
        self.assertIn('FIGHT-36', claims[6265]['why'])
        self.assertEqual(self.s.pyev("NS.ask('Class kit', 'stock')") or [], [])    # held, never bought (FIGHT-36a)

    def test_what_he_makes_rides_in_the_bags(self):                          # FIGHT-36b
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Class kit', 'claims')")}
        for id in (5512, 19004, 5511, 5509, 5510, 9421, 5232, 16896, 5522, 1254, 13701):
            self.assertIn(id, claims)
            self.assertEqual(claims[id]['where'], 'bags')
            self.assertIsNone(claims[id].get('count'))
            for n in ('sell', 'mail', 'bank', 'destroy'):
                self.assertIn(n, claims[id]['never'])
            self.assertIn('FIGHT-36b', claims[id]['why'])

    def test_one_of_forevers_own_ids_is_known_by_its_name(self):            # FIGHT-36b
        self.s.run("fake.items[990001] = {'Greater Healthstone', 'l', 1, 10, 0, 'Consumable', 'Consumable', 1, '', 0, 0, 0, 0}; "
                   "fake.items[990002] = {\"Amberhall's Soulstone\", 'l', 1, 10, 0, 'Quest', 'Quest', 1, '', 0, 0, 0, 0}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 990001, count = 1}, [2] = {id = 990002, count = 1}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)
        items = [c['item'] for c in self.s.pyev("NS.ask('Class kit', 'claims')")]
        self.assertIn(990001, items)
        self.assertNotIn(990002, items)                                           # a quest's, not his making

    def test_another_class_makes_none_of_them(self):
        self.s.run("fake.me.class = {'Warrior', 'WARRIOR', 1}")
        self.s.fire('PLAYER_ENTERING_WORLD')
        self.s.frame(3)
        items = [c['item'] for c in self.s.pyev("NS.ask('Class kit', 'claims')") or []]
        self.assertNotIn(5512, items)

    def test_a_reagent_his_spell_names_is_claimed_once(self):
        self.s.run("fake.book = {{'Summon Voidwalker', '', 697}}; "
                   "fake.tooltips[697] = {'Summon Voidwalker', 'Reagents: Soul Shard'}; "
                   "fake.items[6265] = {'Soul Shard', 'l', 1, 10, 0, 'Miscellaneous', 'Reagent', 1, '', 0, 0, 15, 0}")
        self.s.fire('SPELLS_CHANGED')
        self.s.frame(3)
        items = [c['item'] for c in self.s.pyev("NS.ask('Class kit', 'claims')")]
        self.assertEqual(items.count(6265), 1)


class RogueTests(Base):
    before = ("fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 6947, count = 10}}}}; fake.equip = {[16] = {id = 2092}}")

    def fight(self):
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.frame(2)

    def test_after_a_fight_out_of_town_a_bare_hand_is_the_quick_buttons(self):
        self.assertNotIn('poison', self.needs())                       # FIELD-05: not before a fight
        self.fight()
        n = self.needs()['poison']
        self.assertEqual(n['words'], 'Poison your main hand')
        self.assertTrue(n['quick'])                                    # its press opens the chooser (FIELD-08, test_rogue.py)
        self.s.run('fake.enchant.main = true')
        self.s.fire('UNIT_INVENTORY_CHANGED', 'player')
        self.s.frame(2)
        self.assertNotIn('poison', self.needs())

    def test_a_town_resets_it(self):
        self.fight()
        self.assertIn('poison', self.needs())
        self.s.run('fake.pos = {map = 1453, x = 0.5, y = 0.5}')                 # Stormwind
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)
        self.assertNotIn('poison', self.needs())

    def test_poisons_are_never_sold_and_a_stack_of_each_is_stocked(self):
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Rogue', 'claims')")}
        self.assertIn('sell', claims[6947]['never'])
        self.assertIn('destroy', claims[2892]['never'])                   # every rank, held or not
        stock = {s['item']: s for s in self.s.pyev("NS.ask('Rogue', 'stock')")}
        self.assertEqual(set(stock), {6947, 3775})                         # the ranks known at 20 (Instant, Crippling)
        self.assertEqual(stock[6947]['get'], ['bank', 'make'])


class MageTests(Base):
    before = ("fake.me.class = {'Mage', 'MAGE', 8}; fake.book = {{'Conjure Water', 'Rank 2', 5505}}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2288, count = 5}}}}")

    def bags(self, lua):
        self.s.run(lua)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def test_at_5_or_fewer_a_stack_is_conjured_by_the_quick_button(self):
        n = self.needs()['conjureWater']
        self.assertEqual(n['words'], 'Conjure Water (about 8 casts)')    # FIGHT-07c: 15 more at 2 a cast until measured
        self.assertTrue(n['quick'])
        self.assertEqual(n['act'], {'type': 'spell', 'spell': 'Conjure Water'})
        self.bags('fake.bags[0].items[1].count = 20')
        self.assertNotIn('conjureWater', self.needs())

    def test_over_5_no_conjure_until_he_casts_then_up_to_the_stack(self):
        # 12-14 (Sparkwright: "first conjuring water in much needed bag space"): the row stood at anything under 20
        self.bags('fake.bags[0].items[1].count = 6')
        self.assertNotIn('conjureWater', self.needs())                     # FIGHT-07b: from 5 or fewer
        self.s.run("fake.spellNames[5505] = 'Conjure Water'")
        self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 5505)
        self.bags('fake.bags[0].items[1].count = 10')
        self.assertEqual(self.needs()['conjureWater']['words'], 'Conjure Water (about 3 casts)')   # 4 a cast, measured
        self.s.advance(185)                                                # FIGHT-07c: 3 minutes on, it goes
        self.s.frame(2)
        self.assertNotIn('conjureWater', self.needs())

    def test_with_no_free_slot_it_waits_for_room(self):
        self.bags('for slot = 2, 16 do fake.bags[0].items[slot] = {id = 2589, count = 1} end')
        n = self.needs()['conjureWater']
        self.assertEqual(n['wait'], 'Bags full: make room first (FIGHT-07m)')


class ShamanTests(Base):
    before = "fake.me.class = {'Shaman', 'SHAMAN', 7}"

    def test_totems_ride_in_the_bags(self):
        claims = self.s.pyev("NS.ask('Shaman', 'claims')")
        self.assertEqual(sorted(c['item'] for c in claims), [5175, 5176, 5177, 5178])
        self.assertTrue(all('bank' in c['never'] for c in claims))


if __name__ == '__main__':
    unittest.main()
