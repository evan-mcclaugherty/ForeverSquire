"""Experience food (squire/spec/items.md, professions.md "Cooking"): below level 60 the buff food is what the game marks
Nutritious, every class alike (FIGHT-05a, 05g), the best for the spec (05b), one kind and one stack (05f); the cook keeps
what he cooks it from (05c), never Mild Spices (05d), and only the cook cooks (05e). Out in the field, after the first
fight, Well Fed gone: "Eat X" on the Quick button (FIELD-11, 11a), else "Make N X" from the bags with a campfire placed
first (FIELD-13, PROF-33a), else a greyed "next town" line (FIELD-12)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList', 'GearWeights', 'PriceData']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
FIELD = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}'
CITY = 'fake.pos = {map = 1453, x = 0.6, y = 0.6}'
# Roasted Boar Meat (Strength), Spiced Wolf Meat (Agility), Slitherskin Mackerel (Attack Power, a vendor's), Chunk of Boar
# Meat, Mild Spices and a Basic Campfire kit; the three foods marked Nutritious (Q-UNSURE-18)
ITEMS = ("fake.items[2681] = {'Roasted Boar Meat', 'l', 1, 7, 1, 'Consumable', 'Food & Drink', 20, '', 0, 6, 0, 5}; "
         "fake.items[2680] = {'Spiced Wolf Meat', 'l', 1, 10, 1, 'Consumable', 'Food & Drink', 20, '', 0, 6, 0, 5}; "
         "fake.items[787] = {'Slitherskin Mackerel', 'l', 1, 5, 1, 'Consumable', 'Food & Drink', 20, '', 0, 1, 0, 5}; "
         "fake.items[769] = {'Chunk of Boar Meat', 'l', 1, 7, 0, 'Trade Goods', 'Meat', 10, '', 0, 4, 7, 8}; "
         "fake.items[2678] = {'Mild Spices', 'l', 1, 1, 0, 'Trade Goods', 'Cooking', 20, '', 0, 1, 7, 11}; "
         "fake.items[279981] = {'Basic Campfire', 'l', 1, 1, 0, 'Consumable', 'Other', 20, '', 0, 0, 0, 8}; "
         "fake.itemSpells[2681] = 'Nutritious Food'; fake.itemSpells[2680] = 'Nutritious Food'; "
         "fake.itemSpells[787] = 'Nutritious Food'")
PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
          "['2681'] = {40, 40, 2400}, ['2680'] = {30, 30, 2400}}}}")
# A Cooking window read: Roasted Boar Meat from a Chunk of Boar Meat at a fire; a spiced one that takes Mild Spices
BOOK = ("{[2795] = {name = 'Roasted Boar Meat', learned = true, item = '2681', station = 'Cooking Fire', "
        "reagents = {{item = '769', count = 1}}}, "
        "[6412] = {name = 'Spiced Wolf Meat', learned = true, item = '2680', station = 'Cooking Fire', "
        "reagents = {{item = '769', count = 1}, {item = '2678', count = 1}}}}")


class Base(SquireCase):
    where = CITY
    cls = "{'Warrior', 'WARRIOR', 1}"
    level = 20
    bags = '{}'
    spec = 1
    book = None

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run(self.where)
        self.s.run(f"fake.me.class = {self.cls}; fake.me.level = {self.level}")
        self.s.run(ITEMS)
        self.s.run(PRICES)
        self.s.run('fake.bags = {[0] = {size = 16, items = ' + self.bags + '}}')
        self.s.login()
        self.s.advance(3)
        if self.spec:
            self.s.run(f"NS.setSetting('Gear', 'spec', {self.spec})")
        if self.book:
            self.s.run("local c = ForeverSquireDB.modules.Professions.chars; c['" + ME + "'] = c['" + ME + "'] or {}; "
                       "c['" + ME + "'].books = {Cooking = " + self.book + "}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)

    def stock(self):
        return self.s.pyev("NS.ask('Experience food', 'stock')") or []

    def claims(self):
        return {str(c['item']): c for c in self.s.pyev("NS.ask('Experience food', 'claims')") or []}

    def need(self, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Experience food' and n['key'] == key:
                return n['need']

    def fight(self):
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.advance(1)
        self.s.frame(2)


class ArmsStock(Base):
    def test_the_best_for_his_spec_is_his_kind(self):
        st = self.stock()[0]
        self.assertEqual((st['item'], st['bags'], st['bank'], st['refill']), (2681, 20, 20, 10))   # Strength (FIGHT-05b)
        self.assertTrue(st['trickle'])
        buys = self.s.pyev("NS.ask('Experience food', 'houseBuys')")                 # no vendor sells it: the house's
        self.assertEqual((buys[0]['item'], buys[0]['count']), ('2681', 20))



class RogueStock(Base):
    # 12-02: a rogue logs in as one (a class never changes in a session; OTHER-11k says worn gear only when it moves, so a
    # warrior turned rogue in place was never weighed again)
    cls = "{'Rogue', 'ROGUE', 4}"

    def test_a_rogue_eats_for_agility(self):
        self.assertEqual(self.stock()[0]['item'], 2680)


class HeldKind(Base):
    bags = '{[1] = {id = 2680, count = 15}}'

    def test_one_held_over_half_a_stack_is_the_kind_and_nothing_is_bought(self):
        st = self.stock()[0]
        self.assertEqual(st['item'], 2680)                                          # FIGHT-05f
        self.assertNotIn('vendor', st['get'])
        self.assertEqual(self.s.pyev("NS.ask('Experience food', 'houseBuys')"), [])
        self.assertEqual(self.claims()['2680']['count'], 20)


class FewHeld(Base):
    bags = '{[1] = {id = 2680, count = 5}}'

    def test_under_half_another_kind_leaves_the_bags(self):
        self.assertEqual(self.stock()[0]['item'], 2681)
        self.assertNotIn('2680', self.claims())
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertNotEqual(fates['2680'], 'keep')


class MageStock(Base):
    cls = "{'Mage', 'MAGE', 8}"

    def test_a_mage_carries_experience_food_like_anyone(self):
        self.assertEqual(len(self.stock()), 1)                                     # FIGHT-05g
        self.assertEqual({e['kind'] for e in self.s.pyev("NS.ask('Supplies', 'stock')")}, {'potion'})   # FIGHT-07a


class AtTheCap(Base):
    level = 60

    def test_at_60_there_is_no_experience_food(self):
        self.assertEqual(self.stock(), [])


class FieldEat(Base):
    where = FIELD
    bags = '{[1] = {id = 2681, count = 5}}'

    def test_after_the_first_fight_without_well_fed_eat_is_the_quick_buttons(self):
        self.assertIsNone(self.need('eat'))                                        # no fight yet (FIELD-05)
        self.fight()
        n = self.need('eat')
        self.assertEqual((n['words'], n['quick'], n['act']), ('Eat Roasted Boar Meat', True, {'type': 'item', 'item': 'item:2681'}))
        self.s.run("fake.buffs = {'Nutritious Food'}")                             # eating: nothing asked
        self.s.fire('UNIT_AURA', 'player')
        self.s.frame(2)
        self.assertIsNone(self.need('eat'))

    def test_a_read_that_misses_well_fed_never_flashes_the_row(self):
        self.s.run("fake.buffs = {'Well Fed'}")
        self.s.fire('UNIT_AURA', 'player')
        self.fight()
        self.assertIsNone(self.need('eat'))
        self.s.run('fake.buffs = {}')
        self.s.fire('UNIT_AURA', 'player')
        self.s.frame(2)
        self.assertIsNone(self.need('eat'))                                        # FIELD-11a: once is not enough
        self.s.run("fake.buffs = {'Well Fed'}")
        self.s.fire('UNIT_AURA', 'player')
        self.s.advance(2)
        self.assertIsNone(self.need('eat'))                                        # it was back
        self.s.run('fake.buffs = {}')
        self.s.fire('UNIT_AURA', 'player')
        self.s.advance(2)
        self.assertIsNotNone(self.need('eat'))                                     # still gone 1.5 s on


class FieldNone(Base):
    where = FIELD

    def test_none_to_eat_is_a_greyed_next_town_line(self):
        self.fight()
        n = self.need('none')
        self.assertEqual(n['wait'], 'Next town: experience food comes on your next visit to a town')   # FIELD-12
        self.assertTrue(n['near'])


class FieldCook(Base):
    where = FIELD
    bags = '{[1] = {id = 769, count = 4}, [2] = {id = 279981, count = 3}}'
    book = BOOK

    def test_what_the_bags_hold_is_cooked_with_a_campfire_placed_first(self):
        self.fight()
        self.assertIsNone(self.need('none'))
        n = self.need('cook')
        self.assertEqual((n['words'], n['urgency']), ('Make 4 Roasted Boar Meat', 'now'))   # FIELD-13
        self.assertEqual(n['act'], {'type': 'item', 'item': 'item:279981'})      # PROF-33a: the kit first (OTHER-19: by its item)
        self.s.run("NS.bus.publish('Director.pressed', 'Experience food', 'cook')")
        self.s.advance(1)
        self.s.frame(2)
        self.assertIsNone(self.need('cook'))
        crafts = self.s.pyev("NS.ask('Experience food', 'crafts')")
        self.assertEqual((crafts[0]['item'], crafts[0]['count'], crafts[0]['anywhere']), ('2681', 4, True))

    def test_the_cook_keeps_what_he_cooks_it_from_never_with_spices(self):
        c = self.claims()
        self.assertEqual(c['769']['count'], 4)                                     # FIGHT-05c
        self.assertIn('sell', c['769']['never'])
        self.assertNotIn('2678', c)                                                # FIGHT-05d


ASHGROVE = 'Corwin Ashgrove-CAMWOW US2 Realm 3 PvE'
# Ashgrove, carried from ArthasForever2, with more Cooking than this character: the cook (Craft routes' leveler, PROF-10)
COOK = ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {"
        "identity = {['" + ASHGROVE + "'] = {at = 1, v = {name = 'Corwin Ashgrove', level = 30, class = 'MAGE', faction = 'Alliance'}}}, "
        "skills = {['" + ASHGROVE + "'] = {at = 1, v = {['Cooking'] = {rank = 100, max = 150}}}}}}}")


class NotTheCook(FieldCook):
    def make(self, **kw):
        s = super().make(**kw)
        s.module(COOK, name='Data/Import.lua')
        return s

    def test_the_cook_is_another(self):
        self.assertEqual(self.s.ev("NS.ask('Cooking', 'cook')"), ASHGROVE)

    def test_with_a_cook_chosen_only_the_cook_cooks(self):
        self.assertNotIn('769', self.claims())                                     # FIGHT-05e
        self.fight()
        self.assertIsNone(self.need('cook'))
        self.assertIsNotNone(self.need('none'))

    test_what_the_bags_hold_is_cooked_with_a_campfire_placed_first = None
    test_the_cook_keeps_what_he_cooks_it_from_never_with_spices = None


# FIELD-14, 14a (11-17: "i also want to add the sleeping bag buff if the character has it in their bags"; 12-12: "why
# aren't you reminding those characters with sleeping bags with the icon next to the companion?")
BAG = 285000
SLEEPING_BAG = "fake.items[%d] = {'Cozy Sleeping Bag', 'l', 1, 1, 0, 'Consumable', 'Other', 1, '', 0, 0, 0, 8}" % BAG


class SleepingBag(Base):
    bags = '{[3] = {id = %d, count = 1}}' % BAG

    def make(self, **kw):
        s = super().make(**kw)
        s.run(SLEEPING_BAG)
        return s

    def sleep(self):
        return [b for b in self.s.pyev("NS.ask('Director', 'buffs')") or [] if b['buff'] == 'Sleeping bag']

    def look(self, buffs=None):
        if buffs is not None:
            self.s.run('fake.buffs = ' + buffs)
        self.s.fire('UNIT_AURA', 'player')
        self.s.advance(1)
        self.s.frame(2)

    def test_a_sleeping_bag_off_its_cooldown_is_a_button_under_the_companion_in_town_too(self):
        b = self.sleep()
        self.assertEqual(len(b), 1, self.s.pyev("NS.ask('Director', 'buffs')"))
        self.assertEqual(b[0]['words'], 'Sleep in your Cozy Sleeping Bag')
        self.assertIn('Well-Rested is off.', b[0]['why'])
        self.assertEqual(self.s.pyev("NS.ask('Experience food', 'debug')")['sleepingBag'], BAG)

    def test_only_while_well_rested_is_off_under_3_stacks_or_under_10_minutes(self):          # FIELD-14a
        now = self.s.ev('GetTime()')
        self.look("{{'Well-Rested', 3, %d}}" % (now + 3600))
        self.assertEqual(self.sleep(), [])
        self.look("{{'Well-Rested', 2, %d}}" % (now + 3600))
        self.assertIn('Well-Rested is at 2 of 3.', self.sleep()[0]['why'])
        self.look("{{'Well-Rested', 3, %d}}" % (now + 300))
        self.assertIn('Well-Rested is at 3 of 3, 5 min left.', self.sleep()[0]['why'])
        self.look("{{'Well-Rested', 3, %d}}" % (now + 700))
        self.assertEqual(self.sleep(), [])
        self.s.advance(110)                                                        # 10 minutes from its end: back
        self.s.frame(2)
        self.assertEqual(len(self.sleep()), 1)

    def test_on_its_cooldown_it_waits_and_comes_back_when_ready(self):
        now = self.s.ev('GetTime()')
        self.s.run('fake.itemCooldowns[%d] = {%d, 120}' % (BAG, now))
        self.s.fire('BAG_UPDATE_COOLDOWN')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.sleep(), [])
        self.s.advance(125)
        self.s.frame(2)
        self.assertEqual(len(self.sleep()), 1)

    def test_out_of_the_bags_or_at_60_none(self):
        self.s.run('fake.bags = {[0] = {size = 16, items = {}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(2)
        self.assertEqual(self.sleep(), [])


class SleepingBagAt60(SleepingBag):
    level = 60

    def test_a_sleeping_bag_off_its_cooldown_is_a_button_under_the_companion_in_town_too(self):
        self.assertEqual(self.sleep(), [])

    test_only_while_well_rested_is_off_under_3_stacks_or_under_10_minutes = None
    test_on_its_cooldown_it_waits_and_comes_back_when_ready = None


if __name__ == '__main__':
    unittest.main()
