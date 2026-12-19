-- ForeverSquire foundation: the game adapter, the merchant (squire/spec/items.md).
-- What a vendor sells, buying, selling and repairing, with ArthasForever2's merchant quirks (Q-VEND-01..13). Like
-- Game.lua, this file touches WoW.
local _, FS = ...
local Game = FS.game
local call = Game.call
local num, str = Game.num, Game.str

local function note(what, detail)
    if FS.recorder then FS.recorder.note('action', what .. (detail ~= nil and (' ' .. tostring(detail)) or '')) end
end

-- Q-VEND-06: a sale is only ever made with the merchant up now.
function Game.merchantShown()
    local f = rawget(_G, 'MerchantFrame')
    if type(f) ~= 'table' or type(f.IsShown) ~= 'function' then return false end
    local ok, v = pcall(f.IsShown, f)
    return ok and v == true
end

-- The merchant's goods: {{index, id, name, price (a lot's), lot, available (-1 unlimited, Q-VEND-04), maxStack (items a
-- purchase may take, Q-VEND-03), currency (Q-VEND-05: sold for a currency, no gold price)}}.
function Game.merchantItems()
    local out = {}
    for i = 1, (num((call('GetMerchantNumItems'))) or 0) do
        local info = call('C_MerchantFrame.GetItemInfo', i)                     -- Q-VEND-01
        local name, price, lot, avail
        if type(info) == 'table' then
            name, price, lot, avail = info.name, info.price, info.stackCount, info.numAvailable
        else
            local _
            name, _, price, lot, avail = call('GetMerchantItemInfo', i)
        end
        local link = call('GetMerchantItemLink', i)
        local id = type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
        if id then
            local currency = (num(price) or 0) == 0 and (num((call('GetMerchantItemCostInfo', i))) or 0) > 0 or nil
            out[#out + 1] = {index = i, id = id, name = str(name), price = num(price) or 0, lot = num(lot) or 1,
                             available = num(avail) or -1, maxStack = num((call('GetMerchantItemMaxStack', i))),
                             currency = currency}
        end
    end
    return out
end

-- Q-VEND-03: a quantity in items, a multiple of the lot.
local ourBuy = false
function Game.buy(index, qty)
    note('buy', index .. ' x' .. qty)
    ourBuy = true
    local ok, err = pcall(call, 'BuyMerchantItem', index, qty)
    ourBuy = false
    if not ok then error(err, 0) end
end
-- BAG-33 (his holding bin: "purchases that I recently made ... without the addon telling me to"): every vendor buy, ours
-- or his own by hand: fn(item key, ours). Post-hooked once (at PLAYER_LOGIN).
local hookedBuy = false
function Game.onMerchantBuy(fn)
    if hookedBuy or type(rawget(_G, 'hooksecurefunc')) ~= 'function' or type(rawget(_G, 'BuyMerchantItem')) ~= 'function' then
        return false
    end
    hookedBuy = true
    hooksecurefunc('BuyMerchantItem', function(index)
        local link = call('GetMerchantItemLink', index)
        if link then fn(Game.itemKey(link), ourBuy) end
    end)
    return true
end

-- CRATE-22, Q-VEND-05: what the merchant up now asks in a currency (Merchant's Favor), its gold price reading 0: an
-- extended cost, {{index, id, value}} for each row priced in it.
function Game.merchantCurrencyCosts(currency)
    local out = {}
    for i = 1, (num((call('GetMerchantNumItems'))) or 0) do
        local link = call('GetMerchantItemLink', i)
        local id = type(link) == 'string' and tonumber(link:match('item:(%d+)')) or nil
        if id then
            for j = 1, (num((call('GetMerchantItemCostInfo', i))) or 0) do
                local _, value, _, name = call('GetMerchantItemCostItem', i, j)
                if name == currency and num(value) then out[#out + 1] = {index = i, id = id, value = num(value)}; break end
            end
        end
    end
    return out
end

-- CRATE-14b..d (11-19, 11-27: "the todo button for filling waylaid crates is not opening my bags at the same time for
-- me"): the bags opened for a crate's fill; never in gamepad style (OTHER-14f, Q-SEC-22: the caller asks him in chat).
function Game.openAllBags()
    if Game.gamepad and Game.gamepad() then return false end
    local f = rawget(_G, 'OpenAllBags')
    if type(f) ~= 'function' then return false end
    note('open bags')
    return (pcall(f)) == true
end

function Game.sell(bag, slot)
    if not Game.merchantShown() then return false end
    note('sell', bag .. ':' .. slot)
    call('C_Container.UseContainerItem', bag, slot)
    return true
end
-- Q-VEND-09: the game's own Sell Junk (every grey at once); nothing when the client lacks it.
function Game.sellAllJunk()
    local M = rawget(_G, 'C_MerchantFrame')
    if not (M and M.SellAllJunkItems and Game.merchantShown()) then return false end
    note('sell all junk')
    M.SellAllJunkItems()
    return true
end

-- Q-VEND-12: the repair's cost and whether this merchant repairs; RepairAllItems() with the player's own gold, never the
-- guild's (true).
function Game.repairCost()
    if not call('CanMerchantRepair') then return nil end
    local cost, can = call('GetRepairAllCost')
    return num(cost) or 0, can and true or false
end
function Game.repairAll() note('repair'); call('RepairAllItems') end
function Game.money() return num((call('GetMoney'))) or 0 end
function Game.vendorRefusal() return str(rawget(_G, 'ERR_VENDOR_DOESNT_BUY')) or "The merchant doesn't want that item." end
