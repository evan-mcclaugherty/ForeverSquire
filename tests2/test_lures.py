"""FIGHT-43 (the player, 11-16): the fisherman carries a stack of the best lure it can use that a vendor sells;
lures it can use are never sold; a lure on another character goes to the fisherman."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

SETUP = """
local function item(id, t) T.s:set('iteminfo', id, t) end
item('6532', {name = 'Bright Baubles', quality = 1, class = 0, sub = 0, sell = 62, stack = 20})
item('6530', {name = 'Nightcrawlers', quality = 1, class = 0, sub = 0, sell = 12, stack = 20})
item('6533', {name = 'Aquadynamic Fish Attractor', quality = 1, class = 0, sub = 0, sell = 75, stack = 20})
T.s:set('item', '6532', {tooltip = true, lure = 75, reqFishing = 100})
T.s:set('item', '6530', {tooltip = true, lure = 50, reqFishing = 50})
T.s:set('item', '6533', {tooltip = true, lure = 100, reqFishing = 100})
T.s:set('vendor', 3000, {name = 'Old Man Heming', items = {['6530'] = {price = 50, lot = 1}, ['6532'] = {price = 250, lot = 1}}})
T.s:set('sells', '6530', {3000}); T.s:set('sells', '6532', {3000})
T.s:set('settings', 'account', {fisherman = 'Tidwell-R'})
T.who = function(name, fishing, bags)
    T.char(name, 50000, bags)
    T.s:set('identity', name .. '-R', {name = name, class = 'PALADIN', level = 20, money = 50000})
    if fishing then T.s:set('skills', name .. '-R', {Fishing = {rank = fishing, max = 150}}) end
end
T.ofRule = function(rule)
    local o = {}
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule then o[#o + 1] = w.items[1] .. ' ' .. w.count .. ' ' .. w.status .. ' ' .. w.where end
    end
    return table.concat(o, '; ')
end
"""


class LureTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SETUP)

    def test_the_fishermans_lures_are_kept_not_sold(self):
        self.run_lua("T.who('Tidwell', 120, {{'6532', 1}}); T.plan('Tidwell-R')")
        self.assertEqual(self.ev("T.parts('Tidwell-R|bags|0|1')"), '1 keep')
        self.assertIn('for fishing', self.ev("NS.Why.stack(T.p, 'Tidwell-R|bags|0|1')"))      # part of his stack

    def test_a_stack_of_the_best_lure_a_vendor_sells(self):
        # Aquadynamic is better but no vendor sells it here: Bright Baubles it is, a stack topped off
        self.run_lua("T.who('Tidwell', 120, {{'6532', 1}}); T.plan('Tidwell-R')")
        self.assertIn('6532 20 acquire bags', self.ev("T.ofRule('FIGHT-43')"))

    def test_a_stack_held_is_never_bought_again(self):
        # 11-16: "instead of topping me of to a total of 20 it bought so many and now i'm broke" (the keep took
        # every bauble bought, so the stack's want never saw them)
        self.run_lua("T.who('Tidwell', 120, {{'6532', 20}, {'6532', 20}, {'6532', 20}, {'6532', 6}}); T.plan('Tidwell-R')")
        self.assertEqual(self.ev("T.ofRule('FIGHT-43')").split('; ')[0], '6532 20 met bags')
        srcs = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'FIGHT-43' and w.acquire then return #w.sources end end end)()"
        self.assertEqual(self.ev(srcs), 0)
        self.run_lua("T.who('Tidwell', 120, {{'6532', 12}}); T.plan('Tidwell-R')")
        tops = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'FIGHT-43' and w.acquire then return w.sources[1].count end end end)()"
        self.assertEqual(self.ev(tops), 8)                                            # topped off to 20, no more

    def test_only_what_its_fishing_can_use(self):
        self.run_lua("T.who('Tidwell', 60, {}); T.plan('Tidwell-R')")
        self.assertEqual(self.ev("T.ofRule('FIGHT-43')"), '6530 20 acquire bags')

    def test_a_lure_on_another_character_goes_to_the_fisherman_when_it_is_his_best(self):
        self.run_lua("T.who('Tidwell', 60, {}); T.who('Bumblewit', nil, {{'6530', 5}}); T.plan('Bumblewit-R')")
        s = self.ev("T.p.stacks['Bumblewit-R|bags|0|1'].parts[1]")
        self.assertEqual(s['fate'], 'mail')
        self.assertEqual(s['to'], 'Tidwell-R')

    def test_a_lower_lure_is_sold_when_he_is_the_only_fisherman(self):
        # Tidwell (120) uses Bright Baubles; his Nightcrawlers are lower: sold, not kept, not mailed
        self.run_lua("T.who('Tidwell', 120, {{'6532', 5}, {'6530', 10}}); T.plan('Tidwell-R')")
        self.assertEqual(self.ev("T.parts('Tidwell-R|bags|0|1')"), '5 keep')
        self.assertIn(self.ev("T.p.stacks['Tidwell-R|bags|0|2'].parts[1].fate"), ('vendor', 'sell', 'bank'))

    def test_a_lower_lure_goes_to_a_lower_fisherman_alt(self):
        self.run_lua("T.who('Tidwell', 120, {{'6530', 10}}); T.who('Ashgrove', 60, {}); T.plan('Tidwell-R')")
        s = self.ev("T.p.stacks['Tidwell-R|bags|0|1'].parts[1]")
        self.assertEqual(s['fate'], 'mail')
        self.assertEqual(s['to'], 'Ashgrove-R')

    def test_no_guess_before_the_tooltip_is_read(self):
        self.run_lua("T.s:set('item', '6532', {}); T.s:set('item', '6530', {}); T.who('Tidwell', 120, {}); T.plan('Tidwell-R')")
        self.assertEqual(self.ev("T.ofRule('FIGHT-43')"), '')


if __name__ == '__main__':
    unittest.main()
