"""The actions (step C): each row's press in the mock client, with the quirks that shape it (QUIRKS.md).
The mock (tests/wow_mock.lua) is extended here, before the addon loads: a cursor, splits, sales, bank
moves, mail that answers, a trainer that teaches, and a loot window."""
import unittest

from base import ROOT, ADDON

try:
    from lupa.lua51 import LuaRuntime
except ImportError:  # pragma: no cover
    LuaRuntime = None

MOCK = (ROOT / 'tests' / 'wow_mock.lua').as_posix()
KEY = 'Corwin Idlewood-Normal'
TIDWELL = 'Corwin Tidwell-Normal'

CLIENT = r"""
M.cursor = nil
M.deleted, M.used, M.splits, M.soldAt, M.equips, M.trained, M.takes, M.opened = {}, {}, {}, {}, {}, {}, {}, {}
M.sellAll, M.repairs, M.lootCalls, M.pending, M.hidden = 0, 0, {}, {}, {}
M.refuse, M.bindPopup = {}, {}
M.items[90201] = {name = 'Broken Fang', sell = 5, class = 15, q = 0}
M.items[90202] = {name = 'Ragged Hide', sell = 7, class = 15, q = 1}
M.items[90300] = {name = 'Battered Junkbox', sell = 1, class = 15}
M.items[3371] = {name = 'Empty Vial', sell = 1, class = 7}
M.items[5175] = {name = 'Earth Totem', sell = 0, class = 15}
function M.store(bag) if bag == -1 or bag >= 5 then return M.bank end return M.bags end
function M.get(bag, slot) local s = M.store(bag)[bag]; return s and s[slot] end
function M.put(bag, slot, v) local st = M.store(bag); st[bag] = st[bag] or {}; st[bag][slot] = v end
function M.soon(fn, s) C_Timer.After(s or 0.05, fn) end
function M.changed() M.soon(function() M.fire('BAG_UPDATE_DELAYED') end) end
function M.free(toBank)
    if toBank then
        for _, b in ipairs({6, 7}) do for s = 1, 24 do if not M.get(b, s) then return b, s end end end
    else
        for s = 1, 16 do if not M.get(0, s) then return 0, s end end
    end
end
function M.fill(n, id) for s = 1, 16 do if not M.bags[0][s] and n > 0 then M.bags[0][s] = {itemID = id or 2862, count = 1}; n = n - 1 end end end
-- The cursor: a pick-up, a split, a drop; an occupied slot refuses the drop (Q-BAG-11).
function CursorHasItem() return M.cursor ~= nil end
-- Q-ITEM-28a (11-22 trace): a piece that binds when worn waits on the cursor while the game's box asks; clearing the
-- cursor then hides the box and cancels the equip
function ClearCursor()
    if M.bindUp then M.bindUp = nil; M.bindCancelled = (M.bindCancelled or 0) + 1 end
    M.cursor = nil; M.picked = nil
end
function DeleteCursorItem()
    if M.cursor and not M.refuseDelete then
        local c = M.cursor
        M.put(c.bag, c.slot, nil); M.deleted[#M.deleted + 1] = c.itemID; M.cursor = nil; M.changed()
    end
end
C_Container.SplitContainerItem = function(bag, slot, n)
    local s = M.get(bag, slot)
    if not s or s.locked or M.cursor or n >= s.count then return end
    M.splits[#M.splits + 1] = {bag, slot, n, M.clock}
    M.cursor = {bag = bag, slot = slot, itemID = s.itemID, count = n, split = true}
end
C_Container.PickupContainerItem = function(bag, slot)
    local s, c = M.get(bag, slot), M.cursor
    if c then
        if s then
            -- a drop on a stack of the same item with room merges them (BANK-10d); anything else refuses (Q-BAG-11)
            local max = (M.items[s.itemID] and M.items[s.itemID].stack) or 20
            if s.itemID ~= c.itemID or s.count + c.count > max then return end
            local src = M.get(c.bag, c.slot)
            if c.split then src.count = src.count - c.count else M.put(c.bag, c.slot, nil) end
            s.count = s.count + c.count
            M.cursor = nil
            M.changed()
            return
        end
        local src = M.get(c.bag, c.slot)
        if c.split then src.count = src.count - c.count; M.put(bag, slot, {itemID = c.itemID, count = c.count})
        else M.put(c.bag, c.slot, nil); M.put(bag, slot, src) end
        M.cursor = nil
        M.changed()
        return
    end
    if s then M.cursor = {bag = bag, slot = slot, itemID = s.itemID, count = s.count} end
end
-- A use: a sale at a vendor, a move at the bank, else it is put on.
C_Container.UseContainerItem = function(bag, slot)
    local s = M.get(bag, slot)
    M.used[#M.used + 1] = {bag = bag, slot = slot, itemID = s and s.itemID, at = M.clock}
    if not s then return end
    if M.merchantOpen then
        if M.refuse[s.itemID] then M.soon(function() M.fire('UI_ERROR_MESSAGE', 50, "The merchant doesn't want that item.") end); return end
        M.put(bag, slot, nil); M.money = M.money + (M.items[s.itemID].sell or 0) * s.count
        M.sold[#M.sold + 1] = s.itemID; M.soldAt[#M.soldAt + 1] = M.clock; M.changed()
    elseif M.bankOpen then
        local tb, ts = M.free(not (bag == -1 or bag >= 5))
        if tb then M.put(bag, slot, nil); M.put(tb, ts, s); M.changed() end
    else
        M.equips[#M.equips + 1] = {bag, slot, s.itemID}
        if M.bindPopup[s.itemID] then M.soon(function() M.fire('EQUIP_BIND_CONFIRM', 16) end); return end
        M.put(bag, slot, nil); M.equipped[16] = s.itemID; M.soon(function() M.fire('PLAYER_EQUIPMENT_CHANGED', 16) end)
    end
end
function EquipItemByName(item, slot) M.equipByName = {item, slot} end
-- Q-ITEM-28: the piece on the cursor laid in a gear slot, as his hands do it
function EquipCursorItem(slot)
    local c = M.cursor
    if not c then return end
    M.cursor = nil
    M.equips[#M.equips + 1] = {c.bag, c.slot, c.itemID, slot}
    if M.bindPopup[c.itemID] then                                  -- the box at once; the piece stays on the cursor
        M.cursor, M.bindUp = c, {slot = slot, bag = c.bag, bagSlot = c.slot, itemID = c.itemID}
        M.fire('EQUIP_BIND_CONFIRM', slot)
        return
    end
    M.put(c.bag, c.slot, nil); M.equipped[slot] = c.itemID; M.soon(function() M.fire('PLAYER_EQUIPMENT_CHANGED', slot) end)
end
function EquipPendingItem(slot)
    M.pendingEquip = slot
    local b = M.bindUp
    if b then
        M.bindUp, M.cursor = nil, nil
        M.put(b.bag, b.bagSlot, nil); M.equipped[b.slot] = b.itemID
        M.soon(function() M.fire('PLAYER_EQUIPMENT_CHANGED', b.slot) end)
    end
end
function StaticPopup_Hide(which) M.hidden[#M.hidden + 1] = which end
-- The vendor.
MerchantFrame = CreateFrame('Frame', 'MerchantFrame')
C_MerchantFrame.SellAllJunkItems = function()
    M.sellAll = M.sellAll + 1
    for s = 1, 16 do
        local it = M.bags[0][s]
        if it and (M.items[it.itemID].q or 1) == 0 then M.bags[0][s] = nil; M.money = M.money + M.items[it.itemID].sell * it.count end
    end
    M.changed()
end
function BuyMerchantItem(i, qty)
    M.bought[#M.bought + 1] = {i, qty, M.clock}
    local m = M.merchant[i]
    if M.buyError then M.soon(function() M.fire('UI_ERROR_MESSAGE', 1, 'Internal Bag Error') end); return end
    M.money = M.money - m.price * qty / (m.qty or 1)
    M.give(m.itemID, qty)
    M.changed()
end
M.repairCost = 0
function GetRepairAllCost() return M.repairCost, true end
function RepairAllItems(guild) M.repairs = M.repairs + 1; M.repairGuild = guild; M.money = M.money - M.repairCost; M.repairCost = 0; M.soon(function() M.fire('UPDATE_INVENTORY_DURABILITY') end) end
-- The mailbox.
function ClickSendMailItemButton(i) if M.cursor then M.attached[i] = {M.cursor.bag, M.cursor.slot}; M.cursor = nil end end
function SetSendMailCOD(c) M.cod = c end
function ClearSendMail() M.attached = {} end
function SendMail(to, subject)
    local items, n = {}, 0
    for i, a in pairs(M.attached) do local s = M.get(a[1], a[2]); items[i] = {itemID = s.itemID, count = s.count}; M.put(a[1], a[2], nil); n = n + 1 end
    M.sent[#M.sent + 1] = {to = to, subject = subject, items = items, n = n, money = M.sendMoneySet, at = M.clock}
    M.money = M.money - (M.sendMoneySet or 0) - 30 * math.max(1, n)
    M.attached, M.sendMoneySet = {}, 0
    M.changed()
    if not M.mailSilent then M.soon(function() M.fire('MAIL_SEND_SUCCESS') end, 0.2) end
end
function GetInboxText(i) M.opened[#M.opened + 1] = i end
function CheckInbox() M.checked = (M.checked or 0) + 1 end
function AutoLootMailItem(i)
    local m = M.inbox[i]; if not m then return end
    M.takes[#M.takes + 1] = m.subject
    if m.stuck then M.soon(function() M.fire('UI_ERROR_MESSAGE', 1, "You can't carry any more of those items.") end); return end
    for _, it in ipairs(m.items or {}) do M.give(it[1], it[2]) end
    M.money = M.money + (m.money or 0)
    table.remove(M.inbox, i)
    M.changed(); M.soon(function() M.fire('MAIL_INBOX_UPDATE') end)
end
function TakeInboxMoney(i)
    local m = M.inbox[i]; if not m then return end
    M.takes[#M.takes + 1] = m.subject .. ' (gold)'
    M.money = M.money + (m.money or 0); m.money = 0
    if not (m.items and #m.items > 0) then table.remove(M.inbox, i) end
    M.soon(function() M.fire('MAIL_INBOX_UPDATE') end)
end
-- The trainer.
function BuyTrainerService(i)
    local t = M.trainer[i]
    M.trained[#M.trained + 1] = t.name
    M.money = M.money - t.cost
    table.remove(M.trainer, i)
    M.soon(function() M.fire('TRAINER_UPDATE') end)
end
-- The loot window.
M.loot = {}
LootFrame = CreateFrame('Frame', 'LootFrame')
M.focus = LootFrame
function GetMouseFoci() return {M.focus} end
function GetNumLootItems() return #M.loot end
function GetLootSlotType(i) local l = M.loot[i]; return l and not l.taken and (l.kind or 1) or 0 end
function GetLootSlotLink(i) local l = M.loot[i]; return l and not l.taken and l.itemID and M.link(l.itemID) or nil end
function LootSlotHasItem(i) local l = M.loot[i]; return l ~= nil and not l.taken end
function GetLootSlotInfo(i)
    local l = M.loot[i]; if not l or l.taken then return end
    local it = M.items[l.itemID] or {name = '10 Copper', q = 0}
    return 'tex', it.name, l.count or 1, nil, it.q or 1, l.locked or false, l.quest or false
end
function LootSlot(i)
    M.lootCalls[#M.lootCalls + 1] = i
    local l = M.loot[i]
    if l and not l.taken and M.free(false) then
        l.taken = true; M.give(l.itemID, l.count or 1); M.changed()
        M.soon(function() M.fire('LOOT_SLOT_CLEARED', i) end)
    end
end
M.lootClosed = 0
function CloseLoot() M.lootClosed = M.lootClosed + 1; M.loot = {}; M.fire('LOOT_CLOSED') end
"""

# Test rules: fates and wants named by the test (the real rules are taken out, so only these decide).
RULES = r"""
T = {fates = {}, wants = {}, sources = {}, popups = {}}
NS2.Rules.reset()
NS2.Popups, NS2.Gear = nil, nil
NS2.Rules.add{id = 'T-FATE', title = 'test fates', fate = function(ctx, st)
    local f = T.fates[st.item]
    if f then ctx:offer{fate = f.fate, value = f.value or ctx:vendorPrice(st.item) * st.count, to = f.to, why = f.why or 'test'} end
end}
NS2.Rules.add{id = 'T-WANT', title = 'test wants', wants = function(ctx)
    for _, w in ipairs(T.wants) do
        if (w.char or ctx.char) == ctx.char then
            local c = {}; for k, v in pairs(w) do c[k] = v end; c.char = ctx.char
            if w.keep then ctx:keep(c) else ctx:want(c) end
        end
    end
end, source = function(ctx, w)
    local s = T.sources[w.items[1]]
    if s then ctx:offer{kind = s.kind or 'vendor', npc = s.npc, cost = s.unit * w.unmet, count = w.unmet} end
end}
function T.row(kind, extra)
    NS2.Sched.buildNow()
    local steps = {}
    for _, s in ipairs(NS2.Errands.steps(NS2.plan, NS2.planView, '""" + KEY + r"""')) do
        if s.kind == kind then steps[#steps + 1] = s end
    end
    local row = {id = kind, kind = kind, title = kind, steps = steps, placeName = 'Tharynn'}
    for k, v in pairs(extra or {}) do row[k] = v end
    return row
end
function T.press(row) return table.concat({tostring((NS2.Act.press(row)))}, '') end
function T.said() return table.concat(M.printed, '\n') end
function T.tidwell() NS2.store:set('identity', '""" + TIDWELL + r"""', {name = 'Corwin Tidwell', level = 20, money = 0, class = 'MAGE'}) end
"""


@unittest.skipIf(LuaRuntime is None, 'lupa (Lua 5.1) is required')
class ActCase(unittest.TestCase):
    def setUp(self):
        self.lua = LuaRuntime(unpack_returned_tuples=True)
        self.lua.execute(f'M = dofile("{MOCK}")')
        self.lua.execute(CLIENT)
        self.lua.execute(f'NS2 = M.loadAddon("{ADDON.as_posix()}", "ArthasForever2")')
        self.lua.execute(RULES)

    def login(self, before=''):
        self.lua.execute(before)
        self.lua.execute("""
            M.fire('ADDON_LOADED', 'ArthasForever2'); M.fire('PLAYER_LOGIN'); M.fire('PLAYER_ENTERING_WORLD'); M.settle()
            M.printed = {}
        """)

    def run_lua(self, code):
        return self.lua.execute(code)

    def ev(self, expr):
        return self.lua.eval(expr)

    def said(self):
        return self.ev('T.said()')

    def vendor(self):
        self.run_lua("M.merchantOpen = true; MerchantFrame:Show(); M.fire('MERCHANT_SHOW'); M.advance(1)")

    def close_vendor(self):
        self.run_lua("M.merchantOpen = false; MerchantFrame:Hide(); M.fire('MERCHANT_CLOSED')")

    def mailbox(self):
        self.run_lua("M.npcGUID = nil; M.fire('MAIL_SHOW'); M.advance(1)")

    def bank(self):
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.settle()")


class VendorSellTests(ActCase):
    def junk(self, n, item=90202):
        self.login(f"for i = 1, {n} do M.bags[0][i] = {{itemID = {item}, count = i}} end; M.bags[0][16] = {{itemID = 6948, count = 1}}"
                   f"; T.fates['{item}'] = {{fate = 'vendor'}}")

    def test_one_press_sells_every_junk_stack_a_stack_at_a_time(self):
        self.junk(14)
        self.vendor()
        self.assertEqual(self.ev("T.press(T.row('vendor-sell'))"), 'acting')
        self.run_lua('M.settle(); M.settle()')
        self.assertEqual(self.ev('#M.sold'), 14)                         # SELL-13: not just 12 (Q-VEND-08)
        gaps = [self.ev(f'M.soldAt[{i + 1}] - M.soldAt[{i}]') for i in range(1, 14)]
        self.assertGreaterEqual(min(gaps), 0.25)                         # Q-VEND-07
        self.assertEqual(self.ev('M.bags[0][16].itemID'), 6948)          # the Hearthstone stays
        self.assertIn('Sold 14 stacks', self.said())

    def test_the_first_press_shows_the_list_and_the_next_sells(self):
        self.junk(3)
        self.run_lua("NS2.Popups = {show = function(kind, row) T.popups[#T.popups + 1] = kind end}")
        self.vendor()
        self.run_lua("T.r = T.row('vendor-sell')")
        self.assertEqual(self.ev('T.press(T.r)'), 'shown')
        self.assertEqual(self.ev('T.popups[1]'), 'vendor-sell')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.sold'), 0)
        self.assertEqual(self.ev('T.press(T.r)'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.sold'), 3)

    def test_leaving_the_vendor_shows_the_list_again_next_time(self):
        self.junk(1)
        self.run_lua("NS2.Popups = {show = function(kind) T.popups[#T.popups + 1] = kind end}")
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell'))")
        self.close_vendor()
        self.vendor()
        self.assertEqual(self.ev("T.press(T.row('vendor-sell'))"), 'shown')
        self.assertEqual(self.ev('#T.popups'), 2)

    def test_an_item_taken_out_in_the_list_is_not_sold(self):
        self.login("""
            M.bags[0][1] = {itemID = 90202, count = 2}; M.bags[0][2] = {itemID = 2835, count = 3}
            T.fates['90202'] = {fate = 'vendor'}; T.fates['2835'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("NS2.Visit.skip('sell', '90202', true); T.press(T.row('vendor-sell')); M.settle()")
        self.assertEqual(self.ev('#M.sold'), 1)
        self.assertEqual(self.ev('M.sold[1]'), 2835)
        self.assertEqual(self.ev('M.bags[0][1].itemID'), 90202)

    def test_an_item_ticked_into_his_bin_is_never_sold_even_before_the_plan_catches_up(self):
        # BAG-33, SELL-09a (11-18: "a box to keep them")
        self.login("""
            M.bags[0][1] = {itemID = 90202, count = 2}; M.bags[0][2] = {itemID = 2835, count = 3}
            T.fates['90202'] = {fate = 'vendor'}; T.fates['2835'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("NS2.Hold.set('90202', true); T.press(T.row('vendor-sell')); M.settle()")
        self.assertEqual(self.ev('#M.sold'), 1)
        self.assertEqual(self.ev('M.sold[1]'), 2835)

    def test_greys_go_through_the_games_sell_junk_when_every_grey_is_junk(self):
        self.login("""
            M.bags[0][1] = {itemID = 90201, count = 2}; M.bags[0][2] = {itemID = 90201, count = 1}
            M.bags[0][3] = {itemID = 90202, count = 4}
            T.fates['90201'] = {fate = 'vendor'}; T.fates['90202'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell')); M.settle()")
        self.assertEqual(self.ev('M.sellAll'), 1)                         # SELL-15, Q-VEND-09
        self.assertEqual(self.ev('#M.sold'), 1)                           # the white one by itself
        self.assertEqual(self.ev('M.sold[1]'), 90202)
        self.assertIsNone(self.ev('M.bags[0][1]'))
        # SELL-15a: the chat says the game's button went first, then the rest
        self.assertIn("Sold every grey at once with the game's Sell Junk (2 stacks), then 1 stack one by one", self.said())

    def test_one_grey_taken_out_keeps_sell_junk_from_running(self):
        self.login("""
            M.bags[0][1] = {itemID = 90201, count = 2}; M.bags[0][2] = {itemID = 2835, count = 1}
            M.items[2835].q = 0
            T.fates['90201'] = {fate = 'vendor'}; T.fates['2835'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("NS2.Visit.skip('sell', '2835', true); T.press(T.row('vendor-sell')); M.settle()")
        self.assertEqual(self.ev('M.sellAll'), 0)
        self.assertEqual(self.ev('M.sold[1]'), 90201)
        self.assertEqual(self.ev('M.bags[0][2].itemID'), 2835)
        self.assertIn('Sell Junk not used: ', self.said())                    # SELL-15a: and why
        self.assertIn('stays (you kept it this visit); the greys sell one by one.', self.said())

    def test_a_grey_the_plan_keeps_is_named_and_sell_junk_waits(self):
        self.login("""
            M.bags[0][1] = {itemID = 90201, count = 2}; M.bags[0][2] = {itemID = 2835, count = 1}
            M.items[2835].q = 0
            T.fates['90201'] = {fate = 'vendor'}; T.fates['2835'] = {fate = 'sell', why = 'Sells at the house'}
        """)
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell')); M.settle()")
        self.assertEqual(self.ev('M.sellAll'), 0)
        self.assertIn('stays (Sells at the house); the greys sell one by one.', self.said())

    def test_no_grey_says_nothing_of_sell_junk(self):
        self.junk(2)
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell')); M.settle()")
        self.assertNotIn('Sell Junk', self.said())

    def test_closing_the_vendor_stops_the_selling(self):
        self.junk(10)
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell')); M.advance(0.8)")
        sold = self.ev('#M.sold')
        self.assertGreater(sold, 0)
        self.assertLess(sold, 10)
        self.close_vendor()
        used = self.ev('#M.used')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.used'), used)                       # Q-VEND-06: no use with the vendor gone
        self.assertIn('the vendor closed', self.said())

    def test_a_refused_item_is_named_and_never_junk_again(self):
        self.login("""
            M.bags[0][1] = {itemID = 90202, count = 1}; M.bags[0][2] = {itemID = 90202, count = 2}
            M.refuse[90202] = true; T.fates['90202'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell')); M.settle(); M.settle()")
        self.assertIn('Ragged Hide: the vendor will not buy it', self.said())     # SELL-08
        self.assertTrue(self.ev("ArthasForever2DB.facts.item['90202'].v.refuse"))
        self.assertEqual(self.ev('#M.used'), 1)                                   # the second stack is left alone
        self.assertEqual(self.ev("NS2.Act.kinds['vendor-sell'] and 1"), 1)

    def test_a_stack_that_moved_is_not_sold(self):
        self.login("""
            M.bags[0][1] = {itemID = 90202, count = 2}; M.bags[0][2] = {itemID = 6948, count = 1}
            T.fates['90202'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("""
            T.r = T.row('vendor-sell')
            M.bags[0][1], M.bags[0][2] = M.bags[0][2], M.bags[0][1]        -- the bags sorted after the plan
            T.press(T.r); M.settle()
        """)
        self.assertEqual(self.ev('#M.used'), 0)                          # Q-BAG-07
        self.assertEqual(self.ev('M.bags[0][1].itemID'), 6948)

    def test_part_of_a_stack_is_split_off_before_the_sale(self):
        self.login("""
            M.bags[0][1] = {itemID = 90202, count = 10}
            T.wants = {{item = '90202', count = 6, where = 'bags', tier = 'must', keep = true}}
            T.fates['90202'] = {fate = 'vendor'}
        """)
        self.vendor()
        self.run_lua("T.press(T.row('vendor-sell')); M.settle()")
        self.assertEqual(self.ev('M.splits[1][3]'), 4)
        self.assertEqual(self.ev('M.bags[0][1].count'), 6)              # the quest's 6 stay (BAG-05)
        self.assertEqual(self.ev('#M.sold'), 1)

    def test_the_button_counts_the_sale_as_it_goes(self):
        self.junk(6)
        self.vendor()
        self.run_lua("T.r = T.row('vendor-sell'); T.press(T.r); M.advance(0.4)")
        text, state = self.ev('NS2.Act.label(T.r)')
        self.assertEqual(state, 'busy')
        self.assertTrue(text.startswith('Selling '), text)

    def test_away_from_a_vendor_nothing_is_sold(self):
        self.junk(2)
        self.assertEqual(self.ev("T.press(T.row('vendor-sell'))"), 'away')
        self.assertEqual(self.ev('#M.used'), 0)


class VendorBuyTests(ActCase):
    def test_the_button_counts_the_buys_left_at_this_vendor(self):
        # UI-49 (11-19: "put the number we are going to buy on the button and as we buy them 1 at a time decrease")
        self.login()
        self.run_lua("""
            T.a = {id = 'a', kind = 'vendor-buy', title = 'Buy 1 Shortsword', stop = 'vendor:1'}
            T.b = {id = 'b', kind = 'vendor-buy', title = 'Buy 1 Dirk', stop = 'vendor:1'}
            T.c = {id = 'c', kind = 'vendor-buy', title = 'Buy 2 Simple Wood', stop = 'vendor:2'}
            NS2.errands = {rows = {T.a, T.b, T.c}}
        """)
        self.assertEqual(self.ev('(NS2.Act.label(T.a))'), 'Buy all 2 here: 1 Shortsword, 1 Dirk')   # "3. yes": one press
        self.assertEqual(self.ev('(NS2.Act.label(T.c))'), 'Buy 2 Simple Wood')
        self.run_lua("NS2.errands = {rows = {T.b, T.c}}")
        self.assertEqual(self.ev('(NS2.Act.label(T.b))'), 'Buy 1 Dirk')

    def test_one_press_buys_every_buy_listed_at_this_vendor(self):
        # UI-49 ("3. yes"): one press, all of them
        self.login("""
            M.merchant = {{name = 'Shortsword', price = 49, qty = 1, itemID = 2131, stack = 1},
                          {name = 'Dirk', price = 52, qty = 1, itemID = 2139, stack = 1}}
        """)
        self.vendor()
        self.run_lua("""
            T.a = {id = 'a', kind = 'vendor-buy', title = 'Buy 1 Shortsword', stop = 'vendor:295', steps = {{item = '2131', count = 1, npc = 295}}}
            T.b = {id = 'b', kind = 'vendor-buy', title = 'Buy 1 Dirk', stop = 'vendor:295', steps = {{item = '2139', count = 1, npc = 295}}}
            NS2.errands = {rows = {T.a, T.b}}
            M.bought = {}
            NS2.Act.press(T.a)
            for _ = 1, 10 do M.advance(0.5) end
        """)
        self.assertEqual(self.ev('#M.bought'), 2)

    def test_supplies_buy_themselves_when_the_vendor_opens(self):
        self.login("""
            M.merchant = {{name = 'Refreshing Spring Water', price = 25, qty = 5, itemID = 159, stack = 10}}
            T.wants = {{item = '159', count = 20, tier = 'fight'}}
            T.sources['159'] = {npc = 295, unit = 5}
        """)
        self.vendor()
        self.run_lua('M.settle(); M.settle()')
        self.assertEqual(self.ev('#M.bought'), 2)                        # FIGHT-13: no press
        self.assertEqual(self.ev('M.bought[1][2]'), 10)                  # at most what one purchase takes (Q-VEND-03)
        self.assertGreaterEqual(self.ev('M.bought[2][3] - M.bought[1][3]'), 0.5)
        self.assertEqual(self.ev('M.bags[0][1].count'), 20)
        self.assertIn('Bought 20 Refreshing Spring Water', self.said())

    def test_a_top_off_buys_itself_at_its_seller(self):
        # FIGHT-12b (11-18: "Trip at half, top off free"): last on the money list and never a trip, yet bought when its
        # seller's window is open anyway
        self.login("""
            M.merchant = {{name = 'Refreshing Spring Water', price = 25, qty = 5, itemID = 159, stack = 10}}
            T.wants = {{item = '159', count = 10, tier = 'ahead', topOff = true, only = {}, mail = false}}
            T.sources['159'] = {npc = 295, unit = 5}
        """)
        self.vendor()
        self.run_lua('M.settle(); M.settle()')
        self.assertEqual(self.ev('M.bags[0][1].count'), 10)

    def test_the_vendor_buys_only_what_the_bags_can_take(self):
        # BAG-31a (11-17, Bumblewit at 1 free slot: "it told me to buy course thread and it just went off on its own"):
        # 1 slot free takes one stack of 10; the rest waits, said once, no refusals
        self.login("""
            M.items[159] = {name = 'Refreshing Spring Water', sell = 1, class = 0, stack = 10}
            for slot = 2, 16 do M.bags[0][slot] = {itemID = 6948, count = 1} end
            M.merchant = {{name = 'Refreshing Spring Water', price = 25, qty = 5, itemID = 159, stack = 10}}
            T.wants = {{item = '159', count = 20, tier = 'fight'}}
            T.sources['159'] = {npc = 295, unit = 5}
        """)
        self.vendor()
        for _ in range(4):
            self.run_lua('M.settle(); M.advance(1)')
        total = self.ev("(function() local n = 0 for _, b in ipairs(M.bought) do n = n + b[2] end return n end)()")
        self.assertEqual(total, 10)
        self.assertNotIn('the vendor refused', self.said())
        self.assertIn('Your bags are full: the rest of the buying here waits for room', self.said())

    def test_a_plan_blind_to_what_it_bought_never_empties_the_purse(self):
        # FIGHT-13a (11-16: a stack of 20 Bright Baubles bought three times over and the rest of the gold on a
        # fourth: "now i'm broke")
        self.login("""
            M.items[6532] = {name = 'Bright Baubles', sell = 62, class = 0, stack = 20}
            M.merchant = {{name = 'Bright Baubles', price = 250, qty = 1, itemID = 6532, stack = 20}}
            T.wants = {{item = '6532', count = 20, tier = 'fight'}}
            T.sources['6532'] = {npc = 295, unit = 250}
        """)
        self.run_lua("""
            NS2.Rules.add{id = 'T-BLIND', title = 'keeps every one', wants = function(ctx)
                local n = ctx:held('6532')
                if n > 0 then ctx:keep{item = '6532', count = n, where = 'bags', tier = 'must'} end
            end}
            NS2.Sched.dirty()
        """)
        self.vendor()
        for _ in range(6):
            self.run_lua('M.settle(); M.advance(1)')
        total = self.ev("(function() local n = 0 for _, b in ipairs(M.bought) do n = n + b[2] end return n end)()")
        self.assertEqual(total, 20)

    def test_a_planned_count_that_grows_buys_only_the_rest(self):
        # FIGHT-13a (11-17: 10 Mild Spices, then 25, then 10, each plan asking afresh)
        self.login("""
            M.items[6532] = {name = 'Bright Baubles', sell = 62, class = 0, stack = 20}
            M.merchant = {{name = 'Bright Baubles', price = 250, qty = 1, itemID = 6532, stack = 20}}
            T.wants = {{item = '6532', count = 10, tier = 'fight'}}
            T.sources['6532'] = {npc = 295, unit = 250}
        """)
        self.run_lua("""
            NS2.Rules.add{id = 'T-BLIND', title = 'keeps every one', wants = function(ctx)
                local n = ctx:held('6532')
                if n > 0 then ctx:keep{item = '6532', count = n, where = 'bags', tier = 'must'} end
            end}
            NS2.Sched.dirty()
        """)
        self.vendor()
        self.run_lua('M.settle(); M.advance(1)')
        self.run_lua('T.wants[1].count = 25; NS2.Sched.dirty()')
        for _ in range(6):
            self.run_lua('M.settle(); M.advance(1)')
        total = self.ev("(function() local n = 0 for _, b in ipairs(M.bought) do n = n + b[2] end return n end)()")
        self.assertEqual(total, 25)                                     # 10, then the 15 left: never 35

    def test_a_buy_in_lots_buys_whole_lots(self):
        self.login("""
            M.merchant = {{name = 'Empty Vial', price = 20, qty = 5, itemID = 3371, stack = 20}}
            T.wants = {{item = '3371', count = 7, tier = 'prof'}}
            T.sources['3371'] = {npc = 295, unit = 4}
        """)
        self.vendor()
        self.assertEqual(self.ev('#M.bought'), 0)                         # not a supply: it waits for a press
        self.run_lua("T.press(T.row('vendor-buy')); M.settle()")
        self.assertEqual(self.ev('M.bought[1][2]'), 10)                  # Q-VEND-02: 2 lots of 5
        self.assertEqual(self.ev('#M.bought'), 1)

    def test_a_refused_purchase_stops_buying_itself(self):
        self.login("""
            M.merchant = {{name = 'Refreshing Spring Water', price = 25, qty = 5, itemID = 159, stack = 10}}
            T.wants = {{item = '159', count = 20, tier = 'fight'}}
            T.sources['159'] = {npc = 295, unit = 5}
            M.buyError = true
        """)
        self.vendor()
        self.run_lua('M.settle(); M.settle()')
        self.assertEqual(self.ev('#M.bought'), 1)                         # Q-VEND-03
        self.assertIn('the vendor refused', self.said())

    def test_a_vendor_dearer_than_planned_does_not_buy_the_supplies(self):
        self.login("""
            M.npcGUID = 'Creature-0-1-2-3-400-4'
            M.merchant = {{name = 'Refreshing Spring Water', price = 50, qty = 5, itemID = 159, stack = 10}}
            T.wants = {{item = '159', count = 20, tier = 'fight'}}
            T.sources['159'] = {npc = 295, unit = 5}
        """)
        self.vendor()
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.bought'), 0)

    def test_repairs_run_when_a_repairer_opens(self):
        self.login('M.canRepair = true; M.repairCost = 1234')
        self.vendor()
        self.assertEqual(self.ev('M.repairs'), 1)                         # FIGHT-38, Q-VEND-12
        self.assertIsNone(self.ev('M.repairGuild'))                       # never the guild's gold
        self.assertIn('Repaired your gear for 12s 34c', self.said())

    def test_what_a_repair_left_damaged_goes_in_the_trace(self):
        # FIGHT-37a (11-23, Idlewood: "just repaired and its stuck on repair", his gloves read 29 of 30 after)
        self.login('M.canRepair = true; M.repairCost = 30; '
                   'GetInventoryItemDurability = function(slot) if slot == 10 then return 29, 30 end if slot == 5 then return 70, 70 end end')
        self.vendor()
        self.run_lua('M.advance(1.5); M.settle()')
        trace = self.ev("(function() local o = {} for _, e in ipairs(NS2.Craft.trace or {}) do o[#o + 1] = tostring(e.ev) .. ': ' .. tostring(e.d) end return table.concat(o, ' | ') end)()")
        self.assertIn('After repair: still under full: slot 10 29/30; the repair cost now 0c', trace)

    def test_the_games_no_greys_the_row_in_place_until_it_changes(self):
        # UI-08d (11-23, the whole-process review: "Nothing to repair" and the like stayed the big button press after
        # press; UI-08: "a row whose press can do nothing now counts as greyed")
        self.login('M.canRepair = true; M.repairCost = 0')
        self.vendor()
        row = "{id = 'vendor:5|repair', kind = 'repair', title = 'Repair', steps = {{kind = 'repair', rule = 'FIGHT-37'}}}"
        self.run_lua(f"T.r = {row}")
        self.assertEqual(self.ev('(NS2.Act.press(T.r))'), 'nothing')
        self.assertEqual(self.ev('NS2.Act.refusal(T.r)'), 'Nothing to repair')
        self.assertEqual(self.ev("NS2.Act.visit.refused['vendor:5|repair'].why"), 'Nothing to repair')   # kept in the visit
        # the row's own steps change: asked again
        self.run_lua("T.r.steps[1].count = 2")
        self.assertIsNone(self.ev('NS2.Act.refusal(T.r)'))
        # an instruction is no "no"
        self.run_lua("T.s = {id = 'x|stone', kind = 'stone', title = 'Use a stone', steps = {{kind = 'stone'}}}")
        self.run_lua("NS2.Act.noteAnswer(T.s, 'skip', 'Close the vendor first: using the stone now would not put it on')")
        self.assertIsNone(self.ev('NS2.Act.refusal(T.s)'))
        # an answer about gold asks again once more gold comes
        self.run_lua("NS2.Act.refuse(T.s, 'Not enough gold to learn anything here yet.')")
        self.assertIsNotNone(self.ev('NS2.Act.refusal(T.s)'))
        self.run_lua("M.money = M.money + 100")
        self.assertIsNone(self.ev('NS2.Act.refusal(T.s)'))

    def test_a_refusal_outlives_a_bag_sort(self):
        # UI-08d (11-24, his Raider's Belt: the bags sorted as the bank closed moved it to another slot, the refusal was
        # lost, and the arrow led him back to the bank for it five times)
        self.login()
        self.run_lua("T.r = {id = 'bank|put', kind = 'bank-put', title = 'Bank 1 stack', steps = {{kind = 'bank-put', "
                     "stack = 'Me|bags|0|4', item = '9788:12759', count = 1, to = 'bank'}}}")
        self.run_lua("NS2.Act.refuse(T.r, 'back and forth')")
        self.run_lua("T.r.steps[1].stack = 'Me|bags|2|7'")                      # the same belt, sorted to another slot
        self.assertEqual(self.ev('NS2.Act.refusal(T.r)'), 'back and forth')
        self.run_lua("T.r.steps[1].count = 2")                                  # a different move: asked again
        self.assertIsNone(self.ev('NS2.Act.refusal(T.r)'))

    def test_a_buy_the_vendor_he_stands_at_does_not_sell_is_its_no(self):
        # UI-08d: at the planned vendor, "Go to <that vendor>" was the answer while he stood there
        self.login()
        self.run_lua("M.npcGUID = 'Creature-0-0-0-0-295-0'")
        self.vendor()
        npc = self.ev("NS2.Act.npcId('merchant')")
        row = (f"{{id = 'vendor:{npc}|vendor-buy:159', kind = 'vendor-buy', title = 'Buy 20 Refreshing Spring Water', stop = 'vendor:{npc}', "
               f"steps = {{{{kind = 'vendor-buy', item = '159', count = 20, cost = 500, npc = {npc}}}}}}}")
        self.run_lua(f"T.r = {row}")
        code = self.ev('(NS2.Act.press(T.r))')
        self.assertEqual(code, 'nothing')
        self.assertIn('does not sell it now', self.ev('NS2.Act.refusal(T.r)'))

    def test_no_repair_the_purse_cannot_pay(self):
        self.login('M.canRepair = true; M.repairCost = 90000')
        self.vendor()
        self.assertEqual(self.ev('M.repairs'), 0)
        self.assertIn('not repaired', self.said())


class BankTests(ActCase):
    def take_list(self, bank, wants):
        self.login(f"M.bank[6] = {bank}; T.wants = {wants}")
        self.bank()

    def test_one_press_takes_the_whole_list_a_stack_at_a_time(self):
        self.take_list("{[1] = {itemID = 2589, count = 20}, [2] = {itemID = 2770, count = 8}, [3] = {itemID = 2840, count = 5}}",
                       "{{item = '2589', count = 20, where = 'bags', keep = true}, {item = '2770', count = 8, where = 'bags', keep = true},"
                       " {item = '2840', count = 5, where = 'bags', keep = true}}")
        self.assertEqual(self.ev("T.press(T.row('bank-take'))"), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.used'), 3)                           # BANK-10
        for i in (1, 2):                                                   # Q-BANK-06: each after the last landed
            self.assertGreaterEqual(self.ev(f'M.used[{i + 1}].at - M.used[{i}].at'), 0.35)
        self.assertEqual(self.ev('NS2.Act.count("2770")'), 8)
        self.assertIn('Took 3 stacks from the bank', self.said())

    def test_part_of_a_bank_stack_is_split_to_the_need(self):
        self.take_list("{[1] = {itemID = 2589, count = 20}}", "{{item = '2589', count = 5, where = 'bags', keep = true}}")
        self.run_lua("T.press(T.row('bank-take')); M.settle()")
        self.assertEqual(self.ev('NS2.Act.count("2589")'), 5)            # Q-BANK-05
        self.assertEqual(self.ev('M.bank[6][1].count'), 15)
        self.assertEqual(self.ev('M.splits[1][2]'), 1)
        self.assertEqual(self.ev('M.bags[0][16].count'), 5)              # the last free slot (Q-BAG-10)

    def test_a_take_lands_on_the_stack_already_in_the_bags(self):
        # BANK-10d (11-22, his partner's bags: 18 Refreshing Spring Water in 8 stacks of 2: "water stacks to 20 ... or just
        # pull out in bigger stacks"): part of a bank stack, and a whole small one, go onto the stack in the bags
        self.login("M.bags[0][3] = {itemID = 2589, count = 4}; M.bank[6] = {[1] = {itemID = 2589, count = 20}}"
                   "; T.wants = {{item = '2589', count = 9, where = 'bags', keep = true}}")
        self.bank()
        self.run_lua("T.press(T.row('bank-take')); M.settle()")
        self.assertEqual(self.ev('M.bags[0][3].count'), 9)
        self.assertIsNone(self.ev('M.bags[0][16]'))                       # no new slot
        self.assertEqual(self.ev('M.bank[6][1].count'), 15)

    def test_a_whole_small_bank_stack_is_laid_on_the_stack_in_the_bags(self):
        # BANK-10d: two in the bank, four in the bags: one stack of six, not two stacks
        self.login("M.bags[0][3] = {itemID = 2589, count = 4}; M.bank[6] = {[1] = {itemID = 2589, count = 2}}"
                   "; T.wants = {{item = '2589', count = 6, where = 'bags', keep = true}}")
        self.bank()
        self.run_lua("T.press(T.row('bank-take')); M.settle()")
        self.assertEqual(self.ev('M.bags[0][3].count'), 6)
        self.assertIsNone(self.ev('M.bank[6][1]'))
        self.assertEqual(self.ev('#M.used'), 0)                           # picked up and laid on it, not used across

    def test_a_stack_too_full_to_take_it_still_gets_a_free_slot(self):
        # BANK-10d: 18 in the bags of 20 and 5 to take: a free slot, as before
        self.login("M.bags[0][3] = {itemID = 2589, count = 18}; M.bank[6] = {[1] = {itemID = 2589, count = 20}}"
                   "; T.wants = {{item = '2589', count = 23, where = 'bags', keep = true}}")
        self.bank()
        self.run_lua("T.press(T.row('bank-take')); M.settle()")
        self.assertEqual(self.ev('M.bags[0][3].count'), 18)
        self.assertEqual(self.ev('M.bags[0][16].count'), 5)

    def test_closing_the_bank_stops_the_takes(self):
        self.take_list("{[1] = {itemID = 2589, count = 20}, [2] = {itemID = 2770, count = 8}, [3] = {itemID = 2840, count = 5}}",
                       "{{item = '2589', count = 20, where = 'bags', keep = true}, {item = '2770', count = 8, where = 'bags', keep = true},"
                       " {item = '2840', count = 5, where = 'bags', keep = true}}")
        self.run_lua("T.press(T.row('bank-take')); M.advance(0.1)")
        self.run_lua("M.bankOpen = false; M.fire('BANKFRAME_CLOSED')")
        used = self.ev('#M.used')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.used'), used)                       # Q-BANK-04
        self.assertIsNone(self.ev('NS2.Act.cur'))

    def test_full_bags_stop_the_takes_and_say_what_is_left(self):
        self.login("M.fill(16); M.bank[6] = {[1] = {itemID = 2589, count = 20}}"
                   "; T.wants = {{item = '2589', count = 20, where = 'bags', keep = true}}")
        self.bank()
        self.run_lua("T.press(T.row('bank-take')); M.settle()")
        self.assertEqual(self.ev('#M.used'), 0)
        self.assertIn('Bags full: 1 thing left in the bank', self.said())   # BANK-14

    def test_the_put_away_moves_whole_stacks_and_splits_a_part(self):
        self.login("""
            M.bags[0][1] = {itemID = 2770, count = 8}; M.bags[0][2] = {itemID = 2589, count = 20}
            T.wants = {{item = '2770', count = 8, where = 'bank', keep = true}, {item = '2589', count = 5, where = 'bank', keep = true}}
        """)
        self.bank()
        self.assertEqual(self.ev("T.press(T.row('bank-put'))"), 'acting')
        self.run_lua('M.settle()')
        self.assertIsNone(self.ev('M.bags[0][1]'))                        # the whole stack went in
        self.assertEqual(self.ev('M.bags[0][2].count'), 15)              # 5 split off into the bank
        self.assertEqual(self.ev('M.bank[6][1].itemID'), 2770)
        self.assertEqual(self.ev('M.bank[6][2].count'), 5)

    def test_nothing_goes_in_and_out_of_the_bank_a_third_time(self):
        self.login("M.bank[6] = {[1] = {itemID = 4471, count = 1}}; M.items[4471] = {name = 'Flint and Tinder', sell = 1, class = 15}"
                   "; T.wants = {{item = '4471', count = 1, where = 'bags', keep = true}}")
        self.bank()
        self.run_lua("T.press(T.row('bank-take')); M.settle()")                 # out for the campfires (CAMP-10)
        self.run_lua("T.wants = {{item = '4471', count = 1, where = 'bank', keep = true}}; M.settle()")
        self.run_lua("T.press(T.row('bank-put')); M.settle()")                  # back in: one turn is fine
        self.assertEqual(self.ev('M.bank[6][1].itemID'), 4471)
        self.run_lua("T.wants = {{item = '4471', count = 1, where = 'bags', keep = true}}; M.settle()")
        self.run_lua("T.press(T.row('bank-take')); M.settle()")                 # BANK-12: not a third time
        self.assertEqual(self.ev('M.bank[6][1].itemID'), 4471)
        self.assertIn('went in and out of the bank already', self.said())

    def test_a_full_bank_greys_the_put_away(self):
        self.login("""
            for _, b in ipairs({6, 7}) do M.bank[b] = {}; for s = 1, 24 do M.bank[b][s] = {itemID = 2835, count = 1} end end
            M.bags[0][1] = {itemID = 2770, count = 8}
            T.wants = {{item = '2770', count = 8, where = 'bank', keep = true}}
        """)
        self.bank()
        self.run_lua("T.r = T.row('bank-put'); T.press(T.r); M.settle()")
        self.assertIn('The bank is full: 1 thing cannot go in', self.said())   # BANK-17
        _, state = self.ev('NS2.Act.label(T.r)')
        self.assertEqual(state, 'grey')
        # BANK-17a (11-25: "now i just want to put stuff in the bank but it doesn't know the bank got bigger"): room made
        # at the bank (a bank bag swapped in by hand) offers it again at once
        self.run_lua("M.bank[7][24] = nil")
        _, state = self.ev('NS2.Act.label(T.r)')
        self.assertEqual(state, 'ready')
        self.run_lua("T.press(T.r); M.settle()")
        self.assertEqual(self.ev('M.bank[7][24].itemID'), 2770)

    def test_the_tab_banks_bags_are_read_from_each_tabs_own_slot(self):
        # BANK-18c (11-25: "it wouldn't auto manage and equip the bigger bank bags so i had to manually do it"): Forever's
        # bank comes as tabs; the bag in each tab's equipment slot is read as Bagnon reads it, an empty tab is an empty slot
        self.login("""
            M.bankSlots = 3
            C_Container.ContainerIDToInventoryID = function(b) return 100 + b end
            GetInventoryItemID = function(unit, inv) if inv == 107 then return 4245 end end
            local size = C_Container.GetContainerNumSlots
            C_Container.GetContainerNumSlots = function(b) if b == 8 then return 0 end return size(b) end
        """)
        self.bank()
        self.run_lua('M.settle()')
        b = "NS2.store:get('bank', NS2.Game.charKey())"
        self.assertEqual(self.ev(b + "[7].bag"), '4245')
        self.assertIsNone(self.ev(b + "[6].bag"))                                  # the first tab holds no bag
        self.assertEqual(self.ev(b + ".slots.emptyTabs[1]"), 8)
        self.assertTrue(self.ev(b + ".slots.tabs"))


class MailCollectTests(ActCase):
    def test_one_press_collects_every_mail_last_first_and_never_cod(self):
        self.login("""
            M.inbox = {{sender = 'Corwin Tidwell', subject = 'Linen', items = {{2589, 20}}},
                       {sender = 'Stranger', subject = 'Pay me', cod = 500, items = {{2770, 5}}},
                       {sender = 'Bob', subject = 'Coins', money = 500}}
        """)
        self.mailbox()
        self.assertEqual(self.ev("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}})"), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.takes[1]'), 'Coins (gold)')         # MAIL-16: the last first
        self.assertEqual(self.ev('M.takes[2]'), 'Linen')
        self.assertEqual(self.ev('#M.takes'), 2)
        self.assertEqual(self.ev('M.inbox[1].subject'), 'Pay me')       # Q-MAIL-09
        self.assertEqual(self.ev('M.opened[1]'), 3)                      # opened before it was taken (Q-MAIL-11)
        self.assertEqual(self.ev('M.checked'), 1)
        self.assertIn('Collected 2 mails', self.said())

    def test_the_games_open_all_takes_the_mail_and_each_mail_is_booked(self):
        # MAIL-16a (11-20: "i happened to hit the 'Open All' button at the mailbox and it was super super fast.. why
        # aren't we just using that same button"): the game's button takes it; the invoice and the arrivals are booked
        self.login("""
            M.inbox = {{sender = 'Corwin Tidwell', subject = 'Linen', items = {{2589, 20}}},
                       {sender = 'Stranger', subject = 'Pay me', cod = 500, items = {{2770, 5}}},
                       {sender = 'Alliance Auction House', subject = 'Auction successful', money = 900,
                         invoice = {type = 'seller', name = 'Copper Modulator', buyout = 1000, deposit = 20, fee = 50, count = 1}}}
            OpenAllMail = {shown = true, enabled = true, clicks = 0}
            function OpenAllMail:IsVisible() return self.shown end
            function OpenAllMail:IsEnabled() return self.enabled end
            function OpenAllMail:Click()
                self.clicks = self.clicks + 1
                self.enabled = false
                for i = #M.inbox, 1, -1 do
                    local m = M.inbox[i]
                    if (m.cod or 0) == 0 then AutoLootMailItem(i) end
                end
                M.soon(function() OpenAllMail.enabled = true; M.fire('MAIL_INBOX_UPDATE') end, 0.5)
            end
        """)
        self.run_lua(f"NS2.store:set('transit', '{KEY}', {{{{item = '2589', count = 20, from = '{TIDWELL}', how = 'mail', at = M.server}}}})")
        self.mailbox()
        self.assertEqual(self.ev("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}})"), 'acting')
        self.run_lua('M.settle(); M.settle()')
        self.assertEqual(self.ev('OpenAllMail.clicks'), 1)
        self.assertEqual(self.ev('#M.takes'), 2)                                   # the COD mail is never taken
        self.assertEqual(self.ev('M.inbox[1].subject'), 'Pay me')
        self.assertIn('Collected 2 mails', self.said())
        self.assertEqual(self.ev(f"#ArthasForever2DB.facts.transit['{KEY}'].v"), 0)  # MAIL-27
        self.assertEqual(self.ev("(function() for _, e in ipairs(ArthasForever2DB.logs.ledger.items) do "
                                 "if e.ev == 'sold' then return e.name end end end)()"), 'Copper Modulator')  # MAIL-18

    def test_without_the_games_button_one_by_one_as_before(self):
        self.login("M.inbox = {{sender = 'Bob', subject = 'Coins', money = 500}}; OpenAllMail = nil")
        self.mailbox()
        self.run_lua("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}}); M.settle()")
        self.assertEqual(self.ev('M.takes[1]'), 'Coins (gold)')

    def test_a_mail_the_game_will_not_give_is_asked_for_twice_then_left(self):
        self.login("M.inbox = {{sender = 'Steamwheedle Lost and Found', subject = 'Lost Item', items = {{5175, 1}}, stuck = true}}")
        self.mailbox()
        self.run_lua("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}}); M.settle(); M.settle()")
        self.assertEqual(self.ev('#M.takes'), 2)                          # Q-MAIL-12
        self.assertIn('Left in the mailbox: Lost Item from Steamwheedle Lost and Found', self.said())

    def test_a_totem_already_carried_is_never_asked_for(self):
        # FIGHT-35a (11-16: a banked totem comes back by mail; the game will not hand over a second)
        self.login("M.bags[0][1] = {itemID = 5175, count = 1}; "
                   "M.inbox = {{sender = 'Steamwheedle Lost and Found', subject = 'Lost Item', items = {{5175, 1}}, stuck = true}, "
                   "{sender = 'Steamwheedle Lost and Found', subject = 'Lost Item', items = {{5175, 1}}, stuck = true}}")
        self.mailbox()
        self.assertEqual(self.ev('NS2.ExecMail.waiting()'), 0)
        self.assertEqual(self.ev("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}})"), 'nothing')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#(M.takes or {})'), 0)

    def test_full_bags_take_the_gold_and_stop(self):
        self.login("M.fill(16); M.inbox = {{sender = 'Corwin Tidwell', subject = 'Linen', money = 300, items = {{2589, 20}}}}")
        self.mailbox()
        self.run_lua("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}}); M.settle()")
        self.assertEqual(self.ev('M.takes[1]'), 'Linen (gold)')         # Q-MAIL-13
        self.assertEqual(self.ev('#M.takes'), 1)
        self.assertIn('Bags are full; collecting stopped', self.said())

    def test_mail_collected_leaves_the_on_its_way_list(self):
        self.login()
        self.run_lua(f"""
            NS2.store:set('transit', '{KEY}', {{{{item = '2589', count = 20, from = '{TIDWELL}', how = 'mail', at = M.server}}}})
            M.inbox = {{{{sender = 'Corwin Tidwell', subject = 'Linen', items = {{{{2589, 20}}}}}}}}
        """)
        self.mailbox()
        self.run_lua("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}}); M.settle()")
        self.assertEqual(self.ev(f"#ArthasForever2DB.facts.transit['{KEY}'].v"), 0)   # MAIL-27, Q-MAIL-15

    def test_a_collect_never_takes_another_senders_entry_off_its_way(self):
        self.login()
        self.run_lua(f"""
            NS2.store:set('transit', '{KEY}', {{{{item = '2589', count = 20, from = '{TIDWELL}', how = 'mail', at = M.server}}}})
            M.inbox = {{{{sender = 'Bob', subject = 'Linen', items = {{{{2589, 20}}}}}}}}
        """)
        self.mailbox()
        self.run_lua("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}}); M.settle()")
        self.assertEqual(self.ev(f"#ArthasForever2DB.facts.transit['{KEY}'].v"), 1)    # Tidwell' mail is still coming

    def test_the_inbox_read_settles_what_was_taken_long_ago(self):
        self.login()
        self.run_lua(f"""
            NS2.store:set('transit', '{KEY}', {{{{item = '2589', count = 20, from = '{TIDWELL}', how = 'mail', at = M.server - 600}},
                {{item = '2770', count = 5, from = '{TIDWELL}', how = 'mail', at = M.server}}}})
            M.inbox = {{}}
        """)
        self.mailbox()
        self.run_lua("M.fire('MAIL_INBOX_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev(f"#ArthasForever2DB.facts.transit['{KEY}'].v"), 1)    # the fresh one stays
        self.assertEqual(self.ev(f"ArthasForever2DB.facts.transit['{KEY}'].v[1].item"), '2770')

    def test_a_buy_in_several_mails_taken_by_open_all_leaves_the_way(self):
        # Q-MAIL-21 (11-16: 68 Linen Cloth bought came as 8 + 20 + 20 + 20; the game's Open All took them and
        # "Collect your mail" stayed)
        self.login()
        self.run_lua(f"""
            NS2.store:set('transit', '{KEY}', {{{{item = '2589', count = 68, from = 'house', how = 'bought', at = M.server - 20}}}})
            M.inbox = {{{{sender = 'Stormwind Auction House', subject = 'Won', items = {{{{2589, 8}}}}}},
                       {{sender = 'Stormwind Auction House', subject = 'Won', items = {{{{2589, 20}}}}}},
                       {{sender = 'Stormwind Auction House', subject = 'Won', items = {{{{2589, 20}}}}}},
                       {{sender = 'Stormwind Auction House', subject = 'Won', items = {{{{2589, 20}}}}}}}}
        """)
        self.mailbox()
        self.run_lua("M.fire('MAIL_INBOX_UPDATE'); M.advance(1)")
        self.assertEqual(self.ev(f"#ArthasForever2DB.facts.transit['{KEY}'].v"), 0)    # all four, summed: in the box
        self.run_lua(f"""
            NS2.store:set('transit', '{KEY}', {{{{item = '2589', count = 68, from = 'house', how = 'bought', at = M.server - 20}}}})
            M.inbox = {{}}
            M.fire('MAIL_INBOX_UPDATE'); M.advance(1)
        """)
        self.assertEqual(self.ev(f"#ArthasForever2DB.facts.transit['{KEY}'].v"), 0)    # gone from the box: taken

    def test_a_mailbox_hidden_without_its_close_blocks_nothing(self):
        # UI-41 (11-16: "Close the mailbox first" with the mailbox long gone)
        self.login("MailFrame = CreateFrame('Frame', 'MailFrame'); MailFrame:Show()")
        self.mailbox()
        self.assertEqual(self.ev('(NS2.Act.counterOpen())'), 'mailbox')
        self.run_lua("MailFrame:Hide()")                                                  # no MAIL_CLOSED came
        self.assertIsNone(self.ev('(NS2.Act.counterOpen())'))

    def test_the_mail_window_hiding_is_the_close_when_the_game_sends_none(self):
        # Q-MAIL-07b (11-24, Stormwind: no MAIL_CLOSED came, the visit never had the mailbox done)
        self.login("MailFrame = CreateFrame('Frame', 'MailFrame'); MailFrame:Show(); "
                   "MailFrame.HookScript = function(self, name, fn) local h = rawget(self, 'hooks') or {}; rawset(self, 'hooks', h); h[name] = fn end")
        self.mailbox()
        self.assertTrue(self.ev('NS2.Readers.mailOpen'))
        self.run_lua("T_closed = 0; NS2.Game.on('MAIL_CLOSED', function() T_closed = T_closed + 1 end)")
        self.run_lua("MailFrame:Hide(); rawget(MailFrame, 'hooks').OnHide(MailFrame)")              # no MAIL_CLOSED came
        self.assertFalse(self.ev('NS2.Readers.mailOpen'))
        self.assertEqual(self.ev('T_closed'), 1)
        self.run_lua("rawget(MailFrame, 'hooks').OnHide(MailFrame)")                                 # hidden again: closed once
        self.assertEqual(self.ev('T_closed'), 1)

    def test_the_banks_back_and_forth_refusal_holds_the_whole_visit(self):
        # UI-08f (11-24): never only 10 minutes
        self.login()
        self.run_lua("T_r = {id = 'bank#put|1', kind = 'bank', title = 'Bank 1 stack', steps = {}}; "
                     "NS2.Act.refuse(T_r, 'Raider\\'s Belt went in and out of the bank already: back and forth'); M.advance(700)")
        self.assertIsNotNone(self.ev('NS2.Act.refusal(T_r)'))
        self.run_lua("T_s = {id = 'vendor:1|x', kind = 'vendor-buy', title = 'Buy 1', steps = {}}; "
                     "NS2.Act.refuse(T_s, 'sold out'); M.advance(700)")
        self.assertIsNone(self.ev('NS2.Act.refusal(T_s)'))                          # others still 10 minutes

    def test_away_from_a_mailbox_nothing_is_collected(self):
        self.login("M.inbox = {{sender = 'Bob', subject = 'Coins', money = 500}}")
        self.assertEqual(self.ev("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}})"), 'away')
        self.assertEqual(self.ev('#M.takes'), 0)

    def test_an_npcs_mail_window_is_no_mailbox(self):
        self.login("M.inbox = {{sender = 'Bob', subject = 'Coins', money = 500}}")
        self.run_lua("M.npcGUID = 'Creature-0-1-2-3-48000-4'; M.fire('MAIL_SHOW'); M.advance(1)")
        self.assertEqual(self.ev("T.press({kind = 'mail-collect', title = 'Collect your mail', steps = {}})"), 'away')


class MailSendTests(ActCase):
    def setup_send(self, bags, fate="{fate = 'mail', to = '" + TIDWELL + "', value = 100000000}", extra=''):
        self.login(f"{bags}; T.fates['2589'] = {fate}; {extra}")
        self.run_lua('T.tidwell()')
        self.mailbox()

    def test_the_first_send_shows_the_letters_and_the_next_press_sends(self):
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}")
        self.run_lua("NS2.Popups = {show = function(kind) T.popups[#T.popups + 1] = kind end}; T.r = T.row('mail-send')")
        self.assertEqual(self.ev('T.press(T.r)'), 'shown')                 # MAIL-20
        self.assertEqual(self.ev('T.popups[1]'), 'mail-send')
        self.assertEqual(self.ev('#M.sent'), 0)
        self.assertEqual(self.ev('T.press(T.r)'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.sent'), 1)
        self.assertEqual(self.ev('M.sent[1].to'), 'Corwin Tidwell')        # "First Last" (Q-OTHER-02)
        self.assertEqual(self.ev('M.sent[1].items[1].count'), 20)
        self.assertEqual(self.ev('M.cod'), 0)                             # never COD
        self.assertIn('Sent 1 stack to Corwin Tidwell', self.said())

    def test_a_letter_whose_things_are_in_the_bank_waits_for_the_bank_stop(self):
        # MAIL-19a (11-20, Sparkwright at the mailbox: "mail is not sending"; its things were still in the bank)
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}")
        row = ("{kind = 'mail-send', title = 'Mail Corwin Tidwell (1)', steps = {{stack = '" + KEY + "|bank|6|1', "
               "item = '2589', name = 'Linen Cloth', count = 20, to = '" + TIDWELL + "'}}}")
        text, state = self.ev(f'NS2.Act.label({row})')
        self.assertEqual((text, state), ('Take it from the bank first', 'grey'))
        self.assertEqual(self.ev(f'T.press({row})'), 'skip')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.sent'), 0)

    def test_a_sent_mail_counts_as_the_receivers_at_once(self):
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}")
        self.run_lua("T.press(T.row('mail-send')); M.settle()")
        tr = f"ArthasForever2DB.facts.transit['{TIDWELL}'].v[1]"
        self.assertEqual(self.ev(f'{tr}.item'), '2589')                  # MAIL-27, Q-MAIL-15
        self.assertEqual(self.ev(f'{tr}.count'), 20)
        self.assertEqual(self.ev(f'{tr}.from'), KEY)

    def test_thirteen_stacks_go_as_two_letters_one_after_the_other(self):
        self.setup_send("for i = 1, 13 do M.bags[0][i] = {itemID = 2589, count = 20} end")
        self.run_lua("T.press(T.row('mail-send')); M.settle(); M.settle()")
        self.assertEqual(self.ev('#M.sent'), 2)                            # Q-MAIL-02
        self.assertEqual(self.ev('M.sent[1].n'), 12)
        self.assertEqual(self.ev('M.sent[2].n'), 1)
        self.assertGreaterEqual(self.ev('M.sent[2].at - M.sent[1].at'), 0.2)   # after the first's success (Q-MAIL-05)

    def test_part_of_a_stack_is_split_into_its_own_slot_first(self):
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 8}",
                        extra="T.wants = {{item = '2589', count = 6, where = 'bags', tier = 'must', keep = true}}")
        self.run_lua("T.press(T.row('mail-send')); M.settle()")
        self.assertEqual(self.ev('M.splits[1][3]'), 2)                    # Q-MAIL-04
        self.assertEqual(self.ev('M.sent[1].items[1].count'), 2)
        self.assertEqual(self.ev('M.bags[0][1].count'), 6)

    def test_a_bound_stack_is_never_attached(self):
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20, bound = true}; M.bags[0][2] = {itemID = 2770, count = 5}",
                        extra="T.fates['2770'] = {fate = 'mail', to = '" + TIDWELL + "', value = 100000000}")
        self.run_lua("T.press(T.row('mail-send')); M.settle()")
        self.assertEqual(self.ev('M.sent[1].n'), 1)                        # MAIL-08
        self.assertEqual(self.ev('M.sent[1].items[1].itemID'), 2770)
        # the never-lists guard holds the bound stack in the plan itself (OTHER-14), before the mail
        # action's own check would have to refuse it
        self.assertEqual(self.ev('NS2.plan.violations[1].guard'), 'MAIL-08')

    def test_collect_comes_before_send(self):
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}",
                        extra="M.inbox = {{sender = 'Bob', subject = 'Coins', money = 500}}")
        self.run_lua("T.r = T.row('mail-send'); T.press(T.r); M.settle()")
        self.assertEqual(self.ev('M.takes[1]'), 'Coins (gold)')         # MAIL-19
        self.assertEqual(self.ev('#M.sent'), 0)
        self.run_lua("T.press(T.r); M.settle()")
        self.assertEqual(self.ev('#M.sent'), 1)

    def test_with_the_mailbox_closed_nothing_is_sent(self):
        self.login(f"M.bags[0][1] = {{itemID = 2589, count = 20}}; T.fates['2589'] = {{fate = 'mail', to = '{TIDWELL}', value = 1}}")
        self.run_lua('T.tidwell()')
        self.assertEqual(self.ev("T.press(T.row('mail-send'))"), 'away')  # MAIL-22, Q-MAIL-07
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('#M.sent'), 0)

    def test_the_list_names_each_stack_and_who_gets_it(self):
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}")
        self.run_lua("NS2.Visit.skip('mail', '2589', true); T.list = NS2.Act.list(T.row('mail-send'))")
        self.assertEqual(self.ev('T.list[1].to'), TIDWELL)
        self.assertEqual(self.ev('T.list[1].count'), 20)
        self.assertTrue(self.ev('T.list[1].skipped'))

    def test_a_row_kept_back_whole_greys_and_stays_kept_after_the_mailbox_closes(self):
        # MAIL-20a (11-16: "when i clicked to skip it and closed the mail it stayed on Mail Corwin tidwell and
        # the todo's didn't continue")
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}")
        self.run_lua("NS2.Popups = {show = function(kind) T.popups[#T.popups + 1] = kind end}; T.r = T.row('mail-send')")
        self.assertEqual(self.ev('T.press(T.r)'), 'shown')
        self.run_lua("NS2.Visit.skip('mail', '2589', true)")
        label = self.ev("(function() local t, s = NS2.Act.label(T.r); return t .. '|' .. s end)()")
        self.assertEqual(label, 'Kept back this visit: press to see the list|grey')
        self.assertEqual(self.ev("NS2.Act.kinds['mail-send'].skipped(T.r)"), 'kept back')
        self.assertEqual(self.ev('T.press(T.r)'), 'shown')                       # the list again, to put it back
        self.assertEqual(self.ev('#M.sent'), 0)
        self.run_lua("M.fire('MAIL_CLOSED'); M.settle()")
        self.assertTrue(self.ev("NS2.Visit.isSkipped('mail', '2589')"))          # the town visit, not the box
        self.assertEqual(self.ev('T.press(T.r)'), 'skip')
        self.run_lua("NS2.Visit.leave()")                                         # leaving town forgets it
        self.assertFalse(self.ev("NS2.Visit.isSkipped('mail', '2589')"))


    def test_the_first_list_shows_every_receivers_letters(self):
        # MAIL-20 (11-16: two receivers; the first popup listed only the first)
        self.setup_send("M.bags[0][1] = {itemID = 2589, count = 20}; M.bags[0][2] = {itemID = 2770, count = 5}")
        self.run_lua("""
            T.r1 = T.row('mail-send')
            T.r1.steps = {T.r1.steps[1]}
            T.r2 = {id = 'mail-2', kind = 'mail-send', title = 'Mail Corwin Bumblewit (1)', steps = {
                {kind = 'mail-send', stack = 'x', item = '2770', name = 'Copper Ore', count = 5, to = 'Corwin Bumblewit-Normal'}}}
            NS2.errands = {rows = {T.r1, T.r2}}
            T.list = NS2.Act.list(T.r1)
        """)
        tos = self.ev("(function() local o = {} for _, e in ipairs(T.list) do o[#o + 1] = tostring(e.to) end return table.concat(o, ',') end)()")
        self.assertIn('Corwin Bumblewit-Normal', tos)
        self.assertIn(TIDWELL, tos)

class ItemTests(ActCase):
    def test_put_on_a_piece_from_the_bags(self):
        self.login("M.bags[0][3] = {itemID = 1234, count = 1}; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}")
        self.assertEqual(self.ev("T.press(T.row('equip'))"), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.equips[1][2]'), 3)
        self.assertEqual(self.ev('M.equipped[16]'), 1234)
        self.assertIn('Put on Cutlass', self.said())

    def test_put_on_goes_to_the_slot_the_gear_rules_chose(self):
        self.login("""
            M.bags[0][3] = {itemID = 1234, count = 1}; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}
            NS2.Gear = {slotFor = function() return 17 end}
        """)
        self.run_lua("T.press(T.row('equip')); M.settle()")
        self.assertEqual(self.ev('M.equips[1][4]'), 17)                  # Q-ITEM-21
        self.assertEqual(self.ev('M.equipped[17]'), 1234)
        # Q-ITEM-28 (11-21: "as soon as i hit the todo my game completely crashes"): picked up and laid in its slot,
        # never by its link
        self.assertIsNone(self.ev('M.equipByName'))
        self.assertIsNone(self.ev('M.cursor'))

    def test_a_refused_lay_leaves_nothing_on_the_cursor(self):
        # Q-ITEM-28: a slot that will not take it (the game refuses): the piece goes back, the cursor is empty
        self.login("""
            M.bags[0][3] = {itemID = 1234, count = 1}; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}
            NS2.Gear = {slotFor = function() return 17 end}
            EquipCursorItem = function(slot) end
        """)
        self.run_lua("T.press(T.row('equip')); M.settle()")
        self.assertIsNone(self.ev('M.cursor'))
        self.assertEqual(self.ev('M.bags[0][3].itemID'), 1234)

    def test_a_piece_the_gear_rules_no_longer_put_on_is_left(self):
        self.login("""
            M.bags[0][3] = {itemID = 1234, count = 1}; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}
            NS2.Gear = {slotFor = function() return nil end}
        """)
        self.assertEqual(self.ev("T.press(T.row('equip'))"), 'skip')        # GEAR-10: weighed again now
        self.assertEqual(self.ev('#M.equips'), 0)

    def test_the_bind_prompt_is_answered_with_a_profession_window_open(self):
        self.login("M.bags[0][3] = {itemID = 1234, count = 1}; M.bindPopup[1234] = true"
                   "; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}")
        self.run_lua("M.fire('TRADE_SKILL_SHOW'); T.press(T.row('equip')); M.advance(1)")
        self.assertEqual(self.ev('M.pendingEquip'), 16)                  # UI-10, Q-ITEM-22
        self.assertEqual(self.ev('M.hidden[1]'), 'EQUIP_BIND')
        self.assertIn('it is bound to you now', self.said())

    def test_without_a_profession_window_the_bind_prompt_is_his(self):
        self.login("M.bags[0][3] = {itemID = 1234, count = 1}; M.bindPopup[1234] = true"
                   "; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}")
        self.run_lua("T.press(T.row('equip')); M.settle()")
        self.assertIsNone(self.ev('M.pendingEquip'))
        self.assertNotIn('Could not put on', self.said())

    def test_the_bind_box_stays_up_until_he_answers_it(self):
        # Q-ITEM-28a (11-22, Idlewood in Darnassus: "not equipping the cloak todo is telling me to equip"; each press the
        # game's bind box came up and was cancelled at once): the piece waits on the cursor for his answer
        self.login("M.bags[0][3] = {itemID = 1234, count = 1}; M.bindPopup[1234] = true"
                   "; T.wants = {{item = '1234', where = 'worn', tier = 'gear', keep = true}}"
                   "; NS2.Gear = {slotFor = function() return 15 end}")
        self.run_lua("M.fire('BANKFRAME_OPENED'); T.press(T.row('equip')); M.settle()")    # the bank open too
        self.assertIsNone(self.ev('M.bindCancelled'))
        self.assertIsNotNone(self.ev('M.bindUp'))
        self.run_lua("EquipPendingItem(M.bindUp.slot); M.settle()")                    # he presses Okay
        self.assertEqual(self.ev('M.equipped[15]'), 1234)
        self.assertNotIn('Could not put on', self.said())

    def test_study_is_cast_in_the_library_and_away_the_press_is_the_trip(self):
        # BAG-38a (11-22: "5. yes study reminder and buy feathers")
        self.login()
        self.run_lua("""T.r = {id = 'study', kind = 'study', title = 'Cast Study in the library',
                place = {name = 'the library', map = 1453, x = 0.489, y = 0.866}, steps = {{kind = 'study'}}}
            NS2.Pos.distance = function() return 200 end""")
        self.assertEqual(self.ev('(NS2.Act.press(T.r))'), 'away')
        self.assertIsNone(self.ev('NS2.Act.secure(T.r)'))
        self.run_lua("NS2.Pos.distance = function() return 5 end; T.a = NS2.Act.secure(T.r)")
        self.assertEqual(self.ev('T.a.type'), 'spell')
        self.assertEqual(self.ev('T.a.spell'), 'Study')

    def test_in_the_library_study_is_the_quick_buttons(self):
        # BAG-38c (11-27: "whenever i teleport i'm automattcally in a library i can cast Study in. that should pop up
        # automaticallly. i seee it on the list but its not first when i get to the library")
        self.login()
        self.run_lua("""T.r = {id = 'study', kind = 'study', title = 'Cast Study in the library', stop = 'place:the library',
                place = {name = 'the library', map = 1453, x = 0.489, y = 0.866}, steps = {{kind = 'study'}}}
            NS2.Pos.distance = function() return 25 end""")                     # where the teleport sets him down
        self.assertTrue(self.ev('NS2.Companion.isQuick(T.r)'))
        self.run_lua("NS2.Pos.distance = function() return 200 end")             # across town: the trip, a To do row
        self.assertFalse(self.ev('NS2.Companion.isQuick(T.r)'))

    def test_open_goes_through_the_secure_button(self):
        self.login("M.bags[0][2] = {itemID = 90300, count = 1}; T.fates['90300'] = {fate = 'open', value = 1e9}")
        self.run_lua("T.r = T.row('open'); T.a = NS2.Act.secure(T.r)")
        self.assertEqual(self.ev('T.a.type'), 'item')                     # UI-09, Q-SEC-12
        self.assertEqual(self.ev('T.a.item'), '0 2')
        self.assertEqual(self.ev('(NS2.Act.press(T.r, true))'), 'secure')    # the template acted (Q-SEC-16)
        self.assertEqual(self.ev('#M.used'), 0)

    def test_an_item_to_open_that_moved_is_opened_where_it_is_now(self):
        # BAG-08b (11-23, Idlewood: "open Small Barnacled Clam broke", every press aiming at nothing)
        self.login("M.bags[0][2] = {itemID = 90300, count = 1}; T.fates['90300'] = {fate = 'open', value = 1e9}")
        self.run_lua("T.r = T.row('open'); M.bags[0][9] = M.bags[0][2]; M.bags[0][2] = nil")   # a sort moved it
        self.assertEqual(self.ev('NS2.Act.secure(T.r).item'), '0 9')
        # UI-08c: with nothing to open at all, the trace's read-out says what the planned slot holds
        self.run_lua("M.bags[0][9] = nil")
        self.assertIsNone(self.ev('NS2.Act.secure(T.r)'))
        self.assertEqual(self.ev('NS2.Act.whyNoAim(T.r)'), '0:2 empty')

    def test_no_bag_item_is_used_while_a_vendor_is_open(self):
        # UI-41 (11-16: "Learn Blood Sausage" pressed with the vendor open: "it vendored it instead")
        self.login("M.bags[0][2] = {itemID = 90300, count = 1}; T.fates['90300'] = {fate = 'open', value = 1e9}")
        self.vendor()
        self.run_lua("T.r = T.row('open')")
        self.assertIsNone(self.ev('NS2.Act.secure(T.r)'))
        text, state = self.ev('NS2.Act.label(T.r)')
        self.assertEqual((text, state), ('Close the vendor first: using it now would sell it', 'grey'))
        self.assertEqual(self.ev('(NS2.Act.press(T.r, true))'), 'skip')
        self.assertEqual(self.ev('M.bags[0][2].itemID'), 90300)                     # still in the bags
        self.close_vendor() if hasattr(self, 'close_vendor') else self.run_lua(
            "M.merchantOpen = false; MerchantFrame:Hide(); M.fire('MERCHANT_CLOSED')")
        self.assertEqual(self.ev('NS2.Act.secure(T.r).type'), 'item')               # the vendor shut: as before

    def test_a_locked_box_is_never_opened(self):
        self.login("""
            M.bags[0][2] = {itemID = 90300, count = 1}; T.fates['90300'] = {fate = 'open', value = 1e9}
            C_TooltipInfo = {GetBagItem = function() return {lines = {{leftText = 'Battered Junkbox'}, {leftText = 'Locked'}}} end}
        """)
        self.run_lua("T.r = T.row('open')")
        self.assertIsNone(self.ev("NS2.Act.secure(T.r)"))                 # Q-ITEM-16
        self.assertEqual(self.ev("select(2, NS2.Act.press(T.r, false))"), 'It is locked: pick it first')   # UI-14

    def test_a_picked_lock_reads_the_bags_again_with_no_bag_change(self):
        # BAG-32b (11-17, Bumblewit: "it kept having me re open the box in my bags that was already unlocked"): picking a
        # lock changes only the slot's tooltip; the bags are read again after the cast, so "Open" comes
        self.login("""
            M.bags[0][2] = {itemID = 90300, count = 1}; T.lockedNow = true
            C_TooltipInfo = {GetBagItem = function(bag, slot)
                if bag == 0 and slot == 2 then
                    return {lines = {{leftText = 'Battered Junkbox'}, {leftText = T.lockedNow and 'Locked' or '<Right Click to Open>'}}}
                end
            end}
        """)
        box = f"NS2.store:get('bags', '{KEY}')[0].items[2].lockedBox"
        self.assertTrue(self.ev(box))
        self.run_lua("T.lockedNow = false; M.advance(5)")
        self.assertTrue(self.ev(box))                                     # no bag change: not read again
        self.run_lua("M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-9', 1804); M.advance(1)")
        self.assertFalse(self.ev(box))

    def test_disenchant_aims_the_spell_and_waits_out_a_cast(self):
        self.login("M.bags[0][4] = {itemID = 1234, count = 1}; T.fates['1234'] = {fate = 'disenchant', value = 500}")
        self.run_lua("T.r = T.row('disenchant'); T.a = NS2.Act.secure(T.r)")
        self.assertEqual(self.ev('T.a.type'), 'spell')                    # Q-SEC-11
        self.assertEqual(self.ev('T.a.spell'), 'Disenchant')
        self.assertEqual(self.ev("T.a['target-bag']"), 0)
        self.assertEqual(self.ev("T.a['target-slot']"), 4)
        self.run_lua("UnitCastingInfo = function() return 'Disenchant' end")
        self.assertIsNone(self.ev('NS2.Act.secure(T.r)'))                  # Q-SEC-17

    def test_a_piece_the_game_will_not_disenchant_is_remembered(self):
        # PROF-47a (11-16: "That item is not a valid target." on a Lesser Magic Wand just made)
        self.login("M.items[11287] = {name = 'Lesser Magic Wand', sell = 100, class = 2}; "
                   "M.bags[0][4] = {itemID = 11287, count = 1}; T.fates['11287'] = {fate = 'disenchant', value = 500}")
        self.run_lua("T.r = T.row('disenchant'); NS2.Act.secure(T.r); NS2.Act.press(T.r, true)")
        self.run_lua("M.fire('UI_ERROR_MESSAGE', 53, 'That item is not a valid target.')")
        self.assertTrue(self.ev("NS2.store:get('item', '11287').noDisenchant"))
        self.assertIn('Lesser Magic Wand cannot be disenchanted', self.said())

    def test_another_error_after_a_disenchant_press_records_nothing(self):
        self.login("M.items[11287] = {name = 'Lesser Magic Wand', sell = 100, class = 2}; "
                   "M.bags[0][4] = {itemID = 11287, count = 1}; T.fates['11287'] = {fate = 'disenchant', value = 500}")
        self.run_lua("T.r = T.row('disenchant'); NS2.Act.secure(T.r); NS2.Act.press(T.r, true)")
        self.run_lua("M.fire('UI_ERROR_MESSAGE', 50, 'You are moving.')")
        self.assertFalse(self.ev("(NS2.store:get('item', '11287') or {}).noDisenchant or false"))

    def scroll_row(self):
        return (f"{{kind = 'comprehend', title = 'Comprehend Scroll: TOPAZ YORAK', item = '900001', "
                f"steps = {{{{stack = '{KEY}|bags|0|4', item = '900001'}}}}}}")

    def test_comprehend_aims_the_spell_at_the_scroll(self):
        # BAG-37 (11-20: "when we get a scroll in our bags the todo has up comprehend it")
        self.login("M.items[900001] = {name = 'Scroll: TOPAZ YORAK', sell = 25, class = 0}; M.bags[0][4] = {itemID = 900001, count = 1}")
        self.run_lua(f"T.r = {self.scroll_row()}; T.a = NS2.Act.secure(T.r)")
        self.assertEqual(self.ev('T.a.type'), 'spell')
        self.assertEqual(self.ev('T.a.spell'), 'Comprehend Scroll')
        self.assertEqual((self.ev("T.a['target-bag']"), self.ev("T.a['target-slot']")), (0, 4))

    def test_a_scroll_too_hard_to_read_is_remembered_and_moving_is_not(self):
        self.login("M.items[900001] = {name = 'Scroll: TOPAZ YORAK', sell = 25, class = 0}; M.bags[0][4] = {itemID = 900001, count = 1}")
        self.run_lua(f"T.r = {self.scroll_row()}; NS2.Act.secure(T.r)")
        self.run_lua("M.fire('UI_ERROR_MESSAGE', 50, 'You are moving.')")
        self.assertIsNone(self.ev(f"NS2.store:get('comprehendRefused', '{KEY}|900001')"))
        self.run_lua("M.fire('UI_ERROR_MESSAGE', 53, 'Your Comprehension skill is not high enough.')")
        self.assertEqual(self.ev(f"NS2.store:get('comprehendRefused', '{KEY}|900001').level"), self.ev("UnitLevel('player')"))
        self.assertIn('enough. It waits in the bank, with any scroll of its item level or higher, until your next level',
                      self.said())                                                # BAG-37a

    def test_conjure_casts_the_spell_and_counts_each_cast(self):
        # FIGHT-07b (11-20: "or maybe just conjure 3 times in total that should be fine")
        self.login()
        self.run_lua("T.r = {kind = 'conjure', title = 'Conjure Water (3 casts)', steps = {{spell = 'Conjure Water'}}}; "
                     "T.a = NS2.Act.secure(T.r)")
        self.assertEqual((self.ev('T.a.type'), self.ev('T.a.spell')), ('spell', 'Conjure Water'))
        self.run_lua("C_Spell = C_Spell or {}; C_Spell.GetSpellName = function(id) if id == 5504 then return 'Conjure Water' end end")
        self.run_lua("M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 5504); M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-2', 5504)")
        self.assertEqual(self.ev(f"NS2.store:get('conjured', '{KEY}').drink.n"), 2)

    def test_what_a_conjure_makes_is_measured(self):
        # FIGHT-07c (11-20: "when you conjure water it conjures multiples for how many levels you are above")
        self.login("M.give(2136, 4)")
        self.run_lua("C_Spell = C_Spell or {}; C_Spell.GetSpellName = function(id) if id == 5504 then return 'Conjure Water' end end")
        self.run_lua("M.fire('UNIT_SPELLCAST_START', 'player', 'cast-1', 5504); M.give(2136, 6)"
                     "; M.fire('UNIT_SPELLCAST_SUCCEEDED', 'player', 'cast-1', 5504); M.advance(1.5)")
        self.assertEqual(self.ev(f"NS2.store:get('conjured', '{KEY}').drink.yield"), 6)
        self.assertEqual(self.ev(f"NS2.store:get('conjured', '{KEY}').drink.n"), 1)

    def destroy_row(self):
        return f"{{kind = 'destroy', title = 'Destroy Ragged Hide', steps = {{{{stack = '{KEY}|bags|0|3', item = '90202', name = 'Ragged Hide', value = 7}}}}}}"

    def test_destroy_one_stack_a_press(self):
        self.login("M.bags[0][3] = {itemID = 90202, count = 2}")
        self.assertEqual(self.ev(f'T.press({self.destroy_row()})'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.deleted[1]'), 90202)                  # BAG-28
        self.assertIsNone(self.ev('M.bags[0][3]'))
        self.assertIn('Destroyed Ragged Hide x2', self.said())

    def test_a_refused_destroy_puts_it_back_and_waits_for_the_next_press(self):
        self.login("M.bags[0][3] = {itemID = 90202, count = 2}; M.refuseDelete = true")
        self.run_lua(f'T.r = {self.destroy_row()}; T.press(T.r); M.settle()')
        self.assertIsNone(self.ev('M.cursor'))                            # Q-SEC-07: ClearCursor
        self.assertEqual(self.ev('M.bags[0][3].itemID'), 90202)
        self.assertTrue(self.ev('NS2.Exec.busy.waitingPress'))
        self.run_lua('M.refuseDelete = false; T.press(T.r); M.settle()')
        self.assertEqual(self.ev('M.deleted[1]'), 90202)

    def test_blue_is_never_destroyed(self):
        self.login("M.items[90202].q = 3; M.bags[0][3] = {itemID = 90202, count = 1}")
        self.run_lua(f'T.press({self.destroy_row()}); M.settle()')
        self.assertEqual(self.ev('#M.deleted'), 0)                        # BAG-24

    def test_a_spare_bag_goes_into_an_empty_bag_slot(self):
        self.login("""
            M.items[4240] = {name = 'Woolen Bag', sell = 100, class = 1, sub = 0}
            M.bags[0][5] = {itemID = 4240, count = 1}
            C_Container.ContainerIDToInventoryID = function(bag) return 19 + bag end
            PutItemInBag = function(inv) M.bagPut = inv; if M.cursor then M.put(M.cursor.bag, M.cursor.slot, nil); M.cursor = nil; M.changed() end end
        """)
        row = f"{{kind = 'equip-bag', title = 'Put on Woolen Bag', steps = {{{{stack = '{KEY}|bags|0|5', item = '4240', name = 'Woolen Bag'}}}}}}"
        self.assertEqual(self.ev(f'T.press({row})'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.bagPut'), 20)                          # BAG-17: bag slot 1
        self.assertIn('Put on Woolen Bag', self.said())


class DeadPopupTests(ActCase):
    """BANK-23a (11-17: "maybe once its considered dead we have a pop up window that gives us the choices? one of them
    being just leave it alone?"): at the bank, once a bank opening; Destroy, Leave it, Later; a line greys in place."""
    D = 'NS2.DeadPopup'

    def line(self):
        return self.ev(f'{self.D}.lineText({self.D}.entries[1])')

    def test_it_opens_with_the_bank_and_each_choice_greys_its_line(self):
        self.login("M.items[90202].sell = 0; M.bags[0][3] = {itemID = 90202, count = 2}")
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.advance(3); M.settle()")
        self.assertTrue(self.ev(f'{self.D}.isShown()'))
        self.assertEqual(self.line(), 'Ragged Hide x2 (bags)')
        # Leave it: never asked again, Undo takes it back
        self.run_lua(f'{self.D}.leave({self.D}.entries[1], true)')
        self.assertIsNotNone(self.ev("NS2.store:get('deadItems', 'account')['90202']"))
        self.assertIn('left alone: never asked again', self.line())
        self.run_lua(f'{self.D}.leave({self.D}.entries[1], false)')
        self.assertIsNone(self.ev("NS2.store:get('deadItems', 'account')['90202']"))
        self.run_lua(f'{self.D}.later({self.D}.entries[1], true)')
        self.assertIn('asked again at your next bank visit', self.line())
        self.run_lua(f'{self.D}.later({self.D}.entries[1], false)')
        # Destroy: inside his click, one stack; the line stays, greyed
        self.run_lua(f'{self.D}.destroy({self.D}.entries[1]); M.settle()')
        self.assertEqual(self.ev('M.deleted[1]'), 90202)
        self.assertIn('destroyed', self.line())
        self.assertEqual(self.ev(f'#{self.D}.entries'), 1)
        # closed with the bank; not shown again in this opening, shown again at the next
        self.run_lua("M.bankOpen = false; M.fire('BANKFRAME_CLOSED')")
        self.assertFalse(self.ev(f'{self.D}.isShown()'))

    def test_what_he_left_alone_never_opens_it(self):
        self.login("M.items[90202].sell = 0; M.bags[0][3] = {itemID = 90202, count = 2}")
        self.run_lua("NS2.store:set('deadItems', 'account', {['90202'] = 1}); M.settle()")
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.advance(3); M.settle()")
        self.assertFalse(self.ev(f'{self.D}.isShown()'))

    def test_what_a_vendor_buys_is_never_listed(self):
        self.login("M.bags[0][3] = {itemID = 90202, count = 2}")
        self.run_lua("M.bankOpen = true; M.fire('BANKFRAME_OPENED'); M.advance(3); M.settle()")
        self.assertFalse(self.ev(f'{self.D}.isShown()'))


class MoreKindsTests(ActCase):
    def test_better_ammo_goes_in_the_slot_through_the_secure_button(self):
        self.login("M.items[2515] = {name = 'Sharp Arrow', sell = 1, class = 6}; M.bags[0][7] = {itemID = 2515, count = 200}")
        row = f"{{kind = 'ammo-slot', title = 'Put Sharp Arrow in your ammo slot', steps = {{{{stack = '{KEY}|bags|0|7', item = '2515'}}}}}}"
        self.run_lua(f'T.r = {row}; T.a = NS2.Act.secure(T.r)')
        self.assertEqual(self.ev('T.a.item'), '0 7')                       # FIGHT-20, Q-SEC-12
        self.assertEqual(self.ev('(NS2.Act.press(T.r, true))'), 'secure')
        self.assertEqual(self.ev('#M.used'), 0)

    def test_a_crate_is_filled_by_his_own_click(self):
        self.login("M.items[248700] = {name = 'Waylaid Crate', sell = 0, class = 15}; M.bags[0][2] = {itemID = 248700, count = 1}")
        row = f"{{kind = 'fill', title = 'Fill Waylaid Crate', steps = {{{{stack = '{KEY}|bags|0|2', item = '248700'}}}}}}"
        self.assertEqual(self.ev(f'NS2.Act.secure({row}).item'), '0 2')    # CRATE-14

    def test_a_bag_goes_into_the_slot_the_rules_chose(self):
        self.login("""
            M.items[4240] = {name = 'Woolen Bag', sell = 100, class = 1, sub = 0}
            M.bags[0][5] = {itemID = 4240, count = 1}
            C_Container.ContainerIDToInventoryID = function(bag) return 19 + bag end
            PutItemInBag = function(inv) M.bagPut = inv; if M.cursor then M.put(M.cursor.bag, M.cursor.slot, nil); M.cursor = nil; M.changed() end end
        """)
        row = f"{{kind = 'equip-bag', title = 'Put on Woolen Bag', steps = {{{{kind = 'equip-bag', stack = '{KEY}|bags|0|5', item = '4240', name = 'Woolen Bag', bag = 3}}}}}}"
        self.run_lua(f'T.press({row}); M.settle()')
        self.assertEqual(self.ev('M.bagPut'), 22)                          # bag slot 3, as the rules said

    SWAP_CLIENT = """
        M.items[4245] = {name = 'Small Silk Pack', sell = 750, class = 1, sub = 0}
        M.items[4496] = {name = 'Small Brown Pouch', sell = 125, class = 1, sub = 0}
        M.sizes = {[1] = 6}
        local nslots = C_Container.GetContainerNumSlots
        C_Container.GetContainerNumSlots = function(bag) if M.sizes[bag] then return M.sizes[bag] end return nslots(bag) end
        C_Container.ContainerIDToInventoryID = function(bag) return 19 + bag end
        GetInventoryItemID = function(unit, inv) if inv == 20 and M.sizes[1] > 0 then return M.worn1 end end
        M.worn1 = 4496
        -- the game's bag button: an empty bag comes off onto the cursor, a full one stays
        PickupBagFromSlot = function(inv)
            local bag = inv - 19
            for _ in pairs(M.store(bag)[bag] or {}) do return end
            M.bagOffCalls = (M.bagOffCalls or 0) + 1
            M.cursor = {bagOff = bag, itemID = M.worn1}
        end
        local pick = C_Container.PickupContainerItem
        C_Container.PickupContainerItem = function(bag, slot)
            local c = M.cursor
            if c and c.bagOff then
                if M.get(bag, slot) then return end
                M.put(bag, slot, {itemID = c.itemID, count = 1}); M.sizes[c.bagOff] = 0; M.cursor = nil; M.changed()
                return
            end
            return pick(bag, slot)
        end
        PutItemInBag = function(inv)
            M.bagPut = inv
            local c = M.cursor
            if c and M.sizes[inv - 19] == 0 then M.put(c.bag, c.slot, nil); M.sizes[inv - 19] = 10; M.cursor = nil; M.changed() end
        end
    """
    SWAP_ROW = f"{{kind = 'swap-bag', title = 'Swap in Small Silk Pack', steps = {{{{kind = 'swap-bag', stack = '{KEY}|bags|0|5', item = '4245', name = 'Small Silk Pack', bag = 1}}}}}}"

    def test_a_flight_path_learned_by_talking_is_known_without_the_map(self):
        # OTHER-08c (11-23, the whole-process review: the path was read only from the flight map)
        self.login("M.npcGUID = 'Creature-0-0-0-0-2409-0'")
        self.run_lua("NS2.store:set('flights', NS2.Game.charKey(), {known = {}, v = 2}); M.fire('CHAT_MSG_SYSTEM', 'New flight path discovered!')")
        self.assertTrue(self.ev("NS2.store:get('flights', NS2.Game.charKey()).known['Darkshire, Duskwood']"))

    def test_a_bigger_bag_over_a_smaller_one_empties_it_moves_it_out_and_goes_on(self):
        # BAG-17a (11-23, Ashgrove: "UNLOADIING the contents of the lowest slot bag ... then you move the quipped old bag
        # into either the bank or other bags, then you finally equip the new bag")
        self.login(self.SWAP_CLIENT + """
            M.bags[0][5] = {itemID = 4245, count = 1}
            M.bags[1] = {[2] = {itemID = 90202, count = 3}, [4] = {itemID = 3371, count = 1}}
        """)
        self.assertEqual(self.ev(f'NS2.Act.label({self.SWAP_ROW})'), ('Swap in Small Silk Pack', 'ready'))
        self.assertEqual(self.ev(f'T.press({self.SWAP_ROW})'), 'acting')
        self.run_lua('M.settle(); M.settle(); M.settle()')
        self.assertIsNone(self.ev('next(M.bags[1] or {})'))                 # nothing left in the old bag
        held = self.lua.eval("(function() local t = {} for s, v in pairs(M.bags[0]) do t[#t + 1] = v.itemID end table.sort(t) return table.concat(t, ',') end)()")
        self.assertEqual(held, '3371,4496,90202')                         # its things and the old bag, in the backpack
        self.assertEqual(self.ev('M.bagOffCalls'), 1)
        self.assertEqual(self.ev('M.bagPut'), 20)                          # the new bag in bag slot 1
        self.assertIn('Put on Small Silk Pack', self.said())

    def test_a_bigger_bag_over_a_smaller_bank_bag_is_swapped_at_the_bank(self):
        # BANK-18a (11-23, the whole-process review: "build the swap at the bank"): the old bank bag's things into the
        # bank, the old bag into the bank, the new one in its bank bag slot
        self.login(self.SWAP_CLIENT + """
            M.sizes = {[6] = 6}
            M.bags[0][5] = {itemID = 4245, count = 1}
            M.bank[6] = {[2] = {itemID = 90202, count = 3}}
        """)
        self.bank()
        row = (f"{{kind = 'bank-bag', title = 'Bank bag slot: Small Silk Pack', steps = {{{{kind = 'bank-bag', "
               f"stack = '{KEY}|bags|0|5', item = '4245', name = 'Small Silk Pack', bag = 6, over = 6}}}}}}")
        self.assertEqual(self.ev(f'NS2.Act.label({row})'), ('Bank bag slot: Small Silk Pack', 'ready'))
        self.assertEqual(self.ev(f'T.press({row})'), 'acting')
        self.run_lua('M.settle(); M.settle(); M.settle()')
        self.assertIsNone(self.ev('next(M.bank[6] or {})'))                     # nothing left in the old bank bag
        held = self.lua.eval("(function() local o = {} for b, t in pairs(M.bank) do if b ~= 6 then for _, v in pairs(t) do "
                             "o[#o + 1] = v.itemID end end end table.sort(o) return table.concat(o, ',') end)()")
        self.assertEqual(held, '4496,90202')                                     # its things and the old bag, in the bank
        self.assertEqual(self.ev('M.bagPut'), 25)                                # the new bag in bank bag slot 6

    def test_with_no_room_for_what_the_old_bag_holds_the_swap_waits(self):
        self.login(self.SWAP_CLIENT + """
            for s = 1, 16 do M.bags[0][s] = {itemID = 90201, count = 1} end
            M.bags[0][5] = {itemID = 4245, count = 1}
            M.bags[1] = {[2] = {itemID = 90202, count = 3}}
        """)
        text, state = self.ev(f'NS2.Act.label({self.SWAP_ROW})')
        self.assertEqual(state, 'grey')
        self.assertEqual(text, 'Swap in Small Silk Pack: 2 more free slots needed')
        self.run_lua(f'T.press({self.SWAP_ROW}); M.settle()')
        self.assertIsNone(self.ev('M.bagOffCalls'))

    def test_a_refused_drop_is_tried_again_as_his_right_click_would(self):
        # Q-UNSURE-10 (11-16: "putting on a linen bag was refused and did not equip it when i pressed the todo")
        self.login("""
            M.items[253664] = {name = 'Linen Reagent Bag', sell = 100, class = 1, sub = 0}
            M.bags[0][5] = {itemID = 253664, count = 1}
            C_Container.ContainerIDToInventoryID = function(bag) return 19 + bag end
            PutItemInBag = function(inv) M.bagPut = inv end                 -- refused: the cursor keeps it
        """)
        row = f"{{kind = 'equip-bag', title = 'Put on Linen Reagent Bag', steps = {{{{stack = '{KEY}|bags|0|5', item = '253664', name = 'Linen Reagent Bag'}}}}}}"
        self.assertEqual(self.ev(f'T.press({row})'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.used[1].itemID'), 253664)                 # then used, as a right-click
        self.assertIsNone(self.ev('M.cursor'))
        self.assertIn('Put on Linen Reagent Bag', self.said())

    def test_a_bank_bag_slot_the_client_cannot_name_is_left_alone(self):
        self.login("M.items[4240] = {name = 'Woolen Bag', sell = 100, class = 1, sub = 0}; M.bags[0][5] = {itemID = 4240, count = 1}")
        self.bank()
        row = f"{{kind = 'bank-bag', title = 'Bank bag slot: Woolen Bag', steps = {{{{stack = '{KEY}|bags|0|5', item = '4240', name = 'Woolen Bag'}}}}}}"
        _, state = self.ev(f'NS2.Act.label({row})')
        self.assertEqual(state, 'grey')                                     # no GetNumBankSlots: unknown, no move
        self.run_lua(f'T.press({row}); M.settle()')
        self.assertEqual(self.ev('M.bags[0][5].itemID'), 4240)

    def test_a_bank_slot_is_bought_through_the_games_own_confirmation(self):
        self.login("StaticPopupDialogs = {CONFIRM_BUY_BANK_SLOT = {}}; StaticPopup_Show = function(which) M.popup = which end")
        self.bank()
        row = "{kind = 'bank-grow', title = 'Buy a bank bag slot', steps = {{place = {kind = 'bank'}, cost = 1000}}}"
        self.assertEqual(self.ev(f'T.press({row})'), 'shown')              # BANK-18: his click there pays
        self.assertEqual(self.ev('M.popup'), 'CONFIRM_BUY_BANK_SLOT')

    def test_a_weapon_master_teaches_only_the_skill_named(self):
        self.login("""
            M.trainer = {{name = 'Daggers', category = 'available', cost = 1000, level = 1},
                         {name = 'Staves', category = 'available', cost = 1000, level = 1}}
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        row = "{kind = 'weapon-skill', title = 'Learn Daggers', steps = {{skill = 'Daggers', place = {kind = 'trainer', npc = 295}}}}"
        self.run_lua(f'T.press({row}); M.settle()')
        self.assertEqual(self.ev('#M.trained'), 1)                          # SKILL-03
        self.assertEqual(self.ev('M.trained[1]'), 'Daggers')

    def test_a_profession_rank_trains_when_the_cost_comes_with_a_flag(self):
        # 11-16: "the button failed: ExecTrainer.lua:56: bad argument #2 to 'tonumber' (number expected, got
        # boolean)": Forever answers GetTrainerServiceCost with (cost, flag)
        self.login("""
            M.tradeskillTrainer = true
            M.trainer = {{name = 'Journeyman Alchemist', category = 'available', cost = 500, level = 10}}
            GetTrainerServiceCost = function(i) return M.trainer[i].cost, true end
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        row = "{kind = 'train', title = 'Train Journeyman Alchemy', steps = {{lessons = {'Journeyman Alchemist'}}}}"
        self.assertEqual(self.ev(f'T.press({row})'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.trained[1]'), 'Journeyman Alchemist')
        self.assertNotIn('the button failed', self.said())

    def test_a_profession_trainer_showing_nothing_is_recorded_by_the_press(self):
        # DATA-13a, 11-17: Georgio Bolero refused ("You'll need more training..."), no trainer read was saved,
        # but the press ran and said "Nothing left to learn here."
        self.login("M.tradeskillTrainer = true; M.trainer = {}; NS2.GuideData.trainers[295] = {'Tailoring', 9}")
        self.run_lua("NS2.Readers.trainer = function() return true end")        # the read did not happen
        self.run_lua("NS2.store:set('skills', NS2.Act.me(), {Tailoring = {rank = 98, max = 150}})")
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        row = "{kind = 'train', title = 'Learn Green Woolen Vest', steps = {{lessons = {'Green Woolen Vest'}, place = {kind = 'trainer', npc = 295}}}}"
        self.run_lua(f'T.press({row}); M.settle()')
        self.assertEqual(self.ev("NS2.store:get('trainerRefused', NS2.Act.me())[295].max"), 150)
        self.assertIn('will not teach you Tailoring yet', self.said())
        self.assertNotIn('Nothing left to learn here', self.said())

    def test_a_profession_trainer_learns_nothing_unnamed(self):
        self.login("M.tradeskillTrainer = true; M.trainer = {{name = 'Bolt of Linen', category = 'available', cost = 50, level = 0}}")
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        self.assertEqual(self.ev("T.press({kind = 'train', title = 'Train', steps = {{}}})"), 'nothing')
        self.assertEqual(self.ev('#M.trained'), 0)


class LootTests(ActCase):
    """BAG-19 (11-19: "can you look at how oneforall destroys bag items by cheapest and why there's works and ours
    doesnt? ... can you just mimic theirs"): with the bags full, a window in the middle of the screen; his click
    destroys the cheapest stack nothing keeps and takes the loot. BAG-19b (11-19: "make it easy to know whether to
    move on or destory and loot ... loot quest items first for me, then more valuable pieces ... 2 clicks"; "quest
    items, gear upgrades first"). BAG-19c ("just close the window and close the loot if i shouldln't loot it")."""
    BF = 'NS2.BagsFull'
    CANDS = ("{{stack = KEY .. '|bags|0|16', item = '90202', count = 1, value = %d, why = 'cheapest'},"
             " {stack = KEY .. '|bags|0|15', item = '90201', count = 1, value = %d, why = 'next'}}")

    def full(self, victim_value=5, loot="{{itemID = 2589, count = 1}}", second=None, open_=True):
        self.login(f"""
            M.fill(14); M.bags[0][15] = {{itemID = 90201, count = 1}}; M.bags[0][16] = {{itemID = 90202, count = 1}}
            M.loot = {loot}
        """)
        cands = (self.CANDS % (victim_value, second if second is not None else victim_value + 1)).replace('KEY', repr(KEY))
        self.run_lua(f"""
            NS2.Room = {{candidates = function(plan, view, char) T.asked = char
                local out = {{}}
                for _, c in ipairs({cands}) do
                    local s = M.get(0, tonumber(c.stack:match('(%d+)$')))
                    if s and tostring(s.itemID) == c.item and not NS2.Hold.isHeld(c.item) then out[#out + 1] = c end
                end
                return out end}}
        """)
        if open_:
            self.run_lua("M.fire('LOOT_OPENED'); M.advance(1)")

    def shown(self):
        return self.ev(f'{self.BF}.frame ~= nil and {self.BF}.frame:IsShown()')

    def text(self, what):
        return self.ev(f'{self.BF}.frame.{what}:GetText()')

    def line(self, i):
        return self.ev(f'{self.BF}.frame.lines[{i}]:IsShown() and {self.BF}.frame.lines[{i}]:GetText() or nil')

    def test_full_bags_and_loot_that_will_not_go_in_show_the_window_and_its_click_destroys_and_loots(self):
        self.full()
        self.assertTrue(self.shown())
        self.assertEqual(self.ev('T.asked'), KEY)
        self.assertEqual(self.text('verdict'), 'Take it: 1 click')
        self.assertIn('Linen Cloth', self.line(1))
        self.assertIn('destroys', self.line(1))
        self.assertIn('Ragged Hide', self.line(1))
        self.run_lua(f'{self.BF}.press(); M.advance(2)')                         # white too: one click (11-19)
        self.assertEqual(self.ev('M.deleted[1]'), 90202)
        self.assertTrue(self.ev('M.loot[1].taken'))                              # taken a moment later
        self.assertIn('Bags full: destroyed Ragged Hide', self.said())
        self.assertFalse(self.shown())

    def test_a_click_the_moment_it_appears_is_for_the_corpse(self):
        self.full(open_=False)
        self.run_lua("M.fire('LOOT_OPENED'); M.advance(0.16)")
        self.assertTrue(self.shown())
        self.run_lua(f'{self.BF}.press(); M.advance(2)')
        self.assertEqual(self.ev('#M.deleted'), 0)                               # ignored

    def test_quest_items_first_then_upgrades_then_worth_one_click_each(self):
        self.full(open_=False, victim_value=1, second=2,
                  loot="{{itemID = 4306, count = 1}, {itemID = 2770, count = 1}, {itemID = 2835, count = 1, quest = true}}")
        self.run_lua("NS2.ExecItems.lootUpgrade = function(key) return key == '2770' and 'trinket' or nil end")
        self.run_lua("M.fire('LOOT_OPENED'); M.advance(1)")
        self.assertEqual(self.text('verdict'), 'Take it: 2 clicks')              # two stacks may go
        self.assertIn('Rough Stone', self.line(1))
        self.assertIn('for a quest', self.line(1))
        self.assertIn('Copper Ore', self.line(2))
        self.assertIn('upgrade: trinket', self.line(2))
        self.assertIn('Leave', self.line(3))
        self.assertIn('Silk Cloth', self.line(3))
        self.assertIn('nothing in your bags can go', self.line(3))
        self.run_lua(f'{self.BF}.press(); M.advance(2)')                         # one click a piece
        self.assertEqual(self.ev('M.deleted[1]'), 90202)
        self.assertTrue(self.ev('M.loot[3].taken'))                              # the quest item first
        self.assertTrue(self.shown())
        self.assertEqual(self.text('verdict'), 'Take it: 1 click')
        self.run_lua(f'{self.BF}.press(); M.advance(2)')
        self.assertEqual(self.ev('M.deleted[2]'), 90201)
        self.assertEqual(self.ev('M.lootCalls[1]'), 3)
        self.assertEqual(self.ev('M.lootCalls[2]'), 2)                           # then the upgrade
        self.assertEqual(self.ev('M.lootClosed'), 1)                             # Silk Cloth: nothing else can go
        self.assertIn('Bags full: left Silk Cloth', self.said())

    def test_loot_worth_less_than_anything_closes_the_loot_with_a_line(self):
        self.full(victim_value=50)
        self.assertFalse(self.shown())                                           # BAG-20, BAG-19c
        self.assertEqual(self.ev('M.lootClosed'), 1)
        self.assertIn('Bags full: left Linen Cloth', self.said())
        self.assertIn('worth less than anything in your bags', self.said())

    def test_in_gamepad_style_the_loot_window_is_his_to_close(self):
        # OTHER-14f (11-22: in the dungeon the game switched his partner's addon off; her interface is in gamepad style)
        self.run_lua("Enum = Enum or {}; Enum.InputDeviceInterfaceType = {Mkb = 0, Gamepad = 1}"
                     "; C_InputInterfaceStyle = {GetCurrentStyle = function() return 1 end}")
        self.full(victim_value=50)
        self.assertFalse(self.shown())
        self.assertEqual(self.ev('M.lootClosed'), 0)
        self.assertIn('Bags full: left Linen Cloth', self.said())

    def test_opened_again_it_offers_move_on_instead(self):
        self.full(victim_value=50)
        self.run_lua("M.loot = {{itemID = 2589, count = 1}}; M.fire('LOOT_OPENED'); M.advance(1)")
        self.assertEqual(self.ev('M.lootClosed'), 1)
        self.assertTrue(self.shown())
        self.assertEqual(self.text('verdict'), 'Move on: not worth taking')
        self.assertFalse(self.ev(f'{self.BF}.frame.go:IsShown()'))
        self.assertIn('worth less than Ragged Hide', self.line(1))
        self.run_lua(f'{self.BF}.moveOn()')
        self.assertEqual(self.ev('M.lootClosed'), 2)
        self.assertFalse(self.shown())

    def test_the_loot_stays_open_while_coin_is_in_it(self):
        self.full(victim_value=50, loot="{{itemID = 2589, count = 1}, {kind = 2}}")
        self.assertEqual(self.ev('M.lootClosed'), 0)
        self.assertTrue(self.shown())
        self.assertEqual(self.text('verdict'), 'Move on: not worth taking')

    def test_after_the_quest_piece_the_rest_not_worth_it_closes_the_loot(self):
        self.full(victim_value=1, second=50, loot="{{itemID = 2589, count = 1}, {itemID = 2835, count = 1, quest = true}}")
        self.assertIn('Leave', self.line(2))
        self.run_lua(f'{self.BF}.press(); M.advance(2)')
        self.assertTrue(self.ev('M.loot[2] == nil or M.loot[2].taken'))
        self.assertEqual(self.ev('M.lootClosed'), 1)
        self.assertIn('Bags full: left Linen Cloth', self.said())

    def test_quest_loot_always_has_the_button(self):
        self.full(victim_value=50, loot="{{itemID = 2835, count = 1, quest = true}}")
        self.assertTrue(self.ev(f'{self.BF}.frame.go:IsShown()'))               # BAG-21

    def test_no_window_when_the_loot_stacks_onto_a_held_stack(self):
        self.login("M.fill(15); M.bags[0][16] = {itemID = 2589, count = 5}; M.loot = {{itemID = 2589, count = 1}}")
        self.run_lua("M.fire('LOOT_OPENED'); M.advance(0.3)")
        self.assertFalse(self.shown())                                           # Q-LOOT-04

    def test_the_game_saying_the_bags_are_full_with_no_loot_window_makes_room(self):
        self.full(loot='{}')
        self.assertFalse(self.shown())
        self.run_lua("M.fire('UI_ERROR_MESSAGE', 3, 'Inventory is full.'); M.advance(1)")
        self.assertTrue(self.shown())
        self.assertEqual(self.text('verdict'), 'Make room: 1 click')
        self.assertEqual(self.text('goText'), 'Destroy')
        self.run_lua(f'{self.BF}.press(); M.advance(1)')
        self.assertEqual(self.ev('M.deleted[1]'), 90202)

    def test_keep_instead_puts_it_in_the_holding_bin_and_the_next_goes(self):
        self.full()
        self.run_lua(f'{self.BF}.keep()')
        self.assertTrue(self.ev("NS2.Hold.isHeld('90202')"))
        self.assertIn('Broken Fang', self.line(1))

    def test_the_loot_events_are_kept_for_send_debug(self):
        self.full()
        evs = self.ev(f"(function() local t = {{}} for _, e in ipairs({self.BF}.debug()) do t[#t + 1] = e.ev end return table.concat(t, ',') end)()")
        self.assertIn('LOOT_OPENED', evs)
        self.assertIn('shown', evs)


class MailAlikeTests(ActCase):
    def test_alike_returned_auctions_are_all_collected(self):
        # 11-19 (Ashgrove: "even with empty bags its stopping short collecting mail"): four "Auction expired" mails of one
        # item share a signature; each is taken
        self.login("""M.inbox = {}
            for i = 1, 5 do M.inbox[i] = {sender = 'Alliance Auction House', subject = 'Auction expired: Ragged Hide',
                money = 0, items = {{90202, 1}}} end""")
        self.mailbox()
        self.run_lua("NS2.ExecMail.collect(); M.settle(); M.advance(10); M.settle()")
        self.assertEqual(self.ev('#M.inbox'), 0)
        self.assertEqual(self.ev('#M.takes'), 5)


class TrainerTests(ActCase):
    def test_one_press_learns_every_lesson_the_purse_covers_last_first(self):
        self.login("""
            M.trainer = {{name = 'Rejuvenation', category = 'available', cost = 1800, level = 12},
                         {name = 'Mark of the Wild', category = 'available', cost = 2200, level = 12},
                         {name = 'Thorns', category = 'available', cost = 100000, level = 12},
                         {name = 'Moonfire', category = 'unavailable', cost = 500, level = 14}}
        """)
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        row = "{kind = 'train', title = 'Train level 12 spells', steps = {{place = {kind = 'trainer', npc = 295}}}}"
        self.assertEqual(self.ev(f'T.press({row})'), 'acting')
        self.run_lua('M.settle()')
        self.assertEqual(self.ev('M.trained[1]'), 'Mark of the Wild')    # Q-SPELL-06: the last index first
        self.assertEqual(self.ev('M.trained[2]'), 'Rejuvenation')
        self.assertEqual(self.ev('#M.trained'), 2)                        # TRAIN-05: what the purse covers
        self.assertTrue(self.ev(f"ArthasForever2DB.facts.spells['{KEY}'].v.known['Rejuvenation']"))   # TRAIN-07
        said = self.said()
        self.assertIn('Learned Mark of the Wild, Rejuvenation for 40s', said)
        self.assertIn('Thorns', said)

    def test_another_trainer_teaches_nothing(self):
        self.login("M.trainer = {{name = 'Rejuvenation', category = 'available', cost = 1800, level = 12}}")
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        row = "{kind = 'train', title = 'Train level 12 spells', steps = {{place = {kind = 'trainer', npc = 999}}}}"
        self.assertEqual(self.ev(f'T.press({row})'), 'away')              # TRAIN-06
        self.assertEqual(self.ev('#M.trained'), 0)


    def test_any_trainer_of_his_class_on_the_rows_list_teaches(self):
        # QUEST-19a: the row lists his class's trainers; the errands pick one, the press works at whichever it is
        self.login("M.trainer = {{name = 'Rejuvenation', category = 'available', cost = 1800, level = 12}}")
        self.run_lua("M.fire('TRAINER_SHOW'); M.advance(1)")
        npc = self.ev("NS2.Act.npcId('trainer')")
        row = (f"{{kind = 'train', title = 'Train level 12 spells', steps = {{{{place = {{kind = 'trainer', "
               f"npcs = {{4217, {npc}}}}}}}}}}}")
        self.assertEqual(self.ev(f'T.press({row})'), 'acting')
        row2 = "{kind = 'train', title = 'Train level 12 spells', steps = {{place = {kind = 'trainer', npcs = {4217, 5504}}}}}"
        self.assertEqual(self.ev(f'T.press({row2})'), 'away')             # TRAIN-06: not one of his


class BridgeTests(ActCase):
    def test_house_rows_go_to_the_house(self):
        self.login()
        self.run_lua("NS2.House = {label = function() return 'Post 3', 'ready' end, press = function() return 'posting' end}")
        text, state = self.ev("NS2.Act.label({kind = 'house-sell', title = 'Post 3 at the house', steps = {}})")
        self.assertEqual((text, state), ('Post 3', 'ready'))
        self.assertEqual(self.ev("T.press({kind = 'house-buy', title = 'Buy', steps = {}})"), 'posting')

    def test_a_greyed_row_is_never_the_buttons(self):
        self.login()
        _, state = self.ev("NS2.Act.label({kind = 'vendor-sell', title = 'Sell junk', grey = 'Not here', steps = {}})")
        self.assertEqual(state, 'grey')
        self.assertEqual(self.ev("T.press({kind = 'vendor-sell', title = 'Sell junk', grey = 'Not here', steps = {}})"), 'grey')

    def test_log_into_only_informs(self):
        self.login()
        _, state = self.ev("NS2.Act.label({kind = 'login', title = 'Log into Tidwell', steps = {}})")
        self.assertEqual(state, 'grey')

    def test_a_stop_whose_doing_is_his_leads_the_button_while_he_is_away(self):
        # UI-08b (11-20, Sparkwright: "i have 1 book i can turn in and it didn't send me to the book")
        self.login()
        book = ("{id = 'book', kind = 'goto', n = 1, title = 'Turn in 1 library book to Garion Wendell', "
                "placeName = 'Garion Wendell', place = {wx = 1000, wy = 1000, continent = 0}, steps = {}}")
        note = "{id = 'note', kind = 'remind', title = 'Copper Ore up 34% this week: worth mining', steps = {}}"
        text, state = self.ev(f"NS2.Act.label({book})")
        self.assertEqual((text, state), ('Turn in 1 library book to Garion Wendell', 'ready'))
        self.assertEqual(self.ev(f'T.press({book})'), 'away')
        self.run_lua(f"NS2.Companion.update({{town = 'Stormwind City', inTown = true, rows = {{{note}, {book}}}, stops = {{}},"
                     " nextCity = 0, left = 2, header = 'Stormwind City'})")
        self.assertEqual(self.ev('NS2.Companion.buttonRow().id'), 'book')
        # beside him (the mock stands at 5000, 4000): "Talk to Garion Wendell", greyed
        here = book.replace('wx = 1000, wy = 1000', 'wx = 5000, wy = 4000')
        text, state = self.ev(f"NS2.Act.label({here})")
        self.assertEqual((text, state), ('Talk to Garion Wendell', 'grey'))

    def test_the_vendor_list_puts_the_most_worth_first(self):
        self.login("""
            M.bags[0][1] = {itemID = 90202, count = 1}; M.bags[0][2] = {itemID = 90202, count = 9}
            T.fates['90202'] = {fate = 'vendor'}
        """)
        self.run_lua("T.list = NS2.Act.list(T.row('vendor-sell'))")
        self.assertEqual(self.ev('T.list[1].count'), 9)                   # SELL-09
        self.assertEqual(self.ev('T.list[1].value'), 63)


if __name__ == '__main__':
    unittest.main()
