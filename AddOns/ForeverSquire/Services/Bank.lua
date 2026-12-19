-- ForeverSquire service: Bank (squire/spec/items.md; ArthasForever2's Game/ExecBank.lua, Rules/Bank.lua, Game/ExecItems.lua's
-- 'bank-bag' and 'swap-bag'; BANK-01..20, SELL-18, Q-BANK-04..06, Q-BAG-11).
-- At an open bank one press takes what the bags are short of and puts away what waits (Bags' fates), a stack a step,
-- each move after the last has landed; then, room permitting, what comes out to be sold (SELL-18, BANK-08). In a town
-- with a bank, waiting takes and put-aways are an errand there; never a trip from the field (BANK-06, 15). Nothing moved
-- one way goes back the other the same visit (BANK-12).
-- The bank grows when it fills (BANK-18..20): a bag no bag slot of anyone takes goes in a bank bag slot (over a smaller
-- one, swapped in one press: BANK-18a) once the bank is filling up or every character carries the biggest bag the
-- account makes; with none held, the cheapest way per slot gained (a bigger bag, or a new bank bag slot and a bag in it).
local _, FS = ...
local K = FS.module('Bank', {
    job = 'The field kit out, everything else in: takes and put-aways at the bank; the bank grows the cheapest way per slot.',
    settings = {
        {key = 'lowFree', default = 8, min = 0, max = 40, step = 1,
         words = 'The bank is filling up under this many free slots, and then grows (BANK-19)'},
    },
})
K.GAP = 0.35                  -- Q-BANK-06: one move at a time, about 0.35 s apart
K.TRIES = 3                   -- a move that has not landed is tried again this many times, then skipped
K.SLOT_PRICES = {1000, 10000, 100000, 250000, 500000, 1000000}   -- BANK-18: 10s, 1g, 10g, 25g, 50g, 100g
K.MAX_SLOTS = 8               -- BANK-18: the 7th and 8th are priced at the banker
K.SLOT_MINUTES = 10           -- BANK-19: each bank slot gained counts as 10 minutes of play saved (ours, as Tailoring's)
K.BAG_GAP = 0.3               -- BANK-18a: one move a step (ArthasForever2's swap gap)
K.BAG_STEPS = 60              -- BANK-18a: at most this many steps in one swap (ArthasForever2's)

local open, running, moved = false, false, {}
local liveFull = {}           -- BANK-17, 17a: what the open bank refused, until the bank changes (below)
local noSlot = false          -- the open bank found no free slot at all: every put needing one waits too
local function me() return FS.game.me() end
local function nameOf(item) return FS.ask('Item data', 'name', FS.game.itemId(item)) or tostring(item) end
local function money(c) return FS.ask('House prices', 'money', c) or (tostring(c) .. 'c') end

local function bankIds()
    local out = {}
    for bag in pairs(FS.ask('Characters', 'bank') or {}) do if bag ~= 'slots' then out[#out + 1] = bag end end
    table.sort(out)
    return out
end
local function bagIds()
    local out = {}
    for bag in pairs(FS.ask('Characters', 'bags') or {}) do out[#out + 1] = bag end
    table.sort(out)
    return out
end

-- What the bags are short of that the bank holds (stock taken from the bank, claims that ride in the bags). `town`: it
-- makes a bank stop of its own in a town (a stock topped up at its refill mark, FIGHT-12; every claim).
function K.takes()
    local out, seen = {}, {}
    local function add(item, want, why, town)
        local k = tostring(item)
        if seen[k] or moved[k] == 'put' then return end
        local have = FS.ask('Characters', 'count', item, 'bags') or 0
        local banked = FS.ask('Characters', 'count', item, 'bank') or 0
        local n = math.min(want - have, banked)
        if n > 0 then seen[k] = true; out[#out + 1] = {item = item, count = n, why = why, dir = 'take', town = town(have)} end
    end
    local lists = FS.ask('Bags', 'lists', me()) or {}         -- 11-29: the lists of Bags' own pass, not every module again
    local stock, claims = lists.stock or {}, lists.claims or {}
    local hides = FS.ask('Director', 'hides') or {}                    -- CRAFT-MODE-01: leveling stock stays in the bank
    for _, name in ipairs(FS.answering('stock')) do
        for _, st in ipairs(hides[name] and {} or stock[name] or {}) do
            for _, w in ipairs(st.get or {}) do
                if w == 'bank' then
                    add(st.item, st.bags or 0, st.why, function(have) return not st.refill or have <= st.refill end)
                end
            end
        end
    end
    for _, name in ipairs(FS.answering('claims')) do
        for _, c in ipairs(hides[name] and {} or claims[name] or {}) do
            if c.where == 'bags' then add(c.item, c.count or math.huge, c.why, function() return true end) end
        end
    end
    return out
end

-- BANK-08, SELL-18, BANK-23: what comes out of the bank to be sold (Bags' bank fates), never what went in this visit
-- (BANK-12a) nor what the plan already takes.
function K.saleTakes(plan)
    local seen = {}
    for _, j in ipairs(plan or {}) do seen[tostring(j.item)] = true end
    local out = {}
    for _, t in ipairs(FS.ask('Bags', 'bankTakes') or {}) do
        local k = tostring(t.item)
        if not seen[k] and moved[k] ~= 'put' then
            out[#out + 1] = {item = t.item, count = t.count, why = t.why, dir = 'take', sale = t.sale}
        end
    end
    return out
end

-- What waits in the bags for the bank (Bags' fates), as moves of a stack or a part of one: all of it (K.putsAll), or
-- only what the bank has room for (K.puts, BANK-17b).
function K.putsAll()
    local out = {}
    for _, f in ipairs(FS.ask('Bags', 'fates') or {}) do
        if f.fate == 'bank' and moved[f.item] ~= 'take' and not f.dead then
            out[#out + 1] = {item = f.item, count = f.move or f.count, bag = f.bag, slot = f.slot, why = f.why, dir = 'put',
                             name = f.name}
        end
    end
    return out
end

-- A free ordinary slot on a side, or a stack of the item with room for n (BANK-10d).
local function target(ids, item, n)
    local it = FS.ask('Item data', 'item', FS.game.itemId(item))
    local max = it and it.stack or 1
    if max > 1 then
        for _, bag in ipairs(ids) do
            for slot = 1, FS.game.slots(bag) do
                local s = FS.game.slotItem(bag, slot)
                if s and s.item == item and not s.locked and s.count + n <= max then return bag, slot, true end
            end
        end
    end
    for _, bag in ipairs(ids) do
        if FS.game.family(bag) == 0 then
            for slot = 1, FS.game.slots(bag) do if not FS.game.slotItem(bag, slot) then return bag, slot, false end end
        end
    end
end

-- The source slot of a take: the bank's stack of the item, the biggest first.
local function source(job)
    if job.dir == 'put' then return job.bag, job.slot end
    local best, bb, bs
    for _, bag in ipairs(bankIds()) do
        for slot = 1, FS.game.slots(bag) do
            local s = FS.game.slotItem(bag, slot)
            if s and (s.item == tostring(job.item) or FS.game.itemId(s.item) == tonumber(job.item)) and not s.locked
                    and (not best or s.count > best) then
                best, bb, bs = s.count, bag, slot
            end
        end
    end
    return bb, bs
end

local function step(queue, i, tries)
    if not (open and FS.game.bankShown() ~= false) then running = false; K.show(); return end      -- Q-BANK-04
    local job = queue[i]
    if not job then running = false; K.show(); return end
    local bag, slot = source(job)
    local s = bag and FS.game.slotItem(bag, slot)
    if not s or s.locked then
        if s and s.locked and tries < K.TRIES then return K:after(K.GAP, function() step(queue, i, tries + 1) end, 'bank') end
        return K:after(K.GAP, function() step(queue, i + 1, 0) end, 'bank')
    end
    local n = math.min(job.count, s.count)
    local tb, ts, onto = target(job.dir == 'take' and bagIds() or bankIds(), s.item, n)
    if not tb then
        if job.sale then                                    -- SELL-18: room permitting; the rest stays for next time
            running = false
            K.show()
            return
        end
        FS.game.say(job.dir == 'take' and 'The bags are full: the rest stays in the bank (BANK-14).'
            or 'The bank is full: the rest stays in the bags (BANK-17).')
        if job.dir == 'put' then liveFull[tostring(job.item)] = true; noSlot = true end
        running = false
        K.show()
        return
    end
    K.inFlight = job
    if n < s.count then FS.game.splitTo(bag, slot, n, tb, ts)            -- Q-BANK-05: a part goes by the cursor
    elseif onto then FS.game.pickTo(bag, slot, tb, ts)
    else FS.game.useSlot(bag, slot) end
    moved[s.item] = job.dir
    -- a take that wants more than this stack held goes on with the next stack (one stack a step)
    if job.dir == 'take' and job.count - n > 0 then
        table.insert(queue, i + 1, {item = job.item, count = job.count - n, why = job.why, dir = 'take', sale = job.sale})
    end
    K:after(K.GAP, function() step(queue, i + 1, 0) end, 'bank')
end

-- One press: the plan's takes and the put-aways, then what comes out to be sold as far as the bags have room. BANK-14a:
-- when the takes need more slots than are free, the put-aways go first.
local function slotsFor(j)
    local it = FS.ask('Item data', 'item', FS.game.itemId(j.item))
    return math.ceil((j.count or 1) / math.max(1, it and it.stack or 1))
end
function K.run()
    if running or not open then return end
    local plan = K.takes()
    local puts = K.puts(plan)
    local free = FS.ask('Characters', 'free') or 0
    local need = 0
    for _, j in ipairs(plan) do need = need + slotsFor(j) end
    local queue = {}
    local first, second = plan, puts
    if need > free then first, second = puts, plan end
    for _, j in ipairs(first) do queue[#queue + 1] = j end
    for _, j in ipairs(second) do queue[#queue + 1] = j end
    local room = free - need + #puts
    for _, j in ipairs(K.saleTakes(plan)) do
        local n = slotsFor(j)
        if n <= room then queue[#queue + 1] = j; room = room - n end
    end
    if #queue == 0 then return end
    running = true
    step(queue, 1, 0)
end

------------------------------------------------------------------------------------------------- bank bag slots
-- A character's bank bag slots as last seen (BANK-18c; ArthasForever2's B.bankSlotsOf): those bought, each {bag (its
-- container, when known), size (0 when empty), item (the bag in it), used}; on Forever's tab bank the tabs holding a bag
-- and the empty ones (`tabs` set). Nothing while the bank was never read (Q-BANK-08).
local function used(c)
    local n = 0
    for _ in pairs(type(c) == 'table' and type(c.items) == 'table' and c.items or {}) do n = n + 1 end
    return n
end
function K.bagSlots(key)
    local bank = FS.ask('Characters', 'bank', key)
    if type(bank) ~= 'table' or type(bank.slots) ~= 'table' then return nil end
    local list = {}
    for bag, c in pairs(bank) do
        if type(bag) == 'number' and bag >= 0 and type(c) == 'table' and c.bag then
            list[#list + 1] = {bag = bag, size = c.size or 0, item = c.bag, used = used(c)}
        end
    end
    table.sort(list, function(a, b) return a.bag < b.bag end)
    if bank.slots.tabs then
        for _, id in ipairs(bank.slots.emptyTabs or {}) do list[#list + 1] = {bag = id, size = 0, used = 0} end
        if #list == 0 then return nil end
        list.tabs = true
        return list
    end
    for _ = 1, math.max(0, (tonumber(bank.slots.owned) or 0) - #list) do list[#list + 1] = {size = 0, used = 0} end
    return list
end

-- BANK-17, 17a, 17b (11-29: "bank full error again, stuck task": the put-away row stayed doable with the bank full and
-- every press tried again): the put-aways planned against the bank as last read (its free ordinary slots, the room on
-- its stacks of the same thing, and the slots this visit's takes of whole stacks free); what does not fit stays in the
-- bags, its row greyed, and is never a trip. A put the open bank refused (no slot, or the game's "bank is full") waits
-- until the bank changes (a bag added, room made by hand: BANK-17a). A bank never read is not guessed.
local function stackOf(item)
    local it = FS.ask('Item data', 'item', FS.game.itemId(item))
    return math.max(1, it and tonumber(it.stack) or 1)
end
function K.plan(all, takes)
    local bank = FS.ask('Characters', 'bank')
    if type(bank) ~= 'table' or next(bank) == nil then return all, {} end
    local free, top, held = 0, {}, {}
    for bag, c in pairs(bank) do
        if type(bag) == 'number' and type(c) == 'table' and (c.family or 0) == 0 then
            local n = 0
            for _, e in pairs(type(c.items) == 'table' and c.items or {}) do
                n = n + 1
                local k, cnt = tostring(e.item), e.count or 1
                local h = held[k] or {count = 0, stacks = 0}
                h.count, h.stacks = h.count + cnt, h.stacks + 1
                held[k] = h
                local max = stackOf(e.item)
                if max > cnt then top[k] = (top[k] or 0) + max - cnt end
            end
            free = free + math.max(0, (c.size or 0) - n)
        end
    end
    for _, j in ipairs(takes or {}) do                                    -- everything of it taken out frees its slots
        local h = held[tostring(j.item)]
        if h and (j.count or 0) >= h.count then free = free + h.stacks end
    end
    local fit, full = {}, {}
    for _, p in ipairs(all) do
        local k = tostring(p.item)
        local n = p.count or 1
        local onto = math.min(top[k] or 0, n)
        local slots = math.ceil((n - onto) / stackOf(p.item))
        if not liveFull[k] and (slots == 0 or not noSlot) and slots <= free then
            free, top[k] = free - slots, (top[k] or 0) - onto
            fit[#fit + 1] = p
        else
            full[#full + 1] = p
        end
    end
    return fit, full
end
function K.puts(takes)
    local fit = K.plan(K.putsAll(), takes or K.takes())
    return fit
end

-- BANK-19: the bank's free ordinary slots as last seen, and how many stacks wait to go in; nothing when never read.
function K.room(puts)
    local bank = FS.ask('Characters', 'bank')
    if type(bank) ~= 'table' then return nil end
    local free = 0
    for bag, c in pairs(bank) do
        if type(bag) == 'number' and type(c) == 'table' and (c.family or 0) == 0 then free = free + (c.size or 0) - used(c) end
    end
    return free, #(puts or K.putsAll())
end
-- BANK-19: "needed" means the bank is filling up: under 8 free (ours, adjustable), or less room than what waits.
function K.needed(puts)
    local free, waiting = K.room(puts)
    if not free then return false end
    return free < (K:setting('lowFree') or 8) or free < waiting, free, waiting
end

-- BANK-20: every playing character carries the biggest plain bag the account's tailor makes in every bag slot (the slots
-- as Tailoring fills them, bags on their way counted, BAG-16). False while no tailor makes one.
function K.allCarry()
    local p = FS.ask('Tailoring', 'plan')
    local best = type(p) == 'table' and type(p.best) == 'table' and p.best.plain
    local biggest = type(best) == 'table' and best.size
    local cx = type(p) == 'table' and p.cx
    if not biggest or type(cx) ~= 'table' or type(cx.chars) ~= 'table' or #cx.chars == 0 then return false end
    for _, c in ipairs(cx.chars) do
        local s = cx.slots and cx.slots[c]
        if type(s) ~= 'table' then return false end
        for _, slot in ipairs(s.plain or {}) do if (slot.size or 0) < biggest then return false end end
    end
    return true
end

local function smallest(list)
    local best
    for _, s in ipairs(list or {}) do
        if not best or s.size < best.size or (s.size == best.size and (s.used or 0) < (best.used or 0)) then best = s end
    end
    return best
end

-- BANK-18: the cheapest way per slot gained: a bigger bag in the smallest bank bag slot (its price / the slots it adds),
-- or a new bank bag slot with a bag in it ((slot price + bag price) / the bag's slots); never a new slot on a tab bank
-- (BANK-18c: how is not known). The bags' prices are Tailoring's (BAG-11: one price per size, vendor or house).
function K.growth()
    local slots = K.bagSlots(me())
    local bank = FS.ask('Characters', 'bank')
    if not (slots and bank) then return nil end
    local p = FS.ask('Tailoring', 'plan')
    local prices = type(p) == 'table' and type(p.prices) == 'table' and p.prices or {}
    local low = smallest(slots)
    local best
    local function consider(o) if not best or o.per < best.per or (o.per == best.per and o.gain > best.gain) then best = o end end
    local sizes = {}
    for size in pairs(prices) do sizes[#sizes + 1] = size end
    table.sort(sizes)
    for _, size in ipairs(sizes) do
        local b = prices[size]
        if low and size > low.size and (b.price or 0) > 0 then
            consider({kind = 'bag', item = b.item, size = size, how = b.how, cost = b.price, gain = size - low.size,
                      per = b.price / (size - low.size), over = low.size})
        end
    end
    local owned = tonumber(bank.slots.owned) or #slots
    if not slots.tabs and not bank.slots.full and owned < K.MAX_SLOTS then
        local read = tonumber(bank.slots.nextCost)
        local price = (read and read > 0) and read or K.SLOT_PRICES[owned + 1]        -- Q-BANK-02: <= 0 is unknown
        if price then
            for _, size in ipairs(sizes) do
                local b = prices[size]
                if (b.price or 0) > 0 then
                    consider({kind = 'slot', item = b.item, size = size, how = b.how, slotPrice = price, cost = price + b.price,
                              gain = size, per = (price + b.price) / size})
                end
            end
        end
    end
    return best
end

-- The bank's growth, read on the events below and kept, so the stock, spend and house asks answer it without reading
-- the bags again (Bags asks every module's stock).
local grown = {work = nil, grow = nil, sig = ''}
local function growId(g) return 'bank:' .. g.kind .. ':' .. tostring(g.item) end
function K.refreshGrowth(puts)
    local work, grow
    local known = K.bagSlots(me()) ~= nil                                 -- Q-BANK-08: a bank never read grows nothing
    local plan = known and FS.ask('Bags', 'bankBagPlan') or {}
    local needed, free = false, nil
    if known then needed, free = K.needed(puts) end
    if plan.list and plan.list[1] and (needed or K.allCarry()) then
        work = plan.list[1]                                                   -- BANK-19: the biggest bag first
        work.needed, work.free = needed, free
    elseif needed then
        local g = K.growth()
        if g then
            g.free = free
            g.why = string.format('The bank is filling up (%d free): %s a slot gained (BANK-18, BANK-19)', free or 0, money(g.per))
            if g.kind == 'slot' then
                g.words = 'Buy a bank bag slot (' .. money(g.slotPrice) .. ')'
                g.why = g.why .. string.format(' (the slot %s, then a %d-slot bag %s)', money(g.slotPrice), g.size, money(g.cost - g.slotPrice))
            else
                g.words = 'Bigger bank bag: ' .. nameOf(g.item)
                g.why = g.why .. string.format(' (a %d-slot bag, %d more slots)', g.size, g.gain)
            end
            grow = g
        end
    end
    local sig = (work and (tostring(work.item) .. '>' .. tostring(work.target)) or '-') .. '|' .. (grow and growId(grow) or '-')
    grown.work, grown.grow = work, grow
    if sig ~= grown.sig then
        grown.sig = sig
        K:announce('spendChanged')
    end
end

-- Gold's contract (gold.md): a bank bag slot, or a bag from a vendor for a bank bag slot. A house bag is Buying's own ask.
K:answer('spend', function(key)
    if key and key ~= me() then return {} end
    local g = grown.grow
    if not g or (g.kind == 'bag' and g.how ~= 'vendor') then return {} end
    return {{id = growId(g), cost = math.floor(g.cost), minutes = K.SLOT_MINUTES * g.gain, words = g.words, why = g.why}}
end)
local function funded(g) return FS.ask('Gold', 'funded', growId(g)) == true end
-- BANK-18: a vendor's bag for a bank bag slot is bought there by the one playing (Vendor's buy and town stop).
K:answer('stock', function(key)
    if key and key ~= me() then return {} end
    local g = grown.grow
    if not (g and g.kind == 'bag' and g.how == 'vendor' and funded(g)) then return {} end
    return {{item = g.item, bags = (FS.ask('Characters', 'count', g.item, 'bags') or 0) + 1, bank = 0, get = {'vendor'},
             urgency = 'soon', why = g.why}}
end)
-- BANK-18b: a bigger bank bag only the house sells is a real house buy, made only when his own bag slots would not take
-- it first (BAG-10); bought, it goes in the bank bag slot (BANK-18a).
K:answer('houseBuys', function(key)
    if key and key ~= me() then return {} end
    local g = grown.grow
    if not (g and g.kind == 'bag' and g.how == 'house') then return {} end
    local p = FS.ask('Tailoring', 'plan')
    local own = math.huge
    local s = type(p) == 'table' and p.cx and p.cx.slots and p.cx.slots[me()]
    for _, slot in ipairs(type(s) == 'table' and s.plain or {}) do own = math.min(own, slot.size or 0) end
    if own < g.size then return {} end
    return {{item = g.item, count = 1, minutes = K.SLOT_MINUTES * g.gain, urgency = 'soon',
             why = g.why .. ': for a bank bag slot (BANK-18b)'}}
end)

-------------------------------------------------------------------------------------------------- the bag's moves
-- BANK-18a (ArthasForever2's I.swapRun at the bank): the old bank bag's things to free bank slots (then the bags), the
-- empty old bag the same way, then the new bag in that bank bag slot; into an empty bank bag slot, the bag alone. One move
-- a step, each after the last has landed. The game calls are Foundation/GameTailoring.lua's (putBagOn, takeBagOff).
local bagRun
local function homes(skip)
    local out = {}
    local ids = FS.game.bankIds()
    table.sort(ids)
    for _, b in ipairs(ids) do if b ~= skip and FS.game.family(b) == 0 then out[#out + 1] = b end end
    local bags = FS.ask('Characters', 'bags') or {}
    for _, b in ipairs(FS.game.bagIds()) do
        local c = bags[b]
        if b ~= skip and FS.game.family(b) == 0 and not (type(c) == 'table' and c.reagent) then out[#out + 1] = b end
    end
    return out
end
local function freeOutside(skip)
    for _, bag in ipairs(homes(skip)) do
        for slot = 1, FS.game.slots(bag) do if not FS.game.slotItem(bag, slot) then return bag, slot end end
    end
end
-- How many things a bank bag slot holds now, and the free slots outside it (bank and bags).
function K.swapRoom(t)
    local inside = 0
    if t then for slot = 1, FS.game.slots(t) do if FS.game.slotItem(t, slot) then inside = inside + 1 end end end
    local room = 0
    for _, b in ipairs(homes(t)) do
        for slot = 1, FS.game.slots(b) do if not FS.game.slotItem(b, slot) then room = room + 1 end end
    end
    return inside, room
end
local function findNew(item, skip)
    local where = {}
    for _, b in ipairs(FS.game.bagIds()) do where[#where + 1] = b end
    for _, b in ipairs(FS.game.bankIds()) do where[#where + 1] = b end
    local id = FS.game.itemId(item)
    for _, bag in ipairs(where) do
        if bag ~= skip then
            for slot = 1, FS.game.slots(bag) do
                local x = FS.game.slotItem(bag, slot)
                if x and FS.game.itemId(x.item) == id and not x.locked then return bag, slot end
            end
        end
    end
end
local function finishBag(result)
    local r = bagRun
    bagRun = nil
    if not r then return end
    if result == 'done' then FS.game.say('Put ' .. nameOf(r.item) .. ' in a bank bag slot (BANK-18).')
    elseif result == 'bind' then                                                       -- BAG-17b: the box is his
        FS.game.say(nameOf(r.item) .. ' binds to you when put on: click Okay on the game\'s box to put it in the bank bag slot.')
    else FS.game.say('Bank bag slot: ' .. nameOf(r.item) .. ' stopped (' .. tostring(result) .. ').') end
    K.show()
end
local function bagStep()
    local r = bagRun
    if not r then return end
    if not (open and FS.game.bankShown() ~= false) then return finishBag('the bank closed') end        -- Q-BANK-04
    r.n = r.n + 1
    if r.n > K.BAG_STEPS then return finishBag('too many steps') end
    if FS.game.cursorHas() then return finishBag('the cursor holds something') end
    local t = r.target
    local size = FS.game.slots(t)
    if r.on then return finishBag(size > 0 and 'done' or 'refused') end
    if size > 0 then
        for slot = 1, size do
            local s = FS.game.slotItem(t, slot)
            if s then
                if s.locked then return K:after(K.BAG_GAP, bagStep, 'bank bag') end
                local tb, ts = freeOutside(t)
                if not tb then return finishBag('no free slot for what the old bank bag holds') end
                if not FS.game.pickTo(t, slot, tb, ts) then return finishBag('refused') end
                return K:after(K.BAG_GAP, bagStep, 'bank bag')
            end
        end
        if r.off then return finishBag('the old bank bag would not come off') end
        r.off = true
        local tb, ts = freeOutside(t)
        if not tb then return finishBag('no free slot for the old bank bag') end
        if not FS.game.takeBagOff then return finishBag('the game adapter cannot take a bag off') end
        local ok, why = FS.game.takeBagOff(t, tb, ts)
        if not ok then return finishBag(why or 'refused') end
        return K:after(K.BAG_GAP, bagStep, 'bank bag')
    end
    local bag, slot = findNew(r.item, t)
    if not bag then return finishBag('the bag is not in your bags or bank') end
    if not FS.game.putBagOn then return finishBag('the game adapter cannot put a bag on') end
    r.on = true
    local ok, why = FS.game.putBagOn(bag, slot, t)
    if not ok then return finishBag(why or 'refused') end
    if why == 'bind' then return finishBag('bind') end                              -- BAG-17b: never cleared under it
    K:after(K.BAG_GAP, bagStep, 'bank bag')
end
function K.bagPress()
    local w = grown.work
    if bagRun or not (open and w) then return end
    local t = w.target or FS.game.emptyBankBagSlot()
    if not t then FS.game.say('No empty bank bag slot to put ' .. nameOf(w.item) .. ' in.'); return end
    local inside, room = K.swapRoom(FS.game.slots(t) > 0 and t or nil)
    if FS.game.slots(t) > 0 and room < inside + 1 then
        FS.game.say(string.format('Bank bag slot: %d more free slots needed to empty the old bank bag.', inside + 1 - room))
        return
    end
    bagRun = {item = w.item, target = t, n = 0}
    bagStep()
end
-- BANK-18: a bank bag slot is bought through the game's own confirmation: his click there spends the gold.
function K.growPress()
    local g = grown.grow
    if not (open and g and g.kind == 'slot') then return end
    if not FS.game.confirmBankSlot() then FS.game.say('Buy the bank bag slot with the bank window button.') end
end

------------------------------------------------------------------------------------------------------------- rows
local function nearestBank()
    local best, bestYd
    for _, id in ipairs(FS.ask('World', 'places', 'bank') or {}) do
        local n = FS.ask('World', 'npc', id)
        local yd = n and n.map and FS.ask('Travel', 'yards', n)
        if yd and yd <= FS.setting('Travel', 'townYards') * 4 and (not bestYd or yd < bestYd) then best, bestYd = n, yd end
    end
    return best
end
local function bankPlace(b) return {map = b.map, x = b.x, y = b.y, name = b.name, npc = b.id} end

-- BANK-18, 18a, 19, 20: "Bank bag slot: X" and the growth's "Buy a bank bag slot", at the open bank or as a town stop.
function K.showBags(town, puts)
    K.refreshGrowth(puts)
    local w, g = grown.work, grown.grow
    local place = (not open and town) and nearestBank() or nil
    if w and (open or place) then
        local why = w.over > 0 and string.format('Over your %d-slot bank bag: %d more bank slots (BANK-18a)', w.over, w.size - w.over)
            or string.format('An empty bank bag slot: %d more bank slots (BAG-17, BANK-18)', w.size)
        why = why .. (w.needed and string.format('\nThe bank is filling up (%d free, BANK-19)', w.free or 0)
            or '\nEvery character carries the biggest bag the account makes (BANK-20)')
        local wait
        if open and bagRun then wait = 'moving it, a step at a time' end
        if open and not wait and w.target and w.over > 0 then
            local inside, room = K.swapRoom(w.target)
            if room < inside + 1 then wait = string.format('%d more free slots needed to empty the old bank bag', inside + 1 - room) end
        end
        K:need('bankBag', {words = 'Bank bag slot: ' .. nameOf(w.item), urgency = open and 'now' or 'soon', why = why,
                           wait = wait, place = place and bankPlace(place) or nil})
    else
        K:drop('bankBag')
    end
    if g and g.kind == 'slot' and funded(g) and (open or place) then
        K:need('grow', {words = g.words, urgency = open and 'now' or 'soon', why = g.why, place = place and bankPlace(place) or nil})
    else
        K:drop('grow')
    end
end

-- The row: at an open bank, one press does all of it; in a town with a bank, the takes and put-aways are an errand there.
function K.show()
    local town = FS.ask('Travel', 'inTown')
    local takes = K.takes()
    local all = K.putsAll()
    local puts, full = K.plan(all, takes)
    K.showBags(town, all)
    local sales = open and K.saleTakes(takes) or {}
    local lines = {}
    for _, j in ipairs(takes) do lines[#lines + 1] = 'Take ' .. j.count .. ' ' .. nameOf(j.item) end
    for _, j in ipairs(puts) do lines[#lines + 1] = 'Put away ' .. j.count .. ' ' .. tostring(j.name or nameOf(j.item)) end
    for _, j in ipairs(sales) do lines[#lines + 1] = 'Take ' .. j.count .. ' ' .. nameOf(j.item) .. ': ' .. tostring(j.why) end
    local fullWords = #full > 0 and string.format('The bank is full: %d %s cannot go in (BANK-17)', #full,
        #full == 1 and 'thing' or 'things') or nil
    for _, j in ipairs(full) do lines[#lines + 1] = 'Stays in your bags, the bank is full: ' .. tostring(j.name or nameOf(j.item)) end
    if open then
        if #takes + #puts + #sales == 0 then
            if fullWords then                                                -- BANK-17: greyed, never pressed again
                K:need('bank', {words = 'Bank: ' .. #full .. (#full == 1 and ' thing' or ' things') .. ' cannot go in',
                                urgency = 'now', wait = fullWords, why = table.concat(lines, '\n')})
            else
                K:drop('bank')
            end
            return
        end
        local words = {}
        if #takes + #sales > 0 then words[#words + 1] = 'take ' .. (#takes + #sales) end
        if #puts > 0 then words[#words + 1] = 'put away ' .. #puts end
        K:need('bank', {words = 'Bank: ' .. table.concat(words, ', '), urgency = 'now', why = table.concat(lines, '\n'),
                        wait = running and 'moving them, a stack at a time' or nil})
        return
    end
    -- BANK-06, 15: a town errand, never a trip from the field; a take alone makes the stop too (a craft's "Take X from the
    -- bank" waits on this row), what comes out only to be sold does not (BANK-08, SELL-18: while at the bank)
    local townTakes = 0
    for _, j in ipairs(takes) do if j.town then townTakes = townTakes + 1 end end
    if townTakes + #puts == 0 or not town then K:drop('bank'); return end
    local best = nearestBank()
    if not best then K:drop('bank'); return end
    local words = {}
    if townTakes > 0 then words[#words + 1] = 'take ' .. townTakes end
    if #puts > 0 then words[#words + 1] = 'put away ' .. #puts end
    local n = townTakes + #puts
    K:need('bank', {words = 'Bank: ' .. table.concat(words, ', ') .. (n == 1 and ' thing' or ' things'), urgency = 'soon',
                    why = table.concat(lines, '\n'), place = bankPlace(best)})
end

K:listen('BANKFRAME_OPENED', function() open, moved, liveFull, noSlot = true, {}, {}, false; K:after(0.8, K.show, 'bank read') end)
-- BANK-17a: the bank changed (a bag added, room made by hand): what it refused is looked at again at once
K:listen('Characters.bank', function() liveFull, noSlot = {}, false end)
-- BANK-17: the game's own "bank is full" stops the run; what was going in waits until the bank changes
K:listen('UI_ERROR_MESSAGE', function(_, msg)
    if not open or not FS.game.isBankFull(msg) then return end
    local job = K.inFlight
    if job and job.dir == 'put' then liveFull[tostring(job.item)] = true; noSlot = true end
    running = false
    K.show()
end)
K:listen('BANKFRAME_CLOSED', function() open, running, bagRun = false, false, nil; K.show() end)
local function queueShow()
    if K.showQueued then return end
    K.showQueued = true
    K:task(function() K.showQueued = false; if not running and not bagRun then K.show() end; return nil end, {label = 'show'})
end
-- OTHER-11q (12-02, "keep going": at a vendor each sale's bag read and bag plan made the bank's rows again): away from the
-- bank they follow a burst of changes once, a second after it ends; at the bank at once
K.SETTLE = 1
local function showAfter(e)
    if open or e == 'Travel.town' then queueShow() else FS.settle(K, 'show', K.SETTLE, queueShow) end
end
for _, e in ipairs({'Characters.bags', 'Characters.bank', 'Travel.town'}) do
    K:listen(e, function()                     -- 11-29: in the frame-budgeted queue, once a frame at most (not inside the bag read)
        if e == 'Characters.bags' and not open and FS.ask('Travel', 'inTown') == false then return end   -- the field: no bank row
        showAfter(e)
    end)
end
-- 11-29: the claims worked out anew in the background keep something differently: the bank row follows
K:listen('Bags.wants', function(key)
    if key ~= nil and key ~= FS.game.me() then return end
    if not open and FS.ask('Travel', 'inTown') == false then return end
    showAfter('Bags.wants')
end)
K:listen('Director.pressed', function(owner, key)
    if owner ~= 'Bank' or not open then return end
    if key == 'bank' then K.run(); K.show()
    elseif key == 'bankBag' then K.bagPress(); K.show()
    elseif key == 'grow' then K.growPress() end
end)
K:answer('takes', K.takes)
K:answer('puts', K.puts)
K:answer('saleTakes', function() return K.saleTakes(K.takes()) end)
K:answer('bagSlots', K.bagSlots)
K:answer('needed', K.needed)
K:answer('growth', function() return grown.grow, grown.work end)
-- Bag sort (BAG-18): the bank's moves are a job moving things.
K:answer('moving', function() return running or bagRun ~= nil end)
K:answer('debug', function()
    local free, waiting = K.room()
    local fit, full = K.plan(K.putsAll(), K.takes())
    return {open = open, running = running, takes = #K.takes(), puts = #fit, full = #full, free = free, waiting = waiting,
            bankBag = grown.work and nameOf(grown.work.item), grow = grown.grow and grown.grow.words,
            swapping = bagRun and nameOf(bagRun.item)}
end)
