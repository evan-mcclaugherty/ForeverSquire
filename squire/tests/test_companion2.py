"""The Companion around its rows (squire/spec/director.md, 11-29): a click on the picked row does it (UI-07), the wheel
and the out-of-view line (UI-18), lock and fold (UI-19), the buff buttons (UI-43), the To do's red edge and the Quick's
orange pulse (FIGHT-18a, FIELD-05), the trip's strip (UI-58), the Dungeon button's list (DUNGEON-08), the menu's "Your
characters" (UI-55b), and the one right-click menu with the plan's choices (QUEST-22b, JOURNEY-15)."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {pressed = {}}
local L = FS.module('Questing', {mode = {}})
FS.test.steps = {}
L:answer('steps', function() return FS.test.steps end)
L:answer('questOf', function(key) return FS.test.quests and FS.test.quests[key] end)
L:answer('journey', function() return {stamp = 1} end)
local B = FS.module('Satchel', {})
FS.test.bags = B
FS.test.errands = FS.module('Errand box', {})
B:listen('Director.pressed', function(owner, key) table.insert(FS.test.pressed, owner .. ':' .. key) end)
local G = FS.module('Dungeon guide', {})
G:answer('find', function(words)
    if words ~= 'dungeons' then return nil end
    return {{kind = 'dungeon', name = 'The Deadmines', lo = 17, hi = 26, fit = 'fits', words = 'The Deadmines (17-26) · fits',
             why = 'Through Moonbrook', place = {map = 1436, x = 42, y = 72, name = 'The Deadmines entrance'}},
            {kind = 'dungeon', name = 'Ragefire Chasm', lo = 13, hi = 18, fit = 'outgrown', words = 'Ragefire Chasm (13-18)',
             place = {map = 1454, x = 52, y = 49, name = 'Ragefire Chasm entrance'}}}
end)
function FS.test.stub(name, ask, fn) for m in FS.each() do if m.name == name then m.answers[ask] = fn end end end
'''

ROWS = ('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
        'if c.rowId and c:IsShown() then out[#out + 1] = c end end return out end)()')


def header(label):
    return (f'(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == '
            f'"{label}" then return c end end end)()')


def menu_item(frame, words):
    return (f'(function() for _, c in ipairs({frame}.children) do if c:IsShown() and c.text and c.text:GetText() and '
            f'c.text:GetText():find("{words}", 1, true) then return c end end end)()')


class Case(SquireCase):
    def setUp(self, saved=None):
        self.s = self.make(ui=True, saved=saved)
        self.s.module(WORLD)
        self.s.login()
        self.s.run("NS.bus.publish('Companion.mode', 'Questing')")
        if saved is None:
            self.no_app_question(self.s)                                     # MODE-01: Leveling's journey question
        self.s.frame(2)

    def need(self, key, urgency='now', **extra):
        more = ''.join(f", {k} = {v}" for k, v in extra.items())
        self.s.run(f"NS.test.bags:need('{key}', {{words = '{key}', urgency = '{urgency}'{more}}})")
        self.s.frame(2)

    def texts(self):
        return self.s.pyev(f'(function() local out = {{}} for _, r in ipairs({ROWS}) do out[#out + 1] = r.text:GetText() end '
                           'return out end)()') or []

    def armed(self):
        a = self.s.pyev("NS.game.armed('To do')")
        return a and a['id']

    def menu(self, words):
        self.s.run(f'fake.click({header("Menu")})')
        self.s.run(f'fake.click({menu_item("ForeverSquireModeMenu", words)})')
        self.s.frame(2)


class ClickTests(Case):
    def test_a_click_picks_and_a_click_on_the_picked_row_does_it(self):       # UI-07
        self.need('a', minutes=1)
        self.need('b', minutes=2)
        self.s.run(f'fake.click({ROWS}[2])')
        self.s.frame(2)
        self.assertEqual(self.armed(), 'Satchel:b')
        self.assertEqual(self.s.pyev('NS.test.pressed'), [])
        self.s.run(f'fake.click({ROWS}[2])')
        self.assertEqual(self.s.pyev('NS.test.pressed'), ['Satchel:b'])

    def test_the_tooltip_never_repeats_the_row(self):                          # UI-03a
        self.need('a', why="'gear 40%'", wait="'next town'", minutes=3)
        self.s.run(f'fake.enter({ROWS}[1])')
        self.assertNotIn('a', self.s.ev('GameTooltip.title').replace('|cffffd100', '').replace('|r', '').replace('Why', ''))
        lines = self.s.pyev('GameTooltip.lines')
        self.assertEqual(lines[0].strip(), 'gear 40%')                            # UI-64: indented, under dividers
        self.assertIn('next town', [l.strip() for l in lines])
        self.assertTrue(any('About 3 min' in l for l in lines))


class ScrollTests(Case):
    def setUp(self, saved=None):
        super().setUp(saved)
        for i in range(12):
            self.s.run(f"NS.test.bags:need('r{i:02d}', {{words = 'r{i:02d}', urgency = 'now', minutes = {i}}})")
        self.s.frame(2)

    def more(self):
        return self.s.ev('(function() for _, c in ipairs(ForeverSquireCompanionRows.children) do if c.text and not c.rowId and '
                         'c:IsShown() and c.text:GetText() and c.text:GetText():find("below") or (c.text and c:IsShown() and '
                         'c.text:GetText() and c.text:GetText():find("above")) then return c.text:GetText() end end end)()')

    def test_the_rows_past_eight_scroll_and_a_line_says_how_many(self):       # UI-18
        self.assertEqual(self.texts(), [f'r{i:02d}' for i in range(8)])
        self.assertEqual(self.more(), '4 more below: scroll')
        self.s.run('ForeverSquireCompanionRows.scripts.OnMouseWheel(ForeverSquireCompanionRows, -1)')
        self.assertEqual(self.texts()[0], 'r01')
        self.assertEqual(self.more(), '1 above, 3 below')
        self.s.run('ForeverSquireCompanionRows.scripts.OnMouseWheel(ForeverSquireCompanionRows, 1)')
        self.assertEqual(self.texts()[0], 'r00')

    def test_the_wheel_over_to_do_moves_the_pick_and_keeps_it_in_view(self):  # UI-18
        for _ in range(9):
            self.s.run('ForeverSquireTodoButton.scripts.OnMouseWheel(ForeverSquireTodoButton, -1)')
            self.s.frame(2)
        self.assertEqual(self.armed(), 'Satchel:r09')
        self.assertIn('> r09', self.texts())


class TwoWindowTests(Case):                                                      # UI-67a (12-01)
    # "2 SEPARATE scrollable windows, not one window, so i can actually see the blue todos"
    def setUp(self, saved=None):
        super().setUp(saved)
        self.s.run("NS.director.ERRANDS['Errand box'] = true")
        self.s.run("for m in NS.each() do if m.name == 'Companion' then m:saved().errandsOpen = true end end")
        for i in range(10):
            self.s.run(f"NS.test.bags:need('r{i:02d}', {{words = 'r{i:02d}', urgency = 'now', minutes = {i}}})")
        for i in range(8):
            self.s.run(f"NS.test.errands:need('e{i:02d}', {{words = 'e{i:02d}', urgency = 'now', minutes = {20 + i}}})")
        self.s.frame(2)

    def lines(self):
        return self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                           'if c.text and not c.rowId and c:IsShown() and c.text:GetText() and (c.text:GetText():find("below") '
                           'or c.text:GetText():find("above")) then out[#out + 1] = c.text:GetText() end end return out end)()')

    def test_each_window_shows_its_rows_and_scrolls_on_its_own(self):
        texts = self.texts()
        self.assertEqual(texts, [f'r{i:02d}' for i in range(8)] + [f'e{i:02d}' for i in range(6)])
        self.assertEqual(self.lines(), ['2 more below: scroll', '2 more below: scroll'])
        self.s.run('(function() for _, c in ipairs(ForeverSquireCompanionRows.children) do if c.wheel and c ~= '
                   'ForeverSquireCompanionRows then c.scripts.OnMouseWheel(c, -1) end end end)()')
        texts = self.texts()
        self.assertEqual(texts[:8], [f'r{i:02d}' for i in range(8)])                  # the Journey's stays
        self.assertEqual(texts[8:], [f'e{i:02d}' for i in range(1, 7)])              # the Errands' moved
        self.s.run('ForeverSquireCompanionRows.scripts.OnMouseWheel(ForeverSquireCompanionRows, -1)')
        texts = self.texts()
        self.assertEqual(texts[:8], [f'r{i:02d}' for i in range(1, 9)])
        self.assertEqual(texts[8:], [f'e{i:02d}' for i in range(1, 7)])


class LockFoldTests(Case):
    def test_locked_it_never_drags(self):                                     # UI-19
        self.menu('Lock in place')
        self.s.run('fake.dragStart(ForeverSquireCompanion)')
        self.assertFalse(self.s.ev('ForeverSquireCompanion.moving'))
        self.menu('Unlock')
        self.s.run('fake.dragStart(ForeverSquireCompanion)')
        self.assertTrue(self.s.ev('ForeverSquireCompanion.moving'))

    def test_folded_only_the_list_goes_and_it_is_kept(self):                  # UI-19
        self.need('a')
        fold = '(function() local c = ForeverSquireCompanionRows.children return c[#c] end)()'
        self.assertEqual(self.s.ev(f'{fold}.text:GetText()'), '-')
        self.s.run(f'fake.click({fold})')
        self.assertEqual(self.texts(), [])
        self.assertEqual(self.s.ev(f'{fold}.text:GetText()'), '+')
        self.assertEqual(self.s.ev('ForeverSquireTodoButton.label:GetText()'), 'a')       # the button stays
        saved = self.s.logout()
        self.setUp(saved=saved)
        self.need('a')
        self.assertEqual(self.texts(), [])
        self.s.run(f'fake.click({fold})')
        self.assertEqual(self.texts(), ['a'])


class BuffTests(Case):
    EAT = ("NS.needs.raise('Experience food', 'eat', {words = 'Eat Smoked Bear Meat', quick = true, urgency = 'now', "
           "act = {type = 'item', item = '0 4'}, why = 'Well Fed has worn off'})")

    def test_a_missing_buff_is_a_small_button_under_the_companion(self):      # UI-43
        self.s.run(self.EAT)
        self.s.frame(2)
        self.assertTrue(self.s.ev('ForeverSquireBuffBar:IsShown()'))
        self.assertTrue(self.s.ev('ForeverSquireBuff1Button:IsShown()'))
        self.assertFalse(self.s.ev('ForeverSquireBuff2Button:IsShown()'))
        self.assertNotIn('Eat Smoked Bear Meat', self.texts())
        self.assertNotEqual(self.s.ev('ForeverSquireQuickButton.label:GetText()'), 'Eat Smoked Bear Meat')
        self.s.run('fake.enter(ForeverSquireBuff1Button)')
        self.assertIn('Well Fed is missing', self.s.ev('GameTooltip.title'))
        self.assertTrue(self.s.ev('ForeverSquireBuffBar.point[2] == ForeverSquireCompanion'))     # never moves in a fight

    def test_a_buff_button_shows_its_items_icon_and_count(self):              # UI-43a (12-14)
        # "i know i have the food buff in my bags you had me buy it but it never has me eat it": the food named
        # "item:21072" read as no item, so the button was a question mark with no count
        self.s.run("fake.bags[0] = fake.bags[0] or {size = 16, items = {}}; fake.bags[0].items[4] = {id = 21072, count = 20}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(3)
        self.s.frame(2)
        self.assertEqual(self.s.ev("NS.ask('Characters', 'count', 21072, 'bags')"), 20)
        self.s.run("NS.game.itemIcon = function(id) return 'icon:' .. tostring(id) end")
        self.s.run(self.EAT.replace("item = '0 4'", "item = 'item:21072'"))
        self.s.frame(3)
        self.assertTrue(self.s.ev('ForeverSquireBuff1Button:IsShown()'))
        self.assertEqual(self.s.ev('ForeverSquireBuff1Button.icon.texture'), 'icon:21072')
        self.assertEqual(self.s.ev('ForeverSquireBuff1Button.count:GetText()'), '20')

    def test_in_a_fight_the_bar_waits_for_its_end(self):                      # UI-43, Q-SEC-13
        self.s.run('fake.enterCombat()')
        self.need('stone', buff="'Weapon stone'", act="{type = 'item', item = '0 5'}")   # a need saying its own buff
        self.s.frame(2)                                                      # a locked-frame change would raise here
        self.assertFalse(self.s.ev('ForeverSquireBuffBar:IsShown()'))
        self.s.run('fake.leaveCombat()')
        self.s.frame(2)
        self.assertTrue(self.s.ev('ForeverSquireBuffBar:IsShown()'))
        self.assertEqual(self.s.pyev('NS.errors'), [])


class AlertTests(Case):
    def test_the_ammo_rows_red_edge_and_the_poison_rows_pulse(self):          # FIGHT-18a, FIELD-05
        edge = 'ForeverSquire{0}Button.edges[1]'
        self.assertFalse(self.s.ev(edge.format('Todo') + ':IsShown()'))
        self.s.run("NS.needs.raise('Hunter', 'ammoLow', {words = 'Ammo: 1 stack left', urgency = 'now', minutes = -5})")
        self.s.run("NS.needs.raise('Rogue', 'poison', {words = 'Poison your main hand', urgency = 'now', quick = true})")
        self.s.frame(2)
        self.assertTrue(self.s.ev(edge.format('Todo') + ':IsShown()'))
        self.assertEqual(self.s.pyev(edge.format('Todo') + '.colorTexture')[:3], [1, 0.15, 0.1])
        self.assertTrue(self.s.ev(edge.format('Quick') + ':IsShown()'))
        self.assertEqual(self.s.pyev(edge.format('Quick') + '.colorTexture')[:3], [1, 0.55, 0.05])
        self.s.run("NS.needs.drop('Hunter', 'ammoLow')")
        self.s.frame(2)
        self.assertFalse(self.s.ev(edge.format('Todo') + ':IsShown()'))


class StripTests(Case):
    STRIP = '''NS.test.stub('Trips', 'strip', function() return {goal = 'Thelsamar', left = 330, part = 0.3,
        done = {{mode = 'walk', text = 'Walk to Dungar Longdrink', seconds = 140}},
        legs = {{mode = 'flight', text = 'Fly to Thelsamar', seconds = 300}, {mode = 'walk', text = 'Walk to Thelsamar', seconds = 30}}} end)'''

    def chips(self):
        return self.s.pyev('(function() local s = ForeverSquireCompanionRows.children[' + str(9) + '] '
                           'local out = {} for _, c in ipairs(s.chipsShown or {}) do out[#out + 1] = c.text .. "|" .. c.state end '
                           'return out end)()') or []

    def test_the_trip_is_one_strip_of_legs(self):                              # UI-58
        self.s.run(self.STRIP)
        self.s.run("NS.bus.publish('Trips.legs', 'x')")
        self.s.frame(1)
        self.assertEqual(self.chips(), ['Walk 3 min|done', 'Fly 5 min|now', 'Walk 30 s|next', 'Thelsamar|stop'])
        head = self.s.ev('ForeverSquireCompanionRows.children[9].head:GetText()')
        self.assertEqual(head, 'To Thelsamar · 6 min left')
        # UI-58c (12-08, "why is there a big blank gap in the companion?"): it stands in the rows' box, under the buttons
        pt = 'ForeverSquireCompanionRows.children[9].point'
        self.assertTrue(self.s.ev(pt + ' ~= nil'))
        self.assertEqual(self.s.pyev('{%s[1], %s[3], %s[4], %s[5]}' % (pt, pt, pt, pt)), ['TOPLEFT', 'TOPLEFT', 6, -2])
        self.assertTrue(self.s.ev(pt + '[2] == ForeverSquireCompanionRows'))
        self.assertTrue(self.s.ev('ForeverSquireCompanionRows.children[9].bar:IsShown()'))
        self.s.run("NS.test.stub('Trips', 'strip', function() return nil end)")
        self.s.run("NS.bus.publish('Trips.ended', 'x')")
        self.assertFalse(self.s.ev('ForeverSquireCompanionRows.children[9]:IsShown()'))

    def test_the_strip_names_the_trips_end_and_what_waits_there(self):           # UI-58b (12-07)
        # "you have to tell me somewhere the FINAL destination so i can decide whether or not to take the full trip"
        self.s.run("NS.needs.raise('Satchel', 'cq', {words = 'Pick up Confounding Flash · Laurna Morninglight', "
                   "urgency = 'now', tag = 'CLASS QUEST', sub = '• Teaches Confounding Flash · 210 xp', minutes = 1})")
        self.s.frame(2)
        self.s.run('''NS.test.stub('Trips', 'strip', function() return {goal = 'Pick up Confounding Flash · Laurna Morninglight',
            where = 'Darnassus', id = 'Satchel:cq', left = 1680, part = 0, done = {},
            legs = {{mode = 'hearth', text = 'Hearth', seconds = 10}, {mode = 'boat', text = 'Boat', seconds = 400}}} end)''')
        self.s.run("NS.bus.publish('Trips.legs', 'x')")
        self.s.frame(1)
        strip = 'ForeverSquireCompanionRows.children[9]'
        self.assertEqual(self.s.ev(strip + '.head:GetText()'), 'To Darnassus · 28 min left')
        self.assertEqual(self.s.ev(strip + '.what:GetText()'),
                         '|cffffd100CLASS QUEST:|r Pick up Confounding Flash · Laurna Morninglight  • Teaches Confounding Flash · 210 xp')
        self.assertTrue(self.s.ev(strip + '.what:IsShown()'))
        # its legs not known yet (Shortest Path still finding them): the place and what waits there still show
        self.s.run('''NS.test.stub('Trips', 'strip', function() return {goal = 'Pick up Confounding Flash · Laurna Morninglight',
            where = 'Darnassus', id = 'Satchel:cq', done = {}, legs = {}} end)''')
        self.s.run("NS.bus.publish('Trips.legs', 'x')")
        self.s.frame(1)
        self.assertTrue(self.s.ev(strip + ':IsShown()'))
        self.assertEqual(self.s.ev(strip + '.head:GetText()'), 'To Darnassus')

    def test_a_boat_under_way_shows_a_clock_and_too_many_legs_a_count(self):   # UI-58
        self.s.run('''NS.test.stub('Trips', 'strip', function() local legs = {{mode = 'boat', text = 'Boat to Auberdine', seconds = 410}}
            for i = 1, 9 do legs[#legs + 1] = {mode = 'walk', text = 'Walk', seconds = 60} end
            return {goal = 'Auberdine', left = 950, part = 0, done = {}, legs = legs} end)''')
        self.s.run("NS.bus.publish('Trips.legs', 'x')")
        chips = self.chips()
        self.assertEqual(chips[0], 'Boat 6:50|now')
        self.assertTrue(chips[-1].startswith('+') and chips[-1].endswith('|more'))


class MenuTests(Case):
    def dungeon_words(self):
        return self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireDungeonMenu.children) do '
                           'if c:IsShown() then out[#out + 1] = c.text:GetText() end end return out end)()')

    def chip_lit(self):
        col = self.s.pyev(f'{header("Dungeon")}.text.color') or {}
        return round(col.get(1, col.get('1', 0)) if isinstance(col, dict) else col[0], 2) == 0.35

    def test_the_dungeon_button_lists_the_dungeons_leads_to_one_and_stops_it(self):   # DUNGEON-08 (was UI-55b's menu)
        self.s.run(f'fake.click({header("Menu")})')
        self.assertIsNone(self.s.pyev(menu_item("ForeverSquireModeMenu", "Go to a dungeon")))   # off the Menu
        self.s.run(f'fake.click({header("Menu")})')
        self.assertFalse(self.chip_lit())
        self.s.run(f'fake.click({header("Dungeon")})')
        self.s.frame(1)
        self.assertTrue(self.s.ev('ForeverSquireDungeonMenu:IsShown()'))
        words = self.dungeon_words()
        self.assertEqual(words[:2], ['Ragefire Chasm - no quests', 'The Deadmines - no quests'])   # DUNGEON-07: by level, all
        self.assertIn('All dungeons and raids', words[-1])
        self.s.run(f'fake.click({menu_item("ForeverSquireDungeonMenu", "The Deadmines")})')
        self.s.frame(2)
        lead = self.s.pyev("NS.ask('Director', 'leading')")
        self.assertEqual((lead['id'], lead['words']), ('Director:pin', 'The Deadmines'))
        self.assertEqual(self.s.pyev("NS.ask('Director', 'dungeon')")['name'], 'The Deadmines')
        self.assertTrue(self.chip_lit())                                                # lit while picked
        self.s.run(f'fake.click({header("Dungeon")})')
        self.s.frame(1)
        self.assertEqual(self.dungeon_words()[0], 'Stop going to The Deadmines')        # its first line stops it
        self.s.run(f'fake.click({menu_item("ForeverSquireDungeonMenu", "Stop going to The Deadmines")})')
        self.s.frame(2)
        self.assertIsNone(self.s.pyev("NS.ask('Director', 'pin')"))
        self.assertFalse(self.chip_lit())
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_your_characters_opens_the_window(self):                          # UI-55b, UI-53
        self.menu('Your characters')
        self.assertTrue(self.s.ev('ForeverSquireCharacters:IsShown()'))


class DungeonMenuLevelTests(SquireCase):
    """DUNGEON-07 (12-17, Brightwell at 28: "redo the go to dungeon menu to show dungeon names as green as soon as i'm high
    enough level to do ALL the quests, and i want you to put the level of the highest level quest i need to be for it on
    the end. like "City of Dalaran - 30" ... dungeons whose lowest mob is 10 or more levels below me gray the name out")."""
    COLORS = {(0.25, 0.82, 0.42): 'green', (1, 0.82, 0): 'yellow', (1, 0.35, 0.29): 'red', (0.55, 0.55, 0.55): 'grey',
              (0.85, 0.85, 0.85): 'plain'}

    def test_each_dungeon_says_the_level_all_its_quests_need_coloured_for_him(self):
        s = self.make(ui=True, plugs=['QuestieData', 'GuideData', 'DungeonData'])
        s.module(WORLD)
        s.run("fake.me.level = 28; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Priest', 'PRIEST', 5}; "
              "fake.completed = {}")
        s.login()
        s.run("NS.bus.publish('Companion.mode', 'Questing')")
        self.no_app_question(s)
        s.frame(2)
        s.run(f'fake.click({header("Dungeon")})')                         # DUNGEON-08: the Dungeon button's list
        s.frame(2)
        rows = s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireDungeonMenu.children) do '
                      'if c:IsShown() and c.dungeon then local col = c.text.color or c.text.textColor or {}; '
                      'out[#out + 1] = {c.text:GetText(), col[1], col[2], col[3], c.dungeon.tip} end end return out end)()')
        by = {r[0]: (self.COLORS.get(tuple(round(x, 2) for x in r[1:4])), r[4]) for r in rows}
        self.assertEqual(by['City of Dalaran - 30'][0], 'yellow')          # An Alarming Request first, from 30
        self.assertEqual(by['City of Dalaran - 30'][1][0], 'All its quests from level 30: 4 left, the highest Starving Arcane')
        self.assertEqual(by['Gnomeregan - 28'][0], 'green')                # every quest open to him now
        self.assertEqual(by['Scarlet Monastery: Library - 34'][0], 'red')
        self.assertEqual(by['Hall of Thanes - 10'][0], 'grey')             # its lowest boss 16: 12 under him
        self.assertIn('Its lowest boss: level 16, 10 or more under you', by['Hall of Thanes - 10'][1])
        self.assertEqual(by['The Deadmines - 16'][0], 'green')             # lowest boss 19: 9 under, not grey
        self.assertEqual(by['Shadowfang Keep - no quests'][0], 'plain')
        self.assertEqual(rows[0][0], 'Hall of Thanes - 10')                # by level, the outgrown too
        self.assertEqual(s.pyev('NS.errors') or [], [])


class RowMenuTests(Case):
    STEPS = '''NS.test.steps = {{key = 'step1', words = 'Pick up [2] Kobold Camp Cleanup'},
        {key = 'step2', words = 'Kill Defias 0/6 · The Fargodeep Mine'}}
    NS.test.quests = {step1 = {quest = 7, kind = 'pick', npc = 197, title = 'Kobold Camp Cleanup', who = 'Marshal McBride'},
        step2 = {quest = 62, kind = 'obj', title = 'The Fargodeep Mine'}}
    NS.bus.publish('Questing.steps')'''

    def entries(self):
        return self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireRowMenu.children) do '
                           'if c:IsShown() and c.text then out[#out + 1] = c.text:GetText() end end return out end)()')

    def test_one_menu_with_not_here_first_and_the_plans_choices_after(self):   # QUEST-22b, JOURNEY-15
        self.s.run(self.STEPS)
        self.s.frame(2)
        self.s.run(f"fake.click({ROWS}[1], 'RightButton')")
        self.assertTrue(self.s.ev('ForeverSquireRowMenu:IsShown()'))
        self.assertEqual(self.entries(), ['Not here', 'Here, but no such quest', 'Later', 'Too hard for now...', 'Drop'])
        self.s.run(f'fake.click({menu_item("ForeverSquireRowMenu", "Later")})')
        self.s.frame(2)
        self.assertEqual(self.texts()[0], 'Kill Defias 0/6 · The Fargodeep Mine')

    def test_too_hard_for_now_asks_the_level_and_greys_the_quest_till_then(self):   # JOURNEY-30 (11-30 later)
        # "let the user decide what level to come back to it at and give them options when he right clicks"
        self.s.run(self.STEPS)
        self.s.frame(2)
        lvl = self.s.ev("(NS.ask('Characters', 'me') or {}).level") or 1
        self.s.run(f"fake.click({ROWS}[1], 'RightButton')")
        self.s.run(f'fake.click({menu_item("ForeverSquireRowMenu", "Too hard for now...")})')
        self.assertTrue(self.s.ev('ForeverSquireRowMenu:IsShown()'))                 # its levels, in its place
        levels = self.entries()
        self.assertEqual(levels[:3], [f'Level {lvl + 1}', f'Level {lvl + 2}', f'Level {lvl + 3}'])
        self.s.run(f'fake.click({menu_item("ForeverSquireRowMenu", f"Level {lvl + 2}")})')
        self.s.frame(2)
        row = self.s.pyev("(NS.ask('Director', 'list'))")[0]
        self.assertEqual(row['wait'], f'Too hard for now: back in your plan at level {lvl + 2}')   # greyed in place
        self.assertIn(lvl + 2, (self.s.pyev("NS.ask('Director', 'planEdits')")['tooHard'] or {}).values())
        self.s.run(f"fake.click({ROWS}[1], 'RightButton')")
        self.assertIn(f'Ready now (put off to level {lvl + 2})', self.entries())
        self.s.run(f'fake.click({menu_item("ForeverSquireRowMenu", f"Ready now (put off to level {lvl + 2})")})')
        self.s.frame(2)
        self.assertNotIn('wait', self.s.pyev("(NS.ask('Director', 'list'))")[0])

    def test_in_the_gamepad_style_the_mode_menu_opens_it_for_the_picked_row(self):   # QUEST-22a
        self.s.run(self.STEPS)
        self.s.frame(2)
        self.s.run(f'fake.click({ROWS}[2])')
        self.s.frame(2)
        self.menu('Options: ')
        self.assertTrue(self.s.ev('ForeverSquireRowMenu:IsShown()'))
        self.assertEqual(self.entries()[0], 'In the background')
        self.s.run(f'fake.click({menu_item("ForeverSquireRowMenu", "In the background")})')
        self.s.frame(2)
        self.assertIn('In the background', self.s.pyev("(NS.ask('Director', 'list'))")[1]['wait'])


if __name__ == '__main__':
    unittest.main()
