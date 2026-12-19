-- ForeverSquire service: Potions (squire/spec/professions.md; ArthasForever2's Rules/Fight.lua F.topPotion,
-- F.potionMaker, F.potionOrders and Rules/Prof.lua's 'supply' crafts: FIGHT-04, 04c, MAIL-05b, FIGHT-03b).
-- The account's alchemist (the Alchemy leveler, else the one of ours who makes it) makes each playing character's top
-- healing potion, five each; when he cannot make that one, none is made for that character (never a lesser one). The
-- others send him the herbs they hold for them; the potions go to each by mail (Supplies stocks them by mail). Never
-- bought at the house (FIGHT-03b); vials and other vendor parts are bought as usual.
local _, FS = ...
local P = FS.module('Potions', {
    job = "Healing potions for every playing character, made by the account's alchemist.",
})
P.COUNT = 5                  -- FIGHT-04c: five each ("enough for 5 each", 11-27)
-- FIGHT-04: the healing potions, weakest first, with the level each is used from (the client's required level wins).
P.POTIONS = {{118, 1}, {858, 3}, {929, 12}, {1710, 21}, {3928, 35}, {13446, 45}}

local function me() return FS.game.me() end
local function charOf(key) return FS.ask('Characters', 'char', key) or {} end
local function short(key) return charOf(key).name or tostring(key or ''):match('^(.-)%-') or tostring(key) end
local function levelOf(id) local it = FS.ask('Item data', 'lean', id); return it and it.reqLevel or 0 end   -- OTHER-11y
local function held(item, key) return FS.ask('Characters', 'count', tostring(item), nil, key) or 0 end
-- What is on its way to a character (Mail's letters sent, the job board's), counted as its own (MAIL-27, Q-MAIL-15).
local function onTheWay(key, item)
    local n = 0
    for _, who in ipairs({'Mail', 'Job board'}) do
        for _, t in ipairs(FS.ask(who, 'transit', key) or {}) do
            if t.item and tostring(FS.game.itemId(t.item)) == tostring(FS.game.itemId(item)) then n = n + (t.count or 0) end
        end
    end
    return n
end

-- FIGHT-04c: the highest-level healing potion a character can use, made or not.
function P.top(key)
    local lvl = charOf(key).level or 1
    local best
    for _, p in ipairs(P.POTIONS) do
        local l = levelOf(p[1])
        if (l > 0 and l or p[2]) <= lvl then best = tostring(p[1]) end
    end
    return best
end

-- Who of ours makes this potion (his Alchemy window says it is learned): the Alchemy leveler when he does, else the one
-- with the most Alchemy. Nothing when nobody does.
function P.maker(item)
    local lead = FS.ask('Craft routes', 'leveler', 'Alchemy')
    local best, bestS
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        if FS.ask('Professions', 'knowsRecipeFor', tostring(item), c, 'Alchemy') == true then
            if c == lead then return c end
            local s = FS.ask('Professions', 'skill', 'Alchemy', c) or 0
            if not best or s > bestS or (s == bestS and c < best) then best, bestS = c, s end
        end
    end
    return best
end

-- FIGHT-04c: what the alchemist makes, by potion: {[item] = {maker, whom = {chars}, make (potions still to make), owed
-- (what his bags hold for the others)}}. Each playing character's top potion he makes, five each, less what it holds and
-- what is on its way; the maker's own five, less what he holds.
local memo = {}
function P.orders()
    local stamp = FS.game.now()
    if memo.at == stamp and memo.out then return memo.out end          -- once a frame: every Bags and Mail read asks it
    local out = {}
    memo.at, memo.out = stamp, out
    local makers = {}                                                -- OTHER-11y: one maker a potion, not a character
    for _, c in ipairs(FS.ask('Craft routes', 'playing') or {}) do
        local top = P.top(c)
        local who
        if top then
            if makers[top] == nil then makers[top] = P.maker(top) or false end
            who = makers[top] or nil
        end
        if who then
            local o = out[top] or {maker = who, whom = {}, need = 0}
            out[top] = o
            o.whom[#o.whom + 1] = c
            if c == who then o.need = o.need + P.COUNT
            else o.need = o.need + math.max(0, P.COUNT - held(top, c) - onTheWay(c, top)) end
        end
    end
    for item, o in pairs(out) do
        local have = held(item, o.maker)
        o.make = math.max(0, o.need - have)
        o.owed = math.max(0, o.need - P.COUNT)
        if not FS.ask('Professions', 'knowsRecipeFor', item, o.maker, 'Alchemy') then o.make = 0 end
    end
    return out
end

-- The maker's recipe for a potion (his Alchemy book): its reagents and how many a craft makes.
local function recipeOf(item, key)
    local book = FS.ask('Professions', 'book', 'Alchemy', key)
    for k, r in pairs(type(book) == 'table' and book or {}) do
        if type(k) == 'number' and type(r) == 'table' and r.learned and tostring(r.item) == tostring(item) then return k, r end
    end
end
local function names(o)
    local out = {}
    for _, c in ipairs(o.whom) do out[#out + 1] = (c == me()) and 'you' or short(c) end
    table.sort(out)
    return table.concat(out, ', ')
end

-- The executor's craft (Services/Professions.lua): on the alchemist, the potions still to make, in a city.
P:answer('crafts', function(key)
    key = key or me()
    local out = {}
    for item, o in pairs(P.orders()) do
        if o.maker == key and o.make > 0 then
            local spell, r = recipeOf(item, key)
            local qty = r and math.max(1, r.qty or 1) or 1
            -- FIGHT-14: the row says have, want and why
            out[#out + 1] = {key = 'potion:' .. item, item = item, spell = spell, prof = 'Alchemy', urgency = 'soon',
                             count = math.ceil(o.make / qty),
                             why = string.format('Healing potions for %s (%d each, FIGHT-04c): %d held of %d wanted, %d to make',
                                 names(o), P.COUNT, held(item, key), o.need, o.make)}
        end
    end
    table.sort(out, function(a, b) return a.key < b.key end)
    return out
end)

-- MAIL-05b: the herbs for his potions go to him as many as they make (asked by another character's Mail for him). The
-- vials and other vendor parts each buys itself (MAIL-06).
P:answer('stock', function(key)
    key = key or me()
    local out = {}
    for item, o in pairs(P.orders()) do
        if o.maker == key and o.make > 0 then
            local _, r = recipeOf(item, key)
            if r then
                local crafts = math.ceil(o.make / math.max(1, r.qty or 1))
                for _, g in ipairs(r.reagents or {}) do
                    local sold = FS.ask('World', 'vendorPrice', tostring(g.item)) ~= nil
                    local get
                    if key == me() then                                                  -- PROF-40, PROF-01a: in a city
                        get = (sold and FS.ask('Professions', 'inCity')) and {'bank', 'vendor'} or {'bank'}
                    elseif not sold then get = {'mail'} end                               -- MAIL-05b; MAIL-06: never a vendor's
                    if get then
                        out[#out + 1] = {item = tostring(g.item), bags = crafts * (g.count or 1), bank = 0, get = get,
                                         urgency = 'soon',
                                         why = string.format('For %s healing potions for %s (FIGHT-04c, MAIL-05b)', o.make,
                                             names(o))}
                    end
                end
            end
        end
    end
    return out
end)

-- What he made for the others stays in the bags until mailed (a claim of none: Mail sends what he does not keep); his
-- parts for this visit's potions ride in the bags (PROF-40).
P:answer('claims', function(key)
    key = key or me()
    local out = {}
    for item, o in pairs(P.orders()) do
        if o.maker == key and o.owed > 0 and held(item, key) > P.COUNT then
            out[#out + 1] = {item = item, count = 0, where = 'bags', never = {'bank', 'sell'},
                             why = string.format('Healing potions for %s: mailed to them (FIGHT-04c)', names(o))}
        end
    end
    return out
end)

P:answer('top', function(key) return P.top(key) end)
P:answer('maker', function(item) return P.maker(item) end)
P:answer('orders', function() return P.orders() end)
P:answer('debug', function()
    local out = {}
    for item, o in pairs(P.orders()) do
        out[#out + 1] = string.format('%s by %s: %d to make, %d for others', item, short(o.maker), o.make, o.owed)
    end
    return out
end)
-- The rows follow what the others hold (Mail's letters) and the windows read.
for _, ev in ipairs({'Characters.bags', 'Characters.bank', 'Professions.read', 'Characters.levelUp'}) do
    P:listen(ev, function()                -- 11-30 (his stutter): a loot that moved no herb, vial or potion changes no craft
        if ev == 'Characters.bags' and FS.inField() then
            if FS.bagsTouched(FS.bagsIs.crafted) then FS.calm(P, 'crafts', function() P:announce('crafts') end) end
            return
        end
        P:announce('crafts')
    end)
end
