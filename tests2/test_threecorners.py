"""UI-47 (11-17): the big window's Three Corners page: "i'd like a Three Corners browser by Craft and then by whatever
subcategory i don't know just make it pretty. each with their own cost so i know how much it is"."""
import unittest

from test_window import WindowCase, ME

# Two Three Corners vendors and one elsewhere, their Favor prices (CRATE-22), the patterns' and the made items'
# info, his Leatherworking window (one pattern learned) and Tidwell's Tailoring, and his Favor (CRATE-18).
FACTS = r"""
local s = NS2.store
local function info(id, t) s:set('iteminfo', tostring(id), t) end
s:set('vendor', 256734, {name = 'Daniel Stitchsong', place = {zone = 'Redridge Mountains', sub = 'Three Corners', map = 1433, x = 0.1, y = 0.71}, items = {}})
s:set('vendor', 256729, {name = 'Nina Surefire', place = {zone = 'Redridge Mountains', sub = 'Three Corners', map = 1433, x = 0.1, y = 0.72}, items = {}})
s:set('vendor', 14828, {name = 'Gelvas Grimegate', place = {zone = 'Elwynn Forest', sub = 'Goldshire', map = 1429, x = 0.4, y = 0.6}, items = {}})
s:set('favorCost', 256734, {['252786'] = {favor = 30, recipe = true}, ['252800'] = {favor = 60, recipe = true},
    ['252900'] = {favor = 90, recipe = true}, ['262765'] = {favor = 200}, ['259999'] = {favor = 30, recipe = true}})
s:set('favorCost', 256729, {['252786'] = {favor = 45, recipe = true}, ['253100'] = {favor = 30, recipe = true}})
s:set('favorCost', 14828, {['19295'] = {favor = 5}})
info(252786, {name = "Pattern: Brawler's Leather Boots", quality = 3, class = 9, sub = 1})
info(252800, {name = "Pattern: Brawler's Leather Gloves", quality = 3, class = 9, sub = 1})
info(252900, {name = 'Pattern: Light Armor Kit Deluxe', quality = 2, class = 9, sub = 1})
info(262765, {name = 'Azeroth Commerce Authority Tabard', quality = 1, class = 4, sub = 0, equip = 'INVTYPE_TABARD'})
info(253100, {name = 'Pattern: Silk Bag', quality = 2, class = 9, sub = 2})
info(19295, {name = 'Goldshire Thing', quality = 1, class = 15, sub = 0})
info(252439, {name = "Brawler's Leather Boots", quality = 3, class = 4, sub = 2, equip = 'INVTYPE_FEET'})
info(252494, {name = "Brawler's Leather Gloves", quality = 3, class = 4, sub = 2, equip = 'INVTYPE_HAND'})
info(252950, {name = 'Light Armor Kit Deluxe', quality = 2, class = 0, sub = 8})
info(253101, {name = 'Silk Bag', quality = 2, class = 1, sub = 0, equip = 'INVTYPE_BAG'})
s:set('recipes', '""" + ME + r"""', {Leatherworking = {_max = 150, _skill = 110,
    [1255121] = {name = "Brawler's Leather Boots", item = '252439', learned = false},
    [1255130] = {name = "Brawler's Leather Gloves", item = '252494', learned = true},
    [1255200] = {name = 'Light Armor Kit Deluxe', item = '252950', learned = false}}})
s:set('recipes', 'Corwin Tidwell-Normal', {Tailoring = {[3900] = {name = 'Silk Bag', item = '253101', learned = false}}})
s:set('favor', '""" + ME + r"""', {amount = 40, standing = 4})
"""


class ThreeCornersTests(WindowCase):
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua('TC = NS2.ThreeCorners')

    def text(self, craft=None):
        return self.ev(f"TC.text({repr(craft) if craft else 'nil'})".replace("'", '"'))

    def test_with_nothing_read_it_says_how_to_fill_it(self):
        self.assertIn('Visit a Favor vendor at Three Corners', self.ev('TC.text()'))
        self.run_lua("Win.show('corners')")
        self.assertEqual(self.ev('Win.current()'), 'corners')
        self.assertTrue(self.ev('TC.widgets.empty:IsShown()'))

    def test_by_craft_then_what_it_makes_each_with_its_favor_cost(self):
        self.run_lua(FACTS)
        t = self.ev('TC.text("Leatherworking")')
        lines = t.split('\n')
        self.assertIn("Corwin Idlewood: 40 Merchant's Favor · Neutral", lines[0])
        # head to toe: Gloves before Boots, then the armor kits; the cheapest vendor's price (30, not Nina's 45)
        self.assertLess(t.index('[Gloves]'), t.index('[Boots]'))
        self.assertLess(t.index('[Boots]'), t.index('[Armor kits]'))
        self.assertIn("Pattern: Brawler's Leather Boots | Neutral | For Idlewood | Can buy | 30", t)
        self.assertIn("Pattern: Brawler's Leather Gloves | Friendly | Known: Idlewood | Known | 60", t)   # CRATE-20 tiers
        self.assertIn('Pattern: Light Armor Kit Deluxe | Honored | For Idlewood | Needs Honored | 90', t)

    def test_other_crafts_and_what_is_no_recipe(self):
        self.run_lua(FACTS)
        t = self.ev('TC.text("Tailoring")')
        self.assertIn('[Bags]', t)
        self.assertIn('Pattern: Silk Bag | Neutral | For Tidwell | Can buy | 30', t)
        t = self.ev('TC.text("Other")')
        self.assertIn('[Tabards]', t)
        self.assertIn('Azeroth Commerce Authority Tabard |  |  | 160 short | 200', t)
        self.assertNotIn('Goldshire Thing', self.ev('TC.text("Other")'))         # only the Commerce Authority's

    def test_an_item_not_loaded_waits_under_its_vendors_craft_and_is_asked_for(self):
        self.run_lua(FACTS)
        self.run_lua("Win.show('corners')")
        self.assertIn('[Not loaded yet]', self.ev('TC.text("Leatherworking")'))
        self.assertIn('Loading item 259999... | Neutral |  | Can buy | 30', self.ev('TC.text("Leatherworking")'))
        asked = self.ev("(function() for _, id in ipairs(M.loadRequests) do if id == 259999 then return true end end return false end)()")
        self.assertTrue(asked)                                                    # Q-ITEM-02: asked, never guessed
        self.run_lua("NS2.store:set('iteminfo', '259999', {name = 'Pattern: Swift Boots', quality = 2, class = 9, sub = 1})")
        self.assertTrue(self.ev('TC.state.dirty'))
        self.run_lua('Win.tick()')                                                # drawn again at the next tick
        self.assertFalse(self.ev('TC.state.dirty'))
        self.assertIn('Pattern: Swift Boots', self.ev('TC.text("Leatherworking")'))

    def test_the_page_draws_the_crafts_with_counts_and_the_lines(self):
        self.run_lua(FACTS)
        self.run_lua("Win.show('corners')")
        self.assertEqual(self.ev('TC.state.shown'), 'Leatherworking')             # his own craft first
        self.assertEqual(self.ev("TC.widgets.crafts.Leatherworking.count:GetText()"), '4')
        self.assertEqual(self.ev("TC.widgets.crafts.Tailoring.count:GetText()"), '1')
        self.assertEqual(self.ev("TC.widgets.crafts.Cooking.count:GetText()"), '')
        self.assertEqual(self.ev("TC.widgets.rows[1].label:GetText()"), 'Gloves  (1)')
        self.assertEqual(self.ev("TC.widgets.rows[2].label:GetText()"), "Pattern: Brawler's Leather Gloves")
        self.assertEqual(self.ev("TC.widgets.rows[2].cols[5]:GetText()"), '60')            # CRATE-19a: gold is col 3
        self.run_lua("M.click(TC.widgets.crafts.Tailoring.b)")
        self.assertEqual(self.ev('TC.state.shown'), 'Tailoring')
        self.assertEqual(self.ev("TC.widgets.rows[2].label:GetText()"), 'Pattern: Silk Bag')

    def test_alt_click_points_the_arrow_at_its_vendor(self):
        self.run_lua(FACTS)
        self.run_lua("Win.show('corners'); M.alt = true; M.click(TC.widgets.rows[4].row)")   # the boots
        self.assertIn("Daniel Stitchsong sells it for 30 Merchant's Favor", self.ev("table.concat(M.printed, '|')"))
        self.assertEqual(self.ev('NS2.Arrow.state.pin.title'), 'Daniel Stitchsong')

    def test_its_tab_sits_between_make_money_and_settings(self):
        keys = self.ev("(function() local t = {} for _, x in ipairs(NS2.Window.tabs()) do t[#t + 1] = x.key end "
                       "return table.concat(t, ',') end)()")
        self.assertTrue(keys.endswith('money,corners,professions,quests,dungeons,settings'), keys)   # PROF-68's, QUEST-07f's, QUEST-10b's, before Settings

    def test_af_corners_opens_it(self):
        self.run_lua("NS2.UI.commands.corners('')")
        self.assertEqual(self.ev('Win.current()'), 'corners')


if __name__ == '__main__':
    unittest.main()
