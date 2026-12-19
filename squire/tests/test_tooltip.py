"""Tooltip (squire/spec/director.md, "Tooltip"; UI-33..38, 36a, 48, 50): an item's worth and what it is for on its own
tooltip, and alt-click to whoever sells it. 11-29: "why is there no tooltips from us?" (ArthasForever2 had them)."""
import unittest

from harness import SquireCase
from test_crafting import FILES, RECIPES, ITEMS, WINDOW, SETUP, HELPER_SAVED, ME

TIP_FILES = list(FILES) + ['UI/Tooltip.lua']


def link(i, name='x'):
    return '|cffffffff|Hitem:%d::::::::|h[%s]|h|r' % (i, name)


class Base(SquireCase):
    saved = None

    def setUp(self):
        self.s = self.make(files=TIP_FILES, saved=self.saved)
        self.s.run(RECIPES)
        self.s.run(ITEMS)
        self.s.run(SETUP)
        self.s.run(WINDOW)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        self.s.run('fake.openCraft()')                      # his Alchemy book read: Minor Healing Potion learned
        self.s.advance(1.6)
        self.s.frame(2)

    def hover(self, item, bag=None, slot=None, s=None):
        s = s or self.s
        args = f"'{link(item)}'" + (f', {bag}, {slot}' if bag is not None else '')
        return s.pyev(f'fake.hoverItem({args})') or []

    def chat(self, text):
        return any(text in c for c in self.s.pyev('fake.chat') or [])


class WorthTests(Base):
    def test_a_priced_stack_shows_its_worth_its_sales_its_plan_and_who_holds_it(self):
        lines = self.hover(2447, 0, 1)                          # 20 Peacebloom
        self.assertEqual(lines[0], ' ')                         # UI-50: set apart from the game's lines
        self.assertIn('Vendor pays  2c each, 40c for 20', lines)
        self.assertIn('Likely sells  10c each, 2s for 20 (checked there)', lines)
        sales = [l for l in lines if 'At the house:' in l]
        self.assertTrue(sales and 'about 5 sold a day' in sales[0], lines)      # UI-36a: soldDay 500 = 5 a day
        self.assertTrue(any('Plan:' in l for l in lines), lines)
        self.assertTrue(any('Held:' in l and 'Sparkwright 20 bags' in l for l in lines), lines)

    def test_lines_go_on_once_a_fill(self):
        self.hover(2447, 0, 1)
        n = len(self.s.pyev('GameTooltip.lines'))
        for fn in self.s.lua.eval('fake.tipCalls[Enum.TooltipDataType.Item]').values():
            fn(self.s.lua.eval('GameTooltip'), self.s.lua.eval("{hyperlink = '%s'}" % link(2447)))
        self.assertEqual(len(self.s.pyev('GameTooltip.lines')), n)        # Q-ITEM-08: the same fill again adds nothing

    def test_switched_off_it_adds_nothing(self):
        self.s.run("NS.setEnabled('Tooltip', false)")
        self.assertEqual(self.hover(2447, 0, 1), [])


class MakeOrBuyTests(Base):
    def test_a_made_item_shows_make_against_buy_and_its_parts(self):
        lines = self.hover(118)                                 # Minor Healing Potion, a link
        self.assertIn('Make or buy', lines)
        # parts: Peacebloom 10c and Silverleaf 8c at the house, the vial 4c at a vendor: 22c to make, 5c to buy
        self.assertTrue(any(l.startswith('  Make  22c') for l in lines), lines)
        self.assertTrue(any(l.startswith('  Buy  5c at the house') for l in lines), lines)
        self.assertIn('  Buy it: 17c cheaper', lines)
        vial = [l for l in lines if '1 Empty Vial' in l]
        self.assertTrue(vial and '4c' in vial[0] and 'vendor' in vial[0], lines)


class AltClickTests(Base):
    def test_alt_click_leads_to_the_nearest_vendor(self):
        self.s.run(f"fake.altClick('{link(3371, 'Empty Vial')}')")
        self.s.frame(2)
        needs = [n for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Tooltip']
        self.assertEqual(len(needs), 1)
        self.assertEqual(needs[0]['need']['place']['name'], 'Vendy')
        self.assertEqual(needs[0]['need']['urgency'], 'now')
        self.assertTrue(self.chat('Empty Vial: Vendy sells it for 4c.'))
        self.s.run("NS.bus.publish('Companion.stop')")
        self.assertEqual([n for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Tooltip'], [])

    def test_no_vendor_says_who_holds_it(self):
        self.s.run(f"fake.altClick('{link(2447, 'Peacebloom')}')")
        self.assertTrue(self.chat('Peacebloom: no vendor known sells it. Held by Sparkwright 20.'))


class SoulboundTests(Base):
    """UI-35: the job board has the helper mail Briarthorn to the crafter; a soulbound stack of it never says mail."""
    saved = HELPER_SAVED

    def test_a_soulbound_stack_never_says_mail(self):
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)
        saved = self.s.logout()
        h = self.make(files=TIP_FILES, saved=saved)              # logging into the helper
        h.run(RECIPES); h.run(ITEMS)
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.pos = {map = 1453, x = 0.5, y = 0.5}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2450, count = 5, bound = true}, "
              "[2] = {id = 2450, count = 3}}}}")
        h.login()
        h.advance(4)
        h.frame(3)
        jobs = [j for j in h.pyev("NS.ask('Job board', 'jobs')") or [] if j['kind'] == 'mail']
        self.assertTrue(jobs, 'the helper has a job mailing Briarthorn')
        bound = self.hover(2450, 0, 1, s=h)
        self.assertIn('Soulbound: this one cannot be mailed', bound)
        self.assertFalse(any('Mail to' in l for l in bound), bound)
        self.assertFalse(any('Needs:' in l and 'for its crafts' in l for l in bound), bound)
        loose = self.hover(2450, 0, 2, s=h)
        self.assertNotIn('Soulbound: this one cannot be mailed', loose)
        self.assertTrue(any('Needs:' in l and 'to Sparkwright for its crafts' in l for l in loose), loose)


if __name__ == '__main__':
    unittest.main()
