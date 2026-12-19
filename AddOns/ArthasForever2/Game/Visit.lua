-- Visit: what he clicked at the vendor or the mailbox. A click takes an item out of the vendor sale or
-- the mail for that visit only (SELL-09, MAIL-20); closing the vendor forgets its clicks, leaving the
-- town forgets the mail's (MAIL-20a). Taking the same item out three visits in a row flags that a rule
-- may be wrong (SELL-12).
local _, NS = ...
local G, U = NS.Game, NS.U
local V = {}
NS.Visit = V

V.FLAG_AFTER = 3

function V.get()
    return NS.store and NS.store:get('visit', G.charKey()) or {}
end

-- Take an item out (on = true) or put it back (on = false), for 'sell' or 'mail'.
function V.skip(kind, item, on)
    local v = U.copy(V.get())
    v.skip = v.skip or {}
    v.skip[kind] = v.skip[kind] or {}
    v.skip[kind][tostring(item)] = on and true or nil
    v.town = v.town or (NS.Pos and NS.Pos.town())
    NS.store:set('visit', G.charKey(), v)
end

function V.isSkipped(kind, item)
    local v = V.get()
    return v.skip and v.skip[kind] and v.skip[kind][tostring(item)] or false
end

-- Leaving the counter forgets its clicks (SELL-09: "leaving the vendor forgets the clicks"; MAIL-20:
-- for this mailbox visit). Each item taken out adds to its streak; one not taken out this time starts
-- again (SELL-12: three visits in a row flags a rule). kind: 'sell' or 'mail'; nil: both (the town).
function V.leave(kind)
    local v = U.copy(V.get())
    if not v.skip then return end
    local key = G.charKey()
    local streaks = U.copy(NS.store:get('skips', key) or {})
    local now = {}
    for k, items in pairs(v.skip) do
        if kind == nil or k == kind then
            for item in pairs(items) do now[k .. ':' .. item] = true end
            v.skip[k] = nil
        end
    end
    for k in pairs(streaks) do
        if (kind == nil or k:sub(1, #kind + 1) == kind .. ':') and not now[k] then streaks[k] = nil end
    end
    for k in pairs(now) do streaks[k] = (streaks[k] or 0) + 1 end
    NS.store:set('skips', key, streaks)
    NS.store:set('visit', key, v)
    for k, n in pairs(streaks) do
        if now[k] and n == V.FLAG_AFTER then
            G.say('You took ' .. k .. ' out ' .. n .. ' visits in a row: a rule may be wrong. /af why tells why it was planned.')
        end
    end
end

-- The mail's clicks last the town visit (MAIL-20a): closing the mailbox to go on with the list keeps a
-- stack taken out (the player, 11-16: "when i clicked to skip it and closed the mail it stayed on Mail Corwin
-- tidwell and the todo's didn't continue"). The vendor's go when it closes (SELL-09).
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function()
    G.on('MERCHANT_CLOSED', function() pcall(V.leave, 'sell') end)
end)

-- CITY-08g: the town visit's end (Game/Sched.lua: kept over a /reload, a flight or hearth from town to town counted)
-- forgets the mail's clicks (MAIL-20a) and the vendor's left over (SELL-09).
table.insert(NS.onLoad, function()
    NS.Sched.onVisitEnd(function() pcall(V.leave) end)
end)
