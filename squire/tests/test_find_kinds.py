"""Find's kinds (the blueprint's table: the nearest vendor to sell junk, trainers and a profession's ranks, quest givers
with a quest for you now, dungeon entrances, your partner and party members), the empty search's tiles (UI-44e), a pick
with no place said (UI-14), each press logged (UI-14a), "Shortest Path is finding the way" (UI-14b), the ranks
(UI-14c) and a party member followed (UI-14d). On the real data (squire/spec/director.md, Find)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'DungeonData', 'ItemList', 'TrainingData', 'TaxiData']
GOLDSHIRE = 'fake.pos = {map = 1429, x = 0.42, y = 0.66}'


class Base(SquireCase):
    ui = False

    def setUp(self):
        self.s = self.make(plugs=PLUGS, before=GOLDSHIRE, ui=self.ui)
        self.s.login()
        self.s.frame(3)

    def look(self, words):
        return self.s.pyev(f"NS.ask('Find', 'lookup', '{words}')") or []

    def chat(self):
        return self.s.pyev('fake.chat') or []


class KindsTests(Base):
    def test_the_nearest_vendor_to_sell_junk(self):
        res = self.look('sell junk')
        self.assertTrue(res)
        self.assertTrue(all(r['owner'] == 'Vendor' and r['kind'] == 'vendor' for r in res))
        self.assertEqual(res[0]['place']['map'], 1429)                            # Goldshire's own first
        self.assertLessEqual(res[0]['dist'], res[-1]['dist'])

    def test_vendors_by_what_they_sell(self):
        res = [r for r in self.look('food and drink') if r['owner'] == 'Vendor']
        self.assertTrue(res)
        self.assertTrue(all('(food and drink)' in r['words'] for r in res))

    def test_his_class_trainer_and_a_profession_trainer(self):
        res = self.look('class trainer')
        self.assertTrue(res)
        self.assertTrue(all('Mage trainer' in r['words'] for r in res))
        self.assertTrue(self.look('tailoring trainer'))

    def test_a_rank_leads_to_who_teaches_it(self):
        res = self.look('expert tailoring trainer')
        self.assertTrue(res)
        self.assertTrue(all('teaches Expert Tailoring' in r['words'] or r.get('why') for r in res))

    def test_quest_givers_with_a_quest_for_him_now(self):
        res = self.look('quest givers')
        self.assertTrue(res)
        self.assertTrue(all(r['kind'] == 'giver' and r['place']['npc'] for r in res))
        self.assertTrue(any('Marshal Dughan' in r['words'] for r in res))

    def test_every_dungeon_entrance_with_how_it_fits_him(self):
        res = self.s.pyev("NS.ask('Find', 'lookup', 'dungeons', true)") or []
        names = {r['name']: r for r in res}
        self.assertIn('The Deadmines', names)
        self.assertEqual(names['The Deadmines']['fit'], 'fits')                   # level 23, 17-26
        self.assertGreater(len(res), 30)                                          # every one, not the nearest 30


class RanksTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, before=GOLDSHIRE + "; fake.skillLines = {{'Tailoring', 116, 150}}")
        self.s.login()
        self.s.advance(5)

    def test_ranks_say_the_skill_and_level_each_is_trained_at(self):
        ranks = self.s.pyev("NS.ask('Find', 'ranks', 'Tailoring')")
        self.assertEqual(ranks[0]['text'], 'Nearest Tailoring trainer')
        self.assertEqual([r['word'] for r in ranks[1:]], ['Apprentice', 'Journeyman', 'Expert', 'Artisan'])
        apprentice, journeyman, expert, artisan = ranks[1:]
        self.assertTrue(apprentice['learned'] and journeyman['learned'])           # Tailoring 116 of 150
        self.assertEqual(journeyman['text'], 'Journeyman (to 150): learned')
        self.assertEqual((expert['skill'], expert['level']), (125, 20))
        self.assertEqual(expert['text'], 'Expert (to 225): train at 125 (you are 116)')  # his words of 11-23
        self.assertIn('level 35', artisan['text'])

    def test_a_learned_rank_says_so_and_points_nowhere(self):
        self.s.run("NS.bus.publish('Find panel.rank', 'Tailoring', 'Journeyman')")
        self.assertIn('Journeyman Tailoring is learned already', self.s.pyev('fake.chat')[-1])
        self.assertEqual(self.s.pyev("(NS.ask('Director', 'list'))") or [], [])

    def test_a_rank_no_trainer_gives_leads_to_whoever_gives_it(self):
        ranks = self.s.pyev("NS.ask('Find', 'ranks', 'Cooking')")
        expert = next(r for r in ranks if r.get('word') == 'Expert')
        self.assertEqual(expert['special']['kind'], 'rank')
        self.assertIn('a book', expert['text'])
        self.s.run("NS.bus.publish('Find panel.rank', 'Cooking', 'Expert')")
        self.s.frame()
        rows = self.s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual(rows[0]['owner'], 'Find')
        self.assertIn(rows[0]['place']['npc'], (3955, 12033))                    # the book's NPC of his side


class PickTests(Base):
    def test_a_pick_with_no_place_says_why(self):
        s = self.s
        s.module("local _, FS = ...; FS.module('Almanac', {}):answer('find', function(w) if w == 'faire' then return {{kind = 'holiday', name = 'Darkmoon Faire', words = 'Darkmoon Faire: on now'}} end end)")
        s.run("NS.bus.publish('Find panel.search', 'faire')")
        i = next(n for n, r in enumerate(s.pyev("(NS.ask('Find', 'results'))"), 1) if r['kind'] == 'holiday')
        s.run(f"NS.bus.publish('Find panel.pick', {i})")
        self.assertIn('Darkmoon Faire: on now: no place is known for it', self.chat()[-1])
        self.assertEqual(s.pyev("(NS.ask('Director', 'list'))") or [], [])

    def test_each_press_is_logged_with_the_nearest_few(self):
        s = self.s
        s.run("NS.bus.publish('Find panel.go', 'sell junk')")
        log = s.pyev("NS.ask('Find', 'debug').finds")
        self.assertEqual(log[-1]['words'], 'sell junk')
        self.assertGreaterEqual(log[-1]['n'], 1)
        self.assertIn(' yd, ', log[-1]['top'])
        self.assertTrue(log[-1]['picked'])
        self.assertIn(' yd', log[-1]['line'])
        self.assertIn(' yd', self.chat()[-1])                                     # and said (UI-14)

    def test_nothing_known_says_so(self):
        self.s.run("NS.bus.publish('Find panel.go', 'zz unknown zz')")
        self.assertIn('Nothing known for', self.chat()[-1])


class SpfTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, before=GOLDSHIRE)
        self.s.run('fake.installSpf({})')
        self.s.login()
        self.s.run("NS.setSetting('Trips', 'legsOurs', false)")                   # its own guidance leads far trips
        self.s.frame(3)

    def test_shortest_path_finding_the_way_is_said_and_no_way_after_12_s(self):
        s = self.s
        s.run("NS.bus.publish('Find panel.go', 'class trainer')")                 # far: Ironforge's are on other maps too
        s.run("NS.bus.publish('Find panel.search', 'zaldimar')")
        s.run("NS.bus.publish('Find panel.choose', {kind = 'npc', name = 'Thelsamar', words = 'Thelsamar', place = {map = 1432, x = 35, y = 48, name = 'Thelsamar'}}, 'thelsamar')")
        s.frame(3)
        chat = s.pyev('fake.chat')
        self.assertTrue(any('Shortest Path is finding the way to Thelsamar' in c for c in chat), chat[-4:])
        log = s.pyev("NS.ask('Find', 'debug').finds")
        self.assertTrue(log[-1].get('spf'))
        s.run('fake.spf.route = nil')                                              # it shows no way
        s.run('ShortestPathForever.API.CurrentStop = function() return nil, "loading" end')
        s.advance(13)
        self.assertTrue(any('found no way to Thelsamar yet: the compass points straight at it' in c
                            for c in s.pyev('fake.chat')))


class PartyTests(Base):
    def setUp(self):
        super().setUp()
        self.s.run("fake.joinParty('Lenna', 'Marvel', {level = 21, pos = {map = 1429, x = 0.425, y = 0.665}})")
        self.s.frame()

    def test_party_members_and_your_partner_are_found(self):
        res = self.look('party member')
        # OTHER-11j (12-01): the party's names in full, as the game gives them (a nameplate reader had taken their place)
        self.assertEqual([r['name'] for r in res if r['owner'] == 'Party'], ['Lenna Marvel'])
        self.assertTrue(res[0]['follow'])
        partner = [r for r in self.look('partner') if r['owner'] == 'Party']
        self.assertEqual(partner[0]['name'], 'Lenna Marvel')
        self.assertIn('your partner', partner[0]['words'])

    def test_a_party_member_where_the_game_hides_them_says_so(self):
        self.s.run('fake.units.party1.pos = nil')
        self.s.run("NS.bus.publish('Find panel.choose', NS.ask('Find', 'lookup', 'party member')[1], 'party member')")
        self.assertIn('the game does not say where they are here', self.chat()[-1])

    def test_the_errand_follows_them_and_ends_beside_them(self):
        s = self.s
        s.run("NS.bus.publish('Find panel.choose', NS.ask('Find', 'lookup', 'party member')[1], 'party member')")
        s.frame()
        self.assertEqual(s.ev('NS.ask("Find", "following")'), 'Lenna Marvel')
        s.run('fake.units.party1.pos = {map = 1429, x = 0.45, y = 0.70}')
        s.run("NS.bus.publish('Travel.moved')")
        s.frame()
        rows = s.pyev("(NS.ask('Director', 'list'))")
        self.assertAlmostEqual(rows[0]['place']['x'], 45, places=1)               # moved with her
        s.run('fake.pos = {map = 1429, x = 0.4501, y = 0.7001}')           # he walks up to her
        s.fire('PLAYER_STARTED_MOVING')
        s.advance(1)
        s.fire('PLAYER_STOPPED_MOVING')
        s.frame()
        self.assertIsNone(s.ev('NS.ask("Find", "following")'))
        self.assertIn('With Lenna Marvel', self.chat()[-1])


class PanelTests(Base):
    ui = True

    def test_empty_it_shows_the_tiles_and_a_category_opens_in_place(self):
        s = self.s
        s.run("NS.bus.publish('Companion.find')")
        tiles = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireFind.children) do if c.tile and c:IsShown() then out[#out + 1] = c.title:GetText() end end return out end)()')
        self.assertEqual(tiles[0], 'Nearest vendor: sell junk')
        self.assertTrue(any(t.startswith('Places') for t in tiles))
        self.assertTrue(any(t.startswith('Dungeons & Raids') for t in tiles))
        sub = s.ev('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.tile == 1 then return c.sub:GetText() end end end)()')
        self.assertRegex(sub, r' yd$')                                            # its name and distance
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.tile and c:IsShown() and c.title:GetText():find("^Trainers") then fake.click(c) end end end)()')
        lines = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireFind.children) do if c.line and c:IsShown() then out[#out + 1] = c.text:GetText() end end return out end)()')
        self.assertTrue(lines[0].endswith('All'))                                 # "‹ All" goes back
        self.assertIn('Class trainer', lines)
        self.assertEqual(lines[-1], 'Stop pointing')
        # a profession opens its ranks
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.line and c:IsShown() and c.text:GetText():find("^Profession trainer") then fake.click(c) end end end)()')
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.line and c:IsShown() and c.text:GetText():find("^Tailoring") then fake.click(c) end end end)()')
        lines = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireFind.children) do if c.line and c:IsShown() then out[#out + 1] = c.text:GetText() end end return out end)()')
        self.assertIn('Nearest Tailoring trainer', lines)
        self.assertTrue(any(l.startswith('Expert (to 225)') for l in lines))

    def test_opening_find_puts_the_cursor_in_its_box(self):                           # UI-44f (11-29)
        s = self.s
        s.run("NS.bus.publish('Companion.find')")
        box = "(function() for _, c in ipairs(ForeverSquireFind.children) do if c.type == 'EditBox' or c.SetMaxLetters and c.hint then return c end end end)()"
        self.assertTrue(s.ev(box + ':HasFocus()'))
        s.run("local f = ForeverSquireFind; local h = f.scripts and f.scripts.OnHide or (f.GetScript and f:GetScript('OnHide')); f:Hide(); if h then h(f) end")
        self.assertFalse(s.ev(box + ':HasFocus()'))                                     # closed: his keys are his again

    def test_a_tile_click_makes_the_errand(self):
        s = self.s
        s.run("NS.bus.publish('Companion.find')")
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.tile == 1 then fake.click(c) end end end)()')
        s.frame()
        self.assertEqual(s.pyev("(NS.ask('Director', 'list'))")[0]['owner'], 'Find')
        self.assertFalse(s.ev('ForeverSquireFind:IsShown()'))

    def test_dungeons_list_by_level_in_two_columns(self):
        s = self.s
        s.run("NS.bus.publish('Companion.find')")
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.tile and c:IsShown() and c.title:GetText():find("^Dungeons") then fake.click(c) end end end)()')
        self.assertGreater(s.ev('ForeverSquireFind.w'), 320)                      # a long list: two columns
        first = s.ev('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.line == 2 then return c.text:GetText() end end end)()')
        self.assertTrue(first)

    def test_party_member_tile_in_a_group(self):
        s = self.s
        s.run("fake.joinParty('Lenna', 'Marvel', {level = 21, pos = {map = 1429, x = 0.425, y = 0.665}})")
        s.run("NS.bus.publish('Companion.find')")
        tiles = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireFind.children) do if c.tile and c:IsShown() then out[#out + 1] = c.title:GetText() end end return out end)()')
        self.assertTrue(any(t.startswith('Party member') for t in tiles))

    def test_stop_pointing_ends_his_errand(self):
        s = self.s
        s.run("NS.bus.publish('Find panel.go', 'sell junk')")
        s.frame()
        s.run("NS.bus.publish('Companion.find')")
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.line and c:IsShown() and c.text:GetText() == "Stop pointing" then fake.click(c) end end end)()')
        s.frame()
        self.assertEqual(s.pyev("(NS.ask('Director', 'list'))") or [], [])
        self.assertIn('Stopped pointing there', self.chat()[-1])


if __name__ == '__main__':
    unittest.main()
