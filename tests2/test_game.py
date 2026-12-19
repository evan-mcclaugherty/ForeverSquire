"""The whole addon in the mock client (tests/wow_mock.lua): readers fill the facts at login, the plan
is built a slice at a time once the facts settle, /af works, actions hear their events, and a
snapshot taken in the 'game' replays in the plain core."""
import tempfile
import unittest
from pathlib import Path

from base import ROOT, ADDON, HELPERS, core_runtime, load_saved
from replay import TO_LUA

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()

KEEP_HEARTH = """
NS2.Rules.add{id = 'T-KIT', title = 'The field kit stays in the bags',
    wants = function(ctx) ctx:keep{item = '6948', where = 'bags', tier = 'fight'} end}
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GameTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2')
            M.fire('PLAYER_LOGIN')
            M.fire('PLAYER_ENTERING_WORLD')
            M.settle()
        """)

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_login_reads_who_and_what(self):
        self.login("M.give(6948, 1); M.give(2589, 20); M.equipped[1] = 1234")
        key = 'Corwin Idlewood-Normal'
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.identity['{key}'].v.money"), 50000)
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.identity['{key}'].v.class"), 'DRUID')
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.bags['{key}'].v[0].items[1].item"), '6948')
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.bags['{key}'].v[0].items[2].count"), 20)
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.equipped['{key}'].v[1].item"), '1234')

    def test_a_day_old_debug_copy_and_snapshot_go_at_load(self):
        # OTHER-11b (11-22: "why is our addon in game memory 250MB?")
        self.login("""local now = M.server
            ArthasForever2DB = {facts = {},
                debug = {{at = now - 2 * 86400, char = 'x', snapshot = {facts = {}}}},
                snaps = {{now = now - 2 * 86400, facts = {}}}}""")
        self.assertIsNone(self.ev('ArthasForever2DB.debug[1].snapshot'))
        self.assertTrue(self.ev('ArthasForever2DB.debug[1].snapshotAged'))
        self.assertEqual(self.ev('ArthasForever2DB.debug[1].char'), 'x')                 # the report's own lines stay
        self.assertIsNone(self.ev('ArthasForever2DB.snaps[1]'))

    def test_why_still_explains_with_the_background_builds_quiet(self):
        # OTHER-11a: the background builds write no "why" lines; /af why builds once with them
        self.login("M.give(6948, 1)")
        self.assertFalse(self.ev('NS2.Planner.TRACE'))
        n = self.ev('#M.printed')
        self.lua.execute("SlashCmdList.ARTHASFOREVERTWO('why 6948')")
        out = ' | '.join(self.ev(f'M.printed[{i}]') or '' for i in range(n + 1, self.ev('#M.printed') + 1))
        self.assertIn('wants', out, out)
        self.assertFalse(self.ev('NS2.Planner.TRACE'))

    def test_an_empty_realm_name_never_files_a_second_character(self):
        # OTHER-15 (11-20: "Sparkwright is on here twice": an empty realm all session after a /reload)
        key = 'Corwin Idlewood-Normal'
        self.login("""ArthasForever2DB = {facts = {
                identity = {['Corwin Idlewood-Normal'] = {v = {name = 'Corwin Idlewood', class = 'DRUID'}, at = 1, src = 'live'},
                            ['Corwin Idlewood-'] = {v = {name = 'Corwin Idlewood', class = 'DRUID'}, at = 2, src = 'live'}},
                bags = {['Corwin Idlewood-'] = {v = {}, at = 2, src = 'live'}}},
            hud = {default = 'off', char = {['Corwin Idlewood-'] = true}}}
            GetRealmName = function() return '' end""")
        self.assertIsNone(self.ev("ArthasForever2DB.facts.identity['Corwin Idlewood-']"))     # the duplicate is gone
        self.assertIsNone(self.ev("ArthasForever2DB.facts.bags['Corwin Idlewood-']"))
        self.assertIsNone(self.ev("ArthasForever2DB.hud.char['Corwin Idlewood-']"))
        self.assertEqual(self.ev('NS2.Game.charKey()'), key)                                 # his saved realm
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.identity['{key}'].v.money"), 50000) # read under it

    def test_a_leveler_kept_under_an_empty_realm_names_the_real_character_again(self):
        # OTHER-15a (11-20: "still not auto leveling engineering": the Yes was kept as "Corwin Sparkwright-")
        self.login("""ArthasForever2DB = {facts = {
                identity = {['Corwin Idlewood-Normal'] = {v = {name = 'Corwin Idlewood', class = 'DRUID'}, at = 1, src = 'live'}},
                settings = {account = {v = {levelers = {Engineering = 'Corwin Idlewood-', Tailoring = 'Corwin Idlewood-Normal'},
                    cook = 'Corwin Idlewood-'}, at = 1, src = 'live'}}}}""")
        acct = "ArthasForever2DB.facts.settings.account.v"
        self.assertEqual(self.ev(f"{acct}.levelers.Engineering"), 'Corwin Idlewood-Normal')
        self.assertEqual(self.ev(f"{acct}.levelers.Tailoring"), 'Corwin Idlewood-Normal')
        self.assertEqual(self.ev(f"{acct}.cook"), 'Corwin Idlewood-Normal')

    def test_the_realm_the_game_gave_stands_in_when_it_goes_empty(self):
        self.login()
        self.lua.execute("GetRealmName = function() return '' end")
        self.assertEqual(self.ev('NS2.Game.charKey()'), 'Corwin Idlewood-Normal')

    def test_money_changes_reach_the_fact(self):
        self.login()
        self.lua.execute('M.setMoney(70000); M.settle()')
        self.assertEqual(self.ev("ArthasForever2DB.facts.identity['Corwin Idlewood-Normal'].v.money"), 70000)

    def test_the_keyring_is_never_read_and_the_reagent_bag_is_marked(self):
        self.login("""
            KEYRING_CONTAINER = -2; NUM_TOTAL_EQUIPPED_BAG_SLOTS = 5
            M.bags[5] = {[1] = {itemID = 2589, count = 7}}
            M.bags[-2] = {[1] = {itemID = 6948, count = 1}}
            local slots, info = C_Container.GetContainerNumSlots, C_Container.GetContainerItemInfo
            C_Container.GetContainerNumSlots = function(bag)
                if bag == 5 then return 12 elseif bag == -2 then return 32 end
                return slots(bag)
            end
            C_Container.GetContainerItemInfo = function(bag, slot)
                if bag == 5 or bag == -2 then
                    local s = M.bags[bag][slot]
                    return s and {itemID = s.itemID, stackCount = s.count, hyperlink = '|Hitem:' .. s.itemID .. '|h[x]|h'}
                end
                return info(bag, slot)
            end
        """)
        bags = "ArthasForever2DB.facts.bags['Corwin Idlewood-Normal'].v"
        self.assertIsNone(self.ev(f'{bags}[-2]'))
        self.assertTrue(self.ev(f'{bags}[5].reagent'))
        self.assertEqual(self.ev(f'{bags}[5].items[1].count'), 7)
        self.assertIsNone(self.ev(f'{bags}[0].reagent'))

    def test_the_bags_wait_until_the_client_is_ready(self):
        self.login("M.worldDown = true; M.give(6948, 1)")
        self.assertIsNone(self.ev("ArthasForever2DB.facts.bags"))
        self.lua.execute("M.worldDown = false; M.bagChanged(); M.settle()")
        self.assertIsNotNone(self.ev("ArthasForever2DB.facts.bags['Corwin Idlewood-Normal']"))

    def test_the_plan_follows_the_facts(self):
        self.login(KEEP_HEARTH + "M.give(6948, 1)")
        self.assertEqual(self.ev('NS2.plan.wants[1].status'), 'met')
        self.lua.execute("M.give(6948, -1); M.bagChanged(); M.settle()")
        self.assertEqual(self.ev('NS2.plan.wants[1].status'), 'missing')

    def test_a_slow_build_finishes_while_facts_keep_changing(self):
        # Q-OTHER-22 (11-16): in the real client the build takes many frames, and the gear values (Game/Value.lua) write a score
        # every frame; restarting on each change meant no plan ever came ("Getting your list ready").
        self.login(KEEP_HEARTH + "M.give(6948, 1)")
        self.lua.execute("""
            local ms = 0
            debugprofilestop = function() ms = ms + 1; return ms end      -- 4 ms a frame: a few steps each
            NS2.Planner.SLICE = 1
            NS2.plan = nil
            local n = 0
            local f = CreateFrame('Frame')
            f:SetScript('OnUpdate', function() n = n + 1; NS2.store:set('score', 'x|' .. n, {value = n}) end)
            NS2.store:set('bags', 'Corwin Idlewood-Normal', NS2.store:get('bags', 'Corwin Idlewood-Normal'))
            NS2.Sched.dirty()
            -- the point is that it finishes, not how fast: each rule adds a slice here (41 frames on 11-17)
            for i = 1, 100 do M.advance(0.1); if NS2.plan then break end end
        """)
        self.assertIsNotNone(self.ev('NS2.plan'))
        self.assertIsNotNone(self.ev('NS2.errands'))

    def test_no_plan_in_combat(self):
        self.login(KEEP_HEARTH + "M.give(6948, 1)")
        self.lua.execute("InCombatLockdown = function() return true end; M.give(6948, -1); M.bagChanged(); M.settle()")
        self.assertEqual(self.ev('NS2.plan.wants[1].status'), 'met')
        self.lua.execute("InCombatLockdown = function() return false end; M.settle()")
        self.assertEqual(self.ev('NS2.plan.wants[1].status'), 'missing')

    def test_af_why_and_plan(self):
        self.login(KEEP_HEARTH + "M.give(6948, 1)")
        self.lua.execute("M.printed = {}; SlashCmdList.ARTHASFOREVERTWO('why 6948'); SlashCmdList.ARTHASFOREVERTWO('plan')")
        printed = '\n'.join(self.ev('M.printed').values())
        self.assertIn('[T-KIT] Corwin Idlewood wants 1 of 6948 (bags, fight)', printed)
        self.assertIn('claims 1 from Corwin Idlewood bags 0/1', printed)
        self.assertRegex(printed, r'\d+ wants \(.*met \d+.*\), \d+ reminders, 0 rule errors')

    def test_actions_hear_their_events(self):
        self.login("""
            T = {acts = 0}
            NS2.Exec.define{name = 'take', events = {'BAG_UPDATE_DELAYED'}, timeout = 3,
                act = function() T.acts = T.acts + 1 end, confirm = function() return true end}
        """)
        self.assertEqual(self.ev("(NS2.Exec.press('take', {}))"), 'acting')
        self.lua.execute("M.bagChanged()")
        self.assertIsNone(self.ev('NS2.Exec.busy'))

    def test_a_give_up_is_logged_never_a_snapshot(self):
        # UI-46 (11-17 stutter report: 254-298 ms frames when a vendor or the mail refused with the bags full)
        self.login("""
            NS2.Exec.define{name = 'stuck', events = {'MAIL_SEND_SUCCESS'}, timeout = 1, retries = 0,
                act = function() end, confirm = function() return true end}
        """)
        self.lua.execute("M.printed = {}; NS2.Exec.press('stuck', {}); M.settle()")
        self.assertIn('stuck gave up: no answer', '\n'.join(self.ev('M.printed').values()))
        self.assertIsNone(self.ev('ArthasForever2DB.snaps[1]'))
        log = 'ArthasForever2DB.logs.giveup.items'
        self.assertEqual(self.ev(f'{log}[#{log}].action'), 'stuck')
        self.assertEqual(self.ev(f'{log}[#{log}].why'), 'no answer')

    def test_a_snapshot_pairs_the_facts_with_their_own_plan(self):
        """Taken right after a change, before the rebuild: it rebuilds first."""
        self.login(KEEP_HEARTH + "M.give(6948, 1)")
        self.lua.execute("NS2.Readers.bags(); M.give(6948, -1); NS2.Readers.bags(); NS2.snap('quick')")
        self.assertEqual(self.ev("ArthasForever2DB.snaps[1].decisions.wants[1].status"), 'missing')

    def test_a_snapshot_from_the_game_replays_in_the_plain_core(self):
        self.login(KEEP_HEARTH + "M.give(6948, 1); M.give(2589, 20)")
        self.lua.execute("SlashCmdList.ARTHASFOREVERTWO('snap checking')")
        # what the client writes at /reload
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            lua = core_runtime(prelude=HELPERS + KEEP_HEARTH.replace('NS2', 'NS'))
            env = load_saved(lua, path)
            snap = env['ArthasForever2DB']['snaps'][1]
            self.assertEqual(snap['reason'], 'checking')
            same = lua.eval('function(snap) local _, same = NS.Snapshot.replay(snap); return same end')(snap)
        self.assertTrue(same)


if __name__ == '__main__':
    unittest.main()
