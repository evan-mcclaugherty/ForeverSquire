-- ForeverSquire service: Buying (squire/spec/gold.md, "Buying at the house"; ArthasForever2's Rules/House.lua buying,
-- AH-43..57, and Game/House.lua's buy plan, price requests, purchases and bids, with Q-AH-28..35, Q-SEC-02, Q-SEC-04).
-- Every module that wants something bought at the house answers `houseBuys (key)`: {{item, count, maxUnit, minutes, why,
-- urgency, part, kit, flip, funds, quiet}}. Each want is checked with the visit's other checks, before any press (AH-27),
-- and bought only on the house's own live answer (trips-on-live-checks-only), within its max (AH-43), inside his press
-- (Q-SEC-02), one purchase at a time (AH-50). Gold decides which buys are paid ('spend', 'funded'); bandages are never
-- bought here (FIGHT-03b), nor the cloth and herbs that make the kit (FIGHT-03c, 04c); healing potions are, the house
-- open only (FIGHT-04d). Bought keeps what was bought.
local _, FS = ...
local B = FS.module('Buying', {
    job = 'At the house, buys what the modules want: on its own live check, within each max, inside his press.',
    saved = {version = 1, limit = 40000},
})
-- Numbers. "Ours" are ArthasForever2's own, adjustable (RULES.md).
B.NEED_OVER = 1.15            -- AH-43: a need pays at most 15% over the normal price (AH-43a)
B.RECIPE_OVER = 2.0           -- AH-45: a recipe up to twice the usual (ours)
B.PART_OVER = 5               -- AH-43b: a craft's part 5c a unit over (ours)
B.LIVE = 60 * 60              -- AH-30, CITY-20: a check counts as live for an hour (AH-30a: a commodity buy reuses it)
B.QUOTE_AGE = 60              -- Q-AH-28: a price answer is good for 60 s
B.QUOTE_WAIT = 6              -- Q-AH-28: an unanswered price ask is let go after 6 s
B.BUY_WAIT = 10               -- a purchase unanswered for 10 s is let go (ArthasForever2's house-buy)
B.BID_WAIT = 15               -- Q-AH-33: a bid with no answer after 15 s is let go (its auction never retried)
B.BID_ERROR_WAIT = 3          -- Q-AH-34, AH-50: after an error a bid waits 3 s for its "You won"
B.WON_SPAN = 120              -- Q-AH-34: the chat line matched within 120 s
B.CHAIN_FAIL = 3              -- Q-SEC-04: a purchase failing within 3 s of a chained price ask stops the chain for good
B.REFUSED = 2                 -- AH-51: refused twice (ours)
B.UNAVAILABLE = 2             -- Q-AH-30: the price gone twice (ours)
B.NO_QUOTE = 3                -- AH-51: the price never answered three times (ours)
B.VISIT_GAP = 30 * 60         -- CITY-08g: a visit found 30 minutes old is over
B.CLASS = {recipe = 9, quest = 12}
B.STAY = 'Stay to finish it, or go: it scans on a later visit'   -- AH-37
B.VISIT = {'passed', 'dead', 'refused', 'unavailable', 'noQuote', 'quoted'}
B.RANK = {now = 1, soon = 2, way = 3, someday = 4}
B.SKIPPED = 'skipped by you'  -- AH-25 for a buy: his own click on the big window's House page (as Selling's S.SKIPPED)

local open = false
local quote                   -- the price asked (Q-AH-28): {key, id, qty, at, cap, want, how, unit, total}
local pending                 -- the purchase or bid in flight (AH-50): {kind = 'buy'|'bid', key, id, n, total, unit, ...}
local bids = {}               -- every bid placed this session: a late "You won" still counts (Q-AH-33)
local stale = {}              -- items whose price was gone: searched again before the next price (Q-AH-30)
local chainedAt               -- Q-SEC-04: when the next buy's price was asked on a buy's press
local lastBuy                 -- AH-48: the last purchase, so a success after its wait still counts
local memo = {gen = 0}
local rejected = {}           -- wants refused, and why (Send debug)

local function now() return FS.game.now() end
local function stamp() return FS.game.time() end
local function say(t) FS.game.say(t) end
local function info(item) return FS.ask('Item data', 'item', FS.game.itemId(item)) end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function money(c) return FS.ask('House prices', 'money', c) or tostring(c) end
local function down(v) return math.floor(v + 1e-6) end
local function scanning() return FS.ask('Auction', 'scanning') == true end            -- AH-34
local function changed() memo.gen = memo.gen + 1 end
local function market() return FS.ask('House checks', 'market') or FS.game.market() end
local function check(item, maxAge) return FS.ask('House checks', 'check', tostring(item), maxAge, market()) end

-------------------------------------------------------------------------------------------------------- the visit
-- CITY-08g: what lasts "this visit" (passes, AH-51, AH-57; auctions bought or refused, Q-AH-32; the counts of AH-51 and
-- Q-AH-30; a quote over the limit, Q-AH-30) is kept with it, so a reload at the house keeps it.
local function visit()
    local s = B:charSaved()
    s.visit = s.visit or {}
    local v = s.visit
    for _, k in ipairs(B.VISIT) do v[k] = v[k] or {} end
    return v
end
function B.visitOver()
    local s = B:charSaved()
    if s then s.visit = {} end
    changed()
end
function B.passed(item) return visit().passed[tostring(item)] end
local function quirks()
    local s = B:saved()
    s.quirks = s.quirks or {}
    return s.quirks
end

-- AH-64: what did not go through is said once, at closing, with Selling's line ('Buying.note').
local function note(full, short) B:announce('note', full, short) end

-- AH-44, AH-51, AH-57: passed for this visit, its row greyed "next visit"; too dear says the price, the usual, the limit
-- and how far over (AH-44), unless the gold could not have bought it anyway (AH-29b: quiet).
function B.pass(item, why, b, quiet)
    local v = visit()
    local k = tostring(item)
    if v.passed[k] then return false end
    local detail
    if why == 'too dear' and b and b.low and b.cap then
        local over = b.usual and b.usual > 0 and math.floor((b.low / b.usual - 1) * 100 + 0.5) or nil
        detail = string.format('Cheapest %s, usually %s, your limit %s%s', money(b.low), money(b.usual or 0), money(b.cap),
            over and string.format(' (%d%% over usual)', over) or '')
    end
    v.passed[k] = {why = why, detail = detail, at = stamp()}
    changed()
    if not quiet then
        local name = nameOf(k)
        note(string.format('%s: %s%s. Next visit.', name, why, detail and ('. ' .. detail) or ''), string.format('%s (%s)', name, why))
    end
    return true
end

-------------------------------------------------------------------------------------------------------- the wants
-- The modules that make the fight kit: their cloth and herbs are never bought (FIGHT-03c, 04c).
B.FIGHT_KIT_MAKERS = {['First Aid'] = true, Potions = true, Supplies = true}

-- Why a want is never bought here, or nothing.
function B.refusal(w)
    local kit = FS.ask('Supplies', 'neverAtHouse', w.item)
    if kit or w.kit then return tostring(kit or 'the fight kit') .. ': never bought at the house (FIGHT-03b)' end
    local it = info(w.item)
    -- FIGHT-03c, FIGHT-04c (11-27, "1. no" to buying cloth or herbs FOR them): the cloth for the five bandages and the herbs
    -- for the healing potions are never bought here (trade goods: cloth 5, herb 9). Any other cloth or herb is bought like
    -- anything else (11-28: "cloth and herbs have a no buy rule while everything else does that makes no sense").
    if it and it.classId == 7 and (it.subclassId == 5 or it.subclassId == 9) and B.FIGHT_KIT_MAKERS[w.by] then
        return 'the cloth for bandages and the herbs for healing potions are never bought at the house (FIGHT-03c, 04c)'
    end
    if it and (it.bind == 1 or it.bind == 4 or it.bound or it.classId == B.CLASS.quest) then
        return 'bound on pickup or a quest item: the house never has it'
    end
    return nil
end

-- Every module's wants for this character, less what is already on its way (AH-48): {id, by, item, count, maxUnit,
-- minutes, why, urgency, part, flip, funds, quiet, gear (Gear's, or a want that says it is gear: GEAR-32)}. Read at
-- most once a second, and again when anything changes.
function B.wants()
    if memo.wants and memo.wantsGen == memo.gen and now() - memo.wantsAt < 1 then return memo.wants end
    local me = FS.game.me()
    local out, onWay = {}, {}
    rejected = {}
    local hides = FS.ask('Director', 'hides') or {}
    for _, name in ipairs(FS.answering('houseBuys')) do
        -- 11-29: in Crafting Mode only the push buys at the house (Crafting's `housePaused`; added by the crafting worker)
        -- FARM-50: a module the mode hides buys nothing at the house either, but what shows in every mode (MONEY-13e: the
        -- starter pack's bags, its `houseBuysAnyMode`); with Buying itself hidden only that is bought
        local paused = FS.ask('Crafting', 'housePaused', name) == true
        local list
        if paused then list = {}
        elseif hides[name] == true or hides.Buying == true then list = FS.ask(name, 'houseBuysAnyMode', me) or {}
        else list = FS.ask(name, 'houseBuys', me) or {} end
        for _, w in ipairs(list) do
            if type(w) == 'table' and w.item and (tonumber(w.count) or 0) > 0 then
                local key = tostring(w.item)
                local e = {id = name .. ':' .. key, by = name, item = key, count = math.floor(w.count), maxUnit = tonumber(w.maxUnit),
                           minutes = tonumber(w.minutes), why = w.why, urgency = B.RANK[w.urgency] and w.urgency or 'soon',
                           part = w.part or nil, kit = w.kit or nil, flip = w.flip or nil, funds = w.funds or nil, quiet = w.quiet or nil,
                           gear = (name == 'Gear' or w.gear) or nil,                    -- GEAR-32: a piece to wear
                           atHouseOnly = w.atHouseOnly or nil,                          -- FIGHT-04d: never a trip
                           anyMode = w.anyMode or nil}                                  -- MONEY-13e
                local no = B.refusal(e)
                if no then
                    rejected[e.id] = no
                else
                    -- AH-48, Q-MAIL-21: a purchase on its way by mail is held: what is left of the want is bought
                    if onWay[key] == nil then onWay[key] = FS.ask('Bought', 'transit', key) or 0 end
                    local take = math.min(onWay[key], e.count)
                    onWay[key] = onWay[key] - take
                    e.count = e.count - take
                    if e.count > 0 then out[#out + 1] = e end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        local ra, rb = B.RANK[a.urgency], B.RANK[b.urgency]
        if ra ~= rb then return ra < rb end
        return a.id < b.id
    end)
    memo.wants, memo.wantsGen, memo.wantsAt = out, memo.gen, now()
    return out
end
function B.want(id)
    for _, e in ipairs(B.wants()) do if e.id == id then return e end end
end

-- AH-43a: the price a need's 15% sits on: the feed's normal price (its 2-week middle), never under the usual (DATA-03).
function B.buyBase(item)
    local usual = FS.ask('House prices', 'usual', item)
    if not usual then return nil end
    local p = FS.ask('Prices', 'price', tostring(item), market())
    local normal = p and tonumber(p.normal)
    if normal and normal > usual then return normal end
    return usual
end
-- AH-43: a need pays at most 15% over it; AH-45: a recipe twice the usual; AH-43b: a craft's part 5c a unit more.
-- Nothing without a usual price: a need is never bought on a guess.
function B.needLimit(item, part)
    local usual = FS.ask('House prices', 'usual', item)
    if not usual then return nil end
    local it = info(item)
    if it and it.classId == B.CLASS.recipe then return down(usual * B.RECIPE_OVER) end
    return down(B.buyBase(item) * B.NEED_OVER) + (part and B.PART_OVER or 0)
end
-- CITY-21d (11-29: "in crafting mode just buy it. find it and buy it. stop worrying about the price."): in Crafting
-- Mode the push's parts (the crafter's, and what a helper buys for its jobs for the push) have no price limit: the
-- cheapest listings first, as far as his gold goes.
B.NO_LIMIT = 1e12
function B.anyPrice(e)
    -- (in Crafting Mode only the push's own buy at the house: Crafting's `housePaused` holds every other module's)
    return e ~= nil and e.part == true and FS.ask('Crafting', 'on') == true
end
-- The most a want pays a unit: its own max, never over AH-43's limit where the item has a usual price.
function B.cap(e)
    if B.anyPrice(e) then return B.NO_LIMIT end                                  -- CITY-21d
    local need = B.needLimit(e.item, e.part)
    if e.maxUnit and need then return math.min(e.maxUnit, need) end
    return e.maxUnit or need
end

-- Units the house's check shows at or under the cap, up to n, and their cost (others' listings only, Q-AH-26). A quote
-- the house gave over the cap stands for the visit (Q-AH-30: what a search shows cannot always be had).
function B.within(e, c, cap, n, purse)
    if not (c and cap) then return 0, 0, nil end
    local q = visit().quoted[e.item]
    if q and q.unit and q.unit > cap then return 0, 0, q.unit end
    local units, cost, low = 0, 0, nil
    for _, l in ipairs(c.levels or {}) do
        low = low or l.price
        if units >= n or not l.price or l.price > cap then break end
        local take = math.min(l.qty or 0, n - units)
        if purse then take = math.max(0, math.min(take, math.floor((purse - cost) / l.price))) end
        units, cost = units + take, cost + take * l.price
    end
    return units, cost, low
end

------------------------------------------------------------------------------------------------------------ gold
-- Gold's contract: each buy it pays is asked for ({id, cost, minutes, words, why}); one bought only when `funded (id)`.
-- A want that says `funds` is paid by its own module (the banker's flips, from its own gold: banker-only-flips).
function B.goldId(e) return 'house:' .. e.id end
function B.cost(e)
    local cap = B.cap(e)
    if not cap then return nil end
    local c = check(e.item, B.LIVE)
    if c then
        local units, cost = B.within(e, c, cap, e.count)
        if units > 0 then return cost end
    end
    -- CITY-21d: no limit to weigh: what it costs is the house's own check, else its usual price (else nothing known)
    if B.anyPrice(e) then
        local usual = B.buyBase(e.item) or FS.ask('House prices', 'usual', e.item)
        return usual and usual * e.count or nil
    end
    return cap * e.count
end
function B.funded(e)
    if e.funds then return true end
    return FS.ask('Gold', 'funded', B.goldId(e)) == true
end
function B.goldWhy(e)
    for _, a in ipairs(FS.ask('Gold', 'plan') or {}) do
        if a.id == B.goldId(e) then return a.waits end
    end
    return 'Gold has not paid for it yet'
end
B:answer('spend', function(key)
    if key and key ~= FS.game.me() then return {} end
    local out = {}
    for _, e in ipairs(B.wants()) do
        if not e.funds and not B.skippedByHim(e.item) then                    -- AH-25a: his skip holds no gold
            local cost = B.cost(e)
            if cost and cost > 0 then
                out[#out + 1] = {id = B.goldId(e), cost = cost, minutes = e.minutes or 0,
                                 words = string.format('Buy %d %s at the house', e.count, nameOf(e.item)), why = e.why}
            end
        end
    end
    return out
end)

-------------------------------------------------------------------------------------------------------- the checks
-- AH-27: every want is checked with the visit's checks, after the bags' sells and before the bank's; AH-30a: a buy of a
-- commodity reuses its check for the hour it counts as live.
B:answer('houseChecks', function()
    local out = {}
    for _, e in ipairs(B.wants()) do
        if not B.skippedByHim(e.item) then                                   -- AH-25a: his skip is not searched
            local c = check(e.item)
            out[#out + 1] = {item = e.item, order = 2, why = 'To buy: ' .. tostring(e.why or 'for your list'),
                             reuse = (c and c.commodity == true) and B.LIVE or nil}
        end
    end
    return out
end)

-------------------------------------------------------------------------------------------------------- the plan
-- What a want's press would do now (ArthasForever2's H.buyPlan): {step, key, name, need, n, total, unit, auction, cap,
-- usual, low, why}. Steps: 'passed', 'bought' (AH-49), 'none' (no limit, too dear, none listed, only bigger lots),
-- 'gold' (Gold has not paid for it, MONEY-20), 'search' (AH-53), 'pricing', 'quote' (its price is asked first, AH-52),
-- 'buy', 'bid', 'poor' (the purse is short: the sales come first, AH-04).
function B.plan(e)
    local out = {key = e.item, need = e.count, name = nameOf(e.item), want = e}
    local p = B.passed(e.item)
    if p and B.anyPrice(e) and p.why == 'too dear' then                          -- CITY-21d: no price passes it now
        visit().passed[tostring(e.item)] = nil
        p = nil
    end
    if p then out.step, out.why = 'passed', p.why; return out end
    if FS.ask('Bought', 'recent', e.item) then out.step, out.why = 'bought', 'on its way by mail'; return out end
    local cap = B.cap(e)
    out.cap, out.usual = cap, B.buyBase(e.item)
    if not cap then out.step, out.why = 'none', 'no usual price'; return out end
    local funded = B.funded(e)
    local function gate(step)                                         -- MONEY-20: only once Gold has paid for it
        if funded then out.step = step else out.step, out.why = 'gold', B.goldWhy(e) end
        return out
    end
    local c = check(e.item, B.LIVE)
    if not c or stale[e.item] then return gate('search') end         -- AH-53: no live check: searched first
    local purse = FS.game.money()
    local commodity = FS.ask('House prices', 'commodity', e.item, c)
    if commodity then
        local q = quote
        if q and q.key == e.item and q.want == e.id then
            if q.total and now() - q.at <= B.QUOTE_AGE then
                out.n, out.total, out.unit = q.qty, q.total, q.unit
                return gate(purse >= q.total and 'buy' or 'poor')
            end
            if not q.total and now() - q.at <= B.QUOTE_WAIT then out.step = 'pricing'; return out end
        end
        local units, cost, low = B.within(e, c, cap, e.count, purse)
        out.low = low
        if units == 0 then
            local any, anyCost = B.within(e, c, cap, e.count)
            if any > 0 then out.n, out.total = any, anyCost; return gate('poor') end
            out.step, out.why = 'none', low and 'too dear' or 'none listed'
            return out
        end
        out.n, out.total = units, cost
        return gate('quote')
    end
    -- Q-AH-31, 32: an item is bid on by its auction, the cheapest within the cap, from this opening's own list
    local rows = FS.ask('House checks', 'rows', e.item)
    if not rows then return gate('search') end
    local dead = visit().dead
    local best, low
    for _, r in ipairs(rows) do
        if not r.mine and r.price then
            if not low or r.price < low then low = r.price end
            if r.auction and not dead[tostring(r.auction)] and r.price <= cap and (not best or r.price < best.price) then best = r end
        end
    end
    out.low = low
    if not best then out.step, out.why = 'none', (low and low > cap) and 'too dear' or 'none listed'; return out end
    local total = best.total or best.price * (best.qty or 1)
    if total > e.count * cap then out.step, out.why = 'none', 'only bigger lots than you need'; return out end   -- Q-AH-31
    out.n, out.total, out.unit, out.auction = best.each and 1 or (best.qty or 1), total, best.price, best.auction
    out.row = {qty = best.qty, each = best.each or nil, price = best.price, total = best.total, listed = best.listed}
    -- 11-29: once a purchase went in as a bid (not a buyout) this visit, no item auction is touched again this visit
    if visit().noBid and visit().noBid.at then out.step, out.why = 'none', 'a purchase went in as a bid this visit'; return out end
    if total > purse then return gate('poor') end
    return gate('bid')
end

------------------------------------------------------------------------------------------------------------ rows
B.WORDS = {
    search = function(b) return 'Search ' .. b.name end,                                          -- AH-53
    pricing = function(b) return string.format('Getting the price of %d %s...', b.n or b.need, b.name) end,
    quote = function(b) return string.format('Price %d %s', b.n, b.name) end,                    -- AH-52: asked first
    buy = function(b) return string.format('Buy %d %s for %s', b.n, b.name, money(b.total)) end,
    bid = function(b) return string.format('Buy %d %s for %s', b.n, b.name, money(b.total)) end,
    poor = function(b) return string.format('Buy %s: not enough gold yet', b.name) end,
    gold = function(b) return string.format('Buy %d %s: waits for gold', b.need, b.name) end,
    passed = function(b) return string.format('Buy %s: %s, next visit', b.name, b.why or 'passed') end,   -- AH-29, AH-57
    bought = function(b) return 'Bought ' .. b.name .. ': on its way by mail' end,                -- AH-49
    none = function(b) return string.format('Buy %s: %s, next visit', b.name, b.why or 'none at your price') end,
}
B.READY = {search = true, quote = true, buy = true, bid = true}

-- AH-04: at the house selling comes before buying, so there is gold for the buys.
local function sellsFirst()
    local w = FS.ask('Selling', 'houseWork')
    return w == 'waiting' or w == 'busy'
end

-- At the house: a row a want, its next step's words (AH-53), greyed while the checks run (AH-27), a scan runs (AH-34), a
-- price or purchase is out (AH-42, AH-50), a post waits (AH-04), or what it waits for (AH-57). Away, in a town: a stop at
-- the house only for what its own check within the hour lists at its price, paid for (CITY-20, trips on live checks).
B.shown = {}
function B.show()
    local keep = {}
    if open then
        B:drop('house')
        -- AH-52b (12-02, his Stormwind visit: Tin Bar's price came back, the gold plan let the Tin Bar go, and its price
        -- stayed held with no row to press: every other buy waited "Buy Tin Bar first: its price is held" until it aged
        -- out, the visit stuck): a held price whose want is gone is let go at once
        if quote and not pending and not B.want(quote.want) then
            quote = nil
            FS.game.houseCancelPrice()
        end
        local left = FS.ask('House checks', 'left') or 0
        local busy = pending or (quote and not quote.total)
        for _, e in ipairs(B.wants()) do
            local b = B.plan(e)
            if b.step == 'none' then
                B.pass(e.item, b.why, b, e.quiet or not B.funded(e))               -- AH-29b: quiet while unfunded
                b = B.plan(e)
            end
            local key = 'buy:' .. e.id
            keep[key] = true
            local wait, working          -- UI-28b: what of it is the house at work (the To do's working look)
            if not B.READY[b.step] then
                if b.step == 'pricing' then working = {words = B.WORDS.pricing(b)} end
                wait = b.step == 'passed' and (b.why .. ': next visit')
                    or b.step == 'gold' and ('Waits for gold: ' .. tostring(b.why))
                    or b.step == 'poor' and ('Waits for gold: ' .. money(b.total or 0) .. ', you have ' .. money(FS.game.money()))
                    or b.step == 'bought' and 'Bought: on its way by mail (AH-49)'
                    or b.step == 'pricing' and 'the house is answering the price'
                    or 'not now'
            elseif scanning() then
                wait = 'Scanning the house: ' .. B.STAY
                working = FS.ask('House checks', 'working') or {words = 'Scanning the house...'}
            elseif left > 0 then
                wait = string.format('Checking prices at the house first... %d left (AH-27)', left)
                working = FS.ask('House checks', 'working')
            elseif busy then
                local p = pending or quote
                wait = string.format('Waiting for the house: %s (%d s)', nameOf(p.key), math.max(0, math.floor(now() - (p.actedAt or p.at or now()))))
                working = {words = wait}
            elseif sellsFirst() then wait = 'Posting first: the sales pay for the buys (AH-04)'
            elseif quote and quote.total and quote.want ~= e.id then                 -- Q-AH-29: one price held at a time
                wait = string.format('Buy %s first: its price is held', nameOf(quote.key))
            end
            local tip = {tostring(e.why or 'For your list')}
            if B.anyPrice(e) then tip[#tip + 1] = 'Crafting Mode: bought at the house\'s price, cheapest first (CITY-21d)'
            elseif b.cap then tip[#tip + 1] = string.format('Your limit: %s each%s', money(b.cap), b.usual and (', usually ' .. money(b.usual)) or '') end
            local pd = B.passed(e.item)
            if pd and pd.detail then tip[#tip + 1] = pd.detail end
            if not pd then tip[#tip + 1] = 'Right-click: Skip this visit'                          -- AH-25a
            elseif pd.why == B.SKIPPED then tip[#tip + 1] = 'Right-click: Buy it after all' end
            B:need(key, {words = B.WORDS[b.step](b), urgency = 'now', why = table.concat(tip, '\n'), wait = wait,
                         anyMode = e.anyMode, working = wait and working or nil})                      -- MONEY-13e, UI-28b
        end
    else
        B.showAway()
    end
    for key in pairs(B.shown) do if not keep[key] then B:drop(key) end end
    B.shown = keep
    -- Gold weighs what the wants cost: a want come or gone asks it to plan again
    local sig = {}
    for _, e in ipairs(B.wants()) do                       -- AH-25a: his skip takes its gold back (spend leaves it out)
        sig[#sig + 1] = e.id .. 'x' .. e.count .. ':' .. tostring(e.minutes) .. (B.skippedByHim(e.item) and ':skip' or '')
    end
    sig = table.concat(sig, ',')
    if sig ~= B.spendSig then
        B.spendSig = sig
        B:announce('spendChanged')
    end
end

-- GEAR-32 (11-13): a gear piece is one auction, bought only at the house or a short walk away (400 yd, ours).
B.GEAR_REACH = 400
-- The auctioneer of his side nearest him within reach (AH-63): npc, yards, the town's reach (CITY-20)
function B.houseNear()
    local best, bestYd
    local reach = (FS.setting('Travel', 'townYards') or 300) * 4
    for _, id in ipairs(FS.ask('World', 'places', 'house') or {}) do
        local n = FS.ask('World', 'npc', id)
        local yd = n and n.map and not FS.ask('Auction', 'neutral', n.name) and FS.ask('Travel', 'yards', n)    -- AH-63
        if yd and yd <= math.max(reach, B.GEAR_REACH) and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
    end
    return best, bestYd, reach
end
-- OTHER-11ab: what of where he stands the rows away from the house read: the house nearest him and whether it is within
-- a gear piece's reach and the town's
function B.placeSig()
    if not FS.ask('Travel', 'inTown') then return 'away' end
    local best, yd, reach = B.houseNear()
    if not best then return 'none' end
    return tostring(best.id) .. ':' .. (yd <= B.GEAR_REACH and '1' or '0') .. (yd <= reach and '1' or '0')
end
function B.showAway()
    B:drop('house')
    if not FS.ask('Travel', 'inTown') then return end
    local best, bestYd, reach = B.houseNear()
    if not best then return end
    local list, urgency = {}, 'someday'
    local unchecked = 0
    local anyMode = true                                    -- MONEY-13e: the trip shows in every mode when all of it does
    -- CITY-21c (11-29, Tidwell in Crafting Mode with "nothing to do": his Bronze Shortsword waited on 4 Bronze Bars to buy
    -- at the house, no check of the house's within the hour, so no row): in Crafting Mode a part the push's crafts buy at
    -- the house is a trip of its own; the house's check runs there first, and the buy stays within its limit
    local pushing = FS.ask('Crafting', 'on') == true and FS.ask('Crafting', 'crafter') == FS.game.me()
    local helping = FS.ask('Crafting', 'on') == true and not pushing                 -- JOURNEY-07g: a maker's buys
    for _, e in ipairs(B.wants()) do
        local c = check(e.item, B.LIVE)
        local cap = B.cap(e)
        local far = bestYd > (e.gear and B.GEAR_REACH or reach)                                  -- GEAR-32
        local ok = not far and not e.atHouseOnly and not B.passed(e.item) and not FS.ask('Bought', 'recent', e.item)
            and B.funded(e)
        if ok and c and cap and B.within(e, c, cap, e.count) > 0 then
            list[#list + 1] = e
            anyMode = anyMode and e.anyMode == true
            if B.RANK[e.urgency] < B.RANK[urgency] then urgency = e.urgency end
        elseif ok and not c and (pushing or (helping and e.by == 'Job board')) and e.part then   -- the push's only
            list[#list + 1] = e
            anyMode = anyMode and e.anyMode == true
            unchecked = unchecked + 1
            if B.RANK.soon < B.RANK[urgency] then urgency = 'soon' end
        end
    end
    if #list == 0 then return end
    local names = {}
    for _, e in ipairs(list) do names[#names + 1] = e.count .. ' ' .. nameOf(e.item) .. ': ' .. tostring(e.why or '') end
    local why = unchecked > 0 and 'For the push: the price is checked at the house first, and bought within its limit (CITY-21c):\n'
        or 'The house listed these at your price within the hour (CITY-20):\n'
    B:need('house', {words = 'Buy ' .. #list .. (#list == 1 and ' thing' or ' things') .. ' at the house', urgency = urgency,
                     why = why .. table.concat(names, '\n'), anyMode = anyMode or nil,
                     place = {map = best.map, x = best.x, y = best.y, name = best.name, npc = best.id}})
end

------------------------------------------------------------------------------------------------------- the price
-- Q-AH-28, Q-AH-29: one price request at a time, a held one cancelled first (never while a confirm is in flight).
function B.askPrice(e, b, how)
    if pending and how ~= 'chain' then return false end
    if quote and how ~= 'chain' then FS.game.houseCancelPrice() end      -- Q-SEC-04: a chained one never cancels
    local q = {key = e.item, id = FS.game.itemId(e.item), qty = b.n, at = now(), cap = b.cap, want = e.id, how = how,
               usual = b.usual}
    quote = q
    if not FS.game.houseAskPrice(q.id, q.qty) then
        if quote == q then quote = nil end
        return false
    end
    -- Q-AH-28: unanswered after 6 s it is let go; AH-51: three a visit asked by his press and the item waits
    B:after(B.QUOTE_WAIT, function()
        if quote ~= q or q.total then return end
        quote = nil
        FS.game.houseCancelPrice()
        if q.how ~= 'chain' then
            local v = visit()
            v.noQuote[q.key] = (v.noQuote[q.key] or 0) + 1
            if v.noQuote[q.key] >= B.NO_QUOTE then B.pass(q.key, 'the house never answered the price') end
        end
        changed()
        B.show()
    end, 'price wait')
    return true
end

-- AH-52, Q-AH-28: a quoted price over the cap is cancelled before anything is spent; the quote stands for the visit.
function B.onPrice(unit, total)
    local q = quote
    unit, total = tonumber(unit), tonumber(total)
    if not q or q.total or not unit then return end
    if q.cap and unit > q.cap then
        quote = nil
        FS.game.houseCancelPrice()
        FS.game.houseHideBuyDialog()
        visit().quoted[q.key] = {unit = unit, qty = q.qty, at = stamp()}                 -- Q-AH-30: what can be had
        local e = B.want(q.want)
        B.pass(q.key, 'too dear', {low = unit, cap = q.cap, usual = q.usual}, e and (e.quiet or not B.funded(e)))
        changed()
        B.show()
        return
    end
    q.unit, q.total, q.at = unit, total or unit * q.qty, now()
    local gen = q.at
    B:after(B.QUOTE_AGE, function()                                                     -- Q-AH-28: stale after 60 s
        if quote == q and q.at == gen and not pending then
            quote = nil
            FS.game.houseCancelPrice()
            changed()
            B.show()
        end
    end, 'price age')
    changed()
    B.show()
end

-- Q-AH-30: the price gone: the item is searched again before the next price; twice a visit and it waits.
function B.onUnavailable()
    local q = quote
    quote = nil
    if not q then return end
    local v = visit()
    v.unavailable[q.key] = (v.unavailable[q.key] or 0) + 1
    stale[q.key] = true
    if v.unavailable[q.key] >= B.UNAVAILABLE then B.pass(q.key, 'the price shown is gone each time') end
    changed()
    B.show()
end

---------------------------------------------------------------------------------------------- purchases and bids
-- A purchase answered: counted once, whichever signal came first (Q-AH-34). Bought keeps it on its way by mail (AH-48).
function B.settle(p)
    if p.settled then return false end
    p.settled, p.over = true, true
    if p.log then p.log.outcome = 'won' end
    if pending == p then pending = nil end
    if p.auction then visit().dead[tostring(p.auction)] = true end                        -- Q-AH-32
    if quote and quote.key == p.key then quote = nil end
    chainedAt = nil                                                                      -- Q-SEC-04: the chain held
    B:announce('bought', {item = p.key, n = p.n, total = p.total, unit = p.unit, by = p.by, want = p.want, flip = p.flip,
                          auction = p.auction, bags = p.bags})
    say(string.format('Bought %d %s for %s. It arrives by mail.', p.n, p.name, money(p.total)))   -- AH-64: bought says so
    changed()
    B.show()
    return true
end

-- Q-SEC-04: a purchase failing within 3 s of a chained price ask (or that ask blocked) stops the chain for good.
function B.chainFailed()
    if not (chainedAt and now() - chainedAt <= B.CHAIN_FAIL) then return false end
    chainedAt = nil
    quirks().noChain = true
    if quote and quote.how == 'chain' then quote = nil; FS.game.houseCancelPrice() end
    say('A purchase failed just after the next price was asked on the same press: one price a press from now on.')
    return true
end

-- A purchase or bid that did not go: AH-51: refused twice and the item waits for the next visit.
function B.failed(p, why)
    if p.settled or p.over then return end
    p.over = true
    if p.log then p.log.outcome = tostring(why) end
    -- 11-29: the house took it as a bid and no win came: said once, and no item auction again this visit
    if p.kind == 'bid' and p.bidPlaced then
        visit().noBid = {at = FS.game.time(), item = p.key}
        say(string.format('%s went in as a BID, not a buyout (the Bids tab at the house shows it). No more item auctions this '
            .. 'visit; Send debug so it can be fixed.', tostring(p.name)))
    end
    if pending == p then pending = nil end
    if quote and quote.key == p.key then quote = nil end
    if p.kind == 'buy' then B.chainFailed(); stale[p.key] = true end                    -- looked at again on the next press
    if p.auction then visit().dead[tostring(p.auction)] = true end                        -- Q-AH-32: never bid on twice
    local v = visit()
    v.refused[p.key] = (v.refused[p.key] or 0) + 1
    if v.refused[p.key] >= B.REFUSED then
        B.pass(p.key, 'refused twice')
    else
        note(string.format('%s: %s%s.', p.name, tostring(why), p.kind == 'bid' and '; looking at the next one' or ''),
            string.format('%s (%s)', p.name, tostring(why)))
    end
    changed()
    B.show()
end

local function inBags(item) return FS.ask('Characters', 'count', item, 'bags') or 0 end

-- Q-AH-28: the confirm, only inside his press; Q-SEC-04: the next buy's price asked on the same press.
function B.confirm(e, b)
    local p = {kind = 'buy', key = e.item, id = FS.game.itemId(e.item), n = b.n, total = b.total, unit = b.unit, name = b.name,
               want = e.id, by = e.by, flip = e.flip, actedAt = now(), at = now(), bags = inBags(e.item)}
    pending, lastBuy = p, p
    B:after(B.BUY_WAIT, function()
        if pending == p then p.timedOut = true; B.failed(p, 'no answer from the house') end
    end, 'buy wait')
    local ok = FS.game.houseConfirmBuy(p.id, p.n)
    if p.over then return end
    if not ok then B.failed(p, 'the house refused the purchase'); return end
    B.quoteNext(p)
    B.show()
end

-- Q-SEC-04 (11-19: "had to press some buttons at the auction house a bunch of times"): the press that buys also asked
-- the next buy's price. Answered 11-29 (his debug: each Silver Bar confirm with the Iron Bars' price on the same click
-- came back AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED and AUCTION_CANCELED, the purchase lost, the price never answered,
-- 10 s of nothing, then "refused twice"): the house takes one request a click; the next price is asked on its own press
-- once the purchase is answered. Kept for the record, never run.
B.CHAIN = false
function B.quoteNext(p)
    if not B.CHAIN or quirks().noChain then return false end
    for _, e in ipairs(B.wants()) do
        if e.item ~= p.key and not B.passed(e.item) and not FS.ask('Bought', 'recent', e.item) then
            local nb = B.plan(e)
            if nb.step ~= 'quote' then return false end
            if (nb.total or 0) > FS.game.money() - (p.total or 0) then return false end
            quote = nil
            if not B.askPrice(e, nb, 'chain') then return false end
            chainedAt = now()
            return true
        end
    end
    return false
end

-- Q-AH-31..35: a bid at the buyout takes the whole auction, only inside his press; one at a time (Q-AH-33).
function B.bid(e, b)
    local p = {kind = 'bid', key = e.item, id = FS.game.itemId(e.item), n = b.n, total = b.total, unit = b.unit,
               auction = b.auction, name = b.name, want = e.id, by = e.by, flip = e.flip, actedAt = now(), at = now(),
               bags = inBags(e.item)}
    pending = p
    bids[#bids + 1] = p
    while #bids > 50 do table.remove(bids, 1) end
    B:after(B.BID_WAIT, function() if pending == p and not p.settled then B.failed(p, 'no answer from the house') end end, 'bid wait')
    -- 11-29 (he saw bids instead of buyouts): every purchase of an item auction is kept for Send debug, with what the house
    -- listed and what it answered
    local s = B:charSaved()
    s.bidLog = type(s.bidLog) == 'table' and s.bidLog or {}
    local r = b.row or {}
    p.log = {at = FS.game.time(), item = p.key, name = p.name, auction = p.auction, sent = p.total, rowQty = r.qty,
             each = r.each, rowPrice = r.price, rowTotal = r.total, listed = r.listed, said = {}}
    table.insert(s.bidLog, p.log)
    while #s.bidLog > 20 do table.remove(s.bidLog, 1) end
    local ok = FS.game.houseBid(p.auction, p.total)
    if p.over then return end
    if not ok then B.failed(p, 'the house refused the bid'); return end
    B.show()
end

-- Q-AH-34, Q-AH-35: an error waits 3 s for its "You won" before the bid counts as refused.
function B.bidError(p)
    if not p or p.settled or p.over or p.errored then return end
    p.errored = now()
    B:after(B.BID_ERROR_WAIT, function() if pending == p and not p.settled then B.failed(p, 'the auction was gone') end end, 'bid error')
end
-- Q-AH-34: the won name is the bid's item, its roll's name included ("Cutlass of the Bear").
local function wonIs(msg, name)
    local won = FS.game.auctionWonName(msg)
    return won ~= nil and name ~= nil and (won == name or won:sub(1, #name + 1) == name .. ' ')
end

----------------------------------------------------------------------------------------------------------- press
-- One press, one step (AH-53): a search, a price, a purchase or a bid. Q-SEC-02: the price and the purchase only here.
function B.press(key)
    if not open then say('Go to the auction house first: the arrow points to it.'); return end
    if scanning() then say(B.STAY .. '.'); return end                                    -- AH-34
    if (FS.ask('House checks', 'left') or 0) > 0 then return end                        -- AH-27: the checks first
    if pending or (quote and not quote.total) then return end                            -- AH-50: one at a time
    if sellsFirst() then return end                                                      -- AH-04
    local id = tostring(key or ''):match('^buy:(.+)$')
    local e = id and B.want(id)
    if not e then B.show(); return end
    if quote and quote.total and quote.want ~= e.id then return end                     -- Q-AH-29: the held price first
    local b = B.plan(e)
    if b.step == 'search' then                                                           -- AH-53
        B:announce('checkFirst', e.item)
    elseif b.step == 'quote' then
        B.askPrice(e, b, 'press')
    elseif b.step == 'buy' then
        B.confirm(e, b)
        return
    elseif b.step == 'bid' then
        B.bid(e, b)
        return
    elseif b.step == 'none' then
        B.pass(e.item, b.why, b, e.quiet or not B.funded(e))
    end
    changed()
    B.show()
end

---------------------------------------------------------------------------------------------------------- events
B:listen('AUCTION_HOUSE_SHOW', function()
    open = FS.ask('Auction', 'houseOpen') == true                                         -- AH-63: never a neutral house
    quote, pending, stale = nil, nil, {}
    if not open then return end
    local v = visit()
    if v.last and stamp() - v.last > B.VISIT_GAP then B.visitOver() end                  -- CITY-08g
    changed()
    B.show()
end)
B:listen('AUCTION_HOUSE_CLOSED', function()
    if not open then return end
    open = false
    if quote and not pending then FS.game.houseCancelPrice() end
    if pending then pending.over = true end
    quote, pending = nil, nil
    visit().last = stamp()
    changed()
    B.show()
end)
-- OTHER-11ab (12-05, "stuttter, its bad in the big city": each 25 yd step in Stormwind worked every module's house buys out again
-- for these rows, ~2 ms in the test game, ~30 ms in his): away from the house a step shows them again only when what they
-- read of where he stands moved (B.placeSig); at the house as before
local placeWas
B:listen('Travel.changed', function(inTown)                                               -- CITY-08g
    if inTown == false then B.visitOver() end
    if FS.fieldRest() then return end                                                   -- OTHER-11e: every step
    if not open then
        local sig = B.placeSig()
        if sig == placeWas then return end
        placeWas = sig
    end
    FS.queue(B, 'show', B.show)                                                          -- OTHER-11x: in the queue
end)
B:listen('House checks.checked', function(key)
    if key then stale[tostring(key)] = nil end
    changed()
    B:announce('spendChanged')                                                           -- Gold weighs the live cost
    B.show()
end)
-- 11-29 (his game: 12-31 ms inside Gold's news): the gold plan and the bags show again in the queue, once a frame
local showQueued = false
local function showSoon()
    if showQueued then return end
    showQueued = true
    B:task(function() showQueued = false; B.show(); return nil end, {label = 'show'})
end
for _, ev in ipairs({'House checks.started', 'House checks.stopped', 'House checks.searching', 'Auction.scanStarted',
                     'Auction.scanned', 'Auction.scanStopped', 'Selling.posted', 'Core.ready'}) do
    B:listen(ev, function() changed(); B.show() end)
end
-- OTHER-11q (12-02: at a vendor each sale's bag read made the house's buys again): away from the house a burst of changes is
-- followed once, a second after it ends; at the house at once
B.SETTLE = 1
for _, ev in ipairs({'Characters.bags', 'Gold.plan'}) do
    B:listen(ev, function()                -- 11-30 (his stutter): out of a town one a while (FS.calm)
        if ev == 'Characters.bags' and FS.inField() then return FS.calm(B, 'bags', function() changed(); showSoon() end) end
        -- the gold plan is itself settled (Gold's G.SETTLE): its news is followed at once
        if ev == 'Gold.plan' or FS.game.framesShown(FS.game.HOUSE_FRAMES) then changed(); showSoon(); return end
        FS.settle(B, 'show', B.SETTLE, function() changed(); showSoon() end)
    end)
end
B:listen('Bought.changed', function() changed(); B:announce('spendChanged'); B.show() end)
-- AH-39, Q-AH-16: a search unanswered three times leaves the buy for the next visit.
B:listen('House checks.unanswered', function(key)
    for _, e in ipairs(B.wants()) do
        if e.item == tostring(key) then B.pass(e.item, 'the house gave no answer', nil, e.quiet or not B.funded(e)); break end
    end
    changed()
    B.show()
end)
B:listen('PLAYER_MONEY', function() changed(); if open then B.show() end end)

B:listen('COMMODITY_PRICE_UPDATED', B.onPrice)
B:listen('COMMODITY_PRICE_UNAVAILABLE', B.onUnavailable)
-- AH-48: a purchase counts as held at once, even after its wait ran out, so it is never bought twice.
B:listen('COMMODITY_PURCHASE_SUCCEEDED', function()
    local p = pending
    if not (p and p.kind == 'buy') and lastBuy and lastBuy.timedOut and now() - lastBuy.actedAt <= B.WON_SPAN then p = lastBuy end
    if p and p.kind == 'buy' then B.settle(p) end
end)
B:listen('COMMODITY_PURCHASE_FAILED', function()
    local p = pending
    if p and p.kind == 'buy' then B.failed(p, 'the purchase failed (someone may have bought them first)') end
end)
-- Q-AH-33, Q-AH-34: a win counts by whichever signal comes first, a late one too.
B:listen('AUCTION_HOUSE_PURCHASE_COMPLETED', function(auction)
    for i = #bids, 1, -1 do
        local p = bids[i]
        if p.auction == tonumber(auction) and not p.settled then B.settle(p); return end
    end
end)
B:listen('CHAT_MSG_SYSTEM', function(msg)
    -- 11-29 read-out: what the house says in the seconds after a purchase of ours, and whether it called it a bid
    local last = bids[#bids]
    if last and last.log and now() - (last.at or 0) <= 15 and #last.log.said < 6 then
        last.log.said[#last.log.said + 1] = tostring(msg)
        if msg == FS.game.auctionBidPlacedText() and not last.settled then last.bidPlaced = true end
    end
    if not FS.game.auctionWonName(msg) then return end
    for i = #bids, 1, -1 do
        local p = bids[i]
        if not p.settled and wonIs(msg, p.name) and now() - (p.at or 0) <= B.WON_SPAN then B.settle(p); return end
    end
end)
B:listen('UI_ERROR_MESSAGE', function(_, msg)
    local last = bids[#bids]
    if last and last.log and now() - (last.at or 0) <= 15 and #last.log.said < 6 then last.log.said[#last.log.said + 1] = 'error: ' .. tostring(msg) end
    local p = pending
    if p and p.kind == 'bid' and FS.game.isBidError(msg) then B.bidError(p) end
end)
B:listen('AUCTION_HOUSE_SHOW_ERROR', function()
    local p = pending
    if p and p.kind == 'bid' then B.bidError(p) end
end)
-- Q-SEC-02, Q-SEC-04: a chained price ask the game refused stops the chain for good.
B:listen('ADDON_ACTION_BLOCKED', function(addon, fn)
    if tostring(addon) ~= FS.name then return end
    local f = tostring(fn)
    if (f:find('CommoditiesPurchase', 1, true) or f:find('UNKNOWN', 1, true)) and quote and quote.how == 'chain' then
        chainedAt = chainedAt or now()
        B.chainFailed()
    end
end)
B:listen('Director.pressed', function(owner, key)
    if owner ~= 'Buying' then return end
    if key == 'house' then say('Go to the auction house first: the arrow points to it.'); return end
    B.press(key)
end)
-- AH-25, AH-57 (as Selling's 'Selling panel.skip'): his click on a buy leaves it for this visit, its row greyed in place
-- "skipped by you: next visit"; a second click brings it back (rows never vanish on a click). His own skip is never
-- said again at closing (quiet). A price held for it is let go, never while a purchase is in flight (Q-AH-29).
-- True once skipped, false once brought back.
function B.skip(item)
    local k = tostring(item)
    local v = visit()
    local now
    if v.passed[k] and v.passed[k].why == B.SKIPPED then
        v.passed[k] = nil
        changed()
        now = false
    else
        now = B.pass(k, B.SKIPPED, nil, true)
        if now and quote and quote.key == k and not pending then
            FS.game.houseCancelPrice()
            quote = nil
        end
    end
    B.show()
    return now
end
B:listen('Buying panel.skip', function(item) B.skip(item) end)
function B.skippedByHim(item)
    local p = B.passed(item)
    return p ~= nil and p.why == B.SKIPPED
end
-- AH-25a (12-17: "we need to be able in the auction house to like skip buying things you recommend like bags or weapons,
-- temporarily. maybe a right click option > skip?"): at the house a buy row's right-click offers "Skip this visit" (AH-25,
-- greyed in place "skipped by you, next visit"), and on his skipped row "Buy it after all". A visit ends when he leaves
-- town, or opens the house again 30 minutes after closing it (CITY-08g). What he skipped is not searched, and holds no
-- gold from the visit's other buys.
local function rowWant(key)
    local id = tostring(key or ''):match('^buy:(.+)$')
    return id and B.want(id) or nil
end
B:answer('rowMenu', function(row)
    if not open or type(row) ~= 'table' or row.owner ~= B.name then return nil end
    local e = rowWant(row.key)
    if not e then return nil end
    local p = B.passed(e.item)
    if p and p.why ~= B.SKIPPED then return nil end                  -- passed for its own reason this visit (AH-57)
    return {title = {nameOf(e.item)},
            items = {p and {words = 'Buy it after all', id = 'unskip'} or {words = 'Skip this visit', id = 'skip'}}}
end)
B:listen('Companion.rowMenuPick', function(by, owner, key, choice)
    if by ~= B.name or owner ~= B.name or not open then return end
    local e = rowWant(key)
    if not e then return end
    local skipped = B.skippedByHim(e.item)
    if (choice == 'skip' and not skipped and not B.passed(e.item)) or (choice == 'unskip' and skipped) then
        local now = B.skip(e.item)
        if now then
            say(string.format('Skipped: %s, until your next visit to the house (AH-25a). Right-click it for Buy it after all.',
                nameOf(e.item)))
        elseif now == false then
            say(nameOf(e.item) .. ': back on your buys.')
        end
    end
end)

------------------------------------------------------------------------------------------------------------ asks
B:answer('wants', function() return B.wants() end)
B:answer('refusal', function(w) return type(w) == 'table' and B.refusal(w) or nil end)   -- why a want is never bought
B:answer('plan', function(id) local e = B.want(id); return e and B.plan(e) or nil end)
B:answer('limit', function(item, part) return B.needLimit(item, part) end)       -- AH-43's limit, for a module's maxUnit
B:answer('passed', B.passed)
B:answer('quoted', function(item) return visit().quoted[tostring(item)] end)
-- AH-33, AH-41: a price or purchase in flight is busy; a row his press can do is waiting.
B:answer('houseWork', function()
    if not open then return nil end
    if pending or (quote and not quote.total) then return 'busy' end
    for _, e in ipairs(B.wants()) do
        if B.READY[B.plan(e).step] then return 'waiting' end
    end
    return nil
end)
B:answer('debug', function()
    local out = {open = open, quote = quote and (quote.key .. ' x' .. tostring(quote.qty) .. (quote.total and (' priced '
                     .. tostring(quote.total)) or ' asking') .. (B.want(quote.want) and '' or ' (its want is gone)')),
                 pending = pending and pending.key,
                 noChain = quirks().noChain, wants = {}, rejected = rejected}
    for _, e in ipairs(B.wants()) do out.wants[#out.wants + 1] = e.id .. ' x' .. e.count .. ': ' .. tostring(B.plan(e).step) end
    local s = B:charSaved() or {}
    out.bids = s.bidLog                                                    -- 11-29: every item-auction purchase, as sent
    out.noBid = s.visit and s.visit.noBid
    return out
end)

B.def.off = function()
    if pending then pending.over = true end
    open, quote, pending = false, nil, nil
    for key in pairs(B.shown) do B:drop(key) end
    B.shown = {}
    B:drop('house')
end
