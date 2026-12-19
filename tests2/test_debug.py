"""The debug button (the player, 11-16): one press saves everything into the saved file and reloads; the
report reads back in debug_report.py."""
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from base import ROOT, ADDON
from replay import TO_LUA

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class DebugTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("""M.give(6948, 1); M.give(2589, 20)
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()""")

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_settings_button_asks_what_went_wrong_then_send_saves_and_reloads_by_its_own_macro(self):
        # ReloadUI() from addon code is blocked (11-16): Send is secure and its macro is /reload. OTHER-14g (11-22: "one big
        # text box i can write in as much as i want ... just one with 'What went wrong?'"): one box, many lines, no limit
        self.lua.execute("NS2.SettingsPage.show(); local b = NS2.SettingsPage.widgets.debug; b.scripts.OnClick(b)")
        self.assertTrue(self.ev('NS2.SettingsPage.askWidgets.frame:IsShown()'))
        self.assertIsNone(self.ev('ArthasForever2DB.debug'))                     # nothing saved by opening it
        self.assertEqual(self.ev('#NS2.SettingsPage.QUESTIONS'), 1)
        self.assertEqual(self.ev('NS2.SettingsPage.QUESTIONS[1].text'), 'What went wrong?')
        long = 'at the crafter ' * 60                                             # 900 letters: all of it kept
        self.lua.execute("local A = NS2.SettingsPage.askWidgets; A.boxes.wrong:SetText('  %s ')" % long)
        self.lua.execute("local s = NS2.SettingsPage.askWidgets.send; "
                         "s.scripts.PreClick(s, 'LeftButton', true); s.scripts.PreClick(s, 'LeftButton', false); M.settle()")
        self.assertEqual(self.ev('#ArthasForever2DB.debug'), 1)                  # one report a click
        self.assertEqual(self.ev('ArthasForever2DB.debug[1].reason'), 'settings button')
        self.assertEqual(self.ev('ArthasForever2DB.debug[1].answers.wrong'), long.strip())
        self.assertEqual(self.ev("NS2.SettingsPage.askWidgets.send:GetAttribute('macrotext')"), '/reload')
        self.assertEqual(self.ev('M.reloads'), 0)                               # never ReloadUI() from code
        self.assertIsNotNone(self.ev('ArthasForever2DB.debug[1].snapshot'))
        # OTHER-14h: the plan's own record of where he stands goes with the live one
        self.assertEqual(self.ev('ArthasForever2DB.debug[1].whereFact.v.zone'), self.ev('ArthasForever2DB.debug[1].where.zone'))
        self.assertGreater(self.ev('#ArthasForever2DB.debug[1].readouts.plan'), 0)

    def test_the_questions_wait_for_the_end_of_a_fight(self):
        self.lua.execute("InCombatLockdown = function() return true end; NS2.SettingsPage.show(); "
                         "local b = NS2.SettingsPage.widgets.debug; b.scripts.OnClick(b)")
        self.assertIsNone(self.ev('NS2.SettingsPage.askWidgets.frame'))

    def test_typed_it_saves_and_asks_for_a_reload(self):
        self.lua.execute("M.printed = {}; SlashCmdList.ARTHASFOREVERTWO('debug'); M.settle()")
        self.assertEqual(self.ev('#ArthasForever2DB.debug'), 1)
        self.assertIn('type /reload', ' | '.join(self.ev('M.printed').values()))

    def test_only_the_newest_report_is_kept(self):
        # UI-46: each carries a snapshot of several MB
        for _ in range(3):
            self.lua.execute("NS2.Debug.save('x'); M.settle()")
        self.assertEqual(self.ev('#ArthasForever2DB.debug'), 1)

    def test_the_addons_own_errors_and_chat_are_kept(self):
        self.lua.execute("NS2.Game.say('hello there')")
        self.lua.execute("NS2.Debug.save('x'); M.settle()")
        chat = [c['text'] for c in self.ev('ArthasForever2DB.debug[1].chat').values()]
        self.assertTrue(any('hello there' in c for c in chat))

    def test_the_chat_and_the_houses_calls_outlive_a_reload(self):
        # 11-17: a reload at 13:19 lost the first half of the visit from the report
        self.lua.execute("NS2.Game.say('Bought 10 Mild Spices for 18c'); NS2.Debug.house = {}; NS2.Debug.chat = {}")
        self.lua.execute("M.fire('AUCTION_HOUSE_SHOW')")
        self.lua.execute("NS2.Debug.collect('test')")
        r = 'ArthasForever2DB.debug[1]'
        chat = [e['text'] for e in self.ev(f'{r}.chat').values()]
        self.assertIn('Bought 10 Mild Spices for 18c', chat)
        whats = [e['what'] for e in self.ev(f'{r}.houseLog').values()]
        self.assertIn('AUCTION_HOUSE_SHOW', whats)

    def test_builds_wait_for_a_queued_read(self):
        # 11-17: the plan saw the Crawler Claws nowhere between the mail and the bags' read: "Buy 11" again
        self.lua.execute("""
            T = {}
            T.rev = NS2.planRev
            NS2.store:set('identity', NS2.Game.charKey(), {money = 999, level = 20})
            NS2.Readers.soon('bags', 1.2)
            for i = 1, 8 do M.advance(0.1) end
            T.mid = NS2.planRev
            for i = 1, 20 do M.advance(0.1) end
            T.after = NS2.planRev
        """)
        self.assertEqual(self.ev('T.mid'), self.ev('T.rev'))                    # waiting on the bags' read
        self.assertGreater(self.ev('T.after'), self.ev('T.rev'))

    def test_a_plans_vendor_sales_are_noted_for_the_next_plans_gold(self):
        # MONEY-24a: written when it moves by 1s or more, or the town changes
        self.lua.execute("""
            T = {}
            local me = NS2.Game.charKey()
            NS2.Pos.town = function() return T.town end
            T.plan = function(v) return {stacks = {x = {stack = {char = me, place = 'bank'}, parts = {{fate = 'vendor', value = v}}}}} end
            T.town = 'Stormwind City'
            NS2.Sched.noteSales(T.plan(2150)); T.a = NS2.store:get('saleIncome', me)
            NS2.Sched.noteSales(T.plan(2180)); T.b = NS2.store:get('saleIncome', me)
            T.town = nil
            NS2.Sched.noteSales(T.plan(2150)); T.c = NS2.store:get('saleIncome', me)
        """)
        self.assertEqual(self.ev('T.a.gold'), 2150)
        self.assertEqual(self.ev('T.a.town'), 'Stormwind City')
        self.assertEqual(self.ev('T.b.gold'), 2150)                               # 30c moved: not written again
        self.assertEqual(self.ev('T.c.gold'), 0)                                  # out of town: nothing coming

    def test_the_games_addon_list_is_in_the_report(self):
        # OTHER-14b (11-21: "something keeps disabling the questie add-on, can you figure oout why?"): what the game
        # says of each addon, read the way the game answers
        self.lua.execute("""
            local list = {{'ArthasForever2', 'Arthas Forever 2', true, nil, 2, {}},
                          {'Questie', 'Questie', false, 'DEP_DISABLED', 0, {'QuestieDB'}}}
            C_AddOns = {GetNumAddOns = function() return #list end,
                GetAddOnInfo = function(i) local a = list[i]; return a[1], a[2], '', a[3], a[4] end,
                IsAddOnLoaded = function(i) return list[i][3] end,
                GetAddOnEnableState = function(name, who)
                    for _, a in ipairs(list) do if a[1] == name and who then return a[5] end end
                end,
                GetAddOnDependencies = function(i) return unpack(list[i][6]) end}
            NS2.Debug.save('x'); M.settle()
        """)
        a = self.ev('ArthasForever2DB.debug[1].addons')
        self.assertEqual((a[1]['name'], a[1]['loaded'], a[1]['state']), ('ArthasForever2', True, '2'))
        self.assertIsNone(a[1]['deps'])
        q = a[2]
        self.assertEqual((q['name'], q['loaded'], q['reason'], q['state'], q['deps'][1]),
                         ('Questie', False, 'DEP_DISABLED', '0', 'QuestieDB'))
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertIn('Addons in the game: 2, 1 loaded', r.stdout, r.stdout + r.stderr)
        self.assertIn('not loaded: Questie (reason DEP_DISABLED, on/off for this character 0, loadable False, needs QuestieDB)',
                      r.stdout)

    def test_every_addons_blocks_and_switch_offs_are_kept_over_reloads(self):
        # OTHER-14d (11-22: "in the dungeon wow disabled my partner's addon"; "it disabled autmatically all the addons that were
        # tied to arthas ... waypoint and shortest path as well")
        self.lua.execute("""
            C_AddOns = {DisableAddOn = function(name, char) T_off = name end}
            NS2.Debug.disableWatched = nil; NS2.Debug.watchDisable()
            M.fire('ADDON_ACTION_FORBIDDEN', 'ShortestPathForever', 'UNKNOWN()')
            C_AddOns.DisableAddOn('WaypointUI')
        """)
        self.assertEqual(self.ev('T_off'), 'WaypointUI')                               # the game's own call still runs
        self.assertEqual(self.ev("NS2.store:log('blocked')[1].addon"), 'ShortestPathForever')
        self.assertEqual(self.ev("NS2.store:log('addonsOff')[1].addon"), 'WaypointUI')
        self.assertEqual(self.ev("ArthasForever2DB.logs.addonsOff.items[1].what"), 'DisableAddOn')   # in the saved file
        self.lua.execute("NS2.Debug.save('x'); M.settle()")
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertIn('forbidden: ShortestPathForever UNKNOWN()', r.stdout, r.stdout + r.stderr)
        self.assertIn('Addons switched off (kept over reloads): 1', r.stdout)
        self.assertIn('WaypointUI by', r.stdout)

    def test_a_block_in_our_name_turns_the_games_taint_log_on_and_says_press_ignore(self):
        # OTHER-14e (11-22, his partner: "keep getting popups that arthasforever2 has been blocked from an action only available
        # to the Blizzare UI, and its forcing me to disable it")
        self.lua.execute("""
            T_cvars = {taintLog = '0', GamePadEnable = '1'}
            C_CVar = {GetCVar = function(k) return T_cvars[k] end, SetCVar = function(k, v) T_cvars[k] = v; return true end}
            Enum = Enum or {}; Enum.InputDeviceInterfaceType = {Mkb = 0, Gamepad = 1}
            C_InputInterfaceStyle = {GetCurrentStyle = function() return 1 end}
            M.printed = {}
            M.fire('ADDON_ACTION_FORBIDDEN', 'SomeOtherAddon', 'UNKNOWN()')
        """)
        self.assertEqual(self.ev('T_cvars.taintLog'), '0')                               # another addon's: left alone
        self.lua.execute("M.fire('ADDON_ACTION_FORBIDDEN', 'ArthasForever2', 'SetPreferredGamepadInteractTarget()')")
        self.assertEqual(self.ev('T_cvars.taintLog'), '1')
        said = self.ev("table.concat(M.printed, '|')")
        self.assertIn('press Ignore, not Disable', said)
        self.assertIn('taint log is on', said)
        self.lua.execute("M.printed = {}; M.fire('ADDON_ACTION_FORBIDDEN', 'ArthasForever2', 'SetPreferredGamepadInteractTarget()')")
        self.assertEqual(self.ev("#M.printed"), 0)                                        # said once
        self.assertIn('/reload', said)                                                   # OTHER-14j: gamepad style
        self.assertEqual(self.ev("NS2.Debug.inputState().style"), 'Gamepad')
        self.assertEqual(self.ev("NS2.Debug.inputState().gamePad"), '1')

    def test_in_gamepad_style_another_addons_box_gets_one_line_ignore_then_reload(self):
        # OTHER-14j (11-24: "disabling everything but in a bad way like it was stuck")
        self.lua.execute("""
            C_CVar = {GetCVar = function() return '1' end, SetCVar = function() return true end}
            Enum = Enum or {}; Enum.InputDeviceInterfaceType = {Mkb = 0, Gamepad = 1}
            T_style = 0
            C_InputInterfaceStyle = {GetCurrentStyle = function() return T_style end}
            M.printed = {}
            M.fire('ADDON_ACTION_FORBIDDEN', 'ShortestPathForever', 'TargetNearestEnemy()')
        """)
        self.assertEqual(self.ev("#M.printed"), 0)                                        # mouse and keyboard: nothing
        self.lua.execute("T_style = 1; M.fire('ADDON_ACTION_BLOCKED', 'ShortestPathForever', 'UseAction()')")
        self.assertEqual(self.ev("#M.printed"), 0)                                        # no box for a blocked one
        self.lua.execute("M.fire('ADDON_ACTION_FORBIDDEN', 'ShortestPathForever', 'TargetNearestEnemy()')")
        said = self.ev("table.concat(M.printed, '|')")
        self.assertIn("in ShortestPathForever's name", said)
        self.assertIn('press Ignore, not Disable', said)
        self.assertIn('/reload', said)
        self.lua.execute("M.printed = {}; M.fire('ADDON_ACTION_FORBIDDEN', 'ForeverCore', 'SetPreferredGamepadInteractTarget()')")
        self.assertEqual(self.ev("#M.printed"), 0)                                        # once a session

    def test_in_gamepad_style_game_values_carrying_an_addons_name_are_kept_once(self):
        # OTHER-14o (11-26, his partner: "caught it in action, forcing us to disable the addon right now")
        self.lua.execute("""
            Enum = Enum or {}; Enum.InputDeviceInterfaceType = {Mkb = 0, Gamepad = 1}
            T_style = 0
            C_InputInterfaceStyle = {GetCurrentStyle = function() return T_style end}
            GamepadMode = {FrameControlsManager = {isUIFocused = false, shownFrames = {}}}
            T_taint, T_gtaint = {}, {}
            issecurevariable = function(t, k)
                if type(t) == 'string' then
                    if T_gtaint[t] then return false, T_gtaint[t] end
                    return true
                end
                local by = T_taint[t] and T_taint[t][k]
                if by then return false, by end
                return true
            end
            T_taint[GamepadMode.FrameControlsManager] = {isUIFocused = 'ArthasForever2'}
            M.fire('QUEST_FINISHED'); M.advance(3)
        """)
        self.assertEqual(self.ev("#NS2.store:log('taintSeen')"), 0)                  # not gamepad style: no look
        self.lua.execute("T_style = 1; M.fire('QUEST_GREETING'); M.advance(0.05)")
        self.assertEqual(self.ev("#NS2.store:log('taintSeen')"), 0)                  # a moment after, out of the event
        self.lua.execute("M.advance(0.2)")
        t = "NS2.store:log('taintSeen')[1]"
        self.assertEqual(self.ev(t + '.path'), 'GamepadMode.FrameControlsManager.isUIFocused')
        self.assertEqual(self.ev(t + '.by'), 'ArthasForever2')
        self.assertEqual(self.ev(t + '.why'), 'QUEST_GREETING')
        self.assertEqual(self.ev(t + '.what'), 'boolean false')
        self.assertEqual(self.ev(t + '.events[#' + t + '.events].what'), 'QUEST_GREETING')
        self.lua.execute("M.fire('QUEST_FINISHED'); M.advance(3)")
        self.assertEqual(self.ev("#NS2.store:log('taintSeen')"), 1)                  # the same value: once a session
        # a block: looked over at once, and the game's globals once
        self.lua.execute("""
            UnitExists = UnitExists or function() return false end; SomeAddonFrame = {}
            T_gtaint.UnitExists = 'SomeAddon'; T_gtaint.SomeAddonFrame = 'SomeAddon'
            T_taint[GamepadMode.FrameControlsManager].shownFrames = 'ForeverCore'
            M.fire('ADDON_ACTION_FORBIDDEN', 'ForeverCore', 'SetPreferredGamepadInteractTarget()'); M.advance(0.01)
        """)
        paths = self.ev("(function() local o = {} for _, x in ipairs(NS2.store:log('taintSeen')) do o[#o + 1] = x.path end "
                        "return table.concat(o, '|') end)()")
        self.assertIn('GamepadMode.FrameControlsManager.shownFrames', paths)
        self.assertIn('_G.UnitExists', paths)
        self.assertNotIn('SomeAddonFrame', paths)                                     # its own name: left out
        self.lua.execute("NS2.Debug.save('x'); M.settle()")
        self.assertEqual(self.ev("#NS2.store.db.debug[1].taintSeen"), 3)
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertIn("Game values carrying an addon's name (OTHER-14o", r.stdout, r.stdout + r.stderr)
        self.assertIn('after QUEST_GREETING: GamepadMode.FrameControlsManager.isUIFocused by ArthasForever2 (boolean false)',
                      r.stdout)
        self.assertIn('the game just before: ', r.stdout)

    def test_a_block_is_saved_with_what_of_ours_ran_before_it(self):
        # OTHER-14l (11-24: "disabled shortest path and it still forced me to disable arthasforever addon")
        self.lua.execute("""
            C_CVar = {GetCVar = function() return '1' end, SetCVar = function() return true end}
            C_SuperTrack = {SetSuperTrackedQuestID = function() end, GetSuperTrackedQuestID = function() return 0 end}
            NS2.Game.call('C_SuperTrack.GetSuperTrackedQuestID')
            NS2.Game.call('C_SuperTrack.SetSuperTrackedQuestID', 26727)
            M.fire('ADDON_ACTION_FORBIDDEN', 'SomeOtherAddon', 'UNKNOWN()')
        """)
        self.assertEqual(self.ev("#NS2.store:log('blockTrail')"), 0)                      # not ours, not gamepad style
        self.lua.execute("M.fire('ADDON_ACTION_FORBIDDEN', 'ArthasForever2', 'SetPreferredGamepadInteractTarget()')")
        t = "NS2.store:log('blockTrail')[1]"
        self.assertEqual(self.ev(t + '.fn'), 'SetPreferredGamepadInteractTarget()')
        self.assertEqual(self.ev(f'#{t}.calls'), 1)                                        # the read is not kept
        self.assertEqual(self.ev(f'{t}.calls[1].what'), 'C_SuperTrack.SetSuperTrackedQuestID')
        self.assertEqual(self.ev(f'{t}.calls[1].d'), '26727')
        self.lua.execute("M.advance(40); M.fire('ADDON_ACTION_FORBIDDEN', 'ArthasForever2', 'UseAction()')")
        self.assertEqual(self.ev("#NS2.store:log('blockTrail')[2].calls"), 0)              # 30 s back only
        self.lua.execute("NS2.Debug.save('x'); M.settle()")
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertIn('What the addon did before each block', r.stdout, r.stdout + r.stderr)
        self.assertIn('s before: C_SuperTrack.SetSuperTrackedQuestID 26727', r.stdout)
        self.assertIn('nothing of ours in the 30 s before', r.stdout)

    def test_each_login_notes_the_addons_that_are_off(self):
        # OTHER-14d (11-22: "game automatcally disable this addon and all addons we use except one for all")
        self.lua.execute("""
            local list = {{'ArthasForever2', true, nil}, {'ShortestPathForever', false, 'DISABLED'}, {'Questie', false, 'DISABLED'}}
            C_AddOns = {GetNumAddOns = function() return #list end,
                GetAddOnInfo = function(i) return list[i][1], list[i][1], '', list[i][2], list[i][3] end,
                IsAddOnLoaded = function(i) return list[i][2] end}
            NS2.Debug.noteLogin()
        """)
        last = "NS2.store:log('addonsAtLogin')[#NS2.store:log('addonsAtLogin')]"
        self.assertEqual(self.ev(last + '.off'), 'Questie:DISABLED, ShortestPathForever:DISABLED')
        self.lua.execute("NS2.Debug.save('x'); M.settle()")
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertIn('Addons off at each login', r.stdout, r.stdout + r.stderr)
        self.assertIn('Questie:DISABLED, ShortestPathForever:DISABLED', r.stdout)

    def test_the_report_says_what_started_the_plans_builds(self):
        # OTHER-14c (11-21, Ashgrove's stutter report: the plan ran in nearly every frame of 47 minutes)
        self.lua.execute("local b = NS2.Sched.stats.builds; T_before = b; M.give(2589, 5); M.fire('BAG_UPDATE_DELAYED', 0); M.settle()")
        self.assertGreater(self.ev('NS2.Sched.stats.builds'), self.ev('T_before'))
        self.lua.execute("NS2.Debug.save('x'); M.settle()")
        rp = self.ev('ArthasForever2DB.debug[1].replans')
        self.assertGreaterEqual(rp['builds'], 2)
        self.assertGreaterEqual(rp['startedBy']['bags'] or 0, 1)
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertIn('Plan builds this session: ', r.stdout, r.stdout + r.stderr)
        self.assertRegex(r.stdout, r'started by .*\n  .*bags \d+')

    def test_the_report_reads_back(self):
        self.lua.execute("NS2.Debug.save('from a test'); M.settle()")
        self.lua.execute(TO_LUA)
        text = 'ArthasForever2DB = ' + self.ev('toLua(ArthasForever2DB)') + '\n'
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / 'ArthasForever2.lua'
            path.write_text(text, encoding='utf-8')
            r = subprocess.run([sys.executable, str(ROOT / 'debug_report.py'), '--file', str(path)],
                               capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn('(from a test)', r.stdout)
        self.assertIn('Replay of its snapshot: the planner decides the same here.', r.stdout)


if __name__ == '__main__':
    unittest.main()


class FromServerTests(unittest.TestCase):
    """debug_report.py --from <name> (the player, 11-16: his partner's reports): what her desktop app uploaded, read
    on the server, exact Lua and all."""
    def test_a_report_from_the_server_reads_with_its_answers(self):
        import io, json, types
        from contextlib import redirect_stdout
        from unittest import mock
        sys.path.insert(0, str(ROOT))
        from forever import sync
        import debug_report
        report = {'at': 1794870000, 'char': 'Corwin Tidwell-R', 'version': '2.0.0', 'reason': 'settings button',
                  'answers': {'doing': 'selling', 'happened': 'quest items listed'}, 'errors': [], 'rows': [],
                  'chat': [{'at': 1, 'text': 'line one\nline two'}]}
        rec = {'char': report['char'], 'at': report['at'], 'lua': sync.lua_exact(report)}
        calls = []
        def ssh(cfg, cmd):
            calls.append(cmd)
            return '1794870000-Corwin_Tidwell-R.json.gz' if cmd.startswith('sudo -u arthas sh') else json.dumps(rec)
        fake = types.SimpleNamespace(publish_config=lambda: {}, ssh=ssh)
        out = io.StringIO()
        with mock.patch.dict(sys.modules, {'build_app': fake}), redirect_stdout(out):
            self.assertEqual(debug_report.main(['--from', 'Partner']), 0)
        text = out.getvalue()
        self.assertIn('What were you doing?\n    selling', text)                  # each answer under its question
        self.assertIn('What happened instead?\n    quest items listed', text)
        self.assertIn('/debug/Partner', calls[0])
