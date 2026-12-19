"""Camp items and Flint and Tinder (RULES.md CAMP-01..11), as the player would see them in the plan."""
import unittest

from base import CoreCase, ADDON

FIGHT = (ADDON / 'Rules' / 'Fight.lua').as_posix()
CAMP = (ADDON / 'Rules' / 'Camp.lua').as_posix()

HELP = r"""
T.me = function(name, level, bags, bank, money)
    local k = T.char(name, money or 5000, bags or {}, bank)
    T.s:set('identity', k, {name = name, class = 'WARRIOR', level = level or 20, money = money or 5000})
    return k
end
T.wantOf = function(rule, item, char)
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule and (item == nil or w.items[1] == item) and (char == nil or w.char == char) then return w end
    end
end
T.desc = function(rule, item, char)
    local w = T.wantOf(rule, item, char)
    if not w then return 'none' end
    local src = {}
    for _, s in ipairs(w.sources) do src[#src + 1] = s.kind .. ' ' .. s.count .. (s.npc and ('@' .. s.npc) or '') end
    return w.status .. ' ' .. w.have .. '/' .. w.count .. (#src > 0 and (': ' .. table.concat(src, ', ')) or '')
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, '\n')
end
-- A profession window read: {[spell] = {item, learned, header}}.
T.recipes = function(char, list) T.s:set('recipes', char .. '-R', list) end
"""

# Q-ITEM-13: Forever's camp items. The Camp Tent (279962) and a chair found only under a Camping header.
ITEMS = """
T.s:set('iteminfo', '279981', {name = 'Basic Campfire', class = 15, stack = 20})
T.s:set('iteminfo', '279961', {name = 'Journeyman Campfire', class = 15, stack = 20})
T.s:set('iteminfo', '279974', {name = 'Expert Campfire', class = 15, stack = 20})
T.s:set('iteminfo', '279962', {name = 'Camp Tent', class = 15, stack = 20})
T.s:set('iteminfo', '99001', {name = 'Camp Chair', class = 15, stack = 20})
T.s:set('iteminfo', '4471', {name = 'Flint and Tinder', class = 15, stack = 1, sell = 33})
T.s:set('vendor', 60, {name = 'Brother Danil', place = {zone = 'Elwynn Forest'}, items = {['4471'] = {price = 135, lot = 1}}})
T.s:set('sells', '4471', {60})
"""

TENT = "{Tailoring = {[90001] = {item = 279962, learned = true, header = 'Camping'}}}"
FIRES = """{Cooking = {[90010] = {item = 279981, learned = true, header = 'Camping'},
    [90011] = {item = 279961, learned = true, header = 'Camping'}}}"""


class CampCase(CoreCase):
    def setUp(self):
        super().setUp()
        for path in (FIGHT, CAMP):
            self.run_lua(f'assert(loadfile("{path}"))("ArthasForever2", NS)')
        self.run_lua(HELP + ITEMS)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


class CampItemTests(CampCase):
    def test_until_the_profession_windows_are_read_every_camp_item_is_kept_and_nothing_is_made(self):
        self.plan("T.me('A', 20, {{'279962', 2}}, {{'279981', 7}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '2 keep')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '7 keep')       # left where it is
        self.assertEqual(self.ev("T.desc('CAMP-04', '279962')"), 'met 2/2')
        self.assertEqual(self.ev("T.wantOf('CAMP-04', '279962').tier"), 'must')

    def test_a_maker_keeps_five_in_the_bags_and_the_banks_come_out(self):
        self.plan(f"T.me('A', 20, {{{{'279962', 2}}}}, {{{{'279962', 6}}}}); T.recipes('A', {TENT})")
        self.assertEqual(self.ev("T.desc('CAMP-04', '279962')"), 'move 5/5')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '3 keep take; 3 keep')

    def test_at_one_left_four_more_are_made(self):
        self.plan(f"T.me('A', 20, {{{{'279962', 1}}}}); T.recipes('A', {TENT})")
        self.assertEqual(self.ev("T.desc('CAMP-04', '279962')"), 'acquire 1/5: craft 4')
        self.assertEqual(self.ev("T.wantOf('CAMP-04', '279962').sources[1].why"), 'Made in your Tailoring window')

    def test_between_two_and_four_nothing_is_made(self):
        self.plan(f"T.me('A', 20, {{{{'279962', 3}}}}); T.recipes('A', {TENT})")
        self.assertEqual(self.ev("T.desc('CAMP-04', '279962')"), 'missing 3/5')

    def test_a_refill_once_begun_runs_to_five(self):
        # CAMP-05 (11-16: two Enchanted Lutes made of five; with two held the rest were dropped, the wood
        # bought for them sold and their Strange Dust mailed away)
        self.plan(f"T.me('A', 20, {{{{'279962', 3}}}}); T.recipes('A', {TENT}); T.s:set('campFill', 'A-R', {{['279962'] = true}})")
        self.assertEqual(self.ev("T.desc('CAMP-04', '279962')"), 'acquire 3/5: craft 2')

    def test_the_refill_record_starts_at_one_ends_at_five_and_seeds_part_sets_once(self):
        ctx = ("NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x', title = 'x'}, {holdingsOf = function(c) "
               "return T.p.holdings[c] or {} end, want = function() end, remind = function() end, offer = function() end})")
        fill = f"(function() local s = NS.Camp.fillState({ctx}); return s['279962'] and true or false end)()"
        self.plan(f"T.me('A', 20, {{{{'279962', 3}}}}); T.recipes('A', {TENT}); T.s:set('campFill', 'A-R', {{}})")
        self.assertFalse(self.ev(fill))                                       # 3 held, no refill under way
        self.plan(f"T.me('A', 20, {{{{'279962', 1}}}}); T.recipes('A', {TENT})")
        self.assertTrue(self.ev(fill))                                        # one left: it starts
        self.plan(f"T.me('A', 20, {{{{'279962', 5}}}}); T.recipes('A', {TENT}); T.s:set('campFill', 'A-R', {{['279962'] = true}})")
        self.assertFalse(self.ev(fill))                                       # five: it ends
        self.plan(f"T.me('A', 20, {{{{'279962', 2}}}}); T.recipes('A', {TENT}); T.s:set('campFill', 'A-R', nil)")
        self.assertTrue(self.ev(fill))                                        # never recorded: a part set tops up once

    def test_camp_items_in_the_mail_count_as_held(self):
        self.plan(f"""
            T.me('A', 20, {{}}); T.recipes('A', {TENT})
            T.s:set('mailbox', 'A-R', {{mails = {{{{sender = 'B', items = {{{{item = '279962', count = 4}}}}}}}}}})
        """)
        self.assertEqual(self.ev("T.desc('CAMP-04', '279962')"), 'missing 4/5')   # four held: none made
        self.assertEqual(self.ev("T.parts('A-R|mail|1|1')"), '4 keep collect')

    def test_a_character_that_cannot_make_it_mails_it_to_one_that_can(self):
        self.plan(f"""
            T.me('A', 20, {{{{'279962', 3}}}}); T.recipes('A', {{}})
            T.me('B', 20, {{{{'279962', 5}}}}); T.recipes('B', {TENT})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 mail B-R')
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"), 'Only B makes and places it')

    def test_a_bound_one_that_cannot_go_is_kept(self):
        self.plan(f"""
            T.me('A', 20, {{{{'279962', 3, true}}}}); T.recipes('A', {{}})
            T.me('B', 20, {{}}); T.recipes('B', {TENT})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 keep')

    def test_with_no_maker_anywhere_camp_items_are_kept(self):
        self.plan("T.me('A', 20, {{'279962', 3}}); T.recipes('A', {})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 keep')

    def test_camp_items_go_by_mail_only_to_a_maker(self):
        self.plan(f"""
            T.me('A', 20, {{}}); T.recipes('A', {{}})
            T.me('B', 20, {{}}); T.recipes('B', {TENT})
        """)
        mailable = "NS.Rules.byId['CAMP-06'].mailable(NS.Rules.context(T.view, 'A-R', 'A-R', NS.Rules.byId['CAMP-06'], {holdingsOf = function() return {} end}), {char = '%s'}, {item = '279962'}, 3)"
        self.assertEqual(self.ev(mailable % 'B-R'), 3)
        self.assertEqual(self.ev(mailable % 'A-R'), 0)

    def test_an_item_under_a_camping_header_is_a_camp_item(self):
        self.plan("""
            T.me('A', 20, {{'99001', 2}}); T.recipes('A', {})
            T.me('B', 20, {}); T.recipes('B', {Skinning = {[90020] = {item = 99001, learned = true, header = 'Camping'}}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '2 mail B-R')
        self.assertEqual(self.ev("T.desc('CAMP-04', '99001', 'B-R')"), 'acquire 0/5: craft 5')

    def test_a_resting_maker_gets_nothing(self):
        self.plan(f"""
            T.me('A', 20, {{{{'279962', 3}}}}); T.recipes('A', {{}})
            T.me('B', 20, {{}}); T.recipes('B', {TENT}); T.s:set('settings', 'B-R', {{resting = true}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 keep')


class CampfireTests(CampCase):
    def test_only_the_best_campfire_it_can_place_and_make(self):
        self.plan(f"""
            T.me('A', 20, {{{{'279981', 4}}}}); T.recipes('A', {FIRES})
            T.s:set('skills', 'A-R', {{Cooking = {{rank = 95, max = 150}}}})
        """)
        self.assertEqual(self.ev("T.desc('CAMP-04', '279961')"), 'acquire 0/20: craft 20')   # CAMP-04a: a stack
        self.assertEqual(self.ev("T.desc('CAMP-04', '279981')"), 'met 4/4')      # kept, never sold
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '4 keep')

    def test_below_cooking_90_the_basic_campfire(self):
        self.plan(f"""
            T.me('A', 20, {{{{'279981', 4}}}}); T.recipes('A', {FIRES})
            T.s:set('skills', 'A-R', {{Cooking = {{rank = 60, max = 75}}}})
        """)
        # CAMP-04a (11-18: "campfires can stack so why not just have a stack too?"): 4 of 20 is under half: made again
        self.assertEqual(self.ev("T.desc('CAMP-04', '279981')"), 'acquire 4/20: craft 16')
        self.assertEqual(self.ev("T.desc('CAMP-04', '279961')"), 'none')

    def test_campfire_kits_are_made_again_only_at_half(self):
        self.plan(f"""
            T.me('A', 20, {{{{'279981', 11}}}}); T.recipes('A', {FIRES})
            T.s:set('skills', 'A-R', {{Cooking = {{rank = 60, max = 75}}}})
        """)
        self.assertEqual(self.ev("T.desc('CAMP-04', '279981')"), 'missing 11/20')   # 11 of 20: kept, nothing made
        self.plan(f"""
            T.me('A', 20, {{{{'279981', 10}}}}); T.recipes('A', {FIRES})
            T.s:set('skills', 'A-R', {{Cooking = {{rank = 60, max = 75}}}})
        """)
        self.assertEqual(self.ev("T.desc('CAMP-04', '279981')"), 'acquire 10/20: craft 10')


class FlintTests(CampCase):
    def test_flint_and_tinder_lives_in_the_bank(self):
        self.plan("T.me('A', 20, {{'4471', 1}}); T.recipes('A', {})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_it_comes_out_to_make_campfires(self):
        self.plan(f"T.me('A', 20, {{}}, {{{{'4471', 1}}}}); T.recipes('A', {FIRES})")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')
        self.assertEqual(self.ev("T.desc('CAMP-04', '279961')"), 'acquire 0/20: craft 20')

    def test_it_goes_back_once_the_bags_hold_the_camp_count(self):
        self.plan(f"T.me('A', 20, {{{{'4471', 1}}, {{'279961', 20}}}}); T.recipes('A', {FIRES})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')

    def test_a_maker_without_one_buys_it(self):
        self.plan(f"T.me('A', 20, {{}}); T.recipes('A', {FIRES})")
        self.assertEqual(self.ev("T.desc('CAMP-10', '4471')"), 'acquire 0/1: vendor 1@60')

    def test_flint_and_tinder_is_never_mailed(self):
        self.plan("T.me('A', 20, {})")
        self.assertEqual(self.ev("NS.Rules.byId['CAMP-10'].mailable({}, {}, {item = '4471'}, 1)"), 0)
        self.assertEqual(self.ev("NS.Rules.byId['CAMP-10'].mailable({}, {}, {item = '2589'}, 4)"), 4)


if __name__ == '__main__':
    unittest.main()
