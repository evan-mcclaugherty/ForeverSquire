"""The 150 push (RULES.md MONEY-02b..02f, PROF-70, PROF-71; 11-21: "once a player turns 25 we need all resources to get
that person primary professions to skill 150 ... above everything, everything goes on hold to accomplish this"):
who it is, the gold it takes up front, the others' crafting waiting and their gold held and sent, fight buys never held,
the savings for later levels waiting, and the farm asks past the gold."""
import unittest

from base import CoreCase, ADDON

FILES = ['Rules/Prof.lua', 'Rules/Recipes.lua', 'Rules/House.lua', 'Rules/Mail.lua', 'Rules/Push.lua']
LOAD = '\n'.join(f'assert(loadfile("{(ADDON / f).as_posix()}"))("ArthasForever2", NS)' for f in FILES)

HELP = r"""
T.item = function(id, t) T.s:set('iteminfo', id, t) end
T.who = function(name, o)
    o = o or {}
    local key = name .. '-R'
    T.s:set('identity', key, {name = name, class = o.class or 'MAGE', level = o.level or 20, money = o.money or 0,
        faction = 'Alliance', market = 'M'})
    local items = {}
    for i, it in ipairs(o.bags or {}) do items[i] = {item = it[1], count = it[2] or 1} end
    T.s:set('bags', key, {[0] = {size = 40, family = 0, items = items}})
    if o.skills then T.s:set('skills', key, o.skills) end
    if o.recipes then T.s:set('recipes', key, o.recipes) end
    T.s:set('settings', key, o.settings or {})
    T.s:set('where', key, {zone = 'Stormwind City', town = 'Stormwind City', capital = true})
    return key
end
T.book = function(skill, max, list)
    local b = {_at = 1, _skill = skill, _max = max}
    for spell, r in pairs(list) do
        local e = {}
        for k, v in pairs(r) do e[k] = v end
        if e.learned == nil then e.learned = true end
        local g = {}
        for i, x in ipairs(e.reagents or {}) do g[i] = {item = x[1], count = x[2]} end
        e.reagents, e.qty = g, e.qty or 1
        b[spell] = e
    end
    return b
end
T.item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 13})
T.item('2320', {name = 'Coarse Thread', quality = 1, class = 7, sub = 0, stack = 20, sell = 2})
T.item('7026', {name = 'Linen Belt', quality = 1, class = 4, sub = 1, stack = 1, sell = 20, equip = 'INVTYPE_WAIST'})
T.item('4343', {name = 'Brown Linen Pants', quality = 1, class = 4, sub = 1, stack = 1, sell = 30, equip = 'INVTYPE_LEGS'})
T.item('9001', {name = 'Healing Potion', quality = 1, class = 0, sub = 1, stack = 5, sell = 10})
T.item('9002', {name = 'Fine Cloak', quality = 2, class = 4, sub = 1, stack = 1, sell = 10})
T.s:set('place', 'house', {{wx = 60, wy = 0, map = 1453}})
T.s:set('place', 'mailbox', {{wx = 20, wy = 0, map = 1453}})
T.s:addRef('prices', {['2589'] = {low7 = 100, v = 1000}})
T.s:set('vendor', 67, {name = 'Corina', place = {wx = 30, wy = 0, map = 1453, zone = 'Stormwind City'},
    items = {['2320'] = {price = 10}}})
T.s:set('sells', '2320', {67})
NS.RecipeData = {rows = {
    'Tailoring|i|7026|Linen Belt|90|110|125|140|a||2589:6,2320:1',
    'Tailoring|i|4343|Brown Linen Pants|95|105|120|135|a||2589:4,2320:2',
}}
NS.Routes.reset(); NS.Routes.forget()
-- B: a tailor at 100 of 150; A: 20, with gold
T.tailor = function(level, money)
    T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R'}})
    T.who('B', {level = level, money = money or 0, skills = {Tailoring = {rank = 100, max = 150}},
        recipes = {Tailoring = T.book(100, 150, {
            [3001] = {name = 'Linen Belt', item = '7026', diff = 'orange', reagents = {{'2589', 6}, {'2320', 1}}},
            [3002] = {name = 'Brown Linen Pants', item = '4343', diff = 'yellow', reagents = {{'2589', 4}, {'2320', 2}}},
        })}})
end
T.rc = function(char) return NS.Rules.context(T.s:view(), char or 'A-R', 'A-R', {id = 'T'}, {holdingsOf = function(c)
    return NS.Planner.holdings(T.s:view(), c) end}) end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, ' | ')
end
T.src = function(item)
    for _, w in ipairs(T.p.wants) do
        if w.items[1] == item then local s = w.sources and w.sources[#w.sources]; return s end
    end
end
"""


CRAFT_MODE = """
-- JOURNEY-06: Crafting Mode on for a character (the account's settings)
T.craftMode = function(c)
    local a = NS.U.copy(T.s:get('settings', 'account') or {})
    a.craftMode = c and {char = c} or nil
    T.s:set('settings', 'account', a)
end
"""


class PushCase(CoreCase):
    # JOURNEY-06 (11-27): the push is Crafting Mode, which he starts; these tests start it for the character it suggests
    craftMode = True

    def setUp(self):
        super().setUp()
        self.run_lua(LOAD + HELP + CRAFT_MODE)

    def plan(self, setup, current='A-R'):
        self.run_lua(setup)
        if self.craftMode:
            self.run_lua("if not NS.Push.crafter(T.s:view()) then local c = NS.Push.candidate(T.rc()); "
                         "if c then T.craftMode(c.char) end end")
        self.run_lua(f"T.plan('{current}')")
        self.assertEqual(self.ev('T.errs()'), '')


class WhoTests(PushCase):
    def test_the_push_character_is_one_at_25_with_a_craft_under_150(self):
        self.run_lua("T.tailor(26); T.who('A', {money = 10000})")
        self.assertEqual(self.ev("NS.Push.candidate(T.rc()).char"), 'B-R')
        self.assertGreater(self.ev("NS.Push.candidate(T.rc()).cost"), 0)              # PROF-70: linen to buy
        self.assertIsNone(self.ev("NS.Push.target(T.rc())"))                         # JOURNEY-06: until he starts it
        self.run_lua("T.craftMode('B-R')")
        self.assertEqual(self.ev("NS.Push.target(T.rc()).char"), 'B-R')
        self.run_lua("T.fresh(); " + LOAD + HELP + CRAFT_MODE + "T.tailor(24); T.who('A', {money = 10000})")
        self.assertIsNone(self.ev("NS.Push.candidate(T.rc())"))                      # under 25: no push

    def test_in_slices_as_the_game_plans_the_cost_is_never_lost(self):
        # PROF-70a (11-21: in the game a route paused under a guard, its cost came back 0 and the push named the wrong one)
        self.run_lua("""T.tailor(26); T.who('A', {money = 10000}); T.craftMode('B-R')
            NS.Planner.SLICE = 1
            local co = coroutine.create(function() return NS.Planner.build(T.s:view(), 'A-R') end)
            local ok, res
            repeat ok, res = coroutine.resume(co) until coroutine.status(co) == 'dead'
            T.ok, T.p = ok, res""")
        self.assertTrue(self.ev('T.ok'))
        self.assertEqual(self.ev('T.errs()'), '')
        self.assertEqual(self.ev('T.p.push.char'), 'B-R')
        self.assertGreater(self.ev('T.p.push.cost'), 0)

    def test_in_slices_a_recipes_source_is_never_lost(self):
        # 11-21 (Ashgrove's stutter report): Rules/Routes.lua asked each recipe's source under a pcall; the source pauses
        # inside (Recipes.lua RC.items), each pause failed there, the source came back nothing and the frame ran on
        self.run_lua("""T.tailor(26); T.who('A', {money = 10000}); T.craftMode('B-R')
            NS.RecipeData.rows[#NS.RecipeData.rows + 1] = 'Tailoring|i|9002|Fine Cloak|100|115|130|145|t||2589:3'
            NS.Routes.reset(); NS.Routes.forget()
            local real = NS.Recipes.source
            T.calls, T.done = 0, 0
            NS.Recipes.source = function(...)
                T.calls = T.calls + 1
                for i = 1, 300 do NS.Planner.deepTick() end
                T.done = T.done + 1
                return real(...)
            end
            NS.Planner.SLICE = 1
            local co = coroutine.create(function() return NS.Planner.build(T.s:view(), 'A-R') end)
            local ok, res
            repeat ok, res = coroutine.resume(co) until coroutine.status(co) == 'dead'
            T.ok, T.p = ok, res
            NS.Recipes.source = real""")
        self.assertTrue(self.ev('T.ok'))
        self.assertEqual(self.ev('T.errs()'), '')
        self.assertGreater(self.ev('T.calls'), 0)
        self.assertEqual(self.ev('T.done'), self.ev('T.calls'))        # every source asked came back
        self.assertEqual(self.ev('T.p.push.char'), 'B-R')

    def test_held_materials_are_free_up_front(self):
        self.run_lua("T.tailor(26); T.who('A', {money = 10000})")
        bare = self.ev("NS.Push.candidate(T.rc()).cost")
        self.run_lua("T.fresh(); " + LOAD + HELP + CRAFT_MODE + "T.tailor(26); T.who('A', {money = 10000, bags = {{'2589', 200}}})")
        self.assertLess(self.ev("NS.Push.candidate(T.rc()).cost"), bare)

    def test_the_least_gold_that_must_be_spent_goes_first(self):
        # "4. cheapest ... whatever can be gathered the easiest should go first"
        self.run_lua("""T.tailor(26); T.who('A', {money = 10000})
            T.who('C', {level = 30}); T.s:set('settings', 'account', {levelers = {Tailoring = 'B-R', Alchemy = 'C-R'}})
            T.s:set('skills', 'C-R', {Alchemy = {rank = 60, max = 75}})
            NS.Push.cost = function(ctx, c)
                if c == 'B-R' then return 500, {{prof = 'Tailoring', skill = 100, cost = 500}}, 0 end
                return 900, {{prof = 'Alchemy', skill = 60, cost = 900}}, 600       -- 300 to spend, the rest gathered
            end""")
        self.assertEqual(self.ev("NS.Push.candidate(T.rc()).char"), 'C-R')


class HoldTests(PushCase):
    # A sells nothing to gear: a fight top-off and a gear buy of A's own, each 1s at a vendor
    RULES = """
        local function offer(ctx, w) ctx:offer{kind = 'vendor', item = w.items[1], count = w.unmet, cost = 100, npc = 67} end
        NS.Rules.add{id = 'FIGHT-99', wants = function(ctx)
            if ctx.char == 'A-R' then ctx:want{item = '9001', count = 1, where = 'bags', tier = 'ahead', why = 'a potion top-off'} end
        end, source = function(ctx, w) if w.rule == 'FIGHT-99' then offer(ctx, w) end end}
        NS.Rules.add{id = 'GEAR-99', wants = function(ctx)
            if ctx.char == 'A-R' then ctx:want{item = '9002', count = 1, where = 'bags', tier = 'gear', why = 'a cloak'} end
        end, source = function(ctx, w) if w.rule == 'GEAR-99' then offer(ctx, w) end end}
    """

    def test_the_others_spare_gold_is_held_and_the_one_played_sends_it(self):
        # MONEY-02d: A's spare (1g less its 4s floor) is held for the push and mailed at once (one stamp)
        self.plan("T.tailor(26); T.who('A', {money = 10000})")
        self.assertIsNotNone(self.ev("T.p.push"))
        gold = self.ev("(function() for _, g in ipairs(T.p.gold) do if g.from == 'A-R' then return g.to .. ' ' .. g.amount end end end)()")
        self.assertIsNotNone(gold)
        self.assertTrue(gold.startswith('B-R '))
        self.assertIn('150 push', self.ev("T.p.gold[1].why"))

    def test_below_the_push_a_buy_waits_on_hold_but_a_fight_buy_never(self):
        self.plan(self.RULES + "T.tailor(26); T.who('A', {money = 10000})")
        self.assertEqual(self.ev("T.src('9002').waitText"), 'On hold for the 150 push')
        self.assertTrue(self.ev("T.src('9002').waiting"))
        self.assertIsNone(self.ev("T.src('9001').waiting"))                          # ready to fight: bought

    def test_without_a_push_nothing_is_held(self):
        self.plan(self.RULES + "T.tailor(24); T.who('A', {money = 10000})")
        self.assertIsNone(self.ev("T.p.push"))
        self.assertIsNone(self.ev("T.src('9002').waiting"))

    def test_savings_for_later_levels_wait_for_the_push(self):
        # MONEY-02c: "get the training done first if there is": training due now holds, the savings after it wait
        self.plan("""
            NS.Rules.add{id = 'MONEY-09', wants = function(ctx)
                if ctx.char == 'A-R' then
                    ctx:remind{id = 'save-class', kind = 'save', tier = 'training', cost = 5000, text = 'Save for your level 22 spells',
                        grey = 'Held for level 22'}
                    ctx:remind{id = 'train-class', kind = 'train', tier = 'training', cost = 2000, text = 'Train level 20 spells'}
                end
            end}
            T.tailor(26); T.who('A', {money = 10000})""")
        held = {}
        for r in self.lua.eval("T.p.reminders").values():
            held[r['id']] = (r['held'], r['grey'])
        self.assertEqual(held['save-class'], (None, 'Waits for the 150 push'))
        self.assertEqual(held['train-class'][0], 2000)


class PausedTests(PushCase):
    BANDAGES = """
        T.item('1251', {name = 'Linen Bandage', quality = 1, class = 0, sub = 7, stack = 20, sell = 10})
        T.s:set('settings', 'A-R', {firstAid = true})
        T.s:set('skills', 'A-R', {['First Aid'] = {rank = 1, max = 75}})
        T.s:set('recipes', 'A-R', {['First Aid'] = T.book(1, 75, {
            [3275] = {name = 'Linen Bandage', item = '1251', diff = 'orange', reagents = {{'2589', 1}}}})})
        T.s:set('bags', 'A-R', {[0] = {size = 40, family = 0, items = {{item = '2589', count = 40}}}})
    """
    CRAFTS = "(function() local n = 0; for _, c in ipairs(NS.Prof.plan(T.rc('A-R')).crafts) do if c.purpose == 'skill' then n = n + 1 end end; return n end)()"

    def test_the_others_crafting_waits_for_the_push(self):
        # MONEY-02c: "3. pause their crafting and send gold"
        self.plan("T.tailor(24); T.who('A', {money = 10000})" + self.BANDAGES)
        self.assertGreater(self.ev(self.CRAFTS), 0)
        self.run_lua("T.fresh(); " + LOAD + HELP)
        self.plan("T.tailor(26); T.who('A', {money = 10000})" + self.BANDAGES)
        self.assertEqual(self.ev(self.CRAFTS), 0)

    def test_the_push_character_plans_on_the_accounts_gold(self):
        # MONEY-02d: B has nothing; its path goes as far as A's gold reaches
        self.plan("T.tailor(26, 0); T.who('A', {money = 100000})", current='B-R')
        self.assertGreater(self.ev("(function() local n = 0; for _, c in ipairs(NS.Prof.plan(T.rc('B-R')).crafts) do "
                                   "if c.purpose == 'skill' and not c.noBuy then n = n + 1 end end; return n end)()"), 0)


class LevelingTests(PushCase):
    """PROF-72 (11-21: "get the shammy, druid, and mage to 25 first and not spend time crafting, but not lose the
    gathering, buying, and saving for crafting")."""
    LEVELING = "local a = T.s:get('settings', 'account') or {}; a.leveling = true; T.s:set('settings', 'account', a)"

    def test_nothing_is_crafted_to_level_a_profession(self):
        self.plan("T.tailor(24, 100000); T.who('A', {money = 10000})", current='B-R')
        crafts = "(function() local n = 0; for _, c in ipairs(NS.Prof.plan(T.rc('B-R')).crafts) do if c.purpose == 'skill' then n = n + 1 end end; return n end)()"
        self.assertGreater(self.ev(crafts), 0)
        self.run_lua(self.LEVELING)
        self.plan('', current='B-R')
        self.assertEqual(self.ev(crafts), 0)
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.p.reminders) do if r.id == 'leveling' then return r.text end end end)()"),
                         'Leveling mode: crafting waits')

    def test_in_crafting_mode_every_characters_gold_serves_it(self):
        # JOURNEY-06 (11-27: "the entire resources of my game from all aspects go to that one character in crafting
        # mode"; was PROF-72a's "a leveling character's gold stays its own"): a leveling character's spare gold too
        self.plan("T.tailor(26); T.who('A', {money = 10000})" + self.LEVELING)
        self.assertIsNotNone(self.ev("T.p.push"))
        self.assertEqual(self.ev("T.p.gold[1].from .. '>' .. T.p.gold[1].to"), 'A-R>B-R')

    def test_leveling_is_each_characters_own(self):
        # PROF-72a (11-23: "i didn't know it was just an account wide button, not for each character"; "1. yes 2. yes")
        crafts = ("(function() local n = 0; for _, c in ipairs(NS.Prof.plan(T.rc('B-R')).crafts) do "
                  "if c.purpose == 'skill' then n = n + 1 end end; return n end)()")
        # an account that never used the switch: nobody levels, B at 24 crafts
        self.plan("T.tailor(24, 100000); T.who('A', {money = 10000})", current='B-R')
        self.assertGreater(self.ev(crafts), 0)
        # once used: a character never set levels below 25 ...
        self.plan("T.tailor(24, 100000); T.who('A', {money = 10000}); T.s:set('settings', 'account', "
                  "{levelers = {Tailoring = 'B-R'}, levelingByLevel = true})", current='B-R')
        self.assertEqual(self.ev(crafts), 0)
        self.assertTrue(self.ev("NS.Push.levelingOf(T.s:view(), 'A-R')"))
        # ... unless set: B switched off crafts, A at 20 still levels
        self.run_lua("local s = T.s:get('settings', 'B-R') or {}; s.leveling = false; T.s:set('settings', 'B-R', s)")
        self.plan('', current='B-R')
        self.assertGreater(self.ev(crafts), 0)
        self.assertTrue(self.ev("NS.Push.levelingOf(T.s:view(), 'A-R')"))

    def test_crafting_mode_is_his_to_start_on_any_character(self):
        # JOURNEY-06 (11-27: "we can activate like \"Crafting Mode\" on the companion"): a character set to level holds it
        # when he starts it there, and leveling mode waits while it does
        self.craftMode = False
        self.run_lua("local s = T.s:get('settings', 'B-R') or {}; s.leveling = true; T.s:set('settings', 'B-R', s)")
        self.plan("T.tailor(26); T.who('A', {money = 10000})")
        self.assertIsNone(self.ev("T.p.push"))                                    # off until he starts it
        self.run_lua("T.craftMode('B-R')")
        self.plan('')
        self.assertEqual(self.ev("T.p.push and T.p.push.char"), 'B-R')
        self.assertFalse(self.ev("NS.Push.levelingOf(T.s:view(), 'B-R')"))


class FarmTests(PushCase):
    def test_past_the_gold_the_next_steps_are_farmed_never_bought(self):
        # PROF-71: "buy whatever we can first and tell me what to farm": the account has 1s; the push's later steps ask
        # their linen of farming (noBuy), at most Push.FARM_STEPS steps
        self.plan("T.tailor(26, 0); T.who('A', {money = 1000})", current='B-R')
        steps = self.lua.eval("(function() local o = {}; for _, c in ipairs(NS.Prof.plan(T.rc('B-R')).crafts) do "
                              "if c.purpose == 'skill' and not c.sub then o[#o + 1] = (c.noBuy and 'farm' or 'buy') end end; "
                              "return table.concat(o, ',') end)()")
        self.assertIn('farm', steps)
        self.assertLessEqual(steps.count('farm'), self.ev('NS.Push.FARM_STEPS') + 1)


class RouteTests(PushCase):
    def test_a_push_route_is_ranked_by_the_gold_up_front(self):
        # PROF-70: the belt sells back well (its net is the lowest) but takes 6 linen; the pants take 4: up front the
        # pants lead
        self.run_lua("""T.tailor(26)
            T.s:addRef('prices', {['2589'] = {low7 = 100, v = 1000}, ['7026'] = {low7 = 5000, v = 1000, sold7 = 70},
                ['4343'] = {low7 = 10, v = 1000}})
            T.ctxB = T.rc('B-R')
            T.net = NS.Routes.route(T.ctxB, 'Tailoring', 'B-R', 150)
            T.up = NS.Routes.route(T.ctxB, 'Tailoring', 'B-R', 150, {upfront = true})""")
        self.assertLessEqual(self.ev("T.up.pocketTo150"), self.ev("T.net.pocketTo150"))
        self.assertTrue(self.ev("T.up.upfront"))


if __name__ == '__main__':
    unittest.main()
