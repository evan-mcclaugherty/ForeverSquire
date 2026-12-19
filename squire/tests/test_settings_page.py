"""The Settings page (squire/spec/director.md, Settings): who does what as facts (UI-31), the two panels and the Characters
panel (UI-51), every module's On/Off (the blueprint's "Any module can be switched off"), and the setup check (OTHER-16)."""
import unittest

from harness import SquireCase, toc_files

ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'
ALT = 'Corwin Ashgrove-CAMWOW US2 Realm 3 PvE'
SAVED = '''{schema = 1, modules = {Characters = {v = 1, account = {}, logs = {}, chars = {
    ["%s"] = {name = "Corwin Ashgrove", level = 30, class = "HUNTER", side = "A",
              skills = {Tailoring = {rank = 140, max = 150}, Fishing = {rank = 60, max = 75}}}}}}}''' % ALT
MY_SKILLS = "fake.skillLines = {{'Tailoring', 116, 150}, {'Cooking', 40, 75}}"


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(ui=True, saved=SAVED, before=MY_SKILLS, plugs=['GearWeights'])
        self.s.login()
        self.s.advance(5)

    def facts(self):
        return self.s.pyev("NS.ask('Settings', 'facts')")

    def chat(self):
        return self.s.pyev('fake.chat') or []


class FactsTests(Base):
    def tick(self, prof, key):
        return ('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.chip and c:IsShown() and '
                'c.prof == "%s" and c.key == "%s" then return c end local r = walk(c) if r then return r end end end '
                'return walk(ForeverSquireSettings) end)()' % (prof, key))

    def test_the_page_states_who_does_what(self):
        f = self.facts()
        rows = {r['label']: r for r in f['levelers']}
        self.assertNotIn('Alchemy', rows)                                            # nobody has it: no row
        tail = rows['Tailoring']
        self.assertEqual([c['key'] for c in tail['chars']], [ALT, ME])               # every one who has it, most skill first
        self.assertEqual(tail['leader'], ALT)                                        # "the" leveler: the most skill
        alt = tail['chars'][0]
        self.assertEqual((alt['skill'], alt['on']), (140, True))                     # on at first (11-29)
        self.assertEqual(alt['line'], self.s.ev("NS.ask('Craft routes', 'paceLine', 30)"))   # the pace's line at level 30
        self.assertEqual([c['key'] for c in rows['Fishing']['chars']], [ALT])
        self.assertEqual(f['roles'], {'cook': ME, 'fisherman': ALT})                # the most-skilled
        self.assertTrue(any(t.startswith('Tailoring: Corwin Ashgrove 140/') for t in f['text']))
        self.assertIn('Cook (most skill): Corwin Sparkwright', f['text'])

    def test_each_character_has_a_tick_with_its_skill_and_pace(self):
        s = self.s
        s.run("NS.bus.publish('Companion.settings')")
        t = self.tick('Tailoring', ME)
        self.assertTrue(s.ev(f'{t}.on'))
        self.assertRegex(s.ev(f'{t}.text:GetText()'), r'Sparkwright\|r \|cff[0-9a-f]{6}116 / \d+')
        self.assertIn('Cook (most skill): Corwin Sparkwright', s.ev('(function() local function walk(f) for _, r in ipairs(f.regions or {}) do if r.text and tostring(r.text):find("^Cook") then return r.text end end for _, c in ipairs(f.children or {}) do local x = walk(c) if x then return x end end end return walk(ForeverSquireSettings) end)()'))

    def test_his_own_tick_goes_through_craft_routes(self):
        s = self.s
        s.run("NS.bus.publish('Companion.settings')")
        s.run(f"fake.click({self.tick('Tailoring', ME)})")
        self.assertFalse(s.ev(f"NS.ask('Craft routes', 'levels', '{ME}', 'Tailoring')"))
        self.assertFalse(s.ev("NS.setting('Craft routes', 'levelTailoring')"))
        self.assertFalse(s.ev(f"{self.tick('Tailoring', ME)}.on"))
        s.run(f"fake.click({self.tick('Tailoring', ME)})")                          # and back on
        self.assertTrue(s.ev(f"NS.ask('Craft routes', 'levels', '{ME}', 'Tailoring')"))

    def test_another_characters_tick_is_its_own_switch(self):
        s = self.s
        s.run("NS.test = {}; NS.module('Listener', {}):listen('Settings.leveler', function(p, k, on) NS.test.asked = {p, k, on} end)")
        s.run("NS.bus.publish('Companion.settings')")
        s.run(f"fake.click({self.tick('Tailoring', ALT)})")
        self.assertEqual(s.pyev('NS.test.asked'), ['Tailoring', ALT, False])
        self.assertFalse(s.ev(f"NS.ask('Craft routes', 'levels', '{ALT}', 'Tailoring')"))
        self.assertFalse(s.ev(f"NS.settingOf('Craft routes', 'levelTailoring', '{ALT}')"))
        self.assertTrue(s.ev(f"NS.ask('Craft routes', 'levels', '{ME}', 'Tailoring')"))   # his own stays
        self.assertEqual(s.ev("NS.ask('Craft routes', 'leveler', 'Tailoring')"), ME)      # the most skill still leveling

    def test_first_aid_and_gathering_are_ticks_too(self):
        s = self.make(ui=True, saved=SAVED, before="fake.skillLines = {{'First Aid', 80, 150}, {'Mining', 30, 75}}",
                      plugs=['GearWeights'])
        s.login()
        s.advance(5)
        rows = {r['label']: r for r in s.pyev("NS.ask('Settings', 'facts').levelers")}
        self.assertIn('First Aid', rows)
        self.assertIn('Mining', rows)
        s.run("NS.bus.publish('Companion.settings')")
        tick = ('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.chip and c:IsShown() and '
                'c.prof == "Mining" then return c end local r = walk(c) if r then return r end end end '
                'return walk(ForeverSquireSettings) end)()')
        s.run(f'fake.click({tick})')
        self.assertFalse(s.ev(f"NS.ask('Craft routes', 'levels', '{ME}', 'Mining')"))


class BigAccountTests(SquireCase):
    """Eight characters with three or four professions each still fit, with no scrolling (UI-51)."""
    def test_a_big_account_fits_the_panel(self):
        profs = ['Tailoring', 'Enchanting', 'Mining', 'Herbalism', 'Skinning', 'Leatherworking', 'Alchemy', 'Blacksmithing']
        chars = []
        for i, name in enumerate(['Tidwell', 'Ashgrove', 'Idlewood', 'Marvel', 'Wishbone', 'Thumpwell', 'Wobble']):
            skills = ', '.join(f'{p} = {{rank = {50 + i}, max = 75}}' for p in (profs[i], profs[(i + 3) % 8]))
            skills += ', Cooking = {rank = 10, max = 75}, ["First Aid"] = {rank = 20, max = 75}, Fishing = {rank = 5, max = 75}'
            chars.append(f'["Corwin {name}-CAMWOW US2 Realm 3 PvE"] = {{name = "Corwin {name}", level = {10 + i}, '
                         f'class = "MAGE", side = "A", skills = {{{skills}}}}}')
        saved = '{schema = 1, modules = {Characters = {v = 1, account = {}, logs = {}, chars = {' + ', '.join(chars) + '}}}}'
        s = self.make(ui=True, saved=saved, before="fake.skillLines = {{'Tailoring', 116, 150}, {'Cooking', 40, 75}, "
                                                   "{'First Aid', 60, 75}, {'Fishing', 30, 75}}")
        s.login()
        s.advance(5)
        s.run("NS.bus.publish('Companion.settings')")
        bad = s.pyev('(function() local W, H = ForeverSquireSettings.w, ForeverSquireSettings.h local bad = {} '
                     'local function walk(f, ox, oy) for _, c in ipairs(f.children or {}) do if c:IsShown() then '
                     'local x, y = ox, oy if c.point and c.point[1] == "TOPLEFT" and c.point[2] == f then x, y = ox + (c.point[4] or 0), oy - (c.point[5] or 0) end '
                     'if x + (c.w or 0) > W + 1 or y + (c.h or 0) > H - 30 then bad[#bad + 1] = tostring(c.prof or c.kind) end '
                     'walk(c, x, y) end end end walk(ForeverSquireSettings, 0, 0) return bad end)()') or []
        self.assertEqual(bad, [])
        shown = s.ev('(function() local n = 0 local function walk(f) for _, c in ipairs(f.children or {}) do if c.chip and c:IsShown() then n = n + 1 end walk(c) end end walk(ForeverSquireSettings) return n end)()')
        self.assertEqual(shown, sum(len(r['chars']) for r in s.pyev("NS.ask('Settings', 'facts').levelers")))   # every tick


class CharactersTests(Base):
    def test_resting_and_the_spec_of_another_character_are_set_here(self):
        s = self.s
        s.run("NS.test = {}; NS.module('Ear', {}):listen('Core.settingOfChanged', function(n, k, v, c) NS.test.of = {n, k, v, c} end)")
        s.run("NS.module('Ear2', {}):listen('Core.settingChanged', function(n, k) NS.test.mine = {n, k} end)")
        s.run("NS.bus.publish('Companion.settings')")
        row = ('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.data and c.data.key == "%s" and c.rest '
               'then return c end local r = walk(c) if r then return r end end end return walk(ForeverSquireSettings) end)()' % ALT)
        self.assertEqual(s.ev(f'{row}.name:GetText()'), 'Corwin Ashgrove (30)')
        self.assertAlmostEqual(s.ev(f'{row}.name.color[1]'), 0.67, places=2)           # in its class colour
        s.run(f'fake.click({row}.rest)')
        self.assertTrue(s.ev(f"NS.settingOf('Characters', 'resting', '{ALT}')"))
        self.assertFalse(s.ev("NS.setting('Characters', 'resting')"))              # not the one playing
        self.assertEqual(s.pyev('NS.test.of'), ['Characters', 'resting', True, ALT])
        self.assertIsNone(s.pyev('NS.test.mine'))                                  # never taken for him
        self.assertEqual(s.ev(f'{row}.alpha'), 0.55)                               # a Resting row is dimmed
        s.run(f'fake.click({row}.spec[2])')
        self.assertEqual(s.ev(f"NS.settingOf('Gear', 'spec', '{ALT}')"), 2)
        self.assertTrue(s.ev(f'{row}.spec[2].on'))
        s.run(f'fake.click({row}.spec[2])')                                       # a click again clears it
        self.assertEqual(s.ev(f"NS.settingOf('Gear', 'spec', '{ALT}')"), 0)

    def test_a_setting_of_another_is_kept_in_its_range(self):
        s = self.s
        self.assertFalse(s.ev(f"(NS.setSettingOf('Gear', 'spec', 9, '{ALT}'))"))
        self.assertFalse(s.ev(f"(NS.setSettingOf('Gear', 'minUpgrade', 60, '{ALT}'))"))   # an account setting
        self.assertTrue(s.ev(f"(NS.setSettingOf('Gear', 'spec', 3, '{ME}'))"))          # the one playing: as setSetting
        self.assertEqual(s.ev("NS.setting('Gear', 'spec')"), 3)

    def test_the_gear_minimums_step_within_range(self):
        s = self.s
        s.run("NS.bus.publish('Companion.settings')")
        before = s.ev("NS.setting('Gear', 'minUpgrade')")
        s.run('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.plus then fake.click(c.plus) return true end if walk(c) then return true end end end walk(ForeverSquireSettings) end)()')
        self.assertEqual(s.ev("NS.setting('Gear', 'minUpgrade')"), before + 5)


class ModulesTests(SquireCase):
    def test_every_module_that_can_be_switched_off_has_an_on_off(self):
        s = self.make(files=toc_files())
        s.login()
        s.frame(2)
        s.run("NS.bus.publish('Companion.settings')")
        s.run('(function() for _, c in ipairs(ForeverSquireSettings.children) do if c.text and c.text:GetText() == "Modules" then fake.click(c) end end end)()')
        switchable = s.pyev('(function() local out = {} for _, m in ipairs(NS.moduleList()) do if not m.always then out[#out + 1] = m.name end end return out end)()')
        self.assertGreater(len(switchable), 60)
        cells = s.pyev('(function() local out = {} local function walk(f) for _, c in ipairs(f.children or {}) do if c.mod and c:IsShown() then out[#out + 1] = c.mod end walk(c) end end walk(ForeverSquireSettings) return out end)()')
        self.assertEqual(sorted(cells), sorted(switchable))
        self.assertNotIn('Settings', cells)                       # the page that switches them back on stays on
        for name in switchable:
            s.run('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.mod == "%s" then fake.click(c) return true end if walk(c) then return true end end end walk(ForeverSquireSettings) end)()' % name)
            on = s.ev('(function() local function walk(f) for _, c in ipairs(f.children or {}) do if c.line and c:IsShown() and c.line.kind == "module" then return c.a.text:GetText() end local r = walk(c) if r then return r end end end return walk(ForeverSquireSettings) end)()')
            self.assertIn(on, ('On', 'Off', 'Stopped'), name)
        mine = [e for e in s.pyev('NS.errors') or [] if e['module'] in ('Settings', 'Find', 'Find panel', 'Debug')]
        self.assertEqual(mine, [])


class SetupTests(SquireCase):
    def setUp(self):
        self.s = self.make(ui=True, before="fake.loaded.Sparkles_Forever = true; fake.loaded.ShortestPathForever = true; "
                                           "ShortestPathForeverDB = {journey = true, mapPinRoutes = true}; "
                                           "fake.cvars.nameplateShowFriendlyNPCs = '0'; fake.cvars.SoftTargetIconInteract = '0'")
        self.s.login()

    def lines(self):
        return {l['text']: l for l in self.s.pyev("NS.ask('Settings', 'setup')")}

    def test_each_thing_it_counts_on_is_ok_or_to_check_with_why(self):
        lines = self.lines()
        self.assertFalse(lines['Game: friendly NPC nameplates on']['ok'])
        self.assertTrue(lines['Game: interact icons over NPCs off']['ok'])
        self.assertFalse(lines['Sparkles_Forever off']['ok'])
        self.assertIn('untick Sparkles_Forever', lines['Sparkles_Forever off']['step'])
        self.assertTrue(lines["Shortest Path's journeys on"]['ok'])
        self.assertFalse(lines["Shortest Path's trips to map pins off"]['ok'])
        self.assertNotIn('TrackingSwitch_X off', lines)                         # an addon not there is no line
        self.assertNotIn("GatherMate2's own minimap icons off", lines)
        self.assertFalse(lines['OneForAll on']['ok'])
        self.assertFalse(lines['Shortest Path: teleports only when they save your minimum']['ok'])   # a mage

    def test_once_a_session_a_chat_line_counts_them(self):
        self.s.advance(21)
        said = [c for c in self.s.pyev('fake.chat') if 'Setup:' in c]
        self.assertEqual(len(said), 1)
        self.assertIn('5 things to check: /fs setup', said[0])                   # a mage: the teleports line too

    def test_the_fix_button_sets_a_game_setting_on_his_click(self):
        s = self.s
        s.run("SlashCmdList.FOREVERSQUIRE_FS('setup')")
        self.assertTrue(s.ev('ForeverSquireSetup:IsShown()'))
        s.run('(function() for _, r in ipairs(ForeverSquireSetup.children) do if r.fix and r:IsShown() and r.fix:IsShown() then fake.click(r.fix) return end end end)()')
        self.assertEqual(s.ev("fake.cvars.nameplateShowFriendlyNPCs"), '1')
        self.assertTrue(self.lines()['Game: friendly NPC nameplates on']['ok'])

    def test_the_settings_page_has_a_setup_button(self):
        s = self.s
        s.run("NS.bus.publish('Companion.settings')")
        s.run('(function() for _, c in ipairs(ForeverSquireSettings.children) do if c.text and c.text:GetText() == "Setup check" then fake.click(c) end end end)()')
        self.assertTrue(s.ev('ForeverSquireSetup:IsShown()'))


if __name__ == '__main__':
    unittest.main()
