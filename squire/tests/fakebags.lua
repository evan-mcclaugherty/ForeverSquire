-- Bags and the bank for ForeverSquire's tests (Foundation/GameBags.lua), run after fakegame.lua:
--   fake.sorts            how many times the game's Clean Up ran (C_Container.SortBags records it, moves nothing)
--   fake.openBags()       the player opens his bags (the game's ToggleBackpack, which the adapter hooks: Q-BAG-13)
--   fake.installBankBags() bank bag slots (Classic: containers 6..11, inventory slot 30 + id): PutItemInBag lays the
--                         cursor's bag in an empty one, PickupBagFromSlot lifts an empty one, which the next
--                         PickupContainerItem lays in a free slot (call it in a test's setUp: it wraps what the other
--                         fakes made of those calls)
--   fake.popups           the game's popups shown (StaticPopup_Show), by name
fake.sorts, fake.popups = 0, {}
if not C_Container.SortBags then
    C_Container.SortBags = function() fake.sorts = fake.sorts + 1 end
end
for _, name in ipairs({'OpenAllBags', 'ToggleAllBags', 'OpenBackpack', 'ToggleBackpack', 'OpenBag', 'ToggleBag'}) do
    if not _G[name] then _G[name] = function() end end
end
function fake.openBags() ToggleBackpack() end
StaticPopupDialogs = StaticPopupDialogs or {}
StaticPopupDialogs.CONFIRM_BUY_BANK_SLOT = StaticPopupDialogs.CONFIRM_BUY_BANK_SLOT or {text = 'Buy a bank slot?'}
if not StaticPopup_Show then
    function StaticPopup_Show(which) fake.popups[#fake.popups + 1] = which end
end

function fake.installBankBags()
    local put, lift, pick = PutItemInBag, PickupBagFromSlot, C_Container.PickupContainerItem
    local function bankSlot(inv) local b = inv - 30; if b >= 6 and b <= 11 then return b end end
    PutItemInBag = function(inv)
        local b = bankSlot(inv)
        if not b then if put then return put(inv) end return end
        local cur = fake.cursor
        if not cur or cur.fromSlot or cur.fromBank then return end
        if fake.bank[b] and (fake.bank[b].size or 0) > 0 then return end             -- a bag is there: refused
        fake.acts[#fake.acts + 1] = {'putBankBag', cur.e.id, b}
        local src = fake.bags[cur.b] or fake.bank[cur.b]
        if src then src.items[cur.slot] = nil end
        fake.bank[b] = {size = (fake.bagSizes and fake.bagSizes[cur.e.id]) or 10, family = 0, items = {}}
        fake.equip[inv] = {id = cur.e.id}
        fake.cursor = nil
    end
    PickupBagFromSlot = function(inv)
        local b = bankSlot(inv)
        if not b then if lift then return lift(inv) end return end
        local c, e = fake.bank[b], fake.equip[inv]
        if not (c and e) or next(c.items or {}) then return end
        fake.cursor = {fromBank = inv, e = {id = e.id, count = 1}, n = 1}
    end
    C_Container.PickupContainerItem = function(b, slot)
        local cur = fake.cursor
        if cur and cur.fromBank then
            local c = fake.bags[b] or fake.bank[b]
            if not c or c.items[slot] then return end
            fake.acts[#fake.acts + 1] = {'bankBagOff', cur.e.id, b, slot}
            c.items[slot] = {id = cur.e.id, count = 1}
            fake.bank[cur.fromBank - 30] = nil
            fake.equip[cur.fromBank] = nil
            fake.cursor = nil
            return
        end
        return pick(b, slot)
    end
end
