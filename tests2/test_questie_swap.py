"""QUEST-05a..c: QuestieDB's Forever build in place of the older data, each compared before it was swapped: the
mailboxes (Game/Find.lua F.mailboxSpots, Data/QuestieData.lua mailboxes) and the farm list's mobs (Data/FarmData.lua)."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
DATA = (ADDON / 'Data' / 'QuestieData.lua').as_posix()
GUIDE = (ADDON / 'Data' / 'GuideData.lua').as_posix()


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class MailboxTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(f'M = dofile("{MOCK}")')
        lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        lua.execute(f'assert(loadfile("{DATA}"))("ArthasForever2", NS2)')
        lua.execute(f'assert(loadfile("{GUIDE}"))("ArthasForever2", NS2)')
        lua.execute("NS2.Find._mail = nil; L = NS2.Find.mailboxSpots()")
        cls.lua = lua

    def ev(self, expr):
        return self.lua.eval(expr)

    def count(self, cond):
        return self.ev(f"(function() local n = 0 for _, m in ipairs(L) do if {cond} then n = n + 1 end end return n end)()")

    def test_questiedbs_on_its_maps(self):
        self.assertGreater(self.count("m.place.map == 1453 and m.src == 'questie'"), 4)       # Stormwind: more than the guide's 4
        self.assertEqual(self.count("m.place.map == 1453 and m.src == 'guide'"), 0)
        self.assertGreater(self.count("m.place.map == 2548"), 0)                              # a Forever zone the guide lacks

    def test_the_guides_where_questiedb_has_none(self):
        self.assertGreater(self.count("m.place.map == 1427 and m.src == 'guide'"), 0)         # Searing Gorge

    def test_sides(self):
        self.assertEqual(self.count("m.place.map == 1453 and m.side ~= 'A'"), 0)               # a capital's are its side's
        self.assertEqual(self.count("m.place.map == 1454 and m.side ~= 'H'"), 0)
        self.assertEqual(self.count("m.place.map == 1412 and m.side ~= 'H'"), 0)                # Mulgore: the guide's side
        self.assertGreater(self.count("m.place.map == 2548 and m.side == 'AH'"), 0)

    def test_the_finder_lists_them(self):
        self.lua.execute("NS2.Find.side = function() return 'A' end")
        n = self.ev("(function() local n = 0 for _, c in ipairs(NS2.Find.candidates('mailbox')) do "
                    "if c.place and c.place.map == 1453 then n = n + 1 end end return n end)()")
        self.assertGreater(n, 4)


    def test_find_has_a_closest_vendor_of_every_kind(self):
        # UI-44b (11-24: "in my 'Find' button there needs to be a 'Closest' if i just need to clear some bag room")
        self.lua.execute("NS2.Find.side = function() return 'A' end")
        self.assertGreater(self.ev("#NS2.Find.candidates('anyvendor')"), 100)
        # UI-44c (11-25: "i need just 'nearest sell junk' on the Find menu"): on top, named for what it is for
        first = self.ev("(function() local seen for _, e in ipairs(NS2.FindMenu.entries('DRUID')) do "
                        "if seen and not e.head then return e.text end if e.head and e.text == 'Places' then seen = true end end end)()")
        self.assertEqual(first, 'Nearest vendor: sell junk')

@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class FarmTests(unittest.TestCase):
    def test_the_farm_lists_mobs_stand_where_questiedb_has_them(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute('NS = {}')
        lua.execute(f'assert(loadfile("{(ADDON / "Data" / "FarmData.lua").as_posix()}"))("x", NS)')
        self.assertEqual(lua.eval('(function() local n = 0 for _ in pairs(NS.FarmData.units) do n = n + 1 end return n end)()'), 1720)
        # Riverpaw Runt: pfQuest's spot was 24% of Elwynn off QuestieDB's; its drop chances are pfQuest's still
        self.assertEqual(lua.eval('NS.FarmData.units[97][4]'), 12)
        self.assertGreater(lua.eval('#NS.FarmData.units[97][9]'), 0)
        head = (ADDON / 'Data' / 'FarmData.lua').read_text(encoding='utf-8').split('\n')[:4]
        self.assertTrue(any(l.startswith('-- QUEST-05c') for l in head))



@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GatherSpotTests(unittest.TestCase):
    """FARM-42m: GatherMate2 no longer needed: its Forever data is the addon's own, and every find is kept."""
    def setUp(self):
        lua = LuaRuntime(unpack_returned_tuples=True)
        lua.execute(f'M = dofile("{MOCK}")')
        lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.settle()")
        self.lua = lua

    def ev(self, expr):
        return self.lua.eval(expr)

    def test_the_forever_data_is_built_in(self):
        self.assertGreater(self.ev("#(NS2.GatherData.mine[1432]['Copper Vein'] or {})"), 10)       # Loch Modan
        self.assertGreater(self.ev("#NS2.Route.gmSpots(1432, 'mine', 'Copper Vein')"), 5)
        self.assertTrue(self.ev("NS2.GatherData.herb[2548] ~= nil and next(NS2.GatherData.herb[2548]) ~= nil"))  # a Forever zone

    def test_each_new_find_is_kept_once(self):
        rec = "{kind = 'herb', name = 'Peacebloom', place = {map = 1429, x = 0.0123, y = 0.0456}}"
        self.assertTrue(self.ev(f"NS2.Farming.keepSpot({rec})"))
        self.assertFalse(self.ev(f"NS2.Farming.keepSpot({rec})"))                               # the same spot
        self.assertEqual(self.ev("table.concat(NS2.store:get('gatherSpots', 'account').herb[1429].Peacebloom, ',')"), '1.23,4.56')
        self.assertTrue(self.ev("(function() for _, p in ipairs(NS2.Route.gmSpots(1429, 'herb', 'Peacebloom')) do "
                                "if math.abs(p.x - 0.0123) < 0.0001 then return true end end return false end)()"))
        known = self.ev("(function() local l = NS2.GatherData.mine[1432]['Copper Vein'] return l[1] / 100 end)()")
        k2 = self.ev("(function() local l = NS2.GatherData.mine[1432]['Copper Vein'] return l[2] / 100 end)()")
        self.assertFalse(self.ev(f"NS2.Farming.keepSpot({{kind = 'mine', name = 'Copper Vein', place = {{map = 1432, x = {known}, y = {k2}}}}})"))


if __name__ == '__main__':
    unittest.main()
