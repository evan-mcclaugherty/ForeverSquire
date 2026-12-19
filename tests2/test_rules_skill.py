"""Skills and disenchanting (RULES.md SKILL-01, SKILL-02, SKILL-04, SKILL-06, SKILL-08, SKILL-11; PROF-44..49,
MAIL-10), as the player would see them in the plan."""
import unittest

from base import CoreCase, ADDON

RULES = [ADDON / 'Rules' / f for f in ('Bag.lua', 'Sell.lua', 'Bank.lua', 'Mail.lua', 'House.lua',
                                       'Gather.lua', 'Skill.lua', 'Disenchant.lua')]

HELP = r"""
T.who = function(name, o)
    o = o or {}
    local k = T.char(name, o.money or 5000, o.bags or {}, o.bank)
    T.s:set('identity', k, {name = name, class = o.class or 'WARRIOR', level = o.level or 20, money = o.money or 5000,
        faction = o.faction or 'Alliance'})
    local skills = {}
    for n, r in pairs(o.skills or {}) do skills[n] = {rank = r, max = (o.max or {})[n] or 150} end
    T.s:set('skills', k, skills)
    if o.settings then T.s:set('settings', k, o.settings) end
    if o.recipes then T.s:set('recipes', k, o.recipes) end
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
    for _, s in ipairs(w.sources) do src[#src + 1] = s.kind .. ' ' .. s.count .. (s.waiting and ' waiting' or '') end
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
T.ctx = function(char)
    T.view = T.s:view()
    return NS.Rules.context(T.view, char, char, {id = 'x'}, {holdingsOf = function() return {} end})
end
local function item(id, t) T.s:set('iteminfo', id, t) end
T.item = item
"""


class SkillCase(CoreCase):
    def setUp(self):
        super().setUp()
        for path in RULES:
            self.run_lua(f'assert(loadfile("{path.as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(HELP)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


POISONS = r"""
T.item('6947', {name = 'Instant Poison', quality = 1, class = 0, stack = 20, sell = 5})
T.item('3775', {name = 'Crippling Poison', quality = 1, class = 0, stack = 20, sell = 5})
T.item('2928', {name = 'Dust of Decay', quality = 1, class = 7, stack = 20, sell = 5})
T.item('2930', {name = 'Essence of Pain', quality = 1, class = 7, stack = 20, sell = 5})
T.item('3371', {name = 'Empty Vial', quality = 1, class = 7, stack = 20, sell = 1})
T.s:set('vendor', 1326, {name = 'Sloan McCoy', place = {zone = 'Stormwind City'},
    items = {['2928'] = {price = 25, lot = 1}, ['2930'] = {price = 25, lot = 1}, ['3371'] = {price = 4, lot = 1}}})
for _, k in ipairs({'2928', '2930', '3371'}) do T.s:set('sells', k, {1326}) end
T.book = function(instant, crippling)
    return {Poisons = {_at = 900,
        [8681] = {name = 'Instant Poison', item = '6947', learned = true, diff = instant,
            reagents = {{item = '2928', count = 1}, {item = '3371', count = 1}}},
        [3420] = {name = 'Crippling Poison', item = '3775', learned = true, diff = crippling,
            reagents = {{item = '2930', count = 1}, {item = '3371', count = 1}}}}}
end
"""


class PoisonTests(SkillCase):
    def setUp(self):
        super().setUp()
        self.run_lua(POISONS)

    def test_poisons_are_raised_ahead_of_the_lessons_due_in_two_levels(self):
        # level 26: Instant Poison II comes at 28 and needs 120 Poisons
        self.plan("T.who('A', {class = 'ROGUE', level = 26, skills = {Poisons = 100}, max = {Poisons = 130}, recipes = T.book('yellow', 'grey')})")
        r = "T.remindOf('skill-Poisons')"
        self.assertEqual(self.ev(r + '.kind'), 'craft')
        self.assertEqual(self.ev(r + '.text'), 'Make 20 Instant Poison')
        self.assertEqual(self.ev(r + '.parts[1].item'), '2928')
        self.assertIn('for Instant Poison II at level 28', self.ev(r + '.why'))
        self.assertEqual(self.ev("T.desc('SKILL-04', '2928')"), 'acquire 0/20: vendor 20')
        self.assertEqual(self.ev("T.wantOf('SKILL-04', '2928').sources[1].npc"), 1326)

    def test_the_least_gold_a_point(self):
        # the same cost, but an orange Crippling Poison gives a point every make
        self.plan("T.who('A', {class = 'ROGUE', level = 26, skills = {Poisons = 110}, max = {Poisons = 130}, recipes = T.book('yellow', 'orange')})")
        self.assertEqual(self.ev("T.remindOf('skill-Poisons').text"), 'Make 10 Crippling Poison')

    def test_never_a_green_recipe_for_skill(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 26, skills = {Poisons = 100}, max = {Poisons = 130}, recipes = T.book('green', 'grey')})")
        self.assertIsNone(self.ev("T.remindOf('skill-Poisons')"))
        self.assertEqual(self.ev("T.desc('SKILL-04', '2928')"), 'none')

    def test_never_past_the_cap(self):
        # level 22: Mind-numbing at 24 needs 100, but the cap at 22 is 110: the target is 100, not more
        self.plan("T.who('A', {class = 'ROGUE', level = 22, skills = {Poisons = 95}, max = {Poisons = 110}, recipes = T.book('orange', 'orange')})")
        self.assertEqual(self.ev("T.remindOf('skill-Poisons').text"), 'Make 5 Crippling Poison')

    def test_ahead_of_the_lessons_nothing_is_made(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 26, skills = {Poisons = 120}, max = {Poisons = 130}, recipes = T.book('yellow', 'orange')})")
        self.assertIsNone(self.ev("T.remindOf('skill-Poisons')"))

    def test_only_whole_makes_the_gold_covers(self):
        # level 26: the floor is 520c; 100c over it buys 3 makes at 29c
        self.plan("T.who('A', {class = 'ROGUE', level = 26, money = 620, skills = {Poisons = 110}, max = {Poisons = 130}, recipes = T.book('yellow', 'orange')})")
        self.assertEqual(self.ev("T.remindOf('skill-Poisons').text"), 'Make 3 Crippling Poison')

    def test_parts_held_need_no_gold(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 26, money = 0, bags = {{'2930', 4}, {'3371', 4}}, skills = {Poisons = 110}, max = {Poisons = 130}, recipes = T.book('yellow', 'orange')})")
        self.assertEqual(self.ev("T.remindOf('skill-Poisons').text"), 'Make 4 Crippling Poison')

    def test_the_window_never_read_plans_nothing(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 26, skills = {Poisons = 100}, max = {Poisons = 130}})")
        self.assertIsNone(self.ev("T.remindOf('skill-Poisons')"))


FIRST_AID = r"""
T.item('1251', {name = 'Linen Bandage', quality = 1, class = 0, sub = 7, stack = 20, sell = 1})
T.item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
T.s:addRef('prices', {['2589'] = {low7 = 20, v = 2400}})
T.aid = {['First Aid'] = {[3275] = {name = 'Linen Bandage', item = '1251', learned = true, diff = 'yellow',
    reagents = {{item = '2589', count = 1}}}}}
"""


class FirstAidTests(SkillCase):
    def setUp(self):
        super().setUp()
        self.run_lua(FIRST_AID)
        # the craft plan (Rules/Prof.lua) is loaded with the core; these tests are about SKILL-06 alone
        self.run_lua('T.prof = NS.Prof; NS.Prof = nil')

    def test_when_the_craft_plan_levels_first_aid_it_is_left_to_it(self):
        self.run_lua('NS.Prof = T.prof')
        self.plan("T.who('A', {level = 20, skills = {['First Aid'] = 60}, settings = {firstAid = true}, recipes = T.aid})")
        self.assertIsNone(self.ev("T.remindOf('skill-First Aid')"))

    def test_switched_on_it_is_levelled_on_the_pace_from_house_cloth(self):
        self.plan("T.who('A', {level = 20, skills = {['First Aid'] = 60}, settings = {firstAid = true}, recipes = T.aid})")
        self.assertEqual(self.ev("T.remindOf('skill-First Aid').text"), 'Make 20 Linen Bandage')
        self.assertIn('the pace at level 20 is 120', self.ev("T.remindOf('skill-First Aid').why"))
        self.assertEqual(self.ev("T.desc('SKILL-06', '2589')"), 'acquire 0/20: house 20')

    def test_not_switched_on_nothing(self):
        self.plan("T.who('A', {level = 20, skills = {['First Aid'] = 60}, recipes = T.aid})")
        self.assertIsNone(self.ev("T.remindOf('skill-First Aid')"))
        self.plan("T.who('A', {level = 20, skills = {['First Aid'] = 60}, settings = {firstAid = false}, recipes = T.aid})")
        self.assertIsNone(self.ev("T.remindOf('skill-First Aid')"))

    def test_on_the_pace_nothing(self):
        self.plan("T.who('A', {level = 10, skills = {['First Aid'] = 60}, settings = {firstAid = true}, recipes = T.aid})")
        self.assertIsNone(self.ev("T.remindOf('skill-First Aid')"))

    def test_in_a_town_the_parts_come_to_the_bags(self):
        self.plan("""T.who('A', {level = 20, skills = {['First Aid'] = 60}, settings = {firstAid = true}, recipes = T.aid,
            bank = {{'2589', 20}}})
            T.s:set('where', 'A-R', {zone = 'Elwynn Forest', town = 'Goldshire'})""")
        self.assertEqual(self.ev("T.wantOf('SKILL-06', '2589').where"), 'bags')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 keep take')


LOCKS = r"""
T.s:addRef('guide.nodes', {lockpicking = {{1, 100, 'A', "Alther's Mill practice lockboxes, NE Redridge Mountains"},
    {1, 100, 'H', "Buccaneer's Strongboxes on the pirate ship SE of Ratchet, The Barrens"},
    {100, 150, false, 'Waterlogged Footlockers at Zoram Strand, Ashenvale'}}})
"""


class LockpickingTests(SkillCase):
    """SKILL-11c (11-20: "only train when we are high enough level to open the next level locked boxes"): the target
    his level allows, under its skill."""
    def setUp(self):
        super().setUp()
        self.run_lua(LOCKS)

    def test_a_target_his_level_allows_names_the_place_for_its_skill(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 20, skills = {Lockpicking = 40}})")
        r = "T.remindOf('lockpicking')"
        self.assertEqual(self.ev(r + '.text'), 'Lockpicking to 70')                    # Iron Lockboxes, cap 100
        self.assertIn("For Iron Lockboxes: Lockpicking 40 of 70.", self.ev(r + '.why'))
        self.assertIn("Alther's Mill", self.ev(r + '.why'))
        self.assertIn('Next: 125 at level 25 for Strong Iron Lockboxes.', self.ev(r + '.why'))
        self.assertEqual(self.ev(r + '.where'), 'field')

    def test_the_horde_place_for_the_horde(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 20, faction = 'Horde', skills = {Lockpicking = 40}})")
        self.assertIn('Buccaneer', self.ev("T.remindOf('lockpicking').why"))

    def test_between_targets_nothing(self):
        self.plan("T.who('A', {class = 'ROGUE', level = 24, skills = {Lockpicking = 90}})")   # 70 done, 125 at 25
        self.assertIsNone(self.ev("T.remindOf('lockpicking')"))

    def test_the_targets_by_level(self):
        self.assertEqual(self.ev("NS.Skill.lockTarget(26).skill"), 125)
        self.assertEqual(self.ev("select(2, NS.Skill.lockTarget(26)).skill"), 150)
        self.assertEqual(self.ev("select(2, NS.Skill.lockTarget(26)).level"), 30)
        self.assertEqual(self.ev("NS.Skill.lockTarget(56).skill"), 280)
        self.assertEqual(self.ev("NS.Skill.lockTarget(60).skill"), 300)
        self.assertIsNone(self.ev("select(2, NS.Skill.lockTarget(60))"))


# SKILL-11a: his list with the spots build_nodedata.py adds (positions from pfQuest's boxes) and the zones' bands
SPOTS = r"""
T.s:addRef('guide.nodes', {
    zones = {['Ashenvale'] = {20, 30, 'K'}, ['Hillsbrad Foothills'] = {20, 30, 'EK'}, ['Wetlands'] = {20, 30, 'EK'},
        ['Darkshore'] = {12, 20, 'K', 'A'}, ['Badlands'] = {35, 45, 'EK'}, ['Redridge Mountains'] = {20, 30, 'EK'}},
    lockpicking = {
        {1, 100, 'A', "Alther's Mill practice lockboxes, NE Redridge Mountains", {{"Alther's Mill", 'Redridge Mountains', 1433, 47, 45.4, 16}}},
        {100, 150, false, 'Waterlogged Footlockers in Lake Everstill, Redridge Mountains, at Zoram Strand, Ashenvale, or Durnholde Keep, Hillsbrad Foothills',
            {{'Lake Everstill', 'Redridge Mountains', 1433, 40.7, 60.4, false}, {'Zoram Strand', 'Ashenvale', 1440, 11.8, 22.6, false},
             {'Durnholde Keep', 'Hillsbrad Foothills', 1424, 79, 42.8, false}}},
        {150, 175, false, 'Battered Footlockers upstairs in Angor Fortress, Badlands', {{'Angor Fortress', 'Badlands', 1418, 41.3, 27.9, false}}}}})
"""


class LockSpotTests(SkillCase):
    def setUp(self):
        super().setUp()
        self.run_lua(SPOTS)

    def rogue(self, level, skill, zone, town=None):
        town = f", town = '{town}'" if town else ''
        self.plan(f"""T.who('A', {{class = 'ROGUE', level = {level}, skills = {{Lockpicking = {skill}}}}})
            T.s:set('where', 'A-R', {{zone = '{zone}'{town}}})""")

    def test_at_30_to_150_for_gnomeregan_at_the_spot_on_his_continent(self):
        self.rogue(30, 120, 'Wetlands')
        r = "T.remindOf('lockpicking')"
        self.assertEqual(self.ev(r + '.text'), 'Lockpicking to 150 at Durnholde Keep, Hillsbrad Foothills')
        self.assertEqual(self.ev(r + '.place.map'), 1424)
        why = self.ev(r + '.why')
        self.assertIn("For Gnomeregan's Back Workshop Door: Lockpicking 120 of 150.", why)
        self.assertIn('Next: 175 at level 35 for Steel Lockboxes', why)

    def test_lake_everstill_first_up_to_110(self):
        # SKILL-11b (11-18, asked: "Yes, Lake Everstill first"; 11-20: "the earlier i can get OUT of here the better")
        self.rogue(30, 100, 'Wetlands')
        r = "T.remindOf('lockpicking')"
        self.assertEqual(self.ev(r + '.text'), 'Lockpicking to 150: Lake Everstill, Redridge Mountains up to 110')
        self.assertAlmostEqual(self.ev(r + '.place.x'), 0.407)
        self.assertIn("Up to 110 at Lake Everstill: where Durnholde Keep's boxes (110) open", self.ev(r + '.why'))

    def test_on_kalimdor_zoram_strand(self):
        self.rogue(30, 120, 'Darkshore')
        self.assertEqual(self.ev("T.remindOf('lockpicking').text"), 'Lockpicking to 150 at Zoram Strand, Ashenvale')

    def test_at_35_to_175_at_angor_fortress(self):
        self.rogue(35, 150, 'Wetlands')
        self.assertEqual(self.ev("T.remindOf('lockpicking').text"), 'Lockpicking to 175 at Angor Fortress, Badlands')

    def test_under_the_zones_levels_it_says_when_and_points_nowhere(self):
        self.run_lua("T.s.refs['guide.nodes'].data.zones['Badlands'] = {38, 45, 'EK'}")
        self.rogue(35, 150, 'Wetlands')
        r = "T.remindOf('lockpicking')"
        self.assertEqual(self.ev(r + '.text'), 'Lockpicking to 175: Angor Fortress from level 38')
        self.assertIsNone(self.ev(r + '.place'))

    def test_the_practice_boxes_to_70_for_iron_lockboxes(self):
        self.rogue(18, 20, 'Wetlands')
        r = "T.remindOf('lockpicking')"
        self.assertEqual(self.ev(r + '.text'), "Lockpicking to 70 at Alther's Mill, Redridge Mountains")
        self.assertIn("Alther's Mill, Redridge Mountains (47, 45), from level 16", self.ev(r + '.why'))

    def test_at_a_spot_with_nothing_due_it_says_to_stop(self):
        # 11-20, Bumblewit at 26 with 130 in Lake Everstill: "you CANNOT go past 5X your level"
        self.rogue(26, 130, 'Redridge Mountains', 'Lakeshire')
        r = "T.remindOf('lockpicking')"
        self.assertEqual(self.ev(r + '.text'), 'Lockpicking done for now: next 150 at level 30')
        self.assertIn('It cannot go past 5 x your level: 130 at level 26.', self.ev(r + '.why'))
        self.rogue(26, 130, 'Wetlands')                                       # away from every spot: nothing
        self.assertIsNone(self.ev("T.remindOf('lockpicking')"))

    def test_in_a_town_only_at_a_spot(self):
        self.rogue(30, 115, 'Redridge Mountains', 'Lakeshire')
        self.assertEqual(self.ev("T.remindOf('lockpicking').text"), 'Lockpicking to 150 at Durnholde Keep, Hillsbrad Foothills')
        self.rogue(30, 115, 'Stormwind City', 'Stormwind City')
        self.assertIsNone(self.ev("T.remindOf('lockpicking')"))


# 1970-01-04 was a Sunday: the tournament 14:00-16:00 that day is at 309600.
TOURNEY = r"""
T.item('6532', {name = 'Bright Baubles', quality = 1, class = 0, stack = 20, sell = 25})
T.s:set('vendor', 2626, {name = 'Old Man Heming', place = {zone = 'Stranglethorn Vale'}, items = {['6532'] = {price = 100, lot = 1}}})
T.s:set('sells', '6532', {2626})
"""


class TournamentTests(SkillCase):
    def setUp(self):
        super().setUp()
        self.run_lua(TOURNEY)

    def fisher(self, now, rank=100, fisher='A-R'):
        self.plan(f"""
            T.now = {now}
            T.who('A', {{level = 30, skills = {{Fishing = {rank}}}, max = {{Fishing = 225}}}})
            T.s:set('settings', 'account', {{fisherman = '{fisher}'}})
        """)

    def test_three_days_before_the_prep_rows(self):
        self.fisher(144000)          # Friday 16:00, two days before
        self.assertEqual(self.ev("T.remindOf('tourney-prep').text"), 'Fishing tournament in 2 days')
        self.assertIn('Booty Bay', self.ev("T.remindOf('tourney-prep').why"))
        self.assertEqual(self.ev("T.remindOf('tourney-skill').text"), 'Fishing to 150 for the tournament')
        self.assertEqual(self.ev("T.desc('SKILL-08', '6533')"), 'acquire 0/12: vendor 12')
        self.assertIsNone(self.ev("T.remindOf('tourney-coast')"))

    def test_with_the_skill_no_skill_row(self):
        self.fisher(144000, rank=160)
        self.assertIsNone(self.ev("T.remindOf('tourney-skill')"))

    def test_within_six_hours_be_on_the_coast(self):
        self.fisher(309600 - 3600)
        r = "T.remindOf('tourney-coast')"
        self.assertEqual(self.ev(r + '.text'), 'Be on the Stranglethorn coast')
        self.assertEqual(self.ev(r + '.place.name'), 'Booty Bay')
        self.assertEqual(self.ev(r + '.where'), 'field')
        self.assertIn('in 1 h', self.ev(r + '.why'))

    def test_during_it_the_goal(self):
        self.fisher(309600 + 600)
        r = "T.remindOf('tourney')"
        self.assertEqual(self.ev(r + '.text'), 'Fishing tournament: 0 of 40 Tastyfish')    # SKILL-08b
        self.assertIn('40 Speckled Tastyfish', self.ev(r + '.why'))

    def test_more_than_three_days_off_nothing(self):
        self.fisher(1000)
        self.assertEqual(self.ev("#T.p.reminders"), 0)

    def test_only_the_fisherman(self):
        self.fisher(144000, fisher='B-R')
        self.assertIsNone(self.ev("T.remindOf('tourney-prep')"))

    def test_ten_draughts_of_water_walking_from_the_prep_rows_on(self):
        # SKILL-08c (11-22: "please add draught of waterwalking to the fishing competition list ... need 10 total topped off")
        self.fisher(144000)                                                  # two days before
        self.assertTrue(self.ev("T.desc('SKILL-08', '8827')").startswith('missing 0/10')
                        or self.ev("T.desc('SKILL-08', '8827')").startswith('short 0/10'), self.ev("T.desc('SKILL-08', '8827')"))
        self.fisher(309600 + 600)                                            # during it: still topped off
        self.assertIn('/10', self.ev("T.desc('SKILL-08', '8827')"))

    def test_between_tournaments_the_draughts_are_kept_not_sold(self):
        self.run_lua("""T.item('8827', {name = 'Draught of Water Walking', quality = 1, class = 0, sub = 2, stack = 20, sell = 125})
            NS.Rules.add{id = 'T-SELL', title = 'the house would buy it', fate = function(ctx, st) ctx:offer{fate = 'sell', value = 1000000} end}""")
        self.plan("""
            T.now = 1000
            T.who('A', {level = 30, skills = {Fishing = 100}, max = {Fishing = 225}})
            T.s:set('bank', 'A-R', T.container({{'8827', 6}}))
            T.s:set('settings', 'account', {fisherman = 'A-R'})
        """)
        self.assertEqual(self.ev("T.p.stacks['A-R|bank|0|1'].parts[1].fate"), 'keep')

    def test_two_pm_is_the_realms_clock(self):
        # SKILL-08a (11-22: "the fishing tournament is 2PM server time"): a realm 7 hours behind the server's clock
        self.fisher(309600 + 600)
        self.assertEqual(self.ev("T.remindOf('tourney').text"), 'Fishing tournament: 0 of 40 Tastyfish')
        self.run_lua("T.s:set('calendar', 'account', {offset = -7 * 3600, events = {}})")
        self.fisher(309600 + 600)
        self.assertIsNone(self.ev("T.remindOf('tourney')"))
        self.assertIn('in 7 h', self.ev("T.remindOf('tourney-prep').text"))

    def test_the_calendars_own_time_wins(self):
        self.run_lua("T.s:set('calendar', 'account', {offset = 0, events = {{title = 'Stranglethorn Fishing Extravaganza', start = 150000, finish = 157200}}})")
        self.fisher(144000)
        self.assertEqual(self.ev("T.remindOf('tourney-coast').text"), 'Be on the Stranglethorn coast')


class LevelsTests(SkillCase):
    def test_every_levelled_skill_against_its_line_the_furthest_behind_first(self):
        self.run_lua("""
            T.who('A', {class = 'ROGUE', level = 30, skills = {Poisons = 100, Lockpicking = 150, Mining = 100, ['First Aid'] = 150},
                max = {Poisons = 150, Lockpicking = 150, Mining = 150, ['First Aid'] = 225}, settings = {firstAid = true}})
            T.s:set('settings', 'account', {levelers = {Mining = 'A-R'}})
            T.levels = NS.Skill.levels(T.ctx('A-R'))
            T.line = {}
            for _, l in ipairs(T.levels) do T.line[#T.line + 1] = l.skill .. ' ' .. l.rank .. '/' .. l.target end
            T.line = table.concat(T.line, ', ')
        """)
        self.assertEqual(self.ev('T.line'), 'Mining 100/169, Poisons 100/140, First Aid 150/169, Lockpicking 150/150')


# Green armor of item level 18 (the armor:20 row), and the materials at the house.
DE = r"""
T.item('7000', {name = 'Embossed Leather Gloves', quality = 2, class = 4, sub = 2, ilvl = 18, sell = 90, stack = 1, req = 15, equip = 'INVTYPE_HAND'})
T.item('7001', {name = 'Rough Bronze Boots', quality = 2, class = 4, sub = 4, ilvl = 18, sell = 90, stack = 1, req = 15, equip = 'INVTYPE_FEET', bind = 1})
T.item('7002', {name = 'Gnarled Short Staff', quality = 2, class = 2, sub = 10, ilvl = 25, sell = 300, stack = 1, req = 20, equip = 'INVTYPE_2HWEAPON'})
T.s:addRef('prices', {['10940'] = {low7 = 100, v = 2400}, ['10939'] = {low7 = 300, v = 2400}, ['10978'] = {low7 = 400, v = 2400}})
"""


class DisenchantTests(SkillCase):
    def setUp(self):
        super().setUp()
        self.run_lua(DE)

    def test_the_enchanter_disenchants_a_piece_nothing_keeps(self):
        self.plan("T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 disenchant')
        self.assertIn('Strange Dust', self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"))

    def test_the_vendor_wins_when_the_materials_are_worth_less(self):
        self.plan("""T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}})
            T.item('7000', {name = 'Embossed Leather Gloves', quality = 2, class = 4, sub = 2, ilvl = 18, sell = 300, stack = 1})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')

    def test_a_likely_house_sale_beats_the_materials(self):
        self.plan("""T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}})
            T.s:addRef('prices', {['7000'] = {low7 = 2000, v = 100}, ['10940'] = {low7 = 100, v = 2400},
                ['10939'] = {low7 = 300, v = 2400}, ['10978'] = {low7 = 400, v = 2400}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 bank')

    def test_materials_the_enchanters_leveling_needs_count_at_their_buying_price(self):
        self.run_lua("""
            T.item('7000', {name = 'Embossed Leather Gloves', quality = 2, class = 4, sub = 2, ilvl = 18, sell = 270, stack = 1})
            T.book = {Enchanting = {[7418] = {name = 'Enchant Bracer - Minor Health', item = '0', learned = true, diff = 'orange',
                reagents = {{item = '10940', count = 1}}}}}
        """)
        self.plan("T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}, recipes = T.book})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')          # not switched on: sale prices
        self.plan("""T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}, recipes = T.book})
            T.s:set('settings', 'account', {levelers = {Enchanting = 'A-R'}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 disenchant')

    def test_another_characters_piece_goes_to_the_enchanter_stamp_paid(self):
        self.plan("""T.who('A', {bags = {{'7000', 1}}}); T.who('E', {skills = {Enchanting = 50}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 mail E-R')
        self.assertIn('E disenchants it', self.ev("NS.Why.stack(T.p, 'A-R|bags|0|1')"))

    def test_bound_gear_on_another_character_gets_no_verdict(self):
        self.plan("""T.who('A', {bags = {{'7000', 1, true}, {'7001', 1}}}); T.who('E', {skills = {Enchanting = 50}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|2')"), '1 vendor')                # bind on pickup

    def test_a_resting_enchanter_is_sent_nothing(self):
        self.plan("""T.who('A', {bags = {{'7000', 1}}}); T.who('E', {skills = {Enchanting = 50}, settings = {resting = true}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 vendor')

    def test_a_piece_the_game_will_not_disenchant_never_is(self):
        # PROF-47a (11-16: "there are some things that cannot be disenchanted")
        self.plan("T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}}); NS.NoDisenchant = {[7000] = true}")
        self.assertNotIn('disenchant', self.ev("T.parts('A-R|bags|0|1')"))           # the item data's list
        self.plan("""NS.NoDisenchant = {}
            T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1}}}); T.s:set('item', '7000', {noDisenchant = true})""")
        self.assertNotIn('disenchant', self.ev("T.parts('A-R|bags|0|1')"))           # the game's own refusal

    def test_the_enchanters_own_bound_piece_is_disenchanted(self):
        self.plan("T.who('A', {skills = {Enchanting = 50}, bags = {{'7000', 1, true}}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 disenchant')

    def test_a_green_weapon_of_item_level_25_gives_greater_magic_essence_on_forever(self):
        self.run_lua("T.who('A', {skills = {Enchanting = 50}})")
        mats = "NS.Disenchant.mats(T.ctx('A-R'), T.view:get('iteminfo', '7002'))"
        self.assertEqual(self.ev(mats + '[1].item'), '10939')
        self.assertEqual(self.ev("NS.Disenchant.key(T.view:get('iteminfo', '7002'))"), 'weapon:25')

    def test_twenty_disenchants_of_a_row_replace_the_table(self):
        self.run_lua("""
            T.who('A', {skills = {Enchanting = 50}})
            T.s:set('deSeen', 'armor:20', {n = 19, mats = {['10940'] = 57}})
        """)
        mats = "NS.Disenchant.mats(T.ctx('A-R'), T.view:get('iteminfo', '7000'))"
        self.assertEqual(self.ev(f'#{mats}'), 3)                                    # 19 seen: the table
        self.run_lua("NS.Disenchant.record(T.s, T.s:get('iteminfo', '7000'), {[10940] = 3})")
        self.assertEqual(self.ev("T.s:get('deSeen', 'armor:20').n"), 20)
        self.assertEqual(self.ev(f'#{mats}'), 1)
        self.assertEqual(self.ev(f'{mats}[1].yield'), 3)
        self.assertEqual(self.ev(f'{mats}[1].learned'), 20)


if __name__ == '__main__':
    unittest.main()
