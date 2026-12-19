"""The Director, the needs board and the modes (squire/spec/director.md)."""
import unittest

from harness import SquireCase

WORLD = '''
local _, FS = ...
FS.test = {pressed = {}, lists = 0}
local L = FS.module('Questing', {mode = {}})                               -- a mode that shows everything
L:answer('steps', function() return {{key = 'q1', words = 'Kill 8 Kobold Vermin', why = 'Kobold Camp Cleanup'}} end)
local P = FS.module('Duo', {mode = {shows = {now = true, steps = true, kit = true}}})   -- a stand-in for Party's shows
P:answer('steps', function() return {} end)
local B = FS.module('Satchel', {})
FS.test.bags = B
B:listen('Director.pressed', function(owner, key) table.insert(FS.test.pressed, owner .. ':' .. key) end)
local C = FS.module('Companion', {})
FS.test.ui = C
local W = FS.module('Watch', {})
W:listen('Director.list', function() FS.test.lists = FS.test.lists + 1 end)
'''

NEEDS = '''
local B = NS.test.bags
B:need('room', {words = 'Make room for the loot', why = 'bags full', urgency = 'now', minutes = 1})
B:need('junk', {words = 'Sell junk', why = '6 grey stacks', urgency = 'soon', kit = true})
B:need('bank', {words = 'Bank the cloth', why = 'town only', urgency = 'soon'})
B:need('repair', {words = 'Repair at Corina Steele', why = 'gear 40%', urgency = 'way', near = true})
B:need('farrepair', {words = 'Repair in Goldshire', why = 'gear 40%', urgency = 'way'})
B:need('sort', {words = 'Sort the bank', why = 'tidy', urgency = 'someday'})
'''

TODO = 'ForeverSquireTodoButton'


class DirectorCase(SquireCase):
    def setUp(self):
        self.s = self.make()
        self.s.module(WORLD)
        self.s.login()
        self.mode('No Mode')               # MODE-02: these test the board in Free play (a character starts on the switch)
        self.s.run('NS.link:saved().requests = {}; NS.link.refresh()')      # Leveling's journey question at login
        self.s.frame()

    def needs(self):
        self.s.run(NEEDS)
        self.s.frame()

    def words(self):
        return [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") or []]

    def waiting(self):
        return self.s.pyev("(select(2, NS.ask('Director', 'list')))")

    def mode(self, name):
        self.s.run(f"NS.test.ui:announce('mode', '{name}')")
        self.s.frame()

    def toggle(self, name):                     # MODE-02: the companion's Farming / Free play buttons
        self.s.run(f"NS.test.ui:announce('mode', '{name}', true)")
        self.s.frame()

    def switch(self, side):                     # MODE-01: the companion's switch
        self.s.run(f"NS.test.ui:announce('switch', '{side}')")
        self.s.frame()


class NoModeTests(DirectorCase):
    def test_a_new_character_starts_on_the_switch(self):
        s = self.make(start=None)
        s.module(WORLD)
        s.login()
        self.assertEqual(s.ev("NS.ask('Director', 'mode')"), 'Leveling')            # MODE-01
        self.assertIsNone(s.ev("NS.ask('Director', 'activity')"))

    def test_a_character_starts_on_the_switch_and_free_play_is_its_own(self):
        self.assertEqual(self.s.ev("NS.ask('Director', 'mode')"), 'No Mode')        # picked in setUp
        self.assertIn('No Mode', self.s.pyev("NS.ask('Director', 'modes')"))
        self.toggle('No Mode')                                                       # MODE-02: a second click turns it off
        self.assertEqual(self.s.ev("NS.ask('Director', 'mode')"), 'Leveling')       # MODE-01: the switch's side
        self.assertIsNone(self.s.ev("NS.ask('Director', 'activity')"))

    def test_no_mode_shows_what_is_urgent_and_what_is_near_and_waits_the_rest(self):
        self.needs()
        self.assertEqual(self.words(), ['Make room for the loot', 'Repair at Corina Steele'])
        self.assertEqual(self.waiting(), {'now': 0, 'soon': 2, 'way': 1, 'someday': 1})


class HideTests(SquireCase):
    """CRAFT-MODE-01 (11-29: "sharpening wheel, camping stuff, is for leveling, not crafting"): a mode's hidden modules
    raise nothing on its list, their crafts made by Professions neither."""

    def test_a_mode_hides_the_leveling_modules_rows(self):
        self.s = self.make()
        self.s.module(WORLD + '''
FS.module('Forge', {mode = {shows = {now = true, steps = true}, hides = {Kit = true, Satchel = true}}}):answer('steps',
    function() return {} end)
local K = FS.module('Kit', {})
FS.test.camp = K
''')
        self.s.login()
        self.s.run("NS.test.ui:announce('mode', 'No Mode')")                       # off the switch's Leveling steps
        self.s.run('NS.link:saved().requests = {}; NS.link.refresh()')
        self.s.run("NS.test.bags:need('room', {words = 'Make room', urgency = 'now'})")
        self.s.run("NS.test.camp:need('kit', {words = 'Make a campfire', urgency = 'now'})")
        self.s.frame()
        words = lambda: [r['words'] for r in self.s.pyev("(NS.ask('Director', 'list'))") or []]
        self.assertEqual(sorted(words()), ['Make a campfire', 'Make room'])
        self.s.run("NS.test.ui:announce('mode', 'Forge')")
        self.s.frame()
        self.assertEqual(words(), [])
        hidden = self.s.ev("(function() for m in NS.each() do if m.name == 'Director' then return m.hidden({Camping = true}, "
                           "{owner = 'Professions', key = 'craft:Camping:camp:279944'}) end end end)()")
        self.assertTrue(hidden)                                                 # a craft Professions makes for Camping


class ModeTests(DirectorCase):
    def test_a_mode_shows_its_steps_after_what_is_urgent(self):
        self.needs()
        self.mode('Questing')
        self.assertEqual(self.words(), ['Make room for the loot', 'Kill 8 Kobold Vermin', 'Repair at Corina Steele'])
        self.assertEqual(self.waiting()['soon'], 2)                    # out of town: the soon needs wait

    def test_in_a_town_the_soon_needs_show(self):
        self.needs()
        self.mode('Questing')
        self.s.run('fake.resting = true')
        self.s.fire('PLAYER_UPDATE_RESTING')
        self.s.frame()
        self.assertIn('Sell junk', self.words())
        self.assertIn('Bank the cloth', self.words())

    def test_someday_shows_only_when_nothing_else_waits(self):
        self.s.run("NS.test.bags:need('sort', {words = 'Sort the bank', urgency = 'someday'})")
        self.s.frame()
        self.assertEqual(self.words(), [])                             # No Mode: someday waits
        self.s.run("NS.test.bags:need('sort', {words = 'Sort the bank', urgency = 'someday'})")
        self.mode('Duo')                                             # nothing else in Duo here, but it shows no someday (as Party)
        self.assertEqual(self.words(), [])

    def test_party_keeps_only_the_leaving_kit(self):
        self.needs()
        self.mode('Duo')
        self.assertEqual(self.words(), ['Make room for the loot', 'Sell junk'])

    def test_the_mode_is_the_characters_own_and_kept_over_a_reload(self):
        self.mode('Questing')
        saved = self.s.logout()
        s2 = self.make(saved=saved)
        s2.module(WORLD)
        s2.login()
        self.assertEqual(s2.ev("NS.ask('Director', 'mode')"), 'Questing')
        s2.run("fake.last = 'Ashgrove'")
        self.assertEqual(s2.ev("NS.ask('Director', 'mode')"), 'Leveling')          # MODE-01: on the switch's side


class SwitchTests(DirectorCase):
    """MODE-01..03 (11-29: "Crafting mode is an account switch ... literally make a toggle switch with leveling and
    crafting on either side, can only be 1 of the 2. and then farming supports both leveling and crafting mode")."""

    def ask(self, what, s=None):
        return (s or self.s).ev(f"NS.ask('Director', '{what}')")

    def test_the_switch_is_the_accounts_and_a_characters_own_mode_never_flips_it(self):
        self.toggle('No Mode')                                                       # off Free play
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Leveling', 'Leveling'))
        self.switch('Crafting')                                                      # the switch
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Crafting', 'Crafting'))
        self.toggle('Farming')                                                       # his own, on top
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Crafting', 'Farming'))
        self.toggle('Farming')                                                       # off again: the switch's side
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Crafting', 'Crafting'))
        self.toggle('Farming')
        self.switch('Leveling')                                                      # the switch flips, Farming stays
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Leveling', 'Farming'))
        self.mode('Crafting')                                       # picked as a mode: this character on that side
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Crafting', 'Crafting'))

    def test_every_character_is_on_the_same_side(self):
        self.toggle('No Mode')
        self.switch('Crafting')
        saved = self.s.logout()
        s2 = self.make(saved=saved, start=None)
        s2.module(WORLD)
        s2.run("fake.last = 'Ashgrove'")
        s2.login()
        self.assertEqual((self.ask('goal', s2), self.ask('mode', s2)), ('Crafting', 'Crafting'))

    def test_a_mode_taking_over_gives_back_what_it_took_and_leaves_the_switch(self):
        self.switch('Crafting')
        self.mode('Farming')
        self.s.run("for m in NS.each() do if m.name == 'Duo' then m:announce('takeOver') end end")
        self.s.frame()
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Crafting', 'Duo'))  # MODE-03: the push goes on
        self.s.run("for m in NS.each() do if m.name == 'Duo' then m:announce('giveBack') end end")
        self.s.frame()
        self.assertEqual((self.ask('goal'), self.ask('mode')), ('Crafting', 'Farming'))

    def test_an_old_pick_of_leveling_or_crafting_is_the_switch_now(self):
        self.s.run("NS.director:charSaved().mode = 'Leveling'")
        self.assertEqual(self.ask('mode'), 'Leveling')
        self.assertIsNone(self.ask('activity'))


class ButtonTests(DirectorCase):
    def test_to_do_is_the_first_row_that_can_be_done(self):
        self.s.run("NS.test.bags:need('room', {words = 'Make room', urgency = 'now', wait = 'loot window closed', "
                   "act = {type = 'item', item = '0 5'}})")
        self.s.run("NS.test.bags:need('repair', {words = 'Repair', urgency = 'way', near = true})")
        self.s.frame()
        self.assertEqual(self.s.ev(f"{TODO}:GetAttribute('type')"), None)        # the greyed row is skipped
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:repair')

    def test_a_row_whose_action_changes_arms_the_button_again(self):
        # 11-29 (Tidwell's Tailoring): "Open Tailoring" cast the window's spell; the same row then made the craft on its
        # own press, but the button still cast the spell and shut the window
        self.s.run("NS.test.bags:need('craft', {words = 'Open Tailoring: make Bolt', urgency = 'now', "
                   "act = {type = 'spell', spell = 'Tailoring'}})")
        self.s.frame()
        self.assertEqual(self.s.ev(f"{TODO}:GetAttribute('spell')"), 'Tailoring')
        self.s.run("NS.test.bags:need('craft', {words = 'Make 4 Bolt', urgency = 'now'})")
        self.s.frame()
        self.assertEqual(self.s.ev(f"{TODO}:GetAttribute('spell')"), None)
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:craft')

    def test_a_press_is_told_to_the_rows_owner(self):
        self.s.run("NS.test.bags:need('room', {words = 'Make room', urgency = 'now', act = {type = 'item', item = '0 5'}})")
        self.s.frame()
        self.assertEqual(self.s.ev(f"{TODO}:GetAttribute('item')"), '0 5')
        self.s.run(f"fake.press('{TODO}')")
        self.assertEqual(self.s.pyev('NS.test.pressed'), ['Satchel:room'])
        self.assertEqual(len(self.s.pyev('fake.secureRuns')), 1)

    def test_a_pick_sticks_until_stop_or_done(self):
        self.needs()
        self.s.run("NS.test.ui:announce('pick', 'Satchel:repair')")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:repair')
        self.assertTrue([r for r in self.s.pyev("(NS.ask('Director', 'list'))") if r.get('picked')])
        self.s.run("NS.test.ui:announce('stop')")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:room')
        self.s.run("NS.test.ui:announce('pick', 'Satchel:repair')")
        self.s.run("NS.test.bags:drop('repair')")                       # done
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('To do').id"), 'Satchel:room')

    def test_a_quests_item_at_its_place_takes_the_quick_button_first(self):      # QUEST-06y (12-05)
        # "can't click on my well item in my bags because its being taken buy lenna follow me"
        self.s.module("local _, FS = ...; FS.test.aa = FS.module('Aaa', {})")      # owned A..: first on the board
        self.s.run("NS.test.aa:need('follow', {words = 'Lenna: follow me', urgency = 'now', quick = true})")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Aaa:follow')
        self.s.run("NS.test.bags:need('use', {words = 'Use Well Water Sample Kit', urgency = 'now', quick = true, "
                   "quickFirst = 2, act = {type = 'item', item = 'item:790'}})")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:use')
        self.s.run("NS.test.bags:need('notHere', {words = 'Not here: Farmer Saldean', urgency = 'now', quick = true, "
                   "quickFirst = true})")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:notHere')        # QUEST-22e still first
        self.s.run("NS.test.bags:drop('notHere'); NS.test.bags:drop('use')")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Aaa:follow')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_talent_point_goes_ahead_of_the_quests_item_out_of_a_fight(self):      # QUEST-06z (12-06)
        # "how am i supposed to use a todo to get the talent point here?" (Extra-Destructive Explosives held it)
        self.s.run("NS.test.bags:need('use', {words = 'Use Extra-Destructive Explosives', urgency = 'now', quick = true, "
                   "quickFirst = 2, act = {type = 'item', item = 'item:4364'}})")
        self.s.run("NS.test.bags:need('talent', {words = 'Talent: Defiance 2/3', urgency = 'now', quick = true, "
                   "quickCalm = 1.5})")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:talent')
        self.s.run('fake.enterCombat()')                                  # before the lock: the item has it
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:use')
        self.assertEqual(self.s.ev('ForeverSquireQuickButton:GetAttribute("item")'), 'item:4364')
        self.s.frame(2)
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:use')         # the whole fight
        self.s.run('fake.leaveCombat()')
        self.s.frame(3)
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:talent')
        self.s.run("NS.test.bags:need('notHere', {words = 'Not here: Farmer Saldean', urgency = 'now', quick = true, "
                   "quickFirst = true})")
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:notHere')        # QUEST-22e still first
        self.s.run("NS.test.bags:drop('notHere'); NS.test.bags:drop('talent')")              # learned: the item again
        self.s.frame()
        self.assertEqual(self.s.ev("NS.game.armed('Quick').id"), 'Satchel:use')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_right_here_thing_goes_on_the_quick_button_not_the_list(self):
        self.s.run("NS.test.bags:need('open', {words = 'Open the clam', urgency = 'now', quick = true, "
                   "act = {type = 'item', item = '1 3'}})")
        self.s.frame()
        self.assertEqual(self.words(), [])
        self.assertEqual(self.s.ev('ForeverSquireQuickButton:GetAttribute("item")'), '1 3')
        self.s.run("fake.press('ForeverSquireQuickButton')")
        self.assertEqual(self.s.pyev('NS.test.pressed'), ['Satchel:open'])


class BoardTests(DirectorCase):
    def test_a_stopped_modules_needs_go_with_it(self):
        self.needs()
        self.s.run("NS.test.bags:listen('BAG_UPDATE', function() error('broken') end)")
        self.s.fire('BAG_UPDATE', 0)
        self.s.frame()
        self.assertEqual(self.words(), [])

    def test_the_list_is_announced_only_when_it_changes(self):
        self.needs()
        before = self.s.ev('NS.test.lists')
        self.s.run(NEEDS)                                               # the same needs again
        self.s.frame(3)
        self.assertEqual(self.s.ev('NS.test.lists'), before)

    def test_a_need_must_say_what_and_how_urgent(self):
        with self.assertRaises(Exception):
            self.s.run("NS.test.bags:need('x', {words = 'Something', urgency = 'whenever'})")
        with self.assertRaises(Exception):
            self.s.run("NS.test.bags:need('x', {urgency = 'now'})")

    def test_the_director_runs_nothing_at_rest(self):
        self.needs()
        self.s.advance(10)
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)


if __name__ == '__main__':
    unittest.main()
