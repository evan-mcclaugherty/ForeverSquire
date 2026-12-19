"""His holding bin (BAG-33), RestedXP's guide items (BAG-34) and the vendor sale's sections (SELL-09a), in the mock
client: a tick keeps a thing, what he buys himself goes in by itself, RestedXP's list becomes a fact the rules keep,
and the sale's list shows the bin first, then Check these, Gear, Crafting materials, Other and Junk."""
import unittest

from test_ui import UICase


class HoldCase(UICase):
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua("H = NS2.Hold; ME = NS2.Game.charKey()")

    def held(self, item):
        return self.ev(f"H.isHeld('{item}')")

    def part(self, item):
        """The rule and fate of the plan's first part of a bags stack of item."""
        return self.ev(f"""(function()
            NS2.Sched.buildNow()
            for id, s in pairs(NS2.plan.stacks) do
                if s.stack.item == '{item}' and s.stack.place == 'bags' then
                    local p = s.parts[1]
                    return tostring(p.rule) .. ' ' .. tostring(p.fate) .. ' ' .. tostring(p.move)
                end
            end
        end)()""")


class BinTests(HoldCase):
    def test_what_he_ticks_stays_where_it_is(self):
        self.run_lua("M.give(2589, 5); M.bagChanged(); M.settle(); H.set('2589', true)")
        self.assertEqual(self.part('2589'), 'BAG-33 keep nil')

    def test_his_own_vendor_buy_goes_in_by_itself_the_addons_does_not(self):
        self.run_lua("""M.merchant = {{itemID = 159, name = 'Refreshing Spring Water'}, {itemID = 2589, name = 'Linen Cloth'}}
            BuyMerchantItem(1, 5)
            H.ours = true; BuyMerchantItem(2, 1); H.ours = false""")
        self.assertTrue(self.held('159'))
        self.assertFalse(self.held('2589'))
        self.assertEqual(self.ev("H.bin()['159'].by"), 'buy')

    def test_an_auction_won_mail_goes_in_unless_the_addon_bought_it(self):
        self.run_lua(f"""
            NS2.store:set('recentBuys', ME, {{['2840'] = {{at = 0, rule = 'PROF-01'}}}})
            M.inbox = {{{{sender = 'Alliance Auction House', subject = 'Auction won: Copper Ore', items = {{{{2770, 5}}}}}},
                {{sender = 'Alliance Auction House', subject = 'Auction won: Copper Bar', items = {{{{2840, 2}}}}}}}}
            TakeInboxItem(1, 1); TakeInboxItem(2, 1)""")
        self.assertTrue(self.held('2770'))
        self.assertFalse(self.held('2840'))

    def test_a_thing_no_longer_held_leaves_the_bin(self):
        self.run_lua("M.give(2589, 5); M.bagChanged(); M.settle(); H.set('2589', true); H.set('2770', true); H.prune()")
        self.assertTrue(self.held('2589'))
        self.assertFalse(self.held('2770'))


# BAG-34 (RestedXP deleted 11-24): the keep is the route's (QUEST-01a); here a quest on the route asks for Linen Cloth
GUIDE = r"""
NS2.Hold.routeItems = function(s, out) out['2589'] = {guide = 'the route: Bring Linen', quest = 123, route = true}; return out end
"""


class GuideTests(HoldCase):
    def guideKeep(self):
        return self.ev("""(function()
            NS2.Sched.buildNow()
            for _, w in ipairs(NS2.plan.wants) do
                if w.rule == 'BAG-34' and w.items[1] == '2589' then return w.count end
            end
            return 0
        end)()""")

    def test_only_the_bags_count_and_what_the_addon_bought_for_a_plan_stays_that_plans(self):
        # BAG-34 (11-19, Bumblewit buying 1 Fine Thread for his boots three times, each taken by the quest keep:
        # "only the stuff in my bags is counted"; was BAG-34a)
        self.run_lua(GUIDE + "M.give(2589, 3); M.bagChanged(); M.settle(); H.readGuide()")
        self.assertEqual(self.guideKeep(), 3)
        # 1 bought at the house for a craft: on its way by mail, never the guide's
        self.run_lua("NS2.House.toTransit('2589', 1); H.notePlanBuy('2589', 'PROF-01', 1)")
        self.assertEqual(self.guideKeep(), 3)
        # collected into the bags: still the craft's
        self.run_lua("NS2.store:set('transit', ME, {}); M.give(2589, 1); M.bagChanged(); M.settle(); H.trimPlanBuys()")
        self.assertEqual(self.ev("NS2.store:get('planBuys', ME)['2589'].n"), 1)
        self.assertEqual(self.guideKeep(), 3)
        # used by the craft: what was bought for it goes first
        self.run_lua("NS2.store:set('planBuys', ME, {['2589'] = {n = 1, held = 4, rule = 'PROF-01', at = NS2.Game.now()}}); "
                     "H.heldNow = function() return 3 end; H.trimPlanBuys()")
        self.assertIsNone(self.ev("(NS2.store:get('planBuys', ME))"))

    def test_what_was_bought_to_fill_a_crate_is_kept_apart_and_shrinks_with_the_rest(self):
        # CRATE-11b (11-22, Bumblewit: 10 Bronze Bar for her crate bought six times, the 150 push taking each lot)
        self.run_lua("H.heldNow = function() return 0 end; H.notePlanBuy('2841', 'CRATE-10', 10); "
                     "H.notePlanBuy('2841', 'PROF-01', 4)")
        e = "NS2.store:get('planBuys', ME)['2841']"
        self.assertEqual(self.ev(e + ".n"), 14)
        self.assertEqual(self.ev(e + ".rule"), 'PROF-01')            # the newest buyer, as before
        self.assertEqual(self.ev(e + ".fill"), 10)                   # the crate's part stays its own
        # 8 used: what is left is 6, so the crate's part is at most 6
        self.run_lua("local pb = NS2.store:get('planBuys', ME); pb['2841'].held = 14; NS2.store:set('planBuys', ME, pb); "
                     "H.heldNow = function() return 6 end; H.trimPlanBuys()")
        self.assertEqual(self.ev(e + ".n"), 6)
        self.assertEqual(self.ev(e + ".fill"), 6)


class SaleTests(HoldCase):
    SALE = r"""
        T.show({T.row('r1', 'Sell junk (4)', {kind = 'vendor-sell', stop = 'vendor:67', list = {
            {item = '90201', name = 'Broken Fang', count = 3, value = 15},
            {item = '2770', name = 'Copper Ore', count = 5, value = 50},
            {item = '7073', name = 'Broken Fang', count = 1, value = 6000},
            {item = '2589', name = 'Linen Cloth', count = 2, value = 26}}})})
        NS2.Popups.show('sell', W.rows[1].row)
        P = NS2.Popups.widgets
    """

    def labels(self):
        out = []
        for i in range(1, 17):
            if self.ev(f'P.rows[{i}].frame:IsShown()'):
                out.append(self.ev(f'P.rows[{i}].label:GetText()'))
        return out

    def test_at_a_vendor_with_nothing_to_sell_the_bin_shows_by_itself(self):
        # SELL-09c (11-24: "i just wanted to see what i have on hold and nothing popped up")
        self.run_lua("""NS2.Act.up = function(w) return w == 'merchant' end
            NS2.errands = {rows = {}}
            NS2.Popups.binEntries = function() return {{item = '2589', name = 'Linen Cloth', count = 2, value = 26, bin = true}} end
            NS2.Popups.hide(); T_shown = NS2.Popups.binAtVendor(); P = NS2.Popups.widgets""")
        self.assertTrue(self.ev('NS2.Popups.isShown()'))
        self.assertEqual(self.ev('P.title:GetText()'), 'Nothing to sell: your holding bin')
        self.assertEqual(self.ev('P.goText:GetText()'), 'Close')
        self.run_lua("NS2.Popups.hide(); NS2.errands = {rows = {{kind = 'vendor-sell', title = 'Sell junk (5)'}}}")
        self.assertFalse(self.ev('NS2.Popups.binAtVendor()'))                       # a sale: its first press shows it

    def test_sections_in_order_with_their_counts_and_worth(self):
        self.run_lua(self.SALE)
        labels = self.labels()
        self.assertEqual(labels[0], 'Check these · 1')                            # 60s: worth a second look
        self.assertIn('Crafting materials · 2', labels)
        self.assertLess(labels.index('Crafting materials · 2'), labels.index('Other · 1'))
        self.assertEqual(self.ev('P.rows[1].value:GetText()'), '60s')
        self.assertEqual(self.ev('P.total:GetText()'), 'Sells 4 stacks for 60s 91c')

    def test_a_tick_puts_it_in_the_bin_greyed_in_place_and_it_is_never_sold(self):
        self.run_lua(self.SALE)
        i = next(k for k in range(1, 17) if self.ev(f'P.rows[{k}].label:GetText()') == 'Copper Ore x5')
        self.run_lua(f"M.click(P.rows[{i}].box)")
        self.assertTrue(self.held('2770'))
        self.assertEqual(self.ev(f'P.rows[{i}].label:GetText()'), 'Copper Ore x5  (in your bin)')
        self.assertTrue(self.ev(f'P.rows[{i}].boxIn:IsShown()'))
        self.assertEqual(self.ev('P.total:GetText()'), 'Sells 3 stacks for 60s 41c')
        self.run_lua(f"M.click(P.rows[{i}].box)")                                 # out again
        self.assertFalse(self.held('2770'))

    def test_the_bin_comes_first_and_an_untick_lets_it_go(self):
        self.run_lua("M.give(2840, 4); M.bagChanged(); M.settle(); H.set('2840', true)")
        self.run_lua(self.SALE)
        self.assertEqual(self.ev('P.rows[1].label:GetText()'), 'Your holding bin · 1 kept')
        self.assertEqual(self.ev('P.rows[2].label:GetText()'), 'Copper Bar x4')
        self.run_lua("M.click(P.rows[2].box)")
        self.assertFalse(self.held('2840'))
        self.assertEqual(self.ev('P.rows[2].label:GetText()'), 'Copper Bar x4  (out of your bin)')
        self.run_lua("M.click(P.rows[2].frame)")                                  # a click on a bin line: nothing
        self.assertFalse(self.ev("NS2.Visit.isSkipped('sell', '2840')"))


    def test_what_is_kept_for_good_is_not_listed_in_the_bin(self):
        # SELL-09b (11-20: "stuff like mining pick, crafting tools ... are just kept forever right?")
        self.run_lua("M.items[2901] = {name = 'Mining Pick', sell = 40, class = 2}; M.give(2901, 1); M.give(2840, 4); "
                     "M.bagChanged(); M.settle(); H.set('2901', true); H.set('2840', true)")
        self.run_lua(self.SALE)
        self.assertEqual(self.ev('P.rows[1].label:GetText()'), 'Your holding bin · 1 kept')     # the bars, not the pick
        self.assertEqual(self.ev('P.rows[2].label:GetText()'), 'Copper Bar x4')
        self.assertTrue(self.held('2901'))                                                  # still kept

class CityTests(HoldCase):
    """PROF-01a: a town with a bank he has used near is a city; a questing town is not."""

    def where(self):
        return self.ev("(function() local w = NS2.store:get('where', ME) or {} return tostring(w.town) .. ' ' .. tostring(w.bank) end)()")

    def test_a_town_with_its_bank_near_is_a_city(self):
        self.run_lua("""local m = NS2.Arrow.locate({map = 27, x = 0.505, y = 0.40}); m.zone, m.sub = 'Darkshore', 'Auberdine'
            NS2.store:set('place', 'mailbox', {m}); M.advance(0.01); NS2.Pos.update()""")
        self.assertEqual(self.where(), 'Auberdine nil')                             # a mailbox, no bank: questing town
        self.run_lua("""local b = NS2.Arrow.locate({map = 27, x = 0.52, y = 0.40}); b.zone, b.sub = 'Darkshore', 'Auberdine'
            NS2.store:set('place', 'bank', {b}); M.advance(0.01); NS2.Pos.update()""")
        self.assertEqual(self.where(), 'Auberdine true')


if __name__ == '__main__':
    unittest.main()
