"""Stones and kits (squire/spec/items.md, OTHER-08, 08a, 08b, 08d, 08e, UI-43): a melee character's weapon stones and
armor kits, a tank's shield spike, carried, made or bought, and put on with a click from the missing-buffs bar."""
import unittest

from harness import SquireCase, foundation_files

FILES = foundation_files() + ['Data/GearWeights.lua', 'Plugs/GearWeights.lua', 'Plugs/ItemList.lua', 'Plugs/PriceData.lua']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
BUMBLEWIT = 'Corwin Bumblewit-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
OWNER = 'Stones and kits'
# {name, link, quality, ilvl, req, type, subtype, stack, equipLoc, texture, sellPrice, classId, subclassId}
ITEMS = """
fake.items[9101] = {'Test Breastplate', 'l', 2, 20, 15, 'Armor', 'Mail', 1, 'INVTYPE_CHEST', 0, 100, 4, 3}
fake.items[9102] = {'Test Leggings', 'l', 2, 20, 15, 'Armor', 'Mail', 1, 'INVTYPE_LEGS', 0, 100, 4, 3}
fake.items[9103] = {'Test Sword', 'l', 2, 20, 15, 'Weapon', 'One-Handed Swords', 1, 'INVTYPE_WEAPON', 0, 100, 2, 7}
fake.items[9104] = {'Test Shield', 'l', 2, 20, 15, 'Armor', 'Shields', 1, 'INVTYPE_SHIELD', 0, 100, 4, 6}
fake.items[2313] = {'Medium Armor Kit', 'l', 1, 15, 5, 'Reagent', 'Reagent', 10, '', 0, 200, 0, 8}
fake.items[4265] = {'Heavy Armor Kit', 'l', 1, 30, 20, 'Reagent', 'Reagent', 10, '', 0, 650, 0, 8}
fake.items[2863] = {'Coarse Sharpening Stone', 'l', 1, 15, 5, 'Trade Goods', 'Trade Goods', 20, '', 0, 10, 7, 11}
fake.items[2871] = {'Heavy Sharpening Stone', 'l', 1, 25, 15, 'Trade Goods', 'Trade Goods', 20, '', 0, 40, 7, 11}
fake.items[6042] = {'Iron Shield Spike', 'l', 1, 30, 0, 'Trade Goods', 'Trade Goods', 1, '', 0, 250, 7, 11}
fake.items[4234] = {'Heavy Leather', 'l', 1, 30, 0, 'Trade Goods', 'Leather', 20, '', 0, 60, 7, 6}
fake.items[2321] = {'Fine Thread', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 25, 7, 5}
fake.equip[5] = {id = 9101, link = 'item:9101:0:0:0'}
fake.equip[7] = {id = 9102, link = 'item:9102:0:0:0'}
fake.equip[16] = {id = 9103, link = 'item:9103:0:0:0'}
fake.equip[17] = {id = 9104, link = 'item:9104:0:0:0'}
"""
HELD = "{[1] = {id = 4265, count = 2}, [2] = {id = 2863, count = 5}, [3] = {id = 6042, count = 1}}"
HEAVY_KIT = ("{[3780] = {name = 'Heavy Armor Kit', item = '4265', learned = true, diff = 'yellow', qty = 1, "
             "reagents = {{item = '4234', count = 5}, {item = '2321', count = 1}}}}")


def carried(chars):
    """Other characters as Data/Import.lua carries them: {key: (name, level, class, skills)}."""
    ident, skills = [], []
    for key, (name, level, cls, sk) in chars.items():
        ident.append(f"['{key}'] = {{at = 1, v = {{name = '{name}', level = {level}, class = '{cls}', faction = 'Alliance'}}}}")
        sks = ', '.join(f"['{p}'] = {{rank = {r}, max = {m}}}" for p, (r, m) in sk.items())
        skills.append(f"['{key}'] = {{at = 1, v = {{{sks}}}}}")
    return ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {identity = {" + ', '.join(ident)
            + "}, skills = {" + ', '.join(skills) + "}}}}")


class Base(SquireCase):
    klass = "{'Warrior', 'WARRIOR', 1}"
    level = 22
    spec = 3                                  # the Settings pick: Protection
    held = HELD
    others = None
    prices = ''
    before = ''

    def setUp(self):
        self.s = self.make(files=list(FILES))
        if self.others:
            self.s.module(carried(self.others), name='Data/Import.lua')
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {" + self.prices + "}}}")
        self.s.run(ITEMS)
        self.s.run(f"fake.me.class = {self.klass}; fake.me.level = {self.level}; "
                   f"fake.bags = {{[0] = {{size = 16, items = {self.held}}}}}; " + self.before)
        self.s.login()
        if self.spec:
            self.s.run(f"NS.setSetting('Gear', 'spec', {self.spec})")
        self.settle()

    def settle(self, seconds=4):
        self.s.advance(seconds)
        self.s.frame(3)

    def needs(self):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == OWNER}

    def macro(self, key):
        n = self.needs().get(key)
        return n and n['act']['macrotext']

    def press(self, key):
        self.s.run(f"NS.bus.publish('Director.pressed', '{OWNER}', '{key}')")
        self.s.frame(2)

    def book(self, prof, recipes, key):
        self.s.run(f"local c = ForeverSquireDB.modules.Professions.chars; c['{key}'] = c['{key}'] or {{}}; "
                   f"c['{key}'].books = c['{key}'].books or {{}}; c['{key}'].books['{prof}'] = {recipes}; "
                   f"c['{key}'].books['{prof}']._skill = 150; c['{key}'].books['{prof}']._max = 225")
        self.s.run(f"NS.bus.publish('Professions.read', '{prof}')")
        self.settle(1)

    def stock(self, key=None):
        arg = f", '{key}'" if key else ''
        return {str(e['item']): e for e in self.s.pyev(f"NS.ask('{OWNER}', 'stock'{arg})") or []}


class ButtonTests(Base):
    def test_a_kit_a_stone_and_a_spike_each_get_a_button(self):
        n = self.needs()
        self.assertEqual(n['kit']['buff'], 'Armor kit')
        self.assertEqual(self.macro('kit'), '/use Heavy Armor Kit\n/use 5')            # the chest first (UI-43)
        self.assertEqual(n['stone:16']['buff'], 'Weapon stone')
        self.assertEqual(self.macro('stone:16'), '/use Coarse Sharpening Stone\n/use 16')
        self.assertNotIn('stone:17', n)                                                  # a shield takes no stone
        self.assertEqual(n['spike']['buff'], 'Shield spike')
        self.assertEqual(self.macro('spike'), '/use Iron Shield Spike\n/use 17')
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_kit_on_a_piece_moves_the_button_on_and_a_refused_one_waits(self):
        self.press('kit')                                                                # OTHER-08a
        self.assertEqual(self.macro('kit'), '/use Heavy Armor Kit\n/use 7')
        self.settle(9)                                                                   # 08b: still two kits held
        self.settle(10)
        self.assertEqual(self.macro('kit'), '/use Heavy Armor Kit\n/use 7')
        self.s.run("fake.equip[7] = {id = 9102, link = 'item:9102:15:0:0'}")             # the legs took one
        self.s.fire('UNIT_INVENTORY_CHANGED', 'player')
        self.settle(2)
        self.assertNotIn('kit', self.needs())                                            # the chest waits 30 minutes

    def test_a_stone_already_on_the_hand_asks_nothing(self):
        self.s.run('fake.enchant.main = true')
        self.s.fire('UNIT_INVENTORY_CHANGED', 'player')
        self.settle(1)
        self.assertNotIn('stone:16', self.needs())

    def test_a_kitted_shield_and_armor_ask_nothing(self):
        self.s.run("fake.equip[5] = {id = 9101, link = 'item:9101:15:0:0'}; "
                   "fake.equip[7] = {id = 9102, link = 'item:9102:15:0:0'}; "
                   "fake.equip[17] = {id = 9104, link = 'item:9104:43:0:0'}")
        self.s.fire('PLAYER_EQUIPMENT_CHANGED')
        self.settle(2)
        n = self.needs()
        self.assertNotIn('kit', n)
        self.assertNotIn('spike', n)


class NotATankTests(Base):
    spec = 1                                                                             # Arms

    def test_no_spike_for_a_warrior_who_does_not_tank(self):                            # OTHER-08d
        n = self.needs()
        self.assertNotIn('spike', n)
        self.assertIn('kit', n)
        self.assertNotIn('6042', self.stock())


class CasterTests(Base):
    klass = "{'Mage', 'MAGE', 8}"
    spec = 0

    def test_a_caster_carries_none(self):
        self.assertEqual(self.needs(), {})
        self.assertEqual(self.stock(), {})


class CarryTests(Base):
    def test_held_ones_are_the_carry_kept_in_the_bags(self):
        st = self.stock()
        self.assertEqual((st['4265']['bags'], st['4265']['get']), (2, ['bank']))         # two bare pieces
        self.assertEqual(st['2863']['bags'], 5)                                          # five a hand
        self.assertEqual(st['6042']['bags'], 1)
        claims = {str(c['item']): c for c in self.s.pyev(f"NS.ask('{OWNER}', 'claims')") or []}
        self.assertEqual(claims['4265']['never'], ['sell'])


class MakeTests(Base):
    held = '{}'
    others = {BUMBLEWIT: ('Corwin Bumblewit', 30, 'ROGUE', {'Leatherworking': (150, 225)})}
    prices = "['4265'] = {5000, 5000, 5}, ['4234'] = {100, 100, 50}, ['2321'] = {50, 50, 50}"

    def setUp(self):
        super().setUp()
        self.book('Leatherworking', HEAVY_KIT, BUMBLEWIT)

    def test_our_leatherworker_makes_them_when_cheaper_and_mails_them(self):           # OTHER-08e
        st = self.stock()
        self.assertEqual((st['4265']['bags'], st['4265']['get']), (2, ['bank', 'mail']))
        crafts = {c['key']: c for c in self.s.pyev(f"NS.ask('{OWNER}', 'crafts', '{BUMBLEWIT}')") or []}
        self.assertEqual(crafts['best:4265']['count'], 2)
        self.assertEqual(crafts['best:4265']['prof'], 'Leatherworking')
        self.assertEqual(self.s.pyev(f"NS.ask('{OWNER}', 'houseBuys')") or [], [])


class HouseTests(MakeTests):
    prices = "['4265'] = {300, 300, 5}, ['4234'] = {100, 100, 50}, ['2321'] = {50, 50, 50}"

    def test_our_leatherworker_makes_them_when_cheaper_and_mails_them(self):
        pass

    def test_the_house_when_it_is_cheaper(self):
        buys = {b['item']: b for b in self.s.pyev(f"NS.ask('{OWNER}', 'houseBuys')") or []}
        self.assertEqual(buys['4265']['count'], 2)
        self.assertEqual(self.stock()['4265']['get'], ['bank'])


if __name__ == '__main__':
    unittest.main()
