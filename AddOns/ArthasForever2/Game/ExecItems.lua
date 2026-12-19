-- ExecItems: one item where he stands. Put on (equip), a spare bag into an empty bag slot (BAG-17),
-- open and disenchant through the secure big button (UI-09), destroy inside his click (BAG-28), and his
-- click on loot with the bags full (BAG-19..27). Also Merchant's Favor: the reader of each character's
-- Favor and Commerce Authority standing (CRATE-18) and of what vendors ask in Favor (CRATE-22), and a
-- recipe bought for Favor at the open Favor vendor (CRATE-19).
local _, NS = ...
local G, U, A = NS.Game, NS.U, NS.Act
local I = {said = {}}
NS.ExecItems = I

I.BIND_ANSWER = 4       -- Q-ITEM-22: seconds after our own "Put on" press
I.LOOT_AFTER = 0.3      -- Q-LOOT-03: the freed slot needs a moment before the loot can go in
I.RARE = 3              -- BAG-24: blue or better is never destroyed

-- The first of a row's stacks still in its bag slot, unlocked (Q-BAG-07). Only the planned slot: a
-- copy of the same item elsewhere may be one the plan keeps.
local function firstHere(row, test, places)
    places = places or {bags = true}
    for _, s in ipairs(row.steps or {}) do
        local _, place, bag, slot = A.parse(s.stack)
        if places[place] and (place ~= 'bank' or A.up('bank')) then
            local it = A.slot(bag, slot)
            if it and it.key == s.item and not it.locked and (not test or test(s, it, bag, slot)) then
                return s, bag, slot, it
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Put on.
local function isAmmo(item) local i = A.info(item); return i ~= nil and i.class == 6 end
local function isGear(item) local i = A.info(item); return i ~= nil and (i.class == 2 or i.class == 4) end
-- Q-ITEM-21: with no slot the game picks one (a ring over the better ring), so the gear rules' slot is
-- used: a step's equipSlot, else NS.Gear.slotFor(item, link), which also weighs the piece again at the
-- moment of acting (GEAR-10): a gear piece it no longer puts on is left alone.
local function targetSlot(s)
    if s.equipSlot then return s.equipSlot end
    if NS.Gear and NS.Gear.slotFor then
        local ok, slot = pcall(NS.Gear.slotFor, s.item, s.link)
        if ok and slot then return slot end
        if ok and isGear(s.item) then return nil, 'no longer an upgrade' end
    end
end

A.define{name = 'equip', events = {'PLAYER_EQUIPMENT_CHANGED', 'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 4, retries = 0,
    check = function(s)
        if G.inCombat() then return false, 'in combat' end
        local it = A.slot(s.bag, s.slot)
        if not it or it.key ~= s.item then return false, 'moved' end
        if it.locked then return false, 'locked' end
        s.link = it.link
        local slot, no = targetSlot(s)
        if no then return false, no end
        s.equipSlot = slot
        return true
    end,
    -- Q-ITEM-28 (11-21, Tidwell in Stormwind: a press on "Put on Hillman's Cloak" and the game crashed at once, an access
    -- violation inside Forever's Wow_loader.dll, as on 11-10 and 11-17): the piece is put on as his hands do it, picked
    -- up from its bag slot and laid in its gear slot (PickupContainerItem, EquipCursorItem), never by its link (a crafted
    -- piece's link carries its maker: "Player-6929-..."); safe with a vendor open (no use of the item, UI-41). Only where
    -- the client lacks EquipCursorItem, by the item's number.
    act = function(s)
        I.asked = {at = A.clock(), name = s.name, step = s}
        local slot = s.equipSlot
        if slot and type(rawget(_G, 'EquipCursorItem')) == 'function' then
            G.call('ClearCursor')
            G.call('C_Container.PickupContainerItem', s.bag, s.slot)
            local asked = I.bindSeen
            G.call('EquipCursorItem', slot)
            -- Q-ITEM-28a (11-22, Idlewood in Darnassus: "not equipping the cloak todo is telling me to equip"; each press the
            -- game's bind box came up and was cancelled in the same instant): a piece that binds when worn waits on the
            -- cursor while the game asks, and clearing the cursor cancelled it. Cleared only when no box was raised.
            if I.bindSeen ~= asked or I.bindUp() then
                local K = NS.Craft
                if K and K.note then pcall(K.note, 'bind box up: the cursor left for his answer', tostring(s.name)) end
            elseif G.call('CursorHasItem') then
                G.call('ClearCursor')                                                   -- refused: back in its slot
            end
        elseif slot then
            local equip = (C_Item and C_Item.EquipItemByName) or _G.EquipItemByName
            if equip then pcall(equip, U.itemId(s.item), slot) end
        elseif not A.counterOpen() then G.call('C_Container.UseContainerItem', s.bag, s.slot) end   -- Q-UNSURE-10; UI-41
    end,
    confirm = function(s)
        if s.bindAsked then return true end                                        -- the game asks him; his answer
        local it = A.slot(s.bag, s.slot)
        if not it or it.key ~= s.item then return true end
    end,
    after = function(s, result) if result == 'done' and not s.bindAsked then A.say('Put on ' .. tostring(s.name) .. '.') end end,
    say = function(s, why) return 'Could not put on ' .. tostring(s.name) .. ' (' .. why .. ').' end,
}

-- Q-ITEM-22, UI-10: a piece that binds when worn asks first. With a profession window open that box
-- closes before it can be answered, so within 4 s of our own "Put on" press the press is the answer.
-- With no profession window the game's own box stays for him (UI-10 names only that case).
local function onBind(_, slot)
    local a = I.asked
    if not a or A.clock() - a.at > I.BIND_ANSWER then return end
    I.asked = nil
    if a.step then a.step.bindAsked = true end
    if not A.open.tradeskill or G.gamepadUI() then return end              -- OTHER-14f: his box to answer
    local accept = _G.EquipPendingItem
    if type(accept) ~= 'function' then return end
    pcall(accept, slot)
    for _, which in ipairs({'EQUIP_BIND', 'AUTOEQUIP_BIND', 'EQUIP_BIND_TRADEABLE'}) do
        if _G.StaticPopup_Hide then pcall(_G.StaticPopup_Hide, which) end
    end
    A.say('Put on ' .. tostring(a.name) .. ': it is bound to you now.')
end
for _, e in ipairs({'EQUIP_BIND_CONFIRM', 'AUTOEQUIP_BIND_CONFIRM', 'EQUIP_BIND_TRADEABLE_CONFIRM'}) do A.on(e, onBind) end

-- UI-10a (11-20, Ironforge: "the equipping this item will bind to you button flashed then went away.... and repeated
-- that cycle many times. if i don't move my mouse it stays on the screen longer"): the bind box's life in the craft
-- trace for Send debug: each ask from the game, each show and hide of the box with the code that hid it, each pending
-- equip answered or cancelled and by what, each equip call and who made it, and a bag sort or a cursor clear while the
-- box is up.
local BIND = {EQUIP_BIND = true, AUTOEQUIP_BIND = true, EQUIP_BIND_TRADEABLE = true, EQUIP_BIND_REFUNDABLE = true}
local function note(ev, d) local K = NS.Craft; if K and K.note then pcall(K.note, ev, d) end end
-- the code that made the call: the first file on the stack that is not this one (a game file, another addon, or ours)
local function who()
    local ds = rawget(_G, 'debugstack')
    if type(ds) ~= 'function' then return '?' end
    local ok, s = pcall(ds, 2, 12, 0)
    if not ok or type(s) ~= 'string' then return '?' end
    for addon, file, line in s:gmatch('AddOns[/\\]([^/\\]+)[/\\]([^:%]"]+)[:"%]]*(%d*)') do
        if not (addon == 'ArthasForever2' and file:find('ExecItems', 1, true)) then
            return addon .. '/' .. file .. (line ~= '' and (':' .. line) or '')
        end
    end
    return 'the game'
end
function I.bindUp()
    for i = 1, 4 do
        local f = rawget(_G, 'StaticPopup' .. i)
        if type(f) == 'table' and BIND[f.which or ''] and f.IsShown and f:IsShown() then return true end
    end
    return false
end
for _, e in ipairs({'EQUIP_BIND_CONFIRM', 'AUTOEQUIP_BIND_CONFIRM', 'EQUIP_BIND_TRADEABLE_CONFIRM'}) do
    A.on(e, function(_, slot) I.bindSeen = (I.bindSeen or 0) + 1; note(e, slot) end)      -- Q-ITEM-28a
end
local bindHooked = false
function I.hookBind()
    if bindHooked or type(hooksecurefunc) ~= 'function' then return end
    bindHooked = true
    for i = 1, 4 do
        local f = rawget(_G, 'StaticPopup' .. i)
        if type(f) == 'table' and type(f.HookScript) == 'function' then
            pcall(f.HookScript, f, 'OnShow', function(self) if BIND[self.which or ''] then note('bind box shown', self.which) end end)
            pcall(f.HookScript, f, 'OnHide', function(self) if BIND[self.which or ''] then note('bind box hidden', 'by ' .. who()) end end)
        end
    end
    local function hook(tbl, fn, label, onlyBind)
        local host = tbl or _G
        if type(host) == 'table' and type(rawget(host, fn)) == 'function' then
            pcall(hooksecurefunc, host, fn, function(x)
                if onlyBind and not I.bindUp() then return end
                note(label, tostring(x) .. ' by ' .. who())
            end)
        end
    end
    hook(nil, 'EquipPendingItem', 'EquipPendingItem')
    hook(nil, 'CancelPendingEquip', 'CancelPendingEquip')
    hook(nil, 'EquipItemByName', 'EquipItemByName')
    hook(rawget(_G, 'C_Item'), 'EquipItemByName', 'C_Item.EquipItemByName')
    hook(nil, 'ClearCursor', 'ClearCursor with the bind box up', true)
    hook(rawget(_G, 'C_Container'), 'SortBags', 'SortBags')
    hook(nil, 'StaticPopup_Hide', 'StaticPopup_Hide', true)
end
A.on('PLAYER_LOGIN', function() pcall(I.hookBind) end)

-- Bag items only his own click may use (Q-SEC-12): better ammunition into the ammo slot (FIGHT-20) and a
-- crate filled with its bundle (CRATE-14). The row's code only aims the button.
local function useSecure(missing)
    return {
        label = function(row) return row.title, 'ready' end,
        secure = function(row)
            local _, bag, slot = firstHere(row)
            if bag then return {type = 'item', item = bag .. ' ' .. slot} end
        end,
        press = function(row, secured)
            if secured then return 'secure' end
            if not firstHere(row) then return 'skip', missing end
            return 'secure'
        end,
    }
end
A.kind('ammo-slot', useSecure('The ammunition is not in your bags'))
A.kind('fill', useSecure('The crate is not in your bags'))

A.kind('equip', {defs = {'equip'},
    label = function(row) return row.title, 'ready' end,
    -- Better ammunition goes in the ammo slot only from his click (Q-SEC-12, FIGHT-20).
    secure = function(row)
        local s, bag, slot = firstHere(row)
        if s and isAmmo(s.item) then return {type = 'item', item = bag .. ' ' .. slot} end
    end,
    press = function(row)
        local s, bag, slot = firstHere(row)
        if not s then return 'skip', 'It is not in your bags' end
        if isAmmo(s.item) then return 'secure' end
        return NS.Exec.press('equip', {item = s.item, name = s.name, bag = bag, slot = slot, equipSlot = s.equipSlot})
    end,
})

---------------------------------------------------------------------------------------------------
-- A spare bag goes on (BAG-17): into an empty bag slot, a reagent bag into the reagent slot, and at an
-- open bank into a bought bank-bag slot that holds no bag. Over a smaller bag: 'swap-bag' below (BAG-17a).
local function isReagentBagItem(item) local i = A.info(item); return i ~= nil and i.class == 1 and i.sub == 11 end   -- Q-BAG-03
function I.bagTarget(s)
    if s.want and not s.bank and s.want > 0 and A.size(s.want) == 0 then return s.want end   -- the rules' slot
    if s.want and s.bank and A.up('bank') and A.size(s.want) == 0 then return s.want end      -- BANK-18a: the bank's
    if s.bank then
        if not A.up('bank') then return nil end
        local owned = G.call('GetNumBankSlots')
        if type(owned) ~= 'number' then return nil end                 -- the client cannot say which are bought
        local first = (NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4) + 1
        for bag = first, first + owned - 1 do if A.size(bag) == 0 then return bag end end
        return nil
    end
    if isReagentBagItem(s.item) then
        local r = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag or 5
        if (NUM_TOTAL_EQUIPPED_BAG_SLOTS or 0) >= r and A.size(r) == 0 then return r end
        return nil
    end
    for bag = 1, (NUM_BAG_SLOTS or 4) do if A.size(bag) == 0 then return bag end end
end

A.define{name = 'equip-bag', events = {'BAG_UPDATE_DELAYED', 'PLAYER_EQUIPMENT_CHANGED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 3, retries = 0,
    check = function(s)
        if G.inCombat() then return false, 'in combat' end
        local it = A.slot(s.bag, s.slot)
        if not it or it.key ~= s.item then return false, 'moved' end
        if it.locked then return false, 'locked' end
        if A.cursor() then return false, 'the cursor holds something' end
        s.target = I.bagTarget(s)
        if not s.target then return false, 'no empty bag slot' end
        return true
    end,
    act = function(s)
        local inv = G.call('C_Container.ContainerIDToInventoryID', s.target) or G.call('ContainerIDToInventoryID', s.target)
        if inv and type(_G.PutItemInBag) == 'function' then
            G.call('C_Container.PickupContainerItem', s.bag, s.slot)
            G.call('PutItemInBag', inv)
            if A.cursor() then                                                     -- Q-BAG-11
                G.call('ClearCursor')
                -- Q-UNSURE-10 (11-16): the reagent slot refused the drop twice ("Could not put on Linen
                -- Reagent Bag (refused)"); the old addon's way, using the bag as his right-click does,
                -- puts it in the slot the game picks. Never at an open bank (a use there banks it).
                if not A.counterOpen() then G.call('C_Container.UseContainerItem', s.bag, s.slot)   -- UI-41
                else s.refused = true end
            end
        elseif not A.counterOpen() then
            G.call('C_Container.UseContainerItem', s.bag, s.slot)                  -- Q-UNSURE-10
        else
            s.refused = true
        end
    end,
    confirm = function(s)
        if s.refused then return false, 'refused' end
        local it = A.slot(s.bag, s.slot)
        if not it or it.key ~= s.item then return true end
    end,
    after = function(s, result) if result == 'done' then A.say('Put on ' .. tostring(s.name) .. '.') end end,
    say = function(s, why) return 'Could not put on ' .. tostring(s.name) .. ' (' .. why .. ').' end,
}

-- 'equip-bag' (BAG-17) carries the bag slot the rules chose in its `bag`; 'bank-bag' (BANK-18) goes into
-- a bought bank-bag slot at the open bank, from the bags or the bank.
local function bagHandler(bank)
    local places = bank and {bags = true, bank = true} or nil
    local function stepOf(row)
        local s, bag, slot = firstHere(row, nil, places)
        if not s then return nil end
        return {item = s.item, name = s.name, bag = bag, slot = slot, bank = bank or nil,
            want = ((not bank and s.kind == 'equip-bag') or (bank and (s.over or 0) > 0)) and tonumber(s.bag) or nil}
    end
    -- BANK-18a (11-23, the whole-process review, "build the swap at the bank"): the rules' bank bag slot holds a smaller
    -- bag: swapped as BAG-17a swaps the bags, its things into the bank first
    local function bankSwap(st)
        return bank and st and st.want and A.up('bank') and A.size(st.want) > 0 or false
    end
    return {defs = {'equip-bag', 'bag-move', 'bag-off'},
        label = function(row)
            if bank and not A.up('bank') then return row.title, 'ready' end
            local st = stepOf(row)
            if bankSwap(st) then
                local inside, room = I.swapRoom(st.want, true)
                if room < inside + 1 then
                    return string.format('%s: %d more free slots needed', row.title, inside + 1 - room), 'grey'
                end
                return row.title, 'ready'
            end
            if st and not I.bagTarget(st) then
                return bank and 'No empty bank bag slot' or 'No empty bag slot: swap it in by hand', 'grey'
            end
            return row.title, 'ready'
        end,
        press = function(row)
            if bank and not A.up('bank') then return 'away', 'Go to the bank' end
            local st = stepOf(row)
            if not st then return 'skip', 'It is not in your bags' end
            if bankSwap(st) then
                local inside, room = I.swapRoom(st.want, true)
                if room < inside + 1 then return 'skip', 'Not enough free slots to empty the old bank bag' end
                return I.swapRun({item = st.item, name = st.name, bag = st.bag, slot = st.slot, target = st.want, bank = true})
            end
            return NS.Exec.press('equip-bag', st)
        end,
    }
end
A.kind('equip-bag', bagHandler(false))
A.kind('bank-bag', bagHandler(true))

---------------------------------------------------------------------------------------------------
-- BAG-17a (11-23, Ashgrove: "The way you equip a bag is by UNLOADIING the contents of the lowest slot bag either into
-- the bank or into other empty slots in your OTHER bags. then you move the quipped old bag into either the bank or
-- other bags, then you finally equip the new bag"): a bigger bag over a smaller one in one press. Each thing in the
-- old bag goes to a free slot of another ordinary bag (at the open bank, into the bank once the bags are full), then
-- the empty old bag the same way, then the new bag into the emptied bag slot.
local function invOf(bag)
    return G.call('C_Container.ContainerIDToInventoryID', bag) or G.call('ContainerIDToInventoryID', bag)
end

-- The ordinary containers a swap may move things to, outside bag `skip`: the bags first (the bank's first for a bank
-- bag, BANK-18a), then the open bank's.
local function swapHomes(skip, bankFirst)
    local bags, bank = {}, {}
    for _, b in ipairs(A.bags()) do if b ~= skip and A.ordinary(b) then bags[#bags + 1] = b end end
    if A.up('bank') then
        for _, b in ipairs(A.bankBags()) do
            local _, family = G.call('C_Container.GetContainerNumFreeSlots', b)
            if b ~= skip and (family or 0) == 0 then bank[#bank + 1] = b end
        end
    end
    local out = {}
    for _, list in ipairs(bankFirst and {bank, bags} or {bags, bank}) do
        for _, b in ipairs(list) do out[#out + 1] = b end
    end
    return out
end

-- A free ordinary slot outside bag `skip`.
function I.freeOutside(skip, bankFirst)
    for _, bag in ipairs(swapHomes(skip, bankFirst)) do
        for slot = 1, A.size(bag) do if not A.slot(bag, slot) then return bag, slot end end
    end
end

-- How many things bag `bag` holds now, and how many free slots there are outside it (the bank's too when open).
function I.swapRoom(bag, bankFirst)
    local inside = 0
    for slot = 1, A.size(bag) do if A.slot(bag, slot) then inside = inside + 1 end end
    local room = 0
    for _, b in ipairs(swapHomes(bag, bankFirst)) do
        for slot = 1, A.size(b) do if not A.slot(b, slot) then room = room + 1 end end
    end
    return inside, room
end

A.define{name = 'bag-move', events = {'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED', timeout = 3, retries = 0,
    check = function(s)
        if G.inCombat() then return false, 'in combat' end
        local it = A.slot(s.bag, s.slot)
        if not it then return false, 'moved' end
        if it.locked or A.cursor() then return false, 'locked' end
        s.key = it.key
        s.tb, s.ts = I.freeOutside(s.skip, s.bankFirst)
        if not s.tb then return false, 'no free slot' end
        return true
    end,
    act = function(s) s.refused = not A.pickTo(s.bag, s.slot, s.tb, s.ts) end,
    confirm = function(s)
        if s.refused then return false, 'refused' end
        local it = A.slot(s.tb, s.ts)
        if it and it.key == s.key and not it.locked and not A.slot(s.bag, s.slot) then return true end
    end,
    after = function(s, result)
        if result == 'done' and s.carries then s.carries.bag, s.carries.slot = s.tb, s.ts end   -- the new bag moved too
    end,
    say = function(s, why) return 'Could not move ' .. tostring(A.name(s.key)) .. ' out of the bag (' .. why .. ').' end,
}

-- The empty old bag off its bag slot, laid in a free slot outside it (the game's own bag button does the same).
A.define{name = 'bag-off', events = {'BAG_UPDATE_DELAYED', 'PLAYER_EQUIPMENT_CHANGED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 3, retries = 0,
    check = function(s)
        if G.inCombat() then return false, 'in combat' end
        if A.size(s.target) == 0 then return false, 'no bag there' end
        for slot = 1, A.size(s.target) do if A.slot(s.target, slot) then return false, 'the bag is not empty' end end
        if A.cursor() then return false, 'the cursor holds something' end
        if type(_G.PickupBagFromSlot) ~= 'function' then return false, 'the game has no PickupBagFromSlot' end
        s.inv = invOf(s.target)
        s.tb, s.ts = I.freeOutside(s.target, s.bankFirst)
        if not s.inv then return false, 'no bag slot' end
        if not s.tb then return false, 'no free slot' end
        return true
    end,
    act = function(s)
        G.call('PickupBagFromSlot', s.inv)
        G.call('C_Container.PickupContainerItem', s.tb, s.ts)
        if A.cursor() then G.call('ClearCursor'); s.refused = true end                 -- Q-BAG-11
    end,
    confirm = function(s)
        if s.refused then return false, 'refused' end
        if A.size(s.target) == 0 then return true end
    end,
    say = function(s, why) return 'Could not take your old bag off (' .. why .. ').' end,
}

-- The new bag's place now: where the run last saw it, else the first copy outside the old bag.
local function findNew(st)
    local it = A.slot(st.bag, st.slot)
    if it and it.key == st.item then return st.bag, st.slot end
    local where = {}
    for _, b in ipairs(A.bags()) do where[#where + 1] = b end
    if st.bank and A.up('bank') then for _, b in ipairs(A.bankBags()) do where[#where + 1] = b end end
    for _, bag in ipairs(where) do
        if bag ~= st.target then
            for slot = 1, A.size(bag) do
                local x = A.slot(bag, slot)
                if x and x.key == st.item and not x.locked then return bag, slot end
            end
        end
    end
end

local function swapStep(row)
    local s, bag, slot = firstHere(row)
    if not s then return nil, 'It is not in your bags' end
    local target = tonumber(s.bag)
    if not target or A.size(target) == 0 then return nil, 'Its bag slot is empty now' end
    return {item = s.item, name = s.name or A.name(s.item), bag = bag, slot = slot, target = target}
end

local function swapLabel(row)
    if G.inCombat() then return row.title, 'grey' end
    local st, why = swapStep(row)
    if not st then return why or row.title, 'grey' end
    local inside, room = I.swapRoom(st.target)
    if room < inside + 1 then
        return string.format('%s: %d more free slots needed', row.title, inside + 1 - room), 'grey'
    end
    return row.title, 'ready'
end

-- The swap's run: the old bag's things out, the old bag off, the new bag on (BAG-17a; at the bank, BANK-18a).
function I.swapRun(st)
    local run = {kind = 'swap-bag', gap = 0.3, n = 0}
        run.label = function() return 'Swapping in ' .. tostring(st.name) .. '...' end
        run.gen = function(r)
            local last = r.jobs[#r.jobs]
            if last and last.result ~= 'done' then return nil end           -- a move that did not go: stop there
            r.n = r.n + 1
            if r.n > 60 then return nil end
            if A.size(st.target) > 0 then
                for slot = 1, A.size(st.target) do
                    if A.slot(st.target, slot) then
                        local carries = (st.bag == st.target and st.slot == slot) and st or nil
                        return {name = 'bag-move', step = {bag = st.target, slot = slot, skip = st.target, carries = carries,
                            bankFirst = st.bank}}
                    end
                end
                if r.off then return nil end
                r.off = true
                return {name = 'bag-off', step = {target = st.target, bankFirst = st.bank}}
            end
            if r.on then return nil end
            r.on = true
            local bag, slot = findNew(st)
            if not bag then return nil end
            return {name = 'equip-bag', step = {item = st.item, name = st.name, bag = bag, slot = slot, want = st.target,
                bank = st.bank}}
        end
        run.done = function(r)
            local last = r.jobs[#r.jobs]
            if last and last.result == 'skip' then
                A.say('Swap in ' .. tostring(st.name) .. ' stopped (' .. tostring(last.why) .. ').')
            end
        end
        return A.start(run)
end

A.kind('swap-bag', {defs = {'bag-move', 'bag-off', 'equip-bag'},
    label = swapLabel,
    press = function(row)
        local text, state = swapLabel(row)
        if state == 'grey' then return 'skip', text end
        return I.swapRun(swapStep(row))
    end,
})

---------------------------------------------------------------------------------------------------
-- Open and disenchant: only his own press on the secure big button may do these (UI-09, Q-SEC-11, 12).
-- The attributes aim at the piece now (Q-SEC-16); press itself does nothing.

-- A locked box is never opened by the button (Q-ITEM-16, SKILL-09): read now, a picked box opens.
local function lockedBox(bag, slot, item)
    local data = G.call('C_TooltipInfo.GetBagItem', bag, slot)
    if type(data) == 'table' and type(data.lines) == 'table' then
        for _, l in ipairs(data.lines) do
            if (l.leftText or '') == (LOCKED or 'Locked') then return true end
        end
        return false
    end
    return A.flags(item).locked and true or false
end

local function openable(s, it, bag, slot) return it.hasLoot ~= false and not lockedBox(bag, slot, s.item) end
-- BAG-08b (11-23, Idlewood pressing "Open Small Barnacled Clam" some 30 times, each press aiming at nothing: "open Small
-- Barnacled Clam broke"): every copy of an item to open is opened (BAG-08), so when the planned slot no longer holds it
-- (a sort, a loot moved it) the first unlocked openable copy in the bags is used, read now (Q-BAG-07)
local function openHere(row)
    local s, bag, slot, it = firstHere(row, openable)
    if s then return s, bag, slot, it end
    for _, st in ipairs(row.steps or {}) do
        for _, b in ipairs(A.bags()) do
            for sl = 1, A.size(b) do
                local x = A.slot(b, sl)
                if x and x.key == st.item and not x.locked and openable(st, x, b, sl) then return st, b, sl, x end
            end
        end
    end
end
I.openHere = openHere
A.kind('open', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        local _, bag, slot = openHere(row)
        if bag then return {type = 'item', item = bag .. ' ' .. slot} end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if openHere(row) then return 'secure' end
        if not firstHere(row) then return 'skip', 'It is not in your bags' end
        return 'skip', 'It is locked: pick it first'
    end,
})

-- Q-SPELL-09: the name from the client, else the literal.
function I.disenchantName()
    return G.call('C_Spell.GetSpellName', 13262) or G.call('GetSpellInfo', 13262) or 'Disenchant'
end

A.kind('disenchant', {
    label = function(row) return row.title, 'ready' end,
    -- Q-SEC-17: nothing while a cast runs (the next would aim at nothing); each press the next piece
    -- still unlocked (PROF-48). Never a macro.
    secure = function(row)
        if G.call('UnitCastingInfo', 'player') then return nil end
        local _, bag, slot = firstHere(row)
        if bag then
            local it = A.slot(bag, slot)
            I.deTarget = it and {item = it.key} or nil
            return {type = 'spell', spell = I.disenchantName(), ['target-bag'] = bag, ['target-slot'] = slot}
        end
    end,
    press = function(row, secured)
        if secured then I.dePressAt = G.clock(); return 'secure' end
        if G.call('UnitCastingInfo', 'player') then return 'busy', 'Casting: press again when it ends' end
        if not firstHere(row) then return 'skip', 'It is not in your bags' end
        return 'secure'
    end,
})

-- PROF-47a: a piece the game will not disenchant ("That item is not a valid target.", 11-16: a Lesser
-- Magic Wand just made) is remembered as never disenchanted, so the plan stops asking; Forever's own
-- answer wins over the item data's (Data/NoDisenchant.lua).
I.DE_SPAN = 2
G.on('UI_ERROR_MESSAGE', function(_, _, text)
    local t = I.deTarget
    if not (t and I.dePressAt and G.clock() - I.dePressAt <= I.DE_SPAN) then return end
    if not tostring(text or ''):lower():find('not a valid target', 1, true) then return end
    local id = U.itemId(t.item)
    if not id or not NS.store then return end
    local flags = U.copy(NS.store:get('item', tostring(id)) or {})
    flags.noDisenchant = true
    NS.store:set('item', tostring(id), flags)
    I.dePressAt = nil
    G.say(tostring(A.name(t.item)) .. ' cannot be disenchanted: the plan will not ask again.')
end)

---------------------------------------------------------------------------------------------------
-- BAG-32: Pick Lock (spell 1804) on the box, through the secure big button; the box then opens (BAG-08).
function I.pickLockName()
    return G.call('C_Spell.GetSpellName', 1804) or G.call('GetSpellInfo', 1804) or 'Pick Lock'
end
A.kind('pick', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        if G.call('UnitCastingInfo', 'player') then return nil end
        local _, bag, slot = firstHere(row)
        if bag then
            local it = A.slot(bag, slot)
            I.pickTarget = it and {item = row.item or it.key} or nil
            return {type = 'spell', spell = I.pickLockName(), ['target-bag'] = bag, ['target-slot'] = slot}
        end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if G.call('UnitCastingInfo', 'player') then return 'busy', 'Casting: press again when it ends' end
        if not firstHere(row) then return 'skip', 'It is not in your bags' end
        return 'secure'
    end,
})

---------------------------------------------------------------------------------------------------
-- BAG-37: Comprehend Scroll (Forever's mage spell, 1296017) on the scroll, through the secure big button, as Pick
-- Lock on a box: one press a scroll.
I.COMPREHEND = 1296017
function I.comprehendName()
    return G.call('C_Spell.GetSpellName', I.COMPREHEND) or G.call('GetSpellInfo', I.COMPREHEND) or 'Comprehend Scroll'
end
A.kind('comprehend', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        if G.call('UnitCastingInfo', 'player') then return nil end
        local _, bag, slot = firstHere(row)
        if bag then
            local it = A.slot(bag, slot)
            I.readTarget = it and {item = row.item or it.key} or nil
            I.readPressAt = G.clock()
            return {type = 'spell', spell = I.comprehendName(), ['target-bag'] = bag, ['target-slot'] = slot}
        end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if G.call('UnitCastingInfo', 'player') then return 'busy', 'Casting: press again when it ends' end
        if not firstHere(row) then return 'skip', 'It is not in your bags' end
        return 'secure'
    end,
})
-- BAG-37: the game refused to read it (a red error naming his skill or level, just after the press): remembered at
-- this level and Comprehension, so the scroll waits until either rises. Any other error (moving, the sheep) only shows.
I.READ_SPAN = 1.5
G.on('UI_ERROR_MESSAGE', function(_, _, text)
    local t = I.readTarget
    if not (t and I.readPressAt and G.clock() - I.readPressAt <= I.READ_SPAN) then return end
    local low = tostring(text or ''):lower()
    if not (low:find('skill', 1, true) or low:find('level', 1, true) or low:find('not high enough', 1, true)
            or low:find('comprehension', 1, true)) then return end
    local key = G.charKey()
    if key and NS.store then
        local sk = NS.store:get('skills', key)
        NS.store:set('comprehendRefused', key .. '|' .. tostring(t.item), {level = G.call('UnitLevel', 'player') or 0,
            rank = sk and sk.Comprehension and sk.Comprehension.rank or 0, at = G.now(), text = text})
    end
    G.say('Comprehend Scroll: ' .. (tostring(text):gsub('%.$', '')) .. '. It waits in the bank, with any scroll of its item level or '
        .. 'higher, until your next level.')                                                  -- BAG-37a
    I.readTarget, I.readPressAt = nil, nil
end)

---------------------------------------------------------------------------------------------------
-- BAG-38a: Study, cast in the library through the secure big button; away from it the press is the trip there.
I.STUDY_NEAR = 30         -- yards from the library's point that count as in it (ours)
local function awayFromRow(row)
    local p = row and row.place
    if not p then return false end
    local loc = NS.Arrow and NS.Arrow.locate and NS.Arrow.locate(p) or p
    local d = NS.Pos and NS.Pos.distance and NS.Pos.distance(NS.Pos.read(), loc)
    return d == nil or d > I.STUDY_NEAR
end
I.studyAway = awayFromRow                     -- BAG-38c: the quick button's test (UI/Companion.lua C.isQuick)
A.kind('study', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        if G.call('UnitCastingInfo', 'player') or awayFromRow(row) then return nil end
        return {type = 'spell', spell = 'Study'}
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if awayFromRow(row) then return 'away', 'Go to the library' end
        if G.call('UnitCastingInfo', 'player') then return 'busy', 'Casting: press again when it ends' end
        return 'secure'
    end,
})

---------------------------------------------------------------------------------------------------
-- FIGHT-07b: Conjure Water or Food, one cast a press (no target); each cast that goes through is counted, so the
-- row asks 3 and is gone after the third.
A.kind('conjure', {
    label = function(row) return row.title, 'ready' end,
    secure = function(row)
        if G.call('UnitCastingInfo', 'player') then return nil end
        local s = row.steps and row.steps[1]
        if s and s.spell then return {type = 'spell', spell = s.spell} end
    end,
    press = function(row, secured)
        if secured then return 'secure' end
        if G.call('UnitCastingInfo', 'player') then return 'busy', 'Casting: press again when it ends' end
        return 'secure'
    end,
})
I.CONJURE_SPAN = 180
-- FIGHT-07c: what one cast makes, measured: his conjured water (or food) in the bags as the cast starts, and a moment
-- after it lands; kept with the casts as {yield, yieldLevel}.
I.CONJURED = {drink = {[5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true,
    [8079] = true}, food = {[5349] = true, [1113] = true, [1114] = true, [1487] = true, [8075] = true, [8076] = true,
    [22895] = true}}
I.MEASURE_AFTER = 1.0          -- seconds after the cast lands (ours: the bags have the new stack by then)
local function conjureKind(spellId)
    local name = spellId and (G.call('C_Spell.GetSpellName', spellId) or G.call('GetSpellInfo', spellId))
    return (name == 'Conjure Water' and 'drink') or (name == 'Conjure Food' and 'food') or nil
end
function I.conjuredCount(kind)
    local n = 0
    for bag = 0, tonumber(rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS')) or 4 do
        for slot = 1, (G.call('C_Container.GetContainerNumSlots', bag) or 0) do
            local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
            local id = type(info) == 'table' and info.itemID
            if id then
                local k = (I.CONJURED.drink[id] and 'drink') or (I.CONJURED.food[id] and 'food') or nil
                if not k then
                    local nm = G.call('C_Item.GetItemNameByID', id)
                    if type(nm) == 'string' and nm:find('^Conjured ') then k = nm:find('Water') and 'drink' or 'food' end
                end
                if k == kind then n = n + (info.stackCount or 1) end
            end
        end
    end
    return n
end
I.conjureBefore = {}
G.on('UNIT_SPELLCAST_START', function(_, unit, _, spellId)
    if unit ~= 'player' then return end
    local kind = conjureKind(spellId)
    if kind then I.conjureBefore[kind] = I.conjuredCount(kind) end
end)
G.on('UNIT_SPELLCAST_SUCCEEDED', function(_, unit, _, spellId)
    if unit ~= 'player' or not NS.store then return end
    local kind = conjureKind(spellId)
    if not kind then return end
    local key = G.charKey()
    local c = U.copy(NS.store:get('conjured', key) or {})
    local b = type(c[kind]) == 'table' and c[kind] or {}
    local now = G.now()
    local e = {at = now, n = (now - (b.at or 0) <= I.CONJURE_SPAN) and ((b.n or 0) + 1) or 1,
        yield = b.yield, yieldLevel = b.yieldLevel}
    c[kind] = e
    NS.store:set('conjured', key, c)
    local before = I.conjureBefore[kind]
    I.conjureBefore[kind] = nil
    if before and C_Timer and C_Timer.After then
        C_Timer.After(I.MEASURE_AFTER, function()
            local made = I.conjuredCount(kind) - before
            if made <= 0 then return end
            local cc = U.copy(NS.store:get('conjured', key) or {})
            local x = U.copy(type(cc[kind]) == 'table' and cc[kind] or {})
            x.yield, x.yieldLevel = made, G.call('UnitLevel', 'player')
            cc[kind] = x
            NS.store:set('conjured', key, cc)
        end)
    end
end)

---------------------------------------------------------------------------------------------------
-- Destroying: pick the stack up and delete it, inside his own click or key press (Q-SEC-07, Q-SEC-10).
function I.destroyNow(bag, slot)
    if A.cursor() then return false end
    G.call('C_Container.PickupContainerItem', bag, slot)
    if not A.cursor() then return false end
    G.call('DeleteCursorItem')
    if A.cursor() then G.call('ClearCursor'); return false end                     -- refused: it goes back
    return true
end

local function destroyCheck(s)
    local it = A.slot(s.bag, s.slot)
    if not it or it.key ~= s.item then return false, 'moved' end
    if it.locked then return false, 'locked' end
    local info = A.info(s.item)
    local quality = (info and info.quality) or it.quality
    if quality and quality >= I.RARE then return false, 'blue or better' end    -- BAG-24
    if A.cursor() then return false, 'the cursor holds something' end           -- Q-SEC-10
    s.count = it.count
    return true
end
local function destroyConfirm(s)
    if s.refused then return false, 'the game refused' end
    local it = A.slot(s.bag, s.slot)
    if not it or it.key ~= s.item then return true end
end

-- BAG-28: one stack a press. A refusal waits for the next press (BAG-27).
A.define{name = 'destroy', press = true, events = {'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 3, retries = 1,
    check = destroyCheck,
    act = function(s) s.refused = not I.destroyNow(s.bag, s.slot) end,
    confirm = destroyConfirm,
    after = function(s, result)
        if result ~= 'done' then return end
        A.say('Destroyed ' .. tostring(s.name) .. ((s.count or 1) > 1 and (' x' .. s.count) or '')
            .. (s.why and (': ' .. s.why) or '') .. '.')
        A.ledger{ev = 'destroyed', item = s.item, count = s.count, worth = s.value}
    end,
    say = function(s, why) return 'Could not destroy ' .. tostring(s.name) .. ' (' .. why .. ').' end,
}

-- BAG-28, Q-SEC-09: /af destroy, typed (his own action): the cheapest stack nothing keeps, one a time.
function I.destroyForRoom()
    if A.freeCount() > 0 then A.say('Your bags have room: nothing destroyed.'); return false end
    local v
    if NS.Room and NS.Room.candidate and NS.plan then
        local ok, c = pcall(NS.Room.candidate, NS.plan, NS.planView, A.me())
        v = ok and c or nil
    end
    if not v then A.say('Nothing can be destroyed: every stack is kept.'); return false end
    local _, place, bag, slot = A.parse(v.stack)
    if place ~= 'bags' then return false end
    return NS.Exec.press('destroy', {item = v.item, name = A.name(v.item), bag = bag, slot = slot, value = v.value,
        why = v.why}) == 'acting'
end

A.kind('destroy', {defs = {'destroy'},
    label = function(row) return row.title, 'ready' end,
    press = function(row)
        local s = row.steps and row.steps[1]
        if not s then return 'nothing' end
        local _, place, bag, slot = A.parse(s.stack)
        if place ~= 'bags' then return 'skip', 'It is not in your bags' end
        return NS.Exec.press('destroy', {item = s.item, name = s.name, bag = bag, slot = slot,
            value = s.value or s.cost, why = s.why})
    end,
})

---------------------------------------------------------------------------------------------------
-- BAG-19 (11-19: "can you look at how oneforall destroys bag items by cheapest and why there's works and ours doesnt?
-- ... can you just mimic theirs so i can turn it off and use ours?"): with the general bags full, a window next to the
-- loot (UI/Popups.lua, I.bagsFull) shows the cheapest stack nothing keeps (NS.Room.candidates, valued at its best: the
-- house's usual too) beside the loot that does not fit; his click on its button destroys the stack in that click
-- (Q-SEC-07) and takes the loot a moment later (Q-LOOT-03). The old silent destroy on his loot click is gone.
-- BAG-19b (11-19): the loot in the order it is taken (quest items, gear upgrades, then the most worth) and each
-- click's pair (I.roomPlan).

-- Q-LOOT-04: the loot goes in anyway when it stacks onto a held stack with room.
local function stacksOnto(key, n)
    local info = A.info(key)
    local stack = info and tonumber(info.stack) or 1
    if stack <= 1 then return false end
    for _, bag in ipairs(A.bags()) do
        if A.ordinary(bag) then
            for slot = 1, A.size(bag) do
                local it = A.slot(bag, slot)
                if it and it.key == key and it.count + n <= stack then return true end
            end
        end
    end
    return false
end
I.stacksOnto = stacksOnto

-- BAG-21: an item a quest in the log still asks for, or one that starts a quest.
local function forQuest(key, name, isQuest)
    if isQuest or A.flags(key).questStart then return true end
    local q = NS.store and NS.store:get('quests', A.me())
    for _, quest in ipairs(q and q.quests or {}) do
        for _, o in ipairs(quest.items or {}) do
            if o.name == name and (o.have or 0) < (o.need or 0) then return true end
        end
    end
    return false
end

-- BAG-23, DATA-04: the loot only at its reliable worth, so a price guess never destroys: the vendor's
-- price, or the house's usual net when it sells at least once a day (Q-APP-11: v is a hundredth of the
-- units an hour) at a usual price of at most 5,000g, capped at today's cheapest, after the 5% cut.
function I.lootWorth(key, n)
    local info = A.info(key)
    local vendor = ((info and not A.refused(key) and info.sell) or 0) * n
    local house = 0
    local ref = NS.store and NS.store.refs and NS.store.refs.prices
    local p = ref and ref.data and ref.data[key]
    if type(p) == 'table' then
        local usual = (p.low7 and p.low7 > 0 and p.low7) or p.ref
        local perDay = (tonumber(p.v) or 0) / 100 * 24
        if usual and usual > 0 and usual <= 50000000 and perDay >= 1 then
            local cheapest = tonumber(p.p5) or tonumber(p.last)
            if cheapest and cheapest > 0 then usual = math.min(usual, cheapest) end
            house = math.floor(usual * 0.95) * n
        end
    end
    return math.max(vendor, house)
end

-- BAG-19b (11-19: "quest items, gear upgrades first"): a piece of loot this character could put on now that beats
-- what it wears there (Rules/Gear.lua G.lootUpgrade): the slot's name, or nil.
function I.lootUpgrade(key)
    local Gr = NS.Gear
    if not (Gr and Gr.lootUpgrade and NS.store) then return nil end
    local id = U.itemId(key)
    if id and not NS.store:get('iteminfo', tostring(id)) and NS.Readers and NS.Readers.readInfo then
        pcall(NS.Readers.readInfo, id)
    end
    local ok, slot = pcall(Gr.lootUpgrade, NS.store:view(), A.me(), key)
    return ok and slot or nil
end

-- BAG-19b: quest items first, then gear upgrades, then what has no known price, then the most worth.
function I.lootBefore(a, b)
    if a.quest ~= b.quest then return a.quest end
    if (a.upgrade ~= nil) ~= (b.upgrade ~= nil) then return a.upgrade ~= nil end
    if a.prio ~= b.prio then return a.prio end
    if a.worth ~= b.worth then return a.worth > b.worth end
    return a.slot < b.slot
end

-- The loot window's items that will not go in (coin, currencies and what stacks onto a held stack go in):
-- {slot, key, link, name, count, quality, worth, quest, upgrade, prio}; prio (BAG-21, BAG-19b): for a quest, a gear
-- upgrade, or of no known worth (OneForAll's way: a thing of no price is never left for a cheaper one).
function I.roomLoot()
    local out = {}
    for slot = 1, (G.call('GetNumLootItems') or 0) do
        local kind = G.call('GetLootSlotType', slot)
        if kind == nil or kind == 1 then
            local link = G.call('GetLootSlotLink', slot)
            local _, name, qty, _, quality, locked, isQuest = G.call('GetLootSlotInfo', slot)
            local key = U.itemKey(link)
            qty = (tonumber(qty) or 0) > 0 and qty or 1
            if key and not locked and not stacksOnto(key, qty) then
                name = name or A.name(key)
                local quest = forQuest(key, name, isQuest)
                local worth = I.lootWorth(key, qty)
                local upgrade = (not quest) and I.lootUpgrade(key) or nil
                out[#out + 1] = {slot = slot, key = key, link = link, name = name, count = qty, quality = quality,
                    worth = worth, quest = quest, upgrade = upgrade, prio = quest or upgrade ~= nil or worth <= 0}
            end
        end
    end
    table.sort(out, I.lootBefore)
    return out
end

-- BAG-19b: what each click does: the loot in its order, each with the next cheapest stack that may go; a piece worth
-- less than that stack is left (BAG-20) unless BAG-21 takes it; with nothing left to go, the rest is left too.
-- Returns steps {{l, c}} and leave {{l, c or nil}}.
function I.roomPlan(left, cands)
    local steps, leave, k = {}, {}, 1
    for _, l in ipairs(left or {}) do
        local c = (cands or {})[k]
        if c and (l.prio or (l.worth or 0) > (c.value or 0)) then
            steps[#steps + 1] = {l = l, c = c}
            k = k + 1
        else
            leave[#leave + 1] = {l = l, c = c}
        end
    end
    return steps, leave
end

-- What may go for room, the cheapest first, each with where it is: {stack, item, count, value, why, bag, slot}.
function I.roomCandidates()
    if not (NS.Room and NS.Room.candidates and NS.plan) then return {} end
    local ok, list = pcall(NS.Room.candidates, NS.plan, NS.planView, A.me())
    local out = {}
    for _, c in ipairs(ok and list or {}) do
        local _, place, bag, slot = A.parse(c.stack)
        if place == 'bags' and A.ordinary(bag) then                                      -- BAG-25
            local it = A.slot(bag, slot)
            if it and it.key == c.item then
                c.bag, c.slot = bag, slot
                out[#out + 1] = c
            end
        end
    end
    return out
end

-- Inside his click: the stack destroyed, then the loot taken a moment later (Q-SEC-07, Q-LOOT-03). False and why
-- when it could not be.
function I.destroyAndLoot(c, l)
    if not c then return false, 'nothing chosen' end
    local it = A.slot(c.bag, c.slot)
    if not it or it.key ~= c.item then return false, 'it moved' end
    if it.locked then return false, 'it is locked' end
    if A.cursor() then return false, 'the cursor holds something' end
    if not I.destroyNow(c.bag, c.slot) then return false, 'the game refused' end
    local name = A.name(c.item)
    if l then
        A.say(string.format('Bags full: destroyed %s%s (about %s) to take %s%s (%s).', tostring(name),
            (it.count or 1) > 1 and (' x' .. it.count) or '', U.money(c.value or 0), tostring(l.name),
            (l.count or 1) > 1 and (' x' .. l.count) or '', l.quest and 'for a quest'
                or (l.worth > 0 and ('about ' .. U.money(l.worth)) or 'no known price')))
        A.ledger{ev = 'destroyed', item = c.item, count = it.count, worth = c.value, forItem = l.key, forCount = l.count}
        A.later(I.LOOT_AFTER, function()
            I.looting = true
            pcall(G.call, 'LootSlot', l.slot)
            I.looting = false
        end)
    else
        A.say(string.format('Bags full: destroyed %s%s (about %s). Loot it again.', tostring(name),
            (it.count or 1) > 1 and (' x' .. it.count) or '', U.money(c.value or 0)))
        A.ledger{ev = 'destroyed', item = c.item, count = it.count, worth = c.value}
    end
    return true
end

---------------------------------------------------------------------------------------------------
-- What a disenchant gave (PROF-49): the piece aimed at by the press, the cast's success (Q-SPELL-14:
-- spell 13262), then the loot window's materials, recorded for the disenchant tables.
-- BAG-32: the game refused Pick Lock on the box (its skill too low: a red error naming the skill, with
-- the cast failing): remembered at this level, so the box waits in the bank until the next level. Any
-- other failure (moving, combat) only says what the game said.
I.PICK_SPAN = 1.5
local function pickRefused(text)
    local t = I.pickTarget
    if not t then return end
    local low = tostring(text or ''):lower()
    if low:find('skill', 1, true) or low:find('not high enough', 1, true) then
        local key = G.charKey()
        if key then
            NS.store:set('pickRefused', key .. '|' .. tostring(t.item),
                {level = G.call('UnitLevel', 'player') or 0, at = G.now(), text = text})
        end
        G.say('Pick Lock: ' .. tostring(text) .. '. The box waits in the bank; it is tried again at your next level.')
    end
    I.pickTarget, I.pickFailAt, I.pickError = nil, nil, nil
end
G.on('UNIT_SPELLCAST_FAILED', function(_, unit, _, spellId)
    if unit ~= 'player' or spellId ~= 1804 or not I.pickTarget then return end
    local e = I.pickError
    if e and G.clock() - e.at <= I.PICK_SPAN then pickRefused(e.text) else I.pickFailAt = G.clock() end
end)
G.on('UI_ERROR_MESSAGE', function(_, _, text)
    if not I.pickTarget then return end
    if I.pickFailAt and G.clock() - I.pickFailAt <= I.PICK_SPAN then pickRefused(text)
    else I.pickError = {at = G.clock(), text = text} end
end)

-- BAG-32b (11-17, Bumblewit: "it kept having me re open the box in my bags that was already unlocked"): a picked
-- lock changes only the slot's tooltip, and the bags were read again only on the next bag change, so the
-- "Pick the lock" row stayed and no "Open" row came. A Pick Lock that went through reads the bags again at
-- once and once more a moment later (the server's word on the box can come late); so does a loot window
-- closing (an opened box gone or still holding loot).
I.PICK_READS = {0.5, 2}
local function isPick(spellId)
    if spellId == 1804 then return true end
    local name = spellId and (G.call('C_Spell.GetSpellName', spellId) or G.call('GetSpellInfo', spellId))
    return name ~= nil and name == I.pickLockName()
end
G.on('UNIT_SPELLCAST_SUCCEEDED', function(_, unit, _, spellId)
    if unit ~= 'player' or not isPick(spellId) then return end
    I.pickTarget, I.pickFailAt, I.pickError = nil, nil, nil
    local R = NS.Readers
    if not (R and R.soon) then return end
    R.soon('bags', I.PICK_READS[1])
    if C_Timer and C_Timer.After then C_Timer.After(I.PICK_READS[2], function() R.soon('bags', 0) end) end
end)
G.on('LOOT_CLOSED', function() if NS.Readers and NS.Readers.soon then NS.Readers.soon('bags', 0.3) end end)

G.on('UNIT_SPELLCAST_SUCCEEDED', function(_, unit, _, spellId)
    if unit == 'player' and spellId == 13262 and I.deTarget then
        I.deDone = {item = I.deTarget.item, at = G.clock()}
        I.deTarget = nil
    end
end)
G.on('LOOT_OPENED', function()
    local d = I.deDone
    if not d or G.clock() - d.at > 5 then return end
    I.deDone = nil
    local mats = {}
    for i = 1, (G.call('GetNumLootItems') or 0) do
        local link = G.call('GetLootSlotLink', i)
        local id = link and U.itemId(U.itemKey(link))
        local _, _, count = G.call('GetLootSlotInfo', i)
        if id then mats[id] = (mats[id] or 0) + (count or 1) end
    end
    local info = NS.store and NS.store:get('iteminfo', tostring(U.itemId(d.item)))
    if info and next(mats) and NS.Disenchant and NS.Disenchant.record then
        pcall(NS.Disenchant.record, NS.store, info, mats)
    end
end)

---------------------------------------------------------------------------------------------------
-- Merchant's Favor (CRATE-18, CRATE-19, CRATE-22).

I.FAVOR_AFTER = 1       -- Q-EVT-16: read 1 s after the event
I.FAVOR_EVENTS = {'PLAYER_ENTERING_WORLD', 'QUEST_TURNED_IN', 'MERCHANT_CLOSED', 'UPDATE_FACTION', 'PLAYER_MONEY',
    'CURRENCY_DISPLAY_UPDATE'}

-- CRATE-18 (Q-EVT-16): this character's Merchant's Favor (the currency list) and its standing with the
-- Azeroth Commerce Authority (Horde: Durotar Supply and Logistics) from the reputation list, written as the
-- `favor` fact {amount, standing, faction}. A currency or faction under a collapsed header is not listed:
-- what was read before stands; never read is unknown (nil).
function I.readFavor()
    local store = NS.store
    if not store then return false end
    local C = NS.Crate
    local me = G.charKey()
    local old = store:get('favor', me) or {}
    local amount, standing, faction = old.amount, old.standing, old.faction
    for i = 1, (G.call('C_CurrencyInfo.GetCurrencyListSize') or 0) do
        local info = G.call('C_CurrencyInfo.GetCurrencyListInfo', i)
        if type(info) == 'table' and not info.isHeader and info.name == C.CURRENCY then amount = tonumber(info.quantity) or 0 end
    end
    for i = 1, (G.call('GetNumFactions') or 0) do
        local name, _, st = G.call('GetFactionInfo', i)
        if name and C.FACTIONS[name] and tonumber(st) then standing, faction = tonumber(st), name end
    end
    if amount == nil and standing == nil then return false end
    store:set('favor', me, {amount = amount, standing = standing, faction = faction})
    return true
end
function I.readFavorSoon()
    if I.favorPending or not (C_Timer and C_Timer.After) then return end
    I.favorPending = true
    C_Timer.After(I.FAVOR_AFTER, function()
        I.favorPending = false
        local ok, err = pcall(I.readFavor)
        if not ok then G.say('reading Merchant\'s Favor failed: ' .. tostring(err)) end
    end)
end
for _, e in ipairs(I.FAVOR_EVENTS) do A.on(e, I.readFavorSoon) end

-- Q-VEND-05: a merchant row's cost in Merchant's Favor (its gold price reads 0, the cost is an extended
-- cost), or nil.
function I.favorCostAt(i)
    local C = NS.Crate
    for j = 1, (tonumber((G.call('GetMerchantItemCostInfo', i))) or 0) do
        local _, value, _, currency = G.call('GetMerchantItemCostItem', i, j)
        if currency == C.CURRENCY and tonumber(value) then return tonumber(value) end
    end
    return nil
end

-- CRATE-22 (with CRATE-20): what an open vendor asks in Merchant's Favor, by item ({favor, recipe}), kept per
-- vendor as the `favorCost` fact; only a vendor that sells for Favor. Placed vendors are never recorded (DATA-07).
function I.readFavorCosts()
    local store = NS.store
    if not store then return false end
    local npc, kind, name = NS.Readers.npc()
    if not npc or kind == 'Player' or NS.Know.PLACED[name or ''] then return false end
    local out = {}
    for i = 1, (G.call('GetMerchantNumItems') or 0) do
        local key = U.itemKey(G.call('GetMerchantItemLink', i))
        local cost = key and I.favorCostAt(i)
        if cost then
            local id = U.itemId(key)
            local _, _, _, _, _, classID = G.call('C_Item.GetItemInfoInstant', id)
            if classID == nil then _, _, _, _, _, classID = G.call('GetItemInfoInstant', id) end
            out[key] = {favor = cost, recipe = classID == 9 or nil}                     -- Q-ITEM-24: 9 recipes
        end
    end
    if not next(out) then return false end
    store:set('favorCost', npc, out)
    return true
end
A.on('MERCHANT_SHOW', function()
    if C_Timer and C_Timer.After then
        C_Timer.After(0.4, function()                                  -- with the vendor's own read (Q-VEND-01)
            local ok, err = pcall(I.readFavorCosts)
            if not ok then G.say('reading the Favor prices failed: ' .. tostring(err)) end
        end)
    end
end)

-- CRATE-19: a recipe bought for Merchant's Favor at the open Favor vendor, one a press. The row is CRATE-19's
-- reminder (kind 'favor-buy'); the gold buy (Game/ExecVendor.lua) never takes a Favor row (Q-VEND-05).
local function favorRow(item)
    for i = 1, (G.call('GetMerchantNumItems') or 0) do
        local key = U.itemKey(G.call('GetMerchantItemLink', i))
        if key and (key == item or U.itemId(key) == U.itemId(item)) then
            local cost = I.favorCostAt(i)
            if cost then return i, cost end
        end
    end
end
A.define{name = 'favor-buy', window = 'merchant', events = {'BAG_UPDATE_DELAYED', 'UI_ERROR_MESSAGE'},
    poll = 'BAG_UPDATE_DELAYED', timeout = 3, retries = 0,
    check = function(s)
        if not A.up('merchant') then return false, A.CLOSED.merchant end
        if (s.bought or 0) > 0 then return false, 'bought' end
        local i, cost = favorRow(s.item)
        if not i then return false, 'not sold here' end
        local f = NS.store and NS.store:get('favor', A.me())
        if f and f.amount and f.amount < cost then return false, 'not enough Favor' end
        s.index, s.favor = i, cost
        return true
    end,
    act = function(s)
        s.before, s.at = A.count(s.item), A.clock()
        if NS.Hold then NS.Hold.ours = true end                  -- BAG-33: the addon's buy, not his own
        G.call('BuyMerchantItem', s.index, 1)
        if NS.Hold then NS.Hold.ours = false end
    end,
    confirm = function(s, event)
        if event == 'UI_ERROR_MESSAGE' then
            if A.clock() - (s.at or 0) <= 1 then return false, 'refused' end
            return nil
        end
        if A.count(s.item) > (s.before or 0) then return true end
    end,
    after = function(s, result)
        if result ~= 'done' then return end
        s.bought = 1
        A.boughtNow(s.item, 'CRATE-19')                                               -- SELL-20
        A.say(string.format("Bought %s for %d Merchant's Favor: %s.", tostring(s.name), s.favor or 0, tostring(s.why or 'the plan')))
        I.readFavorSoon()
    end,
    say = function(s, why) return 'Could not buy ' .. tostring(s.name) .. ' (' .. why .. ').' end,
}
A.kind('favor-buy', {defs = {'favor-buy'},
    label = function(row) return row.title, 'ready' end,
    press = function(row)
        if not A.up('merchant') then return 'away', 'Go to ' .. tostring(row.placeName or 'the vendor') end
        local jobs = {}
        for _, s in ipairs(row.steps or {}) do
            if favorRow(s.item) then
                jobs[#jobs + 1] = {name = 'favor-buy', step = {item = s.item, name = s.name or A.name(s.item), why = s.why}}
            end
        end
        if #jobs == 0 then return 'away', 'Go to ' .. tostring(row.placeName or 'the vendor') end
        return A.start{kind = 'favor-buy', window = 'merchant', jobs = jobs, ready = A.settled,
            label = function() return 'Buying...' end}
    end,
})
