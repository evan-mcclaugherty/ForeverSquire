-- House (rules): what the auction house is worth to a spare stack, and what it can supply to a want.
-- Pure: it reads facts through ctx and never the game. Game/House.lua writes the house's own checks
-- and the record of how listings ended, and posts and buys at the prices these functions give, so a
-- row, a tooltip and a press say the same price.
local _, NS = ...
local U = NS.U
local K = NS.Know
local Ctx = NS.Rules.Ctx
local HR = {}
NS.HouseRules = HR

-- The facts this area keeps (docs/history/FACTS.md, account.house). `house` (by market, a core kind) holds
-- {floor = {value, at}, listings = {{item, name, count, unit, deposit, duration, at}}}: the deposit
-- minimum last seen (Q-AH-02) and what we listed, so a sale or a return can be put to its item.
NS.Store.KINDS.houseCheck = 'market|item key'  -- the house's own answer to a search (DATA-02, AH-30):
    -- {at, low, lowQty, count, levels = {{price, qty}} (others, cheapest first, 10 at most), mine,
    --  sellers, commodity, deposit = {qty, [1], [2], [3]} (its own figure by duration), quoted = {unit, qty, at}}
NS.Store.KINDS.houseRecord = 'market|item key' -- how its listings ended (AH-12..14, AH-16):
    -- {streak (unsold returns in a row), lost (deposits lost since the last sale, at the formula rate),
    --  sold, ask (the last unit price asked), tried (the lowest ask that came back unsold), at,
    --  AH-26: cancels (stuck cancels in a row since the last sale), chainFirst (the price the first of
    --  them was at), cancelAt, relist = {stuck (the price that stuck), target, at} (until it is posted again),
    --  BANK-08: bankTrip (when it came out of the bank for the house and the house then passed it)}
NS.Store.KINDS.houseVisit = 'character'        -- this town visit at the house (AH-25, AH-51, AH-57):
    -- {town, passed = {[item key] = {kind = 'sell'|'buy', why, at}}}; emptied on leaving the town

-- Numbers. "Ours" are the old code's, adjustable (RULES.md).
HR.CUT = 0.05                 -- Q-AH-04: a faction house keeps 5% (a neutral house is a market of its own)
HR.FLOOR_OF_USUAL = 0.80      -- AH-06
HR.CEILING_OF_USUAL = 1.30    -- AH-06
HR.RUNGS = {1.15, 1.00}       -- AH-07: 115% of usual, then 100%, then match the cheapest
HR.HEAVY_DEPOSIT = 0.02       -- AH-07: no premium when the deposit is over 2% of the price (ours)
HR.FRONT_PCT = 2              -- AH-08: one up to 2% above a listing matches it; further back must pay 2% more
HR.QUEUE_HOURS = 8            -- AH-08: a place further back only when the stock ahead clears in 8 h
HR.BUSY_PER_DAY = 24          -- AH-07a/AH-08a: a busy item sells 24 or more a day (the 11-19 analysis: under it, only the cheapest moves)
HR.BUSY_OVER = 0.08           -- AH-08a: a busy item may sit up to 8% over the cheapest (sold as fast within a scan pair)
HR.BAIT = 0.20                -- AH-08: a lone listing under 20% of usual is bait (ours)
HR.SPEED_TRUST = 0.5          -- AH-09: half the feed's sales speed is trusted (ours)
HR.SELL_CHANCE = 0.5          -- AH-10: half the deposit comes back with a sale (ours)
HR.DEPOSIT_SHARE = 0.25       -- AH-10: waits when the deposit at risk is over a quarter of the net (ours)
HR.DEPOSIT_PCT = {[1] = 0.05, [2] = 0.20, [3] = 0.60}   -- AH-11, Q-AH-02: 2, 8, 24 h
HR.DEPOSIT_FLOOR = 100        -- Q-AH-02: at least 1s a listing (a server bug, meant to be 1c)
HR.FLOOR_SHARE = 0.05         -- AH-13: the 1s minimum binds when what it adds is 5% of the ask (ours)
HR.GIVE_UP = 3                -- AH-12: 3 unsold returns in a row
HR.LOST_SHARE = 0.25          -- AH-12: or deposits lost reach a quarter of the ask (ours)
HR.REFUSED_GIVE_UP = 2        -- AH-21a: a post the house refused on 2 visits running (ours)
HR.UNDER_FLOOR_GIVE_UP = 3    -- AH-12a: the house under its floor on 3 visits running (11-17: "vendor after 3")
HR.ALONE_STEP = 0.10          -- AH-14
HR.GEAR_UNIT, HR.GEAR_MIN, HR.GEAR_MAX, HR.GEAR_ALONE = 100, 1, 10, 5   -- AH-16: 1s per item level
HR.GEAR_LADDER = {3, 2, 1}    -- AH-16
HR.GEAR_BID = 0.85            -- AH-16: bids at 85% of buyout
HR.MIN_LISTING = 25           -- AH-02a: 25c since the deposit fell to 1c (was 1s); settings.account.minListing wins
HR.VENDOR_WINS = 0.90         -- SELL-05: a vendor paying 90% of the house net wins
HR.REUSE = 15 * 60            -- AH-30: a check is reused for 15 min without a new search
HR.LIVE = 60 * 60             -- AH-30, CITY-20: and counts as live for an hour
HR.DAY = 24 * 60 * 60         -- AH-54: a miss is remembered a day (ours)
HR.NEED_OVER = 1.15           -- AH-43
HR.RECIPE_OVER = 2.0          -- AH-45 (ours)
-- AH-43b (11-22, his partner's Clam Meat at 39c over a 37c limit held her Cooking at 74: "6. yes" to buying a part for skill
-- points a little over): a craft's part may cost this many copper a unit over AH-43's limit (ours: 1s on a batch of 20)
HR.PART_OVER = 5
HR.WORTH_CAP = 5000 * 10000   -- DATA-04: nothing over 5,000g a unit
HR.WORTH_PER_DAY = 1          -- DATA-04: sells at least once a day
HR.HOURS = {[1] = 2, [2] = 8, [3] = 24}                  -- Q-AH-01: the duration enum 1, 2, 3
-- AH-26 (with AH-15: these limits are never loosened without asking him). The old addon's numbers
-- (ArthasForever House.lua rules.stuck), ours where RULES.md does not name them.
HR.STUCK_CLEAR = 8            -- AH-26: relisted at the highest price that clears in 8 h
HR.STUCK_GRACE = 6            -- AH-26: not in its first 6 h (its first ask is a premium on purpose)
HR.STUCK_DEPOSIT = 0.20       -- AH-26: not when the deposit is over 20% of its worth (11-17, AH-15 asked: "Up to 20%"; was 2%)
HR.STUCK_AGAIN = 24           -- AH-26: never twice in 24 h
HR.STUCK_CHASE = 0.15         -- AH-26: never more than 15% under the first price
HR.STUCK_CANCELS = 2          -- AH-26: never after 2 cancels in a row
HR.STUCK_MARGIN = 1.25        -- stuck: more ahead of it than sells in its time left x 1.25 (ours)
HR.STUCK_MARGIN_DEAR = 1.5    -- x 1.5 when its deposit is over 1% of its worth (ours)
HR.STUCK_DEAR = 0.01

local function money(c) return U.money(c) end

function HR.key(market, item) return tostring(market) .. '|' .. tostring(item) end

-- Percentages of a price, exactly: 100 x 1.15 is 114.99999 in floating point.
function HR.down(v) return math.floor(v + 1e-6) end
function HR.up(v) return math.ceil(v - 1e-6) end

-- Whole silver (Q-AH-20: a single item posts in whole silver only, at least 1s).
function HR.silver(c) return math.max(100, math.floor((c or 0) / 100) * 100) end
function HR.silverUp(c) return math.max(100, math.ceil((c or 0) / 100) * 100) end

---------------------------------------------------------------------------------------------------
-- What a rule reads about the house, on the rule context.

-- This character's market ("US:Realm:Faction"): checks and records are kept by it.
function Ctx:market() return self:me().market end

NS.Store.KINDS.houseReset = 'market|item key'   -- AH-18: {at, usual, wall, qty, usualQty, src} (Game/Scan.lua finds them)
NS.Store.KINDS.rollName = 'roll id'             -- AH-17: a roll's name ("of the Monkey"), by the number after the colon
HR.RESET_HOURS = 6            -- AH-18: a reset stays marked 6 h
HR.RESET_UNDER = 0.85         -- AH-18: at least 15% under the cheapest

local function median(list)
    if #list == 0 then return nil end
    table.sort(list)
    local n = #list
    if n % 2 == 1 then return list[(n + 1) / 2] end
    return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- AH-17: a roll's name, from what the game taught (facts) or the old addon's record.
function Ctx:rollName(roll)
    roll = tostring(roll)
    return self.view:get('rollName', roll) or self.view:ref('import.rollNames', roll)
end

-- AH-17: a roll nobody lists, priced from its item's other rolls times its name's premium (the
-- references Game/Scan.lua builds). Returns the estimate and {base, from (rolls), premium, name}, or nil.
function Ctx:rollPrice(item)
    local key = tostring(item)
    local id, roll = key:match('^(%d+):(%-?%d+)$')
    if not roll or roll == '0' then return nil end
    local t = self.view:ref('rolls.byId', id)
    if not t then return nil end
    local others = {}
    for k, price in pairs(t.rolls or {}) do if k ~= key then others[#others + 1] = price end end
    local base, from = median(others), #others
    if not base then base, from = t.bare, 0 end
    if not base or base <= 0 then return nil end
    local name = self:rollName(roll)
    local px = name and self.view:ref('rolls.premium', name)
    local x = px and px.x or nil
    return math.floor(base * (x or 1) + 0.5), {base = base, from = from, premium = x, name = name}
end

-- AH-18: a reset under way on this item (within 6 h of its sighting), or nil.
function Ctx:houseReset(item)
    local m = self:market()
    if not m then return nil end
    local r = self.view:get('houseReset', m .. '|' .. tostring(item))
    if r and r.at and self.now - r.at <= HR.RESET_HOURS * 3600 then return r end
    return nil
end

-- The house's latest check of an item, and its age; nil when none, or older than maxAge.
function Ctx:houseCheck(item, maxAge)
    local m = self:market()
    if not m then return nil end
    local c = self.view:get('houseCheck', HR.key(m, item))
    if not c or not c.at then return nil end
    local age = self.now - c.at
    if maxAge and age > maxAge then return nil end
    return c, age
end

function Ctx:houseRecord(item)
    local m = self:market()
    return (m and self.view:get('houseRecord', HR.key(m, item))) or {}
end

-- Passed at the house on this town visit (AH-25 sells, AH-51 buys): {kind, why, at} or nil.
function Ctx:housePassed(kind, item)
    local v = self:mine('houseVisit')
    local p = v and v.passed and v.passed[tostring(item)]
    if p and (not kind or p.kind == kind) then return p end
    return nil
end

-- Units the feed says sell a day, or nil when it does not know (prices.v is units an hour x 100).
-- DATA-04b (11-25 audit: Khadgar's Whisker "14964 sell a day" against 1807 confirmed in 7 days): the sales his own scans
-- confirmed (AH-59c's) where they have them; the feed's vanished listings (cancels and expiries among them) else.
function HR.perDay(ctx, item)
    local p = ctx:price(item)
    if not p then return nil end
    local sold = tonumber(p.soldDay)
    if sold and sold >= 0 then return sold / 100 end
    if p.v == nil or p.v < 0 then return nil end
    return p.v / 100 * 24
end

-- Units an hour a listing may count on (AH-09), or nil when unknown.
function HR.rate(ctx, item)
    local per = HR.perDay(ctx, item)
    if not per or per <= 0 then return nil end
    return per / 24 * HR.SPEED_TRUST
end

-- DATA-04: reliable worth of one unit. Only what sells at least once a day, at a usual price of at
-- most 5,000g, capped at today's cheapest; otherwise 0, so a price guess never decides anything.
function Ctx:worth(item)
    local usual = self:usual(item)
    local per = HR.perDay(self, item)
    if not usual or not per or per < HR.WORTH_PER_DAY or usual > HR.WORTH_CAP then return 0 end
    local today
    local c = self:houseCheck(item, HR.DAY)
    if c then
        today = c.low
    else
        local p = self:price(item)
        today = p and ((p.lastday and p.lastday > 0 and p.lastday) or (p.last and p.last > 0 and p.last)) or nil
    end
    if today and today > 0 then return math.min(usual, today) end
    return usual
end

-- Whether the house takes this stack at all (AH-03): never bound, grey (SELL-01: junk), a quest
-- item or bind on pickup; never what is worn, in the mail or on its way.
function HR.sellable(ctx, stack)
    if stack.bound then return false end
    if NS.Sell and NS.Sell.justBought and NS.Sell.justBought(ctx, stack.item) then return false end   -- SELL-20
    if stack.damaged then return false end                  -- AH-21b: the house refuses it until repaired
    if stack.place == 'worn' or stack.place == 'mail' or stack.place == 'transit' then return false end
    local info = ctx:info(stack.item)
    if not info then return false end
    if (info.quality or 1) < K.QUALITY.common then return false end
    if info.bind == 1 or info.bind == 4 then return false end
    if info.class == K.CLASS.quest then return false end
    return true
end

-- A commodity posts by the unit (PostCommodity); anything else one by one (PostItem). The house's
-- own search decides (Q-AH-17); unknown, what stacks is a commodity.
function HR.commodity(ctx, item, check)
    if check and check.commodity ~= nil then return check.commodity end
    local info = ctx:info(item)
    return info ~= nil and (info.stack or 1) > 1
end

---------------------------------------------------------------------------------------------------
-- Deposits (AH-10, AH-11, Q-AH-02, Q-AH-03).

-- The deposit minimum in force: 1s until the house quotes less (Q-AH-02).
function HR.depositFloor(ctx)
    local m = ctx:market()
    local h = m and ctx:fact('house', m)
    return (h and h.floor and h.floor.value) or HR.DEPOSIT_FLOOR
end

-- Forever's rate on the vendor price, without the minimum.
function HR.depositFormula(ctx, item, n, duration)
    local info = ctx:info(item)
    local vendor = info and info.sell or 0
    return math.floor(vendor * (n or 1) * HR.DEPOSIT_PCT[duration or 3] + 0.5)
end

-- What listing n costs: the house's own figure when its check quoted it for the bags' stack, else
-- the formula with the minimum on each listing (one listing for a commodity, n for anything else).
function HR.deposit(ctx, item, n, duration, check, commodity)
    duration = duration or 3
    local floor = HR.depositFloor(ctx)
    local d = check and check.deposit
    local q = d and d[duration]
    if q and q > 0 then
        if not commodity then return q * n end
        if d.qty == n then return q end
        return math.max(math.min(q, floor), math.floor(q / math.max(1, d.qty or 1) * n + 0.5))
    end
    if commodity then return math.max(floor, HR.depositFormula(ctx, item, n, duration)) end
    return n * math.max(floor, HR.depositFormula(ctx, item, 1, duration))
end

-- AH-13: the 1s minimum is a real cost here (what it adds over the rate is 5% or more of the ask).
function HR.floorBinds(ctx, item, n, commodity, ask)
    local floor = HR.depositFloor(ctx)
    if floor <= 1 then return false end
    local listings = commodity and 1 or n
    local each = commodity and n or 1
    local extra = (floor - HR.depositFormula(ctx, item, each, 3)) * listings
    return extra > 0 and extra >= (ask or 0) * HR.FLOOR_SHARE
end

---------------------------------------------------------------------------------------------------
-- Pricing a listing (AH-06..14, AH-16, AH-19, AH-02).

-- AH-16: green and blue gear nobody is seen to buy is priced by item level.
function HR.ladderLevel(ctx, item)
    local info = ctx:info(item)
    if not info then return nil end
    if info.quality ~= K.QUALITY.uncommon and info.quality ~= K.QUALITY.rare then return nil end
    if info.class ~= K.CLASS.weapon and info.class ~= K.CLASS.armor then return nil end
    local per = HR.perDay(ctx, item)
    if per and per > 0 then return nil end
    if not info.ilvl or info.ilvl <= 0 then return nil end
    return info.ilvl
end

-- The ladder's ask: the first listing matches the cheapest between 1x and 10x of 1s a level (5x
-- alone); each return steps down 3x, 2x, 1x, under a cheaper listing but never under 1x; a price
-- that already came back unsold is never asked again.
local function ladderAsk(ilvl, lowest, streak, tried)
    local one = ilvl * HR.GEAR_UNIT
    local attempt = streak or 0
    if attempt == 0 then
        local p = lowest and math.max(HR.GEAR_MIN * one, math.min(HR.GEAR_MAX * one, lowest)) or HR.GEAR_ALONE * one
        if not tried or p < tried then
            return p, lowest and 'first listing: matching the cheapest, priced by item level'
                or 'nobody else lists one: 5 silver an item level'
        end
        attempt = 1
    end
    while HR.GEAR_LADDER[attempt] do
        local rung = HR.GEAR_LADDER[attempt]
        local p = rung * one
        if lowest and lowest < p then p = math.max(one, lowest) end
        if not tried or p < tried then
            return p, string.format('came back unsold %d time%s: %d silver an item level', streak, streak == 1 and '' or 's', rung)
        end
        attempt = attempt + 1
    end
    return nil
end

-- Just above a listing (within 2%) matches it instead: the newest listing at a price sells first,
-- so matching beats being a hair dearer (AH-08, Q-AH-38: never under it by a copper).
local function snapUnder(price, levels, floor)
    local start = price
    for _ = 1, 20 do
        local under
        for _, l in ipairs(levels) do
            if l.price < price and price * 100 < l.price * (100 + HR.FRONT_PCT) then under = l.price end
        end
        if not under or under < (floor or 0) or under * 100 < start * (100 - HR.FRONT_PCT) then break end
        price = under
    end
    return price
end

-- The price of the fifth unit listed: today's market, when nothing else knows the item (so one
-- cheap listing cannot set it).
local function fifthUnit(levels)
    local seen, p = 0, nil
    for _, l in ipairs(levels) do
        p = l.price
        seen = seen + l.qty
        if seen >= 5 then break end
    end
    return p
end

-- One listing of `count`, on the house's check: {action = 'post', unit, count, bid, deposit, net,
-- floor, ceiling, commodity, code, why} or {action = 'hold', code, why}. net is what it makes after
-- the cut, less the deposit at risk.
function HR.quote(ctx, item, count, check)
    count = math.max(1, count or 1)
    local out = {item = item, count = count, action = 'hold'}
    local function hold(code, why) out.action, out.code, out.why = 'hold', code, why; return out end
    local info = ctx:info(item)
    if not info then return hold('unloaded', 'not loaded yet') end
    check = check or {}
    local keep = 1 - HR.CUT
    local vendor = ctx:vendorPrice(item)
    local rec = ctx:houseRecord(item)
    local streak = rec.streak or 0
    -- AH-21a (11-17: a Notched Shortsword went bank > house > refused > bank on every visit: "this has got
    -- to be fixed on a deeper level"): refused on 2 visits running, the house is given up like AH-12
    if (rec.refused or 0) >= HR.REFUSED_GIVE_UP then
        return hold('gave_up', string.format('the house refused it on %d visits running%s', rec.refused,
            rec.refusedWhy and (' (' .. rec.refusedWhy .. ')') or ''))
    end
    -- AH-12a (11-17, BANK-23's question: "vendor after 3, as a sale that fails"): the house's cheapest under its
    -- floor on 3 visits running (counted at each visit's end, Game/House.lua) gives the house up like AH-12
    if (rec.underFloor or 0) >= HR.UNDER_FLOOR_GIVE_UP then
        return hold('gave_up', string.format('the house sat under its floor on %d visits running', rec.underFloor))
    end
    local commodity = HR.commodity(ctx, item, check)
    local usual = ctx:usual(item)
    out.commodity, out.usual = commodity, usual
    local levels = {}
    for _, l in ipairs(check.levels or {}) do
        if l.price and l.price > 0 and (l.qty or 0) > 0 then levels[#levels + 1] = {price = l.price, qty = l.qty} end
    end
    table.sort(levels, function(a, b) return a.price < b.price end)
    -- AH-08: a lone listing far under usual is bait, and ignored.
    if usual and levels[1] and levels[1].price < usual * HR.BAIT and not (levels[2] and levels[2].price < usual * HR.BAIT) then
        table.remove(levels, 1)
        out.bait = true
    end
    local lowest = levels[1] and levels[1].price
    out.lowest = lowest
    local mine = check.mine or 0
    local posted = count
    local price, code, why, floor, ceiling
    local ilvl = (not commodity) and HR.ladderLevel(ctx, item) or nil
    if ilvl then
        -- AH-16: never under the vendor (disenchanting is the enchanter's, SELL-03).
        floor = HR.up(vendor / keep)
        if streak >= HR.GIVE_UP then
            return hold('gave_up', string.format('came back unsold %d times running', streak))
        end
        local est = (not lowest and streak == 0) and ctx:rollPrice(item) or nil      -- AH-17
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
        -- AH-06: never under 80% of usual or the vendor after the cut; at most 130% of usual. (The
        -- cost part needs the ledger's basis, a later step.)
        floor = math.max(HR.up(vendor / keep), HR.up(usual * HR.FLOOR_OF_USUAL))
        ceiling = math.max(floor, HR.down(usual * HR.CEILING_OF_USUAL))
        -- AH-09: only what should sell within the listing, counting ours already up (ours).
        local rate = HR.rate(ctx, item)
        if rate and commodity then
            local room = HR.down(rate * HR.HOURS[3]) - mine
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
            -- AH-14: alone, a tenth less for each return, never back up; AH-07: the first ask is 115%.
            if streak == 0 then
                price, why = HR.down(usual * HR.RUNGS[1]), 'nobody else lists it: 115% of the usual price first'
            else
                price = HR.down(usual * (1 - HR.ALONE_STEP) ^ streak)
                if rec.ask and rec.ask < price then price = rec.ask end
                why = string.format('nobody else lists it; came back unsold %d time%s, so %d%% less', streak,
                    streak == 1 and '' or 's', math.floor((1 - (1 - HR.ALONE_STEP) ^ streak) * 100 + 0.5))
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
            -- AH-07: the asking ladder by returns in a row; no premium on a heavy deposit.
            local unitDeposit = HR.deposit(ctx, item, posted, 3, check, commodity) / posted
            local pct = HR.RUNGS[streak + 1]
            -- AH-07a (11-19, "do what you recommend": the auction house analysis): a slow item (under 24 sold a day)
            -- matches the cheapest at once; a listing over it is left sitting (6-8% gone per 1.5 h against 17%)
            local busy = (HR.perDay(ctx, item) or 0) >= HR.BUSY_PER_DAY
            if not busy then pct = nil end
            if pct and unitDeposit <= price * HR.HEAVY_DEPOSIT and code == 'match' then
                local target = math.min(ceiling, HR.down(usual * pct))
                if target > price and (not rate or ahead(target) + posted <= rate * HR.HOURS[3]) then
                    price, code = target, 'premium'
                    why = string.format('asking %d%% of the usual price first', math.floor(pct * 100 + 0.5))
                end
            end
            -- AH-08a (11-19, the analysis): a busy item may sit up to 8% over the cheapest; listings there went as fast
            if code == 'match' and busy and streak == 0 then               -- back unsold once: it matches
                local target = math.min(ceiling, HR.down(lowest * (1 + HR.BUSY_OVER)))
                if target > price then
                    price, code, why = target, 'busy', 'a busy item: up to 8% over the cheapest sells as fast'
                end
            end
            -- AH-08: a place further back only when the stock ahead clears in 8 h and pays 2% more.
            if code == 'match' and rate then
                local best = price
                for _, l in ipairs(levels) do
                    if l.price > best then
                        if l.price > ceiling or ahead(l.price) > rate * HR.QUEUE_HOURS then break end
                        best = l.price
                    end
                end
                if best * 100 >= lowest * (100 + HR.FRONT_PCT) then
                    price, code, why = best, 'queue', 'a place further back: the cheaper ones ahead sell within 8 hours'
                end
            end
            price = snapUnder(price, levels, floor)
            -- AH-26: the relist of a listing cancelled as stuck comes back at the highest price that clears in
            -- 8 h, never over the price that stuck it, never more than 15% under the chain's first price
            local rl = rec.relist
            if type(rl) == 'table' and rate then
                local c = HR.clearPrice(levels, rate, posted, rl.stuck or price)
                if c and c < price then
                    local chase = HR.up((rec.chainFirst or rl.stuck or c) * (1 - HR.STUCK_CHASE))
                    price, code = math.max(c, chase), 'relist'
                    why = string.format('relisted after a cancel: the highest price that sells within %d hours', HR.STUCK_CLEAR)
                end
            end
        end
        if price > ceiling then price = ceiling end
        local reset = lowest and ctx:houseReset(item)
        if reset then
            local base = reset.usual or usual
            local p = HR.down(math.min(base + (lowest - base) / 2, lowest * HR.RESET_UNDER))
            if p > price then
                price, code, why = p, 'reset', 'someone bought it up and relisted it higher: halfway down the jump, 15% under the cheapest'
            end
        end
    end
    if price < floor then price = floor end
    -- AH-19b (11-19: other players list single items in copper, 184 wands at 1s 27c): once the house has taken a single
    -- item with copper in its price (Game/House.lua, the houseQuirks fact) whole silver is over; until it has answered
    -- either way, the next single post is the test (out.copperTest); a refusal puts whole silver back
    local quirks = ctx:fact('houseQuirks', 'account') or {}
    local copperOk = quirks.copper
    if not commodity and copperOk ~= false then
        if copperOk == nil and price % 100 ~= 0 then out.copperTest = true end
    elseif not commodity then                                   -- AH-19, Q-AH-20
        local p = HR.silver(price)
        if p < floor then p = HR.silverUp(floor) end
        -- AH-19a (11-19, Ashgrove's 21 Lesser Magic Wands back unsold: the cheapest other listing 1s 27c, the floor 1s 16c
        -- (the vendor's 1s 10c after the cut), so whole silver gave 2s, over the 1s 69c ceiling and every listing): when
        -- rounding up to whole silver goes over the ceiling, or over the cheapest other listing it meant to match, it
        -- is not listed (the house's "no": a vendor, or the enchanter, takes it)
        if p > price and ((ceiling and p > ceiling) or (lowest and price <= lowest and p > lowest)) then
            local over = (ceiling and p > ceiling) and ('its ceiling (' .. money(ceiling) .. ')')
                or ('the cheapest other listing (' .. money(lowest) .. ')')
            return hold('no_silver_price', string.format('a single item lists in whole silver only: %s is under its floor (%s), %s is over %s',
                money(HR.silver(price)), money(floor), money(p), over))
        end
        price = p
    end
    local ask = price * posted
    -- AH-12: give up after 3 unsold returns in a row, or once the deposits lost reach a quarter of the ask.
    local lost = rec.lost or 0
    if streak >= HR.GIVE_UP or (lost > 0 and lost >= ask * HR.LOST_SHARE) then
        return hold('gave_up', streak >= HR.GIVE_UP and string.format('came back unsold %d times running', streak)
            or string.format('the deposits lost on it (%s) reach a quarter of what it asks', money(lost)))
    end
    -- AH-13: while the 1s minimum deposit is what a listing pays, what came back unsold waits.
    if streak > 0 and HR.floorBinds(ctx, item, posted, commodity, ask) then
        return hold('deposit_floor', 'came back unsold, and listing it again pays the 1s minimum deposit: it waits for the minimum to drop')
    end
    local deposit = HR.deposit(ctx, item, posted, 3, check, commodity)
    local net = HR.down(ask * keep)
    local risk = math.floor(deposit * (1 - HR.SELL_CHANCE) + 0.5)
    local expected = net - risk
    out.deposit, out.floor, out.ceiling = deposit, floor, ceiling
    if expected <= 0 then return hold('no_surplus', 'the deposit would eat the sale') end
    if risk > net * HR.DEPOSIT_SHARE then                      -- AH-10
        return hold('deposit', string.format('the deposit (%s) would eat the profit', money(deposit)))
    end
    local minListing = ctx:setting('minListing', HR.MIN_LISTING)
    if expected < minListing then                              -- AH-02
        return hold('under_minimum', string.format('it nets %s, under the %s a listing must make', money(expected), money(minListing)))
    end
    out.action, out.unit, out.count, out.net, out.code, out.why = 'post', price, posted, expected, code, why
    if ilvl then
        local bid = HR.silver(HR.down(price * HR.GEAR_BID))
        if bid < price then out.bid = bid end
    end
    return out
end

-- Holds that wait for a better day: the house has no word against it, so the usual price stands
-- and BANK-07 (Rules/Bank.lua) banks it for the next check. Every other hold is the house's "no"
-- (NS.Sell.houseSays): a vendor that pays takes it (SELL-06, AH-12 after 3 returns, AH-13 while the
-- 1s minimum deposit binds), else it waits in the bank like anything unsold.
HR.WAITS = {below_floor = true, enough_listed = true}

-- The fate's worth (BUILD-C): the net after the cut x 0.9. Ties go to the house (Planner.FATES), so
-- a copper less makes a vendor paying exactly 90% win, as SELL-05 says.
function HR.sellValue(net) return math.max(0, HR.up((net or 0) * HR.VENDOR_WINS) - 1) end

-- AH-12 on the record alone (no check at hand): given up.
function HR.gaveUp(ctx, item, n)
    local rec = ctx:houseRecord(item)
    if (rec.streak or 0) >= HR.GIVE_UP then return true end
    if (rec.refused or 0) >= HR.REFUSED_GIVE_UP then return true end           -- AH-21a
    if (rec.underFloor or 0) >= HR.UNDER_FLOOR_GIVE_UP then return true end    -- AH-12a
    local ask = (rec.ask or ctx:usual(item) or 0) * (n or 1)
    return (rec.lost or 0) > 0 and ask > 0 and rec.lost >= ask * HR.LOST_SHARE
end

-- What one listing of the item would make, for any area that asks (the tooltip's "sells for").
function Ctx:houseQuote(item, count)
    local check = self:houseCheck(item, HR.LIVE)
    if not check then return nil end
    return HR.quote(self, item, count or 1, check)
end

-- DATA-05: a held item is worth what its best way out pays: a vendor's price when the selling
-- rules would vendor it (SELL-05), else the house's net.
function Ctx:heldWorth(item, count)
    count = count or 1
    local vendor = self:vendorPrice(item) * count
    local house
    local q = self:houseQuote(item, count)
    if q then
        if q.action == 'post' then house = q.net * count / q.count end
    else
        local w = self:worth(item)
        if w > 0 then house = HR.down(w * count * (1 - HR.CUT)) end
    end
    if not house or vendor >= house * HR.VENDOR_WINS then return vendor end
    return math.floor(house)
end

---------------------------------------------------------------------------------------------------
-- Stuck listings (AH-26, AH-15). A listing sells once buyers have bought everything priced under it.
-- With more cheaper stock ahead than sells in the time it has left, it comes back unsold, its deposit
-- lost either way (Q-AH-03). Cancelled, it comes back by mail and is relisted at the highest price that
-- still clears in 8 h. Game/House.lua reads our own auctions, searches each one live before any cancel,
-- and cancels only inside his press (Q-SEC-01); this decides, on the house's own check.

-- The highest price at or under `upTo` whose cheaper stock (others', `levels` cheapest first) and these
-- `qty` sell within 8 h at `rate` units an hour; else the cheapest at or under it. Within 2% of the
-- cheapest it matches the cheapest (AH-08). Returns the price and whether it clears in time, or nil.
function HR.clearPrice(levels, rate, qty, upTo)
    if not rate or rate <= 0 or not upTo then return nil end
    local target, first
    for _, l in ipairs(levels) do
        if l.price <= upTo then
            first = first or l.price
            local front = 0
            for _, x in ipairs(levels) do if x.price < l.price then front = front + x.qty end end
            if front + qty <= rate * HR.STUCK_CLEAR and (not target or l.price > target) then target = l.price end
        end
    end
    local clears = target ~= nil
    if not target then target = first end
    if target and first and target * 100 < first * (100 + HR.FRONT_PCT) then target = first end
    return target, clears
end

-- AH-26: never under the floor (AH-06), never more than 15% under the price the chain of cancels
-- started from (this listing's own, for a first cancel).
function HR.relistFloor(ctx, item, unit, levels)
    local keep = 1 - HR.CUT
    local usual = ctx:usual(item) or fifthUnit(levels or {})
    local floor = HR.up(ctx:vendorPrice(item) / keep)
    if usual then floor = math.max(floor, HR.up(usual * HR.FLOOR_OF_USUAL)) end
    local rec = ctx:houseRecord(item)
    local first = rec.chainFirst or unit
    if first then floor = math.max(floor, HR.up(first * (1 - HR.STUCK_CHASE))) end
    return floor
end

-- One of our listings, l = {item, qty, unit (what we asked a unit), age (hours since posted, nil when
-- the addon did not post it), left (hours left), deposit}, on the house's check (nil: none fresh).
-- {action = 'cancel', target, ahead, floor, clears, why} or {action = 'run', code, why}. The codes before
-- 'unchecked' need no search.
function HR.stuck(ctx, l, check)
    local out = {action = 'run', item = l.item}
    local function run(code, why) out.code, out.why = code, why; return out end
    local item = l.item
    if not l.age then return run('unknown', 'not posted by the addon: left to run') end
    if l.age < HR.STUCK_GRACE then return run('young', 'under 6 hours old') end
    local rec = ctx:houseRecord(item)
    if rec.cancelAt and ctx.now - rec.cancelAt < HR.STUCK_AGAIN * 3600 then
        return run('again', 'cancelled once in the last 24 hours')
    end
    if (rec.cancels or 0) >= HR.STUCK_CANCELS then return run('chased', 'cancelled twice in a row already') end
    if ctx:houseReset(item) then return run('reset', 'someone bought it up and relisted it higher: it settles first') end
    if not ctx:info(item) then return run('unloaded', 'not loaded yet') end
    local rate = HR.rate(ctx, item)
    if not rate then return run('unknown', 'how fast it sells is not known') end
    local unit, qty = l.unit, math.max(1, l.qty or 1)
    if not unit or unit <= 0 then return run('unknown', 'its price is not known') end
    local worth = unit * qty
    local deposit = l.deposit or HR.deposit(ctx, item, qty, 3, nil, HR.commodity(ctx, item, check))
    if deposit > worth * HR.STUCK_DEPOSIT then
        return run('deposit', string.format('its deposit (%s) is over %d%% of its worth: it runs its time', money(deposit),
            math.floor(HR.STUCK_DEPOSIT * 100 + 0.5)))
    end
    if not check then return run('unchecked', 'not checked at the house yet') end
    local levels = {}
    for _, x in ipairs(check.levels or {}) do
        if x.price and x.price > 0 and (x.qty or 0) > 0 then levels[#levels + 1] = {price = x.price, qty = x.qty} end
    end
    table.sort(levels, function(a, b) return a.price < b.price end)
    local ahead = 0
    for _, x in ipairs(levels) do if x.price < unit then ahead = ahead + x.qty end end
    out.ahead = ahead
    local margin = deposit > worth * HR.STUCK_DEAR and HR.STUCK_MARGIN_DEAR or HR.STUCK_MARGIN
    local left = math.max(0, l.left or 0)
    if ahead + qty <= rate * left * margin then return run('sells', 'it sells in the time it has left') end
    local target, clears = HR.clearPrice(levels, rate, qty, unit)
    if not target or not (target < unit or (target == unit and clears)) then
        return run('nohelp', 'nothing cheaper sells within 8 hours: a relist would only pay the deposit again')
    end
    local floor = HR.relistFloor(ctx, item, unit, levels)
    if target < floor then return run('floor', string.format('it would go under its floor (%s)', money(floor))) end
    out.action, out.code, out.target, out.floor, out.clears = 'cancel', 'stuck', target, floor, clears
    out.why = string.format('stuck behind %d cheaper with %s left: relisted at %s, which sells within %d hours',
        ahead, left >= 1 and (math.floor(left + 0.5) .. ' h') or 'under an hour', money(target), HR.STUCK_CLEAR)
    return out
end

---------------------------------------------------------------------------------------------------
-- Buying (AH-43..55).

-- AH-43a (11-18, asked: "Normal price"): the price a need's 15% sits on: the feed's normal price (its 2-week
-- middle, as crates use, CRATE-06), never under the usual (DATA-03: the week's cheap end, which refused
-- Silverleaf at 17c and Empty Vials at 7c by a copper). Nil with no usual price.
function HR.buyBase(ctx, item)
    local usual = ctx:usual(item)
    if not usual then return nil end
    local p = ctx:price(item)
    local normal = p and tonumber(p.normal)
    if normal and normal > usual then return normal end
    return usual
end

-- The most a need pays a unit: 15% over its normal price (AH-43, AH-43a), a recipe twice the usual
-- (AH-45). Nil with no usual price: a need is never bought on a guess.
function HR.buyLimit(ctx, item, part)
    local usual = ctx:usual(item)
    if not usual then return nil end
    local info = ctx:info(item)
    if info and info.class == K.CLASS.recipe then return HR.down(usual * HR.RECIPE_OVER) end
    return HR.down(HR.buyBase(ctx, item) * HR.NEED_OVER) + (part and HR.PART_OVER or 0)      -- AH-43b
end

-- Units the house showed at or under the limit, up to n, and their cost. A quote the house gave
-- over the limit stands for the check (Q-AH-30: what a search shows cannot always be had).
function HR.within(check, limit, n)
    if not (check and limit) then return 0, 0 end
    if check.quoted and check.quoted.unit and check.quoted.unit > limit then return 0, 0 end
    local units, cost = 0, 0
    for _, l in ipairs(check.levels or {}) do
        if units >= n or not l.price or l.price > limit then break end
        local take = math.min(l.qty or 0, n - units)
        units = units + take
        cost = cost + take * l.price
    end
    return units, cost
end

-- Whether the house may supply this item at all: never bind on pickup or a quest item.
function HR.buyable(ctx, item)
    local info = ctx:info(item)
    if not info then return false end
    if info.bind == 1 or info.bind == 4 or info.class == K.CLASS.quest then return false end
    return true
end

-- The house's offer for n of an item, or nil.
function HR.buyOffer(ctx, item, n, part)
    if not HR.buyable(ctx, item) then return nil end
    if ctx:housePassed('buy', item) then return nil end                    -- AH-51: passed this visit
    if ctx:houseReset(item) then return nil end                              -- AH-18: a reset, nothing bought
    local limit = HR.buyLimit(ctx, item, part)                                 -- AH-43b: a craft's part
    if not limit then return nil end
    local check, age = ctx:houseCheck(item, HR.DAY)
    if check then
        local units, cost = HR.within(check, limit, n)
        if age <= HR.LIVE then
            if units <= 0 then return nil end                               -- AH-29: none at its price
            return {kind = 'house', item = item, count = units, cost = cost,
                why = string.format('the house has %d at or under %s each', units, money(limit))}
        end
        if units <= 0 then return nil end                                   -- AH-54: no trip back for a day
    end
    -- CITY-21: on the usual price, only for what really sells there (DATA-04).
    if ctx:worth(item) <= 0 then return nil end
    local usual = ctx:usual(item)
    return {kind = 'house', item = item, count = n, cost = usual * n, guess = true,     -- CITY-21: a guessed price
        why = string.format('the house usually has it at %s each', money(usual))}
end

---------------------------------------------------------------------------------------------------
-- The rules.

-- AH-01: each character sells its own things at the house. Also AH-02..14, AH-16, AH-19 (HR.quote),
-- AH-25 (a pass this visit) and CITY-20: a sale is offered only on the house's own check within the
-- hour. Everything else is decided once, by the selling and bank rules on the same quote: no check
-- or a wait (BANK-07, Rules/Bank.lua: the bank, checked there next visit), the house's "no"
-- (Rules/Sell.lua, NS.Sell.houseSays: a vendor that pays, else the bank).
NS.Rules.add{id = 'AH-01', title = 'Sold at the house',
    fate = function(ctx, stack)
        if not HR.sellable(ctx, stack) then return end
        local item = stack.item
        if ctx:housePassed('sell', item) then return end
        local check, age = ctx:houseCheck(item, HR.LIVE)
        if not check then return end
        -- BANK-08 (11-11: "if something comes up we can actually post to the auction THEN you have me go
        -- and get the item"): a bank stack the house said yes to within the hour comes out for it (the
        -- bank-take, Core/Errands.lua) and is posted on the next house visit. One that already went out of
        -- the bank, to the house and back for nothing comes out again only on a yes the house still reuses
        -- without a new search (AH-30): never a bank-house-bank loop. BANK-09: otherwise the bank's
        -- stacks follow the bags' rules, here and in Rules/Sell.lua.
        if stack.place == 'bank' and ctx:houseRecord(item).bankTrip and age > HR.REUSE then return end
        -- grey, white gear and stacks under the junk limit are the vendor's, whatever the house pays
        -- (SELL-01, SELL-02, SELL-07: Rules/Sell.lua decides those)
        local S = NS.Sell
        if S and S.vendorReason then
            local why = S.vendorReason(ctx, stack)
            if why == 'SELL-01' or why == 'SELL-02' or why == 'SELL-07' then return end
        end
        local q = HR.quote(ctx, item, stack.count, check)
        if q.action ~= 'post' then return end
        -- valued on what it lists now; the rest of a stack sized to what sells (AH-09) is listed
        -- later on the same check
        local net = HR.down(q.net * stack.count / q.count)
        -- MONEY-20c: the listing's deposit rides along, so the trip waits while the purse cannot pay it
        ctx:offer{fate = 'sell', value = HR.sellValue(net), why = q.why, deposit = q.deposit}
    end,
}

-- AH-43: a need pays at most 15% over the usual price. Also AH-45 (recipes), AH-47 (each character
-- buys its own: a want is per character), AH-51, AH-54, AH-55 (no house offer, so the next source
-- takes it), CITY-21 (a buy on the last scan's price), DATA-04 (only on a reliable worth).
-- AH-46 (a craft's parts whole or not at all) is the craft area's, step D.
NS.Rules.add{id = 'AH-43', title = 'Bought at the house',
    source = function(ctx, want)
        -- The gear rules' own wants (a piece to wear, a spare for another character) carry their own house
        -- source (Rules/Gear.lua G.houseOffer, GEAR-22): never this one. Materials for gear are bought here.
        if want.noBuy then return end
        local r = tostring(want.rule or '')
        if r:find('^GEAR') or r:find('^MAIL%-09') or r:find('^BANK%-21') then return end
        if r == 'FIGHT-03' or r == 'FIGHT-04' then return end            -- FIGHT-03b: bandages and potions, never here
        if want.noHouse then return end                                  -- FIGHT-04c: the alchemist's herbs, never here
        for _, item in ipairs(want.items) do
            local o = HR.buyOffer(ctx, item, want.unmet, want.rule == 'PROF-01')    -- AH-43b: a craft's part
            if o then ctx:offer(o) end
        end
    end,
}
