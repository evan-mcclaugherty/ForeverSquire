"""Gathering (squire/spec/farming.md): gathering on the way (FARM-17, 21), the finders (FARM-44), the tracking switcher
(FARM-45, the one repeater), his own spots kept (FARM-42m), the spots' marks (FARM-42, 42b, 42c, 46, 47) and the node
values (FARM-47a); where a material grows and the gathering spots for gold (FARM-27a, 32c)."""
import math
import unittest

from test_farm import Base

PATCH = ("local real = NS.ask; NS.ask = function(m, a, x, ...) "
         "local p = NS.test.patch and NS.test.patch[m .. '.' .. a]; "
         "if p then local v = p(x, ...); if v ~= nil then return v end end "
         "return real(m, a, x, ...) end")


class WayTests(Base):
    stub = True

    def test_a_node_that_gives_what_a_plan_wants_is_an_on_the_way_need_near_it(self):    # FARM-17
        s = self.s
        s.run("NS.test.want({{item = '2770', count = 500, why = 'Copper Bars'}})")
        s.frame(2)
        n = self.needs('Gathering')['want:2770']
        self.assertEqual((n['urgency'], n['words'], n['place']['map'], n['place']['name']),
                         ('way', 'Gather 30 Copper Ore', 1429, 'Copper Vein'))
        rows = [r['id'] for r in s.pyev("(NS.ask('Director', 'list'))")]
        self.assertIn('Gathering:want:2770', rows)                                       # near: shown in No Mode too

    def test_skill_behind_the_pace_names_a_node_that_still_gives_it(self):               # FARM-21, PROF-04b
        n = self.needs('Gathering')['pace:mine']
        # 11-29 (his crafting design): the legacy pace line at the middle of the level, 150 during level 24
        self.assertEqual(n['words'], 'Mine Copper Vein: 90 behind')                      # level 23: the pace is 140
        self.assertIn('Mining 50; the pace at level 23 is 140', n['why'])

    def test_gathering_on_the_way_takes_no_button_of_itself(self):                     # FARM-21b (12-11)
        # Lenna at 34: "both todos are busy with mining.... herb/mining shouldn't ever take up a todo thats more of an
        # errend on the way kind of thing"
        s = self.s
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.frame(3)
        # no Sync of a new leveling path holding the Quick button meanwhile
        s.run("for m in NS.each() do if m.name == 'Desktop link' then m.refresh = function() end; m:drop('sync') end end")
        s.run("NS.bus.publish('Director.pressed', 'Gathering', 'finder')")                # Find Minerals on
        s.frame(3)
        self.assertTrue(self.needs('Gathering')['pace:mine']['quiet'])
        rows = [r['id'] for r in s.pyev("(NS.ask('Director', 'list'))")]
        self.assertIn('Gathering:pace:mine', rows)                                       # still listed, his to click
        d = s.pyev("NS.ask('Director', 'debug')")
        self.assertNotEqual(d.get('quick'), 'Gathering:pace:mine')
        self.assertNotEqual(d['armed']['To do'], 'Gathering:pace:mine')
        s.run("NS.bus.publish('Companion.pick', 'Gathering:pace:mine')")                  # his click: it leads
        s.frame(3)
        self.assertEqual(s.pyev("NS.ask('Director', 'debug')").get('quick'), 'Gathering:pace:mine')

    def test_in_a_town_nothing_is_gathered_on_the_way(self):
        s = self.s
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(2)
        self.assertFalse([k for k in self.needs('Gathering') if k.startswith('pace') or k.startswith('want')])


    def test_one_walk_of_the_spots_however_many_wants(self):
        """OTHER-11ah (12-08, the Barrens, "MAJOR STutter issues man i thought we fixed these": ~105 ms twice every 25 yd,
        each want and each kind's pace walking all 1,283 spots): the node data is asked once a node, not once a spot."""
        s = self.s
        s.run("NS.test.want({{item = '2770', count = 5, why = 'A', forChar = 'Alt-One'}, "
              "{item = '2770', count = 7, why = 'B', forChar = 'Alt-Two'}})")
        s.frame(2)
        self.assertIn('Gather', self.needs('Gathering')['want:2770']['words'])
        s.run("GM = nil; for m in NS.each() do if m.name == 'Gathering' then GM = m end end; ASKS = 0; "
              "for m in NS.each() do if m.name == 'Drops' then local f = m.answers['node']; "
              "m.answers['node'] = function(...) ASKS = ASKS + 1; return f(...) end end end")
        spots = s.ev("(#(GM.spotsOn(NS.game.position().map) or {}))")
        s.run('GM.way()')
        names = s.ev("(function() local n, seen = 0, {} for _, x in ipairs(GM.spotsOn(NS.game.position().map) or {}) do "
                     "if not seen[x.node] then seen[x.node] = true; n = n + 1 end end return n end)()")
        self.assertGreater(spots, names)
        self.assertLessEqual(s.ev('ASKS'), names)


class CappedTests(Base):
    skills = "{{'Mining', 75, 75}}"

    def test_a_capped_skill_waits_for_its_trainer_not_the_field(self):
        self.assertNotIn('pace:mine', self.needs('Gathering'))


class FinderTests(Base):
    def test_none_on_out_in_the_world_is_one_quick_press(self):                          # FARM-44, 44b
        s = self.s
        n = self.needs('Gathering')['finder']
        self.assertEqual((n['words'], n['quick'], n['urgency']), ('Turn on Find Minerals', True, 'now'))
        s.run("NS.bus.publish('Director.pressed', 'Gathering', 'finder')")
        self.assertTrue(s.ev("fake.trackingOn('Find Minerals')"))
        self.assertNotIn('finder', self.needs('Gathering'))


class TreasureTests(Base):
    # FARM-44c: a dwarf's Find Treasure, on beside a finder (by name only: the game keeps it on with Find Minerals)
    where = Base.where + "; table.insert(fake.tracking, {name = 'Find Treasure', active = false})"

    def test_its_own_quick_row_pulsing_and_it_never_counts_as_the_ore_finder(self):     # FARM-44c, 44d
        s = self.s
        n = self.needs('Gathering')
        self.assertEqual((n['treasure']['words'], n['treasure']['quick'], n['treasure']['alert']),
                         ('Turn on Find Treasure', True, 'pulse'))
        self.assertEqual(n['finder']['alert'], 'pulse')
        s.run("NS.bus.publish('Director.pressed', 'Gathering', 'treasure')")
        s.advance(3)
        self.assertTrue(s.ev("fake.trackingOn('Find Treasure')"))
        n = self.needs('Gathering')
        self.assertNotIn('treasure', n)
        self.assertEqual(n['finder']['words'], 'Turn on Find Minerals')                  # treasure on: ore still asked
        self.assertTrue(any('Find Treasure is on' in line for line in self.chat()))

    def test_in_a_town_nothing_is_asked(self):
        s = self.s
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.advance(3)
        self.assertNotIn('treasure', self.needs('Gathering'))


class RingTests(Base):
    # FARM-59, 59a, 59b (12-06): hollow rings on the HUD: blue round ore that gives skill, green round herbs that do, pink
    # where a chest can be while Find Treasure is on; a switch each; none on the corner minimap
    skills = "{{'Mining', 50, 75}, {'Herbalism', 30, 75}}"
    where = Base.where + "; table.insert(fake.tracking, {name = 'Find Treasure', active = true})"

    def marks(self, hud=True):
        s = self.s
        q = f"NS.ask('Gathering', 'hudMarks', {{hud = {'true' if hud else 'false'}}})"
        s.pyev(q)
        s.advance(1)
        s.frame(5)
        return s.pyev(q) or []

    def rings(self, prefix, hud=True):
        return [m for m in self.marks(hud) if m['shape'] == 'underline' and m['id'].startswith(prefix)]  # FARM-59d

    def test_skill_rings_blue_for_ore_green_for_herbs_and_a_switch_each(self):
        s = self.s
        rings = self.rings('r:')
        ore = [m for m in rings if m['color'] == [0.3, 0.75, 1, 1]]
        herb = [m for m in rings if m['color'] == [0.3, 1, 0.4, 1]]
        self.assertTrue(ore and herb)
        self.assertEqual(len(ore) + len(herb), len(rings))
        self.assertTrue(all('Vein' in m['id'] for m in ore))                              # Copper gives skill at 50
        self.assertNotIn('Tin Vein', ''.join(m['id'] for m in ore))                       # Tin (65) is above him
        self.assertLessEqual(len(ore), 10)
        self.assertFalse(self.rings('r:', hud=False))                                     # the HUD's only
        s.run("NS.setSetting('Gathering', 'oreRings', false)")
        rings = self.rings('r:')
        self.assertTrue(rings and all(m['color'] == [0.3, 1, 0.4, 1] for m in rings))
        s.run("NS.setSetting('Gathering', 'herbRings', false)")
        self.assertFalse(self.rings('r:'))

    def test_treasure_rings_pink_only_while_find_treasure_is_on(self):
        s = self.s
        # where a chest can be in Elwynn, from GatherMate2_Data's treasure set: he stands beside the first
        spot = s.pyev("(function() local t = NS.ask('Gather data', 'spots', 'treasure', 1429); "
                      "local _, pts = next(t); return {x = pts[1], y = pts[2]} end)()")
        s.run(f"fake.pos = {{map = 1429, x = {spot['x'] / 100 + 0.002}, y = {spot['y'] / 100}}}")
        rings = self.rings('t:')
        self.assertTrue(rings)
        self.assertTrue(all(m['color'] == [1, 0.4, 0.9, 1] for m in rings))
        self.assertLessEqual(len(rings), 10)
        self.assertFalse(self.rings('t:', hud=False))                                     # the HUD's only
        s.run("for _, t in ipairs(fake.tracking) do if t.name == 'Find Treasure' then t.active = false end end")
        s.fire('MINIMAP_UPDATE_TRACKING')
        self.assertFalse(self.rings('t:'))                                                # Find Treasure off: none
        s.run("for _, t in ipairs(fake.tracking) do if t.name == 'Find Treasure' then t.active = true end end")
        s.fire('MINIMAP_UPDATE_TRACKING')
        self.assertTrue(self.rings('t:'))
        s.run("NS.setSetting('Gathering', 'treasureHud', false)")
        self.assertFalse(self.rings('t:'))

    def test_no_holiday_eggs_or_quest_plants_in_the_treasure(self):
        names = self.s.pyev("(function() local out = {} for _, m in ipairs(NS.ask('Gather data', 'maps', 'treasure')) do "
                            "for n in pairs(NS.ask('Gather data', 'spots', 'treasure', m)) do out[n] = true end end "
                            "local l = {} for n in pairs(out) do l[#l + 1] = n end return l end)()")
        self.assertIn('Solid Chest', names)
        self.assertNotIn('Brightly Colored Egg', names)
        self.assertNotIn('Bloodpetal Sprout', names)


class BothFinderTests(Base):
    skills = "{{'Mining', 50, 75}, {'Herbalism', 30, 75}}"

    def test_one_finder_on_is_enough(self):                                               # FARM-44a
        s = self.s
        s.run("fake.tracking[2].active = true")
        s.fire('MINIMAP_UPDATE_TRACKING')
        self.assertNotIn('finder', self.needs('Gathering'))

    def test_the_switcher_runs_only_while_the_hud_shows_and_he_moves(self):              # FARM-45, 45a
        s = self.s
        reps = lambda: {(r['owner'], r['label']) for r in s.pyev('NS.sched.repeaterList()') or []}
        s.fire('PLAYER_STARTED_MOVING')
        self.assertNotIn(('Gathering', 'tracking'), reps())                              # no HUD: no switching
        s.run("NS.bus.publish('HUD.shown', true)")
        self.assertIn(('Gathering', 'tracking'), reps())
        s.advance(3.05, dt=0.05)
        self.assertTrue(s.ev("fake.trackingOn('Find Minerals')"))
        self.assertEqual(s.ev('fake.cvars.Sound_EnableSFX'), '0')                         # no sound around the switch
        s.advance(0.6, dt=0.05)
        self.assertEqual(s.ev('fake.cvars.Sound_EnableSFX'), '1')
        s.advance(3, dt=0.05)
        self.assertTrue(s.ev("fake.trackingOn('Find Herbs')"))
        s.run('fake.enterCombat()')
        s.advance(3, dt=0.05)
        self.assertTrue(s.ev("fake.trackingOn('Find Herbs')"))                            # never in a fight
        s.run('fake.leaveCombat()')
        s.fire('PLAYER_STOPPED_MOVING')
        self.assertNotIn(('Gathering', 'tracking'), reps())


    def test_a_run_of_both_kinds_keeps_switching(self):                                  # FARM-47d (11-29)
        # "tracker not switching back and forth now": a herbs-and-ore run's target names no one kind
        s = self.s
        s.run("for m in NS.each() do if m.name == 'Farming' then m:answer('target', function() "
              "return {nodes = {['Copper Vein'] = true, ['Peacebloom'] = true}, name = 'Copper Vein, Peacebloom', key = 'run:x'} "
              "end) end end")
        s.fire('PLAYER_STARTED_MOVING')
        s.run("NS.bus.publish('HUD.shown', true)")
        s.advance(3.05, dt=0.05)
        first = s.ev("fake.trackingOn('Find Minerals')")
        s.advance(3.7, dt=0.05)
        self.assertNotEqual(s.ev("fake.trackingOn('Find Minerals')"), first)                # it switched


class SpotTests(Base):
    stub = True

    def test_a_spot_he_gathers_is_kept_once_when_it_is_new(self):                       # FARM-42m
        s = self.s
        s.run("fake.pos = {map = 1429, x = 0.90, y = 0.10}")
        self.loot_node(node='Peacebloom', spell=2366, items="{{id = 2447, name = 'Peacebloom', count = 2}}")
        self.loot_node(node='Peacebloom', spell=2366, items="{{id = 2447, name = 'Peacebloom', count = 1}}")
        s.run("fake.pos = {map = 1429, x = 0.227, y = 0.754}")                           # GatherMate2's own spot
        self.loot_node(node='Peacebloom', spell=2366, items="{{id = 2447, name = 'Peacebloom', count = 1}}")
        found = s.pyev("ForeverSquireDB.modules.Gathering.account.found.herb[1429]['Peacebloom']")
        self.assertEqual(found, [90, 10])
        self.assertEqual(s.ev("ForeverSquireDB.modules.Gathering.account.picks['Peacebloom'].n"), 3)

    def test_where_a_material_grows_never_names_a_grey_node(self):                       # FARM-27a, FARM-32c
        rows = self.s.pyev("NS.ask('Gathering', 'farmWhere', '2770', 10, nil, {level = 23, kinds = {mine = 50}})")
        self.assertIn('Mine Copper Vein in Elwynn Forest', [r['text'] for r in rows])
        grey = self.s.pyev("NS.ask('Gathering', 'farmWhere', '2770', 10, nil, {level = 23, kinds = {mine = 120}})")
        self.assertEqual(grey, [])


class MarkTests(Base):
    skills = "{{'Mining', 120, 150}}"

    def marks(self, hud=False):
        return self.s.pyev(f"NS.ask('Gathering', 'hudMarks', {{hud = {'true' if hud else 'false'}}})") or []

    def test_a_node_that_gives_no_skill_is_a_dark_dot(self):                            # FARM-42c, 42d, 47
        s = self.s
        self.assertEqual(self.marks(), [])                                                # the minimap's spots are off
        s.run("NS.setSetting('Gathering', 'oreMap', true)")
        m = self.marks()
        self.assertTrue(m and all(x['shape'] == 'dot' for x in m))                       # Copper Vein is grey at 120
        self.assertEqual(m[0]['color'], [0.2, 0.16, 0.11, 1])
        s.run("NS.setSetting('Gathering', 'skillUps', false)")                           # no button on: every node shows
        m = self.marks()
        self.assertTrue(m and all(x['shape'] == 'icon' for x in m))
        self.assertTrue(all(x['texture'] == 'icon:818' for x in m))                      # the node's own picture

    def test_on_the_hud_the_next_spot_leads_and_checked_spots_wait(self):                 # FARM-42b, 42i
        s = self.s
        s.run("NS.setSetting('Gathering', 'skillUps', false); fake.tracking[1].active = true")
        s.fire('MINIMAP_UPDATE_TRACKING')
        m = self.marks(hud=True)
        target = [x for x in m if x['shape'] == 'marker']
        self.assertEqual(len(target), 1)
        self.assertTrue(target[0]['rim'] and target[0]['yards'])
        self.assertFalse([x for x in m if x['shape'] == 'icon'])                         # the HUD shows no other icons
        self.assertGreater(s.ev("(function() local n = 0 for _ in pairs(ForeverSquireDB.modules.Gathering.chars"
                                "[NS.game.me()].checked) do n = n + 1 end return n end)()"), 0)

    def test_dark_spots_on_the_hud_are_a_switch_of_their_own(self):                       # FARM-59c (12-06)
        s = self.s
        s.run("fake.tracking[1].active = true")
        s.fire('MINIMAP_UPDATE_TRACKING')
        self.assertTrue([x for x in self.marks(hud=True) if x['shape'] == 'dot'])          # Copper is grey at 120
        s.run("NS.setSetting('Gathering', 'oreHud', false)")
        self.assertFalse([x for x in self.marks(hud=True) if x['shape'] == 'dot'])
        s.run("NS.setSetting('Gathering', 'skillUps', false)")                           # every node shows
        m = self.marks(hud=True)
        self.assertEqual(len([x for x in m if x['shape'] == 'marker']), 1)                # the next spot still leads

    def test_what_he_farms_shows_however_grey(self):                                      # FARM-46
        s = self.s
        s.run("NS.test = NS.test or {}; NS.test.patch = {['Farming.target'] = function() return {item = '2770', name = 'Copper Ore'} end}; " + PATCH)
        s.run("NS.setSetting('Gathering', 'oreMap', true)")
        m = self.marks()
        self.assertTrue(m and all(x['shape'] == 'icon' for x in m))


class NearShownTests(Base):
    skills = "{{'Mining', 50, 75}}"

    def marks(self):
        return self.s.pyev("NS.ask('Gathering', 'hudMarks', {hud = false})") or []

    def test_no_dark_dot_over_a_spot_he_can_mine(self):                                   # FARM-42o (12-04)
        # Thumpwell at Westfall's Gold Coast Quarry, Mining 47: Tin spots (65) a few yards from Copper ones hid a copper dot
        s = self.s
        s.run("NS.setSetting('Gathering', 'oreMap', true)")
        self.marks()
        s.advance(1)
        s.frame(5)
        s.run("local G; for m in NS.each() do if m.name == 'Gathering' then G = m end end; NS.test = NS.test or {}; "
              "local cu = {}; for _, sp in ipairs(G.spotsOf[1429]) do if sp.node == 'Copper Vein' then cu[#cu + 1] = sp end end; "
              "local a = cu[1]; local far; "
              "for k = 1, 40 do local x, y = a.x + k * 0.4, a.y; local _, wx, wy = NS.game.toWorld(1429, x, y); "
              "local ok = true; for _, c in ipairs(cu) do local dx, dy = c.cwx - wx, c.cwy - wy; "
              "if dx * dx + dy * dy < 40 * 40 then ok = false end end; "
              "if ok and (wx - a.wx) ^ 2 + (wy - a.wy) ^ 2 > 30 * 30 then far = {x = x, y = y, wx = wx, wy = wy}; break end end; "
              "local _, nwx, nwy = NS.game.toWorld(1429, a.x + 0.1, a.y); "
              "NS.test.near, NS.test.far = {wx = nwx, wy = nwy}, far; "
              "ForeverSquireDB.modules.Gathering.account.found = {mine = {[1429] = {['Tin Vein'] = {a.x + 0.1, a.y, far.x, far.y}}}}; "
              "G.spotsOf, G.building, G.flagsKey = {}, {}, nil; "
              "fake.pos = {map = 1429, x = (a.x + far.x) / 200, y = a.y / 100}")
        self.marks()
        s.advance(1)
        s.frame(5)
        covers = [m for m in self.marks() if m['shape'] == 'dot']
        near, far = s.pyev('NS.test.near'), s.pyev('NS.test.far')

        def at(p):
            return [m for m in covers if (m['wx'] - p['wx']) ** 2 + (m['wy'] - p['wy']) ** 2 < 25]
        self.assertEqual(len(at(far)), 1)                                   # a tin spot alone: its dark dot
        self.assertEqual(at(near), [])                                      # 3 yd from a copper vein: none


class ValueTests(Base):
    skills = "{{'Mining', 50, 75}, {'Herbalism', 30, 75}}"

    def test_money_and_bingo_nodes(self):                                                 # FARM-47a
        s = self.s
        s.run("NS.test = NS.test or {}; NS.test.patch = {['Farming.worth'] = function(item) "
              "if item == '774' then return 30000 end return 10 end, ['Farming.rate'] = function() return 20000 end}; " + PATCH)
        v = s.pyev("NS.ask('Gathering', 'values', 1429)")
        self.assertTrue(v['Copper Vein']['bingo'])                                        # Malachite: 1% a pick, 3g
        self.assertTrue(v['Copper Vein']['money'])                                        # twice the zone's usual pick
        self.assertNotIn('bingo', v['Peacebloom'])

    def test_the_next_spot_leads_to_a_camp_then_on(self):                                 # FARM-52a (11-29)
        s = self.s
        s.run("NS.test = NS.test or {}; NS.test.patch = {['Farming.killNpcs'] = function() return {[99] = {name = 'Screecher'}} end, "
              "['Quest data.spots'] = function(kind, id) if kind == 'mob' and id == 99 then "
              "return {{map = 1429, x = fake.pos.x * 100, y = fake.pos.y * 100 + 3, n = 4}} end end}; " + PATCH)
        g = "(function() for m in NS.each() do if m.name == 'Gathering' then return m end end end)()"
        s.run(f"GG = {g}")
        camps = s.pyev("GG.camps(1429)")
        self.assertEqual([c['name'] for c in camps], ['Screecher'])
        c = camps[0]
        here = s.pyev("(function() local p = NS.game.position(); return {wx = p.wx, wy = p.wy} end)()")
        far = math.hypot(c['wx'] - here['wx'], c['wy'] - here['wy'])
        self.assertGreater(far, 40)                                                         # out of the visit range
        pick = ("(GG.pickTarget({map = 1429, wx = %f, wy = %f}, GG.camps(1429), 2000000).name)" % (here['wx'], here['wy']))
        self.assertEqual(s.ev(pick), 'Screecher')                                         # nearer than a finder's range

    def test_values_not_kept_while_spots_build(self):                                     # FARM-54
        s = self.s
        s.run("for m in NS.each() do if m.name == 'Gathering' then m.spotsOf = {}; m.valuesAt = {}; m.building = {} end end")
        self.assertFalse(s.pyev("NS.ask('Gathering', 'values', 1429)"))                  # still building: nothing yet
        s.advance(5, dt=0.2)
        v = s.pyev("NS.ask('Gathering', 'values', 1429)")
        self.assertIn('Copper Vein', v)                                                   # there once built, not 30 s later


    def test_the_same_flags_keep_their_table(self):                                      # OTHER-11aj (12-08)
        # Loch Modan: every 30 s a new flags table made the dark dots' neighbours worked out again (~70 ms in game)
        s = self.s
        s.run("GG = (function() for m in NS.each() do if m.name == 'Gathering' then return m end end end)()")
        s.advance(5, dt=0.2)
        s.run("F1 = GG.flags(1429)")
        s.advance(31, dt=0.5)                                                             # past its 30 s
        self.assertTrue(s.ev("rawequal(GG.flags(1429), F1)"))
        s.run("NS.setSetting('Gathering', 'skillUps', not NS.setting('Gathering', 'skillUps'))")   # a real change
        s.frame(2)
        f2 = s.ev("rawequal(GG.flags(1429), F1)")
        same = s.ev("GG.sameFlags(GG.flags(1429), F1)")
        self.assertEqual(f2, same)                                                        # a new table only when it differs

if __name__ == '__main__':
    unittest.main()
