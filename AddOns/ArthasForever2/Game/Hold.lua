-- Hold: his holding bin (BAG-33) and the items his route's quests use (BAG-34), as facts the rules read.
--   * H.set(item, on): in or out of this character's bin (the vendor sale's boxes, UI/Popups.lua);
--   * what he buys himself goes in by itself: a vendor buy that is not the addon's (BuyMerchantItem), and an "Auction
--     won" mail taken for something the addon did not buy (SELL-20's recent buys);
--   * a thing no longer held anywhere leaves the bin;
--   * H.readGuide(): the items in his bags a quest the route will pick up asks for (QUEST-01a).
local _, NS = ...
local G, U = NS.Game, NS.U
local H = {}
NS.Hold = H

H.ours = false              -- set by our own buys around BuyMerchantItem (Game/ExecVendor.lua, Game/ExecItems.lua)
H.SETTLE = 2                -- seconds after a bag change before the bin and the guide's list are looked at again

local function store() return NS.store end
local function me() return G.charKey() end

-- This character's bin: {[item key] = {at, by}}.
function H.bin(char)
    local s = store()
    local b = s and s:get('holdBin', char or me())
    return type(b) == 'table' and b or {}
end
function H.isHeld(item, char)
    return item ~= nil and H.bin(char)[tostring(item)] ~= nil
end

-- In (on) or out of the bin. by: 'him' (his tick) or 'buy' (his own purchase).
function H.set(item, on, by)
    local s = store()
    if not (s and item) then return false end
    local t = U.copy(H.bin())
    local k = tostring(item)
    if on then
        if t[k] then return true end
        t[k] = {at = G.now(), by = by or 'him'}
    else
        if not t[k] then return true end
        t[k] = nil
    end
    s:set('holdBin', me(), t)
    return true
end

---------------------------------------------------------------------------------------------------
-- What he buys himself (BAG-33).

local function merchantBought(index)
    if H.ours then return end
    local link = G.call('GetMerchantItemLink', index)
    local key = link and U.itemKey(link)
    if key then H.set(key, true, 'buy') end
end

-- The addon's own buys of the last two hours (SELL-20), by key and by plain id.
local function addonBought(key)
    local s = store()
    local recent = s and s:get('recentBuys', me())
    if type(recent) ~= 'table' then return false end
    return recent[key] ~= nil or recent[tostring(U.itemId(key) or '')] ~= nil
end

local function mailTaken(i, att)
    local _, _, _, subject = G.call('GetInboxHeaderInfo', i)
    local kind = NS.House and NS.House.mailKind and NS.House.mailKind(subject)
    if kind ~= 'won' then return end
    local slots = att and {att} or {}
    if not att then for a = 1, (rawget(_G, 'ATTACHMENTS_MAX_RECEIVE') or 16) do slots[#slots + 1] = a end end
    for _, a in ipairs(slots) do
        local link = G.call('GetInboxItemLink', i, a)
        local key = link and U.itemKey(link)
        if key and not addonBought(key) then H.set(key, true, 'buy') end
    end
end

-- A thing no longer held anywhere (bags, bank, mail, on its way, worn) leaves the bin.
function H.prune()
    local s = store()
    if not (s and NS.Planner and NS.Planner.holdings) then return end
    local bin = H.bin()
    if next(bin) == nil then return end
    local held = {}
    for _, h in ipairs(NS.Planner.holdings(s:view(), me())) do held[h.item] = true end
    local t, changed = U.copy(bin), false
    for k in pairs(bin) do if not held[k] then t[k] = nil; changed = true end end
    if changed then s:set('holdBin', me(), t) end
end

---------------------------------------------------------------------------------------------------
-- BAG-34, QUEST-01a (11-24: RestedXP deleted, "remove the restedXP options from our own addon"): the keep is the route's: an item
-- in his bags a quest the route will pick up asks for (its objectives, the item that starts it), named for that quest.
function H.readGuide()
    local s = store()
    if not s then return end
    local out = H.routeItems(s, {})
    local had = s:get('guideItems', me())
    if not (had == nil and next(out) == nil) and not U.deepEqual(had or {}, out) then s:set('guideItems', me(), out) end
end
function H.routeItems(s, out)
    local QD = NS.QData
    local rt = s:get('questRoute', me())
    if not (QD and QD.loaded() and type(rt) == 'table' and NS.Planner and NS.Planner.holdings) then return out end
    local wants = {}
    for _, t in ipairs(rt.take or {}) do
        local q = QD.quest(t.id)
        for _, it in ipairs(q and q.i or {}) do wants[it] = wants[it] or q end
        if q and (q.src or 0) > 0 then wants[q.src] = wants[q.src] or q end
    end
    for _, h in ipairs(NS.Planner.holdings(s:view(), me())) do
        local id = h.place == 'bags' and U.itemId(h.item) or nil
        local q = id and wants[id]
        if q and not out[h.item] then out[h.item] = {guide = 'the route: ' .. tostring(q.n), quest = q.id, route = true} end
    end
    return out
end

---------------------------------------------------------------------------------------------------
-- BAG-34 (11-19, Bumblewit buying 1 Fine Thread for his boots three times, each taken by the quest keep): what the
-- addon bought for a plan stays that plan's until it is used, wherever it is (on its way, in the mail, in the bags).
-- Only the addon's own buys are recorded.

-- How many of an item this character holds anywhere (bags, bank, mail, on its way, worn).
function H.heldNow(item)
    local s = store()
    if not (s and NS.Planner and NS.Planner.holdings) then return 0 end
    local n = 0
    for _, h in ipairs(NS.Planner.holdings(s:view(), me())) do
        if tostring(h.item) == tostring(item) then n = n + (h.count or 1) end
    end
    return n
end

function H.notePlanBuy(item, rule, n)
    local s = store()
    if not (s and item and rule and rule ~= 'BAG-34') or (tonumber(n) or 0) <= 0 then return end
    local key = tostring(item)
    local pb = U.copy(s:get('planBuys', me()) or {})
    local e = pb[key] or {n = 0}
    e.n, e.rule, e.at, e.held = (e.n or 0) + n, rule, G.now(), H.heldNow(key)
    if rule == 'CRATE-10' then e.fill = (e.fill or 0) + n end    -- CRATE-11b: bought to fill a crate held, kept apart
    pb[key] = e
    s:set('planBuys', me(), pb)
end

-- It shrinks as it is used (whatever leaves his holdings leaves it first); gone at none, or after H.PLAN_BUY_DAYS.
H.PLAN_BUY_DAYS = 3
function H.trimPlanBuys()
    local s = store()
    if not s then return end
    local pb = s:get('planBuys', me())
    if type(pb) ~= 'table' or not next(pb) then return end
    local out, now = {}, G.now()
    for key, e in pairs(pb) do
        if type(e) == 'table' and now - (e.at or 0) <= H.PLAN_BUY_DAYS * 86400 then
            local held = H.heldNow(key)
            local n = e.n or 0
            if e.held and held < e.held then n = n - (e.held - held) end
            if n > 0 then
                out[key] = {n = n, held = held, rule = e.rule, at = e.at,
                    fill = e.fill and math.min(e.fill, n) or nil}          -- CRATE-11b: never more than is left
            end
        end
    end
    if not U.deepEqual(out, pb) then s:set('planBuys', me(), next(out) and out or nil) end
end

---------------------------------------------------------------------------------------------------

local pending = false
function H.soon()
    if pending or not (C_Timer and C_Timer.After) then return end
    pending = true
    C_Timer.After(H.SETTLE, function()
        pending = false
        pcall(H.prune)
        pcall(H.readGuide)
        pcall(H.trimPlanBuys)                                                    -- BAG-34a
    end)
end

if type(hooksecurefunc) == 'function' then
    if type(rawget(_G, 'BuyMerchantItem')) == 'function' then
        hooksecurefunc('BuyMerchantItem', function(index) pcall(merchantBought, index) end)
    end
    if type(rawget(_G, 'TakeInboxItem')) == 'function' then
        hooksecurefunc('TakeInboxItem', function(i, a) pcall(mailTaken, i, a) end)
    end
    if type(rawget(_G, 'AutoLootMailItem')) == 'function' then
        hooksecurefunc('AutoLootMailItem', function(i) pcall(mailTaken, i, nil) end)
    end
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind)
        if kind == 'bags' or kind == 'bank' or kind == 'mailbox' or kind == 'transit' or kind == 'equipped' then H.soon() end
    end)
end)
G.on('PLAYER_ENTERING_WORLD', function() H.soon() end)
G.on('QUEST_TURNED_IN', function() H.soon() end)
G.on('QUEST_ACCEPTED', function() H.soon() end)
