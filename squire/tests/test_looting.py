"""Looting (squire/spec/items.md, BAG-19..28): with the bags full, the cheapest stack nothing keeps is destroyed in his
click when the loot is worth more (or a quest's), the loot taken 0.3 s later; never blue, claimed or quest items;
"Keep instead" spares the stack for this loot window only; an Open or Comprehend row comes before a destroy (BAG-09)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'ItemList']
FULL = ("fake.items[4865] = {'Ruined Pelt', 'l', 0, 1, 1, 'Junk', 'Junk', 20, '', 0, 5}; "
        "fake.items[2589] = {'Linen Cloth', 'l', 1, 5, 0, 'Trade Goods', 'Cloth', 20, '', 0, 13}; "
        "fake.items[2592] = {'Wool Cloth', 'l', 1, 15, 0, 'Trade Goods', 'Cloth', 20, '', 0, 33}; "
        "fake.items[4306] = {'Silk Cloth', 'l', 1, 25, 0, 'Trade Goods', 'Cloth', 20, '', 0, 150}; "
        "fake.items[9999] = {'Blue Ring', 'l', 3, 25, 20, 'Armor', 'Misc', 1, 'INVTYPE_FINGER', 0, 1}; "
        "fake.bags = {[0] = {size = 3, items = {[1] = {id = 4865, count = 1}, [2] = {id = 2592, count = 20}, "
        "[3] = {id = 9999, count = 1}}}}")


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')
        self.s.run(FULL)
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def loot(self, loot):
        self.s.run('fake.loot = ' + loot)
        self.s.fire('LOOT_OPENED')
        self.s.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.')
        self.s.advance(0.5)
        self.s.frame(2)

    def acts(self):
        return [tuple(a) for a in (self.s.pyev('fake.acts') or [])]


class LootTests(Base):
    def test_a_better_loot_offers_the_cheapest_stack_and_his_click_swaps_them(self):
        self.loot("{{id = 4306, name = 'Silk Cloth', count = 2}}")
        self.assertTrue(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIn('Destroy Ruined Pelt (5c) to loot Silk Cloth x2 (3s 0c)', self.s.ev('ForeverSquireLoot.regions[2]:GetText()'))
        self.s.run('fake.click(ForeverSquireLoot.children[1])')              # Destroy & loot
        self.assertEqual(self.acts()[-1], ('destroy', 4865))                  # in his click
        self.s.advance(0.5)
        self.assertEqual(self.acts()[-1], ('loot', 1))                        # 0.3 s later
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))

    def test_the_full_bags_error_before_the_loot_window_still_offers(self):          # 11-29, auto loot
        self.s.run("fake.loot = {{id = 4306, name = 'Silk Cloth', count = 2}}")
        self.s.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.')                # said first
        self.s.fire('LOOT_OPENED')
        self.s.advance(0.5)
        self.s.frame(2)
        self.assertTrue(self.s.ev('ForeverSquireLoot:IsShown()'))
        log = self.s.pyev("NS.ask('Looting', 'debug').log")
        self.assertTrue(any('before the loot window' in l for l in log), log)
        self.assertTrue(any(l.split(' ', 1)[1].startswith('offered: ') for l in log), log)

    def test_the_live_clients_no_slot_is_not_gear(self):                              # 11-29, Forever's client
        # Forever says INVTYPE_NON_EQUIP_IGNORE for what cannot be worn: every stack was "gear", never destroyed
        self.s.run("fake.items[4865][9] = 'INVTYPE_NON_EQUIP_IGNORE'; fake.items[2592][9] = 'INVTYPE_NON_EQUIP_IGNORE'")
        self.loot("{{id = 4306, name = 'Silk Cloth', count = 2}}")
        self.assertTrue(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIn('Destroy Ruined Pelt', self.s.ev('ForeverSquireLoot.regions[2]:GetText()'))
        fates = {f['name']: f['fate'] for f in self.s.pyev("NS.ask('Bags', 'fates')") or []}
        self.assertNotEqual(fates.get('Wool Cloth'), 'wait')                     # never "the Gear module judges it"

    def test_nothing_is_offered_for_loot_worth_less(self):
        self.loot("{{id = 2589, name = 'Linen Cloth', count = 0}}")          # 13c... the pelt is 5c: worth more
        self.s.run('fake.items[2589][11] = 1; fake.loot[1].count = 1')
        self.s.fire('LOOT_SLOT_CLEARED', 1)
        self.s.advance(0.5)
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))

    def test_a_quest_item_always_gets_room_and_blue_is_never_destroyed(self):
        self.s.run('fake.bags[0].items[1] = nil; fake.bags[0].items[1] = {id = 2589, count = 20}')
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(2)
        self.loot("{{id = 750, name = 'Tough Wolf Meat', count = 1, quest = true}}")
        offer = self.s.pyev("NS.ask('Looting', 'offer')")
        self.assertEqual(offer['victim']['item'], '2589')                    # Linen (13c x20) before Wool; never the ring
        self.assertTrue(offer['quest'])

    def test_keep_instead_spares_the_stack_for_this_loot_only(self):
        # 11-29, his decision: "Keep instead" is "don't destroy this stack for this loot": the next-cheapest is offered,
        # and nothing is remembered once the loot window closes
        self.loot("{{id = 4306, name = 'Silk Cloth', count = 10}}")             # 15s: more than the wool's 6s 60c
        self.s.run('fake.click(ForeverSquireLoot.children[2])')              # Keep instead
        self.s.frame(2)
        offer = self.s.pyev("NS.ask('Looting', 'offer')")
        self.assertEqual(offer['victim']['item'], '2592')                    # the pelt is spared: Wool is next
        self.s.run('fake.click(ForeverSquireLoot.children[2])')              # Keep instead, again
        self.s.frame(2)
        self.assertIsNone(self.s.pyev("NS.ask('Looting', 'offer')"))         # nothing else may go: no offer
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIsNone(self.s.pyev("NS.ask('Looting', 'claims')"))        # no holding bin of its own
        self.s.fire('LOOT_CLOSED')
        self.loot("{{id = 4306, name = 'Silk Cloth', count = 10}}")             # the next loot window
        self.assertEqual(self.s.pyev("NS.ask('Looting', 'offer')")['victim']['item'], '4865')   # the pelt again

    def test_the_old_saved_bin_is_cleared_on_load(self):
        saved = self.s.logout()
        key = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
        s2 = self.make(plugs=PLUGS, saved=saved, before=None)
        s2.run(f"ForeverSquireDB.modules.Looting.chars['{key}'].bin = {{['4865'] = true}}")
        s2.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')
        s2.run(FULL)
        s2.login()
        s2.advance(4)
        s2.frame(2)
        self.assertIsNone(s2.ev(f"ForeverSquireDB.modules.Looting.chars['{key}'].bin"))
        n = [x['need'] for x in s2.pyev('NS.needs.list()') if x['owner'] == 'Looting'][0]
        self.assertEqual(n['words'], 'Bags full: destroy Ruined Pelt (5c)')       # the pelt is no longer kept

    def test_opening_comes_before_destroying_for_room(self):
        # BAG-09: a box to open where he stands may make the room: the destroy waits for it
        self.s.run("fake.items[5523] = {'Small Barnacled Clam', 'l', 1, 10, 0, 'Miscellaneous', 'Junk', 1, '', 0, 0}; "
                   "fake.slotTips[5523] = {'<Right Click to Open>'}; fake.bags[0].items[3] = {id = 5523, count = 1}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)
        n = [x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == 'Looting'][0]
        self.assertIn('Open Small Barnacled Clam first', n['wait'])
        self.s.run("NS.bus.publish('Director.pressed', 'Looting', 'room')")
        self.assertNotIn(('destroy', 4865), self.acts())

    def test_a_bag_to_put_on_comes_before_destroying_for_room(self):
        # BAG-28d (12-05: "i have four bags i got for this character and i want to equip them all"): the bag's slots make
        # the room, so the destroy waits for it
        # (Tailoring's own answer is test_tailoring's PutOnHereTests; here it names a bag that goes on)
        self.s.run("for m in NS.each() do if m.name == 'Tailoring' then "
                   "m.answers.putOnHere = function() return 'Red Linen Bag' end end end; "
                   "for m in NS.each() do if m.name == 'Looting' then m.room() end end")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)
        n = [x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == 'Looting'][0]
        self.assertIn('Put on Red Linen Bag first', n['wait'])
        self.s.run("NS.bus.publish('Director.pressed', 'Looting', 'room')")
        self.assertNotIn(('destroy', 4865), self.acts())

    def test_with_no_loot_window_the_quick_press_destroys_one_stack(self):
        # BAG-28, UI-61 (12-01: "only quests and journey get the main todo button, destroying goes to the 2nd todo")
        n = [x['need'] for x in self.s.pyev('NS.needs.list()') if x['owner'] == 'Looting'][0]
        self.assertEqual(n['words'], 'Bags full: destroy Ruined Pelt (5c)')
        self.assertTrue(n['quick'])                                                     # the Quick button's
        self.s.run("NS.bus.publish('Director.pressed', 'Looting', 'room')")
        self.assertIn(('destroy', 4865), self.acts())


    def test_a_shot_or_a_walk_never_weighs_the_full_bags_again(self):              # 11-30 later
        # "massive stutter unplayable": bags full in the field, every arrow shot and every 25 yd weighed the bags (220 ms)
        self.s.run("NS.test = {n = 0}; for m in NS.each() do if m.name == 'Looting' then local v = m.victim; "
                   "m.victim = function(...) NS.test.n = NS.test.n + 1; return v(...) end end end")
        self.s.run("fake.pos = {map = 1429, x = 0.71, y = 0.85}")
        self.s.fire('ZONE_CHANGED')                                                     # a walk: no bag change
        self.s.frame(2)
        self.assertEqual(self.s.ev('NS.test.n'), 0)

    def test_full_bags_at_a_loot_weigh_on_the_last_whole_claims(self):                 # OTHER-11g (11-30 later)
        # "worse than before ... i was out in the field": each "Inventory is full" of an auto loot, the loot's close and
        # each bag change worked every module's claims out at once, 200-250 ms each, four in a second
        self.s.run("NS.test = {fresh = 0}; local a = NS.ask; NS.ask = function(m, k, key, fresh, ...) "
                   "if m == 'Bags' and k == 'wants' and fresh then NS.test.fresh = NS.test.fresh + 1 end "
                   "return a(m, k, key, fresh, ...) end")
        self.loot("{{id = 4306, name = 'Silk Cloth', count = 2}}")
        for _ in range(3):
            self.s.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.')
            self.s.advance(0.5)
            self.s.frame(2)
        self.s.fire('LOOT_CLOSED')
        self.s.frame(2)
        self.assertEqual(self.s.ev('NS.test.fresh'), 0)

    def test_his_click_never_destroys_a_stack_kept_since_the_offer(self):              # OTHER-11g (11-30 later)
        self.loot("{{id = 4306, name = 'Silk Cloth', count = 10}}")
        self.assertIn('Destroy Ruined Pelt', self.s.ev('ForeverSquireLoot.regions[2]:GetText()'))
        self.s.run("NS.bus.publish('Vendor panel.bin', '4865')")             # the pelt is kept now (his holding bin)
        self.s.run('fake.click(ForeverSquireLoot.children[1])')              # Destroy & loot
        self.assertNotIn(('destroy', 4865), self.acts())
        offer = self.s.pyev("NS.ask('Looting', 'offer')")
        self.assertEqual(offer['victim']['item'], '2592')                    # the next one is offered instead


MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
CRATE = "fake.items[248689] = {'Waylaid Crate: Journeyman Curiosities', 'l', 1, 25, 0, 'Miscellaneous', 'Junk', 1, '', 0, 0}"


class LeftBehindTests(Base):
    """BAG-23 and BAG-19c, rebuilt 12-03 ("invenotry full why doesn't looting work in party mode, its not destroying
    items": a Waylaid Crate no vendor buys was weighed at nothing, and the loot window just stayed)."""

    def setUp(self):
        self.s = self.make(plugs=PLUGS + ['PriceData'], ui=True)
        self.s.run('fake.pos = {map = 1429, x = 0.70, y = 0.85}')
        self.s.run(FULL)
        self.s.run(CRATE)
        self.s.run("NS.PriceData = {fields = {'ref', 'low7', 'soldDay'}, markets = {['" + MARKET + "'] = {"
                   "['248689'] = {70, 30, " + str(self.sold) + "}}}}")
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    sold = 55019                                         # his market's: about 550 a day

    def chat(self):
        return [c.split('|r ', 1)[-1] for c in self.s.pyev('fake.chat') or []]

    def test_a_crate_no_vendor_buys_is_weighed_at_the_house(self):                    # BAG-23
        self.loot("{{id = 248689, name = 'Waylaid Crate: Journeyman Curiosities', count = 1}}")
        self.assertTrue(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIn('Destroy Ruined Pelt (5c) to loot Waylaid Crate: Journeyman Curiosities (28c)',
                      self.s.ev('ForeverSquireLoot.regions[2]:GetText()'))

    def test_nothing_worth_taking_closes_the_loot_and_says_why(self):                 # BAG-19c
        self.s.run('fake.items[2589][11] = 1')
        self.loot("{{id = 2589, name = 'Linen Cloth', count = 1}}")
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIn(('closeLoot',), self.acts())
        self.assertIn('Bags full: left Linen Cloth (1c), worth less than anything in your bags (the cheapest: Ruined '
                      'Pelt, 5c).', self.chat())
        # opened again: the window says so, "Move on" only, and nothing closes by itself
        self.s.fire('LOOT_CLOSED')
        n = len(self.acts())
        self.loot("{{id = 2589, name = 'Linen Cloth', count = 1}}")
        self.assertTrue(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIn('Move on.', self.s.ev('ForeverSquireLoot.regions[2]:GetText()'))
        self.assertFalse(self.s.ev('ForeverSquireLoot.children[1]:IsShown()'))        # no Destroy & loot
        self.assertFalse(self.s.ev('ForeverSquireLoot.children[2]:IsShown()'))        # no Keep instead
        self.assertNotIn(('closeLoot',), self.acts()[n:])
        self.s.run('fake.click(ForeverSquireLoot.children[3])')                         # Move on
        self.assertEqual(self.acts()[-1], ('closeLoot',))

    def test_coin_or_a_master_looter_keeps_the_loot_open(self):                         # BAG-19c
        self.s.run('fake.items[2589][11] = 1')
        self.loot("{{id = 0, name = '5 Copper', kind = 2}, {id = 2589, name = 'Linen Cloth', count = 1}}")
        self.assertNotIn(('closeLoot',), self.acts())
        self.s.fire('LOOT_CLOSED')
        self.s.run("GetLootMethod = function() return 'master' end; fake.me.group = true")
        self.loot("{{id = 2589, name = 'Linen Cloth', count = 1}}")
        self.assertNotIn(('closeLoot',), self.acts())
        self.assertFalse([c for c in self.chat() if c.startswith('Bags full: left')], self.chat())

    def test_alone_the_loot_rule_is_never_asked(self):                                  # OTHER-23
        # 12-18, Brightwell alone in Stranglethorn: two "You aren't in a party." as a corpse closed by itself
        self.s.run("fake.asked = 0; GetLootMethod = function() fake.asked = fake.asked + 1 end; "
                   "C_PartyInfo = C_PartyInfo or {}; C_PartyInfo.GetLootMethod = GetLootMethod")
        self.s.run('fake.items[2589][11] = 1')
        self.loot("{{id = 2589, name = 'Linen Cloth', count = 1}}")
        self.assertIn(('closeLoot',), self.acts())
        self.assertEqual(self.s.pyev('fake.asked'), 0)
        self.assertIsNone(self.s.pyev('NS.game.lootRule()'))
        self.assertEqual(self.s.pyev('fake.asked'), 0)

    def test_in_gamepad_style_only_the_chat_line(self):                                 # OTHER-14f
        self.s.run('fake.style = 1; fake.items[2589][11] = 1')
        self.loot("{{id = 2589, name = 'Linen Cloth', count = 1}}")
        self.assertNotIn(('closeLoot',), self.acts())
        self.assertTrue([c for c in self.chat() if c.startswith('Bags full: left Linen Cloth')], self.chat())
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))


class PriceGuessTests(LeftBehindTests):
    """BAG-23, DATA-04: what sells less than once a day has no reliable worth: a price guess never destroys."""
    sold = 50

    def test_a_crate_no_vendor_buys_is_weighed_at_the_house(self):
        self.loot("{{id = 248689, name = 'Waylaid Crate: Journeyman Curiosities', count = 1}}")
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIn('Bags full: left Waylaid Crate: Journeyman Curiosities (no price), worth less than anything in '
                      'your bags (the cheapest: Ruined Pelt, 5c).', self.chat())


class RoomLeftTests(Base):
    """12-04, BAG-19f: Idlewood with 33 slots free, a group roll's Emblazoned Bracers left in the loot after his meat was
    taken: "told me i was full and to destroy loot". A loot that never found the bags full offers nothing."""

    def open_with_room(self):
        s = self.s
        s.run('fake.bags[0].size = 36')
        s.fire('BAG_UPDATE_DELAYED')
        s.advance(1)
        s.frame(2)
        s.run("fake.items[9998] = {'Emblazoned Bracers', 'l', 2, 30, 25, 'Armor', 'Mail', 1, 'INVTYPE_WRIST', 0, 1019}; "
              "fake.loot = {{id = 2589, name = 'Linen Cloth', count = 1}, "
              "{id = 9998, name = 'Emblazoned Bracers', count = 1, quality = 2}}")
        s.fire('LOOT_OPENED')
        s.advance(0.5)
        s.run('table.remove(fake.loot, 1)')                                   # the cloth taken, the bracers stay
        s.fire('LOOT_SLOT_CLEARED', 1)
        s.advance(0.5)
        s.frame(2)

    def test_a_piece_taken_with_room_in_the_bags_offers_nothing(self):
        self.open_with_room()
        self.assertFalse(self.s.ev('ForeverSquireLoot:IsShown()'))
        self.assertIsNone(self.s.pyev("NS.ask('Looting', 'offer')"))
        self.assertNotIn(('closeLoot',), self.acts())
        self.assertNotIn('destroy', [a[0] for a in self.acts()])
        log = self.s.pyev("NS.ask('Looting', 'debug').log")
        self.assertTrue(any('free, the loot fits' in l for l in log), log)

    def test_the_game_saying_full_still_offers(self):
        self.open_with_room()
        self.s.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.')               # a slot the game would not fill
        self.s.advance(0.5)
        self.s.frame(2)
        self.assertTrue(self.s.ev('ForeverSquireLoot:IsShown()'))


if __name__ == '__main__':
    unittest.main()
