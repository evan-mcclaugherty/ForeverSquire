-- ForeverSquire service: House checks (squire/spec/gold.md, "Selling at the house"; ArthasForever2's Game/House.lua
-- checks: AH-27, AH-28a, AH-30, AH-31, AH-39, AH-40, AH-41, AH-65, DATA-02, DATA-02a, and Q-AH-02, Q-AH-10, Q-AH-14..19,
-- Q-AH-26). At his faction's house, every check of the visit runs first, one search at a time (AH-27): what the modules
-- ask to have checked (`houseChecks`), in their order. Each answer is kept as the item's newest price, with the house's
-- own deposit for the bags' stack (Q-AH-02), and goes to the price server through the app as a check scan (DATA-02a).
-- Nothing is searched while a full scan runs (AH-34) or for 8 s after his own use of the house window (AH-40).
local _, FS = ...
local C = FS.module('House checks', {
    job = 'At the house, asks the price of each thing the modules want checked, one search at a time, and keeps the answers.',
    saved = {version = 1, limit = 400000},
})
C.SHOW_DELAY = 1          -- Q-EVT-13: the house is read a beat after it opens
C.SEARCH_WAIT = 10        -- Q-AH-16, AH-65: the lists are read anyway after 10 s (was 5)
C.EMPTY_WAIT = 0.5        -- an empty answer waits a beat: the other list may still fill
-- AH-65b (12-13, "will you please look again at how we can improve the searching when i first show up to the auction house? its still taking a long time to search through like 22 items"): his visit's 21 searches took 87 s, 77 of them on 7
-- gear pieces of one roll (Sentinel Cap and the like) at 11 s each: the house had their list (other rolls) but sent no
-- event for it, so each sat out the 10 s. The lists are read every tick from this long after the search on: an answer
-- is taken as soon as it is in, event or not.
C.POLL_AFTER = 1
C.TRIES = 3               -- Q-AH-16, AH-39: three unanswered and the item waits for the next visit
C.READY_GRACE = 3         -- Q-AH-14: "not ready" for 3 s and the search goes anyway
C.MANUAL_PAUSE = 8        -- AH-40, Q-AH-36: his own use of the house window
C.REUSE = 15 * 60         -- AH-30: a check is reused for 15 min without a new search
C.LIVE = 60 * 60          -- AH-30, CITY-20: and counts as live for an hour
C.KEEP = 24 * 3600        -- AH-54: kept a day (ours)
C.LEVELS = 10             -- price levels a check keeps
C.TICK = 0.25             -- ArthasForever2's house tick, here only while the house is open
C.DEPOSIT_FLOOR = 100     -- Q-AH-02: at least 1s a listing until the house quotes less
C.DEPOSIT_PCT = {[1] = 0.05, [2] = 0.20, [3] = 0.60}     -- AH-11, Q-AH-02: 2, 8, 24 h
C.SCAN_GAP = 61           -- DATA-02a: the server keeps one scan a contributor a minute
C.EACH_MAX = 50           -- DATA-02a: like auctions of what never stacks, each its own row (at most this many)

local open, market = false, nil
local queue, later, query = {}, {}, nil
local doneN = 0                        -- UI-28b: the checks run this opening (the To do's fill)
local unanswered = {}                  -- Q-AH-16: searched three times and never answered, this opening
local manualUntil, notReadySince = 0, nil
local visit                            -- DATA-02a: this opening's answers as scan rows {at, market, byKey, sellers, items}
local rows = {}                        -- this opening's answers as the house listed them, by key (a bid's auctions, Q-AH-31)
local ticking, gen = false, 0
local again, againOnly                 -- when to ask the modules again (once the queue is dry), and which (nil: all)
local reading = false                  -- AH-33a: the visit's opening reads not all in yet

local function now() return FS.game.now() end
local function stamp() return FS.game.time() end
local function scanning() return FS.ask('Auction', 'scanning') == true end        -- AH-34

------------------------------------------------------------------------------------------------- what it keeps
local function checks(mkt)
    local s = C:saved()
    s.checks = s.checks or {}
    mkt = mkt or market or FS.game.market()
    s.checks[mkt] = s.checks[mkt] or {}
    return s.checks[mkt]
end

-- The house's latest check of an item, and its age; nothing when none, or older than maxAge.
function C.check(key, maxAge, mkt)
    local c = checks(mkt)[tostring(key)]
    if type(c) ~= 'table' or not c.at then return nil end
    local age = stamp() - c.at
    if maxAge and age > maxAge then return nil end
    return c, age
end

-- Q-AH-02: the deposit minimum in force: 1s until the house quotes less.
function C.floor(mkt)
    local s = C:saved()
    local f = s.floor and s.floor[mkt or market or FS.game.market()]
    return f and f.value or C.DEPOSIT_FLOOR
end

------------------------------------------------------------------------------------------------- what to check
-- Every module's checks, in order (AH-27: the bags' sells, then the buys, then the bank's items, AH-31): {item, why,
-- order, bag, slot, later (AH-41: waits while a press waits), reuse (AH-30a)}. One a key; a check younger than its reuse
-- (15 min, AH-30) is not asked again.
-- 11-29 (Idlewood at Ironforge's house in Farming mode: only the buys were searched, his herbs never; "nothing is
-- happening after a scan"): what each module asked, kept for Send debug; a module the mode hides (FARM-50) asks nothing.
C.collected = {}
C.ON_CHANGE = {Selling = true, Relisting = true}   -- asked again after a bag change (the rest only once more, ~30 ms Flips)
function C.collect(only)
    if not only then queue, later = {}, {} end
    local list = {}
    local hides = FS.ask('Director', 'hides') or {}
    if not only then C.collected = {} end
    local queued = {}
    for _, e in ipairs(queue) do queued[e.key] = true end
    for _, e in ipairs(later) do queued[e.key] = true end
    for _, name in ipairs(FS.answering('houseChecks')) do
      if not only or only[name] then
        -- 11-29: in Crafting Mode only the push (and selling his loot) searches the house (Crafting's `housePaused`;
        -- added by the crafting worker)
        local paused = FS.ask('Crafting', 'housePaused', name) == true or hides[name] == true
        local got = paused and {} or FS.ask(name, 'houseChecks') or {}
        C.collected[name] = paused and 'paused' or #got
        for _, r in ipairs(got) do
            if type(r) == 'table' and r.item then list[#list + 1] = {r = r, by = name, n = #list} end
        end
      end
    end
    table.sort(list, function(a, b)
        local oa, ob = a.r.order or 2, b.r.order or 2
        if oa ~= ob then return oa < ob end
        return a.n < b.n
    end)
    local seen = {}
    for _, x in ipairs(list) do
        local key = tostring(x.r.item)
        if not seen[key] and not queued[key] and not unanswered[key] and not (query and query.key == key) then
            seen[key] = true
            local _, age = C.check(key)
            if not (age and age < (x.r.reuse or C.REUSE)) then
                local e = {key = key, why = x.r.why, by = x.by, bag = x.r.bag, slot = x.r.slot, tries = 0}
                if x.r.later then later[#later + 1] = e else queue[#queue + 1] = e end
            end
        end
    end
end

-- A search now, ahead of the rest (a press: AH-23).
function C.searchNow(key, bag, slot, by)
    key = tostring(key)
    if not open or (query and query.key == key) then return end
    for i, e in ipairs(queue) do if e.key == key then table.remove(queue, i) break end end
    unanswered[key] = nil
    rows[key] = nil                                                             -- read again (a buy's press, AH-53)
    table.insert(queue, 1, {key = key, bag = bag, slot = slot, by = by, tries = 0, why = 'Checked first: you pressed it'})
    if not query then C.send(queue[1]) end
end

-- AH-41: a check asked once the visit's own are queued (our listings, AH-26), searched only while no press waits.
function C.addLater(key, why, by)
    key = tostring(key)
    if not open or unanswered[key] or (query and query.key == key) then return end
    for _, e in ipairs(queue) do if e.key == key then return end end
    for _, e in ipairs(later) do if e.key == key then return end end
    local _, age = C.check(key)
    if age and age < C.REUSE then return end
    later[#later + 1] = {key = key, why = why, by = by, tries = 0}
end

local function dequeue(e)
    for i, x in ipairs(queue) do if x == e then table.remove(queue, i); doneN = doneN + 1; return end end
end

------------------------------------------------------------------------------------------------------ the search
-- Q-AH-14: the throttle, where the client has one; "not ready" for 3 s and the search goes anyway.
function C.ready()
    if scanning() then return false end                                         -- AH-34
    if now() < manualUntil then return false end                                -- AH-40
    local r = FS.game.houseThrottleReady()
    if r ~= false then notReadySince = nil; return true end
    notReadySince = notReadySince or now()
    return now() - notReadySince >= C.READY_GRACE
end

-- The stack named still holds the item (Q-AH-18: its own key is the search's, never another slot's).
local function holds(e)
    if not (e.bag and e.slot) then return false end
    local s = FS.game.slotItem(e.bag, e.slot)
    return s ~= nil and s.item == e.key
end

function C.send(e)
    if not C.ready() then return false end
    local bag, slot
    if holds(e) then bag, slot = e.bag, e.slot end
    local ik = FS.game.houseItemKey(e.key, bag, slot)
    e.tries = e.tries + 1
    -- AH-65b: in flight before it goes, so an answer the client gives inside the call (its own list) is this search's
    local q = {entry = e, key = e.key, id = FS.game.itemId(e.key), ik = ik, at = now()}
    query = q
    if not (ik and FS.game.houseSearch(ik)) then                                -- Q-AH-16: only a sent search counts
        if query == q then query = nil end
        if e.tries >= C.TRIES then C.unanswerable(e) end
        return false
    end
    if query == q then C:announce('searching', e.key) end                       -- AH-28a: what it searches now
    return true
end

-- An answer: for the search in flight when it names its item, or names none and a list is filled (Q-AH-15, 16).
function C.onAnswer(id)
    local q = query
    if not q or (id and id ~= q.id) then return end
    local r = FS.game.houseResults(q.id, q.ik, q.key)
    if r.filled then return C.finish(q, r) end
    if id then q.emptyAt = q.emptyAt or now() end
end

function C.finish(q, r)
    if query == q then query = nil end
    dequeue(q.entry)
    rows[q.key] = r.rows or {}
    C.save(q.key, r, q.entry)
    C.record(q.key, r)
    C:announce('checked', q.key, q.entry.by)
end

-- Searched three times and never answered: no new price, and the item is left for this visit (Q-AH-16).
function C.unanswerable(e)
    dequeue(e)
    if query and query.entry == e then query = nil end
    unanswered[e.key] = true
    C:announce('unanswered', e.key, e.by)
end

function C.timeout(q)
    local r = FS.game.houseResults(q.id, q.ik, q.key)
    if r.filled then return C.finish(q, r) end
    query = nil
    if q.entry.tries >= C.TRIES then C.unanswerable(q.entry) end
end

------------------------------------------------------------------------------------------------------ the answer
-- Forever's deposit rate on the vendor price, without the minimum (AH-11).
function C.formula(key, n, duration)
    local it = FS.ask('Item data', 'item', FS.game.itemId(key))
    return math.floor((it and it.sellPrice or 0) * (n or 1) * C.DEPOSIT_PCT[duration or 3] + 0.5)
end

-- Q-AH-02: the house's own deposit for the bags' stack, by duration, and whether the 1s minimum still stands: a quote
-- under 1s means it dropped (kept); exactly 1s on an item whose rate is less means it stands.
local function noteFloor(key, d)
    local formula = C.formula(key, d.qty, 3)
    local value
    if d[3] < C.DEPOSIT_FLOOR then value = 1
    elseif d[3] == C.DEPOSIT_FLOOR and formula < C.DEPOSIT_FLOOR then value = C.DEPOSIT_FLOOR end
    if not value then return end
    local s = C:saved()
    s.floor = s.floor or {}
    local m = market or FS.game.market()
    if s.floor[m] and s.floor[m].value == value then return end
    s.floor[m] = {value = value, at = stamp()}
end

function C.depositQuote(e, commodity)
    if not holds(e) then return nil end
    local id = FS.game.itemId(e.key)
    if commodity == nil then
        local it = FS.ask('Item data', 'item', id)
        commodity = it ~= nil and (it.stack or 1) > 1
    end
    local n = commodity and (FS.ask('Characters', 'count', e.key, 'bags') or 0) or 1
    if n <= 0 then return nil end
    local d = {qty = n}
    for dur = 1, 3 do d[dur] = FS.game.houseDeposit(id, e.bag, e.slot, commodity, n, dur) end
    if not d[3] then return nil end                                              -- nil or 0: the formula
    noteFloor(e.key, d)
    return d
end

-- DATA-02: every answer is the item's newest price: {at, low, lowQty, count, levels = {{price, qty}} (others, cheapest
-- first, 10 at most), mine (our units up, Q-AH-26: never a competitor), sellers, commodity, deposit}.
function C.save(key, r, e)
    local by, count, mine = {}, 0, 0
    for _, row in ipairs(r.rows or {}) do
        if row.mine then mine = mine + (row.qty or 0)
        else by[row.price] = (by[row.price] or 0) + (row.qty or 0); count = count + (row.qty or 0) end
    end
    local levels = {}
    for p, n in pairs(by) do levels[#levels + 1] = {price = p, qty = n} end
    table.sort(levels, function(a, b) return a.price < b.price end)
    while #levels > C.LEVELS do table.remove(levels) end
    local all = checks()
    local prev = all[key]
    local commodity = r.commodity
    if commodity == nil and type(prev) == 'table' then commodity = prev.commodity end
    all[key] = {at = stamp(), low = levels[1] and levels[1].price, lowQty = levels[1] and levels[1].qty, count = count,
                levels = levels, mine = mine, sellers = r.sellers, commodity = commodity,
                deposit = e and C.depositQuote(e, commodity) or nil}
end

-- A listing of ours just made: our units up count at once (AH-09), until the next search says so itself.
function C.addMine(key, n)
    local c = checks()[tostring(key)]
    if type(c) == 'table' then c.mine = (c.mine or 0) + (n or 0) end
end

-- DATA-02a: each answer as the scan's own rows (key,count,buyout,minBid,bidAmount,timeLeft,self), the newest a key.
function C.record(key, r)
    if not visit then return end
    local list = {}
    for _, row in ipairs(r.rows or {}) do
        local self = row.mine and 1 or 0
        if row.each then
            for _ = 1, math.min(row.qty or 1, C.EACH_MAX) do list[#list + 1] = table.concat({key, 1, row.price, 0, 0, 0, self}, ',') end
        else
            local qty = math.max(1, row.qty or 1)
            list[#list + 1] = table.concat({key, qty, row.total or (row.price or 0) * qty, 0, 0, 0, self}, ',')
        end
    end
    visit.byKey[key] = list
    if type(r.sellers) == 'number' and r.sellers > 0 then visit.sellers[key] = r.sellers end
    if not visit.items[key] then visit.items[key] = FS.game.itemMeta(key) end
end

-- The visit's checks, handed to the Auction module that keeps the scans for the app.
function C.flush()
    local v = visit
    visit = nil
    if not v or next(v.byKey) == nil then return end
    local keys = {}
    for k in pairs(v.byKey) do keys[#keys + 1] = k end
    table.sort(keys)
    local rows = {}
    for _, k in ipairs(keys) do for _, row in ipairs(v.byKey[k]) do rows[#rows + 1] = row end end
    C:announce('visit', v.market, v.at, rows, v.sellers, v.items, keys)
end

------------------------------------------------------------------------------------------------------------ the tick
-- A press waiting at the house (AH-41): what waits behind it is not searched.
local function pressWaits()
    for _, name in ipairs(FS.answering('houseWork')) do
        if name ~= C.name and FS.ask(name, 'houseWork') == 'waiting' then return true end
    end
    return false
end

function C.tick()
    if not open then return end
    local q = query
    if q then
        local t = now()
        if q.emptyAt and t - q.emptyAt >= C.EMPTY_WAIT then C.finish(q, FS.game.houseResults(q.id, q.ik, q.key))
        elseif t - q.at >= C.SEARCH_WAIT then C.timeout(q)
        elseif t - q.at >= C.POLL_AFTER then                                        -- AH-65b: no event needed
            local r = FS.game.houseResults(q.id, q.ik, q.key)
            if r.filled then C.finish(q, r) end
        end
    end
    if query or scanning() then return end
    if queue[1] then C.send(queue[1]); return end
    if later[1] and not pressWaits() then                                       -- AH-41: our listings' checks, after
        table.insert(queue, 1, table.remove(later, 1))
        C.send(queue[1])
        return
    end
    -- 11-29: the list was made a second after the house opened; what the modules knew only later (the bags' plan worked
    -- out anew in the background) is asked for once the queue runs dry, and again after a change, never more often
    -- than C.AGAIN s (asking every module is ~40 ms)
    if again and now() >= again then
        local only = againOnly
        again, againOnly = nil, nil
        C.collect(only)
        reading = false                                                         -- AH-33a: the second read is in
        if #queue + #later > 0 then C:announce('started', #queue + #later) end
    end
end

C.AGAIN = 3
function C.askAgain()
    if open and not again then again, againOnly = now() + C.AGAIN, C.ON_CHANGE end
end

local function loop(g)
    if g ~= gen or not open then ticking = false; return end
    C.tick()
    C:after(C.TICK, function() loop(g) end, 'house checks')
end
local function startTicking()
    if ticking then return end
    ticking, gen = true, gen + 1
    local g = gen
    C:after(C.TICK, function() loop(g) end, 'house checks')
end

---------------------------------------------------------------------------------------------------------- events
C:listen('AUCTION_HOUSE_SHOW', function()
    open = FS.ask('Auction', 'houseOpen') == true                               -- AH-63: never a neutral house
    if not open then return end
    market = FS.game.market()
    queue, later, query, unanswered, notReadySince, rows = {}, {}, nil, {}, nil, {}
    doneN = 0
    reading = true                                                              -- AH-33a: the reads hold the scan
    visit = {at = FS.game.serverTime(), market = market, byKey = {}, sellers = {}, items = {}}
    C:after(C.SHOW_DELAY, function()
        if not open then return end
        C.collect()
        C:announce('started', #queue + #later)
        again, againOnly = now() + C.AGAIN, nil                                 -- all once more when the first list is done
        startTicking()
    end, 'house read')
end)
for _, e in ipairs({'Bags.wants', 'Characters.bags', 'Characters.bank'}) do
    C:listen(e, function(key) if key == nil or key == FS.game.me() then C.askAgain() end end)
end
C:listen('AUCTION_HOUSE_CLOSED', function()
    if not open then return end
    open, query, queue, later, rows = false, nil, {}, {}, {}
    ticking, gen = false, gen + 1
    C.flush()
    C:announce('stopped')
end)
for _, e in ipairs({'COMMODITY_SEARCH_RESULTS_UPDATED', 'COMMODITY_SEARCH_RESULTS_ADDED'}) do
    C:listen(e, function(id) C.onAnswer(tonumber(id)) end)
end
for _, e in ipairs({'ITEM_SEARCH_RESULTS_UPDATED', 'ITEM_SEARCH_RESULTS_ADDED'}) do
    C:listen(e, function(ik) C.onAnswer(type(ik) == 'table' and tonumber(ik.itemID) or tonumber(ik)) end)
end
-- Q-AH-16: some answers name no item.
for _, e in ipairs({'AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED', 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED',
                    'AUCTION_HOUSE_BROWSE_RESULTS_ADDED'}) do
    C:listen(e, function() C.onAnswer(nil) end)
end
-- Q-AH-14: a dropped message is sent again on the next tick.
C:listen('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED', function() query = nil end)
-- AH-40: his own use of the house window holds the searches 8 s.
C:listen('Game.houseUsed', function(fromAddon) if fromAddon == false then manualUntil = now() + C.MANUAL_PAUSE end end)
-- AH-23: a module's press asks for its item first: '<module>.checkFirst (item, bag, slot)'; AH-41: one asked after the
-- visit's own waits behind any press: '<module>.checkLater (item, why)'.
C:listen('Core.ready', function()
    for _, name in ipairs(FS.answering('houseChecks')) do
        C:listen(name .. '.checkFirst', function(item, bag, slot) C.searchNow(item, bag, slot, name) end)
        C:listen(name .. '.checkLater', function(item, why) C.addLater(item, why, name) end)
    end
end)

------------------------------------------------------------------------------------------------------------ asks
C:answer('check', C.check)
C:answer('floor', C.floor)
C:answer('formula', C.formula)
C:answer('open', function() return open end)
C:answer('market', function() return open and market or nil end)
C:answer('left', function() return #queue end)                                 -- AH-28: the checks still to run
-- UI-28b (12-06, at the Stormwind house: "i dont need to see "Every check of the visit runs..." everywhere a thousand times...  And the todo button being grayed out would be nice to see a waiting action on the button instead of just grayed out words."): what the house works at
-- for the whole visit, for the To do's working look: a scan, else the checks still to run and how far they went
C:answer('working', function()
    if not open then return nil end
    if scanning() then return {words = 'Scanning the house...'} end
    if #queue == 0 then return nil end
    return {words = string.format('Checking prices at the house... %d left', #queue), frac = doneN / (doneN + #queue)}
end)
-- This opening's answer for an item as the house listed it: {{price, qty, each, total, auction, mine}}, cheapest first;
-- nothing when it was not searched since the house opened (Q-AH-32: an older list's auctions may be gone).
C:answer('rows', function(key) return open and rows[tostring(key)] or nil end)
-- The items checked within maxAge at this market, in order.
C:answer('checked', function(maxAge, mkt)
    local out, t = {}, stamp()
    for k, c in pairs(checks(mkt)) do
        if type(c) == 'table' and c.at and (not maxAge or t - c.at <= maxAge) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end)
-- AH-28a: what is still being checked, the one searched now first, then the ones behind a press (later).
C:answer('checking', function()
    local out = {}
    for _, e in ipairs(queue) do
        local c = {key = e.key, why = e.why, by = e.by, name = FS.ask('Item data', 'name', FS.game.itemId(e.key)),
                   now = query and query.key == e.key or nil}
        if c.now then table.insert(out, 1, c) else out[#out + 1] = c end
    end
    for _, e in ipairs(later) do
        out[#out + 1] = {key = e.key, why = e.why, by = e.by, later = true, name = FS.ask('Item data', 'name', FS.game.itemId(e.key))}
    end
    return out
end)
-- AH-65: what the house is being waited on for, and how long.
C:answer('waitingFor', function()
    if not query then return nil end
    return FS.ask('Item data', 'name', query.id), math.max(0, math.floor(now() - query.at))
end)
-- AH-33: a search in flight or waiting holds the full scan; our listings' checks behind a press wait like a press.
-- AH-33a (12-11, "fix the auction house its takeing MINUTEs to just look up a handful of items... 11 items": the scan
-- began 2 s after the house opened, between the visit's first read, empty, and its second, which found the items, so
-- they waited the whole scan): the visit's opening reads hold it too, until the second has run
C:answer('houseWork', function()
    if not open then return nil end
    if query or #queue > 0 or reading then return 'busy' end
    if #later > 0 then return 'waiting' end
    return nil
end)
C:answer('debug', function()
    local n = 0
    for _ in pairs(checks()) do n = n + 1 end
    return {open = open, market = market, queue = #queue, later = #later, query = query and query.key, checks = n,
            floor = C.floor(), manualUntil = manualUntil, clock = now(), collected = C.collected}
end)

-------------------------------------------------------------------------------------------------- start and stop
-- AH-54: a check is kept a day.
C.def.init = function(m)
    local s = m:saved()
    local t = stamp()
    for _, list in pairs(type(s.checks) == 'table' and s.checks or {}) do
        for k, c in pairs(list) do
            if type(c) ~= 'table' or not c.at or t - c.at > C.KEEP then list[k] = nil end
        end
    end
end
C.def.beforeSave = function() if open then C.flush() end end                    -- DATA-02a: a reload at the house
C.def.off = function()
    open, query, queue, later = false, nil, {}, {}
    ticking, gen = false, gen + 1
end
