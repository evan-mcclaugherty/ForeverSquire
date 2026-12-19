"""Find (its search over every module that answers, the pick as your own errand) and the Settings page, on the real data
(squire/spec/director.md, part 3)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'DungeonData', 'ItemList']
ELWYNN = 'fake.pos = {map = 1429, x = 0.42, y = 0.66}'         # Goldshire


class FindTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, before=ELWYNN)
        self.s.login()

    def _search(self, words):
        self.s.run(f"NS.bus.publish('Find panel.search', '{words}')")
        return self.s.pyev("(NS.ask('Find', 'results'))")

    def test_a_name_finds_the_person(self):
        res = self._search('corina')
        self.assertTrue(any(r['name'] == 'Corina Steele' and r['place']['npc'] == 54 for r in res))
        self.assertEqual(len([r for r in res if r['place'].get('npc') == 54]), 1)        # one result a person

    def test_a_service_finds_the_nearest_first(self):
        res = self._search('mailbox')
        self.assertTrue(res)
        self.assertEqual(res[0]['kind'], 'mailbox')
        self.assertEqual(res[0]['place']['map'], 1429)                                   # his map first
        self.assertLessEqual(res[0]['dist'], res[1]['dist'])

    def test_a_dungeon_leads_to_its_entrance(self):
        res = self._search('deadmines')
        dungeon = next(r for r in res if r['kind'] == 'dungeon')
        self.assertEqual((dungeon['name'], dungeon['place']['map']), ('The Deadmines', 1436))
        kinds = [r['kind'] for r in res]
        if 'item' in kinds:                                   # items last, then (UI-28c) the line opening Browse at the words
            self.assertEqual(kinds[-1], 'browse')
            kinds = kinds[:-1]
        self.assertTrue(all(k == 'item' for k in kinds[kinds.index('item'):]) if 'item' in kinds else True)

    def test_an_item_shows_who_sells_it(self):
        res = self._search('coarse thread')
        i = next(n for n, r in enumerate(res, 1) if r['kind'] == 'item')
        self.s.run(f"NS.bus.publish('Find panel.pick', {i})")
        vendors = self.s.pyev("(NS.ask('Find', 'results'))")
        self.assertTrue(vendors and all(v['kind'] == 'vendor' for v in vendors))
        self.assertIn(66, [v['place']['npc'] for v in vendors])                         # Tharynn Bouden, Goldshire

    def test_the_pick_is_your_own_errand_first_until_stop(self):
        res = self._search('corina')
        i = next(n for n, r in enumerate(res, 1) if r['place'].get('npc') == 54)
        self.s.run(f"NS.bus.publish('Find panel.pick', {i})")
        self.s.frame()
        rows = self.s.pyev("(NS.ask('Director', 'list'))")
        self.assertEqual(rows[0]['words'], 'Go to Corina Steele')
        self.assertEqual(rows[0]['owner'], 'Find')
        self.s.run("NS.bus.publish('Companion.stop')")
        self.s.frame()
        self.assertEqual(self.s.pyev("(NS.ask('Director', 'list'))") or [], [])

    def test_too_little_to_search_finds_nothing(self):
        self.assertEqual(self._search('c') or [], [])


class PanelTests(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, before=ELWYNN, ui=True)
        self.s.module("local _, FS = ...; FS.module('Archery', {settings = {{key = 'ammo', default = 400, min = 200, max = 2000, step = 200, words = 'Arrows to carry'}}})")
        self.s.login()
        self.s.frame()

    def header(self, label):
        return f'(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "{label}" then return c end end end)()'

    def test_typing_in_find_lists_and_a_click_makes_the_errand(self):
        s = self.s
        s.run(f"fake.click({self.header('Find')})")
        self.assertTrue(s.ev('ForeverSquireFind:IsShown()'))
        self.assertTrue(s.ev('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.kind == "EditBox" then return c:HasFocus() end end end)()'))   # UI-44f
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.kind == "EditBox" then fake.type(c, "corina") end end end)()')
        shown = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireFind.children) do if c.index and c:IsShown() then out[#out + 1] = c.text:GetText() end end return out end)()')
        self.assertTrue(any('Corina Steele' in w for w in shown))
        s.run('(function() for _, c in ipairs(ForeverSquireFind.children) do if c.index and c:IsShown() and c.text:GetText():find("Corina") then fake.click(c) return end end end)()')
        s.frame()
        self.assertEqual(s.ev('ForeverSquireTodoButton.label:GetText()'), 'Go to Corina Steele')
        self.assertFalse(s.ev('ForeverSquireFind:IsShown()'))

    def test_settings_lists_every_module_and_changes_within_range(self):
        s = self.s
        s.run(f"fake.click({self.header('Set')})")
        self.assertTrue(s.ev('ForeverSquireSettings:IsShown()'))
        # the Modules page: a module picked shows its On/Off and its settings, with no paging (UI-51)
        s.run('(function() for _, c in ipairs(ForeverSquireSettings.children) do if c.text and c.text:GetText() == "Modules" then fake.click(c) end end end)()')
        cell = '(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.mod == "Archery" then return c end local r = walk(c) if r then return r end end end return walk(ForeverSquireSettings) end)()'
        s.run(f'fake.click({cell})')
        line = '(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.line and c.line.kind == "setting" and c.line.s.key == "ammo" and c:IsShown() then return c end local r = walk(c) if r then return r end end end return walk(ForeverSquireSettings) end)()'
        s.run(f'fake.click({line}.b)')
        self.assertEqual(s.ev("NS.setting('Archery', 'ammo')"), 600)
        for _ in range(12):
            s.run(f'fake.click({line}.b)')
        self.assertEqual(s.ev("NS.setting('Archery', 'ammo')"), 2000)    # never past its range
        mod = '(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.line and c.line.kind == "module" and c.line.module == "Archery" and c:IsShown() then return c end local r = walk(c) if r then return r end end end return walk(ForeverSquireSettings) end)()'
        s.run(f'fake.click({mod}.a)')
        self.assertEqual(s.ev("NS.state('Archery')"), 'off')

    def test_slash_fs_settings_opens_it(self):
        s = self.s
        s.run("SlashCmdList.FOREVERSQUIRE_FS('settings')")
        self.assertTrue(s.ev('ForeverSquireSettings:IsShown()'))


if __name__ == '__main__':
    unittest.main()
