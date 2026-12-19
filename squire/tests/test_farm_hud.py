"""The HUD (squire/spec/farming.md, FARM-40..47): the game's minimap taken to the middle of the screen out in the world and
put back as it was, the trackings quieted and put back (never the quest ones), the marks drawn only while he moves or
turns, north on the rim; its menu; and the Make Money board's picks."""
import math
import unittest

from test_farm import Base

MASK = 'Interface\\AddOns\\ForeverSquire\\UI\\HudMask'


class HudBase(Base):
    ui = True

    def hud(self, word=''):
        self.s.run(f"SlashCmdList['FOREVERSQUIRE_FSHUD']('{word}')")
        self.s.frame(2)

    def status(self):
        return self.s.pyev("NS.ask('HUD', 'status')")


class ShowTests(HudBase):
    def test_off_until_switched_on_then_it_takes_the_minimap(self):                       # FARM-40, 40a, 40b, 40d, 40i
        s = self.s
        self.assertEqual(self.status()['why'], 'off for this character')
        self.assertTrue(s.ev('Minimap:GetParent() == UIParent'))
        self.hud()
        self.assertTrue(self.status()['on'])
        self.assertTrue(s.ev('Minimap:GetParent() == ForeverSquireHud'))
        self.assertEqual(s.ev('Minimap.mask'), MASK)
        self.assertEqual(s.ev('fake.cvars.rotateMinimap'), '1')
        self.assertEqual((s.ev('Minimap.zoom'), s.ev('Minimap.w')), (0, 460))
        self.assertTrue(s.ev("fake.trackingOn('Flight Master')"))                        # FARM-49: the Leveling HUD's
        self.assertTrue(s.ev("fake.trackingOn('Innkeeper')"))
        self.assertTrue(s.ev("fake.trackingOn('Account Completed Quests')"))            # FARM-40i: never touched
        self.assertEqual(s.ev('fake.minimapPin.alpha'), 0)                                # another addon's pin faded
        self.assertTrue(s.pyev("NS.ask('Gathering', 'debug')")['hud'])                    # HUD.shown was told
        self.assertIn('HUD on', s.pyev('fake.chat')[-1])

    def test_in_a_capital_it_goes_back_as_it_was(self):                                   # FARM-40, 40f, 40g, 40j
        s = self.s
        self.hud()
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(3)
        st = self.status()
        self.assertEqual((st['on'], st['why']), (False, 'in a major city'))
        self.assertTrue(s.ev('Minimap:GetParent() == UIParent'))
        self.assertEqual(s.ev('Minimap.mask'), 186178)                                    # his own round mask
        self.assertEqual(s.ev('fake.cvars.rotateMinimap'), '0')
        self.assertTrue(s.ev("fake.trackingOn('Flight Master')"))
        self.assertTrue(s.ev("fake.trackingOn('Innkeeper')"))
        self.assertEqual(s.ev('fake.minimapPin.alpha'), 1)
        self.assertEqual(s.ev('Minimap.w'), 140)
        self.assertIsNone(s.ev('ForeverSquireDB.modules.HUD.account.trackOff'))
        s.advance(0.5)
        self.assertEqual(s.ev('Minimap.zoom'), 2)                                         # settled back

    def hudSet(self, tab, key, value):
        self.s.run(f"for m in NS.each() do if m.name == 'HUD' then m.set('{tab}', '{key}', {str(value).lower()}) end end")
        self.s.frame(2)

    def test_a_tracking_switched_off_on_the_tab_is_off_while_it_shows_and_back_after(self):   # FARM-49 (11-30)
        s = self.s
        self.hudSet('leveling', 'track:Flight Master', False)
        self.hud()
        self.assertFalse(s.ev("fake.trackingOn('Flight Master')"))
        self.assertTrue(s.ev("fake.trackingOn('Innkeeper')"))
        self.hudSet('leveling', 'track:Flight Master', True)                              # his click while it shows
        self.assertTrue(s.ev("fake.trackingOn('Flight Master')"))
        self.hudSet('leveling', 'track:Flight Master', False)
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(3)
        self.assertTrue(s.ev("fake.trackingOn('Flight Master')"))                         # back as it was

    def test_a_tracking_off_on_his_minimap_but_on_in_the_tab_is_on_only_while_it_shows(self):  # FARM-49
        s = self.s
        s.run("table.insert(fake.tracking, {name = 'Mailbox', active = false})")
        self.hudSet('leveling', 'track:Mailbox', True)
        self.hud()
        self.assertTrue(s.ev("fake.trackingOn('Mailbox')"))
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(3)
        self.assertFalse(s.ev("fake.trackingOn('Mailbox')"))

    def test_the_farming_hud_is_in_use_while_he_farms(self):                              # FARM-49
        s = self.s
        self.assertEqual(self.status()['tab'], 'leveling')
        self.assertFalse(s.ev("NS.setting('Gathering', 'moneyNodes')"))
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.frame(3)
        self.assertEqual(self.status()['tab'], 'farming')
        self.assertTrue(s.ev("NS.setting('Gathering', 'moneyNodes')"))                    # Gathering follows the tab
        self.hud()
        self.assertFalse(s.ev("fake.trackingOn('Flight Master')"))                       # the Farming HUD's: off

    def test_find_treasure_stays_on_while_the_farming_hud_quiets_the_rest(self):         # FARM-44c
        s = self.s
        s.run("table.insert(fake.tracking, {name = 'Find Treasure', active = true})")
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.frame(3)
        self.hud()
        self.assertFalse(s.ev("fake.trackingOn('Flight Master')"))
        self.assertTrue(s.ev("fake.trackingOn('Find Treasure')"))

    def test_a_button_oneforall_takes_into_its_bar_clicks_again(self):                   # FARM-40m (12-16)
        # "when the hud is up and i left click the oneforall button, none of the slide out buttons work"
        s = self.s
        s.run("fake.btn = CreateFrame('Button', 'LibDBIcon10_Bagnon', Minimap); fake.btn:EnableMouse(true); "
              "fake.other = CreateFrame('Button', 'LibDBIcon10_Other', Minimap); fake.other:EnableMouse(true); "
              "fake.bar = CreateFrame('Frame', 'OneForAllMinimapCollectorBar', UIParent); fake.bar:Hide()")
        self.hud()
        self.assertEqual((s.ev('fake.btn.alpha'), s.ev('fake.btn.mouse')), (0, False))     # FARM-40a: put away
        # OneForAll's click: the button moved into its bar, its alpha set by OneForAll's own method, the bar shown
        s.run("fake.btn:SetParent(fake.bar); local real = fake.btn.SetAlpha; fake.btn.SetAlpha = function() end; "
              "real(fake.btn, 1); fake.bar:Show()")
        self.assertTrue(s.ev('fake.btn.mouse'))                                            # clicks at once
        self.assertEqual(s.ev('fake.other.mouse'), False)                                  # still on the minimap: away
        self.s.frame(2)
        self.hud()                                                                         # HUD off: all put back
        self.assertTrue(s.ev('fake.btn.mouse'))
        self.assertTrue(s.ev('fake.other.mouse'))
        self.assertEqual(s.pyev('NS.errors') or [], [])

    def test_each_addons_icons_answer_to_their_own_switch(self):                          # FARM-49 (11-30)
        s = self.s
        s.run("fake.addons = {'ShortestPathForever', 'RareScanner', 'ForeverFishing'}; "
              "C_AddOns.GetNumAddOns = function() return #fake.addons end; "
              "C_AddOns.GetAddOnInfo = function(i) return fake.addons[i] end; "
              "C_AddOns.IsAddOnLoaded = function(i) return type(i) == 'number' or (fake.loaded[i] and true or false) end; "
              "NS.game.hud.addonNames = nil; "
              "fake.spf = CreateFrame('Frame', 'ShortestPathForeverMinimapPins', Minimap); "
              "fake.fish = CreateFrame('Frame', 'ForeverFishingPools', Minimap)")
        self.hud()
        self.assertEqual(s.ev('fake.spf.alpha'), 1)                                       # on at first
        self.assertEqual(s.ev('fake.fish.alpha'), 0)                                      # a new one: off until he says
        src = s.pyev('ForeverSquireDB.modules.HUD.account.sources')
        self.assertIn('addon:ShortestPathForever:pins', src)
        self.assertIn('addon:ForeverFishing:pools', src)
        self.hudSet('leveling', 'addon:ForeverFishing:pools', True)
        self.assertEqual(s.ev('fake.fish.alpha'), 1)

    def test_shortest_paths_town_services_have_their_own_switch(self):                  # FARM-49h (11-30)
        # "we need to find what addon or option is settings thess town markers and turn them off so that our HUD options
        # acutally work": Shortest Path's minimap layer carries its world map's town services beside its boats
        s = self.s
        s.run("fake.addons = {'ShortestPathForever'}; "
              "C_AddOns.GetNumAddOns = function() return #fake.addons end; "
              "C_AddOns.GetAddOnInfo = function(i) return fake.addons[i] end; "
              "C_AddOns.IsAddOnLoaded = function(i) return type(i) == 'number' or (fake.loaded[i] and true or false) end; "
              "NS.game.hud.addonNames = nil; "
              "fake.spf = CreateFrame('Frame', 'ShortestPathForeverMinimapPins', Minimap); "
              "fake.vendor = CreateFrame('Frame', nil, fake.spf); fake.vendor.entry = {kind = 'service', service = {}}; "
              "fake.boat = CreateFrame('Frame', nil, fake.spf); fake.boat.entry = {kind = 'boat'}")
        self.hud()
        self.assertEqual(s.ev('fake.spf.alpha'), 1)                                       # boats, lifts and portals: on
        self.assertFalse(s.ev('fake.vendor:IsShown()'))                                   # its vendors: off at first
        self.assertTrue(s.ev('fake.boat:IsShown()'))
        s.run('fake.vendor:Show()')                                                       # its redraw shows it again
        self.assertFalse(s.ev('fake.vendor:IsShown()'))
        self.assertIn('addon:ShortestPathForever:services', s.pyev('ForeverSquireDB.modules.HUD.account.sources'))
        self.hudSet('leveling', 'addon:ShortestPathForever:services', True)
        self.assertTrue(s.ev('fake.vendor:IsShown()'))
        self.hudSet('leveling', 'addon:ShortestPathForever:services', False)
        self.assertFalse(s.ev('fake.vendor:IsShown()'))
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")  # the HUD goes: back as it was
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(3)
        self.assertTrue(s.ev('fake.vendor:IsShown()'))
        s.run('fake.vendor:Show()')
        self.assertTrue(s.ev('fake.vendor:IsShown()'))

    def test_the_blue_quest_area_is_hidden_while_it_shows(self):                          # FARM-49, 48a
        s = self.s
        s.run("fake.blue = {}; for _, fn in ipairs({'SetQuestBlobInsideAlpha', 'SetQuestBlobOutsideAlpha', "
              "'SetTaskBlobInsideAlpha', 'SetTaskBlobOutsideAlpha'}) do "
              "Minimap[fn] = function(self, a) fake.blue[fn] = a end end; NS.game.hud.blueOff = nil")   # (hidden at login since 11-30)
        self.hud()
        self.assertEqual(s.pyev('fake.blue'), {'SetQuestBlobInsideAlpha': 0, 'SetQuestBlobOutsideAlpha': 0,
                                               'SetTaskBlobInsideAlpha': 0, 'SetTaskBlobOutsideAlpha': 0})
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(3)
        self.assertEqual(s.ev('fake.blue.SetQuestBlobInsideAlpha'), 0)          # FARM-49e (11-30): gone on the corner minimap too

    def test_the_tab_can_keep_it_on_in_towns_and_cities(self):                       # FARM-49f (11-30)
        # "i like having the hud on in towns and city when i'm leveling or farming sometimes"
        s = self.s
        self.hud()
        s.run("fake.pos = {map = 1453, x = 0.5, y = 0.5}; fake.zone = 'Stormwind City'")
        s.fire('ZONE_CHANGED_NEW_AREA')
        s.frame(3)
        self.assertEqual((self.status()['on'], self.status()['why']), (False, 'in a major city'))
        self.hudSet('leveling', 'towns', True)
        self.assertTrue(self.status()['on'])
        self.assertTrue(s.ev('Minimap:GetParent() == ForeverSquireHud'))
        self.assertFalse(s.ev("NS.ask('HUD', 'value', 'towns', 'farming')"))             # each tab its own
        self.hudSet('leveling', 'towns', False)
        self.assertEqual(self.status()['why'], 'in a major city')

    def test_a_small_town_keeps_it(self):                                              # FARM-40h (12-05)
        # "no hud in major cities are only Stormwind, darnassus, and ironforge": Goldshire's mailbox, the HUD stays
        s = self.s
        self.hud()
        s.run("fake.pos = {map = 1429, x = 0.4234, y = 0.6533}; fake.zone = 'Elwynn Forest'; fake.subzone = 'Goldshire'")
        s.run("NS.bus.publish('World.places')")
        s.fire('ZONE_CHANGED')
        s.frame(3)
        self.assertTrue(self.status()['on'], self.status())
        self.assertTrue(s.ev('Minimap:GetParent() == ForeverSquireHud'))

    def test_errand_stops_are_marks_on_the_rim_with_their_yards(self):                # FARM-49g (11-30)
        # "make the icons visible from far away for the blue stuff, make them solid"
        s = self.s
        s.run("NS.needs.raise('Mail', 'send', {words = 'Mail 6 things to Corwin Idlewood', urgency = 'now', "
              "place = {map = 1429, x = 30, y = 30, name = 'Mailbox'}})")
        s.frame(3)
        marks = s.pyev("(NS.ask('Wayfinding', 'hudMarks'))") or []
        m = next(m for m in marks if m['id'].startswith('errand:'))
        self.assertTrue(m['rim'] and m['yards'])
        self.assertEqual((m['shape'], m['layer']), ('marker', 'errands'))
        self.hudSet('leveling', 'errands', False)                                      # its switch
        self.hud()
        self.assertFalse(any(str(x).startswith('errand') for x in (s.pyev(
            "(function() local o = {} for _, f in ipairs(fake.frames) do if f.mark and f.shown then o[#o+1] = f.mark.id end end return o end)()") or [])))

    def test_a_ghost_has_it_with_its_arc_on_the_corpse(self):                     # FARM-40l (12-03)
        # "no hud to show me where my dead body is"
        s = self.s
        self.hud()
        s.run('fake.me.dead = true; fake.corpse = {0.40, 0.65}')
        s.fire('PLAYER_DEAD')
        s.frame(2)
        self.assertEqual(self.status()['why'], 'dead')                     # lying dead: it waits
        s.run('fake.me.ghost = true')
        s.fire('PLAYER_ALIVE')                                             # released
        s.frame(2)
        st = self.status()
        self.assertEqual((st['on'], st.get('quest')), (True, 'Your corpse'))
        s.run('fake.me.dead = false; fake.me.ghost = false; fake.corpse = nil')
        s.fire('PLAYER_UNGHOST')
        s.frame(2)
        self.assertNotEqual(self.status().get('quest'), 'Your corpse')

    def test_on_a_taxi_it_waits(self):
        s = self.s
        self.hud()
        s.run('fake.onTaxi = true')
        s.fire('PLAYER_CONTROL_LOST')
        self.assertEqual(self.status()['why'], 'on a taxi')


class CarriedTests(HudBase):
    def setUp(self):
        self.s = self.make(plugs=['QuestieData', 'FarmData', 'GatherData', 'GuideData', 'TaxiData', 'ItemList'], ui=True)
        self.s.run("ForeverSquireDB = {imported = {HUD = {hud = {default = 'on', char = {['Someone Else-Realm'] = false}}}}}")
        self.s.run(self.where + '; fake.skillLines = ' + self.skills)
        self.s.login()
        self.s.advance(4)
        self.s.frame(3)

    def test_a_copy_that_had_the_hud_keeps_it(self):                                      # FARM-40d
        self.assertTrue(self.status()['on'])
        self.assertTrue(self.s.ev("NS.ask('HUD', 'debug').switchedOn"))


class InventoryTests(HudBase):
    def test_the_debug_names_each_tracking_and_each_minimap_thing_by_its_addon(self):    # FARM-48, 48a (11-30)
        # "i want to know exactly what addon is putting what on our HUD and how can we control it"
        self.s.run("C_Minimap.IsInsideQuestBlob = function(id) return id == 783 end; "
                   "Minimap.SetQuestBlobInsideAlpha = function() end")
        self.s.run("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, objs = {}}, "
                   "{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {}}}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        d = self.s.pyev("(NS.ask('HUD', 'debug'))")
        self.assertIn('Flight Master (on)', d['inventory']['tracking'])
        self.assertIn('Find Herbs (off)', d['inventory']['tracking'])
        self.assertTrue(any(p.startswith('frame SomeAddonMinimapButton: 1') for p in d['inventory']['pins']), d['inventory'])
        self.assertIn('783=true', d['questArea']['inside'])
        self.assertIn('7=false', d['questArea']['inside'])
        self.assertEqual(d['questArea']['calls'], ['SetQuestBlobInsideAlpha'])


class DrawTests(HudBase):
    def setUp(self):
        super().setUp()
        self.s.run("NS.setSetting('Gathering', 'skillUps', false); fake.tracking[1].active = true")
        self.s.fire('MINIMAP_UPDATE_TRACKING')
        self.hud()

    def shown_marks(self):
        return self.s.pyev("(function() local out = {} for _, f in ipairs(fake.frames) do "
                           "if f.parent == Minimap and f.mark and f.shown then out[#out + 1] = f.mark.shape end end "
                           "return out end)()") or []

    def test_the_next_spot_is_on_the_rim_and_it_follows_him_only_while_he_moves(self):   # FARM-42i, the decision
        s = self.s
        self.assertIn('marker', self.shown_marks())
        self.assertFalse(s.ev('NS.game.frameRunning()'))                                  # standing still: nothing runs
        s.fire('PLAYER_STARTED_MOVING')
        self.assertTrue(s.ev('NS.game.frameRunning()'))
        s.run('fake.pos.y = 0.73')
        s.frame(3)
        s.fire('PLAYER_STOPPED_MOVING')
        s.frame(3)
        self.assertFalse(s.ev('NS.game.frameRunning()'))
        self.assertEqual(s.ev('fake.onUpdateCount()'), 0)

    def test_in_a_cave_the_next_spot_stays_in_the_cave(self):                          # FARM-53 (11-29)
        g = "(function() for m in NS.each() do if m.name == 'Gathering' then return m end end end)()"
        self.s.run(f"GG = {g}; local a = GG.saved and GG:saved() or ForeverSquireDB.modules.Gathering.account; "
                   "a.caves = {[1429] = {['17:0'] = true}}")                       # he walked indoors around (260, 0)
        spots = ("{{id = 'out', wx = 200, wy = 0, node = 'Copper Vein'}, {id = 'cave', wx = 260, wy = 5, node = 'Copper Vein'}}")
        pick = f"(GG.pickTarget({{map = 1429, wx = 0, wy = 0}}, {spots}, 1000000 + %d).id)"
        self.s.run('fake.indoors = true')
        self.assertEqual(self.s.ev(pick % 1), 'cave')                               # inside: the cave's own spot
        self.s.run('fake.indoors = false')
        self.assertEqual(self.s.ev(pick % 10), 'out')                               # outside: the one out here

    def test_north_rides_the_rim_as_he_turns(self):                                       # FARM-47b
        s = self.s
        s.run('fake.facing = math.pi / 2')                                               # facing west: north is to his right
        s.fire('PLAYER_STARTED_TURNING')
        s.frame(2)
        s.fire('PLAYER_STOPPED_TURNING')
        s.frame(3)
        tick = (s.ev('ForeverSquireHudNorth.regions[1].point[4]'), s.ev('ForeverSquireHudNorth.regions[1].point[5]'))
        self.assertEqual((tick[0], round(tick[1])), (0, 219))                             # the tick stays at the top
        self.assertGreater(s.ev('ForeverSquireHudNorth.regions[2].point[4]'), 230)
        self.assertAlmostEqual(s.ev('ForeverSquireHudNorth.regions[2].rotation'), -math.pi / 2)


RING_STUB = '''
local _, FS = ...
local M = FS.module('Ring stub', {})
M:answer('hudMarks', function(view)
    local h = FS.game.position()
    if not (view and view.hud and h and h.wx) then return {} end
    return {{id = 'ring', wx = h.wx + 20, wy = h.wy, shape = 'ring', color = {0.3, 0.75, 1, 1}, size = 16}}
end)
'''


class RingDrawTests(HudBase):
    def drawn(self, shape):
        return self.s.pyev("(function() local out = {} for _, f in ipairs(fake.frames) do "
                           f"if f.parent == Minimap and f.mark and f.shown and f.mark.shape == '{shape}' then "
                           "local e = f.edges and f.edges[1] or f.bar; out[#out + 1] = {n = f.edges and #f.edges, "
                           "kind = e.kind, col = e.colorTexture, want = f.mark.color, "
                           "from = e.from ~= nil and e.to ~= nil, h = e.height} end end return out end)()") or []

    # FARM-59d (12-06): the skill-up and treasure marks are an underline in their colour
    def test_a_skill_up_is_underlined_in_its_colour(self):
        s = self.s
        self.hud()
        s.advance(1)
        s.frame(5)
        lines = self.drawn('underline')
        self.assertTrue(lines)
        for r in lines:
            self.assertEqual(r['col'], r['want'])
            self.assertEqual(r['col'], [0.3, 0.75, 1, 1])                                 # blue: ore

    # FARM-59: a ring mark (the bingo ring) is a hollow circle in its own colour (was a gold square whatever it said)
    def test_a_ring_is_a_circle_of_lines_in_the_marks_colour(self):
        s = self.s
        s.module(RING_STUB, name='Ring stub')
        self.hud()
        s.run("NS.bus.publish('Ring stub.hudMarks')")
        s.advance(1)
        s.frame(5)
        rings = self.drawn('ring')
        self.assertTrue(rings)
        for r in rings:
            self.assertEqual((r['n'], r['kind']), (12, 'Line'))
            self.assertEqual(r['col'], r['want'])
            self.assertTrue(r['from'])                                                    # laid out round its middle


class LayerAskTests(HudBase):
    """OTHER-11o (12-02, "continue on"): on a step only the layers that follow where he stands are asked again (Gathering's
    spots); the errands' stops when Wayfinding says they changed."""
    def setUp(self):
        super().setUp()
        self.s.run("NS.setSetting('Gathering', 'skillUps', false); fake.tracking[1].active = true")
        self.s.fire('MINIMAP_UPDATE_TRACKING')
        self.hud()
    def test_a_step_asks_only_the_layers_that_follow_him(self):
        s = self.s
        s.run("""ASKED = {}
            local orig = NS.ask
            NS.ask = function(m, a, ...) if a == 'hudMarks' then ASKED[m] = (ASKED[m] or 0) + 1 end return orig(m, a, ...) end""")
        s.fire('PLAYER_STARTED_MOVING')
        for _ in range(4):
            s.run('fake.pos.y = fake.pos.y + 0.002')
            s.advance(0.6)
        asked = s.pyev('ASKED') or {}
        self.assertGreater(asked.get('Gathering', 0), 0)
        self.assertEqual(asked.get('Wayfinding', 0), 0)
        s.run("NS.bus.publish('Wayfinding.hudMarks')")
        s.frame(2)
        self.assertGreater((s.pyev('ASKED') or {}).get('Wayfinding', 0), 0)


    def test_a_layer_that_says_it_changed_is_the_only_one_asked_again(self):          # OTHER-11aj (12-08)
        # Loch Modan: each new To do list made the errands' layer announce and every layer was asked again (8-75 ms)
        s = self.s
        s.run("""ASKED = {}
            local orig = NS.ask
            NS.ask = function(m, a, ...) if a == 'hudMarks' then ASKED[m] = (ASKED[m] or 0) + 1 end return orig(m, a, ...) end""")
        s.run("NS.bus.publish('Wayfinding.hudMarks')")
        s.frame(2)
        asked = s.pyev('ASKED') or {}
        self.assertGreater(asked.get('Wayfinding', 0), 0)
        self.assertEqual(asked.get('Gathering', 0), 0)
        s.run('ASKED = {}')
        s.run("NS.bus.publish('Gathering.hudMarks')")
        s.frame(2)
        asked = s.pyev('ASKED') or {}
        self.assertGreater(asked.get('Gathering', 0), 0)
        self.assertEqual(asked.get('Wayfinding', 0), 0)

    def test_a_new_list_with_the_same_errand_stops_says_nothing(self):               # OTHER-11aj (12-08)
        s = self.s
        s.run("SAID = 0; local pub = NS.bus.publish; NS.bus.publish = function(e, ...) "
              "if e == 'Wayfinding.hudMarks' then SAID = SAID + 1 end return pub(e, ...) end")
        s.run("NS.bus.publish('Director.list', NS.ask('Director', 'list') or {})")
        s.run("NS.bus.publish('Director.list', NS.ask('Director', 'list') or {})")
        s.frame(2)
        self.assertLessEqual(s.ev('SAID'), 1)                                          # the first look may be new

class MenuTests(HudBase):
    def rows(self):
        return self.s.pyev("(function() local out = {} for _, r in ipairs(ForeverSquireHudMenu.children) do "
                           "if r.entry and r.shown then out[#out + 1] = r.entry.key end end return out end)()") or []

    def test_every_thing_is_a_row_with_its_own_switch(self):                              # FARM-49 (11-30)
        s = self.s
        self.hud('menu')
        self.assertTrue(s.ev('ForeverSquireHudMenu:IsShown()'))
        rows = self.rows()
        for key in ('arc', 'objective', 'blue', 'track:Flight Master', 'track:Innkeeper', 'g:moneyNodes', 'g:oreHud',
                    'track:Find Minerals', 'track:Account Completed Quests'):
            self.assertIn(key, rows)
        self.assertNotIn('g:herbHud', rows)                                               # he mines, no herbs
        self.assertIn('g:oreRings', rows)                                                 # FARM-59b
        self.assertNotIn('g:herbRings', rows)
        self.assertNotIn('g:treasureHud', rows)                                           # no Find Treasure
        # FARM-59c (12-06): the dark spots, rings and corner minimap rows are a section of their own
        for tab in ('leveling', 'farming'):
            secs = s.pyev("(function() local H; for m in NS.each() do if m.name == 'HUD' then H = m end end; local out = {} "
                          f"for _, col in ipairs(H.menuSections('{tab}')) do for _, sec in ipairs(col) do local keys = {{}} "
                          "for _, r in ipairs(sec.rows) do keys[#keys + 1] = r.key end; out[sec.title] = keys end end "
                          "return out end)()")
            self.assertEqual(secs['Ore, herbs and treasure'], ['g:oreHud', 'g:oreRings', 'g:oreMap'])
            gathering = secs['Gathering on the way' if tab == 'leveling' else 'Gathering']
            self.assertFalse([k for k in gathering if k in ('g:oreHud', 'g:oreRings', 'g:oreMap')])
        i = s.ev("(function() for i, r in ipairs(ForeverSquireHudMenu.children) do "
                 "if r.entry and r.entry.key == 'g:moneyNodes' then return i end end end)()")
        s.run(f'fake.click(ForeverSquireHudMenu.children[{i}].switch)')
        s.frame(2)
        self.assertTrue(s.ev("NS.setting('Gathering', 'moneyNodes')"))                    # the Leveling HUD's, in use
        self.assertTrue(s.ev("NS.ask('HUD', 'value', 'g:moneyNodes', 'leveling')"))
        self.assertFalse(s.ev("NS.ask('HUD', 'value', 'track:Flight Master', 'farming')"))

    def test_a_click_on_the_other_tab_only_looks(self):                                   # FARM-49
        s = self.s
        self.hud('menu')
        s.run("for _, b in ipairs(ForeverSquireHudMenu.children) do if b.tab == 'farming' then fake.click(b) end end")
        self.assertEqual(self.status()['tab'], 'leveling')
        i = s.ev("(function() for i, r in ipairs(ForeverSquireHudMenu.children) do "
                 "if r.entry and r.entry.key == 'track:Innkeeper' then return i end end end)()")
        s.run(f'fake.click(ForeverSquireHudMenu.children[{i}].switch)')
        self.assertTrue(s.ev("NS.ask('HUD', 'value', 'track:Innkeeper', 'farming')"))
        self.assertTrue(s.ev("NS.ask('HUD', 'value', 'track:Innkeeper', 'leveling')"))


class QuestArcTests(HudBase):
    def arc(self, here, pts):
        return self.s.pyev("(function() for m in NS.each() do if m.name == 'HUD' then return m.questArc(%s, %s) end end end)()"
                           % (here, pts))

    def test_one_npc_far_off_is_a_short_arc_toward_it(self):                           # UI-56d (12-02)
        # "when it says to turn in i have no indication of where that turn in is": a turn-in's NPC 300 yd due east
        a = self.arc("{wx = 0, wy = 0}", "{{wx = 0, wy = -300, n = 1}}")
        self.assertFalse(a['inside'])
        self.assertAlmostEqual(a['yards'], 300, delta=1)
        self.assertAlmostEqual(math.degrees((a['from'] + a['to']) / 2), 90, delta=2)       # east
        self.assertTrue(self.arc("{wx = 0, wy = 0}", "{{wx = 0, wy = -40, n = 1}}")['inside'])

    def test_outside_the_arc_holds_the_area_and_inside_the_rim_is_lit(self):              # FARM-49 (look A)
        # spots 200 yd to the north-east (wx is north, wy is west: east is a smaller wy)
        pts = "{{wx = 141, wy = -141, n = 10}, {wx = 160, wy = -100, n = 2}, {wx = 100, wy = -160, n = 1}}"
        a = self.arc("{wx = 0, wy = 0}", pts)
        self.assertFalse(a['inside'])
        self.assertAlmostEqual(a['yards'], 188.4, delta=1)
        mid = (a['from'] + a['to']) / 2
        self.assertAlmostEqual(math.degrees(mid), 45, delta=3)                            # north-east
        self.assertGreaterEqual(math.degrees(a['to'] - a['from']), 14)
        a = self.arc("{wx = 130, wy = -130}", pts)                                        # among them
        self.assertTrue(a['inside'])

    def test_a_spot_on_another_continent_is_no_area(self):
        self.assertIsNone(self.arc("{wx = 0, wy = 0, continent = 0}", "{{wx = 10, wy = 10, c = 1}}"))


class BoardTests(HudBase):
    def test_the_board_lists_the_spots_and_a_click_picks_one(self):                       # MONEY-29, FARM-13
        s = self.s
        s.run("SlashCmdList['FOREVERSQUIRE_FSMONEY']('')")
        self.assertTrue(s.ev('ForeverSquireMoneyBoard:IsShown()'))
        rows = s.pyev("NS.ask('Money board', 'rows')")
        self.assertEqual(rows[0]['head'], 'For gold, best first')
        self.assertIn('(estimate)', rows[1]['sub'])
        button = s.ev("(function() for i, b in ipairs(ForeverSquireMoneyBoard.children) do "
                      "if b.entry and b.entry.pick then return i end end end)()")
        s.run(f'fake.click(ForeverSquireMoneyBoard.children[{button}])')
        self.assertEqual(s.pyev("NS.ask('Farming', 'pick')")['key'], rows[1]['pick'][1])

    def test_the_farm_rows_press_opens_it(self):
        s = self.s
        s.run("NS.bus.publish('Companion.mode', 'Farming')")
        s.run("NS.bus.publish('Director.pressed', 'Farming', 'board')")
        self.assertTrue(s.ev('ForeverSquireMoneyBoard:IsShown()'))


if __name__ == '__main__':
    unittest.main()
