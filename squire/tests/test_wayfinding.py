"""Wayfinding's pictures (squire/spec/travel.md; ArthasForever2's UI-56, UI-57, UI-59, ROUTE-14, ROUTE-20, ROUTE-24):
the compass bar, the beacon on the game's waypoint, the discs over NPCs' heads, the minimap's trail, the world map's
stops, and the companion rows' task icons. Each shows with a stop to lead to, hides with none, and nothing of it runs
while he stands still."""
import math
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData']
MODE = '''
local _, FS = ...
FS.test = {}
FS.test.bags = FS.module('Satchel', {})
'''
# Elwynn (1429): 1% of y is about 23 yd north-south; he stands at 40, 70
NORTH = "{map = 1429, x = 40, y = 60, name = 'Corina Steele'}"            # 231 yd due north
NEAR = "{map = 1429, x = 40, y = 66, name = 'Smith Argus'}"                # 93 yd due north, inside the minimap
GATE = (1429, 0.2983, 0.5445)
INSIDE = "{map = 1453, x = 70.37, y = 95.3, name = 'Inside the gate'}"    # 100 yd from the gate, nobody there


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.module(MODE)
        self.s.login()
        self.s.run("NS.setSetting('Wayfinding', 'compass', true)")          # UI-56c: off by default since 12-02
        self.stand(1429, 0.40, 0.70)

    def stand(self, map_id, x, y):
        self.s.run(f'fake.pos = {{map = {map_id}, x = {x}, y = {y}}}')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(2)

    def need(self, key, place, words=None, **extra):
        more = ''.join(f", {k} = {v}" for k, v in extra.items())
        words = words or f'{key.title()} here'
        self.s.run(f"NS.test.bags:need('{key}', {{words = '{words}', urgency = 'now', place = {place}{more}}})")
        self.s.frame(2)

    def pick(self, row_id):
        self.s.run(f"NS.bus.publish('Companion.pick', '{row_id}')")
        self.s.frame(2)

    def way(self, module='Wayfinding'):
        return self.s.pyev(f"NS.ask('{module}', 'debug')")

    def errors(self):
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class CompassTests(Base):
    def test_the_bar_shows_and_the_stop_comes_with_a_pick(self):                       # UI-56
        self.assertTrue(self.way()['compass'])
        self.assertIsNone(self.way().get('stop'))                                       # No Mode: nothing leads
        self.need('repair', NORTH)
        self.pick('Satchel:repair')
        stop = self.way()['stop']
        self.assertEqual(stop['title'], 'Corina Steele')
        self.assertAlmostEqual(stop['x'], 280, places=3)
        self.assertEqual(stop['label'], 'Corina Steele · 231 yd')                       # under a minute: no minutes
        self.assertEqual(stop['kind'], 'town')
        self.s.run("NS.bus.publish('Companion.stop')")                                  # ROUTE-21: Stop lets go
        self.s.frame(2)
        self.assertIsNone(self.way().get('stop'))
        self.errors()

    def test_the_errand_stops_show_beside_the_way_with_their_icons(self):          # UI-56b (11-30)
        # "why can't we show 2 icons on the compass? one for blue items and one for yeloow quest directions?"; "instead of
        # a blue diamond you show the icon so i know what it is"; "and you can show multiple icons at once"
        self.need('repair', NORTH, words='Repair · Corina Steele')
        self.need('mail', "{map = 1429, x = 35, y = 62, name = 'Mailbox'}", words='Mail 2 things to Tidwell')
        self.pick('Satchel:repair')
        stop = self.way()['stop']
        self.assertEqual(stop['extras'], 1)                                             # the mail beside the repair
        self.assertTrue(self.s.ev("ForeverSquireCompass and true"))
        icons = self.s.pyev("(function() local out = {} for _, r in ipairs({ForeverSquireCompass:GetRegions()}) do "
                            "if r.IsShown and r:IsShown() and r.texture then out[#out + 1] = tostring(r.texture) end end "
                            "return out end)()")
        self.assertTrue(any('g_mail' in t for t in icons), icons)
        # UI-67 (11-30 later): near ones only, in a town or out: a mailbox 500 yd off or more leaves the compass
        self.need('mail', "{map = 1429, x = 85, y = 62, name = 'Mailbox'}", words='Mail 2 things to Tidwell')
        self.pick('Satchel:repair')
        self.assertEqual(self.way()['stop']['extras'], 0)
        self.assertTrue(any('g_hammer' in t for t in icons), icons)                     # the lead: its icon, no diamond
        self.errors()

    def test_behind_him_it_rides_the_edge_with_a_chevron(self):
        self.need('repair', NORTH)
        self.pick('Satchel:repair')
        self.s.run('fake.facing = math.pi')                                             # facing south
        self.s.fire('ZONE_CHANGED')
        stop = self.way()['stop']
        self.assertTrue(stop['edge'])
        self.assertIn(stop['x'], (14, 546))

    def test_here_once_he_stands_there(self):                                            # UI-24
        self.need('repair', "{map = 1429, x = 40, y = 69.8, name = 'Corina Steele'}")
        self.pick('Satchel:repair')
        self.assertEqual(self.way()['stop']['label'], 'Corina Steele · here')

    def test_his_corpse_while_he_is_dead(self):
        self.s.run('fake.me.dead = true; fake.corpse = {0.40, 0.65}')
        self.s.fire('PLAYER_DEAD')
        stop = self.way()['stop']
        self.assertEqual((stop['title'], stop['kind']), ('Your corpse', 'corpse'))

    def test_it_follows_him_only_while_he_moves_or_turns(self):
        self.need('repair', NORTH)
        self.pick('Satchel:repair')
        self.s.advance(6)                   # 11-29: the login's own work settles (its plans come in over a few seconds)
        self.assertFalse(self.s.ev('NS.game.frameRunning()'))
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)
        self.s.fire('PLAYER_STARTED_TURNING')
        self.assertTrue(self.s.ev('NS.game.frameRunning()'))
        self.s.run('fake.facing = math.pi / 4')
        self.s.frame()
        self.assertAlmostEqual(self.way()['stop']['x'], 280 + 140, places=3)            # 45 degrees to his right
        self.s.fire('PLAYER_STOPPED_TURNING')
        self.s.frame(3)
        self.assertFalse(self.s.ev('NS.game.frameRunning()'))
        self.errors()

    def test_inside_an_instance_it_hides(self):
        self.s.run("fake.instance = 'party'")
        self.s.fire('ZONE_CHANGED')
        self.assertFalse(self.way()['compass'])


class LookTests(Base):
    def test_each_task_has_its_colour_and_icon(self):                                   # ROUTE-14d, ROUTE-20
        look = lambda row: self.s.pyev(f"NS.ask('Wayfinding', 'look', {row})")
        self.assertEqual(look("{owner = 'Bank', words = 'Put away 5 things'}")['glyph'], 'g_bank')
        self.assertEqual(look("{owner = 'Mail', words = 'Mail 10 Briarthorn'}")['glyph'], 'g_mail')
        self.assertEqual(look("{owner = 'Leveling', look = 'turn', words = 'Turn in Kobold Camp'}")['glyph'], 'g_turnin')
        self.assertEqual(look("{owner = 'Leveling', look = 'learn', words = 'Learn the flight path'}")['kind'], 'travel')
        self.assertEqual(look("{owner = 'Training', words = 'Train'}")['kind'], 'train')
        self.assertEqual(look("{owner = 'Someone', words = 'Repair your gear'}")['glyph'], 'g_hammer')
        self.assertEqual(look("{owner = 'Someone', words = 'Something'}")['glyph'], 'g_pin')

    def test_the_companion_rows_carry_their_icon(self):
        self.need('put', NORTH, words='Bank: put away 5 things')
        icons = self.s.pyev('(function() local out = {} for _, r in ipairs(ForeverSquireCompanionRows.children) do '
                            'if r.icon and r:IsShown() then out[#out + 1] = r.icon.texture end end return out end)()')
        self.assertEqual(len(icons), 1)
        self.assertTrue(icons[0].endswith('g_bank'))
        self.assertTrue(icons[0].startswith('Interface\\AddOns\\ForeverSquire\\UI\\Icons\\'))
        text_w = self.s.ev('(function() for _, r in ipairs(ForeverSquireCompanionRows.children) do if r.icon then return r.text.w end end end)()')
        self.assertLessEqual(text_w + 20, self.s.ev('ForeverSquireCompanionRows.w') - 12)


class BeaconTests(Base):
    def test_our_pin_shows_as_our_disc_and_fades_as_he_comes(self):                     # ROUTE-20, ROUTE-24
        self.stand(*GATE)
        self.need('inside', INSIDE)
        self.pick('Satchel:inside')
        self.assertIsNotNone(self.s.pyev('fake.pin'))
        self.s.run('fake.navYards = 100')
        self.s.fire('USER_WAYPOINT_UPDATED')
        b = self.way('Beacon')
        self.assertTrue(b['shown'])
        # ROUTE-20p (12-16, "don't need both, maybe the marker can just show the name and yards"): no reason line
        self.assertEqual((b['name'], b.get('reason'), b['alpha']), ('Inside the gate', None, 1))
        self.assertEqual(b['yards'], 100)
        self.assertFalse(self.s.ev('SuperTrackedFrame:IsShown()'))                    # the game's own marker hidden
        self.s.run('SuperTrackedFrame:Show()')                                         # it stays hidden while ours shows
        self.assertFalse(self.s.ev('SuperTrackedFrame:IsShown()'))
        self.s.run('fake.navYards = 25')
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.assertAlmostEqual(self.way('Beacon')['alpha'], 0.5)
        self.s.run('fake.navYards = 8')
        self.s.fire('USER_WAYPOINT_UPDATED')
        self.assertEqual(self.way('Beacon')['alpha'], 0)                               # gone: no arrival banner
        self.s.run("NS.bus.publish('Companion.stop')")
        self.s.frame(2)
        self.assertIsNone(self.s.pyev('fake.pin'))
        self.assertFalse(self.way('Beacon')['shown'])
        self.s.run('SuperTrackedFrame:Show()')                                         # the game's own again
        self.assertTrue(self.s.ev('SuperTrackedFrame:IsShown()'))
        self.errors()

    def test_a_tracked_quest_shows_neither(self):                                        # ROUTE-20e
        self.s.run('fake.trackedQuest = 33')
        self.s.fire('SUPER_TRACKING_CHANGED')
        b = self.way('Beacon')
        self.assertFalse(b['shown'])
        self.assertEqual(b['quest'], 33)
        self.assertFalse(self.s.ev('SuperTrackedFrame:IsShown()'))

    def test_switched_off_the_game_marker_stays(self):
        self.s.run("NS.setSetting('Wayfinding', 'beacon', false)")
        self.stand(*GATE)
        self.need('inside', INSIDE)
        self.pick('Satchel:inside')
        self.assertFalse(self.way('Beacon')['shown'])
        self.assertTrue(self.s.ev('SuperTrackedFrame:IsShown()'))


class HeadTests(Base):
    def badge(self, unit):
        return f'(function() for _, c in ipairs(fake.plates["{unit}"].children) do if c.icon then return c end end end)()'

    def test_the_stop_the_way_leads_to_bobs_and_names_itself_and_every_disc_is_solid(self):   # ROUTE-14, 14b, 14d
        self.need('buy', "{map = 1429, x = 40, y = 66, name = 'Vendor', npc = 1234}")
        self.need('sell', "{map = 1429, x = 41, y = 66, name = 'Other', npc = 5678}")
        self.pick('Satchel:buy')
        self.s.run("fake.addPlate('nameplate1', 1234); fake.addPlate('nameplate2', 5678)")
        b1, b2 = self.badge('nameplate1'), self.badge('nameplate2')
        self.assertTrue(self.s.ev(f'{b1}:IsShown()'))
        self.assertTrue(self.s.ev(f'{b1}.mark.next'))
        self.assertTrue(self.s.ev(f'{b1}.label.shown'))
        self.assertTrue(self.s.ev(f'{b1}.animGroups[1]:IsPlaying()'))
        self.assertTrue(self.s.ev(f'{b1}.ignoreAlpha'))                                 # ROUTE-14f: solid from afar
        self.assertTrue(self.s.ev(f'{b2}:IsShown()'))
        self.assertFalse(self.s.ev(f'{b2}.mark.next'))
        self.assertAlmostEqual(self.s.ev(f'{b2}.alpha'), 1)            # 11-30: "this little blue dot is dumb": solid too
        self.assertFalse(self.s.ev(f'{b2}.label.shown'))
        self.assertEqual(self.way('Head marks')['shown'], 2)
        self.s.run("fake.removePlate('nameplate2')")
        self.assertEqual(self.way('Head marks')['shown'], 1)
        self.errors()

    def test_the_discs_over_heads_can_be_smaller(self):                               # UI-63 (11-30)
        self.need('buy', "{map = 1429, x = 40, y = 66, name = 'Vendor', npc = 1234}")
        self.pick('Satchel:buy')
        self.s.run("fake.addPlate('nameplate1', 1234)")
        b = self.badge('nameplate1')
        full = self.s.ev(f'{b}.scaled')
        self.s.run("NS.setSetting('Wayfinding', 'headSize', 50)")
        self.s.frame(2)
        self.assertAlmostEqual(self.s.ev(f'{b}.scaled'), full / 2, places=3)
        self.errors()

    def test_friendly_nameplates_off_is_a_quick_row_that_turns_them_on(self):          # ROUTE-14g (12-02)
        # "lenna doesn't have icons over her quest npcs like i do"
        self.s.run("fake.cvars.nameplateShowFriendlyNPCs = '0'")
        self.need('buy', "{map = 1429, x = 40, y = 66, name = 'Vendor', npc = 1234}")
        rows = {n['key']: n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Head marks'}
        self.assertEqual((rows['plates']['words'], rows['plates']['quick']), ('Turn on friendly NPC nameplates', True))
        self.s.run("NS.bus.publish('Director.pressed', 'Head marks', 'plates')")
        self.s.frame(2)
        self.assertEqual(self.s.ev('fake.cvars.nameplateShowFriendlyNPCs'), '1')
        rows = {n['key'] for n in self.s.pyev('NS.needs.list()') or [] if n['owner'] == 'Head marks'}
        self.assertNotIn('plates', rows)
        self.errors()

    def test_nobody_else_and_nothing_he_can_attack(self):                                # ROUTE-14e
        self.need('buy', "{map = 1429, x = 40, y = 66, name = 'Vendor', npc = 1234}")
        self.s.run("fake.addPlate('nameplate1', 999); fake.addPlate('nameplate2', 1234, {hostile = true})")
        self.assertEqual(self.way('Head marks')['shown'], 0)

    def test_a_mob_the_farming_pick_counts_on_carries_a_coin(self):                    # FARM-52 (11-29)
        self.s.run("for m in NS.each() do if m.name == 'Farming' then m:answer('killNpcs', function() "
                   "return {[4321] = {text = 'Worth killing: about 3s'}} end) end end")
        self.s.run("NS.bus.publish('Farming.steps')")
        self.s.run("fake.addPlate('nameplate1', 4321, {hostile = true}); fake.addPlate('nameplate2', 999, {hostile = true})")
        self.assertEqual(self.way('Head marks')['shown'], 1)
        b = self.badge('nameplate1')
        self.assertTrue(self.s.ev(f'{b}.mark.kill'))
        self.assertIn('Worth killing', self.s.ev(f'{b}.mark.text'))
        self.errors()

    def test_the_banks_mark_rides_over_every_banker(self):
        bankers = self.s.pyev("NS.ask('World', 'places', 'bank')")
        self.assertGreater(len(bankers), 1)
        self.need('put', f"{{map = 1429, x = 40, y = 66, name = 'Banker', npc = {bankers[0]}}}")
        self.s.run(f"fake.addPlate('nameplate1', {bankers[1]})")
        self.assertEqual(self.way('Head marks')['shown'], 1)

    def test_a_finished_stop_lets_its_mark_go(self):
        self.need('buy', "{map = 1429, x = 40, y = 66, name = 'Vendor', npc = 1234}")
        self.s.run("fake.addPlate('nameplate1', 1234)")
        self.assertEqual(self.way('Head marks')['shown'], 1)
        self.s.run("NS.test.bags:drop('buy')")
        self.s.frame(2)
        self.assertEqual(self.way('Head marks')['shown'], 0)


class TrailTests(Base):
    def test_dots_to_the_stop_and_the_stops_numbered(self):                              # UI-59
        self.need('near', NEAR)
        self.need('far', NORTH)
        self.pick('Satchel:far')
        t = self.way('Minimap trail')
        self.assertGreater(t['dots'], 10)                                               # to the rim, 10 yd apart
        far = {s['words']: s for s in t['stops']}
        self.assertTrue(far['Far here']['rim'])                                         # 231 yd: past its reach, on the rim
        self.assertFalse(far['Near here']['rim'])
        self.s.run("NS.setSetting('Wayfinding', 'trail', false)")
        self.assertEqual(self.way('Minimap trail')['dots'], 0)
        self.errors()

    def test_her_minimap_stops_can_be_smaller(self):                                   # UI-63 (11-30)
        # "the icons we have for the blue stuff are just WAY to big ... just make them smaller with the option of turning
        # them off"
        self.need('near', NEAR)
        self.pick('Satchel:near')
        self.s.run("NS.setSetting('Wayfinding', 'trailSize', 50)")
        size = self.s.ev("(function() for _, c in ipairs(ForeverSquireMiniTrail.children) do "
                         "if c.ring and c:IsShown() then return c.w end end end)()")
        self.assertEqual(size, 7)                                                       # half of 14
        self.errors()

    def test_on_the_hud_only_its_dots_under_the_route_line_switch(self):              # UI-59c (12-08)
        # "with the option checked to see the shortest path on my hud why don't i see it"
        self.need('near', NEAR)
        self.pick('Satchel:near')
        self.s.run("NS.__route = false; NS.ask = (function(orig) return function(m, a, k, ...) "
                   "if m == 'HUD' and a == 'shown' then return true end "
                   "if m == 'HUD' and a == 'value' and k == 'addon:ShortestPathForever:route' then return NS.__route end "
                   "return orig(m, a, k, ...) end end)(NS.ask)")
        self.s.run("NS.bus.publish('HUD.shown', true)")
        self.assertEqual(self.way('Minimap trail')['dots'], 0)                          # switched off: nothing
        self.s.run("NS.__route = true; NS.bus.publish('HUD.applied')")
        t = self.way('Minimap trail')
        self.assertGreater(t['dots'], 5)                                                 # 93 yd: the dots to it
        self.assertTrue(t['hud'])
        self.assertFalse(t['stops'])                                                     # the HUD marks its own
        shown = self.s.ev("(function() local n = 0 for _, c in ipairs(ForeverSquireMiniTrail.children) do "
                          "if c.ring and c:IsShown() then n = n + 1 end end return n end)()")
        self.assertEqual(shown, 0)
        self.assertEqual(self.s.ev("NS.game.hud.sourceOf(ForeverSquireMiniTrail, {})"), 'addon:ShortestPathForever:route')
        self.errors()


class MapRouteTests(Base):
    def test_off_by_default_nothing_is_drawn(self):                               # UI-57a (12-02)
        self.need('near', NEAR)
        self.need('far', NORTH)
        self.s.run('fake.openMap(1429)')
        self.s.frame(3)
        self.assertFalse(self.way('Map route')['stops'])                     # "i don't like them"
        self.assertFalse(self.s.ev('ForeverSquireMapRouteList and ForeverSquireMapRouteList:IsShown() or false'))

    def test_the_stops_on_the_map_in_order_and_a_click_picks_one(self):                  # UI-57, ROUTE-22
        self.s.run("NS.setSetting('Wayfinding', 'mapRoute', true)")            # UI-57a: off unless he turns it on
        self.need('near', NEAR)
        self.need('far', NORTH)
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)
        self.s.run('fake.openMap(1429)')
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 1)                          # only while the map shows
        m = self.way('Map route')
        self.assertEqual([s['num'] for s in m['stops']], [1, 2])
        self.assertEqual(m['legs'], 2)
        self.assertTrue(self.s.ev('ForeverSquireMapRouteList:IsShown()'))
        pin = '(function() for _, c in ipairs(ForeverSquireMapRoute.children) do if c.stop and c.stop.num == 2 then return c end end end)()'
        second = self.s.ev(f'{pin}.stop.row.id')
        self.s.run(f'fake.click({pin})')
        self.s.frame(2)
        self.assertEqual(self.s.pyev("NS.ask('Director', 'leading')")['id'], second)
        self.s.advance(1)
        self.assertTrue(self.way('Map route')['stops'][1]['lead'])
        self.s.run('fake.closeMap()')
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)
        self.errors()


class AtRestTests(Base):
    def test_nothing_runs_while_he_stands_still(self):
        self.need('near', NEAR)
        self.need('buy', "{map = 1429, x = 40, y = 66, name = 'Vendor', npc = 1234}")
        self.pick('Satchel:near')
        self.s.run("fake.addPlate('nameplate1', 1234)")
        self.s.advance(10)
        self.assertEqual(self.s.ev('fake.onUpdateCount()'), 0)
        self.assertFalse(self.s.ev('NS.game.frameRunning()'))
        self.assertEqual(self.s.pyev('NS.sched.repeaterList()') or [], [])
        self.errors()


if __name__ == '__main__':
    unittest.main()
