-- ForeverSquire service: Bought (squire/spec/gold.md, "Buying at the house"; ArthasForever2's Game/House.lua toTransit,
-- dropTransit, settle and onBags, with AH-48, AH-49, SELL-20, Q-MAIL-21, Q-UNSURE-07). What was bought at the house:
-- each purchase is held at once, on its way by mail, until the mail is collected (AH-48, Q-MAIL-21), so nothing is bought
-- twice; a key bought in the last 2 minutes greys its row (AH-49, never twice); what was bought in the last 2 hours is
-- never sold back, unless it was bought to flip (SELL-20). Buying tells each purchase ('Buying.bought').
local _, FS = ...
local K = FS.module('Bought', {
    job = 'What was bought at the house: on its way by mail until collected, never bought twice, never sold back soon.',
    saved = {version = 1, limit = 60000},
})
K.RECENT = 2 * 60             -- AH-49, 0.5.200 (never twice): a key bought in the last 2 minutes greys its row
K.SELL_BACK = 2 * 3600        -- SELL-20 (ours)
K.LAND_SPAN = 60              -- Q-UNSURE-07: a buy landing in the bags at the house, within 60 s of paying
K.TAKEN_AFTER = 15            -- Q-MAIL-21: a buy missing from a full inbox read this long after it was made was taken
K.KEEP = 21 * 86400           -- gear-from-the-house (0.5.205): a slot bought for rests; the buys are kept 21 days
K.BUYS_MAX = 200

local function stamp() return FS.game.time() end
local function mine() return K:charSaved() end
local function list(name)
    local s = mine()
    s[name] = s[name] or {}
    return s[name]
end
local function changed() K:announce('changed') end

--------------------------------------------------------------------------------------------------- a purchase
-- rec: {item, n, total, unit, by (the module that wanted it), want (its id), flip, auction, bags (held in the bags then)}.
K.seq = 0
function K.add(rec)
    if type(rec) ~= 'table' or not rec.item or (rec.n or 0) <= 0 then return end
    local t = stamp()
    K.seq = K.seq + 1
    local id = string.format('house:%d:%d', t, K.seq)
    local tr = list('transit')
    tr[#tr + 1] = {id = id, item = tostring(rec.item), count = rec.n, at = t, by = rec.by, want = rec.want, flip = rec.flip or nil,
                   bags = rec.bags, now = FS.game.now()}
    local buys = list('buys')
    buys[#buys + 1] = {item = tostring(rec.item), count = rec.n, total = rec.total, unit = rec.unit, at = t, by = rec.by,
                       want = rec.want, flip = rec.flip or nil, auction = rec.auction}
    while #buys > K.BUYS_MAX do table.remove(buys, 1) end
    changed()
end

-- Units of an item on their way by mail (AH-48), every entry when no item is named.
function K.transit(item)
    local n = 0
    for _, e in ipairs(list('transit')) do
        if not item or e.item == tostring(item) then n = n + (e.count or 0) end
    end
    return n
end

------------------------------------------------------------------------------------------------------ arrivals
-- Q-UNSURE-07 side A: a buy that lands in the bags while the house is open, within 60 s of paying, is no longer on its way.
local houseOpen = false
function K.onBags()
    if not houseOpen then return end
    local tr = list('transit')
    local now = FS.game.now()
    local dropped = false
    for i = #tr, 1, -1 do
        local e = tr[i]
        if e.bags and e.now and now - e.now <= K.LAND_SPAN then
            if (FS.ask('Characters', 'count', e.item, 'bags') or 0) >= e.bags + e.count then
                table.remove(tr, i)
                dropped = true
            end
        end
    end
    if dropped then changed() end
end

-- Q-MAIL-21 (Q-UNSURE-07 side B): a buy waits in the mailbox as the house's mail. On a full read of the inbox, a buy more
-- than 15 s old that the house's mails no longer hold was taken (one buy may come as several mails, and the game's Open
-- All takes them without our collect): the oldest first, as far as the mails do not cover them.
function K.readInbox()
    if not FS.game.mailShown() then return end
    local inbox, shown, total = FS.game.inbox()
    if (shown or 0) < (total or 0) then return end                    -- more waits than the mailbox shows: no verdict
    local held = {}
    for i, m in ipairs(inbox or {}) do
        local kind = FS.game.isHouseSender(m.sender) and FS.game.houseMailKind(m.subject) or nil
        if FS.game.isHouseSender(m.sender) and kind ~= 'expired' and kind ~= 'cancelled' and kind ~= 'sold' then
            for _, it in ipairs(m.items or {}) do
                local key = FS.game.inboxItemKey(i, it.slot) or tostring(it.id)
                held[key] = (held[key] or 0) + (it.count or 1)
                if key ~= tostring(it.id) then held[tostring(it.id)] = (held[tostring(it.id)] or 0) + (it.count or 1) end
            end
        end
    end
    local t = stamp()
    local tr = list('transit')
    table.sort(tr, function(a, b) return (a.at or 0) < (b.at or 0) end)
    local keep, dropped = {}, false
    for _, e in ipairs(tr) do
        local cover = held[e.item] or 0
        if t - (e.at or t) <= K.TAKEN_AFTER or cover >= e.count then
            held[e.item] = math.max(0, cover - e.count)
            keep[#keep + 1] = e
        elseif cover > 0 then                                        -- part of it still waits
            held[e.item] = 0
            e.count = cover
            keep[#keep + 1] = e
            dropped = true
        else
            dropped = true
        end
    end
    mine().transit = keep
    if dropped then changed() end
end

------------------------------------------------------------------------------------------------------------ asks
-- AH-49: a buy of the item in the last 2 minutes, or nothing.
function K.recent(item)
    local t = stamp()
    local buys = list('buys')
    for i = #buys, 1, -1 do
        local b = buys[i]
        if t - (b.at or 0) > K.RECENT then break end
        if b.item == tostring(item) then return b end
    end
    return nil
end
-- SELL-20: bought in the last 2 hours for anything but a flip.
function K.boughtNow(item)
    local t = stamp()
    local key, id = tostring(item), tostring(FS.game.itemId(item))
    for _, b in ipairs(list('buys')) do
        if (b.item == key or b.item == id) and not b.flip and t - (b.at or 0) < K.SELL_BACK then return true end
    end
    return false
end
-- gear-from-the-house (gearBought): the buys made for a want, the last `days` (21 at most).
function K.boughtFor(want, days)
    local out, t = {}, stamp()
    local span = math.min(K.KEEP, (days or 21) * 86400)
    for _, b in ipairs(list('buys')) do
        if b.want == want and t - (b.at or 0) <= span then out[#out + 1] = b end
    end
    return out
end

K:answer('transit', function(item) return K.transit(item) end)
K:answer('onTheWay', function() return list('transit') end)
K:answer('recent', K.recent)
-- OTHER-11x (12-02): every item on its way or bought within K.RECENT, as a set, for a pass over many pieces at once
K:answer('awaySet', function()
    local out, t = {}, stamp()
    for _, e in ipairs(list('transit')) do if (e.count or 0) > 0 then out[tostring(e.item)] = true end end
    local buys = list('buys')
    for i = #buys, 1, -1 do
        local b = buys[i]
        if t - (b.at or 0) > K.RECENT then break end
        out[tostring(b.item)] = true
    end
    return out
end)
K:answer('boughtNow', K.boughtNow)
K:answer('boughtFor', K.boughtFor)
K:answer('buys', function() return list('buys') end)
K:answer('debug', function() return {transit = K.transit(), entries = #list('transit'), buys = #list('buys')} end)

---------------------------------------------------------------------------------------------------------- events
K:listen('Buying.bought', K.add)
K:listen('AUCTION_HOUSE_SHOW', function() houseOpen = true end)
K:listen('AUCTION_HOUSE_CLOSED', function() houseOpen = false end)
K:listen('Characters.bags', K.onBags)
K:listen('MAIL_SHOW', function() K:after(0.5, K.readInbox, 'house buys in the mail') end)
K:listen('MAIL_INBOX_UPDATE', function() K:after(0.5, K.readInbox, 'house buys in the mail') end)

-- The buys older than 21 days go (gear-from-the-house: a slot bought for rests that long).
K.def.init = function(m)
    local s = m:charSaved()
    if not (s and s.buys) then return end
    local t, keep = stamp(), {}
    for _, b in ipairs(s.buys) do if t - (b.at or 0) <= K.KEEP then keep[#keep + 1] = b end end
    s.buys = keep
end
K.def.off = function() houseOpen = false end
