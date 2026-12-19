"""The profession extras (squire/spec/professions.md): disenchant or sell (Enchanting, PROF-44..49, MAIL-10), the library's
books, scrolls and Study (Library, BAG-35..38c), healing potions by the account's alchemist (Potions, FIGHT-04c, MAIL-05b),
bandages (First Aid, FIGHT-03, 03b, 03c), the ranks no trainer gives (PROF-09, 09a, 28c), the fisherman's lures and the
tournament (Fishing, FIGHT-43, SKILL-07, 08), camp items made (Camping, CAMP-04..10) and the rogue's poisons made (Rogue,
FIGHT-24, 27, 28), all through the crafting core's executor."""
import unittest

from harness import SquireCase, foundation_files

FILES = foundation_files() + ['Plugs/RecipeData.lua', 'Plugs/GuideData.lua', 'Plugs/PriceData.lua', 'Plugs/ItemList.lua']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
ASHGROVE = 'Corwin Ashgrove-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
MATS = "['10940'] = {100, 100, 500}, ['10939'] = {300, 300, 500}, ['10978'] = {200, 200, 500}"
ITEMS = ("fake.items[9001] = {'Plated Test Chest', 'l', 2, 18, 15, 'Armor', 'Plate', 1, 'INVTYPE_CHEST', 0, 50, 4, 4}; "
         "fake.items[10940] = {'Strange Dust', 'l', 1, 10, 0, 'Trade Goods', 'Enchanting', 20, '', 0, 10, 7, 12}; "
         "fake.items[10939] = {'Greater Magic Essence', 'l', 2, 15, 0, 'Trade Goods', 'Enchanting', 10, '', 0, 30, 7, 12}; "
         "fake.items[10978] = {'Small Glimmering Shard', 'l', 2, 20, 0, 'Trade Goods', 'Enchanting', 20, '', 0, 20, 7, 12}")


def carried(chars):
    """ArthasForever2's last reads of other characters, as Data/Import.lua carries them: {key: (name, level, class, skills)}."""
    ident, skills = [], []
    for key, (name, level, cls, sk) in chars.items():
        ident.append(f"['{key}'] = {{at = 1, v = {{name = '{name}', level = {level}, class = '{cls}', faction = 'Alliance'}}}}")
        sks = ', '.join(f"['{p}'] = {{rank = {r}, max = {m}}}" for p, (r, m) in sk.items())
        skills.append(f"['{key}'] = {{at = 1, v = {{{sks}}}}}")
    return ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {identity = {" + ', '.join(ident)
            + "}, skills = {" + ', '.join(skills) + "}}}}")


class Base(SquireCase):
    others = None
    guide = "npcs = {}, vendors = {}, prices = {}, trainers = {}, lessons = {}, places = {}"
    prices = MATS
    setup = ''

    def setUp(self):
        self.s = self.make(files=list(FILES))
        if self.others:
            self.s.module(carried(self.others), name='Data/Import.lua')
        self.s.run("NS.RecipeData = {stamp = 'test', profs = {}}")
        self.s.run("NS.GuideData = {zones = {{'Stormwind City', 1453}, {'Ironforge', 1455}}, " + self.guide + "}")
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {" + self.prices + "}}}")
        self.s.run(ITEMS)
        self.s.run("fake.me.level = 25; fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'; fake.resting = true")
        if self.setup:
            self.s.run(self.setup)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']
        return None

    def claims(self, module, key=None):
        arg = f", '{key}'" if key else ''
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('{module}', 'claims'{arg})") or []}

    def stock(self, module, key=None):
        arg = f", '{key}'" if key else ''
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('{module}', 'stock'{arg})") or []}

    def crafts(self, module):
        return {c['key']: c for c in self.s.pyev(f"NS.ask('{module}', 'crafts', '{ME}')") or []}

    def fates(self):
        return {f['item']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}

    def chat(self, text):
        return any(text in c for c in self.s.pyev('fake.chat') or [])

    def book(self, prof, recipes, key=None, skill=1, mx=75):
        """A profession window read into a character's book (Services/Professions.lua's saved form)."""
        key = key or ME
        self.s.run(f"local c = ForeverSquireDB.modules.Professions.chars; c['{key}'] = c['{key}'] or {{}}; "
                   f"c['{key}'].books = c['{key}'].books or {{}}; "
                   f"c['{key}'].books['{prof}'] = {recipes}; c['{key}'].books['{prof}']._skill = {skill}; "
                   f"c['{key}'].books['{prof}']._max = {mx}")
        self.s.frame(1)                     # a window read is a frame of its own (asks memoised a frame see it after)

    def letters(self):
        # 11-29: the rows ask; the others' wants are worked out in the background (their first, or after a change) and
        # the rows ask again once they are said
        self.s.run("local _ = NS.ask('Mail', 'letters')")
        self.s.frame(5)
        return self.s.pyev("NS.ask('Mail', 'letters')")

    def bags(self, items):
        self.s.run('fake.bags = {[0] = {size = 16, items = {' + items + '}}}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(3)


######################################################################################################### Enchanting
class EnchantTests(Base):
    setup = ("fake.skillLines = {{'Enchanting', 100, 150}}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 9001, count = 1}}}}")

    def test_a_spare_piece_worth_more_disenchanted_is_the_quick_buttons(self):
        v = self.s.pyev("NS.ask('Enchanting', 'verdict', {item = '9001', count = 1, place = 'bags'})")
        self.assertEqual(v['fate'], 'disenchant')                         # PROF-44
        self.assertEqual(v['value'], 245)                                 # (187.5 + 90 + 10) at 95% x 90%
        self.assertEqual(v['sale'], 50)                                   # the vendor: the house has no price
        n = self.need('Enchanting', 'disenchant')
        self.assertEqual(n['words'], 'Disenchant Plated Test Chest')
        self.assertTrue(n['quick'])
        self.assertEqual(n['act'], {'type': 'spell', 'spell': 'Disenchant', 'bag': 0, 'slot': 1})   # Q-SEC-11
        self.assertIn('Strange Dust', n['why'])

    def test_the_piece_is_kept_so_selling_never_offers_it(self):
        c = self.claims('Enchanting')['9001']
        self.assertEqual((c['where'], c['count']), ('bags', 1))
        self.assertIn('sell', c['never'])
        self.assertEqual(self.fates()['9001']['fate'], 'keep')

    def test_nothing_is_armed_while_the_cast_runs(self):
        self.s.fire('UNIT_SPELLCAST_START', 'player', 'cast', 13262)
        self.s.frame(3)
        n = self.need('Enchanting', 'disenchant')
        self.assertIsNone(n.get('act'))                                   # Q-SEC-17
        self.assertTrue(n['wait'])
        self.s.fire('UNIT_SPELLCAST_STOP', 'player', 'cast', 13262)
        self.s.frame(3)
        self.assertIsNotNone(self.need('Enchanting', 'disenchant')['act'])

    def test_after_a_cast_the_next_piece_is_aimed_at_once_the_bags_are_read(self):
        self.bags('[1] = {id = 9001, count = 1}, [2] = {id = 9001, count = 1}')
        self.assertEqual(self.need('Enchanting', 'disenchant')['words'], 'Disenchant Plated Test Chest (2 pieces)')
        self.s.fire('UNIT_SPELLCAST_START', 'player', 'cast', 13262)
        self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 13262)
        self.s.frame(3)
        self.assertIsNone(self.need('Enchanting', 'disenchant').get('act'))     # Q-SEC-17: never at the slot it emptied
        self.bags('[2] = {id = 9001, count = 1}')
        self.assertEqual(self.need('Enchanting', 'disenchant')['act']['slot'], 2)

    def test_what_a_disenchant_gives_is_recorded_for_its_row(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Enchanting', 'disenchant')")
        self.s.run('fake.disenchanted(0, 1, {{10940, 3}})')
        self.s.frame(3)
        self.assertEqual(self.s.pyev("ForeverSquireDB.modules.Enchanting.account.seen['armor:20']"),
                         {'n': 1, 'mats': {'10940': 3}})                  # PROF-49
        self.assertIsNone(self.need('Enchanting', 'disenchant'))

    def test_twenty_seen_replace_the_table(self):
        self.s.run("ForeverSquireDB.modules.Enchanting.account.seen = {['armor:20'] = {n = 20, mats = {['10940'] = 60}}}")
        mats = self.s.pyev("NS.ask('Enchanting', 'mats', '9001')")
        self.assertEqual(mats, [{'item': '10940', 'chance': 1, 'yield': 3, 'learned': 20}])

    def test_the_games_refusal_is_kept(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Enchanting', 'disenchant')")
        self.s.fire('UI_ERROR_MESSAGE', 52, 'That item is not a valid target.')
        self.s.frame(3)
        self.assertIsNone(self.need('Enchanting', 'disenchant'))         # PROF-47a
        self.assertTrue(self.chat('cannot be disenchanted'))
        self.assertNotIn('9001', self.claims('Enchanting'))

    def test_the_data_list_is_never_disenchanted(self):
        self.s.run('NS.NoDisenchant = {[9001] = true}')
        self.assertIsNone(self.s.ev("NS.ask('Enchanting', 'verdict', {item = '9001', count = 1, place = 'bags'})"))

    def test_a_piece_that_sells_for_more_is_sold(self):
        self.s.run("fake.items[9001][11] = 400")                         # a vendor pays 4s: more than its materials
        self.bags('')                    # 11-29: a real loot (the piece leaves and comes back): an unchanged bag is no work
        self.bags('[1] = {id = 9001, count = 1}')
        self.assertIsNone(self.s.ev("NS.ask('Enchanting', 'verdict', {item = '9001', count = 1, place = 'bags'})"))
        self.assertIsNone(self.need('Enchanting', 'disenchant'))

    def test_the_levelers_materials_count_at_their_buying_price(self):
        self.s.run("NS.setSetting('Craft routes', 'levelEnchanting', true)")
        self.book('Enchanting', "{[7418] = {name = 'Enchant Bracer - Minor Health', learned = true, diff = 'orange', "
                                "reagents = {{item = '10940', count = 1}}}}")
        # PROF-45: the dust his leveling uses at its buying price (100), the rest at what the house nets: 187.5 + 77 + 8.5
        self.assertIn(self.s.ev("NS.ask('Enchanting', 'worth', '9001')"), (272, 273))


class EnchanterElsewhereTests(Base):
    others = {ASHGROVE: ('Corwin Ashgrove', 30, 'MAGE', {'Enchanting': (120, 150)})}
    setup = "fake.bags = {[0] = {size = 16, items = {[1] = {id = 9001, count = 1}}}}"

    def test_a_piece_worth_more_disenchanted_is_mailed_to_the_enchanter(self):
        self.assertEqual(self.s.ev("NS.ask('Enchanting', 'enchanter')"), ASHGROVE)           # PROF-46
        v = self.s.pyev("NS.ask('Enchanting', 'verdict', {item = '9001', count = 1, place = 'bags'})")
        self.assertEqual((v['fate'], v['value']), ('mail', 215))                             # MAIL-10: the stamp paid
        self.assertEqual(self.claims('Enchanting')['9001']['count'], 0)                      # it rides for the letter
        self.assertEqual(self.fates()['9001']['fate'], 'keep')
        self.assertEqual(self.stock('Enchanting', ASHGROVE)['9001']['get'], ['mail'])
        letters = self.letters()
        self.assertEqual([(l['name'], [p['item'] for p in l['parts']]) for l in letters], [('Corwin Ashgrove', ['9001'])])

    def test_a_bound_piece_is_never_mailed(self):
        self.bags('[1] = {id = 9001, count = 1, bound = true}')
        self.assertIsNone(self.s.ev("NS.ask('Enchanting', 'verdict', {item = '9001', count = 1, place = 'bags', bound = true})"))


class CarriedTests(SquireCase):
    """ArthasForever2's records, taken once by their new owners (forever/squire_convert.py)."""
    def test_the_records_are_carried_over(self):
        s = self.make(files=list(FILES))
        s.module("local _, FS = ...; FS.imported = {stamp = 1, buckets = {"
                 "Enchanting = {deSeen = {['armor:20'] = {at = 1, v = {n = 3, mats = {['10940'] = 7}}}}}, "
                 "Library = {booksDone = {['" + ME + "'] = {at = 1, v = {[79092] = true}}}, "
                 "studySpots = {account = {at = 1, v = {{map = 1455, x = 0.5, y = 0.25, zone = 'Ironforge'}}}}}, "
                 "Camping = {campItems = {account = {at = 1, v = {['279999'] = true}}}}, "
                 "Settings = {settings = {account = {at = 1, v = {fisherman = '" + ME + "'}}}}}}", name='Data/Import.lua')
        s.login()
        s.advance(1)
        self.assertEqual(s.pyev("ForeverSquireDB.modules.Enchanting.account.seen['armor:20']"), {'n': 3, 'mats': {'10940': 7}})
        self.assertEqual(s.pyev("NS.ask('Library', 'done')"), {79092: True})
        self.assertEqual(s.pyev('ForeverSquireDB.modules.Library.account.spots')[0]['x'], 50)
        self.assertTrue(s.ev("NS.ask('Camping', 'isCamp', '279999')"))
        self.assertEqual(s.ev("NS.ask('Fishing', 'fisherman')"), ME)


############################################################################################################ Library
BOOKS = [203755, 203754, 209845, 208860, 209849]
SCROLL_ITEMS = ("fake.items[300001] = {'Scroll: TOPAZ YORAK', 'l', 1, 10, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}; "
                "fake.items[300002] = {'Scroll: AZURE MOOR', 'l', 1, 20, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}; "
                "fake.items[300003] = {'Scroll of Liminal Passage', 'l', 1, 10, 0, 'Misc', 'Other', 20, '', 0, 5, 15, 0}")
BOOK_ITEMS = '; '.join(f"fake.items[{b}] = {{'Book {i}', 'l', 1, 1, 0, 'Misc', 'Other', 1, '', 0, 0, 12, 0}}"
                       for i, b in enumerate(BOOKS))


class BookTests(Base):
    setup = BOOK_ITEMS + "; fake.pos = {map = 1429, x = 0.5, y = 0.5}; fake.zone = 'Elwynn Forest'; fake.resting = false"

    def test_a_book_waits_in_the_bank_never_sold(self):
        self.bags('[1] = {id = 203755, count = 1}')
        c = self.claims('Library')['203755']
        self.assertEqual(c['where'], 'bank')                              # BAG-36a
        self.assertEqual(set(c['never']), {'sell', 'mail', 'destroy'})   # BAG-35
        self.assertEqual(self.fates()['203755']['fate'], 'bank')

    def stormwind(self, n):
        self.s.run("fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'; fake.resting = true")
        self.bags(', '.join(f'[{i + 1}] = {{id = {b}, count = 1}}' for i, b in enumerate(BOOKS[:n])))
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)
        self.s.frame(3)

    def test_in_stormwind_five_books_are_one_stop_at_garion_wendell(self):
        self.stormwind(5)
        n = self.need('Library', 'books')
        self.assertEqual(n['words'], 'Turn in 5 library books to Garion Wendell')       # BAG-36
        self.assertEqual((n['place']['map'], n['place']['x'], n['place']['y']), (1453, 48.9, 86.6))
        self.assertEqual(self.claims('Library')['203755']['where'], 'bags')

    def test_four_books_wait(self):
        self.stormwind(4)
        self.assertIsNone(self.need('Library', 'books'))                 # BAG-36a: no sooner than 5
        self.assertEqual(self.claims('Library')['203755']['where'], 'bank')

    def test_the_books_turned_in_are_read_from_the_quest_flags(self):
        self.s.run('fake.completed = {79092}')
        self.s.fire('QUEST_TURNED_IN', 79092)
        self.s.advance(2)
        self.stormwind(5)
        self.assertEqual(self.s.pyev("NS.ask('Library', 'done')"), {79092: True})
        self.assertIsNone(self.need('Library', 'books'))                 # only 4 left to turn in
        self.assertIn('turned in already', self.claims('Library')['203755']['why'])


class ScrollTests(Base):
    setup = (SCROLL_ITEMS + "; fake.book = {{'Comprehend Scroll', '', 1296017}}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 300001, count = 1}, [2] = {id = 300002, count = 1}}}}")

    def test_the_mage_reads_a_scroll_on_the_quick_button(self):
        n = self.need('Library', 'comprehend')
        self.assertTrue(n['quick'])                                       # BAG-37
        self.assertEqual(n['words'], 'Comprehend Scroll: TOPAZ YORAK')
        self.assertEqual(n['act'], {'type': 'spell', 'spell': 'Comprehend Scroll', 'bag': 0, 'slot': 1})
        self.assertEqual(self.claims('Library')['300001']['where'], 'bags')
        self.assertIn('sell', self.claims('Library')['300001']['never'])

    def test_a_refused_scroll_and_any_harder_one_wait_in_the_bank(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Library', 'comprehend')")
        self.s.fire('UI_ERROR_MESSAGE', 51, 'Skill not high enough.')
        self.s.frame(3)
        c = self.claims('Library')
        self.assertEqual(c['300001']['where'], 'bank')                   # BAG-37a
        self.assertEqual(c['300002']['where'], 'bank')                   # item level 20 >= 10
        self.assertIsNone(self.need('Library', 'comprehend'))
        self.assertTrue(self.chat('It waits in the bank'))
        self.s.run('fake.me.level = 26')                                  # his next level: the lowest is tried first
        self.s.fire('PLAYER_LEVEL_UP', 26)
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.claims('Library')['300001']['where'], 'bags')
        self.assertEqual(self.claims('Library')['300002']['where'], 'bank')

    def test_the_liminal_scrolls_are_kept_up_to_two_stacks(self):
        self.bags('[1] = {id = 300003, count = 20}, [2] = {id = 300003, count = 20}, [3] = {id = 300003, count = 5}')
        self.assertEqual(self.claims('Library')['300003']['count'], 40)   # BAG-37c


class ScrollsReadOnceOneReadsTests(Base):
    """BAG-37g (12-14, Sparkwright at 25: his refusals from level 14 never let go, every scroll of item level 20 or higher
    waited behind the lowest of them, BAG-37a): once the one tried first reads, the rest follow."""
    setup = (SCROLL_ITEMS + "; fake.book = {{'Comprehend Scroll', '', 1296017}}; "
             "fake.items[300004] = {'Scroll: RED SUN', 'l', 1, 20, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}; "
             "fake.items[300005] = {'Scroll: GREY OWL', 'l', 1, 20, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 300002, count = 1}, [2] = {id = 300004, count = 1}, "
             "[3] = {id = 300005, count = 1}}}}")

    def bags(self, lua):
        self.s.run(lua)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)

    def test_the_rest_follow_once_the_first_reads(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Library', 'comprehend')")
        self.s.fire('UI_ERROR_MESSAGE', 51, 'Skill not high enough.')
        self.s.frame(3)
        self.s.run('fake.me.level = 26')                                  # his next level: the lowest is tried first
        self.s.fire('PLAYER_LEVEL_UP', 26)
        self.s.advance(1)
        self.s.frame(3)
        c = self.claims('Library')
        self.assertEqual((c['300002']['where'], c['300004']['where'], c['300005']['where']), ('bags', 'bank', 'bank'))
        self.assertEqual(self.need('Library', 'comprehend')['words'], 'Comprehend Scroll: AZURE MOOR')
        self.s.run("NS.bus.publish('Director.pressed', 'Library', 'comprehend')")
        self.s.advance(5)
        self.bags('fake.bags[0].items[1] = nil')                         # it read: the scroll is gone
        c = self.claims('Library')
        self.assertEqual((c['300004']['where'], c['300005']['where']), ('bags', 'bags'))
        self.assertEqual(self.s.pyev("ForeverSquireDB.modules.Library.chars['" + ME + "'].refused") or {}, {})


class ScrollBeforeTheMailTests(Base):
    """BAG-09a (12-14, Sparkwright in Ironforge, his bags full of scrolls: "wouldn't comprehend scroll to free up bag
    space", the Quick button on the mail): with the bags tight, a scroll to read keeps the Quick button over the mail's
    things to take."""
    roomy = False

    def setUp(self):
        size = 16 if self.roomy else 2
        self.setup = (SCROLL_ITEMS + "; fake.book = {{'Comprehend Scroll', '', 1296017}}; "
                      "fake.bags = {[0] = {size = " + str(size) + ", items = {[1] = {id = 300001, count = 1}}}}; "
                      "fake.inbox = {{sender = 'Corwin Ashgrove', subject = 'Scrolls', items = {{id = 300002, count = 1}}}, "
                      "{sender = 'Corwin Ashgrove', subject = 'More', items = {{id = 300003, count = 1}}}}")
        super().setUp()
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")       # JOURNEY-19: the errands' Quick button
        self.s.run('NS.link:saved().requests = {}; NS.link.refresh()')    # Leveling's journey question at login
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(3)

    def test_the_scroll_keeps_the_quick_button(self):
        self.assertTrue(self.need('Mail', 'mail')['fillsBags'])
        self.assertTrue(self.s.pyev("NS.ask('Mail', 'bagsTight')"))       # 1 free, 2 letters to take
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Library:comprehend')


class RoomyMailFirstTests(ScrollBeforeTheMailTests):
    """JOURNEY-19 stands with room: the mailbox he stands at keeps the Quick button."""
    roomy = True

    def test_the_scroll_keeps_the_quick_button(self):
        self.assertFalse(self.s.pyev("NS.ask('Mail', 'bagsTight')"))
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Mail:mail')


class WindowOpenTests(Base):
    """JOURNEY-19q (12-14, Grimsby in town: "i couldn't sell at a vendor with the todo because when i opened the vendor it
    was stuck on trying to mail things ... wherever i'm at should always pop up with what i'm at whether vendor, mail,
    etc."): the window he has open is where he is: its own errand has the Quick button, the mailbox's beside him none."""
    setup = ("fake.items[300009] = {'Ruined Pelt', 'l', 0, 5, 0, 'Junk', 'Junk', 1, '', 0, 50, 15, 0}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 300009, count = 1}}}}; "
             "fake.inbox = {{sender = 'Corwin Ashgrove', subject = 'Dust', items = {{id = 10940, count = 1}}}}")

    def setUp(self):
        super().setUp()
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")       # JOURNEY-19: the errands' Quick button
        self.s.run('NS.link:saved().requests = {}; NS.link.refresh()')    # Leveling's journey question at login
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(3)

    def quick(self):
        return self.s.ev("NS.game.armed('Quick').id")

    def test_the_vendor_open_has_the_quick_button_over_the_mail_beside_him(self):
        self.assertEqual(self.quick(), 'Mail:mail')                        # the mailbox open: its own
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.advance(1)
        self.s.frame(3)
        self.s.run('fake.windows.merchant = true')
        self.s.fire('MERCHANT_SHOW')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.quick(), 'Vendor:sell')                      # the vendor open: its own, not the mail
        self.s.run("NS.needs.raise('Gear', 'puton', {words = 'Put on Gray Leather Boots', urgency = 'now', quick = true})")
        self.s.frame(3)
        self.assertEqual(self.quick(), 'Gear:puton')                       # JOURNEY-19o: junk after a piece to put on
        self.s.run("NS.needs.drop('Gear', 'puton')")
        self.s.frame(3)
        self.assertEqual(self.quick(), 'Vendor:sell')
        self.s.run('fake.windows.merchant = false')
        self.s.fire('MERCHANT_CLOSED')
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.quick(), 'Mail:mail')
        self.assertEqual(self.s.pyev('NS.errors'), [])


    def director(self, lua):
        return self.s.pyev("(function() local D; for m in NS.each() do if m.name == 'Director' then D = m end end; "
                           + lua + " end)()")

    def test_the_trainers_window_has_it_for_its_own_lessons(self):        # JOURNEY-19r (12-14)
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.run("fake.windows.trainer = true; fake.npc(5497, 'Jennea Cannon')")
        self.s.fire('TRAINER_SHOW')
        self.s.run("NS.needs.raise('Training', 'learn', {words = 'Learn Frost Armor', urgency = 'now'})")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.quick(), 'Training:learn')
        other = "{{owner = 'Training', key = 'riding', words = 'Train riding', place = {map = 1453, x = 60, y = 60, npc = %d}}}"
        self.assertEqual(self.director("local r = D.atWindow(" + other % 4752 + "); return r and r.key or 'none'"), 'none')
        self.assertEqual(self.director("local r = D.atWindow(" + other % 5497 + "); return r and r.key or 'none'"), 'riding')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_at_the_house_the_next_house_row_never_the_mail(self):           # JOURNEY-19r (12-14)
        self.s.run('fake.windows.mail = false')
        self.s.fire('MAIL_CLOSED')
        self.s.run('fake.openHouse()')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.director("return D.windowOpen()"), 'auction house')
        rows = ("{{owner = 'Selling', key = 'a', words = 'Post A'}, {owner = 'Mail', key = 'mail', words = 'Take mail'}, "
                "{owner = 'Selling', key = 'b', words = 'Post B'}}")
        self.assertEqual(self.director("return D.atWindow(" + rows + ").key"), 'b')     # the To do has the first
        one = "{{owner = 'Mail', key = 'mail', words = 'Take mail'}, {owner = 'Selling', key = 'a', words = 'Post A'}}"
        self.assertEqual(self.director("return D.atWindow(" + one + ").key"), 'a')
        self.s.run("NS.needs.raise('Selling', 'post:a', {words = 'Post Ruined Pelt', urgency = 'now'}); "
                   "NS.needs.raise('Selling', 'post:b', {words = 'Post Linen Cloth', urgency = 'now'})")
        self.s.advance(1)
        self.s.frame(3)
        todo, quick = self.s.ev("NS.game.armed('To do').id"), self.quick()
        self.assertEqual({todo, quick}, {'Selling:post:a', 'Selling:post:b'})      # both the house's, never the mail
        self.assertEqual(self.s.pyev('NS.errors'), [])


class ScrollToMageTests(Base):
    others = {ASHGROVE: ('Corwin Ashgrove', 30, 'MAGE', {})}
    setup = (SCROLL_ITEMS + "; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 300001, count = 1}, [2] = {id = 300002, count = 1}}}}")

    def test_two_scrolls_wait_and_three_go_to_the_mage(self):
        self.assertEqual(self.claims('Library')['300001']['where'], 'any')
        self.assertEqual(self.s.pyev("NS.ask('Mail', 'letters')"), [])
        self.s.run("fake.items[300004] = {'Scroll: RED SUN', 'l', 1, 10, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}")
        self.bags('[1] = {id = 300001, count = 1}, [2] = {id = 300002, count = 1}, [3] = {id = 300004, count = 1}')
        self.assertEqual(self.claims('Library')['300001']['count'], 0)    # BAG-37: once 3 wait
        self.s.run('fake.windows.mail = true')                             # OTHER-11f: the mage's claims, fresh at a
        self.s.fire('MAIL_SHOW')                                           # mailbox (away from one: 30 s at most)
        self.s.advance(1)
        self.s.frame(5)
        letters = self.letters()
        self.assertEqual(sorted(p['item'] for p in letters[0]['parts']), ['300001', '300002', '300004'])

    def test_a_scroll_on_its_way_never_cancels_one_still_held(self):
        # BAG-37f (12-09: Brightwell's second Sthenic Lunate stayed home, the first still in the mage's mailbox)
        self.s.run("fake.items[300004] = {'Scroll: RED SUN', 'l', 1, 10, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}")
        self.bags('[1] = {id = 300001, count = 1}, [2] = {id = 300002, count = 1}, [3] = {id = 300004, count = 1}')
        self.s.run("for m in NS.each() do if m.name == 'Mail' then m:saved().transit = {['" + ASHGROVE + "'] = "
                   "{{item = '300001', count = 1, at = 0, from = 'x'}}} end end")
        self.assertEqual(self.stock('Library', ASHGROVE)['300001']['bags'], 2)       # the one on its way and the one held
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.frame(5)
        letters = self.letters()
        self.assertEqual(sorted(p['item'] for p in letters[0]['parts']), ['300001', '300002', '300004'])


class ScrollToMageAppPlanTests(ScrollToMageTests):
    """OTHER-18c (12-09, "why is he not sending his gear and scrolls to the characters that need them"): the mage's bag plan
    is the app's (OTHER-18a), and the app knows no Forever scroll by name: the letter still takes them."""
    setup = ScrollToMageTests.setup + (
        "; NS.appPlans = {t = {version = NS.game.version(), keys = {['" + ME + "'] = true}, "
        "bags = {['" + ASHGROVE + "'] = {w = {}, lists = {claims = {}, stock = {}}}}}}")

    def test_the_mages_plan_is_the_apps(self):
        self.assertEqual((self.s.pyev("(NS.ask('Bags', 'fromApp'))") or {}).get('n'), 1)


class ScrollsInTheBankTests(Base):
    """BAG-37e (12-09: Brightwell's 6 scrolls in the bank, never mailed): once 3 wait, those in the bank come out for the
    letter to the mage."""
    others = {ASHGROVE: ('Corwin Ashgrove', 30, 'MAGE', {})}
    setup = (SCROLL_ITEMS + "; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 300001, count = 1}}}}; "
             "fake.bank = {[-1] = {size = 28, items = {[1] = {id = 300002, count = 1}, [2] = {id = 300003, count = 1}}}}")

    def test_the_banks_scrolls_come_out_for_the_mage(self):
        self.s.run("fake.items[300003] = {'Scroll: RED SUN', 'l', 1, 10, 0, 'Misc', 'Other', 1, '', 0, 5, 15, 0}; "
                   "fake.windows.bank = true; fake.npc(2455, 'Olivia Burnside')")
        self.s.fire('BANKFRAME_OPENED')
        self.s.advance(1)
        self.s.frame(3)
        c = self.claims('Library')
        self.assertEqual((c['300002']['count'], c['300002']['where']), (1, 'bags'))
        self.assertIn('out of the bank for the mail', c['300002']['why'])
        self.assertIn('BAG-37e', c['300002']['why'])
        self.assertEqual(c['300001']['count'], 0)                         # in the bags already: it goes


class StudyTests(Base):
    setup = ("fake.items[17056] = {'Light Feather', 'l', 1, 1, 0, 'Reagent', 'Reagent', 20, '', 0, 1, 15, 0}; "
             "fake.book = {{'Study', '', 1296100}}; fake.spellNames[1296100] = 'Study'; "
             "fake.pos = {map = 1453, x = 0.489, y = 0.866}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 17056, count = 4}}}}")

    def test_in_the_library_study_is_the_quick_button(self):
        n = self.need('Library', 'study')
        self.assertTrue(n['quick'])                                       # BAG-38c
        self.assertEqual(n['act'], {'type': 'spell', 'spell': 'Study'})
        self.assertEqual(self.stock('Library')['17056']['bags'], 10)     # BAG-38a

    def test_elsewhere_in_town_it_is_a_stop_and_a_cast_rests_it_an_hour(self):
        self.s.run('fake.pos = {map = 1453, x = 0.6, y = 0.6}')
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)
        self.s.frame(3)
        n = self.need('Library', 'study')
        self.assertFalse(n.get('quick'))                                  # BAG-38b: a stop in a library town
        self.assertEqual(n['place']['map'], 1453)
        self.s.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast', 1296100)
        self.s.frame(3)
        self.assertIsNone(self.need('Library', 'study'))
        self.assertEqual(len(self.s.pyev('ForeverSquireDB.modules.Library.account.spots')), 1)   # a spot learned

    def test_out_of_a_library_town_nothing(self):
        self.s.run("fake.pos = {map = 1429, x = 0.5, y = 0.5}; fake.zone = 'Elwynn Forest'")
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(1)
        self.s.frame(3)
        self.assertIsNone(self.need('Library', 'study'))


############################################################################################################ Potions
POTION_ITEMS = ("fake.items[118] = {'Minor Healing Potion', 'l', 1, 5, 1, 'Consumable', 'Potion', 5, '', 0, 5, 0, 1}; "
                "fake.items[2447] = {'Peacebloom', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 2, 7, 9}; "
                "fake.items[765] = {'Silverleaf', 'l', 1, 5, 0, 'Trade Goods', 'Herb', 20, '', 0, 2, 7, 9}; "
                "fake.items[3371] = {'Empty Vial', 'l', 1, 1, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}")
MHP = ("{[2330] = {name = 'Minor Healing Potion', item = '118', learned = true, diff = 'orange', "
       "reagents = {{item = '2447', count = 1}, {item = '765', count = 1}, {item = '3371', count = 1}}}}")


class OutgrownPotionTests(Base):
    """FIGHT-40, FIGHT-04d (12-14: "when we outgrow them mail them to other characters"): bought a better potion at the
    house, the old kind goes by mail to the one of ours whose best it is."""
    others = {ASHGROVE: ('Corwin Ashgrove', 5, 'WARRIOR', {})}
    prices = MATS + ", ['858'] = {300, 300, 500}"
    setup = ("fake.items[858] = {'Lesser Healing Potion', 'l', 1, 13, 3, 'Consumable', 'Potion', 5, '', 0, 5, 0, 1}; "
             "fake.items[1710] = {'Greater Healing Potion', 'l', 1, 31, 21, 'Consumable', 'Potion', 5, '', 0, 100, 0, 1}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 858, count = 5}, [2] = {id = 1710, count = 5}}}}")

    def test_the_outgrown_kind_is_mailed_to_whose_best_it_is(self):
        self.assertEqual(self.s.pyev("NS.ask('Supplies', 'houseBuys')"), [])            # his five Greater: none to buy
        letters = self.letters()
        self.assertEqual([(l['name'], [(p['item'], p['count']) for p in l['parts']]) for l in letters],
                         [('Corwin Ashgrove', [('858', 5)])])
        self.assertEqual(self.s.pyev('NS.errors'), [])


class PotionTests(Base):
    others = {ASHGROVE: ('Corwin Ashgrove', 2, 'WARRIOR', {})}
    guide = ("npcs = {[1387] = {'Vendy', 'A', 1, 52, 50}}, vendors = {[1387] = {3371}}, prices = {[3371] = {20, 5}}, "
             "trainers = {}, lessons = {}, places = {}")
    setup = (POTION_ITEMS + "; fake.me.level = 2; fake.skillLines = {{'Alchemy', 30, 75}}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2447, count = 3}}}}")

    def setUp(self):
        super().setUp()
        self.book('Alchemy', MHP, skill=30)
        # 11-29 (his crafting design, PROF-02 retired): Alchemy is leveled by default, so the switch changes nothing; the
        # book written above is told as a window read tells it
        self.s.run("NS.bus.publish('Professions.read', 'Alchemy')")
        self.s.advance(1)
        self.s.frame(3)

    def test_the_alchemist_makes_five_for_each_playing_character(self):
        self.assertEqual(self.s.ev("NS.ask('Potions', 'maker', '118')"), ME)
        c = self.crafts('Potions')['potion:118']
        self.assertEqual(c['count'], 10)                                  # FIGHT-04c: his five and Ashgrove's
        self.assertIn('Corwin Ashgrove', c['why'])
        st = self.stock('Potions')
        self.assertEqual(st['2447']['bags'], 10)                          # PROF-40: this visit's parts ride in the bags
        self.assertEqual(st['3371']['get'], ['bank', 'vendor'])
        self.assertIsNotNone(self.need('Professions', 'craft:Potions:potion:118'))

    def test_supplies_stocks_the_top_potion_by_mail_and_none_is_bought_at_the_house(self):
        st = {e['kind']: e for e in self.s.pyev(f"NS.ask('Supplies', 'stock', '{ASHGROVE}')")}
        self.assertEqual((st['potion']['item'], st['potion']['bags'], st['potion']['bank']), (118, 5, 0))
        self.assertIsNone(self.s.ev("NS.ask('Supplies', 'neverAtHouse', 118)"))          # FIGHT-04d (12-14)
        self.assertEqual(self.s.ev("NS.ask('Supplies', 'neverAtHouse', 1251)"), 'a bandage')

    def test_what_he_made_for_the_others_is_mailed(self):
        self.bags('[1] = {id = 118, count = 5}, [2] = {id = 118, count = 5}')
        self.assertEqual(self.claims('Potions')['118']['count'], 0)       # rides for the letter, never banked
        self.assertEqual(self.fates()['118']['fate'], 'keep')
        letters = self.letters()
        self.assertEqual([(l['name'], [(p['item'], p['count']) for p in l['parts']]) for l in letters],
                         [('Corwin Ashgrove', [('118', 5)])])


class PotionHerbTests(Base):
    others = {ASHGROVE: ('Corwin Ashgrove', 2, 'MAGE', {'Alchemy': (30, 75)})}
    guide = PotionTests.guide
    setup = POTION_ITEMS + "; fake.me.level = 2; fake.bags = {[0] = {size = 16, items = {[1] = {id = 2447, count = 10}}}}"

    def test_the_herbs_go_to_the_alchemist(self):
        self.book('Alchemy', MHP, key=ASHGROVE, skill=30)
        self.assertEqual(self.s.ev("NS.ask('Potions', 'maker', '118')"), ASHGROVE)
        st = self.stock('Potions', ASHGROVE)
        self.assertEqual((st['2447']['bags'], st['2447']['get']), (10, ['mail']))   # MAIL-05b
        self.assertNotIn('3371', st)                                      # MAIL-06: a vendor's part each buys itself
        # MAIL-32 (11-30): under level 15 only a full stack goes, and his 10 herbs are half one: no letter yet
        self.assertEqual(self.letters(), [])

    def test_none_is_made_when_he_cannot_make_the_top_one(self):
        self.s.run('fake.me.level = 5')                                   # his top is Lesser Healing (level 3)
        self.s.fire('PLAYER_LEVEL_UP', 5)
        self.s.advance(1)
        self.book('Alchemy', MHP, key=ASHGROVE, skill=30)
        orders = self.s.pyev("NS.ask('Potions', 'orders')")
        self.assertNotIn('858', orders or {})                             # never a lesser one for him


########################################################################################################## First Aid
FA_ITEMS = ("fake.items[3531] = {'Heavy Wool Bandage', 'l', 1, 20, 0, 'Consumable', 'Bandage', 20, '', 0, 10, 0, 7}; "
            "fake.items[2592] = {'Wool Cloth', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 10, 7, 5}; "
            "fake.items[16084] = {'Expert First Aid - Under Wraps', 'l', 1, 30, 0, 'Recipe', 'Book', 1, '', 0, 0, 9, 7}")
HWB = "{[7929] = {name = 'Heavy Wool Bandage', item = '3531', learned = true, diff = 'yellow', reagents = {{item = '2592', count = 2}}}}"


class FirstAidTests(Base):
    guide = ("npcs = {[2805] = {'Deneb Walker', 'A', 1, 27, 58}}, vendors = {}, prices = {}, trainers = {}, lessons = {}, places = {}")
    setup = (FA_ITEMS + "; fake.me.class = {'Warrior', 'WARRIOR', 1}; fake.skillLines = {{'First Aid', 80, 150}}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 2592, count = 20}}}}")

    def setUp(self):
        super().setUp()
        self.book('First Aid', HWB, skill=80, mx=150)
        self.bags('[1] = {id = 2592, count = 20}')

    def test_five_bandages_are_made_where_he_stands(self):
        st = {e['kind']: e for e in self.s.pyev("NS.ask('Supplies', 'stock')")}
        self.assertEqual(st['bandage']['item'], 3531)                    # FIGHT-03b: his First Aid makes it
        c = self.crafts('First Aid')['bandage']
        self.assertEqual((c['count'], c['anywhere']), (5, True))         # FIGHT-03, MONEY-23
        n = self.need('Professions', 'craft:First Aid:bandage')
        self.assertEqual(n['words'], 'Open First Aid: make Heavy Wool Bandage')

    def test_the_cloth_for_them_is_kept(self):
        c = self.claims('First Aid')['2592']
        self.assertEqual((c['count'], c['where']), (10, 'bags'))          # FIGHT-03c
        self.assertIn('sell', c['never'])

    def test_without_the_cloth_no_bandage_is_stocked(self):
        self.bags('')
        st = {e['kind']: e for e in self.s.pyev("NS.ask('Supplies', 'stock')")}
        self.assertNotIn('bandage', st)                                   # FIGHT-03b: nothing on a guess
        self.assertEqual(self.crafts('First Aid'), {})

    def test_the_expert_book_is_pointed_at_then_learned_from_the_bags(self):
        self.s.run("NS.setSetting('Craft routes', 'levelFirstAid', true); fake.skillLines = {{'First Aid', 150, 150}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)
        self.s.frame(3)
        n = self.need('First Aid', 'rank')
        self.assertEqual(n['words'], 'Expert First Aid: a book')          # PROF-09, 09a
        self.assertEqual(n['place']['name'], 'Deneb Walker')
        self.bags('[1] = {id = 16084, count = 1}')
        n = self.need('First Aid', 'learn')
        self.assertTrue(n['quick'])                                       # PROF-28c
        self.assertEqual(n['act'], {'type': 'item', 'item': 'item:16084'})   # OTHER-19: by its item
        self.assertIsNone(self.need('First Aid', 'rank'))
        self.assertEqual(self.claims('First Aid')['16084']['where'], 'bags')


class CookingTests(Base):
    guide = ("npcs = {[3955] = {'Shandrina', 'A', 1, 50, 50}}, vendors = {}, prices = {}, trainers = {}, lessons = {}, places = {}")
    setup = "fake.skillLines = {{'Cooking', 140, 150}}"

    def test_the_cooks_expert_cookbook(self):
        # 11-29 (his crafting design, PROF-02 retired): every character levels Cooking unless switched off, so the rank
        # book is every Cooking character's; "the cook" (experience food for the others, FIGHT-05e) is the most skilled
        self.assertEqual(self.s.ev("NS.ask('Cooking', 'cook')"), ME)
        n = self.need('Cooking', 'rank')
        self.assertEqual((n['words'], n['place']['name']), ('Expert Cooking: a book', 'Shandrina'))
        self.s.run("NS.setSetting('Craft routes', 'levelCooking', false)")    # switched off: not leveled here
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)
        self.s.frame(3)
        self.assertIsNone(self.need('Cooking', 'rank'))


############################################################################################################ Fishing
LURE_ITEMS = ("fake.items[6529] = {'Shiny Bauble', 'l', 1, 5, 0, 'Trade Goods', 'Other', 20, '', 0, 10, 0, 8}; "
              "fake.items[6532] = {'Bright Baubles', 'l', 1, 30, 0, 'Trade Goods', 'Other', 20, '', 0, 10, 0, 8}; "
              "fake.itemTips[6529] = {'Requires Fishing (1)'}; fake.itemTips[6532] = {'Requires Fishing (100)'}")


class FishingTests(Base):
    guide = ("npcs = {[1387] = {'Vendy', 'A', 1, 52, 50}}, vendors = {[1387] = {6529, 6532}}, "
             "prices = {[6529] = {100, 1}, [6532] = {500, 1}}, trainers = {}, lessons = {}, places = {}")
    setup = (LURE_ITEMS + "; fake.skillLines = {{'Fishing', 120, 150}}; "
             "fake.bags = {[0] = {size = 16, items = {[1] = {id = 6529, count = 5}}}}")

    def fisherman(self):
        self.s.run("NS.setSetting('Fishing', 'fisherman', true)")
        self.s.advance(1)
        self.s.frame(3)

    def test_the_fisherman_carries_a_stack_of_the_best_lure_a_vendor_sells(self):
        self.assertEqual(self.stock('Fishing'), {})                      # SKILL-07: only the fisherman
        self.fisherman()
        self.assertEqual(self.s.ev("NS.ask('Fishing', 'fisherman')"), ME)
        st = self.stock('Fishing')['6532']
        self.assertEqual((st['bags'], st['get']), (20, ['vendor']))       # FIGHT-43
        self.assertNotIn('6529', self.claims('Fishing'))                  # a lower lure with nobody else: sold

    def test_the_tournament_prep_rows(self):
        self.fisherman()
        start = self.s.ev("(NS.ask('Fishing', 'tourney'))")
        self.assertTrue(0 < start - self.s.ev('time()') <= 3 * 86400)    # SKILL-08: Sunday 2 pm, under 3 days off
        self.assertTrue(self.need('Fishing', 'tourneyPrep')['words'].startswith('Fishing tournament in'))
        self.assertEqual(self.need('Fishing', 'tourneySkill')['words'], 'Fishing to 150 for the tournament')
        self.assertEqual(self.stock('Fishing')['8827']['bags'], 10)       # SKILL-08c


############################################################################################################ Camping
CAMP_ITEMS = ("fake.items[279981] = {'Basic Campfire Kit', 'l', 1, 1, 0, 'Misc', 'Other', 20, '', 0, 1, 15, 0}; "
              "fake.items[279961] = {'Journeyman Campfire Kit', 'l', 1, 1, 0, 'Misc', 'Other', 20, '', 0, 1, 15, 0}; "
              "fake.items[279967] = {'Camp Tent', 'l', 1, 1, 0, 'Misc', 'Other', 5, '', 0, 1, 15, 0}; "
              "fake.items[4471] = {'Flint and Tinder', 'l', 1, 1, 0, 'Trade Goods', 'Other', 1, '', 0, 1, 7, 0}")
CAMP_BOOK = ("{[1001] = {name = 'Basic Campfire Kit', item = '279981', learned = true, diff = 'grey', header = 'Camping'}, "
             "[1002] = {name = 'Journeyman Campfire Kit', item = '279961', learned = true, diff = 'yellow', header = 'Camping'}}")


class CampTests(Base):
    setup = CAMP_ITEMS + "; fake.skillLines = {{'Cooking', 100, 150}}"

    def setUp(self):
        super().setUp()
        self.book('Cooking', CAMP_BOOK, skill=100, mx=150)
        self.bags('')

    def test_the_best_campfire_he_can_place_and_make_a_stack_of_it(self):
        c = self.crafts('Camping')
        self.assertEqual(list(c), ['camp:279961'])                        # CAMP-07: Journeyman at Cooking 90
        self.assertEqual(c['camp:279961']['count'], 20)                   # CAMP-04a: a stack
        f = self.claims('Camping')['4471']
        self.assertEqual((f['where'], f['count']), ('bags', 1))           # CAMP-10: out of the bank to make them
        self.assertEqual(self.stock('Camping')['4471']['get'], ['bank', 'vendor'])

    def test_made_again_only_at_half_and_a_refill_runs_to_full(self):
        self.bags('[1] = {id = 279961, count = 20}')
        self.assertEqual(self.crafts('Camping'), {})
        self.assertEqual(self.claims('Camping')['4471']['where'], 'bank')   # CAMP-10: back in the bank
        self.bags('[1] = {id = 279961, count = 12}')
        self.assertEqual(self.crafts('Camping'), {})                      # above half: nothing
        self.bags('[1] = {id = 279961, count = 10}')
        self.assertEqual(self.crafts('Camping')['camp:279961']['count'], 10)   # CAMP-04a: at half, back to 20
        self.bags('[1] = {id = 279961, count = 14}')
        self.assertEqual(self.crafts('Camping')['camp:279961']['count'], 6)    # CAMP-05a: a refill begun runs to full

    def test_another_camp_item_is_five(self):
        self.book('Engineering', "{[1003] = {name = 'Camp Tent', item = '279967', learned = true, diff = 'grey', header = 'Camping'}}")
        self.bags('[1] = {id = 279967, count = 1}')
        self.assertEqual(self.crafts('Camping')['camp:279967']['count'], 4)    # CAMP-05: four more at one left
        self.assertEqual(self.claims('Camping')['279967']['count'], 5)


############################################################################################################## Rogue
POISON_ITEMS = ("fake.items[6947] = {'Instant Poison', 'l', 1, 20, 20, 'Consumable', 'Other', 20, '', 0, 5, 0, 8}; "
                "fake.items[2928] = {'Dust of Decay', 'l', 1, 5, 0, 'Reagent', 'Reagent', 20, '', 0, 5, 15, 0}; "
                "fake.items[3371] = {'Empty Vial', 'l', 1, 1, 0, 'Trade Goods', 'Other', 20, '', 0, 1, 7, 11}")


class PoisonTests(Base):
    setup = POISON_ITEMS + "; fake.me.class = {'Rogue', 'ROGUE', 4}; fake.me.level = 22; fake.skillLines = {{'Poisons', 40, 110}}"

    def setUp(self):
        super().setUp()
        self.book('Poisons', "{[8681] = {name = 'Instant Poison', item = '6947', learned = true, diff = 'yellow', "
                             "reagents = {{item = '2928', count = 1}, {item = '3371', count = 1}}}}", skill=40, mx=110)
        self.bags('')

    def test_two_stacks_are_made_from_bought_reagents(self):
        c = self.crafts('Rogue')['poison:6947']
        self.assertEqual((c['count'], c['prof'], c['spell']), (40, 'Poisons', 8681))   # FIGHT-24, 27
        st = self.stock('Rogue')
        self.assertEqual((st['2928']['bags'], st['2928']['get']), (40, ['bank', 'vendor']))   # FIGHT-28
        self.assertEqual(st['3371']['bags'], 40)
        n = self.need('Professions', 'craft:Rogue:poison:6947')
        self.assertEqual(n['wait'], 'Its reagents are not in your bags')  # FIGHT-28: a make waits for them

    def test_made_again_once_down_to_a_stack(self):
        self.bags('[1] = {id = 6947, count = 20}, [2] = {id = 6947, count = 1}')
        self.assertEqual(self.crafts('Rogue'), {})
        self.bags('[1] = {id = 6947, count = 20}')
        self.assertEqual(self.crafts('Rogue')['poison:6947']['count'], 20)


if __name__ == '__main__':
    unittest.main()
