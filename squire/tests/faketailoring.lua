-- Bags put on, for ForeverSquire's tests (Foundation/GameTailoring.lua), run after fakegame.lua:
--   fake.bagSizes[id]   the slots a bag item gives once it is put on (else 10)
-- A worn bag is fake.bags[b] with fake.equip[30 + b] = {id} (fakegame's ContainerIDToInventoryID is 30 + b). PutItemInBag
-- lays the cursor's bag in an empty bag slot; PickupBagFromSlot lifts an empty worn bag, which the next
-- PickupContainerItem lays in a free slot. Both go to fake.acts.
fake.bagSizes = {}

local function layBag(inv)
    local cur = fake.cursor
    local b = inv - 30
    fake.acts[#fake.acts + 1] = {'putBag', cur.e.id, b}
    local src = fake.bags[cur.b] or fake.bank[cur.b]
    if src then src.items[cur.slot] = nil end
    fake.bags[b] = {size = fake.bagSizes[cur.e.id] or 10, family = 0, items = {}}
    fake.equip[inv] = {id = cur.e.id}
    fake.cursor = nil
end
-- BAG-17b: a bag in fake.bindOnEquip raises the game's bind box (EQUIP_BIND, its data 0 as in his game, 12-14), the bag
-- kept on the cursor; EquipPendingItem lays it in its slot; CancelPendingEquip, or a ClearCursor under the box (Q-ITEM-28a:
-- the box's own cancel), leaves it in its bag
fake.pendingBag = nil
local function bagBox(show)
    local f = StaticPopup1
    if not f or f.shown == show then return end
    f.shown = show
    for _, fn in ipairs(f.hooks[show and 'OnShow' or 'OnHide'] or {}) do fn(f) end
end
function PutItemInBag(inv)
    local cur = fake.cursor
    if not cur or cur.fromSlot then return end
    local b = inv - 30
    if fake.bags[b] and (fake.bags[b].size or 0) > 0 then return end           -- a bag is there: refused
    if fake.bindOnEquip and fake.bindOnEquip[cur.e.id] and not fake.pendingBag then
        fake.acts[#fake.acts + 1] = {'bindBox', cur.e.id, b}
        fake.pendingBag = inv
        StaticPopup1.which, StaticPopup1.data = 'EQUIP_BIND', 0
        bagBox(true)
        return
    end
    layBag(inv)
end
local equipPending, cancelPending, clearCursor = EquipPendingItem, CancelPendingEquip, ClearCursor
function EquipPendingItem(slot)
    local inv = fake.pendingBag
    if not inv then return equipPending(slot) end
    fake.pendingBag = nil
    fake.acts[#fake.acts + 1] = {'equipPending', slot}
    if fake.cursor then layBag(inv) end
    bagBox(false)
end
function CancelPendingEquip(slot)
    if not fake.pendingBag then return cancelPending(slot) end
    fake.pendingBag = nil
    fake.acts[#fake.acts + 1] = {'cancelPending', slot}
    bagBox(false)
end
function ClearCursor()
    if fake.pendingBag then CancelPendingEquip(0) end
    return clearCursor()
end

function PickupBagFromSlot(inv)
    local c, e = fake.bags[inv - 30], fake.equip[inv]
    if not (c and e) or next(c.items or {}) then return end
    fake.cursor = {fromSlot = inv, e = {id = e.id, count = 1}, n = 1}
end

local pick = C_Container.PickupContainerItem
C_Container.PickupContainerItem = function(b, slot)
    local cur = fake.cursor
    if cur and cur.fromSlot then
        local c = fake.bags[b] or fake.bank[b]
        if not c or c.items[slot] then return end
        fake.acts[#fake.acts + 1] = {'bagOff', cur.e.id, b, slot}
        c.items[slot] = {id = cur.e.id, count = 1}
        fake.bags[cur.fromSlot - 30] = nil
        fake.equip[cur.fromSlot] = nil
        fake.cursor = nil
        return
    end
    return pick(b, slot)
end
