-- ForeverSquire service: Flips (squire/spec/gold.md, "Flips"; ArthasForever2's Rules/Money.lua E.gate, E.houseFlip,
-- E.offerFor and E.toCheck, and its flip stock, Game/Farm.lua addStock and trimStock: AH-58..62, MONEY-10..12; memory
-- banker-only-flips and buys-need-sales-proof). The character switched to Banker buys at the house only trade goods his
-- own scans saw sell (AH-59c), at a dip well under their usual price (AH-58), on the house's own check within the hour;
-- Buying buys them and Selling posts them again, never under what they cost (AH-62). It buys nothing for its own use.
-- Its gold is its own: what it sold, and the tenth the other characters mail it (Mail).
local _, FS = ...
local F = FS.module('Flips', {
    job = 'Flips: goods your own scans saw sell, bought well under their usual price and sold again at the house.',
    saved = {version = 1, limit = 30000},
})
-- Numbers. "Ours" are ArthasForever2's own, adjustable (RULES.md).
-- AH-74 (12-04, the AH audit): a flip buys a unit while what it nets again beats its price by a fifth (ours; was: at
-- most 70% of the usual price, the desktop's dip line)
F.MARGIN = 1.20
F.UNIT_PROFIT = 0             -- AH-74: AH-60b's 1g is per trade (ours, 12-04); 100 makes 1s per unit
F.NEW_PRICE = 0.85            -- AH-58: a dip, not a new price: the last day at least 85% of normal (ours)
F.SELLERS = 3                 -- AH-59: 3 sellers behind its price (the listings stand in for an unnamed count)
F.SALES_MIN, F.SALES_DAYS = 10, 3   -- AH-59c: 10 sales his scans confirmed in 7 days, on 3 days (ours)
F.MIN_TRADE, F.MIN_SHARE = 10000, 0.002 -- AH-60b: 1g (was AH-60's 1s), or 0.2% of spare gold (ours)
F.TRADE_MINUTES = 5           -- AH-60a: and at least 5 minutes of what his play earns (Gold's rate; ours)
F.SHARE = 0.20                -- MONEY-11: no item over a fifth of the gold (ours)
F.DAYS = 2                    -- MONEY-12: never more than sells in a couple of days
F.FAST_DAYS = 3               -- MONEY-10a: what is listed sells within 3 days (ours; was: a day)
F.MAX_UNITS = 200             -- never more than 200 of anything (the desktop's, ours)
F.CHECKS = 10                 -- AH-58: feed dips searched a visit, after the other checks (ours)
F.TRADE = 7                   -- only trade goods are flipped (ours): the rest is what the fight, class and gear rules take
F.FADE_FROM, F.FADE_TO = 14, 45     -- AH-06: the cost floor fades to the vendor's after 14 to 45 days held (ours)
F.LIVE, F.REUSE = 60 * 60, 15 * 60  -- AH-30, CITY-20
F.CUT, F.SELL_CHANCE = 0.05, 0.5    -- Q-AH-04; AH-10: half the deposit comes back with a sale (ours)
F.FLOOR_A_LEVEL = 20          -- MONEY-19: every character keeps 20c a level (banker-only-flips: its only reserve)
F.CLOSE_READ = 1              -- what it holds is read a second after a window closes

local function stamp() return FS.game.time() end
local function me() return FS.game.me() end
local function money(c) return FS.ask('House prices', 'money', c) or tostring(c) end
local function down(v) return math.floor(v + 1e-6) end
-- MONEY-14 (11-15): whoever is playing flips; there is no banker (RULES.md retired it). A resting character does not.
local function flipper() return FS.ask('Characters', 'resting') ~= true end
local function market() return FS.ask('House checks', 'market') or FS.game.market() end
local function price(item) return FS.ask('Prices', 'price', tostring(item), market()) end
local function check(item, maxAge) return FS.ask('House checks', 'check', tostring(item), maxAge, market()) end
local function info(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) end
local function count(item, where) return FS.ask('Characters', 'count', tostring(item), where) or 0 end
-- What he holds of an item: bags, bank (as last seen), and what is on its way from the house (AH-48).
local function held(item) return count(item, 'bags') + count(item, 'bank') + (FS.ask('Bought', 'transit', tostring(item)) or 0) end

----------------------------------------------------------------------------------------------------- the gates
-- The gates every flip passes (ArthasForever2's E.gate), or false and why. The price's own gates first: most of the
-- feed's dips have no sales proof. True and the sales proof.
-- OTHER-11am (12-14, his vendor visit: each sale's bag read and coin worked every flip out again, the price's own gates
-- for every item checked at the house within the hour, ~25 ms in his game each time): those gates read the app's feed
-- alone (the item's row: its prices, sales proof and speed), so their verdict is kept for each item while the feed, the
-- market, the gates' own numbers and the row's every value are the ones it was worked out on; what he holds, his plans,
-- this visit's passes and the house's checks are asked each time
local feedMemo = {rows = {}}
local function feedRow(item, m)
    local d = FS.PriceData
    local rows = type(d) == 'table' and type(d.markets) == 'table' and d.markets[m] or nil
    return d, type(rows) == 'table' and rows[item] or nil
end
local function sameRow(a, b)
    if a == nil or b == nil then return a == b end
    if type(b) ~= 'table' then return a == b end
    for k, v in pairs(b) do if a[k] ~= v then return false end end
    for k in pairs(a) do if b[k] == nil then return false end end
    return true
end
local function copyRow(r)
    if type(r) ~= 'table' then return r end
    local c = {}
    for k, v in pairs(r) do c[k] = v end
    return c
end
local function feedGate(item)
    local p = price(item)
    if not p then return false, 'no price from the scans' end
    -- AH-59: 3 sellers behind its price (the full scan names none: the listings stand in, Q-AH-10); how many people
    -- scanned never counts, nor how many scans (AH-59d: the sales proof below is the bar)
    local sellers = tonumber(p.sellers)
    if not sellers or sellers <= 0 then sellers = tonumber(p.listings) end
    if not sellers or sellers < F.SELLERS then
        return false, string.format('%d seller%s', sellers or 0, sellers == 1 and '' or 's')
    end
    -- AH-59c: only sales his own scans confirmed: 10 in 7 days, on 3 days
    local proof = FS.ask('Prices', 'salesProof', item, market())
    if not proof or (proof.sales or 0) <= 0 then return false, 'no sales confirmed by your scans yet' end
    if proof.sales < F.SALES_MIN then
        return false, string.format('%d sale%s confirmed in 7 days', proof.sales, proof.sales == 1 and '' or 's')
    end
    if (proof.days or 0) < F.SALES_DAYS then
        return false, string.format('sales seen on %d day%s only', proof.days or 0, proof.days == 1 and '' or 's')
    end
    -- MONEY-10, 10a: it sells fast: at least once a day (DATA-04), and what is listed sells within 3 days
    local per = FS.ask('House prices', 'perDay', item)
    if not per or per < 1 then return false, 'sells under once a day' end
    local listed = tonumber(p.qty) or tonumber(p.listings) or 0
    if listed > per * F.FAST_DAYS then return false, string.format('%d listed, %d sell a day', listed, math.floor(per)) end
    -- AH-58: a dip, not a new price; unknown is no dip (never a buy on a doubt)
    local normal, lastday = tonumber(p.normal), tonumber(p.lastday)
    if not (normal and normal > 0 and lastday and lastday > 0) then return false, 'no normal price yet' end
    if lastday < normal * F.NEW_PRICE then
        return false, string.format('a new price: the last day sits at %d%% of normal', math.floor(lastday / normal * 100 + 0.5))
    end
    return true, proof
end
F.FEED_ROWS = 0                                   -- the feed verdicts worked out (the tests count them)
function F.gate(item)
    item = tostring(item)
    local m = market()
    local d, row = feedRow(item, m)
    local fm = feedMemo
    local stamp = FS.dataStamps and FS.dataStamps['PriceData.lua']
    if fm.d ~= d or fm.fields ~= (type(d) == 'table' and d.fields or nil) or fm.m ~= m or fm.stamp ~= stamp
            or fm.sellers ~= F.SELLERS or fm.min ~= F.SALES_MIN or fm.days ~= F.SALES_DAYS or fm.fast ~= F.FAST_DAYS
            or fm.new ~= F.NEW_PRICE then
        fm = {d = d, fields = type(d) == 'table' and d.fields or nil, m = m, stamp = stamp, sellers = F.SELLERS,
              min = F.SALES_MIN, days = F.SALES_DAYS, fast = F.FAST_DAYS, new = F.NEW_PRICE, rows = {}}
        feedMemo = fm
    end
    local e = fm.rows[item]
    if not (e and sameRow(e.row, row)) then
        local ok, why = feedGate(item)
        e = {row = copyRow(row), ok = ok, why = why}
        fm.rows[item] = e
        F.FEED_ROWS = F.FEED_ROWS + 1
    end
    if not e.ok then return false, e.why end
    local proof = e.why
    if FS.ask('Prices', 'reset', item) then return false, 'the house was bought out: it settles first' end   -- AH-18
    local it = info(item)
    if not it then return false, 'not loaded' end                                         -- Q-ITEM-02
    if it.classId ~= F.TRADE then return false, 'not a trade good' end
    if it.bind == 1 or it.bind == 4 or it.bound then return false, 'bound or a quest item' end
    if held(item) > 0 then return false, 'you hold some already' end                     -- AH-62: never bought twice
    -- AH-62: flip stock is never a plan's material, so a plan's material is never flipped (the crafting module's ask)
    if FS.ask('Craft routes', 'material', item) then return false, 'your plans use it' end
    if FS.ask('Buying', 'passed', item) then return false, 'passed this visit' end         -- AH-51
    if not FS.ask('House prices', 'usual', item) or (FS.ask('House prices', 'reliableWorth', item) or 0) <= 0 then
        return false, 'no reliable price'                                                 -- DATA-04
    end
    return true, proof
end

------------------------------------------------------------------------------------------------- at the house
-- A flip of an item on the house's own check (ArthasForever2's E.houseFlip): {item, count, units = {{price, qty}}, limit,
-- usual, value, resale, perDay, why}, or nothing and why.
function F.houseFlip(item, c)
    item = tostring(item)
    local ok, proof = F.gate(item)
    if not ok then return nil, proof end
    c = c or check(item, F.LIVE)
    if not c then return nil, 'not checked at the house within the hour' end
    local usual = FS.ask('House prices', 'usual', item)
    -- AH-59c: valued at no more than the median price his scans saw it sell at
    local value = usual
    if tonumber(proof.price) and proof.price > 0 and proof.price < value then value = proof.price end
    local perDay = FS.ask('House prices', 'perDay', item) or 0
    local room = math.min(F.MAX_UNITS, math.floor(perDay * F.DAYS) - (c.mine or 0))          -- MONEY-12
    if room <= 0 then return nil, 'yours listed already cover two days of sales' end
    local commodity = FS.ask('House prices', 'commodity', item, c)
    local deposit = FS.ask('House prices', 'deposit', item, room, 3, nil, commodity) or 0
    -- what a unit nets when it sells again: the cut, and half the deposit at risk (AH-10)
    local resale = down(value * (1 - F.CUT)) - deposit * F.SELL_CHANCE / room
    -- AH-74: a unit is bought while what it nets again beats its price by a fifth (and by F.UNIT_PROFIT); the 1s is the
    -- whole trade's (AH-60, F.flips)
    local limit = math.min(down(resale / F.MARGIN), down(resale - F.UNIT_PROFIT))
    if limit <= 0 then return nil, 'it nets too little again for a flip' end
    local q = FS.ask('Buying', 'quoted', item)                    -- Q-AH-30: a price the house quoted over it stands
    if q and q.unit and q.unit > limit then return nil, 'the house quoted more than a flip pays' end
    local units, n = {}, 0
    for _, l in ipairs(c.levels or {}) do
        if not l.price or l.price > limit or n >= room then break end
        local take = math.min(l.qty or 0, room - n)
        units[#units + 1] = {price = l.price, qty = take}
        n = n + take
    end
    if n <= 0 then return nil, string.format('nothing listed at %s or less', money(limit)) end
    return {item = item, count = n, units = units, limit = limit, usual = usual, value = value, resale = resale,
            perDay = perDay, why = string.format('%d at %s or less, usually %s: resold at the house', n,
            money(units[#units].price), money(usual))}
end

-- banker-only-flips: its gold is its own, its only reserve the small floor every character keeps (MONEY-19).
-- MONEY-13, 17, 19: each character's own gold, above Gold's reserve (next level's training, repairs) and the small floor.
function F.ball()
    local c = FS.ask('Characters', 'me') or {}
    local spendable = FS.ask('Gold', 'spendable')
    local above = math.max(0, FS.game.money() - F.FLOOR_A_LEVEL * (c.level or 1))
    return spendable and math.min(spendable, above) or above
end
-- AH-60, 60a (12-04, "1s per trdae is almost nothing right? should we change it?" "you decide"): the most of 1s, 0.2% of
-- spare gold and 5 minutes of the gold an hour Gold measured for him (Craft routes' 2g an hour while none is measured):
-- a flip worth less than the minutes it takes to buy, post and collect is no flip. AH-60b (12-09, "i don't wanna flip
-- reagents for small amounts of silver"): and never under 1g, the house's dips and vendor resales alike.
function F.minTrade(ball)
    local rate = tonumber(FS.ask('Gold', 'rate')) or 0
    if rate <= 0 then rate = F.RATE_FALLBACK end
    return math.max(F.MIN_TRADE, math.floor((ball or 0) * F.MIN_SHARE), math.floor(rate * F.TRADE_MINUTES / 60))
end

-- Every flip at the house now, the most profit first, each as far as the gold reaches and a fifth of it (MONEY-11),
-- making the minimum trade (AH-60). Only the banker flips.
function F.flips()
    if not flipper() then return {} end
    local list = {}
    for _, item in ipairs(FS.ask('House checks', 'checked', F.LIVE, market()) or {}) do
        local f = F.houseFlip(item)
        if f then
            local profit = 0
            for _, u in ipairs(f.units) do profit = profit + u.qty * (f.resale - u.price) end
            f.profit = profit
            list[#list + 1] = f
        end
    end
    table.sort(list, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.item < b.item end)
    local ball = F.ball()
    local left = ball
    local bar = F.minTrade(ball)   -- once a pass: Gold's rate reads his whole gold log
    local out = {}
    for _, f in ipairs(list) do
        local cap = math.min(left, math.floor(ball * F.SHARE))
        local n, cost, profit, top = 0, 0, 0, 0
        for _, u in ipairs(f.units) do
            local take = math.min(u.qty, math.floor((cap - cost) / math.max(1, u.price)))
            if take > 0 then
                n, cost, top = n + take, cost + take * u.price, u.price
                profit = profit + take * (f.resale - u.price)
            end
            if cost >= cap then break end
        end
        if n > 0 and profit >= bar then
            left = left - cost
            f.count, f.cost, f.profit, f.top = n, cost, profit, top
            out[#out + 1] = f
        end
    end
    return out
end

-- Speed (12-04, the perf gate's trainer scene: with AH-59d's scan count gone more of the visit's checks are weighed, and
-- Buying and Gold each ask in one pass): the flips worked out at most once in 2 seconds, again at once when a check comes
-- back, a buy lands, his bags or his gold change.
local flipsMemo
local function flipsNow()
    local t = FS.game.now()
    if flipsMemo and t - flipsMemo.at < 2 then return flipsMemo.list end
    flipsMemo = {list = F.flips(), at = t}
    return flipsMemo.list
end
for _, e in ipairs({'House checks.checked', 'Buying.bought', 'Characters.bags', 'PLAYER_MONEY'}) do
    F:listen(e, function() flipsMemo = nil end)
end

-- Buying's contract: the flips, each paid for by the banker's own gold (funds), at most the dearest unit it planned on.
F:answer('houseBuys', function(key)
    if key and key ~= me() then return {} end
    local out = {}
    for _, f in ipairs(flipsNow()) do
        out[#out + 1] = {item = f.item, count = f.count, maxUnit = f.top, urgency = 'soon', flip = true, funds = true,
                         why = string.format('To resell: %s; about %s profit (AH-58)', f.why, money(f.profit))}
    end
    return out
end)

-------------------------------------------------------------------------------------------------- vendor flips
-- AH-61, 61a, 61b, MONEY-15 (11-19, the auction house analysis: "i like what you planned execute it. 1-6. do what you
-- recommend"): a vendor item that costs under 60% of what the house nets is a flip too: at most a tenth of a day's
-- sales and one stack. The vendors are the ones his characters met, at the price they were read at (World's own answer,
-- where his vendor discount lives; never the game files' guesses), any kind of item the house takes but weapons and armor
-- (AH-61b), valued on the lowest of the usual price, the last day and the median his scans saw it sell at (AH-59c).
-- 11-28 Gold B (needs by value): a vendor flip asks Gold like any purchase, its minutes the gold it brings back at his
-- gold an hour less the trip and the posting; Vendor buys it at the vendor once Gold paid for it. Its stock is flip stock
-- (AH-62: for sale only, never under its cost).
F.VENDOR_FLIP = 0.60          -- AH-61: under 60% of the house's usual net (ours)
F.VENDOR_DAY_SHARE = 0.10     -- AH-61: at most a tenth of a day's sales (ours)
F.VENDOR_NOT = {[2] = true, [4] = true}   -- AH-61b: no weapon or armor
F.POST_MINUTES = 1            -- the minutes a flip's posting takes at the house (ours)
F.RATE_FALLBACK = 20000       -- AH-61c: copper an hour while Gold has no rate yet (Craft routes' own, ours)
F.SCAN_ROWS = 400             -- feed keys looked over between pauses (ours)
F.SCAN_MS = 3                 -- milliseconds of that a frame (ours; 11-29: a whole-feed pass froze the game)

-- The feed's goods that pass the price's own gates and a vendor he met sells under the line: worked out once a feed and
-- market, a few hundred keys a pause, from the Prices index (never the feed walked per ask): {item, unit, npc, ref,
-- perDay}. Nil while it is being worked out.
local vendorList = {key = nil, list = nil}
local vendorBuilding
local function staticVendorFlip(item, mkt)
    local sales, days, listings, sellers, normal, lastday, low7, ref, soldP, soldDay, cls =
        FS.ask('Prices', 'fields', item, mkt, 'sales7', 'soldDays', 'listings', 'sellers', 'normal', 'lastday',
               'low7', 'ref', 'soldP', 'soldDay', 'cls')
    -- AH-59c: sales his own scans confirmed, 10 in 7 days on 3 days
    if (tonumber(sales) or 0) < F.SALES_MIN or (tonumber(days) or 0) < F.SALES_DAYS then return nil end
    if F.VENDOR_NOT[tonumber(cls) or -1] then return nil end                                      -- AH-61b
    -- AH-59a, 59d: 3 sellers (the listings stand in) behind its price; no count of scans
    local s = tonumber(sellers)
    if not s or s <= 0 then s = tonumber(listings) end
    if not s or s < F.SELLERS then return nil end
    -- AH-58 (AH-61b): no new price: the last day at least 85% of normal
    normal, lastday = tonumber(normal), tonumber(lastday)
    if not (normal and normal > 0 and lastday and lastday > 0) or lastday < normal * F.NEW_PRICE then return nil end
    local per = tonumber(soldDay)
    per = per and per / 100 or nil
    if not per or per < 1 then return nil end                                                  -- sells once a day
    local usual = tonumber(low7) or tonumber(ref)
    if not usual or usual <= 0 then return nil end
    local value = math.min(usual, lastday)
    if tonumber(soldP) and soldP > 0 then value = math.min(value, soldP) end                     -- AH-59c
    local v = FS.ask('World', 'vendorPrice', item)
    if not (v and v.from == 'met' and v.unit and v.unit > 0) then return nil end                -- AH-61a: read prices
    if v.unit >= down(value * (1 - F.CUT)) * F.VENDOR_FLIP then return nil end
    return {item = tostring(item), unit = v.unit, npc = v.npc, value = value, perDay = per}
end
local function startVendorScan(k, mkt)
    if vendorBuilding and vendorBuilding.key == k then return end
    local keys = FS.ask('Prices', 'keys', nil, mkt)
    if keys == false then return end                                             -- the index is being built: Prices.indexed
    local b = {key = k, i = 0, keys = keys or {}, out = {}}
    vendorBuilding = b
    F:task(function()
        if vendorBuilding ~= b then return nil end
        local t0 = FS.game.ms()
        repeat
            for _ = 1, F.SCAN_ROWS do
                b.i = b.i + 1
                local item = b.keys[b.i]
                if not item then
                    vendorBuilding = nil
                    vendorList = {key = b.key, list = b.out}
                    F:announce('vendorFlips')
                    F:announce('spendChanged')                                     -- Gold plans with them
                    return nil
                end
                if not tostring(item):find(':', 1, true) then                        -- a roll is the house's alone
                    local f = staticVendorFlip(item, mkt)
                    if f then b.out[#b.out + 1] = f end
                end
            end
        until FS.game.ms() - t0 >= F.SCAN_MS
        return true
    end, {label = 'vendor flips'})
end
function F.vendorCandidates()
    local mkt = market()
    local k = tostring(FS.dataStamps and FS.dataStamps['PriceData.lua']) .. '|' .. tostring(mkt) .. '|' ..
              tostring(FS.ask('World', 'stamp'))
    if vendorList.key ~= k then
        startVendorScan(k, mkt)
        return nil
    end
    return vendorList.list
end

-- Every vendor flip for the one playing, the most profit first: {item, count, unit, cost, resale, profit, npc, place,
-- vendorName, where, why}. What changes by the minute (what he holds, the plans' materials, the deposit) is weighed here.
function F.vendorFlips()
    if not flipper() or FS.ask('Crafting', 'housePaused', F.name) then return {} end   -- 11-29: flips wait in Crafting Mode
    local out = {}
    local bar   -- AH-60a: worked out once a pass, at the first candidate that gets that far
    for _, c in ipairs(F.vendorCandidates() or {}) do
        local item = c.item
        local it = info(item)
        if it and not (it.bind == 1 or it.bind == 4 or it.bound or it.classId == 12) and not F.VENDOR_NOT[it.classId or -1]
                and held(item) <= 0                                                  -- AH-62: never bought twice
                and not FS.ask('Craft routes', 'material', item)                     -- AH-62: never a plan's material
                and not FS.ask('Buying', 'passed', item) then
            local n = math.min(math.max(1, math.floor(c.perDay * F.VENDOR_DAY_SHARE)), math.max(1, it.stack or 1), F.MAX_UNITS)
            local commodity = FS.ask('House prices', 'commodity', item)
            local deposit = FS.ask('House prices', 'deposit', item, n, 3, nil, commodity) or 0
            local resale = down(c.value * (1 - F.CUT)) - deposit * F.SELL_CHANCE / n
            local profit = n * (resale - c.unit)
            bar = bar or F.minTrade(F.ball())
            if resale > c.unit and profit >= bar then
                local npc = c.npc and FS.ask('World', 'npc', c.npc)
                local place = npc and npc.map and {map = npc.map, x = npc.x, y = npc.y, name = npc.name, npc = npc.id} or nil
                out[#out + 1] = {item = item, count = n, unit = c.unit, cost = n * c.unit, resale = resale, profit = profit,
                    npc = c.npc, place = place, vendorName = npc and npc.name, usual = c.value,
                    why = string.format('%s sells it at %s; the house pays about %s (AH-61)', tostring(npc and npc.name or 'a vendor'),
                        money(c.unit), money(c.value))}
            end
        end
    end
    table.sort(out, function(a, b) if a.profit ~= b.profit then return a.profit > b.profit end return a.item < b.item end)
    return out
end
local vendorMemo = {at = -1}
local function vendorNow()
    local t = FS.game.now()
    if vendorMemo.list and vendorMemo.gen == vendorList.key and t - vendorMemo.at < 2 then return vendorMemo.list end
    vendorMemo = {list = F.vendorFlips(), at = t, gen = vendorList.key}
    return vendorMemo.list
end
function F.vendorId(item) return 'vflip:' .. tostring(item) end

-- Gold's contract (B): each vendor flip asks for its gold with the minutes it brings back, the trip and the posting
-- taken off; a vendor whose trip Travel cannot time is not asked for. AH-61c (12-04, the AH audit: with no gold rate
-- measured, Gold counts gold as no minutes, so every vendor flip came to minus its trip and was never paid): until Gold
-- has a rate, its gold costs no minutes there, so the minutes are its profit's alone, at Craft routes' fallback rate.
F:answer('spend', function(key)
    if key and key ~= me() then return {} end
    local out = {}
    local measured = (tonumber(FS.ask('Gold', 'rate')) or 0) > 0
    for _, f in ipairs(vendorNow()) do
        local trip = f.place and FS.ask('Travel', 'minutes', f.place)
        if trip then
            local back = measured and (FS.ask('Gold', 'minutes', f.count * f.resale) or 0)
                or f.profit / F.RATE_FALLBACK * 60
            out[#out + 1] = {id = F.vendorId(f.item), cost = f.cost, minutes = back - trip - F.POST_MINUTES,
                             words = string.format('Buy %d %s from %s to resell', f.count, tostring(FS.ask('Item data', 'name',
                                 FS.game.itemId(f.item)) or f.item), tostring(f.vendorName or 'a vendor')),
                             why = f.why}
        end
    end
    return out
end)
-- Once Gold paid for one, it rides in the bags from the vendor: Vendor buys it there (and its town's shopping row says so).
F:answer('stock', function(key)
    if key and key ~= me() then return {} end
    local out = {}
    for _, f in ipairs(vendorNow()) do
        if FS.ask('Gold', 'funded', F.vendorId(f.item)) == true then
            out[#out + 1] = {item = f.item, bags = f.count, get = {'vendor'}, urgency = 'soon',
                             why = string.format('To resell: %d at %s each, about %s profit (AH-61)', f.count, money(f.unit),
                                 money(f.profit))}
        end
    end
    return out
end)
F:answer('vendorFlips', function() return vendorNow() end)

-- AH-58: the feed's dips that pass the gates get a live search after the visit's other checks, 10 a visit; AH-62a: flip
-- stock riding in the bags is checked with the bags' sells. AH-74: a dip is a fifth unit listed where a flip would buy
-- it (what it nets again over its price by a fifth, on the usual price).
F:answer('houseChecks', function()
    local out = {}
    for item, rec in pairs(F.stock()) do
        if (rec.count or 0) > 0 and F.riding(item, rec) then
            local bag, slot = F.slotOf(item)
            out[#out + 1] = {item = item, bag = bag, slot = slot, order = 1, why = 'Bought to resell: is it worth posting?'}
        end
    end
    if not flipper() then return out end
    local n = 0
    for _, item in ipairs(FS.ask('Prices', 'dips', (1 - F.CUT) / F.MARGIN, F.TRADE, market()) or {}) do
        if n >= F.CHECKS then break end
        if not check(item, F.REUSE) and F.gate(item) then
            n = n + 1
            out[#out + 1] = {item = item, order = 4, why = 'A possible flip: listed under its usual price?'}
        end
    end
    return out
end)

---------------------------------------------------------------------------------------------------- flip stock
-- AH-62: what a flip bought is for sale only: {[item] = {count, unit (what a unit cost), at}}.
function F.stock()
    local s = F:charSaved()
    s.stock = s.stock or {}
    return s.stock
end

function F.add(rec)
    if type(rec) ~= 'table' or not rec.flip or rec.by ~= F.name or (rec.n or 0) <= 0 then return end
    local s = F.stock()
    local key = tostring(rec.item)
    local unit = (rec.total and rec.n > 0) and math.floor(rec.total / rec.n + 0.5) or rec.unit or 0
    local r = s[key] or {count = 0}
    local total = (r.count or 0) + rec.n
    r.unit = math.floor(((r.unit or unit) * (r.count or 0) + unit * rec.n) / total + 0.5)
    r.count, r.at = total, stamp()
    s[key] = r
end

-- AH-06: the cost floor's share left after days held (all of it until 14 days, none at 45).
function F.fade(days)
    if days <= F.FADE_FROM then return 1 end
    if days >= F.FADE_TO then return 0 end
    return 1 - (days - F.FADE_FROM) / (F.FADE_TO - F.FADE_FROM)
end

-- AH-62a: bought in the last day and not checked by the house within the hour, it rides in the bags to the house.
function F.riding(item, rec)
    return stamp() - (rec.at or 0) < 86400 and not check(item, F.LIVE)
end
function F.slotOf(item)
    for bag, c in pairs(FS.ask('Characters', 'bags') or {}) do
        for slot, e in pairs(type(c) == 'table' and c.items or {}) do
            if e.item == tostring(item) then return bag, slot end
        end
    end
end

-- Flip stock is set against what is held a second after the mailbox, the house or the bank closes: sold or used, it
-- comes off; none left, the record goes. Held: the bags, the bank, what is on its way (AH-48), our listings of it and
-- what the house's mail still holds of it (a listing back unsold).
function F.trim()
    local s = F.stock()
    if not next(s) then return end
    local listed = {}
    for _, l in ipairs(FS.ask('Selling', 'listings') or {}) do
        if l.item and (not l.char or l.char == me()) then listed[l.item] = (listed[l.item] or 0) + (l.count or 0) end
    end
    local inMail = {}
    for _, m in ipairs(FS.ask('Mail', 'inbox') or {}) do
        if FS.game.isHouseSender(m.sender) then
            for _, it in ipairs(m.items or {}) do inMail[tostring(it.id)] = (inMail[tostring(it.id)] or 0) + (it.count or 1) end
        end
    end
    for item, r in pairs(s) do
        local have = held(item) + (listed[item] or 0) + (inMail[item] or inMail[tostring(FS.game.itemId(item))] or 0)
        if have < (r.count or 0) then
            if have <= 0 then s[item] = nil else r.count = have end
        end
    end
end
local function trimSoon() F:after(F.CLOSE_READ, F.trim, 'flip stock') end

------------------------------------------------------------------------------------------------------------ asks
-- AH-62: the item is flip stock (Selling sells it, never as a profession's material).
F:answer('holds', function(item)
    local r = F.stock()[tostring(item)]
    return r ~= nil and (r.count or 0) > 0
end)
-- AH-06, AH-62: what a unit of flip stock cost, fading after 14 to 45 days held; nothing once it has faded (it is then
-- sold as anything else is).
F:answer('cost', function(item)
    local r = F.stock()[tostring(item)]
    if not r or (r.count or 0) <= 0 or not r.unit then return nil end
    local f = F.fade((stamp() - (r.at or stamp())) / 86400)
    if f <= 0 then return nil end
    return r.unit * f
end)
-- AH-62a: flip stock bought in the last day rides in the bags until the house has checked it; AH-62: never mailed.
F:answer('claims', function(key)
    if key and key ~= me() then return {} end
    local out = {}
    for item, rec in pairs(F.stock()) do
        local n = math.min(rec.count or 0, count(item, 'bags'))
        if n > 0 and F.riding(item, rec) then
            out[#out + 1] = {item = item, count = n, where = 'bags', never = {'mail', 'sell'},
                             why = 'Bought to resell: it rides to the house in your bags for its check (AH-62a)'}
        end
    end
    return out
end)
F:answer('flips', function() return F.flips() end)
F:answer('gate', function(item) return F.gate(item) end)
F:answer('debug', function()
    local out = {flipper = flipper(), ball = F.ball(), stock = {}, flips = {}}
    for item, r in pairs(F.stock()) do out.stock[#out.stock + 1] = item .. ' x' .. tostring(r.count) .. ' at ' .. tostring(r.unit) end
    for _, f in ipairs(F.flips()) do out.flips[#out.flips + 1] = f.item .. ' x' .. f.count .. ' profit ' .. f.profit end
    return out
end)

---------------------------------------------------------------------------------------------------------- events
F:listen('Buying.bought', F.add)
-- AH-61: a vendor flip bought at the vendor (Vendor's stock buy for Flips) is flip stock.
F:listen('Vendor.bought', function(id, qty, cost, by)
    if by ~= F.name or (qty or 0) <= 0 then return end
    F.add({flip = true, by = F.name, item = tostring(id), n = qty, total = cost})
    vendorMemo = {at = -1}
    F:announce('spendChanged')
end)
F:listen('Prices.indexed', function() F.vendorCandidates() end)

-- ArthasForever2's flip stock (its flipStock facts, docs/history/REBUILD-DATA.md: "the banker's flip stock, while flips continue"),
-- carried over once, each character's own.
F.def.init = function(m)
    local b = m:imported()
    local fs = type(b) == 'table' and b.flipStock or nil
    local chars = m:charsSaved()
    if type(fs) ~= 'table' or not chars then return end
    for key, rec in pairs(fs) do
        local v = type(rec) == 'table' and (rec.v ~= nil and rec.v or rec) or nil
        if type(key) == 'string' and type(v) == 'table' then
            chars[key] = chars[key] or {}
            chars[key].stock = chars[key].stock or {}
            for item, r in pairs(v) do
                if type(r) == 'table' and (tonumber(r.count) or 0) > 0 and chars[key].stock[tostring(item)] == nil then
                    chars[key].stock[tostring(item)] = {count = r.count, unit = r.unit, at = r.at}
                end
            end
        end
    end
end
for _, e in ipairs({'MAIL_CLOSED', 'Game.mailHidden', 'AUCTION_HOUSE_CLOSED', 'BANKFRAME_CLOSED'}) do F:listen(e, trimSoon) end
