"""The facts store (docs/history/FACTS.md principles 2-4, 8) and the view that records what the planner read."""
import unittest

from base import CoreCase


class StoreTests(CoreCase):
    def test_a_fact_says_when_and_from_where(self):
        self.run_lua("T.now = 1234; T.s:set('identity', 'A-R', {money = 5})")
        self.assertEqual(self.ev("T.s:get('identity', 'A-R').money"), 5)
        self.assertEqual(self.ev("select(2, T.s:get('identity', 'A-R')).at"), 1234)
        self.assertEqual(self.ev("select(2, T.s:get('identity', 'A-R')).src"), 'live')

    def test_never_read_is_nil_not_empty(self):
        self.assertIsNone(self.ev("T.s:get('bank', 'A-R')"))

    def test_the_same_value_refreshes_the_time_without_a_new_plan(self):
        self.run_lua("T.s:set('identity', 'A-R', {money = 5})")
        rev = self.ev('T.s:rev()')
        self.run_lua("T.now = 2000; T.s:set('identity', 'A-R', {money = 5})")
        self.assertEqual(self.ev('T.s:rev()'), rev)
        self.assertEqual(self.ev("select(2, T.s:get('identity', 'A-R')).at"), 2000)
        self.run_lua("T.s:set('identity', 'A-R', {money = 6})")
        self.assertEqual(self.ev('T.s:rev()'), rev + 1)
        self.assertEqual(self.ev("T.s:kindRev('identity')"), 2)

    def test_a_guide_row_never_overwrites_a_live_capture(self):
        self.run_lua("T.s:set('vendor', 190, {items = {1}}, 'live')")
        self.assertFalse(self.ev("T.s:set('vendor', 190, {items = {2}}, 'guide')"))
        self.assertEqual(self.ev("T.s:get('vendor', 190).items[1]"), 1)
        self.run_lua("T.s:set('vendor', 191, {items = {2}}, 'guide')")
        self.assertTrue(self.ev("T.s:set('vendor', 191, {items = {3}}, 'live')"))
        self.assertEqual(self.ev("select(2, T.s:get('vendor', 191)).src"), 'live')

    def test_unknown_kinds_and_missing_keys_are_errors(self):
        with self.assertRaises(Exception):
            self.run_lua("T.s:set('bagz', 'A-R', {})")
        with self.assertRaises(Exception):
            self.run_lua("T.s:set('bags', nil, {})")

    def test_forget_makes_a_fact_unknown_again(self):
        self.run_lua("T.s:set('bank', 'A-R', {})")
        self.assertTrue(self.ev("T.s:forget('bank', 'A-R')"))
        self.assertIsNone(self.ev("T.s:get('bank', 'A-R')"))
        self.assertFalse(self.ev("T.s:forget('bank', 'A-R')"))

    def test_logs_keep_the_newest(self):
        self.run_lua("NS.Store.LOGS.slow = 3; for i = 1, 5 do T.s:append('slow', {ms = i}) end")
        self.assertEqual(self.ev("#T.s:log('slow')"), 3)
        self.assertEqual(self.ev("T.s:log('slow')[1].ms"), 3)
        self.assertEqual(self.ev("T.s:log('slow')[3].seq"), 5)
        with self.assertRaises(Exception):
            self.run_lua("T.s:append('nolog', {})")

    def test_a_quirk_keeps_its_first_look(self):
        self.assertTrue(self.ev("T.s:observe('postage', {[1] = 30})"))
        self.assertFalse(self.ev("T.s:observe('postage', {[1] = 60})"))
        self.assertEqual(self.ev("T.s.db.observed.postage.v[1]"), 30)

    def test_changes_reach_the_listeners(self):
        self.run_lua("T.heard = {}; T.s:onChange(function(k) T.heard[#T.heard + 1] = k end)")
        self.run_lua("T.s:set('bags', 'A-R', {}); T.s:set('bags', 'A-R', {})")
        self.assertEqual(self.ev('#T.heard'), 1)
        self.assertEqual(self.ev('T.heard[1]'), 'bags')

    def test_a_held_view_keeps_its_first_read_until_released(self):
        # a build a slice a frame never mixes old and new facts (11-17, the plan spread over frames)
        self.run_lua("""
            T.s:set('identity', 'A-R', {money = 5})
            T.v = T.s:view(); T.v:hold()
            T.a = T.v:get('identity', 'A-R').money
            T.s:set('identity', 'A-R', {money = 9})
            T.b = T.v:get('identity', 'A-R').money
            T.miss = T.v:get('bank', 'A-R')
            T.s:set('bank', 'A-R', {})
            T.miss2 = T.v:get('bank', 'A-R')
            T.v:release()
            T.c = T.v:get('identity', 'A-R').money
        """)
        self.assertEqual(self.ev('T.a'), 5)
        self.assertEqual(self.ev('T.b'), 5)
        self.assertIsNone(self.ev('T.miss2'))          # never read stays never read for the build
        self.assertEqual(self.ev('T.c'), 9)

    def test_a_log_line_is_no_new_fact_version(self):
        # 11-17: a plan is current while only logs moved (the scan waits for a current plan)
        self.run_lua("T.heard = {}; T.s:onChange(function(k) T.heard[#T.heard + 1] = k end); T.rev = T.s:rev()")
        self.run_lua("T.s:append('trips', {place = 'the bank'})")
        self.assertEqual(self.ev('T.s:rev()'), self.ev('T.rev'))
        self.assertEqual(self.ev('T.heard[1]'), 'log:trips')

    def test_the_view_records_what_it_handed_out(self):
        self.run_lua("""
            T.s:set('identity', 'A-R', {}); T.s:set('identity', 'B-R', {}); T.s:set('bank', 'A-R', {})
            T.s:addRef('guide', {[5] = 'x', [6] = 'y'}, 'stamp1')
            local v = T.s:view()
            v:get('bank', 'A-R'); v:keys('identity'); v:ref('guide', 5)
            T.v = v
        """)
        self.assertTrue(self.ev("T.v.reads.bank['A-R']"))
        self.assertTrue(self.ev("T.v.reads.identity['*']"))
        self.assertTrue(self.ev("T.v.refReads.guide[5]"))
        self.assertIsNone(self.ev("T.v.refReads.guide[6]"))

    def test_item_keys_follow_forevers_rolls(self):
        key = self.lua.eval('NS.U.itemKey')
        self.assertEqual(key('|cff1eff00|Hitem:727::::::::14:1486:::1:12759::::::|h[Knife of the Boar]|h|r'), '727:12759')
        self.assertEqual(key('|cnIQ1:|Hitem:2318::::::::7:1488:::::::::|h[Light Leather]|h|r'), '2318')
        self.assertEqual(key('|cff1eff00|Hitem:1234:0:0:0:0:0:-17:0:60|h[Cutlass of the Bear]|h|r'), '1234:-17')
        self.assertEqual(key(6948), '6948')
        self.assertEqual(key('7411:12750'), '7411:12750')
        self.assertIsNone(key('Hearthstone'))


if __name__ == '__main__':
    unittest.main()
