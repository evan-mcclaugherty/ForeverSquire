"""Gold between characters (MONEY-13, MONEY-26, MAIL-24..28): a training or gear need a character cannot
afford is paid by gold mailed from whoever has the most to spare."""
import unittest

from base import CoreCase

SETUP = """
-- A's level-20 lessons cost 50s; A has 10s (its floor at 20 is 4s: MONEY-19).
NS.Rules.add{id = 'T-TRAIN', title = 'Train level 20 spells', wants = function(ctx)
    if ctx.char == 'A-R' then
        ctx:remind{kind = 'train', text = 'Train level 20 spells', tier = 'training', cost = T.cost or 5000,
            waiting = ctx:money() - 400 < (T.cost or 5000)}    -- the floor holds back lessons (MONEY-19)
    end end}
T.dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end return math.abs(a.wx - b.wx) end
T.s:set('place', 'mailbox', {{wx = 10, wy = 0, map = 1453}})
T.rows = function(char)
    local e = NS.Errands.build(T.p, T.view, {char = char, here = {wx = 0, wy = 0, map = 1453, zone = 'Stormwind City'},
        dist = T.dist, town = 'Stormwind City'})
    local out = {}
    for _, r in ipairs(e.rows) do out[#out + 1] = r.title .. (r.grey and ' [grey]' or '') end
    return table.concat(out, ' | ')
end
"""


class GoldTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(SETUP)

    def gold(self):
        return self.ev("(function() local o = {} for _, g in ipairs(T.p.gold) do o[#o+1] = g.from .. '>' .. g.to .. ' ' .. g.amount end return table.concat(o, '; ') end)()")

    def test_a_lesson_it_cannot_afford_is_paid_by_the_richest(self):
        self.run_lua("T.char('A', 1000, {}); T.char('B', 20000, {}); T.char('C', 8000, {}); T.plan('A-R')")
        # held: 10s - 4s floor = 6s; short 44s; B has the most to spare
        self.assertEqual(self.gold(), 'B-R>A-R 4400')
        self.assertEqual(self.ev("T.rows('B-R')"), 'Send 44s to A')            # MAIL-24: how much goes
        # TRAIN-02a (11-23, Idlewood sent to the herbalist trainer with 35s of 50s: "send me to the herbalist trainer to
        # train with not enough money to train"): the gold is only planned: the lesson waits, greyed, no trip
        self.assertTrue(self.ev('T.p.reminders[1].waiting'))
        self.assertEqual(self.ev('T.p.reminders[1].waitText'), 'Waits for gold from B')
        self.assertEqual(self.ev("T.rows('A-R')"), 'Log into B | Train level 20 spells [grey]')

    def test_a_lesson_whose_gold_is_on_its_way_waits_for_the_mailbox(self):
        # TRAIN-02a: B sent it; A collects it before the trip
        self.run_lua("""T.char('A', 1000, {}); T.char('B', 20000, {})
            T.s:set('transit', 'A-R', {{money = 4400, from = 'B-R', how = 'mail'}}); T.plan('A-R')""")
        self.assertEqual(self.gold(), '')
        self.assertTrue(self.ev('T.p.reminders[1].waiting'))
        self.assertEqual(self.ev('T.p.reminders[1].waitText'), 'Waits for the gold in your mailbox')

    def test_nobody_with_enough_to_spare_means_it_waits(self):
        self.run_lua("T.char('A', 1000, {}); T.char('B', 2000, {}); T.plan('A-R')")
        self.assertEqual(self.gold(), '')
        self.assertTrue(self.ev('T.p.reminders[1].waiting'))

    # MONEY-13b (11-20: "getting a character up and running for bags and training up to level 10 should be the priority..
    # its really not that much gold"): B's 2g are all held for its own level-22 spells
    SAVING_B = """
        NS.Rules.add{id = 'T-SAVE-B', title = 'B saves', wants = function(ctx)
            if ctx.char == 'B-R' then ctx:remind{kind = 'save', text = 'B saves', tier = 'training', cost = 20000, level = 22} end end}
        T.char('A', 1000, {}); T.char('B', 20000, {})
        local a = T.s:get('identity', 'A-R'); a.level = %d; T.s:set('identity', 'A-R', a)
        T.plan('A-R')"""

    def test_a_character_under_level_10_is_trained_from_the_others_savings(self):
        self.run_lua(self.SAVING_B % 6)
        self.assertTrue(self.gold().startswith('B-R>A-R '), self.gold())

    def test_from_level_10_the_others_savings_stay_theirs(self):
        self.run_lua(self.SAVING_B % 20)
        self.assertEqual(self.gold(), '')

    def test_a_gold_only_mail_under_1s_waits(self):
        # MAIL-26: short by 50c only, and no other mail to A
        self.run_lua("T.cost = 650; T.char('A', 1000, {}); T.char('B', 20000, {}); T.plan('A-R')")
        self.assertEqual(self.gold(), '')

    def test_under_1s_rides_on_a_mail_that_goes_anyway(self):
        self.run_lua("""T.cost = 650
            NS.Rules.add{id = 'T-MAIL', title = 'for A', fate = function(ctx, st)
                if st.item == '2589' and ctx.char == 'B-R' then ctx:offer{fate = 'mail', to = 'A-R', value = 1e8} end end}
            T.char('A', 1000, {}); T.char('B', 20000, {{'2589', 20}}); T.plan('A-R')""")
        self.assertEqual(self.gold(), 'B-R>A-R 50')
        self.assertEqual(self.ev("T.rows('B-R')"), 'Mail A (1) + 50c')            # MAIL-25: one letter

    def test_a_receiver_never_passes_gold_on(self):
        # MONEY-26: B receives for its own lesson, so it cannot give to A in the same plan
        self.run_lua("""
            NS.Rules.add{id = 'T-TRAIN-B', title = 'B trains', wants = function(ctx)
                if ctx.char == 'B-R' then ctx:remind{kind = 'train', text = 'B trains', tier = 'training', cost = 3000, waiting = true} end end}
            T.char('A', 1000, {}); T.char('B', 1000, {}); T.char('C', 20000, {}); T.plan('A-R')""")
        self.assertEqual(self.gold(), 'C-R>A-R 4400; C-R>B-R 2400')

    def test_gold_on_its_way_counts_at_once(self):
        # MAIL-27: 44s already sent counts as A's: nothing more is sent
        self.run_lua("""T.char('A', 1000, {}); T.char('B', 20000, {})
            T.s:set('transit', 'A-R', {{money = 4400, from = 'B-R', how = 'mail'}}); T.plan('A-R')""")
        self.assertEqual(self.gold(), '')

    def test_a_giver_sends_no_more_while_its_last_gold_is_on_its_way(self):
        # MONEY-13d (11-21: "stuck sending Sparkwright 7s and 59c on loop"): the gold on its way paid A's bigger buy first,
        # so its lesson asked again; B, whose letter is not collected yet, sends nothing more
        self.run_lua("""
            NS.Rules.add{id = 'T-GEAR', title = 'a big sword first', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '2488', count = 1, tier = 'gear'} end end,
                source = function(ctx, w) if w.items[1] == '2488' then ctx:offer{kind = 'house', cost = 4000} end end}
            T.char('A', 1000, {}); T.char('B', 20000, {})
            T.s:set('transit', 'A-R', {{money = 4400, from = 'B-R', how = 'mail'}}); T.plan('A-R')""")
        self.assertNotIn('B-R>A-R', self.gold())
        self.run_lua("T.char('C', 30000, {}); T.plan('A-R')")                    # another giver still may
        self.assertTrue(self.gold().startswith('C-R>A-R') or self.gold() == '', self.gold())

    def test_a_resting_character_never_gives(self):
        self.run_lua("T.char('A', 1000, {}); T.char('B', 20000, {}, nil, {resting = true}); T.plan('A-R')")
        self.assertEqual(self.gold(), '')

    def test_a_gear_buy_it_cannot_afford(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-GEAR', title = 'a better sword', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '2488', count = 1, tier = 'gear'} end end,
                source = function(ctx, w) if w.items[1] == '2488' then ctx:offer{kind = 'house', cost = 3000} end end}
            T.cost = 1
            T.char('A', 1000, {}); T.char('B', 20000, {}); T.plan('A-R')""")
        # training's 1c is held first (MONEY-02): short 30s - (10s - 1c - 4s floor) = 24s 1c
        self.assertEqual(self.gold(), 'B-R>A-R 2401')
        self.assertEqual(self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'T-GEAR' then return w.status end end end)()"), 'acquire')


if __name__ == '__main__':
    unittest.main()
