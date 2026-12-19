"""Forever Together (find each other in a party), run in Lua 5.1 against tests/together_mock.lua."""
import math
import re
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
try:
    from lupa.lua51 import LuaRuntime
except ImportError:
    LuaRuntime = None

ADDON = (ROOT / 'AddOns' / 'ForeverTogether').as_posix()
MOCK = (ROOT / 'tests' / 'together_mock.lua').as_posix()
W, H = 1920, 1080          # the mock's screen in interface units


def project(x, y, zoom=15, pitch=33.44, fov=90, eye=2.1):
    """A ground point (yards right, ahead of your feet) on the screen, worked out here on its own."""
    p = math.radians(pitch)
    f = (W / 2) / math.tan(math.radians(fov) / 2)
    vy, vz = y + zoom * math.cos(p), -eye - zoom * math.sin(p)
    d = vy * math.cos(p) - vz * math.sin(p)
    up = vy * math.sin(p) + vz * math.cos(p)
    return W / 2 + f * x / d, H / 2 + f * up / d


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class TogetherTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'M.load("{ADDON}", "ForeverTogether")')
        self.lua.execute('T = ForeverTogether')
        self.fire('ADDON_LOADED', 'ForeverTogether')
        self.fire('PLAYER_LOGIN')
        self.fire('PLAYER_ENTERING_WORLD')
        self.ex('ForeverTogetherDB.hideWithin = 0')       # the tests from before that setting look up close

    def fire(self, event, *args):
        self.lua.globals().M.fire(event, *args)

    def ex(self, code):
        self.lua.execute(code)

    def ev(self, code):
        return self.lua.eval(code)

    def join(self, n=0, w=0, cls='PRIEST', visible=True):
        # Juniper joins the party, n yards north and w yards west of Corwin (who stands at 0, 0).
        self.ex("M.units.party1 = {name = 'Juniper', class = '%s', guid = 'Player-1-0002', inst = 0, n = %s, w = %s, visible = %s}; M.grouped = true"
                % (cls, n, w, 'true' if visible else 'false'))
        self.fire('GROUP_ROSTER_UPDATE')

    def line(self, i=1):
        return dict(self.ev('M.stroke(T.members[%d].line)' % i).items())

    def label(self, i=1):
        return self.ev('T.members[%d].label' % i)

    def printed(self):
        return [p for p in self.ev('M.printed').values()]

    def test_alone_nothing_runs(self):
        self.assertFalse(self.ev('T.driver:IsShown()'))
        self.ex('M.advance(1)')
        self.assertFalse(self.line()['shown'])
        self.assertIsNone(self.ev('next(M.mini)'))

    def use_line(self):
        self.ex("ForeverTogetherDB.style = 'line'")

    def test_the_line_lies_on_the_ground_from_your_feet_to_hers_where_the_screenshot_has_them(self):
        # 0.2.0's line, now the second choice in the options. The player's screenshot (2026-11-08, 2560 x 1440): his feet at (1280, 860), Lenna's at about
        # (1060, 520), 11 yd apart; zoom 15, pitch 33.4, field of view 90. In the mock's 1920 x 1080
        # units that is (960, 435) and (795, 690). Facing north, she stands 10.2 ahead and 4.2 left.
        self.use_line()
        self.join(n=10.2, w=4.2)
        self.ex('M.facing = 0; M.advance(0.2)')
        s = self.line()
        self.assertTrue(s['shown'])
        self.assertAlmostEqual(s['sx'], 960, delta=2); self.assertAlmostEqual(s['sy'], 435, delta=4)    # your feet
        self.assertAlmostEqual(s['ex'], 795, delta=15); self.assertAlmostEqual(s['ey'], 690, delta=15)  # hers
        ex, ey = project(-4.2, 10.2)
        self.assertAlmostEqual(s['ex'], ex, places=6); self.assertAlmostEqual(s['ey'], ey, places=6)
        # Faint and solid: one thin line in a fainter halo, not a flickering bolt.
        self.assertLessEqual(s['alpha'], 0.5)
        self.assertLess(s['haloAlpha'], s['alpha'])
        self.assertLess(s['thick'], s['haloThick'])
        self.assertTrue(s['sameAsHalo'])
        alphas = set()
        for _ in range(6):
            self.ex('M.advance(0.07)')
            alphas.add(self.line()['alpha'])
        self.assertEqual(len(alphas), 1)
        # Green: together.
        self.assertEqual(self.ev('T.members[1].stageName'), 'together')
        self.assertEqual((s['r'], s['g'], s['b']), (0.45, 1, 0.5))
        # The distance just above her feet, in the same colour.
        self.assertEqual(self.label().text, 'Juniper  11 yd')
        self.assertTrue(self.label().shown)
        self.assertEqual(self.label().textColor[2], 1)
        point = self.label().points[1]
        self.assertAlmostEqual(point[4], ex, places=6); self.assertAlmostEqual(point[5], ey + 10, places=6)

    def test_the_line_points_the_way_she_is_and_runs_off_the_screen_toward_her(self):
        # 0.1.0's arrow pointed right when she stood to the left: UnitPosition was read west first.
        feet = project(0, 0)
        self.use_line()
        self.join(n=0, w=30)                                                  # 30 yd west
        self.ex('M.facing = 0; M.advance(0.2)')                               # facing north: she is on the left
        s = self.line()
        self.assertAlmostEqual(s['sx'], feet[0], places=6)
        self.assertAlmostEqual(s['ex'], 0, places=6)                                        # off the left edge, level with your feet
        self.assertAlmostEqual(s['ey'], feet[1], places=6)
        self.assertFalse(self.ev('T.members[1].onScreen'))
        self.assertEqual(self.label().text, 'Juniper  30 yd')
        self.assertLess(self.label().points[1][4], 60)                        # the distance where the line leaves
        # Turn to face her: straight up the screen.
        self.ex('M.facing = math.pi / 2; M.advance(0.2)')
        s = self.line()
        self.assertAlmostEqual(s['ex'], feet[0], places=6)
        self.assertGreater(s['ey'], feet[1])
        self.assertTrue(self.ev('T.members[1].onScreen'))
        # Behind you: down the screen, cut where it passes the camera.
        self.ex('M.facing = -math.pi / 2; M.advance(0.2)')
        s = self.line()
        self.assertAlmostEqual(s['ex'], feet[0], places=6)
        self.assertAlmostEqual(s['ey'], 0, places=6)
        # East of you while you face north: on the right.
        self.ex('M.facing = 0; M.units.party1.w = -30; M.advance(0.2)')
        self.assertAlmostEqual(self.line()['ex'], W, places=6)
        # Far ahead: up toward the horizon, off the top of the screen at this tilt.
        self.ex('M.units.party1.n = 500; M.units.party1.w = 0; M.advance(0.2)')
        s = self.line()
        self.assertAlmostEqual(s['ex'], feet[0], places=6)
        self.assertAlmostEqual(s['ey'], H, places=6)
        # Right beside you: no line.
        self.ex('M.units.party1.n = 2; M.advance(0.2)')
        self.assertFalse(self.line()['shown'])
        self.assertFalse(self.label().shown)

    def test_the_colour_changes_in_stages_as_you_close_in(self):
        # The player: "would be cool if it changed colors the closer you get too eachother as well maybe a few stages".
        self.join(n=200)
        seen = []
        for d in (200, 70, 30, 10):
            self.ex('M.units.party1.n = %d; M.advance(0.2)' % d)
            s = self.line()
            seen.append((self.ev('T.members[1].stageName'), (s['r'], s['g'], s['b'])))
            self.assertEqual(tuple(self.label().textColor.values()), (s['r'], s['g'], s['b']))
        self.assertEqual([n for n, _ in seen], ['far', 'close', 'near', 'together'])
        self.assertEqual(len({c for _, c in seen}), 4)
        self.assertEqual(seen[0][1], (1, 0.35, 0.35))                         # red far off
        self.assertEqual(seen[-1][1], (0.45, 1, 0.5))                         # green together

    def test_the_camera_comes_from_the_game(self):
        self.use_line()
        self.join(n=20)
        self.ex('M.advance(0.2)')
        near = self.line()['sy']
        self.ex('M.zoom = 30; M.advance(0.2)')                                # pulled back: your feet nearer the middle
        far = self.line()['sy']
        self.assertGreater(far, near)
        self.assertAlmostEqual(far, project(0, 0, zoom=30)[1], places=6)
        self.ex("M.cvars.GamepadCameraSavedPitch = '50'; M.advance(0.2)")     # the controller's tilt
        self.assertAlmostEqual(self.line()['sy'], project(0, 0, zoom=30, pitch=50)[1], places=6)
        self.ex("M.cvars.GamePadEnable = '0'; M.advance(0.2)")                # the mouse's
        self.assertAlmostEqual(self.line()['sy'], project(0, 0, zoom=30, pitch=27)[1], places=6)
        self.ex("GetCameraZoom = nil; M.advance(0.2)")                        # no zoom from the game: the saved one
        self.assertAlmostEqual(self.line()['sy'], project(0, 0, zoom=22.5, pitch=27)[1], places=6)

    def head(self, k, i=1):
        return dict(self.ev('M.stroke(T.members[%d].head[%d])' % (i, k)).items())

    def test_a_short_arrow_lies_at_your_feet_and_points_her_way(self):
        # The player (2026-11-08, trying 0.2.0): "direction is right but definitely depends on where the
        # camera is pointed and the camera angle... maybe we just have a short arrow line at our
        # feet instead? like fiarly short, about hafl the length of the first version, make the
        # arror a lot smaller just a little thing".
        self.assertEqual(self.ev('ForeverTogetherDB.style'), 'arrow')         # the arrow is the default
        fx, fy = project(0, 0)
        across = project(1, 0)[0] - fx
        squash = (project(0, 1)[1] - fy) / across
        gap, length = self.ev('T.GAP'), self.ev('ForeverTogetherDB.length')
        self.assertLessEqual(length, 45)                                      # about half 0.1.0's 86
        self.join(n=0, w=30)                                                  # west: on your left as you face north
        self.ex('M.facing = 0; M.advance(0.2)')
        s = self.line()
        self.assertAlmostEqual(s['sx'], fx - gap, places=6); self.assertAlmostEqual(s['sy'], fy, places=6)
        self.assertAlmostEqual(s['ex'], fx - gap - length, places=6); self.assertAlmostEqual(s['ey'], fy, places=6)
        self.assertEqual(self.ev('T.members[1].mode'), 'arrow')
        for k in (1, 2):                                                      # a little head: two short strokes back from the tip
            h = self.head(k)
            self.assertTrue(h['shown'])
            self.assertAlmostEqual(h['sx'], s['ex']); self.assertAlmostEqual(h['sy'], s['ey'])
            self.assertGreater(h['ex'], s['ex'])
            self.assertLess(math.hypot(h['ex'] - h['sx'], h['ey'] - h['sy']), 7)
        self.assertNotAlmostEqual(self.head(1)['ey'], self.head(2)['ey'])
        lab = self.label()
        self.assertEqual(lab.text, 'Juniper  30 yd')
        self.assertAlmostEqual(lab.points[1][4], s['ex'] - 14, places=6)       # just past the tip
        # Ahead of you: up the screen, shortened by the camera's tilt as the ground is.
        self.ex('M.units.party1.n = 30; M.units.party1.w = 0; M.advance(0.2)')
        s = self.line()
        self.assertAlmostEqual(s['sx'], fx, places=6); self.assertAlmostEqual(s['ex'], fx, places=6)
        self.assertAlmostEqual(s['sy'], fy + gap * squash, places=6)
        self.assertAlmostEqual(s['ey'], fy + (gap + length) * squash, places=6)
        self.assertLess(squash, 1)
        # Its size does not change with the distance: 300 yd off it is the same arrow.
        self.ex('M.units.party1.n = 300; M.advance(0.2)')
        self.assertAlmostEqual(self.line()['ey'], s['ey'], places=6)
        self.assertEqual(self.label().text, 'Juniper  300 yd')
        # Behind you: down the screen.
        self.ex('M.units.party1.n = -30; M.advance(0.2)')
        self.assertLess(self.line()['ey'], fy)

    def test_nothing_shows_while_you_are_within_the_set_distance(self):
        # The player (2026-11-08): "set the distance where it just doesn't show anything if we are in a
        # certain yards of eachother... set it to lets say 40 yards for now".
        self.assertEqual(self.ev('T.DEFAULTS.hideWithin'), 40)
        self.ex('ForeverTogetherDB.hideWithin = nil')
        self.fire('ADDON_LOADED', 'ForeverTogether')                          # a copy from before the setting takes 40
        self.assertEqual(self.ev('ForeverTogetherDB.hideWithin'), 40)
        self.join(n=39)
        self.ex('M.advance(0.2)')
        self.assertFalse(self.line()['shown'])
        self.assertFalse(self.label().shown)
        self.assertFalse(self.head(1)['shown'])
        self.assertIsNotNone(self.ev('M.mini[T.members[1].mini]'))            # the map portraits stay
        self.ex('M.units.party1.n = 41; M.advance(0.2)')
        self.assertTrue(self.line()['shown'])
        self.assertEqual(self.label().text, 'Juniper  41 yd')
        # Set in the options; 0 hides it only right beside you.
        self.ex('T.panel.hide:SetValue(60); M.advance(0.2)')
        self.assertEqual(self.ev('ForeverTogetherDB.hideWithin'), 60)
        self.assertFalse(self.line()['shown'])
        self.assertEqual(self.ev('T.panel.hide.value:GetText()'), '60 yd')
        self.ex('T.panel.hide:SetValue(0); M.units.party1.n = 5; M.advance(0.2)')
        self.assertTrue(self.line()['shown'])
        self.ex('M.units.party1.n = 2; M.advance(0.2)')
        self.assertFalse(self.line()['shown'])

    def test_the_options_set_thickness_opacity_colour_length_and_the_rest(self):
        # The player: "can you put option in the addon settings for the thiickness... opcacity.. color of the line as well?"
        self.assertEqual(self.ev('M.settings.registered.name'), 'Forever Together')   # Options, AddOns
        self.ex('SlashCmdList.FOREVERTOGETHER("options")')
        self.assertEqual(self.ev('M.settings.opened'), 77)
        self.join(n=0, w=30)
        self.ex('M.advance(0.2)')
        P = 'T.panel'
        self.assertEqual(self.ev(P + '.thick:GetValue()'), 2)
        self.assertEqual(self.ev(P + '.alpha:GetValue()'), 45)
        self.ex(P + '.thick:SetValue(4); ' + P + '.alpha:SetValue(80); ' + P + '.length:SetValue(60); M.advance(0.1)')
        s = self.line()
        self.assertEqual((s['thick'], s['haloThick']), (4, 12))
        self.assertAlmostEqual(s['alpha'], 0.8); self.assertAlmostEqual(s['haloAlpha'], 0.8 * 0.27)
        self.assertAlmostEqual(s['sx'] - s['ex'], 60, places=6)
        self.assertEqual(self.ev(P + '.alpha.value:GetText()'), '80%')
        self.assertEqual((self.ev('ForeverTogetherDB.thick'), self.ev('ForeverTogetherDB.alpha'), self.ev('ForeverTogetherDB.length')), (4, 0.8, 60))   # kept
        # Colour: a fixed one, their class's, or by distance.
        self.ex(P + '.swatches.gold:Click(); M.advance(0.1)')
        self.assertEqual((self.line()['r'], self.line()['g'], self.line()['b']), (1, 0.82, 0.25))
        self.assertEqual(self.ev(P + '.swatches.gold.border.color[1]'), 1)                     # the chosen one is marked
        self.assertEqual(self.ev(P + '.swatches.stages.border.color[1]'), 0.15)
        self.ex(P + '.swatches.class:Click(); M.advance(0.1)')
        self.assertEqual((self.line()['r'], self.line()['g'], self.line()['b']), (1, 1, 1))  # a priest's white
        self.ex(P + '.swatches.stages:Click(); M.advance(0.1)')
        self.assertEqual((self.line()['r'], self.line()['g'], self.line()['b']), (1, 0.9, 0.35))   # 30 yd: yellow
        self.assertGreaterEqual(len(self.ev(P + '.swatches')), 0)
        self.assertEqual(sorted(self.ev(P + '.swatches').keys()), sorted(['stages', 'class', 'white', 'blue', 'gold', 'green', 'purple', 'pink']))
        # The long line instead, and back.
        self.ex(P + '.line:Click(); M.advance(0.1)')
        self.assertEqual(self.ev('T.members[1].mode'), 'line')
        self.assertTrue(self.ev(P + '.line:GetChecked()')); self.assertFalse(self.ev(P + '.arrow:GetChecked()'))
        self.assertFalse(self.head(1)['shown'])
        self.ex(P + '.arrow:Click(); M.advance(0.1)')
        self.assertEqual(self.ev('T.members[1].mode'), 'arrow')
        # The name and distance off; the arrow off.
        self.ex(P + '.names:Click(); M.advance(0.1)')
        self.assertFalse(self.label().shown)
        self.ex(P + '.show:Click(); M.advance(0.1)')
        self.assertFalse(self.line()['shown'])
        self.assertFalse(self.ev('ForeverTogetherDB.line'))

    def test_tomtoms_arrow_is_left_alone(self):
        # 0.3.0 could point TomTom's arrow at her; The player (2026-11-08): "we don't need tom tom anymore
        # with this new arrow. also, tomtom disappeared from screen entirely" (TomTom keeps its arrow
        # on the tracked quest only while nothing else holds it, and 0.3.0's waypoint, taken away,
        # left it empty).
        self.join(n=100, w=20)
        self.ex('M.advance(2); M.printed = {}; SlashCmdList.FOREVERTOGETHER("tomtom")')
        self.assertEqual(self.ev('M.waypointCount()'), 0)
        self.assertEqual(len(self.ev('M.waypointLog')), 0)
        self.assertIsNone(self.ev('M.arrow'))
        self.assertIn('/together turns the arrow on or off', self.printed()[-1])   # not a command now
        self.assertIsNone(self.ev('ForeverTogether.tomtomToggle'))
        self.assertIsNone(self.ev('T.panel.tomtom'))
        binding = (ROOT / 'AddOns' / 'ForeverTogether' / 'Bindings.xml').read_text(encoding='utf-8')
        self.assertNotIn('TOMTOM', binding.upper())

    def test_a_key_and_a_command_turn_the_line_off_and_on(self):
        self.join(n=100)
        self.ex('M.advance(0.2)')
        self.assertTrue(self.line()['shown'])
        self.ex('SlashCmdList.FOREVERTOGETHER("")')
        self.assertFalse(self.ev('ForeverTogetherDB.line'))
        self.assertIn('the arrow is off.', self.printed()[-1])
        self.ex('M.advance(0.2)')
        self.assertFalse(self.line()['shown'])
        self.ex('ForeverTogether.toggle()')                                   # what the key binding calls
        self.assertTrue(self.ev('ForeverTogetherDB.line'))
        self.ex('M.advance(0.2)')
        self.assertTrue(self.line()['shown'])
        binding = (ROOT / 'AddOns' / 'ForeverTogether' / 'Bindings.xml').read_text(encoding='utf-8')
        self.assertIn('ForeverTogether.toggle()', binding)
        self.assertEqual(self.ev('BINDING_NAME_FOREVERTOGETHER_TOGGLE'), 'Show or hide the arrow')
        self.ex('SlashCmdList.FOREVERTOGETHER("help")')
        self.assertIn('/together turns the arrow on or off', self.printed()[-1])
        self.assertEqual(len(self.ev('M.cvarSets')), 0)                      # name plates are no longer touched

    def test_the_name_plates_0_1_0_turned_on_go_back_as_they_were(self):
        self.ex("ForeverTogetherDB.platesWere = '0'; ForeverTogetherDB.plates = true; M.cvars.nameplateShowFriends = '1'; M.combat = true")
        self.fire('PLAYER_LOGIN')
        self.assertEqual(self.ev('M.cvars.nameplateShowFriends'), '1')       # not in combat
        self.ex('M.combat = false')
        self.fire('PLAYER_REGEN_ENABLED')
        self.assertEqual(self.ev('M.cvars.nameplateShowFriends'), '0')
        self.assertIsNone(self.ev('ForeverTogetherDB.platesWere'))
        self.assertIsNone(self.ev('ForeverTogetherDB.plates'))

    def test_her_portrait_sits_on_the_minimap_and_the_world_map_and_follows_her(self):
        # The player: "change our dots on the mini map to make them the character portrait so they stand out".
        self.join(n=40, w=10, visible=False)                                  # not in sight yet: her class's icon
        self.ex('M.advance(0.2)')
        mini = self.ev('M.mini[T.members[1].mini]')
        self.assertEqual((mini.inst, mini.x, mini.y, mini.float), (0, 10, 40, True))   # the library's x west, y north; on the rim past the edge
        pic = self.ev('T.members[1].mini.pic')
        self.assertEqual(pic.texture, 'Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES')
        self.assertEqual(len(pic.masks), 1)                                   # round
        ring = self.ev('T.members[1].mini.ring')
        self.assertEqual((ring.color[1], ring.color[2], ring.color[3]), (1, 1, 1))   # ringed in her class colour
        self.assertEqual(self.ev('M.worldLive[T.members[1].world]'), 1)
        # In sight: her face.
        self.ex('M.units.party1.visible = true; M.advance(0.2)')
        self.assertEqual(self.ev('T.members[1].mini.pic.portrait'), 'party1')
        self.assertEqual(self.ev('T.members[1].world.pic.portrait'), 'party1')
        # She moves: the minimap pin follows; the world map waits while it is shut.
        adds = self.ev('M.worldAdds')
        self.ex('M.units.party1.n = 90; M.advance(1)')
        self.assertEqual(self.ev('M.mini[T.members[1].mini].y'), 90)
        self.assertEqual(self.ev('M.worldAdds'), adds)
        # Open, it moves too, never more than one pin of her, at most twice a second.
        self.ex('WorldMapFrame:Show()')
        for _ in range(20):
            self.ex('M.units.party1.n = M.units.party1.n + 3; M.advance(0.1)')
            self.assertLessEqual(self.ev('M.worldLive[T.members[1].world]'), 1)
        self.assertLessEqual(self.ev('M.worldAdds') - adds, 5)
        self.assertGreaterEqual(self.ev('M.worldAdds') - adds, 3)
        self.assertGreaterEqual(self.ev('M.world[T.members[1].world].y'), self.ev('M.units.party1.n') - 18)   # no more than half a second behind her
        # The tooltip names her and the distance.
        self.ex('M.units.party1.n = 25; M.units.party1.w = 0; M.advance(0.2)')
        self.ex('T.members[1].mini.scripts.OnEnter(T.members[1].mini)')
        self.assertEqual([l for l in self.ev('GameTooltip.lines').values()], ['Juniper', '25 yd'])
        # Turned off, and when the party ends: gone.
        self.ex('SlashCmdList.FOREVERTOGETHER("map")')
        self.assertIsNone(self.ev('M.mini[T.members[1].mini]'))
        self.assertIsNone(self.ev('M.world[T.members[1].world]'))
        self.ex('SlashCmdList.FOREVERTOGETHER("map"); M.advance(0.2)')
        self.assertIsNotNone(self.ev('M.mini[T.members[1].mini]'))
        self.ex('M.grouped = false; M.units.party1 = nil')
        self.fire('GROUP_ROSTER_UPDATE')
        self.assertIsNone(self.ev('M.mini[T.members[1].mini]'))
        self.assertFalse(self.ev('T.driver:IsShown()'))

    def test_the_minimap_portrait_steps_aside_when_she_is_close(self):
        # The player (2026-11-08): "turn off the mini map icon when we are within the same range as the
        # arrow? its big and perfect but it overlaps my arrow and i can't see which direction i'm
        # going... yeah 20 yards and give it its own option in the settings".
        self.assertEqual(self.ev('ForeverTogetherDB.pinHideWithin'), 20)
        self.join(n=30)
        self.ex('M.advance(0.2)')
        self.assertIsNotNone(self.ev('M.mini[T.members[1].mini]'))
        self.ex('M.units.party1.n = 15; M.advance(0.2)')
        self.assertIsNone(self.ev('M.mini[T.members[1].mini]'))               # off the minimap
        self.assertFalse(self.ev('T.members[1].mini:IsShown()'))
        self.assertIsNotNone(self.ev('M.world[T.members[1].world]'))          # the world map keeps hers
        self.ex('M.units.party1.n = 25; M.advance(0.2)')
        self.assertIsNotNone(self.ev('M.mini[T.members[1].mini]'))            # back as she walks off
        # Its own setting.
        self.ex('T.panel.pinHide:SetValue(50); M.advance(0.2)')
        self.assertEqual(self.ev('ForeverTogetherDB.pinHideWithin'), 50)
        self.assertIsNone(self.ev('M.mini[T.members[1].mini]'))
        self.assertEqual(self.ev('T.panel.pinHide.value:GetText()'), '50 yd')
        self.ex('T.panel.pinHide:SetValue(0); M.units.party1.n = 4; M.advance(0.2)')
        self.assertIsNotNone(self.ev('M.mini[T.members[1].mini]'))            # 0: always on the minimap
        self.assertEqual(self.ev('ForeverTogetherDB.hideWithin'), 0)          # the arrow's own setting is apart

    def test_without_the_map_library_the_line_still_works_and_it_says_so(self):
        self.lua.execute('M.libs = {}')
        self.fire('PLAYER_LOGIN')
        self.assertIn('the map portraits need TomTom or GatherMate2', self.printed()[-1])
        self.join(n=100)
        self.ex('M.advance(0.3)')
        self.assertTrue(self.line()['shown'])

    def test_each_copy_tells_the_party_where_it_is_and_uses_what_it_hears(self):
        # In case the game does not say where a party member is, each copy says where it is.
        self.join(n=50)
        self.ex('M.advance(0.2)')
        sent = [dict(s.items()) for s in self.ev('M.sent').values()]
        self.assertEqual(sent[0]['prefix'], 'FTogether')
        self.assertEqual(sent[0]['channel'], 'PARTY')
        self.assertEqual(sent[0]['text'], 'P2:0:0.0:0.0')
        self.assertTrue(self.ev('M.prefixes.FTogether'))
        self.ex('M.units.player.n = 12; M.units.player.w = -3; M.advance(1.1)')
        self.assertEqual(dict(self.ev('M.sent[#M.sent]').items())['text'], 'P2:0:12.0:-3.0')   # north first
        # Standing still: every five seconds. Moving: at most once a second.
        count = len(self.ev('M.sent'))
        self.ex('M.advance(3)')
        self.assertEqual(len(self.ev('M.sent')), count)
        self.ex('M.advance(2.2)')
        self.assertEqual(len(self.ev('M.sent')), count + 1)
        for _ in range(30):
            self.ex('M.units.player.n = M.units.player.n + 1; M.advance(0.1)')
        self.assertIn(len(self.ev('M.sent')), (count + 3, count + 4))
        # Her game position missing: what her copy says stands in for it, for six seconds.
        self.ex('M.units.player.n = 0; M.units.player.w = 0; M.units.party1.n = nil')
        self.fire('CHAT_MSG_ADDON', 'FTogether', 'P2:0:80.0:5.0', 'PARTY', 'Juniper-Normal')
        self.fire('CHAT_MSG_ADDON', 'FTogether', 'P2:0:-500.0:0.0', 'PARTY', 'Corwin-Normal')   # our own: ignored
        self.fire('CHAT_MSG_ADDON', 'FTogether', 'P:0:-500.0:0.0', 'PARTY', 'Juniper-Normal')   # 0.1.0's, axes swapped: ignored
        self.fire('CHAT_MSG_ADDON', 'Other', 'P2:0:-500.0:0.0', 'PARTY', 'Juniper-Normal')      # someone else's: ignored
        self.ex('M.advance(0.2)')
        self.assertEqual(self.label().text, 'Juniper  80 yd')
        self.assertEqual((self.ev('M.mini[T.members[1].mini].x'), self.ev('M.mini[T.members[1].mini].y')), (5, 80))
        self.ex('M.advance(6.5)')
        self.assertFalse(self.line()['shown'])
        self.assertIsNone(self.ev('M.mini[T.members[1].mini]'))

    def test_inside_a_dungeon_it_goes_quiet_without_an_error(self):
        self.join(n=30)
        self.ex('M.advance(0.2)')
        self.assertTrue(self.line()['shown'])
        self.ex('M.instance = true; M.advance(0.5)')                          # no positions, no facing
        self.assertFalse(self.line()['shown'])
        self.assertIsNone(self.ev('M.mini[T.members[1].mini]'))

    def test_check_says_what_it_sees(self):
        self.join(n=10.2, w=4.2)
        self.ex('M.advance(0.2); M.printed = {}; SlashCmdList.FOREVERTOGETHER("check")')
        out = self.printed()
        self.assertIn('Camera 15.0 yd back, tilted 33, 90 wide; facing 0; map library yes.', out[0])
        self.assertIn('Juniper: 11 yd, -4 right and 10 ahead (from the game).', out[1])
        self.use_line(); self.ex('M.advance(0.2); M.printed = {}; SlashCmdList.FOREVERTOGETHER("check")')
        self.assertIn('Juniper: 11 yd, -4 right and 10 ahead (from the game), on screen.', self.printed()[1])
        self.ex('M.grouped = false; M.units.party1 = nil; M.printed = {}')
        self.fire('GROUP_ROSTER_UPDATE')
        self.ex('SlashCmdList.FOREVERTOGETHER("check")')
        self.assertIn('no one in your party.', self.printed()[-1])

    def test_the_addon_says_the_version_its_toc_says_and_is_installed_with_its_key(self):
        import install_addon
        toc = (ROOT / 'AddOns' / 'ForeverTogether' / 'ForeverTogether.toc').read_text(encoding='utf-8')
        v = re.search(r'## Version: (\S+)', toc).group(1)
        self.assertIn("T.VERSION = '%s'" % v, (ROOT / 'AddOns' / 'ForeverTogether' / 'Together.lua').read_text(encoding='utf-8'))
        self.assertEqual(self.ev('ForeverTogether.VERSION'), v)
        self.assertIn('## Interface: 16001', toc)
        self.assertIn('ForeverTogether', install_addon.ADDONS)
        with tempfile.TemporaryDirectory() as tmp:
            install_addon.install(ROOT, Path(tmp) / 'AddOns', Path(tmp) / 'backups')
            got = sorted(p.name for p in (Path(tmp) / 'AddOns' / 'ForeverTogether').iterdir())
            self.assertEqual(got, ['Bindings.xml', 'ForeverTogether.toc', 'Together.lua'])



class TaintTests(unittest.TestCase):
    def test_the_games_slash_command_table_is_never_assigned(self):
        # 2026-11-17: "SlashCmdList = SlashCmdList or {}" tainted every macro's slash command (BugSack:
        # "AddOn 'ForeverTogether' tried to call the protected function 'SetRaidTarget()'")
        import re
        src = (ROOT / 'AddOns' / 'ForeverTogether' / 'Together.lua').read_text(encoding='utf-8')
        self.assertIsNone(re.search(r'^\s*SlashCmdList\s*=', src, re.M))

if __name__ == '__main__':
    unittest.main()
