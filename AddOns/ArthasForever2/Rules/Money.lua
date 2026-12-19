-- Money: making money, easiest first (MONEY-15): flips at the house, then crafting to sell (RULES.md
-- MONEY-03, MONEY-08..14, AH-58..62, PROF-41..43). Pure: facts through ctx, never the game. Farming is
-- Rules/Farm.lua's.
--   * The money ball (MONEY-03): all gold not needed today works here. Flips and crafts to sell are wants
--     of the `money` tier, so the planner spends on them after ready-to-fight and the training due (whose
--     gold, savings due within 2 levels included, the planner holds first: MONEY-02, MONEY-09) and before
--     gear (MONEY-08: flips come before gear when gold is short; gear may wait a city visit).
--   * A flip (AH-58..61) is bought only on the house's own check within the hour, or from a vendor seen,
--     and only an item the data shows sells fast (MONEY-10), at a dip and not a new price (AH-58), with
--     10 scans in 48 h and 3 sellers behind its price (AH-59a/b), making the minimum trade (AH-60), never more
--     than sells in 2 days (MONEY-12) and never over a fifth of the ball in one item (MONEY-11). Whoever
--     is playing flips (MONEY-14).
--   * Flip stock is for sale only (AH-62): never mailed away, and kept off every plan's materials.
--   * Craft to sell (PROF-41..43): the account's ten best recipes for gold now and the five best not yet
--     learned, each at three amounts of work; one he picks becomes the maker's wants and craft row.
--
-- A flip's want is keyed "flip:<item>": no held stack is claimed by it and no other area's source answers
-- it (the house's need limit, gathering); its own source names the real item, so the row reads "Buy 20
-- Linen Cloth" and the house's checks and buys use the item itself.
local _, NS = ...
local U, K = NS.U, NS.Know
local E = {}
NS.Earn = E

-- The facts this area keeps (Game/Farm.lua writes them).
NS.Store.KINDS.flipStock = 'character'    -- flip stock bought (AH-62): {[item key] = {count, unit, at}}
NS.Store.KINDS.moneyPick = 'character'    -- a craft to sell he picked for this maker (PROF-41):
    -- {item, spell, prof, level (1 buy all, 2 make parts, 3 also gather), count, made, at}

-- Numbers. "Ours" are adjustable (RULES.md).
E.KEY = 'flip:'
E.FLIP_MAX = 0.70            -- a flip buys at most at 70% of the usual price (the desktop's dip line, ours)
E.NEW_PRICE = 0.85           -- AH-58: the last day at least 85% of normal (ours)
E.CONTRIBUTORS = 2           -- AH-59
E.SELLERS = 3                -- AH-59
E.MIN_TRADE = 100            -- AH-60: 1s
E.MIN_SHARE = 0.002          -- AH-60: or 0.2% of spare gold (ours)
E.VENDOR_FLIP = 0.60         -- AH-61: a vendor item under 60% of the house's usual net (ours)
E.VENDOR_DAY_SHARE = 0.10    -- AH-61: at most a tenth of a day's sales (ours)
E.SCANS = 10                 -- AH-59a: a resale or a craft to sell may rest on one scanner's 10+ scans in 48 h (ours)
E.SALES_MIN = 10             -- AH-59c: sales his scans confirmed in 7 days before gold is spent to resell (ours)
E.SALES_DAYS = 3             -- AH-59c: on at least 3 days (a few sightings on one day may be cancels) (ours)
E.CRAFT_MARGIN = 1.30        -- PROF-43a: a craft to sell clears its parts by 30% after the cut (the 11-19 analysis)
E.SHARE = 0.20               -- MONEY-11: no item over a fifth of the ball (the old code's 20%, ours)
E.DAYS = 2                   -- MONEY-12: never more than sells in a couple of days
E.FAST_DAYS = 1              -- MONEY-10: fast = what is listed sells within a day (FARM-07's "fast", ours)
E.MAX_UNITS = 200            -- never more than 200 of anything (the desktop's, ours)
-- What may be flipped (ours): trade goods only. Supplies, ammo, reagents and gear are what the fight,
-- class and gear rules take, and flip stock is for sale only (AH-62).
E.FLIP_CLASSES = {[K.CLASS.trade] = true}
E.LIVE = 60 * 60             -- AH-30, CITY-20: the house's own check counts for an hour
E.FADE_FROM, E.FADE_TO = 14, 45   -- AH-06: the cost floor fades to the vendor's after 14 to 45 days held
E.TOP, E.LEARN = 10, 5       -- PROF-41
E.MIN_CRAFT = 100            -- PROF-43: a profit craft makes at least 1s a craft
E.BATCH_SHARE = 0.2          -- PROF-43: a batch is a fifth of a day's sales
E.BATCH_MAX = 20             -- PROF-43: at most 20
E.LEVELS = {'Buy all', 'Make parts', 'Also gather'}

local function HR() return NS.HouseRules end
local function P() return NS.Prof end
local function money(c) return U.money(c) end
local function key(item) return tostring(item) end

function E.flipKey(item) return E.KEY .. tostring(item) end
function E.isFlip(want) return want ~= nil and want.flip ~= nil end

---------------------------------------------------------------------------------------------------
-- Gold: the purse less the floor, and the ball (MONEY-03).

function E.spare(ctx)
    local M = NS.Money
    return M and M.spare and M.spare(ctx) or ctx:money()
end

-- What the money tier may still spend now: the planner's own budget while it sources, else the spare.
function E.budget(ctx)
    local b = ctx.out and ctx.out.budget and ctx.out.budget(ctx.char, 'money')
    if b ~= nil then return math.max(0, b) end
    return math.max(0, E.spare(ctx))
end

-- MONEY-03: the ball is all the gold the money tier finds: what is left after ready-to-fight and the
-- training due (savings due within 2 levels held as gold, MONEY-09). Taken once a plan, at the first
-- flip it sources, before any of it is spent.
local balls = setmetatable({}, {__mode = 'k'})
function E.ball(ctx)
    local holder = ctx.out or ctx
    local t = balls[holder]
    if not t then t = {}; balls[holder] = t end
    if t[ctx.char] == nil then t[ctx.char] = E.budget(ctx) end
    return t[ctx.char]
end

-- The ball of a built plan, for the tab: what was left at the money tier, before its spending.
function E.ballOf(plan, char)
    if plan and plan.moneyBall and plan.moneyBall[char] then return plan.moneyBall[char] end      -- MONEY-29a
    if not (plan and plan.budget and plan.budget[char]) then return nil end
    local spent = 0
    local R = NS.Planner.TIER_RANK
    for _, w in ipairs(plan.wants or {}) do
        if w.char == char and R[w.tier] >= R.money then
            for _, s in ipairs(w.sources or {}) do
                if not s.waiting and s.kind ~= 'mail' then spent = spent + (s.cost or 0) end
            end
        end
    end
    return math.max(0, plan.budget[char] - (plan.floor and plan.floor[char] or 0) + spent)
end

---------------------------------------------------------------------------------------------------
-- The gates every flip passes.

-- AH-59: a price may spend gold only with 2 contributors' scans and 3 sellers behind it. The full scan
-- names no owners and the feed carries that as 0 sellers: the listings stand in then (the old addon,
-- 11-09: every price read "0 sellers").
function E.trusted(ctx, item)
    local p = ctx:price(item)
    if not p then return false, 'no price from the scans' end
    if (p.c or 1) < E.CONTRIBUTORS then return false, 'one scan contributor' end
    local s = p.s or p.sellers
    if not s or s <= 0 then s = p.listings end
    if not s or s < E.SELLERS then return false, string.format('%d seller%s', s or 0, s == 1 and '' or 's') end
    return true
end

-- AH-59a (11-19, the auction house analysis, "do what you recommend"): a vendor resale or a craft to sell spends on a
-- price one scanner backs with 10+ scans in 48 h and 3+ listings; a dip flip keeps AH-59's two contributors (he scans
-- alone most days, so AH-59 shut both lanes).
function E.scanned(ctx, item)
    local p = ctx:price(item)
    if not p then return false, 'no price from the scans' end
    if (p.c or 1) >= E.CONTRIBUTORS then return E.trusted(ctx, item) end
    if (p.scans or 0) < E.SCANS then return false, string.format('%d scans behind its price', p.scans or 0) end
    local s = p.s or p.sellers
    if not s or s <= 0 then s = p.listings end
    if not s or s < E.SELLERS then return false, string.format('%d seller%s', s or 0, s == 1 and '' or 's') end
    return true
end

-- AH-59c (11-19: six white vendor weapons bought on listings that never sell: "that should be collected from our own data
-- with a higher value of probability"): gold is spent to resell only on sales his own scans confirmed (the desktop app's
-- store.sales_summary: an auction gone between two close scans that could not have expired, was not relisted cheaper
-- and was not dearer than one that stayed): 10 in 7 days on 3 days. Answers true and the median price they sold at.
function E.confirmed(ctx, item)
    local p = ctx:price(item)
    if not p then return false, 'no price from the scans' end
    local n, d = tonumber(p.sales7), tonumber(p.soldDays) or 0
    if not n then return false, 'no sales confirmed by your scans yet' end
    if n < E.SALES_MIN then return false, string.format('%d sale%s confirmed in 7 days', n, n == 1 and '' or 's') end
    if d < E.SALES_DAYS then return false, string.format('sales seen on %d day%s only', d, d == 1 and '' or 's') end
    return true, tonumber(p.soldP)
end
-- AH-59c: units a day his scans confirmed sold, or nil.
function E.soldPerDay(ctx, item)
    local p = ctx:price(item)
    local v = p and tonumber(p.soldDay)
    return v and v / 100 or nil
end

-- MONEY-10: the data shows it sells fast: at least once a day (DATA-04), and what is listed sells within
-- a day.
function E.fast(ctx, item)
    local per = HR().perDay(ctx, item)
    if not per or per < 1 then return false, 'sells under once a day' end
    local p = ctx:price(item) or {}
    local listed = p.qty or p.listings or 0
    if listed > per * E.FAST_DAYS then
        return false, string.format('%d listed, %d sell a day', listed, math.floor(per))
    end
    return true, per
end

-- AH-58: a dip, not a new price: the last day at least 85% of normal. Unknown is no dip (never a buy on
-- a doubt).
function E.newPrice(ctx, item)
    local p = ctx:price(item) or {}
    if not (p.normal and p.normal > 0 and p.lastday and p.lastday > 0) then return true, 'no normal price yet' end
    if p.lastday < p.normal * E.NEW_PRICE then
        return true, string.format('a new price: the last day sits at %d%% of normal', math.floor(p.lastday / p.normal * 100 + 0.5))
    end
    return false
end

-- AH-58, AH-18: no flip buys during a reset: a houseReset fact (Game/Scan.lua finds them; read through
-- ctx:houseReset), or a check carrying `reset` (the time it ends, or {ends}).
function E.reset(ctx, item)
    local function live(r)
        if type(r) == 'table' then r = r.ends or r.till end
        return type(r) == 'number' and r > (ctx.now or 0)
    end
    local c = ctx:houseCheck(item)
    if c and live(c.reset) then return true end
    return ctx:houseReset(item) ~= nil              -- the scan's mark, 6 h from its sighting (Rules/House.lua)
end

-- Items a plan of the account may take (AH-62: flip stock is never a plan's material): what a
-- profession's leveler still levels with (MAIL-11's homes) and this character's own crafts' parts.
local plansMemo = setmetatable({}, {__mode = 'k'})
function E.planMaterials(ctx)
    local m = plansMemo[ctx.view]
    if not m then m = {}; plansMemo[ctx.view] = m end
    local hit = m[ctx.char]
    if hit then return hit end
    local out = {}
    local Pr = P()
    if Pr and Pr.materialHomes then
        for item in pairs(Pr.materialHomes(ctx) or {}) do out[tostring(item)] = true end
    end
    if Pr and Pr.plan then
        local ok, plan = NS.Planner.pcall(Pr.plan, ctx)
        for _, c in ipairs(ok and plan and plan.crafts or {}) do
            for _, p in ipairs(c.parts or {}) do out[tostring(p.item)] = true end
        end
    end
    m[ctx.char] = out
    return out
end

-- The gates of any flip of an item, or false and why.
function E.gate(ctx, item)
    local info = ctx:info(item)
    if not info then return false, 'not loaded' end                           -- Q-ITEM-02
    if not E.FLIP_CLASSES[info.class or -1] then return false, 'not a trade good' end
    if not HR().buyable(ctx, item) then return false, 'bound or a quest item' end
    if ctx:held(item) > 0 then return false, 'you hold some already' end      -- AH-62: never bought twice
    if E.planMaterials(ctx)[key(item)] then return false, 'your plans use it' end
    if ctx:housePassed('buy', item) then return false, 'passed this visit' end -- AH-51, a click on the tab
    -- AH-59b (11-19: "its just me and my partner playing the game so scans from 2 different people really don't make
    -- sense"): a dip flip too may rest on one scanner's 10+ scans in 48 h
    local ok, why = E.scanned(ctx, item)
    if not ok then return false, why end
    ok, why = E.confirmed(ctx, item)                                          -- AH-59c
    if not ok then return false, why end
    ok, why = E.fast(ctx, item)
    if not ok then return false, why end
    local np, npWhy = E.newPrice(ctx, item)
    if np then return false, npWhy end
    if E.reset(ctx, item) then return false, 'the house was bought out: it settles first' end
    if not ctx:usual(item) or ctx:worth(item) <= 0 then return false, 'no reliable price' end
    return true
end

-- What one unit nets when it sells again at the usual price: the cut, and the deposit at risk (half of
-- it comes back with a sale, AH-10).
function E.resale(ctx, item, n, check)
    local usual = ctx:usual(item)
    if not usual then return nil end
    local H = HR()
    n = math.max(1, n or 1)
    local commodity = H.commodity(ctx, item, check)
    local deposit = H.deposit(ctx, item, n, 3, nil, commodity)
    return H.down(usual * (1 - H.CUT)) - deposit * H.SELL_CHANCE / n
end

-- AH-60: the minimum trade: 1s, or 0.2% of spare gold.
function E.minTrade(ctx)
    return math.max(E.MIN_TRADE, math.floor(math.max(0, E.spare(ctx)) * E.MIN_SHARE))
end

---------------------------------------------------------------------------------------------------
-- Flips at the house (AH-58, AH-59, AH-60, MONEY-10, MONEY-12).

-- The house's checks of this market within the hour. The check facts are many; only those within the
-- hour are read through the view (a replay of the plan then holds exactly those).
function E.liveItems(ctx)
    local m = ctx:market()
    local raw = m and ctx.view and ctx.view.store and ctx.view.store.db.facts.houseCheck
    if not raw then return {} end
    local prefix = m .. '|'
    local out = {}
    for k, r in pairs(raw) do
        local v = type(r) == 'table' and r.v
        if type(k) == 'string' and k:sub(1, #prefix) == prefix and type(v) == 'table' and v.at and (ctx.now or 0) - v.at <= E.LIVE then
            out[#out + 1] = k:sub(#prefix + 1)
        end
    end
    table.sort(out)
    return out
end

-- A flip of an item on its check: {item, count, units = {{price, qty}}, limit, usual, resale, perDay, why}
-- or nil and why.
function E.houseFlip(ctx, item, check)
    local ok, why = E.gate(ctx, item)
    if not ok then return nil, why end
    check = check or ctx:houseCheck(item, E.LIVE)
    if not check then return nil, 'not checked at the house within the hour' end
    local usual = ctx:usual(item)
    local H = HR()
    local limit = H.down(usual * E.FLIP_MAX)
    -- Q-AH-30: a price the house quoted over the limit stands for the check
    if check.quoted and check.quoted.unit and check.quoted.unit > limit then return nil, 'the house quoted more than a flip pays' end
    local perDay = H.perDay(ctx, item) or 0
    -- MONEY-12: never more than sells in a couple of days, ours already listed counted
    local room = math.min(E.MAX_UNITS, math.floor(perDay * E.DAYS) - (check.mine or 0))
    if room <= 0 then return nil, 'yours listed already cover two days of sales' end
    local levels = {}
    for _, l in ipairs(check.levels or {}) do
        if l.price and l.price > 0 and (l.qty or 0) > 0 then levels[#levels + 1] = {price = l.price, qty = l.qty} end
    end
    table.sort(levels, function(a, b) return a.price < b.price end)
    local resale = E.resale(ctx, item, room, check)
    local units, n = {}, 0
    for _, l in ipairs(levels) do
        if l.price > limit or n >= room or resale - l.price <= 0 then break end
        local take = math.min(l.qty, room - n)
        units[#units + 1] = {price = l.price, qty = take}
        n = n + take
    end
    if n <= 0 then return nil, string.format('nothing listed at %s or less', money(limit)) end
    return {item = item, count = n, units = units, limit = limit, usual = usual, resale = resale, perDay = perDay,
        why = string.format('%d at %s or less, usually %s: resold at the house', n, money(units[#units].price), money(usual))}
end

-- Every flip at the house now, the most profit first.
function E.houseFlips(ctx)
    local out = {}
    for _, item in ipairs(E.liveItems(ctx)) do
        local f = E.houseFlip(ctx, item)
        if f then
            local profit = 0
            for _, u in ipairs(f.units) do profit = profit + u.qty * (f.resale - u.price) end
            f.profit = profit
            out[#out + 1] = f
        end
    end
    table.sort(out, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.item < b.item
    end)
    return out
end

-- The offer for a flip want: its units cheapest first, as far as the gold reaches and a fifth of the
-- ball (MONEY-11), making the minimum trade (AH-60).
function E.offerFor(ctx, w, kind, extra)
    local budget = E.budget(ctx)
    local ball = E.ball(ctx)
    local spent = 0
    for _, s in ipairs(w.sources or {}) do spent = spent + (s.cost or 0) end
    local cap = math.min(budget, math.floor(ball * E.SHARE) - spent)
    if cap <= 0 then return nil end
    local skip = w.count - w.unmet                        -- units an earlier source of this want took
    local n, cost, profit, top = 0, 0, 0, 0
    for _, u in ipairs(w.units or {}) do
        local q = u.qty
        local s = math.min(skip, q)
        q, skip = q - s, skip - s
        local take = math.min(q, w.unmet - n, math.floor((cap - cost) / math.max(1, u.price)))
        if take > 0 then
            n, cost = n + take, cost + take * u.price
            profit = profit + take * (w.resale - u.price)
            top = u.price
        end
        if n >= w.unmet or cost >= cap then break end
    end
    if n <= 0 then return nil end
    if profit < E.minTrade(ctx) then return nil end      -- AH-60
    local o = {kind = kind, item = w.flip, count = n, cost = cost,
        why = string.format('A flip: %d at up to %s each, usually %s; about %s profit', n, money(top), money(w.usual or 0), money(profit))}
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
end

-- AH-58 (with AH-59, AH-60, MONEY-08, MONEY-10, MONEY-11, MONEY-12, MONEY-14): flips at the house, for
-- the character being played, on the house's own check. The house buys them at the flip's limit
-- (NS.Earn.buyLimit below), never the 15% a need may pay.
NS.Rules.add{id = 'AH-58', title = 'A flip at the house',
    wants = function(ctx)
        if not ctx.current then return end                                   -- MONEY-14: whoever is playing
        for i, f in ipairs(E.houseFlips(ctx)) do
            ctx:want{item = E.flipKey(f.item), count = f.count, tier = 'money', order = i, where = 'any', mail = false,
                flip = f.item, flipKind = 'house', limit = f.limit, units = f.units, resale = f.resale, usual = f.usual,
                ahead = true, why = 'To resell: ' .. f.why}
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'AH-58' or (w.unmet or 0) <= 0 then return end
        local o = E.offerFor(ctx, w, 'house')
        if o then ctx:offer(o) end
    end}

---------------------------------------------------------------------------------------------------
-- Flips from a vendor (AH-61): a vendor item that costs under 60% of the house's usual net; at most a tenth of a day's
-- sales and one stack a press. AH-61a (11-19, the auction house analysis, "do what you recommend"): every vendor he met or
-- another player shared (their read prices, never the game files' guesses), limited stock too (the Darkmoon Faire's
-- Lhara and Professor Thaddeus Paleo, patterns), any kind of item the house takes, valued on the lower of the usual and
-- the last day; its own gate (AH-59a, no dip test: the buy price is the vendor's).
function E.vendorGate(ctx, item)
    local info = ctx:info(item)
    if not info then return false, 'not loaded' end
    -- AH-61b (11-19, Ashgrove sent to buy six white weapons from Dolman Steelfury on listings that never sell: "why are you
    -- doing sketchy untrustworthy things?"): no weapon or armor (its listings come and go unsold), and nothing whose last
    -- day sits under 85% of its normal price (AH-58's new price), until the feed carries sales the scans confirmed
    if info.class == 2 or info.class == 4 then return false, 'gear: no proof it sells at the house' end
    local np, npWhy = E.newPrice(ctx, item)
    if np then return false, npWhy end
    if not HR().buyable(ctx, item) then return false, 'bound or a quest item' end
    if ctx:held(item) > 0 then return false, 'you hold some already' end      -- AH-62: never bought twice
    if E.planMaterials(ctx)[key(item)] then return false, 'your plans use it' end
    if ctx:housePassed('buy', item) then return false, 'passed this visit' end
    local ok, why = E.scanned(ctx, item)                                      -- AH-59a
    if not ok then return false, why end
    ok, why = E.confirmed(ctx, item)                                          -- AH-59c
    if not ok then return false, why end
    local per = E.soldPerDay(ctx, item) or HR().perDay(ctx, item)
    if not per or per < 1 then return false, 'sells under once a day' end
    if E.reset(ctx, item) then return false, 'the house was bought out: it settles first' end
    if not ctx:usual(item) or ctx:worth(item) <= 0 then return false, 'no reliable price' end
    return true
end

-- OTHER-14 (11-27, his stutter report: plan pieces of 36-48 ms in PROF-70a, FIGHT-04, AH-56, AH-61; replayed on his
-- saved data, the time went to the same lookups asked thousands of times a build): the cheapest vendor of each item is the
-- account's, read once a plan.
local cheapest = setmetatable({}, {__mode = 'k'})
function E.cheapestVendors(ctx)
    local best = cheapest[ctx.view]
    if best then return best end
    best = {}
    local tick = NS.Planner and NS.Planner.deepTick or function() end
    for _, npc in ipairs(ctx.view:keys('vendor')) do
        tick()
        local v = ctx:fact('vendor', npc)
        if type(v) == 'table' then
            for _, item in ipairs(U.keys(v.items or {})) do
                local it = v.items[item]
                if type(it) == 'table' and it.price and it.price > 0 and not it.favor and not item:find(':', 1, true)
                        and (not best[item] or it.price < best[item].price) then
                    best[item] = {npc = npc, v = v, price = it.price, limited = it.limited, avail = it.avail}
                end
            end
        end
    end
    cheapest[ctx.view] = best
    return best
end
function E.vendorFlips(ctx)
    local H = HR()
    local out = {}
    local best = E.cheapestVendors(ctx)
    local tick = NS.Planner and NS.Planner.deepTick or function() end
    for _, item in ipairs(U.keys(best)) do
        tick()
        local b = best[item]
        local ok = E.vendorGate(ctx, item)
        local usual = ok and ctx:usual(item)
        local p = ok and ctx:price(item) or {}
        local ref = usual and math.min(usual, (p.lastday and p.lastday > 0) and p.lastday or usual)
        if ref and tonumber(p.soldP) and p.soldP > 0 then ref = math.min(ref, p.soldP) end   -- AH-59c: what it sold at
        if ref and b.price < H.down(ref * (1 - H.CUT)) * E.VENDOR_FLIP then
            local perDay = E.soldPerDay(ctx, item) or H.perDay(ctx, item) or 0
            local info = ctx:info(item)
            local n = math.min(math.max(1, math.floor(perDay * E.VENDOR_DAY_SHARE)), math.max(1, info.stack or 1), E.MAX_UNITS)
            if b.limited and (tonumber(b.avail) or 0) > 0 then n = math.min(n, b.avail) end
            local commodity = H.commodity(ctx, item)
            local deposit = H.deposit(ctx, item, n, 3, nil, commodity)
            local resale = H.down(ref * (1 - H.CUT)) - deposit * H.SELL_CHANCE / n
            if n > 0 and resale > b.price and n * (resale - b.price) >= E.minTrade(ctx) then
                local where = b.v.place and (b.v.place.sub and b.v.place.sub ~= '' and b.v.place.sub or b.v.place.zone) or nil
                out[#out + 1] = {item = item, npc = b.npc, count = n, units = {{price = b.price, qty = n}},
                    usual = ref, resale = resale, profit = n * (resale - b.price), unit = b.price, limited = b.limited or nil,
                    vendorName = b.v.name, where = where,
                    why = string.format('%s%s sells it at %s%s; the house pays about %s', tostring(b.v.name or 'a vendor'),
                        where and (' (' .. tostring(where) .. ')') or '', money(b.price), b.limited and ' (limited stock)' or '',
                        money(ref))}
            end
        end
    end
    table.sort(out, function(a, b)
        if a.profit ~= b.profit then return a.profit > b.profit end
        return a.item < b.item
    end)
    return out
end

-- AH-61: the vendor's flips, after the house's (MONEY-15: easiest first).
NS.Rules.add{id = 'AH-61', title = 'A flip from a vendor',
    wants = function(ctx)
        if not ctx.current then return end                                   -- MONEY-14
        for i, f in ipairs(E.vendorFlips(ctx)) do
            ctx:want{item = E.flipKey(f.item), count = f.count, tier = 'money', order = i, where = 'any', mail = false,
                flip = f.item, flipKind = 'vendor', flipNpc = f.npc, units = f.units, resale = f.resale, usual = f.usual,
                vendorName = f.vendorName, flipWhere = f.where, limited = f.limited,
                ahead = true, why = 'To resell: ' .. f.why}
        end
    end,
    source = function(ctx, w)
        if w.rule ~= 'AH-61' or (w.unmet or 0) <= 0 then return end
        local o = E.offerFor(ctx, w, 'vendor', {npc = w.flipNpc})
        if o then ctx:offer(o) end
    end}

---------------------------------------------------------------------------------------------------
-- Flip stock (AH-62): for sale only. Game/Farm.lua records what a flip bought (the flipStock fact); here
-- it is never mailed to fill another's want, and it waits in the bank until the house pays at least what
-- it cost (AH-06: never under cost; the cost part fades to the vendor's after 14 to 45 days held). The
-- house's own sale offer (AH-01) wins as soon as it nets more than the cost.

function E.stock(ctx, char)
    local s = char and ctx:fact('flipStock', char) or ctx:mine('flipStock')
    return type(s) == 'table' and s or {}
end

-- The cost floor's share left after days held (1 until 14 days, 0 at 45).
function E.fade(days)
    if days <= E.FADE_FROM then return 1 end
    if days >= E.FADE_TO then return 0 end
    return 1 - (days - E.FADE_FROM) / (E.FADE_TO - E.FADE_FROM)
end

NS.Rules.add{id = 'AH-62', title = 'Bought to resell',
    mailable = function(ctx, want, stack, n)
        local rec = E.stock(ctx)[key(stack.item)]
        if rec and (rec.count or 0) > 0 then return 0 end
        return n
    end,
    -- never taken by a plan: no other rule's want claims flip stock (the planner's claimable hook)
    claimable = function(ctx, want, stack, n)
        local rec = E.stock(ctx, stack.char)[key(stack.item)]
        if rec and (rec.count or 0) > 0 then return 0 end
        return n
    end,
    fate = function(ctx, stack)
        if stack.place ~= 'bags' and stack.place ~= 'bank' then return end
        local rec = E.stock(ctx)[key(stack.item)]
        if not rec or (rec.count or 0) <= 0 or not rec.unit then return end
        local days = ((ctx.now or 0) - (rec.at or ctx.now or 0)) / 86400
        local f = E.fade(days)
        if f <= 0 then return end
        local n = math.min(stack.count, rec.count)
        local value = math.floor(rec.unit * n * f * HR().VENDOR_WINS) - 1
        if value <= 0 then return end
        -- AH-62a (11-19, Ashgrove bought a formula from Tilli Thistlefuzz to resell and was sent 217 yd back to the bank
        -- with it, the house never having seen it): bought within the day and not checked by the house within the
        -- hour, it rides in the bags to the house; the bank only once the house's check says wait
        if stack.place == 'bags' and days < 1 and not ctx:houseCheck(stack.item, HR().LIVE) then
            ctx:offer{fate = 'hold', value = value, why = 'Bought to resell: it rides to the house in your bags for its check'}
            return
        end
        ctx:offer{fate = 'bank', value = value,
            why = string.format('Bought to resell at %s each: it waits until the house pays more', money(rec.unit))}
    end}

---------------------------------------------------------------------------------------------------
-- The house's limit for a flip's buy row (for Game/House.lua): a flip pays at most its own limit, a craft
-- to sell's part at most the plain usual price (AH-43: "crafts made only to sell keep the plain limit").
-- row: an errands row; limit: the need's limit. Returns the limit to use.
function E.buyLimit(row, limit)
    local plan = NS.plan
    for _, s in ipairs(row and row.steps or {}) do
        if s.limit and (not limit or s.limit < limit) then limit = s.limit end    -- CRATE-04d: a step's own cap
        local w = plan and s.want and plan.wants[s.want]
        if w and w.limit and (not limit or w.limit < limit) then limit = w.limit end
        if w and w.plain and w.usual and (not limit or w.usual < limit) then limit = w.usual end
    end
    return limit
end

-- What the house should search on a visit for flips (the price feed's dips that pass the gates), after
-- the plan's own checks, for Game/House.lua's queue: the feed shows a dip at its last scan; the live
-- search decides.
function E.toCheck(ctx, most)
    local raw = ctx.view and ctx.view.store and ctx.view.store.refs.prices
    local data = raw and raw.data or {}
    local out = {}
    for item, p in pairs(data) do
        local usual = type(p) == 'table' and (p.low7 or p.ref)
        if usual and usual > 0 and p.p5 and p.p5 > 0 and p.p5 <= usual * E.FLIP_MAX and (p.cls == nil or E.FLIP_CLASSES[p.cls]) then
            out[#out + 1] = item
        end
    end
    table.sort(out)
    local keep = {}
    for _, item in ipairs(out) do
        if E.gate(ctx, item) and not ctx:houseCheck(item, HR().REUSE) then keep[#keep + 1] = item end
        if most and #keep >= most then break end
    end
    return keep
end

---------------------------------------------------------------------------------------------------
-- Craft to sell (PROF-41..43): every recipe a playing character knows, at three amounts of work:
--   1 buy all: every part bought (a vendor's price, else the house's usual);
--   2 make parts: a part one of the characters makes is made, from bought parts, when that is cheaper;
--   3 also gather: as 2, and what the characters gather is gathered: the same profit (a gathered part
--     could be sold at its usual price instead, PROF-42), less gold to start.
-- Each: the profit a craft (the product's usual price after the cut and the deposit at risk, less the
-- parts at their usual price; tools are free, PROF-42) and the gold in for one (the parts nobody holds).
-- Today: the best of the three, the profit times the batch (a fifth of a day's sales, at most 20,
-- PROF-43) as far as the ball reaches. At least 1s a craft (PROF-43).

local function heldAll(ctx, chars)
    local out = {}
    for _, c in ipairs(chars) do
        for _, h in ipairs(ctx.out.holdingsOf(c)) do
            if h.place ~= 'worn' then out[h.item] = (out[h.item] or 0) + (h.count or 1) end
        end
    end
    return out
end

-- One unit of a part: {buy, make, makeBy, gather}.
local function partInfo(ctx, item, chars, memo)
    local hit = memo[item]
    if hit then return hit end
    local Pr = P()
    local b = Pr.buyPrice(ctx, item)
    -- PROF-42a (11-25 audit): no offer today is no price: its usual price values it; only "Buy all" needs the offer
    local out = {buy = b and b[1] or nil}
    out.worth = out.buy or ctx:usual(item)
    for _, c in ipairs(chars) do
        local m = Pr.makes(ctx, c)[item]
        if m then
            local u = Pr.unitMake(Pr.ctxFor(ctx, c), m)
            if not out.make or u < out.make then out.make, out.makeBy = u, c end
        end
    end
    local G = NS.Gather
    if G and G.isNodeItem and G.isNodeItem(ctx, item) and G.gatherer then
        local ok, who = NS.Planner.pcall(G.gatherer, ctx, item)
        out.gather = ok and who or nil
    end
    memo[item] = out
    return out
end

-- PROF-43: the batch.
function E.batch(ctx, item)
    local per = HR().perDay(ctx, item)
    if not per then return 1 end
    return math.max(1, math.min(E.BATCH_MAX, math.floor(per * E.BATCH_SHARE)))
end

-- One recipe on the board, or nil and why.
function E.craftRow(ctx, maker, prof, spell, r, env)
    if not (r and r.item and type(r.reagents) == 'table' and #r.reagents > 0) then return nil, 'no parts known' end
    local item = key(r.item)
    local usual = ctx:usual(item)
    if not usual or ctx:worth(item) <= 0 then return nil, 'no reliable price' end   -- PROF-42, DATA-04
    if not E.scanned(ctx, item) then return nil, 'too few scans behind its price' end -- AH-59a
    local sold, soldP = E.confirmed(ctx, item)                                 -- AH-59c
    if not sold then return nil, soldP end
    if soldP and soldP > 0 and soldP < usual then usual = soldP end
    local H = HR()
    local qty = math.max(1, r.qty or 1)
    local batch = E.batch(ctx, item)
    local commodity = H.commodity(ctx, item)
    local fee = H.deposit(ctx, item, batch * qty, 3, nil, commodity) * H.SELL_CHANCE / batch
    local sale = H.down(usual * qty * (1 - H.CUT)) - fee                         -- PROF-42
    local cost, gold, canBuy = {0, 0, 0}, {0, 0, 0}, true
    local parts = {}
    for _, g in ipairs(r.reagents) do
        local pk = key(g.item)
        local need = g.count or 1
        local pi = partInfo(ctx, pk, env.chars, env.memo)
        local held = env.held[pk] or 0
        local short = math.max(0, need - held)
        local value = pi.buy or pi.worth                                          -- PROF-42a
        local best = (value and pi.make) and math.min(value, pi.make) or value or pi.make
        if not best then return nil, 'a part has no price' end
        if pi.buy then cost[1] = cost[1] + pi.buy * need; gold[1] = gold[1] + pi.buy * short else canBuy = false end
        cost[2] = cost[2] + best * need
        gold[2] = gold[2] + best * short
        gold[3] = gold[3] + (pi.gather and 0 or best) * short
        parts[#parts + 1] = {item = pk, need = need, held = held, buy = pi.buy, make = pi.make, makeBy = pi.makeBy,
            gather = pi.gather, made = pi.make ~= nil and (not pi.buy or pi.make < pi.buy)}
    end
    cost[3] = cost[2]
    local row = {item = item, name = ctx:name(item), spell = spell, prof = prof, char = maker, qty = qty, usual = usual,
        sale = sale, parts = parts, levels = {}, batch = batch, today = 0}
    for i = 1, 3 do
        if i > 1 or canBuy then
            local profit = sale - cost[i]
            -- PROF-43b (11-25 audit): a batch weighs it, whatever gold the character playing holds; what his gold covers
            -- now is shown beside it
            local n = batch
            local afford = gold[i] > 0 and math.min(n, math.floor((env.ball or 0) / gold[i])) or n
            -- PROF-43a (11-19, the analysis: low-level crafts sell at 0.78-0.93x their parts): it clears its parts by 30%
            local margin = cost[i] <= 0 or sale >= cost[i] * E.CRAFT_MARGIN
            local lv = {profit = profit, gold = gold[i], n = n, afford = afford,
                today = (profit >= E.MIN_CRAFT and n > 0 and margin) and profit * n or 0}
            row.levels[i] = lv
            if lv.today > row.today then row.today, row.best = lv.today, i end
        end
    end
    if not row.best then return nil, 'under 1s a craft' end                       -- PROF-43
    return row
end

-- PROF-41a (11-25 audit: Sparkwright at Engineering 44 offered recipes learned at 85 to 160): learnable now: the skill
-- Forever's list (or the trainer) learns it at is reached; unknown is not learnable (never a guess).
function E.skillOf(cctx, prof, book)
    local Pr = P()
    return Pr and Pr.skill and Pr.skill(cctx, prof, type(book) == 'table' and book or nil) or nil
end
function E.learnable(cctx, char, prof, r, book)
    local RT = NS.Routes
    local f = RT and RT.find and RT.find(prof, r)
    local at = f and RT.learnAt and RT.learnAt(cctx, f)
    if not at then return false end
    return at <= (E.skillOf(cctx, prof, book) or 0)
end

-- The board: the ten best for gold now across the playing characters, and the five best not learned
-- yet (a trainer, a vendor, the house or the bags teaches it). ctx: the character being played, with
-- the plan's holdings (ctx.out.holdingsOf).
function E.board(ctx, ball)
    local Pr = P()
    local chars = Pr.playing(ctx)
    local env = {chars = chars, memo = {}, held = heldAll(ctx, chars), ball = ball or E.spare(ctx)}
    local rows, learn, seen, seenLearn = {}, {}, {}, {}
    local order = {ctx.char}
    for _, c in ipairs(chars) do if c ~= ctx.char then order[#order + 1] = c end end
    for _, c in ipairs(order) do
        local rec = ctx:fact('recipes', c)
        local cctx = Pr.ctxFor(ctx, c)
        for _, prof in ipairs(U.keys(rec or {})) do
            local book = rec[prof]
            if type(book) == 'table' then
                for spell, r in Pr.each(book) do
                    if type(r) == 'table' and r.item then
                        local item = key(r.item)
                        if r.learned and not seen[item] then
                            local row = E.craftRow(ctx, c, prof, spell, r, env)
                            if row then seen[item] = true; rows[#rows + 1] = row end
                        elseif not r.learned and not seenLearn[item] and NS.Recipes and NS.Recipes.source
                                and E.learnable(cctx, c, prof, r, book) then                           -- PROF-41a
                            local ok, src = NS.Planner.pcall(NS.Recipes.source, cctx, prof, r)
                            if ok and src and (src.skill == nil or src.skill <= (E.skillOf(cctx, prof, book) or 0)) then
                                local row = E.craftRow(ctx, c, prof, spell, r, env)
                                if row then
                                    seenLearn[item] = true
                                    row.learn = {kind = src.kind, cost = src.cost or 0, lesson = src.lesson, item = src.item,
                                        npc = src.npc, ready = src.ready}
                                    learn[#learn + 1] = row
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    local function rank(a, b)
        if a.today ~= b.today then return a.today > b.today end
        return a.item < b.item
    end
    table.sort(rows, rank)
    table.sort(learn, rank)
    while #rows > E.TOP do table.remove(rows) end
    while #learn > E.LEARN do table.remove(learn) end
    return {rows = rows, learn = learn, ball = env.ball}
end

---------------------------------------------------------------------------------------------------
-- A craft to sell he picked (PROF-41): the maker's wants for its parts and its craft row, of the money
-- tier. Level 1 buys every part; 2 makes the parts the maker makes itself first; 3 gathers what can be
-- gathered (the gathering rules answer those, MONEY-22). Parts are bought at the plain usual price
-- (AH-43). The pick ends once its count is made (Game/Farm.lua counts the made ones).

function E.pickOf(ctx)
    local p = ctx:mine('moneyPick')
    if type(p) ~= 'table' or not p.item or not p.spell or not p.prof then return nil end
    if (p.made or 0) >= (p.count or 0) then return nil end
    return p
end

-- The recipe entry of a pick, from the maker's book.
function E.recipeOf(ctx, pick)
    local rec = ctx:mine('recipes')
    local book = rec and rec[pick.prof]
    local r = type(book) == 'table' and book[pick.spell]
    if type(r) == 'table' and r.learned and r.item and type(r.reagents) == 'table' then return r end
    return nil
end

NS.Rules.add{id = 'PROF-41', title = 'Made to sell',
    wants = function(ctx)
        local pick = E.pickOf(ctx)
        if not pick then return end
        local r = E.recipeOf(ctx, pick)
        if not r then return end
        -- PROF-41b (11-25 audit): it waits while the 150 push runs or its maker levels: no part asked
        local Pu = NS.Push
        local t = Pu and Pu.target and Pu.target(ctx)
        local waits = (t and 'Waits for the 150 push (' .. NS.Planner.short(t.char) .. ')')
            or (Pu and Pu.leveling and Pu.leveling(ctx) and 'Leveling: crafting waits') or nil
        if waits then
            if ctx.current then
                ctx:remind{kind = 'remind', id = 'sell:' .. tostring(pick.item), tier = 'money', grey = waits,
                    text = 'Make ' .. tostring(ctx:name(r.item)) .. ' to sell', why = 'Your pick on Make Money: ' .. waits}
            end
            return
        end
        local Pr = P()
        local level = pick.level or 1
        local crafts = math.max(0, (pick.count or 0) - (pick.made or 0))
        if crafts <= 0 then return end
        local name = ctx:name(r.item)
        local why = string.format('To sell: %d %s (%s)', crafts * math.max(1, r.qty or 1), tostring(name), E.LEVELS[level] or '')
        local town = ctx.current and ctx:inTown()
        local where = town and 'bags' or 'any'                    -- BANK-11: what is made this visit
        local makes = Pr.makes(ctx, ctx.char)
        local function partWant(item, count, order, gather)
            local usual = ctx:usual(item)
            ctx:want{item = item, count = count, tier = 'money', order = order, where = where, why = why,
                noBuy = gather or nil, plain = true, usual = usual, ahead = true}
        end
        local subs = {}
        for i, g in ipairs(r.reagents) do
            local need = crafts * (g.count or 1)
            local m = level >= 2 and makes[g.item]
            local b = Pr.buyPrice(ctx, g.item)
            local made = m and m.spell ~= pick.spell and (not b or Pr.unitMake(ctx, m) < b[1])
            local G = NS.Gather
            local gather = level >= 3 and G and G.isNodeItem and G.isNodeItem(ctx, g.item)
            if made then
                -- PROF-20: made from its own parts first (a bolt from cloth), its parts wanted instead
                local have = ctx:held(g.item)
                local n = math.ceil(math.max(0, need - have) / math.max(1, m.r.qty or 1))
                if have > 0 then partWant(g.item, math.min(have, need), i, false) end
                if n > 0 then
                    for _, sg in ipairs(m.r.reagents) do
                        local sgather = level >= 3 and G and G.isNodeItem and G.isNodeItem(ctx, sg.item)
                        partWant(sg.item, n * (sg.count or 1), i, sgather)
                    end
                    subs[#subs + 1] = {m = m, n = n, item = g.item}
                end
            else
                partWant(g.item, need, i, gather)
            end
        end
        if not ctx.current then return end
        local function craftRow(id, product, count, spell, prof, recipe)
            local parts = {}
            for _, g in ipairs(recipe.reagents) do parts[#parts + 1] = {item = g.item, count = count * (g.count or 1)} end
            ctx:remind{kind = 'craft', id = id, text = 'Make ' .. count .. ' ' .. tostring(ctx:name(product)),
                item = product, count = count, spell = spell, profession = prof, parts = parts, tier = 'money',
                place = E.station(ctx, recipe.station), where = 'any', why = why, ahead = true}
        end
        for _, s in ipairs(subs) do craftRow('sell-part:' .. tostring(s.item), s.item, s.n, s.m.spell, s.m.prof, s.m.r) end
        craftRow('sell:' .. tostring(pick.item), r.item, crafts, pick.spell, pick.prof, r)
    end,
    -- PROF-20: a part a vendor sells is bought there (the house's offer is AH-43's, gathering FARM-17's)
    source = function(ctx, w)
        if w.rule ~= 'PROF-41' or w.noBuy or (w.unmet or 0) <= 0 then return end
        local F = NS.Fight
        if F and F.offerVendor then F.offerVendor(ctx, w, w.items[1]) end
    end}

-- PROF-33: an anvil or forge craft is made at the blacksmith trainer (a fire: PROF-33b, Rules/Prof.lua).
function E.station(ctx, station)
    if NS.Prof and NS.Prof.stationPlace then return NS.Prof.stationPlace(ctx, station) end
    local s = tostring(station or ''):lower()
    if (s:find('anvil', 1, true) or s:find('forge', 1, true)) and NS.Recipes and NS.Recipes.trainers then
        local npcs = NS.Recipes.trainers(ctx, 'Blacksmithing')
        if #npcs > 0 then return {kind = 'trainer', npcs = npcs} end
    end
    return nil
end
