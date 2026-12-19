"""Errands: the plan as numbered stops by place, nearest first, with the order of operations; out of
town only what can be done here (CITY-07..17, FIELD-01)."""
import unittest

from base import CoreCase

# A town laid out on a line: he stands at x = 0; places at their x (yards).
WORLD = """
T.dist = function(a, b) if not (a and b and a.wx and b.wx) then return nil end
    return math.sqrt((a.wx - b.wx) ^ 2 + (a.wy - b.wy) ^ 2) end
T.at = function(x) return {wx = x, wy = 0, map = 1453, zone = 'Stormwind City'} end
T.opts = function(extra)
    local o = {here = T.at(0), dist = T.dist, town = 'Stormwind City', capitalMap = nil}
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end
T.level = function(name, lv) local k = name .. '-R'; local id = NS.U.copy(T.s:get('identity', k)); id.level = lv; T.s:set('identity', k, id) end
T.rows = function(extra)
    T.e = NS.Errands.build(T.p, T.view, T.opts(extra))
    local out = {}
    for _, r in ipairs(T.e.rows) do
        out[#out + 1] = (r.n and (r.n .. '. ') or '') .. r.title .. (r.grey and (' [' .. r.grey .. ']') or '')
    end
    return table.concat(out, ' | ')
end
"""

RULES = """
NS.Rules.add{id = 'T-JUNK', title = 'grey', fate = function(ctx, st)
    if st.item == '90201' then ctx:offer{fate = 'vendor', value = 5 * st.count} end end}
NS.Rules.add{id = 'T-MAIL', title = 'for the enchanter', fate = function(ctx, st)
    if st.item == '2589' then ctx:offer{fate = 'mail', to = 'B-R', value = 100} end end}
NS.Rules.add{id = 'T-KIT', title = 'field kit', wants = function(ctx)
    if ctx.char == 'A-R' then ctx:keep{item = '6948', where = 'bags', tier = 'fight'} end end}
NS.Rules.add{id = 'T-FOOD', title = 'food', wants = function(ctx)
    if ctx.char == 'A-R' then ctx:want{item = '159', count = 20, tier = 'fight'} end end,
    source = function(ctx, w) if w.items[1] == '159' then ctx:offer{kind = 'vendor', npc = 66, cost = 25 * w.unmet} end end}
"""

PLACES = """
T.s:set('iteminfo', '90201', {name = 'Broken Fang'}); T.s:set('iteminfo', '159', {name = 'Refreshing Spring Water'})
T.s:set('iteminfo', '2589', {name = 'Linen Cloth'}); T.s:set('iteminfo', '6948', {name = 'Hearthstone'})
T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}})
T.s:set('place', 'mailbox', {{wx = 50, wy = 0, map = 1453}})
T.s:set('place', 'house', {{wx = 150, wy = 0, map = 1453}})
T.s:set('vendor', 66, {name = 'Tharynn', place = {wx = 200, wy = 0, map = 1453}, items = {}})
T.s:set('vendor', 67, {name = 'Corina', place = {wx = 30, wy = 0, map = 1453}, items = {}})
T.s:set('vendorsIn', 'Stormwind City', {66, 67})
"""


class ErrandTests(CoreCase):
    def setUp(self):
        super().setUp()
        self.run_lua(WORLD + RULES + PLACES)
        self.run_lua('NS.Errands.JUNK_MIN = 1')      # SELL-17c's threshold has its own test; these weigh which vendor

    def test_nearest_first_and_junk_joins_a_vendor_on_the_way(self):
        self.run_lua("T.char('A', 5000, {{'90201', 3}, {'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')")
        # CITY-08d (11-19: "put the main reason for the trip first"): the junk rides along, listed after
        self.assertEqual(self.ev('T.rows()'), '1. Buy 20 Refreshing Spring Water | 1. Sell Broken Fang')
        self.assertEqual(self.ev("T.rows({here = T.at(200)})"), '1. Sell Broken Fang | 1. Buy 20 Refreshing Spring Water')   # at the vendor: sale first

    def test_under_five_stacks_junk_alone_is_no_stop_and_five_are(self):
        # SELL-17c (11-24: "whenever i had just 1 item to sell it put a todo to immediately sell that item")
        self.run_lua("""
            NS.Errands.JUNK_MIN = 5
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev("T.rows({here = T.at(-100)})"), '')                    # one stack: nothing
        self.assertEqual(self.ev("T.rows({here = T.at(30)})"), '1. Sell Broken Fang')      # at Corina's feet
        self.assertEqual(self.ev("T.rows({here = T.at(-100), openWindow = {kind = 'vendor', npc = 66}})"), '1. Sell Broken Fang')
        self.run_lua("""
            T.char('A', 5000, {{'90201', 3}, {'90201', 3}, {'90201', 3}, {'90201', 3}, {'90201', 3}, {'6948', 1},
                {'159', 20}}); T.plan('A-R')
        """)
        self.assertEqual(self.ev("T.rows({here = T.at(-100)})"), '1. Sell junk (5)')

    def test_junk_alone_goes_to_the_nearest_vendor_here(self):
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev('T.rows()'), '1. Sell Broken Fang')
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Corina')

    def test_the_visits_journey_keeps_its_stops_and_order_as_he_walks(self):
        # CITY-08a (11-18, Ashgrove off the tram: the sell row went from vendor to vendor as he walked, and the route
        # dropped it each time: "it would be nice in cities if i just had the whole journey planned and it didn't change")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.rows()")                                                 # arriving, at 0
        first = self.ev('T.rows()')
        self.assertEqual(self.ev("table.concat(T.e.routeOrder, ',')"), 'vendor:67,bank,mailbox')
        self.run_lua("T.v = {order = T.e.routeOrder, junk = T.e.junkKey}")
        moved = self.ev("T.rows({here = T.at(190), visitOrder = T.v.order, visitJunk = T.v.junk})")
        self.assertEqual(moved, first)                                          # standing by Tharynn: the same journey
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Corina')             # junk still at Corina
        self.assertTrue(self.ev('T.e.frozen'))
        self.run_lua("T.rows({here = T.at(190)})")                               # without it, the nearest from here
        self.assertEqual(self.ev('T.e.junkKey'), 'vendor:66')

    def test_a_helpers_jobs_for_the_crafter_are_never_left_to_the_next_city(self):
        # JOURNEY-07a (11-28, Idlewood in Auberdine, no bank in town, with the Swiftthistle Ashgrove's Crafting Mode waits for
        # in his bank: "when i log into idlewood he has nothing in his todos. we are stuck")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('place', 'bank', {{wx = 5000, wy = 0, map = 1457}})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        own = self.ev("T.rows({town = 'Auberdine'})")
        self.assertNotIn('Linen Cloth', own)                                     # on his own: the next city's
        rows = self.ev("T.rows({town = 'Auberdine', craftMode = {crafter = 'B-R', me = 'A-R', helper = true, "
                       "crafterName = 'B', next = 'B'}})")
        self.assertNotIn('Done', rows)
        self.assertEqual(self.ev("T.e.stops[1].key"), 'bank')                   # the bank first, however far
        self.assertEqual(self.ev("T.e.stops[2].key"), 'mailbox')
        self.assertIn('2 jobs', self.ev('T.e.planHeader'))
        # out of any town too
        self.run_lua("T.rows({town = nil, craftMode = {crafter = 'B-R', me = 'A-R', helper = true, crafterName = 'B'}})")
        self.assertIn('2 jobs', self.ev('T.e.planHeader'))

    def test_a_far_buy_marked_a_trip_stays_a_row_in_town(self):
        # PROF-27 with PROF-26b (11-28): the Crafting Mode character's recipe from a vendor in another zone
        self.run_lua("""
            T.s:set('vendor', 66, {name = 'Tharynn', place = {wx = 5000, wy = 0, map = 1436}, items = {}})
            T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertNotIn('Refreshing Spring Water', self.ev('T.rows()'))         # far: the next city's
        self.run_lua("""local src = NS.Rules.byId['T-FOOD'].source
            NS.Rules.byId['T-FOOD'].source = function(ctx, w)
                if w.items[1] == '159' then ctx:offer{kind = 'vendor', npc = 66, cost = 25 * w.unmet, anywhere = true} end end
            T.plan('A-R')""")
        self.assertIn('Buy 20 Refreshing Spring Water', self.ev('T.rows()'))

    def test_a_craft_that_makes_no_item_is_named_by_its_recipe(self):
        # PROF-01i (11-28, Ashgrove's "Make 1 nil": Enchant Bracer - Minor Spirit for skill)
        self.run_lua("""T.p = {wants = {}, stacks = {}, gold = {}, reminders = {{char = 'A-R', kind = 'craft', id = 'craft:k',
            rule = 'PROF-01', count = 1, spell = 7766, craftName = 'Enchant Bracer - Minor Spirit', text = 'Make 1 Enchant Bracer - Minor Spirit'}}}
            T.view = T.s:view()""")
        self.assertEqual(self.ev("NS.Errands.steps(T.p, T.view, 'A-R')[1].name"), 'Enchant Bracer - Minor Spirit')

    def test_junk_alone_far_off_leaves_the_visits_vendor(self):
        # SELL-17b (11-20, Stormwind: "it was telling me to go sell vendor like 500 yards away"): the visit's vendor
        # holds within a town's reach; 500 yd off with nothing else there, the junk goes to the nearest vendor
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('vendor', 69, {name = 'Billibub', place = {wx = 700, wy = 0, map = 1453}, items = {}})
            T.s:set('vendorsIn', 'Stormwind City', {66, 67, 69})
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.rows({here = T.at(690)})")
        self.assertEqual(self.ev('T.e.junkKey'), 'vendor:69')                    # arriving by Billibub
        self.run_lua("T.v = {order = T.e.routeOrder, junk = T.e.junkKey}")
        self.run_lua("T.rows({here = T.at(0), visitOrder = T.v.order, visitJunk = T.v.junk, capitalMap = 1453})")
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Corina')             # 700 yd back: the nearest takes it

    def test_after_a_stop_what_is_new_joins_the_journey_at_the_shortest_detour(self):
        # CITY-08a (11-18, asked: "do your recommendation": the journey changes only when he finishes a stop)
        self.run_lua("""
            T.s:set('vendor', 68, {name = 'Kendra', place = {wx = 40, wy = 0, map = 1453}, items = {}})
            NS.Rules.byId['T-FOOD'].source = function(ctx, w)
                if w.items[1] == '159' then ctx:offer{kind = 'vendor', npc = 68, cost = 25 * w.unmet} end end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
            T.rows()
            T.v = {order = T.e.routeOrder, junk = T.e.junkKey}
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}}, {{'2589', 20}}); T.plan('A-R')     -- the water drunk: a buy at Kendra
        """)
        self.run_lua("T.rows({visitOrder = T.v.order, visitJunk = T.v.junk})")       # walking: it waits, numbered after
        self.assertEqual(self.ev("table.concat(T.e.routeOrder, ',')"), 'vendor:67,bank,mailbox,vendor:68')
        self.run_lua("T.rows({visitOrder = T.v.order, visitJunk = T.v.junk, visitInsert = true})")   # a stop finished
        self.assertEqual(self.ev("table.concat(T.e.routeOrder, ',')"), 'vendor:67,vendor:68,bank,mailbox')

    def test_a_crates_other_bundle_waits_in_the_bank_until_the_crate_is_filled(self):
        # CRATE-13a (11-22, his partner at the Darnassus bank: "stuck on bank trying to take 2 stacks and put 2 stacks": her
        # Copper Bars banked so the crate takes the Bronze Bars, then taken straight back for the 150 push)
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-FILL', title = 'a crate and a plan', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:keep{item = '2589', count = 20, where = 'bags', tier = 'must', why = 'a craft uses it'}
                ctx:remind{id = 'crate-fill:1', kind = 'fill', text = 'Fill Waylaid Crate: Apprentice Ingots',
                    place = {kind = 'bank'}, holdOut = {['2589'] = true}}
            end}
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(100)})")
        self.assertIn('Fill Waylaid Crate: Apprentice Ingots', rows)
        self.assertIn('Take Linen Cloth [Waits until you fill Waylaid Crate: Apprentice Ingots]', rows)
        # filled: the crate's reminder is gone, and the take is on
        self.run_lua("NS.Rules.byId['T-FILL'].wants = function(ctx) if ctx.char == 'A-R' then "
                     "ctx:keep{item = '2589', count = 20, where = 'bags', tier = 'must'} end end; T.plan('A-R')")
        rows = self.ev("T.rows({here = T.at(100)})")
        self.assertIn('Take Linen Cloth', rows)
        self.assertNotIn('Waits until', rows)

    HOUSE = """
        NS.Rules.byId['T-FOOD'].source = function() end
        T.s:set('iteminfo', '2318', {name = 'Light Leather'}); T.s:set('iteminfo', '6545', {name = "Soldier's Armor"})
        NS.Rules.add{id = 'BANK-07', title = 'waits in the bank for the house', fate = function(ctx, st)
            if st.item == '2318' then ctx:offer{fate = 'bank', value = T.leatherValue or 500} end end}
        NS.Rules.add{id = 'T-HOUSE', title = 'sell', fate = function(ctx, st)
            if st.item == '6545' then ctx:offer{fate = 'sell', value = T.armorValue or 1700} end end}
    """

    def test_a_bank_trip_only_to_post_under_10s_waits(self):
        # AH-70 (11-22, Tidwell sent bank > house > bank > house for 2 Light Leather at 32c: "3. your call")
        self.run_lua(self.HOUSE + """T.armorValue = 64
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')""")
        rows = self.ev("T.rows({here = T.at(150)})")
        self.assertIn('Waits: under 10s, not worth a trip to the bank', rows)
        rows = self.ev("T.rows({here = T.at(100)})")                              # at the bank: no trip, taken
        self.assertNotIn('Waits: under 10s', rows)

    def test_one_post_that_waits_never_greys_the_others(self):
        # UI-08e (11-23, his partner at the Ironforge house: "Telling me to post now, and i want to post now, but its telling
        # me waiting for more gold"): her Copper Ore's bank take waited (under 10s), and all 8 posts greyed "Waits for gold"
        self.run_lua(self.HOUSE + """T.armorValue = 64
            T.s:set('iteminfo', '2589', {name = 'Linen Cloth'})
            NS.Rules.add{id = 'T-HOUSE2', title = 'sell', fate = function(ctx, st)
                if st.item == '2589' then ctx:offer{fate = 'sell', value = 1700} end end}
            T.char('A', 5000, {{'6948', 1}, {'159', 20}, {'2589', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')""")
        rows = self.ev("T.rows({here = T.at(150)})")
        self.assertIn('1. Post Linen Cloth', rows)                              # the bags' post goes ahead
        self.assertIn("Post Soldier's Armor [Waits: under 10s, not worth a trip to the bank]", rows)
        self.assertNotIn('Waits for gold', rows)

    def test_bank_junk_is_sold_only_where_its_bank_is(self):
        # SELL-18a (11-22, Idlewood at Naram Longclaw in Auberdine: "wants me to sell a crawler claw which i don't have in
        # my bags": the claws were in his bank, and Auberdine has no bank)
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'90201', 5}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(30)})")                               # the bank in town: taken, then sold
        self.assertIn('Take Broken Fang', rows)
        self.assertIn('Sell Broken Fang', rows)
        self.run_lua("T.s:set('place', 'bank', {{wx = 5000, wy = 0, map = 1453}})")   # no bank in reach
        # nothing to sell here: the take and the sale wait for the next town with a bank
        self.assertEqual(self.ev("T.rows({here = T.at(30)})"), 'Next city: 2 things waiting [Done in the next town]')

    def test_the_journey_never_puts_a_post_ahead_of_its_bank_take(self):
        # CITY-08b (11-19, Bumblewit at the house: "after finishing at the auction house its stuck for a while telling me
        # to post something"): the house was on the journey; a post of a bank item joined it
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-HOUSE', title = 'sell', fate = function(ctx, st)
                if st.item == '6545' then ctx:offer{fate = 'sell', value = 1700} end end}
            T.s:set('iteminfo', '6545', {name = "Soldier's Armor"})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(150), visitOrder = {'house'}})")
        self.assertEqual(self.ev("table.concat(T.e.routeOrder, ',')"), 'bank,house')
        self.assertTrue(rows.startswith("1. Take Soldier's Armor"), rows)

    def test_a_place_done_this_visit_takes_no_new_work_until_the_next(self):
        # CITY-08c (11-19, Ashgrove in Ironforge: "had me running multiple trips to the same places again back and forth")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev("T.rows({here = T.at(30)})"), '1. Sell Broken Fang')
        # the junk was sold at Corina and more junk turned up: it waits for the next visit, greyed in place
        done = "{['vendor:67'] = {had = {}}, junk = {had = {}}}"
        rows = self.ev(f"T.rows({{here = T.at(30), visitDone = {done}}})")
        self.assertIn('Next visit', rows)
        self.assertNotIn('1. Sell Broken Fang', rows)
        # what the vendor still had when he closed it stays on the route
        had = "{['vendor:67'] = {had = {['vendor-sell|90201|T-JUNK'] = true}}, junk = {had = {['vendor-sell|90201|T-JUNK'] = true}}}"
        self.assertEqual(self.ev(f"T.rows({{here = T.at(30), visitDone = {had}}})"), '1. Sell Broken Fang')

    def test_with_the_bags_short_the_junk_sells_again_and_the_mail_waits_for_it(self):
        # BAG-28a (11-21, his partner fishing in Booty Bay, 1 slot free: "bags are full, told to collect mail, went to vendor to
        # sell and todo button was stuck on going to collect mail")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('iteminfo', '2318', {name = 'Light Leather', stack = 20}); T.s:set('iteminfo', '90300', {name = 'Filler', stack = 1})
            NS.Rules.add{id = 'T-LEATHER', title = 'leather', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '2318', count = 40, where = 'bags', tier = 'prof'} end end}
            local bags = {{'90201', 3}, {'6948', 1}}
            for i = 3, 15 do bags[i] = {'90300', 1} end                              -- 1 slot free
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', items = {{item = '2318', count = 20},
                {item = '2318', count = 20}}}}})
            T.char('A', 5000, bags); T.char('B', 0, {}); T.plan('A-R')
        """)
        done = "{['vendor:67'] = {had = {}}, junk = {had = {}}}"                 # he was at Corina already
        rows = self.ev(f"T.rows({{here = T.at(0), visitDone = {done}}})")
        self.assertNotIn('Next visit', rows)                                     # room first: the junk sells now
        self.assertTrue(rows.startswith('1. Sell Broken Fang'), rows)
        self.assertIn('2. Collect your mail', rows)                              # the mail after it
        # with room enough, CITY-08c stands: new junk waits for the next visit
        self.run_lua("local b = NS.U.copy(T.s:get('bags', 'A-R')); for i = 3, 15 do b[0].items[i] = nil end; "
                     "T.s:set('bags', 'A-R', b); T.plan('A-R')")
        self.assertIn('Next visit', self.ev(f"T.rows({{here = T.at(0), visitDone = {done}}})"))
        # CITY-08i (11-24: "3. Done right there"): at a vendor's open window the new junk sells there and then
        rows = self.ev(f"T.rows({{here = T.at(0), visitDone = {done}, openWindow = {{kind = 'vendor', npc = 1}}}})")
        self.assertNotIn('Next visit', rows)

    def test_out_of_town_with_the_bags_full_a_vendor_near_makes_the_room(self):
        # BAG-28b/c (11-24, Wetlands: "Destroying items when right near a vendor, when i walk up to the vendor it doesn't
        # tell me to sell"; "bags were full and i didn't know i just happen to be near a vendor")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('iteminfo', '90300', {name = 'Filler', stack = 1, sell = 1})
            local bags = {{'90201', 3}, {'6948', 1}}
            for i = 3, 16 do bags[i] = {'90300', 1} end                              -- full
            T.char('A', 5000, bags); T.char('B', 0, {}); T.plan('A-R')
            table.insert(T.p.reminders, {char = 'A-R', id = 'bag28', kind = 'destroy', rule = 'BAG-28', where = 'field',
                tier = 'must', item = '90300', count = 1, text = 'Destroy Filler (bags full)'})
        """)
        destroy = "(function() for _, r in ipairs(T.e.rows) do if r.kind == 'destroy' then return r end end end)()"
        self.ev("T.rows({town = false, here = T.at(0)})")                         # Corina 30 yd: standing at her
        self.assertIsNotNone(self.ev(destroy), 'no destroy row: ' + self.ev("T.rows({town = false, here = T.at(0)})"))
        self.assertEqual(self.ev(destroy + ".grey"), 'Sell junk at Corina first: it makes the room')
        self.assertEqual(self.ev("T.e.rows[1].kind"), 'vendor-sell')
        rows = self.ev("T.rows({town = false, here = T.at(-200)})")               # 230 yd: a stop of its own
        self.assertIn('Sell Broken Fang', rows)
        self.assertEqual(self.ev(destroy + ".grey"), 'Sell junk at Corina first: it makes the room')
        self.ev("T.rows({town = false, here = T.at(-400)})")                      # 430 yd: too far, the destroy leads
        self.assertIsNone(self.ev(destroy + ".grey"))

    def test_a_thing_put_in_the_bank_this_visit_is_not_taken_out_to_sell(self):
        # BANK-12a (11-24: "2. No"): decided in the plan, the take and its post wait for the next visit
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 9000} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'})
            T.char('A', 5000, {{'159', 20}}, {{'2770', 10}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()')
        self.assertNotIn('it went in the bank this visit', rows)
        rows = self.ev("T.rows({bankMoves = {['2770'] = {last = 'put', turns = 0}}})")
        self.assertIn('it went in the bank this visit', rows)

    def test_a_thing_out_of_the_bank_this_visit_is_not_planned_back_in(self):
        # BANK-12b (11-24: "it sounds like a bandaid for a deeper problem"): the two rules named
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-WAIT', title = 'for the bank', fate = function(ctx, st)
                if st.item == '7001' then ctx:offer{fate = 'bank', value = 50} end end}
            T.s:set('iteminfo', '7001', {name = 'Strange Dust'})
            T.char('A', 5000, {{'159', 20}, {'7001', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({bankMoves = {['7001'] = {last = 'take', turns = 0, rules = {take = 'AH-01'}}}})")
        self.assertIn('it came out of the bank this visit (out for AH-01, in for T-WAIT)', rows)
        rows = self.ev("T.rows({bankMoves = {['7001'] = {last = 'take', turns = 0, rules = {take = 'CAMP-10'}}}})")
        self.assertNotIn('came out of the bank', rows)                        # camp items keep their one turn

    def test_putting_away_in_the_bank_still_goes_back(self):
        # CITY-08c: the bank's put-aways before he leaves are the one return trip it keeps
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-BANK', title = 'bank it', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '2589', count = 20, where = 'bank', tier = 'must'} end end}
            T.char('A', 5000, {{'6948', 1}, {'159', 20}, {'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(0), visitDone = {['bank'] = {had = {}}, ['bank#put'] = {had = {}}}})")
        self.assertIn('1. Bank', rows)
        self.assertNotIn('Next visit', rows)

    def test_a_crafts_part_still_comes_out_of_a_bank_done_this_visit(self):
        # CITY-08e (11-22, his partner at Therum Deepforge: "Make 2 Target Dummy" greyed, its Wool Cloth's take "Next visit":
        # "GET ME CRAFTING please for the love of god"): a craft's take goes back to the bank; any other new take waits
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('iteminfo', '2592', {name = 'Wool Cloth'}); T.s:set('iteminfo', '2589', {name = 'Linen Cloth'})
            NS.Rules.add{id = 'T-PART', title = 'part', wants = function(ctx)
                if ctx.char == 'A-R' then
                    ctx:keep{item = '2592', count = 10, where = 'bags', tier = 'prof', craft = 'Engineering:1'}
                    ctx:keep{item = '2589', count = 10, where = 'bags', tier = 'prof'}
                end end}
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'2592', 10}, {'2589', 10}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(0), visitDone = {['bank'] = {had = {}}}})")
        self.assertIn('1. Take Wool Cloth', rows)
        self.assertNotIn('Wool Cloth [Next visit', rows)
        self.assertIn('Linen Cloth [Next visit', rows)

    def test_a_post_found_after_the_house_waits_with_its_bank_take(self):
        # CITY-08c: the house was done; a post of a bank item and its take both wait
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-HOUSE', title = 'sell', fate = function(ctx, st)
                if st.item == '6545' then ctx:offer{fate = 'sell', value = 1700} end end}
            T.s:set('iteminfo', '6545', {name = "Soldier's Armor"})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(150), visitDone = {house = {had = {}}}})")
        self.assertNotIn("1. Take Soldier's Armor", rows)
        self.assertIn('Next visit', rows)

    def test_a_post_whose_bank_take_waits_for_the_next_visit_waits_with_it(self):
        # SELL-18b (11-23, Idlewood in Darnassus: "said to post 14 items, which the auction appropriately said
        # were in the bank, todo never updated to go to the bank or just move on for next visit. visited bank and its
        # stuck on Post"): the bank was done this visit, so its take waits; the post of what it takes waits with it
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-HOUSE', title = 'sell', fate = function(ctx, st)
                if st.item == '6545' then ctx:offer{fate = 'sell', value = 1700} end end}
            T.s:set('iteminfo', '6545', {name = "Soldier's Armor"})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(150), visitDone = {bank = {had = {}}}})")
        self.assertNotIn('1. Post', rows)
        self.assertIn("Post Soldier's Armor [Next visit", rows)
        # one in the bags as well: that one still posts, the bank's waits in its own row
        self.run_lua("local b = NS.U.copy(T.s:get('bags', 'A-R')); b[0].items[3] = {item = '6545', count = 1}; "
                     "T.s:set('bags', 'A-R', b); T.plan('A-R')")
        rows = self.ev("T.rows({here = T.at(150), visitDone = {bank = {had = {}}}})")
        self.assertIn("1. Post Soldier's Armor", rows)
        self.assertIn("Post Soldier's Armor [Next visit", rows)

    TRAINER = """
        NS.Rules.byId['T-FOOD'].source = function() end
        T.s:set('trainer', 914, {name = 'Ander Germaine', place = {wx = 120, wy = 0, map = 1453}})
        NS.Rules.add{id = 'T-LESSON', title = 'lesson', wants = function(ctx)
            if ctx.char == 'A-R' then
                ctx:remind{kind = 'train', book = true, text = 'Train level 20 spells', tier = 'training', cost = 5000,
                    place = {kind = 'trainer', npcs = {914}}}
            end end}
    """

    def test_a_lesson_waits_for_gold_in_hand(self):
        # MONEY-20b (11-23, the whole-process review: the trainer trip counted gold still in the mailbox)
        self.run_lua(self.TRAINER + "T.char('A', 1000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')")
        # TRAIN-02, TRAIN-03 (11-26): waiting for gold is no row (the companion's spell book says it, UI-60)
        self.assertNotIn('Train level 20 spells', self.ev('T.rows()'))
        # the gold is in his mailbox: collected first (MONEY-21), then the lesson
        self.run_lua("T.s:set('mailbox', 'A-R', {mails = {{sender = 'Corwin Tidwell', money = 6000}}}); T.plan('A-R')")
        rows = self.ev('T.rows()')
        self.assertNotIn('Train level 20 spells', rows)
        self.run_lua("T.s:set('mailbox', 'A-R', {mails = {}}); local id = NS.U.copy(T.s:get('identity', 'A-R')); "
                     "id.money = 7000; T.s:set('identity', 'A-R', id); T.plan('A-R')")
        self.assertIn('1. Train level 20 spells', self.ev('T.rows()'))

    def test_a_guessed_buy_alone_at_the_house_after_the_late_greys_is_no_trip(self):
        # CITY-21b (11-23, the whole-process review): the post waits with its bank take (SELL-18b), so the house stop
        # holds only a buy on a guessed price: greyed, never numbered
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-HOUSE', title = 'sell', fate = function(ctx, st)
                if st.item == '6545' then ctx:offer{fate = 'sell', value = 1700} end end}
            NS.Rules.add{id = 'T-GUESS', title = 'guess', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '2320', count = 5, tier = 'prof'} end end,
                source = function(ctx, w) if w.items[1] == '2320' then ctx:offer{kind = 'house', cost = 500, guess = true} end end}
            T.s:set('iteminfo', '6545', {name = "Soldier's Armor"}); T.s:set('iteminfo', '2320', {name = 'Coarse Thread'})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(-100), visitDone = {bank = {had = {}}}})")      # 250 yd from the house
        self.assertNotIn('1. Post', rows)
        self.assertNotIn('1. Buy 5 Coarse Thread', rows)
        self.assertIn('Buy 5 Coarse Thread [', rows)                                      # greyed in place

    def test_a_post_waits_while_the_purse_cannot_pay_its_deposit(self):
        # MONEY-20c (11-23, the whole-process review: "the deposit is X and you have Y" at the house, the bank's stack taken
        # out for it)
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-HOUSE', title = 'sell', fate = function(ctx, st)
                if st.item == '6545' then ctx:offer{fate = 'sell', value = 1700, deposit = 500} end end}
            T.s:set('iteminfo', '6545', {name = "Soldier's Armor"})
            T.char('A', 300, {{'6948', 1}, {'159', 20}}, {{'6545', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({here = T.at(150)})")
        self.assertIn("Post Soldier's Armor [Waits for the 5s listing deposit: you have 3s]", rows)
        self.assertNotIn("1. Take Soldier's Armor", rows)                        # nothing comes out of the bank for it
        self.run_lua("local id = NS.U.copy(T.s:get('identity', 'A-R')); id.money = 900; T.s:set('identity', 'A-R', id); T.plan('A-R')")
        self.assertNotIn('listing deposit', self.ev("T.rows({here = T.at(150)})"))

    def test_choosing_goes_by_real_walking_and_the_limits_stay_straight(self):
        # ROUTE-07 (11-18, asked: "Picking the nearest place"): Corina 30 yd away across a canal is a 400 yd walk;
        # Tharynn 200 yd by the road
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
            T.walk = function(a, b) local d = T.dist(a, b); if d and b.wx == 30 then return 400 end return d end
        """)
        self.run_lua("T.rows({cost = T.walk})")
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Tharynn')
        self.assertEqual(self.ev('T.e.rows[1].dist'), 200)                       # the yards shown stay straight
        self.run_lua("T.rows()")
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Corina')             # without it, the straight line

    def test_junk_never_joins_a_far_vendor_on_the_route(self):
        # SELL-17 (11-17: junk joined Xizk Goodstitch in Booty Bay, on the route for a pattern, and left the
        # vendor at his feet: "the sell junk button dissappeared")
        self.run_lua("""
            T.s:set('vendor', 99, {name = 'Xizk Goodstitch', place = {wx = 9000, wy = 0, map = 1434}, items = {}})
            NS.Rules.byId['T-FOOD'].source = function(ctx, w)
                if w.items[1] == '159' then ctx:offer{kind = 'vendor', npc = 99, cost = 25 * w.unmet} end end
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()')
        self.assertIn('Sell Broken Fang', rows)
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.e.rows) do if r.title == 'Sell Broken Fang' then return r.placeName end end end)()"), 'Corina')

    def test_the_junk_vendor_stays_put_as_he_walks(self):
        # 11-17: the arrow went Rebecca Laughlin, Keldric Boucher, Innkeeper Allison in 11 seconds
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('vendor', 68, {name = 'Kendra', place = {wx = 60, wy = 0, map = 1453}, items = {}})
            T.s:set('vendorsIn', 'Stormwind City', {66, 67, 68})
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.rows({junkKeep = 'vendor:68'})")
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Kendra')          # 60 yd, 30 farther than Corina: kept
        self.run_lua("T.rows({junkKeep = 'vendor:66'})")
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Corina')          # 200 yd: the nearer one after all
        self.assertEqual(self.ev('T.e.junkKey'), 'vendor:67')

    def test_a_camps_bank_counts_only_on_the_day_it_was_seen(self):
        # DATA-08b (11-17, at Three Corners: "there absolutely was a banker here but now tis a mailbox???")
        camp = "{wx = 20, wy = 0, map = 1453, sub = 'Three Corners', at = %d}"
        self.run_lua("T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}, %s})" % (camp % (1000 - 86400))
                     + "; T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R'); T.rows()")
        self.assertEqual(self.ev('T.e.rows[1].title'), 'Take Linen Cloth')
        self.assertEqual(self.ev('T.e.rows[1].dist'), 100)                  # yesterday's banker: not there today
        self.run_lua("T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}, %s}); T.plan('A-R'); T.rows()" % (camp % 900))
        self.assertEqual(self.ev('T.e.rows[1].dist'), 20)                   # seen today
        self.run_lua("T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}, {wx = 20, wy = 0, map = 1453, sub = 'Three Corners', "
                     "at = 1000 - 86400, othersAt = 950}}); T.plan('A-R'); T.rows()")
        self.assertEqual(self.ev('T.e.rows[1].dist'), 20)                   # seen today by his partner

    LEATHER = """
        T.s:set('iteminfo', '2318', {name = 'Light Leather', stack = 20})
        NS.Rules.add{id = 'T-LEATHER', title = 'leather for boots', wants = function(ctx)
            if ctx.char == 'A-R' then ctx:want{item = '2318', count = 118, tier = 'prof'} end end,
            source = function(ctx, w) if w.items[1] == '2318' then ctx:offer{kind = 'house', cost = 30 * w.unmet} end end}
    """

    def filled(self, n):
        return '{' + ', '.join("{'6948', 1}" for _ in range(n)) + '}'

    def test_the_house_buys_only_what_the_bags_can_take(self):
        # BAG-31a (11-17, Bumblewit with 0 of 56 free and 7 mails left: "addon was unaware of number of open bag slots
        # after buying in the auction and collecting at the mail"): 2 free slots take 2 stacks of 20
        self.run_lua(self.LEATHER + f"T.char('A', 50000, {self.filled(14)}); T.char('B', 0, {{}}); T.plan('A-R')")
        srcs = "T.p.wants[(function() for i, w in ipairs(T.p.wants) do if w.items[1] == '2318' then return i end end end)()].sources"
        self.assertEqual(self.ev(f'{srcs}[1].count'), 40)
        self.assertTrue(self.ev(f'{srcs}[2].waiting'))
        self.assertTrue(self.ev(f'{srcs}[2].room'))
        rows = self.ev('T.rows()')
        self.assertIn('Buy 40 Light Leather', rows)
        self.assertIn('[Waits for bag room: bank or sell first]', rows)

    def test_what_waits_in_the_mail_takes_its_room_first(self):
        self.run_lua(self.LEATHER + f"""
            T.s:set('mailbox', 'A-R', {{mails = {{{{sender = 'Alliance Auction House', items = {{{{item = '2318', count = 20}}}}}}}}}})
            T.char('A', 50000, {self.filled(14)}); T.char('B', 0, {{}}); T.plan('A-R')""")
        self.assertEqual(self.ev("T.p.room"), 1)                                   # 2 free, 1 for the mail's stack

    def test_bags_full_the_mail_waits_and_the_bank_put_comes_first(self):
        self.run_lua(self.LEATHER + """
            T.s:set('iteminfo', '4306', {name = 'Silk Cloth', stack = 20})
            NS.Rules.add{id = 'T-BANKIT', title = 'banked', fate = function(ctx, st)
                if st.item == '4306' then ctx:offer{fate = 'bank', value = 1} end end}
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', items = {{item = '2318', count = 20}}}}})
            local bags = {}
            for i = 1, 15 do bags[i] = {'6948', 1} end
            bags[16] = {'4306', 20}
            T.char('A', 50000, bags); T.char('B', 0, {}); T.plan('A-R')""")
        rows = self.ev('T.rows()')
        self.assertTrue(rows.startswith('1. Bank 1 stack'), rows)                 # the room first
        self.assertIn('Collect your mail [Bags full: make room first]', rows)
        self.assertIn('Buy 98 Light Leather [Waits for bag room: bank or sell first]', rows)
        # the bank done: one slot free, the mail's stack takes it
        self.run_lua("local b = NS.U.copy(T.s:get('bags', 'A-R')); b[0].items[16] = nil; T.s:set('bags', 'A-R', b); T.plan('A-R')")
        rows = self.ev('T.rows()')
        self.assertNotIn('Bags full', rows)
        self.assertIn('Collect your mail', rows)

    def test_the_arrows_stop_stays_first_unless_another_is_much_nearer(self):
        # UI-42b (11-17, Bumblewit between Edna Mullby and Thurman Mullby: "it told me to buy course thread and it just
        # went off on its own again")
        self.run_lua("""
            T.s:set('iteminfo', '2320', {name = 'Coarse Thread', stack = 20})
            NS.Rules.add{id = 'T-THREAD', title = 'thread', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '2320', count = 5, tier = 'prof'} end end,
                source = function(ctx, w) if w.items[1] == '2320' then ctx:offer{kind = 'vendor', npc = 67, cost = 10 * w.unmet} end end}
            T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.rows({here = T.at(120)})")                                   # Corina 90, Tharynn 80
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Tharynn')
        self.run_lua("T.rows({here = T.at(120), firstKeep = 'vendor:67'})")         # the arrow led to Corina: kept
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Corina')
        self.assertEqual(self.ev('T.e.firstKey'), 'vendor:67')
        self.run_lua("T.rows({here = T.at(190), firstKeep = 'vendor:67'})")         # Corina 160, Tharynn 10: switched
        self.assertEqual(self.ev('T.e.rows[1].placeName'), 'Tharynn')

    def test_a_vendor_buy_waits_for_bag_room_too(self):
        self.run_lua("""
            T.s:set('iteminfo', '159', {name = 'Refreshing Spring Water', stack = 20})
            local bags = {}
            for i = 1, 16 do bags[i] = {'6948', 1} end
            T.char('A', 5000, bags); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertIn('Buy 20 Refreshing Spring Water [Waits for bag room: bank or sell first]', self.ev('T.rows()'))

    def test_two_wants_share_the_room_in_a_stack(self):
        # BAG-31a (11-17: three wants of Coarse Thread each counted the same half stack: 22 bought into one free slot).
        # No free slot, 10 held in a stack of 20: room for 10 more in all; the first want takes 5, the second 5, 7 wait
        self.run_lua("""
            T.s:set('iteminfo', '2320', {name = 'Coarse Thread', stack = 20})
            for _, n in ipairs({'T-T1', 'T-T2'}) do
                NS.Rules.add{id = n, title = 'thread', wants = function(ctx)
                    if ctx.char == 'A-R' then ctx:want{item = '2320', count = n == 'T-T1' and 15 or 12, tier = 'prof'} end end,
                    source = function(ctx, w) if w.items[1] == '2320' then ctx:offer{kind = 'vendor', npc = 67, cost = 10 * w.unmet} end end}
            end
            local bags = {}
            for i = 1, 15 do bags[i] = {'6948', 1} end
            bags[16] = {'2320', 10}
            T.char('A', 50000, bags); T.char('B', 0, {}); T.plan('A-R')
        """)
        count = lambda waiting: self.ev(
            "(function() local n = 0 for _, w in ipairs(T.p.wants) do if w.items[1] == '2320' then for _, s in ipairs(w.sources) do "
            f"if {'' if waiting else 'not '}s.waiting then n = n + s.count end end end end return n end)()")
        self.assertEqual(count(False), 10)
        self.assertEqual(count(True), 7)

    def test_the_mail_waits_for_the_bank_when_it_holds_more_than_the_bags_take(self):
        # BAG-31a (11-17, Bumblewit at 1 free slot, 8 stacks in the mail, the mailbox at his feet: "then had me go collect
        # my mail AFTER i got an error message tyring to buy vendor stuff that my inverntory was full")
        self.run_lua(self.LEATHER + """
            T.s:set('iteminfo', '4306', {name = 'Silk Cloth', stack = 20})
            NS.Rules.add{id = 'T-BANKIT', title = 'banked', fate = function(ctx, st)
                if st.item == '4306' then ctx:offer{fate = 'bank', value = 1} end end}
            T.s:set('mailbox', 'A-R', {mails = {{sender = 'Alliance Auction House', items = {{item = '2318', count = 20}}},
                {sender = 'Alliance Auction House', items = {{item = '2318', count = 20}}}}})
            local bags = {}
            for i = 1, 14 do bags[i] = {'6948', 1} end
            bags[15] = {'4306', 20}
            T.char('A', 50000, bags); T.char('B', 0, {}); T.plan('A-R')""")
        rows = self.ev("T.rows({here = T.at(50)})")                              # at the mailbox (50), the bank 50 away
        self.assertTrue(rows.startswith('1. Bank 1 stack'), rows)
        self.assertIn('2. Collect your mail', rows)

    def test_a_craft_without_its_parts_this_visit_is_greyed(self):
        # PROF-31b (11-17, "Make 14 Dark Leather Cloak" in white with its leather to gather: "we obviously don't have what
        # we need so why isn't the addon moving on from it?")
        rule = """
            T.s:set('iteminfo', '7026', {name = 'Linen Belt'})
            NS.Rules.add{id = 'T-CRAFT', title = 'belts', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:remind{id = 'craft:belt', kind = 'craft', text = 'Make 2 Linen Belt', count = 2,
                    item = '7026', parts = {{item = '2589', count = 8}}, where = 'any', tier = 'prof'} end end}
        """
        self.run_lua(rule + "T.char('A', 5000, {{'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')")
        self.assertIn('Make 2 Linen Belt [Waits for its parts: Linen Cloth]', self.ev('T.rows()'))
        self.run_lua("T.char('A', 5000, {{'6948', 1}, {'159', 20}, {'2589', 4}}); T.plan('A-R')")
        self.assertNotIn('Waits for its parts', self.ev('T.rows()'))                   # one belt can be made

    def test_a_craft_whose_part_buy_waits_for_gold_waits_for_its_parts(self):
        # MONEY-20b, CITY-09b (11-23, the whole-process review: the station was led to although the part's buy had just
        # been greyed "Waits for gold")
        rule = """
            T.s:set('iteminfo', '7026', {name = 'Linen Belt'})
            NS.Rules.add{id = 'T-CRAFT', title = 'belts', wants = function(ctx)
                if ctx.char == 'A-R' then
                    ctx:remind{id = 'craft:belt', kind = 'craft', text = 'Make 2 Linen Belt', count = 2,
                        item = '7026', parts = {{item = '2589', count = 8}}, where = 'any', tier = 'prof'}
                    ctx:want{item = '2589', count = 8, tier = 'prof'}
                end end,
                source = function(ctx, w) if w.items[1] == '2589' then ctx:offer{kind = 'vendor', npc = 67, cost = 4000} end end}
        """
        self.run_lua(rule + "T.char('A', 1000, {{'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')")
        rows = self.ev('T.rows()')
        self.assertIn('Buy 8 Linen Cloth [Waits for gold', rows)
        self.assertIn('Make 2 Linen Belt [Waits for its parts: Linen Cloth]', rows)

    def test_a_craft_whose_tool_is_in_a_bank_out_of_reach_waits_and_so_do_its_buys(self):
        # PROF-31b, PROF-52a (11-18, Auberdine: "Make 14 Lesser Magic Wand" with its Runed Copper Rod in the bank and no
        # bank in town, its Simple Wood bought for it: "i'm in a town not a city and its asking me to craft")
        rule = """
            T.s:set('iteminfo', '11287', {name = 'Lesser Magic Wand'}); T.s:set('iteminfo', '6218', {name = 'Runed Copper Rod'})
            T.s:set('iteminfo', '4470', {name = 'Simple Wood'})
            NS.Rules.add{id = 'T-WAND', title = 'wands', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:keep{item = '6218', count = 1, where = 'bags', tier = 'prof'}
                ctx:want{item = '4470', count = 2, tier = 'prof', craft = 'wand'}
                ctx:remind{id = 'craft:wand', kind = 'craft', text = 'Make 2 Lesser Magic Wand', count = 2, item = '11287',
                    parts = {{item = '4470', count = 2}}, tools = {'6218'}, where = 'any', tier = 'prof'} end,
                source = function(ctx, w) if w.items[1] == '4470' then ctx:offer{kind = 'vendor', npc = 67, cost = 38 * w.unmet} end end}
        """
        self.run_lua(rule + "T.s:set('place', 'bank', {{wx = 5000, wy = 0, map = 1453}})"
                     "; T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'6218', 1}}); T.char('B', 0, {}); T.plan('A-R')")
        rows = self.ev('T.rows()')
        self.assertIn('Make 2 Lesser Magic Wand [Waits for Runed Copper Rod: in your bank, out at the next bank]', rows)
        self.assertNotIn('1. Buy 2 Simple Wood', rows)                                    # its buy waits with it
        self.run_lua("T.s:set('place', 'bank', {{wx = 100, wy = 0, map = 1453}}); T.plan('A-R')")   # a bank in town
        rows = self.ev('T.rows()')
        self.assertNotIn('Waits for Runed Copper Rod', rows)
        self.assertIn('Buy 2 Simple Wood', rows)

    def test_mail_of_banked_things_waits_for_the_bank(self):
        self.run_lua("T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')")
        self.assertEqual(self.ev('T.rows()'), '1. Take Linen Cloth | 2. Mail B (1)')

    def test_the_stamps_the_sender_can_pay_go_the_rest_wait(self):
        # MAIL-04a, 11-17: "its not aware that i don't even have the money to send items to ashgrove"; the
        # floor (4s at level 20, MONEY-19) is kept: "yes keep the small gold floor"
        # MAIL-04c (11-17): under level 15 only (the floor at 10 is 2s); MAIL-04b: the playing character banks what waits
        self.run_lua("T.char('A', 230, {{'6948', 1}, {'159', 20}, {'2589', 20}, {'2589', 20}}); T.char('B', 0, {}); T.level('A', 10); T.plan('A-R')")
        self.assertEqual(self.ev('T.rows()'), '1. Mail B (1) | 2. Bank 1 stack')
        self.assertEqual(self.ev('#T.e.rows[1].steps'), 1)                    # the press sends only what is paid for

    def test_stamps_never_spend_the_floor(self):
        self.run_lua("T.char('A', 200, {{'6948', 1}, {'159', 20}, {'2589', 20}}); T.char('B', 0, {}); T.level('A', 10); T.plan('A-R')")
        self.assertEqual(self.ev('T.rows()'), '1. Bank 1 stack')                 # MAIL-04b: it waits in the bank

    def test_a_banked_stack_waiting_for_its_stamp_stays_in_the_bank(self):
        self.run_lua("T.char('A', 0, {{'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.level('A', 10); T.plan('A-R')")
        self.assertEqual(self.ev('T.rows()'), 'Mail B (1) [Waits for gold]')

    def test_from_level_15_stamps_never_wait(self):
        # MAIL-04c (11-17: "at some point postage really doesn't matter anymore ... i'd rather just send the mail when
        # its just gonna 'sit' ... and wait for a few copper"; asked: "Level 15")
        self.run_lua("T.char('A', 0, {{'6948', 1}, {'159', 20}, {'2589', 20}}); T.char('B', 0, {}); T.level('A', 15); T.plan('A-R')")
        self.assertEqual(self.ev('T.rows()'), '1. Mail B (1)')

    def test_the_bank_take_of_the_kit(self):
        self.run_lua("T.char('A', 5000, {{'159', 20}}, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')")
        self.assertEqual(self.ev('T.rows()'), '1. Take Hearthstone')

    def test_a_stop_out_of_reach_is_only_counted(self):
        # CITY-17 (11-16: "if its not in the area... then maybe we just don't display it? instead of grayed out")
        self.run_lua("""
            T.s:set('vendor', 66, {name = 'Tharynn', place = {wx = 2000, wy = 0, map = 1}, items = {}})
            T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()')
        self.assertNotIn('Refreshing Spring Water', rows)
        self.assertEqual(rows, 'Next city: 1 things waiting [Done in the next town]')

    def test_a_step_he_clicked_a_trip_for_stays_however_far(self):
        # ROUTE-04a (11-19: "when i clicked on a row i expect that to take me there and it to stick right?")
        self.run_lua("""
            T.s:set('vendor', 66, {name = 'Tharynn', place = {wx = 2000, wy = 0, map = 1}, items = {}})
            T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        keep = "{[NS.Errands.stepId(NS.Errands.steps(T.p, T.view, 'A-R')[1])] = true}"
        rows = self.ev("T.rows({keep = " + keep + "})")
        self.assertIn('Refreshing Spring Water', rows)
        self.assertNotIn('Next city', rows)
        rows = self.ev("T.rows({keep = " + keep + ", town = false})")              # out of town too
        self.assertIn('Refreshing Spring Water', rows)

    def test_out_of_town_only_here_and_one_line(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-AMMO', title = 'ammo', wants = function(ctx)
                ctx:remind{text = 'Ammo: 1 stack left', urgent = true, place = {kind = 'vendor', npc = 66}} end}
            NS.Rules.add{id = 'T-EQ', title = 'better gloves', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '7000', where = 'worn', tier = 'gear'} end end}
            T.s:set('iteminfo', '7000', {name = 'Embossed Leather Gloves'})
            T.s:set('vendor', 67, {name = 'Corina', place = {wx = 600, wy = 0, map = 1453}, items = {}})   -- no vendor at his feet
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}, {'7000', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev("T.rows({town = false})"),
                         '1. Ammo: 1 stack left | Put on Embossed Leather Gloves | Next city: 2 things waiting [Done in the next town]')

    def test_out_of_town_a_vendor_he_stands_at_sells_the_junk(self):
        # FIELD-04, SELL-17 (11-16 at Algaz Station's armorer: "why didn't it offer to sell junk here?")
        self.run_lua("""
            T.s:set('vendor', 66, {name = 'Gothor Brumn', place = {wx = 10, wy = 0, map = 1432}, items = {}})
            T.s:set('vendor', 67, {name = 'Corina', place = {wx = 600, wy = 0, map = 1453}, items = {}})
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev("T.rows({town = false})")
        self.assertIn('Sell Broken Fang', rows)
        self.assertIn('Buy 20 Refreshing Spring Water', rows)          # his own vendor's buy, at the counter
        self.run_lua("T.s:set('vendor', 66, {name = 'Gothor Brumn', place = {wx = 900, wy = 0, map = 1432}, items = {}})")
        self.run_lua("T.plan('A-R')")
        self.assertNotIn('Sell Broken Fang', self.ev("T.rows({town = false})"))   # a walk away: the next city

    def test_junk_goes_to_the_vendor_he_stands_at_not_a_far_stop(self):
        self.run_lua("""
            T.s:set('vendor', 67, {name = 'Gothor Brumn', place = {wx = 5, wy = 0, map = 1453}, items = {}})
            T.char('A', 5000, {{'90201', 3}, {'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.rows({town = false})")
        self.assertEqual(self.ev("(function() for _, r in ipairs(T.e.rows) do if r.title == 'Sell Broken Fang' then return r.placeName end end end)()"),
                         'Gothor Brumn')

    def test_caught_up_when_only_getting_ahead_is_left(self):
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].wants = function(ctx)
                if ctx.char == 'A-R' then ctx:want{item = '159', count = 20, tier = 'ahead'} end end
            T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua('T.rows()')
        self.assertTrue(self.ev('T.e.caughtUp'))
        self.assertEqual(self.ev('T.e.header'), 'Stormwind City · 1 left · Caught up')

    def test_not_caught_up_with_a_catch_up_row(self):
        self.run_lua("T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')")
        self.run_lua('T.rows()')
        self.assertFalse(self.ev('T.e.caughtUp'))
        self.assertEqual(self.ev('T.e.header'), 'Stormwind City · 1 left')

    def test_a_vendors_own_sale_pays_for_its_buy_but_no_trip_to_buy_with_gold_not_in_hand(self):
        # MONEY-20, MONEY-24a (11-19: "you got me buying stuff with no money"; "you haveme putting leather in my bags just
        # before i go out of the city"): 98c in hand, a 1s buy waits; a listing waits for the 1s deposit, its bank take too
        self.run_lua("""
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'})
            T.char('A', 98, {{'6948', 1}}); T.s:set('bank', 'A-R', {[-1] = {items = {[1] = {item = '2770', count = 10}}}})
            T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.p.wants[1].sources[1].cost = 100")
        rows = self.ev('T.rows()')
        self.assertIn('Buy 20 Refreshing Spring Water [Waits for gold', rows)
        self.assertIn('[Waits for the 1s listing deposit: you have 98c]', rows)
        self.assertNotIn('1. ', rows)                                               # no trip at all

    def test_the_deposit_the_house_quoted_is_the_one_waited_for(self):
        # MONEY-20a (11-20: "the auction house is no longer 1 silver its only 1 copper now"): learned at 1c, 98c lists
        self.run_lua("""
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'})
            T.char('A', 98, {{'6948', 1}, {'2770', 10}})
            local id = NS.U.copy(T.s:get('identity', 'A-R')); id.market = 'M'; T.s:set('identity', 'A-R', id)
            T.s:set('house', 'M', {floor = {value = 1, at = 0}})
            T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertNotIn('listing deposit', self.ev('T.rows()'))

    def test_a_buy_without_the_gold_is_greyed(self):
        self.run_lua("T.char('A', 100, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')")
        self.assertIn('[Waits for gold]', self.ev('T.rows()'))

    def test_buys_wait_for_sales_when_the_purse_is_short(self):
        self.run_lua("""
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'})
            T.s:set('vendor', 66, {name = 'Tharynn', place = {wx = 120, wy = 0, map = 1453}, items = {}})
            T.char('A', 600, {{'6948', 1}, {'2770', 10}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        # MONEY-20 (11-19, Bumblewit with 98c sent to buy: "you got me buying stuff with no money"): a house listing pays
        # nothing until it sells, so a buy the purse cannot pay waits, never a trip
        self.run_lua("T.p.wants[1].sources[1].cost = 700")
        self.assertEqual(self.ev('T.rows()'), '1. Post Copper Ore | Buy 20 Refreshing Spring Water [Waits for gold: 7s, you have 6s]')

    GUESSED = """
        NS.Rules.byId['T-FOOD'].source = function(ctx, w)
            if w.items[1] == '159' then ctx:offer{kind = 'house', cost = 25 * w.unmet, guess = T.guess} end end
        T.char('A', 5000, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
    """

    def test_a_guessed_buy_far_from_the_house_is_no_trip(self):
        # CITY-21 (11-17: "yes no guessing please. and 150 sounds good"): the house 200 yd off
        self.run_lua("T.guess = true; T.s:set('place', 'house', {{wx = 200, wy = 0, map = 1453}})" + self.GUESSED)
        self.assertEqual(self.ev('T.rows({capitalMap = 1453})'), "Buy 20 Refreshing Spring Water [Checked when you're next at the house]")

    def test_a_guessed_buy_within_150_yd_is_a_stop(self):
        self.run_lua("T.guess = true" + self.GUESSED)                         # the house 150 yd off
        self.assertEqual(self.ev('T.rows({capitalMap = 1453})'), '1. Buy 20 Refreshing Spring Water')

    def test_a_craft_whose_part_is_a_guessed_buy_far_from_the_house_waits_for_it(self):
        # CITY-21a (11-22, his partner sent to Groum Stonebeard to "Make 14 Copper Bar", its ore a guessed buy 281 yd off:
        # "there was nothing in her bag to make them")
        craft = """
            NS.Rules.add{id = 'T-CRAFT', title = 'stew', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:remind{kind = 'craft', text = 'Make stew', item = '7000', count = 1, parts = {{item = '159', count = 20}}}
            end}
            T.s:set('iteminfo', '7000', {name = 'Stew'})
        """
        self.run_lua("T.guess = true; T.s:set('place', 'house', {{wx = 200, wy = 0, map = 1453}})" + craft + self.GUESSED)
        self.assertIn('Make 1 Stew [Waits for its parts: Refreshing Spring Water]', self.ev('T.rows({capitalMap = 1453})'))
        self.run_lua("T.s:set('place', 'house', {{wx = 150, wy = 0, map = 1453}}); T.plan('A-R')")   # 150 yd: a stop
        rows = self.ev('T.rows({capitalMap = 1453})')
        self.assertIn('Make 1 Stew', rows)
        self.assertNotIn('Waits for its parts', rows)

    def test_a_buy_on_the_houses_own_check_is_a_stop_however_far(self):
        self.run_lua("T.guess = nil; T.s:set('place', 'house', {{wx = 200, wy = 0, map = 1453}})" + self.GUESSED)
        self.assertEqual(self.ev('T.rows({capitalMap = 1453})'), '1. Buy 20 Refreshing Spring Water')

    def test_a_guessed_buy_rides_along_with_a_house_stop_made_anyway(self):
        self.run_lua("""
            T.guess = true; T.s:set('place', 'house', {{wx = 200, wy = 0, map = 1453}})
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'})
            NS.Rules.byId['T-FOOD'].source = function(ctx, w)
                if w.items[1] == '159' then ctx:offer{kind = 'house', cost = 25 * w.unmet, guess = true} end end
            T.char('A', 5000, {{'6948', 1}, {'2770', 10}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows({capitalMap = 1453})')
        self.assertIn('Post Copper Ore', rows)
        self.assertIn('Buy 20 Refreshing Spring Water', rows)
        self.assertNotIn('Checked when', rows)

    def test_at_the_bank_the_plans_takes_come_before_what_is_taken_to_sell(self):
        # BANK-08: what comes out only to be sold waits behind the plan's own takes, room permitting
        self.run_lua("""
            T.char('A', 5000, {{'6948', 1}}, {{'90201', 3}, {'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua("T.rows()")
        whys = self.ev("(function() for _, r in ipairs(T.e.rows) do if r.kind == 'bank-take' then local o = {} "
                       "for _, s in ipairs(r.steps) do o[#o+1] = tostring(s.why) end return table.concat(o, '|') end end end)()")
        parts = whys.split('|')
        self.assertTrue(parts[-1].startswith('for: '), whys)                    # the sale take last
        self.assertFalse(parts[0].startswith('for: vendor'), whys)

    def test_with_the_bags_short_the_put_aways_lead_and_a_take_past_the_room_waits(self):
        # BANK-14 (11-21, his partner in Stormwind, 3 of 44 free: "Take 14 from the bank" came first and stopped at "Bags full:
        # 6 things left in the bank"; "bags were full and todo wanted to take items from bank into bags")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            for _, id in ipairs({'7101', '7102', '7103'}) do T.s:set('iteminfo', id, {name = 'Part ' .. id, stack = 20}) end
            T.s:set('iteminfo', '7001', {name = 'Cozy Sleeping Bag', stack = 1})
            NS.Rules.add{id = 'T-PARTS', title = 'parts', wants = function(ctx)
                if ctx.char == 'A-R' then
                    for _, id in ipairs({'7101', '7102', '7103'}) do ctx:keep{item = id, count = 5, where = 'bags', tier = 'prof'} end
                end end}
            NS.Rules.add{id = 'T-TOWN', title = 'town only', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '7001', where = 'bank', tier = 'must'} end end}
            local bags = {{'6948', 1}, {'7001', 1}}
            for i = 3, 15 do bags[i] = {'90300', 1} end                              -- 15 of 16 used: one free
            T.s:set('iteminfo', '90300', {name = 'Filler', stack = 1})
            T.char('A', 5000, bags, {{'7101', 5}, {'7102', 5}, {'7103', 5}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()').split(' | ')
        self.assertTrue(rows[0].startswith('1. Bank 1 stack'), rows)               # what frees room leads
        self.assertEqual(rows[1], '1. Take 2 from the bank', rows)                 # one free + the one the put frees
        self.assertIn('1. Take Part 7103 [Waits for bag room: bank or sell first]', rows)
        # room enough: the takes first again, all three
        self.run_lua("local b = NS.U.copy(T.s:get('bags', 'A-R')); for i = 3, 15 do b[0].items[i] = nil end; "
                     "T.s:set('bags', 'A-R', b); T.plan('A-R')")
        rows = self.ev('T.rows()')
        self.assertTrue(rows.startswith('1. Take 3 from the bank'), rows)
        self.assertNotIn('Waits for bag room', rows)

    def test_a_take_topping_up_a_stack_in_the_bags_needs_no_slot(self):
        # BANK-14: a part that joins a stack the bags already hold fits with no free slot
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('iteminfo', '7101', {name = 'Part 7101', stack = 20}); T.s:set('iteminfo', '90300', {name = 'Filler', stack = 1})
            NS.Rules.add{id = 'T-PARTS', title = 'parts', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '7101', count = 10, where = 'bags', tier = 'prof'} end end}
            local bags = {{'6948', 1}, {'7101', 5}}
            for i = 3, 16 do bags[i] = {'90300', 1} end                              -- no free slot
            T.char('A', 5000, bags, {{'7101', 5}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()')
        self.assertIn('Take Part 7101', rows)
        self.assertNotIn('Waits for bag room', rows)

    def test_the_bank_once_put_aways_go_with_the_takes(self):
        # CITY-12, 11-17: "its like bank > ah > bank > vendor > bank > trainer > bank > trainer"
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            NS.Rules.add{id = 'T-TOWN', title = 'town only', wants = function(ctx)
                if ctx.char == 'A-R' then ctx:keep{item = '7001', where = 'bank', tier = 'must'} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'}); T.s:set('iteminfo', '7001', {name = 'Cozy Sleeping Bag'})
            T.char('A', 5000, {{'2770', 10}, {'159', 20}, {'7001', 1}}, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()')
        self.assertEqual(sum(1 for st in self.ev('T.e.stops').values() if st['kind'] == 'bank'), 1)
        self.assertTrue(rows.startswith('1. Take Hearthstone | 1. '), rows)          # the put-away rides with the take
        self.assertIn('2. Post Copper Ore', rows)

    def test_a_full_bank_is_no_trip_for_the_put_aways(self):
        # BANK-17b (11-27: "when bank is full it keeps tellng me to go to bank and put stuff in, like its not aware the bank
        # is already full")
        setup = """
            NS.Rules.byId['T-FOOD'].source = function() end
            if not NS.Rules.byId['T-TOWN'] then NS.Rules.add{id = 'T-TOWN', title = 'town only', wants = function(ctx)
                if ctx.char == 'A-R' then
                    ctx:keep{item = '7001', where = 'bank', tier = 'must'}
                    ctx:keep{item = '7002', count = 40, where = 'bank', tier = 'must'}
                end end} end
            T.s:set('iteminfo', '7001', {name = 'Cozy Sleeping Bag', stack = 1})
            T.s:set('iteminfo', '7002', {name = 'Heavy Stone', stack = 20})
            T.char('A', 5000, {{'159', 20}, {'7001', 1}}, {}); T.char('B', 0, {})
            T.s:set('bank', 'A-R', {[6] = {size = %d, items = {[1] = {item = '7002', count = 20}, [2] = {item = '7002', count = 20}}}})
            T.plan('A-R')"""
        self.run_lua(setup % 2)
        rows = self.ev('T.rows()')
        grey = self.ev("(function() for _, r in ipairs(T.e.rows) do if r.title == 'Bank 1 stack' then return r.grey end end end)()")
        self.assertEqual(grey, 'The bank is full: it stays in your bags')
        self.assertNotIn('1. Bank', rows)                                             # no trip
        self.run_lua(setup % 3)                                                       # one slot free: it goes in
        self.ev('T.rows()')
        grey = self.ev("(function() for _, r in ipairs(T.e.rows) do if r.title == 'Bank 1 stack' then return r.grey or 'none' end end end)()")
        self.assertEqual(grey, 'none')

    def test_what_waits_for_the_house_is_banked_after_the_house(self):
        # BANK-07a (11-19: banked for the house, then taken back out to sell and post: "2. whatever you recommend")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Errands.FOR_HOUSE['T-WAIT'] = true
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            NS.Rules.add{id = 'T-WAIT', title = 'for the house', fate = function(ctx, st)
                if st.item == '7001' then ctx:offer{fate = 'bank', value = 50} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'}); T.s:set('iteminfo', '7001', {name = 'Strange Dust'})
            T.char('A', 5000, {{'2770', 10}, {'159', 20}, {'7001', 1}}, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows()')
        self.assertTrue(rows.startswith('1. Take Hearthstone'), rows)
        self.assertLess(rows.index('Post Copper Ore'), rows.index('Bank 1 stack'), rows)   # the house first
        # the house visited: it rides with the bank's take again
        rows = self.ev("T.rows({visitDone = {house = {had = {}}}})")
        self.assertEqual(sum(1 for st in self.ev('T.e.stops').values() if st['kind'] == 'bank'), 1)

    def test_what_waits_for_the_house_is_greyed_while_the_house_is_still_ahead(self):
        # BANK-07b (11-24, Stormwind: banked for the house, the house said yes, taken back out to post in four trips)
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Errands.FOR_HOUSE['T-WAIT'] = true
            NS.Rules.add{id = 'T-POST', title = 'house', fate = function(ctx, st)
                if st.item == '2770' then ctx:offer{fate = 'sell', value = 900} end end}
            NS.Rules.add{id = 'T-WAIT', title = 'for the house', fate = function(ctx, st)
                if st.item == '7001' then ctx:offer{fate = 'bank', value = 50} end end}
            T.s:set('iteminfo', '2770', {name = 'Copper Ore'}); T.s:set('iteminfo', '7001', {name = 'Strange Dust'})
            T.char('A', 5000, {{'2770', 10}, {'159', 20}, {'7001', 1}}, {{'6948', 1}}); T.char('B', 0, {}); T.plan('A-R')
            function T.putRow()
                for _, r in ipairs(T.e.rows) do if tostring(r.title):find('Bank 1 stack') then return r end end
            end
        """)
        self.ev('T.rows()')
        self.assertEqual(self.ev('T.putRow().grey'), 'Waits for the house: banked after it')
        self.ev("T.rows({visitDone = {house = {had = {}}}})")                 # the house done: it goes in
        self.assertIsNone(self.ev('T.putRow().grey'))

    def test_a_craft_waits_for_its_parts(self):
        # CITY-09: the craft (here, at his feet) waits for the bank's take of its parts.
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-CRAFT', title = 'gloves', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:keep{item = '2589', count = 20, where = 'bags', tier = 'gear'}
                ctx:remind{kind = 'craft', text = 'Make gloves', item = '7000', count = 1, parts = {{item = '2589', count = 20}}}
            end}
            T.s:set('iteminfo', '7000', {name = 'Gloves'})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev('T.rows()'), '1. Take Linen Cloth | Make 1 Gloves')
        self.assertEqual(self.ev('T.e.stops[1].key'), 'bank')

    def test_at_the_station_a_ready_craft_is_made_before_another_crafts_fetch(self):
        # CITY-09a (11-22, his partner at Therum Deepforge, the forge put after the house for one Gizmo's Wool Cloth: "you
        # don't have her craft everything she can possibly craft while she's there"): the bracers' parts are in the bags
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-CRAFT', title = 'gloves', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:keep{item = '2589', count = 20, where = 'bags', tier = 'gear'}
                ctx:remind{kind = 'craft', text = 'Make gloves', item = '7000', count = 1, parts = {{item = '2589', count = 20}}}
                ctx:remind{kind = 'craft', text = 'Make bracers', item = '7001', count = 1, parts = {{item = '2592', count = 3}}}
            end}
            T.s:set('iteminfo', '7000', {name = 'Gloves'}); T.s:set('iteminfo', '7001', {name = 'Bracers'})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}, {'2592', 3}}, {{'2589', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.run_lua('T.rows()')
        self.assertEqual(self.ev('T.e.stops[1].key'), 'here')                  # at his feet: the bracers first
        self.assertEqual(self.ev('T.e.stops[2].key'), 'bank')                  # then the gloves' cloth

    def test_a_station_whose_every_craft_waits_is_no_trip(self):
        # CITY-09b (11-22, his partner at Groum Stonebeard, "1. Make 1 Tin Bar [Waits for its parts: Tin Ore]" its only work)
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.s:set('trainer', 500, {name = 'Groum Stonebeard', place = {wx = 60, wy = 0, map = 1453}})
            NS.Rules.add{id = 'T-CRAFT', title = 'bar', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:remind{kind = 'craft', text = 'Make bar', item = '7000', count = 1, parts = {{item = '2771', count = 1}},
                    place = {kind = 'trainer', npcs = {500}}}
            end}
            T.s:set('iteminfo', '7000', {name = 'Tin Bar'}); T.s:set('iteminfo', '2771', {name = 'Tin Ore'})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        rows = self.ev('T.rows({capitalMap = 1453})')
        self.assertIn('Make 1 Tin Bar [Waits for its parts: Tin Ore]', rows)
        self.assertNotIn('1. Make', rows)                                       # greyed, never numbered

    def test_a_craft_waits_for_its_tool_from_the_bank(self):
        # CITY-09, PROF-52 (11-16: "why send me out to get enchanting supplies and craft and the next thing
        # on the list requires something that was in my bank?")
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-CRAFT', title = 'wand', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:keep{item = '6218', count = 1, where = 'bags', tier = 'prof'}
                ctx:remind{kind = 'craft', text = 'Make wand', item = '11287', count = 3, parts = {{item = '4470', count = 3}}, tools = {'6218'}}
            end}
            T.s:set('iteminfo', '11287', {name = 'Lesser Magic Wand'}); T.s:set('iteminfo', '6218', {name = 'Runed Copper Rod'})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}, {'4470', 3}}, {{'6218', 1}}); T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev('T.rows()'), '1. Take Runed Copper Rod | Make 3 Lesser Magic Wand')
        self.assertEqual(self.ev('T.e.stops[1].key'), 'bank')

    def test_what_was_bought_is_collected_at_the_mailbox_before_the_craft(self):
        # MAIL-23, CITY-09 (11-16: Crab Meat bought at the house "arrives by mail", and nothing said to get
        # the mail: "Make 1 Cooked Crab Claw" showed "here" with its reagents not in the bags)
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            NS.Rules.add{id = 'T-CRAFT', title = 'claw', wants = function(ctx)
                if ctx.char ~= 'A-R' then return end
                ctx:keep{item = '2675', count = 1, where = 'bags', tier = 'prof'}
                ctx:remind{kind = 'craft', text = 'Make claw', item = '2682', count = 1, parts = {{item = '2675', count = 1}}}
            end}
            T.s:set('iteminfo', '2682', {name = 'Cooked Crab Claw'}); T.s:set('iteminfo', '2675', {name = 'Crab Meat'})
            T.char('A', 5000, {{'6948', 1}, {'159', 20}})
            T.s:set('transit', 'A-R', {{item = '2675', count = 1, from = 'house', how = 'bought'}})
            T.char('B', 0, {}); T.plan('A-R')
        """)
        self.assertEqual(self.ev('T.rows()'), '1. Collect your mail | Make 1 Cooked Crab Claw')
        self.assertEqual(self.ev('T.e.stops[1].key'), 'mailbox')

    def test_another_characters_spare_asks_to_log_into_it(self):
        self.run_lua("""
            NS.Rules.byId['T-FOOD'].source = function() end
            T.char('A', 5000, {{'6948', 1}}); T.char('B', 1000, {{'159', 20}}); T.plan('A-R')
        """)
        self.assertEqual(self.ev('T.rows()'), 'Log into B')


if __name__ == '__main__':
    unittest.main()
