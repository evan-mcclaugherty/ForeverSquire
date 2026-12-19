"""Partner mode (RULES.md QUEST-13a..f): two copies of the addon in a party, each its own game (two mock clients), their
party addon messages carried from one to the other. With the real quest data."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
DATA = (ADDON / 'Data' / 'QuestieData.lua').as_posix()

GAME = r"""
M.name = T_name
M.inGroup = true
T_level, T_xp, T_leader = T_level or 6, T_xp or 0, T_leader or false
UnitName = function(unit)
    if unit == 'player' then return M.name end
    if unit == 'party1' then return T_partner end
end
UnitLevel = function() return T_level end
UnitXP = function() return T_xp end
UnitXPMax = function() return 1000 end
UnitIsGroupLeader = function(unit) if unit == 'player' then return T_leader end; if unit == 'party1' then return not T_leader end end
GetQuestsCompleted = function() local t = {} for _, id in ipairs(T_done or {}) do t[id] = true end return t end
T = T or {}
T.log = T_log or {}
GetNumQuestLogEntries = function() return #T.log end
GetQuestLogTitle = function(i)
    local q = T.log[i]
    if not q then return nil end
    return q.title, q.level, nil, false, false, q.done and 1 or nil, nil, q.id
end
C_QuestLog = C_QuestLog or {}
C_QuestLog.GetQuestObjectives = function(id) for _, q in ipairs(T.log) do if q.id == id then return q.objs end end end
C_QuestLog.IsComplete = function(id) for _, q in ipairs(T.log) do if q.id == id then return q.done or false end end end
"""

KOBOLDS = "{title = 'Kobold Camp Cleanup', level = 4, id = 7, objs = {{text = 'Kobold Vermin slain: 4/10', type = 'monster', " \
          "numFulfilled = 4, numRequired = 10, finished = false}}}"
WOLVES = "{title = 'Wolves Across the Border', level = 6, id = 33, objs = {{text = 'Tough Wolf Meat: 2/8', type = 'item', " \
         "numFulfilled = 2, numRequired = 8, finished = false}}}"


def lua_str(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"


def client(name, partner, level=6, log='{}', done='{}', leader=False):
    lua = LuaRuntime(unpack_returned_tuples=True)
    lua.execute(f'M = dofile("{MOCK}")')
    lua.execute(f"T_name, T_partner, T_level, T_log, T_done, T_leader = '{name}', '{partner}', {level}, {log}, {done}, "
                f"{'true' if leader else 'false'}")
    lua.execute(GAME)
    lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
    lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
    lua.execute("M.mapID = 1429; M.px, M.py = 0.42, 0.65")
    lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD')")
    for _ in range(3):
        lua.execute('M.settle()')
    lua.execute('P = NS2.Partner; ME = NS2.Game.charKey()')
    return lua


def carry(src, dst, sender):
    """The party messages src sent since the last carry, heard by dst."""
    msgs = src.eval("(function() local out = {} for _, m in ipairs(M.addonMessages) do "
                    "if m[1] == 'AF2P' then out[#out + 1] = m[2] end end M.addonMessages = {} return out end)()")
    texts = [msgs[i] for i in range(1, len(msgs) + 1)]
    for t in texts:
        dst.globals().T_msg = t
        dst.execute(f"M.fire('CHAT_MSG_ADDON', 'AF2P', T_msg, 'PARTY', '{sender}-Normal')")
    return texts


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class PartnerTests(unittest.TestCase):
    def pair(self, a=None, b=None):
        a = a or {}
        b = b or {}
        self.a = client('Corwin Idlewood', 'Corwin Tidwell', **a)
        self.b = client('Corwin Tidwell', 'Corwin Idlewood', **b)
        self.talk()

    def talk(self, rounds=6):
        sent = []
        for _ in range(rounds):
            sent += carry(self.a, self.b, 'Corwin Idlewood')
            sent += carry(self.b, self.a, 'Corwin Tidwell')
            for c in (self.a, self.b):
                c.execute('M.settle()')
        return sent

    def test_out_of_any_party_at_login_the_old_partner_is_forgotten(self):
        # QUEST-13k (11-24: "it thinks i'm with Lenna in a group but i am not")
        self.a = client('Corwin Idlewood', 'Lenna Bumblewit')
        self.a.execute("NS2.store:set('partner', ME, {name = 'Lenna Bumblewit', level = 26, log = {}, done = {}, at = 1}); "
                       "NS2.store:set('partnerPlan', ME, {name = 'Lenna Bumblewit', mode = 'behind', gap = 2.9})")
        self.a.execute("IsInGroup = function() return false end; UnitExists = function() return false end; P.lookParty()")
        self.assertIsNone(self.a.eval("NS2.store:get('partner', ME)"))
        self.assertIsNone(self.a.eval("NS2.store:get('partnerPlan', ME)"))

    def test_a_partners_hello_with_nothing_new_rebuilds_nothing(self):
        # QUEST-13j (his debug 11-24 17:32: 7 of 21 builds started by the partner plan, the mailbox's row 15 s late)
        self.pair()
        at = self.a.eval("NS2.store:get('partnerPlan', ME).at")
        self.a.execute("M.advance(30); P.hello(true)")
        self.b.execute("M.advance(30); P.hello(true)")
        self.talk()
        self.assertEqual(self.a.eval("NS2.store:get('partnerPlan', ME).at"), at)         # nothing new: not set again
        self.assertIsNone(self.a.eval("NS2.Sched.stats.startedBy.partner"))              # his record never rebuilds

    def test_the_link_tells_level_log_and_quests_finished_in_parts(self):
        done = '{' + ', '.join(str(i) for i in range(1000, 1150)) + '}'        # 150 finished: several messages
        self.a = client('Corwin Idlewood', 'Corwin Tidwell', level=7, log='{' + KOBOLDS + '}', done=done)
        self.b = client('Corwin Tidwell', 'Corwin Idlewood')
        sent = self.talk()
        self.assertTrue(all(len(t) <= 255 for t in sent))
        self.assertGreater(len([t for t in sent if t.startswith('D\t')]), 1)
        b = self.b
        self.assertEqual(b.eval("NS2.store:get('partner', ME).name"), 'Corwin Idlewood')
        self.assertEqual(b.eval("NS2.store:get('partner', ME).level"), 7)
        self.assertEqual(b.eval("NS2.store:get('partner', ME).log[7]"), 'o')
        self.assertEqual(b.eval("#NS2.store:get('partner', ME).done"), 150)

    def test_one_behind_catches_up_and_the_one_ahead_waits(self):
        self.pair(a={'level': 4, 'log': '{' + KOBOLDS + '}'}, b={'level': 6, 'log': '{' + KOBOLDS + '}'})
        self.assertEqual(self.a.eval("NS2.store:get('partnerPlan', ME).mode"), 'behind')
        self.assertEqual(self.b.eval("NS2.store:get('partnerPlan', ME).mode"), 'ahead')
        self.b.execute('M.settle(); M.settle()')
        grey = self.b.eval("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'quest:7' then return r.grey end end end)()")
        self.assertEqual(grey, 'Waits: Corwin Idlewood catches up (2.0 levels)')
        note = self.a.eval("(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == 'partner-note' then return r.text end end end)()")
        self.assertEqual(note, 'Catch up: 2.0 levels behind Corwin Tidwell')

    def test_catch_up_her_rows_show_on_his_list_until_caught_up(self):
        # QUEST-13q (11-25: "put it in its own Catch Up: and the rows below it are like indented ... as the person catching
        # up completes them they go away from the rows until we are caught up then we both have the same rows")
        self.pair(a={'level': 4, 'log': '{' + KOBOLDS + '}'}, b={'level': 6, 'log': '{' + KOBOLDS + '}'})
        for _ in range(3):
            self.a.execute('M.advance(6); M.settle()')
            self.talk(2)
        told = self.a.eval("#NS2.Together.catchRows(NS2.errands)")
        self.assertGreater(told, 0)
        rows = "(function() local o = {} for _, r in ipairs(NS2.errands.rows) do if r.section or r.catch then o[#o + 1] = r end end return o end)()"
        self.b.execute(f"T_rows = {rows}")
        self.assertEqual(self.b.eval("T_rows[1].title"), 'Catch up: Corwin · 2.0 levels')
        self.assertEqual(self.b.eval("#T_rows"), told + 1)
        self.assertTrue(self.b.eval("T_rows[2].indent and T_rows[2].grey ~= nil"))
        self.assertEqual(self.b.eval("T_rows[2].title"), self.a.eval("NS2.Together.catchRows(NS2.errands)[1].title"))
        self.assertIn("Corwin's catch-up", self.b.eval("T_rows[2].why"))
        # her rows done: his section says so
        self.b.execute("M.fire('CHAT_MSG_ADDON', 'AF2P', 'C\t9\t1\t1\t', 'PARTY', 'Corwin Idlewood-Normal')")
        self.assertEqual(self.b.eval(f"({rows})[2].title"), "Nothing on Corwin's list now")
        # caught up: no section, the same rows for both
        self.a.execute("T_level = 6; P.hello(true)")
        self.talk()
        self.b.execute('M.settle(); M.settle()')
        self.assertEqual(self.b.eval("NS2.store:get('partnerPlan', ME).mode"), 'together')
        self.assertEqual(self.b.eval(f"#({rows})"), 0)

    def test_a_told_row_keeps_its_commas_and_fits_a_message(self):
        a = client('Corwin Idlewood', 'Corwin Tidwell')
        item = a.eval("NS2.Together.catchItem({title = 'Kill 8 Kobolds, 6 Rats~ 100%', why = string.rep('w', 60), "
                      "place = {map = 1429, x = 0.4, y = 0.6}, name = 'Marshal Dughan'})")
        self.assertLessEqual(len(item), 190)
        back = a.eval(f"NS2.Together.parseCatch({lua_str(item)})[1].title")
        self.assertEqual(back, 'Kill 8 Kobolds, 6 Rats~ 100%')

    def test_too_far_apart_each_goes_alone(self):
        self.pair(a={'level': 6}, b={'level': 12})
        self.assertEqual(self.a.eval("NS2.store:get('partnerPlan', ME).mode"), 'far')

    def test_together_a_shared_quest_is_marked_and_one_to_share_is_a_row_both_ways(self):
        self.pair(a={'log': '{' + KOBOLDS + ', ' + WOLVES + '}'}, b={'log': '{' + KOBOLDS + '}'})
        self.assertEqual(self.a.eval("NS2.store:get('partnerPlan', ME).mode"), 'together')
        for c in (self.a, self.b):
            c.execute('M.settle(); M.settle()')
        rem = "(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == '{}' then return r end end end)()"
        self.assertTrue(self.a.eval(rem.format('quest:7') + ".text").endswith(' · with Corwin Tidwell'))
        share = self.a.eval(rem.format('partner-share:33'))
        self.assertIsNotNone(share, 'no share row')
        self.assertEqual(share['text'], 'Share Wolves Across the Border with Corwin Tidwell')
        self.assertEqual(share['kind'], 'quest-share')
        pick = self.b.eval(rem.format('partner-pick:33'))
        self.assertIsNotNone(pick)
        self.assertIn('(Corwin Idlewood has it)', pick['text'])
        # she shares it: taken at once on his side (QUEST-06d: on his list)
        self.b.execute("T_acc = {}; AcceptQuest = function() T_acc[#T_acc + 1] = true end; GetQuestID = function() return 33 end; "
                       "IsShiftKeyDown = function() return false end; M.fire('QUEST_DETAIL')")
        self.assertEqual(self.b.eval('#T_acc'), 1)

    def test_the_share_press_uses_the_games_share(self):
        self.pair(a={'log': '{' + WOLVES + '}'})
        self.a.execute("T_pushed = 0; QuestLogPushQuest = function() T_pushed = T_pushed + 1 end; "
                       "R = {NS2.Partner.share({steps = {{quest = 33, questTitle = 'Wolves Across the Border'}}})}")
        self.assertEqual(self.a.eval('R[1]'), 'acting')
        self.assertEqual(self.a.eval('T_pushed'), 1)
        self.a.execute("C_QuestLog.IsPushableQuest = function() return false end; "
                       "R = {NS2.Partner.share({steps = {{quest = 33, questTitle = 'Wolves Across the Border'}}})}")
        self.assertEqual(self.a.eval('R[1]'), 'nothing')
        self.assertIn('cannot be shared', self.a.eval('R[2]'))

    def test_a_quest_the_game_will_not_share_is_never_offered(self):
        # QUEST-13p (11-25, her debug: "Sharing a quest did not work": The Glowing Shard, started from an item)
        self.pair(a={'log': '{' + KOBOLDS + ', ' + WOLVES + '}'}, b={'log': '{' + KOBOLDS + '}'})
        self.a.execute("C_QuestLog = C_QuestLog or {}; C_QuestLog.IsPushableQuest = function(id) return id ~= 33 end; "
                       "NS2.Partner.compute()")
        for c in (self.a, self.b):
            c.execute('M.settle(); M.settle()')
        self.assertEqual(self.a.eval("#NS2.store:get('partnerPlan', ME).share"), 0)
        rem = "(function() for _, r in ipairs(NS2.plan.reminders) do if r.id == '{}' then return r end end end)()"
        self.assertIsNone(self.a.eval(rem.format('partner-share:33')))

    def test_together_the_route_takes_only_what_she_can_take_too(self):
        self.pair()
        self.a.execute("RT = NS2.QuestRoute.compute()")
        self.assertGreater(self.a.eval('#RT.take'), 0)
        # she has done them all: none is hers to take, so the route skips each, saying why
        self.a.execute("""local p = NS2.Util and nil
            local cur = NS2.store:get('partner', ME)
            local c = {}
            for k, v in pairs(cur) do c[k] = v end
            c.done = {}
            for _, e in ipairs(NS2.Find.questsHere()) do c.done[#c.done + 1] = e.quest.id end
            NS2.store:set('partner', ME, c)
            NS2.Partner.compute()
            RT2 = NS2.QuestRoute.compute()""")
        self.assertEqual(self.a.eval('#RT2.take'), 0)
        self.assertTrue(self.a.eval("(function() for _, s in ipairs(RT2.skip) do if s.why == \"Corwin Tidwell can't take it\" then "
                                    "return true end end return false end)()"))

    def test_the_leader_weighs_the_adventure_and_tells_the_other(self):
        self.pair(a={'leader': True})
        self.a.execute("""local co = coroutine.create(NS2.Partner.weighAdventure)
            repeat local ok, e = coroutine.resume(co); assert(ok, e) until coroutine.status(co) == 'dead'""")
        adv = self.a.eval("NS2.Partner.state.adventure")
        self.assertIsNotNone(adv)
        self.talk(2)
        self.assertEqual(self.b.eval("NS2.store:get('partner', ME).adventure.map"), adv['map'])
        self.b.execute("NS2.Partner.compute()")
        self.assertEqual(self.b.eval("NS2.store:get('partnerPlan', ME).adventure.map"), adv['map'])

    def test_leaving_the_party_forgets_the_partner(self):
        self.pair()
        self.assertIsNotNone(self.a.eval("NS2.store:get('partner', ME)"))
        self.a.execute("T_partner = nil; M.fire('GROUP_ROSTER_UPDATE')")
        self.assertIsNone(self.a.eval("NS2.store:get('partner', ME)"))
        self.assertIsNone(self.a.eval("NS2.store:get('partnerPlan', ME)"))

    def test_the_quests_tab_says_it(self):
        self.pair(a={'level': 4}, b={'level': 6})
        text = '\n'.join(str(l['text']) for l in self._lines(self.a))
        self.assertIn('Partner: Corwin Tidwell', text)
        self.assertIn('You catch up: 2.0 levels behind', text)

    def test_the_companion_has_the_partner_line(self):
        # QUEST-18d (11-24: "I like the partner line, no collapse")
        self.pair(a={'log': '{' + KOBOLDS + ', ' + WOLVES + '}'}, b={'log': '{' + KOBOLDS + '}'})
        self.assertEqual(self.a.eval("NS2.Companion.partnerText()"), 'with Corwin Tidwell · level with you · 1 shared · 1 to share')
        self.a.execute("NS2.Companion.layout(true)")
        self.assertTrue(self.a.eval("NS2.Companion.widgets.partner:IsShown()"))
        self.pair(a={'level': 4}, b={'level': 6})
        self.assertEqual(self.a.eval("NS2.Companion.partnerText()"), 'with Corwin Tidwell · you catch up: 2.0 levels')

    def test_a_fight_with_the_partner_is_marked_and_the_route_prices_it(self):
        # QUEST-13g ("do 3.", 11-24): fights in the group are marked; together, kills cost what the two's fights took
        self.pair(a={'log': '{' + KOBOLDS + '}'}, b={'log': '{' + KOBOLDS + '}'})
        a = self.a
        self.assertTrue(a.eval("NS2.QuestRoute.partnered()"))
        a.execute("NS2.Pace.startFight(); NS2.Pace.endFight()")
        last = "(function() local d = NS2.Pace.db(); return d.fights[#d.fights] end)()"
        self.assertEqual(a.eval(last + ".g"), 1)
        self.assertEqual(a.eval(last + ".wp"), 1)
        # five kills with her at even level, 10 s each and 2 s recovering; alone 20 s and 5 s
        a.execute("""local d = NS2.Pace.db()
            for i = 1, 5 do d.fights[#d.fights + 1] = {lv = 6, x = 50, k = 1, d = 10, r = 2, g = 1, wp = 1, m = {'Kobold:6'}} end
            for i = 1, 5 do d.fights[#d.fights + 1] = {lv = 6, x = 90, k = 1, d = 20, r = 5, m = {'Kobold:6'}} end""")
        self.assertEqual(a.eval("NS2.QuestRoute.killSecs(0, false, true)"), 12)
        self.assertEqual(a.eval("NS2.QuestRoute.killSecs(0, false)"), 25)
        a.execute("M.inGroup = false")
        self.assertFalse(a.eval("NS2.QuestRoute.partnered()"))

    def test_an_old_partner_gives_way_to_the_one_heard_now(self):
        # QUEST-13h (both debugs 11-24 14:45): the party reads first names only ("Corwin"); Lenna's addon kept Corwin
        # Idlewood from 14:15 and dropped every message of Corwin Tidwell as a third player's
        self.a = client('Lenna Bumblewit', 'Corwin', level=26)
        self.b = client('Corwin Tidwell', 'Lenna Bumblewit', level=26)
        self.a.execute("NS2.store:set('partner', ME, {name = 'Corwin Idlewood', level = 23, log = {}, done = {}, "
                       "at = NS2.Game.now() - 1800})")
        self.assertTrue(self.a.eval("P.inParty('Corwin Idlewood')"))              # the first name alone matches
        for _ in range(6):
            carry(self.b, self.a, 'Corwin Tidwell')
            carry(self.a, self.b, 'Lenna Bumblewit')
            for c in (self.a, self.b):
                c.execute('M.settle()')
        self.assertEqual(self.a.eval("NS2.store:get('partner', ME).name"), 'Corwin Tidwell')
        self.assertEqual(self.a.eval("NS2.store:get('partner', ME).level"), 26)
        self.assertEqual(self.a.eval("NS2.store:get('partnerPlan', ME).mode"), 'together')
        self.assertGreater(self.a.eval("P.state.heard"), 0)
        log = self.a.eval("(function() local o = {} for _, e in ipairs(P.state.log) do o[#o + 1] = e.what end "
                          "return table.concat(o, '|') end)()")
        self.assertIn('partner changed: Corwin Idlewood -> Corwin Tidwell', log)

    def test_a_partner_heard_lately_keeps_the_place(self):
        # partner mode is for two: a third addon user is not heard while the partner speaks
        self.pair(a={'log': '{' + KOBOLDS + '}'}, b={'log': '{' + KOBOLDS + '}'})
        self.a.execute("T_n = P.state.heard; M.fire('CHAT_MSG_ADDON', 'AF2P', 'H\t1\tWARRIOR\t1\t1\t9\t0\t1000\t1429', "
                       "'PARTY', 'Corwin Third-Normal')")
        self.assertEqual(self.a.eval("P.state.heard - T_n"), 0)
        self.assertEqual(self.a.eval("NS2.store:get('partner', ME).name"), 'Corwin Tidwell')

    def test_the_addon_with_more_measured_play_weighs_the_adventure(self):
        # QUEST-13i ("3. yes", 11-24): hers led with nothing measured
        self.a = client('Corwin Idlewood', 'Corwin Tidwell', leader=False)
        self.b = client('Corwin Tidwell', 'Corwin Idlewood', leader=True)
        self.a.execute("NS2.Pace.measured = function() return 500 end")
        self.b.execute("NS2.Pace.measured = function() return 3 end")
        self.talk()
        self.assertTrue(self.a.eval("P.leads()"))
        self.assertFalse(self.b.eval("P.leads()"))
        self.assertEqual(self.b.eval("NS2.store:get('partner', ME).measured"), 500)
        self.b.execute("NS2.Pace.measured = function() return 500 end; P.hello(true)")   # level: the party leader's
        self.talk()
        self.assertTrue(self.b.eval("P.leads()"))
        self.assertFalse(self.a.eval("P.leads()"))

    def test_send_debug_shows_the_partys_names_as_read(self):
        self.pair()
        d = "NS2.Partner.debug()"
        self.assertEqual(self.a.eval(d + ".units[1].first"), 'Corwin Tidwell')
        self.assertEqual(self.a.eval(d + ".me"), 'Corwin Idlewood')

    def _lines(self, c):
        t = c.eval("NS2.QuestsPage.partnerLines()")
        return [t[i] for i in range(1, len(t) + 1)]


if __name__ == '__main__':
    unittest.main()
