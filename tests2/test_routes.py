"""The route overhaul's ground (11-20: "do the professions need an overhaul?" yes; "this needs to be BULLET PROOF"):
PROF-60, Forever's own recipe data in the addon (never a guessed colour or learn skill), and PROF-61, the chance of a
point by Classic's rule, corrected by his own recorded crafts."""
import unittest

from base import CoreCase, ADDON, ROOT
from replay import toc_files

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()


class RouteDataTests(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(f'assert(loadfile("{(ADDON / "Data" / "Recipes.lua").as_posix()}"))("ArthasForever2", NS)')
        self.run_lua("NS.Routes.reset(); T.rbp = NS.Routes.data().byName['Engineering|rough blasting powder']")

    def test_forevers_own_numbers_are_in_the_addon(self):
        # PROF-60: Rough Blasting Powder: orange 1, yellow 20, green 30, grey 40, one Rough Stone
        self.assertEqual([self.ev(f'T.rbp.{k}') for k in ('orange', 'yellow', 'green', 'grey')], [1, 20, 30, 40])
        self.assertEqual(self.ev("T.rbp.parts[1].item"), '2835')
        self.assertEqual(self.ev("T.rbp.source"), 'auto')
        self.assertGreater(self.ev("#NS.Routes.recipes('Engineering')"), 200)
        self.assertGreater(self.ev("#NS.Routes.recipes('First Aid')"), 10)

    def test_the_colour_at_a_skill(self):
        self.assertEqual([self.ev(f'NS.Routes.colourAt(T.rbp, {s})') for s in (1, 19, 20, 29, 30, 39, 40)],
                         ['orange', 'orange', 'yellow', 'yellow', 'green', 'green', 'grey'])

    def test_classics_rule_for_the_chance_of_a_point(self):
        # PROF-61: (grey - skill) / (grey - yellow)
        self.assertEqual(self.ev('NS.Routes.ruleChance(T.rbp, 10)'), 1)
        self.assertEqual(self.ev('NS.Routes.ruleChance(T.rbp, 25)'), 0.75)
        self.assertEqual(self.ev('NS.Routes.ruleChance(T.rbp, 35)'), 0.25)
        self.assertEqual(self.ev('NS.Routes.ruleChance(T.rbp, 40)'), 0)

    def test_a_trainers_learn_skill_is_never_guessed(self):
        # PROF-60: Handful of Copper Bolts has no orange in Forever's list: the trainer's lesson says 30
        self.run_lua("T.bolts = NS.Routes.data().byName['Engineering|handful of copper bolts']")
        self.assertIsNone(self.ev("T.bolts.orange"))
        self.run_lua("NS.Recipes.lessonFor = function() return nil end")
        self.assertIsNone(self.ev("NS.Routes.learnAt({view = T.view}, T.bolts)"))                 # not known: left out
        self.run_lua("NS.Recipes.lessonFor = function() return {skill = 30} end")
        self.assertEqual(self.ev("NS.Routes.learnAt({view = T.view}, T.bolts)"), 30)

    def test_more_than_one_point_a_craft_once_his_crafts_show_it(self):
        # PROF-61a: orange crafts giving 1.5 points each (the legacy points): the route expects 1.5, never past 5
        self.run_lua("T.s:set('skillUps', 'account', {Engineering = {orange = {n = 20, ups = 30, expected = 20}}})")
        self.assertAlmostEqual(self.ev("NS.Routes.chance({view = T.s:view()}, T.rbp, 10)"), 1.5)
        self.run_lua("T.s:set('skillUps', 'account', {Engineering = {orange = {n = 20, ups = 400, expected = 20}}})")
        self.assertEqual(self.ev("NS.Routes.chance({view = T.s:view()}, T.rbp, 10)"), 5)

    def test_a_window_that_says_two_skill_ups_gives_two(self):
        # PROF-61a: the window's own skill-ups for a recipe
        self.assertEqual(self.ev("NS.Routes.chanceOf({view = T.s:view()}, {r = T.rbp, learn = 1, entry = {skillUps = 2}}, 10)"), 2)
        self.assertEqual(self.ev("NS.Routes.chanceOf({view = T.s:view()}, {r = T.rbp, learn = 1}, 10)"), 1)

    def test_his_own_crafts_correct_the_rule_once_enough_are_recorded(self):
        self.run_lua("T.s:set('skillUps', 'account', {Engineering = {yellow = {n = 19, ups = 10, expected = 15}}})")
        self.assertEqual(self.ev("(NS.Routes.correction({view = T.s:view()}, 'Engineering', 'yellow'))"), 1)       # 19: the rule
        self.run_lua("T.s:set('skillUps', 'account', {Engineering = {yellow = {n = 20, ups = 10, expected = 15}}})")
        self.assertAlmostEqual(self.ev("(NS.Routes.correction({view = T.s:view()}, 'Engineering', 'yellow'))"), 10 / 15)
        self.assertAlmostEqual(self.ev("NS.Routes.chance({view = T.s:view()}, T.rbp, 25)"), 0.75 * 10 / 15)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class CraftRecordTests(unittest.TestCase):
    """PROF-61: every craft is recorded in the game."""

    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.key = self.lua.eval('NS2.Game.charKey()')

    def test_a_yellow_craft_and_its_point(self):
        self.lua.execute(f"""
            NS2.store:set('recipes', '{self.key}', {{Engineering = {{[3918] = {{name = 'Rough Blasting Powder', item = '4357',
                diff = 'yellow', learned = true, reagents = {{{{item = '2835', count = 1}}}}}}}}}})
            NS2.store:set('skills', '{self.key}', {{Engineering = {{rank = 25, max = 75}}}})
            M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 3918)""")
        m = f"NS2.store:get('skillUps', 'account').Engineering.yellow"
        self.assertEqual(self.lua.eval(f'{m}.n'), 1)
        self.assertEqual(self.lua.eval(f'{m}.expected'), 0.75)                 # (40 - 25) / (40 - 20)
        self.assertEqual(self.lua.eval(f'{m}.ups'), 0)
        self.lua.execute("M.fire('CHAT_MSG_SKILL', 'Your skill in Engineering has increased to 26.')")
        self.assertEqual(self.lua.eval(f'{m}.ups'), 1)
        self.lua.execute("M.fire('CHAT_MSG_SKILL', 'Your skill in Engineering has increased to 27.')")
        self.assertEqual(self.lua.eval(f'{m}.ups'), 2)                          # PROF-61a: a legacy extra point counts

    def test_a_secret_skill_message_is_left_alone(self):
        # 11-22 (Idlewood: "attempt to index local 'text' (a secret string value, while execution tainted by ...)")
        self.lua.execute(f"""
            NS2.store:set('recipes', '{self.key}', {{Engineering = {{[3918] = {{name = 'Rough Blasting Powder', item = '4357',
                diff = 'yellow', learned = true, reagents = {{{{item = '2835', count = 1}}}}}}}}}})
            NS2.store:set('skills', '{self.key}', {{Engineering = {{rank = 25, max = 75}}}})
            M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 3918)
            T_secret = 'Your skill in Engineering has increased to 26.'
            issecretvalue = function(v) return v == T_secret end
            M.fire('CHAT_MSG_SKILL', T_secret)""")
        self.assertEqual(self.lua.eval("NS2.store:get('skillUps', 'account').Engineering.yellow.ups"), 0)   # never read

    def test_one_message_of_several_points_counts_them_all(self):
        # PROF-61a (11-21: "we'll be getting EXTRA skill ups"): 25 to 28 in one message: three points
        self.lua.execute(f"""
            NS2.store:set('recipes', '{self.key}', {{Engineering = {{[3918] = {{name = 'Rough Blasting Powder', item = '4357',
                diff = 'orange', learned = true, reagents = {{{{item = '2835', count = 1}}}}}}}}}})
            NS2.store:set('skills', '{self.key}', {{Engineering = {{rank = 25, max = 75}}}})
            M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 3918)
            M.fire('CHAT_MSG_SKILL', 'Your skill in Engineering has increased to 28.')""")
        m = f"NS2.store:get('skillUps', 'account').Engineering.orange"
        self.assertEqual(self.lua.eval(f'{m}.ups'), 3)
        self.assertEqual(self.lua.eval(f'{m}.expected'), 1)

    def test_the_newest_crafts_weigh_most(self):
        # PROF-61a: each record weighs the older ones down 2%
        self.lua.execute(f"""
            NS2.store:set('skillUps', 'account', {{Engineering = {{orange = {{n = 50, ups = 50, expected = 50}}}}}})
            NS2.store:set('recipes', '{self.key}', {{Engineering = {{[3918] = {{name = 'Rough Blasting Powder', item = '4357',
                diff = 'orange', learned = true, reagents = {{{{item = '2835', count = 1}}}}}}}}}})
            NS2.store:set('skills', '{self.key}', {{Engineering = {{rank = 25, max = 75}}}})
            M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 3918)""")
        self.assertAlmostEqual(self.lua.eval("NS2.store:get('skillUps', 'account').Engineering.orange.n"), 50 * 0.98 + 1)


if __name__ == '__main__':
    unittest.main()


class TrainerAccessTests(CoreCase):
    """PROF-60a: a specialization's trainer only for one who knows its spell; PROF-60b: a reputation's item only at it."""

    def setUp(self):
        super().setUp()
        self.run_lua("""
            T.s:set('identity', 'A-R', {name = 'A', level = 40, faction = 'Alliance'})
            T.s:addRef('guide.npcs', {[1] = {'Plain', 'A', 1, 1, 1}, [2] = {'Gnome', 'A', 1, 1, 1}})
            T.s:addRef('guide.trainers', {[1] = {'Engineering', 1}, [2] = {'Engineering', 2, 20219}})
            T.s:addRef('guide.lessons', {{{'Handful of Copper Bolts', 115, 30, 0, 4359}},
                {{'Gnomish Shrink Ray', 1500, 205, 0, 10716}}})
            function T.rc() return NS.Rules.context(T.s:view(), 'A-R', 'A-R', {id = 'T'}, {}) end
        """)

    def test_a_specialization_trainer_only_for_one_who_knows_its_spell(self):
        self.assertEqual(list(self.lua.eval("NS.Recipes.trainers(T.rc(), 'Engineering')").values()), [1])
        self.assertIsNone(self.ev("NS.Recipes.lessonFor(T.rc(), 'Engineering', {name = 'Gnomish Shrink Ray'})"))
        self.run_lua("T.s:set('spells', 'A-R', {known = {}, specs = {['20219'] = true}})")
        self.assertEqual(list(self.lua.eval("NS.Recipes.trainers(T.rc(), 'Engineering')").values()), [1, 2])
        self.assertEqual(self.ev("NS.Recipes.lessonFor(T.rc(), 'Engineering', {name = 'Gnomish Shrink Ray'}).skill"), 205)

    def test_a_reputation_item_only_at_that_standing(self):
        # Timbermaw (576) honored (rank 5): the game's standing 6 or more
        self.run_lua("""
            T.s:addRef('guide.prices', {[19202] = {22000, 1, 576, 5}, [2320] = {10, 1}})
            T.s:addRef('guide.sells', {[19202] = {{npc = 5, name = 'Meilosh'}}, [2320] = {{npc = 6, name = 'Tharynn'}}})
        """)
        self.assertEqual(self.ev("#T.rc():sellers('19202')"), 0)              # not read: not had
        self.assertEqual(self.ev("#T.rc():sellers('2320')"), 1)               # no reputation asked
        self.run_lua("T.s:set('reps', 'A-R', {['576'] = 5})")                  # friendly
        self.assertEqual(self.ev("#T.rc():sellers('19202')"), 0)
        self.run_lua("T.s:set('reps', 'A-R', {['576'] = 6})")                  # honored
        self.assertEqual(self.ev("#T.rc():sellers('19202')"), 1)


class RouteEngineTests(CoreCase):
    """PROF-62/63: a whole profession's route on a small made-up list."""

    def setUp(self):
        super().setUp()
        self.run_lua("""
            NS.RecipeData = {rows = {
                'Engineering|i|100|Widget|1|10|20|30|a||200:1',
                'Engineering|i|101|Gadget|10|25|35|45|b|300|100:2',
                'Engineering|i|102|Doohickey|10|25|35|45|b|301|200:3',
                'Mining|i|200|Iron Bit|1|25|48|70|a||210:1',
            }}
            NS.Routes.reset()
            T.s:set('identity', 'A-R', {name = 'A', level = 40, faction = 'Alliance'})
            T.s:set('skills', 'A-R', {Engineering = {rank = 1, max = 75}})
            T.s:set('recipes', 'A-R', {Engineering = {[1] = {name = 'Widget', item = '100', learned = true, qty = 1}}})
            T.s:addRef('guide.npcs', {[9] = {'Vendor', 'A', 1, 1, 1}})
            T.s:addRef('guide.sells', {[200] = {{npc = 9, name = 'Vendor'}}, [300] = {{npc = 9, name = 'Vendor'}}})
            T.s:addRef('guide.prices', {[200] = {10, 1}, [300] = {500, 1}})
            T.s:addRef('prices', {['301'] = {low7 = 40}})
            function T.rc() return NS.Rules.context(T.s:view(), 'A-R', 'A-R', {id = 'T'}, {holdingsOf = function() return {} end}) end
            function T.route(o) return NS.Routes.route(T.rc(), 'Engineering', 'A-R', 40, o) end
            function T.segs(r)
                local out = {}
                for _, s in ipairs(r.segments) do out[#out + 1] = s.from .. '-' .. s.to .. ' ' .. s.recipe end
                return table.concat(out, '; ')
            end
        """)

    def test_each_point_by_its_cheapest_recipe_and_the_parts_it_makes_on_the_way(self):
        self.run_lua('T.r = T.route()')
        # Widget (10c a craft) stays the cheapest point while it is orange or yellow; at 20 it turns green and the
        # vendor's Gadget pattern (orange from 10) takes over; a Gadget's two Widgets are made by the leveler and give
        # points too
        self.assertEqual(self.ev("T.segs(T.r)"), '1-20 Widget; 20-40 Gadget')
        self.assertEqual(self.ev("T.r.learns[1].name"), 'Gadget')
        self.assertEqual(self.ev("T.r.learns[1].how"), 'vendor')
        self.assertGreater(self.ev("(function() for _, s in ipairs(T.r.segments) do if s.recipe == 'Gadget' then return s.made.Widget or 0 end end return 0 end)()"), 0)
        self.assertEqual(self.ev("T.r.sources['200'].how"), 'vendor')

    def test_a_pattern_seen_only_on_its_usual_price_is_watched_not_planned(self):
        self.run_lua("T.r = T.route()")
        self.assertNotIn('Doohickey', self.ev("T.segs(T.r)"))
        self.run_lua("T.w = NS.Routes.watch(T.rc(), 'Engineering', 'A-R', 40, T.r)")
        self.assertEqual(self.ev("T.w.watch[1] and T.w.watch[1].name"), 'Doohickey')

    def test_a_book_names_its_spell_the_list_its_product(self):
        # "Smelt Iron" in the book is Forever's "Iron Bit": learned by its product, and made from ore
        self.run_lua("""
            T.s:set('recipes', 'A-R', {Engineering = {[1] = {name = 'Widget', item = '100', learned = true}},
                Mining = {[2] = {name = 'Smelt Iron', item = '200', learned = true}}})
            T.s:addRef('guide.sells', {[210] = {{npc = 9, name = 'Vendor'}}, [300] = {{npc = 9, name = 'Vendor'}}})
            T.s:addRef('guide.prices', {[210] = {3, 1}, [300] = {500, 1}})
            T.r = T.route()
        """)
        self.assertEqual(self.ev("T.r.sources['210'] and T.r.sources['210'].how"), 'vendor')
        self.assertIsNone(self.ev("T.r.sources['200']"))

    def test_a_gathering_profession_has_no_route(self):
        self.run_lua("T.r = NS.Routes.route(T.rc(), 'Mining', 'A-R', 40)")
        self.assertTrue(self.ev("T.r.gathering"))


class StockpileTests(CoreCase):
    """PROF-64 (the stockpile: the whole route kept, the stretches ahead on dips) and PROF-69 (patterns hunted)."""

    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua("""
            NS.RecipeData = {rows = {
                'Engineering|i|100|Widget|1|10|20|30|a||200:2',
                'Engineering|i|101|Gadget|10|25|35|45|a||200:3',
                'Engineering|i|102|Doohickey|10|25|35|45|b|301|200:1',
            }}
            NS.Routes.reset(); NS.Routes.forget()
            T.s:set('identity', 'A-R', {name = 'A', level = 40, faction = 'Alliance', market = 'M', money = 1000000})
            T.s:set('skills', 'A-R', {Engineering = {rank = 1, max = 75}})
            T.s:set('recipes', 'A-R', {Engineering = {_skill = 1,
                [1] = {name = 'Widget', item = '100', learned = true, qty = 1, reagents = {{item = '200', count = 2}}},
                [2] = {name = 'Gadget', item = '101', learned = true, qty = 1, reagents = {{item = '200', count = 3}}}}})
            T.s:set('settings', 'account', {levelers = {Engineering = 'A-R'}})
            T.s:set('settings', 'A-R', {})
            T.s:set('bags', 'A-R', T.container({{'200', 10}}))
            T.s:set('iteminfo', '200', {name = 'Iron Bit', quality = 1, class = 7, sub = 7, stack = 20, sell = 1})
            T.s:set('iteminfo', '301', {name = 'Schematic: Doohickey', quality = 1, class = 9, stack = 1, sell = 1})
            T.feed = {['200'] = {low7 = 100, normal = 100, v = 1000, last = 95, qty = 50, at = T.now}}
            T.s:addRef('prices', T.feed)
            function T.check(item, c) c.at = c.at or (T.now - 60); T.s:set('houseCheck', 'M|' .. item, c) end
            function T.want(rule, item)
                for _, w in ipairs(T.p.wants) do if w.rule == rule and w.items[1] == item then return w end end
            end
        """)

    def plan(self):
        self.run_lua("NS.Routes.forget(); T.plan('A-R')")

    def test_the_whole_route_is_kept(self):
        self.plan()
        # all 10 held are kept: the crafts that use them keep them (PROF-01, BANK-13); the stockpile keeps what they leave
        # (PROF-01g, 11-22), here nothing
        self.assertEqual(self.ev("T.want('PROF-01', '200').count"), 10)
        self.assertEqual(self.ev("T.want('PROF-01', '200').where"), 'any')
        self.assertIsNone(self.ev("T.want('PROF-01b', '200')"))
        need = self.ev("NS.Prof.holdNeeds(NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})).need['200']")
        self.assertGreater(need, 50)
        self.assertLess(need, 1e6)                                                   # a count, no longer "all of it"

    def test_a_part_the_house_lists_only_over_what_a_need_pays_is_not_counted_as_bought(self):
        # PROF-62c (11-22, his partner's Cooking held behind Blood Sausage: its Spider Ichor at 23c over the 20c a need pays,
        # AH-43, counted by the route at the usual 17c while the plan bought none): the route's house is the plan's offer
        self.run_lua("T.check('200', {levels = {{price = 200, qty = 500}}})")
        route = ("NS.Routes.forget(); T.r = NS.Routes.route(NS.Rules.context(T.s:view(), 'A-R', 'A-R', {id = 'T'}, "
                 "{holdingsOf = function() return {} end}), 'Engineering', 'A-R', 40)")
        self.run_lua(route)
        self.assertEqual(self.ev("T.r.sources['200'] and T.r.sources['200'].how or 'none'"), 'none')
        self.assertEqual(self.ev("#T.r.segments"), 0)                           # no step on a part nothing gets
        self.run_lua("T.check('200', {levels = {{price = 100, qty = 500}}}); " + route)
        self.assertEqual(self.ev("T.r.sources['200'].how"), 'house')            # at the price: the house again
        self.assertEqual(self.ev("T.r.sources['200'].short"), 0)

    def test_the_stretches_ahead_are_bought_only_on_a_dip(self):
        # 20s: the walk cannot buy its path (MONEY-24), so the stretches wait for a dip
        self.run_lua("local id = NS.U.copy(T.s:get('identity', 'A-R')); id.money = 2000; T.s:set('identity', 'A-R', id)")
        self.plan()
        self.assertIsNone(self.ev("T.want('PROF-64', '200')"))                      # 95 of 100: no dip
        self.run_lua("T.feed['200'].last = 80; T.s:addRef('prices', T.feed)")
        self.plan()
        self.assertIsNotNone(self.ev("T.want('PROF-64', '200')"))
        self.assertEqual(self.ev("#T.want('PROF-64', '200').sources"), 0)          # no buy without the house's own check
        self.run_lua("T.check('200', {levels = {{price = 80, qty = 500}}})")
        self.plan()
        self.assertEqual(self.ev("T.want('PROF-64', '200').sources[1].kind"), 'house')
        self.run_lua("T.check('200', {levels = {{price = 90, qty = 500}}})")
        self.plan()
        self.assertEqual(self.ev("#T.want('PROF-64', '200').sources"), 0)          # 90: over 85% of normal

    def test_a_pattern_the_house_has_within_its_worth_is_hunted(self):
        # Doohickey (one Iron Bit a point from 10) beats the Gadget (three) once its schematic is had: the house lists it
        self.run_lua("T.feed['301'] = {low7 = 40, normal = 40, last = 40, qty = 1, at = T.now}; T.s:addRef('prices', T.feed)")
        self.plan()
        w = "T.want('PROF-69', '301')"
        self.assertIsNotNone(self.ev(w))
        self.assertGreaterEqual(self.ev(w + '.patternLimit'), 40)
        self.assertEqual(self.ev('#' + w + '.sources'), 0)
        # listed now (the house's own check): the route plans it as a step, and the path's recipe buy takes it (AH-56),
        # never twice
        self.run_lua("T.check('301', {levels = {{price = 40, qty = 1}}})")
        self.plan()
        self.assertIsNone(self.ev(w))
        self.assertEqual(self.ev("T.want('AH-56', '301').sources[1].kind"), 'house')

    def test_a_recipe_the_house_only_usually_has_is_bought_from_its_vendor(self):
        # PROF-26b (11-28, Ashgrove's Alchemy at 75 in Crafting Mode, the route on Rage Potion: Recipe: Rage Potion's usual
        # price at the house kept its 1s vendors out, the house's own check none under 14s: "stuck doing nothing")
        self.run_lua("""
            T.feed['301'] = {low7 = 40, normal = 40, last = 40, qty = 1, at = T.now}; T.s:addRef('prices', T.feed)
            T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', map = 1453})
            T.s:set('vendor', 77, {name = 'Far Vendor', place = {map = 1436, zone = 'Westfall', x = 0.4, y = 0.6},
                items = {['301'] = {price = 30, limited = true}}})
            T.s:set('sells', '301', {77})
            T.check('301', {levels = {{price = 900, qty = 3}}})               -- listed, none at its price
        """)
        self.plan()
        src = "T.want('AH-56', '301').sources[1]"
        self.assertEqual(self.ev(src + '.kind'), 'vendor')
        self.assertEqual(self.ev(src + '.npc'), 77)
        self.assertIsNone(self.ev(src + '.anywhere'))                           # anyone's: the next city's
        self.run_lua("T.s:set('settings', 'account', {levelers = {Engineering = 'A-R'}, craftMode = {char = 'A-R', at = 1}})")
        self.plan()
        self.assertTrue(self.ev(src + '.anywhere'))                             # Crafting Mode's: a trip however far
        # the house's own check: the house, the far vendor left out (PROF-26)
        self.run_lua("T.check('301', {levels = {{price = 40, qty = 1}}})")
        self.plan()
        self.assertEqual(self.ev("T.want('AH-56', '301').sources[1].kind"), 'house')

    def test_a_pattern_for_a_later_stretch_listed_now_is_bought_by_the_hunt(self):
        # the Doohickey's stretch past the path's top: no path buy, so the hunt buys it on the house's own check
        self.run_lua("""
            NS.RecipeData.rows[3] = 'Engineering|i|102|Doohickey|40|50|60|70|b|301|200:1'
            NS.RecipeData.rows[4] = 'Engineering|i|103|Sprocket|30|50|60|70|a||200:4'
            NS.Routes.reset()
            T.feed['301'] = {low7 = 40, normal = 40, last = 40, qty = 1, at = T.now}; T.s:addRef('prices', T.feed)
            T.check('301', {levels = {{price = 40, qty = 1}}})
            NS.Prof.PATH_STEPS = 1
        """)
        self.plan()
        self.assertIsNone(self.ev("T.want('AH-56', '301')"))
        self.assertEqual(self.ev("T.want('PROF-69', '301').sources[1].kind"), 'house')
