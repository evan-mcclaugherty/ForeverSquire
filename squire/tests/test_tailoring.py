"""Tailoring (squire/spec/tailoring.md): bags for every character. Each smaller bag slot on the account becomes a make for
the tailor (BAG-12, 13), less the bags held or on their way (BAG-16); a cheaper bag the house sells is bought instead
(BAG-12a, PROF-21, MONEY-13b); the holder mails each spare to its owner (BAG-10) and the owner puts it on with the Quick
button (BAG-17, 17a)."""
import unittest

from harness import SquireCase, foundation_files

FILES = foundation_files() + ['Plugs/RecipeData.lua', 'Plugs/GuideData.lua', 'Plugs/PriceData.lua', 'Plugs/ItemList.lua']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'           # the tailor in these tests
TIDWELL = 'Corwin Tidwell-CAMWOW US2 Realm 3 PvE'
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'

ITEMS = ("fake.items[5762] = {'Red Linen Bag', 'l', 1, 15, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 100, 1, 0}; "
         "fake.items[4496] = {'Small Brown Pouch', 'l', 1, 5, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 25, 1, 0}; "
         "fake.items[9014] = {'Big Test Bag', 'l', 1, 40, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 500, 1, 0}; "
         "fake.items[5764] = {'Green Silk Pack', 'l', 1, 30, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 300, 1, 0}; "
         "fake.items[4497] = {'Heavy Brown Bag', 'l', 1, 25, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 100, 1, 0}; "
         "fake.items[253664] = {'Linen Reagent Bag', 'l', 1, 5, 0, 'Container', 'Reagent Bag', 1, 'INVTYPE_BAG', 0, 50, 1, 11}; "
         "fake.items[2996] = {'Bolt of Linen Cloth', 'l', 1, 10, 0, 'Trade Goods', 'Cloth', 20, '', 0, 40, 7, 5}; "
         "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13, 7, 5}; "
         "fake.items[2321] = {'Fine Thread', 'l', 1, 5, 0, 'Trade Goods', 'Parts', 20, '', 0, 25, 7, 11}; "
         "fake.items[2320] = {'Coarse Thread', 'l', 1, 5, 0, 'Trade Goods', 'Parts', 20, '', 0, 2, 7, 11}; "
         "fake.items[2604] = {'Red Dye', 'l', 1, 5, 0, 'Trade Goods', 'Parts', 20, '', 0, 12, 7, 11}; "
         # Q-BAG-15: the tooltip's slots (Forever's Red Linen Bag holds 8; the guide says 6)
         "fake.itemTips[5762] = {'8 Slot Bag'}; fake.itemTips[4496] = {'6 Slot Bag'}; fake.itemTips[9014] = {'14 Slot Bag'}; "
         "fake.itemTips[5764] = {'10 Slot Bag'}; fake.itemTips[4497] = {'10 Slot Bag'}; "
         "fake.itemTips[253664] = {'8 Slot Reagent Bag'}; "
         "fake.bagSizes[5762] = 8; fake.bagSizes[4496] = 6; fake.bagSizes[9014] = 14")
RED_LINEN = ("[6686] = {name = 'Red Linen Bag', item = '5762', learned = true, diff = 'yellow', reagents = "
             "{{item = '2996', count = 4}, {item = '2321', count = 1}, {item = '2604', count = 1}}}, "
             "[2963] = {name = 'Bolt of Linen Cloth', item = '2996', learned = true, diff = 'grey', reagents = "
             "{{item = '2589', count = 2}}}")
REAGENT_BAG = ("[1263006] = {name = 'Linen Reagent Bag', item = '253664', learned = true, diff = 'yellow', reagents = "
               "{{item = '2996', count = 6}, {item = '2320', count = 6}}}")
# his own four bag slots hold 14-slot bags: bigger than anything here, so only Tidwell needs bags unless a test says else
OWN_BAGS = ("fake.bags = {[0] = {size = 16, items = {}}, [1] = {size = 14, items = {}}, [2] = {size = 14, items = {}}, "
            "[3] = {size = 14, items = {}}, [4] = {size = 14, items = {}}}; "
            "for b = 1, 4 do fake.equip[30 + b] = {id = 9014} end")


def carried(level=12, bags=None, routes='', bank=None):
    """Tidwell as ArthasForever2's last read carries him: a 6-slot pouch in his first bag slot, three empty slots."""
    bags = bags or "[0] = {size = 16, items = {}}, [1] = {size = 6, family = 0, bag = '4496', items = {}}"
    ident = ("['" + TIDWELL + "'] = {at = 1, v = {name = 'Corwin Tidwell', level = " + str(level)
             + ", class = 'PALADIN', faction = 'Alliance'}}")
    held = "['" + TIDWELL + "'] = {at = 1, v = {" + bags + "}}"
    banked = (", bank = {['" + TIDWELL + "'] = {at = 1, v = {" + bank + "}}}") if bank else ''
    return ("local _, FS = ...; FS.imported = {stamp = 1, buckets = {Characters = {identity = {" + ident + "}, bags = {"
            + held + "}" + banked + "}" + routes + "}}")


class Base(SquireCase):
    level = 12
    tidwellBags = None
    tidwellBank = None
    recipes = RED_LINEN
    prices = "['2589'] = {25, 25, 500}"
    guide_bags = "[4496] = 6, [5762] = 6, [5764] = 10"
    vendors = "vendors = {[1387] = {2321, 2604, 2320}}, prices = {[2321] = {100, 1}, [2604] = {50, 1}, [2320] = {10, 1}}"
    setup = OWN_BAGS
    routes = ''
    recipeData = '{}'

    def setUp(self):
        self.s = self.make(files=list(FILES))
        self.s.module(carried(self.level, self.tidwellBags, self.routes, self.tidwellBank), name='Data/Import.lua')
        self.s.run("NS.RecipeData = {stamp = 'test', profs = " + self.recipeData + "}")
        self.s.run("NS.GuideData = {zones = {{'Stormwind City', 1453}, {'Ironforge', 1455}}, "
                   "npcs = {[1387] = {'Vendy', 'A', 1, 52, 50}}, " + self.vendors + ", trainers = {}, lessons = {}, "
                   "places = {}, bags = {" + self.guide_bags + "}}")
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {" + self.prices + "}}}")
        self.s.run(ITEMS)
        self.s.run("fake.me.level = 25; fake.pos = {map = 1453, x = 0.6, y = 0.6}; fake.zone = 'Stormwind City'; "
                   "fake.resting = true; fake.skillLines = {{'Tailoring', 80, 150}}")
        self.s.run(self.setup)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)
        if self.recipes:
            self.book('{' + self.recipes + '}')
        self.s.run("NS.bus.publish('Professions.read', 'Tailoring')")
        self.s.advance(1)
        self.s.frame(3)

    def book(self, recipes, key=ME):
        self.s.run(f"local c = ForeverSquireDB.modules.Professions.chars; c['{key}'] = c['{key}'] or {{}}; "
                   f"c['{key}'].books = c['{key}'].books or {{}}; c['{key}'].books['Tailoring'] = {recipes}; "
                   f"c['{key}'].books['Tailoring']._skill = 80; c['{key}'].books['Tailoring']._max = 150")

    def need(self, owner, key):
        for n in self.s.pyev('NS.needs.list()') or []:
            if n['owner'] == owner and n['key'] == key:
                return n['need']
        return None

    def crafts(self, key=ME):
        return {c['key']: c for c in self.s.pyev(f"NS.ask('Tailoring', 'crafts', '{key}')") or []}

    def claims(self, key=ME):
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('Tailoring', 'claims', '{key}')") or []}

    def stock(self, key=ME):
        return {str(c['item']): c for c in self.s.pyev(f"NS.ask('Tailoring', 'stock', '{key}')") or []}

    def house(self):
        return {str(c['item']): c for c in self.s.pyev("NS.ask('Tailoring', 'houseBuys')") or []}

    def bags(self, lua):
        self.s.run(lua)
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)


class MakeThenMailTests(Base):
    def test_a_smaller_slot_on_another_character_is_a_make_for_the_tailor(self):
        c = self.crafts()['bag:plain']
        self.assertEqual((c['item'], c['spell'], c['prof'], c['count']), ('5762', 6686, 'Tailoring', 4))   # BAG-12
        self.assertIn('8-slot bags for Corwin Tidwell 4', c['why'])        # Q-BAG-15: the tooltip's 8, not the guide's 6
        self.assertIsNotNone(self.need('Professions', 'craft:Tailoring:bag:plain'))      # PROF-01a: in a city
        part = self.crafts()['part:2996']
        self.assertEqual(part['count'], 16)                              # PROF-20a: the bolts from his own cloth
        st = self.stock()
        self.assertEqual((st['2996']['bags'], st['2996']['get']), (16, ['bank']))
        self.assertEqual(st['2321']['get'], ['bank', 'vendor'])          # PROF-40: a vendor's part bought in a city
        self.assertEqual(self.house()['2589']['count'], 32)              # PROF-20: the raw cloth none of ours holds
        self.assertEqual(self.crafts(TIDWELL), {})

    def test_the_made_bags_go_to_their_owner_by_mail(self):
        self.bags("for i = 1, 4 do fake.bags[0].items[i] = {id = 5762, count = 1} end")
        self.assertEqual(self.crafts(), {})                              # made: no more to make
        n = self.need('Tailoring', 'mail:' + TIDWELL)
        self.assertEqual(n['words'], 'Mail 4 Red Linen Bag to Corwin Tidwell')                 # BAG-10
        cl = self.claims()['5762']
        self.assertEqual((cl['count'], cl['where']), (4, 'bags'))        # never sold or banked before the letter
        self.assertIn('bank', cl['never'])
        self.assertIn('sell', cl['never'])
        fates = {f['item']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}
        self.assertEqual(fates['5762'], 'keep')
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.run(f"NS.bus.publish('Director.pressed', 'Tailoring', 'mail:{TIDWELL}')")
        sent = [a for a in self.s.pyev('fake.acts') if a[0] == 'sendMail']
        self.assertEqual(sent, [['sendMail', 'Corwin Tidwell', '5762x1,5762x1,5762x1,5762x1']])
        self.s.fire('MAIL_SEND_SUCCESS')
        self.bags('')
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))
        self.assertEqual(self.crafts(), {})                              # BAG-16: on their way, his own
        self.assertIn(TIDWELL, self.s.pyev('ForeverSquireDB.modules.Tailoring.account.transit'))

    def test_nothing_is_made_while_the_150_push_runs(self):
        # 11-29 (his crafting design): Crafting Mode is account-wide, its push picks itself; bag crafts wait while it is on
        self.s.run("NS.setSetting('Crafting', 'on', true)")
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(self.crafts(), {})                              # MONEY-02c
        n = self.need('Tailoring', 'paused')
        self.assertEqual(n['urgency'], 'someday')
        self.assertIn('legacy push', n['wait'])                           # 11-29: any mark's push, not only 150


class HeldBagsTests(Base):
    # Tidwell holds two Red Linen Bags unworn: they fill two of his slots (BAG-16), so two are made
    tidwellBags = ("[0] = {size = 16, items = {[1] = {item = '5762', count = 1}, [2] = {item = '5762', count = 1}}}, "
                 "[1] = {size = 6, family = 0, bag = '4496', items = {}}")

    def test_bags_held_spare_are_counted(self):
        self.assertEqual(self.crafts()['bag:plain']['count'], 2)
        cl = self.claims(TIDWELL)['5762']
        self.assertEqual(cl['count'], 2)                                 # his own: ride in his bags to go on (BAG-17)
        self.assertIn('mail', cl['never'])
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))       # nothing of ours to mail him


class HouseBagTests(Base):
    prices = "['2589'] = {25, 25, 500}, ['5764'] = {300, 300, 100}"

    def test_a_cheaper_house_bag_is_bought_instead(self):
        b = self.house()['5764']
        self.assertEqual(b['count'], 4)                                  # BAG-12a: every smaller slot, his gold affords
        self.assertIn('10-slot, for Corwin Tidwell 4', b['why'])
        self.assertIsNone(b.get('maxUnit'))                              # bigger than the tailor's: AH-43's limit only
        self.assertEqual(self.crafts(), {})                              # BAG-12: bought, not made
        wants = {w['id']: w for w in self.s.pyev("NS.ask('Buying', 'wants')") or []}
        self.assertEqual(wants['Tailoring:5764']['count'], 4)
        self.assertNotIn('2589', self.house())                           # no parts for a craft that is not made


class StarterTests(Base):
    level = 5
    prices = "['2589'] = {25, 25, 500}, ['5764'] = {300, 300, 100}"

    def test_a_character_under_ten_is_set_up_first(self):
        b = self.house()['5764']
        self.assertEqual(b['count'], 4)                                  # three empty slots first, then the pouch
        self.assertIn('Setting up Corwin Tidwell', b['why'])               # MONEY-13b
        self.assertEqual(b['minutes'], 1e6)


class VendorBagTests(Base):
    guide_bags = "[4496] = 6, [5762] = 6, [4497] = 10"
    vendors = ("vendors = {[1387] = {2321, 2604, 2320, 4497}}, "
               "prices = {[2321] = {100, 1}, [2604] = {50, 1}, [2320] = {10, 1}, [4497] = {200, 1}}")

    def test_a_vendors_bag_is_bought_once_gold_pays_for_it(self):
        spend = {a['id']: a for a in self.s.pyev("NS.ask('Tailoring', 'spend')") or []}
        self.assertEqual(spend['tailoring:vendor:4497']['cost'], 800)    # four at 2s
        self.assertTrue(self.s.ev("NS.ask('Gold', 'funded', 'tailoring:vendor:4497')"))
        st = self.stock()['4497']
        self.assertEqual((st['bags'], st['get']), (4, ['vendor']))
        wants = {str(w['item']): w for w in self.s.pyev("NS.ask('Vendor', 'wants')") or []}
        self.assertEqual(wants['4497']['short'], 4)                      # FIGHT-13's buy at the vendor that sells it
        self.assertEqual(self.house(), {})                               # a vendor's, never the house's


class ReagentBagTests(Base):
    recipes = RED_LINEN + ', ' + REAGENT_BAG

    def test_reagent_bags_the_same_way(self):
        c = self.crafts()['bag:reagent']
        self.assertEqual((c['item'], c['count']), ('253664', 2))         # BAG-13: his reagent slot and Tidwell's
        self.assertIn('reagent bags', c['why'])


class CarriedRecipesTests(Base):
    # his Tailoring window not read in ForeverSquire yet: what ArthasForever2 read of it, with Forever's recipe list
    recipes = None
    routes = (", ['Craft routes'] = {recipesKnown = {['" + ME + "'] = {at = 1, v = {Tailoring = {['6686'] = true, "
              "['2963'] = true}}}}}")
    recipeData = ("{Tailoring = {{s = 6686, i = 5762, n = 'Red Linen Bag', r = {{2996, 4, 'Bolt of Linen Cloth'}, "
                  "{2321, 1, 'Fine Thread'}, {2604, 1, 'Red Dye'}}}, {s = 2963, i = 2996, n = 'Bolt of Linen Cloth', "
                  "r = {{2589, 2, 'Linen Cloth'}}}}}")

    def test_the_tailor_is_known_from_what_af2_read_of_his_window(self):
        c = self.crafts()['bag:plain']
        self.assertEqual((c['item'], c['spell'], c['count']), ('5762', 6686, 4))           # BAG-12, never assumed
        self.assertEqual(self.crafts()['part:2996']['count'], 16)
        n = self.need('Professions', 'craft:Tailoring:bag:plain')
        self.assertEqual(n['words'], 'Open Tailoring: make Red Linen Bag')                # PROF-35: his window first


class PutOnTests(Base):
    setup = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 5762, count = 1}}}, [1] = {size = 14, items = {}}, "
             "[2] = {size = 14, items = {}}, [3] = {size = 14, items = {}}}; "
             "for b = 1, 3 do fake.equip[30 + b] = {id = 9014} end")

    def test_the_owner_puts_it_on_with_the_quick_button(self):
        n = self.need('Tailoring', 'puton')
        self.assertEqual(n['words'], 'Put on Red Linen Bag')             # BAG-17, UI-61
        self.assertTrue(n['quick'])
        self.assertEqual(self.claims()['5762']['count'], 1)
        self.s.run("NS.bus.publish('Director.pressed', 'Tailoring', 'puton')")
        self.assertIn(['putBag', 5762, 4], self.s.pyev('fake.acts'))
        self.assertEqual(self.s.ev('fake.bags[4].size'), 8)
        self.bags('')
        self.assertIsNone(self.need('Tailoring', 'puton'))


class BindBagTests(Base):
    """BAG-17b (12-14, Sparkwright at a vendor: "can't vendor becuase 2nd todo is taken up by put on reagent bag"; his
    Mageweave Reagent Bag's bind box shown and cancelled in one instant, twice): a bag that binds when put on waits on the
    cursor for the game's box; his press answers it, never a cleared cursor."""
    setup = PutOnTests.setup + '; fake.bindOnEquip[5762] = true'

    def acts(self, kind):
        return [a for a in self.s.pyev('fake.acts') or [] if a[0] == kind]

    def test_his_press_answers_the_bind_box_and_the_bag_goes_on(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Tailoring', 'puton')")
        self.assertEqual(self.acts('bindBox'), [['bindBox', 5762, 4]])
        self.assertEqual(self.acts('cancelPending'), [])
        self.assertEqual(self.acts('equipPending'), [['equipPending', 0]])    # the box's own data, as its Okay
        self.assertEqual(self.s.ev('fake.bags[4].size'), 8)
        self.assertTrue(any('it is bound to you now' in c for c in self.s.pyev('fake.chat')))

    def test_at_an_open_vendor_too(self):
        self.s.run('fake.windows.merchant = true')
        self.s.run("NS.bus.publish('Director.pressed', 'Tailoring', 'puton')")
        self.assertEqual(self.acts('cancelPending'), [])
        self.assertEqual(self.s.ev('fake.bags[4].size'), 8)

    def test_in_the_gamepad_style_the_box_stays_his(self):
        self.s.run('C_InputInterfaceStyle = {GetCurrentStyle = function() return 2 end}; '
                   'Enum.InputDeviceInterfaceType = {Gamepad = 2}')
        self.s.run("NS.bus.publish('Director.pressed', 'Tailoring', 'puton')")
        self.assertEqual(self.acts('cancelPending'), [])
        self.assertTrue(self.s.ev('StaticPopup1.shown'))                    # left up, the bag still in hand
        self.assertIsNotNone(self.s.pyev('fake.cursor'))
        self.assertTrue(any("click Okay on the game's box" in c for c in self.s.pyev('fake.chat')))


class PutOnHereTests(Base):
    """BAG-28d (12-05: "i have four bags i got for this character and i want to equip them all but i'm immediately stopped
    by 'SELL JUNK' ... for just 1 item all the time"): with the bags full, a bag of his for an empty bag slot is the room:
    Tailoring names it for the junk and the destroy."""
    setup = PutOnTests.setup

    def test_with_the_bags_full_the_bag_that_goes_on_here_is_the_room(self):
        self.bags("for slot = 2, 16 do fake.bags[0].items[slot] = {id = 2589, count = 1} end; "
                  "for b = 1, 3 do for slot = 1, 14 do fake.bags[b].items[slot] = {id = 2589, count = 1} end end")
        self.assertEqual(self.s.pyev("NS.ask('Characters', 'free')"), 0)
        self.assertEqual(self.s.pyev("NS.ask('Tailoring', 'putOnHere')"), 'Red Linen Bag')
        self.assertEqual(self.need('Tailoring', 'puton')['words'], 'Put on Red Linen Bag')
        self.s.run("NS.bus.publish('Director.pressed', 'Tailoring', 'puton')")
        self.bags('')
        self.assertIsNone(self.s.pyev("NS.ask('Tailoring', 'putOnHere')"))


class SwapTests(Base):
    setup = ("fake.bags = {[0] = {size = 16, items = {[1] = {id = 5762, count = 1}}}, "
             "[1] = {size = 6, items = {[1] = {id = 2589, count = 5}}}, [2] = {size = 14, items = {}}, "
             "[3] = {size = 14, items = {}}, [4] = {size = 14, items = {}}}; "
             "fake.equip[31] = {id = 4496}; for b = 2, 4 do fake.equip[30 + b] = {id = 9014} end")

    def test_over_a_smaller_bag_one_press_does_it_all(self):
        n = self.need('Tailoring', 'puton')
        self.assertEqual(n['words'], 'Put on Red Linen Bag')
        self.assertIn('over your 6-slot one', n['why'])                  # BAG-17a
        self.s.run("NS.bus.publish('Director.pressed', 'Tailoring', 'puton')")
        self.s.advance(3)
        self.assertEqual(self.s.ev('fake.bags[1].size'), 8)
        self.assertEqual(self.s.ev('fake.equip[31].id'), 5762)
        inside = sorted(e['id'] for e in (self.s.pyev('fake.bags[0].items') or {}).values())
        self.assertEqual(inside, [2589, 4496])                           # the cloth and the old pouch, in the backpack
        self.assertTrue(any('Put on Red Linen Bag.' in c for c in self.s.pyev('fake.chat')))

    def test_too_little_room_makes_it_a_bank_stop(self):
        self.bags("for slot = 2, 16 do fake.bags[0].items[slot] = {id = 2589, count = 1} end; "
                  "for b = 2, 4 do for slot = 1, 14 do fake.bags[b].items[slot] = {id = 2589, count = 1} end end")
        n = self.need('Tailoring', 'puton')
        self.assertIn('at the bank: 2 more free slots needed', n['words'])   # the cloth inside, then the old bag
        self.assertFalse(n.get('quick'))


# BAG-10a (12-15, "why are we holding onto all the scrolls and extra bags?": eleven 10-slot bags in four banks, each kept by
# BAG-14 for the same two 8-slot bank bags of Farstride's, none ever mailed)
TIDWELL_TWELVES = ("[0] = {size = 16, items = {}}, " + ", ".join(
    f"[{b}] = {{size = 14, family = 0, bag = '9014', items = {{}}}}" for b in range(1, 5)))


class BankSlotGiftTests(Base):
    # Tidwell' bag slots all hold 14 (counted 12): no bag slot of his takes a 10-slot bag; his bank has an 8-slot bank bag
    # and an empty bank bag slot. Sparkwright holds three spare 10-slot Heavy Brown Bags
    recipes = ''
    tidwellBags = TIDWELL_TWELVES
    tidwellBank = "[-1] = {size = 28, items = {}}, [6] = {size = 8, bag = '5762', items = {}}, slots = {owned = 2}"
    setup = OWN_BAGS + "; for i = 1, 3 do fake.bags[0].items[i] = {id = 4497, count = 1} end"

    def fates(self):
        return [f for f in self.s.pyev("NS.ask('Bags', 'fates')") or [] if str(f['item']) == '4497']

    def test_one_bag_a_bank_bag_slot_is_mailed_the_rest_sell(self):
        cl = self.claims()['4497']
        self.assertEqual((cl['count'], cl['where']), (2, 'bags'))
        self.assertIn('bank bag slot', cl['why'])
        self.assertIn('BAG-10a', cl['why'])
        n = self.need('Tailoring', 'mail:' + TIDWELL)
        self.assertEqual(n['words'], 'Mail 2 Heavy Brown Bag to Corwin Tidwell')
        self.assertIn('10 slots for their empty bank bag slot', n['why'])
        self.assertIn('10 slots for their 8-slot bank bag', n['why'])
        fates = sorted(f['fate'] for f in self.fates())
        self.assertEqual(fates, ['keep', 'keep', 'vendor'])              # the third: no slot takes it (BAG-14 no more)
        for f in self.fates():
            self.assertNotIn('BAG-14', f['why'])
        sale = [str(x['item']) for x in self.s.pyev("NS.ask('Vendor', 'saleList')") or []]
        self.assertEqual(sale.count('4497'), 1)                          # its claim's "never sold" holds for two only

    def test_bags_on_their_way_fill_his_slots(self):                     # BAG-16
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.run(f"NS.bus.publish('Director.pressed', 'Tailoring', 'mail:{TIDWELL}')")
        sent = [a for a in self.s.pyev('fake.acts') if a[0] == 'sendMail']
        self.assertEqual(sent, [['sendMail', 'Corwin Tidwell', '4497x1,4497x1']])
        self.s.fire('MAIL_SEND_SUCCESS')
        self.bags('')
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))
        self.assertNotIn('4497', self.claims())
        self.assertEqual([f['fate'] for f in self.fates()], ['vendor'])


if __name__ == '__main__':
    unittest.main()


ME_SMALL = ("fake.bags = {[0] = {size = 16, items = {}}, [1] = {size = 6, items = {}}, [2] = {size = 14, items = {}}, "
            "[3] = {size = 14, items = {}}, [4] = {size = 14, items = {}}}; "
            "fake.equip[31] = {id = 4496}; for b = 2, 4 do fake.equip[30 + b] = {id = 9014} end")
MAGEWEAVE = ("; fake.items[10050] = {'Mageweave Bag', 'l', 1, 35, 0, 'Container', 'Bag', 1, 'INVTYPE_BAG', 0, 1250, 1, 0}; "
             "fake.itemTips[10050] = {'12 Slot Bag'}; fake.bagSizes[10050] = 12")


class StarterPackTests(Base):                                                     # MONEY-13e (12-03)
    # "we need to give each new character a starter pack of gold and really nice bags." His picks: 1g; 12-slot bags,
    # ~65s each; under level 10, once
    level = 5
    prices = "['2589'] = {25, 25, 500}, ['5764'] = {300, 300, 100}, ['10050'] = {6500, 6500, 100}"
    guide_bags = "[4496] = 6, [5762] = 6, [5764] = 10, [10050] = 12"
    setup = ME_SMALL + MAGEWEAVE + "; fake.me.money = 60000"

    def test_a_new_character_gets_1g_and_four_12_slot_bags_ahead_of_all(self):
        b = self.house()['10050']
        self.assertEqual((b['count'], b['minutes']), (5, 1e6))          # his pouch, three empty slots; then his own 6
        self.assertIn('The starter pack: 12-slot bags for Corwin Tidwell 4', b['why'])
        self.assertNotIn('5764', self.house())                           # no smaller bag for its slots
        self.assertEqual(self.crafts(), {})                              # nor made
        spend = {a['id']: a for a in self.s.pyev("NS.ask('Tailoring', 'spend')") or []}
        self.assertEqual(spend['tailoring:pack:' + TIDWELL]['cost'], 10000)
        self.assertTrue(self.s.ev(f"NS.ask('Gold', 'funded', 'tailoring:pack:{TIDWELL}')"))
        self.assertTrue(self.need('Tailoring', 'mail:' + TIDWELL)['words'].startswith('Mail 1g'))

    def test_the_bought_bags_go_to_the_pack_with_its_gold_in_one_letter_once(self):
        # bought and collected: his own 6-slot would keep one (BAG-10's own-first); the pack's come first
        self.bags("for i = 1, 5 do fake.bags[0].items[i] = {id = 10050, count = 1} end")
        n = self.need('Tailoring', 'mail:' + TIDWELL)
        self.assertTrue(n['words'].startswith('Mail 4 Mageweave Bag and 1g'), n['words'])
        self.assertIsNotNone(self.need('Tailoring', 'puton'))           # the fifth goes on his own 6-slot
        self.s.run('fake.windows.mail = true')
        self.s.fire('MAIL_SHOW')
        self.s.advance(1)
        self.s.run(f"NS.bus.publish('Director.pressed', 'Tailoring', 'mail:{TIDWELL}')")
        sent = [a for a in self.s.pyev('fake.acts') if a[0] == 'sendMail']
        self.assertEqual(sent, [['sendMail', 'Corwin Tidwell', '10050x1,10050x1,10050x1,10050x1', 10000]])
        self.s.fire('MAIL_SEND_SUCCESS')
        self.bags('')
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))
        spend = {a['id'] for a in self.s.pyev("NS.ask('Tailoring', 'spend')") or []}
        self.assertNotIn('tailoring:pack:' + TIDWELL, spend)               # once
        self.assertNotIn('10050', self.house())                          # its slots are filled by what is on its way
        self.assertIn(TIDWELL, self.s.pyev('ForeverSquireDB.modules.Tailoring.account.packs'))

    def test_bags_still_in_the_house_mail_hold_the_gold_back(self):
        self.s.run("fake.inbox = {{sender = 'Stormwind Auction House', subject = 'Auction won: Mageweave Bag', "
                   "items = {{id = 10050, count = 1}, {id = 10050, count = 1}}}}; fake.windows.mail = true")
        self.s.fire('MAIL_SHOW')
        self.s.fire('MAIL_INBOX_UPDATE')
        self.s.advance(1)
        self.s.frame(3)
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))       # waits for those two in one letter
        self.assertEqual(self.house()['10050']['count'], 3)              # two of the four on their way here


    def test_while_he_farms_only_the_pack_shows(self):                              # MONEY-13f (12-03): "its not"
        self.s.run("NS.bus.publish('Companion.mode', 'Farming')")
        self.s.frame(3)
        self.assertEqual(self.s.ev("NS.ask('Director', 'mode')"), 'Farming')
        rows = [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") or []]
        self.assertTrue(any(w.startswith('Mail 1g') and 'Corwin Tidwell' in w for w in rows), rows)
        wants = {w['id']: w for w in self.s.pyev("NS.ask('Buying', 'wants')") or []}
        self.assertEqual(wants['Tailoring:10050']['count'], 4)                # the pack's; not his own fifth (FARM-50)


class StarterPackShortTests(Base):                                                # MONEY-13e: the gold falls short
    level = 5
    prices = "['2589'] = {25, 25, 500}, ['5764'] = {300, 300, 100}, ['10050'] = {6500, 6500, 100}"
    guide_bags = "[4496] = 6, [5762] = 6, [5764] = 10, [10050] = 12"
    setup = OWN_BAGS + MAGEWEAVE + "; fake.me.money = 5000"

    def test_its_slots_wait_for_the_pack(self):
        self.assertNotIn('5764', self.house())                           # no smaller bag bought for them
        self.assertNotIn('10050', self.house())
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))


class TwelveIsEnoughTests(Base):
    # BAG-12b (12-08: "i don't think our characters need more than 12 slot bags for bags and bank"): the 14-slot bag is
    # the most slots for the gold, but a bag counts for at most 12: the 12-slot Mageweave is bought
    prices = "['2589'] = {25, 25, 500}, ['5764'] = {300, 300, 100}, ['10050'] = {6500, 6500, 100}, ['9014'] = {500, 500, 100}"
    guide_bags = "[4496] = 6, [5762] = 6, [5764] = 10, [10050] = 12, [9014] = 14"
    setup = OWN_BAGS + MAGEWEAVE + "; fake.me.money = 100000"

    def test_nothing_past_12_slots_is_bought(self):
        house = self.house()
        self.assertNotIn('9014', house)
        self.assertEqual(house['10050']['count'], 4)                     # his pouch, three empty slots
        self.assertIn('12-slot', house['10050']['why'])


class TwelveIsEnoughHeldTests(Base):
    # Tidwell wears four 12-slot bags; Sparkwright holds a spare 14-slot bag: it adds nothing to anyone (BAG-12b)
    tidwellBags = ("[0] = {size = 16, items = {}}, [1] = {size = 12, family = 0, bag = '10050', items = {}}, "
                 "[2] = {size = 12, family = 0, bag = '10050', items = {}}, [3] = {size = 12, family = 0, bag = '10050', "
                 "items = {}}, [4] = {size = 12, family = 0, bag = '10050', items = {}}")
    setup = OWN_BAGS + MAGEWEAVE + "; fake.bags[0].items[1] = {id = 9014, count = 1}"

    def test_a_spare_past_12_goes_to_no_one(self):
        self.assertEqual(self.s.pyev("NS.ask('Tailoring', 'whom', '9014')") or [], [])
        self.assertIsNone(self.need('Tailoring', 'mail:' + TIDWELL))
        self.assertEqual(self.crafts(), {})                              # every slot at 12 or more: nothing made


class TwelveIsEnoughTailorTests(Base):
    # the tailor knows a 14-slot bag too: it makes its biggest at 12 or under (BAG-12b), here the 8-slot Red Linen Bag
    recipes = RED_LINEN + (", [9999] = {name = 'Big Test Bag', item = '9014', learned = true, diff = 'yellow', reagents = "
                           "{{item = '2996', count = 4}}}")

    def test_the_tailor_makes_nothing_past_12_slots(self):
        self.assertEqual(self.crafts()['bag:plain']['item'], '5762')


# BAG-13a (12-08: "everyone should have a 12 slot reagent bag yes"): Forever's own reagent bags, known by the recipes that
# make them; the game's instant answer says what each is (stubbed here for these two only), its tooltip the slots
REAGENT_HOUSE = ("; fake.items[253973] = {'Silk Reagent Bag', 'l', 1, 25, 0, 'Container', 'Reagent Bag', 1, 'INVTYPE_BAG', 0, "
                 "400, 1, 11}; fake.items[254035] = {'Mageweave Reagent Bag', 'l', 1, 35, 0, 'Container', 'Reagent Bag', 1, "
                 "'INVTYPE_BAG', 0, 600, 1, 11}; fake.itemTips[253973] = {'12 Slot Reagent Bag'}; "
                 "fake.itemTips[254035] = {'14 Slot Reagent Bag'}; "
                 "GetItemInfoInstant = function(id) id = tonumber(id); local it = (id == 253973 or id == 254035) and fake.items[id]; "
                 "if it then return id, it[6], it[7], it[9], 0, it[12], it[13] end end")


class ReagentHouseTests(Base):
    recipeData = "{Tailoring = {{i = 253973, n = 'Silk Reagent Bag'}, {i = 254035, n = 'Mageweave Reagent Bag'}}}"
    prices = "['2589'] = {25, 25, 500}, ['253973'] = {3000, 3000, 100}, ['254035'] = {3500, 3500, 100}"
    setup = OWN_BAGS + REAGENT_HOUSE + "; fake.me.money = 100000"

    def test_a_12_slot_reagent_bag_is_bought_for_every_smaller_reagent_slot_and_none_bigger(self):
        house = self.house()
        self.assertNotIn('254035', house)                                # 14 slots: past 12 (BAG-13a)
        b = house['253973']
        self.assertEqual(b['count'], 2)                                  # his empty reagent slot and Tidwell's
        self.assertIn('reagent bags', b['why'])
        self.assertIn('12-slot', b['why'])
        self.assertIn('BAG-13a', b['why'])
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


# BAG-13b (12-09, "why are you having me buy 6 slot reagent bags when there are much bigger reagent bags?"): the house's
# 6-slot Linen Reagent Bag at 4s 38c is never bought over its 12-slot one, however much cheaper a slot
LINEN_HOUSE = ("; fake.items[253664] = {'Linen Reagent Bag', 'l', 1, 10, 0, 'Container', 'Reagent Bag', 1, 'INVTYPE_BAG', 0, "
               "100, 1, 11}; fake.itemTips[253664] = {'6 Slot Reagent Bag'}; "
               "local inst = GetItemInfoInstant; GetItemInfoInstant = function(id) local it = tonumber(id) == 253664 and "
               "fake.items[253664]; if it then return 253664, it[6], it[7], it[9], 0, it[12], it[13] end; return inst(id) end")


class ReagentBiggestTests(Base):
    recipeData = ("{Tailoring = {{i = 253664, n = 'Linen Reagent Bag'}, {i = 253973, n = 'Silk Reagent Bag'}, "
                  "{i = 254035, n = 'Mageweave Reagent Bag'}}}")
    prices = ("['2589'] = {25, 25, 500}, ['253664'] = {438, 438, 100}, ['253973'] = {3000, 3000, 100}, "
              "['254035'] = {3500, 3500, 100}")
    setup = OWN_BAGS + REAGENT_HOUSE + LINEN_HOUSE + "; fake.me.money = 100000"

    def test_the_12_slot_reagent_bag_never_a_smaller_one_cheaper_a_slot(self):
        house = self.house()
        self.assertNotIn('253664', house)                                # 6 slots at 4s 38c: never
        self.assertEqual(house['253973']['count'], 2)                    # the 12-slot one, for both slots
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_while_the_gold_is_short_of_it_none_is_bought(self):
        self.s.run('fake.me.money = 2500')
        self.s.fire('PLAYER_MONEY')
        self.s.advance(2)
        self.s.frame(3)
        house = self.house()
        self.assertNotIn('253664', house)
        self.assertNotIn('253973', house)


class ReagentTwelveTailorTests(Base):
    # the tailor knows a 14-slot reagent bag too: it makes its biggest at 12 or under, here the Linen Reagent Bag
    recipes = RED_LINEN + ', ' + REAGENT_BAG + (", [1263007] = {name = 'Mageweave Reagent Bag', item = '254035', "
                                                "learned = true, diff = 'yellow', reagents = {{item = '2996', count = 4}}}")
    setup = OWN_BAGS + REAGENT_HOUSE

    def test_the_tailor_makes_no_reagent_bag_past_12_and_one_counts_for_12(self):
        self.assertEqual(self.crafts()['bag:reagent']['item'], '253664')
        self.assertEqual(self.s.ev("NS.ask('Tailoring', 'counted', 14, 'reagent')"), 12)
        self.assertEqual(self.s.ev("NS.ask('Tailoring', 'counted', 8, 'reagent')"), 8)
