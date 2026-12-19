"""The finder and the companion's Find menu (docs/history/REDESIGN.md step E: one click points the arrow at the nearest
one): places, trainers and vendors by kind, live captures first then the guide (DATA-09, DATA-10),
guide positions corrected from the NPCs he has met (DATA-11), his faction's house only (AH-63), a boat
leg first across the sea (UI-27), in the mock client. The harness is test_window.py's."""
import unittest

from test_window import WindowCase, ME


class NearestPlaceTests(WindowCase):
    def test_one_click_pins_the_nearest_mailbox(self):
        self.login()
        text = self.ev("(F.go('mailbox'))")
        self.assertEqual(text, 'Mailbox: 500 yd, about 1 min.')
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Mailbox')
        self.assertTrue(self.ev('NS2.Arrow.state.pin.manual'))                      # his own pin leads (UI-25)
        self.assertTrue(self.ev('M.supertrack'))                                    # the map pin (Q-MAP-08)
        self.assertEqual(self.ev('NS2.Companion.state.status'), text)              # said on the companion

    def test_only_the_nearest_few_are_asked_of_shortest_path(self):
        # ROUTE-07b (11-27: "clicking on Find > Mailbox completely froze the game")
        self.login()
        self.run_lua("""T_asked, T_total = 0, 0
            local h = NS2.Pos.read()
            local list = {}
            for i = 1, 8 do list[i] = {map = h.map, x = 0.1 + i * 0.05, y = 0.3, wx = (h.wx or 0) + i * 40, wy = h.wy or 0,
                continent = h.continent, zone = h.zone} end
            NS2.store:set('place', 'mailbox', list)
            NS2.Route = NS2.Route or {}
            T_old = NS2.Route.seconds
            NS2.Route.seconds = function(p, here, noAsk) T_total = T_total + 1; if not noAsk then T_asked = T_asked + 1 end end
            T_list = NS2.Find.list('mailbox')
            NS2.Route.seconds = T_old""")
        self.assertGreater(self.ev('#T_list'), 4)
        self.assertLessEqual(self.ev('T_asked'), 4)                                  # the nearest 4 only
        self.assertGreater(self.ev('T_total'), self.ev('T_asked'))

    def test_an_item_lists_its_sellers_nearest_first(self):
        # UI-44g (11-27: "i now searched for rune of teleportion and it completely froze my screen ... came back with nothing
        # pointed to")
        self.login()
        self.run_lua("""local h = NS2.Pos.read()
            NS2.store:set('vendor', 9001, {name = 'Far Reagents', place = {map = h.map, x = 0.9, y = 0.9},
                items = {['17031'] = {price = 1000, lot = 1}}})
            NS2.store:set('vendor', 9002, {name = 'Near Reagents', place = {map = h.map, x = h.x + 0.01, y = h.y},
                items = {['17031'] = {price = 1000, lot = 1}}})
            NS2.store:set('sells', '17031', {9001, 9002})
            FM = NS2.FindMenu; FM.show(); FM.showSellers(17031, 'Rune of Teleportation')""")
        self.assertTrue(self.ev('FM.widgets.names:IsShown()'))
        self.assertTrue(self.ev("FM.widgets.nameLines[1].text:GetText():find('^Near Reagents') ~= nil"))
        self.assertTrue(self.ev("FM.widgets.nameLines[2].text:GetText():find('^Far Reagents') ~= nil"))
        self.run_lua("FM.widgets.nameLines[1].frame.scripts.OnClick(FM.widgets.nameLines[1].frame)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Near Reagents')            # pointed there
        # none known: the item lookup's own answer
        self.run_lua("T_pointed = nil; NS2.Tip.point = function(l) T_pointed = l end; FM.show(); FM.showSellers(99999, 'Nothing')")
        self.assertEqual(self.ev('T_pointed'), 'item:99999')

    def test_find_your_partner_and_the_arrow_follows_them(self):
        # UI-14d (11-24: "i'd like to be able to Find > Partner that takes me to the person i'm questing with")
        self.login()
        self.assertNotIn('Your partner', self.ev("(function() local t = {} for _, e in ipairs(NS2.FindMenu.entries('WARRIOR')) do "
                                                 "t[#t + 1] = e.text end return table.concat(t, '|') end)()"))
        self.run_lua("""
            T_pos = {n = 4600, w = 4500}
            UnitExists = function(u) return u == 'party1' end
            UnitName = function(u) if u == 'party1' then return 'Lenna', 'Bumblewit' end return 'Corwin', 'Idlewood' end
            UnitPosition = function(u) if u == 'party1' then return T_pos.n, T_pos.w, 0, 0 end end
        """)
        self.assertIn('Your partner', self.ev("(function() local t = {} for _, e in ipairs(NS2.FindMenu.entries('WARRIOR')) do "
                                              "t[#t + 1] = e.text end return table.concat(t, '|') end)()"))
        text = self.ev("F.goPartner()")
        self.assertTrue(text.startswith('Lenna Bumblewit: '), text)
        self.assertEqual(self.ev('NS2.Arrow.state.pin.partner'), 'Lenna Bumblewit')
        self.assertTrue(self.ev('NS2.Arrow.state.pin.manual'))
        self.run_lua("T_pos.n = 4700; F.followPartner()")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.wx'), 4700)                    # the arrow follows her
        self.run_lua("local h = NS2.Pos.read(); T_pos.n, T_pos.w = h.wx + 3, h.wy; F.followPartner()")
        self.assertIsNone(self.ev('NS2.Arrow.state.pin'))                            # with her: done
        self.assertEqual(self.ev('NS2.Companion.state.status'), 'With Lenna Bumblewit.')

    def test_a_mailbox_he_recorded_is_the_guides_at_the_same_spot(self):
        self.login()
        self.run_lua("NS2.store:set('place', 'mailbox', {{map = 1429, x = 0.501, y = 0.451, wx = 5010, wy = 4510, continent = 0, "
                     "zone = 'Elwynn Forest', sub = 'Goldshire'}})")
        rows = self.ev('#F.list("mailbox")')
        self.assertEqual(rows, 2)                                                  # not three
        self.assertEqual(self.ev('F.list("mailbox")[1].src'), 'live')
        self.assertEqual(self.ev('F.list("mailbox")[1].sub'), 'Goldshire')

    def test_the_other_factions_mailbox_is_never_found(self):
        self.login()
        # The Horde's mailbox stands at his feet (50, 40.5): the Alliance's at 500 yd wins.
        self.assertEqual(self.ev('F.nearest("mailbox").place.y'), 0.45)

    def test_his_factions_auction_house_never_a_neutral_one(self):
        self.login()
        self.run_lua("NS2.store:set('place', 'house', {{map = 1434, x = 0.27, y = 0.77, wx = 2700, wy = 7700, continent = 0, "
                     "zone = 'Stranglethorn Vale', sub = 'Booty Bay'}})")
        c = self.ev('F.nearest("house")')
        self.assertEqual(c.name, 'Auctioneer Far')                                 # AH-63: Kresky (neutral) and the Horde's are out
        names = self.ev("(function() local t = {} for _, c in ipairs(F.list('house')) do t[#t + 1] = c.name end "
                        "return table.concat(t, ',') end)()")
        self.assertEqual(names, 'Auctioneer Far')

    def test_repair_a_vendor_he_met_that_repairs_and_the_guides(self):
        self.login()
        self.run_lua("NS2.store:set('vendor', 900, {name = 'Smith Argus', repair = true, place = {map = 1429, x = 0.5, y = 0.43}, items = {}})")
        self.assertEqual(self.ev('F.nearest("repair").name'), 'Smith Argus')
        self.assertEqual(self.ev('#F.list("repair")'), 2)

    def test_an_innkeeper_and_the_bank(self):
        self.login()
        self.assertEqual(self.ev('F.nearest("inn").name'), 'Innkeeper Farley')
        self.assertEqual(self.ev('F.nearest("bank").name'), 'Goldshire Banker')

    def test_a_camps_bank_seen_another_day_is_never_found(self):
        # DATA-08b (11-17, at Three Corners: "there absolutely was a banker here but now tis a mailbox???")
        self.login()
        camp = ("map = 1429, x = 0.5, y = 0.44, wx = 5000, wy = 4400, continent = 0, zone = 'Elwynn Forest', "
                "sub = 'Three Corners'")
        self.run_lua(f"NS2.store:set('place', 'bank', {{{{{camp}, at = M.server - 86400 * 2}}}})")
        self.assertEqual(self.ev('F.nearest("bank").name'), 'Goldshire Banker')     # Sunday's banker: gone today
        self.run_lua(f"NS2.store:set('place', 'bank', {{{{{camp}, at = M.server - 60}}}})")
        self.assertEqual(self.ev('F.nearest("bank").sub'), 'Three Corners')         # seen today

    def test_a_flight_master_opened_is_recorded_and_found(self):
        self.login("M.npcName, M.npcGUID = 'Thor', 'Creature-0-1-2-3-352-4'; M.px, M.py = 0.66, 0.40")
        self.run_lua("M.fire('TAXIMAP_OPENED')")                                    # DATA-06
        self.assertEqual(self.ev("NS2.store:get('place', 'flight')[1].npc"), 352)
        self.run_lua("M.px, M.py = 0.5, 0.4")
        self.assertEqual(self.ev('F.nearest("flight").name'), 'Thor')
        self.run_lua("M.fire('TAXIMAP_OPENED')")                                    # the same flight master: one record
        self.assertEqual(self.ev("#NS2.store:get('place', 'flight')"), 1)

    def test_nothing_known_says_so(self):
        self.login()
        self.assertEqual(self.ev("(F.go('flight'))"), 'No flight master known yet.')    # UI-14: never a silent click
        self.assertIn('open one once', self.ev("(F.go('favor'))"))


class TrainerTests(WindowCase):
    def test_his_class_trainer(self):
        self.login()
        self.assertEqual(self.ev('F.nearest("class").name'), 'Kal the Druid')        # not the nearer mage trainer
        self.run_lua("M.classToken = 'MAGE'")
        self.assertEqual(self.ev('F.nearest("class").name'), 'Mage Trainer')

    def test_each_press_is_logged_for_send_debug(self):
        # UI-14a (11-20: "Find didn't work for class trainer who is really far away"; nothing of it was saved)
        self.login()
        self.run_lua("M.classToken = 'MAGE'; F.go('class')")
        e = "ArthasForever2DB.logs.finds.items[1]"
        self.assertEqual(self.ev(f'{e}.kind'), 'class')
        self.assertEqual(self.ev(f'{e}.picked'), 'Mage Trainer')
        self.assertIn('Mage Trainer (', self.ev(f'{e}.top'))
        self.assertIn('Mage Trainer', self.ev(f'{e}.text'))

    def test_a_profession_trainer_picked(self):
        self.login()
        self.assertEqual(self.ev("(F.go('profession', 'Mining'))"), 'Yarr Miner: 700 yd, about 2 min.')

    def test_a_weapon_master(self):
        self.login()
        self.assertEqual(self.ev('F.nearest("weaponmaster").name'), 'Woo Ping')

    def test_hunters_find_the_pet_trainer_and_the_stable_master(self):
        self.login("M.classToken = 'HUNTER'")
        self.run_lua("FM = NS2.FindMenu")
        texts = self.ev("(function() local t = {} for _, e in ipairs(FM.entries('HUNTER')) do t[#t + 1] = e.text end "
                        "return table.concat(t, ',') end)()")
        self.assertIn('Pet trainer', texts)
        self.assertIn('Stable master', texts)
        self.assertIn('Ammo', texts)
        self.assertNotIn('Poison supplies', texts)
        self.assertNotIn('Class reagents', texts)
        self.assertEqual(self.ev('F.nearest("pet").name'), 'Pet Pal')
        self.assertEqual(self.ev('F.nearest("stable").name'), 'Stable Kurt')
        druid = self.ev("(function() local t = {} for _, e in ipairs(FM.entries('DRUID')) do t[#t + 1] = e.text end "
                        "return table.concat(t, ',') end)()")
        self.assertNotIn('Pet trainer', druid)
        self.assertNotIn('Ammo', druid)
        self.assertIn('Class reagents', druid)
        rogue = self.ev("(function() local t = {} for _, e in ipairs(FM.entries('ROGUE')) do t[#t + 1] = e.text end "
                        "return table.concat(t, ',') end)()")
        self.assertIn('Poison supplies', rogue)


class MenuAdditionsTests(WindowCase):
    """UI-44c, UI-44d (11-25: "i need just 'nearest sell junk' on the Find menu and when i'm in a group a Party Member that
    pops up with the names"; "just clicking on teh screen with a menu or something open closes the menu")."""
    def texts(self):
        return self.ev("(function() local t = {} for _, e in ipairs(NS2.FindMenu.entries('WARRIOR')) do "
                       "t[#t + 1] = e.text end return table.concat(t, '|') end)()")

    def test_nearest_junk_vendor_on_top_and_party_members_in_a_group(self):
        self.login()
        t = self.texts()
        self.assertTrue(t.startswith('Stop pointing|Places|Nearest vendor: sell junk'), t)
        self.assertNotIn('Closest vendor', t)
        self.assertNotIn('Party member', t)
        self.run_lua("""UnitExists = function(u) return u == 'party1' or u == 'party2' end
            UnitName = function(u) if u == 'party1' then return 'Lenna' elseif u == 'party2' then return 'Bob' end return 'Corwin' end
            UnitPosition = function(u) if u == 'party2' then return 4600, 4500, 0, 0 end end
            NS2.FindMenu.show(); NS2.FindMenu.click({text = 'Party member', party = true, more = true})""")
        self.assertIn('Party member', self.texts())
        self.assertEqual(self.ev('NS2.FindMenu.widgets.subLines[2].text:GetText()'), 'Bob')
        self.run_lua("NS2.FindMenu.widgets.subLines[2].frame.scripts.OnClick(NS2.FindMenu.widgets.subLines[2].frame)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.partner'), 'Bob')            # led to that one

    def test_a_click_outside_closes_the_menu(self):
        self.login()
        self.run_lua("""NS2.FindMenu.show()
            local f = NS2.FindMenu.widgets.frame
            f.IsMouseOver = function() return false end
            NS2.Look.outsideClick()""")
        self.assertFalse(self.ev('NS2.FindMenu.isShown()'))
        self.run_lua("""NS2.FindMenu.show()
            NS2.FindMenu.widgets.frame.IsMouseOver = function() return true end
            NS2.Look.outsideClick()""")
        self.assertTrue(self.ev('NS2.FindMenu.isShown()'))                            # a click on it stays


class MenuTests(WindowCase):
    """UI-55b (11-25: "can you just put a hamburger menu inside the top of the companion that expands into the companion
    with no icons just a brief few words for each thing?")."""
    def items(self):
        return self.ev("(function() local o = {} for _, it in ipairs(NS2.Companion.menuItems()) do o[#o + 1] = it.text end "
                       "return table.concat(o, '|') end)()")

    def pick(self, key):
        self.lua.globals().T_key = key
        self.run_lua("if not CW.menu or not CW.menu:IsShown() then NS2.Companion.toggleMenu() end "
                     "for _, ln in ipairs(CW.menu.lines) do if ln.button:IsShown() and ln.item and ln.item.key == T_key then "
                     "ln.button.scripts.OnClick(ln.button); break end end")

    def test_a_few_words_a_line_inside_the_companion_and_a_click_does_it(self):
        self.login()
        self.assertIsNone(self.ev('CW.rail'))                                          # no rail down its side
        self.assertIsNotNone(self.ev('CW.menuBtn'))
        self.assertIsNotNone(self.ev('CW.find'))
        self.assertIsNotNone(self.ev('CW.hud'))
        self.assertEqual(self.ev('CW.foldText:GetText()'), '-')
        self.run_lua("M.click(CW.menuBtn)")
        self.assertTrue(self.ev('CW.menu:IsShown()'))
        t = self.items()
        for words in ('Leveling mode: ', 'Done questing', 'Done for the night', 'Go to a dungeon...',
                      'Stop: no trip, no pointing', 'Main window', 'Your characters'):
            self.assertIn(words, t)
        self.run_lua("NS2.QuestRoute.partnered = function() return false end")
        self.pick('done')
        self.assertEqual(self.ev('NS2.QuestRoute.doneState()'), 'going')
        self.assertFalse(self.ev('CW.menu:IsShown()'))                                 # a click closes it
        self.assertIn('Back to questing', self.items())                                # its state in its words
        self.pick('done')                                                              # back to questing
        self.assertIsNone(self.ev('NS2.QuestRoute.doneState()'))
        self.pick('chars')
        self.assertTrue(self.ev('NS2.Summary.widgets.frame:IsShown()'))


class RailIconFileTests(unittest.TestCase):
    """UI-55a: every rail icon ships as a 64 x 64 TGA with its alpha, and the installer carries it."""
    def test_each_icon_is_in_the_addon_and_the_installers_list(self):
        import struct
        from pathlib import Path
        import sys
        root = Path(__file__).resolve().parent.parent
        sys.path.insert(0, str(root))
        import install_addon
        for name in install_addon.RAIL_ICONS:
            data = (root / 'AddOns' / 'ArthasForever2' / 'UI' / 'Icons' / f'{name}.tga').read_bytes()
            width, height, bpp, desc = struct.unpack('<HHBB', data[12:18])
            self.assertEqual((data[2], width, height, bpp, desc & 0x0F), (2, 64, 64, 32, 8), name)
            self.assertIn(f'UI/Icons/{name}.tga', install_addon.AUTOLOADED)
            self.assertTrue(any(data[18 + 3::4]), name)                                 # something drawn


class SpellBookTests(WindowCase):
    """UI-60 (11-26: "maybe you just make me awre that i have new spells to learn?"; "1. fine. 2. anywhere with a class
    trainer. 3. start trip. yes.")."""
    def test_the_header_shows_the_spells_waiting_says_it_once_and_a_click_starts_the_trip(self):
        self.login()
        self.assertFalse(self.ev('CW.spells.icon:IsShown()'))                          # nothing waits: no book
        self.run_lua("""NS2.plan.reminders = NS2.plan.reminders or {}
            table.insert(NS2.plan.reminders, {id = 'train-class', kind = 'train', book = true, level = 16, cost = 2057,
                lessons = {'Frost Nova', 'Arcane Intellect', 'Fireball'}, text = 'Train level 16 spells',
                why = 'Your level 16 spells (Arcane Intellect, Fireball, Frost Nova): 20s 57c'})
            T_went = nil; NS2.Find.go = function(kind) T_went = kind end
            NS2.Companion.refresh()""")
        self.assertTrue(self.ev('CW.spells.icon:IsShown()'))
        self.assertEqual(self.ev('CW.spells.count:GetText()'), '3')
        said = self.ev('NS2.Companion.state.status') or ''
        self.assertIn('New spells at level 16: Frost Nova, Arcane Intellect, Fireball', said)
        self.run_lua("NS2.Companion.state.status = nil; NS2.Companion.refresh()")
        self.assertIsNone(self.ev('NS2.Companion.state.status'))                       # once a level
        self.run_lua("CW.spells.scripts.OnClick(CW.spells)")
        self.assertEqual(self.ev('T_went'), 'class')                                    # the trip to a class trainer


class SearchFirstTests(WindowCase):
    """UI-44e (11-25: "3. F1"): Find opens search first."""
    def tiles(self):
        return self.ev("(function() local o = {} for _, t in ipairs(FMW.tiles) do if t.button:IsShown() then "
                       "o[#o + 1] = t.title:GetText() end end return table.concat(o, '|') end)()")

    def test_the_tiles_a_category_in_place_and_the_chips(self):
        self.login()
        self.run_lua("FM = NS2.FindMenu; FMW = FM.widgets; FM.show(CW.find)")
        t = self.tiles()
        self.assertTrue(t.startswith('Nearest vendor: sell junk|Places'), t)
        self.assertIn('Dungeons & Raids', t)
        self.run_lua("for _, t in ipairs(FMW.tiles) do if t.title:GetText():find('^Vendors ') then t.button.scripts.OnClick(t.button) end end")
        self.assertTrue(self.ev('FMW.lines[1].text:GetText()').endswith(' All'))       # "‹ All" goes back
        self.assertEqual(self.tiles(), '')                                            # the list in place of the tiles
        self.run_lua("M.click(FMW.lines[1].frame)")                                    # back
        self.assertIn('Places', self.tiles())
        # Names only: no place lines for "bank"
        self.run_lua("FMW.box:SetText('bank'); FMW.box.scripts.OnTextChanged(FMW.box)")
        self.assertEqual(self.ev("FMW.results[1].text"), 'Places')                       # UI-44f: under its heading
        self.assertEqual(self.ev("FMW.results[2].kind"), 'place')
        self.run_lua("M.click(FMW.chips[3].button)")
        self.assertNotEqual(self.ev("FMW.results[1] and FMW.results[1].kind or 'none'"), 'place')


class VendorTests(WindowCase):
    def test_food_and_drink_from_the_guide_this_faction_and_the_neutral_towns(self):
        self.login()
        names = self.ev("(function() local t = {} for _, c in ipairs(F.list('food')) do t[#t + 1] = c.name end "
                        "return table.concat(t, ',') end)()")
        self.assertEqual(names, 'Corina Steele,Kizzak Sparks')                      # DATA-10; never the Horde's

    def test_a_vendor_he_met_counts_by_what_he_saw_it_sell(self):
        self.login()
        self.run_lua("""
            NS2.store:set('iteminfo', '159', {name = 'Refreshing Spring Water', class = 0, sub = 5})
            NS2.store:set('vendor', 200, {name = 'Corina Steele', place = {map = 1429, x = 0.52, y = 0.40}, items = {['2320'] = {price = 10}}})
            NS2.store:set('vendor', 901, {name = 'Brewer Bob', place = {map = 1429, x = 0.505, y = 0.40}, items = {['159'] = {price = 25}}})
        """)
        names = self.ev("(function() local t = {} for _, c in ipairs(F.list('food')) do t[#t + 1] = c.name end "
                        "return table.concat(t, ',') end)()")
        # Corina was met selling only thread: no longer a food vendor; Bob was seen selling water.
        self.assertEqual(names, 'Brewer Bob,Kizzak Sparks')
        self.assertEqual(self.ev('F.nearest("trade").name'), 'Corina Steele')

    def test_the_merchants_favor_vendor_is_one_he_has_met(self):
        self.login()
        self.run_lua("NS2.store:set('vendor', 950, {name = 'Quartermaster Lix', place = {map = 1429, x = 0.6, y = 0.5}, "
                     "items = {['248650'] = {price = 0, favor = true}}})")
        self.assertEqual(self.ev('F.nearest("favor").name'), 'Quartermaster Lix')


class CorrectionTests(WindowCase):
    def test_guide_positions_are_corrected_from_the_npcs_he_met(self):
        # DATA-11, Q-MAP-07: every NPC met on this map stood 5.1% across from the guide's spot.
        self.login()
        self.run_lua("""
            for i, npc in ipairs({200, 201, 300, 304}) do
                local n = TEST_GUIDE.npcs[npc]
                NS2.store:set('vendor', npc, {name = n[1], place = {map = 1429, x = n[4] / 100 + 0.051, y = n[5] / 100}, items = {}})
            end
        """)
        self.assertAlmostEqual(self.ev('F.guideSpot(1, 56, 40).x'), 0.611, places=3)
        self.assertAlmostEqual(self.ev('F.guideSpot(1, 56, 40).y'), 0.40, places=3)
        self.assertAlmostEqual(self.ev('F.nearest("class").place.x'), 0.611, places=3)   # the trainer he has not met
        self.assertIsNone(self.ev('F.guideSpot(2, 50, 50).ax'))
        self.assertAlmostEqual(self.ev('F.guideSpot(2, 50, 50).x'), 0.50)               # another map: as the guide says

    def test_three_npcs_are_not_enough_to_move_a_map(self):
        self.login()
        self.run_lua("""
            for i, npc in ipairs({200, 201, 300}) do
                local n = TEST_GUIDE.npcs[npc]
                NS2.store:set('vendor', npc, {name = n[1], place = {map = 1429, x = n[4] / 100 + 0.051, y = n[5] / 100}, items = {}})
            end
        """)
        self.assertAlmostEqual(self.ev('F.guideSpot(1, 56, 40).x'), 0.56)


class AcrossTheSeaTests(WindowCase):
    def test_a_far_one_pins_the_boat_first(self):
        # UI-27: the only Mining trainer of his side stands on Teldrassil; he is in the Wetlands.
        self.login("for _, m in ipairs({1438, 1439, 1445, 1413, 1411}) do M.contOf[m] = 1 end; "
                   "TEST_GUIDE.trainers[402] = nil; M.mapID, M.px, M.py = 1437, 0.10, 0.55")
        text = self.ev("(F.go('profession', 'Mining'))")
        self.assertIn('Far Miner: across the sea in Teldrassil', text)
        self.assertIn('Take the boat at Menethil Harbor first', text)
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'the boat at Menethil Harbor')
        self.assertEqual(self.ev('F.list("profession", "Mining")[1].far'), True)

    def test_the_horde_takes_the_zeppelin(self):
        self.login("UnitFactionGroup = function() return 'Horde' end; for _, m in ipairs({1438, 1439, 1445, 1413, 1411}) do "
                   "M.contOf[m] = 1 end; TEST_GUIDE.npcs[405][2] = 'H'; M.mapID, M.px, M.py = 1420, 0.60, 0.58")
        self.assertIn('Take the zeppelin at Tirisfal Glades first', self.ev("(F.go('profession', 'Mining'))"))


class NameTests(WindowCase):
    # UI-44 (11-17: "in the find in companion can we have an option to search for names too?")
    def names(self, text):
        return self.ev(f"(function() local t = {{}} for _, c in ipairs(F.byName('{text}')) do t[#t + 1] = c.name end "
                       "return table.concat(t, ',') end)()")

    def test_a_name_typed_finds_his_sides_npcs_nearest_first(self):
        self.login()
        self.assertEqual(self.names('auctioneer'), 'Auctioneer Kresky,Auctioneer Far')   # not the Horde's
        self.assertEqual(self.names('MINER'), 'Yarr Miner,Far Miner')                     # any case; the far one after
        self.assertEqual(self.names('k'), '')                                             # two letters at least

    def test_a_vendor_he_met_is_found_where_he_met_it(self):
        self.login()
        self.run_lua("NS2.store:set('vendor', 900, {name = 'Smith Argus', place = {map = 1429, x = 0.5, y = 0.43}, items = {}})")
        c = self.ev("F.byName('argus')[1]")
        self.assertEqual(c.name, 'Smith Argus')
        self.assertEqual(c.src, 'live')

    def test_a_quest_giver_talked_to_on_any_character_is_found_by_name(self):
        # UI-44b (11-23: "i've been to a lot of quest givers on prior characters ... looking them up on other characters
        # they are not pulling up")
        self.login("M.npcGUID = 'Creature-0-0-0-0-240-0'; UnitName = (function(f) return function(u) "
                   "if u == 'npc' then return 'Marshal Dughan' end return f(u) end end)(UnitName)")
        self.run_lua("M.fire('QUEST_GREETING')")
        c = self.ev("F.byName('dughan')[1]")
        self.assertEqual(c.name, 'Marshal Dughan')
        self.assertTrue(self.ev("ArthasForever2DB.npcSeen[240].quest"))
        # another character of the account: the same saved file, found again
        self.run_lua("M.npcGUID = nil")
        self.assertEqual(self.ev("F.byName('marshal')[1].name"), 'Marshal Dughan')

    def test_the_menus_name_line_types_and_points(self):
        self.login()
        # UI-44e (11-25: "as soon as you click in it the 'An item...' goes away and you type"): the one box
        self.run_lua("FM = NS2.FindMenu; FMW = FM.widgets; FM.show(CW.find)")
        self.assertTrue(self.ev('FMW.boxHint:IsShown()'))
        self.assertEqual(self.ev('FMW.boxHint:GetText()'), 'An item, a name or a place...')
        self.run_lua("FMW.box:SetText('farley'); FMW.box.scripts.OnTextChanged(FMW.box)")
        self.assertEqual(self.ev('FMW.lines[1].text:GetText()'), 'Names')                # UI-44f: under its heading
        self.assertIn('Innkeeper Farley', self.ev('FMW.lines[2].text:GetText()'))
        self.assertFalse(self.ev('FMW.boxHint:IsShown()'))
        self.run_lua("FMW.box.scripts.OnEnterPressed(FMW.box)")
        self.assertFalse(self.ev('FM.isShown()'))
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Innkeeper Farley')
        self.assertIn('Innkeeper Farley:', self.ev('NS2.Companion.state.status'))


class QuestieTests(WindowCase):
    """DATA-19 (11-23: QuestieDB's Forever build: "YES, USE IT FOR EVERYTHING"; "if what we are using is old or
    questionable replace it with Queste"): Forever's own NPCs before the classic guide's."""
    QDB = """NS2.QuestieData = {flags = {VENDOR = 1, TRAINER = 2, REPAIR = 4, FLIGHT_MASTER = 8, INNKEEPER = 16,
        BANKER = 32, AUCTIONEER = 64, STABLEMASTER = 128, QUEST_GIVER = 256},
        npcs = {[240] = {'Marshal Dughan', '', 'A', 1429, 52.5, 40, 256, {35, 59}, {39}},
                [402] = {'Yarr Miner', 'Mining Trainer', 'A', 1429, 60, 40, 258, nil, nil},
                [900] = {'Ingrid Dunwald', 'Mining Trainer', 'A', 1429, 51, 40, 258, nil, nil},
                [901] = {'Cloud Skydancer', 'Gryphon Master', 'A', 1429, 53, 40, 8, nil, nil},
                [902] = {'Thrall Hidden', 'Gryphon Master', 'H', 1429, 50, 40, 8, nil, nil}}}"""

    def test_a_quest_giver_the_guide_never_had_is_found_by_name(self):
        self.login(self.QDB)
        c = self.ev("F.byName('dughan')[1]")
        self.assertEqual(c.name, 'Marshal Dughan')
        self.assertEqual(c.sub, 'Quest giver')

    def test_questies_spot_comes_before_the_guides(self):
        self.login(self.QDB)
        self.assertAlmostEqual(self.ev("F.npcPlace(402).x"), 0.60)                 # the guide's says 57
        self.run_lua("NS2.store:set('trainer', 402, {name = 'Yarr Miner', place = {map = 1429, x = 0.58, y = 0.40}})")
        self.assertAlmostEqual(self.ev("F.npcPlace(402).x"), 0.58)                 # met: his own wins

    def test_a_trainer_and_a_flight_master_only_questie_knows_are_found(self):
        self.login(self.QDB)
        names = self.ev("(function() local t = {} for _, c in ipairs(F.list('profession', 'Mining')) do t[#t + 1] = c.name end "
                        "table.sort(t) return table.concat(t, ',') end)()")
        self.assertIn('Ingrid Dunwald', names)
        self.assertEqual(self.ev("F.list('flight')[1].name"), 'Cloud Skydancer')     # never the Horde's
        self.assertEqual(self.ev("#F.list('flight')"), 1)


class FindMenuTests(WindowCase):
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua("FM = NS2.FindMenu; FMW = FM.widgets")

    def line(self, text):
        return self.ev(f"(function() for i, w in ipairs(FMW.lines) do if w.entry and w.entry.text == '{text}' then return i end end end)()")

    def words(self, text):
        # UI-44e: a line by what it reads
        return self.ev("(function() for i, w in ipairs(FMW.lines) do if w.frame:IsShown() and w.text:GetText() == "
                       + repr(text).replace("'", '"') + " then return i end end end)()")

    def category(self, name):
        # UI-44e: its tile opens the list in place
        self.run_lua("for _, t in ipairs(FMW.tiles) do if t.button:IsShown() and t.title:GetText():find('^" + name
                     + " ') then t.button.scripts.OnClick(t.button) end end")

    def test_the_companions_header_has_find(self):
        self.run_lua("M.click(CW.find)")
        self.assertTrue(self.ev('FM.isShown()'))
        self.run_lua("M.click(CW.find)")
        self.assertFalse(self.ev('FM.isShown()'))

    def test_a_click_pins_the_nearest_and_closes_the_menu(self):
        self.run_lua("FM.show(CW.find)")
        self.category('Places')
        i = self.line('Mailbox')
        self.run_lua(f"M.click(FMW.lines[{i}].frame)")
        self.assertFalse(self.ev('FM.isShown()'))
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Mailbox')
        self.assertIn('Mailbox: 500 yd', self.ev('NS2.Companion.state.status'))

    def test_stop_pointing_and_a_right_click_on_the_arrow_clear_the_pin(self):
        # UI-39 (11-16: "how do i clear it? it was just stuck on showing me where repair was")
        self.run_lua("FM.show(CW.find)")
        self.assertIsNotNone(self.words('Stop pointing'))                            # UI-44e: at the foot
        self.category('Places')
        i = self.line('Mailbox')
        self.run_lua(f"M.click(FMW.lines[{i}].frame)")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Mailbox')
        self.run_lua("FM.show(CW.find)")
        s = self.words('Stop pointing')
        self.run_lua(f"M.click(FMW.lines[{s}].frame)")
        self.assertIsNone(self.ev('NS2.Arrow.state.pin'))
        self.assertIn('Stopped pointing', self.ev('NS2.Companion.state.status'))
        self.run_lua("FM.show(CW.find)")
        self.category('Places')
        i = self.line('Mailbox')
        self.run_lua(f"M.click(FMW.lines[{i}].frame)")
        self.run_lua("local f = NS2.Arrow.frame; f.scripts.OnMouseUp(f, 'RightButton')")
        self.assertIsNone(self.ev('NS2.Arrow.state.pin'))

    def test_the_profession_trainer_opens_a_pick_his_own_first(self):
        self.run_lua(f"NS2.store:set('skills', '{ME}', {{Skinning = {{rank = 10, max = 75}}, Mining = {{rank = 5, max = 75}}}})")
        self.run_lua("FM.show(CW.find)")
        self.category('Trainers')
        i = self.line('Profession trainer...')
        self.run_lua(f"M.click(FMW.lines[{i}].frame)")
        self.assertTrue(self.ev('FMW.sub:IsShown()'))
        self.assertEqual(self.ev('FMW.subLines[1].entry'), 'Mining')                # his own first, in the list's order
        self.assertEqual(self.ev('FMW.subLines[2].entry'), 'Skinning')
        # UI-14c (11-23: "put the NUMBER you can go and train at ... as another expanding window"): its ranks open beside it
        self.run_lua("M.click(FMW.subLines[1].frame)")
        self.assertTrue(self.ev('FMW.ranks:IsShown()'))
        self.assertEqual(self.ev('FMW.rankLines[1].text:GetText()'), 'Nearest Mining trainer')
        self.assertEqual(self.ev('FMW.rankLines[2].text:GetText()'), 'Apprentice (to 75): learned')
        self.assertTrue(self.ev("FMW.rankLines[3].text:GetText():find('^Journeyman %(to 150%): train at 50 %(you are 5%)') ~= nil"),
                        self.ev('FMW.rankLines[3].text:GetText()'))
        self.run_lua("M.click(FMW.rankLines[1].frame)")
        self.assertFalse(self.ev('FM.isShown()'))
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Yarr Miner')

    def test_a_rank_ready_now_leads_to_a_trainer_and_a_book_rank_to_who_gives_it(self):
        # UI-14c: "if its like first aid or cooking, then start the shortest path for the book, like fishing"
        self.run_lua(f"NS2.store:set('skills', '{ME}', {{Mining = {{rank = 60, max = 75}}, Cooking = {{rank = 130, max = 150}}}})")
        e = "(function() for _, x in ipairs(NS2.Find.ranks('Mining')) do if x.word == 'Journeyman' then return x end end end)()"
        self.assertTrue(self.ev(e + '.ready'))
        self.assertEqual(self.ev(e + '.text'), 'Journeyman (to 150): train now')
        cook = "(function() for _, x in ipairs(NS2.Find.ranks('Cooking')) do if x.word == 'Expert' then return x end end end)()"
        self.assertIn('a book', self.ev(cook + '.text'))
        self.assertIsNotNone(self.ev(cook + '.special'))
        text = self.ev("(NS2.Find.goRank('Mining', 'Journeyman'))")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Yarr Miner')         # a trainer of it, or the nearest
        self.assertIsNotNone(text)

    def test_items_and_names_are_listed_under_their_own_headings(self):
        # UI-44f (11-26: "it should have like Items: and a list of bulleted or indented items that fit the search. as well
        # as Names: with its own list")
        self.run_lua("FM.show(CW.find); FMW.box:SetText('linen'); FMW.box.scripts.OnTextChanged(FMW.box)")
        kinds = self.ev("(function() local o = {} for _, r in ipairs(FMW.results) do o[#o + 1] = r.kind end "
                        "return table.concat(o, ',') end)()")
        self.assertTrue(kinds.startswith('head,item'), kinds)                          # "Items", then the items
        self.assertNotIn(',head,', kinds)                                               # nobody named so: no "Names"
        first = "(function() for _, r in ipairs(FMW.results) do if r.kind == 'item' then return r end end end)()"
        self.assertIn('Linen', self.ev(first + '.text'))
        self.assertTrue(self.ev(first + ".text:find('^   ') ~= nil"))                   # indented under its heading
        # more than fit: the last item line opens Browse at items of that name
        b = "(function() for i, r in ipairs(FMW.results) do if r.kind == 'browse' then return i end end end)()"
        i = self.ev(b)
        self.assertIsNotNone(i)
        self.run_lua(f"M.click(FMW.lines[{i}].frame)")
        self.assertTrue(self.ev('Win.isShown()'))
        self.assertEqual(self.ev('Win.current()'), 'browse')
        self.assertEqual(self.ev('B.state.mode'), 'items')

    def test_a_word_start_comes_before_letters_inside_a_word(self):
        # UI-44f (11-26: "arrow" found Roggo Harlbarrow: "the letters arrow don't appear in any of those names")
        self.assertTrue(self.ev("FM.wordStart('sharp arrow', 'arrow')"))
        self.assertTrue(self.ev("FM.wordStart('arrow of light', 'arrow')"))
        self.assertFalse(self.ev("FM.wordStart('roggo harlbarrow', 'arrow')"))
        self.assertIsNone(self.ev("FM.wordStart('linen cloth', 'arrow')"))

    def test_af_find_from_a_macro(self):
        self.run_lua("M.printed = {}; SlashCmdList.ARTHASFOREVERTWO('find bank')")
        self.assertIn('Goldshire Banker: 500 yd', self.ev('T.printed()'))
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('find profession mining')")
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Yarr Miner')


class RealGuideTests(WindowCase):
    guide = False

    def test_the_real_guide_knows_innkeepers_stable_masters_and_vendor_kinds(self):
        self.login()
        g = 'NS2.GuideData'
        self.assertGreater(self.ev(f'#{g}.places.inn'), 30)
        self.assertGreater(self.ev(f'#{g}.places.stable'), 30)
        self.assertEqual(self.ev(f'{g}.trainers[11867][1]'), 'weapon')              # Woo Ping, Stormwind
        for kind in ('food', 'ammo', 'poison', 'reagent', 'trade', 'fishing', 'weapon', 'armor', 'bag'):
            self.assertGreater(self.ev(f'#{g}.kinds.{kind}'), 10, kind)
        self.assertIsNotNone(self.ev('F.nearest("inn")'))


class FlightPathTests(WindowCase):
    """OTHER-08: the taxi map says which paths this character knows (TaxiNodeGetType: NONE is not learned), and
    the node where it stands goes on the flight master's record, for "Learn the flight path here"."""
    TAXI = """
        M.taxi = {{'Stormwind, Elwynn', 'REACHABLE'}, {'Sentinel Hill, Westfall', 'CURRENT'}, {'Lakeshire, Redridge', 'NONE'}}
        NumTaxiNodes = function() return #M.taxi end
        TaxiNodeName = function(i) return M.taxi[i] and M.taxi[i][1] end
        TaxiNodeGetType = function(i) return M.taxi[i] and M.taxi[i][2] end
        M.npcName, M.npcGUID = 'Thor', 'Creature-0-1-2-3-523-4'; M.px, M.py = 0.66, 0.40
    """
    KNOWN = "NS2.store:get('flights', '%s').known" % ME

    def test_the_taxi_map_says_which_paths_are_known_and_where_it_stands(self):
        self.login(self.TAXI)
        self.run_lua("M.fire('TAXIMAP_OPENED')")
        self.assertTrue(self.ev(f"{self.KNOWN}['Sentinel Hill, Westfall']"))
        self.assertTrue(self.ev(f"{self.KNOWN}['Stormwind, Elwynn']"))
        self.assertIsNone(self.ev(f"{self.KNOWN}['Lakeshire, Redridge']"))              # NONE: not learned
        self.assertEqual(self.ev("NS2.store:get('place', 'flight')[1].node"), 'Sentinel Hill, Westfall')
        self.assertEqual(self.ev("#NS2.store:get('place', 'flight')"), 1)

    def test_another_continents_map_keeps_what_this_one_said(self):
        self.login(self.TAXI)
        self.run_lua("M.fire('TAXIMAP_OPENED'); M.advance(1)")
        rev = self.ev('ArthasForever2DB.kindRev.flights')
        self.run_lua("M.fire('TAXIMAP_OPENED'); M.advance(1)")                       # nothing new: nothing written
        self.assertEqual(self.ev('ArthasForever2DB.kindRev.flights'), rev)
        self.run_lua("""M.taxi = {{"Rut'theran Village, Teldrassil", 'CURRENT'}}
            M.npcName, M.npcGUID = 'Vesprystus', 'Creature-0-1-2-3-3838-4'; M.px = 0.70
            M.fire('TAXIMAP_OPENED')""")
        self.assertTrue(self.ev(f"{self.KNOWN}['Stormwind, Elwynn']"))
        self.assertTrue(self.ev(f"{self.KNOWN}[\"Rut'theran Village, Teldrassil\"]"))
        self.assertEqual(self.ev("NS2.store:get('place', 'flight')[2].node"), "Rut'theran Village, Teldrassil")

    def test_no_taxi_api_writes_nothing(self):
        self.login("M.npcName, M.npcGUID = 'Thor', 'Creature-0-1-2-3-523-4'")
        self.run_lua("M.fire('TAXIMAP_OPENED')")
        self.assertIsNone(self.ev(f"NS2.store:get('flights', '{ME}')"))                 # unknown, never empty

    def test_the_rows_press_says_to_talk_to_the_flight_master(self):
        self.login()
        said = self.ev("(function() local _, t = F.flightRow.press({title = 'Learn the flight path here', "
                       "steps = {{flightMaster = 'Thor'}}}) return t end)()")
        self.assertTrue(said.startswith('Talk to Thor'))
        self.assertEqual(self.ev("(F.flightRow.label({title = 'Learn the flight path here'}))"), 'Learn the flight path here')


if __name__ == '__main__':
    unittest.main()
