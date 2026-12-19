"""AH-63: neutral auction houses are not tracked at all (the player, 11-16)."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class NeutralTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("M.give(2589, 20); M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); "
                         "M.fire('PLAYER_ENTERING_WORLD'); M.settle()")

    def ev(self, expr):
        return self.lua.eval(expr)

    def open_house(self, sub, zone, npc='Auctioneer Fitch'):
        self.lua.execute(f"""
            GetSubZoneText = function() return '{sub}' end
            GetZoneText = function() return '{zone}' end
            GetRealZoneText = GetZoneText
            M.npcName = "{npc}"
            M.searches = {{}}
            M.advance(0.1); M.fire('AUCTION_HOUSE_SHOW'); M.settle()
        """)

    def test_booty_bay_is_not_tracked(self):
        self.login()
        self.open_house('Booty Bay', 'Stranglethorn Vale', 'Auctioneer Kresky')
        self.assertFalse(self.ev('NS2.House.open'))
        self.assertTrue(self.ev('NS2.House.neutral'))
        self.assertIsNone(self.ev("(ArthasForever2DB.facts.place or {}).house"))
        self.assertEqual(self.ev('#M.searches'), 0)                 # no price checks there

    def test_valanaar_by_its_auctioneer(self):
        self.login()
        self.open_house('Somewhere', 'Somewhere Else', 'Zelena Favorbreeze')
        self.assertFalse(self.ev('NS2.House.open'))

    def test_the_weekend_camp_at_three_corners(self):
        self.login()
        self.open_house('Three Corners', 'Redridge Mountains', 'Auctioneer Quickcoin')
        self.assertFalse(self.ev('NS2.House.open'))

    def test_his_own_factions_house_is_tracked(self):
        self.login()
        self.open_house('Trade District', 'Stormwind City')
        self.assertTrue(self.ev('NS2.House.open'))
        self.assertEqual(self.ev("#ArthasForever2DB.facts.place.house.v"), 1)

    def test_neutral_houses_recorded_before_are_dropped_at_load(self):
        self.login("""
            ArthasForever2DB = {facts = {place = {house = {at = 0, src = 'import', v = {
                {zone = 'Stormwind City', sub = 'Trade District', wx = 1, wy = 1},
                {zone = 'Zephras Isle', sub = 'Valanaar', wx = 2, wy = 2},
                {zone = 'Stranglethorn Vale', sub = 'Booty Bay', wx = 3, wy = 3}}}}}}
        """)
        houses = self.ev("ArthasForever2DB.facts.place.house.v")
        self.assertEqual(len(houses), 1)
        self.assertEqual(houses[1]['zone'], 'Stormwind City')


if __name__ == '__main__':
    unittest.main()
