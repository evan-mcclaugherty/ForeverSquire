"""BAG-37 (11-20, Sparkwright, a level 6 mage, just learned Comprehend Scroll: "should we add this in so when we get a
scroll in our bags the todo has up comprehend it? ... should we have all characters mail their scrolls to Sparkwright?";
"1 and 2, go"): a scroll to read goes to the mage, who reads it with one press a scroll."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

SETUP = """
T.s:set('iteminfo', '900001', {name = 'Scroll: TOPAZ YORAK', quality = 1, class = 0, sub = 0, sell = 25, stack = 1})
T.s:set('iteminfo', '900002', {name = 'Scroll: UPDOG', quality = 1, class = 0, sub = 0, sell = 25, stack = 1})
T.s:set('iteminfo', '900003', {name = 'Scroll: CWAL', quality = 1, class = 0, sub = 0, sell = 25, stack = 1})
T.s:set('iteminfo', '6948', {name = 'Hearthstone', quality = 1, class = 15, sub = 0, sell = 0, stack = 1})
T.who = function(name, class, level, reads, bags)
    T.char(name, 5000, bags)
    T.s:set('identity', name .. '-R', {name = name, class = class, level = level, money = 5000})
    if reads then T.s:set('spells', name .. '-R', {known = {['Comprehend Scroll'] = true}}) end
end
T.rows = function(char, town)
    local e = NS.Errands.build(T.p, T.view, {char = char, here = {wx = 0, wy = 0}, dist = function() return 0 end, town = town})
    local out = {}
    for _, r in ipairs(e.rows) do out[#out + 1] = r.title end
    return table.concat(out, ' | ')
end
"""


class ScrollTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SETUP)

    def test_the_mage_reads_it_where_he_stands(self):
        self.run_lua("""T.who('Sparkwright', 'MAGE', 6, true, {{'6948', 1}, {'900001', 1}}); T.plan('Sparkwright-R')""")
        self.assertEqual(self.ev("T.parts('Sparkwright-R|bags|0|2')"), '1 keep')
        self.assertIn('Comprehend Scroll: TOPAZ YORAK', self.ev("T.rows('Sparkwright-R', nil)"))          # out of town
        self.assertIn('Comprehend Scroll: TOPAZ YORAK', self.ev("T.rows('Sparkwright-R', 'Stormwind City')"))

    def test_a_mage_keeps_his_scroll_of_liminal_passage_up_to_two_stacks(self):
        # BAG-37c (11-27: "the only scrolls i think we need to keep from comprehension as a mage for sure is the Scroll of
        # Liminal Passage, so never get rid of those unless we have like 2 full stacks, then we can sell them")
        self.run_lua("""
            T.s:set('iteminfo', '900010', {name = 'Scroll of Liminal Passage', quality = 1, class = 0, sub = 0, sell = 25, stack = 5})
            T.s:set('iteminfo', '900011', {name = 'Scroll of Imbue Frost', quality = 1, class = 0, sub = 0, sell = 25, stack = 5})
            T.who('Sparkwright', 'MAGE', 19, true, {{'6948', 1}, {'900010', 5}, {'900010', 5}, {'900010', 3}, {'900011', 2}})
            T.plan('Sparkwright-R')""")
        kept = 0
        for slot in (2, 3, 4):
            for part in self.ev(f"T.parts('Sparkwright-R|bags|0|{slot}')").split('; '):
                if ' keep' in part:
                    kept += int(part.split(' ')[0])
        self.assertEqual(kept, 10)                                                # two stacks of 5
        self.assertIn('Liminal Passage: kept', self.ev("NS.Why.stack(T.p, 'Sparkwright-R|bags|0|2')"))
        self.assertNotIn('keep', self.ev("T.parts('Sparkwright-R|bags|0|5')"))      # another read scroll: as before
        # not a mage: not kept by it
        self.run_lua("""T.who('Bumblewit', 'ROGUE', 26, false, {{'6948', 1}, {'900010', 3}}); T.plan('Bumblewit-R')""")
        self.assertNotIn('Liminal Passage: kept', self.ev("NS.Why.stack(T.p, 'Bumblewit-R|bags|0|2')"))

    def test_another_character_mails_them_once_three_wait(self):
        self.run_lua("""T.who('Sparkwright', 'MAGE', 6, true, {{'6948', 1}})
            T.who('Bumblewit', 'ROGUE', 26, false, {{'6948', 1}, {'900001', 1}, {'900002', 1}, {'900003', 1}}); T.plan('Bumblewit-R')""")
        for slot in (2, 3, 4):
            s = self.ev(f"T.p.stacks['Bumblewit-R|bags|0|{slot}'].parts[1]")
            self.assertEqual((s['fate'], s['to']), ('mail', 'Sparkwright-R'))
        self.assertIn('Sparkwright comprehends it', self.ev("NS.Why.stack(T.p, 'Bumblewit-R|bags|0|2')"))

    def test_fewer_than_three_wait_with_their_holder_and_are_never_sold(self):
        self.run_lua("""T.who('Sparkwright', 'MAGE', 6, true, {{'6948', 1}})
            T.who('Bumblewit', 'ROGUE', 26, false, {{'6948', 1}, {'900001', 1}, {'900002', 1}}); T.plan('Bumblewit-R')""")
        self.assertEqual(self.ev("T.p.stacks['Bumblewit-R|bags|0|2'].parts[1].fate"), 'keep')
        self.assertIn('mailed once 3 wait', self.ev("NS.Why.stack(T.p, 'Bumblewit-R|bags|0|2')"))
        self.assertTrue(self.ev("NS.Bag.neverSell(NS.Rules.context(T.view, 'Bumblewit-R', 'Bumblewit-R', {id = 'x'}, "
                                "{holdingsOf = function() return {} end}), '900001')"))

    def test_a_scroll_the_game_refused_waits_for_the_next_level(self):
        self.run_lua("""T.who('Sparkwright', 'MAGE', 6, true, {{'6948', 1}, {'900001', 1}})
            T.s:set('comprehendRefused', 'Sparkwright-R|900001', {level = 6, rank = 3, at = T.now}); T.plan('Sparkwright-R')""")
        self.assertNotIn('Comprehend', self.ev("T.rows('Sparkwright-R', nil)"))
        self.assertNotEqual(self.ev("T.p.stacks['Sparkwright-R|bags|0|2'].parts[1].fate"), 'sell')
        self.assertEqual(self.ev(self.WANT + ".where"), 'bank')                  # BAG-37a: in the bank meanwhile
        self.run_lua("""local id = NS.U.copy(T.s:get('identity', 'Sparkwright-R')); id.level = 7
            T.s:set('identity', 'Sparkwright-R', id); T.plan('Sparkwright-R')""")
        self.assertIn('Comprehend Scroll: TOPAZ YORAK', self.ev("T.rows('Sparkwright-R', nil)"))

    WANT = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'BAG-37' and tostring(w.items[1]) == '900001' then return w end end end)()"

    def test_a_refusal_holds_every_scroll_of_its_item_level_and_one_is_tried_first_after_a_level(self):
        # BAG-37a (11-25: "Trying to comprehend scrolls that are too high in skill level for me, they should probably be
        # put in the bank for later"): 4 refused, all item level 20; the read ones item level 10
        self.run_lua("""T.s:set('iteminfo', '900001', {name = 'Scroll: TOPAZ YORAK', quality = 1, class = 0, sub = 4, sell = 15, stack = 1, ilvl = 20})
            T.s:set('iteminfo', '900002', {name = 'Scroll: UPDOG', quality = 1, class = 0, sub = 4, sell = 15, stack = 1, ilvl = 20})
            T.s:set('iteminfo', '900003', {name = 'Scroll: CWAL', quality = 1, class = 0, sub = 4, sell = 15, stack = 1, ilvl = 10})
            T.who('Sparkwright', 'MAGE', 14, true, {{'6948', 1}, {'900001', 1}, {'900002', 1}, {'900003', 1}})
            T.s:set('comprehendRefused', 'Sparkwright-R|900001', {level = 14, rank = 0, at = T.now}); T.plan('Sparkwright-R')""")
        rows = self.ev("T.rows('Sparkwright-R', nil)")
        self.assertIn('Comprehend Scroll: CWAL', rows)                           # item level 10: read
        self.assertNotIn('UPDOG', rows)                                          # item level 20: waits, never pressed
        self.assertEqual(self.ev(self.WANT + ".where"), 'bank')
        self.assertIn('was too hard, so this one waits in the bank', self.ev("NS.Why.stack(T.p, 'Sparkwright-R|bags|0|3')"))
        self.run_lua("""local id = NS.U.copy(T.s:get('identity', 'Sparkwright-R')); id.level = 15
            T.s:set('identity', 'Sparkwright-R', id); T.plan('Sparkwright-R')""")
        rows = self.ev("T.rows('Sparkwright-R', nil)")
        self.assertIn('Comprehend Scroll: TOPAZ YORAK', rows)                   # the lowest is tried first
        self.assertNotIn('UPDOG', rows)                                          # the rest after it reads
        self.assertIn('while Scroll: TOPAZ YORAK is tried first', self.ev("NS.Why.stack(T.p, 'Sparkwright-R|bags|0|3')"))

    def test_a_mage_before_level_6_keeps_his_for_later(self):
        self.run_lua("""T.who('Sparkwright', 'MAGE', 4, false, {{'6948', 1}, {'900001', 1}}); T.plan('Sparkwright-R')""")
        self.assertNotIn('Comprehend', self.ev("T.rows('Sparkwright-R', nil)"))
        self.assertIn('once you learn Comprehend Scroll', self.ev("NS.Why.stack(T.p, 'Sparkwright-R|bags|0|2')"))


FEATHER = """
T.s:set('iteminfo', '17056', {name = 'Light Feather', quality = 1, class = 15, sub = 0, sell = 3, stack = 20})
NS.Rules.add{id = 'T-SELL', title = 'the house would buy it', fate = function(ctx, st)
    ctx:offer{fate = 'sell', value = 1000000} end}
"""


class FeatherTests(CoreCase):
    """BAG-38 (11-22: "light feathers are used for mages to go once an hour and learn comprehension ... so i think all
    feathers must go to the mage")."""
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SETUP + FEATHER)

    def fate(self, stack):
        p = self.ev(f"T.p.stacks['{stack}'].parts[1]")
        return p['fate'], p['to']

    def test_a_few_wait_with_their_holder_and_are_never_sold(self):
        self.run_lua("""T.who('Tidwell', 'MAGE', 20, true, {{'6948', 1}})
            T.who('Idlewood', 'DRUID', 17, false, {{'6948', 1}}, nil); T.s:set('bank', 'Idlewood-R', T.container({{'17056', 2}}))
            T.plan('Idlewood-R')""")
        self.assertEqual(self.fate('Idlewood-R|bank|0|1'), ('keep', None))
        self.assertIn("For Tidwell's Study: mailed once 5 wait", self.ev("NS.Why.stack(T.p, 'Idlewood-R|bank|0|1')"))
        self.assertEqual(self.ev('#T.p.violations'), 0)

    def test_five_go_to_the_mage(self):
        self.run_lua("""T.who('Tidwell', 'MAGE', 20, true, {{'6948', 1}})
            T.who('Idlewood', 'DRUID', 17, false, {{'6948', 1}, {'17056', 3}, {'17056', 2}}); T.plan('Idlewood-R')""")
        self.assertEqual(self.fate('Idlewood-R|bags|0|2'), ('mail', 'Tidwell-R'))
        self.assertEqual(self.fate('Idlewood-R|bags|0|3'), ('mail', 'Tidwell-R'))

    def test_the_mage_and_a_priest_keep_their_own(self):
        self.run_lua("""T.who('Tidwell', 'MAGE', 20, true, {{'6948', 1}, {'17056', 9}})
            T.who('Holy', 'PRIEST', 20, false, {{'6948', 1}, {'17056', 9}}); T.plan('Tidwell-R')""")
        self.assertEqual(self.fate('Tidwell-R|bags|0|2')[0], 'keep')
        self.assertEqual(self.fate('Holy-R|bags|0|2')[0], 'keep')

    def test_the_mage_who_knows_study_is_sent_to_the_library_when_it_is_ready(self):
        # BAG-38a (11-22: "5. yes study reminder and buy feathers")
        self.run_lua("""T.who('Sparkwright', 'MAGE', 12, true, {{'6948', 1}, {'17056', 3}})
            T.s:set('spells', 'Sparkwright-R', {known = {['Comprehend Scroll'] = true, Study = true}})
            T.s:set('identity', 'Sparkwright-R', {name = 'Sparkwright', class = 'MAGE', level = 12, money = 5000, faction = 'Alliance'})
            T.s:set('where', 'Sparkwright-R', {zone = 'Stormwind City', map = 1453, x = 0.5, y = 0.7})
            T.plan('Sparkwright-R')""")
        r = "(function() for _, x in ipairs(T.p.reminders) do if x.id == 'study' then return x end end end)()"
        self.assertEqual(self.ev(r + '.text'), 'Cast Study in the library')
        self.assertEqual(self.ev(r + '.place.map'), 1453)
        self.assertIn('Garion Wendell', self.ev(r + '.place.name'))
        want = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'BAG-38a' then return w end end end)()"
        self.assertEqual(self.ev(want + '.count'), 10)                       # 10 feathers kept in the bags
        # cast: an hour on, no reminder
        self.run_lua("T.s:set('study', 'Sparkwright-R', {readyAt = T.now + 3000}); T.plan('Sparkwright-R')")
        self.assertIsNone(self.ev(r))

    def test_study_is_a_stop_only_in_a_librarys_town_his_ironforge_spot_and_learned_ones(self):
        # BAG-38b (11-25: "76.0, and 11.0 are where I study in ironforge ... whenever i'm near one on cooldown the todo can
        # divert me")
        self.run_lua("""T.who('Sparkwright', 'MAGE', 14, true, {{'6948', 1}, {'17056', 3}})
            T.s:set('spells', 'Sparkwright-R', {known = {['Comprehend Scroll'] = true, Study = true}})
            T.s:set('identity', 'Sparkwright-R', {name = 'Sparkwright', class = 'MAGE', level = 14, money = 5000, faction = 'Alliance'})
            T.s:set('where', 'Sparkwright-R', {zone = 'Ironforge', map = 1455, x = 0.70, y = 0.20}); T.plan('Sparkwright-R')""")
        r = "(function() for _, x in ipairs(T.p.reminders) do if x.id == 'study' then return x end end end)()"
        self.assertEqual((self.ev(r + '.place.x'), self.ev(r + '.place.y')), (0.76, 0.11))
        self.run_lua("T.s:set('where', 'Sparkwright-R', {zone = 'Dun Morogh', map = 1426, x = 0.5, y = 0.5}); T.plan('Sparkwright-R')")
        self.assertIsNone(self.ev(r))                                            # out of a library's town: no trip
        self.run_lua("""T.s:set('studySpots', 'account', {{map = 1457, x = 0.40, y = 0.80, zone = 'Darnassus', sub = 'Temple'}})
            T.s:set('where', 'Sparkwright-R', {zone = 'Darnassus', map = 1457, x = 0.5, y = 0.5}); T.plan('Sparkwright-R')""")
        self.assertEqual(self.ev(r + '.place.name'), 'the library (Temple)')     # a spot he cast it in, learned

    def test_no_study_reminder_without_the_spell_or_a_feather(self):
        self.run_lua("""T.who('Sparkwright', 'MAGE', 12, true, {{'6948', 1}, {'17056', 3}}); T.plan('Sparkwright-R')""")
        self.assertIsNone(self.ev("(function() for _, x in ipairs(T.p.reminders) do if x.id == 'study' then return x end end end)()"))
        self.run_lua("""T.who('Sparkwright', 'MAGE', 12, true, {{'6948', 1}})
            T.s:set('spells', 'Sparkwright-R', {known = {Study = true}}); T.plan('Sparkwright-R')""")
        self.assertIsNone(self.ev("(function() for _, x in ipairs(T.p.reminders) do if x.id == 'study' then return x end end end)()"))

    def test_with_no_mage_they_are_kept(self):
        self.run_lua("""T.who('Idlewood', 'DRUID', 17, false, {{'6948', 1}, {'17056', 7}}); T.plan('Idlewood-R')""")
        self.assertEqual(self.fate('Idlewood-R|bags|0|2'), ('keep', None))


    SCALES = "T.s:set('iteminfo', '17057', {name = 'Shiny Fish Scales', quality = 1, class = 15, sub = 0, sell = 3, stack = 20}); "

    def test_the_shaman_keeps_one_stack_of_shiny_fish_scales_in_his_bags(self):
        # BAG-39 (11-23: "Shaman should keep at most 1 stack in bags")
        self.run_lua(self.SCALES + """T.who('Ashgrove', 'SHAMAN', 25, false, {{'6948', 1}, {'17057', 20}, {'17057', 7}})
            T.plan('Ashgrove-R')""")
        self.assertEqual(self.fate('Ashgrove-R|bags|0|2'), ('keep', None))
        self.assertIn('Water Breathing', self.ev("NS.Why.stack(T.p, 'Ashgrove-R|bags|0|2')"))
        self.assertNotEqual(self.fate('Ashgrove-R|bags|0|3')[0], 'keep')       # past the stack: the other rules decide
        # in the bank: one stack comes out to his bags
        self.run_lua(self.SCALES + """T.who('Ashgrove', 'SHAMAN', 25, false, {{'6948', 1}})
            T.s:set('bank', 'Ashgrove-R', T.container({{'17057', 9}})); T.plan('Ashgrove-R')""")
        self.assertEqual(self.ev("T.parts('Ashgrove-R|bank|0|1')"), '9 keep take')

    def test_another_character_mails_its_scales_to_the_shaman_while_he_is_short(self):
        # BAG-39 (11-23: "they should be sent to to him")
        self.run_lua(self.SCALES + """T.who('Ashgrove', 'SHAMAN', 25, false, {{'6948', 1}, {'17057', 3}})
            T.who('Idlewood', 'DRUID', 20, false, {{'6948', 1}, {'17057', 6}}); T.plan('Idlewood-R')""")
        self.assertEqual(self.fate('Idlewood-R|bags|0|2'), ('mail', 'Ashgrove-R'))
        # fewer than 5 wait with their holder
        self.run_lua(self.SCALES + """T.who('Idlewood', 'DRUID', 20, false, {{'6948', 1}, {'17057', 2}}); T.plan('Idlewood-R')""")
        self.assertEqual(self.fate('Idlewood-R|bags|0|2'), ('keep', None))
        self.assertIn("For Ashgrove's Water Breathing: mailed once 5 wait", self.ev("NS.Why.stack(T.p, 'Idlewood-R|bags|0|2')"))
        # the shaman holds a stack: no more go
        self.run_lua(self.SCALES + """T.who('Ashgrove', 'SHAMAN', 25, false, {{'6948', 1}, {'17057', 20}})
            T.who('Idlewood', 'DRUID', 20, false, {{'6948', 1}, {'17057', 6}}); T.plan('Idlewood-R')""")
        self.assertNotEqual(self.fate('Idlewood-R|bags|0|2'), ('mail', 'Ashgrove-R'))


if __name__ == '__main__':
    unittest.main()
