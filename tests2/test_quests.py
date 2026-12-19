"""Quest rows (Rules/Quest.lua, RULES.md QUEST-06a/06b) and the game's quest list emptied (Game/QuestWatch.lua,
QUEST-18a), with the real quest data (Data/QuestieData.lua)."""
import unittest

from base import CoreCase, HELPERS, ROOT, ADDON
import test_questdata

try:
    from lupa.lua51 import LuaRuntime
    from replay import core_runtime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
DATA = (ADDON / 'Data' / 'QuestieData.lua').as_posix()
QUEST_RULE = (ADDON / 'Rules' / 'Quest.lua').as_posix()

SETUP = r"""
T.k = T.char('A', 100)
T.s:set('where', T.k, {zone = 'Elwynn Forest', map = 1429})
function T.log(list) T.s:set('quests', T.k, {quests = list}) end
function T.rows()
    local out = {}
    for _, r in ipairs(T.p.reminders) do if r.rule == 'QUEST-06b' then out[#out + 1] = r end end
    return out
end
T.kobolds = {id = 7, title = 'Kobold Camp Cleanup', objs = {{kind = 'monster', name = 'Kobold Vermin slain', have = 4, need = 10}}}
"""


class RowTests(CoreCase):
    def setUp(self):
        self.lua = core_runtime(prelude=HELPERS, quest_data=True)
        self.lua.execute('T.fresh()')
        self.lua.execute(f'assert(loadfile("{QUEST_RULE}"))("ArthasForever2", NS)')
        self.run_lua(SETUP)

    def plan(self, log):
        self.run_lua(f'T.log({log}); T.plan("A-R"); T.r = T.rows()')

    def test_an_open_objective_is_a_row_at_its_mobs(self):
        """QUEST-06b: "Kill Kobold Vermin 4/10", a field row at the Kobold Vermin's spots in Elwynn."""
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('#T.r'), 1)
        self.assertEqual(self.ev('T.r[1].text'), 'Kill Kobold Vermin 4/10')
        self.assertEqual(self.ev('T.r[1].kind'), 'quest-obj')
        self.assertEqual(self.ev('T.r[1].where'), 'field')
        self.assertEqual(self.ev('T.r[1].place.map'), 1429)
        self.assertEqual(self.ev('T.r[1].place.name'), 'Kobold Vermin')
        self.assertGreater(self.ev('#T.r[1].place.alts'), 1)
        self.assertEqual(self.ev('T.r[1].why'), 'Kobold Camp Cleanup: Kobold Vermin slain (4/10)')   # QUEST-06h: in full

    def test_every_objective_done_is_a_turn_in(self):
        self.run_lua("T.kobolds.objs[1].have = 10; T.kobolds.objs[1].done = true; T.kobolds.complete = true")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('T.r[1].text'), 'Turn in Kobold Camp Cleanup · Marshal McBride')
        self.assertEqual(self.ev('T.r[1].kind'), 'quest-turnin')
        self.assertEqual(self.ev('T.r[1].place.map'), 1429)

    def test_a_quest_the_game_says_is_not_finished_is_no_turn_in(self):
        # QUEST-06h (11-24: "Turn in Camping 101: First Aid" while the game said it was not finished)
        self.run_lua("T.kobolds.objs[1].have = 10; T.kobolds.objs[1].done = true")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('T.r[1].kind'), 'quest-obj')
        self.assertEqual(self.ev('T.r[1].grey'), 'The game says it is not finished yet')

    def test_a_skill_objective_shows_his_skill(self):
        # QUEST-06h: "Raise your first aid skill to 20" counts the skill as the game reports it
        self.run_lua("T.s:set('skills', T.k, {['First Aid'] = {rank = 14, max = 75}})")
        self.plan("{{id = 97919, title = 'Camping 101: First Aid', objs = {{kind = 'object', name = 'Raise your first aid "
                  "skill to 20', have = 1, need = 1, done = true, raw = 'Raise your first aid skill to 20'}}}}")
        self.assertEqual(self.ev('T.r[1].text'), 'Raise First Aid to 20 (14/20)')
        self.assertEqual(self.ev('T.r[1].kind'), 'quest-obj')
        self.assertIn('crafting First Aid', self.ev('T.r[1].grey'))

    def test_where_he_saw_the_npc_himself_comes_first(self):
        """QUEST-06a: Find's sightings before QuestieDB's spot."""
        self.run_lua("T.kobolds.complete = true; local npc = NS.QData.quest(7).fn[1]; "
                     "T.s:addRef('seen.npcs', {[npc] = {name = 'Marshal McBride', map = 1429, x = 0.4, y = 0.6}}, 'live')")
        self.plan('{T.kobolds}')
        self.assertAlmostEqual(self.ev('T.r[1].place.x'), 0.4)
        self.assertAlmostEqual(self.ev('T.r[1].place.y'), 0.6)

    def test_in_a_town_only_turn_ins_on_this_map_show(self):
        """QUEST-06b: objectives wait for the field; a turn-in here is one of the town's stops."""
        self.run_lua("T.s:set('where', T.k, {zone = 'Elwynn Forest', map = 1429, town = 'Goldshire'})")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('#T.r'), 1)
        self.assertTrue(self.ev('T.r[1].townWait'))           # QUEST-06i: waits for the field unless it is the one he works on
        self.run_lua("T.kobolds.complete = true")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('#T.r'), 1)
        self.assertIsNone(self.ev('T.r[1].townWait'))
        self.run_lua("T.s:set('where', T.k, {zone = 'Stormwind City', map = 1453, town = 'Stormwind', capital = true})")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('#T.r'), 0)

    def test_in_a_town_the_plans_turn_in_elsewhere_is_a_row(self):
        # JOURNEY-02a (11-27, Thelsamar: the plan's next step, The Defias Brotherhood's turn-in at Lakeshire, had no row
        # in the town and the To do led with quests outside the plan)
        self.run_lua("T.kobolds.complete = true; T.kobolds.objs[1].have = 10; T.kobolds.objs[1].done = true")
        self.run_lua("T.s:set('where', T.k, {zone = 'Stormwind City', map = 1453, town = 'Stormwind', capital = true})")
        self.run_lua("NS.Store.KINDS.levelPlan = 'character'")                        # Game/LevelPlan.lua's fact
        self.run_lua("T.s:set('levelPlan', T.k, {level = (T.s:get('identity', T.k) or {}).level or 1, steps = {"
                     "{k = 'turn:7', kind = 'turn', q = 7, map = 1429, x = 0.4, y = 0.6}}, crossed = {}})")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('#T.r'), 1)
        self.assertEqual(self.ev('T.r[1].kind'), 'quest-turnin')
        self.assertEqual(self.ev('T.r[1].place.map'), 1429)                            # Goldshire, from Stormwind
        # crossed off the plan (failed: a quest in his log that was not offered comes back, JOURNEY-02c): in a town only
        # this map's turn-ins again (QUEST-06b)
        self.run_lua("local p = T.s:get('levelPlan', T.k); p.crossed = {['turn:7'] = 'failed'}; T.s:set('levelPlan', T.k, p)")
        self.plan('{T.kobolds}')
        self.assertEqual(self.ev('#T.r'), 0)

    def test_an_item_row_names_the_mob_that_drops_it(self):
        """11-24, his screenshot: "Collect Spotted Sunfish 4/10 · Spotted Sunfish" named the item; the dropper is the place."""
        self.run_lua("T.s:set('where', T.k, {zone = 'Westfall', map = 1436})")
        self.plan("{{id = 38, title = 'Westfall Stew', objs = {{kind = 'item', name = 'Murloc Eye', have = 1, need = 3}}}}")
        self.assertEqual(self.ev('T.r[1].text'), 'Collect Murloc Eye 1/3')
        self.assertIn('Murloc', self.ev('T.r[1].place.name'))
        self.assertNotEqual(self.ev('T.r[1].place.name'), 'Murloc Eye')

    def test_an_objective_with_no_spot_is_greyed_and_has_no_place(self):
        self.plan("{{id = 7, title = 'Kobold Camp Cleanup', objs = {{kind = 'item', name = 'Something Else', have = 0, need = 2}}}}")
        self.assertEqual(self.ev('T.r[1].grey'), 'where: unknown')
        self.assertIsNone(self.ev('T.r[1].place'))

    def test_a_log_read_with_no_objectives_waits(self):
        """A quest the data says has objectives, read empty: no row until the next read (never a false turn-in)."""
        self.plan("{{id = 7, title = 'Kobold Camp Cleanup', objs = {}}}")
        self.assertEqual(self.ev('#T.r'), 0)

    def test_a_delivery_is_a_turn_in_at_once(self):
        """Westfall Stew (36): Verna's recipe to Salma Saldean, nothing to do but go."""
        self.plan("{{id = 36, title = 'Westfall Stew', objs = {}, complete = true}}")       # the game reads it complete
        self.assertEqual(self.ev('T.r[1].text'), 'Turn in Westfall Stew · Salma Saldean')

    def test_a_failed_quest_is_only_abandoned_and_an_unknown_one_has_no_row(self):
        # QUEST-25a (11-24): a failed quest is a row to abandon it, nothing else (was: no row at all)
        self.plan("{{id = 7, title = 'Kobold Camp Cleanup', failed = true, objs = {}}, {id = 999999, title = 'Odd', objs = {}}}")
        self.assertEqual(self.ev('#T.r'), 1)
        self.assertEqual(self.ev('T.r[1].kind'), 'quest-abandon')
        self.assertEqual(self.ev('T.r[1].quest'), 7)

    def test_the_errands_pick_the_nearest_spot(self):
        """QUEST-06b: as he moves the row points at the spot nearest him."""
        self.plan('{T.kobolds}')
        self.run_lua("""
            local alts = T.r[1].place.alts
            T.target = alts[#alts]
            local here = {map = 1429, x = T.target.x + 0.001, y = T.target.y, wx = (T.target.x + 0.001) * 1000, wy = T.target.y * 1000}
            local function locate(p) return {map = p.map, x = p.x, y = p.y, wx = p.x * 1000, wy = p.y * 1000, name = p.name} end
            local function dist(a, b) if not (a and b and a.wx and b.wx) then return nil end
                return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
            T.e = NS.Errands.build(T.p, T.view, {char = 'A-R', here = here, locate = locate, dist = dist})
            for _, row in ipairs(T.e.rows) do if row.kind == 'quest-obj' then T.row = row end end
        """)
        self.assertEqual(self.ev('T.row.title'), 'Kill Kobold Vermin 4/10')
        self.assertEqual(self.ev('T.row.placeName'), 'Kobold Vermin')
        self.assertAlmostEqual(self.ev('T.row.place.x'), self.ev('T.target.x'))
        self.assertLess(self.ev('T.row.dist'), 5)


CLIENT = r"""
T = {watch = {101, 102}, cvars = {autoQuestWatch = '1', autoQuestProgress = '1'}, combat = false}
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetNumQuestWatches = function() return #T.watch end
C_QuestLog.GetQuestIDForQuestWatchIndex = function(i) return T.watch[i] end
C_QuestLog.RemoveQuestWatch = function(id)
    for i, v in ipairs(T.watch) do if v == id then table.remove(T.watch, i); return end end
end
C_QuestLog.AddQuestWatch = function(id) table.insert(T.watch, id) end
GetCVar = function(k) return T.cvars[k] end
SetCVar = function(k, v) T.cvars[k] = tostring(v) end
InCombatLockdown = function() return T.combat end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class WatchTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(CLIENT)

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        return self.lua.execute(code)

    def login(self):
        self.run_lua("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.advance(2.5)")

    def test_the_games_list_is_emptied_and_what_it_had_is_kept(self):
        """QUEST-18a: every quest un-watched, auto-watch off; the game's own settings and watches kept once."""
        self.login()
        self.assertEqual(self.ev('#T.watch'), 0)
        self.assertEqual(self.ev("T.cvars.autoQuestWatch"), '0')
        self.assertEqual(self.ev("T.cvars.autoQuestProgress"), '0')
        self.assertEqual(self.ev('#ArthasForever2DB.questWatch.quests'), 2)
        self.assertEqual(self.ev("ArthasForever2DB.questWatch.cvars.autoQuestWatch"), '1')
        self.assertEqual(self.ev('ArthasForever2DB.questWatch.last.after'), 0)

    def test_a_quest_the_game_watches_later_is_unwatched_again(self):
        self.login()
        self.run_lua("table.insert(T.watch, 103); M.fire('QUEST_WATCH_LIST_CHANGED'); M.advance(2.5)")
        self.assertEqual(self.ev('#T.watch'), 0)
        self.assertEqual(self.ev('#ArthasForever2DB.questWatch.quests'), 2)          # what the game had: kept once

    def test_never_in_combat(self):
        self.run_lua("T.combat = true")
        self.login()
        self.assertEqual(self.ev('#T.watch'), 2)
        self.run_lua("T.combat = false; M.fire('PLAYER_REGEN_ENABLED'); M.advance(1.5)")
        self.assertEqual(self.ev('#T.watch'), 0)

    def test_settings_switch_puts_it_back_and_takes_it_away_again(self):
        self.login()
        self.run_lua("NS2.UI.setSetting('account', 'gameQuestList', true); NS2.QuestWatch.soon(0.1); M.advance(0.5)")
        self.assertEqual(self.ev('#T.watch'), 2)
        self.assertEqual(self.ev("T.cvars.autoQuestWatch"), '1')
        self.run_lua("NS2.UI.setSetting('account', 'gameQuestList', nil); NS2.QuestWatch.soon(0.1); M.advance(0.5)")
        self.assertEqual(self.ev('#T.watch'), 0)
        self.assertEqual(self.ev("T.cvars.autoQuestWatch"), '0')

    def test_send_debug_says_what_was_done(self):
        self.login()
        self.run_lua("R = NS2.Debug.collect('test')")
        self.assertTrue(self.ev('R.questWatch.hidden'))
        self.assertEqual(self.ev('R.questWatch.watchedNow'), 0)
        self.assertEqual(self.ev('R.questWatch.keptQuests'), 2)
        self.assertEqual(self.ev("R.questWatch.via"), 'C_QuestLog')


LOG = r"""
T = T or {}
T.log = {{title = 'Elwynn Forest', header = true},
         {title = 'Kobold Camp Cleanup', level = 4, id = 7, objs = {{text = 'Kobold Vermin slain: 4/10', type = 'monster',
             numFulfilled = 4, numRequired = 10, finished = false}}}}
GetNumQuestLogEntries = function() return #T.log end
GetQuestLogTitle = function(i)
    local q = T.log[i]
    if not q then return nil end
    return q.title, q.level, nil, q.header or false, false, q.done and 1 or nil, nil, q.id
end
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetQuestObjectives = function(id)
    for _, q in ipairs(T.log) do if q.id == id then return q.objs end end
end
C_QuestLog.IsComplete = function(id)
    for _, q in ipairs(T.log) do if q.id == id then return q.done or false end end
end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class WholeTests(unittest.TestCase):
    """The whole way: the game's log, the reader, the plan, the errands, the companion's row, its button and the arrow."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute(LOG)
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.47, 0.39")              # Elwynn, near the kobolds, out of town
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(6):
            self.lua.execute('M.settle()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def row(self, kind):
        return self.ev(f"(function() for _, r in ipairs(NS2.errands and NS2.errands.rows or {{}}) do "
                       f"if r.kind == '{kind}' then return r end end end)()")

    def test_a_class_quest_offered_anywhere_is_a_pickup_row_and_leads(self):
        # QUEST-29 (11-27: "they need to be picked up as soon as the class can get them"; "1. yes")
        self.lua.execute("""UnitClass = function() return 'Mage', 'MAGE', 8 end
            UnitRace = function() return 'Gnome', 'Gnome', 7 end
            NS2.store:set('identity', NS2.Game.charKey(), {name = 'Sparkwright', class = 'MAGE', race = 'Gnome', level = 12,
                faction = 'Alliance', money = 5000})
            NS2.QuestRoute.compute(); M.settle(); M.settle()""")
        titles = self.ev("(function() local t = {} for _, r in ipairs(NS2.errands and NS2.errands.rows or {}) do "
                         "t[#t + 1] = r.title end return table.concat(t, ' | ') end)()")
        self.assertIn('(class quest)', titles)
        self.assertNotIn('Taming the Beast', titles)                                   # a hunter's: not his
        self.assertNotIn('Tome of Divinity', titles)                                   # a paladin's
        first = self.ev("(function() for _, r in ipairs(NS2.errands.rows) do if r.kind ~= 'spec' and not r.grey then "
                        "return r.title end end end)()")
        self.assertIn('(class quest)', first)                                          # out of town: it leads

    def test_a_class_quest_honours_not_here_and_not_offered(self):
        # QUEST-22c, QUEST-29 (11-27: "i had to keep clicking the \"not here\" button it didn't work")
        self.lua.execute("""UnitClass = function() return 'Mage', 'MAGE', 8 end
            UnitRace = function() return 'Gnome', 'Gnome', 7 end
            NS2.store:set('identity', NS2.Game.charKey(), {name = 'Sparkwright', class = 'MAGE', race = 'Gnome', level = 12,
                faction = 'Alliance', money = 5000})
            NS2.QuestRoute.compute(); M.settle(); M.settle()""")
        qid = self.ev("(function() for _, r in ipairs(NS2.errands.rows) do if r.title:find('class quest', 1, true) then "
                      "return r.steps[1].quest end end end)()")
        self.assertIsNotNone(qid)
        row = ("(function() for _, r in ipairs(NS2.errands.rows) do if r.kind == 'quest-pickup' and r.steps and r.steps[1] "
               f"and r.steps[1].quest == {qid} then return r end end end)()")
        self.lua.execute(f"""for _, npc in ipairs(NS2.QData.quest({qid}).sn or {{}}) do
                NS2.store:set('notHere', npc, {{at = NS2.Game.now(), by = 'x'}}) end
            NS2.QuestRoute.compute(); M.settle(); M.settle()""")
        self.assertIn('Not here', self.ev(row + '.grey') or '')                         # stays, greyed
        self.lua.execute(f"""NS2.store:set('notOffered', NS2.Game.charKey(), {{[{qid}] = {{npc = 1, lvl = 12, at = NS2.Game.now()}}}})
            NS2.QuestRoute.compute(); M.settle(); M.settle()""")
        self.assertIsNone(self.ev(row))                                                  # until his next level

    def test_his_quest_is_a_row_the_arrow_follows(self):
        r = self.row('quest-obj')
        self.assertIsNotNone(r, 'no quest row; rows: ' + str(self.ev(
            "(function() local t = {} for _, r in ipairs(NS2.errands and NS2.errands.rows or {}) do t[#t + 1] = r.title end "
            "return table.concat(t, ' | ') end)()")))
        self.assertEqual(r['title'], 'Kill Kobold Vermin 4/10')
        self.assertEqual(r['placeName'], 'Kobold Vermin')
        self.assertIsNotNone(r['dist'])

    def test_the_panel_shows_the_quest_in_its_now_card(self):
        """QUEST-18b: NOW · the quest, its objectives with their progress, its story when it is one, the row's bar."""
        self.lua.execute("""W = NS2.Companion.widgets
            for _, r in ipairs(NS2.errands.rows) do if r.kind == 'quest-obj' then NS2.Companion.state.pick = r.id end end
            NS2.Companion.refresh(); NS2.Companion.layout(true); NS2.Companion.refresh()
            BR = NS2.Companion.buttonRow()""")
        self.assertEqual(self.ev('BR.kind'), 'quest-obj')
        self.assertEqual(self.ev('W.nowLabel:GetText()'), 'NOW · Kobold Camp Cleanup')
        self.assertEqual(self.ev('W.objs[1].label:GetText()'), 'Kobold Vermin')
        self.assertEqual(self.ev('W.objs[1].count:GetText()'), '4/10')
        self.assertTrue(self.ev('W.objs[1].label:IsShown()'))
        self.assertFalse(self.ev('W.objs[2].label:IsShown()'))
        if self.ev('#NS2.QData.storiesOf(7) > 0'):
            self.assertTrue(self.ev("W.storyText:GetText():find('^Story · ') ~= nil"))
            self.assertTrue(self.ev('W.storyText:IsShown()'))
        self.assertTrue(self.ev("(function() for _, w in ipairs(W.rows) do if w.row and w.row.kind == 'quest-obj' then "
                                "return w.pfill:IsShown() end end end)()"))

    def test_the_xp_line(self):
        """QUEST-18b: the bar to the next level; his XP an hour once the pace log knows it."""
        self.lua.execute("UnitXP = function() return 300 end; UnitXPMax = function() return 1000 end; NS2.Companion.layout(true); "
                         "NS2.Companion.refresh(); W = NS2.Companion.widgets")
        self.assertEqual(self.ev('W.xpLeft:GetText()'), '30% to 13 · Auto')                     # QUEST-17d: the mode
        self.assertTrue(self.ev('W.xpLeft:IsShown()'))
        self.assertEqual(self.ev("NS2.Companion.commas(4180)"), '4,180')

    def test_done_it_becomes_the_turn_in(self):
        self.lua.execute("T.log[2].objs[1].numFulfilled = 10; T.log[2].objs[1].finished = true; T.log[2].done = true; "
                         "M.fire('QUEST_LOG_UPDATE')")
        for _ in range(6):
            self.lua.execute('M.settle()')
        r = self.row('quest-turnin')
        self.assertIsNotNone(r)
        self.assertEqual(r['title'], 'Turn in Kobold Camp Cleanup · Marshal McBride')
        self.assertIsNone(self.row('quest-obj'))


DOTS = r"""
Minimap = Minimap or CreateFrame('Frame', 'Minimap')
NS2.Arrow.locate =function(p) return {map = p.map, x = p.x, y = p.y, wx = p.x * 1000, wy = p.y * 1000, continent = 0} end
NS2.Spots.view = function(hud) return {w = 140, h = 140, ppy = 1, hud = hud} end
NS2.Spots.point = function(v, here, s)
    local x, y = (s.wy - here.wy), (s.wx - here.wx)
    if math.abs(x) > 70 or math.abs(y) > 70 then return nil end
    return 70 + x, 70 + y
end
NS2.Pos.here = function() return {map = 1429, wx = 500, wy = 500, continent = 0} end
T_rows = {
    {id = 'q1', kind = 'quest-obj', steps = {{place = {map = 1429, x = 0.51, y = 0.5,
        alts = {{map = 1429, x = 0.51, y = 0.5}, {map = 1429, x = 0.52, y = 0.5}, {map = 1429, x = 0.9, y = 0.9}}}}}},
    {id = 'q2', kind = 'quest-turnin', steps = {{place = {map = 1429, x = 0.5, y = 0.52}}}},
    {id = 'q3', kind = 'quest-obj', grey = 'where: unknown', steps = {{}}},
    {id = 'v1', kind = 'vendor-buy', steps = {{place = {map = 1429, x = 0.5, y = 0.5}}}},
}
NS2.errands = {rows = T_rows}
NS2.Companion.state.following = T_rows[1]
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class DotsTests(unittest.TestCase):
    """QUEST-06c: his quests' spots on the minimap and the HUD."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute(DOTS)

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_each_quest_rows_spots_are_markers_on_the_minimap(self):
        """Every spot of an open objective and the turn-in; a greyed row and an errand bring none; past the view, none."""
        self.lua.execute('NS2.Hud.on = false; NS2.QuestDots.update()')
        self.assertEqual(self.ev('#NS2.QuestDots.list'), 4)                  # 3 spots of q1, 1 of q2
        self.assertEqual(self.ev('NS2.QuestDots.shown'), 3)                  # the far one is off the minimap
        self.assertTrue(self.ev('NS2.QuestDots.list[1].lead'))               # the button's quest
        self.assertTrue(self.ev('NS2.QuestDots.list[4].turnin'))

    def test_the_objectives_area_is_a_dotted_outline_green_inside_gold_outside(self):
        # QUEST-06c (11-27: "what if we just did an outline of the zone to quest in and on the edges indicated if we were
        # inside it or not? because the circle expands and shrinks as i move ... and its way to dark anyway"): q1's two
        # spots within 250 yd make its area (25 yd round at least), drawn at its true size
        self.lua.execute('NS2.Hud.on = true; NS2.QuestDots.update()')
        self.assertEqual(self.ev('#NS2.QuestDots.areas'), 1)
        self.assertEqual(self.ev('NS2.QuestDots.rimShown'), 17)                      # 25 px round, a dot every 9 px
        self.assertTrue(self.ev('NS2.QuestDots.inside'))                              # 15 yd from its middle: inside
        self.assertEqual(self.ev('NS2.QuestDots.rim[1].size or 4'), 4)
        # 45 yd off: outside (gold), the outline the same size
        self.lua.execute("NS2.Pos.here = function() return {map = 1429, wx = 470, wy = 500, continent = 0} end; "
                         "NS2.QuestDots.last = nil; NS2.QuestDots.update()")
        self.assertFalse(self.ev('NS2.QuestDots.inside'))
        self.assertEqual(self.ev('NS2.QuestDots.rimShown'), 14)                      # its far side past the edge
        # far off: the dots past the map's edge are not drawn (never squeezed in)
        self.lua.execute("NS2.Pos.here = function() return {map = 1429, wx = 400, wy = 500, continent = 0} end; "
                         "NS2.QuestDots.last = nil; NS2.QuestDots.update()")
        self.assertEqual(self.ev('NS2.QuestDots.rimShown'), 0)
        self.lua.execute("NS2.Pos.here = function() return {map = 1429, wx = 500, wy = 500, continent = 0} end; "
                         "NS2.Hud.setLayer('questObj', false); NS2.QuestDots.last = nil; NS2.QuestDots.update()")
        self.assertEqual(self.ev('NS2.QuestDots.rimShown'), 0)                       # off with its markers

    def test_on_the_hud_while_its_switch_is_on_and_on_at_first(self):
        self.lua.execute('NS2.Hud.on = true; NS2.QuestDots.update()')
        self.assertTrue(self.ev("NS2.Hud.layerOn('questObj')"))
        self.assertEqual(self.ev('NS2.QuestDots.shown'), 3)
        self.lua.execute("NS2.Hud.setLayer('questObj', false); NS2.QuestDots.last = nil; NS2.QuestDots.update()")
        self.assertEqual(self.ev('NS2.QuestDots.shown'), 0)
        self.lua.execute('NS2.Hud.on = false; NS2.QuestDots.update()')
        self.assertEqual(self.ev('NS2.QuestDots.shown'), 3)                  # the corner's minimap always


TALK = r"""
T = {calls = {}, shift = false, choices = {}, completable = true, qid = 166}
local function call(name) return function(...) T.calls[#T.calls + 1] = {name, ...} end end
IsShiftKeyDown = function() return T.shift end
C_GossipInfo = {GetActiveQuests = function() return T.active or {} end, GetAvailableQuests = function() return T.avail or {} end,
    SelectActiveQuest = call('SelectActiveQuest'), SelectAvailableQuest = call('SelectAvailableQuest'),
    CloseGossip = function() T.calls[#T.calls + 1] = {'CloseGossip'}; return true end}
AcceptQuest, CompleteQuest, GetQuestReward = call('AcceptQuest'), call('CompleteQuest'), call('GetQuestReward')
IsQuestCompletable = function() return T.completable end
GetQuestID = function() return T.qid end
GetNumQuestChoices = function() return #T.choices end
GetQuestItemLink = function(kind, i) return T.choices[i] and ('|Hitem:' .. T.choices[i].id .. '|h[x]|h') end
GetItemInfo = function(link)
    local id = tonumber(tostring(link):match('item:(%d+)'))
    for _, c in ipairs(T.choices) do if c.id == id then return 'x', link, 2, 20, 18, 'Armor', 'Cloth', 1, c.equip, 0, c.sell, 4, 1 end end
end
C_Item.GetItemInfo = GetItemInfo
GetQuestsCompleted = function() return {[155] = true} end
function T.last(name) for i = #T.calls, 1, -1 do if T.calls[i][1] == name then return T.calls[i] end end end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TalkTests(unittest.TestCase):
    """QUEST-06d: turned in by itself, the reward picked; a chain's next step taken; never with Shift or a gamepad."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute(TALK)
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.advance(3.5)")

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        return self.lua.execute(code)

    def test_the_window_closes_once_nothing_more_is_wanted_there(self):
        # QUEST-06q (11-26: "just close the window after we pickup all the quests we want to pick up")
        self.run_lua("UnitGUID = function(u) if u == 'npc' then return 'Creature-0-1-0-1-4140-0000000001' end end; "
                     "NS2.QuestRoute.takes = function(id) return id == 7 end")
        self.run_lua("T.avail = {{questID = 7, title = 'Crocolisk Hunting'}, {questID = 8, title = 'Twisting the Knife'}}; "
                     "M.fire('GOSSIP_SHOW')")
        self.assertEqual(self.ev("T.last('SelectAvailableQuest')[2]"), 7)
        self.run_lua("T.qid = 7; M.fire('QUEST_DETAIL')")                                  # taken
        self.assertIsNotNone(self.ev("T.last('AcceptQuest')"))
        self.run_lua("T.avail = {{questID = 8, title = 'Twisting the Knife'}}; M.fire('GOSSIP_SHOW')")   # back at its list
        self.assertIsNotNone(self.ev("T.last('CloseGossip')"))
        # a window he opens with nothing done stays open
        self.run_lua("T.calls = {}; M.fire('GOSSIP_SHOW')")
        self.assertIsNone(self.ev("T.last('CloseGossip')"))

    def test_a_quest_left_for_the_next_level_is_taken_while_he_is_there(self):
        # QUEST-06r (11-26: "why didn't it pick up both at the same time")
        self.run_lua("""NS2.store:set('questRoute', NS2.Game.charKey(), {take = {{id = 385, title = 'Crocolisk Hunting'}},
            skip = {{id = 86758, title = 'Twisting the Knife', why = 'for your next level (this trip is level 18)'},
                    {id = 297, title = 'Gathering Idols', why = 'level 18: over your level, for later'}},
            logCount = 12, logMax = 20})""")
        self.assertTrue(self.ev("NS2.QuestTalk.onList(86758)"))
        self.assertFalse(self.ev("NS2.QuestTalk.onList(297)"))                          # over his level: later
        self.run_lua("local r = NS2.store:get('questRoute', NS2.Game.charKey()); r = NS2.U.copy(r); r.logCount = 19; "
                     "NS2.store:set('questRoute', NS2.Game.charKey(), r)")
        self.assertFalse(self.ev("NS2.QuestTalk.onList(86758)"))                        # the log nearly full: not now

    def test_the_window_stays_while_the_to_do_has_more_at_that_npc(self):
        # QUEST-06q: his shop on the To do: open
        self.run_lua("UnitGUID = function(u) if u == 'npc' then return 'Creature-0-1-0-1-4140-0000000001' end end; "
                     "NS2.QuestRoute.takes = function(id) return id == 7 end; "
                     "NS2.errands = {rows = {{id = 'v', kind = 'vendor-buy', stop = 'vendor:4140', title = 'Buy 5 Flour'}}}")
        self.run_lua("T.avail = {{questID = 7, title = 'Crocolisk Hunting'}}; M.fire('GOSSIP_SHOW'); T.qid = 7; M.fire('QUEST_DETAIL')")
        self.run_lua("T.avail = {}; M.fire('GOSSIP_SHOW')")
        self.assertIsNone(self.ev("T.last('CloseGossip')"))

    def test_a_done_quest_is_picked_from_the_npcs_list(self):
        self.run_lua("T.active = {{questID = 7, title = 'Kobold Camp Cleanup', isComplete = true}}; M.fire('GOSSIP_SHOW')")
        self.assertEqual(self.ev("T.last('SelectActiveQuest')[2]"), 7)

    def test_handed_in_when_the_game_says_it_can_be(self):
        self.run_lua("M.fire('QUEST_PROGRESS')")
        self.assertIsNotNone(self.ev("T.last('CompleteQuest')"))
        self.run_lua("T.calls = {}; T.completable = false; M.fire('QUEST_PROGRESS')")
        self.assertIsNone(self.ev("T.last('CompleteQuest')"))

    def test_no_choice_takes_the_reward_as_it_is(self):
        self.run_lua("M.fire('QUEST_COMPLETE')")
        self.assertEqual(self.ev("T.last('GetQuestReward')[2]"), 0)

    def test_without_an_upgrade_the_reward_that_sells_for_most(self):
        self.run_lua("T.choices = {{id = 101, sell = 50, equip = 'INVTYPE_WAIST'}, {id = 102, sell = 240, equip = 'INVTYPE_FEET'}, "
                     "{id = 103, sell = 90, equip = 'INVTYPE_HAND'}}; M.fire('QUEST_COMPLETE')")
        self.assertEqual(self.ev("T.last('GetQuestReward')[2]"), 2)

    def test_the_biggest_upgrade_wins_over_money(self):
        self.assertEqual(self.ev("(NS2.QuestTalk.pick({{index = 1, gain = 3, sell = 900}, {index = 2, gain = 8, sell = 10}, "
                                 "{index = 3, sell = 5000}}))"), 2)
        self.assertEqual(self.ev("(NS2.QuestTalk.pick({{index = 1, gain = -2, sell = 9}, {index = 2, sell = 30}}))"), 2)

    def test_the_next_step_is_taken_at_once_and_an_npcs_other_quest_only_on_his_list(self):
        """QUEST-06d (11-24: "yes, absoluetely accept the NEXT step immediately ... if i click on a person or npc that just
        happens to also have a quest do not auto accept if its not on our list"): 166 follows 155, done long ago: an NPC's
        quest like any other, left to him; 155 turned in just now: its next step, taken at once; 7 on no list: left, until
        the route takes it."""
        self.run_lua("M.fire('QUEST_DETAIL')")
        self.assertIsNone(self.ev("T.last('AcceptQuest')"))
        self.assertEqual(self.ev("NS2.QuestTalk.log[#NS2.QuestTalk.log].what"), 'left: not on the list')
        self.run_lua("T.calls = {}; M.fire('QUEST_TURNED_IN', 155, 100, 0); M.fire('QUEST_DETAIL')")
        self.assertIsNotNone(self.ev("T.last('AcceptQuest')"))
        self.run_lua("T.calls = {}; T.qid = 7; M.fire('QUEST_DETAIL')")
        self.assertIsNone(self.ev("T.last('AcceptQuest')"))
        self.run_lua("T.calls = {}; NS2.QuestRoute.takes = function(id) return id == 7 end; M.fire('QUEST_DETAIL')")
        self.assertIsNotNone(self.ev("T.last('AcceptQuest')"))

    def test_a_failed_quests_retry_is_taken_and_giving_up_ends_it(self):
        """QUEST-25a: retaking a failed quest is on his list; given up, never."""
        self.run_lua("T.qid = 7; NS2.store:set('questFails', NS2.Game.charKey(), {[7] = {n = 1}}); M.fire('QUEST_DETAIL')")
        self.assertIsNotNone(self.ev("T.last('AcceptQuest')"))
        self.run_lua("T.calls = {}; NS2.QuestTalk.giveUp({steps = {{quest = 7, questTitle = 'Kobold Camp Cleanup'}}}); "
                     "M.fire('QUEST_DETAIL')")
        self.assertIsNone(self.ev("T.last('AcceptQuest')"))
        self.assertTrue(self.ev("NS2.store:get('questFails', NS2.Game.charKey())[7].giveUp"))

    def test_never_with_shift_held_or_in_gamepad_style(self):
        self.run_lua("T.shift = true; M.fire('QUEST_DETAIL'); M.fire('QUEST_PROGRESS'); M.fire('QUEST_COMPLETE')")
        self.assertEqual(self.ev('#T.calls'), 0)
        self.run_lua("T.shift = false; NS2.Game.gamepadUI = function() return true end; M.fire('QUEST_PROGRESS')")
        self.assertEqual(self.ev('#T.calls'), 0)

    def test_send_debug_keeps_what_it_did(self):
        self.run_lua("M.fire('QUEST_PROGRESS'); R = NS2.Debug.collect('test')")
        self.assertEqual(self.ev('R.questTalk.log[1].what'), 'complete')

    def talk_log(self):
        return self.ev("(function() local o = {} for _, e in ipairs(NS2.store:log('npcTalk')) do "
                       "o[#o + 1] = e.what .. (e.detail and (' ' .. e.detail) or '') end return table.concat(o, '|') end)()")

    def test_each_step_of_a_conversation_is_kept_with_the_windows_showing(self):
        # QUEST-06o (11-25: "some quest givers get stuck accepting quests ... it is not until i hit the todo button to
        # move on does it free the npc up")
        self.run_lua("M.fire('PLAYER_TARGET_CHANGED')")                              # no conversation near: not kept
        self.assertEqual(self.talk_log(), '')
        self.run_lua("NS2.QuestRoute.takes = function(id) return id == 7 end; T.qid = 7; QuestFrame = CreateFrame('Frame'); "
                     "M.fire('QUEST_DETAIL'); M.fire('PLAYER_TARGET_CHANGED'); M.fire('UI_ERROR_MESSAGE', 1, 'Quest log is full')")
        log = self.talk_log()
        self.assertTrue(log.startswith('QUEST_DETAIL 7|ours: accept 7|PLAYER_TARGET_CHANGED'), log)
        self.assertIn('UI_ERROR_MESSAGE Quest log is full', log)
        self.assertTrue(self.ev("NS2.store:log('npcTalk')[1].quest"))                 # the quest window showed
        self.run_lua("M.advance(25); M.fire('UI_ERROR_MESSAGE', 1, 'Out of range')")  # 20 s on: not near any more
        self.assertNotIn('Out of range', self.talk_log())
        self.run_lua("NS2.QuestTalk.notePress('Send 2g to Corwin')")                  # a press within 2 minutes: kept
        self.assertIn('big button pressed Send 2g to Corwin', self.talk_log())
        self.run_lua("R = NS2.Debug.collect('test')")                                 # Send debug carries it
        self.assertEqual(self.ev("R.npcTalk[1].what"), 'QUEST_DETAIL')

    def test_an_npc_still_talking_with_no_window_is_noted_stuck_and_closed(self):
        # QUEST-06p (11-27: "2. yes", after Gubber Blump never sent Fruit of the Sea's page): kept as stuck, then the
        # conversation is closed by itself so his next click talks to the NPC again
        self.run_lua("""Enum.PlayerInteractionType = {QuestGiver = 4, Gossip = 3}
            T.talkingTo = 4
            T.cleared = {}
            C_PlayerInteractionManager = {IsInteractingWithNpcOfType = function(k) return k == T.talkingTo end,
                ClearInteraction = function(k) T.cleared[#T.cleared + 1] = k; if k == T.talkingTo then T.talkingTo = nil end end}
            T.closed = 0; CloseQuest = function() T.closed = T.closed + 1 end
            QuestFrame = CreateFrame('Frame'); GossipFrame = CreateFrame('Frame'); GossipFrame:Hide()
            NS2.QuestRoute.takes = function(id) return id == 7 end; T.qid = 7
            M.fire('QUEST_DETAIL'); M.advance(3.5)""")
        self.assertNotIn('stuck', self.talk_log())                                    # its window shows: fine
        self.assertEqual(self.ev('T.closed'), 0)
        self.run_lua("M.printed = {}; M.fire('QUEST_DETAIL'); QuestFrame:Hide(); M.advance(3.5)")
        self.assertIn('stuck: the game has you talking with no window open QuestGiver', self.talk_log())
        self.assertEqual(self.ev('T.closed'), 1)                                       # its quest window closed
        self.assertEqual(self.ev('T.cleared[1]'), 4)                                   # the game's talking ended
        self.assertIn('closed by the addon: it was stuck ended', self.talk_log())
        self.assertIn('was stuck (talking, but no window opened): closed', self.ev("table.concat(M.printed, '|')"))
        self.run_lua("T.talkingTo = nil; M.fire('QUEST_DETAIL'); M.advance(3.5)")
        self.assertEqual(self.talk_log().count('stuck: the game'), 1)                  # talking to nobody: not stuck


USE = r"""
NS2.Pos.read = function() return {map = 1429, wx = 500, wy = 500} end
NS2.Arrow.locate = function(p) return {wx = p.x * 1000, wy = p.y * 1000} end
NS2.Pos.distance = function(a, b) return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
T_count = 1
C_Item.GetItemCount = function(id) return T_count end
C_Item.GetItemNameByID = function(id) return 'Torch' end
GetItemSpell = function(id) return 'Use', 1 end
T_row = {kind = 'quest-obj', title = 'Burn the hay', place = {map = 1429, x = 0.52, y = 0.5}, steps = {{useItem = 4001}}}
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class UseItemTests(unittest.TestCase):
    """QUEST-06e: in the objective's area, with the item in his bags, the button uses it."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")
        self.lua.execute(USE)

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_in_the_area_with_the_item_the_button_uses_it(self):
        self.assertEqual(self.ev("(NS2.Act.label(T_row))"), 'Use Torch')
        self.assertEqual(self.ev("NS2.Act.secure(T_row).item"), 'item:4001')
        self.assertEqual(self.ev("(NS2.Act.press(T_row, true))"), 'secure')

    def test_away_it_goes_there_and_without_the_item_nothing_is_used(self):
        self.lua.execute("T_row.place = {map = 1429, x = 0.9, y = 0.5}")
        self.assertEqual(self.ev("(NS2.Act.label(T_row))"), 'Burn the hay')
        self.assertIsNone(self.ev("NS2.Act.secure(T_row)"))
        self.assertEqual(self.ev("(NS2.Act.press(T_row))"), 'away')
        self.lua.execute("T_row.place = {map = 1429, x = 0.52, y = 0.5}; T_count = 0")
        self.assertIsNone(self.ev("NS2.Act.secure(T_row)"))
        self.assertEqual(self.ev("select(2, NS2.Act.label(T_row))"), 'ready')    # in its area it keeps the button

    def test_the_item_the_quest_gave_counts_when_the_game_names_none(self):
        self.lua.execute("T_row.steps = {{srcItem = 4002}}")
        self.assertEqual(self.ev("NS2.Act.secure(T_row).item"), 'item:4002')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GiverTests(unittest.TestCase):
    """QUEST-06f: Find's "Quest givers near me": this map's givers with a quest for him now."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65")              # Elwynn, level 12 in the mock
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_givers_here_with_their_quests_for_him(self):
        self.lua.execute("L = NS2.Find.list('questgiver')")
        self.assertGreater(self.ev('#L'), 0)
        self.assertTrue(self.ev("L[1].sub:find('^%d+ quests?: ') ~= nil"))
        self.assertTrue(self.ev("(function() for _, c in ipairs(L) do if not c.place then return false end end return true end)()"))

    def test_quests_done_leave_the_list(self):
        self.lua.execute("""
            local all = {}
            for npc, row in pairs(NS2.QuestieData.npcs) do
                if row[4] == 1429 and type(row[8]) == 'table' then for _, id in ipairs(row[8]) do all[id] = true end end
            end
            for o, qids in pairs(NS2.Find.objectStarts()) do                  -- QUEST-07i: the objects' quests too
                for _, sp in ipairs(NS2.QData.spots('object', o)) do
                    if sp.map == 1429 then for _, id in ipairs(qids) do all[id] = true end end
                end
            end
            local ids = {}
            for id in pairs(all) do ids[#ids + 1] = id end
            NS2.QuestsDone.all()[NS2.Game.charKey()] = {ids = ids, n = #ids}
            NS2.QuestsDone.read = function() end
            L2 = NS2.Find.list('questgiver')""")
        self.assertEqual(self.ev('#L2'), 0)

    def test_the_menu_offers_it(self):
        self.assertTrue(self.ev("(function() for _, e in ipairs(NS2.FindMenu.entries('DRUID')) do "
                                "if e.kind == 'questgiver' then return true end end return false end)()"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TourTests(unittest.TestCase):
    """QUEST-07j (11-25: "are you considering distance when questing? like how many yards away, time to run, get there,
    get back?"; "1. yes. 2. ends at turn ins."): the loop. The mock's world: 1% of a map is 100 yd, 7 yd a second."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("""T = NS2.QuestTour
            P = function(x, y) return {map = 1429, x = x, y = y} end
            Q = function(id, pick, obj, turn, work)
                local st = {}
                if pick then st[#st + 1] = {kind = 'pick', q = id, spots = {pick}, work = 0} end
                st[#st + 1] = {kind = 'obj', q = id, spots = {obj}, work = work or 60}
                st[#st + 1] = {kind = 'turn', q = id, spots = {turn}, work = 0}
                return T.prepare(st, nil)
            end""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_a_quest_in_a_camp_the_loop_passes_costs_only_what_it_adds(self):
        self.lua.execute("""L = T.new(P(0.50, 0.40))
            A = Q(1, P(0.50, 0.40), P(0.70, 0.40), P(0.50, 0.40))
            B = Q(2, P(0.51, 0.40), P(0.70, 0.40), P(0.50, 0.40))
            alone = T.plan(L, B)
            T.add(L, A)
            shared = T.plan(L, B)""")
        # alone: 100 yd to the giver, 1900 to the camp and 2000 back to the turn-in, and a minute's work
        self.assertAlmostEqual(self.ev('alone'), 4000 / 7 + 60, places=3)
        self.assertLess(self.ev('shared'), self.ev('alone') / 2)                  # its camp is on the loop already

    def test_pickup_objective_turn_in_in_order_and_the_loop_ends_at_the_turn_in(self):
        self.lua.execute("""L = T.new(P(0.50, 0.40))
            T.add(L, Q(1, P(0.60, 0.40), P(0.55, 0.40), P(0.52, 0.40)))
            O = T.order(L)
            W, total = T.walk(L)""")
        self.assertLess(self.ev("O['pick:1']"), self.ev("O['obj:1']"))
        self.assertLess(self.ev("O['obj:1']"), self.ev("O['turn:1']"))
        self.assertEqual(self.ev("W[#W].kind"), 'turn')                            # never back to the start
        self.assertAlmostEqual(self.ev('total'), (1000 + 500 + 300) / 7, places=3)

    def test_spawns_spread_wide_are_a_background_objective_a_camp_is_not(self):
        # QUEST-27 (11-25: "can we identify 'background quests'?"): the mock's world, 1% of a map 100 yd
        self.lua.execute("""QD = NS2.QData
            WIDE = {{map = 1426, x = 0.40, y = 0.40, n = 5}, {map = 1426, x = 0.60, y = 0.40, n = 5},
                    {map = 1426, x = 0.50, y = 0.55, n = 5}, {map = 1426, x = 0.50, y = 0.25, n = 5}}
            CAMP = {{map = 1426, x = 0.78, y = 0.58, n = 30}, {map = 1426, x = 0.76, y = 0.56, n = 20}}""")
        self.assertTrue(self.ev('(QD.background(WIDE))'))
        self.assertFalse(self.ev('(QD.background(CAMP))'))
        self.assertEqual(self.ev('QD.densest(CAMP).n'), 30)

    def test_a_kill_pays_from_five_levels_under_unless_his_kills_say_otherwise(self):
        # QUEST-28 (11-25: "i only get experience for kills 5 levles below me, so only level 9 and up")
        self.lua.execute("R = NS2.QuestRoute")
        self.assertFalse(self.ev('R.paysXp(8, 14)'))
        self.assertTrue(self.ev('R.paysXp(9, 14)'))
        self.lua.execute("NS2.Pace.killTable = function() return {['14|-6|n'] = {k = 5, x = 300}} end")
        self.assertTrue(self.ev('R.paysXp(8, 14)'))                                # measured: it paid

    def test_the_loop_keeps_its_order_unless_the_new_one_is_a_minute_quicker(self):
        # QUEST-07m (11-25: "as i run its switching between like 3 different quests")
        self.lua.execute("""L = T.new(P(0.50, 0.40))
            T.add(L, Q(1, nil, P(0.58, 0.40), P(0.50, 0.41), 0))
            T.add(L, Q(2, nil, P(0.50, 0.48), P(0.50, 0.41), 0))
            NEW = T.order(L)
            OLD = {['obj:2'] = 1, ['obj:1'] = 2, ['turn:1'] = 3, ['turn:2'] = 4}
            KEPT = T.keepOrder(L, OLD, 60)
            AFTER = T.order(L)""")
        self.assertTrue(self.ev('KEPT'))                                             # near-equal: the old order stays
        self.assertLess(self.ev("AFTER['obj:2']"), self.ev("AFTER['obj:1']"))
        self.lua.execute("""L2 = T.new(P(0.50, 0.40))
            T.add(L2, Q(1, nil, P(0.51, 0.40), P(0.50, 0.41), 0))
            T.add(L2, Q(2, nil, P(0.50, 0.80), P(0.50, 0.81), 0))
            KEPT2 = T.keepOrder(L2, {['obj:2'] = 1, ['obj:1'] = 2, ['turn:2'] = 3, ['turn:1'] = 4}, 60)""")
        self.assertFalse(self.ev('KEPT2'))                                           # far quicker the new way: it leads

    def test_the_arrows_stop_follows_the_loop_too(self):
        # QUEST-07m: whichever was nearest a moment ago no longer keeps the lead against the loop
        self.lua.execute("""local E = NS2.Errands
            local function st(key, kind, q, n) return {key = key, kind = 'npc', n = n, route = n, steps = {{kind = kind, quest = q}}} end
            OUT2 = {stops = {st('b', 'quest-obj', 2, 1), st('a', 'quest-obj', 1, 2)}}
            E.loopOrder(OUT2, {firstKeep = 'b', questOrder = {['obj:1'] = 1, ['obj:2'] = 2}})""")
        self.assertEqual(self.ev('OUT2.stops[1].key'), 'a')

    def test_the_to_do_leads_quest_work_in_the_loops_order(self):
        # QUEST-07k: in the places the walk gave quest work; the nearest first was the walk's own
        self.lua.execute("""local E = NS2.Errands
            local function st(key, kind, q, n) return {key = key, kind = 'npc', n = n, route = n, steps = {{kind = kind, quest = q}}} end
            OUT = {stops = {st('a', 'quest-turnin', 1, 1), st('b', 'quest-pickup', 2, 2), st('c', 'quest-obj', 2, 3)}}
            E.loopOrder(OUT, {questOrder = {['pick:2'] = 1, ['obj:2'] = 2, ['turn:1'] = 3}})""")
        self.assertEqual([self.ev(f'OUT.stops[{i}].key') for i in (1, 2, 3)], ['b', 'c', 'a'])
        self.assertEqual(self.ev('OUT.firstKey'), 'b')
        self.assertEqual(self.ev('OUT.stops[1].n'), 1)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class RouteTests(unittest.TestCase):
    """QUEST-07a..07c, QUEST-17d: the router's picks, its pickup rows, its modes, and his own pace in its numbers."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 6 end")   # Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(3):
            self.lua.execute('M.settle()')
        self.lua.execute('RT = NS2.QuestRoute.compute()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_maps_quests_are_weighed_taken_or_skipped_with_their_numbers(self):
        self.assertEqual(self.ev('RT.map'), 1429)
        self.assertGreater(self.ev('#RT.take'), 0)
        self.assertGreater(self.ev('RT.median'), 0)
        t = 'RT.take[1]'
        self.assertGreater(self.ev(f'{t}.xp'), 0)
        self.assertGreater(self.ev(f'{t}.mins'), 0)
        self.assertIsNotNone(self.ev(f'{t}.why'))
        self.assertIsNotNone(self.ev(f'{t}.giver'))
        self.assertTrue(self.ev("(function() for _, s in ipairs(RT.skip) do if not (s.why:find('^under half') "
                                "or s.why:find('levels above it$') or s.why:find('^no experience known') "
                                "or s.why:find('over your level, for later$')) then return false end "
                                "end return true end)()"))

    def test_its_picks_are_pick_up_rows_at_the_giver(self):
        # at 8: Goldshire's level-7 quests are in his band (QUEST-07c: none over his level)
        self.lua.execute("UnitLevel = function() return 8 end; RT = NS2.QuestRoute.compute()")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.kind == 'quest-pickup' then return {title = r.text} end end end)()")   # the mock stands him in a town: the reminder itself
        self.assertIsNotNone(r)
        self.assertTrue(r['title'].startswith('Pick up '))
        self.assertIn(' · ', r['title'])

    def test_a_routed_quest_is_accepted_at_its_giver(self):
        self.lua.execute("T_calls = {}; AcceptQuest = function() T_calls[#T_calls + 1] = 'accept' end; "
                         "GetQuestID = function() return RT.take[1].id end; IsShiftKeyDown = function() return false end")
        self.lua.execute("M.fire('QUEST_DETAIL')")
        self.assertEqual(self.ev('T_calls[1]'), 'accept')

    def test_a_mob_counts_at_its_lowest_level(self):
        # QUEST-28 (11-25: "minimmum low end level should be max 5 levels below me so i get credit for every kill"):
        # Operation Recombobulation's Leper Gnomes are 8-10: at 14 the 8s pay nothing
        g = self.ev("(function() local g = NS2.QuestRoute.greyKills(NS2.QData.quest(412), 14) return g and g.lvl end)()")
        self.assertEqual(g, 8)
        self.assertIsNone(self.ev("NS2.QuestRoute.greyKills(NS2.QData.quest(412), 13)"))

    def test_quests_whose_kills_pay_nothing_are_never_taken(self):
        # QUEST-28 (11-25: "i really don't want to do quests where the actual killing itself of the quest rewards no
        # experience"): Elwynn's at 16
        self.lua.execute("UnitLevel = function() return 16 end; RT3 = NS2.QuestRoute.compute()")
        self.assertTrue(self.ev("(function() for _, s in ipairs(RT3.skip) do if s.why:find('^its kills pay you nothing') "
                                "then return true end end return false end)()"))
        self.assertFalse(self.ev("(function() for _, t in ipairs(RT3.take) do local g = NS2.QuestRoute.greyKills(NS2.QData.quest(t.id), 16) "
                                 "if g and not NS2.QData.isClass(t.id) then return true end end return false end)()"))   # QUEST-29

    def test_one_in_his_log_whose_kills_pay_nothing_is_offered_to_let_go(self):
        # QUEST-28a: Kobold Camp Cleanup (7) asks for Kobold Vermin (level 1-3)
        self.lua.execute("""NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 7, title = 'Kobold Camp Cleanup', level = 2,
                objs = {{kind = 'monster', name = 'Kobold Vermin slain', have = 2, need = 10}}}}})
            UnitLevel = function() return 9 end
            D = NS2.QuestRoute.drops(9, NS2.Pos.read(), {}, 25, 100)""")
        self.assertIn('its kills pay you nothing', self.ev("D[1] and D[1].why or ''"))

    def test_the_loop_prices_each_quest_by_what_it_adds_and_orders_the_work(self):
        # QUEST-07j, QUEST-07k (11-25: "time to run, get there, get back?"; "1. yes. 2. ends at turn ins.")
        self.assertGreater(self.ev('RT.loop.stops'), 0)
        self.assertIsNotNone(self.ev('RT.loop.legs[1].title'))
        self.assertTrue(self.ev("(function() for _, t in ipairs(RT.take) do if not t.loop then return false end end return true end)()"))
        # each taken quest: its pickup before its turn-in in the loop's order
        self.assertTrue(self.ev("""(function() for _, t in ipairs(RT.take) do
            local p, tn = RT.order['pick:' .. t.id], RT.order['turn:' .. t.id]
            if p and tn and p > tn then return false end end return true end)()"""))

    def test_the_mode_switches_round_and_speed_forces_no_story(self):
        self.assertEqual(self.ev('NS2.QuestRoute.mode()'), 'auto')
        self.assertEqual(self.ev('NS2.QuestRoute.cycleMode()'), 'story')
        self.assertEqual(self.ev('NS2.QuestRoute.cycleMode()'), 'speed')
        self.lua.execute('RT2 = NS2.QuestRoute.compute()')
        self.assertEqual(self.ev('RT2.mode'), 'speed')
        self.assertFalse(self.ev("(function() for _, t in ipairs(RT2.take) do if t.why == 'story step' then return true end end "
                                 "return false end)()"))
        self.assertEqual(self.ev('NS2.QuestRoute.cycleMode()'), 'auto')

    def test_his_own_pace_changes_the_minutes(self):
        """QUEST-07b: until the pace log knows, 25 s and 10 s a kill; then his own."""
        self.assertEqual(self.ev('NS2.QuestRoute.killSecs(0, false)'), 35)
        self.lua.execute("NS2.Pace.paceAt = function(gap, elite) return {secsPerKill = 12, restPerKill = 3, kills = 30} end")
        self.assertEqual(self.ev('NS2.QuestRoute.killSecs(0, false)'), 15)

    def test_every_dungeon_quest_is_taken(self):
        self.lua.execute("M.mapID = 1453; M.px, M.py = 0.5, 0.5; UnitLevel = function() return 18 end; M.advance(0.5); "
                         "RT = NS2.QuestRoute.compute()")                                   # Stormwind: the Deadmines' quests
        self.lua.execute("""T_d = nil
            for _, e in ipairs(NS2.Find.questsHere()) do if NS2.QData.dungeonOf(e.quest.id) then T_d = e.quest.id end end""")
        if self.ev('T_d') is None:
            self.skipTest('no dungeon quest given on this map at this level')
        self.assertTrue(self.ev("NS2.QuestRoute.takes(T_d)"))

    def test_an_event_quest_counts_only_while_its_giver_has_been_seen(self):
        """QUEST-07d (11-24, Lieutenant Orrin: the Scourge Invasion's, not running)."""
        self.lua.execute("M.mapID = 1453; M.px, M.py = 0.5, 0.5; UnitLevel = function() return 18 end; M.advance(0.5)")
        has = "(function() for _, e in ipairs(NS2.Find.questsHere()) do if e.quest.id == 9260 then return true end end return false end)()"
        self.assertTrue(self.ev('NS2.QData.isEvent(9260)'))
        self.assertFalse(self.ev(has))
        self.lua.execute("NS2.Find.seenNpcs()[16478] = {name = 'Lieutenant Orrin', map = 1453, x = 0.69, y = 0.83, at = NS2.Game.now()}")
        self.assertTrue(self.ev(has))
        self.lua.execute("NS2.Find.seenNpcs()[16478].at = NS2.Game.now() - 7200")
        self.assertFalse(self.ev(has))

    def test_a_turn_in_on_another_map_costs_the_trip(self):
        """QUEST-07b: a place another map away costs Shortest Path's time for it."""
        self.lua.execute("""T_q = {id = 1, l = 6, x = 400, fn = {999}}
            NS2.QData.candidates = function() return {} end
            NS2.Find.npcPlace = function() return {map = 1439, x = 0.1, y = 0.6} end      -- Darkshore: another continent
            NS2.Pos.distance = function(a, b) if a.map ~= b.map then return nil end return 0 end
            T_m1 = NS2.QuestRoute.estimate(T_q, {map = 1429, x = 0.5, y = 0.5}, 6)
            NS2.Route.seconds = function() return 900 end
            T_m2 = NS2.QuestRoute.estimate(T_q, {map = 1429, x = 0.5, y = 0.5}, 6)""")
        self.assertGreaterEqual(self.ev('T_m1'), 3)                               # 3 minutes when it knows no time
        self.assertGreaterEqual(self.ev('T_m2'), 15)

    def test_send_debug_carries_the_route(self):
        self.lua.execute("R = NS2.Debug.collect('test')")
        self.assertEqual(self.ev('R.questRoute.map'), 1429)

    def test_a_quest_with_no_experience_known_is_never_taken_on_its_rate(self):
        """QUEST-07b/07c (11-24, his Stormwind debug: 14 library books "taken" at 0 XP a minute, the middle rate 0)."""
        self.lua.execute("M.mapID = 1453; M.px, M.py = 0.5, 0.5; UnitLevel = function() return 22 end; M.advance(0.5); "
                         "RT = NS2.QuestRoute.compute()")
        self.assertFalse(self.ev("(function() for _, t in ipairs(RT.take) do if t.xp <= 0 and t.why == 'worth it' then return true end "
                                 "end return false end)()"))
        why = self.ev("(function() for _, t in ipairs(RT.skip) do if t.id == 78124 then return t.why end end end)()")
        if why is None:
            self.skipTest('the almanac is not offered on this map in the mock')
        self.assertTrue(why.startswith('no experience known for it'))

    def test_a_turn_in_measured_on_any_character_prices_a_quest_questie_does_not(self):
        self.lua.execute("ArthasForever2DB.pace['Other-Realm'] = {quests = {[78124] = {xp = 1450, my = 22, ql = 20, tiT = 5}}}; "
                         "NS2.QData.candidates = function() return {} end; "
                         "_, T_xp = NS2.QuestRoute.estimate(NS2.QData.quest(78124), {map = 1453, x = 0.5, y = 0.5}, 22)")
        self.assertEqual(self.ev('T_xp'), 1450)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class LeadTests(unittest.TestCase):
    """QUEST-06g, QUEST-20, UI-47b, ROUTE-14b: the lead waits for him, sets the waypoint, survives a reload; the marks."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.5, 0.5")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_at_the_giver_the_row_keeps_the_button_until_it_is_done(self):
        self.lua.execute("NS2.Companion.away = function() return false end")
        for kind in ('quest-pickup', 'quest-turnin'):
            self.lua.execute(f"T_r = {{kind = '{kind}', title = 'X', placeName = 'Salma Saldean', place = {{map = 1429, x = 0.5, y = 0.5}}}}")
            self.assertEqual(self.ev("(NS2.Act.label(T_r))"), 'Talk to Salma Saldean')
            self.assertEqual(self.ev("select(2, NS2.Act.label(T_r))"), 'ready')

    def test_the_routers_lead_sets_the_waypoint_once_each_time_it_moves_on(self):
        self.lua.execute("T_n = 0; NS2.Arrow.mapPin = function() T_n = T_n + 1 end; "
                         "T_a = {id = 'quest:7', kind = 'quest-obj', title = 'Kill Kobold Vermin 4/10', placeName = 'Kobold Vermin', "
                         "place = {map = 1429, x = 0.52, y = 0.5}}; "
                         "T_b = {id = 'quest:8', kind = 'quest-pickup', title = 'Pick up Y', placeName = 'Z', place = {map = 1429, x = 0.4, y = 0.5}}")
        self.lua.execute("NS2.Route.auto(T_a); NS2.Route.auto(T_a)")
        self.assertEqual(self.ev('T_n'), 1)
        self.lua.execute("NS2.Route.auto(T_b)")
        self.assertEqual(self.ev('T_n'), 2)
        self.lua.execute("T_g = {id = 'quest:9', kind = 'quest-obj', grey = 'where: unknown', title = 'Q'}; NS2.Route.auto(T_g)")
        self.assertEqual(self.ev('T_n'), 2)                                      # a greyed one never

    def test_the_lead_is_kept_over_a_reload(self):
        """UI-47b: the stop that led before the reload leads after it."""
        self.lua.execute("""for _, k in ipairs(NS2.keepers) do if k.key == 'lead' then T_k = k end end""")
        self.assertIsNotNone(self.ev('T_k'))
        self.lua.execute("T_saved = T_k.save()")
        self.lua.execute("T_k.load({first = 'place:Salma Saldean', junk = 'vendor:5'}); T_s = T_k.save()")
        self.assertEqual(self.ev('T_s.first'), 'place:Salma Saldean')

    def test_a_greyed_row_he_clicked_stops_leading_once_he_is_there(self):
        """UI-25b (11-24: "Constantly stuck pointing to the bank with nothing left todo")."""
        self.lua.execute("""T_bank = {id = 'bank:1|bank-put', kind = 'bank-put', title = 'Bank 1 stack', stop = 'bank',
                grey = 'Next visit: you were already there', place = {map = 1429, x = 0.6, y = 0.5}}
            NS2.Companion.state.errands = {rows = {T_bank}}
            NS2.Companion.state.aim = T_bank.id
            NS2.Arrow.locate = function(pl) return pl end
            T_cleared = 0; NS2.Arrow.clearPin = function() T_cleared = T_cleared + 1 end
            NS2.Arrow.pinIsOurs = function() return true end
            NS2.Arrow.state.wpTag = 'bank'
            NS2.Pos.distance = function() return 400 end""")
        self.assertEqual(self.ev('NS2.Companion.arrowRow() and NS2.Companion.arrowRow().id'), 'bank:1|bank-put')   # on his way
        self.lua.execute("NS2.Pos.distance = function() return 17 end")                                       # there
        self.assertFalse(self.ev('NS2.Companion.arrowRow() ~= nil'))
        self.assertIsNone(self.ev('NS2.Companion.state.aim'))
        self.assertEqual(self.ev('T_cleared'), 1)

    def test_send_debug_says_what_the_arrow_follows(self):
        self.lua.execute("R = NS2.Debug.collect('test')")
        self.assertEqual(self.ev('R.lead.why'), 'nothing')

    def test_a_row_that_only_informs_is_never_the_games_no(self):
        """UI-08d (11-24: "Leveling mode: crafting waits" clicked read "the game said no")."""
        self.lua.execute("T_i = {id = 'remind:leveling', kind = 'remind', title = 'Leveling mode: crafting waits'}; "
                         "NS2.Act.press(T_i)")
        self.assertIsNone(self.ev('NS2.Act.refusal(T_i)'))
        self.lua.execute("NS2.Act.visit.refused = {['remind:leveling'] = {why = 'the game said no', sig = '', at = 0}}")   # kept from before
        self.assertIsNone(self.ev('NS2.Act.refusal(T_i)'))

    def test_the_mark_is_a_disc_with_its_tasks_icon_and_words_only_on_the_lead(self):
        """ROUTE-14d (11-25: "i like I2 flat discs and the new height"; was ROUTE-14b's small diamond)."""
        self.lua.execute("T_plate = CreateFrame('Frame'); T_b = NS2.Plates.badge(T_plate)")
        self.lua.execute("NS2.Plates.show(T_b, {n = '3', text = 'Sell junk', next = true, kind = 'vendor-sell', glyph = 'g_coin'})")
        self.assertFalse(self.ev('T_b.num:IsShown()'))
        self.assertTrue(self.ev('T_b.label:IsShown()'))
        self.assertEqual(self.ev('T_b.num:GetText()'), '3')                     # kept for the read-outs
        self.assertEqual(self.ev("select(3, NS2.Plates.colors({kind = 'vendor-sell'}))"), 'town')       # blue
        self.assertEqual(self.ev("select(3, NS2.Plates.colors({kind = 'quest-turnin'}))"), 'quest')     # gold
        self.assertEqual(self.ev("NS2.Plates.glyphOf('repair')"), 'g_hammer')
        self.assertEqual(self.ev("NS2.Plates.glyphOf('quest-turnin')"), 'g_turnin')
        self.assertEqual(self.ev("NS2.Plates.glyphOf('train-class')"), 'g_book')
        self.assertEqual(self.ev("NS2.Plates.glyphOf('something new')"), 'g_pin')
        self.lua.execute("NS2.Plates.show(T_b, {n = '4', text = 'Repair', kind = 'repair', glyph = 'g_hammer'})")
        self.assertFalse(self.ev('T_b.label:IsShown()'))
        self.assertLessEqual(self.ev('NS2.Plates.SIZE'), 28)

    def test_the_mark_stays_over_the_head_as_he_walks_up(self):
        """ROUTE-14d (11-25: "its seems to kind of like get closer to their heads as i get closer to them? would be nice if
        they stay fixed at a certain heigh above their heads")."""
        self.lua.execute("""local h = NS2.Pos.read()
            T_near = {NS2.Plates.height({place = {wx = (h.wx or 0) + 4, wy = h.wy or 0, continent = h.continent}})}
            T_far = {NS2.Plates.height({place = {wx = (h.wx or 0) + 40, wy = h.wy or 0, continent = h.continent}})}""")
        self.assertGreater(self.ev('T_near[1]'), self.ev('T_far[1]'))                # close: more pixels over the plate
        self.assertGreater(self.ev('T_near[2]'), self.ev('T_far[2]'))                # and a little bigger
        self.assertIsNone(self.ev('NS2.Plates.height({})'))                          # no place known: 40 px as before


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ReadyTests(unittest.TestCase):
    """QUEST-09, QUEST-09a: a dungeon is ready when every quest for it he can gather now is in his log."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")
        # the Deadmines' quests he can gather at 22 with nothing done: all carried
        self.lua.execute("""R = NS2.QuestRoute; QD = NS2.QData
            T_dm = NS2.QuestieData.dungeonQuests[1581]
            local z = QD.zone(1581)
            T_gather = {}
            for _, id in ipairs(T_dm) do
                local q = QD.quest(id)
                if q and R.gatherable(q, {level = 22, done = {}, inLog = {}}, z and z.map) then T_gather[#T_gather + 1] = id end
            end""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def ready(self):
        return self.ev("(function() for _, d in ipairs(R.dungeonsReady(22, {}, T_log, {})) do if d.area == 1581 then return d end end end)()")

    def test_every_gatherable_quest_carried_is_ready(self):
        self.assertGreater(self.ev('#T_gather'), 0)
        self.lua.execute("T_log = {}; for _, id in ipairs(T_gather) do T_log[id] = true end")
        self.assertIsNone(self.ready())                         # QUEST-09b: The Defias Brotherhood's chain is open
        self.lua.execute("for _, id in ipairs(NS2.DData.questIds('The Deadmines')) do T_log[id] = true end; "
                         "T_gather = {}; for id in pairs(T_log) do if QD.quest(id) then T_gather[#T_gather + 1] = id end end")
        d = self.ready()
        self.assertIsNotNone(d)
        self.assertEqual(d['carried'], self.ev('#T_gather'))
        self.assertEqual(d['name'], 'The Deadmines')
        self.assertGreater(d['best'], 0)

    def test_one_missing_is_not_ready_and_none_carried_is_not_ready(self):
        self.lua.execute("T_log = {}; for i, id in ipairs(T_gather) do if i > 1 then T_log[id] = true end end")
        if self.ev('#T_gather') > 1:
            self.assertIsNone(self.ready())
        self.lua.execute("T_log = {}")
        self.assertIsNone(self.ready())

    def test_a_dungeon_quests_chain_in_progress_is_not_ready_and_its_step_is_taken(self):
        # QUEST-09b (11-24: "we were told to go to deadmines and we missed most of the defias brotherhood quests")
        self.lua.execute("T_log = {}; for _, id in ipairs(T_gather) do T_log[id] = true end; T_log[141] = true; "
                         "T_done = {[65] = true, [132] = true, [135] = true}")
        self.assertIsNone(self.ev("(function() for _, d in ipairs(R.dungeonsReady(22, T_done, T_log, {})) do "
                                  "if d.area == 1581 then return d end end end)()"))      # The Defias Brotherhood: step 4 of 6
        st = "R.dungeonPass(22, T_done, T_log, {}).steps[141]"
        self.assertEqual(self.ev(st + '.dungeon'), 'The Deadmines')
        self.assertIn(self.ev(st + '.forTitle'), ('The Defias Brotherhood', 'Red Silk Bandanas'))   # a step of both
        self.lua.execute("T_log[141] = nil; T_done[141] = true")
        self.assertEqual(self.ev("R.dungeonPass(22, T_done, T_log, {}).steps[142].dungeon"), 'The Deadmines')   # the next, open now
        self.lua.execute("for _, id in ipairs({142, 155}) do T_done[id] = true end; "
                         "for _, id in ipairs(NS2.DData.questIds('The Deadmines')) do T_log[id] = true end")
        self.assertIsNotNone(self.ev("(function() for _, d in ipairs(R.dungeonsReady(22, T_done, T_log, {})) do "
                                     "if d.area == 1581 then return d end end end)()"))   # the finale in his log: ready

    def test_a_journal_guide_chain_is_no_earlier_step(self):
        # QUEST-10h: Data Rescue's punch cards are how to do it, not quests before it
        self.assertIsNone(self.ev("NS2.DungeonData.chains[2930]"))

    def test_the_notice_is_said_once(self):
        self.lua.execute("M.printed = {}; R.announce({{area = 1581, name = 'The Deadmines', carried = 4, best = 22}}); "
                         "R.announce({{area = 1581, name = 'The Deadmines', carried = 4, best = 22}})")
        said = self.ev("(function() local n = 0 for _, l in ipairs(M.printed) do if l:find('Deadmines is ready') then n = n + 1 end end return n end)()")
        self.assertEqual(said, 1)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TownFixTests(unittest.TestCase):
    """CITY-08h and UI-42f (11-24, his Stormwind visit)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_a_step_put_off_to_the_next_visit_stays_put_off_when_the_window_closes(self):
        self.lua.execute("""NS2.Sched.visit = {town = 'Stormwind', done = {}}
            NS2.errands = {stops = {{key = 'bank', steps = {
                {kind = 'bank-take', item = '1', rule = 'AH-01', nextVisit = true},
                {kind = 'bank-take', item = '2', rule = 'AH-01'}}}}}
            NS2.Sched.markDone({'bank'})
            T_had = NS2.Sched.visit.done.bank.had""")
        self.assertTrue(self.ev("T_had['bank-take|2|AH-01']"))
        self.assertIsNone(self.ev("T_had['bank-take|1|AH-01']"))

    def test_the_trip_log_knows_its_last_leg_over_a_reload(self):
        self.lua.execute("""NS2.store:append('trips', {char = NS2.Game.charKey(), place = 'the bank', title = "Take Hillman's Shoulders"})
            T_n0 = #NS2.store:log('trips')
            T_row = {placeName = 'the bank', title = "Take Hillman's Shoulders", stop = 'bank'}
            NS2.Companion.logTrip(T_row); M.advance(2); NS2.Companion.logTrip(T_row)""")
        self.assertEqual(self.ev("#NS2.store:log('trips')"), self.ev('T_n0'))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class AvailableTests(test_questdata.QuestDataCase):
    """QUEST-07e: every rule QuestieDB keeps of when a quest appears."""
    def avail(self, qid, who):
        return self.ev(f"(QD.available({qid}, {who}))")

    def test_a_breadcrumb_is_gone_once_its_quest_is_done_or_taken(self):
        """Borgus Steelhand's "Business in Auberdine" (97894) leads to 982."""
        self.assertTrue(self.avail(97894, "{level = 22, done = {}, inLog = {}}"))
        self.assertFalse(self.avail(97894, "{level = 22, done = {[982] = true}, inLog = {}}"))
        self.assertFalse(self.avail(97894, "{level = 22, done = {}, inLog = {[982] = true}}"))

    def test_a_profession_quest_needs_its_skill(self):
        """Seasoned Wolf Kabobs (90): Cooking 50."""
        self.assertFalse(self.avail(90, "{level = 30, skill = function(s) return 0 end}"))
        self.assertFalse(self.avail(90, "{level = 30, skill = function(s) return 40 end}"))
        self.assertTrue(self.avail(90, "{level = 30, skill = function(s) return 60 end}"))
        self.assertTrue(self.avail(90, "{level = 30, skill = function(s) return nil end}"))      # can't tell: offered

    def test_a_maximum_level_a_choice_and_a_closing_quest(self):
        self.assertFalse(self.avail(8166, "{level = 55}"))                           # Arathi Basin's, up to 49
        self.assertFalse(self.avail(282, "{level = 10, done = {[287] = true}}"))     # one of a choice taken
        self.assertFalse(self.avail(960, "{level = 10, done = {[944] = true, [949] = true}}"))   # offered until 949

    def test_reputation_where_his_standing_is_known(self):
        """Avast Ye, Scallywag (1036): at least 3000 with 87, at most -6000 with 21."""
        self.assertFalse(self.avail(1036, "{level = 60, done = {[4621] = false}, rep = function(f) if f == 87 then return 4 end end}"))
        self.assertEqual(self.ev("QD.standingOf(3000)"), 5)


NOTES = r"""
NS2.store:set('questRoute', NS2.Game.charKey(), {map = 1453, take = {{id = 97894, title = 'Business in Auberdine', npc = 7232,
    giver = 'Borgus Steelhand', place = {map = 1453, x = 0.6, y = 0.3}}}})
T_row = {kind = 'quest-pickup', title = 'Pick up Business in Auberdine · Borgus Steelhand', placeName = 'Borgus Steelhand',
    steps = {{quest = 97894, questTitle = 'Business in Auberdine'}}}
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class NotesTests(unittest.TestCase):
    """QUEST-21..23: not offered, not here, the notes."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")
        self.lua.execute(NOTES)

    def ev(self, expr):
        return self.lua.eval(expr)

    def notes(self, kind):
        return self.ev(f"(function() local n = 0 for _, r in pairs(NS2.store.db.facts.questNote or {{}}) do "
                       f"if r.v.kind == '{kind}' then n = n + 1 end end return n end)()")

    def test_a_quest_the_giver_does_not_offer_is_left_out_and_noted(self):
        self.lua.execute("NS2.QuestNotes.checkOffers(7232, {9999}, nil)")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotOffered(97894)'))
        self.assertEqual(self.notes('notOffered'), 1)
        self.lua.execute("NS2.QuestNotes.checkOffers(7232, {9999}, nil)")              # once
        self.assertEqual(self.notes('notOffered'), 1)
        self.lua.execute("UnitLevel = function() return 13 end")                        # a level later: asked again
        self.assertFalse(self.ev('NS2.QuestNotes.isNotOffered(97894)'))

    def test_an_offered_one_is_not_noted(self):
        self.lua.execute("NS2.QuestNotes.checkOffers(7232, {97894}, nil)")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotOffered(97894)'))
        self.assertEqual(self.notes('notOffered'), 0)

    def test_the_gossip_window_checks_by_itself(self):
        self.lua.execute("C_GossipInfo = {GetAvailableQuests = function() return {} end, GetActiveQuests = function() return {} end}; "
                         "NS2.Readers.npc = function() return 7232 end; M.fire('GOSSIP_SHOW')")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotOffered(97894)'))

    def test_a_right_click_says_not_here_for_a_day_and_notes_it(self):
        # QUEST-22b: a pickup's right-click opens the menu; "Not here" is its first line (QUEST-22d: short words)
        self.lua.execute("NS2.Companion.click(T_row, 'RightButton')")
        self.assertTrue(self.ev('NS2.Companion.widgets.qMenu:IsShown()'))
        self.assertEqual(self.ev('NS2.Companion.widgets.qMenu.entries[1].text'), 'Not here')
        self.assertIn('Borgus Steelhand', self.ev('NS2.Companion.widgets.qMenu.title:GetText()'))
        self.lua.execute("NS2.Companion.widgets.qMenu.entries[1].act()")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotHere(7232)'))
        self.assertEqual(self.notes('notHere'), 1)
        self.assertTrue(self.ev('NS2.QuestNotes.isNotHere(7232, NS2.Game.now() + 3700)'))       # QUEST-22c: a day
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(7232, NS2.Game.now() + 86500)'))
        self.assertEqual(self.ev('T_row.grey'), 'Not here: marked')                           # greyed at once

    def test_missed_twice_it_stays_out_until_seen(self):
        # QUEST-22c (11-27: "i keep telling you they aren't here and you keep sending me")
        self.lua.execute("NS2.QuestNotes.notHereRow(T_row); NS2.QuestNotes.notHereRow(T_row)")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotHere(7232, NS2.Game.now() + 30 * 86400)'))
        # its nameplate near him: back on the list, said once
        self.lua.execute("NS2.QuestNotes.seenBack({nameplate1 = true}, function() return 7232 end)")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(7232)'))

    def test_the_menu_offers_theyre_back_for_a_marked_npc(self):
        # QUEST-22c: "They're back" clears the mark
        self.lua.execute("NS2.QuestNotes.notHereRow(T_row); NS2.Companion.widgets.qMenu = NS2.Companion.widgets.qMenu; "
                         "NS2.Companion.click(T_row, 'RightButton')")
        self.assertEqual(self.ev('NS2.Companion.widgets.qMenu.entries[1].text'), "They're back")
        self.lua.execute("NS2.Companion.widgets.qMenu.entries[1].act()")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(7232)'))

    def test_the_menus_doesnt_offer_it_leaves_the_quest_out_and_notes_it(self):
        # QUEST-22b (11-25: "maybe right clicking should give me options like 'does not offer quest' and 'Not here'")
        self.lua.execute("NS2.Companion.click(T_row, 'RightButton')")
        self.assertEqual(self.ev('NS2.Companion.widgets.qMenu.entries[2].text'), 'Here, but no such quest')
        self.lua.execute("NS2.Companion.widgets.qMenu.entries[2].act()")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotOffered(97894)'))
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(7232)'))
        self.assertEqual(self.notes('notOffered'), 1)

    def test_a_shop_that_opens_at_once_offers_nothing(self):
        # QUEST-21b (11-25, Llana in Astranaar: her shop opened at once, no quest list was ever checked)
        self.lua.execute("NS2.Readers.npc = function() return 7232, 'Creature' end; M.fire('MERCHANT_SHOW')")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotOffered(97894)'))

    def test_a_shop_opened_from_the_quest_list_was_checked_there(self):
        # QUEST-21b: his pick "browse your goods" from the list that offered it
        self.lua.execute("""C_GossipInfo = {GetAvailableQuests = function() return {{questID = 97894}} end,
            GetActiveQuests = function() return {} end}
            NS2.Readers.npc = function() return 7232, 'Creature' end; M.fire('GOSSIP_SHOW'); M.fire('MERCHANT_SHOW')""")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotOffered(97894)'))

    def test_one_quests_page_at_once_offers_that_quest_alone(self):
        # QUEST-21b: an NPC with one quest for him opens its page at once
        self.lua.execute("NS2.Readers.npc = function() return 7232, 'Creature' end; GetQuestID = function() return 97894 end; "
                         "M.fire('QUEST_DETAIL')")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotOffered(97894)'))
        self.lua.execute("GetQuestID = function() return 1234 end; NS2.QuestTalk.listAt = {}; M.fire('QUEST_DETAIL')")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotOffered(97894)'))

    def test_titles_match_whatever_the_capitals(self):
        # QUEST-21a (Tidwell, 11-24: "Quell The Uprising" noted not offered while the NPC offered "Quell the Uprising")
        self.lua.execute("NS2.QuestNotes.checkOffers(7232, nil, {'business in  auberdine '})")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotOffered(97894)'))
        self.assertTrue(self.ev("NS2.QuestRoute.takesTitle('BUSINESS IN AUBERDINE')"))

    def test_a_speak_with_quest_refused_while_its_quest_is_held_is_learned_as_a_breadcrumb(self):
        # QUEST-21c (11-25, Llana: "Seeking Caitlin" leads to Caitlin Grassman's "Lost in the Thicket Things", in his log)
        self.lua.execute("""NS2.store:set('questRoute', NS2.Game.charKey(), {map = 1440, take = {{id = 95737,
                title = 'Seeking Caitlin', npc = 3970, giver = 'Llana', place = {map = 1440, x = 0.35, y = 0.485}}}})
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 95647, title = 'Lost in the Thicket Things'}}})
            NS2.Readers.npc = function() return 3970, 'Creature' end; M.fire('MERCHANT_SHOW')""")
        self.assertTrue(self.ev('NS2.QuestNotes.isNotOffered(95737)'))
        self.assertEqual(self.ev('NS2.QuestNotes.learnedCrumb(95737)'), 95647)
        # QUEST-07e: kept out for anyone with it taken or done, after a level-up too
        self.assertEqual(self.ev("select(2, NS2.QData.available(95737, {level = 30, inLog = {[95647] = true}}))"),
                         'a breadcrumb to a quest done or taken')
        self.assertTrue(self.ev("(NS2.QData.available(95737, {level = 30}))"))
        # offered after all with it held: the mark goes
        self.lua.execute("NS2.QuestNotes.checkOffers(3970, {95737}, nil)")
        self.assertIsNone(self.ev('NS2.QuestNotes.learnedCrumb(95737)'))
        self.assertEqual(self.notes('crumbWrong'), 1)

    def test_a_quest_with_its_own_objectives_is_never_learned_as_a_breadcrumb(self):
        # QUEST-21c: 'Lost in the Thicket Things' asks to learn what happened to Ardin Grassman... none of the data's
        self.lua.execute("NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 95647}}})")
        self.assertIsNone(self.ev('NS2.QuestNotes.crumbTarget(98245)'))        # Razormaw Needling: 10 items

    def test_each_spot_study_is_cast_in_is_learned_once(self):
        # BAG-38b (11-25: "i don't know if you can get a list of places a mage can study in all of Wow forever")
        self.lua.execute("""NS2.Pos.here = function() return {map = 1455, x = 0.7601, y = 0.1102, zone = 'Ironforge', sub = 'The Library'} end
            NS2.Readers.studySpot(); NS2.Readers.studySpot()
            NS2.Pos.here = function() return {map = 1457, x = 0.40, y = 0.80, zone = 'Darnassus', sub = 'Temple'} end
            NS2.Readers.studySpot()""")
        self.assertEqual(self.ev("#NS2.store:get('studySpots', 'account')"), 2)
        self.assertEqual(self.ev("NS2.store:get('studySpots', 'account')[1].sub"), 'The Library')

    def test_a_secret_cooldown_is_never_compared(self):
        # OTHER-14n (11-25: "reading study failed: ... attempt to compare local 'start' (a secret number value ...)")
        self.lua.execute("""NS2.store:set('spells', NS2.Game.charKey(), {known = {Study = true}})
            issecretvalue = function(v) return v == 999 end
            C_Spell = C_Spell or {}; C_Spell.GetSpellCooldown = function() return {startTime = 999, duration = 999} end
            T_ok, T_err = pcall(NS2.Readers.study)""")
        self.assertTrue(self.ev('T_ok'))
        self.assertIsNone(self.ev("NS2.store:get('study', NS2.Game.charKey())"))    # waits: read again later

    def test_send_debug_carries_the_notes(self):
        self.lua.execute("NS2.QuestNotes.checkOffers(7232, {}, nil); R = NS2.Debug.collect('test')")
        self.assertEqual(self.ev('R.questNotes[1].quest'), 97894)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class LeftoverTests(unittest.TestCase):
    """QUEST-16: without Questie's database loaded, the addon's own copy says which quests use an item (BANK-23a)."""
    def test_the_quest_data_names_the_items_a_quest_uses(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(f'M = dofile("{MOCK}")')
        lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        lua.execute("T_q = {{id = 38, title = 'Westfall Stew'}}; T_all = NS2.Readers.questItems(T_q)")
        self.assertTrue(lua.eval('T_all'))
        self.assertTrue(lua.eval('T_q[1].itemIds[730]'))                          # Murloc Eye
        lua.execute("T_q2 = {{id = 38}, {id = 999999}}; T_all2 = NS2.Readers.questItems(T_q2)")
        self.assertFalse(lua.eval('T_all2'))                                       # one unknown: nothing is called unused


CLIENT_LOG = r"""
T_log, T_calls, T_refuse = {}, {}, false
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetNumQuestLogEntries = function() return #T_log end
C_QuestLog.GetInfo = function(i) local q = T_log[i] return q and {title = q.title, isHeader = false, questID = q.id, level = q.l} end
C_QuestLog.IsComplete = function(id) for _, q in ipairs(T_log) do if q.id == id then return q.complete == true end end return false end
C_QuestLog.GetQuestObjectives = function(id)
    for _, q in ipairs(T_log) do if q.id == id then return q.objs or {} end end
    return {}
end
C_QuestLog.GetLogIndexForQuestID = function(id) for i, q in ipairs(T_log) do if q.id == id then return i end end return nil end
C_QuestLog.GetMaxNumQuestsCanAccept = function() return T_max or 20 end
C_QuestLog.SetSelectedQuest = function(id) T_calls[#T_calls + 1] = 'select ' .. id; T_sel = id end
C_QuestLog.SetAbandonQuest = function() T_calls[#T_calls + 1] = 'set' end
C_QuestLog.AbandonQuest = function()
    T_calls[#T_calls + 1] = 'abandon'
    if T_refuse then return end
    for i, q in ipairs(T_log) do if q.id == T_sel then table.remove(T_log, i) break end end
end
QuestLog_OpenToQuest = function(i) T_calls[#T_calls + 1] = 'open ' .. i; return true end
function T_drops()
    local out = {}
    for _, r in ipairs(NS2.errands.rows) do if r.kind == 'quest-abandon' then out[#out + 1] = r end end
    return out
end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class AbandonTests(unittest.TestCase):
    """QUEST-15, QUEST-15a, QUEST-15b: the router lets quests go from his log, and when the game says no, opens the log."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute(CLIENT_LOG)
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 15 end")   # Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_log(self, log):
        self.lua.execute(f"T_log = {log}; M.fire('QUEST_LOG_UPDATE')")
        for _ in range(3):
            self.lua.execute('M.advance(2); M.settle()')
        self.lua.execute('RT = NS2.QuestRoute.compute()')
        for _ in range(3):
            self.lua.execute('M.settle()')

    def test_a_quest_far_below_him_is_a_row_to_abandon(self):
        self.run_log("{{id = 33, title = 'Wolves Across the Border', l = 2}}")
        self.assertEqual(self.ev('#T_drops()'), 1)
        self.assertEqual(self.ev('T_drops()[1].title'), 'Abandon Wolves Across the Border: you are 13 levels above it')

    def test_a_story_step_a_finished_quest_and_one_near_his_level_stay(self):
        self.run_log("{{id = 7, title = 'Kobold Camp Cleanup', l = 2}, "
                     "{id = 5261, title = 'Eagan Peltskinner', l = 2, complete = true}, "
                     "{id = 52, title = 'Protect the Frontier', l = 10}}")                  # 5 under: in his band
        self.assertEqual(self.ev('#T_drops()'), 0)

    def test_the_press_abandons_it_with_the_games_own_calls(self):
        self.run_log("{{id = 33, title = 'Wolves Across the Border', l = 2}}")
        self.lua.execute("T_msg = select(2, NS2.Act.press(T_drops()[1]))")
        self.assertEqual([self.ev(f'T_calls[{i}]') for i in (1, 2, 3)], ['select 33', 'set', 'abandon'])
        self.assertEqual(self.ev('#T_log'), 0)
        self.lua.execute('M.advance(3)')
        self.assertFalse(self.ev('NS2.QuestTalk.refused[33] or false'))

    def test_when_the_game_says_no_the_next_press_opens_the_log_at_it(self):
        self.run_log("{{id = 33, title = 'Wolves Across the Border', l = 2}}")
        self.lua.execute("T_refuse = true; T_row = T_drops()[1]; NS2.Act.press(T_row); M.advance(3)")
        self.assertTrue(self.ev('NS2.QuestTalk.refused[33]'))
        self.assertEqual(self.ev('(NS2.Act.label(T_row))'), 'Abandon it in your quest log')
        self.lua.execute("T_calls = {}; NS2.Act.press(T_row)")
        self.assertEqual(self.ev('T_calls[1]'), 'open 1')

    def test_in_the_gamepad_style_it_never_opens_the_log_itself(self):
        """OTHER-14f: in gamepad style the addon opens no game window."""
        self.run_log("{{id = 33, title = 'Wolves Across the Border', l = 2}}")
        self.lua.execute("T_refuse = true; T_row = T_drops()[1]; NS2.Act.press(T_row); M.advance(3)")
        self.lua.execute("NS2.Game.gamepadUI = function() return true end; T_calls = {}; "
                         "T_ok, T_msg = NS2.Act.press(T_row)")
        self.assertIsNone(self.ev('T_calls[1]'))
        self.assertIn('in your quest log', self.ev('T_msg'))

    def test_room_goes_to_a_better_pick_only_from_quests_under_the_routes_bar(self):
        """QUEST-15a: a full log lets go of the slowest quest under the route's own bar for a pick worth more; one above the
        bar stays however a pick compares (no swapping for one barely better)."""
        self.lua.execute("""T_log = {{id = 62, title = 'Slow'}, {id = 60, title = 'Fair'}}
            NS2.store:set('quests', NS2.Game.charKey(), {quests = T_log})
            NS2.QuestRoute.estimate = function(q) if q.id == 62 then return 10, 50 end return 10, 400 end
            T_d = NS2.QuestRoute.drops(10, {map = 1429, x = 0.5, y = 0.5},
                {{id = 1, title = 'Best', rate = 60}, {id = 2, title = 'Good', rate = 45}}, 2, 80)""")
        self.assertEqual(self.ev('#T_d'), 1)                                       # 'Fair' (40 a minute) is at the bar
        self.assertEqual(self.ev('T_d[1].id'), 62)
        self.assertEqual(self.ev('T_d[1].why'), 'room in your log for Best (60 XP a minute against 5)')

    def test_no_room_needed_no_room_drops(self):
        self.lua.execute("""NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 62, title = 'Slow'}}})
            NS2.QuestRoute.estimate = function() return 10, 50 end
            T_d = NS2.QuestRoute.drops(10, {map = 1429, x = 0.5, y = 0.5}, {{id = 1, title = 'Best', rate = 60}}, 20, 80)""")
        self.assertEqual(self.ev('#T_d'), 0)

    def test_a_quest_half_done_is_priced_on_what_is_left(self):
        self.assertEqual(self.ev("NS2.QuestRoute.left({objs = {{have = 5, need = 10}, {done = true, need = 1}}})"), 5 / 11)
        self.assertEqual(self.ev("NS2.QuestRoute.left({objs = {}})"), 1)


GUARD = r"""
NS2.QData.storiesOf = function(id) if id == 1 then return {{finale = 9, steps = {1, 9}}} end return {} end
local quest = NS2.QData.quest
NS2.QData.quest = function(id) if id == 9 then return {id = 9, n = 'The Finale', l = 10, x = 500} end
    if id < 10 then return {id = id, l = 10, x = 100} end return quest(id) end
NS2.QData.dungeonOf = function() return nil end
NS2.QuestRoute.estimate = function() return 1, 0, false, 0 end
NS2.QuestsDone.set = function() return {} end
NS2.Pace.levelXp = function() return 1000 end
NS2.Pace.fullWindow = function() return 0 end
UnitXP = function() return 500 end; UnitXPMax = function() return 1000 end
function T_take() return {{id = 1, title = 'Step', why = 'story step', rate = 50, xp = 100, proj = 100},
    {id = 2, title = 'Slow side', why = 'worth it', rate = 10, xp = 900, proj = 900},
    {id = 3, title = 'Good side', why = 'worth it', rate = 40, xp = 900, proj = 900}} end
function T_ids(list) local out = {} for _, r in ipairs(list) do out[#out + 1] = r.id end return table.concat(out, ',') end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GuardTests(unittest.TestCase):
    """QUEST-17b, QUEST-17e: the finale never outgrown, on measured numbers."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_level_he_reaches_counts_each_bar_and_an_unseen_level_counts_the_last_one_seen(self):
        self.lua.execute("UnitXPMax = function() return 1000 end; "
                         "NS2.Pace.levelXp = function(l) return ({[10] = 1000, [11] = 1100})[l] end")
        self.assertEqual(self.ev('NS2.QuestRoute.levelAfter(10, 0, 2000)'), 11)
        self.assertEqual(self.ev('NS2.QuestRoute.levelAfter(10, 0, 2100)'), 12)
        self.assertEqual(self.ev('NS2.QuestRoute.levelAfter(10, 0, 3200)'), 13)        # 12 counts 11's 1,100

    def test_the_full_window_is_measured_from_his_turn_ins_on_any_character(self):
        self.assertEqual(self.ev('NS2.Pace.fullWindow()'), 0)                            # nothing measured yet
        self.lua.execute("""ArthasForever2DB.pace['Other-Realm'] = {quests = {
            [33] = {xp = 170, my = 7, ql = 2}, [5261] = {xp = 85, my = 7, ql = 2},             -- 5 above: full
            [62] = {xp = 380, my = 13, ql = 7}, [60] = {xp = 380, my = 13, ql = 7},            -- 6 above: 80%
            [85] = {xp = 135, my = 13, ql = 6}, [86] = {xp = 405, my = 13, ql = 6}}}           -- 7 above: full (past it)""")
        self.assertEqual(self.ev('NS2.Pace.fullWindow()'), 5)

    def test_side_quests_worth_least_are_held_back_until_the_finale_fits(self):
        self.lua.execute(GUARD)
        self.lua.execute("T_t, T_s = T_take(), {}; "
                         "T_g = NS2.QuestRoute.guard(T_t, T_s, 9, 'story', {}, {}, {map = 1429, x = 0.5, y = 0.5}, {})")
        self.assertEqual(self.ev('T_ids(T_t)'), '1,3')
        self.assertEqual(self.ev('T_ids(T_s)'), '2')
        self.assertEqual(self.ev('T_s[1].why'), 'would outgrow The Finale (level 10) before it')
        self.assertEqual(self.ev('T_g.projected'), 10)
        self.assertEqual(self.ev('T_g.held'), 1)

    def test_kills_count_toward_the_level_he_reaches(self):
        self.lua.execute(GUARD)
        self.lua.execute("NS2.QuestRoute.estimate = function(q) if q.id == 7 then return 1, 600, false, 10 end return 1, 0, false, 0 end; "
                         "T_t, T_s = T_take(), {}; "
                         "T_g = NS2.QuestRoute.guard(T_t, T_s, 9, 'story', {}, {[7] = true}, {map = 1429, x = 0.5, y = 0.5}, {[0] = 60})")
        self.assertEqual(self.ev('T_ids(T_t)'), '1')                                       # 600 more from his log's kills
        self.assertEqual(self.ev('T_g.held'), 2)

    def test_speed_mode_and_a_story_someone_finished_hold_nothing_back_in_auto(self):
        self.lua.execute(GUARD)
        self.lua.execute("T_t, T_s = T_take(), {}; NS2.QuestRoute.guard(T_t, T_s, 9, 'speed', {}, {}, {}, {})")
        self.assertEqual(self.ev('#T_t'), 3)
        self.lua.execute("T_t, T_s = T_take(), {}; NS2.QuestRoute.guard(T_t, T_s, 9, 'auto', {[9] = true}, {}, {}, {})")
        self.assertEqual(self.ev('#T_t'), 3)

    def test_a_finale_he_has_outgrown_or_on_another_map_is_not_guarded(self):
        """QUEST-17f (11-24: Sathrah's Sacrifice, Darnassus, level 12, guarded at 22 in Stormwind)."""
        self.lua.execute(GUARD)
        self.lua.execute("T_t, T_s = T_take(), {}; T_g = NS2.QuestRoute.guard(T_t, T_s, 16, 'story', {}, {}, {map = 1429}, {})")
        self.assertIsNone(self.ev('T_g'))                                                   # 16 is past 10 + 0
        self.assertEqual(self.ev('#T_t'), 3)
        self.lua.execute("""NS2.QData.storiesOf = function(id) if id == 7 then return {{finale = 9, steps = {7, 9}, zone = 141}} end return {} end
            NS2.QData.zone = function(z) return {map = 1438} end                            -- Teldrassil
            T_t, T_s = T_take(), {}
            T_g = NS2.QuestRoute.guard(T_t, T_s, 9, 'story', {}, {[7] = true}, {map = 1429}, {})""")
        self.assertIsNone(self.ev('T_g'))                                                   # his log's step, another map
        self.lua.execute("NS2.QData.zone = function(z) return {map = 1429} end; T_t, T_s = T_take(), {}; "
                         "T_g = NS2.QuestRoute.guard(T_t, T_s, 9, 'story', {}, {[7] = true}, {map = 1429}, {})")
        self.assertIsNotNone(self.ev('T_g'))                                                # this map's: guarded

    def test_the_route_carries_the_guard(self):
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 6 end; M.advance(0.5); "
                         "RT = NS2.QuestRoute.compute()")
        self.assertIsNotNone(self.ev('RT.take'))
        self.assertTrue(self.ev("RT.guard == nil or type(RT.guard.limit) == 'number'"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class PlannerTests(unittest.TestCase):
    """QUEST-07f: the Quests tab shows the route, its reasons and the numbers under it."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 6 end")   # Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(3):
            self.lua.execute('M.settle()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_before_the_router_weighs_a_map_it_says_so(self):
        self.lua.execute("NS2.store:set('questRoute', NS2.Game.charKey(), nil)")
        self.assertIn('has not weighed this map', self.ev('NS2.QuestsPage.text()'))

    def test_the_page_shows_what_is_taken_and_skipped_with_numbers_and_reasons(self):
        self.lua.execute('RT = NS2.QuestRoute.compute()')
        text = self.ev('NS2.QuestsPage.text()')
        self.assertIn('level 6 · Auto mode', text)
        self.assertIn('[Taken (', text)
        self.assertIn('[Skipped (', text)
        self.assertIn('[Measured]', text)
        first = self.ev('RT.take[1].title')
        self.assertIn(first + ' · ', text)
        self.assertIn(str(self.ev('RT.take[1].rate')) + ' a min', text)

    def test_a_finale_guard_and_the_drops_show(self):
        self.lua.execute("""NS2.store:set('questRoute', NS2.Game.charKey(), {map = 1429, level = 9, mode = 'story', median = 40,
            take = {}, skip = {{id = 2, title = 'Slow side', why = 'would outgrow The Finale (level 10) before it', rate = 10, mins = 5}},
            drop = {{id = 33, title = 'Wolves Across the Border', why = 'you are 13 levels above it', rate = 3}},
            guard = {finale = 9, title = 'The Finale', level = 10, limit = 10, projected = 10, window = 0, held = 1}})""")
        text = self.ev('NS2.QuestsPage.text()')
        self.assertIn('[Story finale: The Finale]  level 10', text)
        self.assertIn('You would reach level 10 before it; its experience is full up to level 10 · 1 side quest held back', text)
        self.assertIn('Abandon Wolves Across the Border: you are 13 levels above it', text)
        self.assertIn('Slow side — would outgrow The Finale (level 10) before it', text)

    def test_the_big_window_has_a_quests_tab(self):
        self.assertTrue(self.ev("(function() for _, t in ipairs(NS2.Window.tabs()) do if t.key == 'quests' then return true end "
                                "end return false end)()"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class NextMapTests(unittest.TestCase):
    """QUEST-07g: where to quest next, every other map weighed as this one, a little at a time."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1453; M.px, M.py = 0.5, 0.5; UnitLevel = function() return 22 end")      # Stormwind
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        self.lua.execute('M.settle()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def weigh(self):
        # the login's reads (quests done, a few seconds in) and Shortest Path's second look (20 s) weigh again: all of it
        for _ in range(450):
            self.lua.execute('M.advance(0.1)')
        for _ in range(600):
            if self.ev('NS2.QuestRoute.nextState.co == nil and NS2.QuestRoute.nextState.key ~= nil'):
                break
            self.lua.execute('M.advance(0.1)')
        for _ in range(3):
            self.lua.execute('M.settle()')
        return self.ev("NS2.store:get('questNext', NS2.Game.charKey())")

    def test_the_other_maps_are_weighed_best_hour_first_this_one_apart(self):
        nx = self.weigh()
        self.assertIsNone(self.ev('NS2.QuestRoute.nextState.err'))
        self.assertIsNotNone(nx)
        maps = self.ev("(function() local o = {} for _, m in ipairs(NS2.store:get('questNext', NS2.Game.charKey()).maps) do "
                       "o[#o + 1] = m.map .. ':' .. m.perHour end return table.concat(o, ',') end)()")
        rows = [tuple(int(v) for v in m.split(':')) for m in maps.split(',')]
        self.assertTrue(1 <= len(rows) <= 5)
        self.assertNotIn(1453, [m for m, _ in rows])
        self.assertEqual([h for _, h in rows], sorted([h for _, h in rows], reverse=True))

    def test_a_better_map_is_a_row_after_the_towns_errands(self):
        self.weigh()
        self.lua.execute("""local nx = NS2.store:get('questNext', NS2.Game.charKey())
            local c = {} for k, v in pairs(nx) do c[k] = v end
            c.here = 10; NS2.store:set('questNext', NS2.Game.charKey(), c)""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.errands.rows) do if r.kind == 'quest-go' then return r end end end)()")
        self.assertIsNotNone(r)
        self.assertTrue(r['title'].startswith('Quest in '))
        self.assertIn('XP an hour', r['title'])
        self.assertTrue(r['ahead'])                                              # after the town's own work
        self.lua.execute("NS2.Companion.away = function() return true end")
        self.assertEqual(self.ev("(NS2.Act.press(NS2.errands.rows[(function() for i, r in ipairs(NS2.errands.rows) do "
                                 "if r.kind == 'quest-go' then return i end end end)()]))"), 'away')

    def test_no_row_when_this_map_pays_more(self):
        self.weigh()
        self.lua.execute("""local nx = NS2.store:get('questNext', NS2.Game.charKey())
            local c = {} for k, v in pairs(nx) do c[k] = v end
            c.here = 10 ^ 7; NS2.store:set('questNext', NS2.Game.charKey(), c)""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        self.assertIsNone(self.ev("(function() for _, r in ipairs(NS2.errands.rows) do if r.kind == 'quest-go' then return r end end end)()"))

    def test_never_weighed_in_a_fight(self):
        self.lua.execute("NS2.QuestRoute.nextState.key = nil; NS2.QuestRoute.nextState.co = nil; "
                         "InCombatLockdown = function() return true end; NS2.store:set('questNext', NS2.Game.charKey(), nil); "
                         "NS2.QuestRoute.nextSoon()")
        for _ in range(100):
            self.lua.execute('M.advance(0.1)')
        self.assertIsNone(self.ev("(NS2.store:get('questNext', NS2.Game.charKey()))"))
        self.lua.execute("InCombatLockdown = function() return false end")
        self.assertIsNotNone(self.weigh())

    def test_a_maps_hour_fills_sixty_minutes_best_first(self):
        self.lua.execute("T_h = NS2.QuestRoute.hourOf({{xp = 600, mins = 10, rate = 60}, {xp = 100, mins = 50, rate = 2}, "
                         "{xp = 1500, mins = 50, rate = 30}}, 10)")
        self.assertEqual(self.ev('T_h.quests'), 2)                              # 10 + 50 min fill the hour
        self.assertEqual(self.ev('T_h.xp'), 2100)
        self.assertEqual(self.ev('T_h.perHour'), 1800)                           # 2,100 XP over 70 minutes

    def test_the_quests_tab_lists_where_to_go_next(self):
        self.weigh()
        self.assertIn('[Where to quest next', self.ev('NS2.QuestsPage.text()'))

    def test_send_debug_carries_the_next_maps(self):
        self.weigh()
        self.lua.execute("R = NS2.Debug.collect('test')")
        self.assertIsNotNone(self.ev('R.questRoute.next.maps[1].perHour'))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GreyQuestTests(unittest.TestCase):
    """11-24 ("the rewards for these quest are literally like 100 and 200 experience, how the hell did you come to the
    conclusion to come quest here?"): level-7 quests priced at full experience at level 22, picked up, then offered for
    abandoning; one half-minute quest read as 21,429 XP an hour."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 22 end")   # Goldshire
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_route_never_picks_up_a_quest_ten_levels_under_him(self):
        self.lua.execute('RT = NS2.QuestRoute.compute()')
        # QUEST-29: a class quest is the one taken whatever its level (its spell or totem)
        self.assertFalse(self.ev("(function() for _, t in ipairs(RT.take) do if 22 - (t.lvl or 22) >= 10 "
                                 "and not NS2.QData.isClass(t.id) then return true end end return false end)()"))
        self.assertTrue(self.ev("(function() for _, s in ipairs(RT.skip) do if s.why:find('levels above it$') then return true end end "
                                "return false end)()"))

    def test_experience_under_his_window_is_what_turn_ins_paid_never_assumed_full(self):
        # 33 and 5261 (level 2, QuestieDB 170 and 85) paid 10% at 20 levels above, measured on another character
        self.lua.execute("""ArthasForever2DB.pace = {['Other-Realm'] = {quests = {
                [33] = {xp = 17, my = 22, ql = 2}, [5261] = {xp = 8, my = 22, ql = 2},
                [62] = {xp = 475, my = 7, ql = 7}, [60] = {xp = 475, my = 7, ql = 7}}}}
            NS2.Pace._factors = nil""")
        self.assertEqual(self.ev('NS2.Pace.factorAt(0)'), 1)
        self.assertAlmostEqual(self.ev('NS2.Pace.factorAt(20)'), 25 / 255, places=3)
        self.assertAlmostEqual(self.ev('NS2.Pace.factorAt(15)'), 25 / 255, places=3)    # a gap past it pays no more
        self.lua.execute("ArthasForever2DB.pace = {}; NS2.Pace._factors = nil")
        self.assertIsNone(self.ev('NS2.Pace.factorAt(15)'))                          # nothing measured: not known
        self.lua.execute("NS2.QData.candidates = function() return {} end; "
                         "_, T_xp = NS2.QuestRoute.estimate({id = 60, l = 7, x = 475}, {map = 1429, x = 0.4, y = 0.6}, 22)")
        self.assertEqual(self.ev('T_xp'), 0)                                          # never 475

    def test_one_quick_quest_is_never_a_rich_hour(self):
        self.lua.execute("T_h = NS2.QuestRoute.hourOf({{xp = 1250, mins = 0.5, rate = 2500}}, 3)")
        self.assertEqual(self.ev('T_h.perHour'), 1250)                                # an hour there holds 1,250

    def test_a_profession_quest_or_one_whose_objectives_read_done_is_never_let_go(self):
        self.lua.execute("""NS2.store:set('quests', NS2.Game.charKey(), {quests = {
                {id = 97919, title = 'Camping 101: First Aid', objs = {{kind = 'object', name = 'Raise your first aid skill to 20',
                    have = 1, need = 1, done = true}}},
                {id = 62, title = 'The Fargodeep Mine', objs = {{kind = 'event', name = 'Scout through the Fargodeep Mine',
                    have = 1, need = 1, done = true}}},
                {id = 60, title = 'Kobold Candles', objs = {{kind = 'item', name = 'Large Candle', have = 0, need = 8}}}}})
            T_d = NS2.QuestRoute.drops(22, {map = 1429, x = 0.4, y = 0.6}, {}, 40, 80)""")
        ids = self.ev("(function() local o = {} for _, d in ipairs(T_d) do o[#o + 1] = d.id end return table.concat(o, ',') end)()")
        self.assertEqual(ids, '60')

    def test_a_quest_turn_in_marks_its_npc_overhead(self):
        # ROUTE-14c (11-24: "i need quest markers on quest givers like we do on vendors")
        self.lua.execute("""NS2.errands = {inTown = true, rows = {{stop = 'place:Michelle Belle', title = 'Turn in Camping 101',
            kind = 'quest-turnin', steps = {{kind = 'quest-turnin', giverNpc = 15096}}}}}""")
        self.assertIsNotNone(self.ev('NS2.Plates.marks().byNpc[15096]'))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class KillXpTests(unittest.TestCase):
    """QUEST-07h (11-24: "yes count the experience from kills"; "2. without rested"), QUEST-06i ("3. yes")."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.5, 0.5; UnitLevel = function() return 22 end")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")
        # three fights at 22 against level-20 murlocs: 6 kills, 600 XP of which 120 rested: 80 a kill
        self.lua.execute("""ArthasForever2DB.pace = {['Other-Realm'] = {fights = {
                {lv = 22, x = 200, k = 2, rb = 40, m = {'Murloc:20', 'Murloc:20'}},
                {lv = 22, x = 200, k = 2, rb = 40, m = {'Murloc:20', 'Murloc:20'}},
                {lv = 22, x = 200, k = 2, rb = 40, m = {'Murloc:20', 'Murloc:20'}}}, quests = {}}}
            NS2.Pace._kills = nil""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_a_kill_pays_what_his_kills_paid_at_his_level_rested_out(self):
        self.assertEqual(self.ev('NS2.Pace.killXpAt(22, -2, false)'), 80)
        self.assertEqual(self.ev('NS2.Pace.killXpAt(22, 0, false)'), 80)        # the nearest gap measured at his level
        self.assertEqual(self.ev('NS2.Pace.killXpAt(23, -2, false)'), 80)       # a level off: the nearest level measured
        self.assertEqual(self.ev('NS2.Pace.killXpAt(22, -2, true)'), 80)        # an elite never measured: never more
        self.assertIsNone(self.ev('NS2.Pace.killXpAt(30, -2, false)'))          # nothing near: not known

    def test_the_other_pcs_measurements_count_and_its_own_never_twice(self):
        # QUEST-17i (11-24: "do what you think"): her PC reads his kills, turn-ins and level bars; time a kill stays hers
        self.lua.execute("""local P = NS2.Pace
            local mine = P.shareId()
            NS2.store:set('paceShared', 'theirpc000001', {v = 1, n = 12,
                q = {['3'] = {p = 300, b = 1000, n = 4}}, k = {['30|2|n'] = {x = 1000, k = 10}}, xm = {[30] = 50000}}, 'shared')
            NS2.store:set('paceShared', mine, {v = 1, n = 999, q = {['3'] = {p = 9999, b = 10000, n = 50}}, k = {}, xm = {}})
            P._kills, P._factors = nil, nil""")
        self.assertEqual(self.ev('#NS2.Pace.shared()'), 1)                       # its own record is not read back
        self.assertEqual(self.ev('NS2.Pace.killXpAt(30, 2, false)'), 100)         # nothing of its own at 30: theirs
        self.assertEqual(self.ev('NS2.Pace.killXpAt(22, -2, false)'), 80)         # its own still its own
        self.assertAlmostEqual(self.ev('NS2.Pace.factors()[3]'), 0.3)
        self.assertEqual(self.ev('NS2.Pace.levelXp(30)'), 50000)
        self.assertIsNone(self.ev('NS2.Pace.killXpAt(30, 2, false, true)'))      # partnered kills are never shared

    def test_this_pcs_summary_is_its_kills_alone_and_turn_ins(self):
        self.lua.execute("""local f = ArthasForever2DB.pace['Other-Realm'].fights
            f[#f + 1] = {lv = 22, x = 80, k = 2, g = 1, wp = 1, m = {'Murloc:20', 'Murloc:20'}}
            T_sum = NS2.Pace.ownSummary()""")
        self.assertEqual(self.ev("T_sum.k['22|-2|n'].k"), 6)                       # the partnered fight left out
        self.assertEqual(self.ev("T_sum.k['22|-2|n'].x"), 480)                     # rested taken out
        self.assertEqual(self.ev("T_sum.n"), 6)
        self.lua.execute("NS2.Pace.writeShared()")
        self.assertEqual(self.ev("NS2.store:get('paceShared', NS2.Pace.shareId()).n"), 6)
        self.assertEqual(self.ev("select(2, NS2.store:get('paceShared', NS2.Pace.shareId())).src"), 'live')

    def test_group_fights_are_kept_apart_and_partnered_ones_priced_on_their_own(self):
        # QUEST-13g ("do 3.", 11-24): a group's split kills never lower his alone numbers; with his partner, measured apart
        self.lua.execute("""local f = ArthasForever2DB.pace['Other-Realm'].fights
            for i = 1, 3 do f[#f + 1] = {lv = 22, x = 80, k = 2, g = 1, wp = 1, m = {'Murloc:20', 'Murloc:20'}} end
            f[#f + 1] = {lv = 22, x = 10, k = 2, g = 1, m = {'Murloc:20', 'Murloc:20'}}
            NS2.Pace._kills = nil""")
        self.assertEqual(self.ev('NS2.Pace.killXpAt(22, -2, false)'), 80)       # alone: as before
        self.assertEqual(self.ev('NS2.Pace.killXpAt(22, -2, false, true)'), 40) # with his partner: 240 over 6 kills
        self.lua.execute("table.remove(ArthasForever2DB.pace['Other-Realm'].fights); "
                         "table.remove(ArthasForever2DB.pace['Other-Realm'].fights); NS2.Pace._kills = nil")
        self.assertIsNone(self.ev('NS2.Pace.killXpAt(22, -2, false, true)'))    # 4 kills: not yet measured

    def test_a_quests_experience_counts_its_kills(self):
        self.lua.execute("""NS2.QData.candidates = function() return {{kind = 'monster', spots = {}, lvl = 20}} end
            NS2.Find.npcPlace = function() return nil end
            T_m, T_xp, _, T_k, T_q, T_kx = NS2.QuestRoute.estimate({id = 1, l = 20, x = 1000}, {map = 1429, x = 0.5, y = 0.5}, 22)""")
        self.assertEqual(self.ev('T_kx'), 8 * 80)
        self.assertEqual(self.ev('T_xp'), self.ev('T_q') + 640)

    def test_in_a_town_quest_work_outside_it_comes_after_its_errands(self):
        """QUEST-06k (11-24, Thelsamar: "reloaded and there is nothing todo")."""
        self.lua.execute("""T_plan2 = {stacks = {}, wants = {}, gold = {}, reminders = {
                {char = NS2.Game.charKey(), id = 'quest-pick:250', kind = 'quest-pickup', rule = 'QUEST-06b', where = 'field',
                 tier = 'must', text = 'Pick up A Dark Threat Looms', place = {name = 'Chief Engineer', map = 1432, x = 0.7, y = 0.4}},
                {char = NS2.Game.charKey(), id = 'quest:297', kind = 'quest-obj', rule = 'QUEST-06b', where = 'field', tier = 'must',
                 text = 'Collect Idols 0/8', townWait = true, place = {name = 'Idols', map = 1432, x = 0.3, y = 0.8}}}}
            T_d2 = function(a, b) if a and b and a.x and b.x then return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 3000 end end
            T_e2 = NS2.Errands.build(T_plan2, NS2.store:view(), {char = NS2.Game.charKey(), here = {map = 1432, x = 0.35, y = 0.47},
                dist = T_d2, town = 'Thelsamar'})""")
        kinds = self.ev("(function() local o = {} for _, r in ipairs(T_e2.rows) do if r.kind:find('^quest') then "
                        "o[#o + 1] = r.kind .. (r.ahead and '+ahead' or '') end end table.sort(o) return table.concat(o, ',') end)()")
        self.assertEqual(kinds, 'quest-obj+ahead,quest-pickup+ahead')
        self.assertEqual(self.ev('T_e2.nextCity or 0'), 0)

    def test_the_objective_he_works_on_keeps_the_lead_in_town_and_out(self):
        """QUEST-06i (11-24: the fishing traps, then "Turn in Camping 101" as he swam close to Goldshire)."""
        self.lua.execute("""T_plan = {stacks = {}, wants = {}, gold = {}, reminders = {
                {char = NS2.Game.charKey(), id = 'quest:1', kind = 'quest-obj', rule = 'QUEST-06b', where = 'field', tier = 'must',
                 text = 'Collect Half-Eaten Fish 3/7', townWait = true, place = {name = 'Fishing Trap', map = 1429, x = 0.5, y = 0.5}},
                {char = NS2.Game.charKey(), id = 'quest:2', kind = 'quest-turnin', rule = 'QUEST-06b', where = 'field', tier = 'must',
                 text = 'Turn in Camping 101', place = {name = 'Michelle Belle', map = 1429, x = 0.6, y = 0.6}}}}
            T_d = {['place:Fishing Trap'] = 200, ['place:Michelle Belle'] = 50}
            T_dist = function(a, b) if a and b and b.name then return T_d['place:' .. b.name] end
                if a and b and a.x and b.x then return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 1000 end end
            function T_first(opts)
                local o = {char = NS2.Game.charKey(), here = {map = 1429, x = 0.55, y = 0.55}, dist = T_dist, town = opts.town,
                    firstKeep = opts.keep}
                local e = NS2.Errands.build(T_plan, NS2.store:view(), o)
                local r = e.rows[1]
                return r and r.kind or 'none', e.nextCity or 0
            end""")
        # in town, not the one he works on: it waits for the field, and counts nowhere
        kind, nc = self.ev("T_first({town = 'Goldshire'})")
        self.assertEqual(kind, 'quest-turnin')
        self.assertEqual(nc, 0)
        # in town, the one he works on, 200 yd off: it stays first
        self.assertEqual(self.ev("(T_first({town = 'Goldshire', keep = 'place:Fishing Trap#now'}))"), 'quest-obj')   # kept out of town, then in it
        # out of town: the nearer turn-in never takes over while he is within 300 yd of it
        self.assertEqual(self.ev("(T_first({keep = 'place:Fishing Trap'}))"), 'quest-obj')
        # well away (400 yd): the nearest leads again
        self.lua.execute("T_d['place:Fishing Trap'] = 400")
        self.assertEqual(self.ev("(T_first({keep = 'place:Fishing Trap'}))"), 'quest-turnin')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class HearthTests(unittest.TestCase):
    """QUEST-24 (11-24: "where the best place to set my hearthstone is"; "3. yes"), ROUTE-12d (trips named by where)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1437; M.px, M.py = 0.1, 0.6; UnitLevel = function() return 22 end")      # Wetlands
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")
        # Shortest Path's times: 1 min on a map, 15 min out of Ironforge to Wetlands, 10 min back
        self.lua.execute("""NS2.Route.on = function() return true end
            NS2.Route.between = function(a, b)
                if a.map == b.map then return 60 end
                if a.map == 1455 and b.map == 1437 then return 900 end
                return 600
            end
            GetBindLocation = function() return 'Ironforge' end
            local me = NS2.Game.charKey()
            NS2.store:set('questRoute', me, {map = 1437, take = {{id = 1, title = 'Q', place = {map = 1437, x = 0.1, y = 0.6}}}})
            NS2.store:set('place', 'bank', {{map = 1455, x = 0.35, y = 0.6, zone = 'Ironforge', sub = 'The Commons'}})
            NS2.store:set('hearthBind', me, {name = 'Ironforge', place = {map = 1455, x = 0.2, y = 0.5}})""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_inn_that_saves_most_beats_his_own(self):
        self.assertEqual(self.ev('NS2.Hearth.weigh()'), 'done')
        hb = "(NS2.store:get('hearthBest', NS2.Game.charKey()))"
        self.assertEqual(self.ev(hb + '.best.place.map'), 1437)                 # an inn in Wetlands
        self.assertEqual(self.ev(hb + '.best.saves'), 14)                        # 15 min out, 1 min from the inn
        self.assertEqual(self.ev(hb + '.bindSaves'), 9)                          # Ironforge's: 10 min in, 1 min there
        self.assertEqual(self.ev(hb + '.gain'), 5)
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'hearth-bind' then return r end end end)()")
        self.assertIsNotNone(r)
        self.assertTrue(r['text'].startswith('Set your hearthstone at '))
        self.assertIn('(saves about 14 min a trip)', r['text'])

    def test_bound_there_already_nothing_to_gain(self):
        self.lua.execute("NS2.Hearth.weigh(); local b = (NS2.store:get('hearthBest', NS2.Game.charKey())).best; "
                         "NS2.store:set('hearthBind', NS2.Game.charKey(), {name = 'Ironforge', place = b.place}); NS2.Hearth.weigh()")
        self.assertEqual(self.ev("(NS2.store:get('hearthBest', NS2.Game.charKey())).gain"), 0)

    def test_times_not_answered_yet_wait(self):
        self.lua.execute("NS2.Route.between = function() return nil end")
        self.assertEqual(self.ev('NS2.Hearth.weigh()'), 'pending')

    def test_binding_records_where_he_stands(self):
        self.lua.execute("GetBindLocation = function() return 'Menethil Harbor' end; M.fire('HEARTHSTONE_BOUND')")
        self.assertEqual(self.ev("(NS2.store:get('hearthBind', NS2.Game.charKey())).name"), 'Menethil Harbor')
        self.assertEqual(self.ev("(NS2.store:get('hearthBind', NS2.Game.charKey())).place.map"), 1437)

    def test_send_debug_carries_the_hearth(self):
        self.lua.execute("NS2.Hearth.weigh(); R = NS2.Debug.collect('test')")
        self.assertEqual(self.ev('R.hearth.bind'), 'Ironforge')

    def test_a_trip_is_named_by_where_it_goes(self):
        """ROUTE-12d (11-24: "Quest in Wetlands: 9 quests, about 13,448 XP an hour" under Shortest Path's arrow)."""
        self.lua.execute("M.mapID = 1455; M.advance(0.5); "
                         "T_st = NS2.Route.stopOf({{kind = 'quest-go', title = 'Quest in Wetlands: 9 quests, about 13,448 XP an hour', "
                         "placeName = 'First Mate Fitzsimmons', place = {map = 1437, x = 0.109, y = 0.596}, stop = 'place:First Mate Fitzsimmons'}})")
        self.assertTrue(self.ev('T_st.title').startswith('First Mate Fitzsimmons · '))
        self.assertEqual(self.ev('T_st.tooltip'), 'Quest in Wetlands')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class LedgerTests(unittest.TestCase):
    """QUEST-01a (RestedXP off: the route keeps what its quests need), QUEST-17c (the story ledger)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_without_restedxp_the_route_keeps_what_its_quests_ask_for(self):
        # Westfall Stew (38) asks for Murloc Eyes (730); the route will pick it up; one sits in his bags
        self.lua.execute("""RXP = nil
            NS2.store:set('questRoute', NS2.Game.charKey(), {take = {{id = 38, title = 'Westfall Stew'}}})
            NS2.Planner.holdings = function() return {{place = 'bags', item = '730', count = 2}, {place = 'bags', item = '2589'}} end
            NS2.Hold.readGuide()""")
        g = "(NS2.store:get('guideItems', NS2.Game.charKey()))"
        self.assertTrue(self.ev(g + "['730'].route"))
        self.assertIn('Westfall Stew', self.ev(g + "['730'].guide"))
        self.assertIsNone(self.ev(g + "['2589']"))

    def test_a_story_anyone_finished_counts_and_an_outgrown_one_is_left_for_the_next(self):
        self.lua.execute("""NS2.QData.allStories = function() return {
                {zone = 12, finale = 9001, steps = {1, 9001}}, {zone = 12, finale = 9002, steps = {2, 9002}},
                {zone = 40, finale = 9003, steps = {3, 9003}}} end
            local quest = NS2.QData.quest
            NS2.QData.quest = function(id)
                if id == 9001 or id == 9002 then return {id = id, n = 'Finale ' .. id, l = 10} end
                if id == 9003 then return {id = id, n = 'Finale 9003', l = 30} end
                return quest(id) end
            ArthasForever2DB.questsDone = {['Other-Realm'] = {ids = {9001}}}
            T_l = NS2.QuestsDone.ledger(22, 5)""")
        self.assertEqual(self.ev('T_l.finished'), 1)
        self.assertEqual(self.ev('T_l.total'), 3)
        self.assertEqual(self.ev('#T_l.left'), 1)                                 # 9002: outgrown, nobody finished it
        self.assertEqual(self.ev('T_l.left[1].finale'), 'Finale 9002')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class SessionTests(unittest.TestCase):
    """QUEST-12a (sessions), QUEST-12b (who to play next), QUEST-12c (rested kills)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 6 end")   # Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_a_session_keeps_what_fits_and_ends_at_an_inn(self):
        self.lua.execute('RT0 = NS2.QuestRoute.compute()')
        full = self.ev('#RT0.take')
        self.assertGreater(full, 1)
        self.lua.execute("NS2.QuestRoute.startSession(10); RT = NS2.QuestRoute.compute()")
        self.assertLess(self.ev('#RT.take'), full)
        total = self.ev("(function() local m = 0 for _, t in ipairs(RT.take) do m = m + t.mins end return m end)()")
        self.assertLessEqual(total + self.ev('RT.session.innMin'), 10.5)
        self.assertTrue(self.ev("(function() for _, s in ipairs(RT.skip) do if s.why:find('^past your session') then return true end end "
                                "return false end)()"))
        self.assertIsNotNone(self.ev('RT.session.inn.name'))
        # the time is up: the end row
        self.lua.execute("local s = NS2.store:get('questSession', NS2.Game.charKey()); "
                         "NS2.store:set('questSession', NS2.Game.charKey(), {start = s.start - 3600, minutes = 10}); "
                         "RT = NS2.QuestRoute.compute()")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'session-end' then return r end end end)()")
        self.assertIsNotNone(r)
        self.assertTrue(r['text'].startswith('End your session at '))
        self.lua.execute("NS2.QuestRoute.startSession(nil); RT = NS2.QuestRoute.compute()")
        self.assertIsNone(self.ev('RT.session'))

    def test_who_to_play_next_by_rested_pool_with_the_growth_measured(self):
        self.lua.execute("""ArthasForever2DB.rested = {
                ['Alt-Realm'] = {pool = 500, bar = 1000, level = 20, resting = true, at = NS2.Game.now() - 7200},
                ['Other-Realm'] = {pool = 900, bar = 1000, level = 30, resting = false, at = NS2.Game.now() - 7200}}
            ArthasForever2DB.restedRates = {inn = {0.25}}
            ArthasForever2DB.restedMax = 1.5""")
        rows = self.ev("(function() local o = {} for _, e in ipairs(NS2.Rested.list()) do o[#o + 1] = e.char .. '=' .. "
                       "string.format('%.2f', e.share) end return table.concat(o, ',') end)()")
        self.assertEqual(rows, 'Alt-Realm=1.00,Other-Realm=0.90')                 # 0.5 + 0.25 an hour x 2 h; out not measured

    def test_the_growth_since_logout_is_measured_at_login(self):
        self.lua.execute("""UnitXPMax = function() return 1000 end; GetXPExhaustion = function() return 300 end
            ArthasForever2DB.rested = {[NS2.Game.charKey()] = {pool = 100, bar = 1000, level = 6, resting = true,
                at = NS2.Game.now() - 3600 * 4}}
            T_rate = NS2.Rested.measure()""")
        self.assertAlmostEqual(self.ev('T_rate'), 0.05)                           # 0.2 of a bar in 4 hours
        self.assertAlmostEqual(self.ev('NS2.Rested.rate(true)'), 0.05)

    def test_while_rested_kills_count_their_rested_share(self):
        self.lua.execute("""ArthasForever2DB.pace = {['Other-Realm'] = {fights = {
                {lv = 6, x = 200, k = 2, rb = 100, m = {'Kobold:5', 'Kobold:5'}},
                {lv = 6, x = 200, k = 2, rb = 100, m = {'Kobold:5', 'Kobold:5'}},
                {lv = 6, x = 200, k = 2, rb = 100, m = {'Kobold:5', 'Kobold:5'}}}, quests = {}}}
            NS2.Pace._kills = nil""")
        self.assertEqual(self.ev('NS2.Pace.restedFactor()'), 2)
        self.lua.execute("GetXPExhaustion = function() return 5000 end; RT = NS2.QuestRoute.compute()")
        self.assertTrue(self.ev("(function() for _, t in ipairs(RT.take) do if (t.rested or 0) > 0 and t.rested == t.kxp then "
                                "return true end end return false end)()"))
        self.lua.execute("GetXPExhaustion = function() return 10 end; RT = NS2.QuestRoute.compute()")
        self.assertFalse(self.ev("(function() for _, t in ipairs(RT.take) do if (t.rested or 0) > 10 then return true end end "
                                 "return false end)()"))                         # never past his pool


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class BandTests(unittest.TestCase):
    """11-24: "my quest log is full and addon is unaware of it"; "at most i would do is 5 levels below where i am"; "i want
    to do MY level quests or lower"; Shortest Path "going into the hills" to a quest giver on the road."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1437; M.px, M.py = 0.5, 0.4; UnitLevel = function() return 22 end")      # Wetlands
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_route_picks_from_five_under_to_his_own_level(self):
        """QUEST-07c (was: 10 under, no top); a dungeon's quests apart."""
        self.lua.execute('RT = NS2.QuestRoute.compute()')
        bad = self.ev("(function() local o = {} for _, t in ipairs(RT.take) do local d = NS2.QData.dungeonOf(t.id) "
                      "if not d and ((t.lvl or 22) > 22 or 22 - (t.lvl or 22) > 5) then o[#o + 1] = t.title .. ' ' .. tostring(t.lvl) end "
                      "end return table.concat(o, ', ') end)()")
        self.assertEqual(bad, '')

    def test_a_full_log_greys_the_pickups_and_the_drops_lead(self):
        """QUEST-15c."""
        self.lua.execute("""NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 1, title = 'A', objs = {}}, {id = 399, title = 'Humble Beginnings', objs = {}}}})
            NS2.store:set('questRoute', NS2.Game.charKey(), {map = 1437, level = 22, logCount = 40, logMax = 40,
                take = {{id = 276, title = 'Tramping Paws', giver = 'Rethiel', npc = 1071, why = 'story step', xp = 100, mins = 5,
                    place = {map = 1437, x = 0.56, y = 0.4}}},
                drop = {{id = 399, title = 'Humble Beginnings', why = 'room in your log for Tramping Paws'}}})""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        pick = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.kind == 'quest-pickup' then return r end end end)()")
        drop = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.kind == 'quest-abandon' then return r end end end)()")
        self.assertEqual(pick['grey'], 'Your quest log is full (40/40): let one go first')
        self.assertEqual(drop['tier'], 'must')

    def test_a_quest_in_his_log_over_his_level_waits(self):
        """QUEST-06j."""
        self.lua.execute("""M.mapID = 1429; M.px, M.py = 0.47, 0.39
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {{id = 7, title = 'Kobold Camp Cleanup', level = 26,
                objs = {{kind = 'monster', name = 'Kobold Vermin slain', have = 4, need = 10}}}}})""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.kind == 'quest-obj' then return r end end end)()")
        self.assertEqual(r['grey'], 'Level 26: it waits until you are 26')

    def test_a_quest_givers_stop_names_its_npc(self):
        """ROUTE-12e."""
        self.lua.execute("T_st = NS2.Route.stopOf({{kind = 'quest-pickup', title = 'Pick up Tramping Paws', placeName = 'Rethiel', "
                         "place = {map = 1437, x = 0.56, y = 0.4}, stop = 'place:Rethiel', steps = {{giverNpc = 1071}}}})")
        self.assertEqual(self.ev('T_st.npc'), 1071)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TravelTests(unittest.TestCase):
    """ROUTE-16a (flight points read right), ROUTE-17 (flights taken), QUEST-20a (the tracked quest), QUEST-20b (the
    sweep), ROUTE-14d (the innkeeper's mark)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1437; M.px, M.py = 0.1, 0.6; UnitLevel = function() return 22 end")      # Wetlands
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_a_distant_flight_point_is_not_learned(self):
        """ROUTE-16a (11-24: his record held Everlook at level 22)."""
        self.lua.execute("""NS2.store:set('flights', NS2.Game.charKey(), {known = {['Everlook, Winterspring'] = true}})  -- the old way
            local nodes = {{'Ironforge, Dun Morogh', 'CURRENT'}, {'Thelsamar, Loch Modan', 'REACHABLE'},
                {'Menethil Harbor, Wetlands', 'DISTANT'}}
            NumTaxiNodes = function() return #nodes end
            TaxiNodeName = function(i) return nodes[i][1] end
            TaxiNodeGetType = function(i) return nodes[i][2] end
            NS2.Readers.npc = function() return 1573 end
            NS2.Find.readTaxi()""")
        f = "(NS2.store:get('flights', NS2.Game.charKey()))"
        self.assertTrue(self.ev(f + ".known['Thelsamar, Loch Modan']"))
        self.assertTrue(self.ev(f + ".known['Ironforge, Dun Morogh']"))
        self.assertIsNone(self.ev(f + ".known['Menethil Harbor, Wetlands']"))
        self.assertIsNone(self.ev(f + ".known['Everlook, Winterspring']"))          # the old record is not trusted
        self.assertEqual(self.ev(f + ".v"), 2)

    def test_at_a_flight_master_our_trips_flight_is_taken(self):
        """ROUTE-17 (11-24: "can you automatically take flight paths you recommend?")."""
        self.lua.execute("""T_taken = nil
            NS2.Route.state.follow = true; NS2.Route.ours = function() return true end
            NS2.Route.call = NS2.Route.call
            ShortestPathForever = {API = {version = 3, Journey = function() return {owner = 'ArthasForever2', legs = {
                {mode = 'flight', text = 'Fly to Thelsamar', to = {map = 1432, x = 0.338, y = 0.508}}}} end}}
            GetTaxiMapID = function() return 1432 end
            C_TaxiMap = {GetAllTaxiNodes = function() return {
                {slotIndex = 1, name = 'Ironforge', position = {x = 0.1, y = 0.1}},
                {slotIndex = 2, name = 'Thelsamar', position = {x = 0.338, y = 0.508}}} end}
            TaxiNodeGetType = function(i) return i == 2 and 'REACHABLE' or 'CURRENT' end
            TaxiNodeName = function(i) return i == 2 and 'Thelsamar, Loch Modan' or 'Ironforge' end
            TakeTaxiNode = function(i) T_taken = i end
            NS2.Arrow.locate = function(p) return {map = p.map, x = p.x, y = p.y, wx = p.x * 1000, wy = p.y * 1000, continent = 0} end""")
        self.lua.execute('NS2.Route.takeFlight()')
        self.assertEqual(self.ev('T_taken'), 2)
        self.lua.execute("T_taken = nil; IsShiftKeyDown = function() return true end; NS2.Route.takeFlight()")
        self.assertIsNone(self.ev('T_taken'))                                        # Shift: his choice
        self.lua.execute("IsShiftKeyDown = function() return false end; NS2.Game.gamepadUI = function() return true end; "
                         "NS2.Route.takeFlight()")
        self.assertIsNone(self.ev('T_taken'))                                        # OTHER-14f

    def test_a_giver_never_seen_at_its_spot_is_marked_not_here_and_twice_until_seen(self):
        """QUEST-22a (11-24: his partner sent to Alonso twice: "Quest giver not here" for the 2nd time); QUEST-22c (11-27:
        "i keep telling you they aren't here and you keep sending me"): a day, then until seen."""
        self.lua.execute("""local h = NS2.Pos.read()
            T_row = {kind = 'quest-pickup', title = "Pick up Dragonslayer's Helm · Alonso", placeName = 'Alonso',
                place = {map = h.map, x = h.x, y = h.y}, steps = {{quest = 78132, giverNpc = 210995}}}
            NS2.Companion.state.following = T_row
            NS2.Companion.steadyRow = function() return T_row end
            NS2.Plates.units = {nameplate1 = {}}
            UnitGUID = function(u) if u == 'nameplate1' then return 'Creature-0-1-0-1-3962-0000' end end
            M.printed = {}""")
        for _ in range(12):
            self.lua.execute('M.advance(1); NS2.QuestNotes.absentTick()')
        self.assertTrue(self.ev('NS2.QuestNotes.isNotHere(210995)'))
        self.assertEqual(self.ev("NS2.store:get('notHere', 210995).keep"), 86400)        # QUEST-22c: a day
        self.assertIn('Alonso is not here', self.ev("table.concat(M.printed, '|')"))
        self.lua.execute("local t = GetServerTime(); GetServerTime = function() return t + 90000 end")
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(210995)'))                   # the day is over
        for _ in range(12):
            self.lua.execute('M.advance(1); NS2.QuestNotes.absentTick()')
        self.assertEqual(self.ev("NS2.store:get('notHere', 210995).n"), 2)              # missing twice
        self.assertTrue(self.ev('NS2.QuestNotes.isNotHere(210995, NS2.Game.now() + 30 * 86400)'))   # until seen

    def test_a_giver_whose_nameplate_shows_is_never_marked(self):
        self.lua.execute("""local h = NS2.Pos.read()
            T_row = {kind = 'quest-pickup', title = 'Pick up X', placeName = 'Alonso',
                place = {map = h.map, x = h.x, y = h.y}, steps = {{quest = 78132, giverNpc = 210995}}}
            NS2.Companion.state.following = T_row
            NS2.Companion.steadyRow = function() return T_row end
            NS2.Plates.units = {nameplate1 = {}}
            UnitGUID = function(u) if u == 'nameplate1' then return 'Creature-0-1-0-1-210995-0000' end end""")
        for _ in range(12):
            self.lua.execute('M.advance(1); NS2.QuestNotes.absentTick()')
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(210995)'))
        self.lua.execute("NS2.Plates.units = {}")                                         # no nameplates at all: no verdict
        for _ in range(12):
            self.lua.execute('M.advance(1); NS2.QuestNotes.absentTick()')
        self.assertFalse(self.ev('NS2.QuestNotes.isNotHere(210995)'))

    def test_the_next_step_offered_the_moment_after_a_turn_in_is_taken(self):
        """QUEST-06m (11-24: "i think its trying to accept them too fast")."""
        self.lua.execute("""local QD = NS2.QData
            T_next = nil
            for id = 1, 3000 do local q = QD.quest(id); if q and q.p1 and #q.p1 == 1 and not T_next then T_next, T_prev = id, q.p1[1] end end
            NS2.QuestsDone.done = function() return false end
            NS2.QuestsDone.set = function() return {} end                  -- the game's list has not caught up
            M.fire('QUEST_TURNED_IN', T_prev, 0, 0)""")
        self.assertTrue(self.ev('NS2.QuestTalk.followUp(T_next)'))

    def test_the_trip_takes_the_picks_that_reach_the_next_level_and_no_more(self):
        """QUEST-26 (11-24: "i think we should 'quest until the next level'")."""
        self.lua.execute("""UnitXP = function() return 1000 end; UnitXPMax = function() return 2000 end
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {}})
            NS2.QuestRoute.partnered = function() return false end
            T_take = {{id = 1, why = 'worth it', rate = 300, xp = 600}, {id = 2, why = 'worth it', rate = 200, xp = 600},
                {id = 3, why = 'worth it', rate = 100, xp = 600}, {id = 4, why = 'dungeon quest: The Deadmines', rate = 50, xp = 900}}
            T_skip = {}
            T_trip = NS2.QuestRoute.levelTrip(T_take, T_skip, 22, NS2.Pos.read())""")
        self.assertEqual(self.ev('#T_take'), 3)                                     # 600 + 600 cover the 1000; the dungeon's stays
        self.assertEqual(self.ev('T_skip[1].id'), 3)
        self.assertIn('for your next level', self.ev('T_skip[1].why'))
        self.assertEqual(self.ev('T_trip.need'), 1000)
        self.assertEqual(self.ev('T_trip.level'), 23)
        self.lua.execute("NS2.QuestRoute.partnered = function() return true end; T_take = {{id = 1, why = 'worth it', xp = 9}}; "
                         "T_trip = NS2.QuestRoute.levelTrip(T_take, {}, 22, NS2.Pos.read())")
        self.assertIsNone(self.ev('T_trip'))                                         # QUEST-26b: together, never cut

    def test_a_quest_given_where_the_trip_goes_anyway_is_never_left_for_the_next_level(self):
        # QUEST-26j (11-26: "had me run all the way back to pick up a quest i could have picked up when i was just here")
        self.lua.execute("""UnitXP = function() return 1000 end; UnitXPMax = function() return 2000 end
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {}})
            NS2.QuestRoute.partnered = function() return false end
            local h = NS2.Pos.read()
            NS2.QuestRoute.atHub = function(place, spots) return place and place.hub == true end
            T_take = {{id = 1, why = 'worth it', rate = 300, xp = 600, place = {map = h.map, x = 0.1, y = 0.1}},
                {id = 2, why = 'worth it', rate = 200, xp = 600, place = {map = h.map, x = 0.2, y = 0.2}},
                {id = 3, why = 'worth it', rate = 100, xp = 600, place = {map = h.map, x = 0.5, y = 0.5, hub = true}}}
            T_skip = {}
            NS2.QuestRoute.levelTrip(T_take, T_skip, 22, h)""")
        self.assertEqual(self.ev('#T_take'), 3)                                       # its giver at the trip's spot: taken
        self.assertEqual(self.ev('#T_skip'), 0)
        # QUEST-26k (11-27: "2. yes"): a pickup only, its work saved for the next trip
        self.assertTrue(self.ev('T_take[3].why:find("picked up on the way", 1, true) ~= nil'))
        self.assertTrue(self.ev('T_take[3].pickOnly'))
        self.assertEqual(self.ev("NS2.store:get('questLater', NS2.Game.charKey())[3]"), 23)     # saved for the level-23 trip
        self.assertTrue(self.ev('NS2.QuestRoute.laterFor(23)[3]'))
        self.assertIsNone(self.ev('NS2.QuestRoute.laterFor(24)[3]'))                  # another trip: over
        # its kills out of the loop: the order keeps its pickup alone
        self.lua.execute("""T_tour = {nodes = {{pt = {}}, {q = 3, kind = 'pick', pt = {}}, {q = 3, kind = 'obj', pt = {}},
            {q = 3, kind = 'turn', pt = {}}, {q = 1, kind = 'obj', pt = {}}}}
            T_order = NS2.QuestTour.order(T_tour, {[3] = 'pick', [1] = true})""")
        self.assertEqual(self.ev("T_order['pick:3']"), 1)
        self.assertIsNone(self.ev("T_order['obj:3']"))
        self.assertEqual(self.ev("T_order['obj:1']"), 2)
        # once in his log, its rows wait: greyed while the trip it was saved from is the one weighed
        self.lua.execute("""local k = NS2.Game.charKey()
            NS2.store:set('questRoute', k, {trip = {level = 23}})
            T_ctx = NS2.Rules.context(NS2.store:view(), k, k, {id = 'x'}, {holdingsOf = function() return {} end})""")
        self.assertTrue(self.ev('NS2.QuestRows.savedForNextTrip(T_ctx, 3)'))
        self.assertFalse(self.ev('NS2.QuestRows.savedForNextTrip(T_ctx, 1)'))
        self.lua.execute("NS2.store:set('questRoute', NS2.Game.charKey(), {trip = {level = 24}}); "
                         "T_ctx = NS2.Rules.context(NS2.store:view(), NS2.Game.charKey(), NS2.Game.charKey(), {id = 'x'}, "
                         "{holdingsOf = function() return {} end})")
        self.assertFalse(self.ev('NS2.QuestRows.savedForNextTrip(T_ctx, 3)'))           # he reached it: the work is back

    def test_the_weighing_is_kept_only_when_what_it_decides_changes(self):
        # QUEST-07n (11-26: "have you been checking our own stutter logs")
        sig = ("NS2.QuestRoute.decisionSig({map = 1, level = 17, take = {{id = 5, why = 'worth it', rate = %d, mins = 3}}, "
               "skip = {}, order = {['pick:5'] = 1}})")
        self.assertEqual(self.ev(sig % 300), self.ev(sig % 410))                      # a rate alone: no change
        other = ("NS2.QuestRoute.decisionSig({map = 1, level = 17, take = {{id = 6, why = 'worth it', rate = 300}}, "
                 "skip = {}, order = {['pick:6'] = 1}})")
        self.assertNotEqual(self.ev(sig % 300), self.ev(other))

    def test_a_spell_level_asks_and_his_answer_sends_him_back_until_he_is_there(self):
        """QUEST-26a, QUEST-26i (11-25: "i've changed my mind on the madatory level for spells")."""
        self.lua.execute("""NS2.QuestRoute.partnered = function() return false end
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {}})
            M.fire('PLAYER_LEVEL_UP', 23)
            T_ding = NS2.store:get('questTrip', NS2.Game.charKey())
            -- QUEST-26i: spells due at 23 (the plan built after the level says so): asked, not sent; his answer sends him
            NS2.QuestRoute.needsTown = function() return {} end
            T_plan0 = NS2.plan; NS2.plan = {reminders = {{id = 'train-class', level = 23}}}
            local q = NS2.store:get('questTrip', NS2.Game.charKey()); q.ding.at = 0; NS2.store:set('questTrip', NS2.Game.charKey(), q)
            NS2.QuestRoute.backTick()
            T_asked = NS2.store:get('questTrip', NS2.Game.charKey())
            T_text = NS2.Choice.widgets.text:GetText()
            NS2.Choice.answer(2)
            T_back = NS2.store:get('questTrip', NS2.Game.charKey())
            NS2.plan = T_plan0
            NS2.QuestRoute.backTarget = function() end                     -- the city as set here (no trainers in the test)
            local h = NS2.Pos.read()
            NS2.store:set('questTrip', NS2.Game.charKey(), {back = {level = 23, at = 1,
                target = {name = 'Stormwind City', map = h.map, x = h.x, y = h.y, train = true}}})
            T_plan = NS2.Sched.buildNow()
            T_r = nil
            for _, r in ipairs(T_plan.reminders) do if r.id == 'level-back' then T_r = r end end""")
        self.assertEqual(self.ev('T_ding.ding.level'), 23)                           # the level up is weighed
        self.assertIsNotNone(self.ev('T_asked.ask'))                                 # QUEST-26i: spells due, only asked
        self.assertIsNone(self.ev('T_asked.back'))
        self.assertIn('New spells to train at level 23', self.ev('T_text'))
        self.assertEqual(self.ev('T_back.back.level'), 23)                           # Head to town: back
        self.assertEqual(self.ev('T_r.text'), 'Back to town: Stormwind City · train your level 23 spells')
        self.assertEqual(self.ev('T_r.tier'), 'must')
        self.assertEqual(self.ev('T_r.kind'), 'quest-go')
        self.lua.execute("NS2.errands = {inTown = true, rows = {{n = 1, title = 'Repair'}}}; M.printed = {}; "
                         "NS2.QuestRoute.backTick()")
        self.assertEqual(self.ev("NS2.store:get('questTrip', NS2.Game.charKey()).town.level"), 23)   # QUEST-26c: the town first
        self.assertIn('Back in Stormwind City', self.ev("table.concat(M.printed, '|')"))
        self.lua.execute("NS2.QuestRoute.backTick()")
        self.assertIsNotNone(self.ev("NS2.store:get('questTrip', NS2.Game.charKey())"))   # a stop left: still the town
        self.lua.execute("NS2.errands = {inTown = true, rows = {{n = 1, title = 'Repair', grey = 'done'}}}; NS2.QuestRoute.backTick()")
        self.assertIsNone(self.ev("NS2.store:get('questTrip', NS2.Game.charKey())"))      # done: out to quest
        self.assertIn('Town errands done', self.ev("table.concat(M.printed, '|')"))

    def ding(self, level, reminders='{}'):
        self.lua.execute(f"""NS2.QuestRoute.partnered = function() return false end
            NS2.store:set('quests', NS2.Game.charKey(), {{quests = {{}}}})
            M.fire('PLAYER_LEVEL_UP', {level})
            T_plan0 = NS2.plan; NS2.plan = {{reminders = {reminders}}}
            local q = NS2.store:get('questTrip', NS2.Game.charKey()); q.ding.at = 0; NS2.store:set('questTrip', NS2.Game.charKey(), q)
            NS2.QuestRoute.backTick()
            NS2.plan = T_plan0""")

    def test_a_level_without_spells_asks_once_and_no_answer_keeps_him_questing(self):
        # QUEST-26d, QUEST-26h (11-25: "for non spell learning levels, can you just ask me")
        self.lua.execute("NS2.QuestRoute.needsTown = function() return {} end")
        self.ding(15)
        self.assertTrue(self.ev('NS2.Choice.shown()'))
        self.assertIn('Nothing to train at level 15', self.ev('NS2.Choice.widgets.text:GetText()'))
        self.lua.execute('NS2.Choice.answer(1)')                                     # Keep questing (also the timeout's)
        self.assertIsNone(self.ev("NS2.store:get('questTrip', NS2.Game.charKey())"))
        self.ding(15)
        self.lua.execute('NS2.Choice.answer(2)')                                     # Head to town
        self.assertEqual(self.ev("NS2.store:get('questTrip', NS2.Game.charKey()).back.why"), 'your choice')

    def test_a_real_need_sends_him_back_after_any_level(self):
        # QUEST-26f
        self.lua.execute("""NS2.store:set('equipped', NS2.Game.charKey(), {[5] = {dur = 10, durMax = 100}})
            NS2.planView = NS2.store:view()""")
        self.ding(15)
        self.assertEqual(self.ev("NS2.store:get('questTrip', NS2.Game.charKey()).back.why"), 'gear at 10%')
        self.assertFalse(self.ev('NS2.Choice.shown()'))

    def test_done_questing_goes_to_town_then_waits_until_pressed_again(self):
        # QUEST-26e (11-25: "Done Questing")
        self.lua.execute("""NS2.QuestRoute.partnered = function() return false end
            NS2.QuestRoute.doneQuesting()
            T_d = NS2.store:get('questTrip', NS2.Game.charKey())
            local h = NS2.Pos.read()
            T_d.back.target = {name = 'Stormwind City', map = h.map, x = h.x, y = h.y}
            NS2.store:set('questTrip', NS2.Game.charKey(), T_d)
            NS2.errands = {inTown = true, rows = {{n = 1, title = 'Repair', grey = 'done'}}}
            NS2.QuestRoute.backTick(); NS2.QuestRoute.backTick()""")
        self.assertTrue(self.ev('T_d.back.done'))
        self.assertEqual(self.ev('NS2.QuestRoute.doneState()'), 'rest')            # town done: resting
        self.assertFalse(self.ev('NS2.QuestRoute.doneQuesting()'))                   # pressed again: out questing
        self.assertIsNone(self.ev("NS2.store:get('questTrip', NS2.Game.charKey())"))

    def test_the_login_summary_says_who_to_play_and_where_each_one_stands(self):
        """UI-53 (11-25: "when i log in i'd like a pop up window summary of my characters")."""
        self.lua.execute("""local s, me = NS2.store, NS2.Game.charKey()
            T_other = 'Corwin Tidwell-' .. (me:match('%-(.+)$') or 'R')
            s:set('identity', T_other, {name = 'Corwin Tidwell', level = 26})
            s:set('where', T_other, {zone = 'Stormwind City', sub = 'Trade District'})
            s:set('skills', T_other, {Blacksmithing = {rank = 87, max = 150}, Mining = {rank = 130, max = 150}})
            ArthasForever2DB.summary = {[T_other] = {top = {'Make 3 Heavy Copper Maul'}, level = 26, xp = 9100, xpMax = 36400}}
            ArthasForever2DB.rested = {[T_other] = {pool = 60000, bar = 36400, level = 26, resting = true, at = NS2.Game.now() - 60}}
            ArthasForever2DB.restedMax = 0.37
            UnitXP = function() return 1000 end; UnitXPMax = function() return 2000 end
            GetXPExhaustion = function() return 0 end
            NS2.Pace.levelXp = function(l) return 2000 + l end
            s:set('questNext', me, {here = 6000})
            T_d = NS2.Summary.data()
            T_ok = NS2.Summary.show()""")
        self.assertTrue(self.ev('T_ok'))
        self.assertIn('Rested full: Corwin Tidwell', self.ev("(function() local o = {} for _, l in ipairs(NS2.Summary.shown) do "
                                                           "o[#o + 1] = l.text end return table.concat(o, '|') end)()"))
        self.assertEqual(self.ev("T_d.recs[1].text"), 'Level next: Corwin Tidwell · rested full')   # full: wasting it
        tidwell = "(function() for _, e in ipairs(T_d.chars) do if e.name == 'Corwin Tidwell' then return e end end end)()"
        self.assertTrue(self.ev(tidwell + ".full"))                                     # 1.6 bars as kept: 1.5 is full
        a, b = self.ev("NS2.Summary.lines(" + tidwell + ")")
        self.assertIn('Stormwind City · Trade District', a)
        self.assertIn('Blacksmithing 87/150', b)
        self.assertIn('Working on: Make 3 Heavy Copper Maul', b)
        self.assertIn('25 reached', b)
        me = "(function() for _, e in ipairs(T_d.chars) do if e.me then return e end end end)()"
        self.assertEqual(self.ev(me + ".to.levels"), 25 - self.ev("UnitLevel('player')"))
        self.assertIsNotNone(self.ev(me + ".to.hours"))

    def test_the_summary_puts_the_push_on_top_with_who_mails_it_what(self):
        """UI-53a (11-25: "i don't even know WHO is pushing to 150 and in WHAT profession")."""
        self.lua.execute("""local s, me = NS2.store, NS2.Game.charKey()
            local realm = me:match('%-(.+)$') or 'R'
            T_push, T_help = 'Corwin Ashgrove-' .. realm, 'Corwin Idlewood-' .. realm
            s:set('identity', T_push, {name = 'Corwin Ashgrove', level = 25, class = 'SHAMAN'})
            s:set('identity', T_help, {name = 'Corwin Idlewood', level = 25, class = 'DRUID'})
            ArthasForever2DB.summary = {[T_push] = {top = {"The 150 push: Corwin Tidwell's Blacksmithing 110 to 150", 'Make 5 Elixir'}}}
            NS2.plan = {reminders = {}, wants = {{char = T_push, items = {2447}, sources = {{kind = 'mail', from = T_help, count = 20, item = 2447}}}},
                gold = {{from = T_help, to = T_push, amount = 12000}},
                push = {char = T_push, cost = 1752, gather = 900, crafts = {{prof = 'Enchanting', skill = 93, cost = 800},
                    {prof = 'Alchemy', skill = 70, cost = 952}}}}
            T_d = NS2.Summary.data()
            T_ok = NS2.Summary.show()
            T_txt = (function() local o = {} for _, l in ipairs(NS2.Summary.shown) do o[#o + 1] = l.text end return table.concat(o, '|') end)()""")
        self.assertTrue(self.ev('T_ok'))
        txt = self.ev('T_txt')
        self.assertIn('THE 150 PUSH|Corwin Ashgrove', txt)
        self.assertIn('Alchemy|70 / 150', txt)                                    # the lowest first
        self.assertIn('Corwin Idlewood: 1g 20s (log into Corwin Idlewood to mail it)', txt)
        self.assertIn('Pushing to 150', txt)
        self.assertIn('Mails Corwin Ashgrove 1g 20s, 20 ', txt)
        self.assertIn('When it left: Make 5 Elixir', txt)                         # the old push line left out
        self.assertNotIn("Tidwell's Blacksmithing", txt)

    def test_rested_and_experience_are_kept_while_he_plays(self):
        """QUEST-12e (11-25: "i've logged into Bumblewit multiple times and i still don't have a rested experience number")."""
        self.lua.execute("""GetXPExhaustion = function() return 900 end; UnitXP = function() return 500 end
            UnitXPMax = function() return 3000 end
            ArthasForever2DB.rested = {}; ArthasForever2DB.summary = {}
            NS2.Rested.live = true; M.fire('PLAYER_UPDATE_RESTING'); NS2.Summary.keep()
            UnitXPMax = function() return 0 end; GetXPExhaustion = function() return nil end   -- the game at logout
            M.fire('PLAYER_LOGOUT')""")
        self.assertEqual(self.ev("ArthasForever2DB.rested[NS2.Game.charKey()].pool"), 900)
        self.assertEqual(self.ev("ArthasForever2DB.summary[NS2.Game.charKey()].xpMax"), 3000)

    def test_auto_turn_in_and_auto_accept_each_switch_off(self):
        """QUEST-06n (11-25: "auto turn in and auto accept both each have an on/off switch")."""
        self.lua.execute("""T_calls = {}
            IsShiftKeyDown = function() return false end; NS2.Game.gamepadUI = function() return false end
            IsQuestCompletable = function() return true end
            CompleteQuest = function() T_calls[#T_calls + 1] = 'complete' end
            AcceptQuest = function() T_calls[#T_calls + 1] = 'accept' end
            GetQuestID = function() return 4242 end
            NS2.QuestTalk.onList = function() return true end""")
        self.assertTrue(self.ev("NS2.SettingsPage.autoTurnIn()"))
        self.assertTrue(self.ev("NS2.SettingsPage.autoAccept()"))
        self.assertEqual(self.ev("NS2.QuestTalk.progress()"), 'completed')
        self.assertEqual(self.ev("NS2.QuestTalk.detail()"), 'accepted')
        self.assertFalse(self.ev("NS2.SettingsPage.toggleAutoTurnIn()"))              # off
        self.assertIsNone(self.ev("(NS2.QuestTalk.progress())"))
        self.assertEqual(self.ev("NS2.QuestTalk.detail()"), 'accepted')               # the other still on
        self.assertFalse(self.ev("NS2.SettingsPage.toggleAutoAccept()"))
        self.assertIsNone(self.ev("(NS2.QuestTalk.detail())"))
        self.assertEqual(self.ev("NS2.SettingsPage.autoAcceptText()"), 'Auto accept: off (you take them)')
        self.assertTrue(self.ev("NS2.SettingsPage.toggleAutoTurnIn()"))               # back on
        self.assertEqual(self.ev("NS2.QuestTalk.progress()"), 'completed')

    def test_auto_flight_can_be_switched_off_in_the_settings(self):
        """ROUTE-17a (11-24: "a way to turn off auto flight somewhere in the settings")."""
        self.test_at_a_flight_master_our_trips_flight_is_taken()               # on at first
        self.lua.execute("T_taken = nil; IsShiftKeyDown = function() return false end; "
                         "NS2.Game.gamepadUI = function() return false end")
        self.assertTrue(self.ev("NS2.SettingsPage.autoFlight()"))
        self.assertFalse(self.ev("NS2.SettingsPage.toggleAutoFlight()"))
        self.assertEqual(self.ev("NS2.SettingsPage.autoFlightText()"), 'Flights on your trips: you pick them on the flight map')
        self.lua.execute("NS2.Route.takeFlight()")
        self.assertIsNone(self.ev('T_taken'))
        self.assertTrue(self.ev("NS2.SettingsPage.toggleAutoFlight()"))
        self.lua.execute("NS2.Route.takeFlight()")
        self.assertEqual(self.ev('T_taken'), 2)

    def test_without_shortest_path_a_quest_row_gets_our_waypoint_and_no_flight_is_planned(self):
        """ROUTE-01a (11-24: "an alternate for people who don't have shortest path enabled and just use standard arrow")."""
        self.lua.execute("""ShortestPathForever = nil; T_pin = nil
            NS2.Arrow.mapPin = function(p, title) T_pin = title; return true end""")
        self.assertFalse(self.ev("NS2.Route.on()"))
        place = "{map = 1431, x = 0.5, y = 0.5}"
        self.assertFalse(self.ev(f"NS2.Route.far({place})"))                       # another map: still ours
        self.lua.execute("NS2.Route.autoQuest({id = 'q1', kind = 'quest-turnin', title = 'Turn in The Legend of Stalvan', "
                         f"placeName = 'Old Footlocker', place = {place}}})")
        self.assertEqual(self.ev('T_pin'), 'Old Footlocker')
        self.assertIn('Shortest Path is off', self.ev("NS2.SettingsPage.autoFlightText()"))
        self.assertIsNone(self.ev("NS2.Route.takeFlight()"))

    def test_an_objectives_quest_is_the_games_tracked_quest_and_a_pickup_gives_it_back(self):
        """QUEST-20a."""
        self.lua.execute("""T_st = 0
            C_SuperTrack = C_SuperTrack or {}
            C_SuperTrack.SetSuperTrackedQuestID = function(q) T_st = q end
            C_SuperTrack.GetSuperTrackedQuestID = function() return T_st end
            NS2.Route.go = function() return false end""")
        self.lua.execute("NS2.Route.autoQuest({id = 'q1', kind = 'quest-obj', title = 'Collect', place = {map = 1437, x = 0.2, y = 0.5}, "
                         "spotKey = 'a', steps = {{quest = 470}}})")
        self.assertEqual(self.ev('T_st'), 470)
        self.lua.execute("NS2.Route.autoQuest({id = 'q2', kind = 'quest-pickup', title = 'Pick up', place = {map = 1437, x = 0.3, y = 0.5}, "
                         "steps = {{quest = 276}}})")
        self.assertEqual(self.ev('T_st'), 0)

    def test_the_objectives_arrow_sweeps_its_spots(self):
        """QUEST-20b (11-24: "it stays pointed mostly just one spot even though the mobs are in more an area")."""
        self.lua.execute("""T_plan = {stacks = {}, wants = {}, gold = {}, reminders = {
                {char = NS2.Game.charKey(), id = 'quest:470', kind = 'quest-obj', rule = 'QUEST-06b', where = 'field', tier = 'must',
                 text = 'Collect Ooze 0/8', quest = 470, place = {name = 'Ooze', map = 1437, x = 0.5, y = 0.5,
                    alts = {{map = 1437, x = 0.50, y = 0.50}, {map = 1437, x = 0.52, y = 0.50}, {map = 1437, x = 0.60, y = 0.50}}}}}}
            T_dist = function(a, b) if a and b and a.x and b.x then return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2) * 3000 end end
            function T_spot(visited)
                local e = NS2.Errands.build(T_plan, NS2.store:view(), {char = NS2.Game.charKey(), here = {map = 1437, x = 0.5, y = 0.5},
                    dist = T_dist, locate = function(p) return p end, visited = visited})
                for _, r in ipairs(e.rows) do if r.kind == 'quest-obj' then return r.spotKey end end
            end""")
        self.assertEqual(self.ev("T_spot(nil)"), '1437:0.500:0.500')
        self.assertEqual(self.ev("T_spot({[470] = {['1437:0.500:0.500'] = true}})"), '1437:0.520:0.500')
        self.assertEqual(self.ev("T_spot({[470] = {['1437:0.500:0.500'] = true, ['1437:0.520:0.500'] = true}})"), '1437:0.600:0.500')
        all3 = "{[470] = {['1437:0.500:0.500'] = true, ['1437:0.520:0.500'] = true, ['1437:0.600:0.500'] = true}}"
        self.assertEqual(self.ev(f"T_spot({all3})"), '1437:0.500:0.500')            # every spot reached: all count again
        # standing at a spot marks it reached
        self.lua.execute("NS2.errands = {rows = {{kind = 'quest-obj', spotKey = 'k1', place = {map = 1437, x = 0.1, y = 0.6}, "
                         "steps = {{quest = 470}}}}}; NS2.Sched.sweep(NS2.Pos.read())")
        self.assertTrue(self.ev("NS2.Sched.visited[470]['k1']"))

    def test_the_innkeeper_to_set_the_hearthstone_at_is_marked(self):
        """ROUTE-14d (11-24: "for some reason innkeeper doesn't have our mark")."""
        self.lua.execute("""NS2.store:set('hearthBest', NS2.Game.charKey(), {gain = 3, bind = 'Ironforge', bindSaves = 0,
            best = {npc = 1464, name = 'Innkeeper Helbrek', zone = 'Wetlands', saves = 3, place = {map = 1437, x = 0.107, y = 0.6}}})""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'hearth-bind' then return r end end end)()")
        self.assertEqual(r['giverNpc'], 1464)
        self.assertIsNotNone(self.ev('NS2.Plates.marks().byNpc[1464]'))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class Travel2Tests(unittest.TestCase):
    """QUEST-24a (the inn set), ROUTE-12f (another map is Shortest Path's), ROUTE-12g (no swapping), QUEST-07g (his own map
    weighed the same way, a margin)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1432; M.px, M.py = 0.35, 0.47; UnitLevel = function() return 22 end")      # Thelsamar
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_at_the_innkeeper_the_row_names_the_inn_is_set(self):
        """QUEST-24a (11-24: "automatically set my inn when i speak to the innkeeper")."""
        self.lua.execute("""NS2.store:set('hearthBest', NS2.Game.charKey(), {gain = 3, best = {npc = 6727, name = 'Innkeeper Hearthstove',
                place = {map = 1432, x = 0.35, y = 0.48}, saves = 3}})
            NS2.Readers.npc = function() return 6727 end
            HOME = 'Home'
            T_sel, T_conf = nil, nil
            C_GossipInfo = {GetOptions = function() return {{name = 'Let me browse your goods.', gossipOptionID = 1, icon = 132060},
                {name = 'Make this inn your home.', gossipOptionID = 2, icon = 136458}} end,
                SelectOption = function(id) T_sel = id end}
            Enum = Enum or {}; Enum.PlayerInteractionType = {Binder = 5}
            C_PlayerInteractionManager = {ConfirmationInteraction = function(k) T_conf = k end, ClearInteraction = function() end}
            M.fire('GOSSIP_SHOW')""")
        self.assertEqual(self.ev('T_sel'), 2)
        self.lua.execute("M.fire('CONFIRM_BINDER'); M.advance(0.1)")
        self.assertEqual(self.ev('T_conf'), 5)
        # another innkeeper, or Shift held: nothing
        self.lua.execute("T_sel = nil; NS2.Readers.npc = function() return 9999 end; M.fire('GOSSIP_SHOW')")
        self.assertIsNone(self.ev('T_sel'))
        self.lua.execute("NS2.Readers.npc = function() return 6727 end; IsShiftKeyDown = function() return true end; M.fire('GOSSIP_SHOW')")
        self.assertIsNone(self.ev('T_sel'))

    def test_another_map_is_shortest_paths_his_own_map_ours_however_far(self):
        """ROUTE-12f (11-24: "if i have to leave a zone ... just activate shortest path")."""
        self.lua.execute("NS2.Route.on = function() return true end")
        self.assertFalse(self.ev("NS2.Route.far({map = 1432, x = 0.95, y = 0.95})"))       # far, his own map
        self.assertTrue(self.ev("NS2.Route.far({map = 1437, x = 0.1, y = 0.6})"))         # the Wetlands
        self.assertTrue(self.ev("NS2.Route.QUEST_KINDS['quest-go']"))                     # the next map's row starts its trip

    def test_when_it_will_not_pause_our_trip_ends_in_its_town(self):
        """ROUTE-12g (11-24, Thelsamar: the two arrows swapped every 2 s)."""
        self.lua.execute("""NS2.Route.on = function() return true end
            T_cancel = 0
            ShortestPathForever = {API = {version = 3, Pause = function() return false end, Cancel = function() T_cancel = T_cancel + 1 end,
                CurrentStop = function() return {} end, Active = function() return true end, Journey = function() return nil end,
                Guidance = function() return nil end, Ended = function() return nil end}}
            NS2.Pos.town = function() return 'Thelsamar' end
            local S = NS2.Route.state
            S.follow, S.dest = true, {key = 'dest:x', title = 'Magistrate Bluntnose', map = 1432, x = 0.35, y = 0.47}
            S.straight = nil; S.guideAt = nil
            NS2.Route.guide()""")
        self.assertFalse(self.ev('NS2.Route.state.follow'))
        self.assertEqual(self.ev('T_cancel'), 1)
        self.assertIsNone(self.ev('NS2.Route.state.straight'))

    def test_his_own_map_counts_the_quests_in_his_log_and_a_move_needs_a_margin(self):
        """QUEST-07g (11-24: "when i get to thelsamar it says to quest in ashenvale, but when i get to iron forge it tells me to go
        back to thelsamar")."""
        self.lua.execute("NS2.QuestRoute.nextSoon = function() end; NS2.QuestRoute.startWeigh = function() end; "
                         "NS2.QuestRoute.nextState.co = nil")             # the real weighing would write over these numbers
        self.lua.execute("""local nx = {here = 1000, maps = {{map = 1440, name = 'Ashenvale', quests = 6, perHour = 1100, trip = 15, giver = 'Raene',
                place = {map = 1440, x = 0.36, y = 0.5}}}}
            NS2.store:set('questNext', NS2.Game.charKey(), nx)
            NS2.store:set('quests', NS2.Game.charKey(), {quests = {}})""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        self.assertIsNone(self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.kind == 'quest-go' then return r end end end)()"))
        self.lua.execute("local nx = NS2.store:get('questNext', NS2.Game.charKey()); local c = {} for k, v in pairs(nx) do c[k] = v end "
                         "c.maps = {{map = 1440, name = 'Ashenvale', quests = 6, perHour = 1200, trip = 15, giver = 'Raene', "
                         "place = {map = 1440, x = 0.36, y = 0.5}}}; NS2.store:set('questNext', NS2.Game.charKey(), c)")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        self.assertIsNotNone(self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.kind == 'quest-go' then return r end end end)()"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class PantryTests(unittest.TestCase):
    """QUEST-11, QUEST-11a, QUEST-11b: the quest pantry."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 10 end")      # Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute("""function T_weigh()
                local co = coroutine.create(NS2.Pantry.weigh)
                repeat local ok, err = coroutine.resume(co); assert(ok, err) until coroutine.status(co) == 'dead'
                return NS2.store:get('pantry', NS2.Game.charKey())
            end""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_items_for_quests_three_levels_ahead_with_their_count_and_worth(self):
        # his best measured Make Money spot: 60 silver an hour = 100 copper a minute
        self.lua.execute("NS2.Farming.spots = function() return {{measured = true, perHour = 6000}, {perHour = 99999}} end; "
                         "T_p = T_weigh()")
        self.assertEqual(self.ev('T_p.goldHour'), 6000)
        e = self.ev("(function() for _, e in ipairs(T_p.items) do if e.item == 723 then return e end end end)()")
        self.assertIsNotNone(e)                                                    # Goretusk Liver Pie (12): 8 Goretusk Livers
        self.assertEqual(e['count'], 8)
        self.assertEqual(e['quest'], 22)
        self.assertEqual(e['maxEach'], 87)                                         # 1.5 kills x 35 s at 100c a minute
        self.assertFalse(self.ev("(function() for _, e in ipairs(T_p.items) do if e.level <= 10 or e.level > 13 then return true end "
                                 "end return false end)()"))                      # over his level, up to 3 more
        self.assertFalse(self.ev("(function() for _, e in ipairs(T_p.items) do if e.item == 773 then return true end end "
                                 "return false end)()"))                          # Gold Dust is a quest item: never bought

    def test_a_count_his_log_showed_wins_over_the_text(self):
        self.lua.execute("""NS2.Farming.spots = function() return {{measured = true, perHour = 6000}} end
            NS2.store:set('quests', 'Alt-Realm', {quests = {{id = 22, title = 'Goretusk Liver Pie',
                objs = {{kind = 'item', name = 'Goretusk Liver', have = 0, need = 9}}}}})
            T_p = T_weigh()""")
        self.assertEqual(self.ev("(function() for _, e in ipairs(T_p.items) do if e.item == 723 then return e.count end end end)()"), 9)

    def test_no_measured_spot_lays_up_nothing(self):
        self.lua.execute("NS2.Farming.spots = function() return {{perHour = 99999}} end; T_p = T_weigh()")
        self.assertEqual(self.ev('#T_p.items'), 0)
        self.assertIn('no Make Money spot measured', self.ev('T_p.why'))

    def test_the_pantry_is_a_bank_want_at_the_lowest_tier_with_its_most_a_piece(self):
        self.lua.execute("M.items[723] = {name = 'Goretusk Liver', sell = 10, class = 7}")      # a trade good, as in the game
        self.lua.execute("NS2.Pantry.weigh = function() end; NS2.Pantry.state.co = nil")        # the login's weighing would write over it
        self.lua.execute("""NS2.store:set('pantry', NS2.Game.charKey(), {items = {{item = 723, count = 8, maxEach = 87, quest = 22,
                title = 'Goretusk Liver Pie', level = 12}}})""")
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        w = self.ev("(function() for _, w in pairs(NS2.plan.wants) do if w.rule == 'QUEST-11' then return w end end end)()")
        self.assertIsNotNone(w)
        self.assertEqual(w['where'], 'bank')
        self.assertEqual(w['tier'], 'ahead')
        self.assertEqual(w['maxEach'], 87)
        self.assertIn('Goretusk Liver Pie (level 12)', w['why'])


TIMED = r"""
T.k = T.char('A', 100)
T.s:set('identity', T.k, {name = 'A', money = 100, level = 22, faction = 'Alliance'})
T.s:set('where', T.k, {zone = 'Elwynn Forest', map = 1429})
function T.log(list) T.s:set('quests', T.k, {quests = list}) end
function T.row(id) for _, r in ipairs(T.p.reminders) do if r.id == id then return r end end end
T.kobolds = {id = 7, title = 'Kobold Camp Cleanup', objs = {{kind = 'monster', name = 'Kobold Vermin slain', have = 4, need = 10}}}
"""


class TimedTests(CoreCase):
    """QUEST-25 ("timed quests must display the timer, and must immediately be turned in when objectives complete"),
    QUEST-25a (failed: abandoned to take again), QUEST-06l (an item vendors sell is bought at the nearest vendor)."""
    def setUp(self):
        self.lua = core_runtime(prelude=HELPERS, quest_data=True)
        self.lua.execute('T.fresh()')
        self.lua.execute(f'assert(loadfile("{QUEST_RULE}"))("ArthasForever2", NS)')
        self.run_lua(TIMED)

    def test_a_timed_quests_rows_carry_its_end_and_lead_in_a_town_too(self):
        self.run_lua("T.s:set('where', T.k, {zone = 'Goldshire', map = 1429, town = 'Goldshire'}); "
                     "T.kobolds.timer = {ends = T.now + 600}; T.log({T.kobolds}); T.plan('A-R')")
        self.assertEqual(self.ev("T.row('quest:7').timerEnds"), self.ev('T.now + 600'))
        self.assertTrue(self.ev("T.row('quest:7').anywhere"))
        self.assertIsNone(self.ev("T.row('quest:7').townWait"))                   # never waits for the field
        self.assertIsNone(self.ev("T.row('quest:7').urgent"))

    def test_done_its_turn_in_is_urgent(self):
        self.run_lua("T.kobolds.timer = {ends = T.now + 600}; T.kobolds.complete = true; T.kobolds.objs[1].have = 10; "
                     "T.kobolds.objs[1].done = true; T.log({T.kobolds}); T.plan('A-R')")
        self.assertEqual(self.ev("T.row('quest:7').kind"), 'quest-turnin')
        self.assertTrue(self.ev("T.row('quest:7').urgent"))

    def test_a_clock_run_out_is_no_timer(self):
        self.run_lua("T.kobolds.timer = {ends = T.now - 5}; T.log({T.kobolds}); T.plan('A-R')")
        self.assertIsNone(self.ev("T.row('quest:7').timerEnds"))

    def test_a_failed_quest_is_abandoned_to_take_again(self):
        self.run_lua("T.kobolds.failed = true; T.s:set('questFails', T.k, {[7] = {n = 1, failedNow = true}}); "
                     "T.log({T.kobolds}); T.plan('A-R')")
        self.assertEqual(self.ev("T.row('quest-failed:7').kind"), 'quest-abandon')
        self.assertEqual(self.ev("T.row('quest-failed:7').quest"), 7)
        self.assertIn('then take it again', self.ev("T.row('quest-failed:7').text"))
        self.assertIsNone(self.ev("T.row('quest:7')"))
        self.assertIsNone(self.ev("T.row('quest-retry:7')"))                       # in his log: abandoned first
        self.assertIsNone(self.ev("T.row('quest-giveup:7')"))                      # one fail: no giving up offered

    def test_abandoned_it_leads_back_to_its_giver(self):
        self.run_lua("T.s:set('questFails', T.k, {[7] = {n = 1}}); T.log({}); T.plan('A-R')")
        self.assertEqual(self.ev("T.row('quest-retry:7').kind"), 'quest-pickup')
        self.assertEqual(self.ev("T.row('quest-retry:7').text"), 'Take Kobold Camp Cleanup again · Marshal McBride')
        self.assertEqual(self.ev("T.row('quest-retry:7').tier"), 'must')
        self.assertIsNotNone(self.ev("T.row('quest-retry:7').giverNpc"))

    def test_after_two_fails_giving_it_up_is_offered_and_taken(self):
        self.run_lua("T.s:set('questFails', T.k, {[7] = {n = 2}}); T.log({}); T.plan('A-R')")
        self.assertEqual(self.ev("T.row('quest-giveup:7').kind"), 'quest-giveup')
        self.assertIsNotNone(self.ev("T.row('quest-retry:7')"))                    # still his choice: retry or give up
        self.run_lua("T.s:set('questFails', T.k, {[7] = {n = 2, giveUp = true}}); T.plan('A-R')")
        self.assertIsNone(self.ev("T.row('quest-retry:7')"))
        self.assertIsNone(self.ev("T.row('quest-giveup:7')"))

    def test_an_item_vendors_sell_is_bought_at_the_nearest(self):
        # 11-24: The Third Fleet's "Flagon of Dwarven Honeymead" (QuestieDB's Flagon of Mead) was "where: unknown"
        self.run_lua("T.s:set('where', T.k, {zone = 'Wetlands', map = 1437}); "
                     "T.log({{id = 288, title = 'The Third Fleet', objs = {{kind = 'item', name = 'Flagon of Dwarven Honeymead', "
                     "have = 0, need = 1}}}}); T.plan('A-R')")
        self.assertEqual(self.ev("T.row('quest:288').text"), 'Buy Flagon of Mead 0/1')
        self.assertIsNone(self.ev("T.row('quest:288').grey"))
        self.assertIsNotNone(self.ev("T.row('quest:288').place"))
        other = self.ev("(function() local p = T.row('quest:288').place for _, a in ipairs(p.alts or {p}) do "
                        "for id, r in pairs(NS.QuestieData.npcs) do if r[1] == a.name and not tostring(r[3]):find('A') then "
                        "return r[1] end end end end)()")
        self.assertIsNone(other, 'a vendor of the other side')


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TimedGameTests(unittest.TestCase):
    """QUEST-25 in the whole addon: the game's timers read, the clock on the row and the NOW card, the turn-in takes the
    button; Q-OTHER-24: a nil game answer is one nil (the route kept weighing); UI-25c: no aim on a row with no place."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute(LOG)
        self.lua.execute("T_left = 754; GetQuestTimers = function() return T_left end; "
                         "GetQuestIndexForTimer = function(i) if i == 1 then return 2 end end")
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.47, 0.39")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(6):
            self.lua.execute('M.settle()')
        self.lua.execute("C = NS2.Companion; ME = NS2.Game.charKey()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def row(self, kind):
        return self.ev(f"(function() for _, r in ipairs(NS2.errands and NS2.errands.rows or {{}}) do "
                       f"if r.kind == '{kind}' then return r end end end)()")

    def test_the_games_timer_is_read_into_the_log(self):
        self.assertEqual(self.ev("NS2.store:get('quests', ME).quests[1].timer.via"), 'GetQuestTimers')
        ends = self.ev("NS2.store:get('quests', ME).quests[1].timer.ends")
        self.assertTrue(0 < ends - self.ev('GetServerTime()') <= 754)
        # read again later, the game's clock gone down as time went: the end stays as it was (no plan rebuild for a clock)
        self.lua.execute(f"T_left = {ends} - GetServerTime() - 1; M.fire('QUEST_LOG_UPDATE'); M.settle()")
        self.assertEqual(self.ev("NS2.store:get('quests', ME).quests[1].timer.ends"), ends)

    def test_the_clock_on_its_row(self):
        r = self.row('quest-obj')
        self.assertIsNotNone(r['timerEnds'])
        self.assertRegex(self.ev("C.timerText(NS2.errands.rows[1])"), r'^1[0-9]:\d\d left$')
        self.assertEqual(self.ev("C.timerText({timerEnds = GetServerTime() + 125})"), '2:05 left')
        self.assertEqual(self.ev("C.timerText({timerEnds = GetServerTime() - 1})"), 'out of time')
        self.assertIsNone(self.ev("C.timerText({})"))

    def test_done_its_turn_in_takes_the_button_from_a_pick(self):
        self.lua.execute("T.log[2].objs[1].numFulfilled = 10; T.log[2].objs[1].finished = true; T.log[2].done = true; "
                         "M.fire('QUEST_LOG_UPDATE')")
        for _ in range(6):
            self.lua.execute('M.settle()')
        r = self.row('quest-turnin')
        self.assertTrue(r['urgent'])
        self.lua.execute("C.state.pick = 'something else'")
        self.assertEqual(self.ev("C.buttonRow().kind"), 'quest-turnin')

    def test_a_nil_game_answer_is_one_nil_and_the_route_weighs(self):
        self.lua.execute("GetXPExhaustion = function() return nil end")
        self.assertEqual(self.ev("select('#', NS2.Game.call('GetXPExhaustion'))"), 1)
        self.lua.execute("NS2.QuestRoute.lastErr = nil; NS2.QuestRoute.pending = false; NS2.QuestRoute.soon(0); M.settle()")
        self.assertIsNone(self.ev("NS2.QuestRoute.lastErr"))
        self.assertIsNotNone(self.ev("NS2.QuestRoute.lastRun"))

    def test_each_fail_is_counted_once(self):
        """QUEST-25a: counted as it turns failed in his log; abandoned and failed again, the second."""
        self.lua.execute("""GetQuestLogTitle = function(i)
                local q = T.log[i]
                if not q then return nil end
                return q.title, q.level, nil, q.header or false, false, q.failed and -1 or (q.done and 1 or nil), nil, q.id
            end""")
        def read():
            self.lua.execute("M.fire('QUEST_LOG_UPDATE'); M.settle()")
        self.lua.execute("T.log[2].failed = true"); read(); read()
        self.assertEqual(self.ev("NS2.store:get('questFails', ME)[7].n"), 1)
        self.lua.execute("T_kob = table.remove(T.log, 2)"); read()               # abandoned
        self.lua.execute("T_kob.failed = nil; table.insert(T.log, T_kob)"); read()  # taken again
        self.lua.execute("T.log[2].failed = true"); read()
        self.assertEqual(self.ev("NS2.store:get('questFails', ME)[7].n"), 2)

    def test_a_greyed_row_with_no_place_takes_no_aim(self):
        self.lua.execute("T_grey = {id = 'g1', kind = 'quest-obj', title = 'Collect Flagon of Mead 0/1', grey = 'where: unknown', "
                         "steps = {{}}}; table.insert(NS2.errands.rows, T_grey); C.click(T_grey)")
        self.assertIsNone(self.ev("C.state.aim"))
        self.lua.execute("C.state.aim = 'g1'")                                     # an aim kept from before: dropped
        self.assertNotEqual(self.ev("C.arrowRow() and C.arrowRow().id"), 'g1')
        self.assertIsNone(self.ev("C.state.aim"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ObjectGiverTests(unittest.TestCase):
    """QUEST-07i (11-24: "Wondering why when turned in A Dark Threat Looms, we did not get the follow up in the chain"): a
    quest an object starts is offered like an NPC's. 250 done, its next step 199 starts at the Suspicious Barrel."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute("GetQuestsCompleted = function() return {[250] = true} end")
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1432; M.px, M.py = 0.50, 0.20; UnitLevel = function() return 22 end")   # Loch Modan, the dam
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(3):
            self.lua.execute('M.settle()')
        self.lua.execute('RT = NS2.QuestRoute.compute()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_barrel_is_a_giver_on_its_map(self):
        g = self.ev("(function() for _, g in ipairs(NS2.Find.questGivers()) do if g.obj == 257 then return g end end end)()")
        self.assertIsNotNone(g)
        self.assertEqual(g['name'], 'Suspicious Barrel')
        self.assertEqual(self.ev("(function() for _, g in ipairs(NS2.Find.questGivers()) do if g.obj == 257 then "
                                 "return g.quests[1].id end end end)()"), 199)

    def test_the_route_takes_it_and_its_row_says_click(self):
        t = self.ev("(function() for _, r in ipairs(RT.take) do if r.id == 199 then return r end end end)()")
        self.assertIsNotNone(t, 'not taken; skipped: ' + str(self.ev(
            "(function() for _, r in ipairs(RT.skip) do if r.id == 199 then return r.why end end end)()")))
        self.assertEqual(t['obj'], 257)
        for _ in range(3):
            self.lua.execute('M.advance(1); M.settle()')
        r = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'quest-pick:199' then return r end end end)()")
        self.assertEqual(r['text'], 'Pick up A Dark Threat Looms · Suspicious Barrel')
        self.assertEqual(r['giverObj'], 257)
        self.assertTrue(self.ev("NS2.QuestRoute.takes(199)"))                     # accepted when he clicks the barrel


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class CraftQuestTests(unittest.TestCase):
    """QUEST-14a/b: profession quests and reputation quests join the router whatever they pay, under the 5-level line too;
    a specialization is his choice. Ironforge at 22, Tormus Deepforge's "Supplying the Front" (Blacksmithing 25, level 12)."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1455; M.px, M.py = 0.49, 0.43; UnitLevel = function() return 22 end")   # Ironforge
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(3):
            self.lua.execute('M.settle()')
        self.lua.execute("R = NS2.QuestRoute; ME = NS2.Game.charKey()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def entry(self, rt, qid):
        return self.ev(f"(function() for _, l in ipairs({{{rt}.take, {rt}.skip}}) do for _, r in ipairs(l) do "
                       f"if r.id == {qid} then return r end end end end)()")

    def test_a_profession_quest_of_his_is_taken_under_the_line_too(self):
        self.lua.execute("RT0 = R.compute()")
        self.assertIsNone(self.entry('RT0', 1578))                                  # not a blacksmith: not open to him
        self.lua.execute("NS2.store:set('skills', ME, {Blacksmithing = {rank = 30, max = 75}}); RT1 = R.compute()")
        self.assertEqual(self.entry('RT1', 1578)['why'], 'profession quest: Blacksmithing')
        self.assertTrue(self.ev("(function() for _, r in ipairs(RT1.take) do if r.id == 1578 then return true end end end)()"))

    def test_a_specialization_is_his_choice_and_race_variants_are_none(self):
        self.lua.execute("UnitLevel = function() return 40 end; "
                         "NS2.store:set('skills', ME, {Blacksmithing = {rank = 200, max = 225}, Alchemy = {rank = 5, max = 75}})")
        self.assertEqual(self.ev("(select(2, R.professionOf(NS2.QData.quest(5283))))"), 'specialization')
        self.assertIsNone(self.ev("(select(2, R.professionOf(NS2.QData.quest(96045))))"))        # Camping 101: Alchemy
        self.assertEqual(self.ev("(R.professionOf(NS2.QData.quest(96045)))"), 'Alchemy')
        self.lua.execute("RT2 = R.compute()")
        e = self.entry('RT2', 5283)
        if e:                                                                                   # its giver in reach here
            self.assertEqual(e['why'], 'a specialization (Blacksmithing): your choice')

    def test_a_reputation_quest_for_a_recipe_he_lacks(self):
        # a Tailoring book sold at Friendly with the Gnomeregan Exiles (54); he has not learned it
        self.lua.execute("""
            local book
            for _, r in ipairs(NS2.Routes.recipes('Tailoring')) do if r.source == 'book' and r.book then book = r; break end end
            T_book = book
            NS2.GuideData = {prices = {[book.book] = {100, 0, 54, 4}}}
            GetFactionInfoByID = function(f) if f == 54 then return 'Gnomeregan Exiles', '', 4 end end
            NS2.store:set('skills', ME, {Tailoring = {rank = 50, max = 75}})
            G_goals = R.repGoals()""")
        self.assertEqual(self.ev("G_goals[54].name"), 'Gnomeregan Exiles')
        self.assertEqual(self.ev("G_goals[54].recipe"), self.ev("T_book.name"))
        self.assertIsNotNone(self.ev("R.repOf(NS2.QData.quest(2039), G_goals)"))              # Find Bingles: Exiles +25
        # standing reached: no goal
        self.lua.execute("NS2.store:set('reps', ME, {['54'] = 5}); G2 = R.repGoals()")
        self.assertIsNone(self.ev("G2[54]"))
        # the route: Find Bingles, 7 levels under him, taken for the recipe
        self.lua.execute("NS2.store:set('reps', ME, {}); RT3 = R.compute()")
        rep = self.ev("(function() for _, r in ipairs(RT3.take) do if r.id == 2039 then return r end end end)()")
        self.assertIsNotNone(rep, 'no reputation pick')
        self.assertEqual(rep['why'], 'reputation: Gnomeregan Exiles, for ' + self.ev("T_book.name"))


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class NewContentTests(unittest.TestCase):
    """QUEST-17g/h: Forever's new quests are played once (story mode and Auto); where to quest next names a map of them."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65; UnitLevel = function() return 8 end")   # Elwynn
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(3):
            self.lua.execute('M.settle()')

    def ev(self, expr):
        return self.lua.eval(expr)

    def whyOf(self, qid):
        return self.ev(f"(function() for _, l in ipairs({{RT.take, RT.skip}}) do for _, r in ipairs(l) do if r.id == {qid} "
                       f"then return r.why end end end end)()")

    def test_a_new_quest_never_played_is_taken_in_auto_and_weighed_in_speed(self):
        # QUEST-17g (11-25: "no special treatment other than when the time is right and appropriate for my level"):
        # favored inside his full-experience window
        self.lua.execute("NS2.Pace.fullWindow = function() return 5 end; RT = NS2.QuestRoute.compute()")
        self.assertEqual(self.whyOf(91732), 'Forever new, never played')               # Good Steel
        self.lua.execute("NS2.store:set('settings', NS2.Game.charKey(), {questMode = 'speed'}); RT = NS2.QuestRoute.compute()")
        self.assertNotEqual(self.whyOf(91732), 'Forever new, never played')

    def test_a_new_quest_under_his_full_experience_window_is_weighed_like_any(self):
        # QUEST-17g (11-25: "Treat forever's new quests just like any other quest")
        lvl = self.ev("NS2.QData.quest(91732).l")
        self.lua.execute(f"NS2.Pace.fullWindow = function() return {max(0, 8 - lvl - 1)} end; RT = NS2.QuestRoute.compute()")
        self.assertNotEqual(self.whyOf(91732), 'Forever new, never played')

    def test_a_map_of_new_quests_never_played_is_named(self):
        self.lua.execute("""local co = coroutine.create(NS2.QuestRoute.weighMaps)
            repeat local ok, e = coroutine.resume(co); assert(ok, e) until coroutine.status(co) == 'dead'
            NX = NS2.store:get('questNext', NS2.Game.charKey())""")
        self.assertIsNotNone(self.ev('NX.newMap'))
        self.assertGreaterEqual(self.ev('NX.newMap.new'), 3)
        self.assertNotEqual(self.ev('NX.newMap.map'), 1429)


REWARDS = r"""
T_links = {'|cff1eff00|Hitem:2037::::|h[Tunneler\'s Boots]|h|r', '|cff1eff00|Hitem:2036::::|h[Dusty Mining Gloves]|h|r'}
GetQuestLogSelection = function() return 0 end
SelectQuestLogEntry = function(i) T_sel = i end
GetQuestLogIndexByID = function(id) if id == 7 then return 2 end end
GetNumQuestLogChoices = function() if T_sel == 2 then return 2 end return 0 end
GetNumQuestLogRewards = function() return 0 end
GetQuestLogItemLink = function(kind, i) if kind == 'choice' and T_sel == 2 then return T_links[i] end end
C_Item.GetItemInfo = function(link)
    if tostring(link):find('2037') then return "Tunneler's Boots", link, 2, 18, 13, 'Armor', 'Leather', 1, 'INVTYPE_FEET', 0, 250, 4, 2 end
    if tostring(link):find('2036') then return 'Dusty Mining Gloves', link, 2, 18, 13, 'Armor', 'Leather', 1, 'INVTYPE_HAND', 0, 300, 4, 2 end
end
T_gain = {}
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class RewardTests(unittest.TestCase):
    """QUEST-08 ("we can just read the rewards and act on it then for upgrade or for vendor"): the rewards of the quests in
    his log read, the pick named on the turn-in row, the slots it fills."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        self.lua.execute(LOG)
        self.lua.execute(REWARDS)
        self.lua.execute("NS2.Value.rewardGain = function(link, info, above) "
                         "for k, g in pairs(T_gain) do if tostring(link):find(k) then return g end end return nil end")
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.47, 0.39")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(4):
            self.lua.execute('M.settle()')
        self.lua.execute("ME = NS2.Game.charKey()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def read(self):
        self.lua.execute("NS2.QuestRewards.readLog(); QR = NS2.store:get('questRewards', ME)")

    def test_no_upgrade_the_one_that_sells_for_most(self):
        self.read()
        self.assertEqual(self.ev('#QR[7].choices'), 2)
        self.assertEqual(self.ev('QR[7].pick.name'), 'Dusty Mining Gloves')
        self.assertEqual(self.ev('QR[7].pick.how'), 'sell')
        self.assertEqual(self.ev('T_sel'), 0)                                      # his log's selection put back

    def test_an_upgrade_wins_and_its_slot_is_filled(self):
        self.lua.execute("T_gain = {['2037'] = 12}")
        self.read()
        self.assertEqual(self.ev('QR[7].pick.name'), "Tunneler's Boots")
        self.assertEqual(self.ev('QR[7].pick.how'), 'upgrade')
        self.assertEqual(self.ev('QR[7].slots[8]'), 12)                           # the feet

    def test_the_turn_in_row_names_it(self):
        self.lua.execute("T_gain = {['2037'] = 12}")
        self.read()
        self.lua.execute("T.log[2].objs[1].numFulfilled = 10; T.log[2].objs[1].finished = true; T.log[2].done = true; "
                         "M.fire('QUEST_LOG_UPDATE')")
        for _ in range(6):
            self.lua.execute('M.settle()')
        why = self.ev("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'quest:7' then return r.why end end end)()")
        self.assertIn(" · its reward: Tunneler's Boots, an upgrade", why)

    def test_never_while_his_quest_log_is_open(self):
        self.lua.execute("NS2.store:forget('questRewards', ME); QuestLogFrame = CreateFrame('Frame'); QuestLogFrame:Show()")
        self.read()
        self.assertIsNone(self.ev('QR and QR[7]'))



class TripPanelTests(unittest.TestCase):
    """QUEST-18e ("i don't want two windows"; "do 1.", 11-24): Shortest Path's journey on the companion, read from its
    own API: the goal and minutes left, its legs from the one under way, at most 4 then "+N more"."""
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.mapID = 1429; M.px, M.py = 0.47, 0.39")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
        for _ in range(3):
            self.lua.execute('M.settle()')
        self.lua.execute("""C = NS2.Companion
            T_journey = {owner = 'ArthasForever2', goal = {map = 1439, x = 0.36, y = 0.45, title = 'Darkshore'}, index = 2,
                secondsLeft = 712, legs = {
                    {mode = 'flight', text = 'Fly Ironforge to Menethil Harbor', seconds = 160},
                    {mode = 'boat', text = 'Boat to Auberdine', seconds = 410},
                    {mode = 'walk', text = 'Walk to the Auberdine inn', seconds = 42}}}
            ShortestPathForever = {API = {version = 2, minor = 7, Journey = function() return T_journey end}}""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def chips(self):
        return self.ev("(function() local o = {} for _, c in ipairs(C.widgets.trip.shown) do o[#o + 1] = c.state .. ':' .. c.text end return table.concat(o, '|') end)()")

    def test_the_trip_and_its_legs_show_under_the_now_card(self):
        self.assertEqual(self.ev("C.tripHead(C.tripInfo())"), 'To Darkshore · 12 min left')
        self.lua.execute("C.layout(true)")
        T = "C.widgets.trip"
        self.assertTrue(self.ev(T + ".head:IsShown()"))
        # UI-58 (11-25, E1): one strip, the one under way lit, then the next ones and the stop
        self.assertEqual(self.chips(), 'now:Fly 3 min|next:Boat 7 min|next:Walk 42 s|stop:Darkshore')
        self.assertTrue(self.ev(T + ".chips[1].bg:IsShown()"))
        self.assertFalse(self.ev(T + ".chips[5].bg:IsShown()"))
        self.assertFalse(self.ev(T + ".bar:IsShown()"))                               # nothing gone by yet

    def test_a_leg_done_is_struck_through_and_the_bar_moves(self):
        self.lua.execute("C.layout(true)")
        self.lua.execute("table.remove(T_journey.legs, 1); T_journey.secondsLeft = 450; T_journey.legs[1].seconds = 408; C.drawTrip(C.tripInfo())")
        self.assertEqual(self.chips(), 'done:Fly 3 min|now:Boat 6:48|next:Walk 42 s|stop:Darkshore')
        self.assertTrue(self.ev("C.widgets.trip.chips[1].strike:IsShown()"))
        self.assertFalse(self.ev("C.widgets.trip.chips[2].strike:IsShown()"))
        self.assertAlmostEqual(self.ev("C.widgets.trip.part"), 1 - 450 / 712, places=3)
        self.assertTrue(self.ev("C.widgets.trip.bar:IsShown()"))
        # a new plan with no leg in common counts nothing done
        self.lua.execute("T_journey.legs = {{mode = 'walk', text = 'Walk to the dock', seconds = 60}}; C.drawTrip(C.tripInfo())")
        self.assertEqual(self.chips(), 'done:Fly 3 min|now:Walk 1 min|stop:Darkshore')

    def test_a_long_trip_says_how_many_more(self):
        self.lua.execute("for i = 1, 6 do table.insert(T_journey.legs, {mode = 'walk', text = 'Walk ' .. i, seconds = 30}) end; C.layout(true)")
        shown = self.chips().split('|')
        self.assertEqual(shown[0], 'now:Fly 3 min')
        self.assertTrue(shown[-1].startswith('more:+'))
        self.assertLessEqual(len(shown), 8)

    def test_no_journey_no_block_and_an_error_in_shortest_path_is_none(self):
        self.lua.execute("C.layout(true)")
        self.lua.execute("T_journey = nil; C.layout(true)")
        self.assertIsNone(self.ev("C.tripInfo()"))
        self.assertFalse(self.ev("C.widgets.trip.head:IsShown()"))
        self.lua.execute("ShortestPathForever.API.Journey = function() error('boom') end")
        self.assertIsNone(self.ev("C.tripInfo()"))
        self.lua.execute("ShortestPathForever = nil")
        self.assertIsNone(self.ev("C.tripInfo()"))

    def test_the_settings_ask_for_shortest_paths_own_column_off(self):
        self.lua.execute("""C_AddOns = C_AddOns or {}; C_AddOns.IsAddOnLoaded = function(n) return n == 'ShortestPathForever' end
            ShortestPathForeverDB = {tracker = false}""")
        line = "(function() for _, l in ipairs(NS2.SettingsPage.setupLines()) do if l.text:find('journey tracker') then return l end end end)()"
        self.assertFalse(self.ev(line + ".ok"))              # its departures off is not its journey tracker (11-25)
        self.assertIn('Show the journey tracker', self.ev(line + ".step"))
        self.lua.execute("ShortestPathForeverDB.journeyTracker = false")
        self.assertTrue(self.ev(line + ".ok"))

    def test_the_settings_ask_for_shortest_paths_own_arrow_off(self):
        """ROUTE-05c (11-25: "the arrow isn't in our companion its still showing on the screen")."""
        self.lua.execute("""C_AddOns = C_AddOns or {}; C_AddOns.IsAddOnLoaded = function(n) return n == 'ShortestPathForever' end
            ShortestPathForeverDB = {}""")
        line = "(function() for _, l in ipairs(NS2.SettingsPage.setupLines()) do if l.text:find('own arrow') then return l end end end)()"
        self.assertFalse(self.ev(line + ".ok"))
        self.assertIn('untick "Show direction arrow"', self.ev(line + ".step"))
        self.lua.execute("ShortestPathForeverDB.arrow = false")
        self.assertTrue(self.ev(line + ".ok"))

if __name__ == '__main__':
    unittest.main()
