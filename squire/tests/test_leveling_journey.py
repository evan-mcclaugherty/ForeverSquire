"""Leveling's journey rules of 11-29 in the game (squire/spec/leveling.md): background rows (QUEST-27, JOURNEY-01a), the
sweep and the tracked quest (QUEST-20a, 20b), travel and dungeon steps (JOURNEY-01), the items the journey's quests
need (QUEST-01a), profession quests wanted (QUEST-14a), quests whose kills pay nothing let go (QUEST-28a), the plan log
(JOURNEY-01b), the flight map's prices (JOURNEY-13), the rested pool a kill spent (QUEST-12c) and the logout guard
(QUEST-12e)."""
import unittest

from harness import SquireCase

PLUGS = ['QuestieData', 'GuideData', 'TaxiData', 'DungeonData']
ME = 'Corwin Sparkwright-CAMWOW US2 Realm 3 PvE'

JOURNEY = """
NS.journeys = {['%s'] = {stamp = 21, made = 100, from = {level = 2, xp = 100}, to = 4, visits = {
  {map = 1429, zone = 'Elwynn Forest', lvlIn = 2, lvlOut = 3, mins = 30, steps = {
    {kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 20, lvl = 2},
    {kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', okind = 'monster', bg = true, mobName = 'Kobold Vermin', map = 1429, x = 50, y = 36.8, t = 400, lvl = 2},
    {kind = 'turn', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 500, lvl = 3},
    {kind = 'pick', q = 47, title = 'Gold Dust Exchange', who = 'Remy Two Times', npc = 241, map = 1429, x = 42.1, y = 67.3, t = 900, lvl = 3, elite = true},
  }},
  {map = 1436, zone = 'Westfall', lvlIn = 3, lvlOut = 4, mins = 40, steps = {
    {kind = 'travel', how = 'flight', title = 'Travel to Westfall', to = 'Westfall', toMap = 1436, node = 'Stormwind, Elwynn', dest = 'Sentinel Hill, Westfall', who = 'Dungar Longdrink', npc = 352, map = 1453, x = 66.3, y = 62.1, t = 0, lvl = 3, secs = 200},
    {kind = 'pick', q = 214, title = 'Red Silk Bandanas', who = 'Scout Riell', npc = 820, dungeon = 'The Deadmines', map = 1436, x = 56.6, y = 47.1, t = 600, lvl = 4},
  }},
}}}
""" % ME

LOG_7 = ("fake.questLog = {{header = true, title = 'Elwynn Forest'}, {id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
         "{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {{type = 'monster', text = 'Kobold Vermin slain: 0/10', "
         "numRequired = 10, numFulfilled = 0, finished = false}}}}")


def squire_route():
    """The game's route rules number (Leveling.lua L.ROUTE), the app's ROUTE_RULES (JOURNEY-10e)."""
    import re
    from harness import ADDON
    return int(re.search(r'\nL\.ROUTE = (\d+)\n', (ADDON / 'Modes' / 'Leveling.lua').read_text(encoding='utf-8')).group(1))


class Base(SquireCase):
    def setUp(self):
        self.s = self.make(plugs=PLUGS, ui=True)
        self.s.run('fake.me.level = 2; fake.me.xp = 100; fake.me.xpMax = 400')
        self.s.run('fake.pos = {map = 1429, x = 0.4892, y = 0.4170}')
        self.s.run(JOURNEY)
        self.s.run("fake.npc(197, 'Marshal McBride')")
        self.setup_more()
        self.s.login()
        self.s.advance(4)
        self.s.frame(2)

    def setup_more(self):
        pass

    def log(self, code):
        self.s.run(code)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)

    def mode(self):
        self.s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        self.s.frame(3)

    def rows(self):
        return self.s.pyev("(NS.ask('Director', 'list'))") or []

    def leveling(self):
        return [r for r in self.rows() if r['owner'] == 'Leveling']


class BackgroundTests(Base):
    def test_another_maps_background_objective_is_not_on_your_way(self):
        # UI-67e (12-07: "'on your way' says stuff in westfall?"): Kobold Vermin's step is on Elwynn's map
        self.log(LOG_7)
        self.mode()
        self.assertIn('Kobold Vermin 0/10', [r['words'] for r in self.leveling() if r.get('section') == 'way'])
        self.s.run('fake.pos = {map = 1453, x = 0.6929, y = 0.7023}')            # Stormwind City
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(3)
        self.s.frame(3)
        rows = self.leveling()
        self.assertEqual([r['words'] for r in rows if r.get('section') == 'way'], [])
        step = [r for r in rows if 'Kobold Vermin 0/10' in r['words']]                # still the plan's step, greyed
        self.assertEqual(len(step), 1, [r['words'] for r in rows])
        self.assertTrue(step[0]['wait'])
        self.assertIsNone(step[0].get('place'))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_background_objective_is_greyed_on_your_way_until_its_step_then_leads_and_sweeps(self):
        self.log(LOG_7)
        self.mode()
        rows = self.leveling()
        self.assertEqual(rows[0]['words'], 'Turn in [1] A Threat Within · Marshal McBride')
        way = rows[1]
        # UI-67b (12-02, "make it clear what i'm supposed to kill on my way"): its count and quest, in its own section
        # UI-67c (12-05: "just put like the name of what to kill and the number of what me and lenna have killed. don't
        # need to see the quest level or name"): the long words are the hover
        self.assertEqual(way['words'], 'Kobold Vermin 0/10')
        self.assertIn('Kill Kobold Vermin 0/10 · [2] Kobold Camp Cleanup', way['why'])
        self.assertEqual(way['section'], 'way')
        self.assertTrue(way['wait'])
        self.assertIsNone(way.get('place'))                            # no arrow, no mark of ours (QUEST-27)
        self.assertEqual(self.s.ev("ForeverSquireTodoButton.label:GetText()"), rows[0]['words'])    # never the To do's
        heads = self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                            'if c:IsShown() and c.words and c.words.GetText then out[#out + 1] = c.words:GetText() end end '
                            'return out end)()') or []
        self.assertIn('ON YOUR WAY', heads)
        texts = self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                            'if c:IsShown() and c.rowId and c.row and c.row.section == "way" then out[#out + 1] = '
                            'c.text:GetText() end end return out end)()') or []
        self.assertEqual(texts, ['Kobold Vermin 0/10'])
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(LOG_7.replace("{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, ", ''))
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Kobold Vermin 0/10 · [2] Kobold Camp Cleanup')
        self.assertFalse(top.get('wait'))
        first = top['place']
        self.assertEqual(first['map'], 1429)
        # QUEST-20b: within 40 yd of that spot it counts as reached and the next nearest leads
        self.s.run('fake.pos = {map = 1429, x = %f, y = %f}' % (first['x'] / 100, first['y'] / 100))
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)
        second = self.leveling()[0]['place']
        self.assertNotEqual((second['x'], second['y']), (first['x'], first['y']))

    def test_no_quest_is_ever_made_the_games_tracked_one(self):                      # QUEST-20a retired (11-30)
        self.log(LOG_7)
        self.mode()
        self.assertIsNone(self.s.ev('fake.trackedQuest'))             # a turn-in leads: nothing of ours tracked
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.log(LOG_7.replace("{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, ", ''))
        self.s.advance(2)                                          # UI-42d: the way stays a moment at a stop just done
        self.s.frame(3)
        self.assertIsNone(self.s.ev('fake.trackedQuest'))             # QUEST-20a retired (11-30): never tracked by us
        self.log(LOG_7.replace("{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, ", '')
                 .replace("0/10', numRequired = 10, numFulfilled = 0, finished = false", "10/10', numRequired = 10, numFulfilled = 10, finished = true"))
        self.s.advance(2)
        self.s.frame(3)
        self.assertIsNone(self.s.ev('fake.trackedQuest'))             # now its turn-in leads


GILLS = """
NS.journeys = {['%s'] = {stamp = 22, made = 100, from = {level = %d, xp = 100}, to = %d, visits = {
  {map = 1436, zone = 'Westfall', lvlIn = %d, lvlOut = %d, mins = 30, steps = {
    {kind = 'obj', q = 92744, title = 'Murloc Gills', what = 'Longshore Murloc Gill', okind = 'item', mobName = 'Murloc Raider', map = 1436, x = 54.1, y = 9.7, t = 400, lvl = %d},
    {kind = 'turn', q = 92744, title = 'Murloc Gills', who = 'Alba Fairmoon', npc = 253092, map = 1436, x = 52.48, y = 52.97, t = 600, lvl = %d},
  }},
}}}
"""
LOG_GILLS = ("fake.questLog = {{header = true, title = 'Westfall'}, {id = 92744, title = 'Murloc Gills', level = 12, objs = "
             "{{type = 'item', text = 'Longshore Murloc Gill: 0/8', numRequired = 8, numFulfilled = 0, finished = false}}}}")


class FitTests(Base):                                                                 # QUEST-20c (12-04)
    LEVEL = 13

    def setup_more(self):
        lv = self.LEVEL
        self.s.run('fake.me.level = %d; fake.me.xpMax = 9000' % lv)
        self.s.run('fake.pos = {map = 1436, x = 0.283, y = 0.459}')             # Thumpwell at the Gold Coast Quarry
        self.s.run(GILLS % (ME, lv, lv + 2, lv, lv + 1, lv, lv))
        self.s.run("fake.npc(253092, 'Alba Fairmoon')")

    def spots_of(self, names):
        spots = self.s.pyev("(function() for _, o in ipairs(NS.ask('Quest data', 'objectives', 92744) or {}) do "
                            "if o.name == 'Longshore Murloc Gill' then return o.spots end end end)()") or []
        return {(round(p['x'], 2), round(p['y'], 2)) for p in spots if p['map'] == 1436 and p.get('name') in names}

    def lead(self):
        self.log(LOG_GILLS)
        self.mode()
        top = self.leveling()[0]
        self.assertTrue(top['words'].startswith('Longshore Murloc Gill'), top['words'])
        return (round(top['place']['x'], 2), round(top['place']['y'], 2))

    # "you have me on the coast killing murlocs that are about 4-5 levels above me": at 13 the Hunters (16-17) and
    # Warriors (15-16) by the quarry never lead; the murlocs at most a level over him do
    def test_only_the_mobs_at_most_a_level_over_him_lead(self):
        fit = self.spots_of({'Murloc Raider', 'Murloc Coastrunner', 'Murloc Minor Oracle'})
        self.assertIn(self.lead(), fit)


class FitHighTests(FitTests):
    LEVEL = 18

    def test_only_the_mobs_at_most_a_level_over_him_lead(self):                      # at 18 they all fit: the nearest
        self.assertIn(self.lead(), self.spots_of({'Murloc Hunter', 'Murloc Warrior'}))


SAUSAGES = """
NS.journeys = {['%s'] = {stamp = 22, made = 100, from = {level = 12, xp = 100}, to = 14, visits = {
  {map = 1432, zone = 'Loch Modan', lvlIn = 12, lvlOut = 13, mins = 30, steps = {
    {kind = 'obj', q = 418, title = 'Thelsamar Blood Sausages', what = 'Spider Ichor', okind = 'item', map = 1432, x = 35.0, y = 53.5, t = 400, lvl = 12},
    {kind = 'turn', q = 418, title = 'Thelsamar Blood Sausages', who = 'Vidra Hearthstove', npc = 1963, map = 1432, x = 34.83, y = 49.28, t = 600, lvl = 12},
  }},
}}}
"""
LOG_SAUSAGES = ("fake.questLog = {{header = true, title = 'Loch Modan'}, {id = 418, title = 'Thelsamar Blood Sausages', level = 11, "
                "objs = {{type = 'item', text = 'Spider Ichor: 0/3', numRequired = 3, numFulfilled = 0, finished = false}}}}")


class AreaTests(Base):                                                                # QUEST-20d (12-07)
    def setup_more(self):
        self.s.run('fake.me.level = 12; fake.me.xpMax = 9000')
        self.s.run('fake.pos = {map = 1432, x = 0.314, y = 0.380}')             # among the western hills' Forest Lurkers
        self.s.run(SAUSAGES % ME)
        self.s.run("fake.npc(1963, 'Vidra Hearthstove')")

    def lead(self):
        top = self.leveling()[0]
        self.assertTrue(top['words'].startswith('Spider Ichor'), top['words'])
        return top['place']

    # "don't you have access to the atual quest mobs location ? i'm in the biggest zone of the quest blue area and you keep
    # telling me to go to an area where there are little to no spiders": the sweep stays in the hills he stands in
    def test_the_sweep_stays_in_the_area_he_stands_in(self):
        self.log(LOG_SAUSAGES)
        self.mode()
        seen = []
        for _ in range(8):
            p = self.lead()
            self.assertEqual(p['map'], 1432)
            self.assertNotEqual((round(p['x'], 1), round(p['y'], 1)), (35.0, 53.5))       # the plan's square of two: never
            self.assertTrue(24 <= p['x'] <= 40 and 15 <= p['y'] <= 60, p)                  # the western hills, never the south
            seen.append((p['x'], p['y']))
            self.s.run('fake.pos = {map = 1432, x = %f, y = %f}' % (p['x'] / 100, p['y'] / 100))
            self.s.fire('ZONE_CHANGED')
            self.s.frame(3)
        self.assertGreater(len(set(seen)), 4)                                             # it sweeps the area's spots
        first = seen[0]
        self.assertLess(abs(first[0] - 31.4) + abs(first[1] - 38.0), 8, first)            # the nearest of them first


OOZE = """
NS.journeys = {['%s'] = {stamp = 23, made = 100, from = {level = 25, xp = 100}, to = 27, visits = {
  {map = 1437, zone = 'Wetlands', lvlIn = 25, lvlOut = 26, mins = 30, steps = {
    {kind = 'obj', q = 470, title = 'Digging Through the Ooze', what = "Sida's Bag", okind = 'item', bg = true, map = 1437, x = 43.3, y = 27.0, t = 400, lvl = 25},
    {kind = 'turn', q = 470, title = 'Digging Through the Ooze', who = 'Sida', npc = 2111, map = 1437, x = 11.8, y = 57.99, t = 900, lvl = 26},
  }},
}}}
"""
LOG_OOZE = ("fake.questLog = {{header = true, title = 'Wetlands'}, {id = 470, title = 'Digging Through the Ooze', level = 24, "
            "objs = {{type = 'item', text = \"Sida's Bag: 0/1\", numRequired = 1, numFulfilled = 0, finished = false}}}}")


class GameAreaTests(Base):                                                            # QUEST-20e (12-14)
    def setup_more(self):
        self.s.run('fake.me.level = 25; fake.me.xpMax = 90000')
        self.s.run('fake.maps[1437] = {0, -4904, -4525, -2148, -390}')               # Wetlands' box, as Shortest Path keeps it
        self.s.run('fake.pos = {map = 1437, x = 0.691, y = 0.375}')               # Raptor Ridge, among lone wandering oozes
        self.s.run(OOZE % ME)
        self.s.run("fake.npc(2111, 'Sida')")

    def lead(self):
        top = self.leveling()[0]
        self.assertTrue(top['words'].startswith("Sida's Bag"), top['words'])
        return top['place']

    def at_the_tomb(self, p):
        self.assertEqual(p['map'], 1437)
        self.assertTrue(42 <= p['x'] <= 49 and 23 <= p['y'] <= 30, p)                  # Ironbeard's Tomb, never the east

    # "Sida's Bag is no where near where you are having me go, look at the map. why is this": a lone Monstrous Ooze 168 yd
    # off led while the game's area for the quest is Ironbeard's Tomb
    def test_the_games_own_area_for_the_quest_leads(self):
        self.s.run("C_QuestLog.GetQuestsOnMap = function(m) if m == 1437 then return {{questID = 470, x = 0.455, y = 0.262}} end "
                   "return {} end")
        self.log(LOG_OOZE)
        self.mode()
        self.at_the_tomb(self.lead())
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_chain_of_lone_wanderers_is_no_camp(self):
        # no marker from the game: the camp of 34 spawns still outweighs wanderers strung out 600 yd, 8 at most together
        self.log(LOG_OOZE)
        self.mode()
        self.at_the_tomb(self.lead())

    def test_the_marker_holds_the_sweep_even_beside_wanderers(self):
        # standing among the eastern oozes' busiest few: without the game's marker the walk would keep him there
        self.s.run("C_QuestLog.GetQuestsOnMap = function(m) if m == 1437 then return {{questID = 470, x = 0.455, y = 0.262}} end "
                   "return {} end")
        self.s.run('fake.pos = {map = 1437, x = 0.650, y = 0.461}')
        self.log(LOG_OOZE)
        self.mode()
        self.at_the_tomb(self.lead())


PIN_TOMB = ("C_QuestLog.GetQuestsOnMap = function(m) if m == 1437 then return {{questID = 470, x = 0.455, y = 0.262}} end "
            "return {} end")


class NextAreaTests(GameAreaTests):                                                  # QUEST-20f (12-18)
    """"you have me going to a very small area out of many to kill the basilisks. there aren't many here. i need a way to
    say like, "Try next mob area"": the objective row's right-click moves the sweep to the next area, the game's marker
    too; every area tried, the first again."""
    test_the_games_own_area_for_the_quest_leads = None
    test_a_chain_of_lone_wanderers_is_no_camp = None
    test_the_marker_holds_the_sweep_even_beside_wanderers = None

    def menu(self, key):
        return self.s.pyev("NS.ask('Leveling', 'rowMenu', {owner = 'Leveling', key = '%s'})" % key)

    def pick(self, key):
        self.s.run("NS.bus.publish('Companion.rowMenuPick', 'Leveling', 'Leveling', '%s', 'nextArea')" % key)
        self.s.frame(2)
        return self.s.pyev('fake.chat')[-1]

    def tomb(self, p):
        return 42 <= p['x'] <= 49 and 23 <= p['y'] <= 30

    def test_try_the_next_area_leaves_the_marked_one_and_comes_round_again(self):
        self.s.run(PIN_TOMB)
        self.log(LOG_OOZE)
        self.mode()
        top = self.leveling()[0]
        self.at_the_tomb(top['place'])
        menu = self.menu(top['key'])
        self.assertEqual([i['words'] for i in menu['items']], ['Try the next area'])
        said = self.pick(top['key'])
        self.assertIn("Sida's Bag: next area", said)
        self.assertIn('passed over for 60 minutes', said)
        p = self.lead()
        self.assertFalse(self.tomb(p), p)                                          # past the game's marker
        self.assertEqual(self.lead(), p)                                           # and it stays there
        seen = {(round(p['x'], 1), round(p['y'], 1))}
        for _ in range(40):
            said = self.pick(top['key'])
            p = self.lead()
            if 'every area tried' in said:
                break
            self.assertFalse(self.tomb(p), p)
            seen.add((round(p['x'], 1), round(p['y'], 1)))
        self.assertIn("Sida's Bag: every area tried, back to the first", said)
        self.at_the_tomb(p)
        self.assertGreater(len(seen), 1)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_the_mark_lasts_an_hour(self):
        self.log(LOG_OOZE)
        self.mode()
        top = self.leveling()[0]
        self.at_the_tomb(top['place'])
        self.pick(top['key'])
        self.assertFalse(self.tomb(self.lead()))
        self.s.run('fake.time = fake.time + 1800')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)
        self.assertFalse(self.tomb(self.lead()))                                   # half an hour on: still passed over
        self.s.run('fake.time = fake.time + 1801')
        self.s.fire('ZONE_CHANGED')
        self.s.frame(3)
        self.at_the_tomb(self.lead())                                              # an hour on: the best area again

    def test_one_area_only_has_no_menu(self):
        self.log(LOG_OOZE)
        self.mode()
        self.assertIsNone(self.s.pyev("NS.ask('Leveling', 'rowMenu', {owner = 'Leveling', key = 'step2'})"))  # a turn-in


SHARDS = """
NS.journeys = {['%s'] = {stamp = 24, made = 100, from = {level = 33, xp = 100}, to = 35, visits = {
  {map = 1434, zone = 'Stranglethorn Vale', lvlIn = 33, lvlOut = 34, mins = 30, steps = {
    {kind = 'obj', q = 605, title = 'Singing Blue Shards', what = 'Singing Crystal Shard', okind = 'item', map = 1434, x = 35.2, y = 6.8, t = 400, lvl = 33},
    {kind = 'turn', q = 605, title = 'Singing Blue Shards', who = 'Crank Fizzlebub', npc = 2498, map = 1434, x = 27.0, y = 77.1, t = 900, lvl = 34},
  }},
}}}
"""
LOG_SHARDS = ("fake.questLog = {{header = true, title = 'Stranglethorn Vale'}, {id = 605, title = 'Singing Blue Shards', level = 35, "
              "objs = {{type = 'item', text = 'Singing Crystal Shard: 0/10', numRequired = 10, numFulfilled = 0, finished = false}}}}")


class NextMobsTests(Base):                                                           # QUEST-20f (12-18)
    """Brightwell at 33 in Stranglethorn for Singing Blue Shards: the sweep keeps to the Stone Maw Basilisks (31-32: 4
    spawns by 35, 7), the only shard droppers at most a level over him; "Try the next area" goes on to the Crystal Spine
    Basilisks (34-35, at most two over him), never the Cold Eyes (39-40). QUEST-20f1: camps only, the game's blue
    zones, never the lone Stone Maw 348 yd north."""
    def setup_more(self):
        self.s.run('fake.me.level = 33; fake.me.xpMax = 60000')
        self.s.run('fake.maps[1434] = {0, -15423, -4160, -11169, 2221}')            # Stranglethorn's box, Shortest Path's
        self.s.run('fake.pos = {map = 1434, x = 0.352, y = 0.068}')
        self.s.run(SHARDS % ME)
        self.s.run("fake.npc(2498, 'Crank Fizzlebub')")

    def lead(self):
        top = self.leveling()[0]
        self.assertTrue(top['words'].startswith('Singing Crystal Shard'), top['words'])
        return top

    def pick(self, key):
        self.s.run("NS.bus.publish('Companion.rowMenuPick', 'Leveling', 'Leveling', '%s', 'nextArea')" % key)
        self.s.frame(2)
        return self.s.pyev('fake.chat')[-1]

    def test_the_next_area_goes_on_to_the_crystal_spines_never_the_cold_eyes(self):
        self.log(LOG_SHARDS)
        self.mode()
        top = self.lead()
        p = top['place']
        self.assertTrue(33 <= p['x'] <= 37 and 6 <= p['y'] <= 9, p)                 # the Stone Maws
        menu = self.s.pyev("NS.ask('Leveling', 'rowMenu', {owner = 'Leveling', key = '%s'})" % top['key'])
        self.assertEqual([i['words'] for i in menu['items']], ['Try the next area'])
        places, said = [], []
        for _ in range(6):
            said.append(self.pick(top['key']))
            p = self.lead()['place']
            places.append((p['x'], p['y']))
            if 'every area tried' in said[-1]:
                break
        # QUEST-20f1 ("next area means like next blue zone"): never the lone Stone Maw at 30.8, 2.4, only camps
        self.assertIn('Crystal Spine Basilisk 34-35', said[0])
        spines = [i for i, w in enumerate(said) if 'Crystal Spine Basilisk 34-35' in w]
        self.assertEqual(spines, [0, 1])                                             # both Crystal Spine camps
        self.assertEqual(len(said), 3)
        for x, y in places:
            self.assertNotEqual((round(x, 1), round(y, 1)), (30.8, 2.4))
        self.assertNotIn('Cold Eye', ' '.join(said))
        for x, y in places[:-1]:
            self.assertTrue(y < 20, (x, y))                                          # the north camps: never Cold Eye's 37-43
            self.assertFalse(33 <= x <= 37 and 6 <= y <= 9, (x, y))
        self.assertEqual(len(set(places[:-1])), len(places) - 1)                     # each camp once
        self.assertIn('every area tried, back to the first', said[-1])
        self.assertIn('Stone Maw Basilisk 31-32', said[-1])
        self.assertTrue(33 <= places[-1][0] <= 37 and 6 <= places[-1][1] <= 9, places[-1])
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class BiggestZoneTests(NextMobsTests):                                               # QUEST-20g (12-18)
    """"at first when i get the quest i should be going to the biggest zone if there are multiple": at 43 every basilisk
    fits, and the biggest camp, the Thrashtails and Ironjaws in the south, leads, however far from the north edge."""
    test_the_next_area_goes_on_to_the_crystal_spines_never_the_cold_eyes = None

    def setup_more(self):
        super().setup_more()
        self.s.run('fake.me.level = 43')
        self.s.fire('PLAYER_LEVEL_UP', 43)
        self.s.frame(2)

    def test_at_43_the_biggest_zone_leads_however_far(self):
        self.log(LOG_SHARDS)
        self.mode()
        p = self.lead()['place']
        self.assertTrue(37 <= p['x'] <= 45 and 44 <= p['y'] <= 53, p)
        self.assertIn(p['name'], ('Thrashtail Basilisk', 'Ironjaw Basilisk'))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class StepTests(Base):
    def test_a_travel_step_names_the_flight_and_is_done_on_its_map(self):
        self.s.fire('QUEST_TURNED_IN', 155, 0, 0)            # Red Silk Bandanas' earlier quest, The Defias Brotherhood (QUEST-28d)
        self.s.run("NS.journeys['%s'].visits[1].steps = {}" % ME)
        self.s.run("NS.journeys['%s'].stamp = 22" % ME)
        self.mode()
        rows = self.leveling()
        self.assertEqual(rows[0]['words'], 'Fly to Sentinel Hill, Westfall · Dungar Longdrink')
        self.assertEqual(rows[0]['place']['npc'], 352)
        self.assertIn('about 3 min', rows[0]['why'])
        self.s.run('fake.pos = {map = 1436, x = 0.56, y = 0.47}')
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(2)
        self.s.frame(3)
        # QUEST-21d (12-01): under its required level (14) the game does not give it: left out
        self.assertNotIn('Pick up [17] Red Silk Bandanas · Scout Riell', [r['words'] for r in self.leveling()])
        self.s.run('fake.me.level = 14')
        self.s.fire('PLAYER_LEVEL_UP', 14)
        self.s.advance(2)
        self.s.frame(3)
        top = self.leveling()[0]                                   # JOURNEY-01: a dungeon's pickup on the way, no run
        self.assertEqual(top['words'], 'Pick up [17] Red Silk Bandanas · Scout Riell')
        self.assertIn('for The Deadmines, gathered on the way', top['why'])

    def test_a_travel_step_is_the_huds_with_the_legs_place(self):                    # UI-56e (12-08)
        # "there's no direction or waypoint for me to go to on my hud, it just says "travel to duskwood""
        self.s.run("NS.journeys['%s'].visits[1].steps = {}" % ME)
        self.s.run("NS.journeys['%s'].stamp = 22" % ME)
        self.mode()
        row = self.leveling()[0]
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual(hud['line1'], 'Fly to Sentinel Hill, Westfall · Dungar Longdrink')
        self.assertIsNone(hud.get('line2'))
        self.assertEqual((hud['spots'][0]['map'], hud['spots'][0]['x'], hud['spots'][0]['y']), (1453, 66.3, 62.1))
        # the trip's leg under way: its words under the step's, its place the arc's
        self.s.run("NS.__way = {id = '%s', place = {map = 1429, x = 32, y = 50}, words = 'Walk to the Stormwind gate'}; "
                   "NS.ask = (function(orig) return function(m, a, ...) if m == 'Trips' and a == 'way' then "
                   "return NS.__way end return orig(m, a, ...) end end)(NS.ask)" % row['id'])
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual(hud['line1'], 'Fly to Sentinel Hill, Westfall · Dungar Longdrink')
        self.assertEqual(hud['line2'], 'Walk to the Stormwind gate')
        self.assertEqual((hud['spots'][0]['map'], hud['spots'][0]['x']), (1429, 32))
        self.s.run("NS.__way.id = 'Satchel:repair'")                                 # another row's trip: not his
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual(hud['spots'][0]['map'], 1453)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_flight_to_a_path_he_lacks_is_travel_to_the_zone(self):                # JOURNEY-13b (12-01)
        # "i don't even [have] a flight path lakeshire": the plan flew him in on the path it learns there
        self.s.run("NS.journeys['%s'].visits[1].steps = {}" % ME)
        self.s.run("NS.journeys['%s'].stamp = 24" % ME)
        self.s.run("for m in NS.each() do if m.name == 'Travel' then local s = m:charSaved(); "
                   "s.known = {['Stormwind, Elwynn'] = true}; s.mapRead = true end end")
        self.mode()
        row = self.leveling()[0]
        self.assertEqual(row['words'], 'Travel to Westfall')
        self.assertIn('not learned the flight path at Sentinel Hill, Westfall', row['why'])
        self.assertEqual(row['place']['map'], 1436)

    def test_an_elite_pickup_says_so(self):
        self.s.run("NS.journeys['%s'].visits[1].steps = {NS.journeys['%s'].visits[1].steps[4]}" % (ME, ME))
        self.s.run("NS.journeys['%s'].stamp = 23" % ME)
        self.s.run('fake.me.level = 4')                            # its required level (QUEST-21d)
        self.mode()
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Pick up [7] Gold Dust Exchange (elite) · Remy Two Times')
        self.assertIn('QUEST-02', top['why'])


class BesideTests(Base):
    """JOURNEY-30b, 12b (12-01, Farstride at Lakeshire: "i'm surrounded by quests and you aren't having me pick them up.
    instead just f***ing flyiong to stormwind")."""

    def plan(self, steps):
        self.s.run("NS.journeys['%s'] = {stamp = 31, made = 100, from = {level = 2, xp = 100}, to = 4, visits = {"
                   "{map = 1429, zone = 'Elwynn Forest', lvlIn = 2, lvlOut = 3, mins = 30, steps = {%s}}}}" % (ME, steps))
        self.s.run("fake.questLog = {{header = true, title = 'Elwynn Forest'}, {id = 33, title = 'Wolves Across the "
                   "Border', level = 2, objs = {{type = 'item', text = 'Tough Wolf Meat: 0/8', numRequired = 8, "
                   "numFulfilled = 0, finished = false}}}}")
        self.s.fire('QUEST_TURNED_IN', 783, 80, 10)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.mode()

    def test_a_pickup_of_the_plan_beside_him_comes_first(self):
        self.plan("{kind = 'obj', q = 33, title = 'Wolves Across the Border', what = 'Tough Wolf Meat', okind = 'item', "
                  "map = 1429, x = 60, y = 80, t = 100},"
                  "{kind = 'pick', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, "
                  "x = 48.92, y = 41.61, t = 900}")
        self.assertEqual(self.leveling()[0]['words'], 'Pick up [2] Kobold Camp Cleanup · Marshal McBride')
        self.assertTrue(self.s.ev("NS.ask('Leveling', 'wantsQuest', 7)"))           # taken when he talks to McBride

    def test_another_zones_step_waits_for_the_zones_own(self):
        self.plan("{kind = 'turn', q = 33, title = 'Wolves Across the Border', who = 'Someone', npc = 1, map = 1453, "
                  "x = 60, y = 60, t = 100},"
                  "{kind = 'obj', q = 54, title = 'Report to Goldshire', what = 'Somewhere', okind = 'object', map = 1429, "
                  "x = 42, y = 65, t = 400}")
        self.assertEqual(self.leveling()[0]['words'], 'Somewhere · [5] Report to Goldshire')


class FreeCrumbTests(Base):
    """JOURNEY-37a (12-09, Brightwell at Jern Hornhelm in Thelsamar, Ironband's Excavation's window open, the To do's
    "Pick up Excavation Progress Report · Prospector Ironband" 871 yd east: "you're telling me to pick something up but
    nothing auto accepts this quest"): a breadcrumb beside him whose turn-in NPC is a stop the plan makes anyway is a
    pickup beside him (JOURNEY-30b's), taken by auto accept (QUEST-06t)."""
    IRONBAND = ("{kind = 'pick', q = 298, title = 'Excavation Progress Report', who = 'Prospector Ironband', npc = 1344, "
                "map = 1432, x = 65.93, y = 65.62, t = 200, lvl = 17}")
    MAGMAR = ("{kind = 'pick', q = 297, title = 'Gathering Idols', who = 'Magmar Fellhew', npc = 1345, map = 1432, "
              "x = 64.9, y = 66.66, t = 210, lvl = 17, pickOnly = true}")
    JERN = ("{kind = 'turn', q = 298, title = 'Excavation Progress Report', who = 'Jern Hornhelm', npc = 1105, "
            "map = 1432, x = 37.24, y = 47.38, t = 400, lvl = 17}")

    def setup_more(self):
        self.s.run('fake.me.level = 17; fake.pos = {map = 1432, x = 0.3700, y = 0.4680}')     # beside Jern Hornhelm

    def plan(self, *steps):
        self.s.run("NS.journeys['%s'] = {stamp = 51, made = 100, from = {level = 17, xp = 100}, to = 18, visits = {"
                   "{map = 1432, zone = 'Loch Modan', lvlIn = 17, lvlOut = 18, mins = 30, steps = {%s}}}}"
                   % (ME, ','.join(steps)))
        self.s.run("fake.questLog = {}")
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.mode()

    def test_a_breadcrumb_to_a_stop_ahead_is_picked_up_where_he_stands(self):
        self.plan(self.IRONBAND, self.MAGMAR, self.JERN)
        top = self.leveling()[0]
        self.assertEqual(top['words'], "Pick up [18] Ironband's Excavation · Jern Hornhelm")
        self.assertIn('JOURNEY-37a', top['why'])
        self.assertIn('Magmar Fellhew', top['why'])
        self.assertTrue(self.s.ev("NS.ask('Leveling', 'wantsQuest', 436)"))         # taken when he talks to Jern
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'questOf', 'crumb436')")['quest'], 436)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_no_stop_at_its_turn_in_no_breadcrumb(self):
        self.plan(self.IRONBAND, self.JERN)                                           # Magmar is no stop of the plan
        self.assertNotIn("Ironband's Excavation", ' '.join(r['words'] for r in self.leveling()))
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 436)"))

    def test_away_from_its_giver_no_breadcrumb(self):
        self.s.run('fake.pos = {map = 1432, x = 0.2347, y = 0.7451}')                    # at Mountaineer Wallbang
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(3)
        self.plan(self.IRONBAND, self.MAGMAR, self.JERN)
        self.assertNotIn("Ironband's Excavation", ' '.join(r['words'] for r in self.leveling()))
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 436)"))


class ChainShutTests(Base):
    """QUEST-28d (12-09, Brightwell at Alba Fairmoon in Sentinel Hill, the To do's "Pick up [15] Moonbrook Espionage ·
    Alba Fairmoon" while she offered only The State of the Mines: "quest not here"): a pickup whose earlier quest is
    neither done nor one the plan still does (QUEST-28c left The State of the Mines out at 18, its Kobold Diggers of 12
    paying him nothing) is left out with its later steps, and the chain after it too."""
    ALBA = "who = 'Alba Fairmoon', npc = 253092, map = 1436, x = 52.48, y = 52.97"
    TURN_MINES = "{kind = 'turn', q = 92745, title = 'The State of the Mines', %s, t = 100, lvl = 17}" % ALBA
    PICK_MOON = "{kind = 'pick', q = 92747, title = 'Moonbrook Espionage', %s, t = 110, lvl = 17}" % ALBA
    OBJ_MOON = ("{kind = 'obj', q = 92747, title = 'Moonbrook Espionage', map = 1436, x = 44.4, y = 68.1, t = 400, "
                "lvl = 17, what = 'Suspicious Industrial Supplies', okind = 'item', oi = 1}")
    TURN_MOON = "{kind = 'turn', q = 92747, title = 'Moonbrook Espionage', %s, t = 700, lvl = 18}" % ALBA
    PICK_EXPL = "{kind = 'pick', q = 92748, title = 'Explosive Consultation', %s, t = 710, lvl = 18}" % ALBA
    PICK_COAST = ("{kind = 'pick', q = 152, title = [[The Coast Isn't Clear]], who = 'Captain Grayson', npc = 392, "
                  "map = 1436, x = 30.04, y = 86.02, t = 900, lvl = 18}")
    MINES = ("{id = 92745, title = 'The State of the Mines', level = 14, %s, objs = {"
             "{type = 'monster', text = 'Kobold Digger slain: %d/8', numRequired = 8, numFulfilled = %d, finished = %s}, "
             "{type = 'monster', text = 'Riverpaw Miner slain: %d/8', numRequired = 8, numFulfilled = %d, finished = %s}}}")

    def setup_more(self):
        self.s.run('fake.me.level = 18; fake.completed = {92742, 92744}')
        self.s.run('fake.pos = {map = 1436, x = 0.5248, y = 0.5300}')                     # beside Alba Fairmoon

    def plan(self, log=''):
        steps = [self.TURN_MINES, self.PICK_MOON, self.OBJ_MOON, self.TURN_MOON, self.PICK_EXPL, self.PICK_COAST]
        self.s.run("NS.journeys['%s'] = {stamp = 52, made = 100, from = {level = 16, xp = 100}, to = 19, visits = {"
                   "{map = 1436, zone = 'Westfall', lvlIn = 17, lvlOut = 18, mins = 40, steps = {%s}}}}"
                   % (ME, ','.join(steps)))
        self.s.run("fake.questLog = {%s}" % log)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.mode()

    def words(self):
        return ' | '.join(r['words'] for r in self.leveling())

    def unfinished(self):
        return "{header = true, title = 'Westfall'}, " + self.MINES % ('complete = false', 0, 0, 'false', 0, 0, 'false')

    def level(self, n):
        self.s.run('fake.me.level = %d' % n)
        self.s.fire('PLAYER_LEVEL_UP', n)
        self.s.advance(1)

    def test_a_pickup_whose_earlier_quest_left_the_plan_is_left_out_with_its_chain(self):
        self.plan(self.unfinished())
        self.s.fire('QUEST_REMOVED', 92745)                 # The State of the Mines let go: crossed off (JOURNEY-02)
        self.log('fake.questLog = {}')
        self.s.advance(1)
        self.s.frame(3)
        rows = self.leveling()
        self.assertNotIn('Moonbrook Espionage', self.words())
        self.assertNotIn('Explosive Consultation', self.words())                   # its next, shut behind it
        self.assertIn("The Coast Isn't Clear", rows[0]['words'])
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 92747)"))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_in_his_log_but_out_of_the_plan_still_shuts_its_next(self):
        self.level(22)                                      # Moonbrook Espionage (15) too low too: nothing keeps it
        self.plan(self.unfinished())
        self.assertNotIn('Moonbrook Espionage', self.words())                    # QUEST-28c: its diggers pay nothing
        self.assertIn(92745, [d['id'] for d in self.s.pyev("NS.ask('Leveling', 'letGo')") or []])   # QUEST-28a

    def test_kills_paying_nothing_kept_for_a_next_step_right_for_him(self):          # QUEST-28e (12-09)
        # "are the follow ups apropriate level and experience for us? then yes we keep it and do it and pick it up"
        self.plan(self.unfinished())                        # at 18: its Kobold Diggers (12) pay nothing
        w = self.words()
        self.assertIn('The State of the Mines', w)                                # its turn-in stays in the plan
        self.assertIn('Moonbrook Espionage · Alba Fairmoon', w)                   # 15 at 18, its crates no fight
        self.assertNotIn(92745, [d['id'] for d in self.s.pyev("NS.ask('Leveling', 'letGo')") or []])
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_an_earlier_quest_the_plan_still_turns_in_keeps_its_next(self):
        self.plan("{header = true, title = 'Westfall'}, " + self.MINES % ('complete = true', 8, 8, 'true', 8, 8, 'true'))
        w = self.words()
        self.assertIn('Turn in [14] The State of the Mines · Alba Fairmoon', w)
        self.assertIn('Moonbrook Espionage · Alba Fairmoon', w)

    def test_once_the_earlier_quest_is_done_its_next_is_picked_up(self):
        self.plan()
        self.s.run('fake.completed = {92742, 92744, 92745}')
        self.s.fire('QUEST_TURNED_IN', 92745, 490, 0)                               # The State of the Mines handed in
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.leveling()[0]['words'], 'Pick up [15] Moonbrook Espionage · Alba Fairmoon')
        self.assertTrue(self.s.ev("NS.ask('Leveling', 'wantsQuest', 92747)"))

    def hard(self, marks):
        self.s.run("for m in NS.each() do if m.name == 'Director' then m:charSaved().tooHard = %s end end; "
                   "NS.bus.publish('Director.planEdited')" % marks)
        self.s.advance(1)
        self.s.frame(3)

    def open_asks(self):
        return self.s.pyev("NS.ask('Desktop link', 'debug').open") or []

    def test_an_earlier_quest_put_off_as_too_hard_shuts_its_next(self):              # JOURNEY-30c (12-15)
        # Grimsby at 28 put Death to the Dragonmaw off to 30 and was led to "Pick up [34] Stopping the Cycle", which the
        # game gives only after it: "somethiung went wrong with this quest line"
        self.plan(self.unfinished())
        self.assertIn('Moonbrook Espionage · Alba Fairmoon', self.words())
        self.hard('{[92745] = 20}')
        w = self.words()
        self.assertIn('Too hard for now', ' '.join(r.get('wait') or '' for r in self.leveling()))
        self.assertNotIn('Moonbrook Espionage', w)
        self.assertNotIn('Explosive Consultation', w)                              # its next, shut behind it
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 92747)"))
        self.hard('{}')                                                            # Ready now: back with it
        self.assertIn('Moonbrook Espionage · Alba Fairmoon', self.words())
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_too_hard_mark_asks_a_plan_from_here_once(self):                      # JOURNEY-30d (12-15)
        # "when is it going to move me out of wetlands": the plan, made before his marks, still counted on them
        self.plan(self.unfinished())
        self.assertEqual(self.open_asks(), [])
        self.hard('{[92745] = 20}')
        self.assertEqual(len(self.open_asks()), 1)
        why = self.s.ev("NS.ask('Leveling', 'debug').askedWhy")
        self.assertIn('you put The State of the Mines off as too hard after this plan was made', why)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(2)
        self.assertEqual(len(self.open_asks()), 1)                                 # the same ask, not a second
        self.hard('{}')                                                            # Ready now: the ask taken back
        self.assertEqual(self.open_asks(), [])
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_plan_that_comes_back_still_holding_it_is_not_asked_again(self):      # JOURNEY-30d
        self.plan(self.unfinished())
        self.hard('{[92745] = 20}')
        self.assertEqual(len(self.open_asks()), 1)
        self.s.run("NS.fromApp = {answered = {}, answers = {}}; for id in pairs(ForeverSquireDB.modules['Desktop link']"
                   ".account.requests) do NS.fromApp.answered[id] = true end; NS.link.refresh()")
        self.s.run("NS.journeys['%s'].stamp = 53" % ME)                           # the app's best: still with it
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.advance(3)
        self.s.frame(3)
        self.assertEqual(self.open_asks(), [])

    def test_a_step_planned_at_the_level_he_picked_asks_nothing(self):              # JOURNEY-30d
        self.TURN_MINES = self.TURN_MINES.replace('lvl = 17', 'lvl = 20')          # the plan already waits for 20
        self.plan(self.unfinished())
        self.hard('{[92745] = 20}')
        self.assertEqual(self.open_asks(), [])


class TurnWaitTests(Base):
    def test_a_turn_in_waits_while_its_quest_is_unfinished(self):                   # QUEST-30 (11-29)
        self.log(LOG_7)
        self.mode()
        rows = {r['words']: r for r in self.leveling()}
        turn = rows.get('Turn in [2] Kobold Camp Cleanup · Marshal McBride')
        self.assertIsNotNone(turn, list(rows))
        self.assertTrue(turn['wait'].startswith('Its objectives first: Kobold Vermin'), turn['wait'])
        done = rows.get('Turn in [1] A Threat Within · Marshal McBride')                  # complete in the log: no wait
        self.assertIsNotNone(done)
        self.assertFalse(done.get('wait'))


class HearthLegTests(Base):
    """JOURNEY-13c (12-02, Darkshire: "my hearth is in iron forge why is it having me fly there": the plan's way to the
    Wetlands a flight to Ironforge, his Hearthstone bound there): at the leg's start, a ready Hearthstone bound nearer
    the zone's first step makes the leg "Travel to <zone>", the trip finding the way."""
    def setup_more(self):
        self.s.run("NS.journeys['%s'].visits[1].steps = {}; NS.journeys['%s'].stamp = 41" % (ME, ME))
        self.s.run('fake.pos = {map = 1453, x = 0.663, y = 0.621}')                    # at Dungar Longdrink
        self.s.run("fake.bind = 'Sentinel Hill'; fake.bags[0] = {size = 16, items = {[3] = {id = 6948, count = 1}}}")

    def bound(self):
        self.s.run("for m in NS.each() do if m.name == 'Travel' then m:charSaved().bind = "
                   "{name = 'Sentinel Hill', place = {map = 1436, x = 52.5, y = 53.5}} end end")

    def test_a_ready_hearthstone_bound_nearer_makes_the_flight_a_trip(self):
        self.bound()
        self.mode()
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Travel to Westfall')
        self.assertEqual(top['place']['map'], 1436)
        self.assertIn('JOURNEY-13c', top['why'])
        self.assertIn('Sentinel Hill', top['why'])

    def test_on_its_cooldown_the_flight_stands(self):
        self.bound()
        self.s.run('fake.itemCooldowns[6948] = {GetTime() - 10, 3600}')
        self.mode()
        self.assertEqual(self.leveling()[0]['words'], 'Fly to Sentinel Hill, Westfall · Dungar Longdrink')

    def test_without_its_bind_spot_the_flight_stands(self):
        self.mode()
        self.assertEqual(self.leveling()[0]['words'], 'Fly to Sentinel Hill, Westfall · Dungar Longdrink')


class WhereTests(Base):
    """JOURNEY-35 (12-02: "like whats the END goal here. will you have it tell me a short summary of where the actual
    destination is and where we'll be questing?"): the Journey head names the zone and its levels, its tooltip every
    zone ahead; a flight landing short of the zone names the zone too."""
    def heads(self):
        return self.s.pyev('(function() local out = {} for _, c in ipairs(ForeverSquireCompanionRows.children) do '
                           'if c:IsShown() and c.words and c.words.GetText then out[#out + 1] = c.words:GetText() end end '
                           'return out end)()') or []

    def test_the_head_says_where_the_journey_goes(self):
        self.log(LOG_7)
        self.mode()
        w = self.s.pyev("NS.ask('Leveling', 'where')")
        self.assertEqual(w['head'], 'Elwynn Forest · levels 2-3')
        self.assertEqual(w['lines'], ['Now: Elwynn Forest · levels 2-3 · about 30 min',
                                      'Then: Westfall · levels 3-4 · about 40 min'])
        self.assertIn('JOURNEY · Elwynn Forest · levels 2-3', self.heads())

    def test_on_the_way_there_it_says_to(self):
        self.s.run("NS.journeys['%s'].visits[1].steps = {}; NS.journeys['%s'].stamp = 42" % (ME, ME))
        self.s.run("NS.journeys['%s'].visits[2].steps[1].dest = 'Ironforge, Dun Morogh'" % ME)
        self.mode()
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'where')")['head'], 'to Westfall · levels 3-4')
        self.assertEqual(self.leveling()[0]['words'], 'Fly to Ironforge, Dun Morogh, on to Westfall · Dungar Longdrink')


class RerouteTests(Base):
    """JOURNEY-13a (11-29: "i hearthed back to ironforge and the companion is stuck on taking a boat to the wetlands ...
    where all i have to do is fly to the wetlands")."""
    pos = 'fake.pos = {map = 1455, x = 0.5, y = 0.5}'                    # Ironforge

    def setup_more(self):
        self.s.run("NS.journeys['%s'].visits[1].steps = {}; NS.journeys['%s'].stamp = 31; NS.journeys['%s'].visits[2].steps = {"
                   "{kind = 'travel', how = 'boat', title = 'Travel to Wetlands', to = 'Wetlands', toMap = 1437, map = 1439, "
                   "x = 32.5, y = 43.5, t = 0, lvl = 3, secs = 300}, "
                   "{kind = 'pick', q = 214, title = 'Red Silk Bandanas', who = 'Scout Riell', npc = 820, map = 1437, "
                   "x = 10.8, y = 59.6, t = 600, lvl = 4}}" % (ME, ME, ME))
        # rough bounds: Ironforge and the Wetlands on the Eastern Kingdoms (0), Darkshore on Kalimdor (1)
        self.s.run('fake.maps[1455] = {0, -5096, -1294, -4570, -580}; fake.maps[1437] = {0, -4334, -3700, -1834, 0}; '
                   'fake.maps[1439] = {1, 4600, -800, 8400, 1500}')
        self.s.run(self.pos)

    def test_a_boat_leg_he_is_no_longer_near_is_a_trip_to_its_zone(self):
        self.mode()
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Travel to Wetlands')
        self.assertEqual(top['place']['map'], 1437)
        self.assertIn('JOURNEY-13a', top['why'])
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")                         # UI-56e: the HUD's too
        self.assertEqual((hud['line1'], hud['spots'][0]['map'], hud['spots'][0]['x']), ('Travel to Wetlands', 1437, 10.8))



class RerouteLooseTests(RerouteTests):                                            # QUEST-32e (12-08)
    """Landing at Refuge Pointe: "its telling me to go 4.6k yards right when i landed": the plan led "Travel to Wetlands"
    from a start far behind him, so a turn-in beyond where it now goes counted as nearer."""

    def test_a_turn_in_past_where_the_travel_goes_waits(self):
        self.mode()
        # A Threat Within, ready, the plan no longer carrying it: Marshal McBride is in Northshire
        self.log("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}}")
        self.s.advance(11)
        self.s.frame(3)
        mcbride = self.s.pyev("NS.ask('Leveling', 'enderPlace', 783)")
        far = self.s.ev("NS.ask('Travel', 'yards', {map = %d, x = %s, y = %s})" % (mcbride['map'], mcbride['x'], mcbride['y']))
        dest = self.s.ev("NS.ask('Travel', 'yards', {map = 1437, x = 10.8, y = 59.6})")
        self.assertTrue(far and dest and dest < far, (far, dest))
        words = [r['words'] for r in self.leveling()]
        self.assertEqual(words[0], 'Travel to Wetlands')
        self.assertTrue([w for w in words if w.startswith('Turn in') and 'A Threat Within' in w], words)

class LooseOtherZoneTests(RerouteTests):                                          # QUEST-32g (12-15)
    """Sparkwright in Ironforge: the HUD led "Turn in Songblade Search · Walk to Wetlands" while the companion's plan said
    Duskwood ("pointing me in one direction going to wetlands and the companion saying duskwood? ... where am i supposed
    to be questing?"): a ready turn-in the plan lacks in another zone waits under the plan's steps."""
    pos = 'fake.pos = {map = 1453, x = 0.40, y = 0.95}'                    # Stormwind City, by the Elwynn gate

    def test_a_turn_in_in_another_zone_waits_under_the_plan(self):
        self.mode()
        self.log("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}}")
        self.s.advance(11)
        self.s.frame(3)
        mcbride = self.s.pyev("NS.ask('Leveling', 'enderPlace', 783)")
        near = self.s.ev("NS.ask('Travel', 'yards', {map = %d, x = %s, y = %s})" % (mcbride['map'], mcbride['x'], mcbride['y']))
        dest = self.s.ev("NS.ask('Travel', 'yards', {map = 1437, x = 10.8, y = 59.6})")
        self.assertTrue(near and dest and near < dest, (near, dest))                  # nearer, but in Elwynn
        words = [r['words'] for r in self.leveling()]
        self.assertEqual(words[0], 'Travel to Wetlands')
        self.assertTrue([w for w in words[1:] if w.startswith('Turn in') and 'A Threat Within' in w], words)
        self.assertNotEqual(self.s.pyev("NS.ask('Leveling', 'hudQuest')")['line1'][:7], 'Turn in')
        self.s.run("fake.pos = {map = 1429, x = 0.40, y = 0.10}")                     # in Elwynn now: its own zone
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.advance(11)
        self.s.frame(3)
        self.assertIn('A Threat Within', self.leveling()[0]['words'])


class RerouteNearTests(RerouteTests):
    pos = 'fake.pos = {map = 1439, x = 0.36, y = 0.45}'                    # Auberdine, by the dock

    def test_a_boat_leg_he_is_no_longer_near_is_a_trip_to_its_zone(self):
        self.mode()
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Take the boat to Menethil Harbor, Wetlands')   # its own leg; JOURNEY-13h: where it lands


class HearthAcrossSeaTests(RerouteTests):                                       # JOURNEY-13h (12-17)
    """Brightwell in Darnassus, his Hearthstone set in Darkshire, the plan's way into Duskwood the boat from the Auberdine
    dock: "just told me to take a boat to duskwood which doesn't exist.. and my hearth is literally in duskwood"."""
    pos = 'fake.pos = {map = 1457, x = 0.5, y = 0.5}'                    # Darnassus, across the sea from the Wetlands
    test_a_boat_leg_he_is_no_longer_near_is_a_trip_to_its_zone = None   # RerouteTests' own (from Ironforge)

    def setup_more(self):
        super().setup_more()
        self.s.run('fake.maps[1457] = {1, 9300, 1200, 10500, 2800}')
        self.s.run("fake.bags[0] = {size = 16, items = {[3] = {id = 6948, count = 1}}}")

    def bound(self):
        self.s.run("fake.bind = 'Menethil Harbor'; for m in NS.each() do if m.name == 'Travel' then m:charSaved().bind = "
                   "{name = 'Menethil Harbor', place = {map = 1437, x = 10.7, y = 60.9}} end end")

    def test_a_hearthstone_set_in_the_zone_beats_the_boat_from_short_of_its_dock(self):
        self.bound()
        self.mode()
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Travel to Wetlands')
        self.assertEqual(top['place']['map'], 1437)
        self.assertIn('JOURNEY-13c', top['why'])
        self.assertIn('Menethil Harbor', top['why'])

    def test_with_no_hearthstone_bound_there_the_boat_says_where_it_lands(self):
        self.mode()
        self.assertEqual(self.leveling()[0]['words'], 'Take the boat to Menethil Harbor, Wetlands')

    def test_the_hearthstone_is_set_where_he_quests_never_at_the_dock(self):      # QUEST-24d
        self.mode()
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'questPlace')"), {'map': 1437, 'x': 10.8, 'y': 59.6})

    def test_a_boat_on_to_another_zone_names_both(self):
        w = self.s.pyev("NS.ask('Leveling', 'boatWords', {map = 1439, to = 'Duskwood', toMap = 1431})")
        self.assertEqual(w, 'Take the boat to Menethil Harbor, on to Duskwood')


class AheadTests(Base):                                                            # JOURNEY-20f (12-13)
    """Grimsby at 21 in Redridge: led back to Lakeshire to turn in, then straight back east to Lieutenant Fangore beside
    where he had been ("now i have to run all the way back to where i just was to complete fangore's paw")."""
    step_lvl = 2

    def setup_more(self):
        self.s.run("NS.journeys['%s'].stamp = 41; NS.journeys['%s'].visits[1].steps = {"
                   "{kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal Dughan', npc = 240, map = 1429, "
                   "x = 42.1, y = 65.9, t = 20, lvl = 2}, "
                   "{kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', okind = 'monster', "
                   "mobName = 'Kobold Vermin', map = 1429, x = 50.5, y = 38.0, t = 400, lvl = %d}}" % (ME, ME, self.step_lvl))
        self.s.run('fake.pos = {map = 1429, x = 0.50, y = 0.37}')
        self.s.run(LOG_7)

    def test_a_later_objective_beside_him_comes_before_a_far_turn_in(self):
        self.mode()
        top = self.leveling()[0]
        self.assertIn('Kobold Vermin', top['words'])
        self.assertIn('JOURNEY-20f', top['why'])


class AheadSpawnTests(AheadTests):                                                 # JOURNEY-20i (12-16)
    """Brightwell at 25 among the Defias Night Blades of a farm in western Duskwood, 6 of 7 slain, led 735 yd to
    Abercrombie: the plan's place for the Night Blades was the camp 520 yd east."""
    def setup_more(self):
        super().setup_more()
        self.s.run("local st = NS.journeys['%s'].visits[1].steps[2]; st.x, st.y = 85, 70" % ME)   # the plan's: far east

    def test_a_later_objective_beside_him_comes_before_a_far_turn_in(self):
        self.assertGreater(self.s.ev("NS.ask('Travel', 'yards', {map = 1429, x = 85, y = 70})"), 1000)
        self.mode()
        top = self.leveling()[0]
        self.assertIn('Kobold Vermin', top['words'])                      # its mobs spawn beside him
        self.assertIn('JOURNEY-20f', top['why'])


class AheadHigherTests(AheadTests):
    step_lvl = 3

    def test_a_later_objective_beside_him_comes_before_a_far_turn_in(self):
        self.mode()
        top = self.leveling()[0]
        self.assertIn('A Threat Within', top['words'])                    # its level in the plan not reached yet


class FlyFromHereTests(Base):
    """JOURNEY-13e (12-13, Party: the plan's "Fly to Thelsamar, Loch Modan, on to Wetlands · Dungar Longdrink" while he
    stood in Ironforge, his Hearthstone back to Stormwind the way to it: "LIKE TELLing me to go to loch modan, then
    wetlands is outrageous"; "just get us to the destination"): the leg lands at the zone's own flight point he knows,
    flown from the flight master where he stands."""
    pos = 'fake.pos = {map = 1455, x = 0.555, y = 0.478}'                 # Ironforge, by Gryth Thurden
    known = ("['Stormwind, Elwynn'] = true, ['Ironforge, Dun Morogh'] = true, ['Thelsamar, Loch Modan'] = true, "
             "['Menethil Harbor, Wetlands'] = true")

    def setup_more(self):
        self.s.run("NS.journeys['%s'].visits[1].steps = {}; NS.journeys['%s'].stamp = 51; NS.journeys['%s'].visits[2].steps = {"
                   "{kind = 'travel', how = 'flight', title = 'Travel to Wetlands', to = 'Wetlands', toMap = 1437, "
                   "node = 'Stormwind, Elwynn', dest = 'Thelsamar, Loch Modan', who = 'Dungar Longdrink', npc = 352, "
                   "map = 1453, x = 66.3, y = 62.1, t = 0, lvl = 3, secs = 784}, "
                   "{kind = 'pick', q = 214, title = 'Red Silk Bandanas', who = 'Scout Riell', npc = 820, map = 1437, "
                   "x = 60.7, y = 46.5, t = 600, lvl = 4}}" % (ME, ME, ME))
        # Shortest Path's Zones.lua: Ironforge, the Wetlands, Dun Morogh
        self.s.run('fake.maps[1455] = {0, -5097, -1504, -4569, -714}; fake.maps[1437] = {0, -4904, -4525, -2148, -390}; '
                   'fake.maps[1426] = {0, -7160, -3123, -3877, 1802}')
        self.s.run(self.pos)

    def mode(self):
        self.s.run("for m in NS.each() do if m.name == 'Travel' then local s = m:charSaved(); "
                   "s.known = {%s}; s.mapRead = true end end" % self.known)
        super().mode()

    def test_in_ironforge_the_flight_is_from_here_into_the_wetlands(self):
        self.mode()
        top = self.leveling()[0]
        self.assertEqual(top['words'], 'Fly to Menethil Harbor, Wetlands · Gryth Thurden')
        self.assertEqual(top['place']['map'], 1455)
        self.assertEqual(top.get('flyTo'), 'Menethil Harbor, Wetlands')                  # ROUTE-23a: its node glows
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")                            # UI-56e: the HUD's too
        self.assertEqual((hud['line1'], hud['spots'][0]['map']), ('Fly to Menethil Harbor, Wetlands · Gryth Thurden', 1455))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class FlyFromStartTests(FlyFromHereTests):
    pos = 'fake.pos = {map = 1453, x = 0.663, y = 0.621}'                 # Stormwind, at Dungar Longdrink

    def test_in_ironforge_the_flight_is_from_here_into_the_wetlands(self):
        self.mode()
        top = self.leveling()[0]                                     # at the plan's start: its flight master, the zone's point
        self.assertEqual(top['words'], 'Fly to Menethil Harbor, Wetlands · Dungar Longdrink')
        self.assertEqual(top['place']['map'], 1453)


class FlyNoMenethilTests(FlyFromHereTests):
    known = "['Stormwind, Elwynn'] = true, ['Ironforge, Dun Morogh'] = true, ['Thelsamar, Loch Modan'] = true"

    def test_in_ironforge_the_flight_is_from_here_into_the_wetlands(self):
        self.mode()
        top = self.leveling()[0]                                     # the zone's point unknown: the plan's landing, from here
        self.assertEqual(top['words'], 'Fly to Thelsamar, Loch Modan, on to Wetlands · Gryth Thurden')


class KeepTests(Base):
    def test_the_items_a_quest_the_journey_picks_up_needs_are_kept(self):
        claims = self.s.pyev("NS.ask('Leveling', 'claims')") or []
        dust = [c for c in claims if c['item'] == 773]
        self.assertTrue(dust, claims)
        self.assertEqual(dust[0]['where'], 'any')
        self.assertTrue({'sell', 'bank', 'destroy', 'mail'} <= set(dust[0]['never']))
        # BAG-05c (12-01: "you only need to keep the amount the quest is asking for"): only the 10 it asks for
        self.assertEqual((dust[0]['count'], dust[0]['only'], dust[0]['quests']), (10, True, {47: 10}))
        self.bags_of = "[1] = {id = 773, count = 20}, [2] = {id = 773, count = 5}"
        self.s.run("fake.items[773] = {'Gold Dust', 'l', 1, 1, 0, 'Trade Goods', 'Metal', 20, '', 0, 5, 7, 0}; "
                   "fake.bags = {[0] = {size = 16, items = {" + self.bags_of + "}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.frame(4)
        fates = {f['slot']: f for f in self.s.pyev("NS.ask('Bags', 'fates')") if f['item'] == '773'}
        self.assertEqual(fates[1]['fate'], 'keep')                     # the 20 hold the 10
        self.assertIn('More than the quests ask for (10 kept)', fates[2]['why'])
        self.log("fake.questLog = {{id = 47, title = 'Gold Dust Exchange', level = 7, objs = {}}}")
        claims = self.s.pyev("NS.ask('Leveling', 'claims')") or []
        self.assertFalse([c for c in claims if c['item'] == 773])     # in his log: the log's own keep (BAG-05)

    def test_a_profession_quest_off_the_to_do_is_not_taken_by_itself(self):        # QUEST-06t (12-01; was QUEST-14a's)
        # "if i don't have a yellow todo, then don't auto pick up quests"
        self.s.run('fake.me.level = 6')
        self.s.fire('PLAYER_LEVEL_UP', 6)
        self.s.run("fake.skillLines = {{'Mining', 10, 75}}")
        self.s.fire('SKILL_LINES_CHANGED')
        self.s.advance(2)
        self.assertFalse(self.s.ev("NS.ask('Leveling', 'wantsQuest', 97923)"))


FIGHT = "(function() for m in NS.each() do if m.name == 'Leveling' then return m.isFight(%d, %d) end end end)()"


class LetGoTests(Base):
    def test_a_quest_whose_kills_pay_nothing_is_offered_to_let_go(self):
        self.s.run('fake.me.level = 9')
        self.s.fire('PLAYER_LEVEL_UP', 9)
        self.s.advance(1)
        self.log(LOG_7)
        let = self.s.pyev("NS.ask('Leveling', 'letGo')") or []
        self.assertEqual([d['id'] for d in let], [7])
        self.assertIn('its kills pay you nothing: Kobold Vermin', let[0]['why'])
        self.s.advance(1)
        self.s.frame(3)
        keys = [(n['owner'], n['key']) for n in self.s.pyev('NS.needs.list()') or []]
        self.assertIn(('Quests', 'abandon:7'), keys)                    # Quests' own row, his press decides


    def test_a_click_far_under_the_quests_own_level_is_no_fight(self):          # QUEST-28b (11-30)
        # Among the Faithful (level 8): its "kill" is a level-1 Wardrobe he looks in; at level 10 it is no quest to let go
        self.s.run('fake.me.level = 10')
        self.s.fire('PLAYER_LEVEL_UP', 10)
        self.s.advance(1)
        self.log("fake.questLog = {{id = 92528, title = 'Among the Faithful', level = 8, objs = {{type = 'monster', "
                 "text = \"Learn about the cultists' plans: 0/1\", numRequired = 1, numFulfilled = 0, finished = false}}}}")
        let = self.s.pyev("NS.ask('Leveling', 'letGo')") or []
        self.assertEqual([d['id'] for d in let], [])
        self.assertTrue(self.s.ev(FIGHT % (10, 8)))          # a real fight of a quest still counts
        self.assertFalse(self.s.ev(FIGHT % (8, 1)))


    def test_a_plan_quest_gone_grey_at_his_level_is_left_out(self):              # QUEST-28c (12-01)
        # Hogger: planned at 16 from an older save, picked up at 17 and at once offered to abandon
        self.log(LOG_7)
        self.mode()
        self.assertTrue([r for r in self.leveling() if 'Kobold Camp Cleanup' in r['words']])
        self.s.run('fake.me.level = 9')
        self.s.fire('PLAYER_LEVEL_UP', 9)
        self.s.advance(1)
        self.log(LOG_7)
        words = [r['words'] for r in self.leveling()]
        self.assertFalse([w for w in words if 'Kobold Camp Cleanup' in w], words)     # its steps are out of the plan
        self.assertIn('Turn in [1] A Threat Within · Marshal McBride', words)         # no kills: still there


# route = 99: made under the app's latest route rules (JOURNEY-10e)
STALE = JOURNEY.replace("stamp = 21", "stamp = 22, route = 99").replace(
    "from = {level = 2, xp = 100}", "from = {level = 2, xp = 100, map = 1436, zone = 'Westfall'}")
HERE = JOURNEY.replace("stamp = 21", "stamp = 23, route = 99").replace(
    "from = {level = 2, xp = 100}", "from = {level = 2, xp = 100, map = 1429, zone = 'Elwynn Forest'}")
OLD_ROUTE = HERE.replace("stamp = 23, route = 99", "stamp = 25")
MENU_ITEM = ('(function() for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() and c.text and '
             'c.text:GetText() and c.text:GetText():find("%s", 1, true) then return c end end end)()')
MENU = ('(function() for _, c in ipairs(ForeverSquireCompanion.children) do if c.text and c.text:GetText() == "Menu" '
        'then return c end end end)()')
NEW_PATH = ('(function() for _, c in ipairs(ForeverSquireModeMenu.children) do if c:IsShown() and c.text and '
            'c.text:GetText() and c.text:GetText():find("New leveling path from here", 1, true) then return c end end end)()')


DAGGER = JOURNEY.replace("stamp = 21", "stamp = 24").replace(
    "{kind = 'turn', q = 783,",
    "{kind = 'pick', q = 96137, title = \"Ira's Dagger\", what = \"Ira's Dagger\", mobName = 'Lost Stalker', "
    "startItem = 281143, map = 1429, x = 50, y = 50, t = 5},\n    {kind = 'turn', q = 783,", 1)


class StartItemTests(Base):                                                       # QUEST-36 (12-02)
    # "WE JUST KILled killed a lost soldier ghost at a location and it dropped a quest, why are you not having me go to
    # these locations to see if they are there?"
    def test_the_item_that_starts_a_quest_is_looted_where_its_dropper_spawns(self):
        self.s.run(DAGGER)
        self.s.run('fake.me.level = 24')                                          # the dagger's quest asks 18
        self.s.fire('PLAYER_LEVEL_UP', 24)
        self.s.advance(1)
        self.mode()
        rows = self.leveling()
        loot = [r for r in rows if r['words'].startswith("Loot Ira's Dagger")]
        self.assertTrue(loot, [r['words'] for r in rows])
        self.assertIn('from Lost Stalker', loot[0]['words'])
        self.s.run("fake.items[281143] = {\"Ira's Dagger\", 'l', 1, 25, 0, 'Quest', 'Quest', 1, '', 0, 0, 12, 0}; "
                   "fake.bags = {[0] = {size = 16, items = {[1] = {id = 281143, count = 1}}}}")
        self.s.fire('BAG_UPDATE_DELAYED')
        self.s.advance(1)
        self.s.frame(3)
        self.assertFalse([r for r in self.leveling() if r['words'].startswith("Loot Ira's Dagger")])   # looted

    def test_a_random_drop_s_loot_step_of_an_older_plan_is_passed_over(self):       # QUEST-36a (12-16)
        # "we've been in duskwood with so many characters how is this still wrong?": An Old History Book, 35 kinds of mob
        self.s.run(DAGGER.replace("q = 96137, title = \"Ira's Dagger\", what = \"Ira's Dagger\", mobName = 'Lost Stalker', "
                                  "startItem = 281143",
                                  "q = 337, title = 'An Old History Book', what = 'An Old History Book', "
                                  "mobName = 'Nightbane Dark Runner', startItem = 2794"))
        self.s.run('fake.me.level = 25')
        self.s.fire('PLAYER_LEVEL_UP', 25)
        self.s.advance(1)
        self.mode()
        words = [r['words'] for r in self.leveling()]
        self.assertFalse([w for w in words if w.startswith('Loot An Old History Book')], words)
        self.assertTrue(self.s.ev("NS.ask('Quest data', 'randomDrop', 337)"))
        self.assertFalse(self.s.ev("NS.ask('Quest data', 'randomDrop', 96137)"))


class StaleTests(Base):                                                            # JOURNEY-18a (12-01)
    # "i was not in elywnn forest when that plan was made"; "the desktop app always thinks i'm one level lower"
    def asked(self):
        return self.s.pyev("NS.ask('Leveling', 'debug')").get('askedWhy') or ''

    def test_a_plan_made_from_another_zone_asks_again_from_here(self):
        self.s.run(STALE)
        self.mode()
        self.s.run('NS.ask("Leveling", "steps")')
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertIn('older save (level 2, Westfall); you are in', self.asked())
        self.assertTrue([n for n in self.s.pyev('NS.needs.list()') or [] if n['key'] == 'sync'])
        self.assertIn('starts where you were, not where you are', ' '.join(self.s.pyev('fake.chat') or []))

    def test_a_syncs_plan_from_where_he_was_a_minute_ago_is_kept(self):            # JOURNEY-18b (12-02)
        # "i'm stuck in a loop constantly sync 1 of 2 and 2 of 2": Sync 1 in Dun Morogh, Sync 2 in Ironforge
        self.s.run(STALE.replace("zone = 'Westfall'}", "zone = 'Westfall', at = 10}"))
        self.mode()
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertNotIn('older save', self.asked())
        self.assertFalse([n for n in self.s.pyev('NS.needs.list()') or [] if n['key'] == 'sync'])

    def test_a_plan_made_at_a_lower_level_asks_again(self):
        self.s.run(HERE)
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.mode()
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertIn('older save (level 2, Elwynn Forest); you are level 3', self.asked())

    def test_a_plan_from_where_he_stands_is_kept(self):
        self.s.run(HERE)
        self.mode()
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertNotIn('older save', self.asked())

    def test_finish_this_zone_is_picked_from_the_menu_and_asks_again_where_it_opens_more(self):   # JOURNEY-33 (12-02)
        # "i'd like to finish all of duskwood which includes killing Mor'Ladim"
        self.s.run(HERE)
        self.mode()
        pick = MENU_ITEM % 'Finish this zone: Elwynn Forest'
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f'{pick} ~= nil'))
        self.s.run(f'fake.click({pick})')
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'focus')")['map'], 1429)
        self.assertEqual(self.asked(), 'you asked, from where you stand')
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Stop finishing Elwynn Forest'} ~= nil"))
        # the plan says the zone opens more at level 3: reaching it asks a new plan once
        self.s.run("NS.journeys[NS.game.me()].focus = {map = 1429, zone = 'Elwynn Forest', next = 3}")
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertIn('Elwynn Forest opens more at level 3', self.asked())

    def test_come_back_to_this_zone_asks_the_level_and_is_taken_back(self):   # JOURNEY-33a (12-13), 33b (12-16)
        # "we are stuck with you sending us to wetlands why do we not have OPTIONS, there is nothing in wetlands"; then
        # "change 'skip this zone' for 'come back to this zone, too hard' and ask when i want to come back and give me an
        # option for the level of the quests on average i have to comple for the REST of the zone"
        import re
        self.s.run(HERE)
        self.mode()
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Skip this zone'} == nil"))
        pick = MENU_ITEM % 'Come back to this zone, too hard: Elwynn Forest...'
        self.assertTrue(self.s.ev(f'{pick} ~= nil'))
        self.s.run(f'fake.click({pick})')
        self.assertEqual(self.s.ev('ForeverSquireRowMenu.lines[1]:GetText()'), 'Come back to Elwynn Forest at')
        head = self.s.ev('ForeverSquireRowMenu.lines[2]:GetText()')
        m = re.match(r'^The rest of Elwynn Forest: (\d+) quests, level (\d+) on average \((\d+) to (\d+)\)$', head)
        self.assertTrue(m, head)
        avg = int(m.group(2))
        left = self.s.pyev("NS.ask('Leveling', 'zoneLevels', 1429, 'Elwynn Forest')")['left']
        self.assertEqual((left['n'], left['avg']), (int(m.group(1)), avg))
        shown = self.s.pyev('(function() local t = {} for _, b in ipairs(ForeverSquireRowMenu.items) do '
                            'if b:IsShown() then t[#t + 1] = b.text:GetText() end end return t end)()')
        mark = ' (the rest of Elwynn Forest, on average)'
        want = ['Level %d%s' % (n, mark if n == avg else '') for n in (3, 4, 5, max(avg, 6))]
        self.assertEqual(shown, want)
        self.s.run('(function() for _, b in ipairs(ForeverSquireRowMenu.items) do '
                   'if b:IsShown() and b.text:GetText():find("Level 4", 1, true) == 1 then fake.click(b) end end end)()')
        self.s.frame(3)
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'skips')"), {1429: {'zone': 'Elwynn Forest', 'til': 4}})
        self.assertEqual(self.asked(), 'you asked, from where you stand')
        self.assertIn('Too hard for now: Elwynn Forest waits until level 4', ' '.join(self.s.pyev('fake.chat') or []))
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Come back to this zone'} == nil"))
        back = MENU_ITEM % 'Ready now: Elwynn Forest (put off to level 4)'
        self.assertTrue(self.s.ev(f'{back} ~= nil'))
        self.s.run(f'fake.click({back})')
        self.s.frame(3)
        self.assertFalse(self.s.pyev("NS.ask('Leveling', 'skips')"))
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_a_capital_is_no_zone_to_finish_or_put_off(self):                  # JOURNEY-33c (12-16)
        # "Stormwind isn't a zone"
        self.s.run(HERE)
        self.mode()
        self.s.run("NS.ask('Leveling', 'setSkip', 1431, 'Duskwood', true, 30)")
        self.s.run('fake.pos = {map = 1453, x = 0.62, y = 0.70}')
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.frame(2)
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Finish this zone'} == nil"))
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Come back to this zone'} == nil"))
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Ready now: Duskwood (put off to level 30)'} ~= nil"))
        self.s.run(f'fake.click({MENU})')
        self.s.run('fake.pos = {map = 1429, x = 0.4892, y = 0.4170}')                    # Elwynn Forest: a zone
        self.s.fire('ZONE_CHANGED_NEW_AREA')
        self.s.frame(2)
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Finish this zone: Elwynn Forest'} ~= nil"))
        self.assertTrue(self.s.ev(f"{MENU_ITEM % 'Come back to this zone, too hard: Elwynn Forest...'} ~= nil"))

    def test_a_zone_put_off_comes_back_at_its_level(self):                     # JOURNEY-33b (12-16)
        self.s.run(HERE)
        self.mode()
        self.s.run("NS.ask('Leveling', 'setSkip', 1429, 'Elwynn Forest', true, 3)")
        self.assertEqual(self.s.pyev("NS.ask('Leveling', 'skips')"), {1429: {'zone': 'Elwynn Forest', 'til': 3}})
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertFalse(self.s.pyev("NS.ask('Leveling', 'skips')"))
        self.assertIn('Elwynn Forest, put off as too hard, is back in your plan at level 3 (JOURNEY-33b).',
                      ' '.join(self.s.pyev('fake.chat') or []))
        self.assertEqual(self.asked(), 'Elwynn Forest is back at level 3')

    def test_the_rest_of_a_zone_leaves_out_what_is_done_dropped_or_only_talk(self):   # JOURNEY-33b (12-16)
        def left(done=(), dropped=()):
            d = ', '.join('[%d] = true' % q for q in done)
            x = ', '.join('[%d] = 1' % q for q in dropped)
            return self.s.pyev("NS.ask('Quest data', 'zoneLeft', 1429, {level = 2, raceId = 7, classId = 8, "
                               "done = {%s}, dropped = {%s}})" % (d, x))
        base = left()
        self.assertTrue(base and base['n'] > 1, base)
        self.assertEqual(left(done=[7])['n'], base['n'] - 1)                     # Kobold Camp Cleanup: kills
        self.assertEqual(left(dropped=[7])['n'], base['n'] - 1)
        self.assertEqual(left(done=[783])['n'], base['n'])                       # A Threat Within: a talk, never counted
        self.assertIsNone(self.s.pyev("NS.ask('Quest data', 'zoneLeft', 999999, {level = 2})"))

    # JOURNEY-10e (12-11, after the Stranglethorn walk was smoothed: "ok but then does that mean all our journeys are old";
    # "yes"): a plan made under older route rules is asked again once; one that comes in still older is kept
    def test_a_plan_made_before_the_route_fixes_is_asked_again_once(self):
        def syncs():
            return [n for n in self.s.pyev('NS.needs.list()') or [] if n['key'] == 'sync']
        self.s.run(OLD_ROUTE)
        self.mode()
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertEqual(self.asked(), "it was made before the planner's latest route fixes")
        self.assertTrue(syncs())
        self.assertIn("New leveling path from here: it was made before the planner's latest route fixes",
                      ' '.join(self.s.pyev('fake.chat') or []))
        self.s.run('NS.journeys[NS.game.me()].stamp = 26')                    # the app's answer, still of no route
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertFalse(syncs())                                              # kept: never asked again
        self.s.run('NS.journeys[NS.game.me()].stamp = 27; NS.journeys[NS.game.me()].route = nil')
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertFalse(syncs())

    def test_a_plan_made_under_the_latest_route_rules_asks_nothing(self):      # JOURNEY-10e
        self.s.run(OLD_ROUTE.replace('stamp = 25', 'stamp = 25, route = %d' % squire_route()))
        self.mode()
        self.s.fire('QUEST_LOG_UPDATE')
        self.s.frame(3)
        self.assertNotIn('route fixes', self.asked())
        self.assertFalse([n for n in self.s.pyev('NS.needs.list()') or [] if n['key'] == 'sync'])

    def test_the_menu_asks_a_new_path_from_here(self):
        self.mode()
        self.s.run(f'fake.click({MENU})')
        self.assertTrue(self.s.ev(f'{NEW_PATH} ~= nil'))
        self.s.run(f'fake.click({NEW_PATH})')
        self.s.frame(3)
        self.assertEqual(self.asked(), 'you asked, from where you stand')
        sync = [n['need'] for n in self.s.pyev('NS.needs.list()') or [] if n['key'] == 'sync']
        self.assertEqual(sync[0]['words'], 'Sync 1 of 2: reload so the app can plan your leveling path from where you stand')


class OptionalTests(Base):
    def test_an_optional_objective_is_never_the_work(self):                      # QUEST-31 (11-30)
        # Blood Tithe: "Find Aamelia Windfield" is the quest; "Listen to Alvarion Windfield's Story (Optional)" is not
        self.log("fake.questLog = {{id = 92679, title = 'Blood Tithe', level = 9, objs = {"
                 "{type = 'monster', text = 'Find Aamelia Windfield: 0/1', numRequired = 1, numFulfilled = 0, finished = false}, "
                 "{type = 'monster', text = \"Listen to Alvarion Windfield's Story (Optional): 0/1\", numRequired = 1, "
                 "numFulfilled = 0, finished = false}}}}")
        self.assertTrue(self.s.ev("NS.ask('Quests', 'objectiveDone', 92679, 'Alvarion Windfield')"))
        self.assertFalse(self.s.ev("NS.ask('Quests', 'objectiveDone', 92679, 'Aamelia Windfield')"))
        e = self.s.pyev("NS.ask('Quests', 'quest', 92679)")
        self.assertEqual([bool(o.get('optional')) for o in e['objs']], [False, True])


class ClosedCrumbTests(Base):                                                      # QUEST-07e1 (12-08)
    # "Deliveries to Sven is not available only The Hermit quest": Thumpwell took Sven's Revenge straight from Sven after the
    # plan was made; its breadcrumb still led at Elaine Carevin
    def setup_more(self):
        self.s.run('fake.me.level = 21; fake.pos = {map = 1431, x = 0.752, y = 0.488}')
        self.s.run("""local v = NS.journeys['%s'].visits[1]; v.map = 1431; v.zone = 'Duskwood'; v.steps = {
            {kind = 'pick', q = 164, title = 'Deliveries to Sven', who = 'Elaine Carevin', npc = 633, map = 1431, x = 75.3, y = 48.8, t = 10, lvl = 21},
            {kind = 'pick', q = 165, title = 'The Hermit', who = 'Elaine Carevin', npc = 633, map = 1431, x = 75.3, y = 48.8, t = 20, lvl = 21},
            {kind = 'turn', q = 164, title = 'Deliveries to Sven', who = 'Sven Yorgen', npc = 311, map = 1431, x = 7.8, y = 34.0, t = 600, lvl = 21},
        }; NS.journeys['%s'].visits[2].steps = {}""" % (ME, ME))

    def words(self):
        return [r['words'] for r in self.leveling()]

    def test_a_breadcrumb_whose_quest_he_took_is_left_out_with_its_turn_in(self):
        self.log("fake.questLog = {{id = 95, title = \"Sven's Revenge\", level = 25, complete = true, objs = {}}}")
        self.mode()
        words = self.words()
        self.assertFalse([w for w in words if 'Deliveries to Sven' in w], words)
        self.assertTrue(words[0].startswith('Pick up [25] The Hermit'), words)
        self.assertEqual(self.s.pyev("NS.ask('Quests', 'stepHold', 'pick', 164, 633)"), 'pass')
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_with_its_quest_not_taken_the_breadcrumb_leads(self):
        self.log('fake.questLog = {}')
        self.mode()
        self.assertTrue(self.words()[0].startswith('Pick up [23] Deliveries to Sven'), self.words())
        self.assertIsNone(self.s.pyev("NS.ask('Quests', 'stepHold', 'pick', 164, 633)"))


class FlightPathBesideTests(Base):                                                 # JOURNEY-16a (12-08)
    # "why didn't have you hae me pick up the unkown flight path in duskwood ?": the plan put Darkshire's 29th, by Madame
    # Eva, while he stood beside Felicia Maline
    def setup_more(self):
        self.s.run('fake.me.level = 21; fake.pos = {map = 1431, x = 0.772, y = 0.445}')       # beside Felicia Maline
        self.s.run('fake.maps[1431] = {0, -11517, -1867, -9717, 833}')                    # Duskwood (Shortest Path's)
        self.s.run("""local v = NS.journeys['%s'].visits[1]; v.map = 1431; v.zone = 'Duskwood'; v.steps = {
            {kind = 'pick', q = 226, title = 'Wolves at Our Heels', who = 'Lars', npc = 893, map = 1431, x = 7.71, y = 33.2, t = 10, lvl = 21},
            {kind = 'turn', q = 226, title = 'Wolves at Our Heels', who = 'Lars', npc = 893, map = 1431, x = 7.71, y = 33.2, t = 900, lvl = 21},
            {kind = 'learn', title = 'the flight path', who = 'Felicia Maline', npc = 2409, node = 'Darkshire, Duskwood', map = 1431, x = 77.49, y = 44.29, t = 1000, lvl = 21},
        }; NS.journeys['%s'].visits[2].steps = {}""" % (ME, ME))

    def words(self):
        return [r['words'] for r in self.leveling()]

    def test_a_flight_path_beside_him_comes_first_wherever_the_plan_put_it(self):
        self.mode()
        self.assertEqual(self.words()[0], 'Learn the flight path · Felicia Maline')
        self.s.run("for m in NS.each() do if m.name == 'Travel' then m:charSaved().known = "
                   "{['Darkshire, Duskwood'] = true} end end")
        self.s.run("NS.bus.publish('Travel.learned', 'Darkshire, Duskwood')")
        self.s.frame(3)
        words = self.words()
        self.assertFalse([w for w in words if w.startswith('Learn the flight path')], words)
        self.assertTrue(words[0].startswith('Pick up [21] Wolves at Our Heels'), words)
        self.assertEqual(self.s.pyev('NS.errors') or [], [])

    def test_on_the_way_into_town_too(self):                                          # ROUTE-16's 500 yd
        self.s.run('fake.pos = {map = 1431, x = 0.7375, y = 0.4348}')                       # at Chef Grual, ~100 yd
        self.s.fire('ZONE_CHANGED')
        self.mode()
        self.assertEqual(self.words()[0], 'Learn the flight path · Felicia Maline')

    def test_far_from_it_the_plan_keeps_its_place(self):
        self.s.run('fake.pos = {map = 1431, x = 0.10, y = 0.33}')                           # by Lars, far west
        self.s.fire('ZONE_CHANGED')
        self.mode()
        self.assertTrue(self.words()[0].startswith('Pick up [21] Wolves at Our Heels'), self.words())


class GameWordsTests(Base):                                                       # QUEST-06w (12-03)
    # "for quests like these the todo doesn't tell me anything but the quest does. put what the quest wants somewhere so
    # i actually know what it is i'm supposed to do": The Great Outdoors led as "Basic Campfire 0/1"
    def setup_more(self):
        self.s.run("""NS.journeys['%s'].visits[1].steps = {
            {kind = 'obj', q = 97277, title = 'The Great Outdoors', what = 'Basic Campfire', okind = 'object', map = 1429, x = 50, y = 40, t = 10, lvl = 2},
            {kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', okind = 'monster', map = 1429, x = 50, y = 36.8, t = 400, lvl = 2},
        }""" % ME)
        self.s.run("fake.questLog = {{id = 97277, title = 'The Great Outdoors', level = 6, "
                   "goal = \"Sit near Eric's Basic Campfire and wait until you receive the Boosted Rest buff.\", objs = {"
                   "{type = 'event', text = 'Sit near the campfire (Optional)', numRequired = 1, numFulfilled = 0, finished = false}, "
                   "{type = 'event', text = 'Gain the Boosted Rest buff', numRequired = 1, numFulfilled = 0, finished = false}}}, "
                   "{id = 7, title = 'Kobold Camp Cleanup', level = 2, goal = 'Kill 10 Kobold Vermin.', objs = {"
                   "{type = 'monster', text = 'Kobold Vermin slain: 3/10', numRequired = 10, numFulfilled = 3, finished = false}}}}")

    def test_an_objective_the_data_names_otherwise_is_said_in_the_quests_own_words(self):
        self.mode()
        rows = self.leveling()
        self.assertEqual(rows[0]['words'], 'Gain the Boosted Rest buff · [6] The Great Outdoors')
        self.assertEqual(rows[0]['goal'], "Sit near Eric's Basic Campfire and wait until you receive the Boosted Rest buff.")
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertEqual(hud['line1'], 'Gain the Boosted Rest buff')
        kobold = [r['words'] for r in rows if 'Kobold Camp Cleanup' in r['words']]
        self.assertEqual(kobold, ['Kobold Vermin 3/10 · [2] Kobold Camp Cleanup'])        # the data's name is the game's

    def test_two_quests_with_the_same_words_are_a_client_that_gives_none(self):
        self.log("fake.questLog = {{id = 1, title = 'A', level = 1, goal = 'Same.', objs = {}}, "
                 "{id = 2, title = 'B', level = 1, goal = 'Same.', objs = {}}}")
        self.assertIsNone(self.s.pyev("NS.ask('Quests', 'quest', 1)").get('goal'))


# UI-67d (12-05, the Maclures' field: "we are picking up these flowers and need 18, it doesn't show this quest anywhere in
# our tracker?"): An Enticing Offer's Duskweed Petal step planned after three others
NEAR_JOURNEY = """
NS.journeys = {['%s'] = {stamp = 22, made = 100, from = {level = 9, xp = 100}, to = 10, visits = {
  {map = 1429, zone = 'Elwynn Forest', lvlIn = 9, lvlOut = 10, mins = 30, steps = {
    {kind = 'turn', q = 783, title = 'A Threat Within', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 20, lvl = 9},
    {kind = 'pick', q = 47, title = 'Gold Dust Exchange', who = 'Remy Two Times', npc = 241, map = 1429, x = 42.1, y = 67.3, t = 900, lvl = 9},
    {kind = 'pick', q = 15, title = 'Investigate Echo Ridge', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 910, lvl = 9},
    {kind = 'pick', q = 18, title = 'Brotherhood of Thieves', who = 'Deputy Willem', npc = 823, map = 1429, x = 48.17, y = 42.94, t = 920, lvl = 9},
    {kind = 'obj', q = 99130, title = 'An Enticing Offer', what = 'Duskweed Petal', okind = 'item', oi = 2, map = 1429, x = 41.6, y = 86.5, t = 5823, lvl = 10},
    {kind = 'turn', q = 99130, title = 'An Enticing Offer', who = 'Remy Two Times', npc = 241, map = 1429, x = 42.14, y = 67.26, t = 6006, lvl = 10},
  }},
}}}
""" % ME
LOG_OFFER = ("fake.questLog = {{id = 783, title = 'A Threat Within', level = 1, complete = true, objs = {}}, "
             "{id = 99130, title = 'An Enticing Offer', level = 7, objs = {{type = 'item', text = 'Vial of Animal Blood: 4/6', "
             "numRequired = 6, numFulfilled = 4, finished = false}, {type = 'item', text = 'Duskweed Petal: 12/18', "
             "numRequired = 18, numFulfilled = 12, finished = false}}}}")


class NearTests(Base):
    def setup_more(self):
        self.s.run(NEAR_JOURNEY)
        self.s.run('fake.me.level = 9')

    def test_an_objective_further_on_whose_spawns_are_here_is_on_your_way(self):
        self.s.run('fake.pos = {map = 1429, x = 0.418, y = 0.866}')                     # in the Maclures' field
        self.s.fire('ZONE_CHANGED')
        self.s.advance(1)
        self.s.run("NS.setSetting('Leveling', 'showSteps', 1)")                         # its step not among those shown
        self.log(LOG_OFFER)
        self.mode()
        rows = self.leveling()
        way = [r for r in rows if r.get('section') == 'way']
        self.assertEqual([r['words'] for r in way], ['Overgrown Duskweed 12/18'], [r['words'] for r in rows])
        self.assertIn('Loot Duskweed Petal 12/18 from Overgrown Duskweed', way[0]['why'])
        self.assertIsNone(way[0].get('place'))
        self.assertTrue(way[0]['wait'])
        self.assertNotEqual(rows[0].get('section'), 'way')
        self.s.run('fake.pos = {map = 1429, x = 0.4892, y = 0.4170}')                   # he walks back to McBride's
        self.s.fire('PLAYER_STARTED_MOVING')
        self.s.advance(3)
        self.s.fire('PLAYER_STOPPED_MOVING')
        self.s.advance(3)
        self.s.frame(3)
        way = [r for r in self.leveling() if r.get('section') == 'way']
        self.assertEqual(way, [])
        self.assertEqual(self.s.pyev('NS.errors') or [], [])


class WayInTests(Base):                                                           # ROUTE-25 (12-03)
    # "i need to be able to right click something and add the 'entry point' or 'entrance' or something. i'm running ALL
    # over the place in this starting zone just trying to find cave entrances"; "that way for future characters i know
    # where to exactly go for the quest"
    def setup_more(self):
        self.s.run("""NS.journeys['%s'].visits[1].steps = {
            {kind = 'obj', q = 7, title = 'Kobold Camp Cleanup', what = 'Kobold Vermin', okind = 'monster', map = 1429, x = 50, y = 36.8, t = 400, lvl = 2},
            {kind = 'turn', q = 7, title = 'Kobold Camp Cleanup', who = 'Marshal McBride', npc = 197, map = 1429, x = 48.92, y = 41.61, t = 500, lvl = 3},
        }""" % ME)
        self.s.run("fake.questLog = {{id = 7, title = 'Kobold Camp Cleanup', level = 2, objs = {{type = 'monster', "
                   "text = 'Kobold Vermin slain: 0/10', numRequired = 10, numFulfilled = 0, finished = false}}}}")

    def pick(self, choice, key='step1'):
        self.s.run(f"NS.bus.publish('Companion.rowMenuPick', 'Way in', 'Leveling', '{key}', '{choice}')")
        self.s.frame(3)

    def menu(self, key='step1'):
        m = self.s.pyev(f"NS.ask('Way in', 'rowMenu', {{owner = 'Leveling', key = '{key}'}})") or {}
        return [i['id'] for i in m.get('items') or []]

    def walk(self, x, y, indoors=False):
        self.s.run(f"fake.pos = {{map = 1429, x = {x}, y = {y}}}; fake.indoors = {'true' if indoors else 'false'}")
        self.s.fire('ZONE_CHANGED_INDOORS')
        self.s.advance(2)
        self.s.frame(3)

    def step1(self):
        return {r['key']: r for r in self.leveling()}['step1']

    def test_a_marked_entrance_leads_while_outside_and_the_quest_inside(self):
        self.mode()
        self.assertEqual(self.menu(), ['mark'])
        self.walk(0.47, 0.40)                                          # at the cave's mouth
        self.pick('mark')
        self.assertEqual(self.menu(), ['mark', 'remove'])
        self.assertTrue(any('Entrance marked for Kobold Vermin' in c for c in self.s.pyev('fake.chat')))
        self.walk(0.40, 0.60)                                          # far away, outdoors
        row = self.step1()
        self.assertTrue(row['words'].startswith('Entrance: '), row['words'])
        self.assertEqual((row['place']['x'], row['place']['y']), (47.0, 40.0))
        hud = self.s.pyev("NS.ask('Leveling', 'hudQuest')")
        self.assertTrue(hud['line1'].startswith('Entrance: '))
        self.assertEqual(hud['spots'][0]['x'], 47.0)
        self.walk(0.475, 0.39, indoors=True)                           # inside: the quest leads again
        row = self.step1()
        self.assertFalse(row['words'].startswith('Entrance'), row['words'])
        self.assertNotEqual((row['place']['x'], row['place']['y']), (47.0, 40.0))

    def test_a_cave_the_game_calls_outdoors_leads_on_once_he_has_been_through_it(self):     # ROUTE-25a (12-03)
        # "i've marked the entrance to the quest but now it just keeps telling me to go back to the entrance"
        self.mode()
        self.walk(0.47, 0.40)
        self.pick('mark')
        self.walk(0.485, 0.385)                                        # well in past the mouth, never "indoors"
        self.assertFalse(self.step1()['words'].startswith('Entrance'))
        self.s.run("NS.bus.publish('Way in.changed')")                 # a reload's worth: kept for the character
        self.s.frame(3)
        self.assertFalse(self.step1()['words'].startswith('Entrance'))
        self.walk(0.40, 0.60)                                          # left for good: the entrance leads again
        self.assertTrue(self.step1()['words'].startswith('Entrance: '))
        self.walk(0.472, 0.401)                                        # back at the mouth: in it goes
        self.assertFalse(self.step1()['words'].startswith('Entrance'))

    def test_a_mark_is_the_accounts_and_can_be_removed(self):
        self.mode()
        self.walk(0.47, 0.40)
        self.pick('mark')
        self.assertEqual(self.s.pyev("NS.ask('Way in', 'debug')")['count'], 1)
        self.pick('remove')
        self.assertEqual(self.s.pyev("NS.ask('Way in', 'debug')")['count'], 0)
        self.walk(0.4892, 0.4170)
        self.assertFalse(self.step1()['words'].startswith('Entrance'))


    def test_a_way_in_learned_from_his_walks_leads_until_he_removes_it(self):          # ROUTE-27a (12-15)
        # "no just start tracking where i walk"
        self.s.run("NS.fromApp = {data = {waysIn = {{map = 1429, x = 47, y = 40, n = 3, id = 'walks:1429:47.0:40.0', "
                   "to = {map = 1429, x = 47.6, y = 36.4}}}}}")   # where its row leads
        self.mode()
        self.walk(0.40, 0.60)
        row = self.step1()
        self.assertTrue(row['words'].startswith('Entrance: '), row['words'])
        self.assertEqual((row['place']['x'], row['place']['y']), (47.0, 40.0))
        self.assertIn('learned from your own walks (3 went through it)', row['why'])
        self.assertEqual(self.s.pyev("NS.ask('Way in', 'debug')")['learned'], 1)
        self.walk(0.47, 0.40)                                          # through it: the quest leads (ROUTE-25a)
        self.assertFalse(self.step1()['words'].startswith('Entrance'))
        self.walk(0.40, 0.60)
        self.assertTrue(self.step1()['words'].startswith('Entrance: '))
        self.assertEqual(self.menu(), ['mark', 'remove'])
        self.pick('remove')                                            # his word: it stays out
        self.walk(0.40, 0.61)
        self.assertFalse(self.step1()['words'].startswith('Entrance'))
        self.assertEqual(self.s.pyev("NS.ask('Way in', 'debug')")['learned'], 0)


class LogTests(Base):
    def test_a_level_reached_is_logged_against_the_plan(self):
        self.mode()
        self.s.advance(120)
        self.s.run('fake.me.level = 3')
        self.s.fire('PLAYER_LEVEL_UP', 3)
        self.s.advance(1)
        lines = self.s.pyev("NS.ask('Leveling', 'planLog')")
        self.assertEqual(len(lines), 1)
        self.assertTrue(lines[0].startswith('Level 2: planned '), lines)

    def test_the_flight_maps_prices_are_kept(self):
        self.s.run("fake.taxi = {{'Stormwind, Elwynn', 'CURRENT', 0}, {'Sentinel Hill, Westfall', 'REACHABLE', 60}}")
        self.s.fire('TAXIMAP_OPENED')
        self.s.advance(1)
        costs = self.s.pyev('ForeverSquireDB.modules.Leveling.account.flightCosts')
        self.assertEqual(costs, {'Stormwind, Elwynn>Sentinel Hill, Westfall': 60})


class PaceRestTests(Base):
    def kill(self, xp, rested_after):
        self.s.run("fake.units.target = {name = 'Kobold Vermin', level = 2, hp = 50, hpMax = 50}")
        self.s.fire('PLAYER_TARGET_CHANGED')
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.advance(5)
        self.s.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Kobold Vermin dies, you gain %d experience.' % xp)
        self.s.run('fake.me.xp = fake.me.xp + %d; fake.me.rested = %d' % (xp, rested_after))
        self.s.fire('PLAYER_XP_UPDATE', 'player')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.advance(20)

    def test_the_rested_pool_a_kill_spent_is_kept_and_his_kills_say_where_they_pay(self):
        self.s.run('fake.me.rested = 1000')
        self.s.run("NS.bus.publish('Core.ready')")
        self.s.advance(1)
        pool = 1000
        for _ in range(5):
            pool -= 45
            self.kill(90, pool)
        f = self.s.pyev("NS.ask('Pace', 'record').fights")[-1]
        self.assertEqual((f['x'], f['rp']), (90, 45))
        self.assertTrue(self.s.ev("NS.ask('Pace', 'paysAt', 2, 0, false)"))
        self.assertIsNone(self.s.ev("NS.ask('Pace', 'paysAt', 2, -7, false)"))
        self.assertAlmostEqual(self.s.ev("NS.ask('Pace', 'killShare', 0)"), 45 / 55.0, places=3)

    def fight(self, gap, secs, die=False):
        self.s.run("fake.units.target = {name = 'Mob', level = fake.me.level + %d, hp = 50, hpMax = 50}" % gap)
        self.s.fire('PLAYER_TARGET_CHANGED')
        self.s.fire('PLAYER_REGEN_DISABLED')
        self.s.advance(secs)
        if die:
            self.s.fire('PLAYER_DEAD')
        else:
            self.s.fire('CHAT_MSG_COMBAT_XP_GAIN', 'Mob dies, you gain 50 experience.')
            self.s.run('fake.me.xp = fake.me.xp + 50')
            self.s.fire('PLAYER_XP_UPDATE', 'player')
        self.s.fire('PLAYER_REGEN_ENABLED')
        self.s.advance(30)
        if die:
            self.s.fire('PLAYER_ALIVE')

    def cap(self):
        return self.s.ev("NS.ask('Pace', 'cap')")

    def test_the_fight_cap_moves_up_once_his_kills_at_it_are_easy(self):
        self.s.run('fake.me.xpMax = 100000')
        self.assertEqual(self.cap(), 2)
        for _ in range(5):
            self.fight(0, 10)
        for _ in range(9):
            self.fight(2, 12)
        self.assertEqual(self.cap(), 2)                            # 9 kills: not yet enough
        self.fight(2, 12)
        self.assertEqual(self.cap(), 3)                            # 10 kills in 120% of his own level's time
        self.assertTrue(any('fight cap is now +3' in c for c in self.s.pyev('fake.chat')))
        for _ in range(10):
            self.fight(3, 25)
        self.assertEqual(self.cap(), 3)                            # 250%: not easy, it stays
        last = self.s.pyev("NS.ask('Pace', 'debug').cap.last")
        self.assertEqual((last['gap'], last['kills'], last['easy']), (3, 10, False))

    def test_a_death_at_the_cap_keeps_it(self):
        self.s.run('fake.me.xpMax = 100000')
        for _ in range(5):
            self.fight(0, 10)
        self.fight(2, 12, die=True)
        for _ in range(10):
            self.fight(2, 12)
        self.assertEqual(self.cap(), 2)
        self.s.run("NS.setSetting('Pace', 'capDeaths', 1)")       # his to tune
        self.fight(2, 12)
        self.assertEqual(self.cap(), 3)

    def test_a_logout_that_no_longer_answers_keeps_the_last_bar(self):
        self.s.run('fake.me.xp = 0; fake.me.xpMax = 0; fake.me.rested = nil')
        self.s.fire('PLAYER_LOGOUT')
        me = self.s.pyev("ForeverSquireDB.modules.Characters.chars['%s']" % ME)
        self.assertEqual((me['xp'], me['xpMax']), (100, 400))


class ReadyNoteTests(SquireCase):
    """JOURNEY-01 (11-29): alone, the dungeon's run stays a note in the list that names his partner."""

    def test_the_ready_note_names_his_partner_when_he_plays_alone(self):
        s = self.make(plugs=['QuestieData', 'GuideData', 'DungeonData'])
        s.run("fake.me.level = 26; fake.me.race = {'Human', 'Human', 1}; fake.me.class = {'Warrior', 'WARRIOR', 1}; "
              "fake.pos = {map = 1436, x = 0.30, y = 0.40}")
        s.run('fake.completed = {303}; fake.questLog = {' + ', '.join(
            "{id = %d, title = 'q%d', level = 26, objs = {}}" % (i, i) for i in (386, 377, 387, 388, 378)) + '}')
        s.login()
        s.advance(4)
        s.run("fake.joinParty('Lenna', 'Marvel', {level = 26})")
        hello = '\t'.join(['H', '1', 'WARRIOR', '1', '1', '26', '0', '100', '1436', '50.0', '50.0', '0', '0', '0',
                           'Lenna Marvel-R', '0'])
        s.fire('CHAT_MSG_ADDON', 'FSQ1', hello, 'PARTY', 'Lenna Marvel')
        s.frame(3)
        s.run('fake.leaveParty()')
        s.fire('GROUP_ROSTER_UPDATE')
        s.fire('QUEST_LOG_UPDATE')
        s.frame(3)
        s.run("NS.bus.publish('Companion.mode', 'Leveling')")
        s.frame(3)
        rows = [r for r in s.pyev("(NS.ask('Director', 'list'))") or [] if r['owner'] == 'Dungeons']
        self.assertTrue(any(r['words'].startswith('The Stockade is ready, best with Lenna') for r in rows), rows)


if __name__ == '__main__':
    unittest.main()
