"""Every data plug's contract on the data the project carries (squire/spec/data-plugs.md): its stamp names its source,
it answers what its source holds, and what its data lacks is nothing, never an error. Each class loads only its own
plug and data, so a change to one plug runs its own tests in a second."""
import unittest

from harness import ADDON, SquireCase, Squire

import sys
from harness import ROOT
sys.path.insert(0, str(ROOT))
from forever import squire_sources as SS  # noqa: E402

# plug file, module name, an ask that has no answer for each of its asks, the source the stamp names
PLUGS = [
    ('QuestieData', 'Quest data', ["'quest', 999999999", "'npc', -1", "'mob', 'x'", "'item', nil", "'startsFrom', 1",
                                   "'droppers', 999999999", "'zone', -5", "'dungeonOf', 999999999", "'stories', -1",
                                   "'giversOn', 999999"], 'QuestieDB'),
    ('DungeonData', 'Dungeon data', ["'dungeon', 'Atlantis'", "'byInstance', 1", "'chain', 1", "'start', 1",
                                     "'questsOf', 'Atlantis'", "'entrance', nil"], 'ForeverDungeonJournal'),
    ('GatherData', 'Gather data', ["'spots', 'mine', 1", "'spots', 'gems', 1429", "'maps', 'wood'"], 'GatherMate2_Data'),
    ('TrainingData', 'Trainer data', ["'lesson', 'BARD', 1", "'lesson', 'MAGE', 1", "'upTo', 'BARD', 60"], 'WhatsTraining'),
    ('TaxiData', 'Route data', ["'node', 99999", "'teleport', 1"], 'ShortestPathForever'),
    ('RecipeData', 'Recipe data', ["'recipe', 999999999", "'taughtBy', nil", "'recipes', 'Basket Weaving'"], 'OneForAll'),
    ('GearWeights', 'Gear weights', ["'weights', 'BARD', nil, 10", "'specs', 'BARD'", "'weights', 'MAGE', 'Underwater', 60",
                                     "'statKey', 'ITEM_MOD_LUCK'"], 'OneForAll'),
    ('ItemList', 'Item data', ["'item', nil", "'item', 'x'", "'item', 999999999", "'name', nil"], 'VMaNGOS'),
    ('FarmData', 'Drops', ["'droppers', 999999999", "'unit', -1", "'zone', 9999"], 'pfQuest'),
    ('GuideData', 'World', ["'npc', -1", "'sells', -1", "'vendorsOf', 999999999", "'places', 'spaceport'"], 'pfQuest+VMaNGOS'),
    ('PriceData', 'Prices', ["'price', 'x'", "'salesProof', 'x'", "'buyList', 'EU:Nowhere:Horde'"], 'our scans'),
]

# The prices are each PC's own (the app writes them); the project carries a placeholder, so the tests use this.
from forever import squire_prices  # noqa: E402
MARKET = 'US:CAMWOW US2 Realm 3 PvE:Alliance'
SAMPLE = {MARKET: {'2589': {'ref': 120, 'normal': 110, 'low7': 95, 'qty': 400, 'listings': 30, 'sellers': 9, 'at': 1795800000,
                            'c': 2, 'sales7': 31, 'sold7': 140, 'soldDays': 6, 'soldP': 100, 'lvl': 0, 'q': 1, 'p5': 60}}}


def squire_with(file):
    s = Squire(plugs=[file])
    if file == 'PriceData':
        s.module(squire_prices.text(SAMPLE, {MARKET: [{'key': '2589', 'qty': 20}]}), name='Data/PriceData.lua')
    return s


class ContractTests(SquireCase):
    def test_every_plug_names_the_data_it_answers_from(self):
        for file, module, _, source in PLUGS:
            s = squire_with(file)
            s.login()
            stamp = s.ev(f"NS.ask('{module}', 'stamp')")
            self.assertTrue(stamp and stamp.startswith(source + ' '), f'{module}: {stamp}')
            if file != 'PriceData':
                built = SS.read_stamp(ADDON / 'Data' / f'{file}.lua')
                self.assertEqual(stamp, f'{built[0]} {built[1]} ({built[2]})', module)

    def test_what_its_data_lacks_is_nothing_never_an_error(self):
        for file, module, asks, _ in PLUGS:
            s = squire_with(file)
            s.login()
            for ask in asks:
                self.assertIsNone(s.ev(f"NS.ask('{module}', {ask})"), f'{module} {ask}')
            self.assertEqual(s.ev(f"NS.state('{module}')"), 'ready', module)

    def test_every_plug_in_the_toc_is_in_this_list(self):
        from harness import toc_files
        plugs = {f[len('Plugs/'):-len('.lua')] for f in toc_files() if f.startswith('Plugs/')}
        self.assertEqual(plugs, {p[0] for p in PLUGS})


class QuestDataTests(SquireCase):
    def setUp(self):
        self.s = Squire(plugs=['QuestieData'])
        self.s.login()

    def test_quests_npcs_and_zones(self):
        s = self.s
        self.assertEqual(s.ev("NS.ask('Quest data', 'quest', 783).n"), 'A Threat Within')
        self.assertEqual(s.ev("NS.ask('Quest data', 'npc', 240).name"), 'Marshal Dughan')
        self.assertEqual(s.ev("NS.ask('Quest data', 'zone', 12).name"), 'Elwynn Forest')
        self.assertGreater(len(s.pyev("NS.ask('Quest data', 'giversOn', 1429)")), 20)

    def test_a_quest_an_item_starts_and_who_drops_the_item(self):
        s = self.s
        dagger = s.ev("NS.ask('Quest data', 'quest', 96137).si[1]")
        self.assertEqual(s.ev(f"NS.ask('Quest data', 'startsFrom', {dagger})"), 96137)          # Ira's Dagger
        stalker = s.ev(f"NS.ask('Quest data', 'droppers', {dagger})[1]")
        self.assertEqual(s.ev(f"NS.ask('Quest data', 'mob', {stalker}).n"), 'Lost Stalker')
        self.assertEqual(len(s.pyev(f"NS.ask('Quest data', 'spots', 'mob', {stalker})")), 40)     # QUEST-20d: 40 a map

    def test_when_a_quest_is_offered(self):
        s = self.s
        human_warrior = 'level = 1, raceId = 1, classId = 1'
        self.assertTrue(s.ev(f"NS.ask('Quest data', 'offeredTo', 783, {{{human_warrior}}})"))
        ok, why = s.ev(f"NS.ask('Quest data', 'offeredTo', 783, {{{human_warrior}, done = {{[783] = true}}}})")
        self.assertFalse(ok)
        self.assertEqual(why, 'done')

    def test_a_quest_that_teaches_a_secondary_is_never_offered(self):
        """QUEST-41 (12-05: "never have a character do a quest or accept any secondary professions"): Camping 101:
        Cooking (Brightwell's, Elwynn, 96626) teaches Cooking; a character without it never gets it."""
        s = self.s
        who = 'level = 6, raceId = 1, classId = 5, done = {[95998] = true}'
        ok, why = s.ev(f"NS.ask('Quest data', 'offeredTo', 96626, {{{who}, skill = function(id) return nil end}})")
        self.assertFalse(ok)
        self.assertEqual(why, 'teaches Cooking, a secondary profession (QUEST-41)')
        ok, why = s.ev(f"NS.ask('Quest data', 'offeredTo', 96626, {{{who}}})")          # skills unread: never either
        self.assertFalse(ok)
        self.assertTrue(s.ev(f"NS.ask('Quest data', 'offeredTo', 96626, "
                             f"{{{who}, skill = function(id) return id == 185 and 5 or nil end}})"))   # the cook keeps his


    def test_a_pvp_quest_is_never_offered(self):
        """QUEST-42 (12-08, Refuge Pointe: "and no PVP quests you just had us pick a couple up"): a battleground's quest
        (its zone Arathi Basin, Alterac Valley or Warsong Gulch, or a battleground faction's reputation) is never his."""
        s = self.s
        who = 'level = 31, raceId = 1, classId = 3'
        ok, why = s.ev(f"NS.ask('Quest data', 'offeredTo', 8167, {{{who}}})")         # The Battle for Arathi Basin! 30-39
        self.assertFalse(ok)
        self.assertEqual(why, 'a PvP quest (QUEST-42)')
        for q in (8167, 8260, 8156, 8105, 7141, 8371):     # Basic Care Package, Resources!, Alterac, Concerted Efforts
            self.assertTrue(s.ev(f"NS.ask('Quest data', 'isPvp', {q})"), q)
        for q in (783, 1384, 681):                         # Elwynn, Desolace's Gelkis, Arathi's Northfold Manor
            self.assertFalse(s.ev(f"NS.ask('Quest data', 'isPvp', {q})"), q)

    def test_the_reputation_a_quest_asks_is_checked_where_his_standing_is_known(self):
        """QUEST-07e, 07e2 (12-08, Lenna sent to Samuel Hawke for a quest asking the League of Arathor's Friendly): Raid on
        the Kolkar (Desolace, 1384) asks the Gelkis Clan's Friendly (92, 3000)."""
        s = self.s
        who = 'level = 31, raceId = 1, classId = 3, done = {[1382] = true}'
        ok, why = s.ev(f"NS.ask('Quest data', 'offeredTo', 1384, {{{who}, rep = function(f) return f == 92 and 4 or nil end}})")
        self.assertFalse(ok)
        self.assertEqual(why, 'needs more reputation')
        self.assertTrue(s.ev(f"NS.ask('Quest data', 'offeredTo', 1384, {{{who}, rep = function(f) return f == 92 and 5 or nil end}})"))
        self.assertTrue(s.ev(f"NS.ask('Quest data', 'offeredTo', 1384, {{{who}, rep = function(f) return nil end}})"))   # unknown
        self.assertIn(92, s.pyev("NS.ask('Quest data', 'repFactions')"))

    def test_skyborne_quests_are_known_and_only_skyborne_take_them(self):
        """DATA-32 (12-14, Grimsby, a gnome, sent to Highlord Bolvar for Exploring the Alliance: "not here, the quest is
        not here"): Forever's Skyborne (race 95) are bit 32 in QuestieDB's race lists; a Skyborne-only quest is in the
        data, and only a Skyborne character takes it."""
        s = self.s
        self.assertEqual(s.ev("NS.ask('Quest data', 'quest', 93963).n"), 'Exploring the Alliance')
        self.assertEqual(s.ev("NS.ask('Quest data', 'quest', 98021).n"), 'Journey to Sentinel Hill')
        self.assertEqual(s.ev("NS.ask('Quest data', 'quest', 93963).p1[1]"), 94947)              # Welcome to Azeroth first
        self.assertTrue(s.ev("NS.ask('Quest data', 'fits', 93963, 95, 3)"))                       # Farstride: Skyborne hunter
        self.assertFalse(s.ev("NS.ask('Quest data', 'fits', 93963, 7, 9)"))                       # Grimsby: gnome warlock
        self.assertTrue(s.ev("NS.ask('Quest data', 'fits', 94894, 95, 3)"))     # every Alliance race and Skyborne's bit
        self.assertTrue(s.ev("NS.ask('Quest data', 'fits', 94894, 7, 9)"))
        grimsby = 'level = 24, raceId = 7, classId = 9, done = {[94947] = true}'
        ok, why = s.ev(f"NS.ask('Quest data', 'offeredTo', 98021, {{{grimsby}}})")
        self.assertEqual((ok, why), (False, 'not for this race or class'))
        farstride = 'level = 13, raceId = 95, classId = 3, done = {[94947] = true}'
        self.assertTrue(s.ev(f"NS.ask('Quest data', 'offeredTo', 98021, {{{farstride}}})"))


class OtherPlugTests(SquireCase):
    def test_dungeons(self):
        s = Squire(plugs=['DungeonData'])
        s.login()
        dm = s.pyev("NS.ask('Dungeon data', 'dungeon', 'The Deadmines')")
        self.assertEqual((dm['lo'], dm['hi'], dm['loc']), (17, 26, 'Moonbrook, Westfall'))
        self.assertEqual(s.ev("NS.ask('Dungeon data', 'byInstance', 36)"), 'The Deadmines')
        self.assertEqual(s.pyev("NS.ask('Dungeon data', 'entrance', 'The Deadmines')")[0], 1436)
        self.assertIn("Hall of Thanes", s.pyev("NS.ask('Dungeon data', 'names')"))         # Forever's own

    def test_gathering_spots(self):
        s = Squire(plugs=['GatherData'])
        s.login()
        self.assertIsNotNone(s.ev("NS.ask('Gather data', 'spots', 'mine', 1429)['Copper Vein']"))
        self.assertIn(1429, s.pyev("NS.ask('Gather data', 'maps', 'herb')"))

    def test_trainer_lessons(self):
        s = Squire(plugs=['TrainingData'])
        s.login()
        self.assertEqual(s.ev("NS.ask('Trainer data', 'lesson', 'MAGE', 116).level"), 4)      # Frostbolt
        levels = [l['level'] for l in s.pyev("NS.ask('Trainer data', 'upTo', 'MAGE', 10)")]
        self.assertEqual(levels, sorted(levels))
        self.assertLessEqual(max(levels), 10)

    def test_flights_and_teleports(self):
        s = Squire(plugs=['TaxiData'])
        s.login()
        self.assertEqual(s.ev("NS.ask('Route data', 'node', 2).name"), 'Stormwind, Elwynn')
        self.assertEqual(s.ev("NS.ask('Route data', 'teleport', 3561).reagent"), 17031)        # Rune of Teleportation
        self.assertGreater(len(s.pyev("NS.ask('Route data', 'paths')")), 100)


class LastFiveTests(SquireCase):
    def test_gear_weights_as_oneforall_reads_them(self):
        s = Squire(plugs=['GearWeights'])
        s.login()
        self.assertIn('Arms', s.pyev("NS.ask('Gear weights', 'specs', 'WARRIOR')"))
        self.assertEqual(s.ev("NS.ask('Gear weights', 'weights', 'WARRIOR', 'Arms', 60).str"), 2)     # the raid profile
        at10 = s.ev("NS.ask('Gear weights', 'weights', 'WARRIOR', 'Arms', 10).crit")
        at20 = s.ev("NS.ask('Gear weights', 'weights', 'WARRIOR', 'Arms', 20).crit")
        at15 = s.ev("NS.ask('Gear weights', 'weights', 'WARRIOR', 'Arms', 15).crit")
        self.assertAlmostEqual(at15, (at10 + at20) / 2, places=6)                                     # linear between
        self.assertIsNotNone(s.ev("NS.ask('Gear weights', 'weights', 'MAGE', nil, 12)"))               # no talents: Leveling
        self.assertEqual(s.ev("NS.ask('Gear weights', 'statKey', 'ITEM_MOD_AGILITY_SHORT')"), 'agi')

    def test_items_from_the_game_first_then_the_list(self):
        s = Squire(plugs=['ItemList'])
        s.module("local _, FS = ...; FS.test = {loaded = {}}; "
                 "FS.module('Watcher', {}):listen('Item data.loaded', function(id) table.insert(FS.test.loaded, id) end)")
        s.login()
        self.assertEqual(s.pyev("NS.ask('Item data', 'item', 2589)")['from'], 'list')
        self.assertIn(2589, s.pyev('fake.itemAsks'))                                                 # asked of the game
        s.run("fake.items[2589] = {'Linen Cloth', 'link', 1, 5, 0, 'Trade Goods', 'Cloth', 200, '', 0, 13, 7, 5}")
        s.fire('GET_ITEM_INFO_RECEIVED', 2589, True)
        s.fire('GET_ITEM_INFO_RECEIVED', 4306, True)                                                  # not asked: not ours
        self.assertEqual(s.pyev('NS.test.loaded'), [2589])
        it = s.pyev("NS.ask('Item data', 'item', 2589)")
        self.assertEqual((it['from'], it['name'], it['stack'], it['sellPrice']), ('game', 'Linen Cloth', 200, 13))
        self.assertEqual(s.ev("NS.ask('Item data', 'name', 999999999)"), 'item 999999999')

    def test_an_item_read_once_is_kept_when_the_client_forgets_it(self):
        # OTHER-11ag: Forever's client forgets its items at a /reload; the game's answer kept is read, nothing asked again
        s = Squire(plugs=['ItemList'])
        s.login()
        s.run("fake.items[2589] = {'Linen Cloth', 'link', 1, 5, 0, 'Trade Goods', 'Cloth', 200, '', 0, 13, 7, 5}")
        self.assertEqual(s.pyev("NS.ask('Item data', 'item', 2589)")['from'], 'game')
        s.run("fake.items[2589] = nil; fake.itemAsks = {}")                                          # the client forgot it
        it = s.pyev("NS.ask('Item data', 'item', 2589)")
        self.assertEqual((it['from'], it['name'], it['stack'], it['sellPrice'], it['equipLoc'], it['classId']),
                         ('game', 'Linen Cloth', 200, 13, '', 7))
        self.assertEqual(len(s.pyev('fake.itemAsks') or []), 0)                                       # nothing asked
        self.assertEqual(s.pyev("NS.ask('Item data', 'listed', 2589)")['name'], 'Linen Cloth')

    def test_arrivals_past_thirty_a_frame_wait_for_the_next_frames(self):
        # OTHER-11af: 40 items arriving on one frame: 30 passed on then, the other 10 after, in the order they came
        s = Squire(plugs=['ItemList'])
        s.module("local _, FS = ...; FS.test = {loaded = {}}; "
                 "FS.module('Arrivals', {}):listen('Item data.loaded', function(id) table.insert(FS.test.loaded, id) end)")
        s.login()
        ids = list(range(900001, 900041))
        for i in ids:
            s.run(f"NS.ask('Item data', 'item', {i})")
        for i in ids:
            s.fire('GET_ITEM_INFO_RECEIVED', i, True)
        self.assertEqual(s.pyev('NS.test.loaded'), ids[:30])
        s.advance(0.2)
        self.assertEqual(s.pyev('NS.test.loaded'), ids)

    def test_drops_with_their_chances(self):
        s = Squire(plugs=['FarmData', 'QuestieData'])
        s.login()
        linen = s.pyev("NS.ask('Drops', 'droppers', 2589)")
        self.assertTrue(linen and all(d['from'] == 'pfQuest' and d['chance'] for d in linen))
        dagger = s.ev("NS.ask('Quest data', 'quest', 96137).si[1]")
        lost = s.pyev(f"NS.ask('Drops', 'droppers', {dagger})")                                      # Forever's own item
        self.assertEqual((lost[0]['from'], lost[0]['name']), ('QuestieDB', 'Lost Stalker'))

    def test_the_world_best_first(self):
        s = Squire(plugs=['GuideData', 'QuestieData'])
        s.run("NS.imported = {stamp = 1, buckets = {World = {vendor = {['54'] = {at = 1, src = 'live', "
              "v = {name = 'Corina Steele', place = {map = 1429, x = 0.415, y = 0.659}, items = {['2488'] = {price = 7}}}}}}}}")
        s.login()
        self.assertEqual(s.pyev("NS.ask('World', 'npc', 54)")['from'], 'met')                         # his visit wins
        self.assertEqual(s.pyev("NS.ask('World', 'npc', 66)")['from'], 'QuestieDB')
        self.assertIn('2488', s.pyev("(NS.ask('World', 'sells', 54))"))
        self.assertIn(66, s.pyev("NS.ask('World', 'vendorsOf', 2320)"))                                # the guide's Coarse Thread
        self.assertGreater(len(s.pyev("NS.ask('World', 'places', 'mailbox')")), 20)

    def test_prices_from_the_app(self):
        s = squire_with('PriceData')
        s.login()
        self.assertEqual(s.ev('NS.game.market()'), MARKET)
        p = s.pyev("NS.ask('Prices', 'price', 2589)")
        self.assertEqual((p['normal'], p['low7'], p['sellers'], p['c']), (110, 95, 9, 2))
        self.assertNotIn('trend', p)                                                                   # none in the store
        self.assertEqual(s.pyev("NS.ask('Prices', 'salesProof', '2589')"), {'sales': 31, 'units': 140, 'days': 6, 'price': 100})
        self.assertEqual(s.pyev("NS.ask('Prices', 'dips', 0.7)"), ['2589'])                            # 60c of a 95c usual
        self.assertEqual(s.pyev("NS.ask('Prices', 'dips', 0.5)"), [])
        self.assertEqual(s.pyev("NS.ask('Prices', 'buyList')")[0]['key'], '2589')


class FreshTests(unittest.TestCase):
    """The data the project carries is what his installed source addons build (run python squire/build_data.py)."""
    def test_the_carried_data_is_current_with_his_addons(self):
        addons = __import__('pathlib').Path(r'C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns')
        if not addons.is_dir():
            self.skipTest('his game is on his PC only')
        data = ADDON / 'Data'
        for src in SS.SOURCES:
            folder = src.folder(addons)
            if folder is None:
                continue
            built = SS.read_stamp(data / src.out)
            self.assertIsNotNone(built, src.out)
            self.assertEqual(built[2], src.fingerprint(folder, data), f'{src.out}: run python squire/build_data.py')


if __name__ == '__main__':
    unittest.main()
