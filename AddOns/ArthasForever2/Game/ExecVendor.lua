-- ExecVendor: at an open vendor. Junk sells a stack at a time (SELL-13..16), buys go in the vendor's
-- lots (Q-VEND-02..04), the ready-to-fight buys buy themselves when the vendor opens (FIGHT-13), and
-- repairs run on their own (FIGHT-38).
local _, NS = ...
local G, U, A = NS.Game, NS.U, NS.Act
local V = {noAuto = {}, said = {}, bought = {}}
NS.ExecVendor = V

V.SELL_GAP = 0.25       -- SELL-14, Q-VEND-07: one stack every 0.25 s, each re-checked (all in one frame crashed the client)
V.BUY_GAP = 0.5         -- Q-VEND-03: one purchase every 0.5 s
V.REFUSE_WINDOW = 1.5   -- Q-VEND-03, Q-VEND-10: an error this soon after is the vendor's answer
V.REPAIR_AFTER = 0.2    -- Q-VEND-12
V.BUY_AFTER = 0.6       -- Q-VEND-13

local REFUSAL = "The merchant doesn't want that item."
local function errorText(a, b) return type(b) == 'string' and b or (type(a) == 'string' and a or '') end   -- Q-EVT-14
local function isRefusal(text)
    local want = type(ERR_VENDOR_DOESNT_BUY) == 'string' and ERR_VENDOR_DOESNT_BUY or REFUSAL
    return text == want or text:lower():find("doesn't want that item", 1, true) ~= nil
end

-- SELL-08, Q-VEND-10: a refusal is saved by item; never junk again, no vendor price, a chat line names it.
function V.refuse(s)
    if not NS.store then return end
    local id = tostring(U.itemId(s.item) or s.item)
    local flags = U.copy(NS.store:get('item', id) or {})
    flags.refuse = true
    NS.store:set('item', id, flags)
    A.say(tostring(s.name or s.item) .. ': the vendor will not buy it. It is no longer counted as junk.')
end

---------------------------------------------------------------------------------------------------
-- Selling. One stack a step, each slot read again just before (Q-BAG-07), only while the vendor is up:
-- with no vendor a use USES the item (Q-VEND-06).
A.define{name = 'vendor-sell', window = 'merchant', events = {'BAG_UPDATE_DELAYED', 'UI_ERROR_MESSAGE'},
    poll = 'BAG_UPDATE_DELAYED', timeout = V.REFUSE_WINDOW, retries = 1,
    check = function(s)
        if not A.up('merchant') then return false, A.CLOSED.merchant end
        if A.refused(s.item) then return false, 'refused' end
        if NS.Visit.isSkipped('sell', s.item) then return false, 'taken out' end      -- SELL-09
        local bag, slot = A.fromSplit(s)
        if not bag then return false, 'not split' end
        local it = A.slot(bag, slot)
        if not it or it.key ~= s.item then return false, 'moved' end
        if it.locked then return false, 'locked' end
        if it.count > s.count then return false, 'more than planned' end
        s.bag, s.slot, s.from = bag, slot, nil
        return true
    end,
    act = function(s)
        s.at = A.clock()
        G.call('C_Container.UseContainerItem', s.bag, s.slot)
    end,
    confirm = function(s, event, a, b)
        if event == 'UI_ERROR_MESSAGE' then
            if isRefusal(errorText(a, b)) and A.clock() - (s.at or 0) <= V.REFUSE_WINDOW then
                V.refuse(s)
                return false, 'refused'
            end
            return nil
        end
        local it = A.slot(s.bag, s.slot)
        if not it or it.key ~= s.item then return true end
    end,
    say = function(s, why) return 'Could not sell ' .. tostring(s.name) .. ' (' .. why .. ').' end,
}

-- The game's Sell Junk sells every grey at once (SELL-15, Q-VEND-09).
A.define{name = 'vendor-greys', window = 'merchant', events = {'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 2, retries = 0,
    check = function()
        if not A.up('merchant') then return false, A.CLOSED.merchant end
        return true
    end,
    act = function() G.call('C_MerchantFrame.SellAllJunkItems') end,
    confirm = function(s)
        for _, g in ipairs(s.slots) do
            local it = A.slot(g.bag, g.slot)
            if it and it.key == g.item then return nil end
        end
        return true
    end,
    say = function(_, why) return 'The game\'s Sell Junk did not answer (' .. why .. '); the greys sell one by one.' end,
}

-- Why a grey in the bags is not sold: clicked out this visit, or the plan's own reason for it.
local function keptWhy(bag, slot, key)
    if NS.Visit.isSkipped('sell', key) then return 'you kept it this visit' end
    local st = NS.plan and NS.plan.stacks and NS.plan.stacks[tostring(A.me()) .. '|bags|' .. bag .. '|' .. slot]
    for _, p in ipairs(st and st.parts or {}) do
        if p.fate ~= 'vendor' and p.why then return tostring(p.why) end
    end
    return 'not on the sell list'
end

-- Every grey in the bags that a vendor buys is on this row, whole, and none was taken out (SELL-15).
-- Else nil and why the game's Sell Junk is not used (SELL-15a), or nil alone with no grey to sell.
function V.greysAllJunk(jobs)
    local planned = {}
    for _, j in ipairs(jobs) do
        local s = j.step
        if j.name == 'vendor-sell' and not s.from then planned[s.bag .. ':' .. s.slot] = s end
    end
    local slots, loading = {}, false
    for _, bag in ipairs(A.bags()) do
        for slot = 1, A.size(bag) do
            local it = A.slot(bag, slot)
            local info = it and A.info(it.key)
            if it and not info then loading = true end                  -- never on a guess
            if info then
                if info.quality == 0 and (info.sell or 0) > 0 and not A.refused(it.key) then
                    local s = planned[bag .. ':' .. slot]
                    local name = tostring(info.name or it.key)
                    if not s or s.item ~= it.key then return nil, name .. ' stays (' .. keptWhy(bag, slot, it.key) .. ')' end
                    if s.count ~= it.count then return nil, 'only part of your ' .. name .. ' is sold' end
                    slots[#slots + 1] = {bag = bag, slot = slot, item = it.key}
                end
            end
        end
    end
    if #slots == 0 then return nil end
    if loading then return nil, 'an item in your bags is still loading' end
    if not (C_MerchantFrame and C_MerchantFrame.SellAllJunkItems) then return nil, 'this game has no Sell Junk' end
    return slots
end

-- The sale's steps: stacks in the bags, not taken out this visit. Part of a stack is split off first.
local function sellJobs(row)
    local jobs = {}
    for _, s in ipairs(row.steps or {}) do
        local _, place, bag, slot = A.parse(s.stack)
        -- BAG-33, SELL-09a: what he ticked into his bin is never sold, even before the plan has caught up
        if place == 'bags' and not NS.Visit.isSkipped('sell', s.item) and not A.refused(s.item)
            and not (NS.Hold and NS.Hold.isHeld(s.item)) then
            local step = {stack = s.stack, item = s.item, name = s.name, count = s.count, bag = bag, slot = slot, value = s.value}
            local it = A.slot(bag, slot)
            if it and it.key == s.item and it.count > s.count then
                local sp = {item = s.item, name = s.name, count = s.count, bag = bag, slot = slot, window = 'merchant'}
                jobs[#jobs + 1] = {name = 'split', step = sp}
                step.from = sp
            end
            jobs[#jobs + 1] = {name = 'vendor-sell', step = step}
        end
    end
    return jobs
end

local function sold(r)
    local n, worth, greys = 0, 0, 0
    for _, j in ipairs(r.jobs) do
        if j.result == 'done' and j.name == 'vendor-sell' then n = n + 1; worth = worth + (j.step.value or 0) end
        if j.result == 'done' and j.name == 'vendor-greys' then greys = #j.step.slots end
    end
    local tail = r.halt == A.CLOSED.merchant and '; the vendor closed.' or '.'
    local money = worth > 0 and (' for about ' .. U.money(worth)) or ''
    if greys > 0 then
        -- SELL-15a: the game's Sell Junk said so, then the rest
        A.say('Sold every grey at once with the game\'s Sell Junk (' .. greys .. ' stack' .. (greys == 1 and '' or 's') .. ')'
            .. (n > 0 and (', then ' .. n .. ' stack' .. (n == 1 and '' or 's') .. ' one by one' .. money) or '') .. tail)
    elseif n > 0 then
        A.say('Sold ' .. n .. ' stack' .. (n == 1 and '' or 's') .. money .. tail)
    elseif r.halt then
        A.say('Nothing was sold' .. tail)
    end
end

local function sellPress(row)
    if not A.up('merchant') then return 'away', 'Go to ' .. tostring(row.placeName or 'a vendor') end
    if A.popupFirst(row) then return 'shown' end
    local jobs = sellJobs(row)
    if #jobs == 0 then return 'nothing', 'Nothing to sell' end
    local greys, why = V.greysAllJunk(jobs)
    if greys then table.insert(jobs, 1, {name = 'vendor-greys', step = {slots = greys}})
    elseif why then A.say('Sell Junk not used: ' .. why .. '; the greys sell one by one.') end   -- SELL-15a
    local total = #jobs
    return A.start{kind = 'vendor-sell', window = 'merchant', jobs = jobs, gap = V.SELL_GAP, ready = A.settled,
        done = sold, label = function(r) return 'Selling ' .. math.min(r.i, total) .. ' of ' .. total .. '...' end}
end

A.kind('vendor-sell', {defs = {'vendor-sell', 'vendor-greys', 'split'},
    label = function(row)
        if not A.up('merchant') then return row.title, 'ready' end
        if not A.cur then   -- SELL-16: every bags stack sold: greyed, so the button goes on before the plan counts it
            local bags, left = 0, 0
            for _, s in ipairs(row.steps or {}) do
                local _, at, bag, slot = A.parse(s.stack)
                if at == 'bags' and not NS.Visit.isSkipped('sell', s.item) and not (NS.Hold and NS.Hold.isHeld(s.item)) then
                    bags = bags + 1
                    local it = A.slot(bag, slot)
                    if it and it.key == s.item then left = left + 1 end
                end
            end
            if bags > 0 and left == 0 then return 'Sold: counting it...', 'grey' end
        end
        local n, worth = 0, 0
        for _, s in ipairs(row.steps or {}) do
            if not NS.Visit.isSkipped('sell', s.item) and not (NS.Hold and NS.Hold.isHeld(s.item)) then
                n = n + 1; worth = worth + (s.value or 0)
            end
        end
        if not A.shown['vendor-sell'] and NS.Popups and NS.Popups.show then return row.title, 'ready' end
        return 'Sell ' .. n .. (worth > 0 and (' for ' .. U.money(worth)) or ''), 'ready'
    end,
    press = sellPress,
    -- SELL-09: most worth first; a stack taken out stays in the list, marked.
    list = function(row)
        local out = {}
        for _, s in ipairs(row.steps or {}) do
            out[#out + 1] = {stack = s.stack, item = s.item, name = s.name, count = s.count, value = s.value or 0,
                skipped = NS.Visit.isSkipped('sell', s.item) or nil, why = s.why, rule = s.rule}
        end
        table.sort(out, function(a, b)
            if a.value ~= b.value then return a.value > b.value end
            return tostring(a.stack) < tostring(b.stack)
        end)
        return out
    end,
})

---------------------------------------------------------------------------------------------------
-- Buying. A merchant row: its price is for a lot (Q-VEND-01, 02); 0 with an extended cost is not for
-- gold (Q-VEND-05); numAvailable >= 0 is limited stock (Q-VEND-04).
local function rowAt(i)
    local link = G.call('GetMerchantItemLink', i)
    local key = U.itemKey(link)
    if not key then local id = G.call('GetMerchantItemID', i); key = id and tostring(id) end
    if not key then return nil end
    local info = G.call('C_MerchantFrame.GetItemInfo', i)
    local price, lot, avail, ext
    if type(info) == 'table' then
        price, lot, avail, ext = info.price, info.stackCount, info.numAvailable, info.hasExtendedCost
    else
        local _, _, p, q, n, _, _, e = G.call('GetMerchantItemInfo', i)
        price, lot, avail, ext = p, q, n, e
    end
    return {index = i, key = key, price = price or 0, lot = math.max(1, lot or 1), avail = avail or -1, ext = ext}
end
local function same(a, b)
    if a == b then return true end
    return not tostring(a):find(':', 1, true) and not tostring(b):find(':', 1, true) and U.itemId(a) == U.itemId(b)
end
function V.merchantRow(item, hint)
    local function ok(r) return r and same(r.key, item) and not (r.price == 0 and r.ext) and r.price > 0 end
    if hint then local r = rowAt(hint); if ok(r) then return r end end
    local n = G.call('GetMerchantNumItems')
    if type(n) ~= 'number' then return nil end                 -- Q-VEND-01
    for i = 1, n do
        local r = rowAt(i)
        if ok(r) then return r end
    end
end

-- Lots: what is still wanted, at most what one purchase may take (in items, Q-VEND-03), what the purse
-- covers and what the stock holds.
function V.lots(s, r)
    local left = s.count - (s.bought or 0)
    if left <= 0 then return 0 end
    local lots = math.ceil(left / r.lot)
    local most = tonumber((G.call('GetMerchantItemMaxStack', r.index))) or r.lot   -- one value (a second is tonumber's base)
    lots = math.min(lots, math.max(1, math.floor(most / r.lot)))
    lots = math.min(lots, math.floor(A.money() / r.price))
    if r.avail >= 0 then lots = math.min(lots, math.floor(r.avail / r.lot)) end
    if V.maxLots then lots = math.min(lots, V.maxLots) end
    return lots
end

A.define{name = 'vendor-buy', window = 'merchant', events = {'BAG_UPDATE_DELAYED', 'UI_ERROR_MESSAGE'},
    poll = 'BAG_UPDATE_DELAYED', timeout = 3, retries = 0,
    check = function(s)
        if not A.up('merchant') then return false, A.CLOSED.merchant end
        if s.auto and V.noAuto[s.item] then return false, 'refused before' end
        local r = V.merchantRow(s.item, s.index)
        if not r then return false, 'not sold here' end
        if (s.bought or 0) >= s.count then return false, 'bought' end
        if r.avail >= 0 and r.avail < r.lot then return false, 'sold out' end
        local lots = V.lots(s, r)
        if lots <= 0 then
            if not V.said[s.item] then
                V.said[s.item] = true
                A.say(tostring(s.name) .. ': not enough gold for ' .. (s.count - (s.bought or 0)) .. ' more at ' .. U.money(r.price / r.lot) .. ' each.')
            end
            return false, 'not enough gold'
        end
        s.index, s.lot, s.lots, s.lotPrice = r.index, r.lot, lots, r.price
        return true
    end,
    act = function(s)
        s.before, s.qty, s.at = A.count(s.item), s.lots * s.lot, A.clock()
        if NS.Hold then NS.Hold.ours = true end                  -- BAG-33: the addon's buy, not his own
        G.call('BuyMerchantItem', s.index, s.qty)                -- a count of items, a multiple of the lot (Q-VEND-03)
        if NS.Hold then NS.Hold.ours = false end
    end,
    confirm = function(s, event, a, b)
        if event == 'UI_ERROR_MESSAGE' then
            if A.clock() - (s.at or 0) > V.REFUSE_WINDOW then return nil end
            -- Q-VEND-03: refused after the call returned: it stops buying itself, later lots are halved.
            V.noAuto[s.item] = true
            if s.lots > 1 then V.maxLots = math.max(1, math.floor(s.lots / 2)) end
            s.refusal = errorText(a, b)
            return false, 'refused'
        end
        if A.count(s.item) - s.before >= s.qty then return true end
    end,
    after = function(s)
        local got = math.max(0, A.count(s.item) - (s.before or A.count(s.item)))
        if got > 0 then
            s.bought = (s.bought or 0) + got
            s.spent = (s.spent or 0) + math.floor(got / s.lot) * (s.lotPrice or 0)
        end
        s.before = nil
    end,
    say = function(s, why)
        if why == 'refused' then
            return string.format('%s: the vendor refused %d (%s). %d bought; the row stays for a press.',
                tostring(s.name), s.qty or 0, tostring(s.refusal or why), s.bought or 0)
        end
        return 'Could not buy ' .. tostring(s.name) .. ' (' .. why .. ').'
    end,
}

-- FIGHT-13a: what this vendor visit bought of each item by itself. An automatic buy never takes more of
-- an item in one visit than one planned buy asks for: a plan that does not see what was just bought
-- (11-16: a stack of 20 Bright Baubles bought three times over, and the rest of the gold on a fourth)
-- cannot empty the purse. Forgotten when the vendor closes.
V.visitBought = {}
table.insert(A.onClose.merchant, function() V.visitBought = {} end)

-- UI-04, FIGHT-14: every buy says what it is for.
local function boughtLines(r)
    for _, j in ipairs(r.jobs) do
        local s = j.step
        if (s.bought or 0) > 0 and not s.told then
            s.told = true
            if s.auto then V.visitBought[s.item] = (V.visitBought[s.item] or 0) + s.bought end
            V.bought[s.item] = true
            A.boughtNow(s.item, s.rule, s.bought)                                 -- SELL-20, BAG-34a
            A.say(string.format('Bought %d %s for %s: %s.', s.bought, tostring(s.name), U.money(s.spent or 0), tostring(s.why or 'the plan')))
        end
    end
end

local function buyJob(s, auto, index)
    return {name = 'vendor-buy', step = {item = s.item, name = s.name, count = s.count, why = s.why, auto = auto,
        index = index, rule = s.rule}, again = function(j) return (j.step.bought or 0) < j.step.count end}
end

-- Whether this open vendor may fill a planned buy: the one planned, or another at no more a unit.
local function mayBuyHere(s, r)
    if s.npc and s.npc == A.npcId('merchant') then return true end
    if s.cost and s.count and s.count > 0 then return r.price / r.lot <= s.cost / s.count end
    return false
end

-- Buys pressed at an open vendor: the steps it may fill here.
function V.buy(row, steps)
    if not A.up('merchant') then return 'away', 'Go to ' .. tostring(row.placeName or 'the vendor') end
    local jobs = {}
    for _, s in ipairs(steps) do
        local r = not s.waiting and V.merchantRow(s.item)
        if r and mayBuyHere(s, r) then jobs[#jobs + 1] = buyJob(s, false, r.index) end
    end
    if #jobs == 0 then
        -- UI-08d (11-23, the whole-process review): at the planned vendor itself, a buy it has no row for is its "no",
        -- never "Go to" the vendor he stands at
        local here = A.npcId('merchant')
        for _, s in ipairs(steps) do
            if not s.waiting and s.npc and here and tostring(s.npc) == tostring(here) then
                return 'nothing', tostring(row.placeName or 'This vendor') .. ' does not sell it now'
            end
        end
        return 'away', 'Go to ' .. tostring(row.placeName or 'the vendor')
    end
    return A.start{kind = 'vendor-buy', window = 'merchant', jobs = jobs, gap = V.BUY_GAP, ready = A.settled,
        done = boughtLines, label = function() return 'Buying...' end}
end
-- UI-49 (11-19, Ashgrove at Dolman Steelfury buying six weapons to resell one a press, each waiting on the plan: "put the
-- number we are going to buy on the button"; then "3. yes" to one press buying them all): one press buys every buy listed
-- at this vendor, and the button names how many and what
function V.stopRows(row)
    local out = {}
    for _, r in ipairs(NS.errands and NS.errands.rows or {}) do
        if r.kind == 'vendor-buy' and r.stop ~= nil and r.stop == row.stop and not r.grey then out[#out + 1] = r end
    end
    if #out == 0 then out[1] = row end
    return out
end
local function buyPress(row)
    local steps = {}
    for _, r in ipairs(V.stopRows(row)) do
        for _, s in ipairs(r.steps or {}) do steps[#steps + 1] = s end
    end
    return V.buy(row, steps)
end
function V.buyLabel(row)
    local rows = V.stopRows(row)
    if #rows > 1 then
        local names = {}
        for i, r in ipairs(rows) do
            if i <= 3 then names[#names + 1] = (tostring(r.title):gsub('^Buy ', '')) end
        end
        return string.format('Buy all %d here: %s%s', #rows, table.concat(names, ', '), #rows > 3 and ', ...' or ''), 'ready'
    end
    return row.title, 'ready'
end
A.kind('vendor-buy', {defs = {'vendor-buy'}, label = function(row) return V.buyLabel(row) end, press = buyPress})

-- The plan has counted what was bought: its bags hold what the bags hold now. Until then an automatic
-- buy waits, so nothing is bought twice; an item the plan has caught up with is let go.
function V.planCurrent()
    local plan = NS.plan
    if not plan or not plan.holdings then return false end
    local mine = plan.holdings[A.me()] or {}
    local current = true
    for item in pairs(V.bought) do
        local n = 0
        for _, h in ipairs(mine) do if h.place == 'bags' and h.item == item then n = n + h.count end end
        if n ~= A.count(item) then current = false else V.bought[item] = nil end
    end
    return current
end

-- BAG-31a: the ordinary bag slots n of an item take now: whole stacks, less the room in the bags' stacks of it.
-- An unknown stack size decides nothing (0 slots).
function V.slotsFor(item, n)
    local info = A.info(item)
    local size = info and tonumber(info.stack)
    if not size or size < 1 then return 0, 1, 0 end
    local part = 0
    for _, bag in ipairs(A.bags()) do
        if A.ordinary(bag) then
            for slot = 1, A.size(bag) do
                local it = A.slot(bag, slot)
                if it and it.key == tostring(item) then part = part + math.max(0, size - (it.count or 1)) end
            end
        end
    end
    return math.max(0, math.ceil(((n or 0) - part) / size)), size, part
end

-- FIGHT-13, Q-VEND-13: the ready-to-fight buys of the plan buy themselves at a vendor that sells them;
-- MONEY-18: the whole purse pays for them, so a buy waiting for gold still buys what the purse covers.
-- BAG-31a (11-17, Bumblewit at 1 free slot: "it told me to buy course thread and it just went off on its own"): only
-- what the bags can take now, said once; the rest waits for the room the junk's sale or the bank makes.
function V.autoBuy()
    if not A.up('merchant') or A.cur or not (NS.plan and NS.planView) or not V.planCurrent() then return false end
    local jobs = {}
    local free, short, parts = A.freeCount(), false, {}
    for _, s in ipairs(NS.Errands.steps(NS.plan, NS.planView, A.me())) do
        -- PROF-40: a profession's vendor parts buy themselves too, within the money list (the plan only
        -- gives a source the gold covers; a waiting one is not bought)
        if s.kind == 'vendor-buy' and not V.noAuto[s.item]
                and (s.tier == 'fight' or (s.rule == 'PROF-01' and not s.waiting)
                    or (s.tier == 'reagents' and not s.waiting)                     -- MONEY-02g: what the gold covers
                    or (s.topOff and not s.waiting))                                 -- FIGHT-12b: the free top-off
                and (V.visitBought[s.item] or 0) < (s.count or 0) then             -- FIGHT-13a
            local r = V.merchantRow(s.item)
            if r and mayBuyHere(s, r) and not (r.avail >= 0 and r.avail < r.lot) then
                -- FIGHT-13a: only what is left of the largest planned buy (11-17: 10, then 25, then 10 Mild
                -- Spices, each plan asking afresh)
                local left = {}
                for k, v in pairs(s) do left[k] = v end
                left.count = (s.count or 0) - (V.visitBought[s.item] or 0)
                -- the bags' stacks of it have room once for every buy of it (11-17: 10, 10 and 2 Coarse Thread
                -- each counted the same half stack)
                local _, size, part = V.slotsFor(s.item, left.count)
                local known = A.info(s.item) and tonumber(A.info(s.item).stack)
                if parts[s.item] == nil then parts[s.item] = part end
                part = parts[s.item]
                local need = known and math.max(0, math.ceil((left.count - part) / size)) or 0   -- unknown: decided on nothing
                if known and need > free then
                    left.count = free * size + part
                    need, short = free, true
                end
                if left.count > 0 then
                    local fromPart = math.min(part, left.count)
                    if known then parts[s.item] = part - fromPart + (need * size - (left.count - fromPart)) end
                    free = free - need
                    jobs[#jobs + 1] = buyJob(left, true, r.index)
                end
            end
        end
    end
    if short and not V.said['bag room'] then
        V.said['bag room'] = true
        A.say('Your bags are full: the rest of the buying here waits for room (sell your junk or bank first).')
    end
    if #jobs == 0 then return false end
    A.start{kind = 'vendor-buy', auto = true, window = 'merchant', jobs = jobs, gap = V.BUY_GAP, ready = A.settled,
        done = boughtLines, label = function() return 'Buying supplies...' end}
    return true
end

---------------------------------------------------------------------------------------------------
-- Repairs (FIGHT-37, FIGHT-38, Q-VEND-12): everything, worn and in the bags, when the purse covers it.
A.define{name = 'repair', window = 'merchant', events = {'UPDATE_INVENTORY_DURABILITY', 'PLAYER_MONEY'},
    poll = 'PLAYER_MONEY', timeout = 2, retries = 0,
    check = function(s)
        if not A.up('merchant') then return false, A.CLOSED.merchant end
        if not G.call('CanMerchantRepair') then return false, 'no repairs here' end
        local cost, can = G.call('GetRepairAllCost')
        cost = tonumber(cost) or 0
        if cost <= 0 or can == false then return false, 'nothing to repair' end
        if A.money() < cost then
            A.say('Repairs cost ' .. U.money(cost) .. ' and you have ' .. U.money(A.money()) .. ': not repaired.')
            return false, 'not enough gold'
        end
        s.cost, s.before = cost, A.money()
        return true
    end,
    act = function() G.call('RepairAllItems') end,             -- never RepairAllItems(true): the guild's gold
    confirm = function(s)
        local cost = tonumber((G.call('GetRepairAllCost'))) or 0
        if cost <= 0 or A.money() < s.before then return true end
    end,
    after = function(s, result)
        if result ~= 'done' then return end
        A.say('Repaired your gear for ' .. U.money(s.cost) .. '.')
        -- FIGHT-37a (11-23, Idlewood sent back to Kharedon 46 s after repairing there, his gloves read 29 of 30: "just
        -- repaired and its stuck on repair"): a read-out a second later of what the game still says is damaged
        A.later(1, function()
            local left = {}
            for _, slot in ipairs({1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18}) do
                local cur, max = G.call('GetInventoryItemDurability', slot)
                if type(cur) == 'number' and type(max) == 'number' and max > 0 and cur < max then
                    left[#left + 1] = string.format('slot %d %d/%d', slot, cur, max)
                end
            end
            local cost = A.up('merchant') and tonumber((G.call('GetRepairAllCost'))) or nil
            local text = (#left > 0 and ('still under full: ' .. table.concat(left, ', ')) or 'all full')
                .. (cost and ('; the repair cost now ' .. U.money(cost)) or '')
            if NS.Craft and NS.Craft.note then pcall(NS.Craft.note, 'After repair', text) end
        end)
    end,
    say = function(_, why) return 'Could not repair (' .. why .. ').' end,
}

function V.repair()
    if not (A.up('merchant') and G.call('CanMerchantRepair')) then return false end
    if (tonumber((G.call('GetRepairAllCost'))) or 0) <= 0 then return false end
    A.start{kind = 'repair', auto = true, window = 'merchant', jobs = {{name = 'repair', step = {}}},
        label = function() return 'Repairing...' end}
    return true
end

A.kind('repair', {defs = {'repair'},
    label = function(row)
        if A.up('merchant') and G.call('CanMerchantRepair') then return 'Repair', 'ready' end
        return row.title, 'ready'
    end,
    press = function(row)
        if not (A.up('merchant') and G.call('CanMerchantRepair')) then return 'away', 'Go to ' .. tostring(row.placeName or 'a repairer') end
        if V.repair() then return 'acting' end
        return 'nothing', 'Nothing to repair'
    end,
})

-- The vendor opens: repairs at 0.2 s, the supplies at 0.6 s (Q-VEND-12, Q-VEND-13), and again with
-- each new plan while it stays open (the vendor's own read may change what the plan buys here).
table.insert(A.onOpen.merchant, function()
    V.said = {}
    A.later(V.REPAIR_AFTER, V.repair)
    A.later(V.BUY_AFTER, V.autoBuy)
end)
NS.Sched.onPlan(function()
    if A.up('merchant') and not A.cur then A.later(0.1, V.autoBuy) end
end)
