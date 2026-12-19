-- ExecBank: at an open bank, one press takes the whole take list, and one press puts the whole put list
-- away, a stack a step, each move after the last has landed (BANK-10, Q-BANK-04..06, Q-BAG-07..11).
local _, NS = ...
local G, A = NS.Game, NS.Act
local B = {}
NS.ExecBank = B

B.GAP = 0.35            -- Q-BANK-06: moves sent together lose some; one at a time, about 0.35 s apart
-- BANK-10c (11-22, Tidwell at the Stormwind bank took 2, 1, 1, 1 stacks over four presses; the wait for the count that
-- followed, BANK-10b, was taken out the same day: "i don't like the confirming move stuff ... its slow"): what a press
-- left undone, and why, goes in the craft trace for Send debug.
local function moving(r)
    local K = NS.Craft
    for _, j in ipairs(r.jobs) do
        if j.result ~= 'done' and K and K.note then
            pcall(K.note, r.kind .. ' left', tostring(j.step and j.step.name) .. ': ' .. tostring(j.why or j.result))
        end
    end
end

-- BANK-12: nothing moved one way goes back the other. An item that went in and came out again (or the
-- reverse) this visit is not moved a third time: the plan is going round in circles (the 11-13 loop of
-- 20 Light Leather). One turn back stays allowed: Flint and Tinder comes out for the campfires and goes
-- back once they are made (CAMP-10).
local function turns(item, dir)
    local m = A.visit.bankMoves and A.visit.bankMoves[item]
    if not m then return 0 end
    return m.turns + ((m.last and m.last ~= dir) and 1 or 0)
end
local function moved(item, dir, rule)
    A.visit.bankMoves = A.visit.bankMoves or {}
    local m = A.visit.bankMoves[item] or {turns = 0}
    if m.last and m.last ~= dir then m.turns = m.turns + 1 end
    m.last = dir
    m.rules = m.rules or {}
    m.rules[dir] = rule                                    -- BANK-12b: whose move it was, named when one would go back
    A.visit.bankMoves[item] = m
end

-- A move landed (Q-BAG-09): a split when its slot holds the part; a whole stack when its slot changed.
local function landed(s)
    if s.refused then
        if A.clock() - (s.at or 0) >= A.WAIT then return false, 'refused' end
        return nil
    end
    if s.split or s.onto then
        local it = A.slot(s.tb, s.ts)
        local n = s.split and s.count or s.srcCount
        if it and it.key == s.item and it.count == (s.had or 0) + n and not it.locked then return true end
        return nil
    end
    local it = A.slot(s.bag, s.slot)
    if not it or it.key ~= s.item or it.count ~= s.srcCount then return true end
end

-- Whole stacks go by a use, which with the bank open moves the stack across; part of one is split onto
-- the cursor and laid in a free ordinary slot on the other side (Q-BANK-05).
-- BANK-10d (11-22, his partner's bags: 18 Refreshing Spring Water in 8 stacks of 2 and 2 slots free of 50: "you are the one
-- taking water out in stacks of very few, water stacks to 20 ... or just pull out in bigger stacks"): a move lands on a
-- stack of the same item that has room for all of it (split onto it, or the whole stack picked up and laid on it), and
-- only without one in a free slot
local function stackWithRoom(key, n, ids)
    local info = A.info(key)
    local max = tonumber(info and info.stack) or 0
    if max <= 1 then return nil end
    for _, bag in ipairs(ids) do
        for slot = 1, A.size(bag) do
            local it = A.slot(bag, slot)
            if it and it.key == key and not it.locked and it.count + n <= max then return bag, slot, it.count end
        end
    end
end
local function move(s)
    s.at = A.clock()
    if s.split then s.refused = not A.splitTo(s.bag, s.slot, s.count, s.tb, s.ts)
    elseif s.onto then s.refused = not A.pickTo(s.bag, s.slot, s.tb, s.ts)
    else G.call('C_Container.UseContainerItem', s.bag, s.slot) end
end

local function moveCheck(s, dir)
    if not A.up('bank') then return false, A.CLOSED.bank end                      -- Q-BANK-04
    if (s.split or s.onto) and s.at and not s.refused then return false, 'no answer' end   -- a late split would move twice
    if turns(s.item, dir) >= 2 then
        A.visit.loopSaid = A.visit.loopSaid or {}
        if not A.visit.loopSaid[s.item] then
            A.visit.loopSaid[s.item] = true
            A.say(tostring(s.name) .. ' went in and out of the bank already: left where it is. A rule may be wrong (/af why).')
        end
        return false, 'back and forth'
    end
    local it = A.slot(s.bag, s.slot)
    if not it or it.key ~= s.item then
        if dir == 'put' and A.count(s.item) == 0 then
            A.visit.putGone = A.visit.putGone or {}
            A.visit.putGone[s.item] = true                                         -- BANK-17
        end
        return false, 'moved'
    end
    if it.locked then return false, 'locked' end
    s.srcCount, s.split = it.count, it.count > s.count
    local tb, ts, had = stackWithRoom(s.item, s.split and s.count or it.count, dir == 'take' and A.bags() or A.bankBags())
    s.onto = tb ~= nil                                                             -- BANK-10d
    if not tb then
        if dir == 'take' then tb, ts = A.freeBagSlot() else tb, ts = A.freeBankSlot() end
    end
    if not tb then return false, dir == 'take' and 'bags full' or 'the bank is full' end    -- BANK-14, BANK-17
    s.tb, s.ts, s.had, s.refused = tb, ts, had or 0, nil
    return true
end

A.define{name = 'bank-take', window = 'bank', events = {'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 3, retries = 2,
    check = function(s) return moveCheck(s, 'take') end,
    act = move,
    confirm = landed,
    after = function(s, result) if result == 'done' then moved(s.item, 'take', s.rule); A.visit.bankFull = nil end end,
    say = function(s, why) return 'Could not take ' .. tostring(s.name) .. ' from the bank (' .. why .. ').' end,
}

A.define{name = 'bank-put', window = 'bank', events = {'BAG_UPDATE_DELAYED'}, poll = 'BAG_UPDATE_DELAYED',
    timeout = 3, retries = 2,
    check = function(s) return moveCheck(s, 'put') end,
    act = move,
    confirm = landed,
    after = function(s, result) if result == 'done' then moved(s.item, 'put', s.rule) end end,
    say = function(s, why) return 'Could not put ' .. tostring(s.name) .. ' in the bank (' .. why .. ').' end,
}

-- One move a stack: two wants on one stack are one move of their sum (BANK-10: split to the need).
local function jobsFor(row, place, name)
    local by, jobs = {}, {}
    for _, s in ipairs(row.steps or {}) do
        local _, at, bag, slot = A.parse(s.stack)
        if at == place and not (place == 'bags' and A.visit.putGone and A.visit.putGone[s.item]) then
            local m = by[s.stack]
            if not m then
                m = {stack = s.stack, item = s.item, name = s.name, count = 0, bag = bag, slot = slot}
                by[s.stack] = m
                jobs[#jobs + 1] = {name = name, step = m}
            end
            m.count = m.count + (s.count or 0)
        end
    end
    return jobs
end

local function count(r, result)
    local n = 0
    for _, j in ipairs(r.jobs) do if j.result == result then n = n + 1 end end
    return n
end

local function took(r, why)
    moving(r)
    local n, left = count(r, 'done'), #r.jobs - count(r, 'done')
    if why == 'bags full' then
        A.say('Bags full: ' .. left .. ' thing' .. (left == 1 and '' or 's') .. ' left in the bank.')   -- BANK-14
    elseif why == A.CLOSED.bank then
        A.say('Took ' .. n .. ' from the bank; the bank closed.')
    elseif n > 0 then
        A.say('Took ' .. n .. ' stack' .. (n == 1 and '' or 's') .. ' from the bank.')
    end
end

local function put(r, why)
    moving(r)
    local n, left = count(r, 'done'), #r.jobs - count(r, 'done')
    if why == 'the bank is full' then
        A.visit.bankFull = left
        A.say('The bank is full: ' .. left .. ' thing' .. (left == 1 and '' or 's') .. ' cannot go in.')   -- BANK-17
    elseif why == A.CLOSED.bank then
        A.say('Put ' .. n .. ' in the bank; the bank closed.')
    elseif n > 0 then
        A.say('Put ' .. n .. ' stack' .. (n == 1 and '' or 's') .. ' in the bank.')
    end
end

local function start(kind, jobs, done, verb)
    local total = #jobs
    return A.start{kind = kind, window = 'bank', jobs = jobs, gap = B.GAP, ready = A.settled, done = done,
        label = function(r) return verb .. ' ' .. math.min(r.i, total) .. ' of ' .. total .. '...' end}
end

A.kind('bank-take', {defs = {'bank-take'},
    label = function(row)
        return row.title, 'ready'
    end,
    press = function(row)
        if not A.up('bank') then return 'away', 'Go to the bank' end                 -- BANK-15: never from the field
        local jobs = jobsFor(row, 'bank', 'bank-take')
        if #jobs == 0 then return 'nothing', 'Nothing to take' end
        return start('bank-take', jobs, took, 'Taking')
    end,
})

-- BANK-18: the bank grows. A bank bag slot is bought through the game's own confirmation, so his click
-- there spends the gold (which client call buys one is still to be seen at the banker, Q-UNSURE-11); a
-- bigger bag is bought where the rules found it: a vendor here, else the house.
A.kind('bank-grow', {defs = {'vendor-buy'},
    label = function(row) return row.title, 'ready' end,
    press = function(row)
        local s = row.steps and row.steps[1] or {}
        local place = s.place or {}
        if place.kind == 'bank' then
            if not A.up('bank') then return 'away', 'Go to the bank' end
            if not G.gamepadUI() and type(StaticPopupDialogs) == 'table' and StaticPopupDialogs.CONFIRM_BUY_BANK_SLOT
                    and StaticPopup_Show then                                                     -- OTHER-14f
                pcall(StaticPopup_Show, 'CONFIRM_BUY_BANK_SLOT')
                return 'shown', 'Confirm the bank slot in the game window'
            end
            return 'nothing', 'Buy the slot with the bank window button'
        end
        if place.kind == 'vendor' and s.item then
            return NS.ExecVendor.buy(row, {{item = s.item, name = s.name, count = 1, npc = place.npc, cost = s.cost, why = s.why}})
        end
        return 'away', 'Buy it at the auction house'
    end,
})

A.kind('bank-put', {defs = {'bank-put'},
    label = function(row)
        if A.visit.bankFull then
            -- BANK-17a (11-25: "it doesn't know the bank got bigger"): looked at again at the open bank: room there offers it
            if A.up('bank') and A.freeBankSlot() then
                A.visit.bankFull = nil
            else
                return 'The bank is full: ' .. A.visit.bankFull .. ' thing' .. (A.visit.bankFull == 1 and '' or 's') .. ' cannot go in', 'grey'
            end
        end
        local any = false
        for _, s in ipairs(row.steps or {}) do if not (A.visit.putGone and A.visit.putGone[s.item]) then any = true end end
        if not any then return row.title, 'grey' end                                -- BANK-17: not offered again
        return row.title, 'ready'
    end,
    press = function(row)
        if not A.up('bank') then return 'away', 'Go to the bank' end
        if A.visit.bankFull and A.up('bank') and A.freeBankSlot() then A.visit.bankFull = nil end           -- BANK-17a
        if A.visit.bankFull then return 'grey', 'The bank is full' end
        local jobs = jobsFor(row, 'bags', 'bank-put')
        if #jobs == 0 then return 'nothing', 'Nothing to put in' end
        return start('bank-put', jobs, put, 'Banking')
    end,
})
