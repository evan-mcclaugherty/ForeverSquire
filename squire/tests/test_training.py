"""Training (squire/spec/gear.md, "Training"): his class's lessons from Forever's trainer data, known by asking the game; a
row only in a town with his trainer and the gold; the trainer's window buys what the purse covers on his press; a
hunter's pet skills; a mage's teleports at the portal trainers."""
import unittest

from harness import SquireCase

PLUGS = ['TrainingData', 'QuestieData']
STORMWIND = 'fake.pos = {map = 1453, x = 0.49, y = 0.86}'          # by Jennea Cannon, the mage trainer
ELWYNN = 'fake.pos = {map = 1429, x = 0.70, y = 0.85}'             # out in the field
# every lesson of his class up to his level known but the two named
KNOW_ALL_BUT = """
fake.spellNames[3561], fake.spellNames[3562], fake.spellNames[3565] = 'Teleport: Stormwind', 'Teleport: Ironforge', 'Teleport: Darnassus'
fake.spellNames[10059], fake.spellNames[11416] = 'Portal: Stormwind', 'Portal: Ironforge'
for _, l in ipairs(NS.ask('Trainer data', 'upTo', '%s', 60, 'A')) do fake.known[l.spell] = l.level <= %d end
for _, id in ipairs({%s}) do fake.known[id] = false end
"""


def lessons(s, cls, level):
    return [l for l in s.pyev(f"NS.ask('Trainer data', 'upTo', '{cls}', {level}, 'A')")
            if l['level'] == level and not l.get('talent')]


class Base(SquireCase):
    where = STORMWIND
    cls, level, unknown = 'MAGE', 22, 2

    plugs = PLUGS
    ui = False

    def setUp(self):
        self.s = self.make(plugs=self.plugs, ui=self.ui)
        self.s.run(self.where)
        self.s.run(f"fake.me.level = {self.level}")
        if self.cls != 'MAGE':
            self.s.run(f"fake.me.class = {{'{self.cls.title()}', '{self.cls}', 3}}")
        self.due = [l['spell'] for l in lessons(self.s, self.cls, self.level)][:self.unknown]
        self.s.run(KNOW_ALL_BUT % (self.cls, self.level, ', '.join(str(i) for i in self.due)))
        self.more()
        self.s.login()
        self.s.advance(5)
        self.s.frame(3)

    def more(self):
        pass

    def needs(self):
        return {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Training'}

    def acts(self, kind):
        return [a[1] for a in self.s.pyev('fake.acts') or [] if a[0] == kind]


class ClassRowTests(Base):
    def test_in_a_town_with_his_trainer_the_row_names_the_lessons_and_cost(self):
        n = self.needs()['class']
        self.assertEqual(n['urgency'], 'soon')
        self.assertTrue(n['words'].startswith('Train level 22 spells · '))
        self.assertEqual(n['place']['map'], 1453)
        due = self.s.pyev("NS.ask('Training', 'due')")['class']
        self.assertEqual(sorted(l['spell'] for l in due['lessons']), sorted(self.due))
        self.assertIn(due['names'][0], n['why'])

    def test_a_lesson_learned_leaves_the_row(self):
        self.s.run('for _, id in ipairs({%s}) do fake.known[id] = true end' % ', '.join(str(i) for i in self.due))
        self.s.fire('PLAYER_MONEY')
        self.s.frame(3)
        self.assertNotIn('class', self.needs())


    def test_whatstraining_knowing_it_wins_over_the_games_check(self):
        # 11-29 (Tidwell's paladin auras): the game said unlearned, WhatsTraining (his own window) said known
        ids = ', '.join(f"{{id = {i}, level = 22, cost = 100, status = 'known'}}" for i in self.due)
        self.s.run("WT_API = {IsReady = function() return true end, RegisterCallback = function() end, "
                   "GetSpells = function() return {" + ids + "} end}")
        self.s.fire('PLAYER_MONEY')
        self.s.run("NS.bus.publish('Game.wtChanged')")
        self.s.frame(3)
        self.assertNotIn('class', self.needs())


TALENTS = """
fake.ranks = {}
local names = {'Spirit Tap', 'Improved Shadow Word: Pain'}
C_ClassTalents = {GetActiveConfigID = function() return 7 end,
    CommitConfig = function(c) fake.commits = (fake.commits or 0) + 1; return true end}
C_Traits = {GetConfigInfo = function() return {treeIDs = {1}} end, GetTreeNodes = function() return {1, 2} end,
    GetNodeInfo = function(c, n) return {isVisible = true, posX = n, posY = 1, maxRanks = n == 1 and 5 or 2,
                                         currentRank = fake.ranks[n] or 0, entryIDs = {n * 10}} end,
    GetEntryInfo = function(c, e) return {definitionID = e} end,
    GetDefinitionInfo = function(d) return {spellID = d * 100, overrideName = names[d / 10]} end,
    PurchaseRank = function(c, n) if fake.talentRefused then return false end; fake.ranks[n] = (fake.ranks[n] or 0) + 1; return true end}
PlayerSpellsFrame = CreateFrame('Frame'); PlayerSpellsFrame:Hide()
ToggleTalentFrame = function() fake.talentWindow = (fake.talentWindow or 0) + 1; PlayerSpellsFrame:Show() end
PlayerSpellsUtil = {OpenToClassTalentsTab = ToggleTalentFrame}
PlayerSpellsMicroButton = CreateFrame('Button')       -- TRAIN-19p: the game's own talent button, clicked by /click
local spot = CreateFrame('Frame', nil, PlayerSpellsFrame)
PlayerSpellsFrame.TalentsFrame = {GetTalentButtonByNodeID = function(self, n) return n == 1 and spot or nil end}
"""


class TalentTests(Base):
    """TRAIN-19 (12-05: "yes, we can both follow this build ... the todo could do our talent points as well? or can you
    highlight what we should learn next"): a free talent point is a row for the build's next talent; his press learns it,
    else the talent window opens with that talent ringed."""
    cls, level, unknown = 'PRIEST', 10, 0
    where = ELWYNN

    def more(self):
        self.s.run(TALENTS)

    def press(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Training', 'talent')")

    def test_a_free_point_is_the_builds_next_talent_and_his_press_learns_it(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Spirit Tap 1/5')
        self.assertEqual(n['urgency'], 'now')
        self.assertIn('Shadow tree, row 1', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[1]'), 1)
        self.assertIsNone(self.s.pyev('fake.commits'))                               # TRAIN-19t: a second on, if needed
        self.s.advance(3)
        self.assertEqual(self.s.pyev('fake.commits'), 1)                              # no sign of it: committed
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith('Learned Spirit Tap 1/5.'))
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)
        self.assertNotIn('talent', self.needs())                                    # level 10: its one point spent
        self.assertIsNone(self.s.pyev('fake.talentWindow'))
        self.assertEqual(self.s.pyev('NS.errors'), [])

    # TRAIN-19t (12-17, "the error message doesn't show up anymore but now i have to open talents and manually hit the
    # Apply Changes button"): his game shows a bought rank in the talent's own rank while it waits to be applied
    HIS_GAME = ("fake.staged = false; fake.calls = {}; C_Traits.ConfigHasStagedChanges = function(c) return fake.staged end; "
                "local gni = C_Traits.GetNodeInfo; C_Traits.GetNodeInfo = function(c, n) local t = gni(c, n); "
                "t.activeRank = t.currentRank; return t end; "
                "local buy = C_Traits.PurchaseRank; C_Traits.PurchaseRank = function(c, n) local ok = buy(c, n); "
                "if ok and not fake.purchaseApplies then fake.staged = true end; return ok end; "
                "C_ClassTalents.CommitConfig = function(c) fake.calls[#fake.calls + 1] = 'class:' .. tostring(c); "
                "fake.commits = (fake.commits or 0) + 1; fake.staged = false; "
                "if c == 7 then fake.fire('UI_ERROR_MESSAGE', 897, 'Unable to learn talent.') end; return true end; "
                "C_Traits.CommitConfig = function(c) fake.calls[#fake.calls + 1] = 'traits:' .. tostring(c); "
                "if fake.traitsApplies then fake.staged = false end; return true end")

    def test_a_point_waiting_to_be_applied_is_committed_and_the_clean_way_kept(self):
        s = self.s
        s.run(self.HIS_GAME)
        s.run('fake.traitsApplies = true')
        self.press()
        self.assertEqual(s.pyev('fake.calls'), [])                                  # a second on
        s.advance(3)
        self.assertEqual(s.pyev('fake.calls'), ['traits:7'])                         # no loadout read: the traits way
        self.assertFalse(s.pyev('fake.staged'))
        self.assertTrue(s.pyev('fake.chat')[-1].endswith('Learned Spirit Tap 1/5.'))
        self.assertEqual(s.pyev("ForeverSquireDB.modules.Training.account.talentWays.way"), 'traits')
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_way_that_leaves_it_waiting_moves_on_and_the_error_way_comes_last(self):
        s = self.s
        s.run(self.HIS_GAME)                                                         # the traits commit applies nothing
        self.press()
        s.advance(4)
        self.assertEqual(s.pyev('fake.calls'), ['traits:7', 'class:7'])              # the old way last: applied, 897
        self.assertFalse(s.pyev('fake.staged'))
        self.assertTrue(s.pyev('fake.chat')[-1].endswith('Learned Spirit Tap 1/5.'))
        ways = s.pyev("ForeverSquireDB.modules.Training.account.talentWays")
        self.assertIsNone(ways.get('way'))
        self.assertEqual(ways['ways']['traits']['stuck'], 1)
        self.assertEqual(ways['ways']['active']['err'], 1)
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_his_own_apply_changes_teaches_the_way(self):
        s = self.s
        s.run(self.HIS_GAME)
        s.run("C_ClassTalents.GetLastSelectedSavedConfigID = function(spec) return 31 end; "
              "PlayerUtil = {GetCurrentSpecID = function() return 1487 end}")
        s.fire('PLAYER_ENTERING_WORLD')
        s.frame(2)
        s.run('C_ClassTalents.CommitConfig(31)')                                      # his own press in the window
        g = s.pyev("ForeverSquireDB.modules.Training.account.talentWays.game")
        self.assertEqual((g['fn'], g['arg']), ('class', 'loadout'))
        s.run('fake.calls = {}')
        self.press()
        s.advance(3)
        self.assertEqual(s.pyev('fake.calls'), ['class:31'])                          # his way first, no 897
        self.assertEqual(s.pyev("ForeverSquireDB.modules.Training.account.talentWays.way"), 'game')
        self.assertTrue(s.pyev('fake.chat')[-1].endswith('Learned Spirit Tap 1/5.'))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_still_waiting_after_every_way_asks_his_apply_changes(self):
        s = self.s
        s.run(self.HIS_GAME)
        s.run("C_ClassTalents.CommitConfig = function(c) fake.calls[#fake.calls + 1] = 'class:' .. tostring(c); return true end")
        self.press()
        s.advance(5)
        self.assertEqual(s.pyev('fake.calls'), ['traits:7', 'class:7'])
        self.assertIn('waits to be applied: press Apply Changes in the talent window', s.pyev('fake.chat')[-1])
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_purchase_the_game_applies_itself_sends_no_commit(self):
        s = self.s
        s.run(self.HIS_GAME)
        s.run('fake.purchaseApplies = true')
        self.press()
        s.advance(3)
        self.assertEqual(s.pyev('fake.calls'), [])
        self.assertTrue(s.pyev('fake.chat')[-1].endswith('Learned Spirit Tap 1/5.'))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_no_waiting_check_a_sign_of_the_purchase_stands_for_it(self):
        # TRAIN-19s: a client with no waiting check: TRAIT_CONFIG_UPDATED within a second, no commit
        s = self.s
        self.press()
        s.advance(0.4)
        s.fire('TRAIT_CONFIG_UPDATED', 7)
        s.advance(3)
        self.assertIsNone(s.pyev('fake.commits'))
        self.assertTrue(s.pyev('fake.chat')[-1].endswith('Learned Spirit Tap 1/5.'))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_it_is_the_quick_buttons_only(self):
        # TRAIN-19f (12-05: "talent point todos should only show on the 2nd todo. the main todo is only designated for
        # quests in any mode")
        self.s.frame(3)
        self.assertTrue(self.needs()['talent']['quick'])
        self.assertEqual(self.needs()['talent']['quickCalm'], 1.5)                  # QUEST-06z: ahead of a quest's item
        rows, top, q = self.s.pyev("(function() local rows, _, q, top = NS.ask('Director', 'list'); "
                                   "local ids = {} for _, r in ipairs(rows or {}) do ids[#ids + 1] = r.id end; "
                                   "return {ids, top or false, q and q.id or false} end)()")
        self.assertNotIn('Training:talent', rows)
        self.assertNotEqual(top, 'Training:talent')
        self.assertEqual(q, 'Training:talent')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_the_next_level_takes_the_next_rank_then_the_next_talent(self):
        self.s.run('fake.ranks[1] = 5; fake.me.level = 16')
        self.s.fire('PLAYER_LEVEL_UP', 16)
        self.s.advance(2)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Shadow Word: Pain 1/2')

    def test_a_refused_point_opens_the_window_with_the_talent_ringed(self):
        self.s.run('fake.talentRefused = true')
        self.press()
        self.s.advance(1)
        # TRAIN-19p (12-12): the addon's code never opens the window (it loaded the game's talent addon in our name)
        self.assertIsNone(self.s.pyev('fake.talentWindow'))
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith(
            'Learn Spirit Tap 1/5 in the talent window: Shadow tree, row 1. Press the Quick button to open it.'))
        t = self.s.pyev("NS.ask('Training', 'debug').talents")
        self.assertEqual(t['try']['why'], 'the rank was refused')
        n = self.needs()['talent']                                                  # still his to do
        self.assertEqual(n['words'], 'Talent: Spirit Tap 1/5 · press to open your talents')
        self.assertEqual(n['act'], {'type': 'macro', 'macrotext': '/click PlayerSpellsMicroButton'})
        # his next press: the game's own button opens the window (the secure click), the talent ringed there
        self.s.run('PlayerSpellsFrame:Show()')
        self.press()
        self.s.advance(1)
        self.assertTrue(self.s.pyev("NS.ask('Training', 'debug').talents")['try']['ring'])
        self.assertIsNone(self.s.pyev('fake.talentWindow'))
        self.assertEqual(self.s.pyev('fake.ranks[1]'), None)                         # never asked of the game again
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_priest_has_three_builds_on_the_menu(self):
        # TRAIN-19g: Shadow and healing (the menu: a class with two builds'); TRAIN-19q (12-16): Discipline third
        menu = self.s.pyev("NS.ask('Training', 'rowMenu', {owner = 'Training', key = 'talent'})")
        self.assertEqual([i['words'] for i in menu['items']], ['Shadow', 'Healing', 'Discipline'])

    def test_no_point_before_level_10_and_no_row_without_a_build(self):
        self.s.run('fake.me.level = 9')
        self.s.fire('PLAYER_LEVEL_UP', 9)
        self.s.advance(2)
        self.assertNotIn('talent', self.needs())
        self.assertEqual(self.s.pyev("NS.ask('Training', 'debug').talents.why"), 'no point free')


class NoBuildTalentTests(Base):
    """TRAIN-19m (12-11, Lenna's hunter at 34: "she can't press the 2nd todo to place her talent point"): no build for
    the class, a free point is still the Quick button's; its press opens the talent window."""
    cls, level, unknown = 'DRUID', 34, 0
    where = ELWYNN

    def more(self):
        # TRAIN-19o gave the druid a build: here it is taken away again, for a class with none
        self.s.run(TALENTS + "; for m in NS.each() do if m.name == 'Training' then m.TALENT_BUILDS.DRUID = nil end end")

    def test_a_free_point_opens_the_talent_window(self):
        n = self.needs()['talent']
        self.assertEqual((n['words'], n['quick'], n['urgency']), ('Talent point free: press to open your talents', True, 'now'))
        self.assertIn('no Druid build', n['why'])
        # TRAIN-19p (12-12): the press clicks the game's own talent button (the secure button's macro); our code opens nothing
        self.assertEqual(n['act'], {'type': 'macro', 'macrotext': '/click PlayerSpellsMicroButton'})
        self.s.run("NS.bus.publish('Director.pressed', 'Training', 'talent')")
        self.assertIsNone(self.s.pyev('fake.talentWindow'))
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith('25 talent points free: place them in the talent window.'))
        self.assertEqual(self.s.pyev('fake.commits'), None)                          # nothing learned for her
        self.assertEqual(self.s.pyev('NS.errors'), [])


class HunterTalentTests(Base):
    """TRAIN-19n (12-11: "can you make a beast mastery max dps for lenna"): the hunter's Beast Mastery build."""
    cls, level, unknown = 'HUNTER', 34, 0
    where = ELWYNN

    def more(self):
        self.s.run(TALENTS.replace("local names = {'Spirit Tap', 'Improved Shadow Word: Pain'}",
                                   "local names = {'Deadly Aspects', 'Focused Fire'}"))

    def test_the_first_point_is_deadly_aspects(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Deadly Aspects 1/5')
        self.assertIn('Beast Mastery tree, row 1', n['why'])
        self.s.run('fake.ranks[1] = 5')
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(2)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Focused Fire 1/2')
        self.assertEqual(self.s.pyev('NS.errors'), [])


class DruidTalentTests(Base):
    """TRAIN-19o (12-12: "it doesn't know what talents for feral druid (cat) form talents to take"): the druid's Feral
    cat build: his 27 points as he spent them, then Leader of the Pack, then Rend and Tear (12-12: "you were right about
    leader of the pack i misread it, that should come first")."""
    cls, level, unknown = 'DRUID', 32, 0
    where = ELWYNN

    def more(self):
        self.s.run(TALENTS.replace("local names = {'Spirit Tap', 'Improved Shadow Word: Pain'}",
                                   "local names = {'Natural Instinct', 'Leader of the Pack'}")
                   .replace('maxRanks = n == 1 and 5 or 2', 'maxRanks = n == 1 and 2 or 1'))

    def test_after_his_feral_points_leader_of_the_pack(self):
        build = self.s.pyev("(function() for m in NS.each() do if m.name == 'Training' then return m.TALENT_BUILDS.DRUID end end end)()")
        names = [b[0] for b in build]
        self.assertEqual(names[:12], ['Ferocity', 'Furor', 'Thick Hide', 'Brutal Impact', 'Savage Fury', 'Sharpened Claws',
                                      'Predatory Strikes', 'Blood Frenzy', 'Predatory Discipline', 'Natural Instinct',
                                      'Leader of the Pack', 'Rend and Tear'])
        self.assertEqual(len(set(names)), len(names))                                # each talent once
        self.assertEqual(sum(b[1] for b in build), 56)                               # every point to 60
        self.assertEqual(sum(b[1] for b in build[:10]), 27)                          # his 27 as he spent them
        self.assertNotIn('Feral Charge', names)

    def test_its_row_names_the_feral_tree(self):
        self.s.run("for m in NS.each() do if m.name == 'Training' then "
                   "local b = m.TALENT_BUILDS.DRUID; m.TALENT_BUILDS.DRUID = {b[10], b[11]} end end")
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(2)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Natural Instinct 1/2')
        self.assertIn('Feral tree, row 5', n['why'])
        self.assertIn('Feral cat damage build', n['why'])
        self.s.run('fake.ranks[1] = 2')
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(2)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Leader of the Pack 1/1')
        self.assertIn('Feral tree, row 5', self.needs()['talent']['why'])
        self.assertEqual(self.s.pyev('NS.errors'), [])


HEAL_TALENTS = TALENTS.replace("""local names = {'Spirit Tap', 'Improved Shadow Word: Pain'}""",
                               """local names = {'Spirit Tap', 'Improved Shadow Word: Pain', 'Improved Renew', 'Holy Specialization'}
local max = {5, 2, 3, 5}
fake.talentFree = 1""").replace('GetTreeNodes = function() return {1, 2} end', 'GetTreeNodes = function() return {1, 2, 3, 4} end') \
    .replace("maxRanks = n == 1 and 5 or 2", "maxRanks = max[n]") \
    .replace("PurchaseRank = function(c, n) if fake.talentRefused then return false end; fake.ranks[n] = (fake.ranks[n] or 0) + 1; return true end}",
             "GetTreeCurrencyInfo = function() return {{quantity = fake.talentFree}} end,\n"
             "    PurchaseRank = function(c, n) fake.ranks[n] = (fake.ranks[n] or 0) + 1; fake.talentFree = fake.talentFree - 1; return true end}")


class PriestHealingTests(Base):
    """TRAIN-19g (12-05: "will has decided to go PURELY power healing at any level, any reason, questing, dungeoning,
    anything"): the priest's two builds, Shadow and healing, part at the first point. Lenna (no point yet) is asked once;
    Brightwell's Spirit Tap is Shadow's, so his goes on without asking."""
    cls, level, unknown = 'PRIEST', 10, 0
    where = ELWYNN
    ui = True

    def press(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Training', 'talent')")
        self.s.advance(2)
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)

    def more(self):
        assert 'GetTreeCurrencyInfo' in HEAL_TALENTS and 'max[n]' in HEAL_TALENTS and '{1, 2, 3, 4}' in HEAL_TALENTS
        self.s.run(HEAL_TALENTS)

    def test_her_first_point_asks_and_healing_takes_improved_renew(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: shadow or healing? (press to pick)')
        self.assertIn('shadow takes Spirit Tap next, healing takes Improved Renew.', n['why'])
        self.s.frame(3)
        self.press()
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith('(shadow: Spirit Tap next; healing: Improved Renew next).'))
        self.s.run("NS.bus.publish('Companion.rowMenuPick', 'Training', 'Training', 'talent', 'build2')")
        self.s.advance(1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Improved Renew 1/3')
        self.assertIn('Holy tree, row 1: the healing build', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[3]'), 1)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_points_only_one_build_holds_follow_it_without_asking(self):
        self.s.run('fake.ranks[1] = 5')                                                # Brightwell: Spirit Tap 5/5
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Shadow Word: Pain 1/2')
        self.s.run('fake.ranks = {[3] = 1}')                                           # one point in Improved Renew
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Renew 2/3')
        self.assertEqual(self.s.pyev("NS.setting('Training', 'talentBuild')"), 0)      # nothing picked for him
        self.assertEqual(self.s.pyev('NS.errors'), [])


DISC_TALENTS = HEAL_TALENTS.replace(
    "local names = {'Spirit Tap', 'Improved Shadow Word: Pain', 'Improved Renew', 'Holy Specialization'}\nlocal max = {5, 2, 3, 5}",
    "local names = {'Spirit Tap', 'Improved Shadow Word: Pain', 'Improved Renew', 'Holy Specialization', "
    "'Wand Specialization', 'Silent Resolve'}\nlocal max = {5, 2, 3, 5, 2, 3}").replace(
    'GetTreeNodes = function() return {1, 2, 3, 4} end', 'GetTreeNodes = function() return {1, 2, 3, 4, 5, 6} end')
MENU_ITEM = ('(function() for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() and c.text and '
             'c.text:GetText() and c.text:GetText():find("%s", 1, true) then return c end end end)()')
MENU = ('(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Menu" '
        'then return c end end end)()')


class PriestDisciplineTests(Base):
    """TRAIN-19q (12-16, Brightwell at 27 with Shadow points: "yeah going to switch to discipline to level and heal
    dungeons while leveling."): the priest's third build, Discipline, picked on the Menu's "Talent build"; his Shadow
    points ask a reset at his class trainer first, then Wand Specialization leads."""
    cls, level, unknown = 'PRIEST', 10, 0
    where = ELWYNN
    ui = True
    press = PriestHealingTests.press

    def more(self):
        assert "'Wand Specialization', 'Silent Resolve'" in DISC_TALENTS and '{1, 2, 3, 4, 5, 6}' in DISC_TALENTS
        self.s.run(DISC_TALENTS)

    def at(self, ranks, free):
        self.s.run(f'{ranks}; fake.talentFree = {free}')
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)

    def test_shadow_points_then_discipline_picked_on_the_menu_asks_the_reset_then_wand_specialization(self):
        s = self.s
        self.at('fake.ranks = {[1] = 5}', 1)                                          # Brightwell: Spirit Tap 5/5
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Shadow Word: Pain 1/2')   # Shadow, unasked
        s.frame(3)
        s.run(f'fake.click({MENU})')
        line = MENU_ITEM % 'Talent build: not picked...'
        self.assertTrue(s.ev(f'{line} ~= nil'))
        s.run(f'fake.click({line})')
        self.assertEqual(s.ev('ForeverSquireRowMenu.lines[1]:GetText()'), 'Talent build')
        shown = s.pyev('(function() local t = {} for _, b in ipairs(ForeverSquireRowMenu.items) do '
                       'if b:IsShown() then t[#t + 1] = b.text:GetText() end end return t end)()')
        self.assertEqual(shown, ['Shadow', 'Healing', 'Discipline'])
        s.run('(function() for _, b in ipairs(ForeverSquireRowMenu.items) do '
              'if b:IsShown() and b.text:GetText() == "Discipline" then fake.click(b) end end end)()')
        s.advance(1)
        self.assertEqual(s.pyev("NS.setting('Training', 'talentBuild')"), 3)
        self.assertTrue(s.pyev('fake.chat')[-1].endswith(
            'Talent build: Discipline. The talent row follows it (the Menu\'s "Talent build" changes it).'))
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent reset at your Priest trainer (1g the first time), then Discipline')
        self.assertTrue(n['quick'])
        self.assertIn('You follow the Discipline build now and your 5 points are in the Shadow build: reset your '
                      'talents (1g the first time, more each one after) and they come back for Discipline (TRAIN-19q)',
                      n['why'])
        self.press()
        self.assertIn('then this row follows Discipline.', s.pyev('fake.chat')[-1])
        self.assertEqual(s.pyev('fake.ranks[5]'), None)                                # the press learns nothing
        self.at('fake.ranks = {[1] = 5}', 0)                                           # no point free: still the reset
        self.assertEqual(self.needs()['talent']['words'],
                         'Talent reset at your Priest trainer (1g the first time), then Discipline')
        self.at('fake.ranks = {}', 6)                                                  # the reset: every point back
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Wand Specialization 1/2')
        self.assertIn('Discipline tree, row 1: the Discipline build', n['why'])
        self.press()
        self.assertEqual(s.pyev('fake.ranks[5]'), 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Wand Specialization 2/2')
        s.run(f'fake.click({MENU})')
        self.assertTrue(s.ev(f"{MENU_ITEM % 'Talent build: Discipline...'} ~= nil"))
        self.assertEqual(s.pyev('NS.errors'), [])

    def test_a_new_priest_is_asked_three_ways_and_discipline_points_follow_it_unasked(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: shadow, healing or discipline? (press to pick)')
        self.assertIn('shadow takes Spirit Tap next, healing takes Improved Renew next, discipline takes Wand '
                      'Specialization next.', n['why'])
        self.press()
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith('(shadow takes Spirit Tap next, healing takes Improved '
                                                              'Renew next, discipline takes Wand Specialization next).'))
        self.at('fake.ranks = {[6] = 1}', 1)                                           # Silent Resolve: kept (TRAIN-19q1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Wand Specialization 1/2')
        self.assertEqual(self.s.pyev("NS.setting('Training', 'talentBuild')"), 0)      # nothing picked
        self.assertEqual(self.s.pyev('NS.errors'), [])


DISC_NAMES = ['Wand Specialization', 'Twin Disciplines', 'Mental Strength', 'Improved Power Word: Shield',
              'Mental Agility', 'Soul Warding', 'Meditation', 'Penance', 'Renewed Hope', 'Silent Resolve', 'Divine Aegis',
              'Power Infusion', 'Inner Focus', 'Twilight Focus', 'Holy Specialization', 'Divine Fury', 'Improved Renew',
              'Improved Healing']
DISC_MAX = [2, 5, 5, 3, 3, 1, 3, 1, 5, 3, 3, 1, 1, 3, 5, 5, 3, 2]
DISC_FULL = HEAL_TALENTS.replace(
    "local names = {'Spirit Tap', 'Improved Shadow Word: Pain', 'Improved Renew', 'Holy Specialization'}\nlocal max = {5, 2, 3, 5}",
    'local names = {' + ', '.join(repr(n) for n in DISC_NAMES) + '}\nlocal max = {' + ', '.join(map(str, DISC_MAX)) + '}'
).replace('GetTreeNodes = function() return {1, 2, 3, 4} end',
          'GetTreeNodes = function() return {' + ', '.join(str(i) for i in range(1, 19)) + '} end')
BRIGHTWELL_28 = 'fake.ranks = {2, 5, 5, 3, 3, 1, 3, 1, 5}'      # Discipline 28: Meditation 3/3, Renewed Hope 5/5


class PriestDivineAegisTests(Base):
    """TRAIN-19q1 (12-18, Brightwell at 33, Meditation 3/3, the row asked Silent Resolve: "Divine aegis though is a
    great healing helper and i have never pulled threat in dungeons before, like at all."): Divine Aegis 3 takes Silent
    Resolve's place; a Silent Resolve point placed before the change asks no reset. TRAIN-19q2 ("yeah renew is a big
    deal healing"): Improved Renew 3 first, then Divine Aegis."""
    cls, level, unknown = 'PRIEST', 33, 0
    where = ELWYNN
    press = PriestHealingTests.press

    def more(self):
        assert 'Divine Aegis' in DISC_FULL and '18} end' in DISC_FULL
        self.s.run(DISC_FULL)
        self.s.run("NS.setSetting('Training', 'talentBuild', 3)")

    def at(self, ranks, free):
        self.s.run(f'{ranks}; fake.talentFree = {free}')
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)

    def test_after_meditation_improved_renew_then_divine_aegis(self):
        self.at(BRIGHTWELL_28, 1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Improved Renew 1/3')
        self.assertIn('Holy tree, row 1', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[17]'), 1)
        self.at(BRIGHTWELL_28 + '; fake.ranks[17] = 3', 1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Divine Aegis 1/3')
        self.assertIn('Discipline tree, row 6', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[11]'), 1)
        self.assertEqual(self.s.pyev('fake.ranks[10]'), None)                         # no Silent Resolve
        self.at(BRIGHTWELL_28 + '; fake.ranks[17] = 3; fake.ranks[11] = 3', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Power Infusion 1/1')

    def test_a_divine_aegis_point_already_placed_goes_on_to_improved_renew(self):
        self.at(BRIGHTWELL_28 + '; fake.ranks[11] = 1', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Renew 1/3')
        self.assertEqual(self.s.pyev('NS.errors'), [])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_a_silent_resolve_point_placed_before_asks_no_reset(self):
        self.at(BRIGHTWELL_28 + '; fake.ranks[10] = 1', 0)
        self.assertNotIn('talent', self.needs())                                       # no reset row
        self.at(BRIGHTWELL_28 + '; fake.ranks[10] = 1', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Renew 1/3')
        self.assertEqual(self.s.pyev('NS.errors'), [])


class RestingPaladinTests(Base):
    """OTHER-09a (12-07, "why isn't my partner's paladain getting the todo to put her talent point in?"): Lenna Tidwell at 12,
    two points spent and one free (her own debug's read), was set to Resting: no row, and now a chat line says why."""
    cls, level, unknown = 'PALADIN', 12, 0
    where = STORMWIND

    def more(self):
        self.s.run(PALADIN_TALENTS)
        self.s.run("fake.ranks = {2}; fake.talentFree = 1")

    def chat(self):
        return [l for l in self.s.pyev('fake.chat') or [] if 'Resting' in l]

    def test_a_played_character_set_to_resting_is_said_and_asked_nothing(self):
        s = self.s
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Benediction 3/5')     # her point, playing
        self.assertEqual(self.chat(), [])                                               # not Resting: no line
        s.run("NS.setSettingOf('Characters', 'resting', true)")
        s.fire('TRAIT_CONFIG_UPDATED', 7)
        s.advance(2)
        self.assertNotIn('talent', self.needs())                                        # OTHER-09: nothing asked
        s.run("NS.bus.publish('Core.ready')")
        s.advance(5)
        said = self.chat()
        self.assertEqual(len(said), 1)
        self.assertIn('is set to Resting: nothing is asked of it (no talent points', said[0])
        self.assertIn('Settings, Characters: press its Resting button', said[0])
        s.run("fake.me.level = 13")
        s.fire('PLAYER_LEVEL_UP', 13)
        s.advance(2)
        self.assertEqual(len(self.chat()), 2)                                           # again at the level it gains
        s.run("NS.setSettingOf('Characters', 'resting', false)")
        s.fire('TRAIT_CONFIG_UPDATED', 7)
        s.advance(2)
        self.assertIn('talent', self.needs())                                           # switched off: the row is back
        self.assertEqual(s.pyev('NS.errors'), [])


PALADIN_TALENTS = """
fake.ranks = {}
local names = {'Benediction', 'Improved Judgement', 'Conviction', 'Seal of Command', 'Pursuit of Justice', 'Vindication',
    'Two-Handed Weapon Specialization', 'Sacred Arbiter', 'Sanctified Judgement', 'Vengeance', 'Divine Strength'}
local max = {5, 2, 3, 1, 2, 3, 3, 1, 3, 3, 5}
fake.ranks = {5, 2, 3, 1, 2, 2, 3}
fake.talentFree = 5
C_ClassTalents = {GetActiveConfigID = function() return 7 end,
    CommitConfig = function(c) fake.commits = (fake.commits or 0) + 1; return true end}
C_Traits = {GetConfigInfo = function() return {treeIDs = {1}} end,
    GetTreeNodes = function() local t = {}; for i = 1, #names do t[i] = i end; return t end,
    GetNodeInfo = function(c, n) return {isVisible = true, posX = n, posY = 1, maxRanks = max[n],
                                         currentRank = fake.ranks[n] or 0, entryIDs = {n * 10}} end,
    GetEntryInfo = function(c, e) return {definitionID = e} end,
    GetDefinitionInfo = function(d) return {spellID = d * 100, overrideName = names[d / 10]} end,
    GetTreeCurrencyInfo = function() return {{quantity = fake.talentFree}} end,
    PurchaseRank = function(c, n) fake.ranks[n] = (fake.ranks[n] or 0) + 1; fake.talentFree = fake.talentFree - 1; return true end}
PlayerSpellsFrame = CreateFrame('Frame'); PlayerSpellsFrame:Hide()
ToggleTalentFrame = function() fake.talentWindow = (fake.talentWindow or 0) + 1; PlayerSpellsFrame:Show() end
PlayerSpellsFrame.TalentsFrame = {GetTalentButtonByNodeID = function() return nil end}
"""


class PaladinTalentTests(Base):
    """TRAIN-19a (12-05: "lets seal the deael on the pally and incorporate it into the addon"): Tidwell at 27 with his 18
    points and the 5 his legacy perk Talented gives early (the game's own count): the build goes on from his points."""
    cls, level, unknown = 'PALADIN', 27, 0
    where = ELWYNN

    def more(self):
        self.s.run(PALADIN_TALENTS)

    def press(self):
        self.s.run("NS.bus.publish('Director.pressed', 'Training', 'talent')")
        self.s.advance(2)
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)

    def test_his_five_early_points_go_on_from_his_own_eighteen(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Sacred Arbiter 1/1')
        self.assertIn('Retribution tree, row 4', n['why'])
        self.assertIn('Retribution damage build', n['why'])
        took = []
        for _ in range(5):
            took.append(self.needs()['talent']['words'])
            self.press()
        self.assertEqual(took, ['Talent: Sacred Arbiter 1/1', 'Talent: Sanctified Judgement 1/3', 'Talent: Vengeance 1/3',
                                'Talent: Vengeance 2/3', 'Talent: Vengeance 3/3'])
        self.assertNotIn('talent', self.needs())                                    # the game says none free now
        self.assertEqual(self.s.pyev('NS.errors'), [])


MAGE_TALENTS = PALADIN_TALENTS.replace("""local names = {'Benediction', 'Improved Judgement', 'Conviction', 'Seal of Command', 'Pursuit of Justice', 'Vindication',
    'Two-Handed Weapon Specialization', 'Sacred Arbiter', 'Sanctified Judgement', 'Vengeance', 'Divine Strength'}
local max = {5, 2, 3, 1, 2, 3, 3, 1, 3, 3, 5}
fake.ranks = {5, 2, 3, 1, 2, 2, 3}""", """local names = {'Improved Frostbolt', 'Ice Shards', 'Frostbite', 'Ice Lance', 'Precision', 'Shatter',
    'Fingers of Frost', 'Improved Cone of Cold', 'Cold Snap', "Winter's Chill"}
local max = {5, 5, 3, 1, 3, 3, 2, 3, 1, 5}
fake.ranks = {5, 5, 3, 1, 1, 1}""")


class MageTalentTests(Base):
    """TRAIN-19b (12-05: "how would you do it as a mage based on the talents?"): Sparkwright at 25 with his 16 Frost points
    and Talented's 5: the single-target build goes on from his points, its first ones the AoE build's too."""
    cls, level, unknown = 'MAGE', 25, 0
    where = ELWYNN
    press = PaladinTalentTests.press

    def more(self):
        assert 'Improved Frostbolt' in MAGE_TALENTS
        self.s.run(MAGE_TALENTS)

    def test_his_five_early_points_go_on_from_his_own_sixteen(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Precision 2/3')
        self.assertIn('Frost tree, row 1', n['why'])
        self.assertIn("Winter's Chill", n['why'])
        took = []
        for _ in range(5):
            took.append(self.needs()['talent']['words'])
            self.press()
        self.assertEqual(took, ['Talent: Precision 2/3', 'Talent: Precision 3/3', 'Talent: Shatter 2/3',
                                'Talent: Shatter 3/3', 'Talent: Fingers of Frost 1/2'])
        self.assertNotIn('talent', self.needs())
        self.assertEqual(self.s.pyev('NS.errors'), [])


MAGE_FORK = MAGE_TALENTS.replace("""'Fingers of Frost', 'Improved Cone of Cold', 'Cold Snap', "Winter's Chill"}
local max = {5, 5, 3, 1, 3, 3, 2, 3, 1, 5}
fake.ranks = {5, 5, 3, 1, 1, 1}""", """'Fingers of Frost', 'Improved Cone of Cold', 'Cold Snap', "Winter's Chill", 'Improved Blizzard'}
local max = {5, 5, 3, 1, 3, 3, 2, 3, 1, 5, 3}
fake.ranks = {5, 5, 3, 1, 3, 3, 2, 3, 1}""").replace('fake.talentFree = 5', 'fake.talentFree = 1')


class MageForkTests(Base):
    """TRAIN-19c (12-05: "will the companion ask me aoe or single target or something at level 30 which way i want to
    go?"): at the 27th point (level 31 with Talented) the builds part: the row asks, his pick on its menu."""
    cls, level, unknown = 'MAGE', 31, 0
    where = ELWYNN
    press = PaladinTalentTests.press
    ui = True                                                                        # TRAIN-19f: the Quick button's menu

    def more(self):
        assert "'Improved Blizzard'}" in MAGE_FORK and 'fake.talentFree = 1' in MAGE_FORK
        self.s.run(MAGE_FORK)

    def pick(self, choice):
        self.s.run(f"NS.bus.publish('Companion.rowMenuPick', 'Training', 'Training', 'talent', '{choice}')")
        self.s.advance(1)

    def test_where_the_builds_part_the_row_asks_and_his_pick_is_kept(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: single target or AoE? (press to pick)')
        self.assertTrue(n['quick'])                                                  # TRAIN-19f
        self.s.frame(3)
        self.assertIn("single target takes Winter's Chill next, AoE takes Improved Blizzard", n['why'])
        self.press()                                                                 # a press learns nothing yet
        self.assertEqual(self.s.pyev('fake.ranks[11]'), None)
        self.assertTrue(self.s.pyev('ForeverSquireRowMenu ~= nil and ForeverSquireRowMenu:IsShown()'))   # its menu opens
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith("(single target: Winter's Chill next; AoE: Improved Blizzard next)."))
        menu = self.s.pyev("NS.ask('Training', 'rowMenu', {owner = 'Training', key = 'talent'})")
        self.assertEqual([i['words'] for i in menu['items']], ['Single target', 'AoE'])
        self.pick('build2')
        self.assertEqual(self.s.pyev("NS.setting('Training', 'talentBuild')"), 2)
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith('Talent build: AoE. The talent row follows it (the Menu\'s "Talent build" changes it).'))
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Blizzard 1/3')
        menu = self.s.pyev("NS.ask('Training', 'rowMenu', {owner = 'Training', key = 'talent'})")
        self.assertEqual([i['words'] for i in menu['items']], ['Single target', 'AoE (following)'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[11]'), 1)
        self.pick('build1')                                                          # changed back: single target's next
        self.s.run('fake.talentFree = 1')
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)
        self.assertEqual(self.needs()['talent']['words'], "Talent: Winter's Chill 1/5")
        self.assertEqual(self.s.pyev('NS.errors'), [])



WARLOCK_TALENTS = PALADIN_TALENTS.replace("""local names = {'Benediction', 'Improved Judgement', 'Conviction', 'Seal of Command', 'Pursuit of Justice', 'Vindication',
    'Two-Handed Weapon Specialization', 'Sacred Arbiter', 'Sanctified Judgement', 'Vengeance', 'Divine Strength'}
local max = {5, 2, 3, 1, 2, 3, 3, 1, 3, 3, 5}
fake.ranks = {5, 2, 3, 1, 2, 2, 3}""", """local names = {'Improved Corruption', 'Suppression', 'Improved Drains', 'Improved Bane of Agony', 'Pandemic',
    'Nightfall', 'Malevolence', 'Siphon Life', 'Soul Siphon', 'Demonic Embrace', 'Bane', 'Improved Voidwalker',
    'Fel Concentration', 'Grim Reach', 'Shadow Mastery', 'Wrack', 'Improved Life Tap', 'Fel Vitality',
    'Demonic Energies', 'Demonic Aegis', 'Destructive Reach'}
local max = {5, 5, 3, 2, 3, 2, 5, 1, 3, 5, 5, 3, 3, 2, 5, 1, 2, 3, 2, 2, 2}
fake.ranks = {}""").replace('fake.talentFree = 5', 'fake.talentFree = 1')
WARLOCK_29 = 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 1, 3, 0, 0, 0, 3, 2}'   # the build's 24 points to level 28
WARLOCK_46 = 'fake.ranks = {5, 5, 3, 2, 3, 2, 5, 1, 3, 0, 0, 0, 3, 2, 5, 1, 2}'   # Affliction 42 at 46
# TRAIN-19k's mechanism, for a class that levels in a build of its own: the warlock's old one (Affliction to 29, a reset
# into world AoE at 30), since 12-14 (TRAIN-19k6) no class's
OWN_LEVELING = """for m in NS.each() do if m.name == 'Training' then
    m.TALENT_LEVELING.WARLOCK = {untilLevel = 30, after = 1, say = 'Affliction leveling', into = 'world AoE',
        why = 'the Affliction leveling build to 29', build = {
        {'Improved Corruption', 5, 'Affliction', 1}, {'Suppression', 3, 'Affliction', 1}, {'Improved Drains', 3, 'Affliction', 2},
        {'Improved Bane of Agony', 2, 'Affliction', 3}, {'Fel Concentration', 3, 'Affliction', 3}, {'Pandemic', 3, 'Affliction', 3},
        {'Grim Reach', 2, 'Affliction', 2}, {'Soul Siphon', 3, 'Affliction', 5}, {'Siphon Life', 1, 'Affliction', 5}}}
    m.TALENT_BUILDS.WARLOCK = {{'Demonic Embrace', 5, 'Demonology', 1}, {'Improved Voidwalker', 3, 'Demonology', 2}}
end end"""


class WarlockTalentTests(Base):
    """TRAIN-19k6 (12-14: "yes build a full affliction warlock spec and give me the oneforall import string"): the
    warlock's first build is Affliction from the first point (level 5 with Talented) to 60, no reset at 30; the dungeon
    AoE build is his second set of talents from 40 (TRAIN-19j), never asked about before."""
    cls, level, unknown = 'WARLOCK', 5, 0
    where = ELWYNN
    press = PaladinTalentTests.press
    pick = MageForkTests.pick

    def more(self):
        assert "'Destructive Reach'}" in WARLOCK_TALENTS and 'fake.talentFree = 1' in WARLOCK_TALENTS
        self.s.run(WARLOCK_TALENTS)

    def at(self, level, ranks, free):
        self.s.run(f'fake.me.level = {level}; {ranks}; fake.talentFree = {free}')
        self.s.fire('PLAYER_LEVEL_UP', level)
        self.s.advance(1)
        self.s.fire('TRAIT_CONFIG_UPDATED', 7)
        self.s.advance(1)

    def test_the_first_point_is_affliction_not_a_question(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Improved Corruption 1/5')              # TRAIN-19k6: dungeon AoE is 40's
        self.assertIn('Affliction tree, row 1', n['why'])
        self.assertIn('Affliction build', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[1]'), 1)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_at_29_the_25th_point(self):
        self.at(29, WARLOCK_29, 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Pandemic 3/3')                  # TRAIN-19k5

    def test_past_30_no_reset_shadow_mastery_then_wrack_then_the_rest(self):                     # TRAIN-19k6
        self.at(30, WARLOCK_29 + '; fake.ranks[5] = 3', 1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Shadow Mastery 1/5')
        self.assertIn('Affliction tree, row 6', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[15]'), 1)
        self.at(35, WARLOCK_29 + '; fake.ranks[5] = 3; fake.ranks[15] = 5', 1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Wrack 1/1')
        self.assertIn('Affliction tree, row 7', n['why'])
        self.at(36, WARLOCK_29 + '; fake.ranks[5] = 3; fake.ranks[15] = 5; fake.ranks[16] = 1', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Suppression 4/5')
        self.at(38, WARLOCK_29 + '; fake.ranks[5] = 3; fake.ranks[15] = 5; fake.ranks[16] = 1; fake.ranks[2] = 5', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Malevolence 1/5')
        self.at(47, WARLOCK_46, 1)                                                   # Affliction 42: Demonology next
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Demonic Embrace 1/5')
        self.assertIn('Demonology tree, row 1', n['why'])
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_at_40_the_second_set_asks_and_dungeon_aoe_on_his_pick(self):                      # TRAIN-19k6, 19j
        self.at(40, WARLOCK_29 + '; fake.ranks[5] = 3; fake.ranks[15] = 5; fake.ranks[16] = 1; fake.ranks[2] = 5', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Malevolence 1/5')   # his points: Affliction's
        self.at(40, 'fake.ranks = {}', 36)                                          # the second set: nothing spent
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Affliction or dungeon AoE? (press to pick)')
        self.pick('build2')
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Bane 1/5')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_after_improved_drains_and_bane_of_agony_fel_concentration_then_suppression(self):   # TRAIN-19k2
        # "i'm finding my pet can't hold aggro a lot, and i get hit channeling a lot of things ... What do you think
        # about Fel Concentration in light of this?" (was TRAIN-19k1: none, Pandemic instead)
        self.at(14, 'fake.ranks = {5, 2, 3}', 1)                                    # his 10 points at 14
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Improved Bane of Agony 1/2')
        self.at(17, 'fake.ranks = {5, 2, 3, 2}', 1)                                # his 12 points at 17
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Fel Concentration 1/3')
        self.assertIn('Affliction tree, row 3', n['why'])
        self.at(17, 'fake.ranks = {5, 3, 3, 2}', 1)                                # the 13th on Suppression already
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Fel Concentration 1/3')
        self.at(19, 'fake.ranks = {5, 2, 3, 2, 0, 0, 0, 0, 0, 0, 0, 0, 3}', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Suppression 3/5')
        self.at(20, 'fake.ranks = {5, 3, 3, 2, 0, 0, 0, 0, 0, 0, 0, 0, 3}', 1)     # 16 in the tree
        n = self.needs()['talent']                                                  # TRAIN-19k4
        self.assertEqual(n['words'], 'Talent: Pandemic 1/3')
        self.assertIn('Affliction tree, row 3', n['why'])
        self.at(22, 'fake.ranks = {5, 3, 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 3}', 1)     # 17 in the tree
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Pandemic 2/3')
        self.at(23, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 0, 0, 0, 0, 3}', 1)     # 18 in the tree
        n = self.needs()['talent']                                                  # TRAIN-19k3
        self.assertEqual(n['words'], 'Talent: Grim Reach 1/2')
        self.assertIn('Affliction tree, row 2', n['why'])
        # TRAIN-19k5 (12-14): row 5 at 20 in the tree, Soul Siphon 2, Siphon Life, Soul Siphon 3, Pandemic 3/3 last
        self.at(25, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 0, 0, 0, 0, 3, 2}', 1)  # 20 in the tree: row 5
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Soul Siphon 1/3')
        self.assertIn('Affliction tree, row 5', n['why'])
        self.at(26, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 1, 0, 0, 0, 3, 2}', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Soul Siphon 2/3')
        self.at(27, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 2, 0, 0, 0, 3, 2}', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Siphon Life 1/1')
        self.at(28, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 1, 2, 0, 0, 0, 3, 2}', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Soul Siphon 3/3')
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_his_own_pandemic_point_keeps_the_build_and_pandemic_comes_next(self):           # TRAIN-19k4
        # "with rallying cry of the dragon slayer i'm crit hitting non stop, we have to go pandemic, i already p out 1
        # point in it" (12-14, Corwin Grimsby with 18 points spent: Grim Reach 1 and his Pandemic 1)
        self.at(22, 'fake.ranks = {5, 3, 3, 2, 1, 0, 0, 0, 0, 0, 0, 0, 3, 1}', 1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Pandemic 2/3')
        self.assertIn('Affliction build', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[5]'), 2)
        self.at(23, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 0, 0, 0, 0, 3, 1}', 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Grim Reach 2/2')                 # TRAIN-19k5
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_his_soul_siphon_point_at_25_and_the_rest_to_29(self):                           # TRAIN-19k5
        # "i'm wondering if 2/3 pandemic is good enough for right now? siphon life or Soul Siphon? i use drain life ALL
        # the time" (12-14, Grimsby at 25: Pandemic 2, Grim Reach 2, 20 points spent), then "yes"
        self.at(25, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 1, 0, 0, 0, 3, 2}', 0)  # his Soul Siphon point: in the build
        self.assertNotIn('talent', self.needs())                                    # nothing free, nothing to reset
        self.at(26, 'fake.ranks = {5, 3, 3, 2, 2, 0, 0, 0, 1, 0, 0, 0, 3, 2}', 1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Soul Siphon 2/3')
        self.assertIn('Soul Siphon: Drain Life up to 36% more', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[9]'), 2)
        self.assertEqual(self.s.pyev('NS.errors'), [])

    def test_points_spent_the_dungeon_way_follow_dungeon_aoe_before_40(self):                  # TRAIN-19g, 19k6
        self.at(12, 'fake.ranks = {0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5}', 2)           # Bane 5: only dungeon AoE's
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Destructive Reach 1/2')


class WarlockOwnLevelingTests(Base):
    """TRAIN-19k (12-07: "1affliction to 29. 2. first one is 1g then it goes up continually from there every reset"): a
    class levelling in a build of its own (the warlock's until 12-14, a stand-in here) gets the reset at its end, and with
    the points back follows its first build unasked, its second on his pick."""
    cls, level, unknown = 'WARLOCK', 5, 0
    where = ELWYNN
    press = PaladinTalentTests.press
    pick = MageForkTests.pick
    at = WarlockTalentTests.at

    def more(self):
        self.s.run(WARLOCK_TALENTS)
        self.s.run(OWN_LEVELING)

    def test_at_30_the_reset_then_its_first_build_unasked_and_the_second_on_his_pick(self):
        self.at(30, WARLOCK_29 + '; fake.ranks[5] = 3', 1)
        n = self.needs()['talent']
        # TRAIN-19l (12-07): out of a town the Quick button's quiet line names his class trainer
        self.assertEqual(n['words'], 'Talent reset at your Warlock trainer (1g the first time), then world AoE')
        self.assertTrue(n['quick'])
        self.assertIn('the 25 points come back for world AoE (TRAIN-19k)', n['why'])
        self.press()
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith(
            'Reset your talents at your Warlock trainer: talk to the trainer and press this row (1g the first time, more '
            'each one after); then this row follows world AoE.'))
        self.assertIn(self.s.pyev('fake.ranks[10]'), (None, 0))                     # the press learns nothing
        self.at(30, WARLOCK_29 + '; fake.ranks[5] = 3', 0)                          # no point free: still the reset
        self.assertEqual(self.needs()['talent']['words'],
                         'Talent reset at your Warlock trainer (1g the first time), then world AoE')
        self.at(30, 'fake.ranks = {}', 26)                                          # the reset: every point back
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Demonic Embrace 1/5')
        self.pick('build2')
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Bane 1/5')
        self.assertEqual(self.s.pyev('NS.errors'), [])


class WarlockResetTrainerTests(Base):
    """TRAIN-19l (12-07: "forever resets talents at your class trainer"): in a town with his class trainer the reset is an
    errand there; with the trainer's talk window open its press picks "unlearn my talents" and the game asks him to
    accept the price."""
    cls, level, unknown = 'WARLOCK', 5, 0
    where = STORMWIND
    press = PaladinTalentTests.press
    more = WarlockOwnLevelingTests.more
    at = WarlockTalentTests.at

    def test_in_a_town_an_errand_at_his_trainer_and_its_press_there_picks_unlearn(self):
        self.at(30, WARLOCK_29 + '; fake.ranks[5] = 3', 1)
        n = self.needs()['talent']
        self.assertTrue(n['words'].startswith('Talent reset · '), n)
        self.assertEqual(n['place']['map'], 1453)
        self.assertFalse(n.get('quick'))
        self.assertIn('Forever resets talents at your class trainer', n['why'])
        self.s.run("fake.options = {{gossipOptionID = 41, orderIndex = 1, name = 'I seek more training.'}, "
                   "{gossipOptionID = 42, orderIndex = 2, name = 'I wish to unlearn my talents.'}}; "
                   "C_GossipInfo.GetOptions = function() return fake.options end; "
                   "C_GossipInfo.SelectOption = function(id) table.insert(fake.acts, {'gossipOption', id}) end")
        self.s.fire('GOSSIP_SHOW')
        self.s.advance(1)
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent reset here: press, then Accept (1g the first time)')
        self.assertTrue(n['quick'])
        self.press()
        self.assertEqual(self.acts('gossipOption'), [42])
        self.assertIn('accept the price the game asks', self.s.pyev('fake.chat')[-1])
        self.s.fire('GOSSIP_CLOSED')
        self.s.advance(1)
        self.assertTrue(self.needs()['talent']['words'].startswith('Talent reset · '))
        self.assertEqual(self.s.pyev('NS.errors'), [])


ROGUE_TALENTS = PALADIN_TALENTS.replace("""local names = {'Benediction', 'Improved Judgement', 'Conviction', 'Seal of Command', 'Pursuit of Justice', 'Vindication',
    'Two-Handed Weapon Specialization', 'Sacred Arbiter', 'Sanctified Judgement', 'Vengeance', 'Divine Strength'}
local max = {5, 2, 3, 1, 2, 3, 3, 1, 3, 3, 5}
fake.ranks = {5, 2, 3, 1, 2, 2, 3}""", """local names = {'Coup de Grace', 'Efficient Strikes', 'Precision', 'Lightning Reflexes', 'Deflection', 'Riposte',
    'Weapon Expertise', 'Aggression'}
local max = {3, 2, 3, 5, 3, 1, 2, 3}
fake.ranks = {3, 2, 3, 3, 3, 1, 2}""").replace('fake.talentFree = 5', 'fake.talentFree = 1')


SHAMAN_TALENTS = PALADIN_TALENTS.replace("""local names = {'Benediction', 'Improved Judgement', 'Conviction', 'Seal of Command', 'Pursuit of Justice', 'Vindication',
    'Two-Handed Weapon Specialization', 'Sacred Arbiter', 'Sanctified Judgement', 'Vengeance', 'Divine Strength'}
local max = {5, 2, 3, 1, 2, 3, 3, 1, 3, 3, 5}
fake.ranks = {5, 2, 3, 1, 2, 2, 3}""", """local names = {'Thundering Strikes', 'Ancestral Knowledge', 'Mental Dexterity', 'Elemental Weapons',
    'Shamanistic Focus', 'Improved Ghost Wolf', 'Flurry'}
local max = {5, 5, 3, 3, 1, 2, 5}
fake.ranks = {5, 3, 3, 3, 1, 1}""")


class ShamanTalentTests(Base):
    """TRAIN-19e (12-05: "now do shaman"): Ashgrove at 25 with his 16 Enhancement points and Talented's 5 more: the next
    points are Flurry."""
    cls, level, unknown = 'SHAMAN', 25, 0
    where = ELWYNN
    press = PaladinTalentTests.press

    def more(self):
        assert "'Flurry'}" in SHAMAN_TALENTS and 'fake.talentFree = 5' in SHAMAN_TALENTS
        self.s.run(SHAMAN_TALENTS)

    def test_his_next_points_go_on_from_his_own_sixteen(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Flurry 1/5')
        self.assertIn('Enhancement tree, row 4', n['why'])
        self.assertIn('Enhancement damage build', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[7]'), 1)
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Flurry 2/5')
        self.assertIsNone(self.s.pyev("NS.ask('Training', 'rowMenu', {owner = 'Training', key = 'talent'})"))
        self.assertEqual(self.s.pyev('NS.errors'), [])


class RogueTalentTests(Base):
    """TRAIN-19d (12-05: "rogue is next, maximum damage."): Bumblewit at 27 with his 17 Combat points: the next point is
    Aggression."""
    cls, level, unknown = 'ROGUE', 27, 0
    where = ELWYNN
    press = PaladinTalentTests.press

    def more(self):
        assert "'Aggression'}" in ROGUE_TALENTS and 'fake.talentFree = 1' in ROGUE_TALENTS
        self.s.run(ROGUE_TALENTS)

    def test_his_next_point_goes_on_from_his_own_seventeen(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Aggression 1/3')
        self.assertIn('Combat tree, row 4', n['why'])
        self.assertIn('Combat damage build', n['why'])
        self.press()
        self.assertEqual(self.s.pyev('fake.ranks[8]'), 1)
        self.assertNotIn('talent', self.needs())
        self.assertIsNone(self.s.pyev("NS.ask('Training', 'rowMenu', {owner = 'Training', key = 'talent'})"))
        self.assertEqual(self.s.pyev('NS.errors'), [])


WARRIOR_TALENTS = PALADIN_TALENTS.replace("""local names = {'Benediction', 'Improved Judgement', 'Conviction', 'Seal of Command', 'Pursuit of Justice', 'Vindication',
    'Two-Handed Weapon Specialization', 'Sacred Arbiter', 'Sanctified Judgement', 'Vengeance', 'Divine Strength'}
local max = {5, 2, 3, 1, 2, 3, 3, 1, 3, 3, 5}
fake.ranks = {5, 2, 3, 1, 2, 2, 3}""", """local names = {'Shield Specialization', 'Improved Revenge', 'Improved Thunder Clap', 'Anticipation', 'Defiance'}
local max = {5, 3, 3, 5, 3}
fake.ranks = {5, 3, 2, 1}""").replace('fake.talentFree = 5', 'fake.talentFree = 2')


class WarriorTalentTests(Base):
    """TRAIN-19i (12-06: "i need your best prot warrior AOE tank spec for dungeons and leveling."): Thumpwell at 17 with his
    11 Protection points and two free: Improved Thunder Clap's last rank, then Defiance."""
    cls, level, unknown = 'WARRIOR', 17, 0
    where = ELWYNN
    press = PaladinTalentTests.press

    def more(self):
        assert "'Defiance'}" in WARRIOR_TALENTS and 'fake.talentFree = 2' in WARRIOR_TALENTS
        self.s.run(WARRIOR_TALENTS)

    def test_his_next_points_go_on_from_his_own_eleven(self):
        n = self.needs()['talent']
        self.assertEqual(n['words'], 'Talent: Improved Thunder Clap 3/3')
        self.assertIn('Protection tree, row 2', n['why'])
        self.assertIn('Protection AoE tank build', n['why'])
        self.press()
        self.assertEqual(self.needs()['talent']['words'], 'Talent: Defiance 1/3')
        self.assertIsNone(self.s.pyev("NS.ask('Training', 'rowMenu', {owner = 'Training', key = 'talent'})"))
        self.assertEqual(self.s.pyev('NS.errors'), [])


class CraftingModeTests(Base):
    def test_in_crafting_mode_there_is_no_trainer_row(self):
        # 11-29 ("or training skills for that matter"); Crafting Mode stood in for (with no legacy push in this world it
        # would end itself once the routes are worked out)
        self.assertIn('class', self.needs())
        self.s.run("for m in NS.each() do if m.name == 'Crafting' then m:answer('on', function() return true end) end end")
        self.s.run("NS.bus.publish('Crafting.changed')")
        self.s.frame(3)
        self.assertNotIn('class', self.needs())


class FieldTests(Base):
    where = ELWYNN

    def test_out_in_the_field_there_is_no_row(self):
        self.assertNotIn('class', self.needs())                                 # TRAIN-03
        self.assertEqual(len(self.s.pyev("NS.ask('Training', 'due')")['class']['lessons']), 2)


class StartingHubTests(Base):
    # TRAIN-03b (12-03, Thumpwell at Anvilmar: "you haven't had me train yet as a warrior even though i've been right near the
    # warrior trainer with spells to learn"): no mailbox there, so never a town; Thran Khorman about 150 yd off
    where = 'fake.maps[1426] = {0, -7160, -3123, -3877, 1802}; fake.pos = {map = 1426, x = 0.2995, y = 0.716}'
    cls, level, unknown = 'WARRIOR', 4, 2

    def test_near_his_trainer_out_of_a_town_the_row_names_him(self):
        self.assertFalse(self.s.pyev("NS.ask('Travel', 'inTown')"))
        n = self.needs()['class']
        self.assertEqual(n['words'], 'Train level 4 spells · Thran Khorman')

    def test_walking_away_takes_it_off_and_back_brings_it(self):
        self.s.run('fake.pos = {map = 1426, x = 0.40, y = 0.55}')                   # far out in the valley
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(3)
        self.s.frame(3)
        self.assertNotIn('class', self.needs())
        self.s.run('fake.pos = {map = 1426, x = 0.2950, y = 0.700}')
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(3)
        self.s.frame(3)
        self.assertIn('class', self.needs())


class PoorTests(Base):
    def more(self):
        self.s.run('fake.me.money = 50')

    def test_short_of_gold_there_is_no_row(self):
        self.assertNotIn('class', self.needs())                                 # TRAIN-02


class WindowTests(Base):
    def test_his_press_at_the_window_learns_what_the_purse_covers_last_first(self):
        self.s.run("fake.openTrainer(5497, 'Jennea Cannon', {{'Frostbolt', 'available', 22, 1800}, "
                   "{'Blink', 'available', 20, 2000}, {'Fire Ward', 'unavailable', 24, 3000}})")
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs()['learn']
        self.assertEqual((n['words'], n['urgency']), ('Learn 2 lessons: click Frostbolt (level 22), then Train', 'now'))
        self.assertNotIn('class', self.needs())                                 # the window's row takes over
        # TRAIN-05a (12-01, his pet trainer: "The game blocked ForeverSquire (f())"): the game buys lessons only on its
        # own Train button, so the press never calls BuyTrainerService and marks nothing learned
        self.s.run("NS.bus.publish('Director.pressed', 'Training', 'learn')")
        self.assertEqual(self.acts('train'), [])
        said = ' '.join(self.s.pyev('fake.chat'))
        self.assertIn("click Frostbolt (level 22) in the trainer's list, then Train", said)
        self.assertIn('To learn here: Frostbolt (level 22), Blink (level 20).', said)
        self.s.advance(1)
        self.s.frame(3)
        self.assertIn('learn', self.needs())                                    # still to learn: nothing was bought

    def test_his_test_switch_presses_the_trainers_own_train_button(self):        # TRAIN-05a
        self.s.run("NS.setSetting('Training', 'trainButton', true)")
        self.s.run("ClassTrainerTrainButton = {IsShown = function() return true end}; "
                   "GetTrainerSelectionIndex = function() return 2 end")
        self.s.run("fake.openTrainer(5497, 'Jennea Cannon', {{'Frostbolt', 'available', 22, 1800}, "
                   "{'Blink', 'available', 20, 2000}, {'Fire Ward', 'unavailable', 24, 3000}})")
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs()['learn']
        self.assertEqual(n['words'], 'Learn Blink (level 20) · the Train button (20s)')
        self.assertEqual(n['act'], {'type': 'macro', 'macrotext': '/click ClassTrainerTrainButton'})
        self.s.run("GetTrainerSelectionIndex = function() return 3 end")       # an unwanted lesson selected
        self.s.fire('TRAINER_UPDATE')
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs()['learn']
        self.assertNotIn('act', n)
        self.assertEqual(n['words'], 'Learn 2 lessons: click Frostbolt (level 22), then Train')

    def test_a_weapon_master_teaches_none_of_his_class_lessons(self):
        self.s.run("fake.openTrainer(11867, 'Woo Ping', {{'Polearms', 'available', 20, 1000}})")
        self.s.advance(1)
        self.s.frame(3)
        self.assertNotIn('learn', self.needs())                                 # TRAIN-06: no weapon waits for it
        self.assertEqual(self.s.pyev("NS.ask('Training', 'open')")['kind'], 'weapon')


class PortalTests(Base):
    level = 30
    unknown = 0
    where = ELWYNN

    def more(self):
        self.s.run('fake.known[3565] = false')

    def test_a_teleport_due_is_a_trip_of_its_own_from_anywhere(self):
        n = self.needs()['portal:3565']
        self.assertEqual((n['words'], n['urgency']), ('Learn Teleport: Darnassus · Elissa Dumas', 'now'))  # TRAIN-16
        self.assertEqual(n['place']['map'], 1457)
        self.assertNotIn('class', self.needs())                                 # never his class trainer's


class PetTests(Base):
    cls, level, unknown = 'HUNTER', 12, 0

    def test_the_pet_trainers_list_owes_what_comes_with_the_levels(self):
        self.s.run("fake.openTrainer(2879, 'Karrina Mekenda', {{'Growl', 'available', 10, 100}, "
                   "{'Great Stamina', 'unavailable', 14, 500}})")
        self.s.advance(1)
        self.assertEqual(self.s.pyev("NS.ask('Training', 'open')")['kind'], 'pet')
        self.s.run('fake.closeTrainer()')
        self.s.frame(3)
        self.assertNotIn('pet', self.needs())                                   # TRAIN-09: Growl was his to skip
        self.s.run('fake.me.level = 14')
        self.s.fire('PLAYER_LEVEL_UP', 14)
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs()['pet']
        self.assertTrue(n['words'].startswith("Train your pet's skills · "))     # TRAIN-12
        self.assertIn('Great Stamina', n['why'])


class PetGuideTests(Base):
    # TRAIN-12c (12-02: "you didn't have me upgrade my pet spells when i hit 24"; "just let me know when pet training is
    # available and put the icon over the pet trainer"): his window at Karrina Mekenda listed nothing at all, so the ranks
    # after the level of a read come from the guide's pet trainer list
    cls, level, unknown = 'HUNTER', 22, 0
    plugs = PLUGS + ['GuideData']

    def test_a_level_up_owes_the_guides_ranks_says_so_once_and_marks_the_trainer(self):
        self.s.run("fake.openTrainer(2879, 'Karrina Mekenda', {})")
        self.s.advance(1)
        self.s.run('fake.closeTrainer()')
        self.s.frame(3)
        self.assertNotIn('pet', self.needs())                                   # nothing above 22 owed yet
        self.s.run('fake.chat = {}; fake.me.level = 24')
        self.s.fire('PLAYER_LEVEL_UP', 24)
        self.s.advance(1)
        self.s.frame(3)
        n = self.needs()['pet']
        self.assertIn('Great Stamina', n['why'])
        self.assertIn('Natural Armor', n['why'])
        self.assertEqual(n['place']['npc'], 2879)                               # its disc over his head (Head marks)
        said = [c for c in self.s.pyev('fake.chat') if 'Pet training is ready' in c]
        self.assertEqual(len(said), 1)
        self.assertIn('Karrina Mekenda', said[0])
        self.s.fire('PLAYER_ENTERING_WORLD')
        self.s.advance(1)
        self.s.frame(3)
        self.assertEqual(len([c for c in self.s.pyev('fake.chat') if 'Pet training is ready' in c]), 1)

    def test_out_of_town_only_the_chat_line(self):
        self.s.run("fake.openTrainer(2879, 'Karrina Mekenda', {})")
        self.s.advance(1)
        self.s.run('fake.closeTrainer()')
        self.s.run(ELWYNN)
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.run('fake.chat = {}; fake.me.level = 24')
        self.s.fire('PLAYER_LEVEL_UP', 24)
        self.s.advance(2)
        self.s.frame(3)
        self.assertNotIn('pet', self.needs())                                   # TRAIN-03: a row only in a town
        self.assertTrue(any('Pet training is ready' in c for c in self.s.pyev('fake.chat')))


class BeastTrainingTests(Base):
    cls, level, unknown = 'HUNTER', 18, 0

    def test_his_beast_training_window_is_no_trainer(self):                         # TRAIN-12b (12-01)
        # "i JUST learned my pet abilities so thats completely wrong that theres 8 lessons": his Beast Training spell's
        # window fires the trainer's events with no NPC and never TRAINER_CLOSED
        self.s.run("fake.classTrainer = {{'Great Stamina', 'available', 1, 0}, {'Natural Armor', 'available', 1, 0}}; "
                   "fake.windows.trainer = true; fake.units.npc = nil")
        self.s.fire('TRAINER_SHOW')
        self.s.fire('TRAINER_UPDATE')
        self.s.advance(1)
        self.s.frame(3)
        self.assertNotIn('learn', self.needs())
        self.assertEqual(self.s.pyev("NS.ask('Training', 'open')")['kind'], 'other')


class WeaponMasterTests(Base):
    cls, level, unknown = 'HUNTER', 20, 0
    plugs = PLUGS + ['GuideData']

    def held(self, skill):
        self.s.run("for m in NS.each() do if m.name == 'Gear' then m.answers.learn = function() "
                   "return {{skill = '%s', item = 'item:2944'}} end end end" % skill)
        self.s.run("NS.bus.publish('Gear.changed')")
        self.s.advance(1)
        self.s.frame(3)

    def test_a_master_the_guide_lists_without_the_skill_is_never_sent_to(self):      # GEAR-07b (12-01)
        # "HE DOESN'T offer throwe, only polearms at level 20": Woo Ping teaches no Thrown
        self.held('Thrown')
        self.assertNotIn('weapon:Thrown', self.needs())
        self.held('Polearms')
        self.assertEqual(self.needs()['weapon:Polearms']['words'], 'Learn Polearms · Woo Ping')

    def test_a_master_whose_window_lacked_it_is_never_sent_to(self):                 # GEAR-07b (12-01)
        self.s.run("fake.openTrainer(11867, 'Woo Ping', {{'Staves', 'used', 1, 100}})")
        self.s.advance(1)
        self.s.run('fake.closeTrainer()')
        self.held('Polearms')                                                        # the guide lists it; he read none
        self.assertNotIn('weapon:Polearms', self.needs())


class RestingTests(Base):
    def test_a_resting_character_trains_nothing(self):
        self.assertIn('class', self.needs())
        self.s.run("NS.setSetting('Characters', 'resting', true)")
        self.s.fire('PLAYER_MONEY')
        self.s.frame(3)
        self.assertEqual(self.needs(), {})                                      # OTHER-09


class GatherRankTests(SquireCase):
    """PROF-08, PROF-02a (11-30 later: "why haven't you had me level up skinning i've been stuck at 75")."""
    def start(self, level=13, skill=75, cap=75, where="fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'"):
        s = self.make(plugs=PLUGS + ['GuideData'])
        s.run(f"fake.me.level = {level}; fake.skillLines = {{{{'Skinning', {skill}, {cap}}}}}; " + where)
        s.login()
        s.advance(5)
        s.frame(5)
        return s

    def row(self, s):
        for n in s.pyev('NS.needs.list()') or []:
            if n['owner'] == 'Training' and n['key'] == 'rank:Skinning':
                return n['need']

    def test_at_the_cap_in_a_town_the_next_rank_is_a_stop(self):
        s = self.start()
        n = self.row(s)
        self.assertTrue(n['words'].startswith('Train Journeyman Skinning · '), n)
        self.assertEqual(n['urgency'], 'soon')
        self.assertTrue(n['place']['npc'])
        self.assertIn('PROF-08', n['why'])

    def test_under_the_cap_nothing(self):
        self.assertIsNone(self.row(self.start(skill=74)))

    def test_under_its_level_it_waits(self):
        n = self.row(self.start(level=9))
        self.assertIn('needs level 10', n['wait'])

    def test_out_in_the_world_it_names_the_trainer_quietly(self):
        n = self.row(self.start(where="fake.pos = {map = 1429, x = 0.40, y = 0.60}; fake.zone = 'Elwynn Forest'"))
        self.assertEqual(n['urgency'], 'someday')
        self.assertTrue(n['words'].startswith('Train Journeyman Skinning · '), n)


if __name__ == '__main__':
    unittest.main()


class NoTalentButtonTests(Base):
    """TRAIN-19p: a client with no talent button of the game's: nothing is opened by the addon; the chat says to."""
    cls, level, unknown = 'DRUID', 34, 0
    where = ELWYNN

    def more(self):
        self.s.run(TALENTS + "; PlayerSpellsMicroButton = nil; "
                   "for m in NS.each() do if m.name == 'Training' then m.TALENT_BUILDS.DRUID = nil end end")

    def test_the_press_says_to_open_them(self):
        n = self.needs()['talent']
        self.assertIsNone(n.get('act'))
        self.s.run("NS.bus.publish('Director.pressed', 'Training', 'talent')")
        self.assertIsNone(self.s.pyev('fake.talentWindow'))
        self.assertTrue(self.s.pyev('fake.chat')[-1].endswith('25 talent points free: open your talents and place them in the talent window.'))
        self.assertEqual(self.s.pyev('NS.errors'), [])
