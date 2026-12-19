"""BAG-32 (the player, 11-16): anything "Locked, Requires Pick Lock" goes to the rogue, who picks it, then
opens it."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

SETUP = """
T.s:set('iteminfo', '13875', {name = 'Sturdy Locked Chest', quality = 1, class = 15, sub = 0, sell = 1, stack = 1})
T.s:set('item', '13875', {tooltip = true, locked = true, lockSkill = 70})
T.s:set('iteminfo', '6948', {name = 'Hearthstone', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
T.who = function(name, class, level, lock, bags, bank)
    T.char(name, 5000, bags, bank)
    T.s:set('identity', name .. '-R', {name = name, class = class, level = level, money = 5000})
    if lock then
        T.s:set('skills', name .. '-R', {Lockpicking = {rank = lock, max = level * 5}})
        T.s:set('spells', name .. '-R', {known = {['Pick Lock'] = true}})
    end
end
T.rows = function(char, town)
    local e = NS.Errands.build(T.p, T.view, {char = char, here = {wx = 0, wy = 0}, dist = function() return 0 end, town = town})
    local out = {}
    for _, r in ipairs(e.rows) do out[#out + 1] = r.title end
    return table.concat(out, ' | ')
end
"""


class LockedTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SETUP)

    def test_a_fished_up_chest_goes_to_the_rogue(self):
        self.run_lua("""T.who('Tidwell', 'PALADIN', 30, nil, {{'6948', 1}, {'13875', 2}})
            T.who('Bumblewit', 'ROGUE', 30, 120, {{'6948', 1}}); T.plan('Tidwell-R')""")
        s = self.ev("T.p.stacks['Tidwell-R|bags|0|2'].parts[1]")
        self.assertEqual(s['fate'], 'mail')
        self.assertEqual(s['to'], 'Bumblewit-R')
        self.assertIn('Bumblewit picks it', self.ev("NS.Why.stack(T.p, 'Tidwell-R|bags|0|2')"))

    def test_the_rogue_picks_it_anywhere(self):
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 30, 120, {{'6948', 1}, {'13875', 1}}); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 keep')
        self.assertIn('Pick the lock: Sturdy Locked Chest', self.ev("T.rows('Bumblewit-R', nil)"))   # out of town too

    def test_too_hard_for_now_waits_in_the_bank(self):
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 12, 40, {{'6948', 1}, {'13875', 1}}); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 keep bank')
        self.assertNotIn('Pick the lock', self.ev("T.rows('Bumblewit-R', 'Stormwind City')"))

    def test_with_no_lockpicking_read_it_is_picked_at_once(self):
        # 11-16, Bumblewit: Pick Lock known, Lockpicking never read on Forever (Q-OTHER-23); the boxes went to
        # the bank. "the correct thing to do is immediately unlock them and open them"
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 23, nil, {{'6948', 1}, {'13875', 1}})
            T.s:set('spells', 'Bumblewit-R', {known = {['Pick Lock'] = true}}); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 keep')
        self.assertIn('Pick the lock: Sturdy Locked Chest', self.ev("T.rows('Bumblewit-R', 'Stormwind City')"))

    def test_a_box_the_game_refused_waits_in_the_bank_until_the_next_level(self):
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 23, nil, {{'6948', 1}, {'13875', 1}})
            T.s:set('spells', 'Bumblewit-R', {known = {['Pick Lock'] = true}})
            T.s:set('pickRefused', 'Bumblewit-R|13875', {level = 23, at = T.now}); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 keep bank')
        self.assertNotIn('Pick the lock', self.ev("T.rows('Bumblewit-R', 'Stormwind City')"))
        self.run_lua("""local id = NS.U.copy(T.s:get('identity', 'Bumblewit-R')); id.level = 24
            T.s:set('identity', 'Bumblewit-R', id); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 keep')

    def test_once_picked_it_opens(self):
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 30, 120, {{'6948', 1}})
            local b = T.s:get('bags', 'Bumblewit-R'); b = NS.U.copy(b)
            b[0].items[2] = {item = '13875', count = 1, lockedBox = false}
            T.s:set('bags', 'Bumblewit-R', b); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 open')

    def test_a_picked_box_beside_a_locked_one_of_its_kind_still_opens(self):
        # BAG-32a (11-17, Bumblewit with two Battered Junkboxes: "the 2nd box i didn't get one"): the keep held the
        # picked box and sent the locked one to the bank
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 30, 120, {{'6948', 1}})
            local b = NS.U.copy(T.s:get('bags', 'Bumblewit-R'))
            b[0].items[2] = {item = '13875', count = 1, lockedBox = false}
            b[0].items[3] = {item = '13875', count = 1, lockedBox = true}
            T.s:set('bags', 'Bumblewit-R', b); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|2')"), '1 open')
        self.assertEqual(self.ev("T.parts('Bumblewit-R|bags|0|3')"), '1 keep')
        rows = self.ev("T.rows('Bumblewit-R', nil)")
        self.assertIn('Open Sturdy Locked Chest', rows)
        self.assertIn('Pick the lock: Sturdy Locked Chest', rows)

    def test_the_rogue_who_can_already_pick_it_gets_it(self):
        self.run_lua("""T.who('Tidwell', 'PALADIN', 30, nil, {{'13875', 1}})
            T.who('Rog1', 'ROGUE', 30, 140, {}); T.who('Rog2', 'ROGUE', 12, 40, {}); T.plan('Tidwell-R')""")
        self.assertEqual(self.ev("T.p.stacks['Tidwell-R|bags|0|1'].parts[1].to"), 'Rog1-R')

    def test_a_locked_box_says_has_loot_too_and_still_goes_to_the_rogue(self):
        # 11-16: Tidwell's fished chests were offered "Open": a locked box's slot reads as having loot
        self.run_lua("""T.who('Tidwell', 'PALADIN', 30, nil, {{'6948', 1}})
            local b = NS.U.copy(T.s:get('bags', 'Tidwell-R'))
            b[0].items[2] = {item = '13875', count = 2, lockedBox = true, loot = true}
            T.s:set('bags', 'Tidwell-R', b)
            T.who('Bumblewit', 'ROGUE', 30, 120, {{'6948', 1}}); T.plan('Tidwell-R')""")
        self.assertEqual(self.ev("T.p.stacks['Tidwell-R|bags|0|2'].parts[1].fate"), 'mail')

    def test_no_rogue_on_the_account_leaves_the_old_way(self):
        self.run_lua("""T.who('Tidwell', 'PALADIN', 30, nil, {{'13875', 1}}); T.plan('Tidwell-R')""")
        self.assertNotEqual(self.ev("T.p.stacks['Tidwell-R|bags|0|1'].parts[1].fate"), 'mail')


if __name__ == '__main__':
    unittest.main()
