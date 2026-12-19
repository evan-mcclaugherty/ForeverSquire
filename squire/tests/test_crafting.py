"""Crafting (squire/spec/crafting.md): the profession windows read into each character's book, a recipe made on his
press (the one executor), the routes at real costs, who levels what, the 150 push, Crafting Mode and the job board."""
import unittest

from harness import SquireCase, foundation_files

FILES = foundation_files() + ['Plugs/RecipeData.lua', 'Plugs/GuideData.lua', 'Plugs/PriceData.lua', 'Plugs/ItemList.lua']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
HELPER = 'Corwin Idlewood-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
# A small Forever recipe list: two recipes known from the start, one a trainer teaches at 55 that uses the first, one
# whose pattern is sold. s spell, i item, req/y/g/gr its colours (Recipe data's own fields).
RECIPES = """NS.RecipeData = {stamp = 'test', profs = {Alchemy = {
  {s = 2330, i = 118, n = 'Minor Healing Potion', req = 1, y = 55, g = 75, gr = 95, start = true,
   r = {{2447, 1, 'Peacebloom'}, {765, 1, 'Silverleaf'}, {3371, 1, 'Empty Vial'}}},
  {s = 7183, i = 5997, n = 'Elixir of Minor Defense', req = 1, y = 55, g = 75, gr = 95, start = true,
   r = {{765, 3, 'Silverleaf'}, {3371, 1, 'Empty Vial'}}},
  {s = 2337, i = 858, n = 'Lesser Healing Potion', req = 55, y = 85, g = 105, gr = 125,
   r = {{118, 1, 'Minor Healing Potion'}, {2450, 1, 'Briarthorn'}}},
  {s = 2335, i = 2459, n = 'Swiftness Potion', req = 60, y = 90, g = 110, gr = 130, ri = 2555,
   src = {v = {{1386, 'Rogvar', 'Stormwind City', 1453, 50, 50, fac = 'A'}}},
   r = {{2452, 1, 'Swiftthistle'}, {2450, 1, 'Briarthorn'}, {3371, 1, 'Empty Vial'}}}}}}
NS.GuideData = {zones = {{'Stormwind City', 1453}}, npcs = {[1386] = {'Rogvar', 'A', 1, 50, 50},
  [1387] = {'Vendy', 'A', 1, 52, 50}}, vendors = {[1387] = {3371, 2555}},
  prices = {[3371] = {20, 5}, [2555] = {300, 1}}, trainers = {[1386] = {'Alchemy', 13}},
  lessons = {[13] = {{'Lesser Healing Potion', 150, 55, 1, 858}, {'Journeyman Alchemist', 500, 50, 10, 0}}},
  places = {bank = {1388}, mailbox = {{1, 51, 51, 'A'}}}}
NS.GuideData.npcs[1388] = {'Banker', 'A', 1, 51, 50}
NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['""" + MARKET + """'] = {
  ['2447'] = {10, 10, 500}, ['765'] = {8, 8, 500}, ['2450'] = {30, 30, 500}, ['2452'] = {40, 40, 500},
  ['118'] = {5, 5, 100}}}}"""
ITEMS = ("fake.items[2447] = {'Peacebloom', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 2, 7, 9}; "
         "fake.items[765] = {'Silverleaf', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 2, 7, 9}; "
         "fake.items[2450] = {'Briarthorn', 'l', 1, 15, 0, 'Trade Goods', 'Herb', 20, '', 0, 5, 7, 9}; "
         "fake.items[2452] = {'Swiftthistle', 'l', 1, 15, 0, 'Trade Goods', 'Herb', 20, '', 0, 5, 7, 9}; "
         "fake.items[3371] = {'Empty Vial', 'l', 1, 1, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}; "
         "fake.items[118] = {'Minor Healing Potion', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, 5, 0, 1}")
WINDOW = ("fake.craft.prof = {name = 'Alchemy', id = 171, skill = 1, max = 75}; fake.craft.ids = {2330, 7183}; "
          "fake.craft.recipes = {[2330] = {name = 'Minor Healing Potion', item = 118, diff = 0, "
          "reagents = {{2447, 1}, {765, 1}, {3371, 1}}}, [7183] = {name = 'Elixir of Minor Defense', item = 5997, diff = 0, "
          "reagents = {{765, 3}, {3371, 1}}, learned = false}}")
SETUP = ("fake.me.level = 25; fake.me.class = {'Shaman', 'SHAMAN', 7}; fake.skillLines = {{'Alchemy', 1, 75}}; "
         "fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.resting = true; "
         "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2447, count = 20}, [2] = {id = 765, count = 20}, "
         "[3] = {id = 3371, count = 20}}}}")


class Base(SquireCase):
    saved = None
    extra = None
    start = 'No Mode'                   # MODE-01: None starts the character on the switch

    def setUp(self):
        self.s = self.make(files=list(FILES), saved=self.saved, start=self.start)
        self.s.run(RECIPES)
        self.s.run(ITEMS)
        self.s.run(SETUP)
        self.s.run(WINDOW)
        if self.extra:
            self.s.module(self.extra)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def open_window(self):
        self.s.run('fake.openCraft()')
        self.s.advance(1.6)
        self.s.frame(2)

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']
        return None

    def chat(self, text):
        return any(text in c for c in self.s.pyev('fake.chat') or [])

    def level(self, prof='Alchemy'):
        self.s.run(f"NS.setSetting('Craft routes', 'level{prof}', true)")
        self.s.advance(2)
        self.s.frame(3)


class WindowTests(Base):
    def test_an_unread_window_is_a_quick_open_row(self):
        n = self.need('Professions', 'open:Alchemy')                   # PROF-37
        self.assertEqual(n['words'], 'Open your Alchemy window')
        self.assertTrue(n['quick'])

    def test_the_window_is_read_into_the_book(self):
        self.assertIsNone(self.s.ev("NS.ask('Craft routes', 'knowsRecipeFor', 118)"))        # not read yet: nil
        self.open_window()
        book = self.s.pyev("NS.ask('Professions', 'book', 'Alchemy')")
        self.assertEqual(book[2330]['name'], 'Minor Healing Potion')
        self.assertEqual(book[2330]['diff'], 'orange')
        self.assertEqual(book[2330]['reagents'], [{'item': '2447', 'count': 1}, {'item': '765', 'count': 1},
                                                  {'item': '3371', 'count': 1}])
        self.assertFalse(book[7183]['learned'])
        self.assertEqual((book['_skill'], book['_max']), (1, 75))
        self.assertIn('Alchemy: 1 learned recipes read, skill 1/75.', self.s.pyev('fake.chat')[-1])   # PROF-39
        self.assertIsNone(self.need('Professions', 'open:Alchemy'))
        self.assertTrue(self.s.ev("NS.ask('Craft routes', 'knowsRecipeFor', 118)"))
        self.assertFalse(self.s.ev("NS.ask('Craft routes', 'knowsRecipeFor', 5997)"))

    def test_a_recipe_learned_away_from_the_window_is_marked(self):
        self.open_window()
        self.s.run('fake.closeCraft()')
        self.s.fire('NEW_RECIPE_LEARNED', 7183)                         # Q-EVT-08
        self.assertTrue(self.s.ev("NS.ask('Professions', 'book', 'Alchemy')[7183].learned"))

    def test_a_recipe_learned_is_known_at_once(self):                                 # OTHER-11y (12-03)
        # the learned recipes are an index a book now (Potions asked them 45 ms a time): made again when a book is written
        self.open_window()
        made = self.s.ev("NS.ask('Professions', 'book', 'Alchemy')[7183].item")
        self.assertFalse(self.s.ev("NS.ask('Craft routes', 'knowsRecipeFor', %s)" % made))     # the index made
        self.s.run('fake.closeCraft()')
        self.s.fire('NEW_RECIPE_LEARNED', 7183)
        self.assertTrue(self.s.ev("NS.ask('Craft routes', 'knowsRecipeFor', %s)" % made))

    def test_a_list_naming_the_last_profession_is_named_by_its_recipes(self):
        self.open_window()
        # Q-CRAFT-05: the client still names Enchanting while the list is Alchemy's
        self.s.run("fake.craft.prof = {name = 'Enchanting', id = 333, skill = 5, max = 75}; fake.craft.recipes[2330].diff = 1")
        self.s.run('fake.closeCraft(); fake.openCraft()')
        self.s.advance(1.6)
        books = self.s.pyev("NS.ask('Professions', 'books')")
        self.assertNotIn('Enchanting', books)
        self.assertEqual(books['Alchemy'][2330]['diff'], 'yellow')


    def test_one_known_product_never_renames_a_window(self):
        # 11-29: a smelting window (Forever's list carries no Mining) with one product Alchemy can also make (Gold Bar by
        # transmute) stayed "Mining", not "Alchemy"
        self.s.run("fake.items[3577] = {'Gold Bar', 'l', 2, 30, 0, 'Trade Goods', 'Metal', 20, '', 0, 600, 7, 7}; "
                   "fake.items[2840] = {'Copper Bar', 'l', 1, 10, 0, 'Trade Goods', 'Metal', 20, '', 0, 10, 7, 7}; "
                   "fake.items[3576] = {'Tin Bar', 'l', 1, 20, 0, 'Trade Goods', 'Metal', 20, '', 0, 25, 7, 7}")
        self.s.run("NS.RecipeData.profs.Alchemy[#NS.RecipeData.profs.Alchemy + 1] = {s = 11479, i = 3577, "
                   "n = 'Transmute: Iron to Gold', req = 225, y = 240, g = 260, gr = 280, r = {{3575, 1, 'Iron Bar'}}}")
        self.s.run("fake.skillLines = {{'Alchemy', 1, 75}, {'Mining', 60, 75}}; "
                   "fake.craft.prof = {name = 'Mining', id = 186, skill = 60, max = 75}; fake.craft.ids = {2657, 3304, 3308}; "
                   "fake.craft.recipes = {[2657] = {name = 'Smelt Copper', item = 2840, diff = 1, reagents = {{2770, 1}}}, "
                   "[3304] = {name = 'Smelt Tin', item = 3576, diff = 1, reagents = {{2771, 1}}}, "
                   "[3308] = {name = 'Smelt Gold', item = 3577, diff = 1, reagents = {{2776, 1}}}}")
        self.open_window()
        books = self.s.pyev("NS.ask('Professions', 'books')")
        self.assertIn('Mining', books)
        self.assertNotIn(2657, books.get('Alchemy') or {})


class RepairTests(SquireCase):
    # Forever's Smelting window teaches Lodestone (a camp item) too
    SAVED = ('{modules = {Professions = {v = 1, account = {}, chars = {["' + ME + '"] = {books = {Alchemy = {'
             '_skill = 0, [2657] = {name = "Smelt Copper", item = "2840", learned = true}, '
             '[1230161] = {name = "Lodestone", item = "279960", learned = true}, '
             '[3304] = {name = "Smelt Tin", item = "3576", learned = true}}}}}}}}')

    def start(self):
        s = self.make(files=list(FILES), saved=self.SAVED)
        s.run(RECIPES)
        s.run(SETUP.replace("fake.skillLines = {{'Alchemy', 1, 75}}", "fake.skillLines = {{'Mining', 60, 75}}"))
        s.login()
        s.advance(1)
        return s

    def test_a_smelting_book_filed_as_alchemy_goes_back_to_mining(self):
        s = self.start()
        books = s.pyev("ForeverSquireDB.modules.Professions.chars['" + ME + "'].books")
        self.assertNotIn('Alchemy', books)
        self.assertTrue(books['Mining'][2657]['learned'])

    def test_the_smelting_window_read_is_mining(self):
        # 11-29 (Idlewood: "stuck on reading mining ... i opened it but it keeps asking me to read it")
        s = self.start()
        s.run("fake.craft.prof = {name = 'Mining', id = 186, skill = 60, max = 75}; fake.craft.ids = {2657, 3304, 1230161}; "
              "fake.craft.recipes = {[2657] = {name = 'Smelt Copper', item = 2840, diff = 1, reagents = {{2770, 1}}}, "
              "[3304] = {name = 'Smelt Tin', item = 3576, diff = 1, reagents = {{2771, 1}}}, "
              "[1230161] = {name = 'Lodestone', item = 279960, diff = 1, reagents = {{2770, 2}}}}")
        s.run('fake.openCraft()')
        s.advance(1.6)
        s.frame(2)
        self.assertEqual(s.ev("NS.ask('Professions', 'current')"), 'Mining')
        books = s.pyev("ForeverSquireDB.modules.Professions.chars['" + ME + "'].books")
        self.assertNotIn('Alchemy', books)
        self.assertEqual(books['Mining']['_skill'], 60)


WANTER = """local _, FS = ...
local m = FS.module('Wanter', {})
m:answer('crafts', function() return NS_TEST and NS_TEST.crafts or {} end)"""


class ExecutorTests(Base):
    extra = WANTER.replace('NS_TEST and NS_TEST.crafts', "{{key = 'mhp', spell = 2330, prof = 'Alchemy', count = 3, "
                           "why = 'for the test', anywhere = true, skillOnly = true, colour = 'orange'}}")

    def row(self):
        return self.need('Professions', 'craft:Wanter:mhp')

    def press(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Professions', 'craft:Wanter:mhp')")

    def test_a_shut_window_is_opened_by_its_spell(self):
        self.s.run('fake.openCraft(); fake.closeCraft()')            # read once, then shut
        self.open_window()
        self.s.run('fake.closeCraft()')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        r = self.row()
        self.assertEqual(r['words'], 'Open Alchemy: make Minor Healing Potion')
        self.assertEqual(r['act']['type'], 'spell')                   # PROF-35a: cast by name

    def test_the_professions_window_is_moved_to_the_recipe(self):                   # Q-CRAFT-02 (11-30)
        # Forever's window is Blizzard_Professions' ProfessionsFrame (his debugs: no TradeSkillFrame)
        self.s.run("TradeSkillFrame = nil; ProfessionsFrame = {IsShown = function() return fake.craft.open == true end, "
                   "CraftingPage = {RecipeList = {SearchBox = {SetText = function(_, t) fake.craft.search = t end}, "
                   "SelectRecipe = function(_, info, scroll) fake.craft.pfSelected = info.name end}}}")
        self.open_window()
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.press()
        self.assertEqual(self.s.pyev('fake.craft.calls'), [[2330, 3]])
        self.assertEqual(self.s.ev('fake.craft.pfSelected'), 'Minor Healing Potion')
        self.assertEqual(self.s.ev('fake.craft.search'), 'Minor Healing Potion')
        self.assertIn('ProfessionsFrame', self.s.ev("NS.game.craftSelectProbe()"))

    def test_one_press_makes_all_that_is_left_inside_his_click(self):
        self.open_window()
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.row()['words'], 'Make 3 Minor Healing Potion')
        self.press()
        self.assertEqual(self.s.pyev('fake.craft.calls'), [[2330, 3]])  # PROF-34, Q-SEC-05: in the press
        self.assertEqual(self.s.ev('fake.craft.selected'), 2330)        # Q-CRAFT-02: selected before
        self.s.run('fake.crafted(2330, 3)')
        self.s.advance(1)
        self.assertEqual(self.s.pyev('fake.craft.calls'), [[2330, 3]])  # never again from a timer
        ended = [a for e, a in self.s.said() if e == 'Professions.runEnded']
        self.assertEqual(ended[-1][2:4], [3, 'done'])

    def test_a_chain_gone_grey_stops(self):
        self.open_window()
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.press()
        self.s.run('fake.crafted(2330, 1); fake.craft.recipes[2330].diff = 3')
        self.s.fire('TRADE_SKILL_LIST_UPDATE')                         # PROF-31, Q-CRAFT-04
        self.assertEqual(self.s.ev('fake.craft.stops'), 1)
        self.assertTrue(self.chat('Minor Healing Potion gives no more skill: the plan moves on.'))

    def test_a_recipe_that_will_not_repeat_goes_one_a_press(self):
        self.open_window()
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.press()
        self.s.advance(2.5)                                            # Q-CRAFT-12: no cast began
        self.assertEqual(self.row()['words'], 'Make 1 of 3 Minor Healing Potion')

    def test_without_reagents_it_waits_saying_why(self):
        self.s.run('fake.bags[0].items = {}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.open_window()
        self.assertEqual(self.row()['wait'], 'Its reagents are not in your bags')


class RouteTests(Base):
    def test_every_profession_is_leveled_unless_switched_off(self):
        # 11-29: every character levels every profession it has; the switch only keeps one back (PROF-02 retired)
        self.s.advance(2)
        self.s.frame(3)
        self.assertIn(ME + '|Alchemy', self.s.pyev("NS.ask('Craft routes', 'routes')") or {})
        self.assertTrue(self.s.ev("NS.setting('Craft routes', 'levelAlchemy')"))
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', false)")
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn(ME + '|Alchemy', self.s.pyev("NS.ask('Craft routes', 'routes')") or {})
        self.assertFalse(self.s.ev(f"NS.ask('Craft routes', 'levels', '{ME}', 'Alchemy')"))

    def test_the_pace_line_and_its_marks(self):
        # 11-29: 150 during level 24, 225 during 44, 300 during 59, straight between
        line = lambda x: self.s.ev(f"NS.ask('Craft routes', 'paceLine', {x})")
        self.assertEqual(line(25), 150)
        self.assertEqual(line(45), 225)
        self.assertEqual(line(60), 300)
        self.assertEqual(line(24.5), 146)
        self.assertEqual(line(35), 187)
        self.assertEqual(line(70), 300)
        reach = lambda lv: self.s.ev(f"NS.ask('Craft routes', 'reachAt', {lv})")
        self.assertEqual([reach(9), reach(10), reach(20), reach(35)], [75, 150, 225, 300])   # the rank gates

    def test_the_route_takes_the_cheapest_point_and_trains_at_the_cap(self):
        self.open_window()
        self.level()
        r = self.s.pyev("NS.ask('Craft routes', 'routes')")[ME + '|Alchemy']       # the route to 300, by what it nets
        self.assertEqual(r['from'], 1)
        self.assertEqual(r['segments'][0]['recipe'], 'Minor Healing Potion')   # 17c a point net, the defense elixir 28c
        self.assertEqual(r['trainings'][0]['word'], 'Journeyman')               # at 75 (Q-CRAFT-25)
        greens = [s for s in r['segments'] if s['colour'] == 'green' and s['from'] < 95]
        self.assertEqual(greens, [])                                            # PROF-14: no green while another gives it
        names = [l['name'] for l in r['learns']]
        self.assertIn('Lesser Healing Potion', names)                            # its lesson from the trainer
        lesson = [l for l in r['learns'] if l['name'] == 'Lesser Healing Potion'][0]
        self.assertEqual((lesson['how'], lesson['fee']), ('trainer', 150))

    def test_route_materials_are_claimed_and_never_sold(self):
        self.open_window()
        self.level()
        claims = {c['item']: c for c in self.s.pyev(f"NS.ask('Craft routes', 'claims', '{ME}')")}
        self.assertIn('sell', claims['2447']['never'])                           # PROF-64
        # PROF-64c (11-30 later, Lenna: "the tooltip has to be very very specific for what it is for, what part of the
        # process"): which recipe of which route, at which skill, and where the profession stands
        self.assertIn('Alchemy (you are 1): Minor Healing Potion 1-', claims['2447']['why'])
        self.assertTrue(self.s.ev("NS.ask('Craft routes', 'material', 2447)"))
        self.assertFalse(self.s.ev("NS.ask('Craft routes', 'material', 4306)"))

    def test_his_own_crafts_correct_the_chance(self):
        self.open_window()
        for _ in range(30):                                                      # PROF-61: 30 orange crafts
            self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 2330)
            self.s.fire('CHAT_MSG_SKILL', 'Your skill in Alchemy has increased to %d.' % 0)
        m = self.s.pyev("NS.ask('Craft routes', 'skillUps')")['Alchemy']['orange']
        self.assertGreater(m['n'], 20)
        self.s.run("NS.ask('Craft routes', 'skillUps').Alchemy.orange.ups = NS.ask('Craft routes', 'skillUps').Alchemy.orange.expected * 2")
        self.assertAlmostEqual(self.s.ev("NS.ask('Craft routes', 'correction', 'Alchemy', 'orange')")[0], 2.0)

    def test_the_push_candidate_is_the_cheapest_to_150(self):
        self.open_window()
        self.level()
        c = self.s.pyev("NS.ask('Craft routes', 'candidate')")
        self.assertEqual(c['char'], ME)                                          # MONEY-02b: level 25, Alchemy 1
        self.assertEqual(c['crafts'][0]['prof'], 'Alchemy')
        n = self.need('Crafting', 'start')
        self.assertEqual(n['words'], "Start Crafting Mode: Corwin Sparkwright's Alchemy 1 to 150")    # JOURNEY-06
        self.assertEqual(c['mark'], 150)


HELPER_SAVED = ('{modules = {Characters = {v = 1, account = {}, chars = {["' + HELPER + '"] = {name = "Corwin Idlewood", '
                'key = "' + HELPER + '", level = 25, side = "A", money = 50000, bags = {[0] = {size = 16, items = {}}}, '
                'bank = {[-1] = {size = 28, items = {[1] = {item = "2450", count = 20}}}}, '
                'skills = {Herbalism = {rank = 100, max = 150}}}}}}}')


class CraftingModeTests(Base):
    saved = HELPER_SAVED
    start = None                        # MODE-01: a character on the switch follows Crafting Mode

    def start(self):
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)

    def test_the_crafter_gets_its_route_as_steps(self):
        self.start()
        self.assertEqual(self.s.ev("NS.ask('Director', 'mode')"), 'Crafting')
        steps = self.s.pyev("NS.ask('Crafting', 'steps')")
        self.assertTrue(steps[0]['words'].startswith('Make '))
        self.assertIn('Minor Healing Potion', steps[0]['words'])
        stock = {s['item']: s for s in self.s.pyev("NS.ask('Crafting', 'stock')")}
        self.assertIn('2447', stock)                                              # this visit's parts in the bags
        self.assertEqual(stock['2447']['get'], ['bank'])                          # the house's part: Buying's (PROF-20)
        self.assertEqual(stock['3371']['get'], ['bank', 'vendor'])                # a vendor's: nothing to buy, so paid

    def test_a_step_press_makes_it_inside_his_click(self):
        self.start()
        key = self.s.pyev("NS.ask('Crafting', 'steps')")[0]['key']
        self.s.run(f"NS.bus.publish('Director.pressed', 'Crafting', '{key}')")
        calls = self.s.pyev('fake.craft.calls')
        self.assertEqual(calls[0][0], 2330)

    def test_the_helper_has_a_job_kept_for_the_account(self):
        self.start()
        jobs = self.s.pyev(f"NS.ask('Job board', 'jobs', '{HELPER}')")
        mail = [j for j in jobs if j['kind'] == 'mail' and j['item'] == '2450']
        self.assertEqual(len(mail), 1)                                            # JOURNEY-07: Briarthorn to the crafter
        self.assertEqual(mail[0]['bank'], mail[0]['count'])
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)                 # logging into the helper
        h.run(RECIPES); h.run(ITEMS)
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.pos = {map = 1453, x = 0.5, y = 0.5}; "
              "fake.bags = {[0] = {size = 16, items = {}}}")
        h.login()
        h.advance(4)
        h.frame(3)
        self.assertEqual(h.ev("NS.ask('Director', 'mode')"), 'Crafting')         # it holds every helper
        rows = h.pyev("NS.ask('Crafting', 'steps')")
        self.assertIn('Briarthorn out of the bank for Corwin Sparkwright', rows[0]['words'])
        claims = {c['item']: c for c in h.pyev("NS.ask('Job board', 'claims')")}
        self.assertEqual(claims['2450']['where'], 'bags')                         # the Bank row takes it out

    def test_the_helpers_go_one_after_another_then_back_to_the_crafter(self):
        # JOURNEY-07a (11-29: "the todo should go from character to character that can help tidwell, then lastly log back
        # into tidwell")
        self.start()
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved)
        h.run(RECIPES); h.run(ITEMS)
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.pos = {map = 1453, x = 0.5, y = 0.5}; "
              "fake.bags = {[0] = {size = 16, items = {}}}")
        h.login()
        h.advance(4)
        h.frame(3)
        board = "for m in NS.each() do if m.name == 'Job board' then m:answer('rows', function() return {} end); "                 "m:answer('counts', function() return %s end) end end"
        h.run(board % ("{['Corwin Bumblewit-R'] = 2, ['Corwin Ashgrove-R'] = 1, ['" + HELPER + "'] = 3}"))
        done = h.pyev("NS.ask('Crafting', 'steps')")[0]
        self.assertEqual(done['words'], 'Next: log into Corwin Bumblewit (2 jobs for Corwin Sparkwright)')
        self.assertIsNone(done.get('wait'))                                       # the live step, not greyed
        self.assertIn('Corwin Ashgrove, then back to Corwin Sparkwright', done['why'])
        h.run(board % "{}")
        self.assertEqual(h.pyev("NS.ask('Crafting', 'steps')")[0]['words'], 'Done: log back into Corwin Sparkwright')

    def test_a_helper_sends_one_letter_with_everything(self):
        # JOURNEY-07c (11-29: Tidwell mailed Idlewood 1 Tin Bar, then 1, then 1; "3. yes"): the goods and the gold to one
        # character go as one letter, and more of the same this visit waits for the next letter
        self.wt()
        self.s.run('fake.me.money = 100')
        self.s.fire('PLAYER_MONEY')
        self.start()
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)
        h.run(RECIPES); h.run(ITEMS)
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.me.money = 500000; fake.pos = {map = 1453, x = 0.5, y = 0.5}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2450, count = 20}, [2] = {id = 2450, count = 20}}}}")
        h.login()
        h.run("ForeverSquireDB.modules.Characters.chars['%s'].bank = {[-1] = {size = 28, items = {}}}" % HELPER)
        h.run("NS.bus.publish('Characters.bank')")
        h.advance(4)
        h.frame(3)
        letters = [r for r in h.pyev("NS.ask('Job board', 'rows')") if str(r['key']).startswith('letter:')]
        self.assertEqual(len(letters), 1, h.pyev("NS.ask('Job board', 'rows')"))
        self.assertTrue(letters[0]['words'].startswith('Mail 40 Briarthorn and '), letters[0]['words'])
        self.assertTrue(letters[0]['words'].endswith(' to Corwin Sparkwright'))
        h.run('fake.windows.mail = true')
        h.fire('MAIL_SHOW')
        h.frame(2)
        h.run("NS.bus.publish('Crafting.job', '%s')" % letters[0]['key'])
        h.frame(2)
        sent = [a for a in h.pyev('fake.acts') if a[0] == 'sendMail']
        self.assertEqual(len(sent), 1)
        self.assertEqual(sent[0][1:3], ['Corwin Sparkwright', '2450x20,2450x20'])
        self.assertGreater(sent[0][3], 0)                                         # the gold rides along
        h.fire('MAIL_SEND_SUCCESS')
        h.frame(2)
        # the job grows by a little after the letter went: more of the same waits for the next one
        h.run("fake.bags[0].items[3] = {id = 2450, count = 3}")
        h.run("local b = NS.saved.db().modules['Job board'].account.jobs; b.by['%s'] = {{kind = 'mail', item = '2450', "
              "count = 3, bags = 3, bank = 0, to = '%s', why = 'more'}}" % (HELPER, ME))
        row = [r for r in h.pyev("NS.ask('Job board', 'rows')") if str(r['key']).startswith('letter:')][0]
        self.assertIn('more of the same goes with the next letter (JOURNEY-07c)', row['wait'])

    def wt(self):
        """WhatsTraining with two lessons at his next level, 20s each at the trainer he picked."""
        self.s.run("WT_API = {IsReady = function() return true end, RegisterCallback = function() end, "
                   "GetSpells = function() return {{id = 1, level = 26, cost = 20000, status = 'nextLevel'}, "
                   "{id = 2, level = 26, cost = 20000, status = 'nextLevel'}} end}")
        self.s.run("NS.bus.publish('Game.wtChanged')")
        self.s.frame(2)

    def test_the_push_gold_covers_what_the_crafter_keeps(self):
        # 11-29: the 2g 3s Sparkwright mailed went into Ashgrove's training savings and the push still waited; later the same
        # day (Tidwell's push waiting behind 3g 88s for his next spells): in Crafting Mode no gold is kept for training
        # (TRAIN-18, JOURNEY-06), only for repairs
        self.wt()
        self.s.run('fake.me.money = 100')
        self.s.fire('PLAYER_MONEY')
        self.start()
        cost = self.s.pyev(f"NS.ask('Craft routes', 'push', '{ME}')")['cost']
        money = self.s.ev('NS.game.money()')
        self.assertEqual(self.s.ev("(NS.ask('Gold', 'reserve'))"), 0)
        want = cost - money
        self.assertGreater(want, 0)
        self.assertEqual(self.s.pyev("NS.ask('Crafting', 'wants').gold"), want)
        gold = [j for j in self.s.pyev(f"NS.ask('Job board', 'jobs', '{HELPER}')") if j['kind'] == 'gold']
        self.assertEqual(gold[0]['money'], want)

    def test_gold_already_mailed_is_not_asked_for_again(self):
        # 11-29: Sparkwright mailed the push's gold and To do asked for the same gold again
        self.wt()
        self.start()
        want = self.s.pyev("NS.ask('Crafting', 'wants').gold")
        self.s.run(f"NS.saved.db().modules['Job board'].account.transit['{ME}'] = "
                   f"{{{{money = {want}, at = 1, from = '{HELPER}'}}}}")
        self.s.run("NS.bus.publish('Crafting.changed')")
        self.s.frame(2)
        gold = [j for j in self.s.pyev(f"NS.ask('Job board', 'jobs', '{HELPER}')") if j['kind'] == 'gold']
        self.assertEqual(gold, [])

    def test_his_own_mode_leaves_it_on_and_only_the_switch_stops_it(self):
        # MODE-01, MODE-02 (11-29: "a toggle switch with leveling and crafting on either side ... and then farming
        # supports both"): Free play or Farming on a character never turns it off; the switch's Leveling side does
        self.start()
        for own in ('No Mode', 'Farming'):
            self.s.run(f"NS.bus.publish('Companion.mode', '{own}')")
            self.s.frame(2)
            self.assertEqual(self.s.ev("NS.ask('Crafting', 'crafter')"), ME)
            self.assertEqual(self.s.ev("NS.ask('Director', 'goal')"), 'Crafting')
        self.assertEqual(self.s.ev("NS.ask('Director', 'mode')"), 'Farming')
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(2)
        self.assertIsNone(self.s.ev("NS.ask('Crafting', 'crafter')"))
        self.assertEqual(self.s.ev("NS.ask('Director', 'goal')"), 'Leveling')
        self.assertTrue(self.chat('Leveling: every character is back on its own journey (MODE-01).'))

    def test_at_its_mark_the_next_push_starts_and_it_ends_with_none(self):
        self.start()
        self.s.run("fake.skillLines = {{'Alchemy', 150, 225}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(4)
        self.s.frame(3)
        # JOURNEY-06a (11-29): every 150 push is done, so the 225 push starts (level 25 trains Expert at 20)
        self.assertEqual(self.s.ev("NS.ask('Crafting', 'crafter')"), ME)
        self.assertEqual(self.s.pyev("NS.ask('Crafting', 'debug')")['mark'], 225)
        self.assertTrue(any('reached 150. Next push' in c for c in self.s.pyev('fake.chat')))
        self.s.run("fake.skillLines = {{'Alchemy', 300, 300}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(4)
        self.s.frame(3)
        self.assertFalse(self.s.ev("NS.ask('Crafting', 'on')"))
        self.assertTrue(any('Crafting Mode done' in c for c in self.s.pyev('fake.chat')))

    def test_it_is_account_wide_and_only_the_push_searches_the_house(self):
        self.start()
        self.assertTrue(self.s.ev(f"NS.ask('Crafting', 'holds', '{HELPER}')"))
        paused = lambda who: self.s.ev(f"(NS.ask('Crafting', 'housePaused', '{who}'))")
        self.assertTrue(paused('Flips'))
        self.assertTrue(paused('Gear'))
        self.assertTrue(paused('Crafts to sell'))
        self.assertFalse(paused('Crafting'))
        # MONEY-02d (12-15: "Should her crafts to sell keep being planned during Lenna Mendwell's push?" "yes"): another's push
        self.s.run(f"for m in NS.each() do if m.name == 'Crafting' then m:saved().cm.char = '{HELPER}' end end")
        self.assertFalse(paused('Crafts to sell'))
        self.assertIsNone(self.s.pyev("NS.ask('Crafts to sell', 'board').waits"))
        self.assertTrue(paused('Flips'))
        self.s.run(f"for m in NS.each() do if m.name == 'Crafting' then m:saved().cm.char = '{ME}' end end")
        self.assertFalse(paused('Job board'))
        self.assertFalse(paused('Selling'))                                       # 11-29: selling his loot goes on
        self.s.run("NS.setSetting('Crafting', 'sellDuring', false)")
        self.assertTrue(paused('Selling'))
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")             # MODE-01: the switch, for every character
        self.s.frame(2)
        self.assertFalse(self.s.ev("NS.ask('Crafting', 'on')"))
        self.assertFalse(paused('Flips'))


COOKING = ("Cooking = {{s = 2538, i = 2679, n = 'Charred Wolf Meat', req = 1, y = 45, g = 65, gr = 85, start = true, "
           "r = {{2672, 1, 'Stringy Wolf Meat'}}}}, ")


class SecondaryPushTests(SquireCase):
    """JOURNEY-06c (11-29: "secondaries only after primaries are all caught up, cooking first, then fishing, then first
    aid"): milestone by milestone, the crafts first, then Cooking, Fishing, First Aid."""

    def setUp(self):
        self.s = self.make(files=list(FILES), start=None)                   # MODE-01: on the switch, not Free play
        self.s.run(RECIPES.replace('profs = {Alchemy = {', 'profs = {' + COOKING + 'Alchemy = {'))
        self.s.run(ITEMS + "; fake.items[2672] = {'Stringy Wolf Meat', 'l', 1, 5, 0, 'Trade Goods', 'Meat', 20, '', 0, 2, 7, 8}")
        self.s.run(SETUP.replace("fake.skillLines = {{'Alchemy', 1, 75}}",
                                 "fake.skillLines = {{'Alchemy', 1, 75}, {'Cooking', 40, 75}, {'Fishing', 60, 75}}"))
        self.s.run(WINDOW)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def skills(self, lines):
        self.s.run(f'fake.skillLines = {lines}')
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(4)
        self.s.frame(3)

    def cand(self):
        c = self.s.pyev("NS.ask('Craft routes', 'candidate')") or {}
        return c.get('secondary'), c.get('mark')

    def test_the_crafts_reach_a_mark_first_then_cooking_then_fishing(self):
        self.assertEqual(self.cand(), (None, 150))                                 # Alchemy 1: its 150 push first
        self.skills("{{'Alchemy', 150, 225}, {'Cooking', 40, 75}, {'Fishing', 60, 75}}")
        self.assertEqual(self.cand(), ('Cooking', 150))                            # the 150 milestone before 225
        self.skills("{{'Alchemy', 150, 225}, {'Cooking', 150, 225}, {'Fishing', 60, 75}}")
        self.assertEqual(self.cand(), ('Fishing', 150))
        self.skills("{{'Alchemy', 150, 225}, {'Cooking', 150, 225}, {'Fishing', 150, 225}}")
        self.assertEqual(self.cand(), (None, 225))                                 # the next milestone: the craft first

    def test_a_fishing_push_leads_to_fishing(self):
        self.skills("{{'Alchemy', 150, 225}, {'Cooking', 150, 225}, {'Fishing', 60, 75}}")
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.s.ev("NS.ask('Director', 'mode')"), 'Crafting')
        steps = self.s.pyev("NS.ask('Crafting', 'steps')")
        self.assertTrue(steps[0]['words'].startswith('Fish: Fishing 60 to 150'), steps[0]['words'])


PACE_HELPER = ('{modules = {Characters = {v = 1, account = {}, chars = {["' + HELPER + '"] = {name = "Corwin Idlewood", '
               'key = "' + HELPER + '", level = %d, xp = 0, xpMax = 1000, side = "A", money = 50000, '
               'bags = {[0] = {size = 16, items = {}}}, bank = {[-1] = {size = 28, items = {}}}, '
               'skills = {Alchemy = {rank = 1, max = 75}}}}}}}')


TAILORING = ("Tailoring = {{s = 2963, i = 2996, n = 'Bolt of Linen Cloth', req = 1, y = 25, g = 37, gr = 50, start = true, "
             "r = {{2589, 2, 'Linen Cloth'}}}}, ")


class OneProfessionTests(SquireCase):
    """JOURNEY-06d (11-29: "why aren't we focusing on the cheapest one to get to 150 push?", "1 yes"): a push is one
    profession, the cheapest; the character's other crafts wait for it, and it keeps its profession to its mark."""

    def setUp(self):
        self.s = self.make(files=list(FILES), start=None)
        self.s.run(RECIPES.replace('profs = {Alchemy = {', 'profs = {' + TAILORING + 'Alchemy = {').replace(
            "['118'] = {5, 5, 100}}", "['118'] = {5, 5, 100}, ['2589'] = {6, 6, 500}, ['2996'] = {9, 9, 300}}"))
        self.s.run(ITEMS + "; fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 2, 7, 5}"
                   "; fake.items[2996] = {'Bolt of Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 2, 7, 5}")
        self.s.run(SETUP.replace("fake.skillLines = {{'Alchemy', 1, 75}}",
                                 "fake.skillLines = {{'Alchemy', 1, 75}, {'Tailoring', 1, 75}}"))
        self.s.run(WINDOW)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        self.s.run('fake.openCraft()')
        self.s.advance(3.6)
        self.s.frame(3)

    def skills(self, lines):
        self.s.run(f'fake.skillLines = {lines}')
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(4)
        self.s.frame(3)

    def test_the_push_is_the_cheapest_profession_alone(self):
        by = self.s.pyev("NS.ask('Craft routes', 'pushBy')")
        self.assertEqual(sorted(by), ['Alchemy', 'Tailoring'])
        cheap = min(by, key=lambda p: (by[p]['hard'], by[p]['cost']))
        c = self.s.pyev("NS.ask('Craft routes', 'candidate')")
        self.assertEqual([e['prof'] for e in c['crafts']], [cheap])
        self.assertEqual(c['cost'], by[cheap]['cost'])
        words = ' '.join(n['need']['words'] for n in self.s.pyev('NS.needs.list()'))
        self.assertIn("Start Crafting Mode: Corwin Sparkwright's " + cheap + ' 1 to 150', words)

    def test_it_keeps_its_profession_to_its_mark_then_the_next(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)
        first = self.s.pyev("NS.ask('Crafting', 'debug')")['prof']
        other = 'Alchemy' if first == 'Tailoring' else 'Tailoring'
        steps = ' '.join(self.s.pyev("NS.ask('Crafting', 'debug')")['steps'])
        self.assertNotIn('Bolt of Linen' if other == 'Tailoring' else 'Minor Healing', steps)   # the other waits whole
        # prices moving never switch it: the push under way is read by its profession
        self.s.run("ForeverSquireDB.modules.Crafting.account.cm.prof = '%s'" % other)
        self.assertEqual(self.s.pyev(f"NS.ask('Craft routes', 'push', '{ME}')")['crafts'][0]['prof'], other)
        self.s.run("ForeverSquireDB.modules.Crafting.account.cm.prof = '%s'" % first)
        lines = {'Alchemy': 1, 'Tailoring': 1}
        lines[first] = 150
        self.skills("{{'Alchemy', %d, 225}, {'Tailoring', %d, 225}}" % (lines['Alchemy'], lines['Tailoring']))
        self.assertEqual(self.s.pyev("NS.ask('Crafting', 'debug')")['prof'], other)
        self.assertTrue(any(f"Sparkwright's {first} reached 150. Next push" in c for c in self.s.pyev('fake.chat')),
                        self.s.pyev('fake.chat'))

    def test_a_push_from_before_takes_one_profession(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("ForeverSquireDB.modules.Crafting.account.cm.prof = nil")
        self.s.run("NS.bus.publish('Craft routes.built')")
        self.s.frame(3)
        self.assertIsNotNone(self.s.pyev("NS.ask('Crafting', 'debug')")['prof'])
        self.assertTrue(any('One profession at a time (JOURNEY-06d)' in c for c in self.s.pyev('fake.chat')))


class NetOfReturnsTests(SquireCase):
    """PROF-70b (11-29: "cost to craft gold up front minus at the VERY LEAST the vendor price to calculate what we can
    craft in crafting mode"): a push route picks a point by its gold up front less what the product gives back."""

    def route(self, elixir_sells):
        s = self.make(files=list(FILES), start=None)
        s.run(RECIPES)
        s.run(ITEMS + "; fake.items[5997] = {'Elixir of Minor Defense', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, %d, 0, 1}"
              % elixir_sells)
        s.run(SETUP.replace("fake.bags = {[0] = {size = 16, items = {[1] = {id = 2447, count = 20}, [2] = {id = 765, count = 20}, "
                            "[3] = {id = 3371, count = 20}}}}", "fake.bags = {[0] = {size = 16, items = {}}}"))
        s.run(WINDOW.replace(", learned = false}", "}"))
        s.login()
        s.advance(4)
        s.frame(3)
        s.run('fake.openCraft()')
        s.advance(1.6)
        s.frame(2)
        s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        s.advance(3)
        s.frame(3)
        p = s.pyev(f"NS.ask('Craft routes', 'push', '{ME}')")
        return p, p['crafts'][0]['route']

    def test_the_product_a_vendor_pays_for_makes_the_point_cheaper(self):
        _, plain = self.route(0)
        self.assertEqual(plain['segments'][0]['recipe'], 'Minor Healing Potion')          # the cheaper parts
        p, paid = self.route(40)                                                           # the elixir vendors for 40c
        self.assertEqual(paid['segments'][0]['recipe'], 'Elixir of Minor Defense')
        self.assertGreater(paid['backTo150'], 0)
        self.assertEqual(p['net'], max(0, p['cost'] - p['back']))                          # the push is ranked by it
        self.assertGreater(p['cost'], p['net'])                                            # the gold asked stays whole


class VisitStockTests(Base):
    """JOURNEY-06e (11-29: Weak Flux 4 at a time, "for 5 Bronze Axe" then "for 7"; "2. yes"): a visit's crafts take a
    shared part as one need, and the push's vendor parts are bought for the rest of the push at once."""
    start = None

    def test_vendor_parts_are_one_buy_for_the_push(self):
        self.s.run("fake.bags[0].items[3] = {id = 3371, count = 2}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        vials = [e for e in self.s.pyev("NS.ask('Crafting', 'stock')") or [] if e['item'] == '3371']
        vendor = [e for e in vials if 'vendor' in e['get']]
        self.assertEqual(len(vendor), 1)
        visit = max(e['bags'] for e in vials if 'vendor' not in e['get'])
        # JOURNEY-06g (11-29): in a city the visit is the whole push, so its vials are the push's, bought at once
        self.assertGreaterEqual(vendor[0]['bags'], visit)
        self.assertLessEqual(vendor[0]['bags'], visit + 2 * 20)                 # 2 stacks past the visit's, at most
        self.assertIsNotNone(vendor[0].get('refill'))                           # topped off only when the craft is short
        spend = {e['id']: e for e in self.s.pyev("NS.ask('Crafting', 'spend')") or []}
        # JOURNEY-06g: every craft of the push asks Gold, the recipes it learns on the way too
        self.assertTrue([k for k in spend if k.startswith('craft:learn:')])
        self.assertGreater(len([k for k in spend if k.startswith('craft:make:')]), 1)


class WholePushTests(Base):
    """JOURNEY-06g (11-29: "get all the materials, and then craft it all at the forge in one go for as many skill ups as
    we can in one go. if we have to stop at the trainer to learn a new recipe as we skill up that should be the only
    exception. we should carry on us patterns we pre bought"): in a city the push is planned to its mark at once."""
    start = None

    def test_every_craft_to_the_mark_with_its_lessons_on_the_way(self):
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        steps = self.s.pyev("NS.ask('Crafting', 'steps')") or []
        words = [s['words'] for s in steps]
        keys = [s['key'] for s in steps]
        self.assertIn('make:Alchemy:Minor Healing Potion', keys)
        self.assertIn('make:Alchemy:Lesser Healing Potion', keys)                      # past the next lesson
        learn = [s for s in steps if s['key'] == 'learn:Alchemy:Lesser Healing Potion'][0]
        self.assertIn('Learned at Alchemy 55', learn['wait'])                          # at the trainer once reached
        self.assertLess(keys.index('learn:Alchemy:Lesser Healing Potion'), keys.index('make:Alchemy:Lesser Healing Potion'))
        pattern = [s for s in steps if s['key'].startswith('buy:')]
        self.assertTrue(pattern, words)                                                # the pattern bought ahead
        self.assertEqual(len(keys), len(set(keys)))                                    # a recipe met again: one step

    def test_a_recipe_back_after_others_is_its_own_step_at_its_skill(self):           # JOURNEY-06l (11-30)
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        route = self.s.pyev(ROUTE)
        back = [x for x in route if x.startswith('Lesser Healing Potion ') and not x.endswith('-105')]
        self.assertTrue(back, route)                                                   # it comes back after Swiftness
        start = int(back[0].split(' ')[-1].split('-')[0])
        steps = {s['key']: s for s in self.s.pyev("NS.ask('Crafting', 'steps')") or []}
        later = steps['make:Alchemy:Lesser Healing Potion@%d' % start]
        self.assertEqual(later['wait'], 'At Alchemy %d (you are 1)' % start)
        learns = [k for k in steps if k == 'learn:Alchemy:Lesser Healing Potion']
        self.assertEqual(len(learns), 1)                                               # learned once

    def test_the_rows_stay_the_same_out_of_the_city(self):                          # JOURNEY-06m (11-30)
        # "if you are sending me on a mission to get a recipe from far away the crafting rows should at least remain and
        # stay the same while i venture out"
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        before = [s['key'] for s in self.s.pyev("NS.ask('Crafting', 'steps')") or []]
        route = self.s.pyev(ROUTE)
        self.s.run("fake.pos = {map = 1429, x = 0.4, y = 0.6}; fake.resting = false")
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        # out of the city: no visit (the test world's town keeps its visit a while; its end is Errands' own)
        self.s.run("for m in NS.each() do if m.name == 'Errands' then m:answer('visit', function() return nil end) end end")
        self.s.run("for m in NS.each() do if m.name == 'Craft routes' then m.dirty('test') end end")
        self.s.advance(3)
        self.s.frame(3)
        self.assertFalse(self.s.pyev("(NS.ask('Errands', 'visit'))"))
        after = [s['key'] for s in self.s.pyev("NS.ask('Crafting', 'steps')") or []]
        self.assertEqual([k for k in after if not k.startswith('helpers')], [k for k in before if not k.startswith('helpers')])
        self.assertEqual(self.s.pyev(ROUTE), route)

    def test_in_crafting_mode_a_craft_with_no_station_is_made_in_the_field(self):     # PROF-01j (11-30)
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        self.s.run("fake.pos = {map = 1429, x = 0.4, y = 0.6}; fake.resting = false")
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(3)
        self.s.frame(3)
        self.assertFalse(self.s.pyev("(NS.ask('Professions', 'inCity'))"))
        steps = self.s.pyev("NS.ask('Crafting', 'steps')") or []
        first = [s for s in steps if s['key'] == 'make:Alchemy:Minor Healing Potion'][0]
        self.assertNotEqual(first.get('wait'), 'In a city with a bank (PROF-01a)')
        self.assertFalse([s for s in steps if s.get('wait') == 'In a city with a bank (PROF-01a)'])


class FrozenRouteTests(Base):
    """JOURNEY-06h (11-29: "have me running all over the place instead of crafting to 150"): in a city the push's route
    is set once for the visit; a route worked out again meanwhile never moves its crafts or their materials."""
    start = None

    def test_the_visits_route_stays_while_the_skill_has_not_passed_it(self):
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        self.assertTrue(self.s.pyev("NS.ask('Errands', 'visit')"))
        got = self.s.pyev("""(function()
            local C; for m in NS.each() do if m.name == 'Crafting' then C = m end end
            local a = {segments = {{from = 1, to = 140, c = {r = {name = 'A'}}}}}
            local b = {segments = {{from = 1, to = 140, c = {r = {name = 'B'}}}}}
            C.thaw()
            local first = C.frozenRoute(NS.game.me(), 'Alchemy', a, 150)
            local again = C.frozenRoute(NS.game.me(), 'Alchemy', b, 150)
            local other = C.frozenRoute(NS.game.me(), 'Alchemy', b, 225)          -- another mark: set anew
            return {first.segments[1].c.r.name, again.segments[1].c.r.name, other.segments[1].c.r.name}
        end)()""")
        self.assertEqual(got, ['A', 'A', 'B'])


ROUTE = ("(function() local p = NS.ask('Craft routes', 'push'); local r = p and p.crafts[1].route; local o = {}; "
         "for _, sg in ipairs(r and r.segments or {}) do o[#o + 1] = sg.recipe .. ' ' .. sg.from .. '-' .. sg.to end; "
         "return o end)()")


class StickyRouteTests(Base):
    """JOURNEY-06j (11-30: "it seems like when i reload to send a debug the entire plan gets changed"): the push's
    recipe at each point is saved for the city visit; a reload keeps it."""
    start = None

    def go(self):
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)

    def lhp_end(self, route):
        return [int(x.rsplit('-', 1)[1]) for x in route if x.startswith('Lesser Healing Potion 110-')][0]

    def test_a_reload_keeps_the_visits_picks(self):
        self.go()
        end = self.lhp_end(self.s.pyev(ROUTE))
        # the visit's picks as another build had made them (both green there: either gives the point)
        self.s.run(f"""for m in NS.each() do if m.name == 'Craft routes' then
            local st = m:saved().stick[NS.game.me() .. '|Alchemy']
            for t = 110, {end - 1} do st.picks[t] = 'Swiftness Potion' end end end""")
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)
        h.run(RECIPES); h.run(ITEMS); h.run(SETUP); h.run(WINDOW)
        h.login()
        h.advance(4)
        h.frame(3)
        self.assertEqual(h.pyev(ROUTE), ['Minor Healing Potion 1-75', 'Lesser Healing Potion 75-105', 'Swiftness Potion 105-130'])

    def test_a_new_visit_picks_anew(self):
        self.go()
        end = self.lhp_end(self.s.pyev(ROUTE))
        self.s.run(f"""for m in NS.each() do if m.name == 'Craft routes' then
            local st = m:saved().stick[NS.game.me() .. '|Alchemy']
            for t = 110, {end - 1} do st.picks[t] = 'Swiftness Potion' end
            st.visit = 1 end end""")                                       # picked on an earlier visit
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)
        h.run(RECIPES); h.run(ITEMS); h.run(SETUP); h.run(WINDOW)
        h.login()
        h.advance(4)
        h.frame(3)
        self.lhp_end(h.pyev(ROUTE))                                          # Lesser Healing Potion again from 110


class TripCostTests(Base):
    """PROF-70d (11-30: Bumblewit sent to the Wetlands for a pattern worth one point): a recipe still to learn costs its trip,
    his minutes at his gold rate: a short stop at a trainer or a capital's vendor, a long trip anywhere else."""

    def test_trip_minutes(self):
        got = self.s.pyev("""(function() local R; for m in NS.each() do if m.name == 'Craft routes' then R = m end end
            local rate = (NS.ask('Gold', 'rate')) or R.RATE_FALLBACK
            return {R.tripCost({how = 'known'}), R.tripCost({how = 'held'}), R.tripCost({how = 'trainer'}),
                    R.tripCost({how = 'vendor', src = {map = 1453}}), R.tripCost({how = 'vendor', src = {map = 1437}}),
                    math.floor(rate * 3 / 60 + 0.5), math.floor(rate * 20 / 60 + 0.5)} end)()""")
        self.assertEqual(got[:2], [0, 0])
        self.assertEqual(got[2], got[5])                                       # a trainer: a short stop
        self.assertEqual(got[3], got[5])                                       # a capital's vendor: the same
        self.assertEqual(got[4], got[6])                                       # the Wetlands: a long trip


class FarPatternTests(Base):
    """PROF-70e (12-09, Lenna sent from Stormwind to Duskwood for Pattern: Bright Yellow Shirt, Feralas next: "unless its
    ABSOLUTELY necessary to get past a skill just use the trainers nearby and the auction house. no one wants to run 5k
    yards"): a pattern from a vendor outside the capitals only when nothing at hand gives the point. Swiftness Potion's
    pattern is the cheaper way from 76; Lesser Healing Potion is the trainer's."""

    def route(self, far=False, trainer=True):
        s = self.s
        s.run("for m in NS.each() do if m.name == 'Gold' then m.answers['rate'] = function() return 1 end end end")
        if far:
            s.run("NS.RecipeData.profs.Alchemy[4].src.v[1][4] = 1437")              # its seller in the Wetlands
        if not trainer:
            s.run("NS.GuideData.lessons[13] = {{'Journeyman Alchemist', 500, 50, 10, 0}}")
        s.run("NS.PriceData.markets['" + MARKET + "']['2452'] = {1, 1, 500}")
        s.run("fake.skillLines = {{'Alchemy', 60, 150}}; fake.craft.prof.skill = 60; fake.craft.prof.max = 150")
        self.open_window()
        self.level()
        r = self.s.pyev("NS.ask('Craft routes', 'routes')")[ME + '|Alchemy']
        return [(g['from'], g['to'], g['recipe']) for g in r['segments']]

    def test_a_capitals_pattern_is_taken_when_cheaper(self):
        self.assertIn((76, 130, 'Swiftness Potion'), self.route())

    def test_a_far_pattern_waits_while_the_trainers_recipe_gives_the_point(self):
        segs = self.route(far=True)
        self.assertIn((75, 125, 'Lesser Healing Potion'), segs)
        self.assertEqual(segs[-1], (125, 130, 'Swiftness Potion'))                # past Lesser Healing's grey: needed

    def test_a_far_pattern_is_taken_when_nothing_at_hand_gives_the_point(self):
        segs = self.route(far=True, trainer=False)
        self.assertEqual(segs[-1], (95, 130, 'Swiftness Potion'))                # Minor Healing grey at 95


class CraftingErrandsTests(Base):
    """JOURNEY-19m (12-09, Lenna in Crafting Mode in Stormwind, a stop pushed back by a repair, a new listing and the mail:
    "shes in crafting modes errands are irrelevent"): the push keeps the To do; an errand that does not supply it is the
    Quick button's and the Errands section's; one that supplies it (a vendor's parts, the bank, the house's buys, the mail)
    stays in the To do's walk."""
    start = None

    def need(self, module, key, words):
        self.s.run("for m in NS.each() do if m.name == '%s' then m:need('%s', {words = '%s', urgency = 'soon', "
                   "place = {map = 1453, x = 60, y = 70, name = 'Test'}}) end end" % (module, key, words))

    def test_errands_that_do_not_supply_the_push_are_the_quick_buttons(self):
        s = self.s
        self.open_window()
        self.level()
        s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        s.advance(3)
        s.frame(3)
        self.need('Vendor', 'repair', 'Repair · Test Smith')
        self.need('Vendor', 'shop', 'Buy 2 things · Test Supplies')
        s.advance(1)
        s.frame(3)
        errands = s.pyev("(function() for m in NS.each() do if m.name == 'Director' then return m.errandIds end end end)()") or {}
        self.assertTrue(errands.get('Vendor:repair'))
        self.assertFalse(errands.get('Vendor:shop'))                             # the push's parts stay in its walk
        self.assertFalse([k for k in errands if k.startswith('Crafting:')])
        lead = s.pyev("NS.ask('Director', 'leading')") or {}
        self.assertNotEqual(lead.get('id'), 'Vendor:repair')
        quick = (s.pyev("(select(3, NS.ask('Director', 'list')))") or {}).get('id')
        self.assertTrue(errands.get(quick), quick)                               # the Quick button's (a Sync leads it)
        self.assertEqual(s.pyev('NS.errors'), [])


class MailedBuysTests(Base):
    """JOURNEY-06k (11-30: "3 times i went to the auction house and was done, just to leave and get the mail and it send
    me right back"): a part bought at the house and waiting in the mailbox is held: its craft asks no gold for it again
    and Buying buys only the rest."""
    start = None

    def buy(self, item, n):
        self.s.run(f"""for m in NS.each() do if m.name == 'Bought' then m.add({{item = '{item}', n = {n}, by = 'Buying'}}) end end""")
        self.s.advance(3)
        self.s.frame(3)

    def wants(self):
        return {e['item']: e['count'] for e in self.s.pyev(
            "(function() local B; for m in NS.each() do if m.name == 'Buying' then B = m end end; return B.wants() end)()") or []}

    def cost(self):
        return {e['id']: e['cost'] for e in self.s.pyev("NS.ask('Crafting', 'spend')") or []}['craft:make:Alchemy:Minor Healing Potion']

    def test_a_buy_in_the_mail_is_paid_and_held(self):
        self.open_window()
        self.level()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.wants()['2447'], 62)
        before = self.cost()
        unit = [h for h in self.s.pyev("NS.ask('Crafting', 'houseBuys', NS.game.me())") if h['item'] == '2447'][0]['maxUnit']
        self.buy('2447', 30)
        self.assertEqual(self.wants()['2447'], 32)                       # only the rest, bought once (AH-48)
        self.assertEqual(self.cost(), before - 30 * unit)                # the craft no longer asks gold for the 30
        self.buy('2447', 32)
        self.assertNotIn('2447', self.wants())


class PaceTests(Base):
    """11-29: in Leveling mode every profession keeps the legacy pace as needs; behind the line a Soon catch-up."""
    saved = PACE_HELPER % 20

    def test_behind_the_pace_its_catch_up_is_a_soon_need_in_a_city(self):
        self.open_window()
        self.s.advance(2)
        self.s.frame(3)
        pace = self.s.pyev(f"NS.ask('Craft routes', 'pace', '{ME}', 'Alchemy')")
        self.assertEqual(pace['target'], 150)                                     # level 25: the line at 150
        needs = [n for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Crafting' and n['key'].startswith('pace:')]
        crafts = [n for n in needs if 'Minor Healing Potion' in n['need']['words']]
        self.assertTrue(crafts, [n['need']['words'] for n in needs])
        # PROF-72b (11-29): its gold paid with no gold rate measured, and its window open: it leads (was greyed 'soon')
        self.assertEqual(crafts[0]['need']['urgency'], 'now', crafts[0]['need'].get('wait'))
        self.assertFalse(crafts[0]['need'].get('wait'))
        self.assertIn('legacy pace', crafts[0]['need']['why'])
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', '" + crafts[0]['key'] + "')")
        self.assertEqual(self.s.pyev('fake.craft.calls')[0][0], 2330)             # made inside his press

    def test_the_one_furthest_behind_asks_for_the_materials(self):
        self.open_window()
        self.s.advance(2)
        self.s.frame(3)
        # he is 149 behind (level 25), the helper 117 (level 20): what both are short of is asked for him (PROF-04e)
        asks = {a['item'] for a in self.s.pyev(f"NS.ask('Crafting', 'stock', '{HELPER}')") or []}
        self.assertNotIn('2447', asks)
        self.s.run("fake.skillLines = {{'Alchemy', 150, 225}}")                  # now he is on the line
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(4)
        self.s.frame(3)
        asks = {a['item']: a for a in self.s.pyev(f"NS.ask('Crafting', 'stock', '{HELPER}')") or []}
        self.assertIn('2447', asks)
        self.assertEqual(asks['2447']['get'], ['mail'])

    def test_crafting_mode_stops_the_pace(self):
        self.open_window()
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)
        needs = [n for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Crafting' and n['key'].startswith('pace:')]
        self.assertEqual(needs, [])


# 11-29 ("i have tons of copper in my bags ... make a bunch of copper bars for the bolts"): the bar the house sells for
# 5c is made from the ore he holds (20c on the house) until the ore runs out; only then are bars bought.
HELD_RECIPES = """NS.RecipeData = {stamp = 'test', profs = {Alchemy = {
  {s = 9101, i = 9001, n = 'Bolt Draught', req = 1, y = 50, g = 75, gr = 95, start = true, r = {{9002, 1, 'Test Bar'}}},
  {s = 9102, i = 9002, n = 'Test Bar', req = 1, y = 1, g = 1, gr = 1, start = true, r = {{9003, 1, 'Test Ore'}}}}}}
NS.GuideData = {zones = {{'Stormwind City', 1453}}, npcs = {[1388] = {'Banker', 'A', 1, 51, 50}}, vendors = {}, prices = {},
  trainers = {}, lessons = {}, places = {bank = {1388}, mailbox = {{1, 51, 51, 'A'}}}}
NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['""" + MARKET + """'] = {
  ['9002'] = {5, 5, 500}, ['9003'] = {20, 20, 500}, ['9001'] = {1, 1, 500}}}}"""
HELD_ITEMS = ("fake.items[9001] = {'Bolt Draught', 'l', 1, 5, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}; "
              "fake.items[9002] = {'Test Bar', 'l', 1, 5, 0, 'Trade Goods', 'Metal', 20, '', 0, 1, 7, 7}; "
              "fake.items[9003] = {'Test Ore', 'l', 1, 5, 0, 'Trade Goods', 'Metal', 20, '', 0, 1, 7, 7}")
HELD_WINDOW = ("fake.craft.prof = {name = 'Alchemy', id = 171, skill = 1, max = 75}; fake.craft.ids = {9101, 9102}; "
               "fake.craft.recipes = {[9101] = {name = 'Bolt Draught', item = 9001, diff = 0, reagents = {{9002, 1}}}, "
               "[9102] = {name = 'Test Bar', item = 9002, diff = 3, reagents = {{9003, 1}}}}")


class HeldFirstTests(SquireCase):
    def setUp(self):
        self.s = self.make(files=list(FILES))
        self.s.run(HELD_RECIPES)
        self.s.run(HELD_ITEMS)
        self.s.run(SETUP.replace("[1] = {id = 2447, count = 20}, [2] = {id = 765, count = 20}, [3] = {id = 3371, count = 20}",
                                 "[1] = {id = 9003, count = 40}"))
        self.s.run(HELD_WINDOW)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        self.s.run('fake.openCraft()')
        self.s.advance(1.6)
        self.s.frame(2)
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        self.s.advance(2)
        self.s.frame(3)

    def test_a_part_is_made_from_what_is_held_before_one_is_bought(self):
        r = self.s.pyev(f"NS.ask('Craft routes', 'route', '{ME}', 'Alchemy')")
        first = {p['item']: p['u'] for p in r['segments'][0]['partUnits']}
        self.assertEqual(first['9002']['how'], 'make')                    # the bar smelted from the ore held
        self.assertEqual(round(r['totals']['9003']), 40)                  # every ore held is used
        self.assertGreater(r['totals']['9002'], 100)                      # then the bars are bought

    def pace(self):
        return self.s.pyev("(function() local C; for m in NS.each() do if m.name == 'Crafting' then C = m end end; "
                           "local plan = C.pacePlan(); local out = {} for _, st in ipairs(plan.steps or {}) do "
                           "out[st.key] = st.wait or false end return out end)()")

    def test_bars_from_held_ore_go_ahead_while_the_craft_waits_for_gold(self):          # MONEY-24b (11-29)
        s = self.s
        s.run('fake.me.money = 100')
        s.fire('PLAYER_MONEY')
        s.advance(3)
        s.frame(3)
        steps = self.pace()
        self.assertIs(steps['part:Alchemy:Test Bar'], False)                   # bars from the ore held: no gold asked
        # MONEY-24c (11-30): the draughts the held ore makes go ahead too (after their bars); the rest waits for gold
        self.assertEqual(steps['make:Alchemy:Bolt Draught'], 'Its reagents are not in your bags')

    def test_the_pace_is_paid_like_the_push_with_no_gold_rate(self):                   # PROF-72b (11-29)
        plan = self.s.pyev("NS.ask('Gold', 'plan')") or []
        pace = [a for a in plan if a['id'] == 'craft:make:Alchemy:Bolt Draught'][0]
        self.assertTrue(pace['paid'], pace)                                     # never weighed against its sale value
        self.assertTrue(pace.get('last'))                                      # after the other buys


class RealDataTests(SquireCase):
    """Forever's own recipe list (OneForAll's) and the guide: a route from Alchemy 77 has stretches and lessons."""

    def test_a_route_on_forevers_own_recipes(self):
        s = self.make(plugs=['RecipeData', 'GuideData', 'PriceData', 'ItemList'])
        s.run(SETUP.replace("{'Alchemy', 1, 75}", "{'Alchemy', 77, 150}"))
        s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
              "['2452'] = {274, 274, 900}, ['2450'] = {150, 150, 900}, ['3820'] = {164, 164, 900}, ['6358'] = {40, 40, 900},"
              "['3356'] = {125, 125, 900}, ['3369'] = {139, 139, 900}, ['785'] = {30, 30, 900}, ['2449'] = {20, 20, 900},"
              "['2447'] = {15, 15, 900}, ['765'] = {10, 10, 900}, ['3355'] = {60, 60, 900}, ['3357'] = {80, 80, 900}}}}")
        s.login()
        s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        s.advance(4)
        s.frame(3)
        r = s.pyev(f"NS.ask('Craft routes', 'route', '{ME}', 'Alchemy')")
        self.assertEqual(r['from'], 77)
        self.assertGreater(len(r['segments']), 2)
        self.assertTrue(r['segments'][0]['recipe'])


TEACHERS = ("(function() local n, at, no = NS.ask('Craft routes', 'teachers', 'Alchemy', nil, 'Lesser Healing Potion'); "
            "return {npcs = n, at = at, refused = no} end)()")


class TrainerAsksTests(Base):
    """DATA-13b (12-09, Lenna Mendwell at Tailoring 68: "there is no heavy woolen gloves available at the trainer"): the route
    learned Heavy Woolen Gloves at 60 (Forever's recipe list) from Lawrence Schneider, whose list showed it but would not
    teach it. A trainer's own read wins: the skill it asks; one that showed a lesson "unavailable" to a character who had
    the skill and level it asks refuses it, and is passed for it; the learn row names its trainer."""
    start = None

    def setUp(self):
        self.s = self.make(files=list(FILES), start=None)
        self.s.run(RECIPES)
        # a second trainer beside Rogvar teaching the same lessons
        self.s.run("NS.GuideData.trainers[1389] = {'Alchemy', 13}; NS.GuideData.npcs[1389] = {'Kendra', 'A', 1, 50, 52}")
        self.s.run(ITEMS)
        self.s.run(SETUP)
        self.s.run(WINDOW)
        self.s.run("fake.skillLines = {{'Alchemy', 60, 75}}; fake.craft.prof.skill = 60")
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        self.open_window()
        self.level()

    def read(self, npc, name, category, skill):
        self.s.run("fake.openTrainer(%d, '%s', {{'Lesser Healing Potion', '%s', 0, 150, %d, 'Alchemy'}, tradeskill = true})"
                   % (npc, name, category, skill))
        self.s.advance(2)
        self.s.frame(3)

    def push(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(3)

    def learn_step(self):
        for st in self.s.pyev("NS.ask('Crafting', 'steps')") or []:
            if st['key'] == 'learn:Alchemy:Lesser Healing Potion':
                return st
        return None

    def test_the_skill_the_trainer_asks_wins_over_the_list(self):
        self.read(1386, 'Rogvar', 'unavailable', 70)              # Forever's list says 55; Rogvar asks 70
        got = self.s.pyev(TEACHERS)
        # DATA-13: the trainer seen first, at what Rogvar asks, never the list's 55; DATA-13a: Kendra, never read, is
        # not named beside the trainer seen teaching it
        self.assertEqual((sorted(got['npcs']), got['at']), ([1386], 70))
        self.assertFalse(got.get('refused'))                       # asking more is no refusal
        self.read(1389, 'Kendra', 'available', 60)                # Kendra's own read asks less: hers wins
        got = self.s.pyev(TEACHERS)
        self.assertEqual((got['npcs'], got['at']), ([1389], 60))
        self.read(1389, 'Kendra', 'unavailable', 70)
        lesson = [l for l in self.s.pyev("NS.ask('Craft routes', 'routes')")[ME + '|Alchemy']['learns']
                  if l['name'] == 'Lesser Healing Potion']
        self.assertTrue(lesson and lesson[0]['at'] >= 70, lesson)  # the route learns it where the trainers teach it

    def test_a_trainer_that_refused_it_is_passed_and_the_row_names_the_other(self):
        self.read(1386, 'Rogvar', 'unavailable', 55)              # he has 60, it asks 55, and shows it unavailable
        got = self.s.pyev(TEACHERS)
        self.assertEqual((got['npcs'], got['at'], got['refused']), ([1389], 55, [1386]))
        self.push()
        st = self.learn_step()
        self.assertTrue(st, self.s.pyev("NS.ask('Crafting', 'steps')"))
        self.assertTrue(st['words'].endswith(' · Kendra'), st['words'])
        self.assertEqual(st['place']['npc'], 1389)
        self.assertIsNone(st.get('wait'))
        # his press at Rogvar says what Rogvar's list shows
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'learn:Alchemy:Lesser Healing Potion')")
        self.assertTrue(self.chat('Rogvar: Lesser Healing Potion shows unavailable (it asks Alchemy 55)'),
                        self.s.pyev('fake.chat'))

    def test_a_lesson_every_trainer_refused_leaves_the_route(self):
        self.read(1386, 'Rogvar', 'unavailable', 55)
        self.read(1389, 'Kendra', 'unavailable', 55)
        got = self.s.pyev(TEACHERS)
        self.assertEqual((got['npcs'], sorted(got['refused'])), ([], [1386, 1389]))
        names = [l['name'] for l in self.s.pyev("NS.ask('Craft routes', 'routes')")[ME + '|Alchemy']['learns']]
        self.assertNotIn('Lesser Healing Potion', names)

    def test_another_characters_read_refuses_nothing_for_him(self):
        self.read(1386, 'Rogvar', 'unavailable', 55)
        self.s.run("local t = NS.saved.db().modules.Professions.account.trainers[1386]; t.by = 'Someone Else-R'")
        self.s.run("NS.bus.publish('Professions.trainer', 1386)")
        got = self.s.pyev(TEACHERS)
        self.assertEqual(sorted(got['npcs']), [1386])                  # seen teaching it (DATA-13a), refusing nothing
        self.assertFalse(got.get('refused'))

    def test_a_trainer_seen_teaching_it_is_named_never_one_whose_list_never_opened(self):
        # DATA-13a (12-09, Lenna: "Georgio Bolero you want her to talk to him and she cant' talk to him yet either")
        got = self.s.pyev(TEACHERS)
        self.assertEqual(sorted(got['npcs']), [1386, 1389])              # none read: the guide's
        self.read(1389, 'Kendra', 'available', 55)
        got = self.s.pyev(TEACHERS)
        self.assertEqual((got['npcs'], got['at']), ([1389], 55))

    def test_a_trainer_whose_window_shows_nothing_is_passed_until_the_cap_rises(self):
        # DATA-13a (11-17, 12-09: Georgio Bolero, "You'll need more training before I can share my knowledge with you")
        self.s.run("fake.openTrainer(1386, 'Rogvar', {})")             # an empty window: no list, no tradeskill word
        self.s.advance(2)
        self.s.frame(3)
        r = self.s.pyev("NS.ask('Professions', 'refused')")
        self.assertEqual(r[1386][ME]['prof'], 'Alchemy')
        self.assertEqual(r[1386][ME]['max'], 75)
        self.assertTrue(self.chat('Rogvar will not teach you Alchemy yet'), self.s.pyev('fake.chat'))
        self.s.run('fake.closeTrainer()')
        got = self.s.pyev(TEACHERS)
        self.assertEqual(got['npcs'], [1389])
        self.s.run("fake.skillLines = {{'Alchemy', 60, 150}}; fake.craft.prof.max = 150")   # the cap rises
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)
        self.s.frame(3)
        got = self.s.pyev(TEACHERS)
        self.assertEqual(sorted(got['npcs']), [1386, 1389])
        self.read(1386, 'Rogvar', 'available', 55)                    # a list shown again clears it
        self.assertNotIn(1386, self.s.pyev("NS.ask('Professions', 'refused')") or {})

    def test_the_read_and_its_asks_are_in_the_debug(self):
        self.read(1386, 'Rogvar', 'unavailable', 70)
        line = self.s.pyev("NS.ask('Professions', 'debug')")['trainers']['1386']
        self.assertIn('Rogvar', line)
        self.assertIn('Lesser Healing Potion 70/-', line)
        self.assertIn('Alchemy 60', line)


STUB_NO_POSITION = ("for m in NS.each() do if m.name == 'Travel' then m.answers['here'] = function() return nil end; "
                    "m.answers['yards'] = function() return nil end end end")


BLOCKED = "NS.saved.db().modules.Professions.account.lessonBuyBlocked = 1"


class LearnHereTests(Base):
    """TRAIN-05b (12-09, Lenna at Stormwind's tailoring trainers: "why can't the todo learn the recipes you want her to
    learn when the tailoring vendor / trainer list is open?"): at an open profession trainer the first row names every
    lesson the route wants that its list shows available, and what to click; the game buys only on its own Train button.
    PROF-29c: before Travel knows where he stands, the nearest trainer is the game's own position's."""
    start = None
    setUp = TrainerAsksTests.setUp
    read = TrainerAsksTests.read
    push = TrainerAsksTests.push
    learn_step = TrainerAsksTests.learn_step

    def steps(self):
        return self.s.pyev("NS.ask('Crafting', 'steps')") or []

    def trains(self):
        return [a[1] for a in self.s.pyev('fake.acts') or [] if a[0] == 'train']

    def test_the_open_trainer_learns_what_the_route_wants_on_his_press(self):
        # TRAIN-05c (12-09: "it used to be able to train at professions trainers ... you hit the todo and it learns")
        self.push()
        self.read(1389, 'Kendra', 'available', 60)
        st = self.steps()[0]
        self.assertEqual(st['key'], 'learnHere')
        self.assertTrue(st['words'].startswith('Learn 1 lesson here ('), st['words'])
        self.assertIn('TRAIN-05c', st['why'])
        self.assertEqual(sum(1 for x in self.steps() if x['key'] == 'learnHere'), 1)   # the plan's own list is not grown
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'learnHere')")
        self.assertEqual(self.trains(), ['Lesser Healing Potion'])
        self.assertTrue(self.chat('Learned here: Lesser Healing Potion'), self.s.pyev('fake.chat'))

    def test_a_block_by_the_game_is_kept_and_the_row_names_what_to_click(self):
        # TRAIN-05c: Forever refusing the addon's buy (Q-SPELL-06a, as at his pet trainer on 12-01)
        self.s.run("BuyTrainerService = function(i) fake.fire('ADDON_ACTION_FORBIDDEN', 'ForeverSquire', 'f()') end")
        self.push()
        self.read(1389, 'Kendra', 'available', 60)
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'learnHere')")
        self.assertTrue(self.chat("click Lesser Healing Potion in the trainer's list, then Train"), self.s.pyev('fake.chat'))
        self.assertTrue(self.s.pyev("NS.ask('Professions', 'lessonBuyBlocked')"))
        self.s.run("NS.bus.publish('Professions.trainer', 1389)")
        self.s.advance(1)
        self.s.frame(3)
        st = self.steps()[0]
        self.assertEqual(st['words'], 'Learn 1 lesson: click Lesser Healing Potion, then Train')   # TRAIN-05b
        self.assertIn('TRAIN-05a', st['why'])

    def test_a_lesson_the_list_shows_unavailable_is_no_learn_here_row(self):
        self.push()
        self.read(1389, 'Kendra', 'unavailable', 70)
        self.assertNotIn('learnHere', [x['key'] for x in self.steps()])

    def test_his_test_switch_presses_the_trainers_own_train_button(self):
        self.s.run(BLOCKED)                                                      # TRAIN-05c: once the game blocked it
        self.s.run("NS.setSetting('Training', 'trainButton', true)")
        self.s.run("ClassTrainerTrainButton = {IsShown = function() return true end}; "
                   "GetTrainerSelectionIndex = function() return 1 end")
        self.push()
        self.read(1389, 'Kendra', 'available', 60)
        st = self.steps()[0]
        self.assertTrue(st['words'].startswith('Learn Lesser Healing Potion · the Train button ('), st['words'])
        self.assertEqual(st['act'], {'type': 'macro', 'macrotext': '/click ClassTrainerTrainButton'})
        self.s.run("GetTrainerSelectionIndex = function() return 2 end")       # nothing wanted selected
        self.s.fire('TRAINER_UPDATE')
        self.s.advance(1)
        self.s.frame(3)
        st = self.steps()[0]
        self.assertNotIn('act', st)
        self.assertEqual(st['words'], 'Learn 1 lesson: click Lesser Healing Potion, then Train')

    def test_before_travel_knows_where_he_stands_the_game_position_picks_the_trainer(self):
        # PROF-29c (12-09, Lenna just logged in, in Stormwind: the learn row pointed at Ironforge's trainer for a minute)
        self.s.run("NS.GuideData.npcs[1386][4], NS.GuideData.npcs[1386][5] = 10, 10")    # Rogvar far off
        self.read(1389, 'Kendra', 'available', 60)
        self.s.run('fake.closeTrainer()')
        self.push()
        self.s.run(STUB_NO_POSITION)
        self.s.run("NS.bus.publish('Professions.read', nil)")
        st = self.learn_step()
        self.assertTrue(st, self.steps())
        self.assertEqual(st['place']['npc'], 1389)


if __name__ == '__main__':
    unittest.main()
