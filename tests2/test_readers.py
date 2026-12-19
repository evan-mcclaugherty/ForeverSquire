"""The readers (step C): the game into facts, each with its quirks, in the mock client."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ReaderCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
        """)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def fact(self, kind, key=KEY):
        k = f"'{key}'" if isinstance(key, str) else str(key)
        return f"ArthasForever2DB.facts.{kind}[{k}].v"


class EnchantAskTests(ReaderCase):
    """MONEY-28 (11-19: "should we listen to trade chat and find out what people are wanting for enchants?")."""
    def setUp(self):
        super().setUp()
        self.login()
        self.run_lua("""
            NS2.store:set('recipes', '""" + KEY + """', {Enchanting = {
                [1] = {name = 'Enchant Weapon - Revelation', learned = true},
                [2] = {name = 'Enchant Boots - Lesser Agility', learned = true},
                [3] = {name = 'Enchant Weapon - Insight', learned = false}}})
            NS2.Readers.askList = nil
            T = {}
            function T.say(text, who) M.fire('CHAT_MSG_CHANNEL', text, who or 'Someone') end
            function T.sum(name) local r, o = NS2.Readers.askSummary(name); return r .. '/' .. o end
        """)

    def test_asks_and_offers_are_counted_per_enchant(self):
        self.run_lua("""
            T.say('LF enchanter for [Enchant Weapon - Revelation] my mats', 'Ann')
            T.say('WTB lesser agility on my boots', 'Bob')
            T.say('LFW your mats! Revelation/Insight/Recovery tips welcome', 'Cid')
            T.say('anyone selling lesser agility potion?', 'Dee')           -- no slot word: not the boots enchant
            T.say('lol revelation', 'Eve')                                  -- neither an ask nor an offer
        """)
        self.assertEqual(self.ev("T.sum('Enchant Weapon - Revelation')"), '1/1')
        self.assertEqual(self.ev("T.sum('Enchant Boots - Lesser Agility')"), '1/0')
        self.assertEqual(self.ev("T.sum('Enchant Weapon - Insight')"), '0/1')
        self.assertIsNone(self.ev("ArthasForever2DB.facts.enchantAsk"))           # outside the facts: no replan

    def test_the_same_ask_within_half_an_hour_counts_once(self):
        self.run_lua("""
            T.say('LF enchanter Revelation', 'Ann'); T.say('LF enchanter Revelation', 'Ann')
            M.advance(31 * 60); T.say('LF enchanter Revelation', 'Ann')
        """)
        self.assertEqual(self.ev("T.sum('Enchant Weapon - Revelation')"), '2/0')

    def test_the_three_corners_column_shows_asks_and_offers(self):
        row = "{craft = 'Enchanting', recipe = true, teaches = 'Enchant Weapon - Revelation'}"
        self.assertEqual(self.ev(f"(NS2.ThreeCorners.gold({row}))"), 'Not heard yet')
        self.run_lua("T.say('LF enchanter Revelation', 'Ann'); T.say('LFW revelation, tips', 'Bob')")
        self.assertEqual(self.ev(f"(NS2.ThreeCorners.gold({row}))"), 'Asked 1, offered 1')

    def test_the_ad_names_what_he_knows_that_was_asked_for(self):
        self.assertIsNone(self.ev("NS2.Readers.adText()"))
        self.run_lua("""
            T.say('LF enchanter Revelation', 'Ann'); T.say('need revelation enchant pst', 'Bob')
            T.say('WTB lesser agility to boots', 'Cid'); T.say('LF insight enchant', 'Dee')
        """)
        self.assertEqual(self.ev("NS2.Readers.adText()"),
                         'LFW Enchanting: Revelation (weapon), Lesser Agility (boots) - your mats, tips welcome. PST')


class ItemInfoTests(ReaderCase):
    def test_bag_items_get_their_info(self):
        self.login('M.give(2589, 20)')
        info = self.fact('iteminfo', '2589')
        self.assertEqual(self.ev(f'{info}.name'), 'Linen Cloth')
        self.assertEqual(self.ev(f'{info}.sell'), 13)
        self.assertEqual(self.ev(f'{info}.class'), 7)

    def test_an_item_not_loaded_is_asked_for_and_read_when_it_comes(self):
        self.login('M.give(2589, 20); M.uncached[2589] = true; C_Item.RequestLoadItemDataByID = function(id) M.loadRequests[#M.loadRequests + 1] = id end')
        self.assertIsNone(self.ev("(ArthasForever2DB.facts.iteminfo or {})['2589']"))
        self.assertEqual(self.ev('M.loadRequests[1]'), 2589)
        self.run_lua("M.uncached[2589] = nil; M.fire('GET_ITEM_INFO_RECEIVED', 9999); M.fire('GET_ITEM_INFO_RECEIVED', 2589); M.settle()")
        self.assertEqual(self.ev(f"{self.fact('iteminfo', '2589')}.name"), 'Linen Cloth')

    def test_tooltip_flags(self):
        self.login("""
            M.items[90300] = {name = 'Battered Junkbox', sell = 1, class = 15}
            M.items[279981] = {name = 'Basic Campfire', sell = 0, class = 15}
            C_TooltipInfo = {GetItemByID = function(id)
                if id == 90300 then return {lines = {{leftText = 'Battered Junkbox'}, {leftText = '<Right Click to Open>'}}} end
                if id == 279981 then return {lines = {{leftText = 'Basic Campfire'}, {leftText = 'Use: Build a |cffffffffcampfire|r.'}}} end
                if id == 2589 then return {lines = {{leftText = 'Retrieving item information'}}} end
            end}
            M.give(90300, 1); M.give(279981, 2); M.give(2589, 1)
        """)
        self.assertTrue(self.ev(f"{self.fact('item', '90300')}.open"))
        self.assertTrue(self.ev(f"{self.fact('item', '279981')}.camp"))
        self.assertIsNone(self.ev("ArthasForever2DB.facts.item['2589']"))      # "Retrieving..." is unknown

    def test_a_recipes_skill_is_read(self):
        # PROF-28a (11-16: "Recipe: Blood Sausage ... Requires Cooking (60)")
        self.login("""
            M.items[3679] = {name = 'Recipe: Blood Sausage', sell = 100, class = 9}
            C_TooltipInfo = {GetItemByID = function(id)
                if id == 3679 then return {lines = {{leftText = 'Recipe: Blood Sausage'}, {leftText = 'Requires Level 5'},
                    {leftText = '|cffff2020Requires Cooking (60)|r'}}} end
            end}
            M.give(3679, 1)
        """)
        self.assertEqual(self.ev(f"{self.fact('item', '3679')}.reqProf"), 'Cooking')
        self.assertEqual(self.ev(f"{self.fact('item', '3679')}.reqSkill"), 60)


    def test_open_is_read_from_the_bag_slot_when_the_id_tooltip_lacks_it(self):
        # Q-ITEM-16a (11-16: the Small Barnacled Clams went to the vendor sale)
        self.login("""
            M.items[5523] = {name = 'Small Barnacled Clam', sell = 15, class = 15}
            M.items[2589] = M.items[2589] or {name = 'Linen Cloth', sell = 13, class = 7}
            M.slotReads = 0
            C_TooltipInfo = {
                GetItemByID = function(id) return {lines = {{leftText = 'x'}, {leftText = 'Sell Price'}}} end,
                GetBagItem = function(bag, slot)
                    M.slotReads = M.slotReads + 1
                    local s = M.bags[bag] and M.bags[bag][slot]
                    if s and s.itemID == 5523 then
                        return {lines = {{leftText = 'Small Barnacled Clam'}, {leftText = '|cff00ff00<Right Click to Open>|r'}}}
                    end
                    return {lines = {{leftText = 'Linen Cloth'}, {leftText = 'Sell Price'}}}
                end}
            M.give(5523, 1); M.give(2589, 5)
        """)
        self.assertTrue(self.ev(f"{self.fact('item', '5523')}.open"))
        self.assertTrue(self.ev(f"{self.fact('item', '5523')}.tooltip"))   # the id tooltip was read as well
        self.assertFalse(self.ev(f"{self.fact('item', '2589')}.open or false"))
        n = self.ev('M.slotReads')
        self.run_lua("M.bagChanged(); M.settle()")
        self.assertEqual(self.ev('M.slotReads'), n)                         # once per item id


class BankTests(ReaderCase):
    def test_the_bank_is_read_only_while_open(self):
        self.login('M.bank[6] = {[1] = {itemID = 2589, count = 20}}; M.bank[7] = {[3] = {itemID = 2770, count = 8}}')
        self.assertIsNone(self.ev('ArthasForever2DB.facts.bank'))           # never seen: unknown
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.settle()")
        bank = self.fact('bank')
        self.assertEqual(self.ev(f'{bank}[6].items[1].count'), 20)          # the tabs' own ids (Q-BANK-01)
        self.assertEqual(self.ev(f'{bank}[7].items[3].item'), '2770')
        self.run_lua("M.fire('BANKFRAME_CLOSED'); M.bankOpen = false; M.bagChanged(); M.settle()")
        self.assertEqual(self.ev(f'{bank}[6].items[1].count'), 20)          # a shut bank never overwrites (Q-BANK-03)

    def test_the_bank_is_a_place(self):
        self.login()
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.settle()")
        self.assertEqual(self.ev("#ArthasForever2DB.facts.place.bank.v"), 1)


class DurabilityTests(ReaderCase):
    def test_a_damaged_piece_in_the_bags_is_marked(self):
        # AH-21b: the house refuses it until it is repaired
        self.login("""
            M.give(2589, 20); M.bags[0][2] = {itemID = 7000, count = 1}
            M.items[7000] = {name = 'Jagged Sword', sell = 500, class = 2, q = 2, stack = 1}
            C_Container.GetContainerItemDurability = function(bag, slot) if slot == 2 then return 10, 40 end end
        """)
        items = f"{self.fact('bags')}[0].items"
        self.assertTrue(self.ev(f'{items}[2].damaged'))
        self.assertIsNone(self.ev(f'{items}[1].damaged'))


class WritReadTests(ReaderCase):
    # CRATE-02b (11-26: "3. yes"): a Craftsman's Writ's tooltip is kept whole, its order read before its filling is built
    def test_a_writs_tooltip_is_kept_whole(self):
        self.login("""
            M.items[262900] = {name = "Craftsman's Writ: Bronze Tube", sell = 0, class = 15, stack = 1}
            T_LINES = {{leftText = "Craftsman's Writ: Bronze Tube"}, {leftText = 'Deliver 5 Bronze Tube to Marcy Baker'},
                {leftText = 'Reward: Azeroth Commerce Authority'}}
            C_TooltipInfo = {GetItemByID = function(id) if id == 262900 then return {lines = T_LINES} end end}
        """)
        self.run_lua("NS2.Readers.readFlags(262900)")
        f = self.fact('item', '262900')
        self.assertEqual(self.ev(f'#{f}.writText'), 3)
        self.assertEqual(self.ev(f'{f}.writText[2]'), 'Deliver 5 Bronze Tube to Marcy Baker')


class CrateBundleTests(ReaderCase):
    # CRATE-10 (11-17): one bundle a line, up to the first line that is not one; a re-read without the list keeps it
    def read(self, lines):
        self.login(f"""
            M.items[248702] = {{name = 'Waylaid Crate: Apprentice Fabrics', sell = 1, class = 15, stack = 1}}
            T_LINES = {lines}
            C_TooltipInfo = {{GetItemByID = function(id) if id == 248702 then return {{lines = T_LINES}} end end}}
        """)
        self.run_lua("NS2.Readers.readFlags(248702)")
        return self.fact('item', '248702')

    def test_a_list_a_line_ends_at_the_next_line(self):
        f = self.read("""{{leftText = 'Waylaid Crate: Apprentice Fabrics'},
            {leftText = 'Use: Fill the crate with any bundle from the following list:'},
            {leftText = '- 2 Cured Light Hide'}, {leftText = '- 20 Bolt of Linen Cloth'}, {leftText = 'Requires Level 10'}}""")
        self.assertEqual(self.ev(f'#{f}.bundles'), 2)
        self.assertEqual(self.ev(f'{f}.bundles[2].name'), 'Bolt of Linen Cloth')
        self.assertEqual(self.ev(f'{f}.bundles[2].qty'), 20)

    def test_a_list_on_one_line_too(self):
        f = self.read("""{{leftText = 'Waylaid Crate: Apprentice Fabrics'},
            {leftText = 'Use: Fill the crate with any bundle from the following list: - 2 Cured Light Hide - 20 Bolt of Linen Cloth'},
            {leftText = 'Requires Level 10'}}""")
        self.assertEqual(self.ev(f'#{f}.bundles'), 2)
        self.assertEqual(self.ev(f'{f}.bundles[1].name'), 'Cured Light Hide')

    def test_a_read_without_the_list_keeps_it(self):
        f = self.read("""{{leftText = 'Waylaid Crate: Apprentice Fabrics'},
            {leftText = 'Use: Fill the crate with any bundle from the following list:'}, {leftText = '- 2 Cured Light Hide'}}""")
        self.run_lua("T_LINES = {{leftText = 'Waylaid Crate: Apprentice Fabrics'}, {leftText = 'Unique'}}; NS2.Readers.readFlags(248702)")
        self.assertEqual(self.ev(f'#{f}.bundles'), 1)

    def test_a_bundle_items_name_is_asked_for(self):
        # CRATE-10a (11-17: "4 item 4382" for Bumblewit's Journeyman Parts crate: its name never asked, so nothing bought it)
        self.read("""{{leftText = 'Waylaid Crate: Apprentice Fabrics'},
            {leftText = 'Use: Fill the crate with any bundle from the following list:'}, {leftText = '- 4 Bronze Framework'}}""")
        self.run_lua("""
            NS2.store:set('iteminfo', '248702', {name = 'Waylaid Crate: Apprentice Fabrics', class = 15, stack = 1})
            local f = NS2.U.copy(NS2.store:get('item', '248702')); f.bundles[1].item = '4382'; NS2.store:set('item', '248702', f)
            T_ASKED = {}; local real = NS2.Readers.readInfo
            NS2.Readers.readInfo = function(id) T_ASKED[#T_ASKED + 1] = id; return real(id) end
            NS2.Readers.ensureInfo({[248702] = true})""")
        self.assertIn(4382, [self.ev(f'T_ASKED[{i}]') for i in range(1, self.ev('#T_ASKED') + 1)])


class MailTests(ReaderCase):
    def test_the_inbox_with_cod(self):
        self.login("""
            M.inbox = {{sender = 'Corwin Tidwell', subject = 'Linen', items = {{2589, 20}}},
                       {sender = 'Stranger', subject = 'Pay me', cod = 500, items = {{2770, 5}}}}
        """)
        self.run_lua("M.npcGUID = nil; M.fire('MAIL_SHOW'); M.settle()")
        mails = f"{self.fact('mailbox')}.mails"
        self.assertEqual(self.ev(f'{mails}[1].items[1].count'), 20)
        self.assertEqual(self.ev(f'{mails}[1].sender'), 'Corwin Tidwell')
        self.assertEqual(self.ev(f'{mails}[2].cod'), 500)
        self.assertEqual(self.ev("#ArthasForever2DB.facts.place.mailbox.v"), 1)

    def test_the_new_mail_flag_is_read_at_login(self):
        # MAIL-23 (11-17: "todo never had me go get my mail"): mail from the house has no transit
        self.login("""
            HasNewMail = function() return true end
            GetLatestThreeSenders = function() return 'Stormwind Auction House', 'Stormwind Auction House' end
        """)
        flag = self.fact('mailFlag')
        self.assertTrue(self.ev(f'{flag}.new'))
        self.assertEqual(self.ev(f'#{flag}.from'), 1)
        self.assertEqual(self.ev(f'{flag}.from[1]'), 'Stormwind Auction House')

    def test_the_inbox_seen_empty_is_believed_for_three_minutes(self):
        # Q-MAIL-11: the flag lags an inbox just emptied
        self.login("HasNewMail = function() return true end")
        self.run_lua("M.npcGUID = nil; M.fire('MAIL_SHOW'); M.settle(); M.fire('MAIL_CLOSED'); M.settle()")
        self.assertFalse(self.ev(f"{self.fact('mailFlag')}.new"))
        self.run_lua("M.advance(185)")
        self.assertTrue(self.ev(f"{self.fact('mailFlag')}.new"))

    def test_mail_to_take_keeps_the_flag(self):
        self.login("""
            HasNewMail = function() return true end
            M.inbox = {{sender = 'Stormwind Auction House', subject = 'Sold', money = 500, items = {}}}
        """)
        self.run_lua("M.npcGUID = nil; M.fire('MAIL_SHOW'); M.settle()")
        self.assertTrue(self.ev(f"{self.fact('mailFlag')}.new"))

    def test_no_flag_no_mail(self):
        self.login()
        self.assertFalse(self.ev(f"{self.fact('mailFlag')}.new"))

    def test_an_npc_mail_window_is_no_mailbox(self):
        self.login()
        self.run_lua("M.npcGUID = 'Creature-0-1-2-3-48000-4'; M.fire('MAIL_SHOW'); M.settle()")
        self.assertIsNone(self.ev("ArthasForever2DB.facts.place"))


class CampTests(ReaderCase):
    # DATA-08b (11-17, at Three Corners: "there absolutely was a banker here but now tis a mailbox???")
    BANK = 'ArthasForever2DB.facts.place.bank.v'

    def test_at_a_trade_camp_every_sighting_is_kept(self):
        self.login("M.mapID = 1436; M.px, M.py = 0.5, 0.5; GetSubZoneText = function() return 'Three Corners' end")
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.settle()")
        b = self.BANK + '[1]'
        first = self.ev(f'{b}.at')
        self.assertEqual(self.ev(f'#{b}.seen'), 1)
        self.run_lua("M.server = M.server + 600; M.fire('BANKFRAME_OPENED'); M.settle()")
        self.assertGreaterEqual(self.ev(f'{b}.at'), first + 600)            # the last sighting moves
        self.assertEqual(self.ev(f'#{b}.seen'), 1)                          # one a half hour
        self.run_lua("M.server = M.server + 86400; M.fire('BANKFRAME_OPENED'); M.settle()")
        self.assertEqual(self.ev(f'#{b}.seen'), 2)
        self.assertEqual(self.ev(f'{b}.first'), first)
        self.assertEqual(self.ev(f'#{self.BANK}'), 1)

    def test_elsewhere_a_place_is_recorded_once(self):
        self.login("M.mapID = 1436; M.px, M.py = 0.5, 0.5; GetSubZoneText = function() return 'Sentinel Hill' end")
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.settle()")
        at = self.ev(f'{self.BANK}[1].at')
        self.run_lua("M.server = M.server + 86400; M.fire('BANKFRAME_OPENED'); M.settle()")
        self.assertEqual(self.ev(f'{self.BANK}[1].at'), at)
        self.assertIsNone(self.ev(f'{self.BANK}[1].seen'))


class VendorTests(ReaderCase):
    def test_a_vendor_with_lots_and_limited_stock(self):
        self.login("""
            M.items[3371] = {name = 'Empty Vial', sell = 1, class = 7}
            M.merchant = {{name = 'Empty Vial', price = 20, qty = 5, itemID = 3371},
                          {name = 'Linen Cloth', price = 50, qty = 1, avail = 3, itemID = 2589}}
            M.canRepair = true
        """)
        self.run_lua("M.fire('MERCHANT_SHOW'); M.settle()")
        v = self.fact('vendor', 295)
        self.assertEqual(self.ev(f"{v}.items['3371'].price"), 4)           # a unit, not the lot (Q-VEND-02)
        self.assertEqual(self.ev(f"{v}.items['3371'].lot"), 5)
        self.assertTrue(self.ev(f"{v}.items['2589'].limited"))
        self.assertTrue(self.ev(f'{v}.repair'))
        self.assertEqual(self.ev(f"{self.fact('sells', '3371')}[1]"), 295)

    def test_a_placed_vendor_is_never_recorded(self):
        self.login("M.npcName = 'Repair Bot'; M.merchant = {{name = 'Linen Cloth', price = 50, itemID = 2589}}")
        self.run_lua("M.fire('MERCHANT_SHOW'); M.settle()")
        self.assertIsNone(self.ev('ArthasForever2DB.facts.vendor'))


class TrainerTests(ReaderCase):
    def test_a_class_trainer_is_this_characters_training(self):
        self.login("""
            M.trainer = {{name = 'Rejuvenation', rank = 'Rank 3', category = 'available', cost = 1800, level = 16},
                         {name = 'Mark of the Wild', rank = 'Rank 3', category = 'unavailable', cost = 2200, level = 20}}
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.settle()")
        t = self.fact('training')
        self.assertEqual(self.ev(f'{t}.services[1].category'), 'available')
        self.assertEqual(self.ev(f'{t}.services[2].level'), 20)
        self.assertEqual(self.ev(f'{t}.npc'), 295)

    def test_the_whole_list_is_read_and_his_filters_put_back(self):
        # TRAIN-15 (11-19: "i just thought you could have read the trainer for what could be trained at what level and
        # for what price"): his window shows only what he can learn now
        self.login("""
            M.trainer = {{name = 'Flame Shock', category = 'available', cost = 1200, level = 18},
                         {name = 'Ghost Wolf', category = 'unavailable', cost = 1300, level = 20}}
            M.trainerFilters = {available = true, unavailable = false, used = false}
            local all = M.trainer
            GetNumTrainerServices = function()
                local n = 0
                for _, t in ipairs(all) do if M.trainerFilters[t.category] then n = n + 1 end end
                return n
            end
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.settle()")
        t = self.fact('training')
        self.assertEqual(self.ev(f'#{t}.services'), 2)
        self.assertEqual(self.ev(f'{t}.services[2].level'), 20)
        self.assertEqual(self.ev(f'{t}.services[2].cost'), 1300)
        self.assertFalse(self.ev('M.trainerFilters.unavailable'))                  # his window as he had it
        self.assertFalse(self.ev('M.trainerFilters.used'))
        self.assertTrue(self.ev('M.trainerFilters.available'))

    def test_a_list_that_reads_empty_with_the_filters_on_is_read_again(self):
        # TRAIN-15a (11-20: every mage trainer Sparkwright trained at read an empty list)
        self.login("""
            M.trainer = {{name = 'Frostbolt', category = 'available', cost = 900, level = 12},
                         {name = 'Arcane Explosion', category = 'unavailable', cost = 360000, level = 60}}
            M.trainerFilters = {available = true, unavailable = true, used = false}
            M.flips = 0
            local set = SetTrainerServiceTypeFilter
            SetTrainerServiceTypeFilter = function(kind, on) M.flips = M.flips + 1; M.emptyUntil = M.clock + 0.7; set(kind, on) end
            GetNumTrainerServices = function()
                if M.emptyUntil and M.clock < M.emptyUntil then return 0 end
                return #M.trainer
            end
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.settle()")
        t = self.fact('training')
        self.assertEqual(self.ev(f'#{t}.services'), 2)
        self.assertEqual(self.ev(f'{t}.services[2].level'), 60)
        self.assertFalse(self.ev('M.trainerFilters.used'))                            # put back
        r = self.fact('trainerReads')
        self.assertEqual(self.ev(f'#{r}'), 1)
        self.assertEqual(self.ev(f'{r}[1].shown'), 2)
        self.assertGreater(self.ev(f'{r}[1].tries'), 1)
        self.assertEqual(self.ev(f'{r}[1].kept'), 2)

    def test_a_short_read_with_the_window_closed_keeps_what_was_shown(self):
        # TRAIN-15a: closed before a later read: the list as shown is kept
        self.login("""
            M.trainer = {{name = 'Frostbolt', category = 'available', cost = 900, level = 12}}
            M.trainerFilters = {available = true, unavailable = false, used = false}
            local set = SetTrainerServiceTypeFilter
            SetTrainerServiceTypeFilter = function(kind, on) M.emptyUntil = M.clock + 60; set(kind, on) end
            GetNumTrainerServices = function()
                if M.emptyUntil and M.clock < M.emptyUntil then return 0 end
                return #M.trainer
            end
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(0.6); M.fire('TRAINER_CLOSED'); M.settle()")
        t = self.fact('training')
        self.assertEqual(self.ev(f'#{t}.services'), 1)
        self.assertEqual(self.ev(f'{t}.services[1].name'), 'Frostbolt')

    def test_a_profession_trainer_is_not(self):
        self.login("M.tradeskillTrainer = true; M.trainer = {{name = 'Bolt of Linen', category = 'available', cost = 50, level = 0}}")
        self.run_lua("M.fire('TRAINER_SHOW'); M.settle()")
        self.assertIsNone(self.ev('ArthasForever2DB.facts.training'))
        self.assertTrue(self.ev(f"{self.fact('trainer', 295)}.tradeskill"))

    def test_a_profession_trainer_that_shows_nothing_is_a_refusal_at_this_cap(self):
        # DATA-13a, 11-17: Georgio Bolero, "You'll need more training before I can share my knowledge with you"
        self.login("NS2.GuideData.trainers[295] = {'Tailoring', 9}; M.trainer = {}")
        self.run_lua("NS2.store:set('skills', '" + KEY + "', {Tailoring = {rank = 95, max = 150}})")
        self.run_lua("M.fire('TRAINER_SHOW'); M.settle()")
        r = self.fact('trainerRefused')
        self.assertEqual(self.ev(f'{r}[295].max'), 150)
        self.assertEqual(self.ev(f'{r}[295].prof'), 'Tailoring')
        self.assertIsNone(self.ev('ArthasForever2DB.facts.training'))          # never the class record
        # a list shown again: used again
        self.run_lua("M.fire('TRAINER_CLOSED'); M.trainer = {{name = 'Expert Tailor', category = 'available', cost = 4500, level = 20}}")
        self.run_lua("M.fire('TRAINER_SHOW'); M.settle()")
        self.assertIsNone(self.ev(f'{r}[295]'))


class CharacterTests(ReaderCase):
    def test_skills_without_skill_lines_come_from_professions_and_the_trade_skill_lines(self):
        # Q-OTHER-23: Forever has no GetNumSkillLines; GetProfessions has holes (Q-CRAFT-17)
        self.login("""
            GetNumSkillLines = nil; GetSkillLineInfo = nil
            GetProfessions = function() return 1, nil, 3 end
            local P = {[1] = {'Leatherworking', 'i', 112, 150}, [3] = {'First Aid', 'i', 60, 75}}
            GetProfessionInfo = function(i) local p = P[i]; return p[1], p[2], p[3], p[4] end
            C_TradeSkillUI = C_TradeSkillUI or {}
            C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line)
                if line == 40 then return {skillLevel = 115, maxSkillLevel = 115} end
                if line == 165 then return {skillLevel = 0, maxSkillLevel = 0} end
            end
        """)
        sk = self.fact('skills')
        self.assertEqual(self.ev(f"{sk}['Leatherworking'].rank"), 112)
        self.assertEqual(self.ev(f"{sk}['First Aid'].rank"), 60)
        self.assertEqual(self.ev(f"{sk}['Poisons'].rank"), 115)
        # an empty answer later (logout, Q-CRAFT-19) keeps what was read
        self.run_lua("GetProfessions = function() end; C_TradeSkillUI.GetProfessionInfoBySkillLineID = function() end")
        self.run_lua("NS2.Readers.skills()")
        self.assertEqual(self.ev(f"{sk}['Leatherworking'].rank"), 112)

    def test_every_shape_of_objective_text_is_read(self):
        # Q-ITEM-19 (11-16: Corwin's quests were read with no items, and the quest items went to the vendor)
        self.login('')
        parse = "NS2.Readers.parseObjective"
        cases = {
            'Goretusk Liver: 3/8': ['Goretusk Liver', 3, 8],
            '3/8 Goretusk Liver': ['Goretusk Liver', 3, 8],
            ' 4 / 5 Great Goretusk Snout': None,
            'Embossed Leather Cloak:': ['Embossed Leather Cloak', None, None],
        }
        for text, want in cases.items():
            got = self.ev(f"(function() local a, b, c = {parse}({text!r}); return a and {{a, b, c}} end)()")
            if want is None:
                continue
            self.assertEqual([got[1], got[2], got[3]], want, text)

    def test_quests_in_the_new_shape_and_from_the_leaderboard_when_objectives_are_empty(self):
        self.login("""
            C_QuestLog = {
                GetNumQuestLogEntries = function() return 2 end,
                GetInfo = function(i) return {questID = 90 + i, title = i == 1 and 'Redridge Goulash' or 'Moonglow Vest'} end,
                GetQuestObjectives = function(id)
                    if id == 91 then return {{type = 'item', text = '4/5 Great Goretusk Snout', numRequired = 5, numFulfilled = 4}} end
                    return {}
                end,
            }
            GetNumQuestLeaderBoards = function(i) return i == 2 and 1 or 0 end
            GetQuestLogLeaderBoard = function(j, i) return 'embossed leather cloak: 5/5', 'item' end
        """)
        q = f"{self.fact('quests')}.quests"
        self.assertEqual(self.ev(f'{q}[1].items[1].name'), 'Great Goretusk Snout')
        self.assertEqual(self.ev(f'{q}[1].items[1].need'), 5)
        self.assertEqual(self.ev(f'{q}[1].items[1].raw'), '4/5 Great Goretusk Snout')
        self.assertEqual(self.ev(f'{q}[2].from'), 'leaderboard')
        self.assertEqual(self.ev(f'{q}[2].items[1].need'), 5)

    def test_the_items_each_quest_uses_come_from_questies_database(self):
        # BAG-05a (11-17: "can we tell when the quest the quest item is attached to is NOT in our quest log?")
        self.login("""
            C_QuestLog = {
                GetNumQuestLogEntries = function() return 2 end,
                GetInfo = function(i) return {questID = i == 1 and 118 or 95161, title = i == 1 and 'The Price of Shoes' or 'Remember That I Love You'} end,
                GetQuestObjectives = function() return {} end,
            }
            local data = {[118] = {name = 'The Price of Shoes', sourceItemId = 1283, requiredSourceItems = {5000},
                objectives = {nil, nil, {{2589, 'Linen Cloth'}}}, startedBy = {nil, nil, {6000}}}}
            LibQuestieDB = {Quest = {Get = function(id, key) local q = data[id]; return q and q[key] end}}
        """)
        q = f"{self.fact('quests')}"
        for item in (1283, 5000, 2589, 6000):
            self.assertTrue(self.ev(f'{q}.quests[1].itemIds[{item}]'))
        self.assertIsNone(self.ev(f'{q}.quests[2].itemIds'))                   # Questie does not know it
        self.assertFalse(self.ev(f'{q}.itemsKnown'))                            # so no quest item is called unused

    def test_quests_skills_durability_and_ammo(self):
        self.login("""
            C_QuestLog = {
                GetNumQuestLogEntries = function() return 2 end,
                GetInfo = function(i) if i == 1 then return {isHeader = true, title = 'Westfall'} end
                    return {questID = 38, title = 'Westfall Stew'} end,
                GetQuestObjectives = function(id) return {{type = 'item', text = 'Goretusk Liver: 3/8', numRequired = 8},
                    {type = 'monster', text = 'Defias: 1/5'}} end,
            }
            local lines = {{'Professions', true}, {'Tailoring', false, false, 112, 0, 0, 150}, {'Lockpicking', false, false, 40, 0, 0, 80}}
            GetNumSkillLines = function() return #lines end
            GetSkillLineInfo = function(i) local l = lines[i]; return l[1], l[2], l[3], l[4], l[5], l[6], l[7] end
            M.equipped[5] = 1234; M.equipped[0] = 2512
            M.items[2512] = {name = 'Rough Arrow', sell = 0, class = 6}
            GetInventoryItemDurability = function(slot) if slot == 5 then return 30, 60 end end
            GetInventoryItemCount = function(unit, slot) if slot == 0 then return 350 end end
        """)
        q = f"{self.fact('quests')}.quests[1]"
        self.assertEqual(self.ev(f'{q}.title'), 'Westfall Stew')
        self.assertEqual(self.ev(f'#{q}.items'), 1)
        self.assertEqual(self.ev(f'{q}.items[1].name'), 'Goretusk Liver')
        self.assertEqual(self.ev(f'{q}.items[1].need'), 8)
        self.assertEqual(self.ev(f"{self.fact('skills')}['Tailoring'].max"), 150)
        self.assertIsNone(self.ev(f"{self.fact('skills')}['Professions']"))
        eq = self.fact('equipped')
        self.assertEqual(self.ev(f'{eq}[5].dur'), 30)
        self.assertEqual(self.ev(f'{eq}[0].count'), 350)


class CalendarTests(ReaderCase):
    """SKILL-08a, Q-OTHER-11 (11-22: "the fishing tournament is 2PM server time, do we have this in place in the code"):
    the realm clock's lead and the calendar's holidays, read at login."""
    CLIENT = """
        local U = NS2.U
        M.server = U.civil(2026, 11, 22) * 86400 + 18 * 3600            -- Sunday 18:00 on the server's clock
        C_DateAndTime = {GetCurrentCalendarTime = function()            -- the realm's: 7 hours behind
            local x = M.server - 7 * 3600
            local d = math.floor(x / 86400)
            return {year = 2026, month = 11, monthDay = 22 + d - U.civil(2026, 11, 22),
                hour = math.floor(x % 86400 / 3600), minute = math.floor(x % 3600 / 60)} end}
        local fish = {calendarType = 'HOLIDAY', title = 'Stranglethorn Fishing Extravaganza',
            startTime = {year = 2026, month = 11, monthDay = 22, hour = 14, minute = 0},
            endTime = {year = 2026, month = 11, monthDay = 22, hour = 16, minute = 0}}
        local faire = {calendarType = 'HOLIDAY', title = 'Darkmoon Faire: Elwynn Forest',
            startTime = {year = 2026, month = 11, monthDay = 20, hour = 0, minute = 1},
            endTime = {year = 2026, month = 11, monthDay = 26, hour = 23, minute = 59}}
        C_Calendar = {OpenCalendar = function() end,
            GetMonthInfo = function(mo) return {numDays = mo == 0 and 30 or 31} end,
            GetNumDayEvents = function(mo, day)
                if mo ~= 0 then return 0 end
                if day == 22 then return 2 end
                if day >= 20 and day <= 26 then return 1 end
                return 0 end,
            GetDayEvent = function(mo, day, i)
                if day == 22 and i == 1 then return fish end
                return faire end}
    """

    def test_the_realm_clock_and_its_holidays(self):
        self.login(self.CLIENT)
        self.run_lua("M.advance(8)")
        cal = self.fact('calendar', 'account')
        self.assertEqual(self.ev(cal + '.offset'), -7 * 3600)
        self.assertEqual(self.ev('#' + cal + '.events'), 2)                 # the Faire once, though listed each day
        self.assertEqual(self.ev(cal + '.events[2].title'), 'Stranglethorn Fishing Extravaganza')
        # 2 pm realm time is 9 pm on the server's clock
        self.assertEqual(self.ev(cal + '.events[2].start - NS2.U.civil(2026, 11, 22) * 86400'), 21 * 3600)

    def test_a_chat_line_15_minutes_before_for_the_fisherman_once(self):
        # SKILL-08: "a chat line 15 min before"; 2 pm realm time is 21:00 on the server's clock here
        self.login(self.CLIENT + f"M.server = NS2.U.civil(2026, 11, 22) * 86400 + 20 * 3600 + 40 * 60")   # 20:40
        self.run_lua(f"NS2.store:set('settings', 'account', {{fisherman = '{KEY}'}}); M.printed = {{}}")
        self.run_lua("M.advance(240)")                                       # 20:44: 16 min off, nothing yet
        said = lambda: self.ev("table.concat(M.printed, '|')")
        self.assertNotIn('fishing tournament', said())
        self.run_lua("M.advance(120)")                                       # 20:46: 14 min off
        self.assertIn('The fishing tournament starts in 14 min', said())
        self.run_lua("M.printed = {}; M.advance(300)")
        self.assertNotIn('fishing tournament', said())                      # once

    def test_with_only_the_game_clock(self):
        self.login(self.CLIENT + "C_DateAndTime = nil; C_Calendar = nil; GetGameTime = function() return 11, 0 end")
        self.run_lua("M.advance(8)")
        self.assertEqual(self.ev(self.fact('calendar', 'account') + '.offset'), -7 * 3600)


class BookTests(ReaderCase):
    """BAG-35, BAG-36 (11-19): which library books this character turned in; where their turn-in stands."""
    def test_turned_in_books_are_read_from_the_quest_flags(self):
        self.login("""
            C_QuestLog = C_QuestLog or {}
            C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 79092 end
        """)
        self.run_lua("M.advance(5)")
        self.assertTrue(self.ev(f"{self.fact('booksDone')}[79092]"))
        self.assertIsNone(self.ev(f"{self.fact('booksDone')}[78142]"))
        self.run_lua("C_QuestLog.IsQuestFlaggedCompleted = function(q) return q == 79092 or q == 78142 end;"
                     " M.fire('QUEST_TURNED_IN', 78142); M.advance(2)")
        self.assertTrue(self.ev(f"{self.fact('booksDone')}[78142]"))

    def test_talking_to_the_turn_in_records_where_he_stands(self):
        self.login()
        self.run_lua("M.npcName = 'Someone Else'; M.fire('QUEST_DETAIL')")
        self.assertIsNone(self.ev("ArthasForever2DB.facts.place and ArthasForever2DB.facts.place.books"))
        self.run_lua("M.npcName = 'Garion Wendell'; M.fire('QUEST_DETAIL')")
        self.assertIsNotNone(self.ev("ArthasForever2DB.facts.place.books"))


class WhereTests(ReaderCase):
    def test_a_capital_is_a_town(self):
        self.login('M.mapID = 1453')
        self.assertEqual(self.ev(f"{self.fact('where')}.town"), 'Stormwind City')
        self.assertTrue(self.ev(f"{self.fact('where')}.capital"))

    def test_near_a_mailbox_is_a_town_and_far_is_not(self):
        self.login('M.mapID = 1436; M.px, M.py = 0.5, 0.5')
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))
        self.run_lua("M.npcGUID = nil; GetSubZoneText = function() return 'Sentinel Hill' end; M.advance(0.01); M.fire('MAIL_SHOW'); M.settle()")
        self.run_lua("M.advance(2.1)")
        self.assertEqual(self.ev(f"{self.fact('where')}.town"), 'Sentinel Hill')
        self.run_lua("M.px = 0.6; M.advance(2.1)")                     # 1000 yd away (the mock's map is 10000 yd)
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))

    def test_on_a_flight_path_the_towns_flown_over_are_never_entered(self):
        # UI-45 (11-17: "when i am flying from flight path to flight path can you turn it like 'off' or on a standby ...
        # i pass too many towns and its constantly sending messages and recalculating")
        self.login('M.mapID = 1436; M.px, M.py = 0.5, 0.5')
        self.run_lua("M.npcGUID = nil; GetSubZoneText = function() return 'Sentinel Hill' end; M.advance(0.01); M.fire('MAIL_SHOW'); M.settle()")
        self.run_lua("M.px = 0.6; M.advance(2.1)")                         # away from Sentinel Hill
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))
        self.run_lua("UnitOnTaxi = function() return true end; M.px = 0.5; M.advance(2.1); M.fire('ZONE_CHANGED'); M.advance(1)")
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))            # flying over it: never entered
        self.assertEqual(self.ev("NS2.Arrow and NS2.Companion.FLYING"), 'On a flight: To do waits until you land')
        self.run_lua("UnitOnTaxi = function() return false end; M.fire('PLAYER_CONTROL_GAINED'); M.advance(1)")
        self.assertEqual(self.ev(f"{self.fact('where')}.town"), 'Sentinel Hill')   # landed: the town it is in

    # CITY-05 (11-18, Darkshire, its mailbox never opened by any of his characters: "we are in duskwood main town..
    # nothing relaly happened for us in duskwood"): the guide's mailboxes of his side make a town too
    GUIDE_BOXES = """
        NS2.GuideData = NS2.GuideData or {}
        NS2.GuideData.zones = {{'Duskwood', 1431}, {'Desolace', 1443}}
        NS2.GuideData.places = NS2.GuideData.places or {}
        NS2.GuideData.places.mailbox = {{1, 73.7, 46.1, 'A'}, {2, 24.8, 68.8, 'H'}}
        NS2.Pos.forgetGuide()
    """

    def test_the_guides_mailbox_makes_a_town_named_for_where_he_stood(self):
        self.login("M.mapID = 1431; M.px, M.py = 0.740, 0.470; GetSubZoneText = function() return 'Darkshire' end")
        self.run_lua(self.GUIDE_BOXES + "; M.advance(2.1)")
        self.assertEqual(self.ev(f"{self.fact('where')}.town"), 'Darkshire')
        self.run_lua("GetSubZoneText = function() return 'Scarlet Raven Tavern' end; M.px = 0.745; M.advance(2.1)")
        self.assertEqual(self.ev(f"{self.fact('where')}.town"), 'Darkshire')        # the name holds as he walks about
        self.run_lua("M.px = 0.80; M.advance(2.1)")                                  # 600 yd off
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))

    def test_the_other_sides_mailbox_makes_no_town(self):
        self.login("M.mapID = 1443; M.px, M.py = 0.248, 0.688")
        self.run_lua(self.GUIDE_BOXES + "; M.advance(2.1)")
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))

    def test_a_dungeon_is_never_a_town(self):
        self.login("M.mapID = 1453; IsInInstance = function() return true, 'party' end")
        self.assertIsNone(self.ev(f"{self.fact('where')}.town"))
        self.assertEqual(self.ev(f"{self.fact('where')}.instance"), 'party')


if __name__ == '__main__':
    unittest.main()
