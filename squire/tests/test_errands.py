"""Errands (squire/spec/errands.md; RULES.md CITY-01..19, UI-40): a town's needs as numbered stops on the walk from where
he stands, nearest first; grouped by place; the order of operations; the "Next city" line; a place just left waiting out
of town; Go now; the visit's journey set once; the pictures of the way reading the same numbers."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {}
local Q = FS.module('Questing', {mode = {}})                    -- a mode that plans town visits (every urgency shows)
Q:answer('steps', function() return FS.test.steps or {} end)
FS.test.bags = FS.module('Satchel', {})
FS.test.pouch = FS.module('Pouch', {})
'''
# Stormwind City (1453) in the fake world: 1% of x is about 17.4 yd east-west, 1% of y about 11.6 yd north-south.
SW = 1453


def place(x, y, npc=None, name=None, map_id=SW):
    more = f", npc = {npc}" if npc else ''
    return f"{{map = {map_id}, x = {x}, y = {y}, name = '{name or ('NPC ' + str(npc))}'{more}}}"


class ErrandsCase(SquireCase):
    UI = False

    def setUp(self, saved=None):
        self.s = self.make(ui=self.UI, saved=saved)
        self.s.module(WORLD)
        self.s.login()
        self.s.run("NS.bus.publish('Companion.mode', 'Questing')")
        self.s.frame(2)

    def stand(self, x, y, map_id=SW, zone='Stormwind City'):
        self.s.run(f"fake.pos = {{map = {map_id}, x = {x / 100}, y = {y / 100}}}; fake.zone = '{zone}'")
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)

    def need(self, key, words, where=None, urgency='soon', owner='bags', **extra):
        more = ''.join(f", {k} = {v}" for k, v in extra.items())
        at = f", place = {where}" if where else ''
        self.s.run(f"NS.test.{owner}:need('{key}', {{words = '{words}', urgency = '{urgency}'{at}{more}}})")
        self.s.frame(2)

    def rows(self):
        return self.s.pyev("(NS.ask('Director', 'list'))") or []

    def walk(self):
        """(words, stop number, greyed) of each row, in the list's order."""
        return [(r['words'], r.get('stop'), r.get('wait')) for r in self.rows()]

    def words(self):
        return [r['words'] for r in self.rows()]

    def lines(self):
        return [l['text'] for l in self.s.pyev("NS.ask('Errands', 'lines')") or []]

    def chat(self):
        return [str(t).replace('|cff6fc3cdForeverSquire:|r ', '') for t in self.s.pyev('fake.chat') or []]

    def settle(self):
        """The visit's journey is set once settled (CITY-08a): time passes, then something changes."""
        self.s.advance(3)
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)

    def errors(self):
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class WalkTests(ErrandsCase):
    def test_the_stops_are_numbered_on_the_walk_nearest_first(self):                      # CITY-08
        self.stand(50, 50)
        self.need('far', 'Buy at the far vendor', place(60, 50, 101))     # 174 yd east
        self.need('near', 'Buy at the near vendor', place(53, 50, 102))   # 52 yd east
        self.need('mid', 'Buy at the west vendor', place(44, 50, 103))    # 104 yd west
        # from him the nearest is the near vendor; from there the far one (122 yd) before the west one (156 yd)
        self.assertEqual(self.walk(), [('Buy at the near vendor', 1, None), ('Buy at the far vendor', 2, None),
                                       ('Buy at the west vendor', 3, None)])
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:near')
        self.errors()

    def test_one_stop_a_place(self):                                                       # CITY-12, CITY-12a
        self.stand(50, 50)
        self.need('thread', 'Buy 5 Coarse Thread', place(55, 50, 102), errand="{kind = 'vendor-buy'}")
        self.need('bank', 'Bank: put away 3 things', place(52, 50, 201, 'Banker'), errand="{at = 'bank', kind = 'bank-put'}")
        self.need('repair', 'Repair', place(55, 50, 102), errand="{kind = 'repair'}")
        self.need('take', 'Take 4 Linen out of the bank', place(52.5, 50, 202, 'Other banker'),
                  owner='pouch', errand="{at = 'bank', kind = 'bank-take'}")
        walk = self.walk()
        stops = {w: n for w, n, _ in walk}
        self.assertEqual(stops['Bank: put away 3 things'], stops['Take 4 Linen out of the bank'])   # the bank once
        self.assertEqual(stops['Buy 5 Coarse Thread'], stops['Repair'])
        self.assertNotEqual(stops['Repair'], stops['Bank: put away 3 things'])
        # a stop's rows side by side, its takes before its put-aways
        self.assertEqual([w for w, _, _ in walk], ['Take 4 Linen out of the bank', 'Bank: put away 3 things',
                                                   'Buy 5 Coarse Thread', 'Repair'])

    def test_what_a_row_is_from_the_module_that_raised_it(self):
        s = self.s
        self.assertEqual(s.ev("NS.errands.kindOf({owner = 'Vendor', key = 'shop'})"), 'vendor-buy')
        self.assertEqual(s.ev("NS.errands.kindOf({owner = 'Job board', key = 'job1', words = 'Take 3 Wool out of the bank for Ashgrove'})"), 'bank-take')
        self.assertEqual(s.ev("NS.errands.kindOf({owner = 'Mail', key = 'mail'})"), 'mail-collect')
        self.assertEqual(s.ev("NS.errands.kindOf({owner = 'Satchel', errand = {kind = 'craft'}})"), 'craft')
        self.assertEqual(s.ev("NS.errands.groupOf({owner = 'Bank', key = 'bank', place = {map = 1453, x = 1, y = 1, npc = 5}})"), 'bank')
        self.assertEqual(s.ev("NS.errands.groupOf({owner = 'Buying', key = 'house', place = {map = 1453, x = 1, y = 1, npc = 8}})"), 'house')
        self.assertEqual(s.ev("NS.errands.groupOf({owner = 'Job board', words = 'Mail 3 Wool to Ashgrove', place = {map = 1453, x = 1, y = 1, name = 'Mailbox'}})"), 'mailbox')
        self.assertEqual(s.ev("NS.errands.groupOf({owner = 'Satchel'})"), 'here')

    def test_the_companion_numbers_the_rows(self):
        s = self.make(ui=True)
        s.module(WORLD)
        s.login()
        s.run("NS.bus.publish('Companion.mode', 'Questing')")
        s.run(f"fake.pos = {{map = {SW}, x = 0.5, y = 0.5}}")
        s.fire('ZONE_CHANGED')
        s.run(f"NS.test.bags:need('a', {{words = 'Buy thread', urgency = 'soon', place = {place(53, 50, 102)}}})")
        s.frame(2)
        texts = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                       'if c.rowId and c:IsShown() then out[#out + 1] = c.text:GetText() end end return out end)()')
        self.assertEqual(texts, ['1. Buy thread'])
        line = s.pyev('(function() for _, c in ipairs(ForeverSquireCompanionRows.children) do if c.line and c:IsShown() '
                      'then return c.text:GetText() end end end)()')
        self.assertEqual(line, 'Ready to leave? First: thread')                                   # CITY-03
        self.assertEqual(s.pyev('NS.errors') or [], [])


class OrderTests(ErrandsCase):
    def test_mail_out_waits_for_the_fetches(self):                                         # CITY-09, CITY-10
        self.stand(50, 50)
        self.need('mail', 'Mail 4 Linen to Ashgrove', place(52, 50, None, 'Mailbox'), errand="{kind = 'mail-send'}")
        self.need('take', 'Take 4 Linen out of the bank', place(58, 50, 201, 'Banker'), errand="{at = 'bank', kind = 'bank-take'}")
        self.assertEqual(self.walk(), [('Take 4 Linen out of the bank', 1, None), ('Mail 4 Linen to Ashgrove', 2, None)])

    def test_a_put_only_bank_waits_for_the_house_unless_it_is_at_his_feet(self):         # CITY-09, CITY-10
        self.stand(50, 50)
        self.need('bank', 'Bank: put away 3 things', place(56, 50, 201, 'Banker'), errand="{at = 'bank', kind = 'bank-put'}")
        self.need('post', 'Post 2 things at the house', place(59, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.assertEqual([w for w, _, _ in self.walk()], ['Post 2 things at the house', 'Bank: put away 3 things'])
        self.need('bank', 'Bank: put away 3 things', place(51, 50, 201, 'Banker'), errand="{at = 'bank', kind = 'bank-put'}")
        self.assertEqual([w for w, _, _ in self.walk()], ['Bank: put away 3 things', 'Post 2 things at the house'])   # 17 yd

    def test_house_buys_before_the_mail_unless_the_purse_needs_it(self):                 # CITY-11
        self.stand(50, 50)
        self.need('collect', 'Collect your mail', place(51, 50, None, 'Mailbox'), errand="{kind = 'mail-collect'}")
        self.need('buy', 'Buy 2 things at the house', place(58, 50, 301, 'Auctioneer'),
                  errand="{at = 'house', kind = 'house-buy', cost = 1000}")
        self.assertEqual([w for w, _, _ in self.walk()], ['Buy 2 things at the house', 'Collect your mail'])
        self.need('buy', 'Buy 2 things at the house', place(58, 50, 301, 'Auctioneer'),
                  errand="{at = 'house', kind = 'house-buy', cost = 100000}")                # more than the 4g 89s he has
        self.assertEqual([w for w, _, _ in self.walk()], ['Collect your mail', 'Buy 2 things at the house'])

    def test_a_craft_waits_for_its_fetches_but_standing_at_it_crafts_first(self):        # CITY-09, CITY-09a
        self.stand(50, 50)
        self.need('make', 'Make 5 Bronze Bars', place(54, 50, 401, 'Forge'), errand="{kind = 'craft'}")
        self.need('buy', 'Buy 5 Weak Flux', place(60, 50, 102), errand="{kind = 'vendor-buy'}")
        self.assertEqual([w for w, _, _ in self.walk()], ['Buy 5 Weak Flux', 'Make 5 Bronze Bars'])
        self.need('make', 'Make 5 Bronze Bars', place(51, 50, 401, 'Forge'), errand="{kind = 'craft'}")
        self.assertEqual([w for w, _, _ in self.walk()], ['Make 5 Bronze Bars', 'Buy 5 Weak Flux'])

    def test_urgent_rows_stay_above_and_the_field_comes_after_the_town(self):             # CITY-16
        self.s.run("NS.test.steps = {{key = 'q1', words = 'Kill 8 Kobold Vermin', place = {map = 1429, x = 40, y = 70}}}")
        self.s.run("NS.bus.publish('Questing.steps')")
        self.stand(50, 50)
        self.need('gather', 'Gather 4 Peacebloom', place(51, 50, None, 'Herbs'), urgency='way', errand="{kind = 'field'}")
        self.need('train', 'Train level 24 spells', place(58, 50, 501, 'Trainer'), errand="{kind = 'train'}")
        self.need('go', 'Go to Corina Steele', place(62, 50, 601), urgency='now', asked='true')
        self.assertEqual(self.words(), ['Go to Corina Steele', 'Train level 24 spells', 'Kill 8 Kobold Vermin',
                                        'Gather 4 Peacebloom'])
        self.s.run("NS.setSetting('Errands', 'nowFirst', false)")                           # one switch
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)
        self.assertEqual(self.words()[:2], ['Train level 24 spells', 'Go to Corina Steele'])

    def test_getting_ahead_after_catching_up(self):                                        # CITY-02
        self.stand(50, 50)
        self.need('flip', 'Buy a flip at the house', place(52, 50, 301, 'Auctioneer'), ahead='true',
                  errand="{at = 'house', kind = 'house-buy'}")
        self.need('food', 'Buy food', place(60, 50, 102), errand="{kind = 'vendor-buy'}")
        self.assertEqual([w for w, _, _ in self.walk()], ['Buy food', 'Buy a flip at the house'])
        self.assertEqual(self.lines()[0], 'Ready to leave? First: food')
        self.s.run("NS.test.bags:drop('food')")
        self.s.frame(2)
        self.assertEqual(self.lines()[0], 'Caught up: ready to leave')
        self.s.run("NS.test.bags:drop('flip')")
        self.s.frame(2)
        self.assertEqual(self.lines()[0], 'Ready to leave: caught up')


class NextCityTests(ErrandsCase):
    def test_what_this_town_cannot_do_is_one_line(self):                                   # CITY-17, CITY-07
        self.stand(50, 50)
        self.need('food', 'Buy food', place(53, 50, 102))
        self.need('books', 'Turn in 5 library books', place(30, 30, 701, 'Garion Wendell', 1429))
        self.assertEqual(self.words(), ['Buy food'])
        self.assertIn('Next city: Turn in 5 library books', self.lines())
        self.need('rank', 'Learn Journeyman Cooking', place(40, 60, 702, 'Cook', 1436))
        self.assertIn('Next city: Turn in 5 library books, Learn Journeyman Cooking', self.lines())
        self.s.run("NS.test.bags:drop('books'); NS.test.bags:drop('rank')")
        self.s.frame(2)
        self.assertNotIn('Next city: Turn in 5 library books, Learn Journeyman Cooking', self.lines())

    def test_a_far_trainer_names_its_place_off_the_button(self):                          # CITY-19
        self.stand(40, 70, 1429, 'Elwynn Forest')
        self.need('pattern', 'Buy the pattern · Kalldan', place(50, 50, 801, 'Kalldan Felmoon', 1432), urgency='someday',
                  errand="{kind = 'vendor-buy'}")
        r = self.rows()[0]
        self.assertEqual(r['words'], 'Buy the pattern · Kalldan · Loch Modan')
        self.assertTrue(r['wait'])
        self.assertIn('Kalldan Felmoon, Loch Modan (50, 50), about 17 min from here', r['why'])
        self.assertIsNone(self.s.ev("NS.game.armed('To do')"))                              # off the button
        self.s.run("NS.bus.publish('Companion.pick', 'Satchel:pattern')")
        self.s.frame(2)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['id'], 'Satchel:pattern')   # a click points the way


class WaitingTests(ErrandsCase):
    def vendor(self, npc, closed=True):
        self.s.run(f"fake.units.npc = {{name = 'Vendor', guid = 'Creature-0-1-0-1-{npc}-0000ABCD', friend = true}}")
        self.s.fire('MERCHANT_SHOW')
        self.s.frame(2)
        if closed:
            self.s.fire('MERCHANT_CLOSED')
            self.s.run('fake.units.npc = nil')
            self.s.frame(2)

    def test_out_of_town_a_place_just_left_waits(self):                                    # CITY-15
        self.stand(40, 70, 1429, 'Elwynn Forest')
        self.need('repair', 'Repair at Smith Argus', place(41, 70, 901, 'Smith Argus', 1429), urgency='way', near='true')
        self.vendor(901)
        self.need('buy', 'Buy arrows at Smith Argus', place(41, 70, 901, 'Smith Argus', 1429), urgency='way', near='true',
                  owner='pouch')
        greyed = {w: wait for w, _, wait in self.walk()}
        self.assertEqual(greyed['Buy arrows at Smith Argus'], 'Next visit: you were just there')
        self.assertIsNone(greyed['Repair at Smith Argus'])                                 # left undone: still a stop
        self.vendor(901, closed=False)                                                      # back at it
        self.assertIsNone({w: wait for w, _, wait in self.walk()}['Buy arrows at Smith Argus'])
        self.errors()

    def test_in_a_town_a_closed_window_takes_no_new_work_this_visit(self):                # CITY-08c, CITY-14
        self.stand(50, 50)
        self.need('bank', 'Bank: put away 3 things', place(51, 50, 201, 'Banker'), errand="{at = 'bank', kind = 'bank-put'}")
        self.s.fire('BANKFRAME_OPENED')
        self.s.fire('BANKFRAME_CLOSED')
        self.s.frame(2)
        self.need('take', 'Take 4 Linen out of the bank', place(51, 50, 201, 'Banker'), owner='pouch',
                  errand="{at = 'bank', kind = 'bank-take'}")
        self.need('more', 'Bank: put away 1 more', place(51, 50, 201, 'Banker'), owner='pouch',
                  errand="{at = 'bank', kind = 'bank-put'}")
        waits = {w: wait for w, _, wait in self.walk()}
        self.assertEqual(waits['Take 4 Linen out of the bank'], 'Next visit: you were already there')
        self.assertIsNone(waits['Bank: put away 1 more'])                                  # put-aways still go back
        self.assertIsNone(waits['Bank: put away 3 things'])                                # what it had stays

    def test_a_row_dropped_while_its_window_is_open_is_still_had(self):                  # CITY-08c, as AF2's step ids
        self.stand(50, 50)
        self.need('repair', 'Repair at the vendor', place(53, 50, 102), errand="{kind = 'repair'}")
        self.vendor(102, closed=False)
        self.s.run("NS.test.bags:drop('repair')")                                          # its module drops it at the window
        self.s.frame(2)
        self.s.fire('MERCHANT_CLOSED')
        self.s.frame(2)
        self.need('repair', 'Repair at the vendor', place(53, 50, 102), errand="{kind = 'repair'}")
        self.assertEqual(self.walk(), [('Repair at the vendor', 1, None)])


class LastRoundTests(ErrandsCase):
    """CITY-22 (11-29, Tidwell in Ironforge: the house 6 times, the mailbox 5, the bank 3, vendors 4; "2. yes"): the posts,
    junk, letters and put-aways are the visit's last round, after the fetches and the crafts."""
    LAST = 'Last round: after the crafts and fetches (CITY-22)'

    def craft(self, on=True):
        self.s.run("NS.test.steps = %s; NS.bus.publish('Questing.steps')" % (
            "{{key = 'make', words = 'Make 2 Bolt of Linen Cloth', act = {type = 'spell', spell = 'Tailoring'}, "
            "errand = {kind = 'craft'}}}" if on else '{}'))
        self.s.frame(2)

    def test_leaving_work_is_walked_after_the_fetches(self):
        self.stand(50, 50)
        self.need('post', 'Post 2 things at the house', place(52, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.need('take', 'Take 4 Linen out of the bank', place(58, 50, 201, 'Banker'), owner='pouch',
                  errand="{at = 'bank', kind = 'bank-take'}")
        # the house is nearer, but the bank's take is the town's work: the post is the last stop
        self.assertEqual(self.walk(), [('Take 4 Linen out of the bank', 1, None), ('Post 2 things at the house', 2, None)])
        self.errors()

    def test_a_house_stop_made_anyway_takes_the_posts_along(self):
        self.stand(50, 50)
        self.need('post', 'Post 2 things at the house', place(52, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.need('buy', 'Buy 4 Linen at the house', place(52, 50, 301, 'Auctioneer'), owner='pouch',
                  errand="{at = 'house', kind = 'house-buy'}")
        self.need('take', 'Take 4 Wool out of the bank', place(58, 50, 201, 'Banker'), owner='pouch',
                  errand="{at = 'bank', kind = 'bank-take'}")
        stops = {w: n for w, n, _ in self.walk()}
        self.assertEqual(stops['Post 2 things at the house'], stops['Buy 4 Linen at the house'])
        self.assertEqual(stops['Post 2 things at the house'], 1)

    def test_leaving_work_greys_while_a_craft_is_left_then_comes_round_once(self):
        self.stand(50, 50)
        self.need('post', 'Post 2 things at the house', place(52, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.need('mail', 'Mail 4 Linen to Ashgrove', place(51, 50, None, 'Mailbox'), owner='pouch', errand="{kind = 'mail-send'}")
        self.craft()
        waits = {w: wait for w, _, wait in self.walk()}
        self.assertEqual(waits['Post 2 things at the house'], self.LAST)
        self.assertEqual(waits['Mail 4 Linen to Ashgrove'], self.LAST)
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Questing:make')          # the craft leads
        self.craft(False)                                                                   # made
        self.settle()
        self.s.advance(4)
        self.s.frame(3)
        self.assertEqual([(w, n) for w, n, _ in self.walk()], [('Mail 4 Linen to Ashgrove', 1), ('Post 2 things at the house', 2)])
        self.assertTrue(self.s.pyev("NS.ask('Errands', 'debug')")['lastRound'])
        self.errors()

    def test_a_helpers_bank_take_and_letter_wait_for_the_crafts(self):                    # CITY-22a (11-29)
        self.stand(50, 50)
        self.s.run("NS.needs.raise('Job board', 'jobT', {words = 'Take 2 Copper Ore out of the bank for Corwin Idlewood', "
                   "urgency = 'soon', place = %s})" % place(52, 50, 201, 'Banker'))
        self.s.frame(2)
        self.craft()
        waits = {w: wait for w, _, wait in self.walk()}
        self.assertEqual(waits['Take 2 Copper Ore out of the bank for Corwin Idlewood'], self.LAST)
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Questing:make')          # the craft leads

    def test_a_craft_between_its_batches_holds_the_last_round(self):                       # CITY-22a (11-29)
        self.stand(50, 50)
        self.need('post', 'Post 2 things at the house', place(52, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.craft()
        self.s.run("NS.test.steps = {{key = 'make', words = 'Bronze Axe', wait = 'Made: the list catches up in a moment', "
                   "errand = {kind = 'craft'}}}; NS.bus.publish('Questing.steps')")
        self.s.frame(2)
        self.settle()
        self.s.advance(5)
        self.s.frame(3)
        self.assertIsNone(self.s.pyev("NS.ask('Errands', 'debug')").get('lastRound'))        # still crafting
        self.assertEqual({w: wait for w, _, wait in self.walk()}['Post 2 things at the house'], self.LAST)
        self.s.advance(20)                                                                 # stuck there: it lets go
        self.s.frame(3)
        self.s.advance(4)
        self.s.frame(3)
        self.assertTrue(self.s.pyev("NS.ask('Errands', 'debug')").get('lastRound'))

    def test_a_place_done_in_the_last_round_takes_no_new_leaving_work(self):
        self.stand(50, 50)
        self.need('post', 'Post 2 things at the house', place(51, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.settle()
        self.s.advance(4)
        self.s.frame(3)
        self.assertTrue(self.s.pyev("NS.ask('Errands', 'debug')")['lastRound'])
        self.s.fire('AUCTION_HOUSE_SHOW')
        self.s.frame(2)
        self.need('post', 'Post 1 thing at the house', place(51, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.s.fire('AUCTION_HOUSE_CLOSED')
        self.s.frame(2)
        self.need('post', 'Post 3 things at the house', place(51, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.assertEqual(self.walk(), [('Post 3 things at the house', None, 'Next visit: you were already there')])

    def test_full_bags_sell_the_junk_first(self):
        self.stand(50, 50)
        self.s.run("NS.test.bags:need('junk', {words = 'Sell junk: 7 things', urgency = 'soon', place = %s, "
                   "errand = {kind = 'vendor-sell'}})" % place(52, 50, 102))
        self.need('take', 'Take 4 Linen out of the bank', place(58, 50, 201, 'Banker'), owner='pouch',
                  errand="{at = 'bank', kind = 'bank-take'}")
        self.s.run("fake.bags = {[0] = {size = 1, items = {[1] = {id = 2589, count = 1}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)
        walk = {w: (n, wait) for w, n, wait in self.walk()}
        self.assertIsNone(walk['Sell junk: 7 things'][1])


class GoNowTests(ErrandsCase):
    def test_go_now_keeps_only_what_a_fight_needs(self):                                   # UI-40, UI-40a
        self.stand(50, 50)
        self.need('food', 'Buy food and drink', place(56, 50, 102), kit='true', errand="{kind = 'vendor-buy'}")
        self.need('train', 'Train level 24 spells', place(52, 50, 501, 'Trainer'), errand="{kind = 'train'}")
        self.need('post', 'Post 2 things at the house', place(53, 50, 301, 'Auctioneer'), errand="{at = 'house', kind = 'house-sell'}")
        self.s.run("NS.bus.publish('Companion.goNow')")
        self.s.frame(2)
        walk = self.walk()
        self.assertEqual(walk[0], ('Buy food and drink', 1, None))
        self.assertEqual({w: wait for w, _, wait in walk[1:]},
                         {'Train level 24 spells': 'After Go now', 'Post 2 things at the house': 'After Go now'})
        self.assertEqual(self.lines()[0], 'Getting ready: food and drink before you go')
        self.assertIn('Getting ready: 1 to do, the nearest first. The rest waits.', ' '.join(self.chat()))
        self.assertTrue(self.s.ev("NS.ask('Errands', 'goNow')"))
        self.s.run("NS.bus.publish('Companion.goNow')")                                          # Full list
        self.s.frame(2)
        self.assertEqual([n for _, n, _ in self.walk()], [1, 2, 3])
        self.assertIn('The full list is back.', ' '.join(self.chat()))

    def test_go_now_ends_on_leaving_town_and_is_for_a_town(self):
        self.stand(50, 50)
        self.s.run("NS.bus.publish('Companion.goNow')")
        self.s.frame(2)
        self.assertTrue(self.s.ev("NS.ask('Errands', 'goNow')"))
        self.stand(40, 70, 1429, 'Elwynn Forest')                                          # out the gate, far
        self.stand(45, 76, 1429, 'Elwynn Forest')
        self.assertFalse(self.s.ev("NS.ask('Errands', 'goNow')"))
        self.s.run("NS.bus.publish('Companion.goNow')")
        self.s.frame(2)
        self.assertIn('Go now is for a town', ' '.join(self.chat()))


class VisitTests(ErrandsCase):
    def test_the_journey_is_set_once_and_new_errands_join_at_a_checkpoint(self):         # CITY-08a, CITY-18
        self.stand(50, 50)
        self.need('a', 'Buy at the near vendor', place(53, 50, 102))
        self.need('b', 'Buy at the far vendor', place(60, 50, 101))
        self.settle()
        self.assertIn('Stormwind City: 2 stops, the nearest first.', self.chat())
        self.stand(59, 50)                                                                  # walked to the far one first
        self.assertEqual([w for w, _, _ in self.walk()], ['Buy at the near vendor', 'Buy at the far vendor'])
        self.need('c', 'Buy at the corner vendor', place(58, 55, 103))
        self.assertEqual(self.walk()[-1], ('Buy at the corner vendor', 3, None))           # new: after the set ones
        self.s.fire('MAIL_SHOW')
        self.s.fire('MAIL_CLOSED')                                                          # he finished a stop
        self.s.frame(2)
        self.assertEqual([w for w, _, _ in self.walk()], ['Buy at the near vendor', 'Buy at the corner vendor',
                                                           'Buy at the far vendor'])
        self.assertIn('Journey: + Buy at the corner vendor', self.chat())
        self.s.run("NS.test.bags:drop('c')")                                                # done: it leaves at once
        self.s.frame(2)
        self.assertEqual([n for _, n, _ in self.walk()], [1, 2])
        self.errors()

    def test_leaving_says_what_is_left(self):                                              # CITY-18, CITY-07
        self.stand(50, 50)
        self.need('a', 'Buy at the near vendor', place(53, 50, 102))
        self.settle()
        self.stand(40, 70, 1429, 'Elwynn Forest')
        self.stand(45, 76, 1429, 'Elwynn Forest')
        self.assertIn('Left Stormwind City with 1 errand for the next town.', self.chat())
        self.assertIsNone(self.s.pyev("NS.ask('Errands', 'visit')"))

    def test_the_visit_is_kept_over_a_reload(self):                                        # CITY-08f
        self.stand(50, 50)
        self.need('a', 'Buy at the near vendor', place(53, 50, 102))
        self.need('b', 'Buy at the far vendor', place(60, 50, 101))
        self.settle()
        journey = self.s.pyev("NS.ask('Errands', 'visit')")['journey']
        saved = self.s.logout()
        self.setUp(saved=saved)
        self.stand(59, 50)
        self.need('a', 'Buy at the near vendor', place(53, 50, 102))
        self.need('b', 'Buy at the far vendor', place(60, 50, 101))
        self.assertEqual(self.s.pyev("NS.ask('Errands', 'visit')")['journey'], journey)
        self.assertEqual([w for w, _, _ in self.walk()], ['Buy at the near vendor', 'Buy at the far vendor'])
        self.assertNotIn('Stormwind City: 2 stops, the nearest first.', self.chat())        # said once, before the reload

    def test_nothing_runs_at_rest(self):
        self.stand(50, 50)
        self.need('a', 'Buy at the near vendor', place(53, 50, 102))
        self.s.advance(10)
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)
        self.assertEqual(self.s.ev('fake.liveTimers()'), 0)


class PicturesTests(ErrandsCase):
    UI = True

    def test_the_map_reads_the_companions_numbers(self):                                  # ROUTE-14, UI-57
        self.s.run("NS.setSetting('Wayfinding', 'mapRoute', true)")            # UI-57a: off unless he turns it on
        self.stand(50, 50)
        self.need('far', 'Buy at the far vendor', place(60, 50, 101))
        self.need('near', 'Buy at the near vendor', place(53, 50, 102), errand="{kind = 'vendor-buy'}")
        self.need('repair', 'Repair at the near vendor', place(53, 50, 102), errand="{kind = 'repair'}")
        self.s.run(f'fake.openMap({SW})')
        stops = self.s.pyev("NS.ask('Map route', 'debug')")['stops']
        self.assertEqual([(s['num'], s['task']) for s in stops], [(1, 'Buy at the near vendor'), (2, 'Buy at the far vendor')])
        self.assertEqual([n for _, n, _ in self.walk()], [1, 1, 2])
        self.errors()


if __name__ == '__main__':
    unittest.main()
