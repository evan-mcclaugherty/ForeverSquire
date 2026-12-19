"""Debug's read-outs in chat (DATA-16: /fs why, gear, room, bank, poisons) and the trip log (UI-42, 42a, 42c, 42f): each new
place the way leads to, once it has led 1.5 s, with its row, its why and the stop's other rows, one walk one entry over a
reload, in Send debug (squire/spec/foundation.md, Debug)."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {}
FS.test.m = FS.module('Errand maker', {})
'''
BANK = "{map = 1453, x = 57.0, y = 72.0, name = 'Stormwind bank', npc = 2455}"
HOUSE = "{map = 1453, x = 61.0, y = 70.0, name = 'Auction house', npc = 8670}"


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(saved=getattr(self, 'saved', None))
        self.s.module(WORLD)
        self.s.login()
        self.s.frame(2)

    def chat(self):
        return self.s.pyev('fake.chat') or []

    def slash(self, words):
        self.s.run(f"SlashCmdList.FOREVERSQUIRE_FS('{words}')")



TRAITS = """
GetClassInfo = function(i) if i == 5 then return 'Priest', 'PRIEST', 5 end return 'C' .. i, 'C' .. i, i end
GetSpecializationInfoForClassID = function(c, i) return 256 end
Constants = Constants or {}; Constants.TraitConsts = {VIEW_TRAIT_CONFIG_ID = -3}
C_ClassTalents = {InitializeViewLoadout = function() end, ViewLoadout = function() return true end}
C_Traits = {GetConfigInfo = function() return {treeIDs = {1}} end, GetTreeNodes = function() return {10, 11} end,
    GetNodeInfo = function(c, n) return {isVisible = true, posX = n, posY = 1, maxRanks = n == 10 and 2 or 1, entryIDs = {n * 10}} end,
    GetEntryInfo = function(c, e) return {definitionID = e + 1} end,
    GetDefinitionInfo = function(d) return {spellID = d * 100, overrideName = 'Talent ' .. d} end,
    GetTraitDescription = function(e, r) return 'Text ' .. e .. ' rank ' .. r end}
"""


class TalentTextTests(Base):
    """OTHER-21 (12-05: "will you look up all the different talent trees of the priest in wow forever, don't look at
    outside sources"): /fs talents <class> saves the game's own talent text at each rank and reloads."""
    def test_the_games_talent_text_is_saved_and_written(self):
        s = self.s
        s.run(TRAITS)
        self.slash('talents priest')
        self.assertIn('Talent text for PRIEST saved: 2 talents', self.chat()[-1])
        got = s.pyev("ForeverSquireDB.modules.Debug.account.talentText")
        self.assertEqual(got['class'], 'PRIEST')
        self.assertEqual(got['rows'][0]['name'], 'Talent 101')
        self.assertEqual(got['rows'][0]['texts'], ['Text 100 rank 1', 'Text 100 rank 2'])
        self.assertEqual(s.pyev('fake.reloads'), 1)
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_his_own_class_keeps_the_talents_he_has(self):                      # OTHER-21a
        s = self.s
        s.run(TRAITS + "\nfake.me.class = {'Priest', 'PRIEST', 5}; fake.me.level = 12; "
              "C_ClassTalents.GetActiveConfigID = function() return 7 end; local ni = C_Traits.GetNodeInfo; "
              "C_Traits.GetNodeInfo = function(c, n) local t = ni(c, n); if c == 7 and n == 10 then t.currentRank = 2 end; return t end")
        self.slash('talents priest')
        got = s.pyev("ForeverSquireDB.modules.Debug.account.talentText")
        self.assertEqual(got['mine'], {'Talent 101': 2})
        self.assertEqual((got['level'], got['free']), (12, 1))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_talent_not_loaded_yet_is_read_again(self):                     # 12-05: 15 of 53 came back empty
        s = self.s
        s.run(TRAITS + "\nfake.loaded110 = false; local d = C_Traits.GetTraitDescription; "
              "C_Traits.GetTraitDescription = function(e, r) if e == 110 and not fake.loaded110 then return '' end return d(e, r) end; "
              "C_Spell = C_Spell or {}; C_Spell.RequestLoadSpellData = function(id) fake.loaded110 = true end")
        self.slash('talents priest')
        self.assertIn('1 still loading', self.chat()[-1])
        self.assertEqual(s.pyev('fake.reloads'), 0)
        s.advance(2.5)
        self.assertIn('Talent text for PRIEST saved: 2 talents. Type /reload so the game writes it.', self.chat()[-1])
        got = s.pyev("ForeverSquireDB.modules.Debug.account.talentText")
        self.assertEqual(got['rows'][1]['texts'], ['Text 110 rank 1'])
        self.assertEqual(s.pyev('fake.reloads'), 0)                     # 12-05: the game refuses a reload on a timer
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_client_without_the_preview_says_so(self):
        self.slash('talents priest')
        self.assertIn('Talent text not read: this client has no talent preview', self.chat()[-1])
        self.assertEqual(self.s.pyev('fake.reloads'), 0)

class WhyTests(Base):
    def test_why_says_the_top_row_and_its_reason(self):
        s = self.s
        s.run("NS.test.m:need('sell', {words = 'Sell junk at Marda Weller', why = 'Bags: 0 free; the loot is worth 45s', urgency = 'now'})")
        s.frame()
        self.slash('why')
        self.assertIn('Why: Sell junk at Marda Weller [Errand maker, now]: Bags: 0 free; the loot is worth 45s', self.chat()[-1])

    def test_why_names_a_row_and_says_why_not_now(self):
        s = self.s
        s.run("NS.test.m:need('a', {words = 'Repair at Brother Kristoff', urgency = 'now'})")
        s.run("NS.test.m:need('b', {words = 'Train at Zaldimar', why = 'Arcane Missiles 3', urgency = 'now', wait = 'not enough gold'})")
        s.frame()
        self.slash('why zaldimar')
        self.assertIn('Train at Zaldimar', self.chat()[-1])
        self.assertIn('(not now: not enough gold)', self.chat()[-1])

    def test_why_of_nothing_says_so(self):
        self.slash('why lamp oil')
        self.assertIn('no row and nothing in your bags matches "lamp oil"', self.chat()[-1])

    def test_room_gear_bank_and_poisons_each_say_something(self):
        for word, head in (('room', 'Room:'), ('gear', 'Gear:'), ('bank', 'Bank:'), ('poisons', 'Rogue:')):
            self.slash(word)
            self.assertTrue(any(head in c for c in self.chat()[-10:]), word)

    def test_the_help_names_every_read_out(self):
        self.slash('')
        for w in ('/fs debug', '/fs why', '/fs gear', '/fs room', '/fs bank', '/fs poisons', '/fs setup'):
            self.assertIn(w, self.chat()[-1])


class TripLogTests(Base):
    def trips(self):
        return self.s.pyev("NS.ask('Debug', 'trips')") or []

    def test_a_new_place_is_logged_once_it_has_led_a_moment_with_its_row(self):
        s = self.s
        s.run(f"NS.test.m:need('bank', {{words = 'Bank 3 Silk Cloth', why = 'Town only (BANK-12)', urgency = 'now', asked = true, place = {BANK}}})")
        s.run(f"NS.test.m:need('bank2', {{words = 'Take 2 Linen Cloth', urgency = 'now', place = {BANK}}})")
        s.frame()
        self.assertEqual(self.trips(), [])                                      # UI-42a: not before 1.5 s
        s.advance(2)
        t = self.trips()
        self.assertEqual(len(t), 1)
        self.assertEqual((t[0]['owner'], t[0]['words'], t[0]['why']), ('Errand maker', 'Bank 3 Silk Cloth', 'Town only (BANK-12)'))
        self.assertIn('Stormwind bank map 1453', t[0]['place'])
        self.assertEqual(t[0]['others'], 'Take 2 Linen Cloth')                  # UI-42c: the stop's other rows
        s.run("NS.test.m:need('x', {words = 'Nothing new', urgency = 'someday'})")
        s.advance(2)
        self.assertEqual(len(self.trips()), 1)                                  # the same leg: once

    def test_a_flick_shorter_than_the_moment_is_not_logged(self):
        s = self.s
        s.run(f"NS.test.m:need('house', {{words = 'Buy 11 Crawler Claw', urgency = 'now', asked = true, place = {HOUSE}}})")
        s.frame()
        s.run("NS.test.m:drop('house')")
        s.advance(3)
        self.assertEqual(self.trips(), [])

    def test_the_row_done_where_he_stands_rides_on_the_next_leg(self):
        s = self.s
        s.run('fake.pos = {map = 1453, x = 0.57, y = 0.72}')                    # at the bank
        s.fire('ZONE_CHANGED')
        s.run(f"NS.test.m:need('bank', {{words = 'Bank 3 Silk Cloth', urgency = 'now', asked = true, place = {BANK}}})")
        s.advance(2)
        s.run("NS.test.m:drop('bank')")
        s.run(f"NS.test.m:need('house', {{words = 'Sell 3 Silk Cloth', urgency = 'now', asked = true, place = {HOUSE}}})")
        s.advance(2)
        t = self.trips()
        self.assertEqual(t[-1]['words'], 'Sell 3 Silk Cloth')
        self.assertEqual(t[-1]['doneHere'], 'Bank 3 Silk Cloth')               # UI-42c

    def test_it_is_in_send_debug(self):
        s = self.s
        s.run(f"NS.test.m:need('bank', {{words = 'Bank 3 Silk Cloth', urgency = 'now', asked = true, place = {BANK}}})")
        s.advance(2)
        self.assertEqual(s.pyev('NS.debug.report().trips')[0]['words'], 'Bank 3 Silk Cloth')


class OverReloadTests(SquireCase):
    def test_one_walk_is_one_entry_over_a_reload(self):
        s = self.make()
        s.module(WORLD)
        s.login()
        s.run(f"NS.test.m:need('bank', {{words = 'Bank 3 Silk Cloth', urgency = 'now', asked = true, place = {BANK}}})")
        s.advance(2)
        saved = s.logout()
        r = self.make(saved=saved)
        r.module(WORLD)
        r.login()
        r.run(f"NS.test.m:need('bank', {{words = 'Bank 3 Silk Cloth', urgency = 'now', asked = true, place = {BANK}}})")
        r.advance(2)
        self.assertEqual(len(r.pyev("NS.ask('Debug', 'trips')")), 1)           # UI-42f


if __name__ == '__main__':
    unittest.main()


class GraphicsTests(Base):                                                        # OTHER-20 (12-03)
    def setUp(self):
        super().setUp()
        # his Config.wtf (12-03); this client has no graphicsLightMode in the fake, so it is left alone
        self.s.run("for k, v in pairs({graphicsQuality = 9, graphicsShadowQuality = 4, RAIDgraphicsShadowQuality = 2, "
                   "graphicsParticleDensity = 4, graphicsProjectedTextures = 1, graphicsSSAO = 3, "
                   "graphicsTextureResolution = 2, graphicsOutlineMode = 1, graphicsEnvironmentDetail = 4, "
                   "maxFPS = 0, useMaxFPS = 0}) do "
                   "fake.cvars[k] = tostring(v) end")

    def cv(self, name):
        return self.s.pyev(f"fake.cvars['{name}']")

    def test_low_sets_the_menu_lower_and_undo_puts_it_back(self):
        # "go through all my graphics settings and lower them so i can have you run non stop and play the game well"
        self.slash('graphics low')
        self.assertEqual([self.cv(n) for n in ('graphicsQuality', 'graphicsShadowQuality', 'RAIDgraphicsShadowQuality',
                                               'graphicsParticleDensity', 'graphicsProjectedTextures', 'graphicsSSAO',
                                               'graphicsEnvironmentDetail')], ['3', '0', '0', '0', '0', '0', '2'])
        self.assertEqual((self.cv('graphicsTextureResolution'), self.cv('graphicsOutlineMode')), ('2', '1'))   # kept
        self.assertIsNone(self.cv('graphicsLightMode'))                                  # not on this client: not made
        self.assertEqual((self.cv('maxFPS'), self.cv('useMaxFPS')), ('60', '1'))       # "3. yes": a 60 fps cap
        self.assertIn('Graphics lowered (9 settings)', self.chat()[-1])
        self.assertIn('shadows Low', self.chat()[-1])
        self.assertIn('60 fps cap', self.chat()[-1])
        self.slash('graphics low')                                                       # twice: the first values kept
        self.slash('graphics undo')
        self.assertEqual([self.cv(n) for n in ('graphicsQuality', 'graphicsShadowQuality', 'RAIDgraphicsShadowQuality',
                                               'graphicsParticleDensity', 'graphicsSSAO')], ['9', '4', '2', '4', '3'])
        self.assertEqual((self.cv('maxFPS'), self.cv('useMaxFPS')), ('0', '0'))
        self.assertIn('put back', self.chat()[-1])

    def test_a_setting_added_since_his_first_low_is_put_back_too(self):
        # he ran low on 0.7.463 (no fps cap), then again with the cap
        self.s.run("fake.cvars.maxFPS = nil; fake.cvars.useMaxFPS = nil")
        self.slash('graphics low')
        self.s.run("fake.cvars.maxFPS = '0'; fake.cvars.useMaxFPS = '0'")
        self.slash('graphics low')
        self.assertEqual(self.cv('maxFPS'), '60')
        self.slash('graphics undo')
        self.assertEqual((self.cv('maxFPS'), self.cv('useMaxFPS'), self.cv('graphicsShadowQuality')), ('0', '0', '4'))

    def test_never_in_a_fight(self):
        self.s.run('fake.enterCombat()')
        self.slash('graphics low')
        self.assertEqual(self.cv('graphicsShadowQuality'), '4')
        self.assertIn('Not in a fight', self.chat()[-1])
