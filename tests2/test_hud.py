"""FARM-40 (11-20: "what if we built a HUD on the screen? that JUST showed the Ore for mining? no fancy layout no
nothing, can't be clicked or its click through so it doesn't interfere with anything that just mimics the mini map
on screen?"): the game's own minimap in the middle of the screen, see-through, out in the world, in the mock client."""
import struct
import sys
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'

# A minimap that remembers what is done to it, its cluster, an addon button on it, the CVars and HereBeDragons;
# squared by OneForAll, whose square comes back each time the game sets the minimap up (a camera-turn change).
CLIENT = r"""
M.combat = false
InCombatLockdown = function() return M.combat end
GetPlayerFacing = function() return 0 end
STANDARD_TEXT_FONT = 'Fonts\\FRIZQT__.TTF'
UnitClass = function() return 'Rogue', 'ROGUE' end
UnitLevel = function() return 24 end
M.inst, M.dead = nil, false
IsInInstance = function() if M.inst then return true, M.inst end return false, 'none' end
UnitIsDeadOrGhost = function() return M.dead end
MinimapCluster = CreateFrame('Frame', 'MinimapCluster')
Minimap = CreateFrame('Frame', 'Minimap', MinimapCluster)
local mm = Minimap
SQUARE = 'Interface\\ChatFrame\\ChatFrameBackground'
mm.parent, mm.zoom, mm.mask = MinimapCluster, 3, SQUARE
GetMinimapShape = function() return 'SQUARE' end
function M.alphaful(f)
    function f:SetAlpha(a) self.alpha = a end
    function f:GetAlpha() return self.alpha or 1 end
    function f:EnableMouse(on) self.mouseOn = on end
    function f:IsMouseEnabled() return self.mouseOn ~= false end
    return f
end
M.alphaful(MinimapCluster)
MinimapCompassTexture = M.alphaful(MinimapCluster:CreateTexture())
mm.points = {{'TOP', MinimapCluster, 'TOP', 10, -20}}
function mm:SetParent(p) self.parent = p end
function mm:GetParent() return self.parent end
function mm:SetMaskTexture(t) self.mask = t end
function mm:SetZoom(z) self.zoom = z end
function mm:GetZoom() return self.zoom end
function mm:EnableMouse(on) self.mouse = on end
function mm:IsMouseEnabled() return self.mouse ~= false end
function mm:EnableMouseWheel(on) self.wheel = on end
function mm:IsMouseWheelEnabled() return self.wheel ~= false end
function mm:GetNumPoints() return #self.points end
function mm:GetPoint(i) local p = self.points[i or 1]; return p[1], p[2], p[3], p[4], p[5] end
function mm:SetPoint(...) self.points[#self.points + 1] = {...} end
function mm:ClearAllPoints() self.points = {} end
M.button = M.alphaful(CreateFrame('Button', 'LibDBIcon10_Thing'))
function mm:GetChildren() return M.button end
-- coordinates under the minimap: parented to the screen, anchored to the minimap
M.coords = M.alphaful(CreateFrame('Frame', 'Coords', UIParent))
function M.coords:GetNumPoints() return 1 end
function M.coords:GetPoint() return 'TOP', Minimap, 'BOTTOM', 0, -4 end
M.cvars = {rotateMinimap = '0'}
GetCVar = function(k) return M.cvars[k] end
SetCVar = function(k, v)
    M.cvars[k] = tostring(v)
    if k == 'rotateMinimap' then Minimap:SetMaskTexture(186178); Minimap:SetMaskTexture(SQUARE) end   -- game, OneForAll
end
M.pins = {obj = Minimap, minimapPinRegistry = {}}
function M.pins:SetMinimapObject(o) self.obj = o end
function M.pins:AddMinimapIconMap(ref, icon) self.minimapPinRegistry[ref] = self.minimapPinRegistry[ref] or {}; self.minimapPinRegistry[ref][icon] = true end
M.stack = ''
debugstack = function() return M.stack end
LibStub = setmetatable({}, {__call = function(_, name) if name == 'HereBeDragons-Pins-2.0' then return M.pins end end})
-- Forever tracks several things at once (11-20 read-out)
M.track = {{name = 'Find Minerals', active = true, spellID = 2580}, {name = 'Flight Master', active = true},
    {name = 'Track Quest POIs', active = true}, {name = 'Find Herbs', active = false, spellID = 2383},
    {name = 'Innkeeper', active = false}}
C_Minimap = {
    GetNumTrackingTypes = function() return #M.track end,
    GetTrackingInfo = function(i) local x = M.track[i]; return {name = x.name, active = x.active, spellID = x.spellID} end,
    SetTracking = function(i, on) M.track[i].active = on end,
}
function T_active()
    local out = {}
    for _, x in ipairs(M.track) do if x.active then out[#out + 1] = x.name end end
    return table.concat(out, ', ')
end
-- a frame of the game's own that answers nothing to an addon
M.locked = CreateFrame('Frame', 'StoreFrame', UIParent)
function M.locked:IsForbidden() return true end
function M.locked:GetNumPoints() error('Attempt to access forbidden object from code tainted by an AddOn') end
function UIParent:GetChildren() return M.coords, M.locked end
"""

GAME = r"""
H = NS2.Hud
-- FARM-40d: off until switched on for the character; a miner (FARM-43: a gatherer starts with the account's switches)
function T_miner() NS2.store:set('skills', 'KEY', {Mining = {rank = 60, max = 75}}); H.db().char['KEY'] = true end
function T_said(phrase)
    for i = #M.printed, 1, -1 do if M.printed[i]:find(phrase, 1, true) then return M.printed[i] end end
end
""".replace('KEY', KEY)


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class HudTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); "
                         "M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute(GAME)

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        return self.lua.execute(code)

    def showing(self):
        return self.ev('H.on and Minimap:GetParent() == H.frame')

    def test_a_miner_out_in_the_world_gets_the_minimap_in_the_middle_see_through(self):
        self.login()
        self.assertFalse(self.ev('H.on'))                                  # FARM-40d: off until switched on
        self.assertEqual(self.ev('H.why'), 'off for this character')
        self.run_lua('T_miner(); M.advance(1)')
        self.assertTrue(self.showing())
        self.assertEqual(self.ev('Minimap.mask'), self.ev('H.MASK'))       # the map picture goes
        self.assertEqual(self.ev('Minimap.zoom'), 0)                       # the most ground
        self.assertEqual(self.ev('Minimap.points[1][1]'), 'CENTER')
        self.assertEqual(self.ev('Minimap.width'), self.ev('H.size'))
        self.assertFalse(self.ev('Minimap:IsMouseEnabled()'))              # click-through
        self.assertFalse(self.ev('Minimap:IsMouseWheelEnabled()'))
        self.assertEqual(self.ev("M.cvars.rotateMinimap"), '1')            # ahead is up
        self.assertEqual(self.ev('M.button.alpha'), 0)                     # addon buttons faded, never hidden
        self.assertFalse(self.ev('M.button:IsMouseEnabled()'))
        self.assertTrue(self.ev('M.pins.obj == Minimap'))                  # other addons' pins never moved
        self.assertEqual(self.ev('MinimapCluster.alpha'), 0)               # the corner: ring, dial, zone text
        self.assertEqual(self.ev('MinimapCompassTexture.alpha'), 0)
        self.assertEqual(self.ev('M.coords.alpha'), 0)                     # anchored to it

    def test_a_square_put_back_by_oneforall_is_covered_again(self):
        # FARM-40a (11-20: "its showing everything, i just want the actual nodes if they appear from tracking")
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        self.run_lua('Minimap:SetMaskTexture(SQUARE)')                     # the game set the minimap up again
        self.run_lua('M.advance(0.1)')
        self.assertEqual(self.ev('Minimap.mask'), self.ev('H.MASK'))
        self.run_lua('M.button.alpha = 1; M.advance(1)')                   # an addon shows its pin again
        self.assertEqual(self.ev('M.button.alpha'), 0)

    def test_only_the_finders_track_while_it_shows_and_the_rest_comes_back(self):
        # FARM-40b (11-20: the "!" icons and a quest area's ring on the HUD)
        self.login()
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Flight Master, Track Quest POIs')
        self.run_lua('T_miner(); M.advance(1)')
        # FARM-40i (11-27: "i no longer see the wow ! quest over npc heads"): the quest trackings stay as he set them
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Track Quest POIs')
        self.assertTrue(self.ev("ArthasForever2DB.hud.trackOff['Flight Master']"))   # kept for a crash
        self.assertIsNone(self.ev("ArthasForever2DB.hud.trackOff['Track Quest POIs']"))
        self.run_lua('M.combat = true; M.mapID = 1453; M.settle()')       # a town, in a fight
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Track Quest POIs')   # waits for the fight's end
        self.run_lua('M.combat = false; M.advance(1)')
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Flight Master, Track Quest POIs')
        self.assertIsNone(self.ev('ArthasForever2DB.hud.trackOff'))

    def test_a_list_that_reorders_as_tracking_changes_still_switches_the_right_ones(self):
        # FARM-40g (11-20: Flight Master, Innkeeper and the quest tracking were found off after the HUD)
        self.login("""C_Minimap.SetTracking = function(i, on)
            M.track[i].active = on
            table.sort(M.track, function(a, b)                -- the game lists the active ones first
                if a.active ~= b.active then return a.active end
                return a.name < b.name end)
        end""")
        self.run_lua('T_miner(); M.advance(1)')
        self.assertEqual(sorted(self.ev('T_active()').split(', ')), ['Find Minerals', 'Track Quest POIs'])   # FARM-40i
        self.run_lua('M.mapID = 1453; M.settle()')
        self.assertEqual(sorted(self.ev('T_active()').split(', ')), ['Find Minerals', 'Flight Master', 'Track Quest POIs'])

    SWITCHER = """
        C_Minimap.SetTracking = function(i, on)                 -- one finder at a time, as the game has it
            M.track[i].active = on
            if on and M.track[i].spellID then
                for j, x in ipairs(M.track) do if j ~= i and x.spellID then x.active = false end end
            end
        end
        T_speed = 7
        GetUnitSpeed = function() return T_speed end
    """

    def both(self, hud=True):
        self.run_lua("NS2.store:set('skills', '" + KEY + "', {Mining = {rank = 60, max = 75}, Herbalism = {rank = 60, max = 75}})")
        if hud:
            self.run_lua("H.db().char['" + KEY + "'] = true; M.advance(1)")             # the HUD up

    def finder_on(self):
        return self.ev("(function() for _, x in ipairs(M.track) do if x.spellID and x.active then return x.name end end end)()")

    def test_our_switcher_takes_turns_while_he_moves(self):
        # FARM-45 (11-22: "i'm going to get rid of tracking switcher addon, todo for us build our own tracking switcher")
        self.login(self.SWITCHER)
        self.both()
        self.assertTrue(self.ev('H.on'))
        first = self.finder_on()
        self.run_lua('M.advance(1)')
        self.assertEqual(self.finder_on(), first)                            # every 3 s, not sooner
        self.run_lua('M.advance(2.5)')
        self.assertNotEqual(self.finder_on(), first)

    def test_farming_an_ore_the_switcher_holds_find_minerals(self):
        # FARM-46 (11-22: farming Tin, "all other nodes get gray dots"): the target's finder stays on
        self.login(self.SWITCHER)
        self.both()
        self.run_lua("NS2.Farming.target = function() return {item = '2771', kind = 'mine', name = 'Tin Ore'} end")
        for _ in range(4):
            self.run_lua('M.advance(3.5)')
            self.assertEqual(self.finder_on(), 'Find Minerals')
        self.run_lua("NS2.Farming.target = function() return {item = '2447', kind = 'herb', name = 'Peacebloom'} end"
                     "; M.advance(3.5)")
        self.assertEqual(self.finder_on(), 'Find Herbs')                      # switched to it once, then held
        self.run_lua('M.advance(7)')
        self.assertEqual(self.finder_on(), 'Find Herbs')

    def test_our_switcher_waits_while_he_stands_or_fights_or_the_other_addon_is_on(self):
        self.login(self.SWITCHER)
        self.run_lua('T_speed = 0')
        self.both()
        self.run_lua('M.advance(4)')
        self.assertEqual(self.finder_on(), 'Find Minerals')                  # standing still
        self.run_lua("T_speed = 7; InCombatLockdown = function() return true end; M.advance(4)")
        self.assertEqual(self.finder_on(), 'Find Minerals')                  # in a fight
        self.run_lua("InCombatLockdown = function() return false end; C_AddOns = C_AddOns or {}"
                     "; C_AddOns.IsAddOnLoaded = function(n) return n == 'TrackingSwitch_X' end; M.advance(4)")
        self.assertEqual(self.finder_on(), 'Find Minerals')                  # TrackingSwitch_X on: it is its job

    def test_the_switch_is_silent_and_the_sound_comes_back(self):
        # FARM-45a (11-22: "can you turn the sound off that switching ore herb make like the other tracking switcher did")
        self.login(self.SWITCHER + """M.cvars.Sound_EnableSFX = '1'
            T_sfx = {}
            local set = SetCVar
            SetCVar = function(k, v) if k == 'Sound_EnableSFX' then T_sfx[#T_sfx + 1] = tostring(v) end; set(k, v) end""")
        self.run_lua("T_sfx = {}")
        self.both()
        self.run_lua('M.advance(1)')
        self.assertEqual(self.ev("table.concat(T_sfx, ',')"), '0,1')                 # off for the switch, then on
        self.assertEqual(self.ev("M.cvars.Sound_EnableSFX"), '1')
        self.assertIsNone(self.ev("H.db().sfxMuted"))

    def test_sound_effects_off_by_him_stay_off(self):
        self.login(self.SWITCHER + "M.cvars.Sound_EnableSFX = '0'")
        self.both()
        self.run_lua('M.advance(4)')
        self.assertEqual(self.ev("M.cvars.Sound_EnableSFX"), '0')

    def test_a_crash_while_muted_puts_the_sound_back_at_the_next_login(self):
        self.login(self.SWITCHER + "M.cvars.Sound_EnableSFX = '0'")
        self.run_lua("H.db().sfxMuted = true; H.soundBack()")
        self.assertEqual(self.ev("M.cvars.Sound_EnableSFX"), '1')

    def test_with_the_hud_down_our_switcher_rests(self):
        # 11-22: "the tracking switcher should be tied to the hud, only when hud is up"
        self.login(self.SWITCHER)
        self.both(hud=False)
        self.run_lua('M.advance(4)')
        self.assertFalse(self.ev('H.on'))
        self.assertEqual(self.finder_on(), 'Find Minerals')

    def test_a_miner_alone_is_never_switched(self):
        self.login(self.SWITCHER)
        self.run_lua('T_miner(); M.advance(4)')
        self.assertEqual(self.finder_on(), 'Find Minerals')

    def test_each_tracking_change_is_logged_with_who_asked(self):
        # FARM-41b (11-20: Find Minerals found off at the test)
        self.login()
        self.run_lua("""M.stack = '[Interface/AddOns/Sparkles_Forever/ResourceMap.lua]:161: in function <x>'
            C_Minimap.SetTracking(1, false)""")
        self.assertEqual(self.ev('H.trackLog[#H.trackLog].what'), 'off: Find Minerals')
        self.assertEqual(self.ev('H.trackLog[#H.trackLog].by'), 'Sparkles_Forever')
        self.assertEqual(self.ev('H.trackLog[#H.trackLog].on'), 'Flight Master, Track Quest POIs')

    def test_a_crash_with_tracking_off_puts_it_back_at_the_next_login(self):
        self.run_lua("M.track[2].active = false")
        self.login("ArthasForever2DB = ArthasForever2DB or {}; ArthasForever2DB.hud = {default = 'off', trackOff = {['Flight Master'] = true}}")
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Flight Master, Track Quest POIs')

    def test_a_quest_tracking_the_hud_lost_comes_back_once(self):
        # FARM-40k (11-27: "i no longer see the wow ! quest over npc heads"; every tracking switched off "by ArthasForever2"
        # at each login and never put back)
        self.run_lua("M.track[3].active = false")                                   # Track Quest POIs: lost
        self.login()
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Flight Master, Track Quest POIs')
        self.assertFalse(self.ev("M.track[5].active"))                             # Innkeeper: his to tick, untouched
        self.run_lua("M.track[3].active = false; M.advance(2)")                    # his own choice after: kept
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Flight Master')

    def test_a_switch_back_counts_only_once_the_game_reads_it_on(self):
        # FARM-40j: the game took the call but the tracking stayed off: tried again, three looks at most
        self.login()
        self.run_lua("""T_miner(); M.advance(1)
            T.calls = 0
            C_Minimap.SetTracking = function(i, on) T.calls = T.calls + 1; if M.track[i].name ~= 'Flight Master' then M.track[i].active = on end end
            M.mapID = 1453; M.settle()""".replace('T.calls', 'T_calls'))
        self.assertTrue(self.ev("ArthasForever2DB.hud.trackOff == nil or ArthasForever2DB.hud.trackOff['Flight Master'] == nil"))
        self.assertFalse(self.ev("M.track[2].active"))                             # let go after three looks

    def test_an_icon_set_visible_again_stays_unseen_without_flashing(self):
        # FARM-40b (11-20: "the gathermate2 icons over the nodes are like flashing every second about")
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        self.run_lua('M.button:SetAlpha(0.8)')                             # GatherMate2's own alpha, each second
        self.assertEqual(self.ev('M.button.alpha'), 0)                     # at once, not at the next look
        self.run_lua('M.mapID = 1453; M.settle()')
        self.assertEqual(self.ev('M.button.alpha'), 0.8)                   # its own wish comes back

    def test_leaving_a_small_town_it_comes_on_past_its_core(self):
        # FARM-40h (11-21: "the HUD is turning on way too late in the open world after i leave a small town")
        self.login()
        self.run_lua("""T_miner()
            local here = NS2.Pos.read()
            NS2.store:set('place', 'mailbox', {{map = here.map, x = here.x, y = here.y, wx = here.wx + 100, wy = here.wy,
                continent = here.continent, zone = 'Loch Modan', sub = 'Thelsamar'}})
            NS2.Pos.update(); M.advance(1)""")
        self.assertEqual(self.ev("NS2.store:get('where', NS2.Game.charKey()).town"), 'Thelsamar')    # in the town's reach
        self.assertTrue(self.showing())                                   # 100 yd from its mailbox: the HUD is on
        self.run_lua("""local box = NS2.store:get('place', 'mailbox')[1]
            local here = NS2.Pos.read()
            NS2.store:set('place', 'mailbox', {{map = box.map, x = box.x, y = box.y, wx = here.wx + 30, wy = here.wy,
                continent = box.continent, zone = 'Loch Modan', sub = 'Thelsamar'}}); M.advance(1)""")
        self.assertFalse(self.ev('H.on'))
        self.assertEqual(self.ev('H.why'), 'in a town')                   # 30 yd: the town's core

    def test_the_games_forbidden_frames_are_never_touched(self):
        self.login()
        self.run_lua('T_miner(); M.advance(3)')
        self.assertTrue(self.showing())
        self.assertEqual(self.ev('#H.errors'), 0)

    def test_a_town_puts_it_back_as_it_was(self):
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        self.assertTrue(self.showing())
        self.run_lua('M.mapID = 1453; M.settle()')                        # Stormwind
        self.assertFalse(self.ev('H.on'))
        self.assertEqual(self.ev('H.why'), 'in a town')
        self.assertTrue(self.ev('Minimap:GetParent() == MinimapCluster'))
        self.assertEqual(self.ev('Minimap.points[1][1]'), 'TOP')
        self.assertEqual(self.ev('Minimap.points[1][4]'), 10)
        self.assertEqual(self.ev('Minimap.mask'), self.ev('SQUARE'))       # his square, not a round one
        self.assertEqual(self.ev('Minimap.zoom'), 3)
        self.assertTrue(self.ev('Minimap:IsMouseEnabled()'))
        self.assertEqual(self.ev("M.cvars.rotateMinimap"), '0')
        self.assertEqual(self.ev('M.button.alpha'), 1)
        self.assertTrue(self.ev('M.button:IsMouseEnabled()'))
        self.assertEqual(self.ev('MinimapCluster.alpha'), 1)
        self.assertEqual(self.ev('M.coords.alpha'), 1)
        self.assertTrue(self.ev('M.pins.obj == Minimap'))

    def test_dead_in_an_instance_or_on_a_taxi_it_is_the_plain_minimap(self):
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        for on, off, why in (('M.dead = true', 'M.dead = false', 'dead'),
                             ("M.inst = 'party'", 'M.inst = nil', 'in an instance')):
            self.run_lua(on + '; M.advance(1)')
            self.assertFalse(self.ev('H.on'))
            self.assertEqual(self.ev('H.why'), why)
            self.run_lua(off + '; M.advance(1)')
            self.assertTrue(self.showing())

    def test_af_hud_turns_it_off_for_this_character_and_on_again(self):
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('hud')")
        self.assertFalse(self.ev('H.on'))
        self.assertIn('Ore HUD off', self.ev("T_said('Ore HUD')"))
        self.run_lua('M.advance(2)')
        self.assertFalse(self.ev('H.on'))                                  # stays off
        self.assertIs(self.ev(f"ArthasForever2DB.hud.char['{KEY}']"), False)   # kept
        self.run_lua('ArthasForever2Hud()')                                # the key
        self.assertTrue(self.showing())
        self.assertIn('Ore HUD on', self.ev("T_said('Ore HUD')"))
        self.assertEqual(self.ev('BINDING_NAME_ARTHASFOREVER2_HUD'), 'Ore HUD on or off')
        xml = (ADDON / 'Bindings.xml').read_text(encoding='utf-8')
        self.assertIn('<Binding name="ARTHASFOREVER2_HUD" category="ADDONS">ArthasForever2Hud()</Binding>', xml)

    def test_a_new_copy_starts_off_and_the_first_huds_copy_stays_on(self):
        # FARM-40d (11-20: "off by default when she gets the new version. and every character should get the hud")
        self.login()
        self.run_lua('M.advance(1)')
        self.assertFalse(self.ev('H.on'))                                  # hers: a new copy
        self.assertEqual(self.ev('ArthasForever2DB.hud.default'), 'off')
        self.setUp()
        self.login("ArthasForever2DB = {hud = {off = {['Corwin Tidwell-Normal'] = true}}}")   # his: the first HUD
        self.run_lua('M.advance(1)')
        self.assertTrue(self.showing())                                    # no Mining needed either
        self.assertIs(self.ev("H.switchedOn('Corwin Tidwell-Normal')"), False)

    def test_the_panel_switches_what_shows_and_only_on_the_hud(self):
        # FARM-40e (11-20: "a settings on the companion where i can toggle what i want to see on the hud")
        self.login()
        self.run_lua("""
            M.gm = M.alphaful(CreateFrame('Button', 'GatherMatePin1', Minimap))
            function M.gm:GetName() return self.name end
            M.rare = M.alphaful(CreateFrame('Frame', nil, Minimap))
            M.step = M.alphaful(CreateFrame('Frame', nil, Minimap))
            M.RS, M.RXP = {}, {}
            M.stack = '[Interface/AddOns/RareScanner/Core/Service/RSMinimap.lua]:127: in function <x>'
            M.pins:AddMinimapIconMap(M.RS, M.rare)
            M.stack = '[Interface/AddOns/RXPGuides/map.lua]:1002: in function <x>'
            M.pins:AddMinimapIconMap(M.RXP, M.step)
            function Minimap:GetChildren() return M.button, M.gm, M.rare, M.step end
            T_miner(); M.advance(1)""")
        self.assertEqual(self.ev('H.refAddon[M.RS]'), 'RareScanner')
        for f in ('M.gm', 'M.rare', 'M.step', 'M.button'):
            self.assertEqual(self.ev(f + '.alpha'), 0, f)                  # all off at first
        self.run_lua("H.setLayer('rares', true); H.setLayer('gathermate', true)")
        self.assertEqual(self.ev('M.rare.alpha'), 1)
        self.assertEqual(self.ev('M.gm.alpha'), 1)
        self.assertFalse(self.ev('M.gm:IsMouseEnabled()'))                 # still never clicked
        self.assertEqual(self.ev('M.step.alpha'), 0)                       # RestedXP's still off
        self.assertEqual(self.ev('M.button.alpha'), 0)                     # buttons always
        self.run_lua("M.gm:SetAlpha(0.7)")                                  # GatherMate2's own alpha stands now
        self.assertEqual(self.ev('M.gm.alpha'), 0.7)
        self.run_lua("H.setLayer('quests', true)")                          # the game's quest tracking back at once
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Track Quest POIs')
        self.run_lua('M.mapID = 1453; M.settle()')                         # the corner: exactly as it was
        self.assertEqual(self.ev('T_active()'), 'Find Minerals, Flight Master, Track Quest POIs')
        self.assertTrue(self.ev('M.gm:IsMouseEnabled()'))
        self.assertEqual(self.ev('M.step.alpha'), 1)

    def test_a_right_click_on_hud_opens_the_map_panel(self):
        # FARM-43 (11-20: the Map panel, "yes do it")
        self.login()
        self.run_lua("""NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 60, max = 75}})
            W = NS2.Companion.widgets
            W.hud.scripts.OnClick(W.hud, 'RightButton')""")
        self.assertTrue(self.ev('H.menuShown()'))
        texts = [self.ev(f'H.menuWidgets.shown[{i}].text') for i in range(1, self.ev('#H.menuWidgets.shown') + 1)]
        # FARM-47c (11-24: "we can get rid of all the lengthy descriptions"): the three buttons first, then each kind's
        # minimap and HUD side by side, then what else shows (was: FARM-43b's explaining lines)
        self.assertEqual(texts[:6], ['Show these nodes', 'Money nodes', 'Skill ups', 'Currently farming: nothing now',
                                     'Ore and herb spots  (Mining 60)', 'Ore spots on the'])
        self.assertFalse(any(x.startswith('   ') for x in texts))                  # no explaining lines
        self.assertFalse(any('Ring' in x for x in texts))                          # FARM-42k: the ring is gone
        self.assertEqual(self.ev('H.menuWidgets.rows[6].btns[2].t:GetText()'), 'Minimap')
        self.assertEqual(self.ev('H.menuWidgets.rows[6].btns[3].t:GetText()'), 'HUD')
        self.assertFalse(self.ev("H.spotOpt('oreMap')"))                              # a new copy's minimap: off
        self.assertFalse(self.ev("H.spotOpt('money')"))                               # FARM-47: off until switched on
        self.run_lua("local b = H.menuWidgets.rows[6].btns[2].b; b.scripts.OnClick(b)")
        self.assertTrue(self.ev("H.spotOpt('oreMap')"))
        self.assertTrue(self.ev("H.pressMenu('Ore spots on the', 'HUD')"))
        self.assertFalse(self.ev("H.spotOpt('oreHud')"))

    def test_the_map_panel_has_no_set_ups_hud_switch_distances_or_fixed_switches(self):
        # FARM-43a (11-23): "get rid of the set it up for options"; "hud is always in the middle of the screen get rid of
        # that option"; "we already know 185 yards so take that off"; "lead me to next stop, leave on and take off";
        # "switch without sound doesn't need an option, always off"
        self.login()
        self.run_lua("T_miner(); NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 60, max = 75}, "
                     "Herbalism = {rank = 50, max = 75}}); M.advance(1)")
        texts = [l['text'] for l in self.ev('H.menuLines()').values() if l['text']]
        for gone in ('Set it up for', 'HUD in the middle', 'Within', 'Lead me', 'Switch without', '185'):
            self.assertFalse(any(gone in x for x in texts), gone)
        self.assertIn('Switch ore and herb tracking every 3 s', texts)
        self.assertIn('Herb spots on the', texts)
        self.assertTrue(self.ev("H.spotOpt('target')"))
        self.assertTrue(self.ev("H.spotOpt('switchMute')"))
        self.run_lua("H.setSpotOpt('target', false); H.setSpotOpt('switchMute', false)")      # a copy's old switch: no matter
        self.assertTrue(self.ev("H.spotOpt('target')"))
        self.assertTrue(self.ev("H.spotOpt('switchMute')"))

    def test_a_character_that_gathers_nothing_starts_with_questing_and_is_told(self):
        self.login()
        self.run_lua("H.db().char['Corwin Idlewood-Normal'] = true; M.advance(1); H.showMenu()")
        self.assertTrue(self.ev("H.layerOn('quests')"))
        self.assertFalse(self.ev("H.layerOn('guide')"))                    # RestedXP's switch gone (11-24)
        self.assertEqual(self.ev('H.menuWidgets.shown[1].text'), 'Also on the HUD')          # FARM-47c: no node buttons

    def test_a_press_anywhere_else_closes_the_panel(self):
        # FARM-40f (11-20: "would be nice if just clicking anywhere but the pop up closed it")
        self.login()
        self.run_lua("""W = NS2.Companion.widgets
            W.hud.scripts.OnClick(W.hud, 'RightButton')
            MF = H.menuWidgets.frame
            function MF:IsMouseOver() return M.overMenu end
            M.overMenu = true; MF.scripts.OnEvent(MF, 'GLOBAL_MOUSE_DOWN', 'LeftButton')""")
        self.assertTrue(self.ev('H.menuShown()'))                          # a press on it stays
        self.run_lua("M.overMenu = false; MF.scripts.OnEvent(MF, 'GLOBAL_MOUSE_DOWN', 'LeftButton')")
        self.assertFalse(self.ev('H.menuShown()'))

    def test_the_minimap_is_drawn_again_a_moment_after_it_goes_back(self):
        # FARM-40f (11-20: "when i turn it off and my character is standing still the mini map map background is
        # kinda wonky but as soon as i take a step its fine")
        self.login()
        self.run_lua("""M.setups = 0
            function MinimapCluster:UpdateMinimapConfig() M.setups = M.setups + 1 end
            M.zooms = {}
            local set = Minimap.SetZoom
            function Minimap:SetZoom(z) M.zooms[#M.zooms + 1] = z; set(self, z) end
            T_miner(); M.advance(1); M.zooms = {}
            M.mapID = 1453; M.settle()""")
        self.assertEqual(self.ev('M.setups'), 1)
        self.assertEqual(self.ev('Minimap.zoom'), 3)                       # back where it was
        self.assertEqual(self.ev('table.concat(M.zooms, ",")'), '3,2,3')   # put back, then a step there and back

    def test_the_companions_hud_word_switches_it_and_shows_its_state(self):
        # FARM-40c (11-20: "can you put like a button or something to toggle HUD on and off on the companion?")
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        self.run_lua("""W = NS2.Companion.widgets
            function W.hudText:SetTextColor(r, g, b) self.color = {r, g, b} end
            NS2.Companion.hudLabel()""")
        self.assertEqual(self.ev('W.hudText:GetText()'), 'HUD')
        self.assertEqual(self.ev('W.hudText.color[3]'), 0)                 # gold: on
        self.run_lua('M.click(W.hud)')
        self.assertFalse(self.ev('H.on'))
        self.assertEqual(self.ev('W.hudText.color[3]'), 0.5)               # grey: off
        self.run_lua("SlashCmdList.ARTHASFOREVERTWO('hud')")               # /af hud turns the word gold again too
        self.assertTrue(self.showing())
        self.assertEqual(self.ev('W.hudText.color[3]'), 0)

    def test_find_minerals_off_out_in_the_world_is_a_row_one_press_turns_on(self):
        # FARM-44 (11-20: "can you have like a reminder for find minerals if i don't have it on")
        self.login("M.track[1].active = false")
        self.run_lua("T_miner(); H.readFinders(); NS2.Sched.dirty(); M.settle()")
        row = "(function() for _, r in ipairs(NS2.errands and NS2.errands.rows or {}) do if r.kind == 'finder' then return r end end end)()"
        self.assertEqual(self.ev(row + '.title'), 'Turn on Find Minerals')
        self.run_lua(f"T = T or {{}}; T.res, T.msg = NS2.Act.press({row})")
        self.assertEqual(self.ev('T.res'), 'shown')
        self.assertEqual(self.ev('T_active()').split(', ')[0], 'Find Minerals')
        self.run_lua("NS2.Sched.dirty(); M.settle()")
        self.assertIsNone(self.ev(row))                                   # on: the row is gone

    def test_a_switcher_flipping_the_finders_never_re_plans(self):
        # FARM-44b (11-21, the stutter trims: "do fix 1"): Find Minerals to Find Herbs and back changes nothing kept
        self.login()
        self.run_lua("T_miner(); M.track[4].active = false; H.readFinders(); M.settle()")
        kept = self.ev("NS2.store:get('finders', NS2.Game.charKey()).on")
        self.assertTrue(kept)
        self.run_lua("T_bumps = 0; NS2.store:onChange(function(kind) if kind == 'finders' then T_bumps = T_bumps + 1 end end)")
        for i in range(4):
            self.run_lua(f"M.track[1].active = {'false' if i % 2 == 0 else 'true'}; M.track[4].active = {'true' if i % 2 == 0 else 'false'}"
                         "; M.fire('MINIMAP_UPDATE_TRACKING'); M.advance(0.5)")
        self.assertEqual(self.ev('T_bumps'), 0)
        # a moment with neither on, put right within 2 s, is never kept
        self.run_lua("M.track[1].active = false; M.track[4].active = false; M.fire('MINIMAP_UPDATE_TRACKING'); M.advance(0.5)"
                     "; M.track[4].active = true; M.fire('MINIMAP_UPDATE_TRACKING'); M.advance(3)")
        self.assertEqual(self.ev('T_bumps'), 0)
        # neither on for good: kept after 2 s
        self.run_lua("M.track[1].active = false; M.track[4].active = false; M.fire('MINIMAP_UPDATE_TRACKING'); M.advance(1)")
        self.assertEqual(self.ev('T_bumps'), 0)
        self.run_lua("M.advance(1.5)")
        self.assertEqual(self.ev('T_bumps'), 1)
        self.assertFalse(self.ev("NS2.store:get('finders', NS2.Game.charKey()).on"))

    def test_the_game_has_not_found_its_picture_yet_so_it_waits_for_a_restart(self):
        self.login()
        self.run_lua("H.maskOk = nil; H.probe = {SetTexture = function() return false end, Hide = function() end}")
        self.run_lua('T_miner(); M.advance(1)')
        self.assertFalse(self.ev('H.on'))
        self.assertTrue(self.ev('Minimap:GetParent() == MinimapCluster'))
        self.assertIn('restart the game once', self.ev("T_said('Ore HUD')"))

    def test_a_logout_while_it_shows_puts_the_camera_turn_back(self):
        self.login()
        self.run_lua('T_miner(); M.advance(1)')
        self.assertEqual(self.ev("M.cvars.rotateMinimap"), '1')
        self.run_lua("M.fire('PLAYER_LOGOUT')")
        self.assertEqual(self.ev("M.cvars.rotateMinimap"), '0')
        self.assertIsNone(self.ev('ArthasForever2DB.hud.rotateWas'))

    def test_a_crash_while_it_showed_is_put_right_at_the_next_login(self):
        self.lua.execute("M.cvars.rotateMinimap = '1'")
        self.login("ArthasForever2DB = ArthasForever2DB or {}; ArthasForever2DB.hud = {default = 'off', rotateWas = '0'}")
        self.assertEqual(self.ev("M.cvars.rotateMinimap"), '0')

    def test_find_minerals_off_says_so_once(self):
        self.login("M.track[1].active = false")
        self.run_lua('T_miner(); M.advance(1)')
        self.assertIn('Find Minerals is not on', self.ev("T_said('Ore HUD')"))



SPOTS = r"""
S = NS2.Spots
Minimap.width, Minimap.height, Minimap.zoom = 140, 140, 3                 -- 266.67 yd across: 0.525 px a yard
NS2.Pos.here = function() return {wx = 0, wy = 0, map = 1426, zone = 'Dun Morogh', continent = 0} end
NS2.NodeData = {nodes = {['Dun Morogh'] = {
    {'mine', 'Copper Vein', 1, 1, 3, 0, 0, {2770, 100}},
    {'mine', 'Tin Vein', 65, 65, 3, 0, 0, {2771, 100}},
    {'herb', 'Peacebloom', 1, 1, 3, 0, 0, {2447, 100}}}}}
NS2.Route.nodeSpots = function(map, zone, kind, name)
    if name == 'Copper Vein' then return {{wx = 40, wy = 0}, {wx = 0, wy = -60}, {wx = 200, wy = 0}} end
    if name == 'Tin Vein' then return {{wx = 10, wy = 10}} end
    return {{wx = 5, wy = 5}}
end
local made = CreateFrame
CreateFrame = function(...)
    local f = made(...)
    function f:SetPoint(...) self.pt = {...} end
    function f:SetAlpha(a) self.alpha = a end
    return f
end
function T_shown()
    local out = {}
    for i = 1, S.shown or 0 do
        local p = S.pins[i].f
        out[#out + 1] = string.format('%.1f,%.1f', p.pt[4], p.pt[5])
    end
    table.sort(out)
    return table.concat(out, ' ')
end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class SpotTests(unittest.TestCase):
    """FARM-42 (11-20: "can we just remove the ore icon when we come in range of it ... options for too far, seeable";
    "i'd like features for only those that skill me up"; "only what the character can track"; spots "both")."""

    setUp = HudTests.setUp
    login = HudTests.login
    ev = HudTests.ev
    run_lua = HudTests.run_lua

    def spots(self, extra=''):
        self.login()
        self.run_lua(SPOTS + "NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 60, max = 75}})" + extra)

    def test_a_spot_in_reach_goes_while_the_finder_is_on(self):
        self.spots("; H.setSpotOpt('oreMap', true); S.update()")
        self.assertEqual(self.ev('T_shown()'), '')                       # 40 and 60 yd: the game's dot tells
        self.run_lua("M.track[1].active = false; S.trackAt = nil; S.checked = {}; S.update()")
        self.assertEqual(self.ev('T_shown()'), '101.5,70.0 70.0,91.0')   # no finder: both stay; 200 yd is off the map

    def test_a_switcher_flipping_the_finders_never_pops_the_spots_in_and_out(self):
        # FARM-42g (11-21: "keep the icon on the hud as i switch back and forth between ore and herb? its annoying watching
        # them app[ear]")
        self.spots("; H.setSpotOpt('oreMap', true); H.SPOT_FIXED.checked = false; S.update()")
        self.assertEqual(self.ev('T_shown()'), '')                       # Find Minerals on: in reach, the game's dot
        flip = ("M.track[1].active = {m}; M.track[4].active = {h}; M.fire('MINIMAP_UPDATE_TRACKING'); M.advance(0.5); S.update()")
        for i in range(4):
            self.run_lua(flip.format(m='false', h='true') if i % 2 == 0 else flip.format(m='true', h='false'))
            self.assertEqual(self.ev('T_shown()'), '', i)                # through every flip: as they were
        # no finder on at all: the spots come back at once (FARM-42)
        self.run_lua(flip.format(m='false', h='false'))
        self.assertEqual(self.ev('T_shown()'), '101.5,70.0 70.0,91.0')
        # Find Herbs alone for good: after 30 s ore counts as off
        self.run_lua(flip.format(m='true', h='false') + "; " + flip.format(m='false', h='true'))
        self.assertEqual(self.ev('T_shown()'), '')
        self.run_lua("M.advance(31); S.trackAt = nil; S.update()")
        self.assertEqual(self.ev('T_shown()'), '101.5,70.0 70.0,91.0')

    def test_a_checked_spot_stays_hidden_for_ten_minutes(self):
        # FARM-42b (11-20: "its just too much, so you tell me what you would do?")
        self.spots("; Minimap.zoom = 0; H.setSpotOpt('oreMap', true); S.update()")      # 40 and 60 yd checked
        self.run_lua("NS2.Pos.here = function() return {wx = -160, wy = 0, map = 1426, zone = 'Dun Morogh', continent = 0} end"
                     "; S.update()")
        self.assertEqual(self.ev('S.shown'), 0)                          # walked off: the 40 yd one, now 200 off, waits
        self.run_lua("M.advance(301); S.update()")
        self.assertEqual(self.ev('S.shown'), 0)                          # five minutes: still waiting
        self.run_lua("M.advance(300); S.update()")
        self.assertEqual(self.ev('S.shown'), 1)                          # ten minutes on (11-21: "10 minutes"): back, faint

    def test_the_hud_shows_no_spot_icons_the_corner_minimap_keeps_them(self):
        # FARM-42i (11-21: the other spot icons "gone entirely so only the target shows")
        self.spots("; T_miner(); M.track[1].active = false; S.trackAt = nil; H.SPOT_FIXED.hideNear = false"
                   "; M.advance(1); S.update()")
        self.assertTrue(self.ev('H.on'))
        self.assertEqual(self.ev('S.shown'), 0)
        self.run_lua("H.setSpotOpt('oreMap', true); H.toggle(); M.advance(1); S.update()")     # the HUD off: the corner
        self.assertFalse(self.ev('H.on'))
        self.assertGreater(self.ev('S.shown'), 0)

    def test_only_the_kinds_it_gathers_and_only_skill_up_nodes(self):
        self.spots("; H.setSpotOpt('oreMap', true); H.SPOT_FIXED.hideNear = false; S.update()")
        self.assertEqual(self.ev('S.shown'), 2)                          # copper only: no Tin at 60, no herbs
        self.run_lua("NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}}); S.update()")
        self.assertEqual(self.ev('S.shown'), 1)                          # Tin now; copper gives no skill at 120
        self.run_lua("H.setSpotOpt('skillOnly', false); S.update()")
        self.assertEqual(self.ev('S.shown'), 3)

    def test_a_node_that_gives_no_skill_is_a_red_circle_that_stays(self):
        # FARM-42c (11-21: "one icon for 'do not herb or mine this' that STAYS ... a red filled in circle 100% opacity")
        self.spots("; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}})"
                   "; H.setSpotOpt('oreMap', true); S.update()")      # copper is grey at 120: 40 and 60 yd, the finder on
        self.assertEqual(self.ev('S.coverShown'), 2)                     # near and tracked, still covered
        self.assertEqual(self.ev('S.covers[1].f.alpha'), 1)
        self.assertEqual(self.ev('S.covers[1].f.pt[4] ~= nil'), True)
        self.assertEqual(self.ev('S.shown'), 0)                          # the Tin icon hides near, as before
        self.run_lua("M.advance(400); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                     # never waits as checked
        self.run_lua("H.setSpotOpt('skillOnly', false); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 0)                     # the switch off: icons as before

    def test_points_within_ten_yards_are_one_spot_with_their_middle_and_spread(self):
        # FARM-42j (11-23: "when 2 or more gathermate2 points are like on eachother, overlapping")
        self.login()
        self.run_lua("""NS2.Arrow = NS2.Arrow or {}
            NS2.Arrow.locate = function(p) return {x = p.x, y = p.y, wx = p.x * 1000, wy = p.y * 1000, continent = 0} end
            NS2.FarmLoops = {nodes = {['Copper Vein|Dun Morogh'] = {10, 10, 10.6, 10, 50, 50}}}
            NS2.GatherData = {}                                                  -- FARM-42m: only this test's points
            T_s = NS2.Route.nodeSpots(1426, 'Dun Morogh', 'mine', 'Copper Vein')""")
        self.assertEqual(self.ev('#T_s'), 2)                                     # 6 yd apart: one; 400 yd off: its own
        self.assertAlmostEqual(self.ev('T_s[1].cwx'), 103)
        self.assertAlmostEqual(self.ev('T_s[1].spread'), 3)
        self.assertIsNone(self.ev('T_s[2].spread'))                              # a lone point: no middle, no spread
        self.assertIsNone(self.ev('T_s[1].pts'))

    def test_a_dark_dot_reaches_over_every_point_and_gathermates_rings(self):
        # FARM-42j (11-23: "can you expand the cover dot to cover the red circles in gathermate2")
        cluster = ("; NS2.Route.nodeSpots = function(map, zone, kind, name)"
                   " if name == 'Copper Vein' then return {{wx = 40, wy = 0, cwx = 42, cwy = 0, spread = 4}, {wx = 0, wy = -60}} end"
                   " return {} end")
        self.spots(cluster + "; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}})"
                   "; H.setSpotOpt('oreMap', true); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)
        sizes = sorted([self.ev('S.covers[1].size'), self.ev('S.covers[2].size')])
        self.assertEqual(sizes, [10, 14])                       # alone: as small as before; the cluster: 4 yd more each way
        at = [self.ev(f'S.covers[{i}].f.pt[5]') for i in (1, 2)]
        self.assertTrue(any(abs(y - (70 + 42 * 0.525)) < 0.01 for y in at), at)   # at the points' middle, 42 yd north
        # GatherMate2 drawing its tracking rings on the minimap: every dot within its distance at least a ring's size
        self.run_lua("GatherMate2 = {db = {profile = {showMinimap = true, trackShow = 'always', trackDistance = 100}}}"
                     "; S.last = nil; S.update()")
        sizes = sorted([self.ev('S.covers[1].size'), self.ev('S.covers[2].size')])
        self.assertEqual(sizes, [15, 19])                       # its ring: 12 across, set 1 off; over each point
        self.run_lua("GatherMate2.db.profile.trackShow = 'never'; S.last = nil; S.update()")
        sizes = sorted([self.ev('S.covers[1].size'), self.ev('S.covers[2].size')])
        self.assertEqual(sizes, [10, 14])                       # no rings: as before
        self.run_lua("GatherMate2.db.profile.trackShow = 'always'; GatherMate2.db.profile.showMinimap = false"
                     "; S.last = nil; S.update()")
        self.assertEqual(sorted([self.ev('S.covers[1].size'), self.ev('S.covers[2].size')]), [10, 14])

    def test_farming_one_item_every_other_node_is_a_dark_dot_and_its_own_show_grey_or_not(self):
        # FARM-46 (11-22: "when specificaly farming lets say tin, all other nodes get gray dots"; "anything farming is
        # visible no matter what"): Copper is grey at 120, Tin gives skill
        self.spots("; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}})"
                   "; H.setSpotOpt('oreMap', true); M.track[1].active = false; S.trackAt = nil; S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                          # no target: the grey copper, dark
        self.run_lua("NS2.Farming.target = function() return {item = '2770', kind = 'mine', name = 'Copper Ore'} end"
                     "; H.setSpotOpt('skillOnly', false); S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 1)                          # farming copper alone: the Tin is dark
        self.assertEqual(self.ev('S.shown'), 2)                               # both copper spots show, grey or not
        # FARM-47 (11-24: "one of them can't cancel out the other 2"): Skill ups on too, the Tin (it gives skill) shows
        self.run_lua("H.setSpotOpt('skillOnly', true); S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 0)
        self.run_lua("H.setSpotOpt('farmOnly', false); NS2.Farming.target = function() return nil end; S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                          # switched off: as before

    def test_the_three_buttons_together_and_a_bingo_node_always(self):
        # FARM-47, FARM-47a (11-24: "none, 1, 2, or all 3 can be switched on"; "something that differentiates 'farming node'
        # from 'BINGO'"): Copper grey at 120, Tin gives skill; Copper a money node
        self.spots("; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}})"
                   "; H.setSpotOpt('oreMap', true); M.track[1].active = false; S.trackAt = nil"
                   "; T_vals = {['Copper Vein'] = {value = 90, money = true}, ['Tin Vein'] = {value = 20}}"
                   "; NS2.Farming.nodeValues = function() return T_vals end"
                   "; H.setSpotOpt('skillOnly', false); H.setSpotOpt('farmOnly', false); S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 0)                          # none on: every node shows
        self.run_lua("H.setSpotOpt('money', true); S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 1)                          # money alone: the Tin is dark
        self.run_lua("H.setSpotOpt('skillOnly', true); S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 0)                          # money and skill: both show
        self.run_lua("H.setSpotOpt('money', false); S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                          # skill alone: the grey copper is dark
        self.run_lua("T_vals['Copper Vein'].bingo = true; S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 0)                          # a bingo node always shows
        self.assertGreater(self.ev('S.bingoShown'), 0)                        # ringed in gold

    def test_the_node_values_come_from_his_own_picks(self):
        # FARM-47a: his picks first (10 or more), the data's chances under that; money = twice the zone's usual pick
        self.login()
        self.run_lua("""NS2.NodeData = {nodes = {Z = {
                {'mine', 'Copper Vein', 1, 1, 3, 0, 0, {2770, 100}}, {'mine', 'Tin Vein', 65, 65, 3, 0, 0, {2771, 100}},
                {'mine', 'Silver Vein', 75, 75, 3, 0, 0, {2775, 100}}}}}
            NS2.Farm.worth = function(ctx, item) return ({['2770'] = 10, ['2771'] = 20, ['2775'] = 60, ['9999'] = 5000})[item] or 0 end
            NS2.Pantry.goldMinute = function() return 50 end                       -- 30s an hour
            NS2.planView = NS2.store:view(); NS2.planRev = 1
            local me = NS2.Game.charKey()
            for i = 1, 20 do
                local items = {{item = '2770', count = 1}}
                if i == 1 then items[2] = {item = '9999', count = 1} end              -- a scarce find, 1 in 20
                NS2.store:append('farm', {char = me, kind = 'mine', name = 'Copper Vein', items = items})
            end
            V = NS2.Farming.nodeValues('Z', {mine = 60})""")
        self.assertEqual(self.ev("V['Copper Vein'].value"), 260)                # 10 + 5000 / 20, his own rate
        self.assertTrue(self.ev("V['Copper Vein'].bingo"))                      # 5000 at 5% a pick: over an hour's 3000
        self.assertTrue(self.ev("V['Copper Vein'].money"))                      # usual is Silver's 60: 260 is over twice
        self.assertEqual(self.ev("V['Tin Vein'].value"), 20)                    # no picks of it: the data's chances
        self.assertIsNone(self.ev("V['Tin Vein'].money"))

    def test_north_sits_on_the_rim_where_north_is(self):
        # FARM-47b (11-24: "arrow A"): facing west (a quarter turn), north is to his right on the turning HUD
        self.login()
        self.run_lua("""Minimap.GetCenter = function() return 500, 400 end
            Minimap.GetWidth = function() return 300 end
            Minimap.GetEffectiveScale = function() return 1 end
            UIParent.GetEffectiveScale = function() return 1 end
            GetCVar = function(k) if k == 'rotateMinimap' then return '1' end end
            C_CVar = nil
            GetPlayerFacing = function() return math.pi / 2 end
            T_cx, T_cy, T_r, T_a = H.northAt()""")
        self.assertAlmostEqual(self.ev('T_cx + T_r * math.sin(T_a)'), 650, places=3)   # the rim, to his right
        self.assertAlmostEqual(self.ev('T_cy + T_r * math.cos(T_a)'), 400, places=3)

    def test_the_n_rides_the_rim_with_its_foot_on_the_edge_and_the_tick_stays_on_top(self):
        # FARM-47b (11-24: "the one tick line ... just on the top of the circle and then the N symbol floats around the
        # circle as i turn. don't keep the N upright, the bottom of the N should be fixed to the edge of the circle")
        self.login()
        self.run_lua("T_p = {}; for _, p in ipairs(H.northParts(500, 400, 150, math.pi / 2)) do T_p[p.key] = p end")
        self.assertAlmostEqual(self.ev('T_p.tick.x'), 500, places=3)                  # the top, whatever the facing
        self.assertAlmostEqual(self.ev('T_p.tick.y'), 400 + 150 - 11, places=3)
        self.assertEqual(self.ev('T_p.tick.rot'), 0)
        self.assertAlmostEqual(self.ev('(T_p.left.x + T_p.right.x) / 2'), 500 + 150 + 2 + 6, places=3)   # N on the right rim
        self.assertAlmostEqual(self.ev('T_p.left.y - T_p.right.y'), 9, places=3)      # its strokes along the rim
        self.assertAlmostEqual(self.ev('T_p.left.rot'), -1.5707963, places=5)         # turned with it, never upright
        self.assertGreater(self.ev('T_p.diag.rot'), self.ev('T_p.left.rot'))

    def test_what_he_farms_comes_from_his_pick_and_a_click_on_the_panel_switches_it(self):
        # FARM-46 (11-22: "4. one"): the pick's item while the plans still ask for it
        self.login()
        self.run_lua("""
            NS2.NodeData = {nodes = {Z = {{'mine', 'Tin Vein', 65, 65, 3, 0, 0, {2771, 100}}}}}
            NS2.Farming.goalFor = function(p) return {item = p.item, count = 14} end
            NS2.store:set('farmPick', 'Corwin Idlewood-Normal', {kind = 'item', key = 'item:2771', item = '2771', count = 14,
                name = 'Tin Ore', at = NS2.Game.now()})
        """)
        self.assertEqual(self.ev("NS2.Farming.target(true).item"), '2771')
        self.assertEqual(self.ev("NS2.Farming.target(true).kind"), 'mine')
        self.run_lua("NS2.Farming.toggleTarget()")
        self.assertIsNone(self.ev("NS2.Farming.target(true)"))               # every node again, this pick
        self.run_lua("NS2.Farming.toggleTarget()")
        self.assertEqual(self.ev("NS2.Farming.target(true).item"), '2771')
        self.run_lua("NS2.Farming.goalFor = function() return nil end; NS2.planRev = (NS2.planRev or 0) + 1")
        self.assertIsNone(self.ev("NS2.Farming.target(true)"))               # the plans no longer ask: no target

    def test_farming_one_item_the_other_nodes_are_dark_whatever_the_spot_switches_say(self):
        # FARM-46a (11-22, his partner's HUD off and the minimap's spots off: "can you make sure that non tin or whatever we
        # are farming gets hidden?")
        self.spots("; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}})"
                   "; H.setSpotOpt('oreMap', false); H.setSpotOpt('skillOnly', false); M.track[1].active = false"
                   "; S.trackAt = nil; S.update()")
        self.assertFalse(self.ev('H.on'))
        self.assertEqual(self.ev('S.coverShown or 0'), 0)                     # nothing on: nothing drawn, as before
        self.run_lua("NS2.Farming.target = function() return {item = '2771', kind = 'mine', name = 'Tin Ore'} end"
                     "; S.refresh(); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                          # the two copper spots in reach: dark
        self.assertEqual(self.ev('S.shown'), 0)                               # the Tin's own icon keeps to its switch

    def test_which_nodes_give_an_item(self):
        # FARM-46: a node gives what it drops 25% of the time or more
        self.login()
        self.run_lua("NS2.NodeData = {nodes = {Z = {{'mine', 'Tin Vein', 65, 65, 3, 0, 0, {2771, 100, 2836, 41, 5075, 10}},"
                     " {'herb', 'Silverleaf', 1, 1, 3, 0, 0, {765, 100}}}}}")
        self.assertEqual(self.ev("NS2.Farming.nodeKind('2771')"), 'mine')
        self.assertEqual(self.ev("NS2.Farming.nodeKind('2836')"), 'mine')     # Coarse Stone, 41%
        self.assertIsNone(self.ev("NS2.Farming.nodeKind('5075')"))            # 10%: not a node for it
        self.assertEqual(self.ev("NS2.Farming.nodeKind('765')"), 'herb')

    def test_a_skill_one_node_is_grey_at_100(self):
        # FARM-32b (11-21, his table: Peacebloom, Silverleaf and Copper Vein turn grey at 100)
        self.spots("; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 100, max = 150}})"
                   "; H.setSpotOpt('oreMap', true); S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                     # copper covered at 100
        self.assertEqual(self.ev("NS2.RunPlan.colour(99, 1)"), 'green')
        self.assertEqual(self.ev("NS2.RunPlan.colour(100, 1)"), 'grey')
        self.assertEqual(self.ev("NS2.RunPlan.colour(114, 15)"), 'green')
        self.assertEqual(self.ev("NS2.RunPlan.colour(115, 15)"), 'grey')

    def test_a_new_copy_shows_no_spots_on_the_minimap_until_switched_on(self):
        self.spots("; M.track[1].active = false; S.update()")
        self.assertEqual(self.ev('S.shown'), 0)
        self.run_lua("H.toggle(); M.advance(1); S.update()")
        self.assertTrue(self.ev('H.on'))

    def test_within_the_tracking_range_the_games_dot_beyond_it_faint(self):
        # FARM-42h (11-21: "Bruiseweed straight ahead at max distance": the spot 187 yd off; "just do both ore and herbs at
        # that bruiseweed"): within 185 yd the icons go, beyond it they are faint out to the HUD's edge
        self.spots("; local base = NS2.Route.nodeSpots; NS2.Route.nodeSpots = function(m, z, k, n) local l = base(m, z, k, n)"
                   "; if n == 'Copper Vein' then l[#l + 1] = {wx = 0, wy = 150}; l[#l + 1] = {wx = 220, wy = 0} end; return l end"
                   "; Minimap.zoom = 0; H.setSpotOpt('oreMap', true); S.update()"
                   "; for i = 1, 4 do if S.pins[i] then S.pins[i].f.SetAlpha = function(self, a) self.a = a end end end; S.update()")
        self.assertEqual(self.ev('S.shown'), 2)                          # 40, 60, 150 yd: the game's dot; 200, 220: faint
        self.assertEqual(sorted(self.ev(f'S.pins[{i}].f.a') for i in (1, 2)), [0.5, 0.5])
        self.run_lua("H.setSpotOpt('near', 30); H.setSpotOpt('far', 400); S.update()")
        self.assertEqual(self.ev('S.shown'), 2)                          # the old settings no longer move them

    def test_nothing_is_placed_again_while_he_stands_still(self):
        # FARM-42a (11-20: "its kind of chopping when i turn"): every frame, but only when something moved
        self.spots("; H.setSpotOpt('oreMap', true); H.SPOT_FIXED.hideNear = false; S.update()")
        self.run_lua("T = T or {}; T.moved = 0; local f = S.pins[1].f; local set = f.SetPoint; "
                     "f.SetPoint = function(self, ...) T.moved = T.moved + 1; return set(self, ...) end; S.draw()")
        self.assertEqual(self.ev('T.moved'), 0)
        self.run_lua("GetPlayerFacing = function() return 1.0 end; M.cvars.rotateMinimap = '1'; S.draw()")
        self.assertEqual(self.ev('T.moved'), 1)                          # turned: placed again

    def test_the_hud_has_no_ring_any_more(self):
        # FARM-42k (11-23: "we now know 185 i believe its the limit.... so, drop the faint circle, no longer needed"): none,
        # whatever a copy saved before
        self.spots("; T_miner(); H.setup().spots.ring = true; M.advance(1); S.update(); H.tuck()")
        self.assertTrue(self.ev('H.on'))
        self.assertFalse(self.ev('S.ring.shown'))

    def test_past_the_tracking_range_a_dark_dot_shows_only_over_gathermates_icons(self):
        # FARM-42l (11-23: "just don't show ANYTHING outside of that circle that isn't turned 'ON'")
        far = ("; NS2.Route.nodeSpots = function(map, zone, kind, name)"
               " if name == 'Copper Vein' then return {{wx = 100, wy = 0}, {wx = 0, wy = 200}} end return {} end")
        self.spots(far + "; T_miner(); NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 120, max = 150}})"
                   "; Minimap.zoom = 0; M.advance(1); S.update(); H.tuck()")
        self.assertTrue(self.ev('H.on'))
        self.assertEqual(self.ev('S.coverShown'), 1)                              # the one within 185 yd only
        self.run_lua("H.setLayer('gathermate', true); S.last = nil; S.update()")
        self.assertEqual(self.ev('S.coverShown'), 2)                              # GatherMate2's icons on: over them too

    def test_the_ring_is_never_on_the_minimap_in_the_corner(self):
        self.spots("; H.setSpotOpt('oreMap', true); S.update()")
        self.assertFalse(self.ev('H.on'))
        self.assertFalse(self.ev('S.ring.shown'))

    MARKER = ("; local base = NS2.Route.nodeSpots; NS2.Route.nodeSpots = function(m, z, k, n) local l = base(m, z, k, n)"
              "; if n == 'Copper Vein' then for _, p in ipairs(T_extra or {}) do l[#l + 1] = p end end; return l end"
              "; T_miner(); Minimap.zoom = 0")

    def test_the_marker_is_always_on(self):
        # FARM-42i (11-21: "i'm just leveling most of the time ... the whole point of this is just not miss nodes");
        # FARM-43a (11-23: "lead me to next stop, leave on and take off")
        self.spots(self.MARKER + "; M.advance(1); S.update()")
        self.assertTrue(self.ev('H.on'))
        self.assertTrue(self.ev("H.spotOpt('target')"))
        self.assertEqual(self.ev('S.target.id'), 'Copper Vein|200|0')        # the one unchecked spot past 185 yd

    def test_the_marker_goes_where_a_walk_checks_the_most_spots(self):
        # FARM-42i: a group of three at 400 yd (133 yd a spot) beats one at 200 (200 a spot); past the edge, on the rim
        self.spots("; T_extra = {{wx = 400, wy = 0}, {wx = 410, wy = 10}, {wx = 400, wy = 20}}" + self.MARKER
                   + "; H.setSpotOpt('target', true); M.advance(1); S.update()")
        self.assertEqual(self.ev('S.target.id'), 'Copper Vein|400|0')
        self.assertEqual(self.ev('S.targetN'), 3)
        self.assertTrue(self.ev('S.targetRim'))                              # 400 yd: past the HUD's 233
        self.assertEqual(self.ev('S.tf.yards'), 400)
        # within 185 yd of the group: all checked, the one at 200 behind him is next... checked too: none left
        self.run_lua("NS2.Pos.here = function() return {wx = 260, wy = 0, map = 1426, zone = 'Dun Morogh', continent = 0} end"
                     "; S.update()")
        self.assertIsNone(self.ev('S.target'))
        self.assertFalse(self.ev('S.tf.f:IsShown()'))
        self.run_lua("M.advance(601); S.update()")                           # ten minutes on: unchecked again
        self.assertIsNotNone(self.ev('S.target'))

    def test_the_marker_holds_unless_another_is_clearly_better(self):
        # one at 300 and one at 320 in another direction: the first stays while he walks a little toward the second
        self.spots("; T_extra = {{wx = 300, wy = 0}, {wx = 0, wy = 320}}" + self.MARKER
                   + "; NS2.Route.nodeSpots = (function(f) return function(m, z, k, n) local l = f(m, z, k, n)"
                     "; if n == 'Copper Vein' then table.remove(l, 3) end; return l end end)(NS2.Route.nodeSpots)"
                   + "; H.setSpotOpt('target', true); M.advance(1); S.update()")
        self.assertEqual(self.ev('S.target.id'), 'Copper Vein|300|0')
        self.run_lua("NS2.Pos.here = function() return {wx = 0, wy = 20, map = 1426, zone = 'Dun Morogh', continent = 0} end"
                     "; M.advance(3); S.update()")                           # 301 vs 300: not a quarter better
        self.assertEqual(self.ev('S.target.id'), 'Copper Vein|300|0')

    def test_no_finder_no_marker(self):
        self.spots(self.MARKER + "; H.setSpotOpt('target', true); M.track[1].active = false; S.trackAt = nil"
                   "; M.advance(1); S.update()")
        self.assertIsNone(self.ev('S.target'))

    def test_the_map_panel_is_simple(self):
        # FARM-42h (11-21: "these settings are getting confusing for me ... can you make these settings simple")
        self.spots("; T_miner(); M.advance(1)")
        texts = [l['text'] for l in self.ev('H.menuLines()').values() if l['text']]
        self.assertFalse(any('Ring' in x for x in texts))                          # FARM-42k
        for gone in ('Hide a spot within', "Hide a spot I've checked", 'Nearest', 'Fade in', 'Fully shown', 'Starting at', 'Far spots'):
            self.assertFalse(any(x.startswith(gone) for x in texts), gone)
        self.assertLessEqual(len(self.ev('H.menuLines()')), self.ev('H.MENU_ROWS'))

    def test_the_hud_never_fades_its_own_marker_or_dark_dots(self):
        self.spots("; NS2.store:set('skills', 'Corwin Idlewood-Normal', {Mining = {rank = 60, max = 75}})"
                   "; T_miner(); H.setSpotOpt('target', true); Minimap.zoom = 0; M.advance(1); S.update(); H.tuck()")
        self.assertTrue(self.ev('H.on'))
        self.assertTrue(self.ev('S.tf.f:IsShown()'))
        self.assertIsNone(self.ev('H.was.faded[S.tf.f]'))
        self.assertGreater(self.ev('S.coverShown'), 0)                   # the Tin at 65: a dark dot
        self.assertIsNone(self.ev('H.was.faded[S.covers[1].f]'))


class HudFileTests(unittest.TestCase):
    def test_the_clear_picture_ships_with_the_addon(self):
        data = (ADDON / 'UI' / 'HudMask.tga').read_bytes()
        width, height, bpp, desc = struct.unpack('<HHBB', data[12:18])
        self.assertEqual((data[2], width, height, bpp, desc & 0x0F), (2, 8, 8, 32, 8))   # 8 alpha bits
        self.assertEqual(set(data[18:]), {0})                                            # every pixel clear
        sys.path.insert(0, str(ROOT))
        import install_addon
        self.assertIn('UI/HudMask.tga', install_addon.AUTOLOADED)


if __name__ == '__main__':
    unittest.main()
