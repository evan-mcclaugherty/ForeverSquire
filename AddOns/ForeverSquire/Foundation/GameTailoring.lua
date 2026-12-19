-- ForeverSquire foundation: the game adapter for bags put on (squire/spec/tailoring.md; ArthasForever2's
-- Game/ExecItems.lua 'equip-bag', 'bag-off' and I.bagTarget). Whether this client has the reagent bag slot (Q-BAG-01), a
-- spare bag laid in an empty bag slot (BAG-17, Q-UNSURE-10) and an empty old bag taken off its slot (BAG-17a). Like
-- Game.lua, this file touches WoW; Services/Tailoring.lua reads and acts through what it names here. Every quirk is
-- named by its QUIRKS.md id.
local _, FS = ...
local Game = FS.game
local call = Game.call

local function note(what) if FS.recorder then FS.recorder.note('action', what) end end

-- Q-BAG-01: the live client has the reagent bag at Enum.BagIndex.ReagentBag (5) when NUM_TOTAL_EQUIPPED_BAG_SLOTS
-- reaches it; nothing on a client without one.
function Game.reagentBagSlot()
    local E = rawget(_G, 'Enum')
    local r = E and E.BagIndex and E.BagIndex.ReagentBag
    local n = rawget(_G, 'NUM_TOTAL_EQUIPPED_BAG_SLOTS')
    if type(r) == 'number' and type(n) == 'number' and n >= r then return r end
    return nil
end
-- The ordinary bag slots after the backpack (Q-BAG-01: NUM_BAG_SLOTS, else 4).
function Game.bagSlotCount() return rawget(_G, 'NUM_BAG_SLOTS') or 4 end

-- UI-41: a vendor, the bank, the mailbox or the auction house is open (a use there sells, banks, attaches or lists).
local COUNTERS = {'MerchantFrame', 'BankFrame', 'MailFrame', 'AuctionHouseFrame', 'AuctionFrame'}
function Game.counterOpen()
    for _, name in ipairs(COUNTERS) do
        local f = rawget(_G, name)
        if type(f) == 'table' and type(f.IsShown) == 'function' then
            local ok, v = pcall(f.IsShown, f)
            if ok and v then return true end
        end
    end
    return false
end

-- OTHER-11e (11-30 later, his "out of control stutter": the trainer's close event came before its open, so the rest
-- stayed off everywhere after): a counter window really shown now (a vendor, the bank, the mailbox, the house, a trainer,
-- a profession window), read from the windows themselves, never from a pair of events.
local REST_COUNTERS = {'MerchantFrame', 'BankFrame', 'MailFrame', 'AuctionHouseFrame', 'AuctionFrame', 'ClassTrainerFrame',
                       'TradeSkillFrame', 'ProfessionsFrame'}
function Game.anyCounterOpen()
    for _, name in ipairs(REST_COUNTERS) do
        local f = rawget(_G, name)
        if type(f) == 'table' and type(f.IsShown) == 'function' then
            local ok, v = pcall(f.IsShown, f)
            if ok and v then return true end
        end
    end
    return false
end

-- OTHER-11q: whether one of these windows is really shown now (the house: AuctionHouseFrame/AuctionFrame; a profession's)
function Game.framesShown(names)
    for _, name in ipairs(names) do
        local f = rawget(_G, name)
        if type(f) == 'table' and type(f.IsShown) == 'function' then
            local ok, v = pcall(f.IsShown, f)
            if ok and v then return true end
        end
    end
    return false
end
Game.HOUSE_FRAMES = {'AuctionHouseFrame', 'AuctionFrame'}
Game.TRADE_FRAMES = {'TradeSkillFrame', 'ProfessionsFrame'}

local function invOf(bag)
    return call('C_Container.ContainerIDToInventoryID', bag) or call('ContainerIDToInventoryID', bag)
end

-- BAG-17: a spare bag laid in an empty bag slot (`target`, the reagent slot for a reagent bag): picked up from its bag
-- slot and put in with PutItemInBag. Q-UNSURE-10 (11-16: "Could not put on Linen Reagent Bag (refused)"): a refused drop
-- clears the cursor (Q-BAG-11) and uses the bag as his right-click does, never with a counter open (UI-41). Never in a
-- fight. Returns done, and 'use' when the game picked the slot. BAG-17b (12-14, Sparkwright at a vendor: his Mageweave
-- Reagent Bag's bind box shown and cancelled in one instant, twice): a bag that binds when put on waits on the cursor
-- while the game asks him (Q-ITEM-28a); a cursor cleared then cancels it, so it is left there for the box's answer:
-- done, and 'bind'.
function Game.bagInvSlot(target) return invOf(target) end
function Game.putBagOn(bag, slot, target)
    if Game.inCombat() then return false, 'in a fight' end
    if Game.cursorHas() then return false, 'the cursor holds something' end
    note('bag on ' .. bag .. ':' .. slot .. ' to ' .. tostring(target))
    local inv = invOf(target)
    if inv and type(rawget(_G, 'PutItemInBag')) == 'function' then
        call('C_Container.PickupContainerItem', bag, slot)
        if not Game.cursorHas() then return false, 'it would not lift from its bag slot' end
        call('PutItemInBag', inv)
        if Game.bindBoxUp() then return true, 'bind' end                         -- BAG-17b: never cleared under the box
        if not Game.cursorHas() then return true end
        call('ClearCursor')                                                       -- Q-BAG-11: back in its slot
    end
    if Game.counterOpen() then return false, 'refused' end
    call('C_Container.UseContainerItem', bag, slot)                                 -- Q-UNSURE-10
    if Game.bindBoxUp() then return true, 'bind' end                             -- BAG-17b
    return true, 'use'
end

-- BAG-17a: the empty old bag off its bag slot, laid in a free slot outside it (the game's own bag button does the same).
function Game.takeBagOff(target, tb, ts)
    if Game.inCombat() then return false, 'in a fight' end
    if Game.cursorHas() then return false, 'the cursor holds something' end
    if type(rawget(_G, 'PickupBagFromSlot')) ~= 'function' then return false, 'the game has no PickupBagFromSlot' end
    local inv = invOf(target)
    if not inv then return false, 'no bag slot' end
    note('bag off ' .. tostring(target) .. ' to ' .. tb .. ':' .. ts)
    call('PickupBagFromSlot', inv)
    if not Game.cursorHas() then return false, 'it would not lift' end
    call('C_Container.PickupContainerItem', tb, ts)
    if Game.cursorHas() then call('ClearCursor'); return false, 'refused' end   -- Q-BAG-11
    return true
end
