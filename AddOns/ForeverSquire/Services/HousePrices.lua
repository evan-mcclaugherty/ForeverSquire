-- ForeverSquire service: House prices (squire/spec/gold.md, "Selling at the house"; ArthasForever2's Rules/House.lua:
-- AH-02, AH-05..19, AH-26's relist price, DATA-03, DATA-04, DATA-05, with Q-AH-01..04, Q-AH-20, Q-AH-38). The price rule
-- at the house: what one listing of an item asks on the house's own check, what it nets after the cut and the deposit at
-- risk, and when the house is given up (AH-12, 12a, 21a). Pure: it reads the house's checks (House checks), the app's
-- prices (Prices) and how earlier listings ended (Selling's records), and decides nothing else.
local _, FS = ...
local P = FS.module('House prices', {
    job = 'The price rule at the house: what a listing asks, what it nets, and when the house is given up.',
    settings = {
        {key = 'minListing', default = 25, min = 1, max = 100000, step = 1,
         words = 'Copper a listing must make at the house, at least (AH-02a: 25c since the deposit fell to 1c)'},
    },
})

-- Numbers. "Ours" are ArthasForever2's own, adjustable (RULES.md).
P.CUT = 0.05                  -- Q-AH-04: a faction house keeps 5%
P.FLOOR_OF_USUAL = 0.80       -- AH-06
P.CEILING_OF_USUAL = 1.30     -- AH-06
P.RUNGS = {1.15, 1.00}        -- AH-07: 115% of usual, then 100%, then match the cheapest
P.HEAVY_DEPOSIT = 0.02        -- AH-07: no premium when the deposit is over 2% of the price (ours)
P.FRONT_PCT = 2               -- AH-08: one up to 2% above a listing matches it; further back must pay 2% more
P.QUEUE_HOURS = 8             -- AH-08: a place further back only when the stock ahead clears in 8 h
P.BUSY_PER_DAY = 24           -- AH-07a, AH-08a: a busy item sells 24 or more a day
P.BUSY_OVER = 0.08            -- AH-08a: a busy item may sit up to 8% over the cheapest
P.BAIT = 0.20                 -- AH-08: a lone listing under 20% of usual is bait (ours)
P.SPEED_TRUST = 1             -- AH-09a: a post covers a full day's sales (ours; was: half of it, 0.5)
P.SELL_CHANCE = 0.5           -- AH-10: half the deposit comes back with a sale (ours)
P.DEPOSIT_SHARE = 0.25        -- AH-10: waits when the deposit at risk is over a quarter of the net (ours)
P.DEPOSIT_PCT = {[1] = 0.05, [2] = 0.20, [3] = 0.60}   -- AH-11, Q-AH-02: 2, 8, 24 h
P.FLOOR_SHARE = 0.05          -- AH-13: the 1s minimum binds when what it adds is 5% of the ask (ours)
P.GIVE_UP = 3                 -- AH-12: 3 unsold returns in a row
P.LOST_SHARE = 0.25           -- AH-12: or deposits lost reach a quarter of the ask (ours)
P.REFUSED_GIVE_UP = 2         -- AH-21a: a post the house refused on 2 visits running (ours)
P.UNDER_FLOOR_GIVE_UP = 3     -- AH-12a: the house under its floor on 3 visits running
P.ALONE_STEP = 0.10           -- AH-14
P.GEAR_UNIT, P.GEAR_MIN, P.GEAR_MAX, P.GEAR_ALONE = 100, 1, 10, 5   -- AH-16: 1s an item level
P.GEAR_LADDER = {3, 2, 1}     -- AH-16
P.GEAR_BID = 0.85             -- AH-16: bids at 85% of buyout
P.VENDOR_WINS = 0.90          -- SELL-05
P.LIVE = 60 * 60              -- AH-30, CITY-20: a check counts as live for an hour
P.DAY = 24 * 3600
P.WORTH_CAP = 5000 * 10000    -- DATA-04: nothing over 5,000g a unit
P.WORTH_PER_DAY = 1           -- DATA-04: sells at least once a day
P.HOURS = {[1] = 2, [2] = 8, [3] = 24}                  -- Q-AH-01: the duration enum 1, 2, 3
P.CLASS = {weapon = 2, armor = 4}

local function info(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) end
-- How earlier listings ended (Selling's records, AH-12..14, AH-16, AH-21a, AH-26) and the house's copper answer (AH-19b).
local function record(item) return FS.ask('Selling', 'record', item) or {} end
local function quirks() return FS.ask('Selling', 'quirks') or {} end

function P.money(c)
    c = math.floor(c or 0)
    local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
    if g > 0 then return s > 0 and string.format('%dg %ds', g, s) or (g .. 'g') end
    if s > 0 then return cc > 0 and string.format('%ds %dc', s, cc) or (s .. 's') end
    return cc .. 'c'
end
local money = P.money

-- Percentages of a price, exactly (100 x 1.15 is 114.99999 in floating point); whole silver (Q-AH-20).
local function down(v) return math.floor(v + 1e-6) end
local function up(v) return math.ceil(v - 1e-6) end
local function silver(c) return math.max(100, math.floor((c or 0) / 100) * 100) end
local function silverUp(c) return math.max(100, math.ceil((c or 0) / 100) * 100) end

----------------------------------------------------------------------------------------------- what it reads
function P.market() return FS.ask('House checks', 'market') or FS.game.market() end
function P.price(item) return FS.ask('Prices', 'price', tostring(item), P.market()) end

-- DATA-03: the usual price is the 7-day low, else the reference price.
function P.usual(item)
    local p = P.price(item)
    local v = p and (p.low7 or p.ref)
    if v and v > 0 then return v end
    return nil
end

-- Units a day, or nothing when unknown. DATA-04b: the sales his own scans confirmed (soldDay, units a day x 100) where
-- the feed carries them; the feed's speed (v, units an hour x 100: vanished listings) else.
function P.perDay(item)
    local p = P.price(item)
    if not p then return nil end
    local sold = tonumber(p.soldDay)
    if sold and sold >= 0 then return sold / 100 end
    local v = tonumber(p.v)
    if not v or v < 0 then return nil end
    return v / 100 * 24
end

-- AH-09: units an hour a listing may count on.
function P.rate(item)
    local per = P.perDay(item)
    if not per or per <= 0 then return nil end
    return per / 24 * P.SPEED_TRUST
end

-- What a vendor pays a unit: nothing for what a vendor refused (SELL-08).
function P.vendorPrice(item)
    local it = FS.ask('Item data', 'lean', FS.game.itemId(item))                   -- OTHER-11y: its sell price, no load
    if not it then return 0 end
    if FS.ask('Vendor', 'refused', tostring(item)) then return 0 end
    local l = FS.ask('Item data', 'learned', tostring(item))
    if l and l.refuse then return 0 end
    return it.sellPrice or 0
end

-- The house's check of an item (House checks), within maxAge.
function P.check(item, maxAge) return FS.ask('House checks', 'check', tostring(item), maxAge, P.market()) end

--------------------------------------------------------------------------------------------------------- deposits
-- A commodity posts by the unit (PostCommodity), anything else one by one (PostItem); the house's own search decides
-- (Q-AH-17), unknown: what stacks is a commodity.
function P.commodity(item, check)
    if check and check.commodity ~= nil then return check.commodity end
    local it = info(item)
    return it ~= nil and (it.stack or 1) > 1
end

-- Forever's rate on the vendor price, without the minimum (AH-11).
function P.depositFormula(item, n, duration)
    local it = info(item)
    return math.floor((it and it.sellPrice or 0) * (n or 1) * P.DEPOSIT_PCT[duration or 3] + 0.5)
end

function P.depositFloor() return FS.ask('House checks', 'floor', P.market()) or 100 end

-- What listing n costs: the house's own figure when its check quoted it for the bags' stack, else the formula with the
-- minimum on each listing (one listing for a commodity, n for anything else) (Q-AH-02).
function P.deposit(item, n, duration, check, commodity)
    duration = duration or 3
    local floor = P.depositFloor()
    local d = check and check.deposit
    local q = d and d[duration]
    if q and q > 0 then
        if not commodity then return q * n end
        if d.qty == n then return q end
        return math.max(math.min(q, floor), math.floor(q / math.max(1, d.qty or 1) * n + 0.5))
    end
    if commodity then return math.max(floor, P.depositFormula(item, n, duration)) end
    return n * math.max(floor, P.depositFormula(item, 1, duration))
end

-- AH-13: the 1s minimum is a real cost here (what it adds over the rate is 5% or more of the ask).
function P.floorBinds(item, n, commodity, ask)
    local floor = P.depositFloor()
    if floor <= 1 then return false end
    local listings = commodity and 1 or n
    local each = commodity and n or 1
    local extra = (floor - P.depositFormula(item, each, 3)) * listings
    return extra > 0 and extra >= (ask or 0) * P.FLOOR_SHARE
end

----------------------------------------------------------------------------------------------------- the price
-- AH-16: green and blue gear nobody is seen to buy is priced by item level.
function P.ladderLevel(item)
    local it = info(item)
    if not it then return nil end
    if it.quality ~= 2 and it.quality ~= 3 then return nil end
    if it.classId ~= P.CLASS.weapon and it.classId ~= P.CLASS.armor then return nil end
    local per = P.perDay(item)
    if per and per > 0 then return nil end
    if not it.ilvl or it.ilvl <= 0 then return nil end
    return it.ilvl
end

-- The ladder's ask: the first listing matches the cheapest between 1x and 10x of 1s a level (5x alone); each return
-- steps down 3x, 2x, 1x, under a cheaper listing but never under 1x; a price that came back unsold is never asked again.
local function ladderAsk(ilvl, lowest, streak, tried)
    local one = ilvl * P.GEAR_UNIT
    local attempt = streak or 0
    if attempt == 0 then
        local p = lowest and math.max(P.GEAR_MIN * one, math.min(P.GEAR_MAX * one, lowest)) or P.GEAR_ALONE * one
        if not tried or p < tried then
            return p, lowest and 'first listing: matching the cheapest, priced by item level'
                or 'nobody else lists one: 5 silver an item level'
        end
        attempt = 1
    end
    while P.GEAR_LADDER[attempt] do
        local rung = P.GEAR_LADDER[attempt]
        local p = rung * one
        if lowest and lowest < p then p = math.max(one, lowest) end
        if not tried or p < tried then
            return p, string.format('came back unsold %d time%s: %d silver an item level', streak, streak == 1 and '' or 's', rung)
        end
        attempt = attempt + 1
    end
    return nil
end

-- AH-08, Q-AH-38: just above a listing (within 2%) matches it instead: the newest listing at a price sells first, so
-- matching beats being a hair dearer; never under it by a copper.
local function snapUnder(price, levels, floor)
    local start = price
    for _ = 1, 20 do
        local under
        for _, l in ipairs(levels) do
            if l.price < price and price * 100 < l.price * (100 + P.FRONT_PCT) then under = l.price end
        end
        if not under or under < (floor or 0) or under * 100 < start * (100 - P.FRONT_PCT) then break end
        price = under
    end
    return price
end

-- The price of the fifth unit listed: today's market when nothing else knows the item (one cheap listing never sets it).
local function fifthUnit(levels)
    local seen, p = 0, nil
    for _, l in ipairs(levels) do
        p = l.price
        seen = seen + l.qty
        if seen >= 5 then break end
    end
    return p
end
P.fifthUnit = fifthUnit

-- AH-26: the highest price at or under `upTo` whose cheaper stock (others', cheapest first) and these `qty` sell within
-- 8 h at `rate` units an hour; else the cheapest at or under it. Within 2% of the cheapest it matches the cheapest
-- (AH-08). Returns the price and whether it clears in time.
P.STUCK_CLEAR = 8
function P.clearPrice(levels, rate, qty, upTo)
    if not rate or rate <= 0 or not upTo then return nil end
    local target, first
    for _, l in ipairs(levels) do
        if l.price <= upTo then
            first = first or l.price
            local front = 0
            for _, x in ipairs(levels) do if x.price < l.price then front = front + x.qty end end
            if front + qty <= rate * P.STUCK_CLEAR and (not target or l.price > target) then target = l.price end
        end
    end
    local clears = target ~= nil
    if not target then target = first end
    if target and first and target * 100 < first * (100 + P.FRONT_PCT) then target = first end
    return target, clears
end

-- Our units up (Q-AH-26: never a competitor): the check's, and what we listed since it.
local function ours(item, check)
    local n = check.mine or 0
    for _, l in ipairs(FS.ask('Selling', 'listings') or {}) do
        if l.item == tostring(item) and (l.at or 0) >= (check.at or 0) then n = n + (l.count or 0) end
    end
    return n
end

-- One listing of `count`, on the house's check: {action = 'post', unit, count, bid, deposit, net, floor, ceiling,
-- commodity, code, why} or {action = 'hold', code, why}. net is what it makes after the cut, less the deposit at risk.
function P.quote(item, count, check)
    item = tostring(item)
    count = math.max(1, count or 1)
    local out = {item = item, count = count, action = 'hold'}
    local function hold(code, why) out.action, out.code, out.why = 'hold', code, why; return out end
    local it = info(item)
    if not it then return hold('unloaded', 'not loaded yet') end
    check = check or {}
    local keep = 1 - P.CUT
    local vendor = P.vendorPrice(item)
    local rec = record(item)
    local streak = rec.streak or 0
    -- AH-21a: refused on 2 visits running, the house is given up like AH-12
    if (rec.refused or 0) >= P.REFUSED_GIVE_UP then
        return hold('gave_up', string.format('the house refused it on %d visits running%s', rec.refused,
            rec.refusedWhy and (' (' .. rec.refusedWhy .. ')') or ''))
    end
    -- AH-12a: the house's cheapest under its floor on 3 visits running gives the house up like AH-12
    if (rec.underFloor or 0) >= P.UNDER_FLOOR_GIVE_UP then
        return hold('gave_up', string.format('the house sat under its floor on %d visits running', rec.underFloor))
    end
    local commodity = P.commodity(item, check)
    local usual = P.usual(item)
    out.commodity, out.usual = commodity, usual
    local levels = {}
    for _, l in ipairs(check.levels or {}) do
        if l.price and l.price > 0 and (l.qty or 0) > 0 then levels[#levels + 1] = {price = l.price, qty = l.qty} end
    end
    table.sort(levels, function(a, b) return a.price < b.price end)
    -- AH-08: a lone listing far under usual is bait, and ignored
    if usual and levels[1] and levels[1].price < usual * P.BAIT and not (levels[2] and levels[2].price < usual * P.BAIT) then
        table.remove(levels, 1)
        out.bait = true
    end
    local lowest = levels[1] and levels[1].price
    out.lowest = lowest
    local mine = ours(item, check)
    local posted = count
    local price, code, why, floor, ceiling
    local ilvl = (not commodity) and P.ladderLevel(item) or nil
    if ilvl then
        floor = up(vendor / keep)                                -- AH-16: never under the vendor (SELL-03)
        if streak >= P.GIVE_UP then return hold('gave_up', string.format('came back unsold %d times running', streak)) end
        -- AH-17: a roll nobody lists is priced from its siblings (the scan's roll references: not built yet)
        local est = (not lowest and streak == 0) and tonumber((FS.ask('Prices', 'rollPrice', item))) or nil
        price, why = ladderAsk(ilvl, lowest or est, streak, rec.tried)
        if est and price then why = 'nobody else lists this roll: priced from its other rolls' end
        if not price then return hold('gave_up', 'the item-level ladder has run out') end
        if price < floor then
            if rec.tried and floor >= rec.tried then return hold('gave_up', 'every price above what a vendor pays has failed') end
            price = floor
        end
        code = 'ladder'
    else
        if not usual and not lowest then return hold('unpriced', 'no usual price, and nobody else lists it') end
        if not usual then usual = fifthUnit(levels) end
        -- AH-06: never under 80% of usual or the vendor after the cut; at most 130% of usual
        floor = math.max(up(vendor / keep), up(usual * P.FLOOR_OF_USUAL))
        ceiling = math.max(floor, down(usual * P.CEILING_OF_USUAL))
        -- AH-09: only what should sell within the listing, counting ours already up
        local rate = P.rate(item)
        if rate and commodity then
            local room = down(rate * P.HOURS[3]) - mine
            if mine > 0 and room < 1 then
                return hold('enough_listed', string.format('your %d listed already cover what sells in a day', mine))
            end
            posted = math.max(1, math.min(count, room))
        end
        local function ahead(p)
            local n = mine
            for _, l in ipairs(levels) do if l.price < p then n = n + l.qty end end
            return n
        end
        if not lowest then
            -- AH-14: alone, a tenth less for each return, never back up; AH-07: the first ask is 115%
            if streak == 0 then
                price, why = down(usual * P.RUNGS[1]), 'nobody else lists it: 115% of the usual price first'
            else
                price = down(usual * (1 - P.ALONE_STEP) ^ streak)
                if rec.ask and rec.ask < price then price = rec.ask end
                why = string.format('nobody else lists it; came back unsold %d time%s, so %d%% less', streak,
                    streak == 1 and '' or 's', math.floor((1 - (1 - P.ALONE_STEP) ^ streak) * 100 + 0.5))
            end
            code = 'alone'
            price = math.max(floor, math.min(ceiling, price))
        else
            if lowest < floor then
                return hold('below_floor', string.format('the cheapest other listing (%s) is under its floor (%s)', money(lowest), money(floor)))
            end
            if lowest > ceiling then
                price, code, why = ceiling, 'capped', 'others ask far over the usual price: at 130% of it'
            else
                price, code, why = lowest, 'match', 'matching the cheapest other listing'
            end
            -- AH-07: the asking ladder by returns in a row; no premium on a heavy deposit. AH-07a: a slow item (under 24
            -- sold a day) matches the cheapest at once
            local unitDeposit = P.deposit(item, posted, 3, check, commodity) / posted
            local pct = P.RUNGS[streak + 1]
            local busy = (P.perDay(item) or 0) >= P.BUSY_PER_DAY
            if not busy then pct = nil end
            if pct and unitDeposit <= price * P.HEAVY_DEPOSIT and code == 'match' then
                local target = math.min(ceiling, down(usual * pct))
                if target > price and (not rate or ahead(target) + posted <= rate * P.HOURS[3]) then
                    price, code = target, 'premium'
                    why = string.format('asking %d%% of the usual price first', math.floor(pct * 100 + 0.5))
                end
            end
            -- AH-08a: a busy item may sit up to 8% over the cheapest on its first post; back unsold once, it matches
            if code == 'match' and busy and streak == 0 then
                local target = math.min(ceiling, down(lowest * (1 + P.BUSY_OVER)))
                if target > price then
                    price, code, why = target, 'busy', 'a busy item: up to 8% over the cheapest sells as fast'
                end
            end
            -- AH-08: a place further back only when the stock ahead clears in 8 h and pays 2% more
            if code == 'match' and rate then
                local best = price
                for _, l in ipairs(levels) do
                    if l.price > best then
                        if l.price > ceiling or ahead(l.price) > rate * P.QUEUE_HOURS then break end
                        best = l.price
                    end
                end
                if best * 100 >= lowest * (100 + P.FRONT_PCT) then
                    price, code, why = best, 'queue', 'a place further back: the cheaper ones ahead sell within 8 hours'
                end
            end
            price = snapUnder(price, levels, floor)
            -- AH-26: the relist of a listing cancelled as stuck comes back at the highest price that clears in 8 h,
            -- never over the price that stuck it, never more than 15% under the chain's first price
            local rl = rec.relist
            if type(rl) == 'table' and rate then
                local c = P.clearPrice(levels, rate, posted, rl.stuck or price)
                if c and c < price then
                    local chase = up((rec.chainFirst or rl.stuck or c) * (1 - 0.15))
                    price, code = math.max(c, chase), 'relist'
                    why = string.format('relisted after a cancel: the highest price that sells within %d hours', P.STUCK_CLEAR)
                end
            end
        end
        if price > ceiling then price = ceiling end
        -- AH-18: a reset (someone bought it up and relisted higher): the scan's reset marks are not built yet
        local reset = lowest and FS.ask('Prices', 'reset', item)
        if type(reset) == 'table' then
            local base = reset.usual or usual
            local p = down(math.min(base + (lowest - base) / 2, lowest * 0.85))
            if p > price then
                price, code, why = p, 'reset', 'someone bought it up and relisted it higher: halfway down the jump, 15% under the cheapest'
            end
        end
    end
    if price < floor then price = floor end
    -- AH-19b: once the house has taken a single item with copper in its price, whole silver is over; until it has
    -- answered either way, the next single post is the test (copperTest); a refusal puts whole silver back
    local copperOk = quirks().copper
    if not commodity and copperOk ~= false then
        if copperOk == nil and price % 100 ~= 0 then out.copperTest = true end
    elseif not commodity then                                                    -- AH-19, Q-AH-20
        local p = silver(price)
        if p < floor then p = silverUp(floor) end
        -- AH-19a: rounding up to whole silver over the ceiling, or over the cheapest listing it meant to match, is the
        -- house's "no"
        if p > price and ((ceiling and p > ceiling) or (lowest and price <= lowest and p > lowest)) then
            local over = (ceiling and p > ceiling) and ('its ceiling (' .. money(ceiling) .. ')')
                or ('the cheapest other listing (' .. money(lowest) .. ')')
            return hold('no_silver_price', string.format('a single item lists in whole silver only: %s is under its floor (%s), %s is over %s',
                money(silver(price)), money(floor), money(p), over))
        end
        price = p
    end
    local ask = price * posted
    -- AH-12: give up after 3 unsold returns in a row, or once the deposits lost reach a quarter of the ask
    local lost = rec.lost or 0
    if streak >= P.GIVE_UP or (lost > 0 and lost >= ask * P.LOST_SHARE) then
        return hold('gave_up', streak >= P.GIVE_UP and string.format('came back unsold %d times running', streak)
            or string.format('the deposits lost on it (%s) reach a quarter of what it asks', money(lost)))
    end
    -- AH-13: while the 1s minimum deposit is what a listing pays, what came back unsold waits
    if streak > 0 and P.floorBinds(item, posted, commodity, ask) then
        return hold('deposit_floor', 'came back unsold, and listing it again pays the 1s minimum deposit: it waits for the minimum to drop')
    end
    local deposit = P.deposit(item, posted, 3, check, commodity)
    local net = down(ask * keep)
    local risk = math.floor(deposit * (1 - P.SELL_CHANCE) + 0.5)
    local expected = net - risk
    out.deposit, out.floor, out.ceiling = deposit, floor, ceiling
    if expected <= 0 then return hold('no_surplus', 'the deposit would eat the sale') end
    if risk > net * P.DEPOSIT_SHARE then                                         -- AH-10
        return hold('deposit', string.format('the deposit (%s) would eat the profit', money(deposit)))
    end
    local minListing = P:setting('minListing') or 25
    if expected < minListing then                                                -- AH-02, AH-02a
        return hold('under_minimum', string.format('it nets %s, under the %s a listing must make', money(expected), money(minListing)))
    end
    out.action, out.unit, out.count, out.net, out.code, out.why = 'post', price, posted, expected, code, why
    if ilvl then
        local bid = silver(down(price * P.GEAR_BID))
        if bid < price then out.bid = bid end
    end
    return out
end

-- The house's net valued for the fate (ArthasForever2's BUILD-C): x 0.9, a copper less, so a vendor paying exactly 90%
-- of it wins, as SELL-05 says.
function P.sellValue(net) return math.max(0, up((net or 0) * P.VENDOR_WINS) - 1) end

-- AH-12 on the record alone (no check at hand): given up.
-- 11-12 (memory "selling after a failure"): given up and no vendor pays: parked, and tried once a week.
P.PARK = 7 * 86400
function P.gaveUp(item, n)
    local rec = record(item)
    if rec.gaveUpAt and P.vendorPrice(item) <= 0 and FS.game.time() - rec.gaveUpAt >= P.PARK then return false end
    if (rec.streak or 0) >= P.GIVE_UP then return true end
    if (rec.refused or 0) >= P.REFUSED_GIVE_UP then return true end           -- AH-21a
    if (rec.underFloor or 0) >= P.UNDER_FLOOR_GIVE_UP then return true end    -- AH-12a
    local ask = (rec.ask or P.usual(item) or 0) * (n or 1)
    return (rec.lost or 0) > 0 and ask > 0 and rec.lost >= ask * P.LOST_SHARE
end

-- DATA-04: a reliable worth of one unit: only what sells at least once a day, at a usual price of at most 5,000g,
-- capped at today's cheapest; otherwise 0, so a price guess never decides anything.
function P.reliableWorth(item)
    local usual, per = P.usual(item), P.perDay(item)
    if not usual or not per or per < P.WORTH_PER_DAY or usual > P.WORTH_CAP then return 0 end
    local today
    local c = P.check(item, P.DAY)
    if c then today = c.low
    else
        local p = P.price(item)
        today = p and ((p.lastday and p.lastday > 0 and p.lastday) or (p.last and p.last > 0 and p.last)) or nil
    end
    if today and today > 0 then return math.min(usual, today) end
    return usual
end

-- DATA-05: a held item is worth what its best way out pays: a vendor's price when the selling rules would vendor it
-- (SELL-05), else the house's net.
function P.worth(item, count)
    count = count or 1
    local vendor = P.vendorPrice(item) * count
    local house
    local check = P.check(item, P.LIVE)
    if check then
        local q = P.quote(item, count, check)
        if q.action == 'post' then house = q.net * count / q.count end
    else
        local w = P.reliableWorth(item)
        if w > 0 then house = down(w * count * (1 - P.CUT)) end
    end
    if not house or vendor >= house * P.VENDOR_WINS then return vendor end
    return math.floor(house)
end

------------------------------------------------------------------------------------------------------------- asks
P:answer('money', P.money)
-- One listing of `count` on a check given, else on the house's own within the hour (nothing without one, CITY-20).
P:answer('quote', function(item, count, check)
    if not check then check = P.check(item, P.LIVE) end
    if not check then return nil end
    return P.quote(item, count or 1, check)
end)
P:answer('usual', P.usual)
P:answer('perDay', P.perDay)
P:answer('rate', P.rate)
P:answer('vendorPrice', P.vendorPrice)
P:answer('commodity', P.commodity)
P:answer('deposit', P.deposit)
P:answer('depositFormula', P.depositFormula)
P:answer('ladderLevel', P.ladderLevel)
P:answer('sellValue', P.sellValue)
P:answer('gaveUp', P.gaveUp)
P:answer('worth', P.worth)
P:answer('reliableWorth', P.reliableWorth)
P:answer('clearPrice', P.clearPrice)
P:answer('fifthUnit', P.fifthUnit)
P:answer('minListing', function() return P:setting('minListing') or 25 end)
P:answer('debug', function() return {minListing = P:setting('minListing'), floor = P.depositFloor()} end)
