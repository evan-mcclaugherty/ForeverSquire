"""The planner: wants claim stacks, short wants get the cheapest source, spare stacks get their best
fate, and every step leaves a why-trace. Rules here are made up for the test; the real ones come in
step C with their RULES.md ids."""
import unittest

from base import CoreCase

KEEP_HEARTH = """
NS.Rules.add{id = 'T-KIT', title = 'The field kit stays in the bags',
    wants = function(ctx) ctx:keep{item = '6948', where = 'bags', tier = 'fight'} end}
"""

SELL_OR_VENDOR = """
NS.Rules.add{id = 'T-SELL', title = 'The house pays more', fate = function(ctx, st)
    if st.item == '2589' then ctx:offer{fate = 'sell', value = 120 * st.count} end end}
NS.Rules.add{id = 'T-VEND', title = 'A vendor buys it', fate = function(ctx, st)
    if st.item == '2589' then ctx:offer{fate = 'vendor', value = 13 * st.count} end end}
"""

SOURCES = """
NS.Rules.add{id = 'T-NEED', title = 'Thread for the gloves',
    wants = function(ctx) if ctx.char == 'A-R' then ctx:want{item = '2320', count = 5, tier = 'gear'} end end}
NS.Rules.add{id = 'T-HOUSE', title = 'The house sells it',
    source = function(ctx, w) if w.items[1] == '2320' then ctx:offer{kind = 'house', cost = 100 * w.unmet} end end}
NS.Rules.add{id = 'T-VENDOR', title = 'A vendor sells it',
    source = function(ctx, w) if w.items[1] == '2320' then ctx:offer{kind = 'vendor', cost = 80 * w.unmet, place = 'Stormwind'} end end}
"""


class ClaimTests(CoreCase):
    def test_a_keep_is_met_where_it_already_is(self):
        self.run_lua(KEEP_HEARTH + "T.char('A', 0, {{'6948', 1}}); T.plan()")
        self.assertEqual(self.ev('T.want(1)'), 'met 1/1')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')

    def test_a_keep_in_the_bank_becomes_a_take(self):
        self.run_lua(KEEP_HEARTH + "T.char('A', 0, {}, {{'6948', 1}}); T.plan()")
        self.assertEqual(self.ev('T.want(1)'), 'move 1/1')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_the_bags_copy_wins_over_the_banks(self):
        self.run_lua(KEEP_HEARTH + "T.char('A', 0, {{'6948', 1}}, {{'6948', 1}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 hold')

    def test_a_keep_never_acquires(self):
        self.run_lua(KEEP_HEARTH + SOURCES.replace("'2320'", "'6948'") + "T.char('A', 5000, {}); T.plan()")
        statuses = self.ev("(function() local o = {} for _, w in ipairs(T.p.wants) do o[#o+1] = w.rule .. '=' .. w.status end return table.concat(o, ' ') end)()")
        self.assertIn('T-KIT=missing', statuses)

    def test_part_of_a_stack_is_claimed_and_the_rest_gets_a_fate(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-CLOTH', title = 'Tailoring', wants = function(ctx) ctx:keep{item = '2589', count = 5, tier = 'prof'} end}
        """ + SELL_OR_VENDOR + "T.char('A', 0, {{'2589', 20}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 keep; 15 sell')

    def test_any_of_several_items_counts(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-PET', title = 'Pet food', wants = function(ctx)
                ctx:keep{items = {'117', '2287'}, count = 5, tier = 'fight'} end}
            T.char('A', 0, {{'2287', 4}, {'117', 3}}); T.plan()
        """)
        self.assertEqual(self.ev('T.want(1)'), 'met 5/5')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '3 keep')       # the first item named first
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '2 keep; 2 hold')

    def test_higher_tiers_claim_first(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-A', title = 'Getting ahead', wants = function(ctx) ctx:keep{item = '2589', count = 10, tier = 'ahead'} end}
            NS.Rules.add{id = 'T-B', title = 'Ready to fight', wants = function(ctx) ctx:keep{item = '2589', count = 10, tier = 'fight'} end}
            T.char('A', 0, {{'2589', 12}}); T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].rule'), 'T-B')
        self.assertEqual(self.ev('T.want(1)'), 'met 10/10')
        self.assertEqual(self.ev('T.want(2)'), 'missing 2/10')


class SourceTests(CoreCase):
    def test_the_cheapest_source_wins(self):
        self.run_lua(SOURCES + "T.char('A', 5000, {}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'vendor')
        self.assertEqual(self.ev('T.want(1)'), 'acquire 0/5')
        self.assertEqual(self.ev("T.p.budget['A-R']"), 5000 - 400)

    def test_a_want_with_its_most_a_piece_takes_no_dearer_offer(self):
        """QUEST-11b: the pantry's wants carry the most a piece is worth; an offer over it is never taken."""
        capped = SOURCES.replace("ctx:want{item = '2320', count = 5, tier = 'gear'}",
                                 "ctx:want{item = '2320', count = 5, tier = 'gear', maxEach = 90}")
        self.run_lua(capped + "T.char('A', 5000, {}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'vendor')                           # 80 a piece: under 90

    def test_every_offer_over_the_most_a_piece_waits(self):
        capped = SOURCES.replace("ctx:want{item = '2320', count = 5, tier = 'gear'}",
                                 "ctx:want{item = '2320', count = 5, tier = 'gear', maxEach = 70}")
        self.run_lua(capped + "T.char('A', 5000, {}); T.plan()")
        self.assertNotEqual(self.ev('T.p.wants[1].status'), 'acquire')
        self.assertEqual(self.ev("T.p.budget['A-R']"), 5000)                        # nothing spent

    def test_no_gold_means_waiting_on_the_cheapest(self):
        self.run_lua(SOURCES + "T.char('A', 300, {}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'vendor waiting')
        self.assertEqual(self.ev('T.p.wants[1].status'), 'waiting')
        self.assertEqual(self.ev("T.p.budget['A-R']"), 300)

    def test_gold_goes_down_the_money_list(self):
        self.run_lua(SOURCES + """
            NS.Rules.add{id = 'T-FOOD', title = 'Food', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '2320', count = 3, tier = 'fight'} end end}
            T.char('A', 300, {}); T.plan()
        """)
        self.assertEqual(self.ev('T.p.wants[1].rule'), 'T-FOOD')
        self.assertEqual(self.ev('T.p.wants[1].status'), 'acquire')     # 240 of 300 spent on the fight tier
        self.assertEqual(self.ev('T.p.wants[2].status'), 'waiting')     # gear waits for gold

    def test_another_characters_spare_comes_by_mail_for_a_stamp(self):
        self.run_lua(SOURCES + "T.char('A', 5000, {}); T.char('B', 1000, {{'2320', 10}}); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'mail')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '5 mail A-R; 5 hold')
        self.assertEqual(self.ev("T.p.budget['B-R']"), 1000 - 30)        # MAIL-04a: the sender pays the stamp
        self.assertEqual(self.ev("T.p.budget['A-R']"), 5000)

    def test_what_is_mailed_comes_from_the_bags_before_the_bank(self):
        # MAIL-01a (11-23, Idlewood at the Darnassus bank: 1 Peacebloom taken out of the bank for Ashgrove while the 1 in
        # his bags went in: "Stuck trying to take peacebloom from the bank")
        self.run_lua(SOURCES + "T.char('A', 5000, {}); T.char('B', 1000, {{'2320', 5}}, {{'2320', 8}}); T.plan()")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '5 mail A-R')
        self.assertEqual(self.ev("T.parts('B-R|bank|0|1')"), '8 hold')
        # the bags short of the need: the rest from the bank, biggest first
        self.run_lua("T.char('B', 1000, {{'2320', 3}}, {{'2320', 1}, {'2320', 8}}); T.plan()")
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '3 mail A-R')
        self.assertEqual(self.ev("T.parts('B-R|bank|0|2')"), '2 mail A-R; 6 hold')
        self.assertEqual(self.ev("T.parts('B-R|bank|0|1')"), '1 hold')

    def test_a_sender_without_the_stamp_never_mails_when_the_receiver_can_buy(self):
        # MAIL-04a, 11-17: Tidwell at 43c was sent to mail three stacks it could not stamp
        # MAIL-04c (11-17): a sender under level 15 (from 15 its stamps are always paid)
        self.run_lua(SOURCES + "T.char('A', 5000, {}); T.char('B', 0, {{'2320', 10}}); local id = NS.U.copy(T.s:get('identity', 'B-R')); id.level = 10; T.s:set('identity', 'B-R', id); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'vendor')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 hold')

    def test_a_letter_its_sender_cannot_stamp_waits_for_its_gold(self):
        # MAIL-04a: nothing else affordable either: the mail waits for the sender's gold; nothing is sent
        self.run_lua(SOURCES + "T.char('A', 300, {}); T.char('B', 210, {{'2320', 10}}); local id = NS.U.copy(T.s:get('identity', 'B-R')); id.level = 10; T.s:set('identity', 'B-R', id); T.plan()")
        self.assertEqual(self.ev('T.source(1)'), 'mail waiting')           # 210 is under the 2s floor (level 10) + 30c
        self.assertEqual(self.ev('T.p.wants[1].status'), 'waiting')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '10 hold')
        self.assertEqual(self.ev("T.p.budget['B-R']"), 210)

    def test_its_own_wants_come_before_another_characters(self):
        self.run_lua(SOURCES + """
            NS.Rules.add{id = 'T-ZOWN', title = 'B keeps its own', wants = function(ctx)
                if ctx.char == 'B-R' then ctx:keep{item = '2320', count = 8, tier = 'ahead'} end end}
            T.char('A', 5000, {}); T.char('B', 1000, {{'2320', 10}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '8 keep; 2 mail A-R')
        self.assertEqual(self.ev('T.source(1)'), 'mail, vendor')        # 2 by mail, 3 from the vendor

    def test_bound_and_worn_things_are_never_mailed(self):
        self.run_lua(SOURCES + """
            T.char('A', 5000, {}); T.char('B', 0, {{'2320', 10, true}})
            T.s:set('equipped', 'B-R', {[1] = {item = '2320'}})
            T.plan()
        """)
        self.assertEqual(self.ev('T.source(1)'), 'vendor')

    def test_a_resting_character_is_neither_planned_nor_a_source(self):
        self.run_lua(SOURCES + KEEP_HEARTH + """
            T.char('A', 5000, {}); T.char('B', 0, {{'2320', 10}}, nil, {resting = true}); T.plan()
        """)
        self.assertEqual(self.ev('#T.p.chars'), 1)
        self.assertEqual(self.ev('T.source(2)'), 'vendor')


class FateTests(CoreCase):
    def test_the_best_worth_wins(self):
        self.run_lua(SELL_OR_VENDOR + "T.char('A', 0, {{'2589', 10}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '10 sell')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].value"), 1200)

    def test_equal_worth_follows_the_fate_order(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-V', title = 'v', fate = function(ctx, st) ctx:offer{fate = 'vendor', value = 30} end}
            NS.Rules.add{id = 'T-S', title = 's', fate = function(ctx, st) ctx:offer{fate = 'sell', value = 30} end}
            T.char('A', 0, {{'2589', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 sell')

    def test_no_rule_means_hold_never_a_guess(self):
        self.run_lua("T.char('A', 0, {{'2589', 1}}); T.plan()")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 hold')

    def test_items_on_their_way_wait(self):
        self.run_lua(SELL_OR_VENDOR + """
            T.char('A', 0, {}); T.s:set('transit', 'A-R', {{item = '2589', count = 4, from = 'house'}}); T.plan()
        """)
        self.assertEqual(self.ev("T.parts('A-R|transit|1|1')"), '4 hold')
        self.assertEqual(self.ev("T.p.stacks['A-R|transit|1|1'].parts[1].why"), 'on its way')

    def test_cod_mail_is_not_ours(self):
        self.run_lua("""
            T.char('A', 0, {})
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'X', cod = 500, items = {{item = '2589', count = 1}}},
                                                 {sender = 'Y', items = {{item = '2589', count = 2}}}}})
            T.plan()
        """)
        self.assertIsNone(self.ev("T.p.stacks['A-R|mail|1|1']"))
        self.assertEqual(self.ev("T.parts('A-R|mail|2|1')"), '2 hold')


class EngineTests(CoreCase):
    def test_reminders_urgent_first_then_by_tier(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-R', title = 'r', wants = function(ctx)
                ctx:remind{text = 'later', tier = 'ahead'}
                ctx:remind{text = 'train', tier = 'training'}
                ctx:remind{text = 'ammo', tier = 'fight', urgent = true}
            end}
            T.char('A', 0, {}); T.plan()
        """)
        self.assertEqual(self.ev("T.p.reminders[1].text .. ',' .. T.p.reminders[2].text .. ',' .. T.p.reminders[3].text"),
                         'ammo,train,later')

    def test_a_broken_rule_is_reported_and_the_rest_still_plan(self):
        self.run_lua(KEEP_HEARTH + """
            NS.Rules.add{id = 'T-BAD', title = 'bad', wants = function(ctx) error('boom') end}
            T.char('A', 0, {{'6948', 1}}); T.plan()
        """)
        self.assertEqual(self.ev('#T.p.errors'), 1)
        self.assertEqual(self.ev('T.p.errors[1].rule'), 'T-BAD')
        self.assertEqual(self.ev('T.want(1)'), 'met 1/1')

    def test_a_rule_that_reaches_for_the_game_fails(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-GAME', title = 'game', fate = function(ctx, st) local n = GetItemInfo(st.item) end}
            T.char('A', 0, {{'2589', 1}}); T.plan()
        """)
        self.assertEqual(self.ev('#T.p.errors'), 1)
        self.assertIn('game global: GetItemInfo', self.ev('T.p.errors[1].err'))

    def test_the_planner_never_changes_the_facts(self):
        self.run_lua(KEEP_HEARTH + SELL_OR_VENDOR + SOURCES + """
            T.char('A', 5000, {{'2589', 20}}, {{'6948', 1}}); T.char('B', 0, {{'2320', 10}})
            T.before = NS.U.serialize(T.s.db.facts); T.plan()
        """)
        self.assertEqual(self.ev('NS.U.serialize(T.s.db.facts)'), self.ev('T.before'))

    def test_the_same_facts_give_the_same_plan_whatever_the_order(self):
        self.run_lua(KEEP_HEARTH + SELL_OR_VENDOR + SOURCES + """
            T.char('B', 0, {{'2320', 10}, {'2589', 3}}); T.char('A', 5000, {{'2589', 20}}, {{'6948', 1}})
            T.d1 = NS.Planner.digest(T.plan())
            T.fresh()
        """)
        # the rules registered in another order, the characters written in another order
        self.run_lua(SOURCES + SELL_OR_VENDOR + KEEP_HEARTH + """
            T.char('A', 5000, {{'2589', 20}}, {{'6948', 1}}); T.char('B', 0, {{'2320', 10}, {'2589', 3}})
            T.d2 = NS.Planner.digest(T.plan())
        """)
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))

    def test_a_slice_at_a_time_gives_the_same_plan(self):
        self.run_lua(KEEP_HEARTH + SELL_OR_VENDOR + SOURCES + """
            T.char('A', 5000, {{'2589', 20}}, {{'6948', 1}}); T.char('B', 0, {{'2320', 10}})
            T.d1 = NS.Planner.digest(T.plan())
            NS.Planner.SLICE = 1
            local view = T.s:view()
            local co = coroutine.create(function() return NS.Planner.build(view, 'A-R') end)
            T.yields = 0
            local ok, plan = coroutine.resume(co)
            while coroutine.status(co) ~= 'dead' do T.yields = T.yields + 1; ok, plan = coroutine.resume(co) end
            T.d2 = NS.Planner.digest(plan)
        """)
        self.assertGreater(self.ev('T.yields'), 5)
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))


    def run_sliced(self, extra):
        self.run_lua(KEEP_HEARTH + extra + """
            T.char('A', 5000, {{'2589', 20}}, {{'6948', 1}})
            T.d1 = NS.Planner.digest(T.plan())
            local view = T.s:view()
            local co = coroutine.create(function() return NS.Planner.build(view, 'A-R') end)
            T.yields = 0
            local ok, plan = coroutine.resume(co)
            while coroutine.status(co) ~= 'dead' do T.yields = T.yields + 1; ok, plan = coroutine.resume(co) end
            T.ok, T.plan2 = ok, plan
            T.d2 = ok and NS.Planner.digest(plan) or tostring(plan)
        """)

    def test_a_long_rule_call_yields_inside(self):
        # 11-17 ("wow is getting spikey"): one rule call ran a whole profession plan in one frame
        self.run_sliced("""
            NS.Rules.add{id = 'T-LONG', title = 'A long walk', wants = function(ctx)
                for i = 1, 1000 do NS.Planner.deepTick() end
                ctx:keep{item = '2589', count = 5, tier = 'prof'}
            end}
        """)
        self.assertTrue(self.ev('T.ok'))
        self.assertGreaterEqual(self.ev('T.yields'), 5)          # 1000 ticks, a slice each 200
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))
        self.assertEqual(self.ev('#T.plan2.errors'), 0)

    def test_a_slice_ends_by_the_clock(self):
        self.run_lua("NS.Planner.SLICE = 100000; T.ms = 0; NS.Planner.clock = function() T.ms = T.ms + 1; return T.ms end")
        self.run_sliced("""
            NS.Rules.add{id = 'T-LONG', title = 'A long walk', wants = function(ctx)
                for i = 1, 50 do NS.Planner.deepTick() end end}
        """)
        self.run_lua("NS.Planner.clock = nil")
        self.assertGreaterEqual(self.ev('T.yields'), 10)         # 3 ms a slice
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))

    def test_nothing_yields_under_a_rules_own_pcall(self):
        self.run_sliced("""
            NS.Rules.add{id = 'T-SAFE', title = 'Its own pcall', wants = function(ctx)
                local ok, err = NS.Planner.pcall(function() for i = 1, 1000 do NS.Planner.deepTick() end; return 7 end)
                if ok and err == 7 then ctx:keep{item = '2589', count = 5, tier = 'prof'} end
            end}
        """)
        self.assertTrue(self.ev('T.ok'))
        self.assertEqual(self.ev('#T.plan2.errors'), 0)
        self.assertEqual(self.ev("T.parts and T.parts('A-R|bags|0|1')"), '5 keep; 15 hold')
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))        # with a plain pcall the yield fails and the keep is lost

    def test_a_guarded_call_pauses_and_keeps_its_answer(self):
        # 11-21 (Ashgrove's stutter report): under a plain pcall each pause failed, the pcall took the failure for the
        # call's own error and the answer was lost (a recipe's source, the crates' gold a Favor), and the frame ran on
        self.run_sliced("""
            NS.Rules.add{id = 'T-GUARD', title = 'A guarded walk', wants = function(ctx)
                local ok, v = NS.Planner.protect(function() for i = 1, 1000 do NS.Planner.deepTick() end; return 7 end)
                if ok and v == 7 then ctx:keep{item = '2589', count = 5, tier = 'prof'} end
            end}
        """)
        self.assertTrue(self.ev('T.ok'))
        self.assertGreaterEqual(self.ev('T.yields'), 5)          # it paused inside
        self.assertEqual(self.ev('#T.plan2.errors'), 0)
        self.assertEqual(self.ev("T.parts and T.parts('A-R|bags|0|1')"), '5 keep; 15 hold')
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))

    def test_a_plain_pcall_there_loses_the_answer(self):
        # what the guarded call replaces: the pause fails under it ("attempt to yield across ... C-call boundary")
        self.run_sliced("""
            NS.Rules.add{id = 'T-BARE', title = 'A bare guard', wants = function(ctx)
                local ok, v = pcall(function() for i = 1, 1000 do NS.Planner.deepTick() end; return 7 end)
                T.bareErr = not ok and tostring(v) or nil
            end}
        """)
        self.assertIn('yield across', self.ev('T.bareErr') or '')

    def test_after_a_nested_guarded_call_the_work_still_pauses(self):
        # P.yieldCall gives back the state it found: the rule's own work after a guarded call still pauses
        self.run_sliced("""
            NS.Rules.add{id = 'T-AFTER', title = 'Work after a guard', wants = function(ctx)
                NS.Planner.protect(function() return 1 end)
                for i = 1, 1000 do NS.Planner.deepTick() end
                ctx:keep{item = '2589', count = 5, tier = 'prof'}
            end}
        """)
        self.assertTrue(self.ev('T.ok'))
        self.assertGreaterEqual(self.ev('T.yields'), 5)
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))

    def test_the_crates_gold_a_favor_survives_a_pause(self):
        # Rules/Recipes.lua RC.goldPerFavor: the crate pick (Crate.lua C.picks) pauses inside; under its pcall it came
        # back nil, and every Favor recipe's payback with it
        self.run_sliced("""
            NS.Crate.picks = function() for i = 1, 1000 do NS.Planner.deepTick() end; return {}, {per = 42} end
            NS.Rules.add{id = 'T-GPF', title = 'Gold a Favor', wants = function(ctx)
                if NS.Recipes.goldPerFavor(ctx) == 42 then ctx:keep{item = '2589', count = 5, tier = 'prof'} end
            end}
        """)
        self.assertTrue(self.ev('T.ok'))
        self.assertGreaterEqual(self.ev('T.yields'), 5)
        self.assertEqual(self.ev("T.parts and T.parts('A-R|bags|0|1')"), '5 keep; 15 hold')
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))

    def test_a_guarded_call_outside_a_build_is_a_pcall(self):
        self.run_lua("T.g1, T.g2 = NS.Planner.protect(function() error('boom') end)")
        self.assertFalse(self.ev('T.g1'))
        self.assertIn('boom', self.ev('T.g2'))
        self.run_lua("T.g1, T.g2 = NS.Planner.protect(function(a, b) return a + b end, 2, 3)")
        self.assertEqual((self.ev('T.g1'), self.ev('T.g2')), (True, 5))

    def test_an_error_in_a_yielding_call_is_recorded(self):
        self.run_sliced("""
            NS.Rules.add{id = 'T-BAD', title = 'Fails halfway', wants = function(ctx)
                for i = 1, 500 do NS.Planner.deepTick() end
                error('boom')
            end}
        """)
        self.assertTrue(self.ev('T.ok'))
        self.assertEqual(self.ev('T.plan2.errors[1].rule'), 'T-BAD')
        self.assertIn('boom', self.ev('T.plan2.errors[1].err'))
        self.assertEqual(self.ev('T.d1'), self.ev('T.d2'))

class WhyTests(CoreCase):
    def test_the_trace_names_the_rule_and_the_decision(self):
        self.run_lua(KEEP_HEARTH + SELL_OR_VENDOR + """
            NS.Rules.add{id = 'T-CLOTH', title = 'Tailoring', wants = function(ctx) ctx:keep{item = '2589', count = 5, tier = 'prof'} end}
            T.char('A', 0, {{'2589', 20}}, {{'6948', 1}}); T.plan()
        """)
        lines = self.ev("table.concat(NS.Why.item(T.p, '2589'), '\\n')")
        self.assertIn('[T-CLOTH] A wants 5 of 2589 (any, prof): Tailoring', lines)
        self.assertIn('claims 5 from A bags 0/1', lines)
        self.assertIn('15 spare at A bags 0/1; offers: sell 18s (T-SELL), vendor 1s 95c (T-VEND) -> sell', lines)

    def test_one_sentence_a_stack(self):
        self.run_lua(KEEP_HEARTH + SELL_OR_VENDOR + """
            T.char('A', 0, {{'2589', 10}}, {{'6948', 1}}); T.plan()
        """)
        self.assertEqual(self.ev("NS.Why.stack(T.p, 'A-R|bank|0|1')"),
                         'Keep, take it from the bank: The field kit stays in the bags')
        self.assertEqual(self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"), 'Sell at the house (12s): The house pays more')
        self.assertEqual(self.ev("NS.Why.item(T.p, '999')[1]"), 'Nothing in the plan touches 999.')


if __name__ == '__main__':
    unittest.main()
