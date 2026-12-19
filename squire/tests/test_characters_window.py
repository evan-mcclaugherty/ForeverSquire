"""The "Your characters" window (UI/Characters.lua; UI-53, UI-53a, QUEST-12b): the 150 push in its own box, what to play
next, a row a character; at the first login of a session (not a reload) 10 s in, once the routes are worked out; from the
Companion's menu and /fs chars; every text inside the window."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {}
function FS.test.stub(name, ask, fn) for m in FS.each() do if m.name == name then m.answers[ask] = fn end end end
'''
# two more characters as Characters keeps them; Ashgrove's rested is full (1.5 bars), Bumblewit has half a bar
CHARS = '''
for m in NS.each() do if m.name == 'Characters' then
    local all = m:charsSaved()
    all['Ashgrove-Forever'] = {name = 'Ashgrove', key = 'Ashgrove-Forever', level = 27, xp = 1000, xpMax = 20000, rested = 30000,
        class = 'MAGE', zone = 'Stormwind City', sub = 'Trade District', at = 1795890000,
        skills = {Alchemy = {rank = 70, max = 150}, Enchanting = {rank = 93, max = 150}, Cooking = {rank = 40, max = 75}}}
    all['Bumblewit-Forever'] = {name = 'Bumblewit', key = 'Bumblewit-Forever', level = 12, xp = 500, xpMax = 6000, rested = 3000,
        class = 'ROGUE', zone = 'Elwynn Forest', at = 1795890000, skills = {Mining = {rank = 160, max = 225}}}
end end
NS.test.stub('Craft routes', 'built', function() return true end)
NS.test.stub('Craft routes', 'candidate', function() return {char = 'Ashgrove-Forever', level = 27, mark = 150, cost = 12000,
    gather = 3000, crafts = {{prof = 'Enchanting', skill = 93, cost = 0}, {prof = 'Alchemy', skill = 70, cost = 12000}}} end)
'''


class Case(SquireCase):
    def setUp(self):
        self.s = self.make(ui=True)
        self.s.module(WORLD)
        self.s.login()
        self.s.run(CHARS)
        self.s.frame(2)

    def data(self):
        return self.s.pyev("NS.ask('Characters window', 'data')")

    def lines(self):
        self.s.run('NS.charactersWindow.show()')
        return [e['text'] for e in self.s.pyev('NS.charactersWindow.shown') or []]


class DataTests(Case):
    def test_the_push_who_and_its_crafts_lowest_first(self):                   # UI-53a
        p = self.data()['push']
        self.assertEqual((p['name'], p['mark']), ('Ashgrove', 150))
        self.assertEqual([c['prof'] for c in p['crafts']], ['Alchemy', 'Enchanting'])
        self.assertIn('1g 20s up front', p['costText'])
        self.assertIn('30s 0c of it can be gathered', p['costText'])

    def test_level_next_is_the_most_rested_but_never_the_one_pushing(self):    # UI-53, QUEST-12b
        d = self.data()
        self.assertEqual(d['recs'][0]['text'], 'Level next: Bumblewit · rested 0.5 bar')
        self.assertEqual(d['full'], ['Ashgrove'])                              # 1.5 bars: full (QUEST-12d)

    def test_a_row_a_character_with_its_professions_and_the_way_to_25(self):  # UI-53a
        rows = {e['name']: e for e in self.data()['chars']}
        self.assertEqual(set(rows), {'Ashgrove', 'Bumblewit', 'Corwin Sparkwright'})
        w = rows['Ashgrove']
        self.assertEqual([p['prof'] for p in w['profs']], ['Alchemy', 'Enchanting'])   # crafts and gathering only
        self.assertIsNone(w.get('to'))                                       # past 25
        self.assertEqual(rows['Bumblewit']['to']['levels'], 13)
        self.assertEqual(rows['Bumblewit']['where'], 'Elwynn Forest')

    def test_the_window_draws_the_three_parts(self):
        lines = self.lines()
        self.assertIn('THE 150 PUSH', lines)
        self.assertIn('PLAY NEXT', lines)
        self.assertIn('Next to push to 150', lines)
        self.assertIn('Helps the push: spare gold, crafting waits', lines)
        self.assertIn('FULL', lines)
        self.assertTrue(any(t.startswith('Rested full: Ashgrove') for t in lines))

    def test_every_text_is_inside_the_window(self):
        self.lines()
        bad = self.s.pyev('(function() local f = ForeverSquireCharacters local out = {} for _, r in ipairs(f.regions) do '
                          'if r.kind == "FontString" and r:IsShown() and r.text and r.text ~= "" and r.point then '
                          'local x = r.point[4] or 0 if not r.w or x + r.w > f.w + 1 then out[#out + 1] = r.text end end end '
                          'return out end)()') or []
        self.assertEqual(bad, [])


class WellRestedTests(Case):
    """QUEST-12f (12-05: "can we account for this ... and who to play next so no character is kept at max rested?"; "i
    JUST changed these legacy talents right now. so it was capped at 1.5 until literally just this last session"): a pool
    left before Well Rested stops at 1.5 bars away, so Ashgrove's 1.5 is full and Bumblewit (at an inn with half a bar) fills
    next at 1.5; left since, the cap is 1.8."""
    def setUp(self):
        super().setUp()
        self.s.run('''for m in NS.each() do if m.name == 'Characters' then
            m:saved().restRates = {inn = {0.00625}, out = {0.0015}}
            local w = m:charsSaved()['Bumblewit-Forever']; w.restAt = time(); w.inRest = true
        end end''')

    def since(self):
        self.s.run("for m in NS.each() do if m.name == 'Characters' then m.WELL_RESTED_SINCE = 0 end end")

    def test_left_before_the_perk_classics_cap_and_who_fills_next(self):
        d = self.data()
        self.assertEqual(d['full'], ['Ashgrove'])
        self.assertEqual(d['nextFull']['name'], 'Bumblewit')
        self.assertAlmostEqual(d['nextFull']['fullIn'], (1.5 - 0.5) / 0.0075, places=0)
        self.assertAlmostEqual(d['perkCap']['logged'], 1.8)
        self.assertTrue(d['perkCap']['old'])
        self.assertEqual(d['recs'][0]['text'], 'Level next: Bumblewit \u00b7 rested 0.5 bar, full in about 5.6 days')
        lines = self.lines()
        self.assertIn('Fills next: Bumblewit in about 5.6 days', lines)
        self.assertIn('Rested cap 1.8 bars (Well Rested; 1.5 for whoever was last played before it)', lines)
        self.assertIn('0.5 bar \u00b7 5.6 d', lines)

    def test_left_since_the_higher_cap(self):
        self.since()
        d = self.data()
        self.assertEqual(d['full'], [])                                       # 1.5 of 1.8 bars
        self.assertAlmostEqual(d['nextFull']['fullIn'], (1.8 - 0.5) / 0.0075, places=0)
        self.assertEqual(d['recs'][0]['text'], 'Level next: Bumblewit \u00b7 rested 0.5 bar, full in about 7.2 days')
        lines = self.lines()
        self.assertIn('Fills next: Bumblewit in about 7.2 days', lines)
        self.assertIn('Rested cap 1.8 bars (Well Rested)', lines)
        self.assertIn('0.5 bar \u00b7 7.2 d', lines)
        self.assertIn('1.5 bar (as kept)', lines)                              # Ashgrove: no rest state kept yet

    def test_seen_stopping_at_classics_cap_away(self):
        self.since()
        self.s.run("for m in NS.each() do if m.name == 'Characters' then m:saved().restAway = {cap = 'base', at = 0} end end")
        self.assertIn('Rested cap 1.5 bars away, 1.8 logged in (Well Rested)', self.lines())

    def test_his_own_rested_in_chat_at_login(self):
        self.s.run('fake.me.rested = 29400; fake.chat = {}')
        self.s.run("NS.charactersWindow.loginLine(NS.charactersWindow.data())")
        said = self.s.pyev('fake.chat') or []
        self.assertTrue(any("Rested: 29,400 experience, 1.0 of 1.8 bars. Everyone's: Menu > Your characters." in str(c)
                            for c in said), said)


class OpenTests(SquireCase):
    def test_it_shows_at_the_first_login_after_ten_seconds(self):              # UI-53
        s = self.make(ui=True)
        s.module(WORLD)
        s.login()
        s.run(CHARS)
        s.advance(5)
        self.assertFalse(s.ev('ForeverSquireCharacters ~= nil and ForeverSquireCharacters:IsShown()'))
        s.advance(6)
        self.assertTrue(s.ev('ForeverSquireCharacters:IsShown()'))
        self.assertTrue(any('Most rested of your other characters: Ashgrove' in c for c in s.pyev('fake.chat')))

    def test_never_after_a_reload(self):
        s = self.make(ui=True)
        s.module(WORLD)
        s.fire('ADDON_LOADED', 'ForeverSquire')
        s.fire('PLAYER_LOGIN')
        s.fire('PLAYER_ENTERING_WORLD', False, True)
        s.run(CHARS)
        s.advance(12)
        self.assertFalse(s.ev('ForeverSquireCharacters ~= nil and ForeverSquireCharacters:IsShown()'))

    def test_from_the_companion_and_fs_chars(self):
        s = self.make(ui=True)
        s.module(WORLD)
        s.login()
        s.run("NS.bus.publish('Companion.chars')")
        self.assertTrue(s.ev('ForeverSquireCharacters:IsShown()'))
        s.run("NS.bus.publish('Companion.chars')")
        self.assertFalse(s.ev('ForeverSquireCharacters:IsShown()'))
        s.run("SlashCmdList.FOREVERSQUIRE_FS('chars')")
        self.assertTrue(s.ev('ForeverSquireCharacters:IsShown()'))


if __name__ == '__main__':
    unittest.main()
