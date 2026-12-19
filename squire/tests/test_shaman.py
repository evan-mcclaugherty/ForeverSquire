"""The shaman (squire/spec/characters.md): totems in the bags (FIGHT-35), and Shiny Fish Scales: one stack on the shaman,
the others mailing theirs to him once 5 wait or what he lacks (BAG-39)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
WETFOOT = 'Corwin Wetfoot-CAMWOW US2 Realm 3 PvE'
SCALES = "fake.items[17057] = {'Shiny Fish Scales', 'l', 1, 1, 0, 'Reagent', 'Reagent', 20, '', 0, 7, 15, 0}; "


def carried(chars, bags=None):
    """ArthasForever2's last reads of other characters: {key: (name, level, class)}, and their bags {key: lua}."""
    ident = [f"['{k}'] = {{at = 1, v = {{name = '{n}', level = {lv}, class = '{c}', faction = 'Alliance'}}}}"
             for k, (n, lv, c) in chars.items()]
    held = [f"['{k}'] = {{at = 1, v = {v}}}" for k, v in (bags or {}).items()]
    return ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {identity = {" + ', '.join(ident)
            + "}, bags = {" + ', '.join(held) + "}}}}")


class Base(SquireCase):
    before = ''
    others = None
    their = None

    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        if self.others:
            self.s.module(carried(self.others, self.their), name='Data/Import.lua')
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.run(SCALES + self.before)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def claims(self, module='Shaman'):
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('{module}', 'claims')") or []}

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)

    def letters(self):
        # 11-29: the rows ask; the others' wants are worked out in the background and the rows ask again
        self.s.run("local _ = NS.ask('Mail', 'letters')")
        self.s.frame(5)
        return self.s.pyev("NS.ask('Mail', 'letters')") or []


class ToTheShamanTests(Base):
    others = {WETFOOT: ('Corwin Wetfoot', 30, 'SHAMAN')}
    before = "fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.bags = {[0] = {size = 16, items = {[1] = {id = 17057, count = 3}}}}"

    def test_fewer_than_five_wait_for_more(self):
        c = self.claims()['17057']
        self.assertEqual(c['where'], 'any')                                  # kept where they are, never sold
        self.assertIn('sell', c['never'])
        self.assertIn('mailed once 5 wait', c['why'])
        self.assertEqual(self.letters(), [])

    def test_five_go_to_the_shaman(self):
        self.bags('[1] = {id = 17057, count = 6}')
        c = self.claims()['17057']
        self.assertEqual((c['where'], c['count']), ('bags', 0))             # in the bags until the letter goes
        letters = self.letters()
        self.assertEqual(letters[0]['to'], WETFOOT)
        self.assertEqual([(p['item'], p['count']) for p in letters[0]['parts']], [('17057', 6)])


class ShamanHasHisStackTests(Base):
    others = {WETFOOT: ('Corwin Wetfoot', 30, 'SHAMAN')}
    their = {WETFOOT: "{[0] = {size = 16, items = {[1] = {item = '17057', count = 20}}}}"}
    before = "fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.bags = {[0] = {size = 16, items = {[1] = {id = 17057, count = 8}}}}"

    def test_past_his_stack_they_follow_the_other_rules(self):
        self.assertNotIn('17057', self.claims())
        self.assertEqual(self.letters(), [])


class TheShamanTests(Base):
    before = ("fake.me.class = {'Shaman', 'SHAMAN', 7}; fake.me.level = 30; "
              "fake.book = {{'Water Breathing', '', 131}}; fake.tooltips[131] = {'Water Breathing', 'Reagents: Shiny Fish Scales'}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 17057, count = 20}, [2] = {id = 17057, count = 10}}}}")

    def test_totems_ride_in_the_bags(self):
        totems = [c for c in self.s.pyev("NS.ask('Shaman', 'claims')") if c['item'] in (5175, 5176, 5177, 5178)]
        self.assertEqual(len(totems), 4)
        self.assertTrue(all('bank' in c['never'] for c in totems))

    def test_he_keeps_one_stack_in_his_bags(self):
        c = self.claims()['17057']
        self.assertEqual((c['where'], c['count']), ('bags', 20))
        self.assertIn('mail', c['never'])
        fates = sorted((f['count'], f['fate']) for f in self.s.pyev("NS.ask('Bags', 'fates')") if f['item'] == '17057')
        self.assertEqual(fates, [(10, 'bank'), (20, 'keep')])
        st = {str(e['item']): e for e in self.s.pyev("NS.ask('Shaman', 'stock')")}
        self.assertEqual((st['17057']['bags'], st['17057']['get']), (20, ['bank', 'mail']))

    def test_the_class_kit_leaves_the_scales_to_the_shaman(self):
        self.assertNotIn('17057', self.claims('Class kit'))
        self.assertNotIn('17057', {str(e['item']) for e in self.s.pyev("NS.ask('Class kit', 'stock')") or []})


if __name__ == '__main__':
    unittest.main()
