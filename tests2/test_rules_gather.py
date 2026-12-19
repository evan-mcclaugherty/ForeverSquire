"""Gathering as a source, the pace's reach and the gathering skills (RULES.md PROF-04a, PROF-04b, FARM-17..23,
FIELD-04, MONEY-22/23), as the player would see them in the plan and on the companion."""
import unittest

from base import CoreCase, ADDON

RULES = [ADDON / 'Rules' / f for f in ('Bag.lua', 'Sell.lua', 'Bank.lua', 'Mail.lua', 'House.lua', 'Fight.lua',
                                       'Gather.lua', 'Skill.lua', 'Disenchant.lua')]

HELP = r"""
-- A character: name, class, level, gold, skills {[name] = rank}, bags, where.
T.who = function(name, o)
    o = o or {}
    local k = T.char(name, o.money or 2000, o.bags or {}, o.bank)
    T.s:set('identity', k, {name = name, class = o.class or 'WARRIOR', level = o.level or 15, money = o.money or 2000,
        faction = o.faction or 'Alliance'})
    local skills = {}
    for n, r in pairs(o.skills or {}) do skills[n] = {rank = r, max = o.max or 75} end
    T.s:set('skills', k, skills)
    if o.zone then T.s:set('where', k, {zone = o.zone, town = o.town}) end
    if o.settings then T.s:set('settings', k, o.settings) end
    return k
end
-- A test rule that wants items for a character: {char, item, count, tier}.
T.wants = function(list)
    if NS.Rules.byId['T-WANT'] then
        NS.Rules.byId['T-WANT'] = nil
        for i, r in ipairs(NS.Rules.list) do if r.id == 'T-WANT' then table.remove(NS.Rules.list, i); break end end
    end
    NS.Rules.add{id = 'T-WANT', title = 'a test want', wants = function(ctx)
        for i, w in ipairs(list) do
            if w[1] == ctx.char then ctx:want{item = w[2], count = w[3], tier = w[4] or 'prof', order = i, why = 'for a test craft'} end
        end
    end}
end
T.wantOf = function(rule, item, char, nth)
    local n = 0
    for _, w in ipairs(T.p.wants) do
        if w.rule == rule and (item == nil or w.items[1] == item) and (char == nil or w.char == char) then
            n = n + 1
            if n == (nth or 1) then return w end
        end
    end
end
T.desc = function(rule, item, char, nth)
    local w = T.wantOf(rule, item, char, nth)
    if not w then return 'none' end
    local src = {}
    for _, s in ipairs(w.sources) do
        src[#src + 1] = s.kind .. ' ' .. s.count .. (s.from and (' by ' .. s.from) or '') .. (s.waiting and ' waiting' or '')
    end
    return w.status .. ' ' .. w.have .. '/' .. w.count .. (#src > 0 and (': ' .. table.concat(src, ', ')) or '')
end
T.remindOf = function(id, char)
    for _, r in ipairs(T.p.reminders) do
        if r.id == id and (char == nil or r.char == char) then return r end
    end
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, '\n')
end
-- The errands for a character (Core/Errands.lua calls the gathering hook itself).
T.errands = function(char, opts)
    opts = opts or {}
    local ok, out = pcall(NS.Errands.build, T.p, T.view, {char = char, here = opts.here or {map = 1, x = 0.5, y = 0.5},
        town = opts.town, dist = opts.dist or function(a, b)
            if not a or not b or not a.x or not b.x then return nil end
            return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end})
    if not ok then error(out) end
    T.out = out
    local titles = {}
    for _, r in ipairs(out.rows) do titles[#titles + 1] = r.title .. (r.grey and ' (grey)' or '') end
    return table.concat(titles, ' | ')
end
"""

# A small node table: Peacebloom in Elwynn (1-12, Alliance home), Westfall (12-20, Alliance home) and
# Durotar (Horde home); Kingsblood only in Wetlands (20-30); Copper Vein in Elwynn; Light Leather beasts.
NODES = r"""
T.s:addRef('guide.nodes', {
    zones = {['Elwynn Forest'] = {1, 12, 'EK', 'A'}, ['Westfall'] = {12, 20, 'EK', 'A'}, ['Durotar'] = {1, 12, 'K', 'H'},
        ['Wetlands'] = {20, 30, 'EK'}, ['Loch Modan'] = {12, 20, 'EK', 'A'}},
    nodes = {
        ['Elwynn Forest'] = {{'herb', 'Peacebloom', 1, 1, 48, 54, 75, {2447, 100}}, {'mine', 'Copper Vein', 1, 1, 122, 52, 70, {2770, 100, 2835, 45}},
            {'skin', 'Light Leather', 1, 105, 473, 56, 74, {2318, 39}}},
        ['Westfall'] = {{'herb', 'Peacebloom', 1, 1, 60, 50, 50, {2447, 100}}, {'herb', 'Bruiseweed', 100, 100, 20, 40, 40, {2453, 100}}},
        ['Durotar'] = {{'herb', 'Peacebloom', 1, 1, 90, 50, 50, {2447, 100}}},
        ['Wetlands'] = {{'herb', 'Kingsblood', 125, 125, 40, 40, 40, {3356, 100}}, {'mine', 'Tin Vein', 65, 65, 30, 40, 40, {2771, 100}}},
        ['Loch Modan'] = {{'mine', 'Tin Vein', 65, 65, 50, 40, 40, {2771, 100}}},
    },
    fishing = {['Elwynn Forest'] = 25, ['Westfall'] = 75, ['Wetlands'] = 150},
    lockpicking = {{1, 100, 'A', "Alther's Mill practice lockboxes, NE Redridge Mountains"},
        {1, 100, 'H', "Buccaneer's Strongboxes, The Barrens"}, {100, 150, false, 'Waterlogged Footlockers, Zoram Strand'}},
})
local function item(id, t) T.s:set('iteminfo', id, t) end
item('2447', {name = 'Peacebloom', quality = 1, class = 7, sub = 9, sell = 5, stack = 20})
item('3356', {name = 'Kingsblood', quality = 1, class = 7, sub = 9, sell = 15, stack = 20})
item('2770', {name = 'Copper Ore', quality = 1, class = 7, sub = 7, sell = 5, stack = 20})
item('2771', {name = 'Tin Ore', quality = 1, class = 7, sub = 7, sell = 10, stack = 20})
item('2835', {name = 'Rough Stone', quality = 1, class = 7, sub = 7, sell = 2, stack = 20})
item('2318', {name = 'Light Leather', quality = 1, class = 7, sub = 6, sell = 15, stack = 20})
item('2453', {name = 'Bruiseweed', quality = 2, class = 7, sub = 9, sell = 10, stack = 20})
"""


class GatherCase(CoreCase):
    def setUp(self):
        super().setUp()
        for path in RULES:
            self.run_lua(f'assert(loadfile("{path.as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(HELP + NODES)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


class ReachTests(GatherCase):
    def test_the_pace_line_runs_through_his_numbers(self):
        self.assertEqual([self.ev(f'NS.Gather.line({lv})') for lv in (10, 25, 30, 40, 45, 50, 60)],
                         [60, 150, 169, 206, 225, 250, 300])

    def test_a_short_herb_is_gathered_in_his_own_zones(self):
        self.plan("T.who('A', {level = 15, skills = {Herbalism = 40}}); T.wants({{'A-R', '2447', 10}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 0/10: gather 10')
        self.assertIn('Peacebloom in Westfall and Elwynn Forest (Herbalism 1)', self.ev("T.wantOf('T-WANT', '2447').sources[1].why"))

    def test_the_zone_he_is_in_is_named_first(self):
        self.plan("T.who('A', {level = 15, zone = 'Elwynn Forest', skills = {Herbalism = 40}}); T.wants({{'A-R', '2447', 10}})")
        self.assertIn('Peacebloom in Elwynn Forest and Westfall', self.ev("T.wantOf('T-WANT', '2447').sources[1].why"))

    def test_never_a_node_in_a_zone_above_his_level(self):
        # Kingsblood grows only in the Wetlands (20-30): a level 15 is never sent there (PROF-04a)
        self.plan("T.who('A', {level = 15, skills = {Herbalism = 150}, max = 150}); T.wants({{'A-R', '3356', 5}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '3356')"), 'short 0/5')

    def test_never_a_node_his_skill_cannot_gather(self):
        self.plan("T.who('A', {level = 25, skills = {Herbalism = 100}, max = 150}); T.wants({{'A-R', '3356', 5}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '3356')"), 'short 0/5')
        self.plan("T.who('A', {level = 25, skills = {Herbalism = 125}, max = 150}); T.wants({{'A-R', '3356', 5}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '3356')"), 'acquire 0/5: gather 5')

    def test_never_the_other_factions_home_zones(self):
        self.plan("T.who('A', {level = 5, faction = 'Horde', skills = {Herbalism = 10}}); T.wants({{'A-R', '2447', 5}})")
        why = self.ev("T.wantOf('T-WANT', '2447').sources[1].why")
        self.assertIn('Durotar', why)
        self.assertNotIn('Elwynn', why)

    def test_the_real_node_data_has_his_roadmap_and_the_nodes(self):
        path = (ADDON / 'Data' / 'NodeData.lua').as_posix()
        self.run_lua(f'assert(loadfile("{path}"))("ArthasForever2", NS)')
        self.assertEqual(self.ev("NS.NodeData.zones['Redridge Mountains'][1]"), 20)       # his band: 20-30
        self.assertEqual(self.ev("NS.NodeData.zones['Elwynn Forest'][4]"), 'A')
        self.assertEqual(self.ev("NS.NodeData.zones['Riverglades'][1]"), 35)
        found = self.ev("""(function()
            for _, r in ipairs(NS.NodeData.nodes['Elwynn Forest']) do if r[2] == 'Copper Vein' then return r[1] .. ' ' .. r[3] .. ' ' .. r[8][1] end end
        end)()""")
        self.assertEqual(found, 'mine 1 2770')
        self.assertEqual(self.ev("NS.NodeData.fishing['Elwynn Forest']"), 25)


class SourceTests(GatherCase):
    def test_the_house_wins_while_the_gold_is_there(self):
        self.plan("""
            T.who('A', {level = 15, money = 5000, skills = {Herbalism = 40}}); T.wants({{'A-R', '2447', 10}})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 0/10: house 10')

    def test_short_of_gold_it_is_gathered(self):
        self.plan("""
            T.who('A', {level = 15, money = 390, skills = {Herbalism = 40}}); T.wants({{'A-R', '2447', 10}})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        # 390c less the 300c floor buys 3 at 30c; the rest is gathered
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 0/10: gather 7, house 3')

    def test_green_or_scarce_is_bought_never_gathered_while_the_house_has_a_price(self):
        self.plan("""
            T.who('A', {level = 15, money = 310, skills = {Herbalism = 120}, max = 150}); T.wants({{'A-R', '2453', 4}})
            T.s:addRef('prices', {['2453'] = {low7 = 200, v = 2400}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2453')"), 'waiting 0/4: house 4 waiting')

    def test_green_with_no_house_price_at_all_is_gathered(self):
        self.plan("T.who('A', {level = 15, skills = {Herbalism = 120}, max = 150}); T.wants({{'A-R', '2453', 4}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '2453')"), 'acquire 0/4: gather 4')

    def test_a_scarce_tooltip_counts_as_green(self):
        self.plan("""
            T.who('A', {level = 15, money = 310, skills = {Herbalism = 40}}); T.wants({{'A-R', '2447', 4}})
            T.s:set('item', '2447', {scarce = true})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'waiting 0/4: house 4 waiting')

    def test_another_characters_spare_comes_by_mail_not_gathered(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 40}}); T.who('B', {level = 15, bags = {{'2447', 20}}})
            T.wants({{'A-R', '2447', 20}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 20/20: mail 20 by B-R')
        self.assertEqual(self.ev("T.parts('B-R|bags|0|1')"), '20 mail A-R')

    def test_only_what_the_others_lack_is_gathered(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 40}}); T.who('B', {level = 15, bags = {{'2447', 20}}})
            T.wants({{'A-R', '2447', 30}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 20/30: gather 10, mail 20 by B-R')

    def test_gathered_for_one_want_gathered_for_all(self):
        # FARM-19: the first want is gathered, so the second one is too, though the gold would buy it
        self.plan("""
            T.who('A', {level = 15, money = 390, skills = {Herbalism = 40}})
            T.wants({{'A-R', '2447', 10, 'gear'}, {'A-R', '2447', 2, 'prof'}})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447', nil, 1)"), 'acquire 0/10: gather 7, house 3')
        self.assertEqual(self.ev("T.desc('T-WANT', '2447', nil, 2)"), 'acquire 0/2: gather 2')

    def test_bought_for_one_want_never_gathered_for_another(self):
        self.plan("""
            T.who('A', {level = 15, money = 700, skills = {Herbalism = 40}})
            T.wants({{'A-R', '2447', 10, 'gear'}, {'A-R', '2447', 10, 'prof'}})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447', nil, 1)"), 'acquire 0/10: house 10')
        self.assertEqual(self.ev("T.desc('T-WANT', '2447', nil, 2)"), 'waiting 0/10: house 10 waiting')

    def test_a_gather_ask_is_an_hour_at_most(self):
        # Light Leather: 39% a skin, a skin a minute: an hour gives 23
        self.plan("T.who('A', {level = 10, skills = {Skinning = 40}}); T.wants({{'A-R', '2318', 200}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '2318')"), 'acquire 0/200: gather 23')
        self.assertEqual(self.ev("T.wantOf('T-WANT', '2318').sources[1].minutes"), 59)

    def test_a_gatherer_gathers_for_a_crafter_who_cannot(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Blacksmithing = 60}})
            T.who('G', {level = 15, skills = {Mining = 60, Herbalism = 40}})
            T.wants({{'A-R', '2770', 10}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2770')"), 'acquire 0/10: gather 10 by G-R')
        self.assertEqual(self.ev("T.wantOf('T-WANT', '2770').sources[1].cost"), 30)       # the stamp that brings it
        self.assertEqual(self.ev("T.errands('G-R')"), 'Gather 10 Copper Ore')
        self.assertIn('For A: for a test craft', self.ev("T.out.rows[1].steps[1].why"))
        self.assertEqual(self.ev("T.errands('A-R')"), '')                                # not A's work

    def test_a_gatherer_comes_before_another_crafter_with_the_profession(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Blacksmithing = 60}})
            T.who('C', {level = 15, skills = {Mining = 100, Tailoring = 50}, max = 150})
            T.who('G', {level = 15, skills = {Mining = 60}})
            T.wants({{'A-R', '2770', 10}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2770')"), 'acquire 0/10: gather 10 by G-R')

    def test_with_no_gatherer_any_character_with_the_profession_gathers(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Blacksmithing = 60}})
            T.who('C', {level = 15, skills = {Mining = 90, Tailoring = 50}, max = 150})
            T.wants({{'A-R', '2770', 10}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2770')"), 'acquire 0/10: gather 10 by C-R')

    def test_a_node_grey_for_him_is_bought_not_gathered(self):
        # FARM-32c: Peacebloom is grey at Herbalism 100 (FARM-32b): out of leveling mode it is bought, never gathered
        self.plan("""
            T.who('A', {level = 15, money = 390, skills = {Herbalism = 100}, max = 150}); T.wants({{'A-R', '2447', 10}})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        # the gold short: the buy waits for it, nothing asked to gather (was "gather 7, house 3")
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'waiting 0/10: house 10 waiting')
        self.assertEqual(self.ev("#NS.Gather.places(NS.Rules.context(T.view, 'A-R'), 'A-R', '2447')"), 0)
        self.assertEqual(self.ev("#NS.Gather.places(NS.Rules.context(T.view, 'A-R'), 'A-R', '2447', true)"), 2)
        self.plan("""
            T.who('A', {level = 15, money = 5000, skills = {Herbalism = 100}, max = 150}); T.wants({{'A-R', '2447', 10}})
            T.s:addRef('prices', {['2447'] = {low7 = 30, v = 2400}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 0/10: house 10')
        # one below grey still gathers
        self.plan("T.who('A', {level = 15, money = 300, skills = {Herbalism = 99}, max = 150}); T.wants({{'A-R', '2447', 10}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 0/10: gather 10')

    def test_in_leveling_mode_a_grey_node_is_still_gathered_on_the_way(self):
        # FARM-32c, PROF-72: "when not in leveling mode"
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 100}, max = 150}); T.wants({{'A-R', '2447', 10}})
            T.s:set('settings', 'account', {leveling = true})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2447')"), 'acquire 0/10: gather 10')

    def test_a_grey_node_for_one_is_gathered_by_another_it_still_teaches(self):
        # FARM-32c: grey for the crafter's own skill; a gatherer still levels on it
        self.plan("""
            T.who('A', {level = 15, skills = {Mining = 100, Blacksmithing = 60}, max = 150})
            T.who('G', {level = 15, skills = {Mining = 60}})
            T.wants({{'A-R', '2770', 10}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2770')"), 'acquire 0/10: gather 10 by G-R')

    def test_skinning_is_unchanged(self):
        # FARM-32c: his table was herbs and ore
        self.plan("T.who('A', {level = 10, skills = {Skinning = 250}, max = 300}); T.wants({{'A-R', '2318', 5}})")
        self.assertEqual(self.ev("T.desc('T-WANT', '2318')"), 'acquire 0/5: gather 5')

    def test_a_resting_character_is_never_asked(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Blacksmithing = 60}})
            T.who('G', {level = 15, skills = {Mining = 60}, settings = {resting = true}})
            T.wants({{'A-R', '2770', 10}})
        """)
        self.assertEqual(self.ev("T.desc('T-WANT', '2770')"), 'short 0/10')

    def test_a_gatherer_is_known_by_its_professions(self):
        self.plan("""
            T.who('G', {level = 15, skills = {Mining = 60, Herbalism = 40, Cooking = 10, ['First Aid'] = 30}})
            T.who('C', {level = 15, skills = {Mining = 60, Blacksmithing = 40}})
        """)
        self.assertTrue(self.ev("NS.Gather.isGatherer(T.view, 'G-R')"))
        self.assertFalse(self.ev("NS.Gather.isGatherer(T.view, 'C-R')"))


class RowTests(GatherCase):
    def test_out_in_the_world_gathering_leads_the_town_errands(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 40}, bags = {{'90201', 3}, {'90201', 3}, {'90201', 3}, {'90201', 3},
                {'90201', 3}}})                                                  -- SELL-17c: five stacks make a stop
            T.s:set('iteminfo', '90201', {name = 'Broken Fang', quality = 0, class = 15, sell = 5, stack = 20})
            T.wants({{'A-R', '2447', 10}})
        """)
        self.assertEqual(self.ev("T.errands('A-R')"), 'Gather 10 Peacebloom | Next city: 5 things waiting (grey)')

    def test_never_ahead_of_a_stop_he_is_standing_at(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 40}, money = 5000})
            T.wants({{'A-R', '2447', 10}})
            NS.Rules.add{id = 'T-NEAR', title = 'near', wants = function(ctx)
                ctx:remind{text = 'Repair', kind = 'repair', near = 150, place = {kind = 'vendor', npc = 77}} end}
            T.s:set('vendor', 77, {name = 'Smith', place = {map = 1, x = 0.51, y = 0.5}, items = {}})
        """)
        self.assertEqual(self.ev("T.errands('A-R')"), 'Repair | Gather 10 Peacebloom')

    def test_ahead_of_a_stop_further_off(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 40}, money = 5000})
            T.wants({{'A-R', '2447', 10}})
            NS.Rules.add{id = 'T-NEAR', title = 'near', wants = function(ctx)
                ctx:remind{text = 'Repair', kind = 'repair', near = 150, place = {kind = 'vendor', npc = 77}} end}
            T.s:set('vendor', 77, {name = 'Smith', place = {map = 1, x = 0.6, y = 0.5}, items = {}})
        """)
        self.assertEqual(self.ev("T.errands('A-R')"), 'Gather 10 Peacebloom | Repair')

    def test_in_a_town_gathering_comes_after_the_towns_work(self):
        self.plan("""
            T.who('A', {level = 15, skills = {Herbalism = 40}, money = 5000})
            T.wants({{'A-R', '2447', 10}})
            NS.Rules.add{id = 'T-NEAR', title = 'near', wants = function(ctx)
                ctx:remind{text = 'Repair', kind = 'repair', place = {kind = 'vendor', npc = 77}} end}
            T.s:set('vendor', 77, {name = 'Smith', place = {map = 1, x = 0.6, y = 0.5}, items = {}})
        """)
        self.assertEqual(self.ev("T.errands('A-R', {town = 'Goldshire'})"), 'Repair | Gather 10 Peacebloom')

    def test_two_wants_of_one_herb_are_one_row(self):
        self.plan("T.who('A', {level = 15, skills = {Herbalism = 40}}); T.wants({{'A-R', '2447', 10}, {'A-R', '2447', 4}})")
        self.assertEqual(self.ev("T.errands('A-R')"), 'Gather 14 Peacebloom')


class RepairPlacementTests(GatherCase):
    """FIGHT-37 (11-27: "Only near or on the way"): the repair goes to one repairer of the zone: one his journey stops at,
    else one within 150 yd of him, else in a town one on his way; else no row."""
    REP = """
        T.who('A', {level = 15, money = 5000})
        NS.Rules.add{id = 'T-REP', title = 'repair', wants = function(ctx)
            ctx:remind{text = 'Repair', kind = 'repair', near = 150, where = 'town', place = {kind = 'vendor', npc = 70, npcs = %s}} end}
        T.s:set('vendor', 70, {name = 'Far Smith', place = {map = 1, x = 0.9, y = 0.5}, items = {}, repair = true})
        T.s:set('vendor', 71, {name = 'Near Smith', place = {map = 1, x = 0.6, y = 0.5}, items = {}, repair = true})
        T.s:set('vendor', 72, {name = 'Side Smith', place = {map = 1, x = 0.5, y = 0.75}, items = {}, repair = true})
        T.s:set('vendor', 73, {name = 'Way Smith', place = {map = 1, x = 0.68, y = 0.5}, items = {}, repair = true})
    """

    def tearDown(self):
        self.run_lua("NS.Rules.byId['T-REP'] = nil; for i, r in ipairs(NS.Rules.list) do if r.id == 'T-REP' then "
                     "table.remove(NS.Rules.list, i); break end end")
        super().tearDown()

    def stop(self):
        return self.ev("(function() for _, r in ipairs(T.out.rows) do if r.title == 'Repair' then return r.placeName end end end)()")

    def test_a_far_repairer_alone_is_no_row(self):
        # 11-27, Stormwind: walks of 485, 445 and 218 yd to spend 9c at 95%
        self.plan(self.REP % '{70, 72}')
        self.assertNotIn('Repair', self.ev("T.errands('A-R', {town = 'Goldshire'})"))
        self.assertEqual(self.ev('T.out.nextCity'), 0)                           # no count either
        self.assertNotIn('Repair', self.ev("T.errands('A-R')"))                  # out of town too

    def test_the_nearest_within_150_yd_takes_it(self):
        self.plan(self.REP % '{70, 71, 72}')
        self.assertIn('Repair', self.ev("T.errands('A-R', {town = 'Goldshire'})"))
        self.assertEqual(self.stop(), 'Near Smith')
        self.assertEqual(self.ev("(function() local n = 0 for _, r in ipairs(T.out.rows) do if r.title == 'Repair' then "
                                 "n = n + 1 end end return n end)()"), 1)

    def test_one_on_his_way_to_another_stop(self):
        # a stop 280 yd off; Way Smith 180 yd from him, 100 yd short of it: on the way. Side Smith 250 yd aside: never
        self.plan(self.REP % '{70, 72, 73}' + """
            NS.Rules.add{id = 'T-STOP', title = 'a stop', wants = function(ctx)
                ctx:remind{text = 'Visit', kind = 'remind', where = 'town', place = {kind = 'vendor', npc = 74}} end}
            T.s:set('vendor', 74, {name = 'Stop', place = {map = 1, x = 0.78, y = 0.5}, items = {}})""")
        try:
            self.ev("T.errands('A-R', {town = 'Goldshire'})")
            self.assertEqual(self.stop(), 'Way Smith')
        finally:
            self.run_lua("NS.Rules.byId['T-STOP'] = nil; for i, r in ipairs(NS.Rules.list) do if r.id == 'T-STOP' then "
                         "table.remove(NS.Rules.list, i); break end end")

    def test_it_rides_with_a_stop_made_anyway(self):
        # the far repairer is also where another errand goes: the repair joins that stop, however far
        self.plan(self.REP % '{70, 71}' + """
            NS.Rules.add{id = 'T-STOP', title = 'a stop', wants = function(ctx)
                ctx:remind{text = 'Visit', kind = 'remind', where = 'town', place = {kind = 'vendor', npc = 70}} end}""")
        try:
            self.ev("T.errands('A-R', {town = 'Goldshire', dist = function(a, b) if not a or not b or not a.x or not b.x then "
                    "return nil end return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 600 end})")
            self.assertEqual(self.stop(), 'Far Smith')                             # with the visit there, not Near Smith
            self.assertEqual(self.ev("(function() local n = 0 for _, r in ipairs(T.out.rows) do if r.title == 'Repair' "
                                     "then n = n + 1 end end return n end)()"), 1)
        finally:
            self.run_lua("NS.Rules.byId['T-STOP'] = nil; for i, r in ipairs(NS.Rules.list) do if r.id == 'T-STOP' then "
                         "table.remove(NS.Rules.list, i); break end end")


class PaceTests(GatherCase):
    def test_a_leveler_behind_the_line_gets_a_quiet_line_with_the_nearest_nodes(self):
        self.plan("""
            T.who('A', {level = 30, zone = 'Loch Modan', skills = {Mining = 70}, max = 150})
            T.s:set('settings', 'account', {levelers = {Mining = 'A-R'}})
        """)
        r = "T.remindOf('pace-Mining')"
        self.assertEqual(self.ev(r + '.text'), 'Mine Tin Vein: 99 behind')        # the line at 30 is 169
        self.assertEqual(self.ev(r + '.where'), 'field')
        self.assertIn('Tin Vein in Loch Modan and Wetlands (Mining 65)', self.ev(r + '.why'))
        self.assertNotIn('egacy', self.ev(r + '.why'))
        self.assertIsNone(self.ev(r + '.place'))                                  # never a trip

    def test_in_a_town_the_line_waits_for_the_world(self):
        self.plan("""
            T.who('A', {level = 30, zone = 'Loch Modan', town = 'Thelsamar', skills = {Mining = 70}, max = 150})
            T.s:set('settings', 'account', {levelers = {Mining = 'A-R'}})
        """)
        self.assertIsNone(self.ev("T.remindOf('pace-Mining')"))

    def test_ahead_of_the_zones_past_level_37(self):
        # level 40: the line is 206, but 5 x (40 + 2) = 210 keeps him ahead of the zones (FARM-21)
        self.plan("""
            T.who('A', {level = 40, skills = {Herbalism = 200}, max = 225})
            T.s:set('settings', 'account', {levelers = {Herbalism = 'A-R'}})
        """)
        self.assertIn(': 10 behind', self.ev("T.remindOf('pace-Herbalism').text"))

    def test_only_the_character_switched_on_is_levelled(self):
        self.plan("""
            T.who('A', {level = 30, skills = {Mining = 60}, max = 75})
            T.s:set('settings', 'account', {levelers = {Mining = 'B-R'}})
        """)
        self.assertIsNone(self.ev("T.remindOf('pace-Mining')"))

    def test_on_the_line_nothing_is_said(self):
        self.plan("""
            T.who('A', {level = 10, skills = {Herbalism = 60}, max = 75})
            T.s:set('settings', 'account', {levelers = {Herbalism = 'A-R'}})
        """)
        self.assertIsNone(self.ev("T.remindOf('pace-Herbalism')"))

    def test_the_next_rank_is_trained_once_its_skill_and_level_are_there(self):
        self.plan("""
            T.who('A', {level = 22, money = 10000, skills = {Herbalism = 140}, max = 150})
            T.s:set('settings', 'account', {levelers = {Herbalism = 'A-R'}})
            T.s:addRef('guide.trainers', {[908] = {'Herbalism', 1}})
            T.s:addRef('guide.lessons', {{{'Apprentice Herbalist', 10, 0, 0, 0}, {'Journeyman Herbalist', 500, 50, 10, 0},
                {'Expert Herbalist', 5000, 125, 20, 0}, {'Artisan Herbalist', 50000, 200, 35, 0}}})
            T.s:addRef('guide.npcs', {[908] = {'Flora Silverwind', 'A', 1, 50, 50}})
        """)
        r = "T.remindOf('rank-Herbalism')"
        self.assertEqual(self.ev(r + '.text'), 'Train Expert Herbalist')
        self.assertEqual(self.ev(r + '.cost'), 5000)
        self.assertEqual(self.ev(r + '.tier'), 'training')
        self.assertEqual(self.ev(r + '.lesson'), 'Expert Herbalist')
        self.assertEqual(self.ev(r + '.place.npcs[1]'), 908)

    def test_the_rank_follows_a_trainer_seen_teaching_it(self):
        # DATA-09a (11-23, the whole-process review): the live trainer and its price before the guide's
        self.plan("""
            T.who('A', {level = 22, money = 10000, skills = {Herbalism = 140}, max = 150})
            T.s:set('settings', 'account', {levelers = {Herbalism = 'A-R'}})
            T.s:addRef('guide.trainers', {[908] = {'Herbalism', 1}})
            T.s:addRef('guide.lessons', {{{'Expert Herbalist', 5000, 125, 20, 0}}})
            T.s:addRef('guide.npcs', {[908] = {'Flora Silverwind', 'A', 1, 50, 50}, [999] = {'Malvor', 'A', 1, 40, 40}})
            T.s:set('trainer', 999, {name = 'Malvor', tradeskill = true,
                services = {{name = 'Expert Herbalist', cost = 4500, category = 'available'}}})
        """)
        r = "T.remindOf('rank-Herbalism')"
        self.assertEqual(self.ev(r + '.cost'), 4500)
        self.assertEqual(self.ev(r + '.place.npcs[1]'), 999)

    def test_no_trainer_known_for_the_rank_makes_no_row(self):
        # DATA-09a: never a "here" row holding the button with nowhere to go
        self.plan("""
            T.who('A', {level = 22, money = 10000, skills = {Herbalism = 140}, max = 150})
            T.s:set('settings', 'account', {levelers = {Herbalism = 'A-R'}})
        """)
        self.assertIsNone(self.ev("T.remindOf('rank-Herbalism')"))             # no price, no trainer: no row at all

    def test_no_trip_to_train_without_the_gold(self):
        self.plan("""
            T.who('A', {level = 22, money = 2000, skills = {Herbalism = 140}, max = 150})
            T.s:set('settings', 'account', {levelers = {Herbalism = 'A-R'}})
            T.s:addRef('guide.trainers', {[908] = {'Herbalism', 1}})
            T.s:addRef('guide.lessons', {{{'Expert Herbalist', 5000, 125, 20, 0}}})
            T.s:addRef('guide.npcs', {[908] = {'Flora Silverwind', 'A', 1, 50, 50}})
        """)
        self.assertEqual(self.ev("T.remindOf('rank-Herbalism').text"), 'Save for Expert Herbalist')
        self.assertTrue(self.ev("T.remindOf('rank-Herbalism').waiting"))           # its stop greyed: no trip
        self.assertEqual(self.ev("T.remindOf('rank-Herbalism').place.npcs[1]"), 908)

    def test_the_next_ranks_gold_is_saved_ahead(self):
        # level 19, Mining 110 of 150: Expert needs 125 and level 20, both within 2 levels of the pace
        self.plan("""
            T.who('A', {level = 19, money = 10000, skills = {Mining = 110}, max = 150})
            T.s:set('settings', 'account', {levelers = {Mining = 'A-R'}})
            T.s:addRef('guide.trainers', {[1701] = {'Mining', 1}})
            T.s:addRef('guide.lessons', {{{'Journeyman Miner', 500, 50, 10, 0}, {'Expert Miner', 5000, 125, 20, 0}}})
            T.s:addRef('guide.npcs', {[1701] = {'Geofram Bouldertoe', 'A', 1, 50, 50}})
        """)
        r = "T.remindOf('rank-Mining')"
        self.assertEqual(self.ev(r + '.text'), 'Save for Expert Miner')
        # FARM-21a (11-20: "stuck on saving for journeyman. that's not a todo or an action"): gold held, a greyed line
        self.assertEqual(self.ev(r + '.kind'), 'save')
        self.assertEqual(self.ev(r + '.grey'), 'Held for Mining 125')
        self.assertIsNone(self.ev(r + '.waiting'))
        self.assertIsNone(self.ev(r + '.place'))
        self.assertEqual(self.ev("T.p.reserved['A-R']"), 5000)                   # held from everything below training

    def test_a_rank_not_due_is_never_a_row_to_do_even_with_gold_sent_for_it(self):
        # 11-20, Sparkwright: Mining 30 of 75, Journeyman at 50: Idlewood's gold for it took the "waiting" off and the
        # line held the big button with nothing to do
        self.plan("""
            T.who('A', {level = 11, money = 0, skills = {Mining = 30}, max = 75})
            T.s:set('settings', 'account', {levelers = {Mining = 'A-R'}})
            T.s:addRef('guide.trainers', {[1701] = {'Mining', 1}})
            T.s:addRef('guide.lessons', {{{'Journeyman Miner', 500, 50, 10, 0}}})
            T.s:addRef('guide.npcs', {[1701] = {'Geofram Bouldertoe', 'A', 1, 50, 50}})
        """)
        r = "T.remindOf('rank-Mining')"
        self.assertEqual(self.ev(r + '.kind'), 'save')
        self.assertEqual(self.ev(r + '.grey'), 'Held for Mining 50')


class FishingLaneTests(GatherCase):
    def test_the_fisherman_gets_the_best_water_for_his_skill(self):
        self.run_lua("""
            T.who('A', {level = 30, skills = {Fishing = 100}, max = 150})
            T.s:set('settings', 'account', {fisherman = 'A-R'})
            T.view = T.s:view()
            T.ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})
            T.f = NS.Gather.fishing(T.ctx)
        """)
        self.assertEqual(self.ev('T.f.zone'), 'Westfall')
        self.assertEqual(self.ev('T.f.gap'), 69)

    def test_only_the_fisherman(self):
        self.run_lua("""
            T.who('A', {level = 30, skills = {Fishing = 100}, max = 150})
            T.view = T.s:view()
            T.ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})
        """)
        self.assertIsNone(self.ev('NS.Gather.fishing(T.ctx)'))


class SupplyTests(GatherCase):
    SETUP = r"""
        T.who('A', {level = 20, money = %d, skills = {['First Aid'] = 60}, max = 150, bags = {{'2589', 10}}})
        T.s:set('iteminfo', '1251', {name = 'Linen Bandage', quality = 1, class = 0, sub = 7, stack = 20, sell = 1})
        T.s:set('iteminfo', '2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
        T.s:set('recipes', 'A-R', {['First Aid'] = {[3275] = {name = 'Linen Bandage', item = '1251', learned = true,
            diff = 'yellow', reagents = {{item = '2589', count = 1}}}}})
        T.s:addRef('prices', {['1251'] = {low7 = 40, v = 2400}})
    """

    def test_short_of_gold_bandages_are_made_from_the_cloth_in_the_bags(self):
        self.plan(self.SETUP % 0)
        self.assertEqual(self.ev("T.desc('FIGHT-03', '1251')"), 'acquire 0/5: craft 5')   # five (11-27)
        self.assertIn('the gold is short', self.ev("T.wantOf('FIGHT-03', '1251').sources[1].why"))

    def test_with_the_gold_they_are_made_all_the_same(self):
        # FIGHT-03b (11-27: "stop buying bandages from the AH ... craft what we can with what we have"; was: bought at the
        # house while the gold was there)
        self.plan(self.SETUP % 5000)
        self.assertEqual(self.ev("T.desc('FIGHT-03', '1251')"), 'acquire 0/5: craft 5')


if __name__ == '__main__':
    unittest.main()


class RisingTests(GatherCase):
    """FARM-38 (11-19, "do what you recommend": the auction house analysis): a material he can gather now that rose 25%+
    in a week is one quiet line."""
    def setUp(self):
        super().setUp()
        self.run_lua(f'assert(loadfile("{(ADDON / "Rules" / "Farm.lua").as_posix()}"))("ArthasForever2", NS)')

    def test_copper_up_45_percent_this_week_is_worth_mining(self):
        self.plan("""
            T.s:addRef('prices', {
                ['2770'] = {low7 = 81, ref = 90, v = 100000, h = '1:100:9000:95;2:100:9000:95;3:95:9000:90;7:69:9000:60;8:70:9000:60;9:66:9000:60'},
                ['2447'] = {low7 = 40, ref = 40, v = 100000, h = '1:40:9000:38;2:40:9000:38;3:40:9000:38;7:39:9000:38;8:40:9000:38;9:41:9000:38'}})
            T.who('A', {level = 15, zone = 'Elwynn Forest', skills = {Mining = 40, Herbalism = 40}})
        """)
        r = 'T.remindOf("rising:2770", "A-R")'
        self.assertIn('Copper Ore up 45% this week: worth mining', self.ev(f'{r}.text'))
        self.assertIn('Copper Vein in Elwynn Forest', self.ev(f'{r}.why'))
        self.assertIsNone(self.ev('T.remindOf("rising:2447", "A-R")'))          # Peacebloom held its price

    def test_nothing_he_cannot_gather(self):
        self.plan("""
            T.s:addRef('prices', {['2770'] = {low7 = 81, v = 100000, h = '1:100:9000:95;2:100:9000:95;3:95:9000:90;7:69:9000:60;8:70:9000:60;9:66:9000:60'}})
            T.who('A', {level = 15, zone = 'Elwynn Forest', skills = {Herbalism = 40}})
        """)
        self.assertIsNone(self.ev('T.remindOf("rising:2770", "A-R")'))
