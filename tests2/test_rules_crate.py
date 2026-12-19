"""Merchant's Favor rules (RULES.md CRATE-01..24): Favor items are kept, sealed crates wait in the bank
and go to Marcy Baker five at a time, a held Waylaid Crate is filled with its cheapest bundle, and
the Favor table."""
import unittest

from base import CoreCase, ADDON, ROOT

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MINE = ('Rules/Mail.lua', 'Rules/Train.lua', 'Rules/Crate.lua')
LOAD = '\n'.join('assert(loadfile("%s"))("ArthasForever2", NS)' % (ADDON / f).as_posix() for f in MINE)

HELP = """
T.rem = function(rule) for _, r in ipairs(T.p.reminders) do if r.rule == rule then return r end end end
T.rems = function()
    local o = {}
    for _, r in ipairs(T.p.reminders) do o[#o + 1] = r.rule .. ': ' .. r.text end
    return table.concat(o, ' | ')
end
T.errs = function()
    local o = {}
    for _, e in ipairs(T.p.errors) do o[#o + 1] = e.rule .. ' ' .. e.phase .. ': ' .. e.err end
    return table.concat(o, ' | ')
end
-- The wants of an item, in short: "rule tier where count status have".
T.wants = function(item)
    local o = {}
    for _, w in ipairs(T.p.wants) do
        if w.items[1] == item then o[#o + 1] = w.rule .. ' ' .. w.tier .. ' ' .. w.where .. ' ' .. w.count .. ' ' .. w.status .. ' ' .. w.have end
    end
    return table.concat(o, ' | ')
end
T.who = function(level, bags, bank, extra)
    T.char('A', 50000, bags, bank)
    local id = {name = 'A', class = 'WARRIOR', level = level, money = 50000, faction = 'Alliance'}
    for k, v in pairs(extra or {}) do id[k] = v end
    T.s:set('identity', 'A-R', id)
end
T.s:set('iteminfo', '248684', {name = 'Waylaid Crate: Apprentice Textiles', quality = 1, class = 15, sub = 0, stack = 1, req = 10})
T.s:set('iteminfo', '248765', {name = 'Sealed Merchant Crate', quality = 1, class = 15, sub = 0, stack = 20})
T.s:set('iteminfo', '6357', {name = 'Sealed Crate', quality = 1, class = 15, sub = 0, stack = 1})
T.s:set('item', '6357', {open = true})
T.s:set('iteminfo', '2996', {name = 'Bolt of Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 40})
T.s:set('iteminfo', '4231', {name = 'Cured Light Hide', quality = 1, class = 7, sub = 6, stack = 10, sell = 50})
T.s:set('item', '248684', {bundles = {{item = '2996', qty = 20, name = 'Bolt of Linen Cloth'},
    {item = 4231, qty = 2, name = 'Cured Light Hide'}}})
T.s:addRef('prices', {['2996'] = {low7 = 500}, ['4231'] = {low7 = 300}, ['248684'] = {low7 = 1000}})
-- A made-up sale offer for anything, so a keep is what protects.
T.sellAll = function()
    NS.Rules.add{id = 'T-SELL', title = 'The house would buy it', fate = function(ctx, st)
        ctx:offer{fate = 'sell', value = 1000000} end}
end
"""


class Case(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(LOAD + HELP)

    def plan(self, setup):
        self.run_lua(setup + "\nT.plan('A-R')")
        self.assertEqual(self.ev('T.errs()'), '')


class KeepTests(Case):
    def test_a_waylaid_crate_is_never_sold(self):
        self.plan("T.sellAll(); T.who(12, {{'248684', 1}})")
        self.assertTrue(self.ev("T.parts('A-R|bags|0|1')").startswith('1 keep'))

    def test_a_sealed_writ_is_never_sold_and_is_no_crate_to_turn_in(self):
        # CRATE-02a (11-22: Bumblewit posted a Sealed Journeyman's Writ at the house; it opens into a Craftsman's Writ)
        self.plan("""T.sellAll()
            T.s:set('iteminfo', '262888', {name = "Sealed Journeyman's Writ", quality = 3, class = 0, sub = 8, stack = 20, req = 10})
            T.who(12, {{'262888', 5}})""")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '5 keep')
        self.assertEqual(self.ev('T.rems()'), '')                   # five writs are no five sealed crates

    def test_sealed_crates_wait_in_the_bank(self):
        self.plan("T.sellAll(); T.who(12, {{'248765', 2}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '2 keep bank')

    def test_sealed_crates_stay_put_while_a_crate_is_still_to_fill(self):
        # CRATE-15a (11-19: "just keep all the crates in my bags until i'm done right?")
        self.plan("T.sellAll(); T.who(12, {{'248765', 2}, {'248684', 1}, {'4231', 2}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '2 keep')              # no put while a fill waits
        self.plan("T.who(12, {{'248765', 3}})")                                      # all filled: the bank, together
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '3 keep bank')

    def test_a_fishing_crate_is_no_favor_item(self):
        # Classic's own "Sealed Crate" (fishing) is outside Forever's crate ids: the crate rules leave it
        # alone (the bag rules open it, BAG-08), and it never counts toward a turn-in.
        self.plan("T.who(12, {{'6357', 1}, {'248765', 4}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 hold')
        self.assertEqual(self.ev('T.rems()'), '')

    def test_crates_are_never_mailed(self):
        self.plan("""
            NS.Rules.add{id = 'T-NEED', title = 'B wants it', wants = function(ctx)
                if ctx.char == 'B-R' then ctx:want{item = '248684', count = 1, tier = 'ahead'} end end}
            T.who(12, {{'248684', 1}}); T.char('B', 5000, {})""")
        self.assertTrue(self.ev("T.parts('A-R|bags|0|1')").startswith('1 keep'))


CAMP_BANK = """T.s:set('place', 'bank', {{map = 1433, x = 0.097, y = 0.72, zone = 'Redridge Mountains',
    sub = 'Three Corners', wx = -9619, wy = -1891, at = %d}})"""


class TurnInTests(Case):
    def test_four_sealed_no_trip_five_in_the_bags_turn_them_in(self):
        self.plan("T.who(12, {{'248765', 2}}, {{'248765', 2}})")
        self.assertEqual(self.ev('T.rems()'), '')
        self.plan("T.who(12, {{'248765', 5}})")
        self.assertEqual(self.ev('T.rems()'), 'CRATE-16: Turn in 5 sealed crates')
        self.assertIn('Marcy Baker', self.ev("T.rem('CRATE-16').why"))
        self.assertEqual(self.ev("T.rem('CRATE-16').place.kind"), 'Three Corners')

    def test_five_in_the_bank_come_out_at_any_bank_before_the_trip(self):
        # DATA-08b (11-17, at Three Corners: "there absolutely was a banker here but now tis a mailbox???";
        # "yes on all 3"): the camp's banker comes and goes, so they leave a real bank first
        self.plan("T.who(12, {{'248765', 2}}, {{'248765', 3}})")
        self.assertEqual(self.ev('T.rems()'), '')                                   # no trip yet
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '3 keep take')
        self.assertIn("isn't there every day", self.ev("T.p.stacks['A-R|bank|0|1'].parts[1].why"))
        self.plan("T.who(12, {{'248765', 5}}, {{'248765', 3}})")                    # taken out: the trip
        self.assertEqual(self.ev('T.rems()'), 'CRATE-16: Turn in 5 sealed crates')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '3 keep')

    def test_the_stop_is_the_favor_vendors_place_when_seen(self):
        self.plan("""
            T.s:set('vendor', 9100, {name = 'Daniel Stitchsong', place = {zone = 'Redridge Mountains', sub = 'Three Corners'},
                items = {['20000'] = {price = 0, favor = true}}})
            T.s:set('vendorsIn', 'Redridge Mountains', {9100})
            T.who(12, {{'248765', 6}})""")
        self.assertEqual(self.ev("T.rem('CRATE-16').place.npc"), 9100)

    def test_at_three_corners_five_come_out_of_its_bank_on_a_day_its_banker_was_seen(self):
        self.plan(CAMP_BANK % 900 + """
            T.s:set('where', 'A-R', {zone = 'Redridge Mountains', sub = 'Three Corners', map = 1433, town = 'Three Corners'})
            T.who(12, {}, {{'248765', 7}})""")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '5 keep take; 2 keep')
        self.assertEqual(self.ev('T.rems()'), 'CRATE-16: Turn in 5 sealed crates')
        self.assertIsNone(self.ev("T.rem('CRATE-16').place"))
        self.assertIn('its banker was there today', self.ev("T.rem('CRATE-16').why"))

    def test_the_banker_seen_today_they_wait_in_the_bank_until_there(self):
        self.plan(CAMP_BANK % 900 + " T.who(12, {}, {{'248765', 5}})")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '5 keep')
        self.assertEqual(self.ev('T.rems()'), 'CRATE-16: Turn in 5 sealed crates')

    def test_a_banker_seen_another_day_is_no_bank(self):
        # Sun 11-15 a banker, Tue 11-17 a mailbox on the same spot
        self.plan(CAMP_BANK % (1000 - 86400) + """
            T.s:set('where', 'A-R', {zone = 'Redridge Mountains', sub = 'Three Corners', map = 1433, town = 'Three Corners'})
            T.who(12, {}, {{'248765', 5}})""")
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '5 keep take')       # at the next real bank
        self.assertEqual(self.ev('T.rems()'), '')

    def test_the_horde_turns_in_at_durotar_supply(self):
        self.plan("T.who(12, {{'248765', 5}}, nil, {faction = 'Horde'})")
        self.assertIn('Durotar Supply', self.ev("T.rem('CRATE-16').why"))


class FavorTableTests(Case):
    def test_favor_by_tier_and_colour(self):
        f = "NS.Crate.favor('%s', %d)"
        self.assertEqual(self.ev(f % ('Waylaid Crate: Apprentice Textiles', 1)), 5)
        self.assertEqual(self.ev(f % ('Waylaid Crate: Apprentice Fabrics', 2)), 10)
        self.assertEqual(self.ev(f % ('Waylaid Crate: Journeyman Ore', 1)), 10)
        self.assertEqual(self.ev(f % ('Waylaid Crate: Expert Parts', 2)), 30)
        self.assertEqual(self.ev(f % ('Waylaid Crate: Artisan Ingots', 1)), 20)     # 11-17, from the game
        self.assertEqual(self.ev(f % ('Waylaid Crate: Artisan Ingots', 2)), 40)

    def test_who_may_open_a_crate(self):
        self.assertEqual(self.ev("NS.Crate.openLevel('Waylaid Crate: Journeyman Ore')"), 10)
        self.assertEqual(self.ev("NS.Crate.openLevel('Waylaid Crate: Expert Parts')"), 20)
        self.assertEqual(self.ev("NS.Crate.openLevel('Waylaid Crate: Artisan Ingots')"), 35)
        self.assertEqual(self.ev("NS.Crate.openLevel('Waylaid Crate: Expert Parts', 25)"), 25)

    def test_gold_per_favor_for_the_house(self):
        self.plan("T.who(12, {})")
        self.assertEqual(self.ev("NS.Crate.perFavor(NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, "
                                 "{holdingsOf = function() return {} end}), '248684')"), (1000 + 600) / 5)


class FillTests(Case):
    def test_the_cheapest_bundle_joins_the_needs(self):
        self.plan("T.who(12, {{'248684', 1}})")
        self.assertEqual(self.ev("T.wants('4231')"), 'CRATE-10 favor any 2 short 0')
        self.assertEqual(self.ev("T.wants('2996')"), '')
        self.assertIn('5 Merchant', self.ev('T.p.wants[2].why'))

    def test_held_spare_materials_count_at_what_they_would_sell_for(self):
        # 20 held bolts would sell for 19c each (380c), less than 2 hides to buy (600c)
        self.plan("""T.s:addRef('prices', {['2996'] = {low7 = 20}, ['4231'] = {low7 = 300}})
            T.s:set('iteminfo', '2996', {name = 'Bolt of Linen Cloth', quality = 1, class = 7, sub = 5, stack = 20, sell = 10})
            T.who(12, {{'248684', 1}}, {{'2996', 20}})""")
        self.assertEqual(self.ev("T.wants('2996')"), 'CRATE-10 favor bags 20 move 20')
        self.assertEqual(self.ev("T.parts('A-R|bank|0|1')"), '20 keep take')

    def test_crate_and_bundle_in_the_bags_the_big_button_fills_it(self):
        self.plan("T.who(12, {{'248684', 1}, {'4231', 2}})")
        self.assertEqual(self.ev('T.rems()'), 'CRATE-10: Fill Waylaid Crate: Apprentice Textiles')
        self.assertEqual(self.ev("T.rem('CRATE-10').kind"), 'fill')
        self.assertEqual(self.ev("T.rem('CRATE-10').stack"), 'A-R|bags|0|1')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')

    def test_a_bundle_on_its_way_is_never_bought_again(self):
        # CRATE-10b (11-19: "stuck at the auction house buying multiple greater magic essence X4")
        self.plan("T.who(12, {{'248684', 1}}); T.s:set('transit', 'A-R', {{item = '4231', count = 2, from = 'house', how = 'bought', at = 1}})")
        self.assertEqual(self.ev("T.wants('4231')"), 'CRATE-10 favor any 2 move 2')     # on its way: waited for, never bought again
        self.plan("T.s:set('transit', 'A-R', {}); T.who(12, {{'248684', 1}, {'4231', 2}})")
        self.assertEqual(self.ev("T.wants('4231')"), 'CRATE-10 favor bags 2 met 2')     # in the bags: filled there

    def test_the_fill_keeps_the_other_bundle_out_of_the_bags(self):
        # CRATE-13a (11-22: "stuck on bank trying to take 2 stacks and put 2 stacks")
        self.plan("T.who(12, {{'248684', 1}, {'4231', 2}})")
        self.assertTrue(self.ev("T.rem('CRATE-10').holdOut['2996']"))
        self.assertIsNone(self.ev("T.rem('CRATE-10').holdOut['4231']"))

    def test_in_a_city_the_crate_is_filled_at_the_bank(self):
        # CRATE-14a (11-19: crates taken out, filled down the street and carried back to the bank)
        self.plan("T.who(12, {{'248684', 1}, {'4231', 2}})")
        self.assertIsNone(self.ev("T.rem('CRATE-10').place"))                     # out of a city: where he stands
        self.plan("T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true, map = 1453})")
        self.assertEqual(self.ev("T.rem('CRATE-10').place.kind"), 'bank')

    def test_another_full_bundle_in_the_bags_is_banked_first(self):
        self.plan("T.who(12, {{'248684', 1}, {'4231', 2}, {'2996', 20}})")
        self.assertEqual(self.ev('T.rems()'), 'CRATE-10: Bank Bolt of Linen Cloth')
        self.assertEqual(self.ev("T.rem('CRATE-10').kind"), 'bank-put')
        self.assertEqual(self.ev("T.rem('CRATE-10').stack"), 'A-R|bags|0|3')

    def test_a_crate_it_cannot_open_yet_waits_in_the_bank(self):
        self.plan("T.who(8, {{'248684', 1}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')
        self.assertIn('opens at level 10', self.ev("T.p.stacks['A-R|bags|0|1'].parts[1].why"))
        self.assertEqual(self.ev("T.wants('4231')"), '')

    def test_the_crate_never_takes_what_a_plan_needs(self):
        self.plan("""
            NS.Rules.add{id = 'T-PROF', title = 'Leatherworking', wants = function(ctx)
                ctx:keep{item = '4231', count = 2, tier = 'prof'} end}
            T.who(12, {{'248684', 1}, {'4231', 2}})""")
        # CRATE-12 with CRATE-04 (11-17): Favor's gold comes before the professions', yet its fill claims what is held last
        self.assertEqual(self.ev("T.wants('4231')"), 'CRATE-10 favor bags 2 short 0 | T-PROF prof any 2 met 2')

    # CRATE-11b (11-22, Bumblewit at the house: 10 Bronze Bar for her Apprentice Ingots crate bought six times, 20 Copper
    # Ore for her Apprentice Ore crate four times, each lot taken by the 150 push as it came: "why are we not buying an
    # item in the quantity we need?")
    PUSH = """NS.Rules.add{id = 'T-PUSH', title = 'the 150 push', wants = function(ctx)
            ctx:want{item = '4231', count = 4, tier = 'legacy', why = 'a craft uses it'} end}"""

    def haves(self):
        return self.ev("""(function() local o = {}
            for _, w in ipairs(T.p.wants) do if w.items[1] == '4231' then o[#o + 1] = w.rule .. ' ' .. w.have end end
            table.sort(o); return table.concat(o, ', ') end)()""")

    def test_a_fill_bought_for_a_crate_held_is_never_taken_by_another_plan(self):
        self.plan(self.PUSH + """
            T.who(12, {{'248684', 1}})
            T.s:set('transit', 'A-R', {{item = '4231', count = 2, from = 'house', how = 'bought', at = 1}})
            T.s:set('planBuys', 'A-R', {['4231'] = {n = 2, fill = 2, rule = 'CRATE-10', at = 1, held = 0}})""")
        self.assertEqual(self.haves(), 'CRATE-10 2, T-PUSH 0')
        # so the crate asks for nothing more at the house
        self.assertEqual(self.ev("(function() for _, w in ipairs(T.p.wants) do if w.rule == 'CRATE-10' then return w.unmet end end end)()"), 0)

    def test_a_record_from_before_counts_its_crate_buys_too(self):
        # her saved record: 60 Bronze Bar, the newest buy the crate's, no `fill` yet
        self.plan(self.PUSH + """
            T.who(12, {{'248684', 1}})
            T.s:set('transit', 'A-R', {{item = '4231', count = 2, from = 'house', how = 'bought', at = 1}})
            T.s:set('planBuys', 'A-R', {['4231'] = {n = 2, rule = 'CRATE-10', at = 1, held = 0}})""")
        self.assertEqual(self.haves(), 'CRATE-10 2, T-PUSH 0')

    def test_only_what_the_crates_take_is_theirs_across_every_stack(self):
        # 6 bought for the crate in three lots: the crate keeps its 2, the push takes the other 4
        self.plan(self.PUSH + """
            T.who(12, {{'248684', 1}})
            T.s:set('transit', 'A-R', {{item = '4231', count = 2, from = 'house', how = 'bought', at = 1},
                {item = '4231', count = 2, from = 'house', how = 'bought', at = 2},
                {item = '4231', count = 2, from = 'house', how = 'bought', at = 3}})
            T.s:set('planBuys', 'A-R', {['4231'] = {n = 6, fill = 6, rule = 'CRATE-10', at = 1, held = 0}})""")
        self.assertEqual(self.haves(), 'CRATE-10 2, T-PUSH 4')

    def test_with_no_crate_held_the_rest_is_anyones(self):
        self.plan(self.PUSH + """
            T.who(12, {{'4231', 2}})
            T.s:set('planBuys', 'A-R', {['4231'] = {n = 2, fill = 2, rule = 'CRATE-10', at = 1, held = 0}})""")
        self.assertEqual(self.haves(), 'T-PUSH 2')

    def test_the_craft_plans_never_count_the_crates_fill_as_theirs(self):
        # the push's craft plan counted the crate's bars as its own, so it smelted fewer and bought 10 more each time
        self.plan("""
            NS.Rules.add{id = 'T-LOOK', title = 'what the craft plan counts', wants = function(ctx)
                T.counted = NS.Prof.heldCounts(ctx, ctx.char)['4231'] or 0
                T.inBags = NS.Prof.heldCounts(ctx, ctx.char, 'bags')['4231'] or 0
                T.onWay = NS.Prof.heldCounts(ctx, ctx.char, 'transit')['4231'] or 0 end}
            T.who(12, {{'248684', 1}, {'4231', 3}})
            T.s:set('transit', 'A-R', {{item = '4231', count = 2, from = 'house', how = 'bought', at = 1}})
            T.s:set('planBuys', 'A-R', {['4231'] = {n = 2, fill = 2, rule = 'CRATE-10', at = 1, held = 0}})""")
        self.assertEqual(self.ev('T.counted'), 3)              # 5 held, the crate's 2 left out
        self.assertEqual(self.ev('T.inBags'), 3)               # the 2 on their way are the crate's
        self.assertEqual(self.ev('T.onWay'), 0)

    def test_no_bundle_list_yet_the_crate_waits_in_the_bank(self):
        self.plan("T.s:set('item', '248684', {}); T.who(12, {{'248684', 1}})")
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep bank')
        self.assertEqual(self.ev('T.rems()'), '')



# Buying at the house (CRATE-06): crate 248684 (Apprentice, 5 Favor) usually 10s; its cheapest fill is
# 2 Cured Light Hide at 3s (the bolts sell rarely, so they are never bought on a guess).
BUY = """
T.prices = function(extra)
    local p = {['2996'] = {low7 = 500}, ['4231'] = {low7 = 300, v = 1000}, ['248684'] = {low7 = 1000, v = 1000}}
    for k, v in pairs(extra or {}) do p[k] = v end
    T.s:addRef('prices', p)
end
T.check = function(item, c) c.at = c.at or T.now; T.s:set('houseCheck', 'M|' .. item, c) end
T.buyer = function(money, bags, bank, extra)
    local e = {market = 'M', money = money}
    for k, v in pairs(extra or {}) do e[k] = v end
    T.who(12, bags or {}, bank, e)
end
T.crate = function(id)
    for _, w in ipairs(T.p.wants) do if w.items[1] == 'crate:' .. (id or '248684') then return w end end
end
-- The crate buy's sources in short: "count item cost [guess]; ...".
T.buys = function(id)
    local w = T.crate(id)
    if not w then return '' end
    local o = {}
    for _, s in ipairs(w.sources) do
        o[#o + 1] = s.count .. ' ' .. tostring(s.item) .. ' ' .. s.cost .. (s.guess and ' guess' or '') .. (s.waiting and ' waiting' or '')
    end
    return table.concat(o, '; ')
end
T.capital = function() T.s:set('where', 'A-R', {zone = 'Stormwind City', town = 'Stormwind City', capital = true, map = 1453}) end
T.fight = function(cost)
    NS.Rules.add{id = 'T-FIGHT', title = 'food', wants = function(ctx)
        ctx:want{item = '7001', count = 1, tier = 'fight'} end,
        source = function(ctx, w) if w.items[1] == '7001' then ctx:offer{kind = 'vendor', npc = 1, cost = cost} end end}
end
T.gear = function(cost)
    NS.Rules.add{id = 'T-GEAR', title = 'a piece of gear', wants = function(ctx)
        ctx:want{item = '7000', count = 1, tier = 'gear'} end,
        source = function(ctx, w) if w.items[1] == '7000' then ctx:offer{kind = 'vendor', npc = 1, cost = cost} end end}
end
"""


class BuyTests(Case):
    def setUp(self):
        super().setUp()
        # the house's own source (AH-43) buys the fill of a crate held (CRATE-10)
        self.run_lua('assert(loadfile("%s"))("ArthasForever2", NS)' % (ADDON / 'Rules/House.lua').as_posix())
        self.run_lua(BUY)
        # the buying itself: Favor is wanted without end here (CRATE-04a's limit has its own tests below)
        self.run_lua('NS.Crate.realShort = NS.Crate.favorShort; NS.Crate.favorShort = function() return 1e9 end')
        self.run_lua('NS.Crate.realTop = NS.Crate.topShort; NS.Crate.topShort = function() return nil end')   # CRATE-04b: below

    def test_favor_is_bought_only_as_far_as_it_is_short(self):
        # CRATE-04a (11-19: "its buying still a ton of waylaid crates.... our goal was to get to 150 right in skills?")
        self.run_lua("NS.Crate.favorShort = function() return T.short end; T.short = 0")
        self.plan("T.prices(); T.buyer(50000)")
        self.assertEqual(self.ev('T.buys()'), '')                                   # Favor covers it: no crate
        self.plan("T.short = 5")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')   # one crate of 5 Favor

    def test_the_character_whose_favor_earns_most_buys_first(self):
        # CRATE-04b (11-20: "buy what is selling for the most first"; "2. yes")
        self.run_lua("NS.Crate.favorShort = function(ctx) return 10 end")
        self.run_lua("""NS.Crate.topShort = function() return {char = 'B-R', day = 5000, short = 10} end""")
        self.plan("T.prices(); T.buyer(50000); T.char('B', 0, {})")
        self.assertEqual(self.ev('T.buys()'), '')                                  # A waits for B's dearer need
        gold = "(function() for _, r in ipairs(T.p.reminders) do if r.id == 'favor-gold' then return r.char end end end)()"
        self.assertEqual(self.ev(gold), 'B-R')                                      # B, short of gold, is sent some
        self.assertEqual(self.ev("T.p.gold[1] and T.p.gold[1].to"), 'B-R')
        self.run_lua("""NS.Crate.topShort = function() return {char = 'A-R', day = 5000, short = 10} end; T.plan('A-R')""")
        self.assertNotEqual(self.ev('T.buys()'), '')                               # its turn

    def test_a_nearly_free_crate_is_bought_however_much_favor_is_held(self):
        # CRATE-07a, CRATE-04d (11-20: "anything at ALL that is close to breakeven automatically gets bought ... at 100% of
        # all the gold"; "yes at 90%"): the turn-in pays 50c a Favor point, 2s 50c for this crate's 5; with hides at 1s
        # its fill costs 2s, so a crate at up to 77c pays 90% back
        self.run_lua("NS.Crate.favorShort = function() return 0 end")
        self.plan("T.prices({['4231'] = {low7 = 100, v = 1000}}); T.buyer(50000); T.capital()")
        self.assertEqual(self.ev('T.buys()'), '')                                   # 10s on the feed: not short, not free
        self.plan("T.check('248684', {levels = {{price = 30, qty = 3}, {price = 1000, qty = 5}}, low = 30})")
        # the three at 30c, never the 10s ones after them (11-20's fix)
        self.assertEqual(self.ev('T.buys()'), '6 4231 600 guess; 3 248684 90 guess')
        self.assertEqual(self.ev('T.crate().sources[2].limit'), 77)                # the house never pays more
        self.assertTrue(self.ev('T.crate().free'))
        self.assertIn('Nearly free', self.ev('T.crate().why'))
        self.assertIn('back when turned in', self.ev('T.crate().why'))

    def test_a_nearly_free_crate_needs_the_house_s_own_look(self):
        # CRATE-04d: the feed's price is hours old: a crate is nearly free only on what the house showed within the hour
        self.run_lua("NS.Crate.favorShort = function() return 0 end")
        self.plan("T.prices({['248684'] = {low7 = 30, v = 1000}, ['4231'] = {low7 = 100, v = 1000}}); T.buyer(50000); T.capital()")
        self.assertEqual(self.ev('T.buys()'), '')

    def test_crates_that_could_be_nearly_free_are_searched_each_visit(self):
        # CRATE-04e (11-20: "we need special attention to crates that when returned only cost 10%... we can't pass on
        # those"): hides at 3s fill it for 6s, more than the 2s 50c it pays back: never; at 1s, 2s: watched
        self.plan("T.prices(); T.buyer(50000)")
        self.run_lua("T.view = T.s:view(); T.ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})")
        self.assertEqual(self.ev("table.concat(NS.Crate.toWatch(T.ctx), ',')"), '')
        self.plan("T.prices({['4231'] = {low7 = 100, v = 1000}})")
        self.run_lua("T.view = T.s:view(); T.ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})")
        self.assertEqual(self.ev("table.concat(NS.Crate.toWatch(T.ctx), ',')"), '248684')

    def test_a_cheap_crate_stocks_favor_for_recipes_within_50_skill(self):
        # CRATE-04c ("3. yes"): 0 short within 10 skill, 5 within 50
        self.run_lua("NS.Crate.favorShort = function(ctx, horizon) if horizon then return 5 end return 0 end")
        self.plan("T.prices(); T.buyer(50000); T.capital()")
        self.assertEqual(self.ev('T.buys()'), '')                                   # at its usual price: no stock
        self.plan("T.check('248684', {levels = {{price = 700, qty = 3}}, low = 700})")   # 70% of 10s: cheap
        self.assertIn('248684', self.ev('T.buys()'))

    def test_the_favor_short_counts_what_is_held_and_coming(self):
        self.run_lua("""
            NS.Crate.favorShort = NS.Crate.realShort
            T.buyer(50000, {{'248684', 1}})
            T.s:set('favor', 'A-R', {amount = 40, standing = 4})
            NS.Recipes = NS.Recipes or {}
            NS.Recipes.favorProfits = function() return {{favor = 45, ready = true, item = '9999'}, {favor = 45, soon = true, item = '9998'}} end
            T.view = T.s:view()
            T.ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return NS.Planner.holdings(T.view, 'A-R') end})
        """)
        # 90 needed, 40 held, the held Apprentice Textiles crate pays 5
        self.assertEqual(self.ev("NS.Crate.favorShort(T.ctx)"), 45)

    def test_a_crate_is_bought_with_its_fill_the_fill_first(self):
        # CRATE-05: "buy the crates and fill them in one go"; CRATE-24: on the usual price, never a trip
        self.plan("T.prices(); T.buyer(50000)")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')
        self.assertEqual(self.ev('T.crate().tier'), 'favor')
        self.assertIn("Merchant's Favor", self.ev('T.crate().why'))
        self.assertIn('2 Cured Light Hide', self.ev('T.crate().why'))

    def test_the_rows_say_buy_the_hides_and_the_crate_near_the_house_only(self):
        self.plan("T.prices(); T.buyer(50000)")
        self.run_lua("""
            T.s:set('place', 'house', {{wx = 100, wy = 0}})
            local dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end return math.abs(a.wx - b.wx) end
            T.rowsAt = function(x)
                local e = NS.Errands.build(T.p, T.view, {char = 'A-R', here = {wx = x, wy = 0}, dist = dist, town = 'Stormwind City'})
                local o = {}
                for _, r in ipairs(e.rows) do o[#o + 1] = r.title .. (r.grey and (' [' .. r.grey .. ']') or '') end
                return table.concat(o, ' | ')
            end""")
        # CRATE-24, CITY-21: a crate buy is a trip only when the house is near (the house checks both first, AH-27)
        self.assertEqual(self.ev('T.rowsAt(90)'), 'Buy 1 Waylaid Crate: Apprentice Textiles | Buy 2 Cured Light Hide')
        self.assertIn('next at the house', self.ev('T.rowsAt(-300)'))

    def test_the_crafts_plan_is_walked_once_not_again_from_inside(self):
        # UI-46b (11-18: 380-480 ms frames on Ashgrove at every disenchant): Favor's hold, asked inside the crafts walk,
        # looked at the crates to buy, which asked the crafts plan again: ~200 walks deep
        self.run_lua("""T.depth, T.most = 0, 0
            local walk = NS.Prof.walk
            NS.Prof.walk = function(...)
                T.depth = T.depth + 1; if T.depth > T.most then T.most = T.depth end
                local r = walk(...); T.depth = T.depth - 1; return r
            end""")
        self.plan("T.prices(); T.buyer(50000)")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')
        self.assertEqual(self.ev('T.most'), 1)

    def test_favor_takes_up_to_half_the_spare_gold(self):
        # CRATE-04 (11-17: "#3, half the spare"): 16s a set; 31s 60c spare after the floor is 15s 80c for Favor: nothing
        self.plan("T.prices(); T.buyer(3400)")
        self.assertEqual(self.ev('T.buys()'), '')
        self.plan("T.prices(); T.buyer(3440)")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')
        # gear is below Favor now: it takes from the other half, not the crates'
        self.plan("T.gear(500); T.prices(); T.buyer(3440)")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')
        # what a higher step spends first (ready to fight) is not the crates'
        self.plan("T.fight(500); T.prices(); T.buyer(3440)")
        self.assertEqual(self.ev('T.buys()'), '')

    def test_no_crate_to_buy_one_greyed_line_at_the_house(self):
        # CRATE-23 (11-15: "where would i see that ... i probably just don't have enought gold")
        self.plan("T.prices(); T.buyer(1000); T.capital()")
        r = "T.rem('CRATE-06')"
        self.assertEqual(self.ev(f'{r}.text'), 'Waylaid Crates: waiting for spare gold')
        self.assertTrue(self.ev(f'{r}.waiting'))
        self.assertEqual(self.ev(f'{r}.place.kind'), 'house')
        self.assertIn('Waylaid Crate: Apprentice Textiles', self.ev(f'{r}.why'))
        self.assertIn('16s with its fill', self.ev(f'{r}.why'))
        self.assertIn("Favor's half of your spare gold: 3s 80c", self.ev(f'{r}.why'))
        # away from the capitals no line
        self.plan("T.s:forget('where', 'A-R'); T.prices(); T.buyer(1000)")
        self.assertEqual(self.ev('T.rems()'), '')

    def test_the_grey_line_when_the_gold_runs_out_after_the_higher_steps(self):
        # ready to fight (#1) spends 5s first: 27s spare, 13s 50c for Favor
        self.plan("T.fight(500); T.prices(); T.buyer(3440); T.capital()")
        self.assertEqual(self.ev('T.buys()'), '')
        self.assertIn("Favor's half of your spare gold: 13s 50c", self.ev("T.rem('CRATE-06').why"))

    def test_the_house_check_decides_how_many_at_most_15_percent_over_usual(self):
        # CRATE-06: a good price is at most 15% over usual (11s 50c here); no limit on how many
        self.plan("""T.prices(); T.buyer(50000)
            T.check('248684', {levels = {{price = 1100, qty = 2}, {price = 1140, qty = 1}, {price = 1200, qty = 4}}, low = 1100})""")
        self.assertEqual(self.ev('T.buys()'), '6 4231 1800 guess; 3 248684 3340 guess')

    def test_the_limit_is_15_percent_over_its_normal_price(self):
        # CRATE-06 (11-17, asked: "Normal price"): crates trade well over their 7-day low (Apprentice Herbs: low 5s,
        # yesterday 9s), so the low found none; the feed's normal price is the measure (13s 80c here)
        self.plan("""T.prices({['248684'] = {low7 = 1000, normal = 1200, v = 1000}}); T.buyer(50000)
            T.check('248684', {levels = {{price = 1300, qty = 2}, {price = 1400, qty = 1}}, low = 1300})""")
        self.assertEqual(self.ev('T.buys()'), '4 4231 1200 guess; 2 248684 2600 guess')   # the 7-day low (11s 50c) found none

    def test_none_at_a_good_price_says_so(self):
        self.plan("""T.prices(); T.buyer(50000); T.capital()
            T.check('248684', {levels = {{price = 1200, qty = 4}}, low = 1200})""")
        self.assertEqual(self.ev('T.buys()'), '')
        self.assertEqual(self.ev("T.rem('CRATE-06').text"), 'Waylaid Crates: none at a good price')

    def test_never_an_empty_crate_its_fill_must_be_at_the_house(self):
        # the hides sell rarely too: no fill to buy, so no crate
        self.plan("T.prices({['4231'] = {low7 = 300}}); T.buyer(50000); T.capital()")
        self.assertEqual(self.ev('T.buys()'), '')
        self.assertEqual(self.ev("T.rem('CRATE-06').text"), 'Waylaid Crates: its fill is not at the house')

    def test_a_spare_hide_held_goes_in_and_only_the_rest_is_bought(self):
        # CRATE-11: held spare counts; it is kept from any sale meanwhile
        self.plan("T.sellAll(); T.prices(); T.buyer(50000, {{'4231', 1}})")
        self.assertEqual(self.ev('T.buys()'), '1 4231 300 guess; 1 248684 1000 guess')
        self.assertEqual(self.ev("T.parts('A-R|bags|0|1')"), '1 keep')

    def test_the_crate_held_is_filled_first(self):
        # CRATE-05: the crate it holds takes its 2 hides first (6s set aside): Favor's 21s 80c (half of 43s 60c) buys
        # no second crate; 22s does
        self.plan("T.prices(); T.buyer(4600, {{'248684', 1}})")
        self.assertEqual(self.ev('T.buys()'), '')
        self.assertEqual(self.ev("T.wants('4231')"), 'CRATE-10 favor any 2 acquire 0')
        self.plan("T.prices(); T.buyer(4640, {{'248684', 1}})")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')

    def test_a_fill_bought_for_a_crate_is_the_crates_though_a_plan_uses_it(self):
        # CRATE-11a (11-19: "stuck at the auction house buying multiple greater magic essence X4")
        code = """T.prices(); T.buyer(50000)
            NS.Rules.add{id = 'T-PLAN', title = 'leather', wants = function(ctx)
                ctx:want{item = '4231', count = 2, tier = 'prof', why = 'a plan uses it'} end}
            NS.Earn.planMaterials = function() return {['4231'] = true} end"""
        self.plan(code)
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')
        # the 2 bought for the crate, on their way: the crate comes next, and the plan does not take them
        self.plan("""T.s:set('transit', 'A-R', {{item = '4231', count = 2, from = 'house', how = 'bought', at = 1}})
            T.s:set('planBuys', 'A-R', {['4231'] = {n = 2, rule = 'CRATE-06', at = 1, held = 0}})""")
        self.assertEqual(self.ev('T.buys()'), '1 248684 1000 guess')
        self.assertEqual(self.ev("T.wants('4231')"), 'CRATE-06 favor any 2 move 2 | T-PLAN prof any 2 acquire 0')

    def test_held_beyond_what_the_craft_plan_needs_is_spare_for_a_crate(self):
        # CRATE-12b (11-19: 17 Greater Magic Essence in the bank, asked to buy 4 more)
        self.plan("""T.prices(); T.buyer(50000, {}, {{'4231', 17}})
            NS.Prof.plan = function() return {crafts = {{parts = {{item = '4231', need = 3, per = 1}}}}} end""")
        self.assertEqual(self.ev('T.buys()'), '1 248684 1000 guess')               # the fill is held: the crate only

    def test_not_bought_again_just_after_a_buy(self):
        # CRATE-24: the house's next look shows what is left
        self.plan("T.prices(); T.buyer(50000); T.s:set('recentBuys', 'A-R', {['248684'] = {at = 990, rule = 'CRATE-06'}})")
        self.assertEqual(self.ev('T.buys()'), '')
        self.plan("""T.prices(); T.buyer(50000); T.s:set('recentBuys', 'A-R', {['248684'] = {at = 990, rule = 'CRATE-06'}})
            T.check('248684', {at = 995, levels = {{price = 1000, qty = 1}}, low = 1000})""")
        self.assertEqual(self.ev('T.buys()'), '2 4231 600 guess; 1 248684 1000 guess')

    def test_a_crate_it_cannot_open_is_not_bought(self):
        self.plan("T.prices(); T.who(8, {}, nil, {market = 'M', money = 50000})")
        self.assertEqual(self.ev('T.buys()'), '')

    def test_only_the_character_playing_buys(self):
        # CRATE-01: each character buys its own, when it is played
        self.run_lua("T.prices(); T.buyer(50000); T.char('B', 50000, {}); T.plan('B-R')")
        self.assertEqual(self.ev('T.crate().char'), 'B-R')
        self.run_lua("T.plan('A-R')")
        self.assertEqual(self.ev('T.crate().char'), 'A-R')

    def test_best_favor_per_gold_first(self):
        # CRATE-07: a green crate pays twice: 248702 (10 Favor) at 30s with its fill beats 248684 (5) at 16s
        self.plan("""
            T.s:set('iteminfo', '248702', {name = 'Waylaid Crate: Apprentice Fabrics', quality = 2, class = 15, sub = 0, stack = 1, req = 10})
            T.prices({['248702'] = {low7 = 2400, v = 1000}}); T.buyer(50000)""")
        order = self.ev("(function() local o = {} for _, w in ipairs(T.p.wants) do "
                        "if w.crateBuy then o[#o + 1] = w.crateBuy.item end end return table.concat(o, ',') end)()")
        self.assertEqual(order, '248702,248684')
        self.assertEqual(self.ev("T.buys('248702')"), '2 4231 600 guess; 1 248702 2400 guess')

    def test_a_cheaper_crate_when_the_best_is_out_of_reach_at_the_favor_step(self):
        # 248702 (30s a set) is the better Favor per gold, but a gear buy leaves 20s 60c: 248684 (16s) is bought
        self.plan("""
            T.s:set('iteminfo', '248702', {name = 'Waylaid Crate: Apprentice Fabrics', quality = 2, class = 15, sub = 0, stack = 1, req = 10})
            T.gear(3000); T.prices({['248702'] = {low7 = 2400, v = 1000}}); T.buyer(5300)""")
        self.assertEqual(self.ev("T.buys('248702')"), '')
        self.assertEqual(self.ev("T.buys('248684')"), '2 4231 600 guess; 1 248684 1000 guess')

    def test_bundles_come_from_the_crate_table_when_the_tooltip_is_not_read(self):
        # Q-ITEM-15: a tooltip read that did not resolve every name falls back on his crates' table
        self.plan("""T.s:set('item', '248684', {bundles = {{qty = 40, name = 'Linen Cloth'}}})
            T.s:set('iteminfo', '2318', {name = 'Light Leather', quality = 1, class = 7, sub = 6, stack = 20, sell = 15})
            T.prices({['2589'] = {low7 = 22, v = 1000}, ['2318'] = {low7 = 25, v = 1000}}); T.buyer(50000)""")
        self.assertEqual(self.ev('T.buys()'), '20 2318 500 guess; 1 248684 1000 guess')



# Favor recipes (CRATE-19, CRATE-20): Stondry Darkhammer (256730) sells Blacksmithing plans for Favor at
# 30, 60, 90 and 120; Tidwell, a level 23 paladin blacksmith, has read 45 Favor at Neutral.
FAVOR = """
assert(loadfile("%s"))("ArthasForever2", NS)
local function item(id, t) T.s:set('iteminfo', id, t) end
item('251356', {name = "Plans: Guard's Boots", quality = 2, class = 9, sub = 4, req = 0, bind = 1})
item('251419', {name = "Plans: Sentinel's Gauntlet", quality = 2, class = 9, sub = 4, req = 0, bind = 1})
item('251465', {name = 'Plans: Thorium Greatmace', quality = 2, class = 9, sub = 4, req = 0, bind = 1})
item('251471', {name = 'Plans: Legionite Glaive', quality = 2, class = 9, sub = 4, req = 0, bind = 1})
item('250504', {name = "Guard's Boots", quality = 3, class = 4, sub = 3, req = 17, bind = 1, equip = 'INVTYPE_FEET'})
item('250567', {name = "Sentinel's Gauntlet", quality = 3, class = 4, sub = 3, req = 20, bind = 1, equip = 'INVTYPE_HAND'})
item('250613', {name = 'Thorium Greatmace', quality = 3, class = 2, sub = 5, req = 20, bind = 1, equip = 'INVTYPE_2HWEAPON'})
item('250999', {name = 'Gustwoven Belt', quality = 3, class = 4, sub = 2, req = 17, bind = 1, equip = 'INVTYPE_WAIST'})
T.s:set('vendor', 256730, {name = 'Stondry Darkhammer', place = {zone = 'Redridge Mountains', sub = 'Three Corners'},
    items = {['251356'] = {price = 0, favor = true}, ['251419'] = {price = 0, favor = true},
             ['251465'] = {price = 0, favor = true}, ['251471'] = {price = 0, favor = true}}})
for _, k in ipairs({'251356', '251419', '251465', '251471'}) do T.s:set('sells', k, {256730}) end
T.s:set('favorCost', 256730, {['251356'] = {favor = 30, recipe = true}, ['251419'] = {favor = 60, recipe = true},
    ['251465'] = {favor = 90, recipe = true}, ['251471'] = {favor = 120, recipe = true}, ['271622'] = {favor = 1000}})
T.smith = function(favor, standing)
    T.who(23, {}, nil, {class = 'PALADIN'})
    T.s:set('skills', 'A-R', {Blacksmithing = {rank = 110, max = 150}})
    if favor then T.s:set('favor', 'A-R', {amount = favor, standing = standing or 4}) end
end
T.src = function(product, name)
    T.view = T.s:view()
    local out = {holdingsOf = function() return {} end}
    local ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, out)
    return NS.Recipes.favorSource(ctx, 'Blacksmithing', {name = name, item = product, learned = false})
end
""" % (ADDON / 'Rules/Recipes.lua').as_posix()


class FavorRecipeTests(Case):
    def setUp(self):
        super().setUp()
        self.run_lua(FAVOR)

    def test_a_standing_by_its_price_tier(self):
        # CRATE-20: the cheapest open to all, the next at Friendly, the dearer at Honored
        f = "NS.Crate.standingFor(T.s:get('favorCost', 256730), '%s')"
        self.assertEqual([self.ev(f % k) for k in ('251356', '251419', '251465', '251471')], [4, 5, 6, 6])
        self.assertIsNone(self.ev(f % '271622'))                                 # no recipe: no standing

    def test_a_favor_gear_recipe_the_smith_can_wear(self):
        # CRATE-19: Favor and gold buy different things: no gold
        self.run_lua("T.smith(45)")
        s = "T.src('250504', \"Guard's Boots\")"
        self.assertEqual(self.ev(f'{s}.kind'), 'vendor')
        self.assertEqual(self.ev(f'{s}.cost'), 0)
        self.assertEqual(self.ev(f'{s}.favor'), 30)
        self.assertEqual(self.ev(f'{s}.npc'), 256730)
        self.assertEqual(self.ev(f'{s}.item'), '251356')
        self.assertTrue(self.ev(f'{s}.ready'))
        self.assertTrue(self.ev(f'{s}.own'))

    def test_not_ready_without_the_favor_or_the_standing(self):
        self.run_lua("T.smith(20)")
        self.assertFalse(self.ev("T.src('250504', \"Guard's Boots\").ready"))
        self.run_lua("T.smith(100, 4)")
        self.assertFalse(self.ev("T.src('250567', \"Sentinel's Gauntlet\").ready"))     # Friendly needed
        self.run_lua("T.smith(100, 5)")
        self.assertTrue(self.ev("T.src('250567', \"Sentinel's Gauntlet\").ready"))

    def test_never_on_a_guess_and_only_the_smiths_own_gear(self):
        self.run_lua("T.smith(nil)")
        self.assertIsNone(self.ev("T.src('250504', \"Guard's Boots\")"))         # Favor never read
        self.run_lua("T.smith(45)")
        self.assertIsNone(self.ev("T.src('250999', 'Gustwoven Belt')"))          # leather: not a paladin's
        self.assertIsNone(self.ev("T.src('2840', 'Copper Bar')"))                # no gear

    def test_the_gold_paths_never_see_a_favor_recipe(self):
        # the skill path and AH-56 ask RC.source: Favor is spent on gear recipes only
        self.run_lua("T.smith(45)")
        self.assertIsNone(self.ev("""(function()
            T.view = T.s:view()
            local ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})
            return NS.Recipes.source(ctx, 'Blacksmithing', {name = "Guard's Boots", item = '250504', learned = false})
        end)()"""))

    def plan_with(self, favor, picks):
        # the gear plan's picks (Rules/Prof.lua), as P.plan gives them
        self.plan(f"""
            T.smith({favor}, 6)
            T.picks = {{{picks}}}
            NS.Prof.plan = function(ctx)
                if ctx.char ~= 'A-R' then return {{crafts = {{}}, lessons = {{}}, recipeBuys = {{}}}} end
                local crafts = {{}}
                for _, p in ipairs(T.picks) do
                    crafts[#crafts + 1] = {{purpose = 'gear', tier = 'gear', prof = 'Blacksmithing', product = p[1], learned = false,
                        forChar = 'A-R', slot = p[3], gain = p[4], why = 'Upgrade',
                        src = {{kind = 'vendor', cost = 0, favor = p[5], item = p[2], npc = 256730, ready = true, own = true, standing = 4}}}}
                end
                return {{crafts = crafts, lessons = {{}}, recipeBuys = {{}}}}
            end""")

    def test_favor_buys_weapons_first_while_it_lasts(self):
        # CRATE-19: "weapons first"; 100 Favor: the mace (90), then nothing left for the boots (30)
        picks = "{'250504', '251356', 8, 0.9, 30}, {'250613', '251465', 16, 0.3, 90}"
        self.plan_with(100, picks)
        self.assertEqual(self.ev('T.rems()'), 'CRATE-19: Buy Plans: Thorium Greatmace for 90 Favor')
        r = "T.rem('CRATE-19')"
        self.assertEqual(self.ev(f'{r}.kind'), 'favor-buy')
        self.assertEqual(self.ev(f'{r}.place.npc'), 256730)
        self.assertIn("It costs 90 of your 100 Merchant's Favor", self.ev(f'{r}.why'))
        self.plan_with(130, picks)
        self.assertEqual(self.ev('T.rems()'), 'CRATE-19: Buy Plans: Thorium Greatmace for 90 Favor | '
                                              "CRATE-19: Buy Plans: Guard's Boots for 30 Favor")

    def test_gold_first_a_recipe_that_sells_before_the_gear_recipes(self):
        # CRATE-19a (11-19: "we need to switch our strategy to gold first"; "1. yes")
        picks = "{'250504', '251356', 8, 0.9, 30}, {'250613', '251465', 16, 0.3, 90}"
        self.run_lua("""
            NS.Earn = NS.Earn or {}
            NS.Earn.soldPerDay = function() return 300 end
            NS.Recipes.favorProfits = function(ctx)
                return {{r = {item = '2840', qty = 1}, prof = 'Blacksmithing', item = '251471', favor = 30, npc = 256730,
                    ready = true, p = {each = 50, perDay = 30, day = 1500, soldP = 100, payback = 4}}}
            end""")
        self.plan_with(100, picks)
        # the recipe that sells (30), then the boots (30): the mace (90) no longer fits
        self.assertEqual(self.ev('T.rems()'), 'CRATE-19: Buy Plans: Legionite Glaive for 30 Favor | '
                                              "CRATE-19: Buy Plans: Guard's Boots for 30 Favor")
        why = self.ev("T.p.reminders[1].why")
        self.assertIn('For gold', why)
        self.assertIn('paying its Favor back in 4 days', why)

    def test_favor_waits_for_a_better_recipe_coming_soon(self):
        # CRATE-19b (11-19: Ashgrove's 85 Favor and Lesser Mageblood Elixir 5 Alchemy away)
        self.run_lua("""
            NS.Earn = NS.Earn or {}
            NS.Earn.soldPerDay = function() return 300 end
            T.soonReady = false
            NS.Recipes.favorProfits = function(ctx)
                return {{r = {item = '2840', qty = 1}, prof = 'Blacksmithing', item = '251471', favor = 45, npc = 256730,
                         ready = T.soonReady, soon = not T.soonReady or nil, p = {each = 90, perDay = 30, day = 2700, soldP = 100, payback = 2}},
                        {r = {item = '2841', qty = 1}, prof = 'Blacksmithing', item = '251419', favor = 45, npc = 256730,
                         ready = true, p = {each = 50, perDay = 30, day = 1500, soldP = 100, payback = 4}}}
            end""")
        self.plan_with(85, "")
        self.assertEqual(self.ev('T.rems()'), '')                                  # 45 held for the better one: 40 left
        self.run_lua("T.soonReady = true")
        self.plan_with(85, "")
        self.assertEqual(self.ev('T.rems()'), 'CRATE-19: Buy Plans: Legionite Glaive for 45 Favor')

    def test_what_a_favor_recipes_product_earns(self):
        # CRATE-19a: never a product that binds on pickup or has no confirmed sales
        self.run_lua("""
            T.smith(100)
            NS.Earn = {confirmed = function(ctx, item) if item == '9001' then return true, 500 end return false, 'no sales' end,
                soldPerDay = function() return 100 end, VENDOR_DAY_SHARE = 0.10}
            NS.HouseRules = NS.HouseRules or {}
            NS.HouseRules.CUT = 0.05
            NS.Prof = NS.Prof or {}
            NS.Prof.cost = function() return 200 end
            T.s:set('iteminfo', '9001', {name = 'Potion', quality = 1, class = 0, bind = 0})
            T.s:set('iteminfo', '9002', {name = 'Bound Thing', quality = 1, class = 0, bind = 1})
            T.s:set('iteminfo', '9003', {name = 'Unsold Thing', quality = 1, class = 0, bind = 0})
            T.view = T.s:view()
            T.ctx = NS.Rules.context(T.view, 'A-R', 'A-R', {id = 'x'}, {holdingsOf = function() return {} end})
            T.pf = function(item) local p, why = NS.Recipes.favorProfit(T.ctx, {item = item, qty = 1}, 45, 250); return p or why end
        """)
        self.assertEqual(self.ev("T.pf('9002')"), 'binds on pickup')
        self.assertEqual(self.ev("T.pf('9003')"), 'no sales')
        self.assertEqual(self.ev("T.pf('9001').each"), 275)                       # 500 less the 5% cut, less 200 of parts
        self.assertEqual(self.ev("T.pf('9001').day"), 2750)                       # a tenth of 100 a day
        self.assertAlmostEqual(self.ev("T.pf('9001').payback"), 45 * 250 / 2750)  # 45 Favor at 2s 50c a Favor

    def test_no_row_once_the_recipe_is_held(self):
        picks = "{'250504', '251356', 8, 0.9, 30}"
        self.plan_with(100, picks)
        self.assertEqual(self.ev('T.rems()'), "CRATE-19: Buy Plans: Guard's Boots for 30 Favor")
        self.run_lua("T.s:set('bags', 'A-R', T.container({{'251356', 1}})); T.plan('A-R')")
        self.assertNotIn('CRATE-19', self.ev('T.rems()'))


# In the mock client: the Favor reader (CRATE-18), what a vendor asks in Favor (CRATE-22), a recipe bought
# for Favor with his press (CRATE-19), and the tooltip's Favor cost (CRATE-22).
MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
MOCK_KEY = 'Corwin Idlewood-Normal'
CLIENT = r"""
M.items[251356] = {name = "Plans: Guard's Boots", sell = 0, class = 9, sub = 4, bind = 1}
M.items[251419] = {name = "Plans: Sentinel's Gauntlet", sell = 0, class = 9, sub = 4, bind = 1}
M.items[271622] = {name = 'Blacksmithing Certification', sell = 0, class = 15}
M.items[2901] = {name = 'Mining Pick', sell = 4, class = 2}
M.merchant = {
    {name = "Plans: Guard's Boots", price = 0, qty = 1, itemID = 251356, extended = true, favor = 30},
    {name = "Plans: Sentinel's Gauntlet", price = 0, qty = 1, itemID = 251419, extended = true, favor = 60},
    {name = 'Blacksmithing Certification', price = 0, qty = 1, itemID = 271622, extended = true, favor = 1000},
    {name = 'Mining Pick', price = 80, qty = 1, itemID = 2901},
}
function GetMerchantItemCostInfo(i) local m = M.merchant[i]; return (m and m.favor) and 1 or 0 end
function GetMerchantItemCostItem(i, j)
    local m = M.merchant[i]
    if m and m.favor and j == 1 then return 'tex', m.favor, nil, "Merchant's Favor" end
end
M.currency = {{name = 'Player vs. Player', isHeader = true}, {name = "Merchant's Favor", quantity = 45}}
C_CurrencyInfo = {GetCurrencyListSize = function() return #M.currency end, GetCurrencyListInfo = function(i) return M.currency[i] end}
M.factions = {{'Stormwind', 6}, {'Azeroth Commerce Authority', 4}}
function GetNumFactions() return #M.factions end
function GetFactionInfo(i) local f = M.factions[i]; if f then return f[1], 'desc', f[2] end end
MerchantFrame = CreateFrame('Frame', 'MerchantFrame')
function BuyMerchantItem(i, qty)
    M.bought[#M.bought + 1] = {i, qty}
    M.give(M.merchant[i].itemID, qty)
    C_Timer.After(0.05, function() M.fire('BAG_UPDATE_DELAYED') end)
end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class FavorClientTests(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
            M.printed = {}
        """)

    def ev(self, expr):
        return self.lua.eval(expr)

    def run_lua(self, code):
        return self.lua.execute(code)

    def favor(self):
        return f"ArthasForever2DB.facts.favor['{MOCK_KEY}'].v"

    def vendor(self):
        self.run_lua("""
            M.npcGUID = 'Creature-0-1-1-1-256730-0000000001'; M.npcName = 'Stondry Darkhammer'
            M.merchantOpen = true; MerchantFrame:Show(); M.fire('MERCHANT_SHOW'); M.advance(1)""")

    def test_favor_and_standing_are_read_after_entering_the_world(self):
        # CRATE-18, Q-EVT-16
        self.assertEqual(self.ev(f'{self.favor()}.amount'), 45)
        self.assertEqual(self.ev(f'{self.favor()}.standing'), 4)
        self.assertEqual(self.ev(f'{self.favor()}.faction'), 'Azeroth Commerce Authority')

    def test_a_turn_in_reads_them_again_a_second_later(self):
        self.run_lua("M.currency[2].quantity = 75; M.factions[2][2] = 5; M.fire('QUEST_TURNED_IN', 1, 0, 0)")
        self.assertEqual(self.ev(f'{self.favor()}.amount'), 45)
        self.run_lua('M.advance(1.1)')
        self.assertEqual(self.ev(f'{self.favor()}.amount'), 75)
        self.assertEqual(self.ev(f'{self.favor()}.standing'), 5)

    def test_a_collapsed_header_keeps_what_was_read(self):
        self.run_lua("M.currency = {{name = 'Player vs. Player', isHeader = true}}; M.fire('PLAYER_MONEY'); M.advance(1.1)")
        self.assertEqual(self.ev(f'{self.favor()}.amount'), 45)

    def test_what_a_vendor_asks_in_favor_is_read_when_it_opens(self):
        # CRATE-22, Q-VEND-05: a 0 gold price with a Favor cost
        self.vendor()
        costs = "ArthasForever2DB.facts.favorCost[256730].v"
        self.assertEqual(self.ev(f"{costs}['251356'].favor"), 30)
        self.assertTrue(self.ev(f"{costs}['251356'].recipe"))
        self.assertEqual(self.ev(f"{costs}['271622'].favor"), 1000)
        self.assertIsNone(self.ev(f"{costs}['271622'].recipe"))
        self.assertIsNone(self.ev(f"{costs}['2901']"))

    def test_the_tooltip_and_alt_click_name_the_favor_cost(self):
        # CRATE-22: "Items sold only for Favor have no gold price; the tooltip and Alt-click name the Favor cost"
        self.vendor()
        self.assertEqual(self.ev("NS2.Tip.favorLine('251356')"),
                         "Merchant's Favor: 30 at Stondry Darkhammer (Neutral); you have 45")
        self.assertEqual(self.ev("NS2.Tip.favorLine('251419')"),
                         "Merchant's Favor: 60 at Stondry Darkhammer (Friendly); you have 45")
        self.assertIsNone(self.ev("NS2.Tip.favorLine('2901')"))
        lines = self.ev("(function() local o = {} for _, l in ipairs(NS2.Tip.itemLines('251356', 1)) do o[#o + 1] = l.text end "
                        "return table.concat(o, ' | ') end)()")
        self.assertIn("Merchant's Favor: 30 at Stondry Darkhammer", lines)
        self.run_lua("NS2.Arrow.pin = function() return true end; M.printed = {}; NS2.Tip.point('|Hitem:251356|h[x]|h')")
        self.assertIn("Stondry Darkhammer sells it for 30 Merchant's Favor", '\n'.join(self.ev("M.printed").values()))

    def test_a_favor_recipe_is_bought_with_his_press(self):
        # CRATE-19: the row's press buys one at the open Favor vendor
        row = ("{id = 'f', kind = 'favor-buy', title = \"Buy Plans: Guard's Boots for 30 Favor\", placeName = 'Stondry Darkhammer', "
               "steps = {{kind = 'favor-buy', item = '251356', name = \"Plans: Guard's Boots\", why = 'To make boots'}}}")
        self.assertEqual(self.ev(f'(NS2.Act.press({row}))'), 'away')
        self.vendor()
        self.run_lua(f'T_res = NS2.Act.press({row}); M.settle()')
        self.assertEqual(self.ev('T_res'), 'acting')
        self.assertEqual(self.ev('M.bought[1][1]'), 1)
        self.assertEqual(self.ev('M.bought[1][2]'), 1)
        self.assertIn("Bought Plans: Guard's Boots for 30 Merchant's Favor", '\n'.join(self.ev("M.printed").values()))


if __name__ == '__main__':
    unittest.main()
