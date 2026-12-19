"""Shortest Path Forever (RULES.md ROUTE-01..13): far trips are its (a click, a pin, a far farm spot), near and town
ones ours; in his town our waypoint follows his errands by itself (Waypoint UI's marker named for the place), put back
when RestedXP takes it but never a tug of war; a far trip's last stretch in its town is ours; our arrow is its arrow on
its trips only; the Hearthstone step on the big button, its real travel times and walking yards. Its API is faked here
as its Core/API.lua and Core/APIWalks.lua answer."""
import unittest

from test_ui import UICase

# A fake of ShortestPathForever.API (version 2): what our addon calls, answering as Core/API.lua does.
SPF = r"""
SPF = {calls = {}, est = {}, route = nil, current = nil, ended = {}, walks = {}}
ShortestPathForever = {API = {version = 2, minor = 4}}
local A = ShortestPathForever.API
function A.Estimate(fm, fx, fy, tm, tx, ty)
    table.insert(SPF.calls, 'Estimate')
    if SPF.combat then return nil, 'combat' end
    local s = SPF.est[tm]
    if s == nil then return nil, 'unreachable' end
    return s
end
function A.NavigateRoute(owner, stops)
    table.insert(SPF.calls, 'NavigateRoute')
    if SPF.route and SPF.route.owner ~= owner then SPF.ended[SPF.route.owner] = 'replaced' end
    SPF.route = {owner = owner, stops = stops}
    SPF.current = 1
    SPF.ended[owner] = nil
    return true
end
function A.CurrentStop(owner)
    if SPF.route and SPF.route.owner == owner then return SPF.current end
    return nil, 'none'
end
function A.Cancel(owner)
    table.insert(SPF.calls, 'Cancel')
    SPF.route, SPF.current = nil, nil
    SPF.ended[owner] = 'cancelled'
    return true
end
function A.Ended(owner) return SPF.ended[owner] end
function A.Journey()
    if not SPF.route then return nil, 'none' end
    return {owner = SPF.route.owner ~= 'Me' and SPF.route.owner or nil, goal = {title = SPF.route.stops[1].title}, index = 1,
        guided = true, legs = SPF.legs or {{mode = 'walk', text = 'Walk to ' .. tostring(SPF.route.stops[1].title), seconds = 60}},
        secondsLeft = SPF.left or 60}
end
function A.Guidance()
    if not SPF.route then return nil, 'none' end
    if SPF.cast then return nil, 'cast' end
    local p = SPF.point or {map = 1453, x = 0.52, y = 0.40}
    return {owner = SPF.route.owner, leg = 1, point = p, waypoints = SPF.waypoints or {p}, index = 1}
end
function A.EstimateWalks(owner, from, targets, callback)
    table.insert(SPF.calls, 'EstimateWalks')
    SPF.pendingWalk = function()
        local costs = {}
        for i, t in ipairs(targets) do costs[i] = SPF.walks[string.format('%.2f', t.x)] or false end
        callback(costs)
    end
    return function() end
end
function A.NavVersion() return 'v1.43.1' end
function A.Pause(owner) table.insert(SPF.calls, 'Pause'); SPF.paused = true; return true end
function A.Resume(owner) table.insert(SPF.calls, 'Resume'); SPF.paused = nil; return true end
function A.Subscribe(cb) SPF.cb = cb; return function() end end
function A.Active() return SPF.route ~= nil and not SPF.paused end         -- its guidance on (IsJourneyGuided)
-- Waypoint UI's navigation API (WaypointUI/API.lua there): x, y 0-100; it sets the game's waypoint too
WUI = {calls = 0}
function WUI.install()
    WaypointUIAPI = {Navigation = {
        NewUserNavigation = function(o)
            WUI.calls, WUI.last = WUI.calls + 1, o
            M.waypoint = {uiMapID = o.mapID, position = {x = o.x / 100, y = o.y / 100}}
        end,
        ClearUserNavigation = function() WUI.cleared = (WUI.cleared or 0) + 1; M.waypoint = nil end}}
end
C_Map.GetUserWaypoint = function() return M.waypoint end
function SPF.titles()
    local out = {}
    for _, st in ipairs(SPF.route and SPF.route.stops or {}) do out[#out + 1] = st.title end
    return table.concat(out, ',')
end
function SPF.count(name)
    local n = 0
    for _, c in ipairs(SPF.calls) do if c == name then n = n + 1 end end
    return n
end
"""

# A town's rows as Core/Errands.lua makes them: numbered stops with their places (map 1453, 0-1 x, y).
TOWN = r"""
T.town = function(rows) T.show(rows, {frozen = true}) end          -- CITY-08a: the visit's journey set
T.bank = T.row('bank|bank-take', 'Take 4 from the bank', {kind = 'bank-take', stop = 'bank', n = 2, placeName = 'the bank',
    place = {map = 1453, x = 0.62, y = 0.70}})
T.vendor = T.row('vendor:4983|vendor-sell', 'Sell junk (6)', {kind = 'vendor-sell', stop = 'vendor:4983', n = 1,
    placeName = 'Marda Weller', place = {map = 1453, x = 0.64, y = 0.72}})
T.repair = T.row('vendor:4983|repair', 'Repair', {kind = 'repair', stop = 'vendor:4983', n = 1, placeName = 'Marda Weller',
    place = {map = 1453, x = 0.64, y = 0.72}})
T.mail = T.row('mailbox|mail-collect', 'Collect your mail', {kind = 'mail-collect', stop = 'mailbox', n = 3,
    placeName = 'the mailbox', place = {map = 1453, x = 0.60, y = 0.71}})
T.farm = T.row('farm', 'Skin Highland Scytheclaw', {kind = 'farm-spot', stop = 'field', placeName = 'Wetlands',
    place = {map = 1437, x = 0.4, y = 0.3}})
-- ROUTE-20g: these rows' pin is tested as a place's (its own test puts the NPC check back)
T.npcRow0 = NS2.Arrow.npcRow
NS2.Arrow.npcRow = function() return false end
"""


class RouteCase(UICase):
    def login(self, before=''):
        super().login(SPF + before)
        self.run_lua(TOWN)
        self.run_lua(FIELD)


class WithoutItTests(UICase):
    def test_without_shortest_path_our_own_arrow_and_pin_as_before(self):
        # ROUTE-01: nothing changes without it
        self.login()
        self.run_lua(TOWN)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2)")
        self.assertFalse(self.ev('NS2.Route.on()'))
        self.assertIsNotNone(self.ev('M.waypoint'))                              # our map pin, as before
        self.assertIsNotNone(self.ev('NS2.Route.seconds({map = 1453, x = 0.5, y = 0.5})'))   # ROUTE-06c: our own time
        self.assertIsNone(self.ev('NS2.Route.guide()'))


TOWN_HERE = "M.mapID = 1453; M.px, M.py = 0.62, 0.71; M.advance(0.01)"     # he stands in Stormwind's Trade District

# Far and near places out of town: he stands at (50, 40) on map 27, 0.01 a hundred yards.
FIELD = r"""
T.far = T.row('vendor:5|vendor-buy', 'Buy 5 Simple Wood', {kind = 'vendor-buy', stop = 'vendor:5', placeName = 'Thurman Mullby',
    place = {map = 28, x = 0.60, y = 0.40}})          -- ROUTE-12f: another map is Shortest Path's
T.near = T.row('vendor:6|vendor-sell', 'Sell junk (3)', {kind = 'vendor-sell', stop = 'vendor:6', placeName = 'Kreg Bilmn',
    place = {map = 27, x = 0.53, y = 0.40}})
"""


def wp(case):
    return case.ev("M.waypoint and string.format('%d %.2f %.2f', M.waypoint.uiMapID, M.waypoint.position.x, M.waypoint.position.y)")


class BubbleTests(RouteCase):
    # ROUTE-13b (11-25: "if its an npc just put the name, then a new line, and simple reason. right now we are listing
    # things multiple times, two names. we don't need coordinates on them")
    def bubble(self, title, info):
        self.lua.globals().T_title, self.lua.globals().T_info = title, info
        return self.ev('NS2.Arrow.bubbleText(T_title, T_info)')

    def test_the_name_then_one_short_reason(self):
        self.login(TOWN_HERE)
        dot = ' \u00b7 '
        self.assertEqual(self.bubble('Gryan Stoutmantle', "Turn in The People's Militia" + dot + 'Gryan Stoutmantle'),
                         "Gryan Stoutmantle\nTurn in The People's Militia")                # no second name
        self.assertEqual(self.bubble('Garion Wendell', 'Turn in 5 library books to Garion Wendell'),
                         'Garion Wendell\nTurn in 5 library books')
        self.assertEqual(self.bubble('Gryan Stoutmantle' + dot + 'Westfall', None), 'Gryan Stoutmantle')   # no zone
        self.assertEqual(self.bubble('Ironforge Library (76.0, 11.0)', 'Study 76.0, 11.0'), 'Ironforge Library\nStudy')
        long = 'Operation Recombobulation: Restabilization Cog (8/8) - done' + dot + 'its reward: Oil-stained Cloak'
        text = self.bubble('Razzle Sprysprocket', long)
        self.assertLessEqual(max(len(l) for l in text.split('\n')), 40)
        self.assertTrue(text.endswith('...'), text)
        self.assertNotIn('reward', text)

    def test_many_errands_are_one_line_and_a_count(self):
        self.login(TOWN_HERE)
        self.run_lua("T_list = {'Sell junk (6)', 'Repair', 'Buy 20 Rough Arrow', 'Repair'}")
        self.assertEqual(self.ev("NS2.Arrow.bubbleText('Marda Weller', T_list)"), 'Marda Weller\nSell junk (6) (+2 more)')


class CompassTests(RouteCase):
    """UI-56 (11-25: "the compasss bar is AWESOME i want it at the top center of the screen and completely replace the
    arrow in our companion"; "1. 180. 2. yards. 3. leave it alone. 4 just show the details no clicking ... 5 yeah like 2nd
    floors ... 6. ... i just need the 1 next stop"; F2)."""
    def look(self, facing):
        self.run_lua(f"M.facing = {facing}; M.advance(0.1)")

    def test_the_next_stop_shows_in_its_colour_with_its_yards_and_the_arrow_goes(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor})")
        self.look(0)
        self.assertTrue(self.ev('NS2.Compass.labelText').startswith('Marda Weller · '))
        self.assertTrue(self.ev('NS2.Compass.labelText').endswith(' yd'))                    # always yards
        self.assertEqual(self.ev('NS2.Compass.shownKind'), 'town')                           # a town errand: blue
        self.assertTrue(self.ev('NS2.Arrow.noStrokes'))                                      # the companion: words only
        # turned the other way: it waits at the end of the bar with its chevron
        x = self.ev('NS2.Compass.markX')
        self.look('math.pi')
        self.assertTrue(self.ev('NS2.Compass.edge'))
        self.assertNotEqual(self.ev('NS2.Compass.markX'), x)
        # switched off in Settings: the companion's arrow is back
        self.run_lua("NS2.store:set('settings', 'account', {noCompass = true}); M.advance(0.1)")
        self.assertFalse(self.ev('NS2.Arrow.noStrokes'))

    def test_on_a_trip_that_flies_it_aims_at_the_flight_master_first(self):
        # ROUTE-20i (11-27: "the compasss was still pointing to the guard even though the route was telling me to go to
        # the flight path")
        self.login(TOWN_HERE)
        self.run_lua("""T.show({T.far}, {inTown = false}); T.click(1); M.advance(0.6)
            SPF.legs = {{mode = 'walk', text = 'Walk to Ariena Stormfeather', seconds = 40, to = {map = 1453, x = 0.70, y = 0.40}},
                {mode = 'flight', text = 'Fly to Westfall', seconds = 120, to = {map = 1436, x = 0.5, y = 0.5}}}
            NS2.Compass.legAt = nil""")
        self.assertIsNotNone(self.ev('SPF.route'))                                         # ours, by Shortest Path
        self.assertEqual(self.ev("(select(2, NS2.Compass.target(NS2.Pos.read(), 0)))"), 'Walk to Ariena Stormfeather')
        p = self.ev("(select(3, NS2.Compass.target(NS2.Pos.read(), 0)))")
        self.assertEqual((p['map'], round(p['x'], 2), round(p['y'], 2)), (1453, 0.70, 0.40))
        # the last walk: no flight after it, so straight at the place as before
        self.run_lua("SPF.legs = {{mode = 'walk', text = 'Walk to Thurman Mullby', seconds = 40, to = {map = 28, x = 0.6, y = 0.4}}}"
                     "; NS2.Compass.legAt = nil")
        self.assertIsNone(self.ev("NS2.Compass.transfer()"))

    def test_a_quest_stop_is_gold_and_a_bearing_lands_where_it_should(self):
        self.login(TOWN_HERE)
        self.assertEqual(self.ev("NS2.Compass.kind({kind = 'quest-obj'})"), 'quest')
        self.assertEqual(self.ev("NS2.Compass.kind({kind = 'train-class'})"), 'train')
        self.assertEqual(self.ev("NS2.Compass.kind({kind = 'vendor-sell'})"), 'town')
        self.assertEqual(self.ev("NS2.Compass.kind(nil, {leg = {mode = 'flight'}})"), 'travel')
        self.assertEqual(self.ev("(NS2.Compass.xOf(0))"), 280)                             # straight ahead: the middle
        self.assertEqual(self.ev("(NS2.Compass.xOf(math.pi / 2))"), 0)                     # 90 degrees left: the left end
        self.assertFalse(self.ev("select(2, NS2.Compass.xOf(math.pi * 0.6))"))             # past it: off the bar

    def test_upstairs_and_downstairs_when_the_game_gives_heights(self):
        self.login(TOWN_HERE)
        self.run_lua("UnitPosition = function(u) if u == 'player' then return 0, 0, 10 end end")
        self.assertEqual(self.ev("NS2.Compass.updown({z = 20})"), 'up')
        self.assertEqual(self.ev("NS2.Compass.updown({z = 0})"), 'down')
        self.assertIsNone(self.ev("NS2.Compass.updown({z = 12})"))                         # the same floor
        self.assertIsNone(self.ev("NS2.Compass.updown({})"))                               # no height known: nothing

    def test_his_party_and_his_corpse(self):
        self.login(TOWN_HERE)
        self.run_lua("""local h = NS2.Pos.read()
            UnitExists = function(u) return u == 'party1' end
            UnitName = function(u) if u == 'party1' then return 'Lenna Bumblewit' end return 'Corwin Tidwell' end
            UnitPosition = function(u) if u == 'party1' then return h.wx + 60, h.wy end end""")
        self.look(0)
        self.assertEqual(self.ev('NS2.Compass.partyShown'), 1)
        self.assertEqual(self.ev('NS2.Compass.widgets.party[1].name:GetText()'), 'Lenna Bumblewit')
        self.run_lua("UnitIsDeadOrGhost = function() return true end; "
                     "C_DeathInfo = {GetCorpseMapPosition = function() return {x = 0.63, y = 0.71} end}")
        self.look(0)
        self.assertTrue(self.ev('NS2.Compass.labelText').startswith('Your corpse · '))
        self.assertEqual(self.ev('NS2.Compass.shownKind'), 'corpse')


NAV = r"""
T.nav = CreateFrame('Frame'); T.navAt = {300, 200}; T.dist = 120
T.nav.GetCenter = function() return T.navAt[1], T.navAt[2] end
C_Navigation = {GetFrame = function() return T.nav end, GetDistance = function() return T.dist end}
C_SuperTrack.IsSuperTrackingUserWaypoint = function() return M.waypoint ~= nil end
SuperTrackedFrame = CreateFrame('Frame')
IsInInstance = function() return false end
UIParent.GetWidth = function() return 600 end; UIParent.GetHeight = function() return 400 end
"""


class BeaconTests(RouteCase):
    """ROUTE-20 (11-25: "can we do better? ... we could be in control of it all"; "A1 but with different colors like A2
    for different things"): the game's waypoint drawn as our crystal; ROUTE-20b: by the walking path's turns."""
    def test_our_waypoint_shows_as_the_beacon_with_its_words_colour_and_yards(self):
        self.login(TOWN_HERE)
        self.run_lua(NAV + "; NS2.Beacon.npcStop = function() return false end   -- ROUTE-20f: the look is tested on a spot")
        self.run_lua("T.town({T.vendor, T.repair}); M.advance(0.3)")
        self.assertEqual(self.ev('NS2.Beacon.text.name'), 'Marda Weller')
        self.assertEqual(self.ev('NS2.Beacon.text.reason'), 'Sell junk (6) (+1 more)')
        self.assertEqual(self.ev('NS2.Beacon.text.kind'), 'town')                           # a town errand: blue
        # ROUTE-20 (11-26: "maybe we just replace it with the icon"): the over-head disc's own icon for the task
        self.assertEqual(self.ev('NS2.Beacon.glyph'), self.ev("NS2.Plates.glyphOf('vendor-sell')"))
        self.assertEqual(self.ev('NS2.Beacon.widgets.dist:GetText()'), '120 yd')
        self.assertFalse(self.ev('SuperTrackedFrame:IsShown()'))                           # the game's own marker hidden
        self.assertTrue(self.ev('NS2.Beacon.widgets.frame:IsShown()'))
        # off the screen: it rides the edge with its chevron
        self.run_lua("T.navAt = {4, 200}; M.advance(0.2)")
        self.assertTrue(self.ev('NS2.Beacon.edge'))
        self.assertTrue(self.ev('NS2.Beacon.widgets.chevron:IsShown()'))
        # arriving: it fades from 40 yd
        self.run_lua("T.navAt = {300, 200}; T.dist = 20; M.advance(0.2)")
        self.assertAlmostEqual(self.ev('NS2.Beacon.alpha'), 1 / 3, places=2)
        # switched off: the game's own marker is back
        self.run_lua("NS2.store:set('settings', 'account', {noBeacon = true}); M.advance(0.2)")
        self.assertFalse(self.ev('NS2.Beacon.widgets.frame:IsShown()'))
        self.assertTrue(self.ev('SuperTrackedFrame:IsShown()'))

    def test_no_beacon_on_an_npcs_stop(self):
        # ROUTE-20f (11-26: "if the next waypoint is like someone who already has a symbol for them like a vendor, npc ...
        # we don't need ours as well"); T.vendor's stop is Marda Weller's (vendor:4983)
        self.login(TOWN_HERE)
        self.run_lua(NAV + "; NS2.Arrow.npcRow = T.npcRow0")
        self.run_lua("T.town({T.vendor}); M.advance(0.3)")
        self.assertIsNone(wp(self))                                                        # ROUTE-20g: no pin at all
        self.assertFalse(self.ev('NS2.Beacon.widgets.frame ~= nil and NS2.Beacon.widgets.frame:IsShown()'))
        # a place with nobody there: the beacon
        self.run_lua("T.spot = T.row('place:camp|quest-obj', 'Kill 8 Mottled Boar', {kind = 'quest-obj', stop = 'place:camp', "
                     "placeName = 'Boar camp', place = {map = 1453, x = 0.64, y = 0.72}}); T.show({T.spot}, {inTown = false}); "
                     "M.advance(0.3)")
        self.assertFalse(self.ev('NS2.Beacon.npcHidden'))
        self.assertTrue(self.ev('NS2.Beacon.widgets.frame:IsShown()'))

    def test_a_tracked_quests_sliding_point_is_never_drawn(self):
        # ROUTE-20e (11-26: "it kind of floats or just slides"; "just running straight it goes clear across my screen")
        self.login(TOWN_HERE)
        self.run_lua(NAV + "; C_SuperTrack.GetSuperTrackedQuestID = function() return 102 end")
        self.run_lua("M.advance(0.3)")
        self.assertEqual(self.ev('NS2.Beacon.questHidden'), 102)
        self.assertFalse(self.ev('NS2.Beacon.widgets.frame:IsShown()'))
        self.assertFalse(self.ev('SuperTrackedFrame:IsShown()'))                           # the game's own: hidden too

    def test_another_addons_waypoint_is_a_plain_waypoint(self):
        self.login(TOWN_HERE)
        self.run_lua(NAV)
        self.run_lua("M.waypoint = {uiMapID = 1453, position = {x = 0.3, y = 0.3}}; M.advance(0.3)")
        self.assertEqual(self.ev('NS2.Beacon.text.name'), 'Waypoint')

    def test_the_way_goes_by_the_walking_paths_turns(self):
        # ROUTE-20b (11-25, B: "It walks Shortest Path's path, corner to corner")
        self.login(TOWN_HERE)
        self.run_lua(NAV + """
            NS2.Beacon.npcStop = function() return false end   -- ROUTE-20f: the look is tested on a spot
            T.paths = 0
            ShortestPathForever.API.WalkPath = function(owner, from, to, cb)
                T.paths = T.paths + 1
                cb({waypoints = {{map = 1453, x = 0.63, y = 0.71}, {map = 1453, x = 0.64, y = 0.72}}, yards = 241})
                return function() end
            end""")
        self.run_lua("M.facing = 0; T.town({T.vendor}); M.advance(0.3); M.advance(0.2)")   # the beacon's look after the arrow's
        self.assertEqual(self.ev('T.paths'), 1)
        # ROUTE-20b, 20c (11-26): the waypoint stays on the place (a move had Shortest Path plan a trip to it)
        self.assertEqual(wp(self), '1453 0.64 0.72')
        self.assertEqual(self.ev('NS2.Beacon.text.reason'), 'Sell junk (6)')
        self.assertTrue(self.ev('NS2.Arrow.shown.bottom').startswith('241 yd'))           # the path's yards
        self.assertTrue(self.ev('NS2.Compass.labelText').startswith('Marda Weller · '))  # the compass: at the beacon

    def test_the_compass_points_at_the_beacon_and_its_own_trip_to_our_pin_is_not_followed(self):
        # UI-56a, ROUTE-20c (11-26: "compass should proably just point at the marker you placed instead of following or
        # looking to where shortest path is pointing at"; "Journey to Westfall" leading in his screenshots)
        self.login(TOWN_HERE)
        self.run_lua(NAV + """
            ShortestPathForever.API.Journey = function() return {goal = {map = 1453, x = 0.64, y = 0.72,
                title = 'Journey to Stormwind City'}, legs = {{mode = 'walk', text = 'Walk to Stormwind City', seconds = 40}},
                secondsLeft = 40} end
            ShortestPathForever.API.Guidance = function() return {point = {map = 1453, x = 0.50, y = 0.80}, index = 1} end""")
        self.run_lua("M.facing = 0; T.town({T.vendor}); M.advance(0.3); M.advance(0.2)")
        self.assertEqual(wp(self), '1453 0.64 0.72')
        self.assertTrue(self.ev('NS2.Route.pinTrip(ShortestPathForever.API.Journey())'))
        self.assertTrue(self.ev('NS2.Compass.labelText').startswith('Marda Weller · '))
        self.assertNotIn('Journey to', self.ev('NS2.Arrow.shown.top or ""'))
        self.assertIsNone(self.ev('NS2.Companion.tripInfo()'))                            # no strip for it either
        # a trip of its own that outlived our pin: still not followed; ours (our name) is
        self.run_lua("NS2.Arrow.clearPin()")
        self.assertTrue(self.ev('NS2.Route.pinTrip(ShortestPathForever.API.Journey())'))
        self.assertFalse(self.ev("NS2.Route.pinTrip({owner = 'ArthasForever2', goal = {map = 1453, x = 0.2, y = 0.2}})"))
        # his corpse run (no owner) still leads
        self.run_lua("UnitIsDeadOrGhost = function() return true end")
        self.assertFalse(self.ev('NS2.Route.pinTrip(ShortestPathForever.API.Journey())'))

    def test_the_beacon_stays_whole_on_the_screen(self):
        # ROUTE-20d (11-26: "the marker, the text, yards should at least all be visisble and not just half off the screen")
        self.login(TOWN_HERE)
        self.run_lua(NAV + "; NS2.Beacon.npcStop = function() return false end   -- ROUTE-20f: the look is tested on a spot")
        self.run_lua("T.town({T.vendor, T.repair}); M.advance(0.3)")
        self.assertFalse(self.ev('NS2.Beacon.clamped'))                                   # mid-screen: on the game's point
        self.run_lua("T.navAt = {4, 200}; M.advance(0.2)")
        self.assertTrue(self.ev('NS2.Beacon.clamped'))
        self.assertGreater(self.ev('NS2.Beacon.widgets.at[1]'), 40)                        # pulled in from the left edge
        self.run_lua("T.navAt = {300, 398}; M.advance(0.2)")                              # on the edge: no pole
        self.assertLessEqual(self.ev('NS2.Beacon.widgets.at[2]'), 345)                     # its words under the top edge
        self.run_lua("T.navAt = {300, 360}; M.advance(0.2)")                              # near the top
        self.assertFalse(self.ev('NS2.Beacon.edge'))
        self.assertLessEqual(self.ev('NS2.Beacon.widgets.at[2]'), 330)                     # the disc and its words all in


class StopTests(RouteCase):
    """ROUTE-21 (11-25: "the shortest path thing is just out of control i can't turn it off ... i've tried right clicking
    it, i've tried Find > Stop Pointing... nothing works")."""
    def test_stop_holds_until_he_picks_something(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor}); M.advance(0.3)")
        self.assertIsNotNone(wp(self))                                                    # ours follows his errands
        self.run_lua("NS2.DungeonRun.startTrip('The Deadmines'); NS2.Companion.stopAll(); M.advance(0.3)")
        self.run_lua("T.town({T.vendor, T.bank}); M.advance(0.3)")                         # the list moves on
        self.assertIsNone(wp(self))                                                       # nothing put back
        self.assertTrue(self.ev('NS2.Route.held()'))
        self.assertIsNone(self.ev('NS2.DungeonRun.trip()'))                               # the dungeon trip ended too
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), 'Stopped: pick a row to go again')
        self.run_lua("NS2.Route.autoQuest(T.near, NS2.errands)")                         # no trip starts by itself
        self.assertEqual(self.ev("SPF.count('NavigateRoute')"), 0)
        self.run_lua("T.click(1)")                                                        # his pick ends the hold
        self.assertFalse(self.ev('NS2.Route.held()'))
        self.assertIsNotNone(wp(self))

    def test_a_right_click_on_the_arrow_holds_too(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor}); M.advance(0.3); NS2.Arrow.unpin(); T.town({T.vendor, T.bank}); M.advance(0.3)")
        self.assertTrue(self.ev('NS2.Route.held()'))
        self.assertIsNone(wp(self))


class PickTests(RouteCase):
    """ROUTE-22 (11-25: "if i click on something it cancels everything and then STICKS to what i click and doesn't just come
    back automatically on its own until what i click on is done or i right click it to cancel what i clicked on")."""
    def test_his_click_sticks_until_its_row_is_done(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2)")                            # the bank, clicked
        self.assertTrue(self.ev('NS2.Companion.locked()'))
        self.run_lua("T.town({T.mail, T.vendor, T.bank}); M.advance(0.3)")                # the list changes round it
        self.assertEqual(self.ev('NS2.Arrow.state.row.title'), 'Take 4 from the bank')     # still his
        self.assertEqual(wp(self), '1453 0.62 0.70')
        self.run_lua("T.town({T.mail, T.vendor}); M.advance(2); T.town({T.mail, T.vendor})")   # the bank done: gone
        self.assertFalse(self.ev('NS2.Companion.locked()'))
        self.assertIn('Done: the bank', self.ev("tostring(NS2.Companion.state.status)"))

    def test_no_other_row_starts_a_trip_while_he_has_a_pick(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2); NS2.Route.autoQuest(T.far, NS2.errands)")
        self.assertEqual(self.ev("SPF.count('NavigateRoute')"), 0)

    def test_a_right_click_lets_go_of_his_pick_then_stops(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2); M.printed = {}")
        self.run_lua("NS2.Arrow.frame.scripts.OnMouseUp(NS2.Arrow.frame, 'RightButton')")
        self.assertFalse(self.ev('NS2.Companion.locked()'))
        self.assertFalse(self.ev('NS2.Route.held()'))                                    # the list leads again
        self.assertIn('Let go of your pick', self.ev("tostring(NS2.Companion.state.status)"))
        self.run_lua("NS2.Arrow.frame.scripts.OnMouseUp(NS2.Arrow.frame, 'RightButton')")  # nothing picked: Stop
        self.assertTrue(self.ev('NS2.Route.held()'))


MAP = r"""
WorldMapFrame = CreateFrame('Frame')
WorldMapFrame.ScrollContainer = CreateFrame('Frame')
WorldMapFrame.ScrollContainer.Child = CreateFrame('Frame')
WorldMapFrame.ScrollContainer.Child.GetWidth = function() return 1000 end
WorldMapFrame.ScrollContainer.Child.GetHeight = function() return 700 end
WorldMapFrame.GetMapID = function() return 1453 end
C_Map.GetPlayerMapPosition = function() return {x = 0.62, y = 0.71} end
"""


class MapRouteTests(RouteCase):
    """UI-57 (11-25: "we could even draw our route on the world map?"; "C1"; "go ahead")."""
    def test_the_stops_in_order_with_their_numbers_and_the_list(self):
        self.login(TOWN_HERE)
        self.run_lua(MAP)
        self.run_lua("T.town({T.vendor, T.repair, T.bank, T.mail}); M.advance(0.5)")
        d = "NS2.MapRoute.drawn"
        self.assertEqual(self.ev(f"#{d}.stops"), 3)                                  # Marda once: one place, one disc
        self.assertEqual(self.ev(f"{d}.stops[1].num"), 1)                            # the town's own numbers
        self.assertEqual(self.ev(f"{d}.stops[1].title"), 'Marda Weller')
        self.assertEqual(self.ev(f"{d}.stops[3].num"), 3)
        self.assertEqual(self.ev(f"{d}.legs"), 3)                                     # from where he stands, then on
        self.assertEqual(self.ev("NS2.MapRoute.widgets.panel.head:GetText()"), 'Your walk here')
        self.assertTrue(self.ev("NS2.MapRoute.widgets.list[2].title:GetText() == 'the bank'"))
        # a click on a stop is his pick (ROUTE-22)
        self.run_lua("local b = NS2.MapRoute.widgets.pins[2]; b.scripts.OnClick(b)")
        self.assertTrue(self.ev('NS2.Companion.locked()'))
        # switched off in Settings: nothing on the map
        self.run_lua("NS2.store:set('settings', 'account', {noMapRoute = true}); M.advance(0.5)")
        self.assertIsNone(self.ev(d))

    def test_nothing_while_the_map_is_closed(self):
        self.login(TOWN_HERE)
        self.run_lua(MAP + "; WorldMapFrame:Hide(); T.town({T.vendor}); M.advance(0.5)")
        self.assertIsNone(self.ev("NS2.MapRoute.drawn"))

    def test_a_stop_off_the_map_leaves_no_hole_that_stops_the_drawing(self):
        # 11-27 debug: "map route failed: UI/MapRoute.lua:204: attempt to index local 'w'": a stop not on the map shown
        # makes no disc at its number, and putting the spare discs away met that gap
        self.login(TOWN_HERE)
        self.run_lua("T_hid = 0; local f = {Hide = function() T_hid = T_hid + 1 end}; NS2.MapRoute.hideFrom({f, nil, f}, 1)")
        self.assertEqual(self.ev('T_hid'), 2)


TOGETHER = r"""
local me = NS2.Game.charKey()
NS2.store:set('partner', me, {name = 'Lenna Bumblewit', at = NS2.Game.now(), log = {}, done = {}})
NS2.store:set('partnerPlan', me, {name = 'Lenna Bumblewit', mode = 'together', gap = 0.5,
    adventure = {name = 'Duskwood', map = 1431, x = 0.5, y = 0.5, giver = 'Field Captain Palandar', quests = 7}})
NS2.Partner.inParty = function() return true end
NS2.Act.freeCount = function() return 20 end
NS2.Find.nearest = function(kind) if kind == 'flight' then return {name = 'Dungar Longdrink', place = {map = 1453, x = 0.66, y = 0.62}} end end
local function row(id, kind, title, extra)
    local r = {id = id, kind = kind, title = title, steps = {{id = id, kind = kind, tier = 'must'}}}
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end
T.adv = function() return row('partner-adventure', 'quest-go', 'Adventure with Lenna Bumblewit: Duskwood · 7 quests for you both',
    {place = {map = 1431, x = 0.5, y = 0.5}}) end
T.townRows = function(withErrands)
    local list = {row('craft1', 'craft', 'Make 3 Heavy Copper Maul'), row('house1', 'house-buy', 'Buy 6 Small Glowing Shard')}
    if withErrands then
        list[#list + 1] = row('sell', 'vendor-sell', 'Sell junk (3)', {n = 4, stop = 'vendor:9', place = {map = 1453, x = 0.6, y = 0.7}})
        list[#list + 1] = row('rep', 'repair', 'Repair', {n = 4, stop = 'vendor:9', place = {map = 1453, x = 0.6, y = 0.7}})
    end
    list[#list + 1] = row('turn', 'quest-turnin', 'Turn in Westfall Stew · Salma Saldean')
    list[#list + 1] = T.adv()
    return {inTown = true, rows = list}
end
T.titles = function(e) local o = {} for _, r in ipairs(e.rows) do o[#o + 1] = r.title end return table.concat(o, '|') end
"""


class TogetherTests(RouteCase):
    """QUEST-13l..o (11-25: "personal stuff needs to kind of disappear and we only see the adventure rows and adventure
    todos. leave town sounds perfect ... then both of our addons take us to a meeting spot ... and then of course we need a
    clear way to end the adventure")."""
    def test_in_town_only_leaving_then_the_meeting_spot_then_together(self):
        self.login(TOWN_HERE)
        self.run_lua(TOGETHER)
        self.run_lua("T.e = T.townRows(true); NS2.Together.filter(T.e)")
        self.assertEqual(self.ev('T.e.together.phase'), 'ready')
        self.assertEqual(self.ev('T.titles(T.e)'), 'Sell junk (3)|Repair|Turn in Westfall Stew · Salma Saldean|'
                                                   'Your own: 2 for later')                          # personal: one line
        self.assertEqual(self.ev('T.e.rows[1].n'), 1)                                                 # numbered anew
        # leaving done: to the meeting spot, the adventure not yet
        self.run_lua("T.e = T.townRows(false); NS2.Together.filter(T.e)")
        self.assertEqual(self.ev('T.e.together.phase'), 'meet')
        self.assertEqual(self.ev('T.e.rows[1].title'), 'Meet Lenna Bumblewit at Dungar Longdrink')
        self.assertNotIn('Adventure with', self.ev('T.titles(T.e)'))
        # both there: the adventure leads, its trip starts by itself (QUEST-20)
        self.run_lua("""M.px, M.py = 0.66, 0.62; M.advance(0.01)
            local p = NS2.store:get('partner', NS2.Game.charKey()); p.ready = {atMeet = true, ready = true, left = 0}
            NS2.store:set('partner', NS2.Game.charKey(), p)
            T.e = T.townRows(false); NS2.Together.filter(T.e)""")
        self.assertEqual(self.ev('T.e.together.phase'), 'go')
        self.assertEqual(self.ev('T.e.rows[1].title'), 'Go to Duskwood together with Lenna Bumblewit')

    def test_out_there_only_the_quests_for_both(self):
        self.login(TOWN_HERE)
        self.run_lua(TOGETHER + """
            T.e = {inTown = false, rows = {
                {id = 'o1', kind = 'quest-obj', title = 'Kill Skeletal Fiend 0/15 · with Lenna Bumblewit', steps = {}},
                {id = 'o2', kind = 'quest-obj', title = 'Collect Bronze Tube 0/1', ahead = true, steps = {}},
                {id = 'c1', kind = 'craft', title = 'Make 3 Heavy Copper Maul', steps = {}},
                {id = 'g1', kind = 'gather', title = 'Gather 39 Coarse Stone', steps = {}}}}
            NS2.Together.filter(T.e)""")
        self.assertEqual(self.ev('T.titles(T.e)'), 'Kill Skeletal Fiend 0/15 · with Lenna Bumblewit|Your own: 3 for later')

    def test_her_word_on_the_partner_line_and_end_and_resume(self):
        self.login(TOWN_HERE)
        self.run_lua(TOGETHER)
        self.run_lua("NS2.Partner.hear('AF2P', 'R\t0\t2\tBuy 20 Heavy Mageweave Bandage\t0', 'PARTY', 'Lenna Bumblewit')")
        self.assertEqual(self.ev('NS2.Companion.partnerText()'),
                         'Adventure with Lenna Bumblewit · Duskwood · Lenna: 2 left (Buy 20 Heavy Mageweave Bandage)')
        items = ("(function() local o = {} for _, it in ipairs(NS2.Companion.menuItems()) do o[#o + 1] = it.text end "
                 "return table.concat(o, '|') end)()")
        self.assertIn('End adventure with Lenna Bumblewit', self.ev(items))
        self.run_lua("NS2.Together.endIt(); T.e = T.townRows(true); NS2.Together.filter(T.e)")
        self.assertIn('Make 3 Heavy Copper Maul', self.ev('T.titles(T.e)'))                        # his own list back
        self.assertIn('Resume adventure with Lenna Bumblewit', self.ev(items))
        self.run_lua("NS2.Together.resume(); T.e = T.townRows(true); NS2.Together.filter(T.e)")
        self.assertNotIn('Make 3 Heavy Copper Maul', self.ev('T.titles(T.e)'))


class FlightGlowTests(RouteCase):
    """ROUTE-23 (11-25: "yes to the Flight master because brittany never ever knows where to fly to")."""
    NODES = r"""
        GetTaxiMapID = function() return 1453 end
        C_TaxiMap = {GetAllTaxiNodes = function() return {
            {slotIndex = 1, name = 'Stormwind', position = {x = 0.62, y = 0.71}},
            {slotIndex = 2, name = 'Lakeshire', position = {x = 0.90, y = 0.90}},
            {slotIndex = 3, name = 'Sentinel Hill', position = {x = 0.20, y = 0.20}}} end}
        TaxiNodeGetType = function(i) return i == 1 and 'CURRENT' or 'REACHABLE' end
        TaxiNodeName = function(i) return ({'Stormwind', 'Lakeshire', 'Sentinel Hill'})[i] end
        TaxiFrame = CreateFrame('Frame'); TaxiButton1 = CreateFrame('Button'); TaxiButton2 = CreateFrame('Button')
        TaxiButton3 = CreateFrame('Button')
    """

    def test_the_node_nearest_a_far_stop_glows(self):
        self.login(TOWN_HERE)
        self.run_lua(self.NODES + """
            T.far2 = T.row('vendor:7|vendor-sell', 'Sell junk (2)', {kind = 'vendor-sell', stop = 'vendor:7',
                placeName = 'Brog Hamfist', place = {map = 1453, x = 0.21, y = 0.21}})
            T.show({T.far2}, {inTown = false}); M.advance(0.3)
            M.fire('TAXIMAP_OPENED'); M.advance(0.5)""")
        self.assertEqual(self.ev('NS2.FlightGlow.shown.slot'), 3)
        self.assertEqual(self.ev('NS2.FlightGlow.shown.text'), 'Closest to Brog Hamfist')
        self.assertIn('Fly to Sentinel Hill', self.ev("table.concat(M.printed, '|')"))
        self.run_lua("M.fire('TAXIMAP_CLOSED')")
        self.assertFalse(self.ev('NS2.FlightGlow.widgets.frame:IsShown()'))

    def test_a_near_stop_glows_nothing(self):
        self.login(TOWN_HERE)
        self.run_lua(self.NODES + "T.show({T.vendor}, {inTown = false}); M.advance(0.3); M.fire('TAXIMAP_OPENED'); M.advance(0.5)")
        self.assertIsNone(self.ev('NS2.FlightGlow.shown'))



MINIMAP = r"""
Minimap = CreateFrame('Frame', 'Minimap')
Minimap.GetWidth = function() return 140 end
Minimap.GetHeight = function() return 140 end
Minimap.GetZoom = function() return 4 end
GetMinimapShape = function() return 'ROUND' end
"""


class MiniTrailTests(RouteCase):
    """UI-59 (11-25, D: "if HUD is disable then yes do D, when hud is open do not show (or at least have a button to turn
    it off or on)")."""
    def test_dots_to_the_stop_and_the_next_stops_numbered(self):
        self.login(TOWN_HERE)
        self.run_lua(MINIMAP + "; T.town({T.vendor, T.repair, T.bank, T.mail}); M.px, M.py = 0.635, 0.716; M.advance(0.5)")
        d = "NS2.MiniTrail.drawn"
        self.assertGreater(self.ev(f"{d}.dots"), 0)
        self.assertEqual(self.ev(f"{d}.stops[1].num"), 1)
        self.assertEqual(self.ev(f"{d}.stops[1].title"), 'Marda Weller')
        self.assertFalse(self.ev(f"{d}.stops[1].rim"))
        self.assertTrue(self.ev("NS2.MiniTrail.widgets.dots[1]:IsShown()"))
        # the ore HUD shows: nothing of ours on it
        self.run_lua("NS2.Hud.on = true; M.advance(0.2)")
        self.assertIsNone(self.ev(d))
        self.assertFalse(self.ev("NS2.MiniTrail.widgets.dots[1]:IsShown()"))
        self.run_lua("NS2.Hud.on = false; M.advance(0.2)")
        self.assertIsNotNone(self.ev(d))
        # switched off in Settings
        self.run_lua("NS2.store:set('settings', 'account', {noMiniTrail = true}); M.advance(0.2)")
        self.assertIsNone(self.ev(d))

    def test_while_shortest_path_draws_its_line_ours_stays_off(self):
        # UI-59b (11-27: "these two separate different dotted lines are confusing i don't even know what the other one is")
        self.login(TOWN_HERE)
        self.run_lua(MINIMAP + "; T.town({T.vendor, T.repair, T.bank, T.mail}); M.px, M.py = 0.635, 0.716; M.advance(0.5)")
        self.assertGreater(self.ev("NS2.MiniTrail.drawn.dots"), 0)
        self.run_lua("SPF.route = {owner = nil, stops = {{title = 'Journey to Stormwind City'}}}; NS2.MiniTrail.spfAt = nil"
                     "; M.px = 0.636; M.advance(0.6)")
        self.assertEqual(self.ev("NS2.MiniTrail.drawn.dots"), 0)                      # its line alone
        self.assertEqual(self.ev("NS2.MiniTrail.drawn.stops[1].num"), 1)              # the numbered stops stay
        self.run_lua("SPF.route = nil; NS2.MiniTrail.spfAt = nil; M.px = 0.635; M.advance(0.6)")
        self.assertGreater(self.ev("NS2.MiniTrail.drawn.dots"), 0)

    def test_a_far_stop_rides_the_rim(self):
        self.login(TOWN_HERE)
        self.run_lua(MINIMAP + """
            T.far3 = T.row('vendor:8|vendor-sell', 'Sell junk (2)', {kind = 'vendor-sell', stop = 'vendor:8',
                placeName = 'Brog Hamfist', place = {map = 1453, x = 0.21, y = 0.21}})
            T.town({T.far3}); M.advance(0.5)""")
        self.assertTrue(self.ev("NS2.MiniTrail.drawn.stops[1].rim"))
        self.assertTrue(self.ev("NS2.MiniTrail.widgets.stops[1].tip:IsShown()"))


class TownTests(RouteCase):
    # ROUTE-03, ROUTE-03a, ROUTE-13 (11-18: "i think questing should remain on and addon doesn't take over automaticaaly
    # to set the waypoints... keep the arrow"; "clicking on a row should set waypoint yes")
    # a waypoint set before ours (RestedXP deleted 11-24: ours follows the arrow's place by itself, ROUTE-03b)
    THEIRS = "; M.waypoint = {uiMapID = 1453, position = {x = 0.1, y = 0.1}}"

    def test_a_click_sets_ours_once_named_and_it_comes_off_when_that_place_is_done(self):
        self.login(TOWN_HERE + self.THEIRS)
        self.run_lua("T.town({T.vendor, T.repair, T.bank}); T.click(3)")         # the bank
        self.assertEqual(wp(self), '1453 0.62 0.70')
        self.assertEqual(self.ev('NS2.Arrow.state.wp.name'), 'the bank\nTake 4')                  # ROUTE-13b: never said twice
        self.run_lua("M.advance(1.1); M.waypoint = {uiMapID = 1453, position = {x = 0.2, y = 0.2}}; M.fire('USER_WAYPOINT_UPDATED')")
        self.assertEqual(wp(self), '1453 0.20 0.20')                              # never put back
        self.run_lua("T.town({T.vendor, T.repair})")                              # the bank done
        self.assertEqual(wp(self), '1453 0.64 0.72')                              # ROUTE-03b: the next place's

    def test_set_on_a_doable_row_it_comes_off_once_only_greyed_rows_are_left_there(self):
        # 11-19: the house's waypoint stayed after the Heavy Armor Kit was bought, its "Waits for gold" rows still there
        self.login(TOWN_HERE + self.THEIRS)
        grey = ("T.row('house|buy2', 'Buy 4 Greater Astral Essence', {stop = 'house', n = 3, placeName = 'the auction house', "
                "place = {map = 1453, x = 0.61, y = 0.71}, grey = 'Waits for gold'})")
        live = ("T.row('house|buy1', 'Buy 1 Heavy Armor Kit', {stop = 'house', n = 3, placeName = 'the auction house', "
                "place = {map = 1453, x = 0.61, y = 0.71}})")
        self.run_lua(f"T.town({{T.vendor, {live}, {grey}}}); T.click(2)")
        self.assertEqual(wp(self), '1453 0.61 0.71')
        self.run_lua(f"T.town({{T.vendor, {grey}}})")                                # bought: only the greyed one
        self.assertEqual(wp(self), '1453 0.64 0.72')                              # off the house: the next place's
        self.run_lua(f"T.town({{T.vendor, {grey}}}); T.click(2)")                     # a click on the greyed one stays
        self.assertEqual(wp(self), '1453 0.61 0.71')
        self.run_lua(f"T.town({{T.vendor, {grey}}})")
        self.assertEqual(wp(self), '1453 0.61 0.71')

    def test_a_waypoint_set_while_the_place_greyed_comes_off_without_his_aim(self):
        # ROUTE-13a (11-24: our waypoint on the house, "set while doable: no", stayed with nothing to do there)
        self.login(TOWN_HERE + self.THEIRS)
        grey = ("T.row('house|buy2', 'Buy 1 Pattern: Mooncloth Robe', {stop = 'house', n = 3, placeName = 'the auction house', "
                "place = {map = 1453, x = 0.61, y = 0.71}, grey = 'Next visit: you were already there'})")
        self.run_lua(f"T.town({{T.vendor, {grey}}})")
        self.run_lua("NS2.Arrow.mapPin({map = 1453, x = 0.61, y = 0.71}, 'the auction house', '', nil, 'house'); "
                     "NS2.Arrow.state.wpTagDoable = false")                       # as his report: set, flagged not doable
        self.run_lua(f"T.town({{T.vendor, {grey}}})")
        self.assertEqual(wp(self), '1453 0.64 0.72')                              # off the house: the doable place's

    def test_the_quest_tracked_before_is_not_tracked_again_once_ours_comes_off(self):
        # ROUTE-03c (11-26: the game's quest marker "floats or just slides"; was: given back, 11-19)
        self.login(TOWN_HERE + """; M.sq = 123
            C_SuperTrack.SetSuperTrackedUserWaypoint = function(on) M.supertrack = on; if on then M.sq = 0 end end
            C_SuperTrack.GetSuperTrackedQuestID = function() return M.sq end
            C_SuperTrack.IsSuperTrackingUserWaypoint = function() return M.supertrack == true end
            C_SuperTrack.SetSuperTrackedQuestID = function(id) M.sq = id; M.supertrack = false end
            C_QuestLog = C_QuestLog or {}
            C_QuestLog.GetLogIndexForQuestID = function(id) if id == 123 then return 4 end end""")
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2)")
        self.assertEqual(self.ev('M.sq'), 0)                                        # ours tracked now
        self.run_lua("T.town({T.vendor})")                                         # the bank done: the next place's
        self.assertEqual(self.ev('M.sq'), 0)
        self.run_lua("T.town({})")                                                 # all done: ours off
        self.assertEqual(self.ev('M.sq'), 0)                                        # nothing tracked in its place

    def test_caught_up_gives_the_guides_waypoint_back(self):
        self.login(TOWN_HERE + self.THEIRS)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(1)")
        self.assertEqual(wp(self), '1453 0.64 0.72')
        self.run_lua("""T.town({T.row('house|buy', 'Buy 20 Light Leather', {stop = 'house', n = 2, placeName = 'the auction house',
            place = {map = 1453, x = 0.61, y = 0.71}, grey = "Checked when you're next at the house"})})""")
        self.assertTrue(self.ev('NS2.errands.caughtUp'))
        self.assertEqual(wp(self), '1453 0.10 0.10')

    def test_no_pin_for_an_npcs_stop(self):
        # ROUTE-20g (11-26: "something we are doing is wrong with shortest path, it should never be that high"): every pin
        # of ours had Shortest Path plan a trip of its own; an NPC's stop needs none
        self.login(TOWN_HERE)
        self.run_lua("NS2.Arrow.npcRow = T.npcRow0; T.town({T.vendor, T.mail}); M.advance(0.3)")
        self.assertIsNone(wp(self))                                                   # Marda Weller: her disc leads
        self.run_lua("T.click(1); M.advance(0.3)")
        self.assertIsNone(wp(self))                                                   # nor on his click
        self.run_lua("T.town({T.mail}); M.advance(0.3)")
        self.assertEqual(wp(self), '1453 0.60 0.71')                                  # the mailbox: nobody there

    def test_an_npcs_lead_takes_an_earlier_stops_pin_off(self):
        # ROUTE-20h (11-27, Sparkwright in Ironforge: "the waypoints weren't sending me to where we wanted to go. the world map
        # was pointing to routes the companion never took me to": the Library's pin stayed while Thurgrum, Tilli and
        # Bryllia led, its Study still to do)
        self.login(TOWN_HERE)
        self.run_lua("M.px, M.py = 0.55, 0.62; M.advance(0.01)")                       # away from both
        self.run_lua("NS2.Arrow.npcRow = T.npcRow0; T.town({T.mail, T.vendor}); M.advance(0.3)")
        self.assertEqual(wp(self), '1453 0.60 0.71')                                  # the mailbox leads: its pin
        self.run_lua("T.town({T.vendor, T.mail}); M.advance(0.3); M.advance(3)")        # UI-42a: once it has settled
        self.assertIsNone(wp(self))                                                   # Marda leads: the mailbox's is off
        self.run_lua("T.show({T.vendor, T.mail}, {inTown = false}); M.advance(0.3); M.advance(3)")
        self.assertIsNone(wp(self))                                                   # out of town alike
        self.run_lua("T.show({T.mail, T.vendor}, {inTown = false}); M.advance(0.3); M.advance(3)")
        self.assertEqual(wp(self), '1453 0.60 0.71')

    def test_a_far_trip_takes_the_stop_befores_pin_off(self):
        # ROUTE-20j (11-27: "compass pointing to what was my last quest. i dinged and hit 20. now its telling me to turn in
        # hogger")
        self.login(TOWN_HERE)
        self.run_lua("M.px, M.py = 0.55, 0.62; M.advance(0.01)")
        self.run_lua("T.show({T.mail}, {inTown = false}); M.advance(0.3); M.advance(3)")
        self.assertEqual(wp(self), '1453 0.60 0.71')                                  # the spot before: its pin
        # ROUTE-20k (11-27: "the waypoint was on the shortest path taking me to the flight master"): off BEFORE the trip
        # goes, so Shortest Path never keeps it to give back (and journey to) when the trip ends
        self.run_lua("""T.pinAtSend = 'not sent'
            local nav = ShortestPathForever.API.NavigateRoute
            ShortestPathForever.API.NavigateRoute = function(...)
                local w = C_Map.GetUserWaypoint and C_Map.GetUserWaypoint()
                T.pinAtSend = w and 'pin' or 'none'
                return nav(...)
            end""")
        self.run_lua("T.show({T.far, T.mail}, {inTown = false}); T.click(1); M.advance(0.3); M.advance(3)")
        self.assertIsNotNone(self.ev('SPF.route'))                                     # the far trip: Shortest Path's
        self.assertIsNone(wp(self))                                                   # the old pin: off
        self.assertEqual(self.ev('T.pinAtSend'), 'none')

    def test_leaving_town_takes_a_clicks_waypoint_off(self):
        self.login(TOWN_HERE + self.THEIRS)
        self.run_lua("T.town({T.vendor}); T.click(1); T.show({}, {inTown = false})")
        self.assertEqual(wp(self), '1453 0.10 0.10')

    def test_out_of_town_the_arrows_place_gets_ours_too(self):
        # ROUTE-03b (11-26: "upon reload, the first todo doesn't place a waypoint ... after i repiar/vendor, doesn't
        # automatically place a waypoint for whats after")
        self.login(TOWN_HERE)
        self.run_lua("T.show({T.vendor}, {inTown = false}); M.advance(0.3)")
        self.assertEqual(wp(self), '1453 0.64 0.72')
        # the place moves (a quest's next spot): ours moves with it
        self.run_lua("T.vendor.place = {map = 1453, x = 0.66, y = 0.74}; T.show({T.vendor}, {inTown = false}); M.advance(0.3)")
        self.assertEqual(wp(self), '1453 0.66 0.74')
        # nothing left there: off
        self.run_lua("T.show({}, {inTown = false}); M.advance(0.3)")
        self.assertIsNone(wp(self))

    def test_a_right_click_takes_it_off(self):
        # UI-39
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2); NS2.Arrow.unpin()")
        self.assertIsNone(wp(self))

    def test_ours_follows_the_arrows_place_by_itself(self):
        # ROUTE-03b (11-18: "if restedXP is NOT installed, then also use waypoitns"; RestedXP deleted 11-24)
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.repair, T.bank})")
        self.assertEqual(wp(self), '1453 0.64 0.72')
        self.assertEqual(self.ev('NS2.Arrow.state.wp.name'), 'Marda Weller\nSell junk (6) (+1 more)')   # ROUTE-13b
        self.run_lua("T.town({T.bank})")                                          # Marda done: the next place
        self.assertEqual(wp(self), '1453 0.62 0.70')
        self.run_lua("T.town({})")                                                # all done
        self.assertIsNone(wp(self))
        self.assertEqual(self.ev("SPF.count('NavigateRoute')"), 0)                # in town no route is sent
        self.assertIsNone(self.ev('W.pit'))                                       # no Pitstop

PLATES = r"""
T.plates, T.guids = {}, {}
C_NamePlate = {GetNamePlateForUnit = function(u) return T.plates[u] end}
UnitGUID = function(u) return T.guids[u] end
C_TooltipInfo = C_TooltipInfo or {}
C_TooltipInfo.GetUnit = function(u) return T.tips and T.tips[u] or nil end
function T.npcIn(unit, npc, title)
    T.plates[unit] = CreateFrame('Frame')
    T.guids[unit] = 'Creature-0-3110-0-12345-' .. npc .. '-0000ABCDEF'
    if title then T.tips = T.tips or {}; T.tips[unit] = {lines = {{leftText = 'Someone'}, {leftText = title}}} end
    M.fire('NAME_PLATE_UNIT_ADDED', unit)
end
function T.badge(unit) return NS2.Plates.badges[T.plates[unit]] end
function T.over(unit)
    local b = T.badge(unit)
    local m = b and rawget(b, 'mark')
    if not (b and b:IsShown() and m) then return nil end
    return b.num:GetText() .. ' ' .. b.label:GetText() .. (m.next and ' (next)' or '')
end
"""


class PlateTests(RouteCase):
    """ROUTE-14 (11-18: "i like the number over npcs heads actually that would really help"; "make it look cool and
    visible")."""

    def test_the_errand_npcs_carry_their_numbers_the_arrows_stop_bright(self):
        self.login()
        self.run_lua(PLATES)
        self.run_lua("T.town({T.vendor, T.repair, T.bank}); T.npcIn('nameplate1', 4983); T.npcIn('nameplate2', 2455, 'Banker')"
                     "; T.npcIn('nameplate3', 9999, 'Fisherman')")
        self.assertEqual(self.ev("T.over('nameplate1')"), '1 Sell junk (6), Repair (next)')
        self.assertEqual(self.ev("T.over('nameplate2')"), '2 Take 4 from the bank')         # every banker: the bank's
        self.assertIsNone(self.ev("T.over('nameplate3')"))                                  # nobody's errand

    def test_the_disc_keeps_its_own_brightness_and_size_whatever_the_nameplate_does(self):
        # ROUTE-14f (11-27: "i don't want faint icons form afar i want solid icons because i'm trying to find the icon from
        # afar. i want to see from afar what i see up close.")
        self.login()
        self.run_lua(PLATES)
        self.run_lua("""T.ignored = {}
            local make = CreateFrame
            CreateFrame = function(...)
                local f = make(...)
                rawset(f, 'SetIgnoreParentAlpha', function(self, on) T.ignored.alpha = on end)
                rawset(f, 'SetIgnoreParentScale', function(self, on) T.ignored.scale = on end)
                return f
            end
            T.town({T.vendor, T.repair, T.bank}); T.npcIn('nameplate1', 4983)
            CreateFrame = make""")
        self.assertTrue(self.ev("T.ignored.alpha"))                                   # the nameplate's fade: not ours
        self.assertTrue(self.ev("T.ignored.scale"))
        self.run_lua("M.px = 0.10; M.advance(0.3)")                                    # far off
        self.assertGreaterEqual(self.ev("rawget(T.badge('nameplate1'), 'scaled')"), 1)  # never under its own size

    def test_no_disc_over_a_quest_mob_to_kill(self):
        # ROUTE-14e (11-26: "no need to put them on the quest mobs to kill, mf plater does that for me")
        self.login()
        self.run_lua(PLATES)
        self.run_lua("""T.kill = T.row('npc:3098|quest-obj', 'Kill 8 Mottled Boar', {kind = 'quest-obj', stop = 'npc:3098',
                placeName = 'Mottled Boar', place = {map = 1453, x = 0.63, y = 0.72}})
            T.talk = T.row('npc:4983|quest-obj', 'Speak with Marda', {kind = 'quest-obj', stop = 'npc:4983',
                placeName = 'Marda Weller', place = {map = 1453, x = 0.64, y = 0.72}})
            UnitCanAttack = function(_, u) return u == 'nameplate1' end
            T.show({T.kill, T.talk}, {inTown = false}); M.advance(0.3)
            T.npcIn('nameplate1', 3098); T.npcIn('nameplate2', 4983)""")
        self.assertIsNone(self.ev("T.over('nameplate1')"))                                  # the boar: Plater's
        self.assertIsNotNone(self.ev("T.over('nameplate2')"))                               # someone to talk to: ours

    def test_an_auctioneer_or_banker_is_known_without_the_tooltip(self):
        # 11-19: 40 nameplates in Stormwind's auction house, none numbered (no title line to read on Forever's client)
        self.login()
        self.run_lua(PLATES)
        self.run_lua("NS2.GuideData = NS2.GuideData or {}; NS2.GuideData.places = NS2.GuideData.places or {}; "
                     "NS2.GuideData.places.bank = {2455}; C_TooltipInfo.GetUnit = function() return nil end; "
                     "UnitName = function(u) return u == 'nameplate7' and 'Auctioneer Jaxon' or 'Someone' end; "
                     "T.town({T.bank, T.row('house|house-buy', 'Buy 1 Fine Thread', {kind = 'house-buy', stop = 'house', n = 3, "
                     "placeName = 'the auction house', place = {map = 1453, x = 0.61, y = 0.71}})}); "
                     "T.npcIn('nameplate2', 2455); T.npcIn('nameplate7', 15659)")
        self.assertEqual(self.ev("T.over('nameplate2')"), '2 Take 4 from the bank (next)')
        self.assertEqual(self.ev("T.over('nameplate7')"), '3 Buy 1 Fine Thread')

    def test_a_done_stop_loses_its_number_and_the_next_lights_up(self):
        self.login()
        self.run_lua(PLATES)
        self.run_lua("T.town({T.vendor, T.bank}); T.npcIn('nameplate1', 4983); T.npcIn('nameplate2', 2455, 'Banker')")
        self.run_lua("T.town({T.bank})")
        self.assertIsNone(self.ev("T.over('nameplate1')"))
        self.assertEqual(self.ev("T.over('nameplate2')"), '2 Take 4 from the bank (next)')

    def test_out_of_town_none_and_a_far_trips_npc_is_marked(self):
        self.login()
        self.run_lua(PLATES)
        self.run_lua("T.town({T.vendor}); T.npcIn('nameplate1', 4983); T.show({}, {inTown = false})")
        self.assertIsNone(self.ev("T.over('nameplate1')"))
        # 11-18 (the Grove of the Ancients, no mailbox): out of a town an errand at an NPC carries its order's number
        self.run_lua("T.show({T.near}, {inTown = false}); T.npcIn('nameplate5', 6)")
        self.assertEqual(self.ev("T.over('nameplate5')"), '1 Sell junk (3) (next)')
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); T.npcIn('nameplate4', 5)")
        self.assertEqual(self.ev("T.over('nameplate4')"), '1 Buy 5 Simple Wood (next)')

    def test_out_of_town_a_stop_done_where_he_stands_carries_its_number(self):
        # 11-18 (Darkshire, "Repair" at Gavin Gnarltree 41 yd and nothing over his head: "no numbrers over peoples
        # heads"): out of town the stop of a step done where he stands is keyed "vendor:1234#now"
        self.login()
        self.run_lua(PLATES)
        self.run_lua("""T.show({T.row('vendor:7#now|remind:Repair', 'Repair', {kind = 'repair', stop = 'vendor:7#now', n = 1,
            placeName = 'Gavin Gnarltree', place = {map = 27, x = 0.52, y = 0.40}})}, {inTown = false}); T.npcIn('nameplate6', 7)""")
        self.assertEqual(self.ev("T.over('nameplate6')"), '1 Repair (next)')

    def test_his_own_pin_marks_its_npc_as_the_arrows_stop(self):
        # ROUTE-14a (11-19: "when i looked up an item and click on the list the arrow poitned me but i did not get the
        # numberr above the persons head")
        self.login()
        self.run_lua(PLATES)
        self.run_lua("T.town({T.vendor, T.bank}); T.npcIn('nameplate1', 4983); T.npcIn('nameplate8', 5150)")
        self.assertIsNone(self.ev("T.over('nameplate8')"))
        self.run_lua("NS2.Arrow.pin({map = 1453, x = 0.5, y = 0.5}, 'Tilli Thistlefuzz', true, 5150); NS2.Plates.refresh()")
        self.assertEqual(self.ev("T.over('nameplate8')"), '1 Tilli Thistlefuzz (next)')
        self.assertEqual(self.ev("T.over('nameplate1')"), '1 Sell junk (6)')                # the companion's: not bright
        self.run_lua("NS2.Arrow.unpin(); NS2.Plates.refresh()")
        self.assertIsNone(self.ev("T.over('nameplate8')"))

    def test_a_nameplate_gone_takes_its_number_with_it(self):
        self.login()
        self.run_lua(PLATES)
        self.run_lua("T.town({T.vendor}); T.npcIn('nameplate1', 4983); M.fire('NAME_PLATE_UNIT_REMOVED', 'nameplate1')")
        self.assertIsNone(self.ev("T.over('nameplate1')"))


class GatherGoTests(RouteCase):
    """ROUTE-12 (11-18, Idlewood in Stormwind: "i just clicked on the go pick peacebloom in wetfaall and it didn't give me
    the shortest path"): a gather row's "Go:" starts its spot's trip, a far one Shortest Path's; pressed again it lists
    the other spots. A far spot picked from the list goes to Shortest Path too."""
    ROW = """
        T.g = T.row('field|gather:2447', 'Gather 19 Peacebloom', {kind = 'gather', stop = 'field',
            steps = {{kind = 'gather', item = '2447', name = 'Peacebloom', count = 19}}})
        T.spot = {text = 'Pick Peacebloom in Westfall', zone = 'Westfall', level = 12, perHour = 40, trip = 4,
            place = {map = 1436, x = 0.51, y = 0.43, zone = 'Westfall'}}
        NS2.Farm.where = function() return {T.spot} end
        -- Westfall lies apart from Stormwind (the mock puts every map in one world: its node at (64, 68) would be 350 yd
        -- from the Trade District, ROUTE-12h's near; 11-25)
        local worldPos = C_Map.GetWorldPosFromMapPos
        C_Map.GetWorldPosFromMapPos = function(map, pos)
            local c, w = worldPos(map, pos)
            if map == 1436 and type(w) == 'table' then w = {x = w.x + 20000, y = w.y} end
            return c, w
        end
    """

    def test_go_in_a_city_hands_a_far_spot_to_shortest_path_and_pressed_again_lists_the_spots(self):
        self.login(TOWN_HERE)
        self.run_lua(self.ROW + "; NS2.Farming.pickNeed({item = '2447', count = 19, tier = 'prof'}, T.spot); T.town({T.g})")
        self.assertIsNone(self.ev('SPF.route'))                                     # a pick alone in a city sends nothing
        GP = 'NS2.GatherPick'
        self.assertEqual(self.ev(f'({GP}.label(T.g))'), 'Go: Pick Peacebloom in Westfall')
        self.assertEqual(self.ev(f'select(2, {GP}.press(T.g))'),
                         'Shortest Path leads to Pick Peacebloom in Westfall. Press again for other spots.')
        self.assertEqual(self.ev('SPF.titles()'), 'Pick Peacebloom in Westfall')
        self.assertEqual(self.ev(f'({GP}.label(T.g))'), 'Where to get 19 Peacebloom?')
        self.assertEqual(self.ev(f'({GP}.press(T.g))'), 'shown')
        self.assertTrue(self.ev(f'{GP}.isShown()'))
        self.assertEqual(self.ev("SPF.count('NavigateRoute')"), 1)

    def test_make_moneys_go_farm_sends_the_trip_at_once_even_one_sent_before(self):
        # ROUTE-12c (11-23, his partner on Make Money: "Killing the skeletal horrors", "Go Farm": no Shortest Path trip)
        self.login(TOWN_HERE)
        self.run_lua(self.ROW + "; NS2.Route.state.autoKey = 'row:farm:1436:0.51:0.43'")  # a trip there once, ended
        self.run_lua("NS2.Farming.pickSpot({key = 'spot:x', label = 'Kill Skeletal Horror', zone = 'Westfall', "
                     "place = {map = 1436, x = 0.51, y = 0.43}}, true)")
        self.assertEqual(self.ev("SPF.count('NavigateRoute')"), 1)
        self.assertEqual(self.ev('SPF.titles()'), 'Kill Skeletal Horror')
        self.run_lua("NS2.Farming.goFarm()")                                        # pressed again: sent again
        self.assertEqual(self.ev("SPF.count('NavigateRoute')"), 2)

    def test_a_far_spot_picked_from_the_list_goes_to_shortest_path(self):
        self.login(TOWN_HERE)
        self.run_lua(self.ROW + "; T.town({T.g}); NS2.GatherPick.show(T.g); NS2.GatherPick.pick(1)")
        self.assertEqual(self.ev('SPF.titles()'), 'Pick Peacebloom in Westfall')
        self.assertEqual(self.ev('NS2.Farming.picked().item'), '2447')
        self.assertFalse(self.ev('NS2.GatherPick.isShown()'))

    def test_hide_folds_the_list_only_the_arrow_stays(self):
        # UI-19 (11-18: "when i click hide i still want to see the arrow and text block, hide should just hide the list")
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.bank}); NS2.Companion.fold()")
        self.assertFalse(self.ev('W.rows[1].frame:IsShown()'))
        self.assertTrue(self.ev('W.arrow:IsShown()'))
        self.assertTrue(self.ev('W.button:IsShown()'))
        self.assertEqual(self.ev('W.foldText:GetText()'), '+')                              # UI-55: + and -
        self.run_lua("NS2.Companion.fold()")
        self.assertTrue(self.ev('W.rows[1].frame:IsShown()'))


class ClickTests(RouteCase):
    def test_a_click_on_a_far_row_sends_its_trip(self):
        # ROUTE-12 (11-18: "use shortest path for anything over a certain distance... like maybe... over 500 yards")
        self.login()
        self.run_lua("T.show({T.far}, {inTown = false}); M.waypoint = nil; T.click(1)")
        self.assertEqual(self.ev('SPF.titles()'), 'Thurman Mullby · Dun Morogh')                # ROUTE-12d
        self.assertIsNone(self.ev('SPF.route.stops[1].hold'))
        self.assertIsNone(self.ev('M.waypoint'))                                  # its markers, not ours

    def test_a_click_on_a_near_row_is_ours(self):
        self.login()
        self.run_lua("T.show({T.near}, {inTown = false}); T.click(1)")
        self.assertIsNone(self.ev('SPF.route'))
        self.assertEqual(wp(self), '27 0.53 0.40')

    def test_in_town_a_click_never_sends_a_trip(self):
        self.login(TOWN_HERE)
        self.run_lua("T.town({T.vendor, T.bank}); T.click(2)")
        self.assertIsNone(self.ev('SPF.route'))
        self.assertEqual(wp(self), '1453 0.62 0.70')                              # the clicked one

    def test_a_clicked_trip_sticks_when_its_row_changes(self):
        # ROUTE-04a (11-19: "when i clicked on a row i expect that to take me there and it to stick right?")
        self.login()
        self.run_lua("""
            T.far.steps = {{kind = 'train', rule = 'TRAIN-01'}}
            T.show({T.far}, {inTown = false}); T.click(1)
            T.moved = T.row('vendor:5#now|train', 'Train level 20 spells', {kind = 'train', stop = 'vendor:5#now',
                placeName = 'Thurman Mullby', place = T.far.place, steps = {{kind = 'train', rule = 'TRAIN-01'}}})
            T.show({T.moved}, {inTown = false})                             -- the same work, another row
        """)
        self.assertEqual(self.ev("SPF.count('Cancel')"), 0)
        self.assertEqual(self.ev("NS2.Route.state.single"), 'vendor:5#now|train')
        self.assertTrue(self.ev("NS2.Route.keepSteps()['train|nil|TRAIN-01']"))
        self.run_lua("T.show({}, {inTown = false})")                          # done: the trip ends
        self.assertEqual(self.ev("SPF.count('Cancel')"), 1)
        self.assertIsNone(self.ev("NS2.Route.keepSteps()"))

    def test_clicking_it_again_while_away_stops_it(self):
        # ROUTE-02c (11-18: "how do i clear it ... just clicking it again removes it?")
        self.login()
        self.run_lua("T.show({T.far}, {inTown = false}); T.pressed = {}; T.click(1); T.click(1)")
        self.assertEqual(self.ev("SPF.count('Cancel')"), 1)
        self.assertEqual(self.ev('#T.pressed'), 0)
        self.assertEqual(self.ev('NS2.Companion.state.status'), 'Stopped going to Thurman Mullby.')

    def test_at_its_place_a_second_click_still_does_it(self):
        self.login()
        here = "T.row('mailbox|mail-collect', 'Collect your mail', {kind = 'mail-collect', stop = 'mailbox', n = 1, placeName = 'the mailbox', place = {map = 27, x = 0.5, y = 0.4}})"
        self.run_lua(f"T.town({{{here}}}); T.pressed = {{}}; T.click(1); T.click(1)")
        self.assertEqual(self.ev('#T.pressed'), 1)

    def test_a_far_farm_spot_is_its_trip_ending_on_arrival(self):
        self.login()
        self.run_lua("T.show({T.farm}, {inTown = false})")
        self.assertTrue(self.ev('SPF.titles()').startswith('Wetlands'))      # ROUTE-12d: the mock names every map Dun Morogh
        self.run_lua("SPF.route, SPF.ended.ArthasForever2 = nil, 'arrived'; NS2.Companion.refresh()")
        self.assertIsNone(self.ev('SPF.route'))                                  # arrived: not sent again

    def test_with_its_journeys_off_every_trip_is_ours_and_he_is_told_once(self):
        # ROUTE-01b (11-25: "My trip to westfall is not using shortest route": its "Enable journeys" off)
        self.login("ShortestPathForeverDB = {journey = false}")
        self.assertFalse(self.ev("NS2.Route.far(T.far.place)"))
        self.assertFalse(self.ev("NS2.Route.far(T.far.place)"))
        said = self.ev("table.concat(M.printed, '|')")
        self.assertEqual(said.count('journeys are switched off'), 1)
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1)")
        self.assertIsNone(self.ev('SPF.route'))
        self.assertIsNotNone(self.ev('M.waypoint'))                                  # ours, straight at it

    def test_a_refused_trip_is_asked_again_later(self):
        # ROUTE-01b: never given up for its row
        self.login()
        self.run_lua("""local nav = ShortestPathForever.API.NavigateRoute
            ShortestPathForever.API.NavigateRoute = function() table.insert(SPF.calls, 'NavigateRoute'); return false end
            T.q = T.row('quest:9', 'Kill Defias Trapper 0/15', {kind = 'quest-obj', stop = 'place:Defias Trapper',
                placeName = 'Defias Trapper', place = {map = 28, x = 0.60, y = 0.40}})
            NS2.Route.auto(T.q, {})
            ShortestPathForever.API.NavigateRoute = nav""")
        self.assertIsNone(self.ev('SPF.route'))
        self.run_lua("NS2.Route.auto(T.q, {})")
        self.assertIsNone(self.ev('SPF.route'))                                       # within 30 s: waits
        self.run_lua("M.advance(31); NS2.Route.auto(T.q, {})")
        self.assertIsNotNone(self.ev('SPF.route'))                                    # asked again

    def test_a_place_near_him_on_another_map_is_ours(self):
        # ROUTE-12h (11-25, Blackfathom Deeps' entrance reads Kalimdor: "shortest path is on when it shouldn't be")
        self.login()
        self.assertFalse(self.ev("NS2.Route.far({map = 28, x = 0.505, y = 0.40})"))        # 50 yd over the border
        self.assertFalse(self.ev("NS2.Route.far({map = 28, x = 0.549, y = 0.40})"))        # 490 yd
        self.assertTrue(self.ev("NS2.Route.far({map = 28, x = 0.56, y = 0.40})"))          # 600 yd: ROUTE-12f
        self.run_lua("""T.show({T.row('quest-obj:1', 'Kill Blackfathom Oracle', {kind = 'quest-obj', stop = 'field',
            placeName = 'Blackfathom Oracle', place = {map = 28, x = 0.505, y = 0.40}})}, {inTown = false})""")
        self.assertIsNone(self.ev('SPF.route'))

    def test_a_near_place_leading_ends_a_trip_of_ours_elsewhere(self):
        # ROUTE-12i (11-25: "shortest path is on when it shouldn't be")
        self.login()
        self.run_lua("T.show({T.far, T.near}, {inTown = false}); T.click(1)")
        self.assertIsNotNone(self.ev('SPF.route'))
        self.run_lua("T.click(2)")
        self.assertEqual(self.ev("SPF.count('Cancel')"), 1)
        self.assertIsNotNone(self.ev('M.waypoint'))                                  # ours on the near one

    def test_a_trip_to_the_same_place_runs_on_when_it_comes_near(self):
        # ROUTE-12i: the trip goes there already
        self.login()
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.mapID = 28; M.px = 0.58; M.advance(0.3)")
        self.assertFalse(self.ev("NS2.Route.far(T.far.place)"))
        self.assertTrue(self.ev("NS2.Route.go(T.far, nil) == false"))
        self.assertEqual(self.ev("SPF.count('Cancel')"), 0)

    def test_a_near_farm_spot_is_ours(self):
        self.login()
        self.run_lua("""T.show({T.row('farm', 'Skin Boars', {kind = 'farm-spot', stop = 'field', placeName = 'the boars',
            place = {map = 27, x = 0.52, y = 0.40}})}, {inTown = false})""")
        self.assertIsNone(self.ev('SPF.route'))

    def test_a_press_away_from_a_far_place_routes_there(self):
        self.login()
        self.run_lua("""NS2.Act.press = function(row) return 'away', 'Go to Thurman Mullby' end
            T.show({T.far}, {inTown = false}); NS2.Companion.press(W.rows[1].row, false)""")
        self.assertEqual(self.ev('SPF.titles()'), 'Thurman Mullby · Dun Morogh')                # ROUTE-12d

    def test_a_trip_for_a_row_ends_once_it_is_done(self):
        # ROUTE-04
        self.login()
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); T.show({}, {inTown = false})")
        self.assertEqual(self.ev("SPF.count('Cancel')"), 1)

    def test_a_guides_route_stays_out_of_town(self):
        self.login("SPF.route = {owner = 'RestedXP', stops = {{title = 'Kill Defias Pillagers'}}}")
        self.run_lua("""T.show({T.row('lock', 'Pick locks at Lake Everstill', {stop = 'field', placeName = 'Lake Everstill',
            place = {map = 1433, x = 0.407, y = 0.604}})}, {inTown = false})""")
        self.assertEqual(self.ev('SPF.titles()'), 'Kill Defias Pillagers')

    def test_a_far_find_pin_routes_there_a_near_one_is_ours(self):
        self.login()
        text = self.ev("NS2.Find.pin({name = 'Tharynn Bouden', npc = 66, place = {map = 1429, x = 0.42, y = 0.65, wx = 1, wy = 1}})")
        self.assertEqual(text, 'Tharynn Bouden: Shortest Path leads the way.')
        self.assertEqual(self.ev('SPF.route.stops[1].npc'), 66)
        self.run_lua("NS2.Route.cancel()")
        text = self.ev("NS2.Find.pin({name = 'Kreg Bilmn', place = NS2.Arrow.locate({map = 27, x = 0.52, y = 0.40}), dist = 200})")
        self.assertIsNone(self.ev('SPF.route'))
        self.assertEqual(wp(self), '27 0.52 0.40')


class HandOverTests(RouteCase):
    """ROUTE-12: a far trip's place in a town: Shortest Path to that town, then ours (straight, our waypoint)."""

    def test_in_its_town_ours_takes_over_and_it_ends_at_the_place(self):
        self.login("M.facing = 0")
        self.run_lua("NS2.Find.pin({name = 'Marda Weller', place = {map = 1453, x = 0.64, y = 0.72, wx = 1, wy = 1}})")
        self.assertEqual(self.ev('SPF.titles()'), 'Marda Weller')
        self.run_lua(TOWN_HERE + "; NS2.Route.state.guideDirty = true; NS2.Route.guide()")      # arrived in Stormwind
        self.assertEqual(self.ev("SPF.count('Pause')"), 1)
        self.assertEqual(self.ev('NS2.Route.state.straight.kind'), 'dest')
        self.assertEqual(wp(self), '1453 0.64 0.72')
        self.assertTrue(self.ev('NS2.Route.guide().straight'))
        self.run_lua("M.px, M.py = 0.64, 0.72; M.advance(0.3); NS2.Route.state.guideDirty = true; NS2.Route.guide()")
        self.assertEqual(self.ev("SPF.count('Cancel')"), 1)                      # there: done
        self.assertIsNone(wp(self))

    def test_its_guidance_coming_back_on_in_the_town_is_paused_again_and_logged(self):
        # ROUTE-12a, ROUTE-15 (11-22, Ashgrove off the Deeprun Tram into Ironforge: "it started flip flopping waypoints")
        self.login("M.facing = 0")
        self.run_lua("NS2.Find.pin({name = 'Marda Weller', place = {map = 1453, x = 0.64, y = 0.72, wx = 1, wy = 1}})")
        self.run_lua(TOWN_HERE + "; NS2.Route.state.guideDirty = true; NS2.Route.guide()")      # handed over
        self.assertEqual(self.ev("SPF.count('Pause')"), 1)
        self.run_lua("M.advance(0.3); NS2.Route.state.guideDirty = true; NS2.Route.guide()")
        self.assertEqual(self.ev("SPF.count('Pause')"), 1)                       # still paused: nothing to do
        self.run_lua("SPF.paused = nil; M.advance(3); NS2.Route.state.guideDirty = true; NS2.Route.guide()")
        self.assertEqual(self.ev("SPF.count('Pause')"), 2)                       # it came back on: paused again
        self.assertEqual(wp(self), '1453 0.64 0.72')                              # ours keeps the waypoint
        log = self.ev("(function() local o = {} for _, e in ipairs(NS2.store:log('route')) do o[#o+1] = e.what end "
                      "return table.concat(o, ' | ') end)()")
        self.assertIn('sent', log)
        self.assertIn('handed over in its town: its guidance paused', log)
        self.assertIn('its guidance came back: paused again', log)

    def test_out_in_the_open_it_stays_with_shortest_path(self):
        self.login()
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.px = 0.58; M.advance(0.3); NS2.Route.state.guideDirty = true; NS2.Route.guide()")
        self.assertEqual(self.ev("SPF.count('Pause')"), 0)


class ArrowTests(RouteCase):
    def draw(self):
        self.run_lua("M.advance(0.3); NS2.Arrow.state.dirty = true; NS2.Route.state.guideDirty = true; NS2.Arrow.draw()")

    def strokes(self):
        return self.ev('NS2.Arrow.shown.color') is not None                    # the mock draws no lines: its colour

    def trip(self):
        self.run_lua(FIELD + "M.facing = 0; T.show({T.far}, {inTown = false}); T.click(1)")

    def test_with_its_arrow_off_ours_is_its_arrow(self):
        # ROUTE-05 (11-18: "keep OUR arrow but the engine behind it is the shortest path arrow")
        self.login("ShortestPathForeverDB = {arrow = false}")
        self.trip()
        self.run_lua("SPF.point = {map = 27, x = 0.52, y = 0.40}; SPF.waypoints = {SPF.point, {map = 27, x = 0.53, y = 0.40}}")
        self.draw()
        self.assertTrue(self.ev('NS2.Arrow.shown.guide'))
        self.assertEqual(self.ev('NS2.Arrow.shown.top'), 'Thurman Mullby · Dun Morogh')         # ROUTE-12d
        # he stands at (0.5, 0.4) on map 27: the bend is 200 yd away, then 100 yd more along its walk
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), '300 yd, about 1 min')
        self.assertTrue(self.strokes())

    def test_with_its_arrow_on_ours_still_draws(self):
        # ROUTE-05c (11-25: "when shortest paths marker is on screen, we lose the arrow in our companion")
        # (was 11-18: "the shortest path arrow should probably stay on the screen for questing", no strokes)
        self.login()
        self.trip()
        self.run_lua("SPF.point = {map = 27, x = 0.52, y = 0.40}")
        self.draw()
        self.assertEqual(self.ev('NS2.Arrow.shown.top'), 'Thurman Mullby · Dun Morogh')         # ROUTE-12d
        self.assertTrue(self.strokes())

    def test_a_guides_route_is_not_ours_to_show(self):
        # ROUTE-05 (11-18: "lets go back to our own arrow that just points the straight line")
        self.login("SPF.route = {owner = 'RestedXP', stops = {{title = 'Kill Defias Pillagers'}}}; M.facing = 0")
        self.run_lua("T.show({T.near}, {inTown = false})")
        self.draw()
        self.assertFalse(self.ev('NS2.Arrow.shown.guide'))
        self.assertEqual(self.ev('NS2.Arrow.shown.top'), 'Kreg Bilmn')

    def test_any_other_step_reads_its_step_and_here_at_the_place(self):
        self.login("ShortestPathForeverDB = {arrow = false}")
        self.trip()
        self.run_lua("""SPF.left = 240
            SPF.legs = {{mode = 'walk', text = 'Walk to Dungar Longdrink', seconds = 30}, {mode = 'flight', text = 'Fly to Menethil Harbor', seconds = 210}}""")
        self.draw()
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), 'Walk to Dungar Longdrink · about 4 min')
        self.run_lua("SPF.legs = {{mode = 'walk', text = 'Walk to Thurman Mullby', seconds = 1}}; SPF.point = {map = 27, x = 0.5, y = 0.4}; SPF.waypoints = nil")
        self.draw()
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), 'Here')

    def no_way(self):
        # Shortest Path took the trip but shows no way: still searching
        self.run_lua("""SPF.loading = true
            ShortestPathForever.API.Journey = function() if SPF.loading then return nil, 'loading' end return nil, 'none' end
            ShortestPathForever.API.Guidance = function() if SPF.loading then return nil, 'loading' end return nil, 'none' end""")

    def test_while_it_searches_the_arrow_says_so_then_ours_leads_straight(self):
        # UI-14b (11-20, Find > Class trainer from Loch Modan: "nothing happens at all")
        self.login("ShortestPathForeverDB = {arrow = false}; M.facing = 0")
        self.no_way()
        self.run_lua("NS2.Find.pin({name = 'Bink', npc = 5144, place = {map = 1429, x = 0.42, y = 0.65, wx = 1, wy = 1}})")
        self.draw()
        self.assertEqual(self.ev('NS2.Arrow.shown.bottom'), 'Shortest Path is finding the way...')
        self.run_lua("M.advance(13)")
        self.draw()
        self.assertTrue(self.ev('NS2.Arrow.shown.guide'))
        self.assertEqual(self.ev('NS2.Arrow.shown.top'), 'Bink')                       # ours, straight at it
        self.assertTrue(self.ev('NS2.Route.guide().straight'))
        self.assertIn('Shortest Path found no way to Bink yet', self.ev('NS2.Companion.state.status'))
        self.assertIsNotNone(self.ev('SPF.route'))                                     # its search goes on
        # it finds the way: its arrow leads again
        self.run_lua("""ShortestPathForever.API.Guidance = function()
                return {owner = 'ArthasForever2', leg = 1, point = {map = 1453, x = 0.52, y = 0.40}, index = 1} end
            ShortestPathForever.API.Journey = function() return {owner = 'ArthasForever2', goal = {title = 'Bink'}, legs = {
                {mode = 'walk', text = 'Walk to Bink', seconds = 60}}, secondsLeft = 60} end""")
        self.draw()
        self.assertIsNone(self.ev('NS2.Route.state.noWay'))
        self.assertIsNone(self.ev('NS2.Route.guide().straight'))

    def test_the_hearthstone_step_takes_the_big_button(self):
        # ROUTE-05a (11-18: "hearthstone is a good addition")
        self.login("M.give(6948, 1)")
        self.run_lua("""T.show({T.farm}, {inTown = false}); SPF.cast = true
            SPF.legs = {{mode = 'teleport', text = 'Use: Hearthstone', seconds = 10}, {mode = 'walk', text = 'Walk to Marda Weller', seconds = 40}}""")
        self.draw()
        self.assertEqual(self.ev('NS2.Companion.buttonRow().id'), 'route:hearth')
        attrs = self.ev("NS2.Route.hearthKind.secure()")
        self.assertEqual(attrs['type'], 'item')
        self.run_lua("SPF.legs = nil; SPF.cast = nil; NS2.Route.state.guideDirty = true")
        self.draw()
        self.assertNotEqual(self.ev('NS2.Companion.buttonRow().id'), 'route:hearth')

    def test_his_teleport_step_takes_the_big_button(self):
        # ROUTE-05d (11-27: "3. yes"; "shortest path already uses teleport"): its quickest step is his teleport: cast it
        self.login()
        self.run_lua("""NS2.store:set('spells', NS2.Game.charKey(), {known = {['Teleport: Stormwind'] = true, Fireball = true}})
            T.show({T.farm}, {inTown = false}); SPF.cast = true
            SPF.legs = {{mode = 'teleport', text = '|T135763:0|t Teleport: Stormwind', seconds = 14},
                {mode = 'walk', text = 'Walk to Marda Weller', seconds = 40}}""")
        self.draw()
        self.assertEqual(self.ev('NS2.Companion.buttonRow().id'), 'route:teleport')
        self.assertEqual(self.ev('NS2.Companion.buttonRow().title'), 'Cast Teleport: Stormwind')
        attrs = self.ev("NS2.Route.teleportKind.secure(NS2.Companion.buttonRow())")
        self.assertEqual(attrs['type'], 'spell')
        self.assertEqual(attrs['spell'], 'Teleport: Stormwind')
        # the step names Ironforge while he knows both: Ironforge's is cast, never the other
        self.run_lua("""NS2.store:set('spells', NS2.Game.charKey(), {known = {['Teleport: Stormwind'] = true,
                ['Teleport: Ironforge'] = true}})
            SPF.legs = {{mode = 'teleport', text = 'Cast Teleport: Ironforge', seconds = 14},
                {mode = 'walk', text = 'Walk to Marda Weller', seconds = 40}}; NS2.Route.state.guideDirty = true""")
        self.draw()
        self.assertEqual(self.ev('NS2.Companion.buttonRow().title'), 'Cast Teleport: Ironforge')
        self.assertEqual(self.ev("NS2.Route.teleportKind.secure(NS2.Companion.buttonRow()).spell"), 'Teleport: Ironforge')
        # a teleport he does not know (a party mage's portal) is not his to cast
        self.run_lua("NS2.store:set('spells', NS2.Game.charKey(), {known = {Fireball = true}}); NS2.Route.state.guideDirty = true")
        self.draw()
        self.assertNotEqual(self.ev('NS2.Companion.buttonRow().id'), 'route:teleport')

    def test_a_hearthstone_on_its_cooldown_never_takes_the_button(self):
        # ROUTE-05b (11-23, the whole-process review: each press "Item is not ready yet")
        self.login("M.give(6948, 1); C_Container.GetItemCooldown = function(id) return GetTime() - 60, 1800, 1 end")
        self.run_lua("""T.show({T.farm}, {inTown = false}); SPF.cast = true
            SPF.legs = {{mode = 'teleport', text = 'Use: Hearthstone', seconds = 10}, {mode = 'walk', text = 'Walk to Marda Weller', seconds = 40}}""")
        self.draw()
        self.assertNotEqual(self.ev('NS2.Companion.buttonRow().id'), 'route:hearth')
        self.run_lua("C_Container.GetItemCooldown = function(id) return 0, 0, 1 end; NS2.Route.state.guideDirty = true")
        self.draw()
        self.assertEqual(self.ev('NS2.Companion.buttonRow().id'), 'route:hearth')


class OurLegsTests(RouteCase):
    """JOURNEY-09 (11-27: "doesn't shortest path give the steps to complete the journey? can't we list those in our companion
    and just set our own way points to complete each step?")."""
    LEGS = """NS2.LevelPlan.get = function() return {level = 6, steps = {}} end
        SPF.legs = {{mode = 'walk', text = 'Walk to Ironforge Flight Master', seconds = 60, to = {map = 27, x = 0.55, y = 0.40}},
            {mode = 'flight', text = 'Fly to Thelsamar', seconds = 120, to = {map = 28, x = 0.58, y = 0.40}},
            {mode = 'walk', text = 'Walk to Thurman Mullby', seconds = 30, to = {map = 28, x = 0.60, y = 0.40}}}"""

    def test_the_card_says_the_leg_under_way_then_the_trip(self):
        # JOURNEY-09 (11-27: "says i'm close to my target but the todo says almost 4k yards away"): the leg and its yards
        # as the compass says them, then the whole trip's time
        self.login(self.LEGS)
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.advance(0.3); M.advance(1)")
        top, bottom = self.ev("(function() local a, b = NS2.Arrow.guideText({title = 'Thurman Mullby', final = true, "
                              "left = 210}, nil); return {a, b} end)()").values()
        self.assertTrue(bottom.startswith('Walk to Ironforge Flight Master · '), bottom)
        self.assertIn(' yd, trip about 4 min', bottom)                                  # 60 + 120 + 30 s

    def test_shortest_path_works_out_the_legs_and_ours_lead_them(self):
        self.login(self.LEGS)
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.advance(0.3); M.advance(1)")
        self.assertIsNotNone(self.ev('SPF.route'))                                     # it worked the route out
        self.assertTrue(self.ev('SPF.paused'))                                          # its own guidance off
        self.assertEqual(self.ev('NS2.Route.state.straight.kind'), 'leg')               # ours leads the first leg
        self.assertEqual(self.ev('NS2.Route.state.straight.title'), 'Walk to Ironforge Flight Master')
        trip = self.ev('NS2.Companion.tripInfo()')
        self.assertEqual(self.ev('#NS2.Companion.tripInfo().legs'), 3)                 # the strip: our legs
        self.assertEqual(trip['legs'][1]['text'], 'Walk to Ironforge Flight Master')
        # at the flight master: the flight leads, and the flight's node is ours to pick
        self.run_lua("M.px, M.py = 0.55, 0.40; M.advance(0.1); M.advance(2)")
        self.assertEqual(self.ev('NS2.Route.state.straight.title'), 'Fly to Thelsamar')
        self.assertEqual(self.ev('NS2.Route.legNow().mode'), 'flight')

    def test_with_the_setting_off_shortest_path_leads_as_before(self):
        self.login(self.LEGS)
        self.run_lua("NS2.store:set('settings', 'account', {travelOurs = false})")
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.advance(0.3); M.advance(1)")
        self.assertIsNone(self.ev('SPF.paused'))
        self.assertIsNone(self.ev('NS2.Route.legNow()'))

    def test_without_a_level_plan_nothing_changes(self):
        self.login("SPF.legs = {{mode = 'walk', text = 'Walk', seconds = 60, to = {map = 27, x = 0.55, y = 0.40}}}")
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.advance(0.3); M.advance(1)")
        self.assertIsNone(self.ev('SPF.paused'))


class LoopTests(RouteCase):
    # ROUTE-09 (11-18: "i like the waypoints way better. shortest path ... its sole job is just travel large distances
    # getting me to where i want to go. then we use waypoints to get me around the circuit that will just keep repeating
    # once i've done a full looop"): he stands at (50, 40) on map 27, in Wetlands
    PICK = r"""
        M.zone = 'Wetlands'
        GetRealZoneText = function() return M.zone end
        M.advance(0.01)
        NS2.FarmLoops = {loops = {['Highland Scytheclaw|Wetlands'] = {60, 40, 52, 40, 51, 42, 58, 44}}}
        NS2.Farming.picked = function() return T.pick end
        T.pick = {kind = 'item', label = 'Skin Highland Scytheclaw (25-26) in Wetlands', zone = 'Wetlands',
            place = {map = 27, x = 0.55, y = 0.41}}
        T.loopRow = T.row('farm', 'Skin Highland Scytheclaw', {kind = 'farm-spot', stop = 'field', placeName = 'Wetlands',
            place = {map = 27, x = 0.55, y = 0.41}})
        function T.at(x, y) M.px, M.py = x, y; M.advance(0.3); NS2.Companion.refresh() end
        function T.title() local g = NS2.Route.guide(); return g and g.title end
    """

    def test_at_the_spot_our_waypoints_walk_the_circuit_and_round_again(self):
        self.login()
        self.run_lua(self.PICK + "NS2.Pos.update(); T.show({T.loopRow}, {inTown = false})")
        self.assertIsNone(self.ev('SPF.route'))                                     # never Shortest Path's
        self.assertEqual(wp(self), '27 0.52 0.40')                                  # the point nearest him
        self.assertEqual(self.ev('T.title()'), 'Highland Scytheclaw · 1 of 4')       # named from the pick's label
        self.run_lua("T.at(0.52, 0.40)")
        self.assertEqual(wp(self), '27 0.51 0.42')
        self.assertEqual(self.ev('T.title()'), 'Highland Scytheclaw · 2 of 4')
        self.run_lua("T.at(0.51, 0.42); T.at(0.58, 0.44)")
        self.assertEqual(wp(self), '27 0.60 0.40')
        self.run_lua("T.at(0.60, 0.40)")                                            # the lap done: round again
        self.assertEqual(wp(self), '27 0.52 0.40')
        self.assertEqual(self.ev('T.title()'), 'Highland Scytheclaw · 1 of 4 · lap 2')
        self.assertIn('Highland Scytheclaw: lap 1 done, round again.', self.ev('T.printed()'))
        self.run_lua("T.at(0.55, 0.40)")                                            # between points: it waits
        self.assertEqual(wp(self), '27 0.52 0.40')

    def test_its_waypoint_comes_back_and_a_town_on_the_way_never_ends_it(self):
        # 11-18: "the waypoints kind of just... disappeared before i got to them?"; Sentinel Hill on his copper circuit
        self.login()
        self.run_lua(self.PICK + "NS2.Pos.update(); T.show({T.loopRow}, {inTown = false})")
        self.run_lua("M.waypoint = {uiMapID = 1437, position = {x = 0.1, y = 0.1}}; T.at(0.50, 0.40); M.advance(2.1); NS2.Route.guide()")
        self.assertEqual(wp(self), '27 0.52 0.40')                                  # another's put on it: ours again
        self.run_lua("M.waypoint = nil; M.advance(2.1); NS2.Route.guide()")
        self.assertEqual(wp(self), '27 0.52 0.40')                                  # cleared: back
        self.assertIn('put back 2 times', self.ev('NS2.Route.debug().circuit'))
        self.run_lua("T.show({}, {inTown = true, town = 'Sentinel Hill'}); T.at(0.52, 0.40)")
        self.assertEqual(wp(self), '27 0.51 0.42')                                  # still walking, in a town too

    def test_stop_in_the_header_ends_the_farming_and_its_waypoint(self):
        # FARM-04a (11-18: "i have to have a way to stop the session")
        self.login()
        self.run_lua(self.PICK + "NS2.Farming.unpick = function() T.pick = nil end; NS2.Pos.update(); T.show({T.loopRow}, {inTown = false})")
        self.assertEqual(self.ev('W.stopText:GetText()'), 'Stop')
        self.run_lua("W.stop.scripts.OnClick(W.stop)")
        self.assertIsNone(self.ev('NS2.Route.state.walk'))
        self.assertIsNone(wp(self))
        self.assertEqual(self.ev('W.status:GetText()'), 'Stopped farming: Skin Highland Scytheclaw (25-26) in Wetlands.')
        self.run_lua("T.show({}, {inTown = false})")
        self.assertEqual(self.ev('W.stopText:GetText()'), '')

    def test_hearthed_away_its_waypoint_comes_off_even_if_its_words_changed(self):
        # 11-18: hearthed to Stormwind, "the map pin never cleared the route" (ROUTE-20a: the game's own waypoint)
        self.login()
        self.run_lua(self.PICK + "NS2.Pos.update(); T.show({T.loopRow}, {inTown = false})")
        self.assertIn('Farm circuit', self.ev('NS2.Arrow.state.wp.name'))
        self.run_lua("NS2.Arrow.state.wp.name = 'changed by the loading screen'; M.zone = 'Elwynn Forest'; T.at(0.50, 0.40)")
        self.assertIsNone(self.ev('NS2.Route.state.walk'))
        self.assertIsNone(wp(self))

    def test_far_away_shortest_path_takes_him_there_and_the_circuit_takes_over(self):
        self.login()
        self.run_lua(self.PICK + "M.zone = 'Loch Modan'; M.mapID = 1432; M.advance(0.01); NS2.Pos.update(); T.show({T.loopRow}, {inTown = false})")
        self.assertTrue(self.ev('SPF.titles()').startswith('Wetlands'))            # the one spot (ROUTE-12f: another map)
        self.run_lua("M.zone = 'Wetlands'; M.mapID = 27; T.at(0.50, 0.40)")
        self.assertEqual(self.ev("SPF.count('Cancel')"), 1)                         # its job is done
        self.assertEqual(wp(self), '27 0.52 0.40')

    def test_a_right_click_stops_it_until_he_has_left_the_spot(self):
        # UI-39
        self.login()
        self.run_lua(self.PICK + "NS2.Pos.update(); T.show({T.loopRow}, {inTown = false}); NS2.Arrow.unpin()")
        self.assertIsNone(self.ev('NS2.Route.state.walk'))
        self.assertIsNone(wp(self))
        self.run_lua("T.at(0.52, 0.40)")
        self.assertIsNone(self.ev('NS2.Route.state.walk'))                          # not again here
        self.run_lua("M.zone = 'Loch Modan'; T.at(0.50, 0.40); M.zone = 'Wetlands'; T.at(0.50, 0.40)")
        self.assertEqual(wp(self), '27 0.52 0.40')                                  # back again: it walks

    def test_without_shortest_path_the_circuit_walks_all_the_same(self):
        self.login("ShortestPathForever = nil")
        self.run_lua(self.PICK + "NS2.Pos.update(); T.show({T.loopRow}, {inTown = false})")
        self.assertFalse(self.ev('NS2.Route.on()'))
        self.assertEqual(wp(self), '27 0.52 0.40')
        self.run_lua("T.at(0.52, 0.40)")
        self.assertEqual(self.ev('T.title()'), 'Highland Scytheclaw · 2 of 4')


class CircuitTests(RouteCase):
    """FARM-30, FARM-33 (11-18: "is it possible for you to calculate a route with many waypoints that takes me through the
    nodes not to them"; "how can we account for the actual runnable map"). He stands at (53, 40) on map 27, in Wetlands;
    0.01 is 100 yd. Copper's eight spots run round (55..62, 39..43); one more stands far off at (90, 90)."""
    PICK = r"""
        M.zone = 'Wetlands'
        GetRealZoneText = function() return M.zone end
        M.advance(0.01)
        NS2.NodeData = NS2.NodeData or {}
        NS2.NodeData.nodes = {Wetlands = {{'mine', 'Copper Vein', 1, 1, 9, 58, 41, {2770, 100}},
                                          {'mine', 'Tin Vein', 65, 65, 1, 57, 41, {2771, 100}}}}
        NS2.FarmLoops = {loops = {}, nodes = {
            ['Copper Vein|Wetlands'] = {55, 40, 56, 39, 57, 39, 58, 40, 59, 41, 60, 42, 61, 43, 62, 41, 90, 90},
            ['Tin Vein|Wetlands'] = {56.5, 39.2}}}
        NS2.Farming.picked = function() return T.pick end
        NS2.Farming.unpick = function() T.pick = nil end
        T.pick = {kind = 'item', label = 'Mine Copper Vein in Wetlands', zone = 'Wetlands', place = {map = 27, x = 0.58, y = 0.41}}
        T.frow = T.row('farm', 'Mine Copper Vein in Wetlands', {kind = 'farm-spot', stop = 'field', placeName = 'Wetlands',
            place = {map = 27, x = 0.58, y = 0.41}})
        function T.at(x, y) M.px, M.py = x, y; M.advance(0.3); NS2.Companion.refresh() end
        function T.title() local g = NS2.Route.guide(); return g and g.title end
        function T.xs() local o = {} for _, p in ipairs(NS2.Route.state.walk.points) do o[#o + 1] = string.format('%.3f', p.x) end
            table.sort(o) return table.concat(o, ' ') end
        function T.skill(n) NS2.store:set('skills', NS2.Game.charKey(), {Mining = {rank = n, max = 75}}) end
    """

    def start(self, before='', skill=50):
        self.login(before)
        self.run_lua(self.PICK + f"T.skill({skill}); M.px = 0.53; M.advance(0.01); NS2.Pos.update(); T.show({{T.frow}}, {{inTown = false}})")

    def test_its_waypoints_go_through_the_node_spots_the_far_one_left_out(self):
        self.start("ShortestPathForever = nil")
        self.assertEqual(self.ev('T.xs()'), '0.550 0.560 0.570 0.580 0.590 0.600 0.610 0.620')
        self.assertEqual(wp(self), '27 0.55 0.40')                                  # the spot nearest him
        self.assertEqual(self.ev('T.title()'), 'Copper Vein · 1 of 8')
        self.run_lua("T.at(0.55, 0.40)")
        self.assertIn(wp(self), ('27 0.56 0.39', '27 0.62 0.41'))                   # a neighbour, round the ring
        self.assertEqual(self.ev('T.title()'), 'Copper Vein · 2 of 8')

    def test_gathermate2s_spots_join_and_a_node_his_skill_picks_lies_on_the_way(self):
        gm = r"""
            ShortestPathForever = nil
            GatherMate2 = {GetIDForNode = function(self, kind, name) return ({['Copper Vein'] = 201, ['Tin Vein'] = 202})[name] end,
                GetNodesForZone = function(self, map, kind, all) return pairs({}) end}
            NS2.GatherData = {mine = {[27] = {['Copper Vein'] = {57.5, 43}}}}        -- FARM-42m: the addon's own copy
        """
        self.start(gm)
        self.assertIn('0.575', self.ev('T.xs()'))                                   # GatherMate2_Data's Forever spot
        self.assertNotIn('0.565', self.ev('T.xs()'))                                # Tin: his Mining 50 is under 65
        self.run_lua("NS2.Route.endWalk(); T.skill(70); M.advance(0.3); NS2.Companion.refresh()")
        self.assertIn('0.565', self.ev('T.xs()'))                                   # Mining 70: Tin joins on the way

    def test_a_spot_shortest_path_finds_no_walk_to_is_left_out(self):
        self.start("""
            ShortestPathForever.API.EstimateWalks = function(owner, from, targets, cb)
                table.insert(SPF.calls, 'EstimateWalks')
                SPF.pendingWalk = function()
                    local c = {}
                    for i, t in ipairs(targets) do
                        local bad = string.format('%.2f', t.x) == '0.62' or string.format('%.2f', from.x) == '0.62'
                        c[i] = (not bad) and 120 or false
                    end
                    cb(c)
                end
                return function() end
            end
        """)
        self.run_lua("""for k = 1, 40 do M.advance(0.05)
            if SPF.pendingWalk then local f = SPF.pendingWalk; SPF.pendingWalk = nil; f() end end
            NS2.Companion.refresh()""")
        self.assertEqual(self.ev('T.xs()'), '0.550 0.560 0.570 0.580 0.590 0.600 0.610')
        self.assertEqual(self.ev('T.title()'), 'Copper Vein · 1 of 7')

    def test_a_spot_passed_by_is_counted_and_a_walk_round_something_teaches_a_bend(self):
        self.start("ShortestPathForever = nil")
        self.run_lua("T.at(0.55, 0.40)")                                            # the first spot
        self.run_lua("""
            local w = NS2.Route.state.walk
            T.A, T.B = w.from, w.points[w.i]
            local n = #w.points
            T.C = w.points[w.i % n + 1]
        """)
        # round a hill to the next spot: out 150 yd to the side and back
        detour = """
            local A, B = T.A, T.B
            local ox, oy = -(B.y - A.y), (B.x - A.x)
            local l = math.sqrt(ox * ox + oy * oy); ox, oy = ox / l * 0.015, oy / l * 0.015
            T.at(A.x + ox * 0.6, A.y + oy * 0.6); T.at((A.x + B.x) / 2 + ox, (A.y + B.y) / 2 + oy)
            T.at(B.x + ox * 0.6, B.y + oy * 0.6); T.at(B.x, B.y)
        """
        self.run_lua(detour)
        key = "NS2.Route.placeKey(T.A) .. '>' .. NS2.Route.placeKey(T.B)"
        self.assertEqual(self.ev(f"NS2.Route.learned('Copper Vein|Wetlands').bends[{key}].seen"), 1)
        # the spot after B passed by: he goes straight on to the one after it
        self.run_lua("""
            local w = NS2.Route.state.walk
            local n = #w.points
            T.D = w.points[(w.i) % n + 1]
            T.at(T.D.x, T.D.y)
        """)
        self.assertEqual(self.ev("NS2.Route.learned('Copper Vein|Wetlands').missed[NS2.Route.placeKey(T.C)]"), 1)
        # the same bend seen again: the circuit puts it in between the two spots
        self.run_lua("NS2.Route.learned('Copper Vein|Wetlands').bends[" + key + "].seen = 1")
        self.run_lua("local w = NS2.Route.state.walk; w.from = T.A; w.track = {}; w.i = 1; for i, p in ipairs(w.points) do if p == T.B then w.i = i end end")
        self.run_lua(detour)
        self.assertEqual(self.ev(f"NS2.Route.learned('Copper Vein|Wetlands').bends[{key}].seen"), 2)
        self.assertTrue(self.ev("(function() local c = NS2.Route.circuitFor(T.pick); for _, p in ipairs(c.points) do "
                                "if p.bend then return true end end return false end)()"))

    def test_a_runs_circuit_walks_its_nodes_in_its_area(self):
        # FARM-32: a run of the planner: Copper and Tin within its 500 yd of (58, 41); the far Copper spot at (90, 90) out
        self.start("ShortestPathForever = nil", skill=70)
        self.run_lua('''NS2.Route.endWalk()
            T.pick = {kind = 'run', label = 'Gather ore in Wetlands', zone = 'Wetlands', place = {map = 27, x = 0.58, y = 0.41},
                run = {key = 'run:Wetlands:mine', nodes = {'Copper Vein', 'Tin Vein'}, radius = 500}}
            M.advance(0.3); NS2.Companion.refresh()''')
        self.assertEqual(self.ev('T.xs()'), '0.550 0.560 0.565 0.570 0.580 0.590 0.600 0.610 0.620')
        self.assertTrue(self.ev("NS2.Route.state.walk.key == 'run:Wetlands:mine'"))

    def test_a_far_trip_ends_at_the_circuits_spot_nearest_him(self):
        self.login()
        self.run_lua(self.PICK + "T.skill(50); M.zone = 'Loch Modan'; M.mapID = 1432; M.px, M.py = 0.20, 0.40; M.advance(0.01); NS2.Pos.update(); "
                     "T.show({T.frow}, {inTown = false})")
        stop = self.ev('SPF.route.stops[1]')
        self.assertEqual((round(stop['x'], 2), round(stop['y'], 2)), (0.55, 0.40))


class TravelTimeTests(RouteCase):
    """ROUTE-06c (11-27: "why is shortest path so integrates with every single thing we do?"; "2. yes"): travel times are
    our own, at once; Shortest Path is never asked for one."""
    def test_our_own_time_at_once_and_shortest_path_never_asked(self):
        self.login()
        self.run_lua("SPF.est[1437] = 300; SPF.calls = {}")
        secs = self.ev('NS2.Route.seconds({map = 1437, x = 0.4, y = 0.3})')
        self.assertIsNotNone(secs)                                                     # at once, no question
        self.run_lua("M.advance(0.01); M.advance(0.01); M.advance(5)")
        self.assertEqual(self.ev("SPF.count('Estimate')"), 0)                        # never asked
        here = "NS2.Pos.read()"
        d = self.ev(f"NS2.Pos.distance({here}, NS2.Arrow.locate({{map = 1437, x = 0.4, y = 0.3}}))")
        self.assertAlmostEqual(secs, d * 1.25 / 7, places=3)                         # a run, a quarter more for the way
        self.assertAlmostEqual(self.ev('NS2.Route.minutes({map = 1437, x = 0.4, y = 0.3})'), secs / 60, places=5)
        # between two places, the quest loop's legs and the Hearthstone's weighing alike
        self.assertIsNotNone(self.ev('NS2.Route.between({map = 1437, x = 0.4, y = 0.3}, {map = 1437, x = 0.5, y = 0.3})'))
        self.run_lua("NS2.Route.askLeg({map = 1437, x = 0.4, y = 0.3}, {map = 1429, x = 0.5, y = 0.3}); M.advance(0.01)")
        self.assertEqual(self.ev("SPF.count('Estimate')"), 0)

    def test_on_its_trip_the_time_left_is_its_own(self):
        self.login(TOWN_HERE)
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1); M.advance(0.6); SPF.left = 321")
        self.assertIsNotNone(self.ev('SPF.route'))
        self.assertEqual(self.ev('NS2.Route.seconds({map = 28, x = 0.60, y = 0.40})'), 321)


class WalkTests(RouteCase):
    def test_walking_yards_between_places_are_asked_once_and_kept(self):
        # ROUTE-07: a bank to a vendor across the canal: 30 yd straight, a 400 yd walk
        self.login()
        self.run_lua("""
            T.a = NS2.Arrow.locate({map = 27, x = 0.60, y = 0.40}); T.b = NS2.Arrow.locate({map = 27, x = 0.603, y = 0.40})
            SPF.walks['0.60'] = 400
        """)
        self.assertEqual(round(self.ev('NS2.Route.cost(T.a, T.b)')), 30)          # not known yet: the straight line
        self.run_lua("M.advance(0.01); M.advance(0.01); SPF.pendingWalk()")
        self.assertEqual(self.ev('NS2.Route.cost(T.a, T.b)'), 400)
        self.assertEqual(self.ev("NS2.store.db.walks.nav"), 'v1.43.1')            # kept in the saved file
        n = self.ev("SPF.count('EstimateWalks')")
        self.run_lua("NS2.Route.cost(T.a, T.b); M.advance(0.01)")
        self.assertEqual(self.ev("SPF.count('EstimateWalks')"), n)                # never asked again

    def test_in_town_the_straight_line(self):
        # ROUTE-07 (11-18: its city walks went 781 yd for 68)
        self.login()
        self.run_lua("""
            T.here = NS2.Pos.read(); T.b = NS2.Arrow.locate({map = 27, x = 0.507, y = 0.40}); SPF.walks['0.51'] = 781
            NS2.Route.cost(T.here, T.b, true); M.advance(0.01); M.advance(0.01); SPF.pendingWalk()
        """)
        self.assertEqual(self.ev('NS2.Route.cost(T.here, T.b, true)'), 781)
        self.assertEqual(round(self.ev('NS2.Route.cost(T.here, T.b, true, true)')), 70)

    def test_from_where_he_stands_until_he_moves(self):
        self.login()
        self.run_lua("""
            T.here = NS2.Pos.read(); T.b = NS2.Arrow.locate({map = 27, x = 0.503, y = 0.40}); SPF.walks['0.50'] = 250
            NS2.Route.cost(T.here, T.b, true); M.advance(0.01); M.advance(0.01); SPF.pendingWalk()
        """)
        self.assertEqual(self.ev('NS2.Route.cost(T.here, T.b, true)'), 250)
        self.run_lua("M.px = 0.51; M.advance(0.01)")                              # 100 yd on
        self.assertEqual(round(self.ev('NS2.Route.cost(NS2.Pos.read(), T.b, true)')), 70)   # asked again: straight meanwhile


class VisitTests(UICase):
    """CITY-08a with the real planner and scheduler: arriving in Stormwind sets the visit's journey once."""
    def test_arriving_in_a_capital_sets_the_journey_and_leaving_forgets_it(self):
        self.lua.execute("M.mapID = 1453")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute("NS2.Sched.buildNow()")
        self.assertEqual(self.lua.eval('NS2.Sched.visit.town'), 'Stormwind City')
        self.assertIsNotNone(self.lua.eval('NS2.Sched.visit.order'))            # set at once without Shortest Path
        self.assertTrue(self.lua.eval('NS2.errands.frozen'))
        self.lua.execute("M.mapID = 27; M.advance(0.01); NS2.Sched.errands()")
        self.assertIsNone(self.lua.eval('NS2.Sched.visit'))

    def test_a_reload_in_the_town_goes_on_with_the_same_visit(self):
        # CITY-08f (11-23, Idlewood sent back to the repairer he had just left, a /reload between: "just repaired and its
        # stuck on repair"): the places done and the journey are kept in the saved file
        self.lua.execute("M.mapID = 1453")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute("NS2.Sched.buildNow(); NS2.Sched.markDone({'vendor:67'})")
        order = self.lua.eval("table.concat(NS2.Sched.visit.order, ',')")
        self.lua.execute("NS2.Sched.visit = nil; NS2.Sched.errands()")             # a /reload: the session's copy is gone
        self.assertTrue(self.lua.eval('NS2.Sched.visit.restored'))
        self.assertIsNotNone(self.lua.eval("NS2.Sched.visit.done['vendor:67']"))
        self.assertEqual(self.lua.eval("table.concat(NS2.Sched.visit.order, ',')"), order)
        # leaving the town ends it: back again, a new visit
        self.lua.execute("M.mapID = 27; M.advance(0.01); NS2.Sched.errands(); M.mapID = 1453; M.advance(0.01); NS2.Sched.errands()")
        self.assertIsNone(self.lua.eval('NS2.Sched.visit.restored'))
        self.assertIsNone(self.lua.eval('NS2.Sched.visit.done'))
        # a visit saved long ago is not picked up
        self.lua.execute("NS2.Sched.markDone({'vendor:67'}); ArthasForever2DB.visits[NS2.Game.charKey()].savedAt = NS2.Game.now() - 4000; "
                         "NS2.Sched.visit = nil; NS2.Sched.errands()")
        self.assertIsNone(self.lua.eval('NS2.Sched.visit.done'))

    def arrive(self, map_id=1453):
        self.lua.execute(f"M.mapID = {map_id}")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute("NS2.Sched.buildNow()")

    def test_what_the_visit_knows_survives_a_reload_and_ends_with_a_flight_to_another_town(self):
        # CITY-08g (11-23, the whole-process review): the house's passes and listings left to run, the bank's "full",
        # Go now and his clicks all belong to the one visit: a /reload keeps them, another town ends them
        self.arrive()
        self.lua.execute("""
            NS2.Act.visit.bankFull = true
            NS2.House.left[555] = true
            NS2.store:set('houseVisit', NS2.Game.charKey(), {passed = {['2589'] = {why = 'too dear'}}})
            NS2.Visit.skip('mail', '2589', true)
            NS2.Sched.visit.goNow = true
            NS2.store:set('dungeonPrep', NS2.Game.charKey(), {name = 'The Deadmines', quests = {}, at = NS2.Game.now()})
            NS2.Sched.saveVisit()
        """)
        # a /reload: the session's tables are gone, the saved file stays
        self.lua.execute("NS2.Sched.visit = nil; NS2.Act.visit = {}; NS2.House.bindVisit(nil); NS2.Sched.errands()")
        self.assertTrue(self.lua.eval('NS2.Act.visit.bankFull'))
        self.assertTrue(self.lua.eval('NS2.House.left[555]'))
        self.assertTrue(self.lua.eval("NS2.Visit.isSkipped('mail', '2589')"))
        self.assertTrue(self.lua.eval('NS2.Sched.visit.goNow'))
        # a flight to Ironforge: never "no town" between, still the visit's end
        self.lua.execute("M.mapID = 1455; M.advance(0.01); NS2.Sched.errands()")
        self.assertEqual(self.lua.eval('NS2.Sched.visit.town'), 'Ironforge')
        self.assertIsNone(self.lua.eval('NS2.Act.visit.bankFull'))
        self.assertIsNone(self.lua.eval('NS2.House.left[555]'))
        self.assertIsNone(self.lua.eval("next(NS2.store:get('houseVisit', NS2.Game.charKey()) or {})"))
        self.assertFalse(self.lua.eval("NS2.Visit.isSkipped('mail', '2589')"))
        self.assertIsNone(self.lua.eval("NS2.store:get('dungeonPrep', NS2.Game.charKey())"))   # DUNGEON-01: it ended

    def test_a_visit_saved_in_another_town_ends_at_the_next_login(self):
        # CITY-08g: logged out in Stormwind, logged in at Ironforge: the Stormwind visit's passes are forgotten
        self.arrive()
        self.lua.execute("""
            NS2.store:set('houseVisit', NS2.Game.charKey(), {passed = {['2589'] = {why = 'too dear'}}})
            NS2.Sched.saveVisit()
            NS2.Sched.visit = nil; M.mapID = 1455; M.advance(0.01); NS2.Sched.errands()
        """)
        self.assertIsNone(self.lua.eval("next(NS2.store:get('houseVisit', NS2.Game.charKey()) or {})"))


class KeepTests(UICase):
    """UI-47 (11-23, the whole-process review): the arrow's pin and waypoint, the companion's picked row and the trips of
    ours are kept over a /reload."""
    def test_a_reload_keeps_the_pin_the_pick_and_the_trip(self):
        self.lua.execute("M.mapID = 1453")
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute("""
            NS2.Arrow.state.pin = {map = 1453, x = 0.5, y = 0.5, title = 'Marda Weller', manual = true, at = NS2.Game.now()}
            NS2.Arrow.state.wp = {map = 1453, x = 0.5, y = 0.5}
            NS2.Companion.state.pick = 'vendor:5|repair'
            NS2.Route.state.autoKey = 'pin:1453:0.5:0.5'
            M.fire('PLAYER_LOGOUT')
            NS2.Arrow.state.pin, NS2.Arrow.state.wp = nil, nil
            NS2.Companion.state.pick = nil
            NS2.Route.state.autoKey = nil
            M.fire('PLAYER_LOGIN')
        """)
        self.assertEqual(self.lua.eval('NS2.Arrow.state.pin.title'), 'Marda Weller')
        self.assertTrue(self.lua.eval('NS2.Arrow.state.pin.manual'))
        self.assertEqual(self.lua.eval('NS2.Arrow.state.wp.map'), 1453)
        self.assertEqual(self.lua.eval('NS2.Companion.state.pick'), 'vendor:5|repair')
        self.assertEqual(self.lua.eval('NS2.Route.state.autoKey'), 'pin:1453:0.5:0.5')
        # kept no longer than half an hour
        self.lua.execute("""
            M.fire('PLAYER_LOGOUT'); ArthasForever2DB.keep[NS2.Game.charKey()].at = NS2.Game.now() - 4000
            NS2.Arrow.state.pin = nil; M.fire('PLAYER_LOGIN')
        """)
        self.assertIsNone(self.lua.eval('NS2.Arrow.state.pin'))


class DebugTests(RouteCase):
    def test_send_debug_carries_the_route_and_its_steps(self):
        # 11-18: "as soon as i left the bank steps it took this weird route all the way around"
        self.login("ShortestPathForeverDB = {followRoads = true, roadDetour = 50, arrivalDistance = 15}")
        self.run_lua("T.show({T.far}, {inTown = false}); T.click(1)")
        d = 'NS2.Route.debug()'
        self.assertEqual(self.ev(f'{d}.stops[1]'), 'Thurman Mullby · Dun Morogh (map 28, 60.0, 40.0) npc 5')
        self.assertEqual(self.ev(f'{d}.legs[1]'), 'walk: Walk to Thurman Mullby · Dun Morogh, 60 s')
        self.assertEqual(self.ev(f'{d}.dest'), 'Thurman Mullby')
        self.assertIn('followRoads true, roadDetour 50', self.ev(f'{d}.settings'))


if __name__ == '__main__':
    unittest.main()
