-- ForeverSquire service: Vendor (squire/spec/items.md; ArthasForever2's Game/Merchant rules and Q-VEND quirks).
-- At an open vendor: repairs everything (FIGHT-38), buys what the modules stock by vendor (FIGHT-13), and sells the junk,
-- shown first (SELL-09): the first press lists it, a click keeps an item this visit, the next press sells the rest, one
-- stack at a time (Q-VEND-07). Nothing a module claims as never sold is ever sold; nothing bought in the last 2 hours is
-- sold back (SELL-20); an item a vendor refused is never junk again (SELL-08). Junk is grey (SELL-01); with it goes what
-- the selling rules give a vendor (Bags' 'vendor' fates, from Selling: SELL-05, 06, 07). Away from a vendor the junk
-- joins a vendor stop made anyway, or is a stop of its own in a town from 5 stacks or with the bags full (SELL-17).
local _, FS = ...
local V = FS.module('Vendor', {
    job = 'At a vendor: repairs, buys what the modules stock, and sells the junk, shown first.',
    saved = {version = 1, limit = 100000},
    settings = {
        {key = 'autoRepair', default = true, words = 'Repair everything at any vendor that repairs'},
        {key = 'autoBuy', default = true, words = 'Buy what your kit and supplies need the moment a vendor opens'},
        -- SELL-17c (11-24: "maybe we sell junk when have... lets say at least 5 items?"; ours, adjustable)
        {key = 'junkStacks', default = 5, min = 1, max = 20, step = 1,
         words = 'Stacks of junk before selling it is a stop of its own (SELL-17c)'},
    },
})
V.REPAIR_AFTER, V.READ_AFTER, V.BUY_AFTER = 0.2, 0.4, 0.6     -- Q-VEND-12, 13: a beat after MERCHANT_SHOW
V.SELL_EVERY = 0.25                                            -- Q-VEND-07: one stack every 0.25 s
V.KEEP_BOUGHT = 2 * 3600                                       -- SELL-20 (ours)
V.REFUSAL_NEAR = 1.5                                           -- Q-VEND-10: seconds after a sale its refusal is its
V.FLAG_AFTER = 3                                               -- SELL-12: kept three visits in a row flags a rule

local open, npc, goods, listed, kept, selling, lastSale = false, nil, {}, false, {}, false, nil
local offered = {}                     -- SELL-12: what the shown list held this visit
local saidRoom = false                 -- BAG-31a: "the rest waits for room" is said once a vendor visit

local function mine() return V:charSaved() end
local function me() return FS.game.me() end

---------------------------------------------------------------------------------------------------- what is claimed
-- Every module's claims for this character: {[item key or id] = claim}; `never sell` wins.
-- 11-29: read from Bags' wants (every module's claims, worked out once a frame and shared), not asked of every module
-- again: the junk rebuild asked all of them twice.
local function neverSold()
    local out = {}
    local wants = FS.ask('Bags', 'wants', me())
    if type(wants) == 'table' then
        for k, w in pairs(wants) do
            if type(w) == 'table' and w.never and w.never.sell then out[tostring(k)] = (w.why and w.why[1]) or 'kept' end
        end
        return out
    end
    for _, name in ipairs(FS.answering('claims')) do                -- Bags off: every module asked, as before
        for _, c in ipairs(FS.ask(name, 'claims', me()) or {}) do
            for _, n in ipairs(c.never or {}) do
                if n == 'sell' then out[tostring(c.item)] = c.why or name end
            end
        end
    end
    return out
end
local function claimedNeverSold(key, never)
    return never[key] ~= nil or never[tostring(FS.game.itemId(key))] ~= nil
end

------------------------------------------------------------------------------------------------------------ junk
-- SELL-01: grey stacks a vendor buys (Q-VEND-11: no vendor price, no sale), not claimed, not bought just now, never
-- refused. Most worth first.
function V.junk()
    local s = mine()
    local bags = FS.ask('Characters', 'bags') or {}
    local never = neverSold()
    local now = FS.game.time()
    local out = {}
    for bag, c in pairs(bags) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            local id = FS.game.itemId(e.item)
            local it = id and FS.ask('Item data', 'item', id)
            local bought = s.bought and s.bought[e.item]
            if it and it.quality == 0 and (it.sellPrice or 0) > 0 and not claimedNeverSold(e.item, never)
                    and not (s.refused and s.refused[e.item]) and not (bought and now - bought < V.KEEP_BOUGHT) then
                out[#out + 1] = {bag = bag, slot = slot, item = e.item, count = e.count or 1, name = it.name,
                                 worth = (it.sellPrice or 0) * (e.count or 1)}
            end
        end
    end
    table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.item < b.item end)
    return out
end

-- What a vendor visit sells: the junk (SELL-01), then what the selling rules give a vendor (Bags' 'vendor' fates: SELL-05,
-- 06, 07), never what a module claims as never sold, what Vendor bought in the last 2 hours (SELL-20) or a vendor refused
-- (SELL-08). Most worth first; the junk's entries are `grey`.
function V.saleList()
    local out, seen = {}, {}
    for _, j in ipairs(V.junk()) do
        if not FS.ask('Bags', 'binned', j.item) then                  -- BAG-33: his holding bin is never sold, junk too
            j.grey = true
            out[#out + 1] = j
            seen[j.bag .. ':' .. j.slot] = true
        end
    end
    local s = mine()
    local never = neverSold()
    local now = FS.game.time()
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        -- BAG-10a: a bag beyond what its claim keeps (`free`: the bag rules gave it up) sells, the claim's "never sold"
        -- holding for the ones it keeps
        if f.fate == 'vendor' and not seen[f.bag .. ':' .. f.slot] and (f.free or not claimedNeverSold(f.item, never))
                and not (s.refused and s.refused[f.item]) then
            local bought = s.bought and (s.bought[f.item] or s.bought[tostring(FS.game.itemId(f.item))])
            local it = FS.ask('Item data', 'item', FS.game.itemId(f.item))
            if it and (it.sellPrice or 0) > 0 and not (bought and now - bought < V.KEEP_BOUGHT) then
                out[#out + 1] = {bag = f.bag, slot = f.slot, item = f.item, count = f.count or 1, name = it.name,
                                 worth = (it.sellPrice or 0) * (f.count or 1), why = f.why}
            end
        end
    end
    table.sort(out, function(a, b) if a.worth ~= b.worth then return a.worth > b.worth end return a.item < b.item end)
    return out
end

local function money(c)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return string.format('%dg %ds', g, s) end
    if s > 0 then return string.format('%ds %dc', s, cc) end
    return cc .. 'c'
end

-- SELL-19 ("what item?", 11-14): the row names the item, the most worth first, and its tooltip names them all.
-- {top (words), total, n, names (lines)} of what is not kept.
local function described(list)
    local total, n, names, top = 0, 0, {}, nil
    for _, j in ipairs(list) do
        if not kept[j.item] then
            total, n = total + j.worth, n + 1
            local word = tostring(j.name) .. (j.count > 1 and (' x' .. j.count) or '')
            top = top or tostring(j.name)
            names[#names + 1] = word .. ' ' .. money(j.worth)
        end
    end
    local what = top and (n > 1 and (top .. ' and ' .. (n - 1) .. ' more') or top) or nil
    return what, total, n, names
end
V.described = described

-- The sale row while a vendor is open: "Sell junk: X" lists it (the first press), then "Sell X for Y" sells (SELL-09).
-- SELL-19a (12-06, "dont' need to see 2 lists, the loot window is all i need i don't need a vendor hover of what i'm
-- selling"): at the vendor the row's tooltip is one line, the sale window is the list (was: every item, SELL-19).
function V.showSale()
    if not open then V:drop('sell'); return end
    local list = V.saleList()
    local what, total, n = described(list)
    if #list == 0 then V:drop('sell'); return end
    if not listed then
        V:need('sell', {words = 'Sell junk: ' .. tostring(what) .. ', ' .. money(total), urgency = 'now', kit = true,
                        why = 'Press to see the list first: a click keeps an item this visit (SELL-09)'})
    else
        for _, j in ipairs(list) do offered[j.item] = true end                    -- SELL-12: shown this visit
        V:need('sell', {words = n == 0 and 'Sell junk: everything kept' or ('Sell ' .. what .. ' for ' .. money(total)),
                        urgency = 'now', kit = true,
                        why = n == 0 and 'Everything on the list is kept this visit'
                            or 'Sells what the list beside the vendor shows (SELL-09)',
                        wait = n == 0 and 'everything kept this visit' or nil})
    end
    V:announce('junk', list, listed)
end

-- SELL-12 (Game/Visit.lua V.leave): leaving a vendor whose list was shown, an item kept again adds to its streak and one
-- shown and sold (or put back) starts again; the third visit in a row says a rule may be wrong. Only the visits that
-- showed the item count (ours: a vendor opened only to repair says nothing of it).
function V.leave()
    if not listed then return end
    local s = mine()
    s.skips = s.skips or {}
    for item in pairs(offered) do
        if kept[item] then
            s.skips[item] = (s.skips[item] or 0) + 1
            if s.skips[item] == V.FLAG_AFTER then
                local why
                for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do if f.item == item and f.fate == 'vendor' then why = f.why end end
                local name = tostring(FS.ask('Item data', 'name', FS.game.itemId(item)) or item)
                FS.game.say(string.format('You kept %s out of the sale %d visits in a row: a rule may be wrong (%s).', name,
                    s.skips[item], tostring(why or 'grey: junk, SELL-01')))
                s.flagged = s.flagged or {}
                s.flagged[item] = {at = FS.game.time(), why = why or 'SELL-01'}
                V:announce('flagged', item, why)
            end
        else
            s.skips[item] = nil
        end
    end
end

-- One stack every 0.25 s, each slot checked again (vendor up, same item), until the list is done or the vendor closes.
-- 11-30 later ("sell junk is like selling 1 item at a time and now its really really slow"; his session: three presses
-- sold slot 5:4, the last two on a bag read 4.5 s old, nothing sold): each slot is read from the game itself before the
-- sale, and every press's sale is kept for Send debug (`lastSell`).
local lastSell
local function sellNext(queue, i)
    if not (open and FS.game.merchantShown()) then
        selling = false
        if lastSell then lastSell.ended = 'the vendor closed' end
        return
    end
    local j = queue[i]
    if not j then
        selling = false
        if lastSell then lastSell.ended = 'done'; lastSell.took = FS.game.now() - lastSell.t end
        V:announce('saleDone', lastSell and lastSell.soldN or 0, lastSell and lastSell.soldWorth or 0)   -- UI-65
        V.showSale()
        return
    end
    local e = FS.game.slotItem(j.bag, j.slot)
    local line = string.format('%s %d:%d', tostring(j.name or j.item), j.bag, j.slot)
    if e and e.item == j.item and not e.locked then
        lastSale = {item = j.item, at = FS.game.now()}
        FS.game.sell(j.bag, j.slot)
        line = line .. ' sold'
        if lastSell then lastSell.soldN, lastSell.soldWorth = (lastSell.soldN or 0) + 1, (lastSell.soldWorth or 0) + (j.worth or 0) end
        V:announce('sold', j.bag .. ':' .. j.slot, j.item)                       -- UI-65: the sale window shows it go
    else
        line = line .. (not e and ' gone already' or (e.locked and ' locked' or ' another item there'))
    end
    if lastSell then lastSell.steps[#lastSell.steps + 1] = line end
    V:after(V.SELL_EVERY, function() sellNext(queue, i + 1) end, 'sell')
end
function V.sell()
    if selling then return end
    local queue, greys, rest = {}, {}, {}
    local allGrey = true
    for _, j in ipairs(V.saleList()) do
        if kept[j.item] or FS.ask('Bags', 'binned', j.item) then          -- SELL-09a: ticked into the bin just now too
            if j.grey then allGrey = false end
        else
            queue[#queue + 1] = j
            if j.grey then greys[#greys + 1] = j else rest[#rest + 1] = j end
        end
    end
    local names = {}
    for _, j in ipairs(queue) do names[#names + 1] = tostring(j.name or j.item) end
    local keptN = 0
    for _ in pairs(kept) do keptN = keptN + 1 end
    lastSell = {at = FS.game.time(), t = FS.game.now(), listed = #V.saleList(), queue = names, kept = keptN, steps = {}}
    if #queue == 0 then lastSell.ended = 'nothing to sell'; return end
    selling = true
    -- CITY-08c: once junk was sold this town visit, new junk is no stop of its own until the next (the bags full aside)
    local v = FS.ask('Errands', 'visit')
    local s = mine()
    if v and v.key then s.junkVisit = {visit = v.key, npc = s.junkVisit and s.junkVisit.npc, sold = true} end
    -- SELL-15: every grey in the bags is junk and none was kept: the game's own Sell Junk, at once
    local greysHeld = 0
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for _, e in pairs(type(c) == 'table' and c.items or {}) do
            local it = FS.ask('Item data', 'item', FS.game.itemId(e.item))
            if it and it.quality == 0 and (it.sellPrice or 0) > 0 then greysHeld = greysHeld + 1 end
        end
    end
    if #greys > 0 and allGrey and greysHeld == #greys and FS.game.sellAllJunk() then
        lastSell.steps[#lastSell.steps + 1] = string.format("the game's Sell Junk: %d greys", #greys)
        for _, g in ipairs(greys) do                                              -- UI-65: each grey goes in the window
            lastSell.soldN, lastSell.soldWorth = (lastSell.soldN or 0) + 1, (lastSell.soldWorth or 0) + (g.worth or 0)
            V:announce('sold', g.bag .. ':' .. g.slot, g.item)
        end
        if #rest == 0 then
            selling = false
            lastSell.ended = 'done'
            V:after(0.5, function() V:announce('saleDone', lastSell.soldN or 0, lastSell.soldWorth or 0) end, 'sale done')
            return
        end
        sellNext(rest, 1)                                     -- the selling rules' stacks, one at a time after it
        return
    end
    sellNext(queue, 1)
end

------------------------------------------------------------------------------------------------------------- buys
-- FIGHT-13: what the modules stock by vendor, short in the bags, from what this vendor sells. The bank comes first when
-- a stock takes from it and holds enough.
-- `atVendor`: at an open vendor a craft's part that is short is topped off whatever its refill line says (JOURNEY-06f:
-- `topOff`); food and drink keep their half line there too (FIGHT-12a).
function V.wants(atVendor)
    local out = {}
    local stock = (FS.ask('Bags', 'lists', me()) or {}).stock or {}   -- 11-29: Bags' own pass, not every module again
    local hides = FS.ask('Director', 'hides') or {}                    -- CRAFT-MODE-01: leveling stock waits
    for _, name in ipairs(FS.answering('stock')) do
        for _, st in ipairs(hides[name] and {} or stock[name] or {}) do
            local ways, viaBank, viaVendor = st.get or {}, false, false
            for _, w in ipairs(ways) do
                if w == 'vendor' then viaVendor = true break end
                if w == 'bank' then viaBank = true end
            end
            if viaVendor then
                local have = FS.ask('Characters', 'count', st.item, 'bags') or 0
                local banked = FS.ask('Characters', 'count', st.item, 'bank') or 0
                local short = (st.bags or 0) - have
                if viaBank then short = short - banked end
                -- FIGHT-17e: what is sold only in whole lots is short only by whole lots (no stop for less than one)
                if st.lot and st.lot > 1 then short = math.floor(short / st.lot) * st.lot end
                if short > 0 and (not st.refill or have <= st.refill or (atVendor and st.topOff)) then
                    -- FIGHT-14: every buy says have, want and why
                    out[#out + 1] = {item = st.item, short = short, have = have, want = st.bags or 0, why = st.why, by = name,
                                     near = st.near}
                end
            end
        end
    end
    return out
end

-- BAG-31a: the room left in the general bags' stacks of an item (counted once for all the wants of that item), and its
-- stack size; an unknown stack size decides nothing (Q-ITEM-25).
local function stackRoom(id)
    local it = FS.ask('Item data', 'item', id)
    local size = it and tonumber(it.stack)
    if not size or size < 1 then return nil, nil end
    local part = 0
    for _, c in pairs(FS.ask('Characters', 'bags') or {}) do
        if type(c) == 'table' and (c.family or 0) == 0 and not c.reagent then
            for _, e in pairs(c.items or {}) do
                if FS.game.itemId(e.item) == id then part = part + math.max(0, size - (e.count or 1)) end
            end
        end
    end
    return size, part
end
-- BAG-31a (11-17, Bumblewit at 1 free slot: "it told me to buy course thread and it just went off on its own"): a vendor
-- window buys by itself only what the general bags take now, less what waits in the mail and on its way (it takes bag
-- slots when collected), the wants in their order; the rest waits, said once. FIGHT-14: each buy says have, want and why.
-- Q-VEND-14 (11-29, a new hunter at Uualia Suncrest: the list read again on MERCHANT_UPDATE a beat after the window
-- opened, the one buy found nothing, his arrows never bought): the buy runs again whenever the list is read, what it
-- bought at this window counted (the bags may not show it yet), so nothing is bought twice; each run is kept for Send
-- debug (`lastBuy`).
local boughtHere = {}                -- [item id] = {qty, have}: what this window's buys took, and what was held then
local lastBuy
function V.buy()
    if not (open and V:setting('autoBuy')) then
        lastBuy = {at = FS.game.time(), skipped = open and 'autoBuy off' or 'no vendor open'}
        return
    end
    local byId = {}
    for _, g in ipairs(goods) do if not g.currency then byId[g.id] = g end end
    local cash = FS.game.money()
    local free = (FS.ask('Characters', 'free') or 0) - (FS.ask('Mail', 'waitingSlots') or 0)
    local parts, short = {}, false
    local log = {}
    lastBuy = {at = FS.game.time(), goods = #goods, cash = cash, free = free, lines = log}
    for _, w in ipairs(V.wants(true)) do
        local id = tonumber(w.item) or FS.game.itemId(w.item)
        local g = byId[id]
        local b = boughtHere[id]
        local already = b and math.max(0, b.qty - math.max(0, (w.have or 0) - b.have)) or 0
        local want = (w.short or 0) - already
        if not g then
            log[#log + 1] = tostring(id) .. ': not sold here'
        elseif want <= 0 then
            log[#log + 1] = tostring(id) .. ': bought here already'
        end
        if g and want > 0 then
            -- FIGHT-17b, 17c: ammo only in whole lots that fit (never past full), and only the quiver's room now
            local ammo = FS.ask('Hunter', 'isAmmo', id) == true
            local lots = ammo and math.floor(want / g.lot) or math.ceil(want / g.lot)     -- Q-VEND-02: a price is a lot's
            -- FIGHT-12c: a limited stock short of the want: what is there is bought, the rest is no trip back here
            if g.available >= 0 and g.available * g.lot < want then V.markSoldOut(id) end
            if g.available >= 0 then lots = math.min(lots, math.floor(g.available)) end     -- Q-VEND-04
            local qty = lots * g.lot
            if g.maxStack and g.maxStack > 0 then qty = math.min(qty, g.maxStack) end
            local quiver = ammo and FS.ask('Hunter', 'ammoRoom', id) or nil
            if quiver then qty = math.min(qty, math.floor(quiver / g.lot) * g.lot) end
            local size, part
            if not quiver then size, part = stackRoom(g.id) end
            if size then
                if parts[g.id] == nil then parts[g.id] = part end
                part = parts[g.id]
                local room = math.max(0, free) * size + part
                if qty > room then
                    qty = math.floor(room / g.lot) * g.lot
                    short = true
                end
            end
            -- MONEY-20 (11-29, Idlewood sent round Ironforge's vendors for 20 Sweet Nectar with 15s): at the counter he
            -- stands at, what the gold covers
            if g.price and g.price > 0 and math.ceil(qty / g.lot) * g.price > cash then
                qty = math.floor(cash / g.price) * g.lot
            end
            local cost = math.ceil(qty / g.lot) * g.price
            log[#log + 1] = string.format('%s: short %d, %d at %dc (cash %d, lots %d, avail %s, max %s)', tostring(id), want,
                qty, cost, cash, lots, tostring(g.available), tostring(g.maxStack))
            if qty > 0 and cost <= cash then
                FS.game.buy(g.index, qty)
                boughtHere[id] = {qty = ((boughtHere[id] or {}).qty or 0) + qty, have = w.have or 0}
                cash = cash - cost
                if size then
                    local fromPart = math.min(part, qty)
                    local slots = math.ceil((qty - fromPart) / size)
                    parts[g.id] = part - fromPart + (slots * size - (qty - fromPart))
                    free = free - slots
                end
                local s = mine()
                s.bought = s.bought or {}
                s.bought[tostring(g.id)] = FS.game.time()                       -- SELL-20
                FS.game.say(string.format('Bought %d %s for %s: %d of %d in your bags now (%s).', qty,
                    tostring(g.name or FS.ask('Item data', 'name', g.id)), money(cost), (w.have or 0) + qty, w.want or 0,
                    tostring(w.why or w.by)))
                V:announce('bought', g.id, qty, cost, w.by)
            end
        end
    end
    if short and not saidRoom then
        saidRoom = true
        FS.game.say('Your bags are full: the rest of the buying here waits for room (sell your junk or bank first).')
    end
end

---------------------------------------------------------------------------------------------------------- repairs
function V.repair()
    if not (open and V:setting('autoRepair')) then return end
    local cost, can = FS.game.repairCost()
    if cost and cost > 0 then V:announce('repairCost', cost) end          -- Gold holds back the dearest of 14 days
    if cost and can and cost > 0 and cost <= FS.game.money() then
        FS.game.repairAll()
        V:announce('repaired', cost)
    end
end

--------------------------------------------------------------------------------------------------------- the trips
-- FIGHT-37: repair whenever a repairer is close and any gear needs it: one within 150 yd of him, else in a town the
-- closest within the town's reach; none of those, no row. FIGHT-12: what the kit is short of is bought on a city visit,
-- at the nearest vendor of the town that sells it (the vendors he met first, then the guide's). Both are the leaving kit
-- (Party). A town's reach is Errands' (CITY-07: 300 yd of him; a capital's whole map or its own reach).
V.REPAIR_NEAR = 150
V.AT_FEET = 40                       -- FIELD-04a: a vendor within 40 yd is the one he stands at
V.JUNK_STICKY = 40                   -- SELL-17a: the junk's vendor stays unless another is this much nearer (ours)
local function worn()
    for _, e in pairs(FS.ask('Characters', 'equipped') or {}) do
        if e.durMax and e.dur and e.dur < e.durMax then return true end
    end
    return false
end
local function nearest(list)
    local best, bestYd = FS.ask('Travel', 'nearest', list)  -- ROUTE-07: out of a town by the walk; the yards straight
    return best, bestYd
end
-- CITY-07 (Errands' reach, never a number of ours): straight yards that hold a town's stops.
function V.townReach() return FS.setting('Errands', 'reach') or 300 end
local function inTownReach(p, yd)
    local here = FS.ask('Travel', 'here')
    if here and here.map and FS.game.CAPITALS[here.map] then
        if p and p.map == here.map then return true end
        return yd ~= nil and yd <= (FS.setting('Errands', 'capitalReach') or V.townReach())
    end
    return yd ~= nil and yd <= V.townReach()
end
V.inTownReach = inTownReach
-- PROF-40a: of a list of places, the one nearest a place (straight, in world yards; another continent never).
function V.closestTo(list, p)
    if not (p and p.map and p.x and p.y) then return nil end
    local c0, wx0, wy0 = FS.game.toWorld(p.map, p.x, p.y)
    if not wx0 then return nil end
    local best, bestD
    for _, n in ipairs(list or {}) do
        local c, wx, wy = FS.game.toWorld(n.map, n.x, n.y)
        if wx and c == c0 then
            local d = math.sqrt((wx - wx0) ^ 2 + (wy - wy0) ^ 2)
            if not bestD or d < bestD then best, bestD = n, d end
        end
    end
    return best
end

-- The vendors of his side by map (QuestieDB's vendor flag), read once: any vendor buys the junk.
local vendorMaps, vendorIds, vendorSide
local function vendorsOn(map)
    local side = FS.game.side()
    if not vendorMaps or vendorSide ~= side then
        local maps, ids = {}, {}
        for _, n in ipairs(FS.ask('Quest data', 'serving', 'VENDOR', side) or {}) do
            if n.map and n.x and n.y then
                maps[n.map] = maps[n.map] or {}
                table.insert(maps[n.map], n)
                ids[n.id] = true
            end
        end
        if next(ids) == nil then return {} end                 -- no data yet: asked again next time
        vendorMaps, vendorIds, vendorSide = maps, ids, side
    end
    return vendorMaps[map] or {}
end
local function isVendor(id)
    id = tonumber(id)
    if not id then return false end
    vendorsOn(-1)
    return (vendorIds and vendorIds[id]) or FS.ask('World', 'sells', id) ~= nil
end
local function placeOfNpc(n) return {map = n.map, x = n.x, y = n.y, name = n.name, npc = n.id} end
-- The nearest vendor of his side on his map within `reach` straight yards: npc, yards.
local function nearestVendor(reach)
    local here = FS.ask('Travel', 'here')
    if not (here and here.map) then return nil end
    local best, bestYd
    for _, n in ipairs(vendorsOn(here.map)) do
        local yd = FS.ask('Travel', 'yards', n)
        if yd and yd <= reach and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
    end
    return best, bestYd
end

-- CITY-08f, 08g: what lasts the town visit (the junk's vendor, junk sold), kept with it; out of town 'field'.
local function visitKey(town)
    if not town then return 'field' end
    local v = FS.ask('Errands', 'visit')
    return v and v.key or 'town'
end
-- FIGHT-12c (12-06, Party, Stormwind: "its just stuck on buying 1 thing i can't buy, a potion, they have limited
-- supply"; "supposed to start me finding all the quests for deadmines": Charys Yserian had 2 Healing Potions of the 5,
-- the shop row sent him back to her, and leaving town waited on it, so the Deadmines pickups never led): a vendor whose
-- limited stock (the game's own count in her list, Q-VEND-04) is short of what is wanted is sold out of that item for
-- UI-08d's while: the visit, at most V.SOLD_OUT_FOR. The shop row goes to another vendor of the town that sells it, else
-- it is greyed in place, so it holds nothing up.
V.SOLD_OUT_FOR = 10 * 60
local function soldKey(vendor, item) return tostring(tonumber(vendor) or vendor) .. ':' .. tostring(tonumber(item) or item) end
function V.markSoldOut(item)
    local s = mine()
    if not (s and npc and item) then return end
    local t = FS.game.time()
    s.soldOut = s.soldOut or {}
    for k, e in pairs(s.soldOut) do
        if type(e) ~= 'table' or t - (tonumber(e.at) or 0) > V.SOLD_OUT_FOR then s.soldOut[k] = nil end
    end
    s.soldOut[soldKey(npc, item)] = {at = t, visit = visitKey(FS.ask('Travel', 'inTown') == true)}
    -- its while over, the shop row is worked out again even if he stood still
    V:after(V.SOLD_OUT_FOR + 1, function() if not open then V.trips() end end, 'sold out ends')
end
function V.soldOut(vendor, item)
    local s = mine()
    local e = s and s.soldOut and s.soldOut[soldKey(vendor, item)]
    if type(e) ~= 'table' then return false end
    return FS.game.time() - (tonumber(e.at) or 0) <= V.SOLD_OUT_FOR
        and e.visit == visitKey(FS.ask('Travel', 'inTown') == true)
end

local function junkState(vk)
    local s = mine()
    if not (s.junkVisit and s.junkVisit.visit == vk) then s.junkVisit = {visit = vk} end
    return s.junkVisit
end

-- SELL-17: a vendor stop made anyway (another row at a vendor, not greyed, in reach): the junk joins it, the nearest, or
-- the visit's junk vendor when it is one of them. {place, yd, why}.
local function madeStop(town, prefer)
    local best
    for _, e in ipairs(FS.needs.list()) do
        local n = e.need
        local p = n.place
        if not (e.owner == 'Vendor' and e.key == 'sell') and not n.quick and not n.wait and type(p) == 'table' and p.map
                and p.npc and isVendor(p.npc) then
            local yd = FS.ask('Travel', 'yards', p)
            local ok = (town and inTownReach(p, yd)) or (not town and yd ~= nil and yd <= V.townReach())
            local mine = prefer and tonumber(p.npc) == tonumber(prefer)
            if ok and yd and (not best or (mine and not best.mine) or (mine == best.mine and yd < best.yd)) then
                best = {place = p, yd = yd, why = n.words, mine = mine or false}
            end
        end
    end
    return best
end

-- SELL-17a, 17b: the vendor picked for the junk stays: in a town for the visit while it is within the town's reach (300
-- yd straight: farther, junk is never a trip of its own and goes to the nearest); out of town while it is no more than
-- 40 yd farther than the nearest.
local function junkVendor(town, vk)
    local reach = V.townReach()
    local best, bestYd = nearestVendor(reach)
    local st = junkState(vk)
    if st.npc then
        local n = FS.ask('Quest data', 'npc', st.npc) or FS.ask('World', 'npc', st.npc)
        local yd = n and n.map and FS.ask('Travel', 'yards', n)
        if yd and yd <= reach and (town or not bestYd or yd <= bestYd + V.JUNK_STICKY) then
            return {place = placeOfNpc({map = n.map, x = n.x, y = n.y, name = n.name, id = tonumber(st.npc)}), yd = yd}
        end
    end
    if not best then return nil end
    st.npc = best.id
    return {place = placeOfNpc(best), yd = bestYd}
end

-- SELL-17, 17a..c, FIELD-04a, BAG-28a, 28c (ArthasForever2's Errands junkVendor): away from a vendor the junk joins a
-- vendor stop made anyway or the vendor he stands at, whatever its count; in a town it is a stop of its own at the
-- nearest vendor from 5 stacks (adjustable), not again once junk was sold this visit (CITY-08c), and whatever its count
-- with the bags full (BAG-28a); out of town only with the bags full, at the nearest vendor within the town's reach
-- (BAG-28c). Never a far trip of its own.
local junkStop
-- OTHER-11f (11-30 later, "town is extremely choppy": walking a town, every 25 yd re-read every stack's fate, 53-58 ms of a
-- 85-92 ms frame every 4 s): the sale list changes only with the bags, the claims, a vendor or a refusal, and each of those
-- works the trips out again (tripsSoon, the vendor events); a walk reuses the list, and nothing older than V.SALE_KEEP
-- seconds is used.
V.SALE_KEEP = 30
local saleKept, saleAt, saleGen, saleGenAt, saleFull = nil, -1e9, 0, -1, nil
local saleHard, saleHardAt = 0, -1                     -- the claims, a vendor or a refusal moved: never reused
function V.saleChanged(hard)
    saleGen = saleGen + 1
    if hard then saleHard = saleHard + 1 end
end
-- OTHER-11g (11-30 later, bags full in the field: each loot read every stack's fate again for the "a vendor near makes
-- the room" row, 50-77 ms): out of a town a loot that leaves the bags as full as they were reuses the list for
-- V.FIELD_TRIPS seconds (the row only points the way; an open vendor's own list is always the moment's).
local function saleNow(field)
    local t = FS.game.now()
    local full = (FS.ask('Characters', 'free') or 1) <= 0
    if saleKept and t - saleAt < V.SALE_KEEP then
        if saleGenAt == saleGen then return saleKept end
        if field and full == saleFull and saleHardAt == saleHard and #saleKept > 0 and t - saleAt < V.FIELD_TRIPS then
            return saleKept                                -- an empty list (made before the bags were read) never stands
        end
    end
    saleKept, saleAt, saleGenAt, saleFull, saleHardAt = V.saleList(), t, saleGen, full, saleHard
    return saleKept
end
-- BAG-28d: full is no free slot and no bag of his to put on right here (its slots are the room)
local function bagsFull()
    return (FS.ask('Characters', 'free') or 1) <= 0 and not FS.ask('Tailoring', 'putOnHere')
end
V.bagsFull = bagsFull
function V.junkTrip(town)
    junkStop = nil
    -- 11-29 (the sale list reads every module's claims: ~30 ms in the test game, several times that in WoW, on every
    -- bag change): out of town the junk is a stop only with the bags full, a vendor at his feet or a vendor stop made
    -- anyway, so nothing is worked out while none of those holds (most loots).
    if not town and not bagsFull() and not nearestVendor(V.AT_FEET) and not madeStop(false) then
        V:drop('sell')
        return
    end
    local list = saleNow(not town)                                                           -- OTHER-11f, 11g
    if #list == 0 or not (FS.ask('Travel', 'here') or {}).map then V:drop('sell'); return end
    local vk = visitKey(town)
    local st = junkState(vk)
    local full = bagsFull()
    local min = V:setting('junkStacks') or 5
    local pick, rule
    local made = madeStop(town, st.npc)
    local feet, feetYd = nearestVendor(V.AT_FEET)
    local own = town and (full or (#list >= min and not st.sold))
    -- SELL-17a, CITY-08a (11-29: "Sell junk" went Grenil, Katrina, Macey, Grenil in 40 s as he walked the Commons): the
    -- junk that is a stop of its own takes the vendor at his feet once, and that vendor stays for the visit
    if own and not st.npc and feet and feet.id then st.npc = tonumber(feet.id) end
    if own and st.npc then
        -- SELL-17a, CITY-08a: in a town the visit's junk vendor stays while it is within the town's reach
        pick = junkVendor(true, vk)
        if pick then
            rule = (made and made.place.npc == pick.place.npc) and ('It joins a vendor stop made anyway: ' .. tostring(made.why) .. ' (SELL-17)')
                or (full and 'Your bags are full: the sale makes the room (BAG-28a)')
                or string.format('%d stacks make it a stop of its own (SELL-17c: from %d)', #list, min)
        end
    end
    if pick then
        -- the visit's vendor, kept
    elseif made then
        pick, rule = made, 'It joins a vendor stop made anyway: ' .. tostring(made.why) .. ' (SELL-17)'
        if town then st.npc = tonumber(made.place.npc) end
    elseif feet then
        pick, rule = {place = placeOfNpc(feet), yd = feetYd}, 'The vendor at your feet takes it (FIELD-04a, SELL-17c)'
    elseif town and full then
        pick, rule = junkVendor(true, vk), 'Your bags are full: the sale makes the room (BAG-28a)'
    elseif town and #list >= min and not st.sold then
        pick, rule = junkVendor(true, vk), string.format('%d stacks make it a stop of its own (SELL-17c: from %d)', #list, min)
    elseif not town and full then
        pick, rule = junkVendor(false, vk), 'Your bags are full: a vendor near makes the room before anything is destroyed (BAG-28c)'
    end
    if not pick then V:drop('sell'); return end
    local what, total, _, names = described(list)
    local p = pick.place
    junkStop = {place = p, yd = pick.yd, name = p.name, npc = p.npc}
    V:need('sell', {words = 'Sell junk: ' .. tostring(what) .. ' · ' .. tostring(p.name),
                    urgency = (not town and full) and 'now' or (town and 'soon' or 'way'), kit = true,
                    why = table.concat(names, '\n') .. '\n' .. money(total) .. ' in all. ' .. rule, place = p})
end

-- `later`: the junk stop is left to the caller (the settled rebuild works it out a frame after the rest).
function V.trips(later)
    if open or FS.ask('Travel', 'inTown') == nil then V:drop('repair'); V:drop('shop'); return end
    local town = FS.ask('Travel', 'inTown') == true
    -- repair
    if worn() then
        -- DATA-09a: World's repairers (those he saw repair first; one he read that does not repair is passed)
        local r, yd = nearest(FS.ask('World', 'spots', 'repair') or FS.ask('Quest data', 'serving', 'REPAIR', FS.game.side()))
        if r and (yd <= V.REPAIR_NEAR or (town and inTownReach(r, yd))) then
            V:need('repair', {words = 'Repair · ' .. tostring(r.name), urgency = town and 'soon' or 'way', kit = true,
                              why = 'Your gear needs it and a repairer is close (FIGHT-37)',
                              place = {map = r.map, x = r.x, y = r.y, name = r.name, npc = r.id}})
        else
            V:drop('repair')
        end
    else
        V:drop('repair')
    end
    -- the kit's shopping, in a town only
    if not town then V:drop('shop'); if not later then V.junkTrip(false) end; return end
    -- MONEY-20: a buy is a trip only once its gold is there (what he holds, the whole top-up); else it waits, greyed
    local cash = FS.game.money()
    local wants, poor = {}, {}
    for _, w in ipairs(V.wants()) do
        local v = FS.ask('World', 'vendorPrice', tostring(FS.game.itemId(w.item)))
        local cost = (v and v.unit or 0) * (w.short or 0)
        if cost <= cash then
            cash = cash - cost
            wants[#wants + 1] = w
        else
            poor[#poor + 1] = {w = w, cost = cost}
        end
    end
    local byVendor, gone = {}, {}
    for _, w in ipairs(wants) do
        local itemId = FS.game.itemId(w.item)
        local ids = FS.ask('World', 'vendorsOf', itemId) or {}
        local list, out = {}, nil
        for _, id in ipairs(ids) do
            local n = FS.ask('World', 'npc', id)
            if n and n.map then
                local e = {map = n.map, x = n.x, y = n.y, name = n.name, id = id}
                if V.soldOut(id, itemId) then                                     -- FIGHT-12c
                    local oyd = FS.ask('Travel', 'yards', e)
                    if inTownReach(e, oyd) then out = out or e end
                else
                    list[#list + 1] = e
                end
            end
        end
        local v, yd = nearest(list)
        -- PROF-40a (11-29: "if we are going to the forge and need blacksmithing supplies prefer to buy them from Thurgrum
        -- Deepforge in ironforge"): a craft's part is bought from the vendor nearest where the craft is made (its forge or
        -- anvil), when that vendor is in this town; else the one nearest him
        if w.near then
            local nv = V.closestTo(list, w.near)
            local nyd = nv and FS.ask('Travel', 'yards', nv)
            if nv and inTownReach(nv, nyd) then v, yd = nv, nyd end
        end
        if v and inTownReach(v, yd) then
            byVendor[v.id] = byVendor[v.id] or {v = v, yd = yd, items = {}}
            table.insert(byVendor[v.id].items, w)
        elseif out then
            gone[#gone + 1] = {w = w, v = out}                                    -- FIGHT-12c
        end
    end
    local best
    for _, b in pairs(byVendor) do if not best or #b.items > #best.items or (#b.items == #best.items and b.yd < best.yd) then best = b end end
    if not best and #poor > 0 then
        local names, need = {}, 0
        for _, p in ipairs(poor) do
            names[#names + 1] = string.format('%s: %d of %d', tostring(FS.ask('Item data', 'name', FS.game.itemId(p.w.item))),
                p.w.have or 0, p.w.want or 0)
            need = need + p.cost
        end
        V:need('shop', {words = 'Buy ' .. #poor .. (#poor == 1 and ' thing' or ' things'), urgency = 'soon', kit = true,
                        wait = string.format('Waits for gold: %s, you have %s (MONEY-20)', money(need), money(FS.game.money())),
                        why = table.concat(names, '\n') .. '\nBought where you stand at a vendor as far as your gold goes'})
    elseif not best and #gone > 0 then
        -- FIGHT-12c: sold out where it is sold in this town: greyed in place, the town's leaving never waits on it
        local names = {}
        for _, g in ipairs(gone) do
            names[#names + 1] = string.format('%s: %d of %d', tostring(FS.ask('Item data', 'name', FS.game.itemId(g.w.item))),
                g.w.have or 0, g.w.want or 0)
        end
        V:need('shop', {words = 'Buy ' .. #gone .. (#gone == 1 and ' thing' or ' things') .. ' · ' .. tostring(gone[1].v.name),
                        urgency = 'soon', kit = true,
                        wait = string.format('Sold out at %s: its stock is limited. Asked again in %d min or on your next '
                            .. 'visit (FIGHT-12c)', tostring(gone[1].v.name), math.floor(V.SOLD_OUT_FOR / 60)),
                        why = table.concat(names, '\n') .. '\nWhat the vendor had was bought; the rest waits (FIGHT-12c, UI-08d)'})
    elseif not best then V:drop('shop')
    else
        -- FIGHT-14: each says what is held, what is wanted and why
        local names = {}
        for _, w in ipairs(best.items) do
            names[#names + 1] = string.format('%s: %d of %d, %d to buy (%s)', tostring(FS.ask('Item data', 'name', FS.game.itemId(w.item))),
                w.have or 0, w.want or 0, w.short, tostring(w.why or w.by))
        end
        V:need('shop', {words = 'Buy ' .. #best.items .. (#best.items == 1 and ' thing' or ' things') .. ' · ' .. tostring(best.v.name),
                        urgency = 'soon', kit = true, why = table.concat(names, '\n') .. '\n(FIGHT-12: topped up on a city visit)',
                        place = {map = best.v.map, x = best.v.x, y = best.v.y, name = best.v.name, npc = best.v.id}})
    end
    if not later then V.junkTrip(true) end
end
V.junkStopNow = function() return junkStop end

----------------------------------------------------------------------------------------------------------- events
V:listen('MERCHANT_SHOW', function()
    V.saleChanged(true)                                                          -- OTHER-11f
    V:drop('repair'); V:drop('shop'); V:drop('sell')
    open, listed, kept, npc, offered, saidRoom = true, false, {}, (FS.game.npc()), {}, false
    boughtHere = {}
    V:after(V.REPAIR_AFTER, V.repair, 'repair')
    V:after(V.READ_AFTER, function()
        goods = FS.game.merchantItems()
        V:announce('read', npc, goods)                                         -- World keeps what each vendor sells
        V.showSale()
    end, 'read')
    V:after(V.BUY_AFTER, V.buy, 'buy')
end)
V:listen('MERCHANT_UPDATE', function()
    if not open then return end
    V:after(V.READ_AFTER, function()
        goods = FS.game.merchantItems()
        V.buy()                                                                  -- Q-VEND-14: the list read again
    end, 'read')
end)
-- FIGHT-18c: his press on the ammo row (or any kit row) at an open vendor buys there
V:listen('Hunter.buyHere', function() if open then V.buy() end end)
V:listen('MERCHANT_CLOSED', function()
    V.saleChanged(true)                                                          -- OTHER-11f
    if open then V.leave() end                                                   -- SELL-12
    open, selling, listed, kept, goods, offered = false, false, false, {}, {}, {}     -- leaving forgets the clicks
    boughtHere = {}
    V:drop('sell')
end)
V:listen('Characters.bags', function() if open and not selling then V.showSale() end end)
-- OTHER-11e (11-30: 27 ms on every step out there): out of a town the trips are looked at again every V.FIELD_TRIPS
-- seconds while he walks; on the rest at once. OTHER-11ab (12-05, "stuttter, its bad in the big city": each 25 yd step in
-- Stormwind weighed every vendor, repairer and junk stop again, ~1-3 ms in the test game, ~15-35 ms in his): in a town
-- every V.TOWN_TRIPS seconds while he walks; entering or leaving it at once. What he holds, a vendor's window, the claims
-- and the gold still work them out at once (tripsSoon, the vendor events).
V.FIELD_TRIPS = 15
V.TOWN_TRIPS = 10
local tripsAt, tripsTown = -1e9, nil
for _, e in ipairs({'Travel.changed', 'MERCHANT_CLOSED', 'Core.ready', 'Travel.walks'}) do
    V:listen(e, function(inTown)
        local t = FS.game.now()
        if e == 'Travel.changed' and inTown == false and tripsTown == false and t - tripsAt < V.FIELD_TRIPS then return end
        if e == 'Travel.changed' and inTown == true and tripsTown == true and t - tripsAt < V.TOWN_TRIPS then return end
        tripsAt = t
        if e == 'Travel.changed' then tripsTown = inTown end
        V.trips()
    end)
end
-- 11-29 (his saved file in the test game: "Sell junk: Lesser Mana Potion" stood after Bags had moved the potions to the
-- bank): what the sale lists follows the other modules' claims, so the trips are worked out again when those change,
-- once a frame at most.
local tripsQueued = false
local function tripsSoon()
    V.saleChanged()                                                              -- OTHER-11f: bags or claims moved
    if tripsQueued then return end
    tripsQueued = true
    local phase = 1
    V:task(function()                                  -- 11-29: the shopping, then the junk a frame later (each heavy)
        if phase == 1 then
            tripsQueued = false
            V.trips(true)
            phase = 2
            return true
        end
        local town = FS.ask('Travel', 'inTown')
        if not open and town ~= nil then V.junkTrip(town == true) end
        return nil
    end, {label = 'trips'})
end
-- 11-29: a loot or a sale changes the bags several times a second, and each change moves Gear and the claims after it;
-- the trips wait until all of it settles (V.BAGS_QUIET seconds) and are worked out once.
V.BAGS_QUIET = 0.5
local bagsAt, bagsWaiting = 0, false
local function bagsSettled()
    if FS.game.now() - bagsAt < V.BAGS_QUIET then V:after(V.BAGS_QUIET, bagsSettled, 'bags settle'); return end
    bagsWaiting = false
    tripsSoon()
end
local function settle()
    bagsAt = FS.game.now()
    if not bagsWaiting then bagsWaiting = true; V:after(V.BAGS_QUIET, bagsSettled, 'bags settle') end
end
for _, e in ipairs({'Characters.bags', 'Characters.equipped', 'Characters.bank', 'Characters.skills', 'Characters.levelUp',
                    'Craft routes.built', 'Gear.changed', 'Crafting.changed', 'PLAYER_MONEY'}) do   -- MONEY-20: the gold too
    V:listen(e, settle)
end
-- 11-29: the claims worked out anew in the background keep something differently: the lists shown follow
V:listen('Bags.wants', function(key)
    if key ~= nil and key ~= me() then return end
    V.saleChanged(true); tripsSoon()
    -- FIGHT-13b (12-02, his hunter at Innkeeper Trelayne: "why aren't you having me buy food on my hunter, only the drinks
    -- keep getting replenished"; the window's one buy ran 0.6 s in, on the bag plan from before the window opened, which
    -- wanted the Mutton Chop no one in Duskwood sells; the plan made at the window, a beat later, wanted the Dwarven Mild
    -- the innkeeper sells, and nothing looked again): while a vendor is open, his bag plan's news buys again (what this
    -- window bought is counted, so nothing twice; never during a sale run)
    if open and not selling and #goods > 0 then
        V:after(0.1, function() if open and not selling then V.buy() end end, 'rebuy')
    end
end)
V:listen('Item data.loaded', function(id)                 -- OTHER-11h: only an item in his bags changes the sale
    if FS.holds(id, true) then V.saleChanged(true) end      -- OTHER-11af: his held index, not an ask an item
end)            -- OTHER-11g: an item read at last
V:listen('Director.pressed', function(owner, key)
    if owner ~= 'Vendor' or key ~= 'sell' then return end
    if not open then return end                                  -- away from a vendor the row only points the way
    if not listed then listed = true; V.showSale() else V.sell() end
end)
-- A UI's click on a listed item keeps it this visit; a second click puts it back (SELL-09).
V:listen('Vendor panel.keep', function(item)
    if kept[item] then kept[item] = nil else kept[item] = true end
    V.showSale()
end)
-- SELL-08 (Q-VEND-10): "The merchant doesn't want that item." just after a sale: that item is never junk again.
V:listen('UI_ERROR_MESSAGE', function(_, msg)
    if msg ~= FS.game.vendorRefusal() or not lastSale or FS.game.now() - lastSale.at > V.REFUSAL_NEAR then return end
    local s = mine()
    s.refused = s.refused or {}
    s.refused[lastSale.item] = true
    V.saleChanged(true)                                                          -- OTHER-11f
    V:announce('refused', lastSale.item)
    FS.game.say('The vendor will not buy ' .. tostring(FS.ask('Item data', 'name', FS.game.itemId(lastSale.item))) .. ': it is never junk again.')
end)

V:answer('junk', function() return V.junk(), listed end)
V:answer('saleList', V.saleList)
-- SELL-08: an item a vendor refused; SELL-20: when Vendor last bought an item (the selling rules never sell it back).
V:answer('refused', function(item)
    local s = mine()
    return s and s.refused and s.refused[tostring(item)] or nil
end)
V:answer('bought', function(item)
    local b = mine() and mine().bought
    return b and (b[tostring(item)] or b[tostring(FS.game.itemId(item))]) or nil
end)
V:answer('wants', V.wants)
V:answer('open', function() return open end)
V:answer('selling', function() return selling end)                             -- OTHER-11p: a sale run under way
-- BAG-28b, 28c: the vendor the junk's row leads to away from a vendor ({place, yd, name, npc}), so the full bags' destroy
-- can wait for its sale; nothing when there is no such row.
V:answer('junkStop', function() return junkStop end)
-- SELL-12: how many visits in a row each item was kept out of the sale, and the ones flagged.
V:answer('skips', function() local s = mine(); return s and s.skips or {}, s and s.flagged or {} end)
V:answer('debug', function()
    local s = mine() or {}
    local flagged = {}
    for item in pairs(s.flagged or {}) do flagged[#flagged + 1] = tostring(item) end
    table.sort(flagged)
    return {open = open, npc = npc, goods = #goods, junk = #V.junk(), listed = listed, wants = #V.wants(),
            junkStop = junkStop and junkStop.name or nil, flagged = flagged, lastBuy = lastBuy, lastSell = lastSell}
end)

-- Find (the blueprint's "the nearest vendor to sell junk: Vendor"; UI-44b, 44c): 'sell junk' (and 'junk', 'vendor',
-- 'nearest vendor', 'closest vendor') lists the vendors of his side, any of which buys junk: the ones met, then QuestieDB's
-- on his map; a kind of vendor ('food and drink', 'ammo', 'poison supplies', 'reagents', 'trade supplies', 'fishing
-- supplies', 'weapons', 'armor', 'bags') the guide's of that kind. The nearest V.FIND_MAX by straight yards.
V.FIND_MAX = 20
V.FIND_ANY = {['sell junk'] = true, junk = true, vendor = true, vendors = true, ['nearest vendor'] = true,
              ['closest vendor'] = true, ['nearest vendor: sell junk'] = true}
V.FIND_KINDS = {['food and drink'] = 'food', food = 'food', drink = 'food', ammo = 'ammo', arrows = 'ammo', bullets = 'ammo',
                ['poison supplies'] = 'poison', poisons = 'poison', reagents = 'reagent', ['class reagents'] = 'reagent',
                ['trade supplies'] = 'trade', ['fishing supplies'] = 'fishing', weapons = 'weapon', armor = 'armor',
                bags = 'bag'}
V:answer('find', function(words)
    local kind = V.FIND_KINDS[words]
    if not (V.FIND_ANY[words] or kind) then return nil end
    local list, seen = {}, {}
    local function add(n, from)
        if n and n.id and not seen[n.id] and n.map and n.x then
            seen[n.id] = true
            list[#list + 1] = {n = n, from = from, yd = FS.ask('Travel', 'yards', n)}
        end
    end
    if kind then
        for _, id in ipairs(FS.ask('World', 'kind', kind) or {}) do add(FS.ask('World', 'npc', id), 'guide') end
    else
        for _, m in ipairs(FS.ask('World', 'met', 'vendor') or {}) do
            add({id = m.npc, name = m.name, map = m.map, x = m.x, y = m.y}, 'met')
        end
        local here = FS.ask('Travel', 'here')
        for _, n in ipairs(here and here.map and vendorsOn(here.map) or {}) do add(n, 'QuestieDB') end
    end
    table.sort(list, function(a, b)
        if (a.yd ~= nil) ~= (b.yd ~= nil) then return a.yd ~= nil end
        if a.yd and b.yd and a.yd ~= b.yd then return a.yd < b.yd end
        return (a.n.id or 0) < (b.n.id or 0)
    end)
    local out = {}
    for i = 1, math.min(#list, V.FIND_MAX) do
        local n = list[i].n
        out[#out + 1] = {kind = 'vendor', name = n.name, from = list[i].from,
                         words = tostring(n.name) .. (kind and (' (' .. words .. ')') or ' (sell junk)'),
                         place = {map = n.map, x = n.x, y = n.y, name = n.name, npc = n.id, kind = 'vendor'}}
    end
    return out
end)
