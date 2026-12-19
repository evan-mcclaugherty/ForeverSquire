-- ForeverSquire data plug: Prices (squire/spec/data-plugs.md).
-- The house's prices and the sales our own scans confirmed, from the app (Data/PriceData.lua, forever/squire_prices.py):
-- markets [market] = {[item key] = {a row in the order of fields}}; candidates [market] = the app's buy list. Each price:
-- ref, normal (the usual price), low7, lastday, trend, last, qty, listings, sellers, at (newest), c (contributors behind
-- it: 1 is thin), sales7, sold7, soldDays (the sales our scans saw, for the sales proof), v, lvl, ilvl, q, cls, soldDay,
-- soldP, p5 (the fifth unit's price at the newest scan), scans (the scans behind the price).
-- Every plug's contract: its asks, the stamp of its data, and nothing (never an error) for what its data lacks.
local _, FS = ...
local P = FS.module('Prices', {
    job = "The house's prices and the sales our own scans saw, from the app's feed.",
})

local function data() return type(FS.PriceData) == 'table' and FS.PriceData or nil end

P:answer('stamp', function() return FS.dataStamps and FS.dataStamps['PriceData.lua'] end)

P:answer('markets', function()
    local out = {}
    for m in pairs(data() and data().markets or {}) do out[#out + 1] = m end
    if #out == 0 then return nil end
    table.sort(out)
    return out
end)

-- Every item key the market's prices cover (one class of items when asked), for a finder that looks over the market
-- (Gear's house finder). 11-29 (his 03:11 freeze in Stormwind): the class came from asking the item data about every
-- one of the 55,871 keys, two classes a pass: ~34 MB and 100-200 ms a call, and the client was asked to load every item
-- it had not, a flood of item loads that kept the game unplayable for 15 s while Gear's pass asked again every 3 s.
-- Now the class is the feed's own (cls); a row without one is placed by the game's instant answer (Q-ITEM-01: nothing
-- loaded, nothing asked), else counted in every class (the finder looks at the piece itself). The lists are built once
-- a feed and market, INDEX_ROWS rows a pause, INDEX_MS a frame; until they are ready `keys` answers false and
-- `Prices.indexed` is announced when they are. In no order; shared, so never changed by the one who asks.
P.INDEX_ROWS, P.INDEX_MS = 1000, 3
local index, building = {}, nil
local function indexKey(d, market)
    return tostring(d) .. '|' .. tostring(FS.dataStamps and FS.dataStamps['PriceData.lua'] or '') .. '|' .. market
end
local function buildIndex(d, market)
    local ci
    for i, f in ipairs(d.fields or {}) do if f == 'cls' then ci = i end end
    local all, byCls, unknown, n = {}, {}, {}, 0
    for key, row in pairs(d.markets[market]) do
        n = n + 1
        if n % P.INDEX_ROWS == 0 then coroutine.yield() end
        all[#all + 1] = key
        local c = ci and row[ci]
        if c == false or c == nil then
            local kind = FS.game.itemKind(tonumber(tostring(key):match('^(%d+)')))
            c = kind and kind.class
        end
        if c == nil then
            unknown[#unknown + 1] = key
        else
            local l = byCls[c]
            if not l then l = {}; byCls[c] = l end
            l[#l + 1] = key
        end
    end
    for _, l in pairs(byCls) do for _, key in ipairs(unknown) do l[#l + 1] = key end end
    return {all = all, byCls = byCls, unknown = unknown}
end
local function startIndex(d, market, k)
    if building and building.key == k then return end
    building = {key = k, co = coroutine.create(function() return buildIndex(d, market) end)}
    P:task(function()
        local b = building
        if not b then return nil end
        local t0 = FS.game.ms()
        repeat
            local ok, res = coroutine.resume(b.co)
            if not ok then
                building = nil
                error(res)
            end
            if coroutine.status(b.co) == 'dead' then
                if building == b then
                    building = nil
                    index = res
                    index.key = b.key
                    P:announce('indexed')
                end
                return nil
            end
        until FS.game.ms() - t0 >= P.INDEX_MS
        return true
    end, {label = 'price index'})
end
P:answer('keys', function(cls, market)
    local d = data()
    market = market or FS.game.market()
    if not (d and d.markets and d.markets[market]) then return {} end
    local k = indexKey(d, market)
    if index.key ~= k then
        startIndex(d, market, k)
        return false
    end
    if not cls then return index.all end
    return index.byCls[cls] or index.unknown
end)

-- Some fields of an item's price as plain values, in the order named, nothing where the store had none: no table made
-- (11-29: Gear's pass looks at every weapon and armor key of the feed, thousands a run).
local fieldIdx = {}
local function pick(row, idx, f, ...)
    if f == nil then return end
    local v = idx[f] and row[idx[f]]
    if v == false then v = nil end
    return v, pick(row, idx, ...)
end
P:answer('fields', function(item, market, ...)
    local d = data()
    market = market or FS.game.market()
    local row = d and d.markets and d.markets[market] and d.markets[market][tostring(item)]
    if not row then return nil end
    if fieldIdx.d ~= d then
        local idx = {}
        for i, f in ipairs(d.fields or {}) do idx[f] = i end
        fieldIdx = {d = d, idx = idx}
    end
    return pick(row, fieldIdx.idx, ...)
end)

-- An item's price at a market (his own by default): named fields, nothing where the store had none.

P:answer('price', function(item, market)
    local d = data()
    market = market or FS.game.market()
    local row = d and d.markets and d.markets[market] and d.markets[market][tostring(item)]
    if not row then return nil end
    local out = {}
    for i, f in ipairs(d.fields or {}) do
        if row[i] ~= false then out[f] = row[i] end
    end
    return out
end)

-- The sales our scans saw of an item in 7 days, for the sales proof (AH-59c; the rule itself is Flips'): {sales (sales
-- seen, sales7), units (sold7), days (days with a sale, soldDays), price (their median, soldP), perDay (soldDay / 100)}.
local function field(row, idx, f)
    local v = idx[f] and row[idx[f]]
    if v == false then return nil end
    return v
end
P:answer('salesProof', function(item, market)
    local d = data()
    market = market or FS.game.market()
    local row = d and d.markets and d.markets[market] and d.markets[market][tostring(item)]
    if not row then return nil end
    local idx = {}
    for i, f in ipairs(d.fields or {}) do idx[f] = i end
    local perDay = tonumber(field(row, idx, 'soldDay'))
    return {sales = field(row, idx, 'sales7') or 0, units = field(row, idx, 'sold7') or 0,
            days = field(row, idx, 'soldDays') or 0, price = field(row, idx, 'soldP'), perDay = perDay and perDay / 100 or nil}
end)

-- AH-58: the feed's dips at its newest scan: the items whose fifth unit (p5) sat at or under `share` of the usual price
-- (low7, else ref, DATA-03), of item class `cls` when one is named (an unknown class passes, as ArthasForever2's
-- E.toCheck had it). In key order; read once a data stamp.
local dipMemo = {}
P:answer('dips', function(share, cls, market)
    local d = data()
    market = market or FS.game.market()
    local items = d and d.markets and d.markets[market]
    if not items then return {} end
    local stamp = FS.dataStamps and FS.dataStamps['PriceData.lua'] or ''
    local memoKey = table.concat({tostring(d), stamp, market, tostring(share), tostring(cls)}, '|')
    if dipMemo.key == memoKey then return dipMemo.list end
    local idx = {}
    for i, f in ipairs(d.fields or {}) do idx[f] = i end
    local out = {}
    if idx.p5 then
        for key, row in pairs(items) do
            local p5 = tonumber(field(row, idx, 'p5'))
            local usual = tonumber(field(row, idx, 'low7')) or tonumber(field(row, idx, 'ref'))
            local c = tonumber(field(row, idx, 'cls'))
            if p5 and p5 > 0 and usual and usual > 0 and p5 <= usual * share and (not cls or c == nil or c == cls) then
                out[#out + 1] = key
            end
        end
    end
    table.sort(out)
    dipMemo = {key = memoKey, list = out}
    return out
end)

P:answer('buyList', function(market)
    local d = data()
    return d and d.candidates and d.candidates[market or FS.game.market()]
end)

P:answer('debug', function()
    local n = 0
    for _, items in pairs(data() and data().markets or {}) do for _ in pairs(items) do n = n + 1 end end
    return {stamp = FS.dataStamps and FS.dataStamps['PriceData.lua'], prices = n,
            indexed = index.all and #index.all or nil, unknownClass = index.unknown and #index.unknown or nil,
            indexing = building ~= nil}
end)
