"""Crafted gear (squire/spec/gear.md, "Crafted gear"): what our crafters make weighed against the house (GEAR-24..26, 30),
its parts kept from the skill routes (PROF-11), recipes learned first (PROF-13), leveling toward a piece (PROF-12), the
house's own piece bought when cheaper (PROF-21) and made again when the house had none (AH-55), a piece for another
character a Job board job and mailed (BANK-22 takes it out of the bank), and the push pausing it all (MONEY-02c)."""
import unittest

from harness import SquireCase

PLUGS = ['ItemList', 'GearWeights', 'RecipeData', 'GuideData', 'PriceData']
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
TIDWELL = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
IDLEWOOD = 'Corwin Idlewood-CAMWOW US2 Realm 3 PvE'
FROST = 'OneForAll = {TalentPointsPerTree = function() return {0, 0, 21} end}'
ITEMS = """
fake.items[100] = {'Worn Robe', 'l', 1, 10, 5, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 50, 4, 1}
fake.items[101] = {'Silk Robe', 'l', 2, 25, 22, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 900, 4, 1}
fake.items[104] = {'Linen Robe', 'l', 2, 22, 20, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 600, 4, 1}
fake.items[105] = {'Brocade Robe', 'l', 2, 27, 21, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 800, 4, 1}
fake.items[106] = {'Twin Robe', 'l', 2, 22, 20, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 600, 4, 1}
fake.items[107] = {'Woolen Robe', 'l', 2, 24, 20, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 700, 4, 1}
fake.items[108] = {'Fine Robe', 'l', 2, 26, 22, 'Armor', 'Cloth', 1, 'INVTYPE_ROBE', 0, 900, 4, 1}
fake.items[2996] = {'Bolt of Linen Cloth', 'l', 1, 10, 0, 'Trade Goods', 'Cloth', 20, '', 0, 40, 7, 5}
fake.items[2997] = {'Bolt of Woolen Cloth', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 80, 7, 5}
fake.stats[100] = {ITEM_MOD_INTELLECT_SHORT = 2}
fake.stats[101] = {ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_STAMINA_SHORT = 5}
fake.stats[104] = {ITEM_MOD_INTELLECT_SHORT = 7, ITEM_MOD_STAMINA_SHORT = 4}
fake.stats[105] = {ITEM_MOD_INTELLECT_SHORT = 16, ITEM_MOD_STAMINA_SHORT = 11}
fake.stats[106] = {ITEM_MOD_INTELLECT_SHORT = 7, ITEM_MOD_STAMINA_SHORT = 4}
fake.stats[107] = {ITEM_MOD_INTELLECT_SHORT = 8, ITEM_MOD_STAMINA_SHORT = 5}
fake.stats[108] = {ITEM_MOD_INTELLECT_SHORT = 10, ITEM_MOD_STAMINA_SHORT = 6}
fake.skillLines = {{'Tailoring', 60, 75}}
fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.resting = true
"""
RECIPES = """NS.RecipeData = {stamp = 'gear', profs = {Tailoring = {
  {s = 4001, i = 104, n = 'Linen Robe', req = 40, y = 70, g = 85, gr = 100, r = {{2996, 3, 'Bolt of Linen Cloth'}}},
  {s = 4002, i = 107, n = 'Woolen Robe', req = 50, y = 80, g = 95, gr = 110, r = {{2997, 2, 'Bolt of Woolen Cloth'}}},
  {s = 4003, i = 108, n = 'Fine Robe', req = 90, y = 110, g = 125, gr = 140, r = {{2997, 4, 'Bolt of Woolen Cloth'}}}}}}
NS.GuideData = {zones = {{'Stormwind City', 1453}}, npcs = {[1390] = {'Tailor Trainer', 'A', 1, 50, 50},
  [1388] = {'Banker', 'A', 1, 51, 50}}, vendors = {}, prices = {}, trainers = {[1390] = {'Tailoring', 15}},
  lessons = {[15] = {{'Woolen Robe', 500, 50, 10, 107}, {'Fine Robe', 900, 90, 15, 108}}},
  places = {bank = {1388}, mailbox = {{1, 51, 51, 'A'}}}}"""
LINEN = ("[4001] = {name = 'Linen Robe', item = '104', learned = true, reagents = {{item = '2996', count = 3}}}")
WOOLEN = "[4002] = {name = 'Woolen Robe', item = '107', learned = false}"


def saved(books, others=''):
    prof = ('{v = 1, account = {}, chars = {["' + ME + '"] = {books = {Tailoring = {' + (books + ', ' if books else '')
            + '_skill = 60, _max = 75}}}}}')
    return '{modules = {Professions = ' + prof + ', Characters = {v = 1, account = {}, chars = {' + others + '}}}}'


def priest(key, name, worn, extra=''):
    return ('["' + key + '"] = {name = "' + name + '", key = "' + key + '", level = 22, class = "PRIEST", side = "A", '
            'money = 50000, equipped = {[5] = {item = "' + worn + '"}}, bags = {[0] = {size = 16, items = {}}}' + extra + '}')


class Base(SquireCase):
    books = LINEN
    others = ''
    before = FROST + '; fake.equip = {[5] = {id = 100}}'
    bags = '[1] = {id = 2996, count = 3}'
    prices = None
    level = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, saved=saved(self.books, self.others))
        self.s.run(ITEMS)
        self.s.run(RECIPES)
        self.s.run(self.before)
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + self.bags + '}}}')
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        if self.level:
            self.s.run("NS.setSetting('Craft routes', 'levelTailoring', true)")
        if self.prices:
            self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'last', 'qty', 'at', 'lvl', 'ilvl', 'q', 'cls'}, "
                       "markets = {['%s'] = %s}}" % (MARKET, self.prices.replace(', 0, ', ', %d, ' % self.s.ev('time()'))))
            self.s.run("NS.dataStamps = NS.dataStamps or {}; NS.dataStamps['PriceData.lua'] = 'test feed'")
            self.s.run("NS.bus.publish('Characters.equipped')")       # the pass runs again with the feed (OTHER-11k)
        self.settle()

    def settle(self):
        for _ in range(3):
            self.s.advance(2)
            self.s.frame(6)

    def crafts(self, key=None):
        arg = f"'{key}'" if key else 'nil'
        return {c['item']: c for c in self.s.pyev(f"NS.ask('Gear', 'crafts', {arg})") or []}

    def buys(self):
        return {b['item']: b for b in self.s.pyev("NS.ask('Gear', 'houseBuys')") or []}

    def claims(self, key=None):
        arg = f"'{key}'" if key else 'nil'
        return {c['item']: c for c in self.s.pyev(f"NS.ask('Gear', 'claims', {arg})") or []}

    def needs(self, owner):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == owner}


class OwnCraft(Base):
    def test_a_piece_he_makes_for_himself_is_an_executor_craft(self):
        c = self.crafts()['104']                                             # GEAR-24: his own upgrade, made
        self.assertEqual((c['prof'], c['count'], c['spell']), ('Tailoring', 1, 4001))
        self.assertIn('GEAR-24', c['why'])
        self.assertIn('craft:Gear:gear:104', self.needs('Professions'))      # in a city, a row of the executor

    def test_its_parts_are_kept_from_the_skill_routes(self):
        self.assertEqual(self.s.pyev("NS.ask('Gear', 'keptAll')"), {'2996': 3})        # PROF-11
        self.assertEqual(self.s.ev("NS.ask('Gear', 'kept', nil, 2996)"), 3)
        c = self.claims()['2996']
        self.assertEqual((c['count'], c['where']), (3, 'any'))
        self.assertIn('sell', c['never'])
        self.assertEqual(self.s.pyev("NS.ask('Gear', 'spend')"), [])          # everything held: no gold asked
        self.assertEqual(self.s.ev("NS.ask('Craft routes', 'held', 2996)"), 0)    # the routes count them as not theirs

    def test_a_piece_held_is_never_made_again(self):
        self.s.run("fake.bags[0].items[2] = {id = 104, count = 1}")           # GEAR-28: made (or bought) already
        self.s.fire('BAG_UPDATE_DELAYED')
        self.settle()
        self.assertEqual(self.crafts(), {})


class JunkGearTests(Base):
    """OTHER-11q (12-02, "keep going": a sale press of junk gear made all the crafted gear again): a piece nothing keeps,
    makes or uses leaving the bags works nothing out again; one a recipe of ours makes does."""
    bags = '[1] = {id = 2996, count = 3}, [2] = {id = 100, count = 1}'      # a second Worn Robe: no upgrade, no recipe's

    def passes(self):
        return self.s.ev('PASSES')

    def test_junk_gear_sold_plans_nothing_again(self):
        self.s.run("PASSES = 0; for m in NS.each() do if m.name == 'Gear' then GEAR = m end end; "
                   "local o = GEAR.craftPass; GEAR.craftPass = function(...) PASSES = PASSES + 1; return o(...) end")
        self.s.run('fake.bags[0].items[2] = nil')                              # sold
        self.s.fire('BAG_UPDATE_DELAYED')
        self.settle()
        self.assertEqual(self.passes(), 0)
        self.s.run("fake.bags[0].items[2] = {id = 104, count = 1}")            # a Linen Robe: our recipe makes it
        self.s.fire('BAG_UPDATE_DELAYED')
        self.settle()
        self.assertGreaterEqual(self.passes(), 1)
        self.assertEqual(self.crafts(), {})                                    # GEAR-28: held, never made again


HOUSE_CHEAP_TWIN = ("{['106'] = {100, 100, 100, 1, 0, 20, 22, 2, 4}, "
                    "['2996'] = {200, 200, 200, 40, 0, 0, 10, 1, 7}}")
HOUSE_DEAR_TWIN = ("{['106'] = {20000, 20000, 20000, 1, 0, 20, 22, 2, 4}, "
                   "['2996'] = {200, 200, 200, 40, 0, 0, 10, 1, 7}}")
HOUSE_SELLS_IT = ("{['104'] = {300, 300, 300, 1, 0, 20, 22, 2, 4}, "
                  "['2996'] = {200, 200, 200, 40, 0, 0, 10, 1, 7}}")


class HouseAlikeAndCheaper(Base):
    prices = HOUSE_CHEAP_TWIN

    def test_the_house_piece_wins_and_the_craft_leaves_the_plan(self):
        self.assertIn('106', self.buys())                                    # GEAR-25: alike, 1s against 6s of bolts
        self.assertEqual(self.crafts(), {})
        self.assertFalse(self.s.pyev("NS.ask('Gear', 'keptAll')"))              # no gear holds the bolts back


class CraftAlikeAndCheaper(Base):
    prices = HOUSE_DEAR_TWIN

    def test_the_craft_wins_and_the_house_piece_is_not_bought(self):
        self.assertIn('104', self.crafts())                                   # GEAR-25: alike, 6s against 2g
        self.assertNotIn('106', self.buys())                                  # GEAR-26: the slot is the crafter's
        self.assertIn("alike and no dearer than the house's Twin Robe", self.crafts()['104']['why'])


class HouseSellsTheSamePiece(Base):
    prices = HOUSE_SELLS_IT

    def test_bought_instead_at_most_the_parts_cost_then_made_when_the_house_has_none(self):
        b = self.buys()['104']                                               # PROF-21: 3s against 6s of bolts
        self.assertEqual(b['maxUnit'], 599)
        self.assertIn('PROF-21', b['why'])
        self.assertEqual(self.crafts(), {})
        # AH-55: the house had none this visit: made again
        self.s.run("local s = NS.saved.db().modules.Buying.chars['%s']; s.visit = s.visit or {}; "
                   "s.visit.passed = {['104'] = {why = 'none listed', at = time()}}" % ME)
        self.s.run("NS.bus.publish('Buying.note', 'x', 'y')")
        self.settle()
        self.assertIn('104', self.crafts())
        self.assertNotIn('104', self.buys())


class BoughtPieceInTheMail(Base):
    """GEAR-28a (12-05, Brightwell's Stormwind visit: a Lesser Magic Wand bought as cheaper than making it, then a Shadow
    Wand for the same slot 20 seconds later, and two waist cords the same way: "you just had me buy 2 wands")."""
    prices = ("{['104'] = {300, 300, 300, 1, 0, 20, 22, 2, 4}, ['106'] = {400, 400, 400, 1, 0, 20, 22, 2, 4}, "
              "['2996'] = {200, 200, 200, 40, 0, 0, 10, 1, 7}}")

    def test_a_piece_in_the_mail_covers_its_slot(self):
        self.assertEqual(set(self.buys()), {'104'})                         # PROF-21: the craft's own piece, 3s
        self.s.run("NS.bus.publish('Buying.bought', {item = '104', n = 1, by = 'Gear', want = 'Gear:104', total = 300, "
                   "unit = 300})")
        self.settle()
        self.assertEqual(self.buys(), {})                                    # the Twin Robe is not bought for the slot
        self.assertEqual(self.crafts(), {})
        self.s.advance(180)                                                  # past the 2 minutes of a recent buy
        self.settle()
        self.assertEqual(self.buys(), {})
        rec = self.s.pyev("NS.saved.db().modules.Gear.chars['%s'].bought['104']" % ME)
        self.assertEqual(rec['slots'], [5])                                 # level 20 at 23: kept while in the mail
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class ForAnother(Base):
    before = FROST + '; fake.equip = {[5] = {id = 105}}'                    # his own robe beats the linen one
    others = priest(TIDWELL, 'Corwin Tidwell', '100')

    def test_a_piece_for_another_character_is_a_job_board_job_on_the_crafter(self):
        self.assertEqual(self.crafts(), {})
        jobs = self.s.pyev("NS.ask('Gear', 'makeJobs')")[ME]
        self.assertEqual((jobs[0]['kind'], jobs[0]['item'], jobs[0]['to']), ('make', '104', TIDWELL))   # GEAR-24
        rows = self.s.pyev("NS.ask('Job board', 'rows')")
        self.assertTrue(any(r['words'].endswith('for Corwin Tidwell') for r in rows))          # PROF-23's way
        self.assertIn("Corwin Tidwell's chest", jobs[0]['why'])


class BestOfTwoCrafters(Base):
    # Idlewood, a tailor too, makes the Woolen Robe (better) for Tidwell; I make only the Linen one (GEAR-30)
    before = FROST + '; fake.equip = {[5] = {id = 105}}'
    others = (priest(TIDWELL, 'Corwin Tidwell', '100') + ', ' + priest(IDLEWOOD, 'Corwin Idlewood', '105',
              ', bags = {[0] = {size = 16, items = {[1] = {item = "2997", count = 2}}}}'))

    def setUp(self):
        super().setUp()
        self.s.run("NS.saved.db().modules.Professions.chars['%s'] = {books = {Tailoring = {[4002] = {name = 'Woolen Robe', "
                   "item = '107', learned = true, reagents = {{item = '2997', count = 2}}}, _skill = 60, _max = 75}}}" % IDLEWOOD)
        self.s.run("NS.bus.publish('Professions.read')")
        self.settle()

    def test_the_better_piece_wins_whoever_makes_it(self):
        jobs = self.s.pyev("NS.ask('Gear', 'makeJobs')")
        self.assertNotIn(ME, jobs)                                            # mine is worse for the same slot
        self.assertEqual(jobs[IDLEWOOD][0]['item'], '107')
        self.assertEqual(self.s.pyev("NS.ask('Gear', 'keptAll', '%s')" % IDLEWOOD), {'2997': 2})


class LearnFirst(Base):
    books = WOOLEN
    bags = '[1] = {id = 2997, count = 2}'
    level = True

    def test_a_recipe_for_a_picked_piece_is_learned_at_the_trainer_first(self):
        n = self.needs('Gear')['learn:Tailoring:Woolen Robe']                # PROF-13
        self.assertTrue(n['words'].startswith('Learn Woolen Robe'))
        self.assertEqual(n['urgency'], 'soon')
        spend = {a['id']: a for a in self.s.pyev("NS.ask('Gear', 'spend')")}
        self.assertEqual(spend['gear:learn:Tailoring:Woolen Robe']['cost'], 500)
        self.assertEqual(self.crafts(), {})                                   # not made before it is learned
        self.assertEqual(self.s.pyev("NS.ask('Gear', 'keptAll')"), {'2997': 2})   # its bolts are held for it already

    def test_at_the_trainer_his_press_learns_it(self):
        self.s.run("fake.openTrainer(1390, 'Tailor Trainer', {{'Woolen Robe', 'available', 10, 500}, tradeskill = true})")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.needs('Gear')['learn:Tailoring:Woolen Robe']['urgency'], 'now')
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'learn:Tailoring:Woolen Robe')")
        # TRAIN-05c (12-09: "you hit the todo and it learns what you wanted me to learn"): at a profession trainer the
        # press buys it
        self.assertIn(('train', 'Woolen Robe'), [tuple(a) for a in self.s.pyev('fake.acts') or []])
        self.assertIn('Learned Woolen Robe', ' '.join(self.s.pyev('fake.chat')))

    def test_once_the_game_blocked_a_buy_the_press_says_what_to_click(self):
        self.s.run("NS.saved.db().modules.Professions.account.lessonBuyBlocked = 1")     # TRAIN-05c, Q-SPELL-06a
        self.s.run("fake.openTrainer(1390, 'Tailor Trainer', {{'Woolen Robe', 'available', 10, 500}, tradeskill = true})")
        self.s.advance(1)
        self.s.frame(3)
        self.s.run("NS.bus.publish('Director.pressed', 'Gear', 'learn:Tailoring:Woolen Robe')")
        self.assertNotIn(('train', 'Woolen Robe'), [tuple(a) for a in self.s.pyev('fake.acts') or []])
        self.assertIn("Click Woolen Robe in the trainer's list, then Train", ' '.join(self.s.pyev('fake.chat')))

    def test_leveling_toward_a_wearable_piece_counts_as_gear(self):
        g = self.s.pyev("NS.ask('Gear', 'gearAt', nil, 'Tailoring')")      # PROF-12: the Fine Robe at 90
        self.assertEqual((g['skill'], g['item'], g['wearer']), (90, '108', ME))


class PushPauses(Base):
    books = LINEN
    level = True
    before = FROST + '; fake.equip = {[5] = {id = 100}}; fake.me.level = 25'

    def test_while_the_push_runs_nothing_is_made(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Crafting', 'start')")
        self.settle()
        self.assertTrue(self.s.ev("NS.ask('Crafting', 'crafter')"))
        self.assertEqual(self.crafts(), {})                                   # MONEY-02c
        self.assertFalse(self.s.pyev("NS.ask('Gear', 'keptAll')"))              # the push gets the materials
        n = self.needs('Gear')['paused']
        self.assertIn('legacy push', n['wait'])
        self.assertEqual(n['urgency'], 'someday')


class BankSpareForAnother(Base):
    books = ''
    before = FROST + '; fake.equip = {[5] = {id = 105}}; fake.bank = {[-1] = {size = 28, items = {[1] = {id = 101, count = 1}}}}'
    others = priest(TIDWELL, 'Corwin Tidwell', '100')
    bags = ''

    def setUp(self):
        super().setUp()
        self.s.run("fake.windows.bank = true; fake.npc(2455, 'Olivia Burnside')")
        self.s.fire('BANKFRAME_OPENED')
        self.settle()

    def test_a_spare_in_the_bank_comes_out_for_the_mail(self):
        c = self.claims()['101']                                             # BANK-22
        self.assertEqual((c['count'], c['where']), (1, 'bags'))
        self.assertIn('BANK-22', c['why'])
        takes = {t['item']: t for t in self.s.pyev("NS.ask('Bank', 'takes')") or []}
        self.assertEqual(takes['101']['count'], 1)                            # the Bank row takes it out
        # out of the bank and in the bags: claimed for none there, so Mail sends it
        self.s.run("fake.bank[-1].items[1] = nil; fake.bags[0].items[1] = {id = 101, count = 1}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.fire('PLAYERBANKSLOTS_CHANGED')
        self.settle()
        c = self.claims()['101']
        self.assertEqual(c['count'], 0)
        self.assertIn('MAIL-09', c['why'])


if __name__ == '__main__':
    unittest.main()
