"""What rules ask about items and the world (Core/Know.lua), from facts and reference data only."""
import unittest

from base import CoreCase

ASK = """
NS.Rules.add{id = 'T-ASK', title = 'asks', wants = function(ctx) T.ctx = ctx end}
"""


class KnowTests(CoreCase):
    def ctx(self, setup):
        self.run_lua(ASK + setup + "T.plan('A-R')")

    def test_class_facts(self):
        self.ctx("T.char('A'); T.s:set('identity', 'A-R', {class = 'ROGUE', level = 22, money = 5})")
        self.assertFalse(self.ev('T.ctx:usesMana()'))
        self.assertFalse(self.ev('T.ctx:canHeal()'))
        self.assertEqual(self.ev('T.ctx:level()'), 22)

    def test_item_info_and_a_refusing_vendor(self):
        self.ctx("""T.char('A')
            T.s:set('iteminfo', '6947', {name = 'Instant Poison', sell = 5})
            T.s:set('item', '6947', {refuse = true})
            T.s:set('iteminfo', '2589', {name = 'Linen Cloth', sell = 13})""")
        self.assertEqual(self.ev("T.ctx:vendorPrice('2589')"), 13)
        self.assertEqual(self.ev("T.ctx:vendorPrice('6947')"), 0)            # SELL-08: a refusal is no price
        self.assertEqual(self.ev("T.ctx:name('7411:12750')"), 'item 7411:12750')

    def test_usual_price_is_the_weekly_low_else_the_reference(self):
        self.ctx("""T.char('A')
            T.s:addRef('prices', {['2589'] = {low7 = 90, ref = 120}, ['2770'] = {ref = 40}, ['1'] = {low7 = 0}})""")
        self.assertEqual(self.ev("T.ctx:usual('2589')"), 90)
        self.assertEqual(self.ev("T.ctx:usual('2770')"), 40)
        self.assertIsNone(self.ev("T.ctx:usual('1')"))
        self.assertIsNone(self.ev("T.ctx:usual('9')"))

    def test_quest_needs_by_name(self):
        self.ctx("""T.char('A', 0, {{'723', 5}})
            T.s:set('iteminfo', '723', {name = 'Goretusk Liver'})
            T.s:set('quests', 'A-R', {quests = {{title = 'Stew', items = {{name = 'Goretusk Liver', have = 5, need = 8}}}}})""")
        self.assertEqual(self.ev("T.ctx:questNeed('723')"), 8)

    def test_quest_needs_match_the_name_in_any_case(self):
        self.ctx("""T.char('A', 0, {{'723', 5}})
            T.s:set('iteminfo', '723', {name = 'Goretusk Liver'})
            T.s:set('quests', 'A-R', {quests = {{title = 'Stew', items = {{name = 'goretusk liver', need = 6}}}}})""")
        self.assertEqual(self.ev("T.ctx:questNeed('723')"), 6)

    def test_sellers_live_first_then_the_guide(self):
        self.ctx("""T.char('A')
            T.s:set('vendor', 66, {name = 'Tharynn', items = {['2320'] = {price = 9, lot = 1}}})
            T.s:set('sells', '2320', {66})
            T.s:addRef('guide.sells', {[2320] = {{npc = 66, name = 'Tharynn'}, {npc = 1250, name = 'Drake', limited = true}}})
            T.s:addRef('guide.prices', {[2320] = {10, 1}})""")
        self.assertEqual(self.ev("#T.ctx:sellers('2320')"), 2)
        self.assertEqual(self.ev("T.ctx:sellers('2320')[1].src"), 'live')
        self.assertEqual(self.ev("T.ctx:sellers('2320')[2].npc"), 1250)
        self.assertEqual(self.ev("T.ctx:vendorBuyPrice('2320')"), 9)

    def test_a_vendor_he_read_that_lacks_it_is_never_offered_from_the_guide(self):
        # DATA-09a (11-23, the whole-process review: "Go to <vendor>" while he stood at that vendor)
        self.ctx("""T.char('A')
            T.s:set('vendor', 1250, {name = 'Drake', items = {['159'] = {price = 5, lot = 1}}})
            T.s:addRef('guide.sells', {[2320] = {{npc = 1250, name = 'Drake'}, {npc = 77, name = 'Elsa'}}})
            T.s:addRef('guide.prices', {[2320] = {10, 1}})""")
        self.assertEqual(self.ev("#T.ctx:sellers('2320')"), 1)
        self.assertEqual(self.ev("T.ctx:sellers('2320')[1].npc"), 77)

    def test_what_a_rule_asked_is_in_the_snapshot(self):
        self.ctx("""T.char('A')
            T.s:addRef('guide.prices', {[2320] = {10, 1}, [2321] = {50, 1}})
            T.s:addRef('guide.sells', {[2320] = {{npc = 1250, name = 'Drake'}}})""")
        self.run_lua("T.ctx:sellers('2320'); T.snap = NS.Snapshot.capture(T.view, T.p, 't', 'x')")
        self.assertEqual(self.ev("T.snap.refs['guide.prices'].data[2320][1]"), 10)
        self.assertIsNone(self.ev("T.snap.refs['guide.prices'].data[2321]"))


if __name__ == '__main__':
    unittest.main()
