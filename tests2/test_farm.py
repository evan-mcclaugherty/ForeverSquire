"""Farming (RULES.md FARM-01..16, FARM-25, FARM-26): spots ranked by silver an hour from the drop table and
what he earned, where a need comes from, what we need to farm, the pick's row, in a Lua with no game and
every rule file loaded; the farm log, the session, the pickup chat, the pick and flip stock in the mock
client."""
import unittest

from base import CoreCase, ROOT, ADDON
from replay import toc_files

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MARKET = 'US:R:Alliance'

# A level 20 Alliance warrior in Westfall. A small drop table: Westfall's Defias drop Linen Cloth; a level
# 30 mob in Duskwood; Durotar is the Horde's.
SETUP = r"""
local function item(id, t) T.s:set('iteminfo', id, t) end
item('2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20})
item('2318', {name = 'Light Leather', quality = 1, class = 7, sub = 6, sell = 15, stack = 20})
item('1274', {name = 'Old Tooth', quality = 0, class = 15, sub = 0, sell = 40, stack = 20})
item('4306', {name = 'Silk Cloth', quality = 1, class = 7, sub = 5, sell = 38, stack = 20})
T.prices = {
    ['2589'] = {low7 = 100, ref = 100, normal = 100, lastday = 100, v = 1000, qty = 200, listings = 10, c = 2},
    ['2318'] = {low7 = 200, ref = 200, normal = 200, lastday = 200, v = 500, qty = 100, listings = 8, c = 2},
    ['4306'] = {low7 = 300, ref = 300, normal = 300, lastday = 300, v = 100, qty = 600, listings = 30, c = 2},
}
T.s:addRef('prices', T.prices, 'test')
NS.GuideData = {zones = {{'Westfall', 1436}, {'Duskwood', 1431}, {'Durotar', 1411}, {'Elwynn Forest', 1429}}}
NS.Farm.override = {
    zones = {[40] = {'Westfall', 9, 18}, [10] = {'Duskwood', 18, 30}, [14] = {'Durotar', 1, 10}, [12] = {'Elwynn Forest', 1, 10}},
    units = {
        [116] = {'Defias Bandit', 18, 19, 40, 20, 52, 50, 300, {2589, 30}},
        [500] = {'Duskwood Ghoul', 30, 31, 10, 20, 40, 40, 300, {4306, 30}},
        [600] = {'Durotar Boar', 18, 19, 14, 20, 50, 50, 300, {2589, 60}},
        [700] = {'Old Kobold', 10, 11, 12, 20, 50, 50, 300, {2589, 30}},
    },
    nodes = {},
    sources = {[2589] = {{'m', 'Defias Bandit', 18, 19, 40, 52, 50, 30, 20, 0},
                         {'m', 'Elwynn Kobold', 18, 19, 12, 40, 60, 25, 20, 0},
                         {'m', 'Durotar Boar', 18, 19, 14, 50, 50, 60, 20, 0}}},
    dungeons = {},
}
T.who = function(name, money, bags, level, zone, skills)
    local k = T.char(name, money, bags)
    T.s:set('identity', k, {name = name, money = money, level = level or 20, class = 'WARRIOR', faction = 'Alliance',
        market = 'MARKET'})
    T.s:set('where', k, {zone = zone or 'Westfall'})
    if skills then T.s:set('skills', k, skills) end
    return k
end
T.ctx = function(char)
    char = char or 'A-R'
    return NS.Rules.context(T.view, char, char, {id = 'T', title = 'test'},
        {holdingsOf = function(c) return T.p.holdings[c] or {} end, want = function() end, remind = function() end,
         offer = function() end})
end
-- A place in world yards: map ids 1436 Westfall and 1431 Duskwood are one continent, 1411 another.
T.locate = function(p)
    if not (p and p.map) then return nil end
    local cont = (p.map == 1411) and 1 or 0
    local base = ({[1436] = 0, [1431] = 5000, [1429] = 3000, [1411] = 0})[p.map] or 9000
    local out = {}
    for k, v in pairs(p) do out[k] = v end
    out.continent, out.wx, out.wy = cont, base + (p.x or 0) * 1000, (p.y or 0) * 1000
    return out
end
T.here = function(zone, map, x, y) return T.locate({map = map or 1436, x = x or 0.5, y = y or 0.5, zone = zone or 'Westfall'}) end
-- n loots at a spot, `secs` apart, each giving the items.
T.loots = function(list, n, rec)
    for i = 1, n do
        local r = {}
        for k, v in pairs(rec) do r[k] = v end
        r.at = rec.at and (rec.at + i * (rec.secs or 30)) or (T.now - 7200 + i * (rec.secs or 30))
        list[#list + 1] = r
    end
    return list
end
T.spots = function(opts)
    local list = NS.Farm.spots(T.ctx(), opts)
    local out = {}
    for _, r in ipairs(list) do
        out[#out + 1] = r.label .. (r.estimate and ' ~' or '') .. ' ' .. math.floor(r.perHour)
    end
    return table.concat(out, '; ')
end
""".replace('MARKET', MARKET)


class FarmCase(CoreCase):
    def setUp(self):
        super().setUp()
        for rel in toc_files(('Rules',)):
            self.run_lua(f'assert(loadfile("{(ADDON / rel).as_posix()}"))("ArthasForever2", NS)')
        self.run_lua(SETUP)

    def plan(self, code='', current='A-R'):
        self.run_lua(code)
        self.run_lua(f"T.plan('{current}')")
        errors = self.ev("(function() local o = {} for _, e in ipairs(T.p.errors) do o[#o+1] = e.rule .. ': ' .. e.err end "
                         "return table.concat(o, '; ') end)()")
        self.assertEqual(errors, '')


class FinderTests(FarmCase):
    """FARM-44a (11-21, Idlewood: "stuck in a cycle. as long as one is active it should stop")."""
    ROWS = "(function() local o = {}; for _, r in ipairs(T.p.reminders) do if r.kind == 'finder' then o[#o + 1] = r.text end end; return table.concat(o, ' | ') end)()"

    def both(self, mine, herb):
        self.plan(f"""T.s:set('identity', 'A-R', {{name = 'A', level = 14, faction = 'Alliance'}})
            T.s:set('skills', 'A-R', {{Mining = {{rank = 101, max = 150}}, Herbalism = {{rank = 98, max = 150}}}})
            T.s:set('finders', 'A-R', {{mine = {{has = true, on = {mine}}}, herb = {{has = true, on = {herb}}}}})""")

    def test_one_finder_on_is_enough(self):
        self.both('true', 'false')
        self.assertEqual(self.ev(self.ROWS), '')
        self.both('false', 'true')
        self.assertEqual(self.ev(self.ROWS), '')

    def test_with_neither_on_one_row_minerals_first(self):
        self.both('false', 'false')
        self.assertEqual(self.ev(self.ROWS), 'Turn on Find Minerals')

    def test_the_kept_shape_says_only_whether_any_is_on(self):
        # FARM-44b: {mine = {has}, herb = {has}, on}
        on = "T.s:set('finders', 'A-R', {mine = {has = true}, herb = {has = true}, on = %s})"
        self.both('false', 'false')
        self.plan(on % 'true')
        self.assertEqual(self.ev(self.ROWS), '')
        self.plan(on % 'false')
        self.assertEqual(self.ev(self.ROWS), 'Turn on Find Minerals')


class WorthTests(FarmCase):
    def test_an_item_counts_at_the_house_only_as_far_as_it_takes_it(self):
        # FARM-07: Linen clears within a day (full net), Light Leather within 3 days (half), Silk is flooded
        # (the vendor's), grey is the vendor's
        self.plan("T.who('A', 5000); T.prices['2318'].qty = 200")
        self.assertEqual(self.ev("(NS.Farm.worth(T.ctx(), '2589'))"), 95)
        self.assertEqual(self.ev("(NS.Farm.worth(T.ctx(), '2318'))"), 95)
        self.assertEqual(self.ev("(select(2, NS.Farm.worth(T.ctx(), '2318')))"), 'slow')
        self.assertEqual(self.ev("(NS.Farm.worth(T.ctx(), '4306'))"), 38)
        self.assertEqual(self.ev("(select(2, NS.Farm.worth(T.ctx(), '1274')))"), 'grey')

    def test_our_unsold_returns_and_a_falling_price_count_against_it(self):
        # FARM-16: a listing of ours came back twice: three times the stock ahead, so a day's stock is 2.5
        # days' (half price); a fall of 30% takes 30% off, never more than half
        self.plan("T.who('A', 5000)")
        self.assertEqual(self.ev("(select(2, NS.Farm.worth(T.ctx(), '2318')))"), 'fast')
        self.plan(f"T.s:set('houseRecord', '{MARKET}|2318', {{streak = 2}})")
        self.assertEqual(self.ev("(select(2, NS.Farm.worth(T.ctx(), '2318')))"), 'slow')
        self.plan("T.prices['2589'].trend = -30")
        self.assertEqual(self.ev("(NS.Farm.worth(T.ctx(), '2589'))"), 66)
        self.plan("T.prices['2589'].trend = -80")
        self.assertEqual(self.ev("(NS.Farm.worth(T.ctx(), '2589'))"), 47)


class SpotTests(FarmCase):
    def test_guide_spots_in_the_level_range_on_his_own_side(self):
        # FARM-02, FARM-08, FARM-09: Defias (18-19) in; the level 30 ghoul, the level 10 kobold and Durotar out.
        # About 99 kills an hour, 30 linen: the house takes 10 an hour at 95c, the rest goes at 13c (FARM-07)
        self.plan("T.who('A', 5000)")
        self.assertEqual(self.ev("T.spots({here = T.here(), locate = T.locate})"), 'Kill Defias Bandit in Westfall ~ 1207')

    def test_what_he_earned_replaces_the_guess(self):
        # FARM-03: 25 loots of Defias at 30 s, 1 linen each and 10c: measured, no longer the guide's (12s of
        # coin an hour, 10 linen at 95c and 110 at 13c)
        code = """
            T.who('A', 5000)
            T.recs = T.loots({}, 25, {char = 'A-R', kind = 'mob', npc = 116, level = 18, money = 10, secs = 30,
                items = {{item = '2589', count = 1}}, place = {map = 1436, x = 0.52, y = 0.5}})
        """
        self.plan(code)
        self.assertEqual(self.ev("T.spots({records = T.recs, here = T.here(), locate = T.locate})"),
                         'Kill Defias Bandit in Westfall 3580')

    def test_a_spot_dropping_under_half_the_guide_is_marked(self):
        # FARM-10: 25 kills, 2 linen against the guide's 30%
        code = """
            T.who('A', 5000)
            T.recs = T.loots({}, 23, {char = 'A-R', kind = 'mob', npc = 116, level = 18, money = 10, secs = 30,
                place = {map = 1436, x = 0.52, y = 0.5}})
            T.loots(T.recs, 2, {char = 'A-R', kind = 'mob', npc = 116, level = 18, secs = 30, items = {{item = '2589', count = 1}},
                place = {map = 1436, x = 0.52, y = 0.5}})
        """
        self.plan(code)
        self.assertEqual(self.ev("NS.Farm.spots(T.ctx(), {records = T.recs})[1].underGuide"), '2589')

    def test_loot_from_no_place_is_never_a_spot(self):
        # FARM-15: a disenchant, a clam or a chest ('item', 'other') is no place to go back to
        code = """
            T.who('A', 5000)
            T.recs = T.loots({}, 30, {char = 'A-R', kind = 'item', npc = 0, secs = 5, items = {{item = '4306', count = 1}},
                place = {map = 1436, x = 0.5, y = 0.5}})
            T.loots(T.recs, 30, {char = 'A-R', kind = 'other', npc = 9, secs = 5, items = {{item = '4306', count = 1}},
                place = {map = 1436, x = 0.5, y = 0.5}})
        """
        self.plan(code)
        self.assertEqual(self.ev("#NS.Farm.measured(T.recs)"), 0)

    def test_the_trip_counts_and_the_zone_he_is_in_counts_double(self):
        # FARM-09, FARM-12: from Duskwood the Westfall spot is a trip; in Westfall it doubles
        code = """
            T.who('A', 5000, nil, 20, 'Duskwood')
            NS.Farm.override.units[800] = {'Duskwood Spider', 18, 19, 10, 20, 50, 50, 300, {2589, 25}}
        """
        self.plan(code)
        here = "{here = T.here('Duskwood', 1431), locate = T.locate}"
        first = self.ev(f"NS.Farm.spots(T.ctx(), {here})[1].label")
        self.assertEqual(first, 'Kill Duskwood Spider in Duskwood')
        westfall = self.ev(f"(function() for _, r in ipairs(NS.Farm.spots(T.ctx(), {here})) do if r.zone == 'Westfall' then return r.trip end end end)()")
        self.assertAlmostEqual(westfall, 5000 / 7 / 60, places=1)
        self.assertEqual(self.ev("NS.Farm.spots(T.ctx(), {here = T.here(), locate = T.locate})[1].label"),
                         'Kill Defias Bandit in Westfall')

    def test_skins_count_only_for_one_who_skins(self):
        code = """
            T.recs = T.loots({}, 10, {char = 'A-R', kind = 'mob', npc = 116, level = 18, secs = 30, money = 5,
                place = {map = 1436, x = 0.52, y = 0.5}})
            T.loots(T.recs, 10, {char = 'A-R', kind = 'skin', npc = 116, items = {{item = '2318', count = 1}},
                place = {map = 1436, x = 0.52, y = 0.5}})
        """
        self.plan(code + "T.who('A', 5000)")
        plain = self.ev("NS.Farm.spots(T.ctx(), {records = T.recs})[1].perHour")
        self.plan("T.s:set('skills', 'A-R', {Skinning = {rank = 80, max = 150}})")
        skinner = self.ev("NS.Farm.spots(T.ctx(), {records = T.recs})[1].perHour")
        self.assertGreater(skinner, plain)


class WhereTests(FarmCase):
    def test_his_own_loot_of_the_last_two_hours_comes_first(self):
        # FARM-11: two kills of an Elwynn kobold an hour ago, however few
        code = """
            T.who('A', 5000)
            T.recs = T.loots({}, 2, {char = 'A-R', kind = 'mob', npc = 701, name = 'Elwynn Kobold', level = 18, secs = 40,
                items = {{item = '2589', count = 1}}, place = {map = 1429, x = 0.4, y = 0.6}, at = T.now - 3600})
        """
        self.plan(code)
        first = self.ev("NS.Farm.where(T.ctx(), '2589', 10, {records = T.recs, here = T.here(), locate = T.locate})[1]")
        self.assertEqual(first['text'], 'Kill Elwynn Kobold in Elwynn Forest')
        self.assertTrue(first['recent'])

    def test_the_zone_he_is_in_wins_unless_another_is_twice_as_quick_and_the_other_side_is_last(self):
        # FARM-12, FARM-09
        self.plan("T.who('A', 5000)")
        rows = self.ev("(function() local o = {} for _, r in ipairs(NS.Farm.where(T.ctx(), '2589', 10, {here = T.here(), locate = T.locate})) do o[#o+1] = r.text end return table.concat(o, ' | ') end)()")
        self.assertEqual(rows, 'Kill Defias Bandit (18-19) in Westfall | Kill Elwynn Kobold (18-19) in Elwynn Forest | '
                               'Kill Durotar Boar (18-19) in Durotar (Horde land)')


class SkinWhereTests(FarmCase):
    """FARM-27 (11-16): where to skin a leather, the highest level first, none his Skinning cannot open."""
    def test_skins_come_from_the_beasts_his_skinning_opens_the_highest_level_first(self):
        self.plan("""
            T.who('A', 5000)
            T.s:set('skills', 'A-R', {Skinning = {rank = 100, max = 150}})
            NS.SkinData = {[2318] = {
                {'Young Wolf', 2, 3, 12, 40, 50, 50, 20},
                {'Prowler', 16, 17, 40, 45, 55, 40, 20},
                {'Mottled Boar', 19, 20, 40, 30, 60, 40, 20},
                {'Highland Raptor', 21, 22, 11, 38, 22, 40, 20},
            }}
        """)
        self.assertEqual(self.ev('NS.Farm.skinNeed(10)'), 1)
        self.assertEqual(self.ev('NS.Farm.skinNeed(20)'), 100)
        self.assertEqual(self.ev('NS.Farm.skinNeed(22)'), 110)
        rows = self.ev("(function() local o = {} for _, r in ipairs(NS.Farm.where(T.ctx(), '2318', 20, {here = T.here(), "
                       "locate = T.locate, order = 'level'})) do if r.kind == 'skin' then o[#o+1] = r.text end end "
                       "return table.concat(o, ' | ') end)()")
        self.assertTrue(rows.startswith('Skin Mottled Boar (19-20) in Westfall | Skin Prowler (16-17) in Westfall'), rows)
        self.assertNotIn('Highland Raptor', rows)                                  # Skinning 110 needed, he has 100
        first = self.ev("NS.Farm.where(T.ctx(), '2318', 20, {here = T.here(), locate = T.locate, order = 'level'})[1]")
        self.assertEqual(first['level'], 20)
        self.assertGreater(first['perHour'], 0)


class HerbWhereTests(FarmCase):
    """FARM-27a (11-16): "i'm on idlewood, an herbalist, i expected this peacebloom to actually tell me where to
    gather it, not kill for it"."""
    NODES = """
        T.s:addRef('guide.nodes', {
            zones = {['Elwynn Forest'] = {1, 12, 'EK', 'A'}, ['Westfall'] = {12, 20, 'EK', 'A'}, ['Durotar'] = {1, 10, 'K', 'H'}},
            nodes = {['Elwynn Forest'] = {{'herb', 'Peacebloom', 1, 1, 23, 46.3, 41.1, {2447, 100}},
                                          {'herb', 'Peacebloom', 1, 1, 71, 46.1, 53.6, {2447, 100}}},
                     ['Westfall'] = {{'herb', 'Peacebloom', 1, 1, 30, 50, 50, {2447, 100}}},
                     ['Durotar'] = {{'herb', 'Peacebloom', 1, 1, 90, 50, 50, {2447, 100}}}}}, 'nodes')
        NS.Farm.override.sources[2447] = {{'h', 'Peacebloom', 0, 0, 14, 49, 41, 100, 69, 0},
                                          {'m', 'Riverpaw Herbalist', 14, 15, 40, 30, 58, 3.4, 49, 0}}
    """
    WHERE = ("(function() local o = {} for _, r in ipairs(NS.Farm.where(T.ctx(), '2447', 10, {here = T.here(), "
             "locate = T.locate, order = 'level'})) do o[#o+1] = r.text end return table.concat(o, ' | ') end)()")

    def test_an_herbalist_is_told_where_to_pick_it_before_the_mobs_that_drop_it(self):
        self.plan("T.who('A', 5000, {}, 20, 'Westfall', {Herbalism = {rank = 95, max = 150}})" + self.NODES)
        self.assertEqual(self.ev(self.WHERE),
                         'Pick Peacebloom in Westfall | Pick Peacebloom in Elwynn Forest | Kill Riverpaw Herbalist (14-15) in Westfall')
        elwynn = "NS.Farm.where(T.ctx(), '2447', 10, {here = T.here(), locate = T.locate, order = 'level'})[2]"
        self.assertAlmostEqual(self.ev(f'{elwynn}.place.x'), 0.461)                  # its biggest patch
        self.assertGreater(self.ev(f'{elwynn}.perHour'), 0)

    def test_patches_of_one_level_the_nearer_first(self):
        self.plan("T.who('A', 5000, {}, 20, 'Elwynn Forest', {Herbalism = {rank = 95, max = 150}})" + self.NODES + """
            T.s:addRef('guide.nodes', {zones = {['Westfall'] = {12, 20, 'EK', 'A'}, ['Duskwood'] = {10, 20, 'EK', 'A'}},
                nodes = {['Duskwood'] = {{'herb', 'Peacebloom', 1, 1, 30, 50, 50, {2447, 100}}},
                         ['Westfall'] = {{'herb', 'Peacebloom', 1, 1, 90, 50, 50, {2447, 100}}}}}, 'nodes')""")
        # in the test world Duskwood's patch is 2000 yd from him, Westfall's bigger one 3000
        where = ("(function() local o = {} for _, r in ipairs(NS.Farm.where(T.ctx(), '2447', 10, {here = T.here('Elwynn Forest', 1429), "
                 "locate = T.locate, order = 'level'})) do if r.gather then o[#o+1] = r.text end end return table.concat(o, ' | ') end)()")
        self.assertEqual(self.ev(where), 'Pick Peacebloom in Duskwood | Pick Peacebloom in Westfall')

    def test_without_herbalism_only_the_mobs_that_drop_it(self):
        self.plan("T.who('A', 5000, {}, 20, 'Westfall')" + self.NODES)
        self.assertEqual(self.ev(self.WHERE), 'Kill Riverpaw Herbalist (14-15) in Westfall')


class NeedsTests(FarmCase):
    def test_what_we_need_to_farm_is_apart_from_what_is_bought(self):
        # FARM-01: a need nobody sells and the drop table knows is to farm; a need the house sells is not
        code = """
            NS.Rules.add{id = 'T-NEED', title = 'cloth', wants = function(ctx)
                if ctx.char == 'A-R' then
                    ctx:want{item = '2589', count = 12, tier = 'prof', why = 'for a bag', noBuy = true}
                    ctx:want{item = '4306', count = 5, tier = 'prof', why = 'for a shirt'}
                end end}
            T.who('A', 50000)
        """
        self.plan(code)
        needs = self.ev("(function() local o = {} for _, e in ipairs(NS.Farm.needs(T.p, 'A-R', T.ctx())) do o[#o+1] = e.count .. ' ' .. e.item end return table.concat(o, ', ') end)()")
        self.assertEqual(needs, '12 2589')
        self.assertEqual(self.ev("NS.Farm.left(T.p, 'A-R', '2589', T.ctx())"), 12)


class PickRowTests(FarmCase):
    def rows(self):
        return self.ev("(function() local o = {} for _, r in ipairs(T.p.reminders) do if r.rule == 'FARM-06' then o[#o+1] = r.kind .. ' ' .. r.text .. ' ' .. tostring(r.place and r.place.map) end end return table.concat(o, '; ') end)()")

    def test_farming_for_gold_is_on_the_list_only_when_he_picked_a_spot(self):
        # FARM-06: nothing unpicked; a pick out in the world is a row at its place (FARM-13: the arrow's)
        self.plan("T.who('A', 5000)")
        self.assertEqual(self.rows(), '')
        self.plan("T.s:set('farmPick', 'A-R', {kind = 'spot', key = 'mob:116:Westfall', label = 'Kill Defias Bandit in Westfall', "
                  "zone = 'Westfall', place = {map = 1436, x = 0.52, y = 0.5}, tier = 'money', at = T.now})")
        self.assertEqual(self.rows(), 'farm-spot Kill Defias Bandit in Westfall 1436')

    def test_in_a_town_the_towns_work_comes_first(self):
        # CITY-16: no farm row in a town
        self.plan("T.who('A', 5000); T.s:set('where', 'A-R', {zone = 'Westfall', town = 'Sentinel Hill'}); "
                  "T.s:set('farmPick', 'A-R', {kind = 'spot', label = 'Kill Defias Bandit in Westfall', place = {map = 1436, x = 0.5, y = 0.5}, at = T.now})")
        self.assertEqual(self.rows(), '')

    def test_a_pick_lasts_two_hours_from_its_last_loot(self):
        self.plan("T.who('A', 5000); T.s:set('farmPick', 'A-R', {kind = 'spot', label = 'x', at = T.now - 3 * 3600})")
        self.assertEqual(self.rows(), '')

    def test_a_running_session_shows_out_in_the_world(self):
        # FARM-04: the session's row (the big button shows its timer)
        self.plan("T.who('A', 5000); T.s:set('farmSession', 'A-R', {start = T.now - 600})")
        self.assertEqual(self.rows(), 'farm-spot Farming nil')


# The mock client: in Westfall (map 1436), out of any town.
MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
ME = 'Corwin Idlewood-Normal'
CLIENT = r"""
M.combat = false
InCombatLockdown = function() return M.combat end
GetPlayerFacing = function() return 0 end
STANDARD_TEXT_FONT = 'Fonts\\FRIZQT__.TTF'
M.zone, M.mapID = 'Westfall', 1436
GetRealZoneText = function() return M.zone end
GetZoneText = GetRealZoneText
UnitLevel = function() return 20 end
M.loot, M.lootGUID = {}, nil
GetNumLootItems = function() return #M.loot end
GetLootSlotLink = function(i) local l = M.loot[i]; return l and M.link(l[1]) end
GetLootSlotInfo = function(i) local l = M.loot[i]; return nil, nil, l and l[2] end
GetLootSlotType = function(i) return 1 end
GetLootSourceInfo = function(i) return M.lootGUID end
IsFishingLoot = function() return M.fishing or false end
-- One loot window: what it holds, from whom, and the coin it gave.
function M.lootIt(items, guid, coin)
    M.loot, M.lootGUID = items, guid
    M.fire('LOOT_OPENED')
    M.money = M.money + (coin or 0)
    M.fire('LOOT_CLOSED')
    M.loot = {}
end
M.items[4306] = {name = 'Silk Cloth', sell = 38, class = 7, sub = 5}
"""

GAME = r"""
FG = NS2.Farming
function T_said(phrase)
    for i = #M.printed, 1, -1 do if M.printed[i]:find(phrase, 1, true) then return M.printed[i] end end
end
function T_log() return NS2.store:log('farm') end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class GameCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); "
                         "M.fire('PLAYER_ENTERING_WORLD'); M.settle()")
        self.lua.execute(GAME)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)


class LogTests(GameCase):
    def test_a_kill_is_recorded_with_its_place_items_and_coin(self):
        # FARM-02, FARM-03, Q-LOOT-05, Q-LOOT-08: the coin is the purse's difference
        self.login()
        self.run_lua("M.lootIt({{2589, 2}}, 'Creature-0-1-1-1-116-00001', 25)")
        self.assertEqual(self.ev("#T_log()"), 1)
        r = self.ev("T_log()[1]")
        self.assertEqual((r['kind'], r['npc'], r['money'], r['zone']), ('mob', 116, 25, 'Westfall'))
        self.assertEqual(self.ev("T_log()[1].items[1].item .. 'x' .. T_log()[1].items[1].count"), '2589x2')
        self.assertEqual(self.ev("T_log()[1].place.map"), 1436)

    def test_a_second_loot_of_the_same_mob_is_its_skin_and_the_time_between_loots_is_kept(self):
        # Q-LOOT-07; the seconds since the last loot (under 3 min) time the spot
        self.login()
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00001'); M.advance(40); "
                     "M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00002'); M.lootIt({{2318, 1}}, 'Creature-0-1-1-1-116-00002')")
        self.assertEqual(self.ev("T_log()[2].secs"), 40)
        self.assertEqual(self.ev("T_log()[3].kind"), 'skin')

    def test_a_picked_pocket_is_no_drop_and_the_corpse_after_it_is_no_skin(self):
        # FARM-15a (11-17, Bumblewit: the pocket counted as the drop, the corpse after it as a skin)
        self.login("GetSpellInfo = function(id) if id == 921 then return 'Pick Pocket' end end")
        self.run_lua("FG.start(); M.fire('UNIT_SPELLCAST_SENT', 'player', 'Shadowhide Slayer', 'cast-1', 921)")
        self.run_lua("M.lootIt({{2318, 1}}, 'Creature-0-1-1-1-431-00001', 24); M.advance(5)")
        self.assertEqual(self.ev("#T_log()"), 0)                                  # no spot from a pocket
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-431-00001', 10)")
        self.assertEqual(self.ev("#T_log()"), 1)
        self.assertEqual(self.ev("T_log()[1].kind"), 'mob')                       # the corpse: the mob's own
        self.assertEqual(self.ev("T_log()[1].items[1].item"), '2589')
        self.assertEqual(self.ev("FG.session().coin"), 34)                        # both in the session
        self.assertEqual(self.ev("FG.session().loot['2318']"), 1)

    def test_loot_from_no_place_is_not_recorded(self):
        # FARM-15: a clam opened (no creature, no object)
        self.login()
        self.run_lua("M.lootIt({{4306, 1}}, nil)")
        self.assertEqual(self.ev("#T_log()"), 0)


class SessionTests(GameCase):
    def test_a_session_times_the_farming_and_stops_at_a_hearth(self):
        # FARM-04, FARM-05: start, two kills, 20 minutes, the hearthstone: time, loot worth and coin said
        self.login()
        self.run_lua("FG.start()")
        self.assertIsNotNone(self.ev(f"NS2.store:get('farmSession', '{ME}')"))
        self.run_lua("M.lootIt({{2589, 3}}, 'Creature-0-1-1-1-116-00001', 50); M.advance(1200); "
                     "M.lootIt({{6889, 1}}, 'Creature-0-1-1-1-116-00003', 20)")
        self.run_lua("M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 8690)")
        said = self.ev("T_said('Farm session ended')")
        self.assertIsNotNone(said)
        self.assertIn('(hearth): 20 min.', said)
        self.assertIn('70c in coin', said)
        self.assertIsNone(self.ev(f"NS2.store:get('farmSession', '{ME}')"))
        self.assertIsNone(self.ev("FG.session()"))

    def test_a_questing_town_never_stops_it_a_city_does(self):
        # FARM-05 (11-18, Sentinel Hill on his copper circuit: "when i'm farming i don't think towns should end the farm")
        self.login()
        self.run_lua("FG.start()")
        self.run_lua(f"NS2.store:set('where', '{ME}', {{zone = 'Westfall', town = 'Sentinel Hill'}})")
        self.assertIsNone(self.ev("T_said('Farm session ended')"))
        self.assertIsNotNone(self.ev("FG.session()"))
        self.run_lua(f"NS2.store:set('where', '{ME}', {{zone = 'Stormwind City', town = 'Stormwind City', capital = true, bank = true}})")
        self.assertIn('(in a city)', self.ev("T_said('Farm session ended')"))

    def test_a_logout_ends_it_at_its_last_note(self):
        # FARM-05: at the next login the session last noted 10 minutes after its start ended there
        self.login()
        self.run_lua("FG.start(); M.advance(600); M.fire('PLAYER_LOGOUT')")
        self.run_lua("M.timers = {}; M.advance(4000); M.printed = {}; FG.atLogin()")      # logged out: nothing ticks
        self.assertIn('(logout): 10 min.', self.ev("T_said('Farm session ended')"))

    def test_a_reload_keeps_it(self):
        self.login()
        self.run_lua("FG.start(); M.advance(60); M.fire('PLAYER_LOGOUT'); M.advance(20); FG.atLogin()")
        self.assertIsNotNone(self.ev("FG.session()"))

    def test_the_big_button_shows_the_session_and_a_press_starts_it(self):
        # FARM-13: the picked row's button
        self.login()
        h = "NS2.Act.kinds['farm-spot']"
        self.assertEqual(self.ev(f"({h}.label({{title = 'Kill Defias Bandit in Westfall'}}))"), 'Start farming: Kill Defias Bandit in Westfall')
        self.run_lua(f"{h}.press({{title = 'x'}})")
        self.assertIsNotNone(self.ev("FG.session()"))
        self.run_lua("M.advance(300)")
        self.assertTrue(self.ev(f"({h}.label({{title = 'x'}}))").startswith('Farming 5 min'))


class GoalTests(GameCase):
    # FARM-28, FARM-29 (11-17: "it didn't tell me how many i had to go left to farm"; "auto start when i'm at the area
    # and make my first kill")
    def pick(self, zone='Westfall'):
        self.login()
        self.run_lua(f"""
            NS2.plan = NS2.plan or {{wants = {{}}}}
            NS2.Farm.needs = function() return {{{{item = '2589', count = 3}}}} end
            NS2.store:set('farmPick', '{ME}', {{kind = 'item', key = 'item:2589', item = '2589', count = 27, name = 'Linen Cloth',
                label = 'Kill Defias Bandit in Westfall', zone = '{zone}', at = NS2.Game.now()}})
        """)

    def test_the_first_kill_in_the_picked_zone_starts_it_and_the_goal_counts_down(self):
        self.pick()
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00001', 10)")
        self.assertIsNotNone(self.ev("FG.session()"))
        self.assertIsNotNone(self.ev("T_said('Farm session started with your first kill here. Counting Linen Cloth: 0 of 3.')"))
        self.assertEqual(self.ev("FG.panel()[1]"), 'Linen Cloth: 1 of 3, 2 to go')       # the first kill counts
        self.assertIn('Last: +1 Linen Cloth', self.ev("FG.panel()[3]"))
        self.assertIsNotNone(self.ev("T_said('Linen Cloth: 1 of 3 (2 to go).')"))

    def test_at_the_goal_a_line_and_the_button_sets_the_next_batch(self):
        self.pick()
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00001'); M.lootIt({{2589, 2}}, 'Creature-0-1-1-1-116-00002')")
        self.assertIsNotNone(self.ev("T_said('Done: 3 Linen Cloth for your plans')"))
        self.assertEqual(self.ev("FG.panel()[1]"), 'Linen Cloth: 3 of 3, done')
        h = "NS2.Act.kinds['farm-spot']"
        self.assertTrue(self.ev(f"({h}.label({{title = 'x'}}))").startswith('Done: 3 Linen Cloth'))
        self.run_lua(f"{h}.press({{title = 'x'}})")
        self.assertIsNotNone(self.ev("T_said('Next batch: 3 Linen Cloth.')"))
        self.assertEqual(self.ev("FG.panel()[1]"), 'Linen Cloth: 0 of 3, 3 to go')

    def test_when_the_plans_need_no_more_the_press_ends_the_session(self):
        self.pick()
        self.run_lua("M.lootIt({{2589, 3}}, 'Creature-0-1-1-1-116-00001')")
        self.run_lua("NS2.Farm.needs = function() return {} end; NS2.Act.kinds['farm-spot'].press({title = 'x'})")
        self.assertIsNone(self.ev("FG.session()"))
        self.assertIsNotNone(self.ev("T_said('Linen Cloth: enough for your plans.')"))

    def test_no_start_outside_the_picked_zone(self):
        self.pick(zone='Elwynn Forest')
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00001')")
        self.assertIsNone(self.ev("FG.session()"))

    def test_a_session_he_stopped_does_not_start_again_by_itself(self):
        self.pick()
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00001'); FG.stop('stopped')")
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00002')")
        self.assertIsNone(self.ev("FG.session()"))

    def test_the_money_line_gives_an_hourly_rate_after_a_few_minutes(self):
        self.pick()
        self.run_lua("M.lootIt({{2589, 1}}, 'Creature-0-1-1-1-116-00001', 50)")
        self.assertNotIn('an hour', self.ev("FG.panel()[2]"))
        self.run_lua("M.advance(600)")
        self.assertIn('an hour', self.ev("FG.panel()[2]"))
        self.assertTrue(self.ev("FG.panel()[2]").startswith('10 min'))


class ChatTests(GameCase):
    def plan_with_need(self, have):
        self.run_lua(f"""
            T_plan = {{wants = {{{{n = 1, char = '{ME}', acquire = true, items = {{'2589'}}, count = 10, have = {have},
                unmet = 0, tier = 'prof', why = 'for a bag', sources = {{{{kind = 'gather', count = {10 - have}, item = '2589'}}}}}}}},
                holdings = {{}}, reminders = {{}}, stacks = {{}}}}
            NS2.plan = T_plan
        """)

    def test_the_login_line_lists_what_to_farm_and_pickups_say_how_many_are_left_once(self):
        # FARM-25
        self.login()
        self.run_lua("NS2.store:set('iteminfo', '2589', {name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20})")
        self.plan_with_need(2)
        self.run_lua("FG.loginLine = true; FG.afterPlan(T_plan)")
        self.assertIn('To gather or farm for your plans: 8 Linen Cloth', self.ev("T_said('To gather or farm')"))
        self.run_lua("M.printed = {}; M.lootIt({{2589, 3}}, 'Creature-0-1-1-1-116-00001')")
        self.plan_with_need(5)
        self.run_lua("FG.afterPlan(T_plan)")
        self.assertEqual(self.ev("T_said('Linen Cloth')"), '|cff33ff99Arthas Forever|r Linen Cloth: 5 more for your plans.')
        self.run_lua("M.printed = {}; FG.afterPlan(T_plan)")                        # once per change
        self.assertIsNone(self.ev("T_said('Linen Cloth')"))


class PickTests(GameCase):
    def test_go_farm_picks_the_best_spot_and_points_the_arrow(self):
        # MONEY-16, FARM-13: a guide spot in Westfall
        self.login("""
            NS2.FarmData = {zones = {[40] = {'Westfall', 9, 18}}, units = {[116] = {'Defias Bandit', 18, 19, 40, 20, 52, 50, 300, {2589, 30}}},
                nodes = {}, sources = {}, dungeons = {}}
            NS2.GuideData = {zones = {{'Westfall', 1436}}}
        """)
        self.run_lua(f"""
            NS2.store:set('iteminfo', '2589', {{name = 'Linen Cloth', quality = 1, class = 7, sub = 5, sell = 13, stack = 20}})
            NS2.store:addRef('prices', {{['2589'] = {{low7 = 100, ref = 100, v = 1000, qty = 200, listings = 10, c = 2}}}})
            NS2.store:set('identity', '{ME}', {{name = 'Corwin Idlewood', level = 20, faction = 'Alliance', money = 100}})
        """)
        self.run_lua("FG.goFarm()")
        pick = self.ev(f"(NS2.store:get('farmPick', '{ME}'))")
        self.assertEqual(pick['label'], 'Kill Defias Bandit in Westfall')
        self.assertEqual(self.ev("M.waypoint.uiMapID or M.waypoint.position and 1436"), 1436)
        self.assertIn('Farm: Kill Defias Bandit in Westfall', self.ev("T_said('Farm:')"))


class FlipStockGameTests(GameCase):
    def test_a_flips_house_buy_becomes_flip_stock_and_comes_off_when_sold(self):
        # AH-62: the transit entry the house writes for a flip's buy
        self.login()
        self.run_lua(f"""
            NS2.plan = {{wants = {{{{n = 1, char = '{ME}', acquire = true, items = {{'flip:2589'}}, flip = '2589', flipKind = 'house',
                count = 40, have = 0, tier = 'money', sources = {{{{kind = 'house', count = 40, cost = 2000}}}}}}}}, holdings = {{}}}}
            NS2.store:set('transit', '{ME}', {{{{item = '2589', count = 40, from = 'house', how = 'bought', at = 1, id = 'house:1:1'}}}})
        """)
        stock = self.ev(f"(NS2.store:get('flipStock', '{ME}'))['2589']")
        self.assertEqual((stock['count'], stock['unit']), (40, 50))
        # a moment with neither the transit entry nor the bags' stack (the collect) keeps it
        self.run_lua(f"NS2.store:set('transit', '{ME}', {{}}); M.advance(3)")
        self.assertEqual(self.ev(f"(NS2.store:get('flipStock', '{ME}'))['2589'].count"), 40)
        # posted: still none held a few seconds on, so it comes off
        self.run_lua("M.advance(6)")
        self.assertIsNone(self.ev(f"((NS2.store:get('flipStock', '{ME}')) or {{}})['2589']"))


if __name__ == '__main__':
    unittest.main()


class RunGameTests(GameCase):
    """FARM-32, FARM-35, FARM-36 in the game: a run picked, its laps kept, what it says mid-run."""

    RUN = """{key = 'run:Westfall:herb', zone = 'Westfall', kinds = 'herb', place = {map = 1436, x = 0.5, y = 0.5},
        radius = 400, nodes = {'Mageroyal'}, minutes = 30, spotCount = 10, plan = {{item = '785', n = 12, need = 8}}}"""

    def test_a_run_is_the_farm_pick_and_its_first_plan_item_is_counted(self):
        self.login()
        self.run_lua(f"FG.pickRun({self.RUN})")
        p = "FG.picked()"
        self.assertEqual(self.ev(p + '.kind'), 'run')
        self.assertEqual(self.ev(p + '.label'), 'Gather herbs in Westfall')
        self.assertEqual(self.ev(p + '.target'), 'Mageroyal')
        self.assertEqual(self.ev(p + '.item'), '785')
        self.assertEqual(self.ev(p + '.run.radius'), 400)

    def test_its_laps_are_kept_and_a_thin_lap_says_so(self):
        # FARM-36: a lap's take; FARM-35: under half the expected (10 spots x the 25% guess = 2.5; 1 is under 1.25)
        self.login()
        self.run_lua(f"FG.pickRun({self.RUN}); FG.start()")
        self.run_lua("local s = FG.session(); s.gathers = 1; FG.lapDone('run:Westfall:herb', 10, 6)")
        self.assertEqual(self.ev("NS2.store.db.circuits['run:Westfall:herb'].laps[1].nodes"), 1)
        self.assertEqual(self.ev(f"NS2.store:get('runNotice', '{ME}').reason"), 'thin')
        self.assertIsNotNone(self.ev("T_said('Run: this lap brought under half')"))
        self.run_lua("local s = FG.session(); s.gathers = 9; FG.lapDone('run:Westfall:herb', 10, 6)")
        self.assertEqual(self.ev("NS2.store.db.circuits['run:Westfall:herb'].laps[2].nodes"), 8)

    def test_when_its_time_is_up_it_says_so_once_and_never_switches(self):
        self.login()
        self.run_lua(f"FG.pickRun({self.RUN}); FG.start(); M.advance(31 * 60); FG.beat(); FG.beat()")
        self.assertEqual(self.ev(f"NS2.store:get('runNotice', '{ME}').reason"), 'time')
        self.assertEqual(self.ev("FG.picked().kind"), 'run')                    # the run stays his
        n = self.ev("(function() local n = 0 for _, l in ipairs(M.printed) do if l:find('minutes are up', 1, true) then n = n + 1 end end return n end)()")
        self.assertEqual(n, 1)
        self.run_lua("FG.stop('stopped')")
        self.assertIsNone(self.ev(f"NS2.store:get('runNotice', '{ME}')"))

    def test_the_planner_window_opens_with_the_defaults(self):
        self.login()
        self.run_lua("NS2.RunPlanner.show()")
        self.assertTrue(self.ev("NS2.RunPlanner.isShown()"))
        self.assertEqual(self.ev("NS2.RunPlanner.state.goal"), 'mix')
        self.assertEqual(self.ev("NS2.RunPlanner.state.minutes"), 30)
        self.run_lua("NS2.RunPlanner.show('785')")
        self.assertEqual(self.ev("NS2.RunPlanner.state.goal"), 'needs')       # a gather row's item: the plans' items
        self.assertTrue(self.ev("NS2.RunPlanner.state.ticked['785']"))

    def test_one_gathering_skill_shows_its_one_answer_and_each_open_starts_from_the_defaults(self):
        # 11-20: "in the new plan a run wehre is 'Gather'?" (Sparkwright mines only; the row had gone)
        self.login()
        self.run_lua(f"NS2.store:set('skills', '{ME}', {{Mining = {{rank = 40, max = 75}}}})")
        self.run_lua("NS2.RunPlanner.show('2770')")
        self.assertEqual(self.ev("NS2.RunPlanner.state.goal"), 'needs')
        self.run_lua("NS2.RunPlanner.show()")
        self.assertEqual(self.ev("NS2.RunPlanner.state.goal"), 'mix')            # the defaults again
        self.assertEqual(self.ev("NS2.RunPlanner.state.kinds"), 'mine')
        shown = self.ev("(function() local o = {} for _, e in ipairs(NS2.RunPlanner.widgets.q.kinds.buttons) do "
                        "if e.b:IsShown() then o[#o + 1] = rawget(e.b, 'afText'):GetText() end end return table.concat(o, ',') end)()")
        self.assertEqual(shown, 'Ore (Mining 40)')

    def test_a_run_reads_where_how_long_and_what_it_brings(self):
        self.login()
        self.run_lua("NS2.store:set('iteminfo', '2589', {name = 'Linen Cloth', quality = 1, stack = 20})")
        lines = self.ev(f"""(function() local run = {self.RUN}
            run.trip, run.lap, run.spots, run.runMinutes, run.gold = 6, 7, {{Mageroyal = 10}}, 24, 12000
            run.skillTo = {{Herbalism = {{from = 60, to = 68}}}}
            run.plan = {{{{item = '2589', n = 12, need = 8, done = true}}}}
            run.mobs, run.level = {{10, 20}}, 20
            local l = NS2.RunPlanner.lines(run)
            return l[1] .. '|' .. l[2] .. '|' .. l[3] end)()""")
        l1, l2, l3 = lines.split('|')
        self.assertEqual(l1, 'Westfall · 6 min away · lap 7 min · Mageroyal 10')
        self.assertIn('In 30 min (24 there): Linen Cloth 12 ✓', l2)
        self.assertIn('Herbalism 60 → 68', l2)
        self.assertIn('about 1g 20s', l2)
        self.assertEqual(l3, 'Mobs 10-20 (you 20) · estimated')
