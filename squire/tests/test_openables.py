"""Openables and camp items (squire/spec/items.md, BAG-08, Q-ITEM-13, 16, 16a, Q-OTHER-21): read from the bag slot's own
tooltip; an openable is the Quick button's "Open X", never sold or banked; a locked box gets no row; camp items are kept."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
BAGS = ("fake.items[15874] = {'Soft-shelled Clam', 'l', 1, 1, 0, 'Consumable', 'Other', 10, '', 0, 1}; "
        "fake.items[4632] = {'Ornate Bronze Lockbox', 'l', 1, 1, 0, 'Misc', 'Junk', 1, '', 0, 5}; "
        "fake.items[279981] = {'Basic Campfire', 'l', 1, 1, 0, 'Misc', 'Other', 20, '', 0, 1}; "
        "fake.slotTips[15874] = {'|cff00ff00<Right Click to Open>|r'}; fake.slotTips[4632] = {'Locked', '<Right Click to Open>'}; "
        "fake.slotTips[279981] = {'Place a campfire'}; "
        "fake.bags = {[0] = {size = 16, items = {[1] = {id = 4632, count = 1}, [2] = {id = 15874, count = 3}, [3] = {id = 279981, count = 2}}}}")


class OpenTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')
        self.s.run(BAGS)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def needs(self):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Bags'}

    def test_a_clam_is_opened_by_the_quick_button_and_a_locked_box_is_not(self):
        n = self.needs()['open']
        self.assertEqual(n['words'], 'Open Soft-shelled Clam')
        self.assertTrue(n['quick'])
        self.assertEqual(n['act'], {'type': 'item', 'item': 'item:15874'})   # OTHER-19: by its item, never the slot

    def test_openables_are_never_sold_or_banked(self):
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['15874'], 'keep')

    def test_camp_items_stay_in_the_bags(self):
        claims = {c['item']: c for c in self.s.pyev("NS.ask('Camping', 'claims')")}
        self.assertIn('sell', claims['279981']['never'])
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')")}
        self.assertEqual(fates['279981'], 'keep')

    def test_the_box_once_picked_is_offered(self):
        self.s.run("fake.slotTips[4632] = {'<Right Click to Open>'}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.assertEqual(self.s.ev("NS.ask('Bags', 'looks', '4632').locked"), None)



class RestPlanTests(SquireCase):
    """OTHER-11m (12-02, his Darkshire ride, "go on next"): where the town's work rests (OTHER-11e: out of a capital, no
    counter open) the bag plan stands while only counts moved (an arrow shot, one more of a stack he holds); a new kind of
    item is worked out as before (the clam to open is the Quick button's), and in a capital every change is."""
    def setUp(self):
        self.s = self.make(plugs=PLUGS)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')                 # out in Elwynn, no town
        self.s.run(BAGS)                                                          # the items as the client knows them
        self.s.run("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2512, count = 200}, [3] = {id = 279981, count = 1}}}}")
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)
        self.s.pyev("NS.ask('Bags', 'fates')")
        self.s.frame(3)
        self.s.run("""ASKED = 0
            local orig = NS.ask
            NS.ask = function(m, a, ...) if a == 'claims' and m == 'Camping' then ASKED = ASKED + 1 end return orig(m, a, ...) end""")

    def bag_change(self, code):
        self.s.run('ASKED = 0')
        self.s.run(code)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.s.pyev("NS.ask('Bags', 'fates')")
        self.s.frame(3)
        return self.s.ev('ASKED')

    def needs(self):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Bags'}

    def test_an_arrow_shot_keeps_the_plan(self):
        self.assertEqual(self.bag_change('fake.bags[0].items[1].count = 199'), 0)
        self.assertEqual(self.bag_change('fake.bags[0].items[1].count = 150'), 0)

    def test_a_new_kind_of_item_is_worked_out_at_once(self):
        self.assertGreater(self.bag_change('fake.bags[0].items[2] = {id = 15874, count = 1}'), 0)
        self.assertEqual(self.needs()['open']['words'], 'Open Soft-shelled Clam')

    def test_in_a_capital_every_change_is_worked_out(self):
        self.s.run('fake.pos = {map = 1453, x = 0.5, y = 0.5}')                  # Stormwind
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(3)
        self.s.frame(3)
        self.s.run("PASSES = 0; for m in NS.each() do if m.name == 'Bags' then BAGS = m end end; "
                   "local orig = BAGS.newPass; BAGS.newPass = function(...) PASSES = PASSES + 1; return orig(...) end")
        asked = self.bag_change('fake.bags[0].items[1].count = 199')
        self.assertGreater(self.s.ev('PASSES'), 0)                                     # a pass is begun
        self.assertEqual(asked, 0)            # OTHER-11p: Camping's list stands, an arrow is not on it

if __name__ == '__main__':
    unittest.main()

