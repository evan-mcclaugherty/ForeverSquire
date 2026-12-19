"""The Companion: it shows what the Director announces and sends only picks, Stop and a mode; it keeps only where it
sits; in a fight it never moves, resizes, shows or hides the panel that holds the secure buttons (Q-SEC-13, Q-SEC-14)."""
import unittest
from pathlib import Path

from harness import ADDON, SquireCase

WORLD = '''
local _, FS = ...
FS.test = {pressed = {}}
local L = FS.module('Questing', {mode = {}})
L:answer('steps', function() return {{key = 'q1', words = 'Kill 8 Kobold Vermin', why = 'Kobold Camp Cleanup'}} end)
local B = FS.module('Satchel', {})
FS.test.bags = B
B:listen('Director.pressed', function(owner, key) table.insert(FS.test.pressed, owner .. ':' .. key) end)
'''

NEEDS = '''
local B = NS.test.bags
B:need('room', {words = 'Make room for the loot', why = 'bags full', urgency = 'now', act = {type = 'item', item = '0 5'}})
B:need('repair', {words = 'Repair at Corina Steele', why = 'gear 40%', urgency = 'way', near = true})
B:need('junk', {words = 'Sell junk', urgency = 'soon'})
B:need('clam', {words = 'Open the clam', urgency = 'now', quick = true, act = {type = 'item', item = '1 3'}})
'''


class CompanionCase(SquireCase):
    def setUp(self, saved=None):
        self.s = self.make(ui=True, saved=saved)
        self.s.module(WORLD)
        self.s.login()
        if saved is None:
            self.free_play(self.s)                                          # MODE-02: these test the board in Free play
        self.s.run(NEEDS)
        self.s.frame()

    def row_texts(self):
        return [w for w in self.s.pyev('(function() local out = {} for _, r in ipairs(NS.test.rows()) do '
                                       'if r:IsShown() then out[#out + 1] = r.text:GetText() end end return out end)()')]

    def tearDown(self):
        pass


ROWS = "function() return {} end"


class ShowTests(CompanionCase):
    def setUp(self):
        super().setUp()
        self.s.run('NS.test.rows = function() local p = ForeverSquireCompanionRows; local out = {} '
                   'for _, c in ipairs(p.children) do if c.text and c.scripts.OnClick and c ~= p.children[#p.children] then out[#out + 1] = c end end return out end')

    def test_the_rows_are_the_directors(self):
        self.assertEqual(self.row_texts(), ['Make room for the loot', 'Repair at Corina Steele'])

    def test_a_class_quest_row_says_so_and_its_reward_under_it(self):                      # QUEST-29g (12-04)
        # "there is NOTHING that says "CLASS QUEST" on the ocmpanion"; "maybe you can have a bullet under the class quest
        # saying what the reward is"
        self.s.run("NS.needs.raise('Satchel', 'cq', {words = 'Pick up Beat Bartleby · Bartleby', urgency = 'now', "
                   "tag = 'CLASS QUEST', sub = '• Teaches Taunt · 420 xp', act = {type = 'item', item = '0 6'}})")
        self.s.frame()
        self.assertIn('|cffffd100CLASS QUEST:|r Pick up Beat Bartleby · Bartleby\n|cffbfbfbf• Teaches Taunt · 420 xp|r',
                      self.row_texts())
        todo = self.s.ev('ForeverSquireTodoButton.label:GetText()')
        if 'Bartleby' in todo:
            self.assertEqual(todo, '|cffffd100CLASS QUEST:|r Pick up Beat Bartleby · Bartleby')


    def test_the_buttons_say_what_a_press_does(self):
        s = self.s
        self.assertEqual(s.ev('ForeverSquireTodoButton.label:GetText()'), 'Make room for the loot')
        self.assertEqual(s.ev('ForeverSquireQuickButton.label:GetText()'), 'Open the clam')
        self.assertEqual(s.ev("ForeverSquireTodoButton:GetAttribute('item')"), '0 5')

    def test_the_waiting_line_counts_what_the_mode_holds_back(self):
        s = self.s
        line = s.ev('(function() for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                    'if c.text and c.text:GetText() and c.text:GetText():find("^Waiting") then return c.text:GetText() end end end)()')
        self.assertEqual(line, 'Waiting: Sell junk')   # UI-66: what, not how many                       # No Mode: the junk waits for a town

    def test_a_click_on_a_row_picks_it_and_the_button_follows(self):
        s = self.s
        s.run('fake.click(NS.test.rows()[2])')
        s.frame()
        self.assertEqual(s.ev("NS.game.armed('To do').id"), 'Satchel:repair')
        self.assertEqual(s.ev('ForeverSquireTodoButton.label:GetText()'), 'Repair at Corina Steele')
        self.assertEqual(self.row_texts()[1], '> Repair at Corina Steele')

    def test_stop_lets_the_pick_go(self):
        s = self.s
        s.run('fake.click(NS.test.rows()[2])')
        s.frame()
        stop = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Stop" then return c end end end)()'
        s.run(f'fake.click({stop})')
        s.frame()
        self.assertEqual(s.ev("NS.game.armed('To do').id"), 'Satchel:room')

    def test_the_switch_and_the_chips_set_the_mode_and_the_menu_lists_none(self):
        # MODE-01..04 (11-29: "literally make a toggle switch with leveling and crafting on either side")
        s = self.s
        chip = lambda w: ('(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and '
                          f'c.text.GetText and c.text:GetText() == "{w}" then return c end end end)()')
        switch = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.knob then return c end end end)()'
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'No Mode')
        self.assertIn('Free play', s.ev('ForeverSquireCompanion.regions[2]:GetText()'))   # MODE-04: the title's word
        s.run(f'fake.click({chip("Free play")})')                                  # off: the switch's side
        s.frame()
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'Leveling')
        s.run(f'fake.click({switch})')                                             # the switch: the whole account
        s.frame()
        # UI-64 (his pick "Ask first"): Crafting asks, with the push's numbers; Cancel keeps Leveling, Start switches
        self.assertTrue(s.ev('ForeverSquireCraftConfirm:IsShown()'))
        self.assertEqual(s.ev("NS.ask('Director', 'goal')"), 'Leveling')
        s.run('fake.click(ForeverSquireCraftConfirm.children[2])')                 # Cancel
        s.frame()
        self.assertEqual(s.ev("NS.ask('Director', 'goal')"), 'Leveling')
        s.run(f'fake.click({switch})')
        s.run('fake.click(ForeverSquireCraftConfirm.children[1])')                 # Start Crafting
        s.frame()
        self.assertEqual((s.ev("NS.ask('Director', 'goal')"), s.ev("NS.ask('Director', 'mode')")), ('Crafting', 'Crafting'))
        s.run(f'fake.click({chip("Farming")})')                                    # his own, on top
        s.frame()
        self.assertEqual((s.ev("NS.ask('Director', 'goal')"), s.ev("NS.ask('Director', 'mode')")), ('Crafting', 'Farming'))
        self.assertIn('Farming', s.ev('ForeverSquireCompanion.regions[2]:GetText()'))
        s.run(f'fake.click({switch})')
        s.frame()
        self.assertEqual((s.ev("NS.ask('Director', 'goal')"), s.ev("NS.ask('Director', 'mode')")), ('Leveling', 'Farming'))
        self.assertFalse(s.ev(f'{chip("Party")}:IsShown()'))                       # MODE-03: only with his partner
        menu_btn = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Menu" then return c end end end)()'
        s.run(f'fake.click({menu_btn})')
        words = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireModeMenu.children) do '
                       'if c:IsShown() and c.text then out[#out + 1] = c.text:GetText() end end return out end)()')
        for m in ('Leveling', 'Crafting', 'Farming', 'No Mode', 'Questing'):
            self.assertNotIn(m, words)

    def test_the_lit_side_word_ends_free_play_and_farming(self):
        # MODE-02a (12-06: "i hit freeplay and there's no way to exit it"; he clicked Leveling and Crafting asked)
        s = self.s
        switch = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.knob then return c end end end)()'
        word = lambda w: f'{switch}.{w}Hit'
        chip = lambda w: ('(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and '
                          f'c.text.GetText and c.text:GetText() == "{w}" then return c end end end)()')
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'No Mode')
        s.run("SAID = {}; local say = NS.game.say; NS.game.say = function(t) SAID[#SAID + 1] = t; return say(t) end")
        s.run(f'fake.click({word("leveling")})')
        s.frame()
        self.assertEqual((s.ev("NS.ask('Director', 'goal')"), s.ev("NS.ask('Director', 'mode')")), ('Leveling', 'Leveling'))
        self.assertFalse(s.ev('ForeverSquireCraftConfirm and ForeverSquireCraftConfirm:IsShown() or false'))
        self.assertIn('Free play off: Leveling leads again.', s.pyev('SAID'))
        s.run(f'fake.click({word("leveling")})')                                   # nothing of his own on: it flips
        s.frame()
        self.assertTrue(s.ev('ForeverSquireCraftConfirm:IsShown()'))
        s.run('fake.click(ForeverSquireCraftConfirm.children[2])')                 # Cancel
        s.run(f'fake.click({chip("Farming")})')
        s.frame()
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'Farming')
        s.run(f'fake.click({word("crafting")})')                                   # the other side: flips, Farming kept
        s.run('fake.click(ForeverSquireCraftConfirm.children[1])')                 # Start Crafting
        s.frame()
        self.assertEqual((s.ev("NS.ask('Director', 'goal')"), s.ev("NS.ask('Director', 'mode')")), ('Crafting', 'Farming'))
        s.run(f'fake.click({word("crafting")})')                                   # the lit side: Farming ends
        s.frame()
        self.assertEqual((s.ev("NS.ask('Director', 'goal')"), s.ev("NS.ask('Director', 'mode')")), ('Crafting', 'Crafting'))
        self.assertIn('Farming off: Crafting leads again.', s.pyev('SAID'))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_set_says_why_when_the_settings_page_was_stopped(self):
        # UI-71 (12-06: "the Set on the top right off the companion doesn't work anymore")
        s = self.s
        set_btn = ('(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text.GetText and '
                   'c.text:GetText() == "Set" then return c end end end)()')
        s.run("SAID = {}; local say = NS.game.say; NS.game.say = function(t) SAID[#SAID + 1] = t; return say(t) end")
        s.run(f'fake.click({set_btn})')
        self.assertEqual(s.pyev('SAID'), [])                                       # a working page: no word
        s.run("for m in NS.each() do if m.name == 'Settings' then NS.stop(m, 'test', 'boom') end end")
        s.run(f'fake.click({set_btn})')
        said = s.pyev('SAID')
        self.assertEqual(len(said), 1)
        self.assertIn('The Settings window stopped on an error this session', said[0])
        self.assertIn('/fs debug', said[0])

    def test_the_menu_opens_the_hud_settings(self):
        # FARM-47c (11-29: "i can't find the old HUD settings for money nodes, farm nodes, skill up nodes")
        s = self.s
        s.run("HUDMENU = 0; NS.bus.subscribe = NS.bus.subscribe")
        mode_btn = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Menu" then return c end end end)()'
        s.run(f'fake.click({mode_btn})')
        item = ('(function() for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() and '
                'c.text:GetText() == "HUD settings: nodes and spots" then return c end end end)()')
        self.assertTrue(s.ev(f'{item} ~= nil'))
        before = s.ev("NS.bus.counts['Companion.hudMenu'] or 0")
        s.run(f'fake.click({item})')
        self.assertEqual(s.ev("NS.bus.counts['Companion.hudMenu'] or 0"), before + 1)

    def test_the_menu_holds_every_line_and_turns_auto_flights(self):                # UI-55c (12-04)
        # "where is the turn off auto flight path, settings are hard to find"; "5 better menus"
        s = self.s
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.frame(2)
        mode_btn = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Menu" then return c end end end)()'

        def words():
            s.run(f'fake.click({mode_btn})')
            out = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireModeMenu.children) do '
                         'if c:IsShown() and c.text then out[#out + 1] = c.text:GetText() end end return out end)()') or []
            return out

        def click(text):
            item = ('(function() for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() and '
                    f'c.text:GetText() == "{text}" then return c end end end)()')
            self.assertTrue(s.ev(f'{item} ~= nil'), text)
            s.run(f'fake.click({item})')
            s.frame()
        got = words()
        self.assertEqual(got[-3:], ['Auto flights: on', 'Settings...', 'Lock in place'])   # nothing cut off at 8
        self.assertIn('New leveling path from here', got)
        click('Auto flights: on')
        self.assertFalse(s.ev("NS.setting('Trips', 'flights')"))
        self.assertTrue(any(c.endswith('Auto flights off: at the flight master you pick the flight.') for c in s.pyev('fake.chat')))
        self.assertIn('Auto flights: off', words())
        click('Auto flights: off')
        self.assertTrue(s.ev("NS.setting('Trips', 'flights')"))
        words()
        before = s.ev("NS.bus.counts['Companion.settings'] or 0")
        click('Settings...')
        self.assertEqual(s.ev("NS.bus.counts['Companion.settings'] or 0"), before + 1)

    def test_the_tooltip_reads_plain_and_the_push_shows_its_numbers(self):          # UI-64 (11-30 later)
        # "make it easier to read ... when in crafting mode give me numbers ... how much gold is being held for savings
        # and how much gold its gonna take to make the push"
        s = self.s
        self.assertEqual(s.ev("NS.companion.plain('Kept for the crafts (PROF-64, 64c)')"), 'Kept for the crafts')
        self.assertEqual(s.ev("NS.companion.plain('Waits for gold: 27s (MONEY-24: a whole craft)')"),
                         'Waits for gold: 27s (a whole craft)')
        s.run("local a = NS.ask; NS.ask = function(m, k, ...) if m == 'Crafting' and k == 'summary' then return "
              "{name = 'Lenna', prof = 'Engineering', skill = 192, mark = 225, start = 150, points = 33, cost = 49000, "
              "back = 60700, have = 9977, keep = 38824, short = 77847} end return a(m, k, ...) end")
        s.run("NS.bus.publish('Director.mode', 'Crafting')")
        s.run("local g = NS.ask; NS.ask = function(m, k, ...) if m == 'Director' and k == 'goal' then return 'Crafting' end "
              "return g(m, k, ...) end")
        s.run('NS.companion.draw({}, {}, nil, nil, {})')
        texts = s.pyev("(function() local o = {} for _, l in ipairs(NS.companion.W and {} or {}) do end "
                       "return o end)()")
        lines = s.pyev("NS.companion.pushLines(NS.ask('Crafting', 'summary'))")
        self.assertIn("Lenna's Engineering  192 -> 225", lines[0])
        self.assertTrue(any('held back' in l for l in lines))
        self.assertTrue(any('Short' in l for l in lines))
        switch = '(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.knob then return c end end end)()'
        s.run(f'fake.enter({switch})')
        tip = ' '.join(s.pyev('GameTooltip.lines'))
        self.assertIn('LEVELING', tip)
        self.assertIn('CRAFTING', tip)
        self.assertIn('192 -> 225', tip)

    def test_a_row_says_why_on_hover(self):
        # UI-03, 03a (11-16: "i don't need the 'what' because that is already on the line in the companion"): the tooltip
        # explains under a gold "Why"; its title never repeats the row's words
        s = self.s
        s.run('fake.enter(NS.test.rows()[2])')
        self.assertNotIn('Repair at Corina Steele', s.ev('GameTooltip.title'))
        self.assertIn('Why', s.ev('GameTooltip.title'))
        self.assertEqual(s.pyev('GameTooltip.lines')[0].strip(), 'gear 40%')           # UI-64: indented


class FightTests(CompanionCase):
    def setUp(self):
        super().setUp()
        self.s.run('NS.test.rows = function() local p = ForeverSquireCompanionRows; local out = {} '
                   'for _, c in ipairs(p.children) do if c.text and c.scripts.OnClick and c ~= p.children[#p.children] then out[#out + 1] = c end end return out end')

    def test_the_list_changes_in_a_fight_without_touching_the_locked_panel(self):
        s = self.s
        self.assertTrue(s.ev('fake.protected(ForeverSquireCompanion)'))
        s.run('fake.enterCombat()')
        s.run("NS.test.bags:need('flee', {words = 'Run', urgency = 'now'})")
        s.frame(2)                                                   # a locked-frame change would raise here
        self.assertIn('Run', self.row_texts())
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_drag_ends_before_the_fight_locks_the_panel(self):
        s = self.s
        s.run('fake.dragStart(ForeverSquireCompanion)')
        self.assertTrue(s.ev('ForeverSquireCompanion.moving'))
        s.run('fake.enterCombat()')                                  # REGEN_DISABLED comes before the lock (Q-SEC-14)
        self.assertFalse(s.ev('ForeverSquireCompanion.moving'))
        s.run('fake.dragStart(ForeverSquireCompanion)')               # no drag starts in a fight
        self.assertFalse(s.ev('ForeverSquireCompanion.moving'))
        self.assertEqual(s.pyev('NS.errors'), [])


class PlaceTests(SquireCase):
    def test_where_it_sits_is_kept_over_a_reload(self):
        s = self.make(ui=True)
        s.login()
        s.frame()
        s.run('fake.dragStart(ForeverSquireCompanion); ForeverSquireCompanion.point = {"TOPLEFT", UIParent, "TOPLEFT", 300, -200}; '
              'fake.dragStop(ForeverSquireCompanion)')
        saved = s.logout()
        s2 = self.make(ui=True, saved=saved)
        s2.login()
        s2.frame()
        self.assertEqual((s2.ev('ForeverSquireCompanion.point[4]'), s2.ev('ForeverSquireCompanion.point[5]')), (300, -200))

    def test_the_keys_reach_the_buttons(self):
        xml = (ADDON / 'Bindings.xml').read_text(encoding='utf-8')
        self.assertIn('CLICK ForeverSquireTodoButton:LeftButton', xml)
        self.assertIn('CLICK ForeverSquireQuickButton:LeftButton', xml)
        s = self.make(ui=True)
        self.assertEqual(s.ev('_G["BINDING_NAME_CLICK ForeverSquireTodoButton:LeftButton"]'), 'To do')


if __name__ == '__main__':
    unittest.main()
