"""The dungeon module (RULES.md QUEST-10a..f): Forever's dungeon journal (Data/DungeonData.lua) with QuestieDB's quests,
the board, Go, the objectives inside in the run's order, the runs. With the real data of both."""
import unittest

from base import CoreCase, HELPERS, ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
    from replay import core_runtime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
DATA = (ADDON / 'Data' / 'QuestieData.lua').as_posix()
QUEST_RULE = (ADDON / 'Rules' / 'Quest.lua').as_posix()

WHO = "{level = 22, raceId = 3, classId = 1, side = 'A', class = 'WARRIOR', done = {}, inLog = {}}"


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class DataTests(unittest.TestCase):
    """QUEST-10a: the journal's dungeons, QuestieDB's area and map with them, a dungeon's quests from both."""
    @classmethod
    def setUpClass(cls):
        cls.lua = core_runtime(strict=False, quest_data=True)

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_deadmines_from_the_journal(self):
        self.assertEqual(self.ev("NS.DData.get('The Deadmines').lo"), 17)
        self.assertEqual(self.ev("NS.DData.get('The Deadmines').hi"), 26)
        self.assertEqual(self.ev("NS.DData.get('The Deadmines').area"), 1581)
        self.assertEqual(self.ev("NS.DData.get('The Deadmines').map"), 291)
        self.assertEqual(self.ev("NS.DData.get('The Deadmines').ent[1]"), 1436)
        names = self.ev("(function() local t = {} for _, b in ipairs(NS.DData.get('The Deadmines').bosses) do t[#t + 1] = b[1] end "
                        "return table.concat(t, '|') end)()")
        self.assertIn('Edwin VanCleef', names)
        self.assertEqual(self.ev("NS.DungeonData.ids[36]"), 'The Deadmines')

    def test_a_dungeons_quests_are_the_journals_with_questiedbs(self):
        ids = self.ev("'|' .. table.concat(NS.DData.questIds('The Deadmines'), '|') .. '|'")
        for q in (166, 167, 168, 214, 2040, 92753):
            self.assertIn(f'|{q}|', ids)
        self.assertEqual(self.ev('NS.DData.ofQuest(168)'), 'The Deadmines')
        self.assertEqual(self.ev('NS.DData.ofQuest(388)'), 'The Stockade')

    def test_the_other_sides_dungeons_are_not_his(self):
        self.assertFalse(self.ev("NS.DData.isSide(NS.DData.get('The Stockade'), 'H')"))
        self.assertFalse(self.ev("NS.DData.isSide(NS.DData.get('Ragefire Chasm'), 'A')"))
        self.assertTrue(self.ev("NS.DData.isSide(NS.DData.get('The Deadmines'), 'A')"))

    def test_a_class_only_quest_can_name_two_classes(self):
        # DATA-20 (11-24): the journal's classOnly is one class or a list (7507: {"WARRIOR", "PALADIN"}); it was written
        # as a table's address and hid the quest from everyone
        self.assertEqual(self.ev("NS.DData.journalQuest(NS.DData.ofQuest(7507), 7507).cls[2]"), 'PALADIN')
        self.assertTrue(self.ev("NS.DData.forClass({'WARRIOR', 'PALADIN'}, 'PALADIN')"))
        self.assertFalse(self.ev("NS.DData.forClass({'WARRIOR', 'PALADIN'}, 'MAGE')"))
        self.assertTrue(self.ev("NS.DData.forClass('WARLOCK', 'WARLOCK')"))
        self.assertFalse(self.ev("NS.DData.forClass('WARLOCK', 'PRIEST')"))

    def test_a_spot_inside_an_instance_is_no_place(self):
        # QUEST-10d: QuestieDB's -1, -1 on the instance's map (Gnoam Sprecklesprocket, Sneed's Shredder)
        n = self.ev("(function() local q = NS.QData.quest(2040) local n = 0 "
                    "for _, c in ipairs(NS.QData.candidates(q)) do n = n + #c.spots end return n end)()")
        self.assertEqual(n, 0)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class StateTests(unittest.TestCase):
    """QUEST-10b/c: where each quest stands for a level 22 dwarf warrior, and what Go gathers."""
    @classmethod
    def setUpClass(cls):
        cls.lua = core_runtime(strict=False, quest_data=True)
        cls.lua.execute(f"DD = NS.DData; DM = DD.get('The Deadmines'); function W() return {WHO} end")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_open_now_is_a_pickup_at_its_giver(self):
        self.assertEqual(self.ev("DD.state(DM, 168, W()).kind"), 'pick')
        self.assertEqual(self.ev("DD.state(DM, 168, W()).giver.name"), 'Wilder Thistlenettle')
        self.assertEqual(self.ev("DD.state(DM, 168, W()).giver.place.map"), 1453)

    def test_a_quest_behind_earlier_steps_names_the_step_open_now(self):
        self.assertEqual(self.ev("DD.state(DM, 166, W()).kind"), 'step')
        self.assertEqual(self.ev("DD.state(DM, 166, W()).step.id"), 65)
        self.assertEqual(self.ev("DD.state(DM, 166, W()).step.kind"), 'pick')
        self.assertEqual(self.ev("DD.state(DM, 166, W()).step.n"), 1)
        # with the first step done and the second in his log, that step is the one he works on
        self.lua.execute("T_w = W(); T_w.done[65] = true; T_w.inLog[132] = true")
        self.assertEqual(self.ev("DD.state(DM, 166, T_w).step.kind"), 'log')
        self.assertEqual(self.ev("DD.state(DM, 166, T_w).step.id"), 132)
        self.assertIn('first finish The Defias Brotherhood (step 2 of 6)', self.ev("DD.state(DM, 166, T_w).text"))

    def test_done_in_his_log_from_an_item_and_by_level(self):
        self.lua.execute("T_w = W(); T_w.done[168] = true; T_w.inLog[167] = true")
        self.assertEqual(self.ev("DD.state(DM, 168, T_w).kind"), 'done')
        self.assertEqual(self.ev("DD.state(DM, 167, T_w).kind"), 'log')
        self.assertEqual(self.ev("DD.state(DM, 373, W()).kind"), 'item')                   # An Unsent Letter, from VanCleef
        self.assertEqual(self.ev("DD.state(DD.get('Gnomeregan'), 2930, W()).kind"), 'level')
        self.assertEqual(self.ev("DD.state(DD.get('Gnomeregan'), 2930, W()).need"), 25)

    def test_a_step_an_item_starts_is_never_a_pickup(self):
        # The Stockade Riots waits on The Unsent Letter, which VanCleef's letter starts
        s = self.ev("DD.state(DD.get('The Stockade'), 391, W()).text")
        self.assertIn('The Unsent Letter (from an item)', s)
        ids = self.ev("(function() local t = {} for _, p in ipairs(DD.gather('The Stockade', W()).picks) do t[#t + 1] = p.id end "
                      "return '|' .. table.concat(t, '|') .. '|' end)()")
        self.assertNotIn('|373|', ids)

    def test_go_gathers_the_quests_and_the_steps_open_now(self):
        ids = self.ev("(function() local t = {} for _, p in ipairs(DD.gather('The Deadmines', W()).picks) do t[#t + 1] = p.id end "
                      "return '|' .. table.concat(t, '|') .. '|' end)()")
        for q in (168, 167, 2040, 65):
            self.assertIn(f'|{q}|', ids)
        self.assertNotIn('|166|', ids)                    # behind its steps
        self.assertEqual(self.ev("(function() for _, p in ipairs(DD.gather('The Deadmines', W()).picks) do "
                                 "if p.id == 65 then return p.giver end end end)()"), 'Gryan Stoutmantle')

    def test_the_other_sides_and_other_classes_quests_are_none_of_his(self):
        self.assertIsNone(self.ev("DD.state(DD.get('Shadowfang Keep'), 1806, W())"))          # a paladin's

    def test_the_board_lists_his_sides_dungeons_in_reach(self):
        names = self.ev("(function() local t = {} for _, e in ipairs(DD.board(W(), {}, {})) do t[#t + 1] = e.name end "
                        "return '|' .. table.concat(t, '|') .. '|' end)()")
        self.assertIn('|The Deadmines|', names)
        self.assertIn('|The Stockade|', names)
        self.assertNotIn('|Ragefire Chasm|', names)       # Orgrimmar's
        self.assertNotIn('|Scholomance|', names)          # 58: more than 10 over him
        self.assertEqual(self.ev("(function() for _, e in ipairs(DD.board(W(), {}, {})) do if e.name == 'Shadowfang Keep' "
                                 "then return e.status end end end)()"), 'no quests for you')

    def test_the_run_order_and_the_boss_an_objective_is_met_at(self):
        self.lua.execute("O = DD.runOrder('The Deadmines')")
        self.assertEqual(self.ev("DD.bossOf(O, NS.QData.quest(2040), {kind = 'item', name = 'Gnoam Sprecklesprocket'}).name"),
                         "Sneed's Shredder")
        self.assertEqual(self.ev("DD.bossOf(O, NS.QData.quest(166), {kind = 'item', name = 'Head of VanCleef'}).name"),
                         'Edwin VanCleef')
        self.assertIsNone(self.ev("DD.bossOf(O, NS.QData.quest(214), {kind = 'item', name = 'Red Silk Bandana'})"))
        # as he met them last time: VanCleef seventh
        self.lua.execute("O = DD.runOrder('The Deadmines', {\"Rhahk'Zor\", \"Sneed's Shredder\", 'Gilnid', 'Mr. Smite', "
                         "'Captain Greenskin', 'Cookie', 'Edwin VanCleef'})")
        self.assertEqual(self.ev("DD.bossOf(O, NS.QData.quest(166), {kind = 'item', name = 'Head of VanCleef'}).n"), 7)
        self.assertEqual(self.ev("O[8].name"), 'Miner Johnson')     # not met: after them, in the journal's order


ROWS = r"""
NS.Store.KINDS.questRoute = NS.Store.KINDS.questRoute or 'character'
T.k = T.char('A', 100)
T.s:set('identity', T.k, {name = 'A', money = 100, level = 22})
T.s:set('where', T.k, {zone = 'Westfall', map = 1436})
function T.log(list) T.s:set('quests', T.k, {quests = list}) end
function T.rows(prefix)
    local out = {}
    for _, r in ipairs(T.p.reminders) do
        if r.rule == 'QUEST-06b' and (not prefix or tostring(r.id):find(prefix, 1, true) == 1) then out[#out + 1] = r end
    end
    return out
end
function T.row(id) for _, r in ipairs(T.p.reminders) do if r.id == id then return r end end end
T.gnoam = {id = 2040, title = 'Underground Assault', objs = {{kind = 'item', name = 'Gnoam Sprecklesprocket', have = 0, need = 1}}}
T.vc = {id = 166, title = 'The Defias Brotherhood', objs = {{kind = 'item', name = 'Head of VanCleef', have = 0, need = 1}}}
T.silk = {id = 214, title = 'Red Silk Bandanas', objs = {{kind = 'item', name = 'Red Silk Bandana', have = 3, need = 10}}}
T.kobolds = {id = 7, title = 'Kobold Camp Cleanup', objs = {{kind = 'monster', name = 'Kobold Vermin slain', have = 4, need = 10}}}
"""


class RowTests(CoreCase):
    """QUEST-10c/d/e: Go's rows, the rest of his quest work after them, an inside objective out of the dungeon, the run's
    order inside."""
    def setUp(self):
        self.lua = core_runtime(prelude=HELPERS, quest_data=True)
        self.lua.execute('T.fresh()')
        self.lua.execute(f'assert(loadfile("{QUEST_RULE}"))("ArthasForever2", NS)')
        self.run_lua(ROWS)

    def test_out_of_the_dungeon_an_inside_objective_is_no_trip(self):
        self.run_lua('T.log({T.gnoam}); T.plan("A-R")')
        self.assertEqual(self.ev("T.row('quest:2040').grey"), 'In The Deadmines: on the run')
        self.assertIsNone(self.ev("T.row('quest:2040').place"))

    def test_go_leads_its_pickups_and_puts_his_other_quest_work_after(self):
        self.run_lua("""T.s:set('dungeonGo', T.k, {name = 'The Deadmines', at = 1, chain = {},
                picks = {{id = 168, title = 'Collecting Memories', npc = 656, giver = 'Wilder Thistlenettle',
                    place = {map = 1453, x = 0.703, y = 0.408}}},
                waits = {{id = 2930, title = 'Data Rescue', level = 25}}})
            T.log({T.kobolds}); T.plan("A-R")""")
        self.assertEqual(self.ev("T.row('dungeon-pick:168').tier"), 'must')
        self.assertTrue(self.ev("T.row('dungeon-pick:168').anywhere"))
        self.assertEqual(self.ev("T.row('dungeon-pick:168').kind"), 'quest-pickup')
        self.assertEqual(self.ev("T.row('dungeon-pick:168').giverNpc"), 656)
        self.assertIn('(The Deadmines)', self.ev("T.row('dungeon-pick:168').text"))
        self.assertEqual(self.ev("T.row('quest:7').tier"), 'ahead')                    # his other quest work comes after
        self.assertIn('from level 25', self.ev("T.row('dungeon-wait:2930').text"))
        self.assertEqual(self.ev("T.row('dungeon-wait:2930').kind"), 'dungeon-ready')   # a note, never the button

    def test_a_step_go_works_on_keeps_the_lead(self):
        self.run_lua("""T.s:set('dungeonGo', T.k, {name = 'The Deadmines', at = 1, chain = {[7] = true}, picks = {}, waits = {}})
            T.log({T.kobolds}); T.plan("A-R")""")
        self.assertEqual(self.ev("T.row('quest:7').tier"), 'must')

    def test_a_pickup_already_in_his_log_is_no_row(self):
        self.run_lua("""T.s:set('dungeonGo', T.k, {name = 'The Deadmines', at = 1, chain = {},
                picks = {{id = 2040, title = 'Underground Assault', npc = 6579, giver = 'Shoni the Shilent',
                    place = {map = 1453, x = 0.63, y = 0.34}}}, waits = {}})
            T.log({T.gnoam}); T.plan("A-R")""")
        self.assertIsNone(self.ev("T.row('dungeon-pick:2040')"))

    def test_inside_every_objective_is_a_row_in_the_runs_order(self):
        self.run_lua("""T.s:set('where', T.k, {zone = 'The Deadmines', instance = 'party'})
            T.s:set('dungeonHere', T.k, {names = {'The Deadmines'}, id = 36, zone = 'The Deadmines', at = 1})
            T.log({T.vc, T.silk, T.gnoam}); T.plan("A-R")
            T.in_ = T.rows('quest:')
            table.sort(T.in_, function(a, b) return a.wantN < b.wantN end)""")
        self.assertEqual(self.ev('#T.in_'), 3)
        self.assertEqual(self.ev('T.in_[1].text'), 'Collect Red Silk Bandana 3/10 · on the way')
        self.assertEqual(self.ev('T.in_[2].text'), "Collect Gnoam Sprecklesprocket 0/1 · Sneed's Shredder, boss 3 of 9")
        self.assertEqual(self.ev('T.in_[3].text'), 'Collect Head of VanCleef 0/1 · Edwin VanCleef, boss 8 of 9')
        self.assertIsNone(self.ev('T.in_[3].place'))
        self.assertEqual(self.ev('T.in_[3].inside'), 'The Deadmines')

    def test_inside_the_order_is_his_last_runs(self):
        self.run_lua("""T.s:set('where', T.k, {zone = 'The Deadmines', instance = 'party'})
            T.s:set('dungeonHere', T.k, {names = {'The Deadmines'}, id = 36, zone = 'The Deadmines', at = 1})
            T.s:set('dungeonWalk', 'account', {['The Deadmines'] = {at = 1, order = {"Rhahk'Zor", "Sneed's Shredder", 'Gilnid',
                'Mr. Smite', 'Captain Greenskin', 'Cookie', 'Edwin VanCleef'}}})
            T.log({T.vc}); T.plan("A-R")""")
        self.assertEqual(self.ev("T.rows('quest:166')[1].text"), 'Collect Head of VanCleef 0/1 · Edwin VanCleef, boss 7 of 9')
        self.assertIn('as you met the bosses last time', self.ev("T.rows('quest:166')[1].why"))

    def test_a_dungeon_trip_leads_to_its_entrance_and_his_other_quests_wait(self):
        # QUEST-10g (11-24: "once we got close to the dungeon it wanted me to go quest and pointed to my duskwood quests")
        self.run_lua("""T.s:set('dungeonTrip', T.k, {name = 'The Deadmines', at = T.s.clock()})
            T.log({T.kobolds}); T.plan("A-R")""")
        r = "T.row('dungeon-trip')"
        self.assertEqual(self.ev(r + '.kind'), 'quest-go')                              # routes by itself (QUEST-20)
        self.assertEqual(self.ev(r + '.tier'), 'must')
        self.assertTrue(self.ev(r + '.anywhere'))
        self.assertEqual(self.ev(r + '.text'), 'Go to The Deadmines')
        self.assertEqual(self.ev(r + '.place.map'), 1436)                               # the journal's entrance
        self.assertAlmostEqual(self.ev(r + '.place.x'), 0.425, places=4)
        self.assertIn('Dungeon entrance in Moonbrook', self.ev(r + '.why'))
        self.assertEqual(self.ev("T.row('quest:7').tier"), 'ahead')                    # his other quests wait

    def test_the_trip_waits_for_gos_pickups_and_ends_inside_or_when_old(self):
        self.run_lua("""T.s:set('dungeonTrip', T.k, {name = 'The Deadmines', at = T.s.clock()})
            T.s:set('dungeonGo', T.k, {name = 'The Deadmines', at = 1, chain = {}, waits = {},
                picks = {{id = 168, title = 'Collecting Memories', npc = 656, giver = 'Wilder Thistlenettle',
                    place = {map = 1453, x = 0.703, y = 0.408}}}})
            T.log({T.kobolds}); T.plan("A-R")""")
        self.assertIsNone(self.ev("T.row('dungeon-trip')"))                            # its pickups first
        self.run_lua("""T.s:forget('dungeonGo', T.k); T.s:set('where', T.k, {zone = 'The Deadmines', instance = 'party'})
            T.plan("A-R")""")
        self.assertIsNone(self.ev("T.row('dungeon-trip')"))                            # inside
        self.run_lua("""T.s:set('where', T.k, {zone = 'Westfall'})
            T.s:set('dungeonTrip', T.k, {name = 'The Deadmines', at = T.s.clock() - 4 * 3600}); T.plan("A-R")""")
        self.assertIsNone(self.ev("T.row('dungeon-trip')"))                            # three hours at most

    def test_in_town_after_a_level_the_quest_work_waits_for_the_town(self):
        # QUEST-26c (11-24: "when i get into a city after a level i just want to do city things")
        self.run_lua("""T.s:set('where', T.k, {zone = 'Stormwind City', map = 1453, town = 'Stormwind City'})
            T.s:set('questTrip', T.k, {town = {level = 24, at = 1, name = 'Stormwind City'}})
            T.log({T.kobolds}); T.plan("A-R")""")
        self.assertEqual(self.ev("T.row('quest:7').grey"), 'After your town errands (level 24)')
        self.run_lua("""T.s:set('where', T.k, {zone = 'Westfall', map = 1436}); T.plan("A-R")""")
        self.assertIsNone(self.ev("T.row('quest:7').grey"))                         # out of town: questing

    def test_the_ready_note_for_a_second_run(self):
        self.run_lua("""T.s:set('questRoute', T.k, {map = 1436, take = {}, ready = {{area = 1581, name = 'The Deadmines',
                carried = 2, best = 22, second = true}}})
            T.log({T.gnoam}); T.plan("A-R")""")
        self.assertEqual(self.ev("T.row('dungeon-ready:1581').text"),
                         'The Deadmines is ready for a second run: 2 quests in your log, best at 22')


GAME = r"""
M.inInstance, M.instanceKind, M.instanceName, M.instanceId = false, 'none', nil, nil
IsInInstance = function() return M.inInstance, M.instanceKind end
GetInstanceInfo = function() return M.instanceName, M.instanceKind, 1, '', 5, 0, false, M.instanceId end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GameTests(unittest.TestCase):
    """QUEST-10c/e/f in the whole addon: Go kept and taken, the dungeon he is in, the runs, the bosses as met."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(GAME)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("UnitLevel = function() return 22 end")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        self.lua.execute('M.settle()')
        self.lua.execute("DR = NS2.DungeonRun; ME = NS2.Game.charKey()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_go_keeps_the_dungeon_and_its_pickups_are_taken(self):
        self.lua.execute("DR.go('The Deadmines')")
        self.assertEqual(self.ev("NS2.store:get('dungeonGo', ME).name"), 'The Deadmines')
        self.assertGreater(self.ev("#NS2.store:get('dungeonGo', ME).picks"), 0)
        self.assertTrue(self.ev("NS2.QuestRoute.takes(168)"))                 # QuestTalk accepts it at the giver
        self.assertTrue(self.ev("NS2.QuestRoute.takesTitle('Collecting Memories')"))
        self.lua.execute("DR.go(nil)")
        self.assertIsNone(self.ev("NS2.store:get('dungeonGo', ME)"))
        self.assertFalse(self.ev("NS2.QuestRoute.takes(168)"))

    def test_the_dungeon_he_is_in_and_its_runs(self):
        self.lua.execute("M.inInstance, M.instanceKind, M.instanceName, M.instanceId = true, 'party', 'The Deadmines', 36; "
                         "M.fire('PLAYER_ENTERING_WORLD')")
        self.assertEqual(self.ev("NS2.store:get('dungeonHere', ME).names[1]"), 'The Deadmines')
        self.assertEqual(self.ev("NS2.store:get('dungeonRuns', ME)['The Deadmines'].n"), 1)
        self.lua.execute("M.fire('PLAYER_ENTERING_WORLD')")                              # a reload inside: the same run
        self.assertEqual(self.ev("NS2.store:get('dungeonRuns', ME)['The Deadmines'].n"), 1)
        # the bosses as he kills them, from the game's experience line
        self.lua.execute("M.fire('CHAT_MSG_COMBAT_XP_GAIN', \"Rhahk'Zor dies, you gain 300 experience.\"); "
                         "M.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Defias Miner dies, you gain 90 experience.'); "
                         "M.fire('CHAT_MSG_COMBAT_XP_GAIN', \"Sneed's Shredder dies, you gain 310 experience.\")")
        self.assertEqual(self.ev("table.concat(NS2.store:get('dungeonWalk', 'account')['The Deadmines'].order, '|')"),
                         "Rhahk'Zor|Sneed's Shredder")
        # out; back within the hour: the same run; after two hours: the second
        self.lua.execute("M.inInstance, M.instanceKind = false, 'none'; M.fire('ZONE_CHANGED_NEW_AREA')")
        self.assertIsNone(self.ev("NS2.store:get('dungeonHere', ME)"))
        self.lua.execute("M.inInstance, M.instanceKind = true, 'party'; M.fire('ZONE_CHANGED_NEW_AREA')")
        self.assertEqual(self.ev("NS2.store:get('dungeonRuns', ME)['The Deadmines'].n"), 1)
        self.lua.execute("M.inInstance, M.instanceKind = false, 'none'; M.fire('ZONE_CHANGED_NEW_AREA')")
        self.lua.execute("local t = GetServerTime(); GetServerTime = function() return t + 7200 end; "
                         "M.inInstance, M.instanceKind = true, 'party'; M.fire('ZONE_CHANGED_NEW_AREA')")
        self.assertEqual(self.ev("NS2.store:get('dungeonRuns', ME)['The Deadmines'].n"), 2)

    def test_go_starts_the_trip_and_inside_the_dungeon_it_ends(self):
        # QUEST-10g
        self.lua.execute("DR.go('The Deadmines')")
        self.assertEqual(self.ev("DR.trip().name"), 'The Deadmines')
        self.lua.execute("M.inInstance, M.instanceKind, M.instanceName, M.instanceId = true, 'party', 'The Deadmines', 36; "
                         "M.fire('PLAYER_ENTERING_WORLD')")
        self.assertIsNone(self.ev("DR.trip()"))
        self.lua.execute("M.inInstance, M.instanceKind = false, 'none'; M.fire('ZONE_CHANGED_NEW_AREA'); DR.go('The Deadmines'); DR.go(nil)")
        self.assertIsNone(self.ev("DR.trip()"))                                        # Stop ends it too

    def test_go_nows_pick_out_of_town_starts_the_trip(self):
        self.lua.execute("NS2.Companion.startDungeon({name = 'The Deadmines'})")
        self.assertEqual(self.ev("DR.trip().name"), 'The Deadmines')
        self.assertIn('Going to The Deadmines', self.ev("NS2.Companion.state.status"))

    def test_the_journals_entrance_by_its_plain_name_and_finds_dungeons_use_it(self):
        # UI-44c (11-24: "make sure the find dungeon takes me to the actual dungeon")
        self.assertEqual(self.ev("NS2.DData.entrance('Deadmines').name"), 'The Deadmines')
        self.assertEqual(self.ev("NS2.DData.entrance('Stratholme').name"), 'Stratholme: Living')
        self.assertIsNone(self.ev("NS2.DData.entrance('Nowhere Keep')"))
        self.lua.execute("for _, d in ipairs(NS2.Dungeons.list('A')) do if d.name == 'The Deadmines' then T_d = d end end")
        self.assertEqual(self.ev("T_d.map"), 1436)
        self.assertEqual(self.ev("T_d.how"), 'Dungeon entrance in Moonbrook')

    def test_the_scarlet_wings_share_one_instance(self):
        self.assertEqual(self.ev("#DR.namesFor(189, 'Scarlet Monastery')"), 4)
        self.assertEqual(self.ev("DR.namesFor(nil, 'Blackrock Spire')[1]"), 'Lower Blackrock Spire')

    def test_the_tab_and_its_text(self):
        text = self.ev("NS2.DungeonsPage.text()")
        self.assertIn('The Deadmines  17-26', text)
        page = self.ev("NS2.DungeonsPage.text('deadmines')")
        self.assertIn('[The Deadmines · levels 17-26', page)
        self.assertIn('Collecting Memories: pick up · Wilder Thistlenettle', page)
        self.assertIn('[Bosses, in the order of the run', page)
        self.assertIn("3. Sneed's Shredder: Underground Assault", page)
