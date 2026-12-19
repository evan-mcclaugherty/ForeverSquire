"""The crafting chain (squire/spec/crafting.md): the crafter's own part crafts (PROF-20a), parts other characters make at
this visit's count (PROF-23), tools found or bought (PROF-51, 54), the open window first (PROF-36), whole crafts paid by
Gold (MONEY-24, 24a), push materials mailed whatever their stamp (MAIL-03), vendor flips (AH-61) and crafts to sell
(PROF-42, 43) asking Gold by value (Gold B)."""
import unittest

from harness import SquireCase
from test_crafting import FILES, ME, HELPER, MARKET, RECIPES, ITEMS, WINDOW, SETUP, WANTER

# An Engineering chain: Bronze Gadget (for skill) takes 2 Bronze Bar; Bronze Bar (no skill: grey from the start) is
# made from a Copper Bar and a Tin Bar; Bronze Widget, a trainer's at 40, takes 3 Bronze Bar.
ENG = """NS.RecipeData = {stamp = 'chain', profs = {Engineering = {
  {s = 3001, i = 900, n = 'Bronze Gadget', req = 1, y = 60, g = 70, gr = 80, start = true, r = {{901, 2, 'Bronze Bar'}}},
  {s = 3002, i = 901, n = 'Bronze Bar', req = 1, y = 1, g = 1, gr = 1,
   r = {{902, 1, 'Copper Bar'}, {903, 1, 'Tin Bar'}}},
  {s = 3003, i = 904, n = 'Bronze Widget', req = 40, y = 100, g = 110, gr = 120, r = {{901, 3, 'Bronze Bar'}}}}}}
NS.GuideData = {zones = {{'Stormwind City', 1453}}, npcs = {[1387] = {'Vendy', 'A', 1, 52, 50},
  [1388] = {'Banker', 'A', 1, 51, 50}, [1389] = {'Engy', 'A', 1, 50, 52}}, vendors = {[1387] = {6219}},
  prices = {[6219] = {1000, 1}}, trainers = {[1389] = {'Engineering', 14}},
  lessons = {[14] = {{'Bronze Widget', 100, 40, 1, 904}}},
  places = {bank = {1388}, mailbox = {{1, 51, 51, 'A'}}}}
NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['""" + MARKET + """'] = {}}}"""
ENG_ITEMS = ("fake.items[900] = {'Bronze Gadget', 'l', 1, 20, 0, 'Trade Goods', 'Parts', 20, '', 0, 50, 7, 1}; "
             "fake.items[901] = {'Bronze Bar', 'l', 1, 20, 0, 'Trade Goods', 'Metal', 20, '', 0, 20, 7, 7}; "
             "fake.items[902] = {'Copper Bar', 'l', 1, 10, 0, 'Trade Goods', 'Metal', 20, '', 0, 10, 7, 7}; "
             "fake.items[903] = {'Tin Bar', 'l', 1, 10, 0, 'Trade Goods', 'Metal', 20, '', 0, 10, 7, 7}; "
             "fake.items[904] = {'Bronze Widget', 'l', 1, 25, 0, 'Trade Goods', 'Parts', 20, '', 0, 60, 7, 1}; "
             "fake.items[6219] = {'Arclight Spanner', 'l', 1, 1, 0, 'Trade Goods', 'Tools', 1, '', 0, 2, 7, 1}")
ENG_SETUP = ("fake.me.level = 25; fake.me.class = {'Mage', 'MAGE', 8}; fake.skillLines = {{'Engineering', 1, 75}}; "
             "fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.resting = true; fake.bags = {[0] = {size = 16, items = {}}}")


def eng_window(bar=True, tool=None):
    gadget = ("[3001] = {name = 'Bronze Gadget', item = 900, diff = 0, reagents = {{901, 2}}"
              + (f", tools = {{{{'Arclight Spanner', {tool}}}}}" if tool is not None else '') + "}")
    recipes = gadget + (", [3002] = {name = 'Bronze Bar', item = 901, diff = 3, reagents = {{902, 1}, {903, 1}}}" if bar else '')
    ids = '{3001, 3002}' if bar else '{3001}'
    return (f"fake.craft.prof = {{name = 'Engineering', id = 202, skill = 1, max = 75}}; fake.craft.ids = {ids}; "
            f"fake.craft.recipes = {{{recipes}}}")


def helper_saved(bank='', books=''):
    chars = ('["' + HELPER + '"] = {name = "Corwin Idlewood", key = "' + HELPER + '", level = 25, side = "A", money = 50000, '
             'bags = {[0] = {size = 16, items = {}}}, bank = {[-1] = {size = 28, items = {' + bank + '}}}, '
             'skills = {Herbalism = {rank = 100, max = 150}}}')
    prof = (', Professions = {v = 1, account = {}, chars = {["' + HELPER + '"] = {books = {' + books + '}}}}') if books else ''
    return '{modules = {Characters = {v = 1, account = {}, chars = {' + chars + '}}' + prof + '}}'


BAR_BOOK = ("Engineering = {[3002] = {name = 'Bronze Bar', item = '901', learned = true, "
            "reagents = {{item = '902', count = 1}, {item = '903', count = 1}}}, _skill = 0, _max = 0}")


class ChainBase(SquireCase):
    saved = None
    window = staticmethod(lambda: eng_window())
    bags = "{}"
    start = None                        # MODE-01: on the switch, so the crafter follows Crafting Mode

    def setUp(self):
        self.s = self.make(files=list(FILES), saved=self.saved, start=self.start)
        self.s.run(getattr(self, 'eng', ENG))
        self.s.run(ENG_ITEMS)
        self.s.run(ENG_SETUP)
        if getattr(self, 'extra_lua', None):
            self.s.run(self.extra_lua)
        self.s.run(f'fake.bags[0].items = {self.bags}')
        self.s.run(self.window())
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        self.s.run('fake.openCraft()')
        self.s.advance(1.6)
        self.s.frame(2)
        self.s.run("NS.setSetting('Craft routes', 'levelEngineering', true)")
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)

    def steps(self):
        return self.s.pyev("NS.ask('Crafting', 'steps')") or []

    def jobs(self):
        return self.s.pyev(f"NS.ask('Job board', 'jobs', '{HELPER}')") or []


class OwnPartCraftTests(ChainBase):
    """PROF-20a: Copper Bars for Bronze Bars only as far as the craft they are for is made this visit."""
    saved = helper_saved(bank='[1] = {item = "903", count = 20}')
    bags = "{[1] = {id = 902, count = 10}, [2] = {id = 903, count = 3}}"

    def test_the_part_craft_is_a_step_before_its_craft_at_this_visits_count(self):
        steps = self.steps()
        words = [s['words'] for s in steps]
        bar = [i for i, w in enumerate(words) if 'Bronze Bar' in w]
        gadget = [i for i, w in enumerate(words) if 'Bronze Gadget' in w]
        self.assertTrue(bar and gadget, words)
        self.assertLess(bar[0], gadget[0])                                # PROF-52b: the part's craft first
        # JOURNEY-06i (11-29): in the whole push the part is one step for every craft that uses it, made first, as far
        # as its own parts go: 3 Tin Bars make 3 Bronze Bars
        self.assertEqual(steps[bar[0]]['req']['count'], 3)
        self.assertIn('JOURNEY-06i', steps[bar[0]]['why'])
        self.assertEqual(len([s for s in steps if 'Bronze Bar' in s['words']]), 1)

    def test_no_part_craft_while_its_craft_cannot_be_made(self):
        # his partner's 11-22 forge trip: no Tin at all, no Bronze Bars to make
        self.s.run('fake.bags[0].items[2] = nil')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(2)
        self.s.frame(3)
        words = [s['words'] for s in self.steps()]
        self.assertFalse([w for w in words if 'Bronze Bar' in w], words)
        self.assertTrue([w for w in words if 'Bronze Gadget' in w], words)


class HelperPartTests(ChainBase):
    """PROF-23, PROF-20a: a part another character makes is asked of it at this visit's count, not the route's."""
    saved = helper_saved(books=BAR_BOOK)
    window = staticmethod(lambda: eng_window(bar=False))
    bags = "{[1] = {id = 902, count = 10}, [2] = {id = 903, count = 10}}"

    def test_the_helper_makes_this_visits_bars(self):
        steps = self.steps()
        gadget = [s for s in steps if 'Bronze Gadget' in s['words']]
        self.assertTrue(gadget, [s['words'] for s in steps])
        n = gadget[0]['req']['count']
        make = [j for j in self.jobs() if j['kind'] == 'make']
        self.assertEqual(len(make), 1)
        # JOURNEY-06g (11-29: "get all the materials, and then craft it all at the forge in one go"): the helper's
        # job is the push's to its mark, one smelting, not the first craft's
        self.assertGreater(make[0]['count'], 2 * n)
        self.assertIn('Bronze Widget', make[0]['why'])


    def test_only_what_one_can_make_something_of_goes_to_it(self):                    # MAIL-31 (11-29)
        usable = lambda who, item: self.s.pyev(f"NS.ask('Craft routes', 'usable', '{who}', '{item}')")
        self.assertTrue(usable(ME, '901'))                                         # his Gadget takes Bronze Bars
        self.assertFalse(usable(ME, '903'))                                        # Tin Bar: only the maker smelts it
        self.assertTrue(usable(HELPER, '903'))                                     # the maker's own recipe takes it
        mine = self.s.pyev(f"NS.ask('Job board', 'jobs', '{HELPER}')") or []
        self.assertFalse([j for j in mine if j['kind'] == 'mail' and j['to'] == ME and j['item'] in ('902', '903')])

    def test_the_crafter_sends_the_maker_its_parts_first(self):
        # JOURNEY-07b (11-29: Idlewood was to smelt Bronze Bars while every ore sat on Tidwell, who mailed none: a loop)
        n = [j for j in self.jobs() if j['kind'] == 'make'][0]['count']
        mine = self.s.pyev(f"NS.ask('Job board', 'jobs', '{ME}')") or []
        sends = {j['item']: j for j in mine if j['kind'] == 'mail'}
        self.assertEqual(sorted(sends), ['902', '903'])                   # Copper Bar and Tin Bar, to the maker
        self.assertEqual(sends['902']['to'], HELPER)
        self.assertEqual(sends['902']['count'], min(n, 10))                # all he holds, at most the need
        helpers = [s for s in self.steps() if s['key'] == 'helpers'][0]
        self.assertIn('After what you can do here', helpers['wait'])        # the sends first, then the helper
        rows = [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") or []]
        self.assertTrue(any(w.startswith('Mail ') and 'Copper Bar' in w for w in rows), rows)


class HelperBankTests(ChainBase):
    """JOURNEY-07d (11-29: "had me login to idlewood for nothing", Idlewood's 42 Copper Ore and 42 Tin Bar in its bank):
    a maker's parts in its bank come out for its job, and the tour names only a helper that can do one."""
    saved = helper_saved(bank='[1] = {item = "902", count = 20}, [2] = {item = "903", count = 20}', books=BAR_BOOK)
    window = staticmethod(lambda: eng_window(bar=False))

    def test_the_helper_is_named_and_its_bank_gives_the_parts(self):
        tour = [s for s in self.steps() if s['key'] == 'helpers']
        self.assertTrue(tour and 'log into Corwin Idlewood' in tour[0]['words'], [s['words'] for s in self.steps()])
        make = [j for j in self.jobs() if j['kind'] == 'make'][0]
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)                 # logging into the helper
        h.run(ENG); h.run(ENG_ITEMS)
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.pos = {map = 1453, x = 0.5, y = 0.5}; "
              "fake.bags = {[0] = {size = 16, items = {}}}")
        h.login()
        h.advance(4)
        h.frame(3)
        stock = {e['item']: e for e in h.pyev("NS.ask('Job board', 'stock')") or []}
        self.assertEqual(stock['902']['bags'], make['count'])                     # out of its bank, kept in its bags
        self.assertEqual(stock['903']['get'], ['bank'])
        takes = {t['item']: t['count'] for t in h.pyev("(function() for m in NS.each() do if m.name == 'Bank' then "
                                                        "return m.takes() end end end)()") or []}
        self.assertEqual(takes.get('902'), min(20, make['count']))
        steps = [s['words'] for s in h.pyev("NS.ask('Crafting', 'steps')") or []]
        self.assertFalse([w for w in steps if w.startswith('Done:') or w.startswith('Next:')], steps)   # work here first
        rows = [r['words'] for r in h.pyev("(NS.ask('Director', 'list'))") or []]
        self.assertTrue(any(w.startswith('Bank: take') for w in rows), rows)
        self.assertEqual(h.pyev('NS.errors') or [], [])


# The Gadget with a vendor part too (Weak Flux, 905, sold by Vendy), its bars made by the helper.
FLUX_ENG = (ENG.replace("r = {{901, 2, 'Bronze Bar'}}}", "r = {{901, 2, 'Bronze Bar'}, {905, 1, 'Weak Flux'}}}", 1)
            .replace("vendors = {[1387] = {6219}}", "vendors = {[1387] = {6219, 905}}")
            .replace("prices = {[6219] = {1000, 1}}", "prices = {[6219] = {1000, 1}, [905] = {10, 1}}"))


class WaitForMakerTests(ChainBase):
    """JOURNEY-07e (11-29: "log back into tidwell and it has me repeat the same thing i just did, bank, buy flux, then log
    into idlewood"): a craft whose part another of ours makes fetches and buys its other parts only for the crafts its
    held or coming parts allow; what the bags hold for it stays there."""
    saved = helper_saved(bank='[1] = {item = "902", count = 20}, [2] = {item = "903", count = 20}', books=BAR_BOOK)
    eng = FLUX_ENG
    window = staticmethod(lambda: eng_window(bar=False).replace("reagents = {{901, 2}}", "reagents = {{901, 2}, {905, 1}}"))
    extra_lua = "fake.items[905] = {'Weak Flux', 'l', 1, 5, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}"
    bags = "{[1] = {id = 905, count = 3}}"

    def flux(self):
        return [e for e in self.s.pyev("NS.ask('Crafting', 'stock')") or [] if e['item'] == '905']

    def test_no_bars_here_no_flux_bought_and_the_held_flux_stays(self):
        gadget = [s for s in self.steps() if 'Bronze Gadget' in s['words']][0]
        self.assertEqual(gadget['wait'], 'Waits for Bronze Bar from Corwin Idlewood (JOURNEY-07e)')
        flux = self.flux()
        self.assertFalse([e for e in flux if 'vendor' in e['get'] or 'bank' in e['get']], flux)    # nothing fetched
        self.assertEqual([e['bags'] for e in flux], [3])                                         # the 3 held stay
        self.assertIn('kept in the bags while Bronze Bar comes from Corwin Idlewood', flux[0]['why'])
        tour = [s for s in self.steps() if s['key'] == 'helpers']
        self.assertTrue(tour and 'log into Corwin Idlewood' in tour[0]['words'])

    def test_once_the_bars_come_the_flux_is_bought_for_them(self):
        self.s.run("fake.bags[0].items[2] = {id = 901, count = 6}")                  # 6 bars: 3 Gadgets
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(3)
        self.s.frame(3)
        vendor = [e for e in self.flux() if 'vendor' in e['get']]
        self.assertTrue(vendor, self.flux())
        self.assertGreaterEqual(vendor[0]['bags'], 3)


FORGE_ENG = (ENG.replace("[1389] = {'Engy', 'A', 1, 50, 52}}", "[1389] = {'Engy', 'A', 1, 50, 52}, [1390] = {'Smithy', 'A', 1, 70, 70}}")
             .replace("trainers = {[1389] = {'Engineering', 14}}", "trainers = {[1389] = {'Engineering', 14}, [1390] = {'Blacksmithing', 15}}")
             .replace("lessons = {[14] =", "lessons = {[15] = {}, [14] ="))
FORGE_BOOK = BAR_BOOK.replace("learned = true,", "learned = true, station = 'Forge',")


class HelperForgeTests(ChainBase):
    """PROF-33, PROF-33c (11-29: Idlewood's smelting greyed "Make it at the forge" with nowhere to go, then "Done: log
    back into Corwin Tidwell"): a helper's part made at a forge is a trip to the blacksmith trainer's, never "Done"."""
    saved = helper_saved(books=FORGE_BOOK)
    eng = FORGE_ENG
    window = staticmethod(lambda: eng_window(bar=False))
    bags = "{[1] = {id = 902, count = 10}, [2] = {id = 903, count = 10}}"

    def test_the_forge_job_goes_to_the_forge(self):
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)
        h.run(FORGE_ENG); h.run(ENG_ITEMS)
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.pos = {map = 1453, x = 0.5, y = 0.5}; "
              "fake.bags = {[0] = {size = 16, items = {[1] = {id = 902, count = 10}, [2] = {id = 903, count = 10}}}}")
        h.login()
        h.advance(4)
        h.frame(3)
        steps = h.pyev("NS.ask('Crafting', 'steps')") or []
        make = [s for s in steps if s.get('place') and s['place'].get('name') == 'Smithy']
        self.assertTrue(make, steps)
        self.assertEqual(make[0]['words'], 'Go to Smithy: Bronze Bar for Corwin Sparkwright')
        self.assertIsNone(make[0].get('wait'))
        self.assertFalse([s for s in steps if str(s['words']).startswith('Done:')], [s['words'] for s in steps])
        # his case: the window opened away from the forge (the game says the Forge is not met): still the trip
        h.run("fake.craft.prof = {name = 'Engineering', id = 202, skill = 1, max = 75}; fake.craft.ids = {3002}; "
              "fake.craft.recipes = {[3002] = {name = 'Bronze Bar', item = 901, diff = 3, reagents = {{902, 1}, {903, 1}}, "
              "stations = {{'Forge', false}}}}; fake.openCraft()")
        h.advance(2)
        h.frame(3)
        steps = h.pyev("NS.ask('Crafting', 'steps')") or []
        self.assertTrue([s for s in steps if s['words'] == 'Go to Smithy: Bronze Bar for Corwin Sparkwright'], [s['words'] for s in steps])
        self.assertFalse([s for s in steps if str(s['words']).startswith('Done:')], [s['words'] for s in steps])
        self.assertEqual(h.pyev('NS.errors') or [], [])


# Flux sold by Vendy (near him) and by Forgey, beside Smithy the blacksmith trainer, where the Gadget's anvil stands.
FORGE_FLUX_ENG = (FLUX_ENG.replace("[1389] = {'Engy', 'A', 1, 50, 52}}",
                                   "[1389] = {'Engy', 'A', 1, 50, 52}, [1390] = {'Smithy', 'A', 1, 70, 70}, "
                                   "[1391] = {'Forgey', 'A', 1, 70.5, 70}}")
                  .replace("trainers = {[1389] = {'Engineering', 14}}", "trainers = {[1389] = {'Engineering', 14}, [1390] = {'Blacksmithing', 15}}")
                  .replace("lessons = {[14] =", "lessons = {[15] = {}, [14] =")
                  .replace("vendors = {[1387] = {6219, 905}}", "vendors = {[1387] = {6219, 905}, [1391] = {905}}"))


class ForgeVendorTests(ChainBase):
    """PROF-40a (11-29: "if we are going to the forge and need blacksmithing supplies prefer to buy them from Thurgrum
    Deepforge in ironforge"): a craft's vendor part comes from the vendor nearest where the craft is made."""
    saved = helper_saved(books=BAR_BOOK)
    eng = FORGE_FLUX_ENG
    window = staticmethod(lambda: eng_window(bar=False).replace(
        "reagents = {{901, 2}}", "reagents = {{901, 2}, {905, 1}}, stations = {{'Anvil', false}}"))
    extra_lua = "fake.items[905] = {'Weak Flux', 'l', 1, 5, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}"
    bags = "{[1] = {id = 901, count = 6}}"

    def test_the_flux_comes_from_the_vendor_by_the_anvil(self):
        if self.s.ev('fake.closeCraft ~= nil'):
            self.s.run('fake.closeCraft()')                                       # away from the anvil, the window shut
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(3)
        self.s.frame(3)
        flux = [e for e in self.s.pyev("NS.ask('Crafting', 'stock')") or [] if e['item'] == '905' and 'vendor' in e['get']]
        self.assertTrue(flux and flux[0].get('near'), self.s.pyev("NS.ask('Crafting', 'stock')"))
        self.assertEqual(flux[0]['near']['name'], 'Smithy')
        shop = None
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Vendor' and n['key'] == 'shop':
                shop = n['need']
        self.assertIsNotNone(shop)
        self.assertIn('Forgey', shop['words'])                                     # not Vendy, nearer to him
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class SmallTopUpTests(ChainBase):
    """JOURNEY-07f (11-29: "2. yes" to buying small top-ups at the house): what a helper would make for this visit is
    bought at the house when that costs less than a login there and back; a bigger job is still the helper's."""
    saved = helper_saved(bank='[1] = {item = "902", count = 400}, [2] = {item = "903", count = 400}', books=BAR_BOOK)
    window = staticmethod(lambda: eng_window(bar=False))
    extra_lua = "NS.PriceData.markets['%s']['901'] = {%d, %d, 500}"                # Bronze Bar's house price
    price = 100
    bags = "{[1] = {id = 901, count = 300}}"                                     # most of the push's bars held

    def setUp(self):
        self.extra_lua = SmallTopUpTests.extra_lua % (MARKET, self.price, self.price)
        super().setUp()

    def test_a_few_bars_are_bought_at_the_house_and_no_login(self):
        self.assertEqual([j for j in self.jobs() if j['kind'] == 'make'], [])           # nothing for the helper to make
        buys = {b['item']: b for b in self.s.pyev("NS.ask('Crafting', 'houseBuys')") or []}
        self.assertIn('901', buys)                                                      # the bars at the house
        gadget = [s for s in self.steps() if 'Bronze Gadget' in s['words']][0]
        self.assertIn('bought at the house: less than a login', gadget['why'])
        self.assertFalse([s for s in self.steps() if 'log into' in s['words']])


    def test_a_helper_with_only_a_small_job_is_no_login(self):
        board = "NS.saved.db().modules['Job board'].account.jobs.by['%s'] = {{kind = 'mail', item = '901', count = %d, bags = %d, bank = 0, to = '%s', why = 't'}}"
        self.s.run(board % (HELPER, 2, 2, ME))                                       # 2 bars, 2s: under a login's worth
        self.assertNotIn(HELPER, self.s.pyev("NS.ask('Job board', 'counts')") or {})
        self.s.run(board % (HELPER, 2000, 2000, ME))                                 # 2000 bars: worth the login
        self.assertIn(HELPER, self.s.pyev("NS.ask('Job board', 'counts')") or {})


class DearTopUpTests(SmallTopUpTests):
    price = 50000                                                                    # 5g a bar: a login is worth it
    bags = "{[1] = {id = 901, count = 1}}"

    def test_a_few_bars_are_bought_at_the_house_and_no_login(self):
        pass

    def test_a_helper_with_only_a_small_job_is_no_login(self):
        pass                                                                         # 2 bars at 5g are worth a login

    def test_a_dear_top_up_is_still_the_helpers(self):
        self.assertTrue([j for j in self.jobs() if j['kind'] == 'make'])
        self.assertFalse([b for b in self.s.pyev("NS.ask('Crafting', 'houseBuys')") or [] if b['item'] == '901'])


class HelperStuckTests(ChainBase):
    """JOURNEY-07d, 07g: what a helper's job lacks and nobody holds, the helper buys at the house, with the crafter's
    gold when its own purse is short."""
    saved = helper_saved(books=BAR_BOOK)
    window = staticmethod(lambda: eng_window(bar=False))
    bags = "{[1] = {id = 902, count = 10}}"                                # Copper Bars, and no Tin Bar anywhere
    extra_lua = "NS.PriceData.markets['%s']['903'] = {30, 30, 500}" % MARKET  # Tin Bar has a price, nobody holds one

    def test_the_maker_buys_what_nobody_holds_and_the_crafter_pays(self):          # JOURNEY-07g (11-29)
        # "if its cheaper to buy the ore then send the money to idlewood instead of buying the ore on tidwell, have him
        # smelt it then send it"
        self.assertTrue([j for j in self.jobs() if j['kind'] == 'make'])
        buy = [j for j in self.jobs() if j['kind'] == 'buy']
        self.assertEqual([j['item'] for j in buy], ['903'])                            # the Tin Bar, bought by the maker
        self.assertIn(HELPER, self.s.pyev("NS.ask('Job board', 'counts')") or {})      # its 500s pay for it: a job
        mine = self.s.pyev(f"NS.ask('Job board', 'jobs', '{ME}')") or []
        self.assertFalse([j for j in mine if j['kind'] == 'gold'])                     # its purse is enough
        self.assertFalse([j for j in mine if j['kind'] == 'buy'])                      # the crafter buys none of it

    def test_on_the_maker_the_buy_is_a_house_trip(self):
        saved = self.s.logout()
        h = self.make(files=list(FILES), saved=saved, start=None)
        h.run(ENG); h.run(ENG_ITEMS)
        h.run(self.extra_lua)
        h.run("NS.GuideData.places.house = {1392}; NS.GuideData.npcs[1392] = {'Auctioneer', 'A', 1, 53, 50}")   # a house
        h.run("fake.last = 'Idlewood'; fake.me.level = 25; fake.me.money = 50000; fake.pos = {map = 1453, x = 0.6, y = 0.6}; "
              "fake.bags = {[0] = {size = 16, items = {}}}")
        h.login()
        h.advance(4)
        h.frame(3)
        wants = h.pyev("NS.ask('Buying', 'wants')") or []
        self.assertTrue([w for w in wants if w['by'] == 'Job board' and w['item'] == '903'], wants)
        house = [n['need'] for n in h.pyev('NS.needs.list()') or [] if n['owner'] == 'Buying' and n['key'] == 'house']
        self.assertTrue(house, [n['owner'] + ':' + n['key'] for n in h.pyev('NS.needs.list()') or []])
        self.assertIn('CITY-21c', house[0]['why'])
        self.assertEqual(h.pyev('NS.errors') or [], [])

    def test_with_an_empty_purse_the_crafter_mails_it_the_gold(self):
        self.s.run("ForeverSquireDB.modules.Characters.chars['%s'].money = 0; NS.bus.publish('Crafting.changed')" % HELPER)
        self.s.advance(2)
        self.s.frame(3)
        mine = self.s.pyev(f"NS.ask('Job board', 'jobs', '{ME}')") or []
        gold = [j for j in mine if j['kind'] == 'gold']
        self.assertTrue(gold, mine)
        self.assertEqual(gold[0]['to'], HELPER)
        self.assertGreater(gold[0]['money'], 0)


class ToolOnHelperTests(ChainBase):
    """PROF-51, PROF-54: a tool another character holds is mailed to the crafter, and the row says where it is."""
    saved = helper_saved(bank='[1] = {item = "6219", count = 1}, [2] = {item = "903", count = 20}')
    bags = "{[1] = {id = 902, count = 10}, [2] = {id = 903, count = 10}}"
    window = staticmethod(lambda: eng_window(tool='false'))

    def test_the_tool_is_mailed_and_the_row_says_where(self):
        mail = [j for j in self.jobs() if j['kind'] == 'mail' and j['item'] == '6219']
        self.assertEqual(len(mail), 1)
        self.assertTrue(mail[0]['tool'])
        self.assertEqual(mail[0]['bank'], 1)
        gadget = [s for s in self.steps() if 'Bronze Gadget' in s['words']][0]
        self.assertEqual(gadget['wait'], 'Arclight Spanner is on Corwin Idlewood: it comes to you by mail (PROF-54)')
        spend = [a['id'] for a in self.s.pyev("NS.ask('Crafting', 'spend')") or []]
        self.assertNotIn('craft:tool:6219', spend)                        # PROF-51: held on the account, never bought


class ToolNobodyHoldsTests(ChainBase):
    """PROF-51: a tool nobody of his holds is bought once, from a vendor, Gold paying."""
    saved = helper_saved(bank='[1] = {item = "903", count = 20}')
    bags = "{[1] = {id = 902, count = 10}, [2] = {id = 903, count = 10}}"
    window = staticmethod(lambda: eng_window(tool='false'))

    def test_the_tool_is_bought(self):
        spend = {a['id']: a for a in self.s.pyev("NS.ask('Crafting', 'spend')") or []}
        self.assertEqual(spend['craft:tool:6219']['cost'], 1000)          # World's own price
        step = [s for s in self.steps() if s['key'] == 'tool:6219']
        self.assertEqual(len(step), 1)
        self.assertEqual(step[0]['words'], 'Buy Arclight Spanner from Vendy (10s)')
        gadget = [s for s in self.steps() if 'Bronze Gadget' in s['words']][0]
        self.assertEqual(gadget['wait'], 'Nobody of yours holds Arclight Spanner: it is bought (PROF-51)')
        route = self.s.pyev(f"NS.ask('Craft routes', 'push', '{ME}')")['crafts'][0]['route']
        self.assertEqual(route['tools']['6219']['how'], 'buy')

    def test_a_tool_in_the_bank_comes_out(self):
        self.s.run("NS.saved.db().modules.Characters.chars['" + ME + "'].bank = "
                   "{[-1] = {size = 28, items = {[1] = {item = '6219', count = 1}}}}")
        self.s.run("NS.bus.publish('Characters.bank')")
        self.s.advance(2)
        self.s.frame(3)
        self.assertEqual(self.s.ev("NS.ask('Professions', 'toolWords', 'Arclight Spanner', 6219)"),
                         'Arclight Spanner is in your bank: the Bank row takes it out (PROF-52)')
        stock = {s['item']: s for s in self.s.pyev("NS.ask('Crafting', 'stock')") or []}
        self.assertEqual(stock['6219']['get'], ['bank'])


class AlchemyBase(SquireCase):
    saved = None
    extra = None
    bags = None
    money = None

    def setUp(self):
        self.s = self.make(files=list(FILES), saved=self.saved)
        self.s.run(RECIPES)
        self.s.run(ITEMS)
        self.s.run(SETUP)
        if self.bags:
            self.s.run(f'fake.bags[0].items = {self.bags}')
        if self.money is not None:
            self.s.run(f'fake.me.money = {self.money}')
        self.s.run(WINDOW)
        if self.extra:
            self.s.module(self.extra)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']
        return None

    def open_window(self):
        self.s.run('fake.openCraft()')
        self.s.advance(1.6)
        self.s.frame(2)

    def start(self):
        self.open_window()
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(2)
        self.s.frame(3)


class WindowFirstTests(AlchemyBase):
    """PROF-36: with a profession window open, its crafts lead the list."""
    extra = WANTER.replace('NS_TEST and NS_TEST.crafts', "{{key = 'mhp', spell = 2330, prof = 'Alchemy', count = 3, "
                           "why = 'for the test', anywhere = true}}")

    def test_its_crafts_lead_while_the_window_is_open(self):
        self.s.run('fake.openCraft(); fake.closeCraft()')
        self.s.advance(1)
        self.assertEqual(self.need('Professions', 'craft:Wanter:mhp')['urgency'], 'soon')
        self.open_window()
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.need('Professions', 'craft:Wanter:mhp')['urgency'], 'now')
        self.s.run('fake.closeCraft()')
        self.s.advance(1)
        self.assertEqual(self.need('Professions', 'craft:Wanter:mhp')['urgency'], 'soon')


class WholeCraftTests(AlchemyBase):
    """MONEY-24: Gold pays a craft's bought parts as one whole; nothing is bought for it before."""
    bags = "{[3] = {id = 3371, count = 20}}"          # vials only: the herbs come from the house
    money = 0

    def craft_ask(self):
        return [a for a in self.s.pyev("NS.ask('Crafting', 'spend')") or [] if a['id'].startswith('craft:make:')]

    def test_unpaid_it_waits_whole_then_buys_whole(self):
        self.start()
        asks = self.craft_ask()
        self.assertGreaterEqual(len(asks), 1)                             # JOURNEY-06g: every craft of the push asks
        step = [s for s in self.s.pyev("NS.ask('Crafting', 'steps')") if s['key'].startswith('make:')][0]
        self.assertIn('Waits for gold', step['wait'])
        self.assertIn('MONEY-24', step['wait'])
        # PROF-08b (11-30 later, Lenna: "if she's broke ... why not in crafting mode say to go farm"): the first row says so
        first = self.s.pyev("NS.ask('Crafting', 'steps')")[0]
        self.assertTrue(first['words'].startswith('Earn ') and first['words'].endswith('for the crafts · Farming'), first)
        self.assertIn('kept back for your next spells', first['why'])
        self.assertEqual(self.s.pyev("NS.ask('Crafting', 'houseBuys')") or [], [])
        self.s.run('fake.earn(%d)' % (asks[0]['cost'] + 10000))
        self.s.advance(1)
        self.s.frame(3)
        buys = {b['item']: b for b in self.s.pyev("NS.ask('Crafting', 'houseBuys')") or []}
        self.assertTrue(buys['2447']['funds'])                            # paid by the craft's own ask
        self.assertTrue(buys['765']['funds'])
        self.assertIn('2447', [w['item'] for w in self.s.pyev("NS.ask('Buying', 'wants')") or []])

    def test_town_sales_count_as_gold(self):
        # MONEY-24a: what this town's vendor will buy counts for the plan
        before = self.s.ev("NS.ask('Gold', 'townSales')")
        self.s.run("fake.items[5000] = {'Broken Fang', 'l', 0, 1, 0, 'Junk', 'Junk', 20, '', 0, 500, 15, 0}; "
                   "fake.bags[0].items[9] = {id = 5000, count = 3}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.assertEqual(self.s.ev("NS.ask('Gold', 'townSales')") - before, 1500)


PUSH_SAVED = ('{modules = {Characters = {v = 1, account = {}, chars = {["' + HELPER + '"] = {name = "Corwin Idlewood", '
              'key = "' + HELPER + '", level = 25, side = "A", money = 50000, bags = {[0] = {size = 16, items = {}}}, '
              'bank = {[-1] = {size = 28, items = {[1] = {item = "765", count = 1}}}}, '
              'skills = {Herbalism = {rank = 100, max = 150}}}}}}}')


class PushMailTests(AlchemyBase):
    """MAIL-03: a push material fills a need: mailed whatever it would sell for."""
    saved = PUSH_SAVED
    bags = "{[3] = {id = 3371, count = 20}}"

    def test_a_cheap_push_material_is_mailed(self):
        self.start()
        mail = [j for j in self.s.pyev(f"NS.ask('Job board', 'jobs', '{HELPER}')") or [] if j['kind'] == 'mail']
        silver = [j for j in mail if j['item'] == '765']
        self.assertEqual(len(silver), 1)                                  # 8c, under the 30c stamp
        self.assertEqual(silver[0]['count'], 1)


SELL_PRICES = ("NS.PriceData = {fields = {'ref', 'low7', 'soldDay', 'sales7', 'soldDays', 'scans', 'listings', 'soldP', "
               "'normal', 'lastday', 'cls'}, markets = {['" + MARKET + "'] = {"
               "['2447'] = {10, 10, 500}, ['765'] = {8, 8, 500}, ['2450'] = {30, 30, 500}, "
               "['118'] = {300, 300, 1000, 20, 4, 12, 5, 250, 300, 300, 0}, "
               "['2589'] = {100, 100, 2000, 30, 5, 15, 6, 100, 100, 100, 7}}}}; "
               "NS.dataStamps = NS.dataStamps or {}; NS.dataStamps['PriceData.lua'] = 'sell test'")


class CraftToSellTests(AlchemyBase):
    """PROF-42, 43, 43a, 41b: a learned recipe whose product his scans saw sell, weighed and made in a city."""

    def setUp(self):
        super().setUp()
        self.s.run(SELL_PRICES)
        # 11-29: every profession levels by default, and a route's materials are never made into something to sell
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', false)")
        self.open_window()
        self.s.run("NS.bus.publish('Professions.read')")
        self.s.advance(4)
        self.s.frame(10)

    def test_the_board_weighs_it_and_the_batch_is_made_in_a_city(self):
        board = self.s.pyev("NS.ask('Crafts to sell', 'board')")
        rows = {r['item']: r for r in board['rows']}
        self.assertIn('118', rows)
        r = rows['118']
        self.assertEqual(r['price'], 250)                                 # the median it sold at, under the usual
        self.assertEqual(r['batch'], 2)                                   # a fifth of 10 a day (PROF-43)
        self.assertEqual(r['best'], 2)                                    # PROF-42a: no offer today, valued at usual
        self.assertIsNone(r['levels'].get(1) if isinstance(r['levels'], dict) else None)   # "Buy all" needs an offer
        self.assertGreaterEqual(r['levels'][2]['profit'], 100)            # at least 1s a craft
        self.assertNotIn('5997', rows)                                    # no sales proof, no row
        self.assertEqual(board['profs']['Alchemy']['item'], '118')        # MONEY-29b: a line a profession
        self.assertIs(board['profs']['Tailoring'], False)
        n = self.need('Professions', 'craft:Crafts to sell:118')          # all held: nothing to pay, made now
        self.assertIsNotNone(n)
        self.assertIn('Minor Healing Potion', n['words'])

    def test_it_waits_while_the_push_runs(self):
        self.s.run("NS.setSetting('Craft routes', 'levelAlchemy', true)")
        self.s.advance(2)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.s.advance(3)
        self.s.frame(5)
        self.assertIn('legacy push', self.s.ev("NS.ask('Crafts to sell', 'board').waits"))   # PROF-41b
        self.assertEqual(self.s.pyev("NS.ask('Crafts to sell', 'crafts')") or [], [])

    def test_no_count_of_scans_behind_its_price(self):                                    # AH-59d (12-04)
        self.s.run("NS.PriceData.markets['" + MARKET + "']['118'][6] = 3")               # 3 scans; the sales proof stands
        got = self.s.pyev("{(function() for m in NS.each() do if m.name == 'Crafts to sell' then "
                          "return m.product('118') end end end)()}")
        self.assertEqual(got, [250, 10])


VENDOR_SAVED = ('{modules = {World = {v = 1, account = {met = {sells = {["2589"] = {v = {1387}}}, '
                'vendor = {[1387] = {v = {name = "Vendy", place = {map = 1453, x = 0.52, y = 0.5}, '
                'items = {["2589"] = {price = 20}}}}}}}}}}')


class VendorFlipTests(AlchemyBase):
    """AH-61, 61a: vendor stock his scans saw sell well over the vendor's price, asked of Gold by value."""
    saved = VENDOR_SAVED

    def setUp(self):
        super().setUp()
        self.s.run("fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}")
        self.s.run(SELL_PRICES)
        # AH-60a (12-04): a measured 6s an hour, so 5 minutes of it (50c) stays under AH-60's own 1s bar
        self.s.run("NS.test = NS.test or {}; NS.test.patch = {['Gold.rate'] = function() return 600 end}; "
                   "local real = NS.ask; NS.ask = function(m, a, x, ...) "
                   "local p = NS.test.patch and NS.test.patch[m .. '.' .. a]; "
                   "if p then local v = p(x, ...); if v ~= nil then return v end end "
                   "return real(m, a, x, ...) end")
        # the mechanics under AH-60's old 1s floor; AH-60b's 1g (12-09) below and in test_flips
        self.s.run("for m in NS.each() do if m.name == 'Flips' then FLIPS = m; m.MIN_TRADE = 100 end end")
        for _ in range(3):                                                # the Prices index, then the feed's pass
            self.s.run("NS.ask('Flips', 'vendorFlips')")
            self.s.frame(5)
            self.s.advance(0.5)

    def test_a_vendor_flip_is_found_and_asks_gold(self):
        flips = self.s.pyev("NS.ask('Flips', 'vendorFlips')") or []
        f = [x for x in flips if x['item'] == '2589']
        self.assertEqual(len(f), 1)
        self.assertEqual(f[0]['unit'], 20)
        self.assertEqual(f[0]['count'], 2)                                # a tenth of 20 a day
        self.assertEqual(f[0]['vendorName'], 'Vendy')
        spend = [a for a in self.s.pyev("NS.ask('Flips', 'spend')") or [] if a['id'] == 'vflip:2589']
        self.assertEqual(spend[0]['cost'], 40)

    def test_a_resale_for_copper_or_silver_is_none(self):                              # AH-60b (12-09)
        self.s.run("FLIPS.MIN_TRADE = 10000")
        flips = self.s.pyev("FLIPS.vendorFlips()") or []                 # 2 Linen Cloth at 20c, resold for 1s: 1s
        self.assertEqual([x for x in flips if x['item'] == '2589'], [])

    def test_what_the_vendor_sold_is_flip_stock(self):
        self.s.run("NS.bus.publish('Vendor.bought', 2589, 2, 40, 'Flips')")
        self.assertTrue(self.s.ev("NS.ask('Flips', 'holds', '2589')"))
        self.assertEqual(self.s.ev("NS.ask('Flips', 'cost', '2589')"), 20)    # AH-62: never sold under it


if __name__ == '__main__':
    unittest.main()
