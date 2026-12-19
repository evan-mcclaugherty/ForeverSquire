"""Potions and bandages made by our own (RULES.md FIGHT-03, FIGHT-03c, FIGHT-04c; 11-27: "1. no 2. Ashgrove but only the
appropriate potion if he can, highest level, if not, then don't. 3. they only need 5 bandages per character, not a full
stack. characters can send the appropriate materials they need to ashgrove so enough for 5 each")."""
import unittest

from base import CoreCase, ADDON
from replay import toc_files

LOAD = chr(10).join(f'assert(loadfile("{(ADDON / f).as_posix()}"))("ArthasForever2", NS)' for f in toc_files(('Rules',)))

HELP = r"""
T.item = function(id, t) T.s:set('iteminfo', id, t) end
T.who = function(name, o)
    o = o or {}
    local key = name .. '-R'
    T.s:set('identity', key, {name = name, class = o.class or 'WARRIOR', level = o.level or 20, money = o.money or 5000,
        faction = 'Alliance'})
    local items = {}
    for i, it in ipairs(o.bags or {}) do items[i] = {item = it[1], count = it[2] or 1} end
    T.s:set('bags', key, {[0] = {size = 40, family = 0, items = items}})
    T.s:set('skills', key, o.skills or {})
    if o.recipes then T.s:set('recipes', key, o.recipes) end
    T.s:set('settings', key, o.settings or {})
    T.s:set('where', key, {zone = 'Stormwind City', town = 'Stormwind City', capital = true})
    return key
end
T.wantOf = function(rule, char, item)
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule and w.char == char and (item == nil or w.items[1] == item) then return w end
    end
end
T.srcs = function(w)
    local o = {}
    for _, s in ipairs(w and w.sources or {}) do
        o[#o + 1] = s.kind .. ' ' .. s.count .. (s.from and (' ' .. s.from) or '') .. (s.waiting and ' waiting' or '')
    end
    return table.concat(o, ', ')
end
T.crafts = function(char)
    local view = T.s:view()
    local ctx = NS.Rules.context(view, char, T.cur, {id = 'x'}, {holdingsOf = function(c)
        return NS.Planner.holdings(view, c) end})
    local out = {}
    for _, c in ipairs((NS.Prof.plan(ctx) or {}).crafts or {}) do
        out[#out + 1] = c.purpose .. ' ' .. tostring(c.product) .. ' x' .. tostring(c.n)
    end
    return table.concat(out, '; ')
end
T.item('118', {name = 'Minor Healing Potion', quality = 1, class = 0, sub = 1, stack = 5, sell = 5, req = 1})
T.item('858', {name = 'Lesser Healing Potion', quality = 1, class = 0, sub = 1, stack = 5, sell = 10, req = 3})
T.item('929', {name = 'Healing Potion', quality = 1, class = 0, sub = 1, stack = 5, sell = 50, req = 12})
T.item('1710', {name = 'Greater Healing Potion', quality = 1, class = 0, sub = 1, stack = 5, sell = 100, req = 21})
T.item('2453', {name = 'Bruiseweed', quality = 1, class = 7, sub = 9, stack = 20, sell = 10})
T.item('2450', {name = 'Briarthorn', quality = 1, class = 7, sub = 9, stack = 20, sell = 6})
T.item('3372', {name = 'Leaded Vial', quality = 1, class = 7, sub = 11, stack = 20, sell = 10})
T.s:addRef('prices', {['2453'] = {low7 = 20, v = 5000}, ['2450'] = {low7 = 15, v = 5000}, ['929'] = {low7 = 900}})
T.s:set('vendor', 67, {name = 'Ardwyn', place = {wx = 30, wy = 0, map = 1453, zone = 'Stormwind City'},
    items = {['3372'] = {price = 40}}})
T.s:set('sells', '3372', {67})
T.ALCH = {Alchemy = {[3447] = {name = 'Healing Potion', item = '929', learned = true, diff = 'yellow', qty = 1,
    reagents = {{item = '2453', count = 1}, {item = '2450', count = 1}, {item = '3372', count = 1}}}}}
"""


class PotionTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD)
        self.run_lua(HELP)

    def plan(self, setup, current='W-R'):
        self.run_lua(setup)
        self.run_lua(f"T.cur = '{current}'; T.plan('{current}')")

    SETUP = """
        T.s:set('settings', 'account', {levelers = {Alchemy = 'W-R'}})
        T.who('W', {class = 'MAGE', level = %d, skills = {Alchemy = {rank = 120, max = 150}}, recipes = T.ALCH})
        T.who('A', {level = %d, bags = {{'2453', 3}, {'2450', 2}}})
    """

    def test_the_alchemist_makes_each_its_top_potion_and_its_herbs_come_by_mail(self):
        # FIGHT-04c: A at 20 can use Healing Potion (12), its highest; Ashgrove makes it; A's own herbs go to him
        self.plan(self.SETUP % (25, 20))
        self.assertEqual(self.ev("T.wantOf('FIGHT-04', 'A-R').items[1]"), '929')
        self.assertIn('supply 929 x5', self.ev("T.crafts('W-R')"))                  # W at 25 uses Greater: none for him
        herbs = self.ev("T.srcs(T.wantOf('PROF-01', 'W-R', '2453'))")
        self.assertIn('mail 3 A-R', herbs)                                           # A's herbs sent to him
        self.assertNotIn('house', herbs)                                              # FIGHT-04c, "1. no"

    def test_none_when_he_cannot_make_the_top_one(self):
        # FIGHT-04c ("if not, then don't"): A at 22 uses Greater Healing (21); Ashgrove makes only Healing Potion
        self.plan(self.SETUP % (25, 22))
        self.assertNotIn('supply 929', self.ev("T.crafts('W-R')"))
        w = self.ev("T.wantOf('FIGHT-04', 'A-R')")
        self.assertTrue(w is None or w['items'][1] != '929')

    def test_a_full_stack_sends_only_what_the_potions_take(self):
        # MAIL-05b (11-27: "send the appropriate materials they need to ashgrove so enough for 5 each")
        self.plan((self.SETUP % (25, 20)).replace("{{'2453', 3}, {'2450', 2}}", "{{'2453', 20}, {'2450', 20}}"))
        self.assertIn('mail 5 A-R', self.ev("T.srcs(T.wantOf('PROF-01', 'W-R', '2453'))"))
        self.assertEqual(self.ev("T.wantOf('FIGHT-04', 'A-R', '929').acquire"), True)   # comes from Ashgrove by mail

    def test_what_they_hold_is_not_made_again(self):
        self.plan(self.SETUP % (25, 20) + "T.who('A', {level = 20, bags = {{'929', 3}, {'2453', 3}, {'2450', 2}}})")
        self.assertIn('supply 929 x2', self.ev("T.crafts('W-R')"))


class QuestItemTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD)
        self.run_lua(HELP)

    def test_a_quest_item_another_holds_comes_by_mail_as_many_as_asked(self):
        # MAIL-05c (11-27: "Gathering Materials needs 10 Linen Cloth, which you farm now"): B's 7 go, not in a full stack
        self.run_lua("""
            T.item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
            T.who('A', {level = 20, bags = {{'2589', 2}}})
            T.s:set('quests', 'A-R', {quests = {{id = 1921, title = 'Gathering Materials',
                items = {{name = 'Linen Cloth', need = 10}}}}})
            T.who('B', {level = 25, bags = {{'2589', 7}}})
            T.cur = 'A-R'; T.plan('A-R')""")
        w = "T.wantOf('MAIL-05c', 'A-R', '2589')"
        self.assertEqual(self.ev(w + '.count'), 8)
        self.assertEqual(self.ev('T.srcs(' + w + ')'), 'mail 7 B-R')
        self.assertTrue(self.ev(w + '.onlyMail'))                                       # never bought for it


class QuestItemHouseTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD)
        self.run_lua(HELP)
        self.run_lua("""
            NS.Store.KINDS.pantry = 'character'                                 -- Game/Pantry.lua's fact
            NS.QData.loaded = function() return true end
            NS.QData.quest = function(id) if id == 1921 then return {id = 1921, i = {2589}} end end
            T.item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
            T.who('A', {level = 20, bags = {{'2589', 2}}})
            T.s:set('quests', 'A-R', {quests = {{id = 1921, title = 'Gathering Materials',
                items = {{name = 'Linen Cloth', need = 10}}}}})""")

    def plan(self, price, worth):
        self.run_lua(f"T.s:addRef('prices', {{['2589'] = {{low7 = {price}, v = 5000}}}}); "
                     f"T.s:set('pantry', 'A-R', {{items = {{}}, itemWorth = {worth}}}); T.cur = 'A-R'; T.plan('A-R')")
        return self.ev("T.srcs(T.wantOf('MAIL-05c', 'A-R', '2589'))")

    def test_none_of_ours_holds_it_bought_under_its_worth(self):
        # QUEST-11c (11-27: "3. that works", to "only when its price is less than the gold your time would earn")
        self.assertEqual(self.plan(30, 50), 'house 8')
        self.assertIn('bought under', self.ev("T.wantOf('MAIL-05c', 'A-R', '2589').why"))

    def test_over_its_worth_it_is_not_bought(self):
        self.assertEqual(self.plan(100, 50), 'house 8 waiting')                       # shown, never bought (QUEST-11b)

    def test_no_spot_measured_none_is_bought(self):
        # QUEST-11b: with no Make Money spot measured, nothing is bought
        self.run_lua("T.s:addRef('prices', {['2589'] = {low7 = 30, v = 5000}}); T.cur = 'A-R'; T.plan('A-R')")
        self.assertIsNone(self.ev("T.wantOf('MAIL-05c', 'A-R', '2589')"))


class BandageTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD)
        self.run_lua(HELP)

    def test_five_bandages_and_their_cloth_kept(self):
        # FIGHT-03 (11-27: "they only need 5 bandages per character, not a full stack"); FIGHT-03c: the cloth for them
        self.run_lua("""
            T.item('1251', {name = 'Linen Bandage', quality = 1, class = 0, sub = 7, stack = 20, sell = 1})
            T.item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
            T.who('A', {level = 20, skills = {['First Aid'] = {rank = 60, max = 75}}, bags = {{'2589', 12}},
                recipes = {['First Aid'] = {[3275] = {name = 'Linen Bandage', item = '1251', learned = true, diff = 'yellow',
                    reagents = {{item = '2589', count = 1}}}}}})
            T.cur = 'A-R'; T.plan('A-R')""")
        self.assertEqual(self.ev("T.wantOf('FIGHT-03', 'A-R').count"), 5)
        kept = self.ev("""(function() local n = 0 for _, w in ipairs(T.p.wants) do
            if w.rule == 'FIGHT-03c' and w.items[1] == '2589' then n = n + w.count end end return n end)()""")
        self.assertEqual(kept, 5)


if __name__ == '__main__':
    unittest.main()
