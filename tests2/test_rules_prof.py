"""The craft plan (RULES.md PROF-01..40 but PROF-37, GEAR-24, GEAR-30, BAG-12, BAG-13, BAG-30, BANK-11,
BANK-13, BANK-22, MAIL-11, MAIL-29, AH-56, MONEY-22, MONEY-24): what each character crafts, for what, and
where its parts come from. The craft rules (Rules/Prof.lua, Rules/Recipes.lua) are loaded fresh into each
test with the house's source (AH-43) and the mail rules, on a clean rule book."""
import unittest

from base import CoreCase, ADDON

FILES = ['Rules/Prof.lua', 'Rules/Recipes.lua', 'Rules/House.lua']
LOAD = '\n'.join(f'assert(loadfile("{(ADDON / f).as_posix()}"))("ArthasForever2", NS)' for f in FILES)
MAIL = f'assert(loadfile("{(ADDON / "Rules/Mail.lua").as_posix()}"))("ArthasForever2", NS)'

HELP = r"""
T.item = function(id, t) T.s:set('iteminfo', id, t) end
-- A character: {class, level, money, bags = {{item, count}}, bank, skills, recipes, settings, town}
T.who = function(name, o)
    o = o or {}
    local key = name .. '-R'
    T.s:set('identity', key, {name = name, class = o.class or 'MAGE', level = o.level or 20, money = o.money or 0,
        faction = 'Alliance', market = 'M'})
    local items = {}
    for i, it in ipairs(o.bags or {}) do items[i] = {item = it[1], count = it[2] or 1, bound = it[3]} end
    T.s:set('bags', key, {[0] = {size = o.size or 16, family = 0, items = items}})
    if o.bank then T.s:set('bank', key, T.container(o.bank)) end
    if o.skills then T.s:set('skills', key, o.skills) end
    if o.recipes then T.s:set('recipes', key, o.recipes) end
    T.s:set('settings', key, o.settings or {})
    if o.town ~= false then T.s:set('where', key, {zone = 'Stormwind City', town = 'Stormwind City', capital = true})
    else T.s:set('where', key, {zone = 'Elwynn Forest'}) end
    return key
end
T.account = function(t) T.s:set('settings', 'account', t) end
-- A profession's window: {[spell] = {name, item, diff, learned (default true), reagents = {{item, count}}, ...}}
T.book = function(skill, max, list)
    local b = {_at = 1, _skill = skill, _max = max}
    for spell, r in pairs(list) do
        local e = {}
        for k, v in pairs(r) do e[k] = v end
        if e.learned == nil then e.learned = true end
        local g = {}
        for i, x in ipairs(e.reagents or {}) do g[i] = {item = x[1], count = x[2]} end
        e.reagents = g
        e.qty = e.qty or 1
        b[spell] = e
    end
    return b
end
T.price = function(t)
    local p = {}
    for k, v in pairs(t) do p[k] = {low7 = v, v = 1000} end
    T.s:addRef('prices', p)
end
T.vendor = function(npc, name, items, zone)
    local it = {}
    for k, v in pairs(items) do it[k] = {price = v} end
    T.s:set('vendor', npc, {name = name, place = {wx = 30, wy = 0, map = 1453, zone = zone or 'Stormwind City'}, items = it})
    for k in pairs(items) do
        local list = T.s:get('sells', k) or {}
        list[#list + 1] = npc
        T.s:set('sells', k, list)
    end
end
T.wants = function(rule)
    local o = {}
    for _, w in ipairs(T.p.wants) do
        if not rule or w.rule == rule then
            o[#o + 1] = w.char:match('^[^-]+') .. ' ' .. w.items[1] .. ' x' .. w.count .. ' ' .. w.where .. ' ' .. w.tier
                .. (w.noBuy and ' noBuy' or '') .. (w.onlyMail and ' onlyMail' or '') .. (w.acquire and '' or ' keep')
        end
    end
    return table.concat(o, ' | ')
end
T.rems = function(kind)
    local o = {}
    for _, r in ipairs(T.p.reminders) do
        if not kind or r.kind == kind then o[#o + 1] = r.text .. (r.grey and (' [' .. r.grey .. ']') or '') end
    end
    return table.concat(o, ' | ')
end
T.rem = function(text)
    for _, r in ipairs(T.p.reminders) do if r.text == text then return r end end
end
T.srcs = function(item)
    local o = {}
    for _, w in ipairs(T.p.wants) do
        if w.items[1] == item then
            for _, s in ipairs(w.sources or {}) do o[#o + 1] = s.kind .. (s.waiting and ' waiting' or '') end
        end
    end
    return table.concat(o, ', ')
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, ' | ')
end
T.dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
T.rows = function(extra)
    local o = {here = {wx = 0, wy = 0, map = 1453, zone = 'Stormwind City'}, dist = T.dist, town = 'Stormwind City'}
    for k, v in pairs(extra or {}) do o[k] = v end
    T.e = NS.Errands.build(T.p, T.view, o)
    local out = {}
    for _, r in ipairs(T.e.rows) do
        out[#out + 1] = (r.n and (r.n .. '. ') or '') .. r.title .. (r.grey and (' [' .. r.grey .. ']') or '')
    end
    return table.concat(out, ' | ')
end

-- The things a tailor uses.
T.item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
T.item('2996', {name = 'Bolt of Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 40})
T.item('2320', {name = 'Coarse Thread', quality = 1, class = 7, sub = 0, stack = 20, sell = 2})
T.item('7026', {name = 'Linen Belt', quality = 1, class = 4, sub = 1, stack = 1, sell = 20, equip = 'INVTYPE_WAIST'})
T.item('4343', {name = 'Brown Linen Pants', quality = 1, class = 4, sub = 1, stack = 1, sell = 30, equip = 'INVTYPE_LEGS'})
T.item('2579', {name = 'Green Linen Shirt', quality = 2, class = 4, sub = 1, stack = 1, sell = 40, equip = 'INVTYPE_BODY'})
T.item('1251', {name = 'Linen Bandage', quality = 1, class = 0, sub = 7, stack = 20, sell = 10})
T.item('2318', {name = 'Light Leather', quality = 1, class = 7, sub = 6, stack = 20, sell = 15})
T.item('2840', {name = 'Copper Bar', quality = 1, class = 7, sub = 7, stack = 20, sell = 10})
T.item('2851', {name = 'Copper Chain Belt', quality = 1, class = 4, sub = 3, stack = 1, sell = 50, equip = 'INVTYPE_WAIST'})
T.item('5956', {name = 'Blacksmith Hammer', quality = 1, class = 2, sub = 14, stack = 1, sell = 4})
T.s:set('place', 'house', {{wx = 60, wy = 0, map = 1453}})
T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}})
T.s:set('place', 'mailbox', {{wx = 20, wy = 0, map = 1453}})
"""

# A level 20 tailor at 100 of 150 (the line at 20 is 120), with two recipes and a green one.
TAILOR = """
T.account({levelers = {Tailoring = 'A-R'}})
T.price({['2589'] = 100})
T.vendor(67, 'Corina', {['2320'] = 10})
T.who('A', {money = 100000, size = 40, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
    [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}, {'2320', 1}}},
    [3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'yellow', reagents = {{'2589', 4}, {'2320', 2}}},
    [3003] = {name = 'Green Linen Shirt', item = '2579', diff = 'green', reagents = {{'2589', 1}}},
})}})
"""


class ProfCase(CoreCase):
    # The pace's own tests run with the 150 push off (PROF-04d): PushTests has it.
    push = False

    def setUp(self):
        super().setUp()
        self.run_lua(LOAD + HELP)
        if not self.push:
            self.run_lua('NS.Prof.LEGACY_PUSH = 0')

    def plan(self, setup, current='A-R'):
        self.run_lua(setup + f"\nT.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


class PaceTests(ProfCase):
    def test_the_pace_line_is_150_at_25_225_at_45_300_at_60(self):
        line = {lv: self.ev(f'NS.Prof.line({lv})') for lv in (1, 10, 25, 30, 40, 45, 50, 60, 70)}
        self.assertEqual(line, {1: 6, 10: 60, 25: 150, 30: 169, 40: 206, 45: 225, 50: 250, 60: 300, 70: 300})

    def test_only_the_six_crafts_earn_points(self):
        self.assertTrue(self.ev("NS.Prof.ELIGIBLE.Tailoring"))
        self.assertIsNone(self.ev("NS.Prof.ELIGIBLE.Cooking"))
        self.assertIsNone(self.ev("NS.Prof.ELIGIBLE.Mining"))

    def test_behind_the_line_the_cheapest_point_is_made(self):
        # belt: 6 linen + 1 thread = 610 a point; pants: 4 linen + 2 thread = 420 for 0.75 = 560 a point
        self.plan(TAILOR)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 14 Brown Linen Pants | Make 14 Linen Belt')   # PROF-38a: next first
        self.assertIn('A 2589 x56 bags prof', self.ev("T.wants('PROF-01')"))
        self.assertIn('A 2320 x28 bags prof', self.ev("T.wants('PROF-01')"))
        self.assertEqual(self.ev("T.rem('Make 14 Brown Linen Pants').why"), 'Tailoring skill 100 of 120 for your level')

    def test_a_vendor_part_is_bought_at_the_vendor_and_the_rest_at_the_house(self):
        self.plan(TAILOR)
        self.assertEqual(self.ev("T.srcs('2320')"), 'vendor, vendor')        # PROF-07a: the path's two crafts
        self.assertEqual(self.ev("T.srcs('2589')"), 'house, house')
        rows = self.ev('T.rows()')
        self.assertIn('Buy 28 Coarse Thread', rows)
        self.assertIn('Buy 56 Linen Cloth', rows)
        self.assertIn('Make 14 Brown Linen Pants', rows)

    def test_greens_are_never_made_for_skill_while_orange_or_yellow_gives_the_point(self):
        self.plan(TAILOR.replace("diff = 'yellow'", "diff = 'grey'").replace("diff = 'orange'", "diff = 'grey'"))
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_a_green_is_made_only_to_reach_another_recipe(self):
        self.plan(TAILOR.replace("diff = 'yellow'", "diff = 'grey'").replace("diff = 'orange'", "diff = 'grey'") + """
            T.s:addRef('guide.trainers', {[1346] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[1346] = {'Georgio Bolero', 'A', 6, 43, 74}})
            T.s:addRef('guide.lessons', {{{'Linen Bag', 90, 104, 0, 4238}}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 16 Green Linen Shirt')       # 4 points at 0.25
        self.assertEqual(self.ev("T.rem('Make 16 Green Linen Shirt').colour"), 'green')  # PROF-14a: made on at green

    def test_a_skill_craft_carries_the_colour_it_was_picked_at(self):
        # PROF-14a: the button stops a yellow pick that turns green
        self.plan(TAILOR)
        self.assertEqual(self.ev("T.rem('Make 14 Brown Linen Pants').colour"), 'yellow')

    def test_on_the_line_crafting_is_getting_ahead(self):
        self.plan(TAILOR.replace('rank = 100', 'rank = 125').replace("money = 100000", "money = 100000, bank = {{'2589', 60}}"))
        self.assertIn('ahead', self.ev("T.wants('PROF-01')"))
        self.assertNotIn(' prof', self.ev("T.wants('PROF-01')"))

    def test_getting_ahead_buys_nothing_at_the_house(self):
        # PROF-07 batch of 10 points, ahead: linen only at the house, so nothing is planned
        self.run_lua('NS.Prof.giveBack = function() return 0 end')          # PROF-15a has its own test
        self.plan(TAILOR.replace('rank = 100', 'rank = 125'))
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.plan(TAILOR.replace('rank = 100', 'rank = 125').replace("money = 100000", "money = 100000, bank = {{'2589', 60}}"))
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Linen Belt')        # PROF-16: the bank pays for it

    def test_at_the_cap_nothing_is_crafted_for_skill(self):
        self.plan(TAILOR.replace('rank = 100, max = 150', 'rank = 150, max = 150'))
        self.assertEqual(self.ev("T.rems('craft')"), '')


class PushTests(ProfCase):
    """PROF-04d, MONEY-02a (11-19: "we need to make a push for 150 in all crafts because i need the legacy points as soon
    as possible"; "1. yes" to right after class training, ahead of gear and Favor)."""
    push = True

    def test_a_craft_under_150_climbs_there_now_on_the_legacy_tier(self):
        self.plan(TAILOR.replace('rank = 100', 'rank = 125'))                     # on the line at level 20: still pushed
        self.assertIn(' legacy', self.ev("T.wants('PROF-01')"))
        self.assertNotIn(' ahead', self.ev("T.wants('PROF-01')"))
        whys = self.ev("(function() local o = {} for _, r in ipairs(T.p.reminders) do if r.kind == 'craft' then "
                       "o[#o+1] = r.why end end return table.concat(o, ' | ') end)()")
        self.assertIn('the legacy point at 150', whys)

    def test_the_legacy_tier_comes_right_after_class_training(self):
        tiers = list(self.ev('NS.Planner.TIERS').values())
        # MONEY-02g (11-27): his spells' reagents between training and the legacy push
        self.assertEqual(tiers[:6], ['must', 'fight', 'training', 'reagents', 'legacy', 'favor'])

    def test_at_150_the_line_takes_over_again(self):
        self.plan(TAILOR.replace('rank = 100, max = 150', 'rank = 150, max = 225'))
        self.assertNotIn(' legacy', self.ev("T.wants('PROF-01')"))


class HoldMaterialsTests(ProfCase):
    """PROF-01b (11-20: "still selling my linen cloth"): the materials of a known recipe that still gives skill."""
    SETUP = """
        T.item('2589', {name = 'Linen Cloth', class = 7, sub = 5, sell = 13, stack = 20})
        T.item('2835', {name = 'Rough Stone', class = 7, sub = 7, sell = 2, stack = 20})
        T.item('4357', {name = 'Rough Blasting Powder', class = 7, sub = 1, sell = 4, stack = 20})
        T.item('4358', {name = 'Rough Dynamite', class = 7, sub = 2, sell = 30, stack = 20})
        T.who('A', {skills = {Engineering = {rank = 1, max = 75}}, bags = {{'2589', 4}, {'2835', 6}},
            recipes = {Engineering = T.book(1, 75, {
                [3918] = {name = 'Rough Blasting Powder', item = '4357', diff = 'orange', reagents = {{'2835', 1}}},
                [3919] = {name = 'Rough Dynamite', item = '4358', diff = 'DIFF', reagents = {{'4357', 1}, {'2589', 1}}}})}})
        T.account({levelers = {Engineering = 'A-R'}})
    """

    def test_linen_for_a_known_skill_up_recipe_is_kept(self):
        self.plan(self.SETUP.replace('DIFF', 'orange'))
        part = "T.p.stacks['A-R|bags|0|1'].parts[1]"
        self.assertEqual(self.ev(f'{part}.fate'), 'keep')
        self.assertIn('Rough Dynamite', self.ev(f"NS.Why.stack(T.p, 'A-R|bags|0|1')"))

    def test_ore_it_smelts_itself_for_a_known_recipe_is_kept_before_it_is_mailed(self):
        # PROF-01c (11-20: "its having me send all my copper away")
        self.plan("""
            T.item('2770', {name = 'Copper Ore', class = 7, sub = 7, sell = 5, stack = 20})
            T.item('2840', {name = 'Copper Bar', class = 7, sub = 7, sell = 10, stack = 20})
            T.item('8067', {name = 'Crafted Light Shot', class = 6, sub = 3, sell = 0, stack = 200})
            T.who('A', {skills = {Engineering = {rank = 1, max = 75}, Mining = {rank = 15, max = 75}},
                bags = {{'2770', 20}, {'2770', 20}},
                recipes = {Engineering = T.book(1, 75, {
                    [3920] = {name = 'Crafted Light Shot', item = '8067', diff = 'orange', qty = 200, reagents = {{'2840', 1}}}}),
                    Mining = T.book(15, 75, {[2657] = {name = 'Smelt Copper', item = '2840', diff = 'orange', reagents = {{'2770', 1}}}})}})
            T.account({levelers = {Engineering = 'A-R'}})
        """)
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].fate"), 'keep')       # never mailed away
        self.assertEqual(self.ev("T.p.stacks['A-R|bags|0|2'].parts[1].fate"), 'keep')       # PROF-01f: all of it
        # PROF-01g (11-22): the 24 the smelting now uses are its craft's (PROF-01); the stockpile keeps the other 16,
        # in the bank (PROF-01h: crafting materials wait there, BANK-05)
        self.assertEqual(self.ev("T.wants('PROF-01b')"), 'A 2770 x16 bank prof keep')
        parts = ("(function() local o = {} for _, p in ipairs(T.p.stacks['A-R|bags|0|2'].parts) do o[#o+1] = p.count .. ' ' "
                 ".. tostring(p.move) .. ' ' .. p.rule end return table.concat(o, ', ') end)()")
        self.assertEqual(self.ev(parts), '4 nil PROF-01, 16 bank PROF-01b')       # the smelting's 4 stay; 16 go in
        self.assertIn('you smelt it into Copper Bar',
                      self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'PROF-01b' then return w.why end end end)()"))

    def test_the_one_furthest_behind_its_pace_gets_a_gatherers_bars_first(self):
        # PROF-04e (11-20: "whoever needs it to level their profession gets it first"; "furthest behind" - "2. yes")
        self.plan("""
            T.item('2840', {name = 'Copper Bar', class = 7, sub = 7, sell = 10, stack = 20})
            T.item('8067', {name = 'Crafted Light Shot', class = 6, sub = 3, sell = 0, stack = 200})
            T.item('2852', {name = 'Copper Chain Belt', class = 4, sub = 3, sell = 50, stack = 1})
            T.who('A', {level = 10, skills = {Engineering = {rank = 1, max = 75}},
                recipes = {Engineering = T.book(1, 75, {
                    [3920] = {name = 'Crafted Light Shot', item = '8067', diff = 'orange', qty = 200, reagents = {{'2840', 1}}}})}})
            T.who('B', {level = 24, skills = {Blacksmithing = {rank = 100, max = 150}},
                recipes = {Blacksmithing = T.book(100, 150, {
                    [2661] = {name = 'Copper Chain Belt', item = '2852', diff = 'orange', reagents = {{'2840', 1}}}})}})
            T.who('C', {level = 30, bags = {{'2840', 20}}})
            T.account({levelers = {Engineering = 'A-R', Blacksmithing = 'B-R'}})
        """, current='C-R')
        to = "T.p.stacks['C-R|bags|0|1'].parts[1]"
        self.assertEqual((self.ev(f'{to}.fate'), self.ev(f'{to}.to')), ('mail', 'A-R'))     # 59 behind beats 44

    def test_a_part_stack_another_needs_waits_in_the_bank_never_for_sale(self):
        # PROF-01e (11-20: "for gathers, whoever needs it to level their profession gets it first"): 16 Copper Ore,
        # a part stack only whole stacks of which are mailed, while Idlewood's smelting for Tidwell still lacks some
        self.plan("""
            T.item('2770', {name = 'Copper Ore', class = 7, sub = 7, sell = 5, stack = 20})
            T.who('C', {level = 30, bags = {{'2770', 16}}})
        """, current='C-R')
        self.run_lua("""
            local rule = NS.Rules.byId['PROF-01e']
            T.o = nil
            local out = {holdingsOf = function() return {} end, offer = function(o) T.o = o end,
                shortOf = function() return {{char = 'B-R', rule = 'PROF-01', why = 'For 114 Copper Bar'}} end}
            T.s:set('identity', 'B-R', {name = 'B', class = 'WARRIOR', level = 24})
            rule.fate(NS.Rules.context(T.s:view(), 'C-R', 'C-R', rule, out),
                {id = 'C-R|bags|0|1', char = 'C-R', place = 'bags', item = '2770', count = 16})
        """)
        self.assertEqual(self.ev('T.o.fate'), 'bank')
        self.assertIn('mailed once it makes a whole stack', self.ev('T.o.why'))
        self.run_lua("""
            local rule = NS.Rules.byId['PROF-01e']
            T.o = nil
            local out = {holdingsOf = function() return {} end, offer = function(o) T.o = o end, shortOf = function() return {} end}
            rule.fate(NS.Rules.context(T.s:view(), 'C-R', 'C-R', rule, out),
                {id = 'C-R|bags|0|1', char = 'C-R', place = 'bags', item = '2770', count = 16})
        """)
        self.assertIsNone(self.ev('T.o'))                                  # nobody lacks it: the usual way

    def test_a_grey_recipe_keeps_nothing(self):
        self.plan(self.SETUP.replace('DIFF', 'grey'))
        self.assertNotEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].rule"), 'PROF-01b')

    def test_not_kept_when_another_character_levels_it(self):
        self.plan(self.SETUP.replace('DIFF', 'orange').replace("levelers = {Engineering = 'A-R'}", "levelers = {}"))
        self.assertNotEqual(self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].rule"), 'PROF-01b')


class WhoLevelsTests(ProfCase):
    def test_a_profession_is_leveled_only_on_the_character_switched_on_for_it(self):
        self.plan(TAILOR.replace("T.account({levelers = {Tailoring = 'A-R'}})", "T.account({levelers = {Tailoring = 'B-R'}})"))
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_nothing_is_leveled_before_a_leveler_is_picked(self):
        self.plan(TAILOR.replace("T.account({levelers = {Tailoring = 'A-R'}})", ''))
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_one_cook_cooking_is_off_on_the_others(self):
        setup = """
            T.item('2672', {name = 'Stringy Wolf Meat', quality = 1, class = 7, sub = 8, stack = 10, sell = 4})
            T.item('2679', {name = 'Charred Wolf Meat', quality = 1, class = 0, sub = 5, stack = 20, sell = 4})
            T.who('%s', {bags = {{'2672', 10}}, skills = {Cooking = {rank = 10, max = 75}}, recipes = {Cooking = T.book(10, 75, {
                [2538] = {name = 'Charred Wolf Meat', item = '2679', diff = 'orange', reagents = {{'2672', 1}}}})}})
        """
        self.plan("T.account({cook = 'B-R'})" + setup % 'A' + setup % 'B', current='A-R')
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.plan("T.account({cook = 'B-R'})" + setup % 'A' + setup % 'B', current='B-R')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Charred Wolf Meat')

    def test_first_aid_only_on_a_character_that_switches_it_on(self):
        setup = """
            T.who('A', {bags = {{'2589', 20}}, settings = {firstAid = %s}, skills = {['First Aid'] = {rank = 1, max = 75}},
                recipes = {['First Aid'] = T.book(1, 75, {
                    [3275] = {name = 'Linen Bandage', item = '1251', diff = 'orange', reagents = {{'2589', 1}}}})}})
        """
        self.plan(setup % 'false')
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.plan(setup % 'true')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Linen Bandage')


class CostTests(ProfCase):
    def test_held_materials_count_at_what_they_would_fetch(self):
        # PROF-15: 60 linen in the bank fetch a vendor's 13c each (the house has no usual price for it here)
        self.run_lua('NS.Prof.giveBack = function() return 0 end')
        self.plan(TAILOR.replace("T.price({['2589'] = 100})", "T.price({['2589'] = 100}); T.s:addRef('prices', {})")
                  .replace("money = 100000", "money = 100000, bank = {{'2589', 60}}"))
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Linen Belt')

    def test_a_held_part_never_counts_above_buying_it_again(self):
        # PROF-15, 11-16: Empty Vials bought at 4c counted at the house's 6c once held, so the craft they
        # were bought for lost to another, they were sold as junk, then bought again, in a loop
        self.plan("""
            T.item('3371', {name = 'Empty Vial', quality = 1, class = 7, sub = 11, stack = 20, sell = 1})
            T.vendor(1286, 'Edna Mullby', {['3371'] = 4})
            T.price({['3371'] = 6})
            T.who('A', {money = 100000, bags = {{'3371', 10}}})
        """)
        ctx = "NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function(c) return T.p.holdings[c] or {} end})"
        r = "{reagents = {{item = '3371', count = 1}}}"
        held = self.ev(f"(NS.Prof.cost({ctx}, {r}, 10, {{['3371'] = 10}}))")
        bought = self.ev(f"(NS.Prof.cost({ctx}, {r}, 10, {{}}))")
        self.assertEqual(bought, 40)
        self.assertLessEqual(held, bought)

    def test_leather_is_never_made_from_lesser_leather_while_someone_skins(self):
        # FARM-24 (11-16: with no house offer for Light Leather the plan made 70 of it from 210 scraps)
        self.ev("NS.Prof")
        self.plan("""
            T.item('2318', {name = 'Light Leather', quality = 1, class = 7, sub = 6, stack = 20, sell = 15})
            T.item('2934', {name = 'Ruined Leather Scraps', quality = 1, class = 7, sub = 6, stack = 20, sell = 5})
            T.who('A', {money = 100000, skills = {Skinning = {rank = 100, max = 150}}})
        """)
        ctx = "NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})"
        r = "{reagents = {{item = '2934', count = 3}}}"
        self.assertTrue(self.ev(f"NS.Prof.leatherFromLeather({ctx}, '2318', {r})"))
        self.assertTrue(self.ev(f"NS.Prof.someoneSkins({ctx})"))
        self.plan("T.s:set('skills', 'A-R', {Tailoring = {rank = 1, max = 75}})")
        self.assertFalse(self.ev(f"NS.Prof.someoneSkins({ctx})"))

    def test_a_part_the_house_had_none_of_at_its_price_today_is_not_counted_as_bought(self):
        # AH-54, 11-16: Peacebloom priced at its usual 26c for the potions while the house's check (none
        # under 29c) offered nothing; the vials and spices were bought for a craft that then waited
        self.ev("NS.Prof")
        self.plan("""
            T.item('2447', {name = 'Peacebloom', quality = 1, class = 7, sub = 9, stack = 20, sell = 1})
            T.price({['2447'] = 26})
            T.who('A', {money = 100000})
        """)
        ctx = "NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})"
        self.assertEqual(self.ev(f"NS.Prof.buyPrice({ctx}, '2447')[1]"), 26)
        self.plan("T.s:set('houseCheck', 'M|2447', {at = T.now - 7200, levels = {{price = 40, qty = 100}}, low = 40, commodity = true})")
        self.assertIsNone(self.ev(f"NS.Prof.buyPrice({ctx}, '2447')"))
        # AH-43b (11-22: "6. yes"): a part a few copper over the 29c limit (32c, up to 5c over) is bought
        self.plan("T.s:set('houseCheck', 'M|2447', {at = T.now - 7200, levels = {{price = 32, qty = 100}}, low = 32, commodity = true})")
        self.assertIsNotNone(self.ev(f"NS.Prof.buyPrice({ctx}, '2447')"))     # (a 2-hour-old check: at the usual price)

    def test_within_ten_percent_the_recipe_already_paid_for_wins(self):
        # PROF-16: the belt (610 a point) is within 10% of the pants (560), and the bags pay for its linen
        self.run_lua('NS.Prof.giveBack = function() return 0 end')
        self.plan(TAILOR.replace("money = 100000", "money = 100000, bags = {{'2589', 60}}"))
        self.assertIn('Make 24 Linen Belt', self.ev("T.rems('craft')"))

    def test_what_the_product_sells_back_for_lowers_its_cost_a_point(self):
        # PROF-15a (11-19, the analysis; the wands made for skill): what a product sells back for counts against its cost
        setup = (TAILOR.replace("T.price({['2589'] = 100})", "T.price({['2589'] = 100}); T.s:addRef('prices', {})")
                 .replace("money = 100000", "money = 100000, bank = {{'2589', 60}}"))
        self.run_lua('T.giveBack = NS.Prof.giveBack; NS.Prof.giveBack = function() return 0 end')
        self.plan(setup)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Linen Belt')            # cost alone
        self.run_lua('NS.Prof.giveBack = T.giveBack')
        self.plan(setup)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 14 Brown Linen Pants')     # the pants sell back for more

    def test_a_part_with_no_price_counts_as_5g(self):
        self.ev("NS.Prof")
        self.plan(TAILOR + "T.plan('A-R')")
        self.assertEqual(self.ev("(NS.Prof.unitCost(NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, "
                                 "{holdingsOf = function() return {} end}), '9999'))"), 50000)

    def test_an_unlearned_recipes_fee_is_spread_over_its_points(self):
        # PROF-18: a 50s lesson over the ~27 points it gives is ~185 a point: the cheaper learned belt wins
        self.plan(TAILOR.replace("[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'yellow',",
                                 "[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', learned = false,") + """
            T.s:addRef('guide.trainers', {[1346] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[1346] = {'Georgio Bolero', 'A', 6, 43, 74}})
            T.s:addRef('guide.lessons', {{{'Brown Linen Pants', 5000, 30, 0, 4343}}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 24 Linen Belt')
        # a cheap lesson: the pants are learned first (PROF-29), and made once learned (PROF-32)
        self.plan(TAILOR.replace("[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'yellow',",
                                 "[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', learned = false,") + """
            T.s:addRef('guide.trainers', {[1346] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[1346] = {'Georgio Bolero', 'A', 6, 43, 74}})
            T.s:addRef('guide.lessons', {{{'Brown Linen Pants', 45, 30, 0, 4343}}})
        """)
        self.assertEqual(self.ev("T.rems('train')"), 'Learn Brown Linen Pants')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 12 Linen Belt')   # PROF-38a: no pants before the lesson; the belt's parts are here
        self.assertEqual(self.ev("T.rem('Learn Brown Linen Pants').cost"), 45)
        # the trainer is a town away here: one "Next city" line (CITY-17), the lesson its step
        self.assertIn('Next city: 1', self.ev("T.rows()"))
        steps = "(function() for _, s in ipairs(NS.Errands.steps(T.p, T.view, T.p.char)) do if s.text == 'Learn Brown Linen Pants' then return true end end return false end)()"
        self.assertTrue(self.ev(steps))


class PathTests(ProfCase):
    # PROF-07a, 11-17: "the whole catch up if we can afford it, or up to what we can afford"
    RICH = TAILOR.replace('money = 100000', 'money = 1000000')

    def test_the_catch_up_is_one_path_and_only_the_next_craft_shows(self):
        self.plan(self.RICH)
        # PROF-38, PROF-38a (11-22: "craft everything she can possibly craft while she's there"): in a city every step whose
        # parts are here shows, the next first
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 14 Brown Linen Pants | Make 14 Linen Belt')
        w = self.ev("T.wants('PROF-01')")
        self.assertIn('A 2589 x56 bags prof', w)                                       # the pants
        self.assertIn('A 2589 x84 bags prof', w)                                       # the belts after: fetched now

    def test_the_path_goes_only_as_far_as_the_gold(self):
        self.plan(TAILOR.replace('money = 100000', 'money = 10000'))   # 1g: the pants (58s 80c) yes, the belts (85s 40c) no
        w = self.ev("T.wants('PROF-01')")
        self.assertIn('A 2589 x56 bags prof', w)
        self.assertNotIn('x84', w)
        self.assertNotIn('noBuy', w)                         # nothing asked to be gathered for what the gold misses

    def test_this_towns_vendor_sales_count_as_gold(self):
        # MONEY-24a (11-17: the vests waited for the Goblin Deviled Clams' 21s 50c - "yes")
        poor = TAILOR.replace('money = 100000', 'money = 3000')               # 30s: the pants (58s 80c) are not covered
        self.plan(poor)
        self.assertIn('noBuy', self.ev("T.wants('PROF-01')"))
        self.plan(poor + "T.s:set('saleIncome', 'A-R', {gold = 5000, town = 'Stormwind City'})")
        self.assertNotIn('noBuy', self.ev("T.wants('PROF-01')"))                 # 30s + 50s of sales: covered
        self.assertNotIn('waiting', self.ev("T.srcs('2589')"))                    # the planner's budget counts them too
        self.plan(poor + "T.s:set('saleIncome', 'A-R', {gold = 5000, town = 'Ironforge'})")
        self.assertIn('noBuy', self.ev("T.wants('PROF-01')"))                    # another town's sales: not here

    def test_a_colour_the_window_showed_ends_a_step_there(self):
        self.plan(self.RICH + "T.s:set('bands', 'Tailoring', {[3002] = {greenMin = 104}})")
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 6 Brown Linen Pants | Make 20 Linen Belt')   # 4 yellow points

    def test_a_part_to_gather_keeps_the_first_step_to_one_batch(self):
        # orange pants would go 20 points (24 crafts); with linen to gather the ask stays one batch (10)
        self.plan(self.RICH.replace("T.price({['2589'] = 100})", "T.s:addRef('prices', {})")
                  .replace("item = '4343', diff = 'yellow'", "item = '4343', diff = 'orange'"))
        w = self.ev("T.wants('PROF-01')")
        self.assertIn('A 2589 x40 any prof', w)
        self.assertNotIn('x96', w)
        self.assertNotIn('Linen Belt', w)

    def test_every_lesson_on_the_path_is_learned_on_one_trip(self):
        self.plan(self.RICH.replace("[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'yellow',",
                                    "[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', learned = false,")
                  .replace("[3001] = {name = 'Linen Belt', item = '7026', diff = 'orange',",
                           "[3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', learned = false,") + """
            T.s:addRef('guide.trainers', {[5567] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[5567] = {'Sellandus', 'A', 6, 52.2, 83.2}})
            T.s:addRef('guide.lessons', {{{'Brown Linen Pants', 45, 30, 0, 4343}, {'Linen Belt', 45, 10, 0, 7026}}})
            T.s:set('bands', 'Tailoring', {[3001] = {yellowMin = 115}})
        """)
        self.assertEqual(self.ev("T.rems('train')"), 'Learn Brown Linen Pants | Learn Linen Belt')


class RoutePathTests(ProfCase):
    """PROF-62a (11-20, the overhaul: "if so build it"): with Forever's recipe list loaded the path is the route's."""
    # Forever's numbers for the tailor's three recipes (orange, yellow, green, grey; auto: learned with the profession)
    DATA = """
        NS.RecipeData = {rows = {
            'Tailoring|i|7026|Linen Belt|90|110|125|140|a||2589:6,2320:1',
            'Tailoring|i|4343|Brown Linen Pants|95|105|120|135|a||2589:4,2320:2',
            'Tailoring|i|2579|Green Linen Shirt|60|80|90|100|a||2589:1',
            'Tailoring|i|9999|Linen Gloves|120|130|140|150|t||2589:2',
        }}
        NS.Routes.reset(); NS.Routes.forget()
    """
    RICH = TAILOR.replace('money = 100000', 'money = 1000000')

    def test_the_route_picks_the_cheapest_point_and_its_stretch(self):
        self.plan(self.DATA + self.RICH)
        # pants: 4 linen and 2 thread a craft against the belt's 6 linen: the pants lead to the line (120), their yellow
        # chance falling from 105 (Classic's rule on Forever's numbers): one stretch of 26 crafts
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 26 Brown Linen Pants')
        self.assertIn('A 2589 x104 bags prof', self.ev("T.wants('PROF-01')"))

    def test_a_recipe_the_window_shows_grey_is_never_planned(self):
        self.plan(self.DATA + self.RICH.replace("item = '4343', diff = 'yellow'", "item = '4343', diff = 'grey'"))
        self.assertNotIn('Brown Linen Pants', self.ev("T.rems('craft')"))
        self.assertIn('Linen Belt', self.ev("T.rems('craft')"))

    def test_a_lesson_the_route_learns_later_is_no_trip_yet(self):
        # PROF-29a: Linen Gloves is taught at 120; the tailor is at 100
        self.plan(self.DATA + self.RICH + """
            T.s:addRef('guide.trainers', {[5567] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[5567] = {'Sellandus', 'A', 6, 52.2, 83.2}})
            T.s:addRef('guide.lessons', {{{'Linen Gloves', 100, 120, 0, 9999}}})
        """)
        self.assertNotIn('Learn Linen Gloves', self.ev("T.rems('train')"))

    def test_getting_ahead_is_one_batch_and_nothing_from_the_house(self):
        # MONEY-07: past the line (level 10: 60) the step is one batch (10 points), from the linen held
        self.plan(self.DATA + self.RICH.replace("T.who('A', {money", "T.who('A', {level = 10, bags = {{'2589', 60}}, money"))
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 11 Brown Linen Pants')
        self.plan(self.DATA + self.RICH.replace("T.who('A', {money", "T.who('A', {level = 10, money"))
        self.assertEqual(self.ev("T.rems('craft')"), '')                          # no linen held: none bought


class OnwardTests(ProfCase):
    """PROF-66a (11-20: leftovers "crafted into something to sell for more"): a leftover of what our crafts make."""
    SETUP = """
T.item('6238', {name = 'Brown Linen Robe', quality = 1, class = 4, sub = 1, stack = 1, sell = 60, equip = 'INVTYPE_CHEST'})
T.account({levelers = {Tailoring = 'A-R'}})
T.price({['6238'] = 500})
T.vendor(67, 'Corina', {['2320'] = 10})
T.who('A', {money = 100000, size = 40, bags = {{'2996', 10}}, skills = {Tailoring = {rank = 100, max = 150}},
    recipes = {Tailoring = T.book(100, 150, {
        [3001] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}},
        [3002] = {name = 'Brown Linen Robe', item = '6238', diff = 'grey', reagents = {{'2996', 2}, {'2320', 1}}},
    })}})
"""

    def test_a_leftover_made_into_what_sells_for_more(self):
        # ten bolts (40c each at the vendor) and a 10c thread make a robe the house buys for 4s 75c net: five robes
        self.plan(self.SETUP)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 5 Brown Linen Robe')
        self.assertIn('Your leftover Bolt of Linen Cloth made into Brown Linen Robe sells for more', self.ev("T.rem('Make 5 Brown Linen Robe').why"))

    def test_nothing_when_the_product_does_not_sell(self):
        self.plan(self.SETUP.replace("T.price({['6238'] = 500})", "T.s:addRef('prices', {})"))
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_never_a_leftover_another_characters_profession_wants(self):
        # MAIL-11's homes: Tidwell levels Blacksmithing with the bolts: they are his, not a robe's
        self.plan(self.SETUP + """
T.account({levelers = {Tailoring = 'A-R', Blacksmithing = 'B-R'}})
T.who('B', {skills = {Blacksmithing = {rank = 50, max = 75}}, recipes = {Blacksmithing = T.book(50, 75, {
    [4001] = {name = 'Rough Bolt Belt', item = '9999', diff = 'orange', reagents = {{'2996', 1}}}})}})
""")
        self.assertEqual(self.ev("T.rems('craft')"), '')


class TeacherTests(ProfCase):
    PANTS = TAILOR.replace("[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'yellow',",
                           "[3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', learned = false,") + """
        T.s:addRef('guide.trainers', {[1346] = {'Tailoring', 1}, [5567] = {'Tailoring', 1}})
        T.s:addRef('guide.npcs', {[1346] = {'Georgio Bolero', 'A', 6, 53.1, 81.3}, [5567] = {'Sellandus', 'A', 6, 52.2, 83.2}})
        T.s:addRef('guide.lessons', {{{'Brown Linen Pants', 45, 30, 0, 4343}}})
    """
    NPCS = "(function() local o = {}; for _, n in ipairs(T.rem('Learn Brown Linen Pants').place.npcs) do o[#o + 1] = tostring(n) end; return table.concat(o, ',') end)()"

    def test_with_no_trainer_seen_every_guide_teacher_counts(self):
        self.plan(self.PANTS)
        self.assertEqual(self.ev(self.NPCS), '1346,5567')

    def test_a_trainer_seen_teaching_it_is_the_one_sent_to(self):
        # DATA-13, 11-17: "Learn Green Woolen Vest" went to the guide's Georgio Bolero though Sellandus was seen teaching it
        self.plan(self.PANTS + """
            T.s:set('trainer', 5567, {name = 'Sellandus', tradeskill = true, services = {{name = 'Brown Linen Pants', category = 'available', cost = 45}}})
        """)
        self.assertEqual(self.ev(self.NPCS), '5567')

    def test_a_trainer_that_refused_at_this_cap_is_passed_over_until_it_rises(self):
        # DATA-13a: "You'll need more training before I can share my knowledge with you"
        self.plan(self.PANTS + """
            T.s:set('trainerRefused', 'A-R', {[1346] = {prof = 'Tailoring', max = 150}})
        """)
        self.assertEqual(self.ev(self.NPCS), '5567')
        self.plan(self.PANTS.replace('max = 150', 'max = 225') + """
            T.s:set('trainerRefused', 'A-R', {[1346] = {prof = 'Tailoring', max = 150}})
        """)
        self.assertEqual(self.ev(self.NPCS), '1346,5567')

    BANKED = "money = 100000, bank = {{'2589', 60}, {'2320', 30}}"
    SELLANDUS = """
        T.s:set('trainer', 5567, {name = 'Sellandus', tradeskill = true, place = {zone = '%s', wx = 52, wy = 83},
            services = {{name = 'Brown Linen Pants', category = 'available', cost = 45}}})
    """

    def test_a_recipe_learned_in_this_town_has_its_parts_taken_with_the_rest(self):
        # BANK-11a, 11-17: Simple Kilt learned at 04:26, its bolts taken from the bank at 04:27 ("bank > trainer > bank")
        self.plan(self.PANTS.replace('money = 100000', self.BANKED) + self.SELLANDUS % 'Stormwind City')
        self.assertEqual(self.ev("T.rems('train')"), 'Learn Brown Linen Pants')
        self.assertIn('A 2589 x60 bags prof', self.ev("T.wants('PROF-01')"))
        self.assertIn('A 2320 x30 bags prof', self.ev("T.wants('PROF-01')"))
        self.assertNotIn('Brown Linen Pants', self.ev("T.rems('craft')"))     # PROF-32: made once learned
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 12 Linen Belt')    # PROF-38a: the next step's parts are here

    def test_a_recipe_learned_in_another_town_leaves_its_parts_in_the_bank(self):
        self.plan(self.PANTS.replace('money = 100000', self.BANKED) + self.SELLANDUS % 'Ironforge')
        self.assertNotIn('2589 x60 bags', self.ev("T.wants('PROF-01')"))

    def test_no_trainer_left_means_no_lesson(self):
        self.plan(self.PANTS + """
            T.s:set('trainerRefused', 'A-R', {[1346] = {prof = 'Tailoring', max = 150}, [5567] = {prof = 'Tailoring', max = 150}})
        """)
        self.assertEqual(self.ev("T.rems('train')"), '')


class MoneyTests(ProfCase):
    def test_whole_crafts_only_a_craft_the_gold_does_not_cover_gathers_its_parts(self):
        # MONEY-24: 14 pants need 56 linen (5600) and 28 thread (280); 30s covers none of it
        self.plan(TAILOR.replace('money = 100000', 'money = 3000'))
        self.assertIn('noBuy', self.ev("T.wants('PROF-01')"))
        self.assertEqual(self.ev("T.srcs('2320')"), '')                 # the vendor's part waits too
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_a_lower_craft_never_spends_what_a_higher_one_went_without(self):
        self.plan(TAILOR.replace('money = 100000', 'money = 3000') + """
            T.item('2672', {name = 'Stringy Wolf Meat', quality = 1, class = 7, sub = 8, stack = 10, sell = 4})
            T.item('2679', {name = 'Charred Wolf Meat', quality = 1, class = 0, sub = 5, stack = 20, sell = 4})
            T.vendor(68, 'Butcher', {['2672'] = 5})
            local r = T.s:get('recipes', 'A-R')
            r.Cooking = T.book(10, 75, {[2538] = {name = 'Charred Wolf Meat', item = '2679', diff = 'orange', reagents = {{'2672', 1}}}})
            T.s:set('recipes', 'A-R', r)
            T.s:set('skills', 'A-R', {Tailoring = {rank = 100, max = 150}, Cooking = {rank = 10, max = 75}})
            T.account({levelers = {Tailoring = 'A-R'}, cook = 'A-R'})
        """)
        # Tailoring (primary, MAIL-29) went without: the cheap cooking after it buys nothing either
        self.assertIn('A 2672 x10 any prof noBuy', self.ev("T.wants('PROF-01')"))

    def test_cooking_before_fishing_before_first_aid(self):
        # PROF-04f (11-22: "we need secondary priorities for skill ups.. Cooking > fishing > first aid is last")
        self.assertEqual([self.ev(f"NS.Prof.profRank('{p}')") for p in ('Tailoring', 'Cooking', 'Fishing', 'First Aid')],
                         [1, 2, 3, 4])

    def test_cooking_gets_the_gold_before_first_aid_even_when_first_aid_is_further_behind(self):
        # PROF-04f: First Aid 10 (110 behind the pace at 20), Cooking 100 (20 behind): Cooking's buy first; the gold
        # covers only it
        self.plan("""
            T.item('2672', {name = 'Stringy Wolf Meat', quality = 1, class = 7, sub = 8, stack = 10, sell = 4})
            T.item('2679', {name = 'Charred Wolf Meat', quality = 1, class = 0, sub = 5, stack = 20, sell = 4})
            T.item('1251', {name = 'Linen Bandage', quality = 1, class = 0, sub = 0, stack = 20, sell = 1})
            T.vendor(68, 'Butcher', {['2672'] = 50, ['2589'] = 500})
            T.account({cook = 'A-R'})
            T.who('A', {level = 20, money = 2000, skills = {Cooking = {rank = 100, max = 150}, ['First Aid'] = {rank = 10, max = 75}},
                recipes = {Cooking = T.book(100, 150, {[2538] = {name = 'Charred Wolf Meat', item = '2679', diff = 'orange',
                    reagents = {{'2672', 1}}}}),
                ['First Aid'] = T.book(10, 75, {[3275] = {name = 'Linen Bandage', item = '1251', diff = 'orange',
                    reagents = {{'2589', 1}}}})}})
            local s = NS.U.copy(T.s:get('settings', 'A-R') or {}); s.firstAid = true; T.s:set('settings', 'A-R', s)
        """)
        self.assertEqual(self.ev("T.wants('PROF-01')"), 'A 2672 x24 bags prof | A 2589 x10 any prof noBuy')
        order = "(function() for _, w in ipairs(T.p.wants) do if w.rule == 'PROF-01' and w.items[1] == '%s' then return w.order end end end)()"
        self.assertLess(self.ev(order % '2672'), self.ev(order % '2589'))     # was: First Aid's first, further behind
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 24 Charred Wolf Meat')

    def test_materials_come_from_the_house_while_the_gold_is_there(self):
        self.plan(TAILOR)
        self.assertNotIn('noBuy', self.ev("T.wants('PROF-01')"))


class VisitTests(ProfCase):
    def test_in_town_only_what_is_made_this_visit_comes_out_of_the_bank(self):
        # BANK-11, BANK-13: a part nobody sells (dye) limits this visit to 2 crafts; the rest of the linen
        # stays in the bank, kept
        self.plan("""
            T.item('2324', {name = 'Bleach', quality = 1, class = 7, sub = 0, stack = 20, sell = 1})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 100000, bank = {{'2589', 40}, {'2324', 2}}, skills = {Tailoring = {rank = 100, max = 150}},
                recipes = {Tailoring = T.book(100, 150, {
                    [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 4}, {'2324', 1}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 2 Linen Belt')
        w = self.ev("T.wants('PROF-01')")
        self.assertIn('A 2589 x8 bags prof', w)
        self.assertIn('A 2589 x32 any prof keep', w)
        self.assertIn('A 2324 x8 any prof', w)                         # the rest is gathered or farmed

    def test_out_of_town_a_craft_shows_only_when_its_parts_are_in_the_bags(self):
        setup = """
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {town = false, %s, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 4}}}})}})
        """
        self.plan(setup % "bank = {{'2589', 40}}")
        self.assertEqual(self.ev("T.rems('craft')"), '')
        # PROF-01a (11-18: "i dont' want a bunch of crafted items in my bag when i'm out questing"): the belts would
        # take three slots for the linen's one: not made out here
        self.plan(setup % "bags = {{'2589', 12}}")
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_out_of_a_city_only_a_craft_that_frees_bag_room_is_made(self):
        # PROF-01a: four half stacks of linen, 20 of it made into 10 heavy bandages: slots freed, no tool needed
        setup = """
            T.item('2581', {name = 'Heavy Linen Bandage', quality = 1, class = 0, stack = 20, sell = 10})
            T.who('A', {town = false, bags = {{'2589', 10}, {'2589', 10}, {'2589', 10}, {'2589', 10}}, settings = {firstAid = true},
                skills = {['First Aid'] = {rank = 40, max = 75}}, recipes = {['First Aid'] = T.book(40, 75, {
                    [3276] = {name = 'Heavy Linen Bandage', item = '2581', diff = 'orange', reagents = {{'2589', 2}}%s}})}})
        """
        self.plan(setup % '')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Heavy Linen Bandage')
        self.plan(setup % ", tools = {'6218'}")                               # a tool: a city's craft
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_out_of_a_city_a_vendor_never_sells_a_crafts_parts(self):
        # PROF-01a (11-18: 15 Empty Vials bought at the Grove of the Ancients for Minor Troll's Blood Elixir)
        self.plan(TAILOR + "T.s:set('where', 'A-R', {zone = 'Darkshore', sub = 'Grove of the Ancients'})")
        self.assertEqual(self.ev("T.srcs('2320')"), '')
        self.plan(TAILOR)                                                           # in Stormwind: bought there
        self.assertIn('vendor', self.ev("T.srcs('2320')"))

    def test_a_questing_town_is_no_city_a_town_with_a_bank_is(self):
        setup = """
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 100000, bank = {{'2589', 40}}, skills = {Tailoring = {rank = 100, max = 150}},
                recipes = {Tailoring = T.book(100, 150, {
                    [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 4}}}})}})
            T.s:set('where', 'A-R', {zone = 'Darkshore', town = 'Auberdine'%s})
        """
        self.plan(setup % '')
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.plan(setup % ', bank = true')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Linen Belt')

    def test_a_full_bag_greys_the_craft_in_town_and_hides_it_out_of_town(self):
        # BAG-30: 16 slots full of linen; a belt needs a new slot
        full = "{" + ", ".join(["{'2589', 20}"] * 16) + "}"
        setup = """
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {town = %s, bags = """ + full + """, skills = {Tailoring = {rank = 100, max = 150}},
                recipes = {Tailoring = T.book(100, 150, {
                    [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 4}}}})}})
        """
        self.plan(setup % 'nil')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 24 Linen Belt [Bags full: make room first]')
        self.plan(setup % 'false')
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_a_craft_that_stacks_onto_a_held_stack_goes_on_with_full_bags(self):
        full = "{" + ", ".join(["{'2589', 20}"] * 15) + ", {'1251', 3}}"
        self.plan("""
            T.who('A', {bags = """ + full + """, settings = {firstAid = true},
                skills = {['First Aid'] = {rank = 1, max = 75}}, recipes = {['First Aid'] = T.book(1, 75, {
                    [3275] = {name = 'Linen Bandage', item = '1251', diff = 'orange', reagents = {{'2589', 1}}}})}})
        """)
        # BAG-30a (11-17): the held stack of 3 takes 17 more; then the bags have no slot for the next
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 17 Linen Bandage')

    def test_a_craft_makes_only_what_the_bags_take_as_its_parts_are_used(self):
        # BAG-30a (11-17, Bumblewit at 1 free slot of 56: "trying to have me make 25 boots.... with full bags"): one slot
        # free, a belt a slot; every 5 belts use up a stack of 20 linen and free its slot
        bags = "{" + ", ".join(["{'2589', 20}"] * 15) + "}"
        self.plan("""
            T.item('7026', {name = 'Linen Belt', quality = 1, class = 4, stack = 1, sell = 20})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {bags = """ + bags + """, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 4}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 1 Linen Belt')
        self.assertIn('more once your bags have room', self.ev("T.rem('Make 1 Linen Belt').why"))

    def test_anvil_crafts_are_made_at_the_blacksmith_trainer(self):
        # PROF-33: the craft is a step of the trainer's stop
        self.plan("""
            T.s:addRef('guide.trainers', {[514] = {'Blacksmithing', 1}})
            T.s:addRef('guide.npcs', {[514] = {'Smith Argus', 'A', 6, 50, 50}})
            T.s:addRef('guide.lessons', {{}})
            T.s:set('trainer', 514, {name = 'Smith Argus', place = {wx = 80, wy = 0, map = 1453}, tradeskill = true, services = {}})
            T.account({levelers = {Blacksmithing = 'A-R'}})
            T.who('A', {class = 'WARRIOR', bags = {{'2840', 20}, {'5956', 1}}, skills = {Blacksmithing = {rank = 30, max = 75}},
                recipes = {Blacksmithing = T.book(30, 75, {
                    [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'orange', reagents = {{'2840', 2}},
                        tools = {5956}, station = 'Anvil'}})}})
        """)
        r = self.ev("T.rem('Make 10 Copper Chain Belt')")
        self.assertEqual(r.place.kind, 'trainer')
        self.assertEqual(self.ev("T.rows()"), '1. Make 10 Copper Chain Belt')
        self.assertEqual(self.ev("T.e.rows[1].placeName"), 'Smith Argus')

    def test_in_a_capital_a_fire_craft_is_made_at_a_fire(self):
        # PROF-33b (11-16: "you can't place a campfire in a city"): a fire cooked at before, else the trainer's
        setup = """
            T.s:addRef('guide.trainers', {[1430] = {'Cooking', 1}})
            T.s:addRef('guide.npcs', {[1430] = {'Stephen Ryback', 'A', 6, 76, 37}})
            T.s:addRef('guide.lessons', {{}})
            T.item('2682', {name = 'Cooked Crab Claw', quality = 1, class = 0, sub = 5, stack = 20, sell = 1})
            T.account({cook = 'A-R'})
            T.who('A', {class = 'WARRIOR', bags = {{'2675', 1}, {'2678', 1}}, skills = {Cooking = {rank = 119, max = 150}},
                recipes = {Cooking = T.book(119, 150, {
                    [2545] = {name = 'Cooked Crab Claw', item = '2682', diff = 'orange', reagents = {{'2675', 1}, {'2678', 1}},
                        station = 'Cooking Fire'}})}})
        """
        self.plan(setup + "T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true, map = 1453})")
        r = self.ev("T.rem('Make 1 Cooked Crab Claw')")
        self.assertEqual(r.place.kind, 'trainer')
        self.assertEqual(r.place.npcs[1], 1430)
        self.plan(setup + """T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true, map = 1453})
            T.s:set('place', 'fire', {{map = 1453, x = 0.6, y = 0.7, wx = 1, wy = 1}})""")
        self.assertEqual(self.ev("T.rem('Make 1 Cooked Crab Claw').place.kind"), 'fire')
        self.plan(setup + "T.s:set('where', 'A-R', {zone = 'Westfall', sub = 'Sentinel Hill', town = 'Sentinel Hill', map = 1436, bank = true})")
        self.assertIsNone(self.ev("T.rem('Make 1 Cooked Crab Claw').place"))   # a kit where he stands

    def test_a_crafts_tool_comes_out_of_the_bank(self):
        # PROF-52: the hammer waits in the bank until a craft needs it in the bags
        self.plan("""
            T.account({levelers = {Blacksmithing = 'A-R'}})
            T.who('A', {class = 'WARRIOR', bags = {{'2840', 20}}, bank = {{'5956', 1}}, skills = {Blacksmithing = {rank = 30, max = 75}},
                recipes = {Blacksmithing = T.book(30, 75, {
                    [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'orange', reagents = {{'2840', 2}}, tools = {5956}}})}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_a_later_steps_tool_comes_out_with_the_first_steps_parts(self):
        # PROF-52b (11-22, his partner in Stormwind: "you had no idea the arclite spanner wasn't in my bags i had to run back"):
        # the bolts are made first, the pants after them this visit: the pants' tool comes out on the same bank stop
        self.plan("""
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {bags = {{'2589', 40}}, bank = {{'5956', 1}}, skills = {Tailoring = {rank = 100, max = 150}},
                recipes = {Tailoring = T.book(100, 150, {
                [2963] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}},
                [3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', reagents = {{'2996', 2}}, tools = {5956}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 20 Bolt of Linen Cloth')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_a_parts_own_craft_waits_while_the_craft_it_is_for_cannot_be_made(self):
        # PROF-20a (11-22, his partner sent to the forges for "Make 14 Copper Bar" for Bronze Bars with no Tin at all: "had her
        # go to groum to make copper bars but there was nothing in her bag to make them"): the pants need thread nobody
        # sells or holds, so no bolt is made for them
        self.plan("""
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {bags = {{'2589', 40}}, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [2963] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}},
                [3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', reagents = {{'2996', 2}, {'2321', 1}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), '')
        # with the thread held, the bolts for the pants it covers are made
        self.plan("""
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {bags = {{'2589', 40}, {'2321', 3}}, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [2963] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}},
                [3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', reagents = {{'2996', 2}, {'2321', 1}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 6 Bolt of Linen Cloth')

    def test_a_recipe_whose_tool_nobody_holds_is_not_used(self):
        self.plan("""
            T.account({levelers = {Blacksmithing = 'A-R'}})
            T.who('A', {class = 'WARRIOR', bags = {{'2840', 20}}, skills = {Blacksmithing = {rank = 30, max = 75}},
                recipes = {Blacksmithing = T.book(30, 75, {
                    [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'orange', reagents = {{'2840', 2}}, tools = {5956}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_a_bolt_is_made_from_cloth_before_the_craft_that_uses_it(self):
        # PROF-20: no bolt is sold, so the tailor makes them; the pants wait for the bolts (made next)
        self.plan("""
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {bags = {{'2589', 40}}, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [2963] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}},
                [3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'orange', reagents = {{'2996', 2}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 20 Bolt of Linen Cloth')


class TrainingTests(ProfCase):
    def test_at_a_cap_under_300_the_next_rank_is_trained(self):
        self.plan("""
            T.s:addRef('guide.trainers', {[1346] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[1346] = {'Georgio Bolero', 'A', 6, 43, 74}})
            T.s:addRef('guide.lessons', {{{'Journeyman Tailor', 500, 50, 10, 0}}})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 1000, skills = {Tailoring = {rank = 75, max = 75}}, recipes = {Tailoring = T.book(75, 75, {})}})
        """)
        r = self.ev("T.rem('Train Journeyman Tailoring')")
        self.assertEqual(r.kind, 'train')
        self.assertEqual(r.cost, 500)
        self.assertEqual(r.lessons[1], 'Journeyman Tailor')
        self.assertEqual(r.tier, 'prof')                             # the line at 20 (120) needs past 75

    def test_no_rank_lesson_without_its_gold(self):
        self.plan("""
            T.s:addRef('guide.trainers', {[1346] = {'Tailoring', 1}})
            T.s:addRef('guide.npcs', {[1346] = {'Georgio Bolero', 'A', 6, 43, 74}})
            T.s:addRef('guide.lessons', {{{'Journeyman Tailor', 500, 50, 10, 0}}})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 100, skills = {Tailoring = {rank = 75, max = 75}}, recipes = {Tailoring = T.book(75, 75, {})}})
        """)
        self.assertEqual(self.ev("T.rems()"), '')

    def test_expert_fishing_says_where_the_book_is(self):
        self.plan("""
            T.account({fisherman = 'A-R'})
            T.who('A', {level = 22, skills = {Fishing = {rank = 140, max = 150}}})
        """)
        r = self.ev("T.rem('Expert Fishing: a book in Booty Bay')")
        self.assertIn('Old Man Heming', r.why)
        self.assertEqual(r.place.map, 1434)

    def test_expert_cooking_points_at_the_book_seller_however_far(self):
        # PROF-09a (11-17, in Astranaar: "its not pointing me to the expert book person")
        self.plan("""
            T.s:addRef('guide.npcs', {[3955] = {'Shandrina', 'A', 34, 49.5, 67.1}, [12033] = {'Wulan', 'H', 12, 26.2, 69.6}})
            T.s:addRef('guide.zones', {[34] = {'Ashenvale', 1440}, [12] = {'Desolace', 1443}})
            T.account({cook = 'A-R'})
            T.who('A', {level = 23, skills = {Cooking = {rank = 146, max = 150}},
                recipes = {Cooking = T.book(146, 150, {})}})
        """)
        r = self.ev("T.rem('Expert Cooking: a book')")
        self.assertEqual(r.place.npc, 3955)                                    # his side's, not the Horde's Wulan
        self.assertTrue(r.anywhere)
        rows = self.ev("T.rows({here = {wx = 0, wy = 0, map = 1453, zone = 'Stormwind City'}})")
        self.assertIn('Expert Cooking: a book', rows)                            # a journey: on the list however far
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.e.rows) do if r.title == 'Expert Cooking: a book' "
                                 "then return r.placeName end end end)()"), 'Shandrina')

    BOOK = """
        T.item('16072', {name = 'Expert Cookbook', quality = 1, class = 9, sub = 5, stack = 1, sell = 2500, req = 0})
        T.s:set('item', '16072', {reqProf = 'Cooking', reqSkill = 125})
        T.account({cook = 'A-R'})
    """

    def test_the_rank_book_held_is_learned_where_he_stands(self):
        # PROF-28b (11-17: the Expert Cookbook bought from Shandrina was banked as "a recipe to learn")
        self.plan(self.BOOK + """
            T.who('A', {level = 23, bags = {{'16072', 1}}, skills = {Cooking = {rank = 146, max = 150}},
                recipes = {Cooking = T.book(146, 150, {})}})
        """)
        r = self.ev("T.rem('Learn Expert Cooking')")
        self.assertEqual(r.kind, 'learn')
        self.assertEqual(r.stack, 'A-R|bags|0|1')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')         # never banked
        self.assertIsNone(self.ev("T.rem('Expert Cooking: a book')"))           # nothing left to find

    def test_the_rank_book_in_the_bank_comes_out(self):
        self.plan(self.BOOK + """
            T.who('A', {level = 23, bank = {{'16072', 1}}, skills = {Cooking = {rank = 146, max = 150}},
                recipes = {Cooking = T.book(146, 150, {})}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_a_rank_book_past_its_cap_is_not_learned(self):
        self.plan(self.BOOK + """
            T.who('A', {level = 23, bags = {{'16072', 1}}, skills = {Cooking = {rank = 160, max = 225}},
                recipes = {Cooking = T.book(160, 225, {})}})
        """)
        self.assertIsNone(self.ev("T.rem('Learn Expert Cooking')"))

    def test_a_vendor_seen_selling_the_book_wins(self):
        self.plan("""
            T.vendor(5000, 'Bookseller', {['16072'] = 10000})
            T.account({cook = 'A-R'})
            T.who('A', {level = 23, skills = {Cooking = {rank = 146, max = 150}},
                recipes = {Cooking = T.book(146, 150, {})}})
        """)
        r = self.ev("T.rem('Expert Cooking: a book')")
        self.assertEqual(r.place.npc, 5000)
        self.assertIn('Bookseller sells it (seen)', r.why)

    def test_out_in_the_world_behind_the_line_says_craft_before_questing(self):
        self.plan(TAILOR.replace("T.who('A', {money", "T.who('A', {town = false, money"))
        # PROF-06a (11-17): a greyed notice, never the button out in the field (FIELD-01)
        self.assertEqual(self.ev("T.rems()"), 'Craft before questing [Next town: craft there before questing]')
        self.assertIn('Tailoring 100 of 120', self.ev("T.rem('Craft before questing').why"))
        self.plan(TAILOR)
        self.assertNotIn('Craft before questing', self.ev("T.rems()"))


class RecipeTests(ProfCase):
    PATTERN = """
        T.item('6271', {name = 'Pattern: Red Linen Vest', quality = 1, class = 9, sub = 2, stack = 1, sell = 20, req = 1})
        T.item('6238', {name = 'Red Linen Vest', quality = 1, class = 4, sub = 1, stack = 1, sell = 30, equip = 'INVTYPE_CHEST'})
    """

    def test_a_recipe_in_the_bags_is_learned_first(self):
        self.plan(self.PATTERN + """
            T.who('A', {bags = {{'6271', 1}}, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, reagents = {{'2589', 3}}}})}})
        """)
        r = self.ev("T.rem('Learn Red Linen Vest')")
        self.assertEqual(r.kind, 'learn')
        self.assertEqual(r.stack, 'A-R|bags|0|1')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')

    def test_a_recipe_in_the_bank_comes_out_to_be_learned(self):
        self.plan(self.PATTERN + """
            T.who('A', {bank = {{'6271', 1}}, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, reagents = {{'2589', 3}}}})}})
        """)
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')

    def test_a_recipe_asking_more_skill_is_not_learned_yet(self):
        # PROF-28a (11-16: "Learn Blood Sausage" at Cooking 2; the recipe asks Cooking 60)
        self.plan(self.PATTERN + """
            T.s:set('item', '6271', {reqProf = 'Tailoring', reqSkill = 70})
            T.who('A', {bags = {{'6271', 1}}, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, reagents = {{'2589', 3}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('learn')"), '')

    def test_a_recipe_another_character_levels_is_not_learned_here(self):
        # PROF-28a, MAIL-11: the profession's leveler gets it
        self.plan(self.PATTERN + """
            T.who('A', {bags = {{'6271', 1}}, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, reagents = {{'2589', 3}}}})}})
            local acct = T.s:get('settings', 'account') or {}
            acct = NS.U.copy(acct); acct.levelers = {Tailoring = 'B-R'}; T.s:set('settings', 'account', acct)
        """)
        self.assertEqual(self.ev("T.rems('learn')"), '')

    def test_a_learned_recipe_is_not_learned_again(self):
        self.plan(self.PATTERN + """
            T.who('A', {bags = {{'6271', 1}}, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = true, reagents = {{'2589', 3}}}})}})
        """)
        self.assertEqual(self.ev("T.rems('learn')"), '')

    def test_a_pattern_the_house_sells_is_bought_there(self):
        # AH-56, PROF-25, PROF-26: the vest is the cheapest point once its pattern is bought at the house
        self.plan(self.PATTERN + """
            T.s:addRef('prices', {['6271'] = {low7 = 500, v = 1000}, ['2589'] = {low7 = 100, v = 1000}})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 100000, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, diff = 'orange', reagents = {{'2589', 1}}},
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}}}})}})
            T.vendor(70, 'Far Away', {['6271'] = 300}, 'Duskwood')
        """)
        self.assertIn('A 6271 x1 bags prof', self.ev("T.wants('AH-56')"))
        self.assertEqual(self.ev("T.srcs('6271')"), 'house')          # the cheaper vendor is far away

    def test_a_cheaper_vendor_nearby_beats_the_house(self):
        self.plan(self.PATTERN + """
            T.s:addRef('prices', {['6271'] = {low7 = 500, v = 1000}, ['2589'] = {low7 = 100, v = 1000}})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 100000, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, diff = 'orange', reagents = {{'2589', 1}}},
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}}}})}})
            T.vendor(70, 'Nearby', {['6271'] = 300})
        """)
        self.assertEqual(self.ev("T.srcs('6271')"), 'vendor')


    def test_a_pattern_asking_more_skill_is_never_bought_for_the_next_craft(self):
        # PROF-26a (11-17: Plans: Hardened Iron Shortsword, "Requires Blacksmithing (135)", bought at 110 for
        # the next craft, then walked back to the bank as not learnable yet)
        self.plan(self.PATTERN + """
            T.s:addRef('prices', {['2589'] = {low7 = 100, v = 1000}})
            T.s:set('item', '6271', {reqProf = 'Tailoring', reqSkill = 70})
            T.account({levelers = {Tailoring = 'A-R'}})
            T.who('A', {money = 100000, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, diff = 'orange', reagents = {{'2589', 1}}},
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}}}})}})
            T.vendor(70, 'Nearby', {['6271'] = 300})
        """)
        self.assertEqual(self.ev("T.wants('AH-56')"), '')
        self.assertIn('Linen Belt', self.ev("T.rems('craft')"))

    BANKED = """
        T.s:set('item', '6271', {reqProf = 'Tailoring', reqSkill = 70})
        T.account({levelers = {Tailoring = 'A-R'}})
        T.who('A', {bank = {{'6271', 1}}, bags = {LINEN}, skills = {Tailoring = {rank = 60, max = 75}},
            recipes = {Tailoring = T.book(60, 75, {
                [7629] = {name = 'Red Linen Vest', item = '6238', learned = false, reagents = {{'2589', 3}}},
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}}}})}})
    """

    def test_a_recipe_this_visits_crafts_make_learnable_comes_out_on_the_same_bank_stop(self):
        # PROF-28b (11-17: "could have gotten the shoulder patterns when i was there the 1st time")
        self.plan(self.PATTERN + self.BANKED.replace('LINEN', "{'2589', 20}, {'2589', 20}, {'2589', 20}, {'2589', 20}, {'2589', 20}"))
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '1 keep take')
        self.assertEqual(self.ev("T.rems('learn')"), '')                   # learned once the skill is there
        self.assertIn('reach 70', self.ev("T.p.stacks['A-R|bank|0|1'].parts[1].why"))

    def test_without_the_crafts_it_stays_in_the_bank(self):
        self.plan(self.PATTERN + self.BANKED.replace('LINEN', ''))
        self.assertNotIn('take', self.ev("T.parts('A-R|bank|0|1')"))


class GearTests(ProfCase):
    # B, a warrior, wears nothing on the waist; A, a blacksmith, knows the Copper Chain Belt.
    SETUP = """
        T.item('2851', {name = 'Copper Chain Belt', quality = 1, class = 4, sub = 3, stack = 1, sell = 50, equip = 'INVTYPE_WAIST', req = 18})
        T.account({levelers = {Blacksmithing = 'A-R'}})
        T.who('A', {class = 'WARRIOR', money = 100000, bags = {{'2840', 20}}, skills = {Blacksmithing = {rank = 60, max = 75}},
            recipes = {Blacksmithing = T.book(60, 75, {
                [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'grey', reagents = {{'2840', 2}}}})}})
        T.who('B', {class = 'WARRIOR', money = 1000})
        for _, c in ipairs({'A', 'B'}) do
            T.s:set('equipped', c .. '-R', {})
            T.s:set('settings', c .. '-R', {spec = 'Arms'})
        end
        T.s:set('gearWeights', 'account', {loaded = true})
        T.scaleB = NS.Gear.wearer(T.s:view(), 'B-R').scale
        T.s:set('score', 'B-R|2851', {value = 30, scale = T.scaleB})
    """

    def setUp(self):
        super().setUp()
        self.run_lua('NS.Gear.register()')

    def test_gear_is_made_for_another_playing_character(self):
        self.plan(self.SETUP)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 1 Copper Chain Belt')
        self.assertEqual(self.ev("T.rem('Make 1 Copper Chain Belt').why"), "Fills B's empty waist")
        self.assertIn('A 2840 x2 bags gear', self.ev("T.wants('PROF-01')"))

    def test_a_piece_that_binds_on_pickup_is_made_only_for_its_crafter(self):
        # CRATE-19 (11-17): a Favor recipe's gear binds on pickup: never planned for another character to wear
        self.plan(self.SETUP.replace("equip = 'INVTYPE_WAIST', req = 18}", "equip = 'INVTYPE_WAIST', req = 18, bind = 1}"))
        self.assertEqual(self.ev("T.rems('craft')"), '')                      # B would wear it: A cannot mail it

    def test_gear_comes_before_skill(self):
        self.plan(self.SETUP.replace("diff = 'grey'", "diff = 'orange'"))
        w = self.ev("T.wants('PROF-01')")
        self.assertTrue(w.startswith('A 2840 x2 bags gear'), w)

    def test_gear_is_never_made_twice(self):
        self.plan(self.SETUP + "T.s:set('bank', 'B-R', T.container({{'2851', 1}}))")
        self.assertEqual(self.ev("T.rems('craft')"), '')
        # a spare one already made waits in A's bank: it goes by mail, not made again (BANK-22)
        self.plan(self.SETUP + "T.s:set('bank', 'A-R', T.container({{'2851', 1}}))")
        self.assertEqual(self.ev("T.rems('craft')"), '')

    def test_a_piece_far_under_the_wearer_is_made_while_it_is_a_big_upgrade(self):
        # GEAR-20a (11-17: Brawler's Leather Boots, level 17, +101% for Bumblewit at 24, never planned: "i can't believe
        # i'm not wearing them right now"; "Upgrade decides, crafts"): no level cutoff for a craft
        self.plan(self.SETUP.replace("equip = 'INVTYPE_WAIST', req = 18}", "equip = 'INVTYPE_WAIST', req = 2}"))
        self.assertEqual(self.ev("NS.U.serialize(T.s:get('identity', 'B-R').level or 'none')"), '20')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 1 Copper Chain Belt')

    def test_a_small_upgrade_is_not_made(self):
        self.plan(self.SETUP + """
            T.item('2852', {name = 'Old Belt', quality = 1, class = 4, sub = 3, stack = 1, sell = 1, equip = 'INVTYPE_WAIST'})
            T.s:set('equipped', 'B-R', {[6] = {item = '2852'}})
            T.s:set('score', 'B-R|2852', {value = 25, scale = T.scaleB})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), '')                # +20%, under the 50%

    def test_the_house_wins_when_cheaper_than_the_parts(self):
        # PROF-21: two bars at 5s each against a belt at 2s at the house: B buys it there
        self.plan(self.SETUP + """
            T.s:addRef('prices', {['2851'] = {low7 = 200, v = 1000}, ['2840'] = {low7 = 500, v = 1000}})
            T.s:set('bags', 'A-R', T.container({}))
        """)
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.assertIn('B 2851 x1', self.ev("T.wants('PROF-01')"))

    def test_a_second_crafter_makes_nothing_worse_for_the_same_slot(self):
        self.plan(self.SETUP + """
            T.item('2853', {name = 'Copper Waistband', quality = 1, class = 4, sub = 3, stack = 1, sell = 50, equip = 'INVTYPE_WAIST', req = 18})
            T.who('C', {class = 'WARRIOR', bags = {{'2840', 20}}, skills = {Blacksmithing = {rank = 60, max = 75}},
                recipes = {Blacksmithing = T.book(60, 75, {
                    [2662] = {name = 'Copper Waistband', item = '2853', diff = 'grey', reagents = {{'2840', 2}}}})}})
            T.s:set('equipped', 'C-R', {})
            T.s:set('settings', 'C-R', {spec = 'Arms'})
            T.s:set('score', 'B-R|2853', {value = 20, scale = T.scaleB})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 1 Copper Chain Belt')
        self.plan("", current='C-R')
        self.assertNotIn('Copper Waistband', self.ev("T.rems('craft')"))


class GearSkillTests(GearTests):
    LESSON = """
        T.s:addRef('guide.trainers', {[514] = {'Blacksmithing', 1}})
        T.s:addRef('guide.npcs', {[514] = {'Smith Argus', 'A', 6, 50, 50}})
        T.s:addRef('guide.lessons', {{{'Copper Chain Belt', 100, %d, 0, 2851}}})
        T.item('2862', {name = 'Rough Sharpening Stone', quality = 1, class = 0, sub = 8, stack = 20, sell = 1})
        T.item('2835', {name = 'Rough Stone', quality = 1, class = 7, sub = 7, stack = 20, sell = 1})
        local r = T.s:get('recipes', 'A-R')
        r.Blacksmithing = T.book(60, 75, {
            [2660] = {name = 'Rough Sharpening Stone', item = '2862', diff = 'orange', reagents = {{'2835', 1}}},
            [2661] = {name = 'Copper Chain Belt', item = '2851', learned = false, %s reagents = {{'2840', 2}}}})
        T.s:set('recipes', 'A-R', r)
        T.s:set('bags', 'A-R', T.container({{'2840', 20}, {'2835', 20}}))
    """

    def test_leveling_to_reach_a_wearable_piece_counts_as_gear(self):
        # PROF-12: the belt needs 70; skill crafts up to 70 are gear, not profession skill
        self.plan(self.SETUP + self.LESSON % (70, ''))
        self.assertIn('A 2835 x10 bags gear', self.ev("T.wants('PROF-01')"))
        self.assertIn('to make gear you can wear', self.ev("T.rem('Make 10 Rough Sharpening Stone').why"))

    def test_a_gear_recipe_is_learned_at_the_trainer_before_any_skill_craft(self):
        # PROF-13: the belt can be learned now (55): its lesson comes first, the skill crafts wait for it
        self.plan(self.SETUP + self.LESSON % (55, "diff = 'yellow',"))
        self.assertIn('Learn Copper Chain Belt', self.ev("T.rems('train')"))
        self.assertEqual(self.ev("T.rem('Learn Copper Chain Belt').tier"), 'gear')
        self.assertEqual(self.ev("T.rems('craft')"), '')


class QuestTests(ProfCase):
    def test_a_quest_objective_the_recipes_make_is_made(self):
        self.plan("""
            T.who('A', {class = 'WARRIOR', bags = {{'2840', 20}, {'2851', 1}}, skills = {Blacksmithing = {rank = 60, max = 75}},
                recipes = {Blacksmithing = T.book(60, 75, {
                    [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'grey', reagents = {{'2840', 2}}}})}})
            T.s:set('quests', 'A-R', {quests = {{title = 'Supplying the Front', items = {{name = 'Copper Chain Belt', have = 1, need = 4}}}}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 3 Copper Chain Belt')
        self.assertIn('A 2840 x6 bags must', self.ev("T.wants('PROF-01')"))

    def test_a_quest_objective_cheaper_at_the_house_is_bought(self):
        self.plan("""
            T.s:addRef('prices', {['2851'] = {low7 = 100, v = 1000}, ['2840'] = {low7 = 500, v = 1000}})
            T.who('A', {class = 'WARRIOR', money = 100000, skills = {Blacksmithing = {rank = 60, max = 75}},
                recipes = {Blacksmithing = T.book(60, 75, {
                    [2661] = {name = 'Copper Chain Belt', item = '2851', diff = 'grey', reagents = {{'2840', 2}}}})}})
            T.s:set('quests', 'A-R', {quests = {{title = 'Supplying the Front', items = {{name = 'Copper Chain Belt', have = 0, need = 2}}}}})
        """)
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.assertEqual(self.ev("T.srcs('2851')"), 'house')


class MakersTests(ProfCase):
    def test_a_part_another_character_makes_is_made_by_it_and_mailed(self):
        # PROF-23: A (Leatherworking) needs bolts nobody sells; B, a tailor, makes them from its cloth
        setup = """
            T.item('5957', {name = 'Handstitched Linen Britches', quality = 1, class = 4, sub = 2, stack = 1, sell = 20, equip = 'INVTYPE_LEGS'})
            T.account({levelers = {Leatherworking = 'A-R'}})
            T.who('A', {money = 10000, bags = {{'2318', 20}}, skills = {Leatherworking = {rank = 40, max = 75}},
                recipes = {Leatherworking = T.book(40, 75, {
                    [4001] = {name = 'Handstitched Linen Britches', item = '5957', diff = 'orange', reagents = {{'2318', 1}, {'2996', 1}}}})}})
            T.who('B', {bags = {{'2589', 40}}, skills = {Tailoring = {rank = 50, max = 75}}, recipes = {Tailoring = T.book(50, 75, {
                [2963] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}}})}})
        """
        self.plan(setup, current='A-R')
        self.assertIn('A 2996 x10 any prof onlyMail', self.ev("T.wants('PROF-01')"))
        self.plan('', current='B-R')
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 10 Bolt of Linen Cloth')
        self.assertIn('For A', self.ev("T.rem('Make 10 Bolt of Linen Cloth').why"))

    def test_what_the_maker_holds_spare_is_mailed_not_made(self):
        self.plan("""
            T.item('5957', {name = 'Handstitched Linen Britches', quality = 1, class = 4, sub = 2, stack = 1, sell = 20, equip = 'INVTYPE_LEGS'})
            T.account({levelers = {Leatherworking = 'A-R'}})
            T.who('A', {money = 10000, bags = {{'2318', 20}}, skills = {Leatherworking = {rank = 40, max = 75}},
                recipes = {Leatherworking = T.book(40, 75, {
                    [4001] = {name = 'Handstitched Linen Britches', item = '5957', diff = 'orange', reagents = {{'2318', 1}, {'2996', 1}}}})}})
            T.who('B', {bags = {{'2589', 40}, {'2996', 10}}, skills = {Tailoring = {rank = 50, max = 75}}, recipes = {Tailoring = T.book(50, 75, {
                [2963] = {name = 'Bolt of Linen Cloth', item = '2996', diff = 'grey', reagents = {{'2589', 2}}}})}})
        """, current='B-R')
        self.assertEqual(self.ev("T.rems('craft')"), '')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|2')"), '10 mail A-R')


class MailTests(ProfCase):
    def setUp(self):
        super().setUp()
        self.run_lua(MAIL)

    def test_a_professions_materials_go_to_its_one_leveler(self):
        # MAIL-11: B's full stack of linen goes to A, who levels Tailoring with it
        self.plan(TAILOR.replace("money = 100000", "money = 100000, bags = {{'2589', 200}}") + """
            T.who('B', {bags = {{'2589', 20}}})
        """, current='B-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 mail A-R')

    def test_a_part_stack_of_raw_material_waits(self):
        self.plan(TAILOR.replace("money = 100000", "money = 100000, bags = {{'2589', 200}}") + """
            T.who('B', {bags = {{'2589', 7}}})
        """, current='B-R')
        self.assertNotIn('mail', self.ev("T.parts('B-R|bags|0|1')"))

    def test_a_primary_profession_beats_a_secondary_one(self):
        # MAIL-29: linen for both C's First Aid... no: the cook and the tailor both use it: the tailor gets it
        self.plan("""
            T.price({['2589'] = 100})
            T.account({levelers = {Tailoring = 'A-R'}, cook = 'C-R'})
            T.who('A', {bags = {{'2589', 200}}, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}}}})}})
            T.who('C', {skills = {Cooking = {rank = 10, max = 75}}, recipes = {Cooking = T.book(10, 75, {
                [9001] = {name = 'Odd Linen Stew', item = '1251', diff = 'orange', reagents = {{'2589', 1}}}})}})
            T.who('B', {bags = {{'2589', 20}}})
        """, current='B-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 mail A-R')

    def test_a_material_its_holders_own_leveling_uses_stays(self):
        # MAIL-29a (11-16: Lesser Magic Essence, Ashgrove's Enchanting and Tidwell's Blacksmithing both use it:
        # Ashgrove sent it, Tidwell's plan sent it back)
        self.plan("""
            T.price({['2589'] = 100})
            T.account({levelers = {Tailoring = 'A-R', Blacksmithing = 'D-R'}})
            T.who('A', {money = 100000, bags = {{'2589', 20}}, skills = {Tailoring = {rank = 100, max = 150}}, recipes = {Tailoring = T.book(100, 150, {
                [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', learned = false, reagents = {{'2589', 6}}}})}})
            T.who('D', {money = 100000, skills = {Blacksmithing = {rank = 50, max = 75}}, recipes = {Blacksmithing = T.book(50, 75, {
                [9001] = {name = 'Linen Wrapped Hilt', item = '1251', diff = 'orange', reagents = {{'2589', 1}}}})}})
        """, current='A-R')
        self.assertNotIn('mail', self.ev("T.parts('A-R|bags|0|1')"))       # Blacksmithing sorts first; A's own Tailoring keeps it

    def test_nothing_goes_to_a_resting_leveler(self):
        self.plan(TAILOR.replace("money = 100000", "money = 100000, settings = {resting = true}") + """
            T.who('B', {bags = {{'2589', 20}}})
        """, current='B-R')
        self.assertNotIn('mail', self.ev("T.parts('B-R|bags|0|1')"))

    def test_the_levelers_wants_take_another_characters_spare_by_mail(self):
        self.plan(TAILOR + "T.who('B', {bags = {{'2589', 20}}})", current='B-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 mail A-R')


class BagTests(ProfCase):
    SETUP = """
        T.item('4238', {name = 'Linen Bag', quality = 1, class = 1, sub = 0, stack = 1, sell = 100})
        T.item('4496', {name = 'Small Brown Pouch', quality = 1, class = 1, sub = 0, stack = 1, sell = 125})
        T.s:addRef('guide.bags', {[4238] = 6, [4496] = 6})
        T.account({levelers = {Tailoring = 'A-R'}})
        T.who('A', {bags = {{'2589', 40}}, skills = {Tailoring = {rank = 60, max = 75}}, recipes = {Tailoring = T.book(60, 75, {
            [3755] = {name = 'Linen Bag', item = '4238', diff = 'grey', reagents = {{'2589', 3}}}})}})
        T.who('B', {money = 10000})
        -- A's four bag slots carry 6-slot bags; B's are empty
        local a = T.s:get('bags', 'A-R')
        for b = 1, 4 do a[b] = {size = 6, family = 0, bag = '4238', items = {}} end
        T.s:set('bags', 'A-R', a)
    """

    def test_the_tailor_makes_its_biggest_bag_for_every_smaller_slot(self):
        self.plan(self.SETUP)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 4 Linen Bag')
        self.assertIn("for B", self.ev("T.rem('Make 4 Linen Bag').why"))

    def test_a_cheaper_bag_is_bought_instead(self):
        self.plan(self.SETUP + """
            T.s:addRef('prices', {['2589'] = {low7 = 100, v = 1000}})
            T.vendor(71, 'Bags', {['4496'] = 100})
            T.s:set('bags', 'A-R', (function() local a = T.s:get('bags', 'A-R'); a[0].items = {}; return a end)())
        """, current='B-R')
        self.assertIn('B 4496 x4', self.ev("T.wants('PROF-01')"))
        self.assertEqual(self.ev("T.srcs('4496')"), 'vendor')

    # BAG-12a (11-20, Sparkwright at level 3 with 76c: "just buy and mail the best bags we can afford"): A plays and buys
    # for every smaller slot on the account (B's four empty ones too); a 10-slot bag at the house, 15s
    HOUSE_BAG = """
        T.item('4245', {name = 'Small Silk Pack', quality = 1, class = 1, sub = 0, stack = 1, sell = 500})
        T.s:addRef('guide.bags', {[4238] = 6, [4496] = 6, [4245] = 10})
        T.s:addRef('prices', {['2589'] = {low7 = 100, v = 1000}, ['4245'] = {low7 = 1500, v = 1000}})
        T.vendor(71, 'Bags', {['4496'] = 100})
        T.s:set('bags', 'A-R', (function() local a = T.s:get('bags', 'A-R'); a[0].items = {}; return a end)())
        local me = T.s:get('identity', 'A-R'); me.money = %d; T.s:set('identity', 'A-R', me)
    """

    def why_of(self, item):
        return self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'PROF-01' and w.items[1] == '%s' then "
                       "return w.why end end end)()" % item)

    def test_the_character_playing_buys_the_best_bags_it_can_afford_for_everyone(self):
        self.plan(self.SETUP + self.HOUSE_BAG % 100000, current='A-R')
        self.assertIn('A 4245 x8', self.ev("T.wants('PROF-01')"))           # 10-slot over A's four 6-slot and B's four empty
        self.assertIn('The best bags we can afford: 10-slot, for you 4, B 4', self.why_of('4245'))
        self.assertEqual(self.ev("T.rems('craft')"), '')                    # nothing left for the tailor to make

    def test_a_character_under_level_10_gets_its_bags_before_any_training_savings(self):
        # MONEY-13b: A's 10g are all held for its own training; B, level 3, gets its four bags all the same
        self.plan(self.SETUP + self.HOUSE_BAG % 100000 + """
            NS.Train = NS.Train or {}
            NS.Train.trainingHold = function(ctx) if ctx.char == 'A-R' then return 100000 end return 0 end
            local b = T.s:get('identity', 'B-R'); b.level = 3; T.s:set('identity', 'B-R', b)
        """, current='A-R')
        self.assertIn('A 4245 x4', self.ev("T.wants('PROF-01')"))           # B's four empty slots, not A's own
        self.assertIn('Setting up B 4 first', self.why_of('4245'))
        self.assertEqual(self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'PROF-01' and w.items[1] == '4245' "
                                 "then return w.tier end end end)()"), 'training')

    def test_a_new_character_with_bags_on_waits_like_anyone_for_bigger_ones(self):
        # MONEY-13c (11-20: Tidwell made Sparkwright four 10-slot bags and was still told to buy him 12-slot ones)
        self.plan(self.SETUP + self.HOUSE_BAG % 100000 + """
            NS.Train = NS.Train or {}
            NS.Train.trainingHold = function(ctx) if ctx.char == 'A-R' then return 100000 end return 0 end
            local b = T.s:get('identity', 'B-R'); b.level = 3; T.s:set('identity', 'B-R', b)
            local bags = T.s:get('bags', 'B-R'); for i = 1, 4 do bags[i] = {size = 6, family = 0, bag = '4238', items = {}} end
            T.s:set('bags', 'B-R', bags)
        """, current='A-R')
        self.assertNotIn('4245', self.ev("T.wants('PROF-01')"))             # no empty slot: nothing before the savings

    def test_short_of_gold_the_size_that_adds_the_most_slots(self):
        # 25s: one 10-slot (10 slots) or B's four 6-slot pouches at 1s (24 slots)
        self.plan(self.SETUP + self.HOUSE_BAG % 2500, current='A-R')
        self.assertIn('A 4496 x4', self.ev("T.wants('PROF-01')"))
        self.assertIn('for B 4', self.why_of('4496'))


class CooldownTests(ProfCase):
    def test_a_ready_cooldown_is_free_gold(self):
        self.plan("""
            T.item('14342', {name = 'Mooncloth', quality = 2, class = 7, sub = 5, stack = 20, sell = 1000})
            T.item('14047', {name = 'Runecloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 100})
            T.s:addRef('prices', {['14342'] = {low7 = 80000, v = 1000}, ['14047'] = {low7 = 500, v = 1000}})
            T.who('A', {bags = {{'14047', 2}}, skills = {Tailoring = {rank = 250, max = 300}}, recipes = {Tailoring = T.book(250, 300, {
                [18560] = {name = 'Mooncloth', item = '14342', diff = 'grey', cooldown = 0, reagents = {{'14047', 2}}}})}})
        """)
        r = self.ev("T.rem('Make 1 Mooncloth')")
        self.assertEqual(r.why, 'Cooldown ready: free gold, run it')
        self.assertEqual(r.tier, 'ahead')


if __name__ == '__main__':
    unittest.main()


class CampCraftTests(ProfCase):
    """CAMP-04 through the craft plan (11-16: "Make 5 First Aid Kit" waited on reagents nothing asked for)."""
    SETUP = """
        T.item('279968', {name = 'First Aid Kit', quality = 1, class = 15, stack = 20, sell = 0})
        T.item('159', {name = 'Refreshing Spring Water', quality = 1, class = 0, sub = 5, stack = 20, sell = 1})
        T.vendor(1286, 'Edna Mullby', {['159'] = 25})
        T.who('A', {money = 100000, skills = {['First Aid'] = {rank = 44, max = 75}},
            recipes = {['First Aid'] = T.book(44, 75, {[1230117] = {name = 'First Aid Kit', item = '279968', diff = 'grey',
                header = 'Camping', reagents = {{'159', 1}}}})}})
    """

    def setUp(self):
        super().setUp()
        for f in ('Rules/Fight.lua', 'Rules/Camp.lua'):
            self.run_lua(f'assert(loadfile("{(ADDON / f).as_posix()}"))("ArthasForever2", NS)')

    def test_a_camp_item_is_made_with_its_parts_asked_for(self):
        self.plan(self.SETUP)
        self.assertEqual(self.ev("T.rems('craft')"), 'Make 5 First Aid Kit')
        water = self.ev("(function() for _, w in ipairs(T.p.wants) do if w.items[1] == '159' then return w end end end)()")
        self.assertEqual(water['count'], 5)
        self.assertEqual(water['sources'][1]['kind'], 'vendor')

    def test_bought_at_the_house_when_cheaper_than_its_parts(self):
        self.plan(self.SETUP + "T.price({['279968'] = 2})")
        self.assertEqual(self.ev("T.rems('craft')"), '')
        kit = self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'CAMP-04' then return w end end end)()")
        self.assertEqual(kit['sources'][1]['kind'], 'house')
