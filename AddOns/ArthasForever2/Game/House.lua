-- House (game): the auction house's reader and actions. At the house every check of the visit runs
-- first, one search at a time, before any press (AH-27): the bags' sells, then the buys, then the
-- bank's items. Every answer is saved (DATA-02) and the plan prices from it (Rules/House.lua).
-- Presses only post or buy, one action a press (Core/Exec.lua's shape). NS.Act hands the
-- 'house-sell' and 'house-buy' rows to NS.House.label(row) and NS.House.press(row).
-- Full scans are Game/Scan.lua's (AH-32..37): while one runs the house sends nothing (AH-34) and every
-- button says so (AH-28). Our own listings are read at the house and a stuck one is cancelled inside
-- his press, to be relisted (AH-26, Q-SEC-01); those checks wait behind any press (AH-41).
local ADDON, NS = ...
local G, U = NS.Game, NS.U
local HR = NS.HouseRules
local H = {}
NS.House = H

H.SHOW_DELAY = 1          -- Q-EVT-13: the house is read a beat after it opens
-- Q-AH-16: the lists are read anyway after this long. AH-65 (11-20, after a full scan in a busy Stormwind every search's
-- first ask went unanswered for 5 s and its second came back at once: "Waiting forever on each item"): 10 s (was 5)
H.SEARCH_WAIT = 10
H.EMPTY_WAIT = 0.5        -- an empty answer waits a beat: the other list may still fill
H.SEARCH_TRIES = 3        -- Q-AH-16, AH-39: three unanswered and the item waits for the next visit
H.READY_GRACE = 3         -- Q-AH-14: "not ready" for 3 s and the search goes anyway
H.MANUAL_PAUSE = 8        -- AH-40, Q-AH-36: his own use of the house window
H.POST_WAIT = 8           -- AH-21, Q-AH-22
H.ERROR_SPAN = 3          -- Q-AH-23: a red line this soon after a post is the post's
H.QUOTE_AGE = 60          -- Q-AH-28: a price answer is good for 60 s
H.QUOTE_WAIT = 6          -- Q-AH-28: an unanswered one is let go after 6 s
H.QUOTE_RETRY = 20        -- an automatic price ask is not repeated sooner (ours)
H.BID_WAIT = 15           -- Q-AH-33
H.BID_ERROR_WAIT = 3      -- Q-AH-34, AH-50
H.WON_SPAN = 120          -- Q-AH-34
H.LAND_SPAN = 60          -- Q-UNSURE-07: a buy landing in the bags at the house
H.LEVELS = 10             -- price levels a check keeps
H.FLIP_CHECKS = 10        -- AH-58: feed dips searched a visit, after the plan's checks (ours)
H.MOVING = 0.20           -- AH-05: a price that moved 20% (ours) may list 8 h
H.BUSY_FROM, H.BUSY_TO = 14, 23   -- AH-05, Q-AH-39: 2 pm to 11 pm on his clock
H.NEUTRAL = {['Gadgetzan'] = true, ['Booty Bay'] = true, ['Everlook'] = true}   -- Q-AH-04
H.scanAware = true       -- Game/Scan.lua: this file asks NS.Scan.blocking() itself
H.ACTIONS = {['house-post'] = true, ['house-buy'] = true, ['house-bid'] = true, ['house-cancel'] = true}
H.HOOKED = {'PlaceBid', 'StartCommoditiesPurchase', 'ConfirmCommoditiesPurchase', 'SendSearchQuery',
    'SendBrowseQuery', 'PostItem', 'PostCommodity', 'CancelAuction'}
H.STUCK_CHECKS = 10       -- AH-26: our listings searched a visit, the most worth first (ours)
H.CANCEL_WAIT = 8         -- AH-26: a cancel unanswered for 8 s is let go (ours, as a post's AH-21)
H.OWNED_WAIT = 1          -- Q-SEC-02: a block during the own-auctions ask, or this soon after it, is that ask's
H.BANDS = {[1] = 0.25, [2] = 1, [3] = 6, [4] = 18}     -- Q-AH-27: time-left bands, in hours

H.open = false
H.queue = {}              -- checks waiting: {key, kind = 'sell'|'buy'|'bank'|'owned', tries}
H.later = {}              -- AH-41: checks that wait while a post or a buy waits for its press (our listings)
H.owned = nil             -- AH-26, Q-AH-27: our auctions at this house: {at, now, list = {{auction, key, qty, buyout, status, left}}}
H.query = nil             -- the search in flight
H.rows = {}               -- this opening's result rows by item key (the auctions to buy)
H.quote = nil             -- the commodity price asked: {key, id, qty, at, how, unit, total}
H.confirming = nil        -- a post the house asked to confirm (AH-22)
H.done = {}               -- stacks posted since the last plan
H.bids = {}               -- every bid placed: a late "You won" still counts (Q-AH-33)
H.recent = {}             -- just bought, by item key (AH-49)
H.autoAt = {}

-- This visit (forgotten when the visit ends). CITY-08g: the tables live in the town visit's saved `act` table, so a
-- /reload at the house keeps them:
--   dead          auctions bought or refused (Q-AH-32, AH-51)
--   refused       bids refused, by item key (AH-51: twice and it waits)
--   unavailable   "price unavailable" answers (Q-AH-30: twice and it waits)
--   noQuote       prices never answered (AH-51: three times and it waits)
--   unanswered    searches never answered three times (Q-AH-16)
--   kindAsked     items searched again because their kind was unknown (Q-AH-17)
--   said          lines said once a visit
--   left          AH-26: listings he left to run (a click), by auction id
--   cancelled     AH-26: listings cancelled, by auction id
--   stuckQueued   AH-26: items whose listings were searched (H.STUCK_CHECKS a visit)
--   recentCancel  Q-UNSURE-08: a cancel's item landing in the bags at the house
H.VISIT_TABLES = {'dead', 'refused', 'unavailable', 'noQuote', 'unanswered', 'kindAsked', 'said', 'left', 'cancelled',
    'stuckQueued', 'recentCancel'}
function H.bindVisit(v)
    local t
    if v and type(v.act) == 'table' then
        if type(v.act.house) ~= 'table' then v.act.house = {} end
        t = v.act.house
    else
        t = {}
    end
    for _, k in ipairs(H.VISIT_TABLES) do
        if type(t[k]) ~= 'table' then t[k] = {} end
        H[k] = t[k]
    end
end
local function fresh() H.bindVisit(nil) end
fresh()

local function store() return NS.store end
local function now() return NS.store and NS.store:now() or G.now() end
local function clock() return G.clock() end
local function money(c) return U.money(c) end

-- A client call that says whether it ran (G.call cannot tell a nil answer from a failure).
local function safe(path, ...)
    local f = _G
    for part in path:gmatch('[^%.]+') do
        if type(f) ~= 'table' then return false, 'missing' end
        f = f[part]
    end
    if type(f) ~= 'function' then return false, 'missing' end
    return pcall(f, ...)
end

-- Q-EVT-01: an event this client does not know must not stop the file.
local function on(event, fn) pcall(G.on, event, fn) end

-- A rule context for this character, so a press prices exactly as the plan did.
function H.ctx()
    local me = G.charKey()
    return NS.Rules.context(store():view(), me, me, {id = 'AH-01', title = 'Sold at the house'},
        {holdingsOf = function() return {} end, want = function() end, remind = function() end, offer = function() end})
end

function H.name(key)
    local info = store() and store():get('iteminfo', tostring(U.itemId(key)))
    if info and info.name then return info.name end
    local n = U.itemId(key) and (G.call('GetItemInfo', U.itemId(key)))        -- a buy or flip not read yet
    return type(n) == 'string' and n or U.itemName(key)
end

-- AH-64 (11-20: "i started going through the list and just saw error after error in the chat message ... it was not a
-- good experience at all"): what did not go through at the house is said on its own row (the visit's pass, AH-51)
-- and once, in one line, when the house closes: never a chat line each. {full, short} a visit, in order.
H.visitNotes = {}
local function note(full, short)
    for _, n in ipairs(H.visitNotes) do if n.full == full then return end end
    H.visitNotes[#H.visitNotes + 1] = {full = full, short = short or full}
end
H.note = note
-- The one line at closing: "Not done at the house this visit (2): Yorgen Bracers (no answer), Copper Bar (too dear)."
function H.notesLine()
    if #H.visitNotes == 0 then return nil end
    local parts = {}
    for _, n in ipairs(H.visitNotes) do parts[#parts + 1] = n.short end
    return string.format('Not done at the house this visit (%d): %s. Each row says why.', #parts, table.concat(parts, ', '))
end

local function sayOnce(key, text, short)
    if H.said[key] == text then return end
    H.said[key] = text
    note(text, short)
end

---------------------------------------------------------------------------------------------------
-- Where we are.

-- The faction house, or a neutral one: a market of its own with a 15% cut (Q-AH-04).
function H.whichMarket()
    local home = G.market()
    local sub, zone = G.call('GetSubZoneText') or '', G.call('GetZoneText') or ''
    if H.NEUTRAL[sub] or H.NEUTRAL[zone] then return (home:gsub('[^:]+$', 'Neutral')), 0.15 end
    return home, HR.CUT
end

-- The bag slots holding an item key now, and how many (Q-AH-21: never a cached count).
function H.slots(key)
    key = tostring(key)
    local out, n = {}, 0
    for _, bag in ipairs(NS.Readers.bagIds()) do
        local size = G.call('C_Container.GetContainerNumSlots', bag) or 0
        for slot = 1, size do
            local info = G.call('C_Container.GetContainerItemInfo', bag, slot)
            if type(info) == 'table' and info.itemID then
                local k = U.itemKey(info.hyperlink) or tostring(info.itemID)
                if k == key then
                    out[#out + 1] = {bag = bag, slot = slot, count = info.stackCount or 1, locked = info.isLocked}
                    n = n + (info.stackCount or 1)
                end
            end
        end
    end
    return out, n
end

function H.location(bag, slot)
    if ItemLocation and ItemLocation.CreateFromBagAndSlot then
        local ok, loc = pcall(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
        if ok and loc then return loc end
    end
    return {bagID = bag, slotIndex = slot}
end

-- The key a search asks with (Q-AH-18): the bag item's own, else a Classic suffix, else the id;
-- Forever's roll is a bonus no key can name, so other rolls' rows are dropped when read.
function H.searchKey(key)
    local id = U.itemId(key)
    if C_AuctionHouse and C_AuctionHouse.GetItemKeyFromItem then
        local slots = H.slots(key)
        if slots[1] then
            local ik = G.call('C_AuctionHouse.GetItemKeyFromItem', H.location(slots[1].bag, slots[1].slot))
            if ik then return ik end
        end
    end
    local suffix = tonumber(tostring(key):match('^%d+:(%-%d+)$'))
    if suffix then return G.call('C_AuctionHouse.MakeItemKey', id, 0, suffix) or {itemID = id} end
    return G.call('C_AuctionHouse.MakeItemKey', id) or {itemID = id}
end

-- Q-AH-14: the throttle, where the client has one; "not ready" for 3 s and we send anyway.
local function scanning() return NS.Scan ~= nil and NS.Scan.blocking() end   -- AH-34

function H.ready()
    if scanning() then return false end                                   -- AH-34
    if clock() < (H.manualUntil or 0) then return false end              -- AH-40
    if not (C_AuctionHouse and C_AuctionHouse.IsThrottledMessageSystemReady) then return true end
    local r = G.call('C_AuctionHouse.IsThrottledMessageSystemReady')
    if r ~= false then H.notReadySince = nil; return true end
    H.notReadySince = H.notReadySince or clock()
    return clock() - H.notReadySince >= H.READY_GRACE
end

---------------------------------------------------------------------------------------------------
-- This visit's passes (AH-25, AH-51): kept as a fact so the rules withdraw the offer.

function H.pass(kind, key, why)
    key = tostring(key)
    if H.isPassed(kind, key) then return false end
    local me = G.charKey()
    local v = U.copy(store():get('houseVisit', me) or {})
    v.passed = v.passed or {}
    v.passed[key] = {kind = kind, why = why, at = now()}
    v.town = v.town or (NS.Pos and NS.Pos.town and (NS.Pos.town())) or nil
    store():set('houseVisit', me, v)
    if kind == 'sell' and why ~= H.SKIPPED then pcall(H.noteBankTrip, key) end
    return true
end
H.SKIPPED = 'skipped by you'

-- BANK-08: a sale the house passed after its stack came out of the bank for it this visit (the bank's
-- moves, Game/ExecBank.lua) went bank, house and back for nothing: recorded, so the bank's copy comes out
-- again only on a yes the house still reuses (Rules/House.lua, AH-01).
function H.noteBankTrip(key)
    local moves = NS.Act and NS.Act.visit and NS.Act.visit.bankMoves
    local m = moves and moves[key]
    if not (m and m.last == 'take') then return end
    local rk = HR.key(H.market or G.market(), key)
    local r = U.copy(store():get('houseRecord', rk) or {})
    r.bankTrip = now()
    store():set('houseRecord', rk, r)
end

function H.isPassed(kind, key)
    local v = store() and store():get('houseVisit', G.charKey())
    local p = v and v.passed and v.passed[tostring(key)]
    if p and (not kind or p.kind == kind) then return p end
    return nil
end

-- A pass he took back (UI/HouseTab.lua: a click on a row he skipped brings it back, UI rows never vanish).
function H.unpass(kind, key)
    key = tostring(key)
    local p = H.isPassed(kind, key)
    if not p then return false end
    local me = G.charKey()
    local v = U.copy(store():get('houseVisit', me) or {})
    if v.passed then v.passed[key] = nil end
    store():set('houseVisit', me, v)
    return true
end

-- The visit's end forgets it (the next visit tries again, AH-25, AH-54). CITY-08g: the town visit's own end (Game/Sched.lua),
-- which a /reload keeps and a flight or hearth from town to town still counts.
function H.visitOver()
    local me = G.charKey()
    local v = store() and store():get('houseVisit', me)
    if v and next(v) then store():set('houseVisit', me, {}) end
    fresh()
end

---------------------------------------------------------------------------------------------------
-- Checks: what this visit asks the house, in order (AH-27, AH-31).

-- A spare stack the house might take: anything the plan sells, banks or holds, and what it
-- vendors when the house could beat the vendor: its usual price does, or it is green or blue gear
-- priced by item level (AH-16), which has no usual price until the house is asked.
function H.mightSell(ctx, plan, h)
    if not HR.sellable(ctx, h) then return false end
    local s = plan.stacks and plan.stacks[h.id]
    for _, p in ipairs(s and s.parts or {}) do
        if p.fate == 'sell' or p.fate == 'bank' or p.fate == 'hold' then return true end
        if p.fate == 'vendor' then
            local usual = ctx:usual(h.item)
            if usual and usual * (1 - HR.CUT) * HR.VENDOR_WINS > ctx:vendorPrice(h.item) then return true end
            if HR.ladderLevel(ctx, h.item) then return true end
        end
    end
    return false
end

function H.buildQueue()
    H.queue = {}
    local plan = NS.plan
    if not plan and NS.Sched and NS.Sched.current then
        local ok, p = pcall(NS.Sched.current)
        plan = ok and p or nil
    end
    if not plan then return end
    local me = G.charKey()
    local ctx = H.ctx()
    local seen, entryOf = {}, {}
    local function add(key, kind, why, quiet, part)
        key = tostring(key)
        if seen[key] then
            if not quiet and entryOf[key] then entryOf[key].quiet = nil end   -- AH-29b: one want that could buy it speaks
            return
        end
        seen[key] = true
        if H.unanswered[key] then return end
        local chk, age = ctx:houseCheck(key)
        -- AH-30a (11-22: "there is always so much food it has to search for ... can we make this shorter"; "go ahead with
        -- whatever you recommend"): a buy of a commodity (its price is the house's own quote at the purchase) reuses its
        -- check for the hour a check counts as live; a post, and gear, keep the 15 minutes
        local reuse = (kind == 'buy' and type(chk) == 'table' and chk.commodity == true) and HR.LIVE or HR.REUSE
        if age and age < reuse then return end                          -- AH-30: reused for 15 min
        local e = {key = key, kind = kind, tries = 0, why = why, quiet = quiet or nil, part = part or nil}   -- AH-43b
        H.queue[#H.queue + 1] = e
        entryOf[key] = e
    end
    local holdings = plan.holdings and plan.holdings[me] or {}
    for _, h in ipairs(holdings) do
        if h.place == 'bags' and H.mightSell(ctx, plan, h) then add(h.item, 'sell', 'In your bags: is it worth posting?') end
    end
    -- every buy, To do's included: what the house was picked for, what has no source, and what
    -- the house had none of before (AH-54: searched again on the next visit)
    for _, w in ipairs(plan.wants or {}) do
        -- AH-27a (11-22, Idlewood's check list of eleven foods trickling down from another character): a want that only
        -- comes by mail (FIGHT-40's onlyMail) is never bought, so never searched
        if w.char == me and w.acquire and not w.onlyMail and (w.count or 0) - (w.have or 0) > 0 then
            local house, any, waits = false, false, true
            for _, s in ipairs(w.sources or {}) do
                any = true
                if s.kind == 'house' then house = true end
                if not s.waiting then waits = false end
            end
            -- AH-29b (11-18: six "too dear" lines, three of them for buys Bumblewit's gold could not make at any
            -- price): a want whose gold is short (MONEY-24's noBuy, or every source waiting) is still checked,
            -- but says nothing when the house is over its limit
            local quiet = w.noBuy or (any and waits) or w.quietCheck or false          -- PROF-64, PROF-69: a dip, a pattern
            local why = 'To buy: ' .. tostring(w.why or 'for your list')
            for _, item in ipairs(w.items or {}) do
                if HR.buyable(ctx, item) and (house or not any or ctx:houseCheck(item)) then
                    add(item, 'buy', why, quiet, w.rule == 'PROF-01')
                end
            end
            for _, s in ipairs(w.sources or {}) do                          -- a flip's want names its item here
                if s.kind == 'house' and s.item then add(s.item, 'buy', why, quiet) end
            end
        end
    end
    for _, h in ipairs(holdings) do
        if h.place == 'bank' and H.mightSell(ctx, plan, h) then add(h.item, 'bank', 'In your bank: is it worth posting?') end
    end
    -- CRATE-04e: the crates that could be nearly free get a live search every visit (quiet: never "too dear")
    if NS.Crate and NS.Crate.toWatch then
        local ok, list = pcall(NS.Crate.toWatch, ctx)
        for _, item in ipairs(ok and list or {}) do add(item, 'buy', 'A nearly free crate? Its turn-in pays 90% back', true) end
    end
    -- AH-58: the price feed's dips get a live search after the plan's own checks (at most H.FLIP_CHECKS)
    if NS.Earn and NS.Earn.toCheck then
        local ok, list = pcall(NS.Earn.toCheck, ctx, H.FLIP_CHECKS)
        for _, item in ipairs(ok and list or {}) do add(item, 'buy', 'A possible flip: listed under its usual price?') end
    end
end

function H.checksLeft() return #H.queue end

-- AH-28a (11-17: "when i'm at the auction house id like to know what it is searching for"): the checks
-- still to run, the one searched now first: {key, kind, name, why, now}. Then the ones that wait behind
-- a press (AH-41), marked `later`.
function H.checking()
    local out, nowKey = {}, H.query and H.query.key
    for _, e in ipairs(H.queue) do
        local c = {key = e.key, kind = e.kind, why = e.why, name = H.name(e.key), now = e.key == nowKey or nil}
        if c.now then table.insert(out, 1, c) else out[#out + 1] = c end
    end
    for _, e in ipairs(H.later) do
        out[#out + 1] = {key = e.key, kind = e.kind, why = e.why, name = H.name(e.key), later = true}
    end
    return out
end

-- A search now, ahead of the rest (a press: AH-23, AH-53).
function H.searchNow(key, kind)
    key = tostring(key)
    for i, e in ipairs(H.queue) do if e.key == key then table.remove(H.queue, i); break end end
    table.insert(H.queue, 1, {key = key, kind = kind, tries = 0})
    H.rows[key] = nil
    if not H.query and not H.busy() then H.send(H.queue[1]) end
end

function H.send(e)
    if not H.ready() then return false end
    local ik = H.searchKey(e.key)
    e.tries = e.tries + 1
    local ok = safe('C_AuctionHouse.SendSearchQuery', ik, {{sortOrder = 0, reverseSort = false}}, true)   -- Q-AH-15
    if not ok then                                                       -- Q-AH-16: only a sent search is "searching"
        if e.tries >= H.SEARCH_TRIES then H.unanswerable(e) end
        return false
    end
    H.query = {entry = e, key = e.key, id = U.itemId(e.key), ik = ik, at = clock()}
    return true
end

local function dequeue(e)
    for i, x in ipairs(H.queue) do if x == e then table.remove(H.queue, i); return end end
end

-- The lists the house filled for the search in flight (Q-AH-15..19, Q-AH-26).
function H.readRows(q)
    local rows, owners, anyOwner = {}, {}, false
    local cn = G.call('C_AuctionHouse.GetCommoditySearchResultsQuantity', q.id) or 0
    local inn = q.ik and G.call('C_AuctionHouse.GetItemSearchResultsQuantity', q.ik) or 0
    local commodity
    if cn > 0 and inn == 0 then commodity = true elseif inn > 0 and cn == 0 then commodity = false end
    if cn > 0 and commodity ~= false then
        for i = 1, cn do
            local r = G.call('C_AuctionHouse.GetCommoditySearchResultInfo', q.id, i)
            if type(r) == 'table' and (r.unitPrice or 0) > 0 then
                rows[#rows + 1] = {price = r.unitPrice, qty = r.quantity or 0, auction = r.auctionID,
                    mine = (r.containsOwnerItem or r.containsAccountItem) and true or false}
            end
        end
    elseif inn > 0 then
        local info = store():get('iteminfo', tostring(q.id))
        local stack = info and tonumber(info.stack)
        for i = 1, inn do
            local r = G.call('C_AuctionHouse.GetItemSearchResultInfo', q.ik, i)
            if type(r) == 'table' and type(r.itemLink) == 'string' then
                local rk = U.itemKey(r.itemLink)
                if rk and rk ~= q.key then r = nil end                       -- Q-AH-18: another roll
            end
            if type(r) == 'table' and (r.buyoutAmount or 0) > 0 then
                local qty = r.quantity or 1
                local owner = (r.owners and r.owners[1]) or r.owner
                if owner and owner ~= '' then owners[owner] = true; anyOwner = true end
                local mine = (r.containsOwnerItem or r.containsAccountItem) and true or false
                -- Q-AH-19: one row for several like auctions of what never stacks: each one's price
                if qty > 1 and stack ~= nil and (stack <= 1 or qty > stack) then
                    rows[#rows + 1] = {price = r.buyoutAmount, qty = qty, each = true, total = r.buyoutAmount,
                        auction = r.auctionID, mine = mine}
                else
                    rows[#rows + 1] = {price = math.floor(r.buyoutAmount / qty), qty = qty, total = r.buyoutAmount,
                        auction = r.auctionID, mine = mine}
                end
            end
        end
    end
    table.sort(rows, function(a, b) return a.price < b.price end)
    local sellers
    if anyOwner then sellers = 0; for _ in pairs(owners) do sellers = sellers + 1 end end   -- Q-AH-10
    return {rows = rows, commodity = commodity, sellers = sellers, filled = cn > 0 or inn > 0}
end

-- An answer: for the search in flight when it names its item, or names none and a list is filled.
function H.answer(id)
    local q = H.query
    if not q or (id and id ~= q.id) then return end
    local r = H.readRows(q)
    if r.filled then return H.finish(q, r) end
    if id then q.emptyAt = q.emptyAt or clock() end
end

function H.finish(q, r)
    if H.query == q then H.query = nil end
    dequeue(q.entry)
    H.rows[q.key] = r.rows
    H.save(q.key, r)
    pcall(H.recordCheck, q.key, r)
    H.tooDear(q.entry)
end

---------------------------------------------------------------------------------------------------
-- DATA-02a (11-17: "all scans are valuable and count"): every item search at the house also goes to the
-- price server, through the desktop app like a scan: one partial scan a visit, in the scan's own rows
-- (key,count,buyout,minBid,bidAmount,timeLeft,self), written when the house closes. The server keeps one
-- scan a contributor a minute, so a visit's checks are one scan, clear of a full scan by over a minute.
H.SCAN_GAP = 61
H.EACH_MAX = 50          -- like auctions of what never stacks, each its own row (at most this many)
function H.recordCheck(key, r)
    if not H.market or not r or type(r.rows) ~= 'table' then return end
    local p = H.checkScan
    if p and p.market ~= H.market then H.flushChecks(); p = nil end
    if not p then
        p = {market = H.market, at = now(), items = {}, sellers = {}, byKey = {}}
        H.checkScan = p
    end
    local list = {}
    for _, row in ipairs(r.rows) do
        local mine = row.mine and 1 or 0
        if row.each then
            for _ = 1, math.min(row.qty or 1, H.EACH_MAX) do list[#list + 1] = table.concat({key, 1, row.price, 0, 0, 0, mine}, ',') end
        else
            local qty = math.max(1, row.qty or 1)
            list[#list + 1] = table.concat({key, qty, row.total or (row.price or 0) * qty, 0, 0, 0, mine}, ',')
        end
    end
    p.byKey[key] = list                                                      -- searched again: the newest answer
    if type(r.sellers) == 'number' and r.sellers > 0 then p.sellers[key] = r.sellers end
    if not p.items[key] and NS.Scan and NS.Scan.meta then p.items[key] = NS.Scan.meta(key) end
end

-- A saved scan of `market` within a minute of `at` (a check scan, or a full one), not yet sent: the
-- desktop drops what it imported at the next load.
local function nearScan(market, at, wantChecks)
    for _, sc in ipairs(NS.Scan.saved().scans) do
        if type(sc) == 'table' and sc.market == market and (sc.checks and true or false) == wantChecks
                and math.abs((tonumber(sc.at) or 0) - at) < H.SCAN_GAP then return sc end
    end
end

function H.flushChecks()
    local p = H.checkScan
    H.checkScan = nil
    if not p or not NS.Scan or not NS.Scan.saved then return end
    local keys = U.keys(p.byKey)
    if #keys == 0 then return end
    -- two visits a minute apart: one scan
    local into = nearScan(p.market, p.at, true)
    if into then
        local keep = {}
        for _, row in ipairs(into.rows or {}) do
            local k = row:match('^([^,]+),')
            if not p.byKey[k] then keep[#keep + 1] = row end
        end
        for _, k in ipairs(keys) do for _, row in ipairs(p.byKey[k]) do keep[#keep + 1] = row end end
        into.rows, into.n = keep, #keep
        into.sellers, into.items = into.sellers or {}, into.items or {}
        for k, v in pairs(p.sellers) do into.sellers[k] = v end
        for k, v in pairs(p.items) do into.items[k] = into.items[k] or v end
        return into
    end
    local at = p.at
    for _ = 1, 5 do                                                          -- clear of a full scan by over a minute
        local full = nearScan(p.market, at, false)
        if not full then break end
        at = (tonumber(full.at) or at) - H.SCAN_GAP
    end
    local rows = {}
    for _, k in ipairs(keys) do for _, row in ipairs(p.byKey[k]) do rows[#rows + 1] = row end end
    local scan = {v = 2, id = p.market .. ':' .. at .. ':checks', market = p.market, at = at, by = NS.Scan.contributor(),
        n = #rows, rows = rows, sellers = p.sellers, items = p.items, partial = true, checks = true, ms = 0, build = NS.VERSION}
    table.insert(NS.Scan.saved().scans, scan)
    return scan
end

-- A full scan saved: a check scan of the same market within a minute moves before it (the server would
-- keep only the first of the two it was sent, and the desktop sends the older first).
function H.clearChecksOf(full)
    local fat = tonumber(full and full.at)
    if not fat then return end
    if H.checkScan and H.checkScan.market == full.market and math.abs(H.checkScan.at - fat) < H.SCAN_GAP then
        H.checkScan.at = fat - H.SCAN_GAP
    end
    for _, sc in ipairs(NS.Scan.saved().scans) do
        if type(sc) == 'table' and sc.checks and sc.market == full.market and math.abs((tonumber(sc.at) or 0) - fat) < H.SCAN_GAP then
            sc.at = fat - H.SCAN_GAP
            sc.id = sc.market .. ':' .. sc.at .. ':checks'
        end
    end
end

-- AH-29a (11-17: 60 Bronze Bars, usually 1s 64c, were 4s 88c at the house; the buy left the list and nothing
-- said why): a buy for the list that the check finds over its limit says so.
function H.tooDear(e)
    if not e or e.kind ~= 'buy' or e.quiet or not tostring(e.why or ''):find('^To buy') then return end
    local ctx = H.ctx()
    local limit = HR.buyLimit and HR.buyLimit(ctx, e.key, e.part)
    local c = ctx:houseCheck(e.key)
    if limit and c and c.low and c.low > limit then
        sayOnce('buy:' .. e.key, string.format('%s: %s each at the house now, usually %s (your limit %s): too dear, not bought.',
            H.name(e.key), money(c.low), money(HR.buyBase(ctx, e.key) or 0), money(limit)), H.name(e.key) .. ' (too dear)')
    end
end

-- Searched three times and never answered: no new price (a sale waits in the bank on its old
-- one), and the item is left for this visit (Q-AH-16).
function H.unanswerable(e)
    dequeue(e)
    if H.query and H.query.entry == e then H.query = nil end
    H.unanswered[e.key] = true
    if e.kind == 'owned' then return end                                 -- AH-26: our listing just runs its time
    H.pass(e.kind == 'buy' and 'buy' or 'sell', e.key, 'the house gave no answer')
end

function H.timeout(q)
    local r = H.readRows(q)
    if r.filled then return H.finish(q, r) end
    H.query = nil
    if q.entry.tries >= H.SEARCH_TRIES then H.unanswerable(q.entry) end
end

-- The house's own deposit for the bags' stack (Q-AH-02), and whether the 1s minimum still stands.
function H.depositQuote(key, commodity)
    local slots, n = H.slots(key)
    if not slots[1] then return nil end
    local id = U.itemId(key)
    if commodity == nil then
        local info = store():get('iteminfo', tostring(id))
        commodity = info ~= nil and (info.stack or 1) > 1
    end
    local d = {}
    if commodity then
        d.qty = n
        for dur = 1, 3 do d[dur] = G.call('C_AuctionHouse.CalculateCommodityDeposit', id, dur, n) end
    else
        d.qty = 1
        local loc = H.location(slots[1].bag, slots[1].slot)
        for dur = 1, 3 do d[dur] = G.call('C_AuctionHouse.CalculateItemDeposit', loc, dur, 1) end
    end
    for dur = 1, 3 do if type(d[dur]) ~= 'number' or d[dur] <= 0 then d[dur] = nil end end
    if not d[3] then return nil end                                      -- nil or 0: the formula
    H.noteFloor(key, d)
    return d
end

function H.setHouse(fn)
    local m = H.market or G.market()
    local h = U.copy(store():get('house', m) or {})
    fn(h)
    store():set('house', m, h)
end

function H.noteFloor(key, d)
    local formula = HR.depositFormula(H.ctx(), key, d.qty, 3)
    local value
    if d[3] < HR.DEPOSIT_FLOOR then value = 1                            -- the minimum dropped
    elseif d[3] == HR.DEPOSIT_FLOOR and formula < HR.DEPOSIT_FLOOR then value = HR.DEPOSIT_FLOOR end
    if not value then return end
    local h = store():get('house', H.market or G.market())
    if h and h.floor and h.floor.value == value then return end
    H.setHouse(function(x) x.floor = {value = value, at = now()} end)
end

-- DATA-02: every answer is the item's newest price.
function H.save(key, r)
    local rk = HR.key(H.market, key)
    local prev = store():get('houseCheck', rk)
    local by, count, mine = {}, 0, 0
    for _, row in ipairs(r.rows) do
        if row.mine then mine = mine + row.qty                           -- Q-AH-26: ours are no competitor
        else by[row.price] = (by[row.price] or 0) + row.qty; count = count + row.qty end
    end
    local levels = {}
    for p, n in pairs(by) do levels[#levels + 1] = {price = p, qty = n} end
    table.sort(levels, function(a, b) return a.price < b.price end)
    while #levels > H.LEVELS do table.remove(levels) end
    local commodity = r.commodity
    if commodity == nil and prev then commodity = prev.commodity end
    store():set('houseCheck', rk, {at = now(), low = levels[1] and levels[1].price, lowQty = levels[1] and levels[1].qty,
        count = count, levels = levels, mine = mine, sellers = r.sellers, commodity = commodity,
        deposit = H.depositQuote(key, commodity)})
end

---------------------------------------------------------------------------------------------------
-- The tick: one search at a time, answers that never come, prices kept fresh.

function H.busy()
    local b = NS.Exec.busy
    if b and H.ACTIONS[b.def.name] and not b.waitingPress then return true end
    local q = H.quote
    if q and q.how == 'press' and not q.total and clock() - q.at <= H.QUOTE_WAIT then return true end
    return false
end

-- AH-65: what the house is being waited on for, and how long: "Waiting for the house: Yorgen Bracers (7 s)".
function H.waitingText()
    local b = NS.Exec.busy
    local name, since
    if b and H.ACTIONS[b.def.name] and b.step then name, since = b.step.name or (b.step.key and H.name(b.step.key)), b.step.actedAt or b.at end
    local q = H.quote
    if not name and q then name, since = H.name(q.key), q.at end
    if not name then return 'Waiting for the house...' end
    local s = since and math.max(0, math.floor(clock() - since)) or nil
    return string.format('Waiting for the house: %s%s', tostring(name), s and string.format(' (%d s)', s) or '')
end

function H.tick()
    if not H.open then return end
    local t = clock()
    local q = H.query
    if q then
        if q.dropped then H.query = nil                                  -- Q-AH-14: sent again
        elseif q.emptyAt and t - q.emptyAt >= H.EMPTY_WAIT then H.finish(q, H.readRows(q))
        elseif t - q.at >= H.SEARCH_WAIT then H.timeout(q) end
    end
    H.quoteTick(t)
    for i = #H.bids, 1, -1 do if t - (H.bids[i].at or t) > H.WON_SPAN then table.remove(H.bids, i) end end
    if H.query or H.busy() or H.confirming then return end
    if H.queue[1] then H.send(H.queue[1]); return end
    -- AH-41 (11-13: the bank's checks ran one a second under a ready Post): a check asked after the
    -- visit's own (our listings, AH-26) waits while a post or a buy waits for its press
    if H.later[1] and not H.waitsPress() then
        local e = table.remove(H.later, 1)
        H.queue[#H.queue + 1] = e
        H.send(e)
        return
    end
    H.autoQuote()
end

-- What a press would do at the house now: a post or the check its press makes, a buy's search, price or
-- purchase (as Game/Scan.lua's rowWaits reads them).
function H.rowWaits(r)
    if r.grey then return false end
    if r.kind == 'house-sell' then
        for _, s in ipairs(r.steps or {}) do
            if H.openStep(s) then
                local p, _, kind = H.preparePost(s, true)
                if p or kind == 'check' then return true end
            end
        end
        return false
    end
    if r.kind == 'house-buy' and r.steps and r.steps[1] then
        local rc = H.recent[tostring(r.steps[1].item)]
        if rc and (NS.planRev or -1) < rc.rev then return false end
        local step = H.buyPlan(r).step
        return step == 'search' or step == 'quote' or step == 'pricing' or step == 'buy' or step == 'bid'
    end
    return false
end

local function anyRowWaits(kind)
    local e = NS.errands
    for _, r in ipairs(e and e.rows or {}) do
        if not kind or r.kind == kind then
            local ok, w = pcall(H.rowWaits, r)
            if not ok or w then return true end                             -- unsure: it waits
        end
    end
    return false
end

-- AH-26: something still waits to sell here: a post, its check, its confirm.
function H.sellsWaiting()
    if H.confirming then return true end
    local b = NS.Exec.busy
    if b and b.def.name == 'house-post' then return true end
    return anyRowWaits('house-sell')
end

-- AH-41: a post or a buy waits for his press (a confirm, a priced buy, a ready row), or a stuck listing's
-- cancel does (one at a time, AH-26). Read at most once a second (the posts read the bags).
function H.waitsPress()
    local t = clock()
    local m = H.waitMemo
    if m and t - m.at < 1 then return m.v end
    local v = H.confirming ~= nil
    local b = NS.Exec.busy
    if not v and b and H.ACTIONS[b.def.name] and b.waitingPress then v = true end
    local q = H.quote
    if not v and q and q.total and t - q.at <= H.QUOTE_AGE then v = true end
    if not v then v = anyRowWaits(nil) end
    if not v then v = H.cancelWaits() end
    H.waitMemo = {at = t, v = v}
    return v
end

---------------------------------------------------------------------------------------------------
-- Posting (AH-05, AH-19..25, Q-AH-01, Q-AH-17, Q-AH-20..25).

-- Hours of a listing from `from` that fall in his busy hours, on this computer's clock (Q-AH-39).
function H.busyHours(from, hours)
    local n = 0
    for t = from, from + hours * 3600 - 1, 900 do
        local d = date and date('*t', t)
        if d and d.hour >= H.BUSY_FROM and d.hour < H.BUSY_TO then n = n + 900 end
    end
    return n / 3600
end

-- AH-05: 24 h. 8 h only for a moving price, with at least half of it in the busy hours, and
-- never when 24 h costs the same deposit.
function H.duration(ctx, key, commodity, n, loc)
    local p = ctx:price(key)
    local moving = p and (p.ref or 0) > 0 and (p.last or 0) > 0 and math.abs(p.last - p.ref) / p.ref > H.MOVING
    if not moving then return 3 end
    if H.busyHours(G.now(), HR.HOURS[2]) < HR.HOURS[2] * 0.5 then return 3 end
    local id = U.itemId(key)
    local d8 = commodity and G.call('C_AuctionHouse.CalculateCommodityDeposit', id, 2, n) or G.call('C_AuctionHouse.CalculateItemDeposit', loc, 2, 1)
    local d24 = commodity and G.call('C_AuctionHouse.CalculateCommodityDeposit', id, 3, n) or G.call('C_AuctionHouse.CalculateItemDeposit', loc, 3, 1)
    if type(d8) == 'number' and type(d24) == 'number' and d8 >= d24 then return 3 end
    return 2
end

-- How many of an item this character's plan sends to the house from the bags.
function H.sellCount(key)
    local plan, me, n = NS.plan, G.charKey(), 0
    for _, h in ipairs(plan and plan.holdings and plan.holdings[me] or {}) do
        if h.item == key and h.place == 'bags' then
            local s = plan.stacks[h.id]
            for _, p in ipairs(s and s.parts or {}) do if p.fate == 'sell' then n = n + p.count end end
        end
    end
    return n
end

-- A step still to post: not done, not passed, not waiting in the bank.
function H.openStep(s)
    return not H.done[s.stack] and not H.isPassed('sell', s.item)
end

-- The post a press would make for a step, or nil, why, and what to do instead: 'check' (search it
-- first), 'pass' (leave it for this visit), 'wait' (not in the bags).
function H.preparePost(s, dry)
    local key = tostring(s.item)
    local ctx = H.ctx()
    local check, age = ctx:houseCheck(key, HR.LIVE)
    if not check or age > HR.REUSE then return nil, 'checking its price first', 'check' end   -- AH-23, AH-30
    if check.commodity == nil and not H.kindAsked[key] then                  -- Q-AH-17: the kind first
        if not dry then H.kindAsked[key] = true end
        return nil, 'checking how the house lists it', 'check'
    end
    -- The plan's own stack: a copy of the same item kept for something else is never posted. A
    -- commodity posts by the unit from any of its stacks, as many as the plan sells.
    local slots, have = H.slots(key)
    local commodity = HR.commodity(ctx, key, check)
    local slot
    for _, x in ipairs(slots) do
        if s.from == 'bags' and x.bag == s.bag and x.slot == s.slot then slot = x end
    end
    if not slot and commodity then
        for _, x in ipairs(slots) do if not x.locked then slot = x; break end end
    end
    local want = H.sellCount(key)
    if not slot or slot.locked or want <= 0 then return nil, 'not in your bags', 'wait' end
    local n = commodity and math.min(have, want) or 1                          -- Q-AH-21: what the bags hold now
    local q = HR.quote(ctx, key, n, check)
    if q.action ~= 'post' then return nil, q.why, 'pass' end
    n = q.count
    local loc = H.location(slot.bag, slot.slot)
    local duration = H.duration(ctx, key, commodity, n, loc)
    local id = U.itemId(key)
    local deposit
    if commodity then deposit = G.call('C_AuctionHouse.CalculateCommodityDeposit', id, duration, n)
    else deposit = G.call('C_AuctionHouse.CalculateItemDeposit', loc, duration, 1) end
    if type(deposit) ~= 'number' or deposit <= 0 then deposit = HR.deposit(ctx, key, n, duration, nil, commodity) end
    local purse = G.call('GetMoney') or 0
    if deposit > purse then                                                    -- AH-21, Q-AH-22
        return nil, string.format('the deposit is %s and you have %s', money(deposit), money(purse)), 'pass'
    end
    return {key = key, id = id, stack = s.stack, name = H.name(key), bag = slot.bag, slot = slot.slot, loc = loc,
        n = n, unit = q.unit, bid = q.bid, duration = duration, commodity = commodity, deposit = deposit,
        copperTest = (not commodity) and q.unit % 100 ~= 0 or nil}
end

local function postCall(p, confirm)
    local fn = (confirm and 'Confirm' or '') .. (p.commodity and 'PostCommodity' or 'PostItem')
    if p.commodity then return safe('C_AuctionHouse.' .. fn, p.loc, p.duration, p.n, p.unit) end
    return safe('C_AuctionHouse.' .. fn, p.loc, p.duration, 1, p.bid, p.unit)     -- whole silver unless AH-19b allows copper
end

NS.Exec.define{
    name = 'house-post',
    events = {'AUCTION_HOUSE_AUCTION_CREATED', 'UI_ERROR_MESSAGE', 'AUCTION_HOUSE_SHOW_ERROR'},
    timeout = H.POST_WAIT, retries = 1, press = true,
    check = function(p)
        if p.failed then return false, p.failed end
        if not H.open then return false, 'the house is closed' end
        if p.actedAt and clock() - p.actedAt >= H.POST_WAIT then             -- AH-21: unanswered for 8 s
            p.failed = 'no answer from the house'
            return false, p.failed
        end
        return true
    end,
    act = function(p)
        p.actedAt = clock()                                                  -- Q-AH-23: pending before the call
        if p.confirmNeeded then                                              -- AH-22: this press confirms
            p.confirmNeeded = nil
            H.confirming = nil
            postCall(p, true)
            return
        end
        local ok, confirm = postCall(p)
        if p.failed or not NS.Exec.busy then return end                     -- refused during the call
        if not ok then p.failed = 'the house refused the post'; NS.Exec.cancel(p.failed); return end
        if confirm == true then postCall(p, true) end                       -- Q-AH-24: in the same press
    end,
    confirm = function(p, event, a, b)
        if event == 'AUCTION_HOUSE_AUCTION_CREATED' then                     -- Q-AH-25
            p.auction = tonumber(a)                                          -- AH-26: its own listing is known by it
            return true
        end
        if event == 'UI_ERROR_MESSAGE' then
            if p.actedAt and clock() - p.actedAt <= H.ERROR_SPAN then
                p.failed = tostring(type(b) == 'string' and b or a)
                return false, p.failed
            end
            return
        end
        -- AUCTION_HOUSE_SHOW_ERROR names why (AH-21a: the reason is kept with the item)
        p.refusal = H.errorName(a)
        p.failed = 'the house refused it' .. (p.refusal and (': ' .. p.refusal) or '')
        return false, p.failed
    end,
    after = function(p, result, why) H.afterPost(p, result, why) end,
}

-- AH-19b: the house's answer to a single item priced with copper, kept for good.
function H.copperAnswer(p, ok)
    if not (p and p.copperTest) then return end
    local q = store():get('houseQuirks', 'account') or {}
    if q.copper == ok then return end
    q = U.copy(q)
    q.copper, q.at = ok, now()
    store():set('houseQuirks', 'account', q)
    G.say(ok and 'The house takes copper in a single item\'s price: whole silver is no longer needed.'
        or 'The house refused copper in a single item\'s price: back to whole silver.')
end

function H.afterPost(p, result, why)
    if result == 'done' then
        H.copperAnswer(p, true)
        H.done[p.stack] = true
        H.recordListing(p)
        G.say(string.format('Posted %d %s at %s each.', p.n, p.name, money(p.unit)))
        return
    end
    if p.confirmNeeded then
        H.confirming = p
        G.say(p.name .. ': the house asks to confirm this listing. Press again to confirm it.')
        return
    end
    if H.confirming == p then H.confirming = nil end
    -- AH-19b: a single item with copper refused: whole silver from now on, and no refusal counted against the item
    if p.copperTest and (p.refusal or p.failed) then
        H.copperAnswer(p, false)
        G.say(p.name .. ' was not posted: the house wants whole silver. Press again to post it in whole silver.')
        return
    end
    local reason = p.failed or why or 'no answer from the house'
    local first = H.pass('sell', p.key, reason)                              -- AH-21, AH-25
    if first and p.refusal and not H.PASSING[p.refusal] then
        local n = H.recordRefusal(p.key, p.refusal)                          -- AH-21a
        if n >= HR.REFUSED_GIVE_UP then
            note(string.format('%s was not posted (%s): the house refused it on %d visits running, so it goes to a vendor (or waits in the bank if none buys it).',
                p.name, reason, n), p.name .. ' (refused: to a vendor)')
            return
        end
    end
    note(string.format('%s was not posted (%s); left for this visit.', p.name, reason), p.name .. ' (not posted)')
end

-- AH-21a: the house's own name for a refusal (Enum.AuctionHouseError), with what the item showed: a
-- refusal that comes back on 2 visits running gives the house up (Rules/House.lua HR.REFUSED_GIVE_UP).
-- What passes (the purse, a busy or broken house) never counts.
H.PASSING = {NotEnoughMoney = true, IsBusy = true, Unavailable = true, DatabaseError = true, ItemHasQuote = true,
    ['the purse'] = true}
H.FINAL = {['it must be repaired first'] = true, ['it is bound'] = true, ['a quest item'] = true,
    ['its charges are used'] = true}
H.PLAIN = {RepairItem = 'it must be repaired first', BoundItem = 'it is bound', QuestItem = 'a quest item',
    UsedCharges = 'its charges are used', NotEnoughMoney = 'the purse'}
function H.errorName(code)
    if code == nil then return 'refused' end
    local E = type(Enum) == 'table' and Enum.AuctionHouseError
    if type(E) == 'table' then
        for name, v in pairs(E) do if v == code then return H.PLAIN[name] or name end end
    end
    return 'error ' .. tostring(code)
end

function H.recordRefusal(key, why)
    local rk = HR.key(H.market, key)
    local r = U.copy(store():get('houseRecord', rk) or {})
    r.refused = (r.refused or 0) + 1
    if H.FINAL[why] then r.refused = math.max(r.refused, HR.REFUSED_GIVE_UP) end   -- it stays so: once is enough
    r.refusedWhy = why
    r.at = now()
    store():set('houseRecord', rk, r)
    return r.refused
end

-- What we listed (FACTS: house listings), the last ask (AH-14, AH-16) and our units up (AH-09).
function H.recordListing(p)
    local t = now()
    H.setHouse(function(h)
        local keep = {}
        for _, l in ipairs(h.listings or {}) do
            if t - (l.at or 0) < (HR.HOURS[l.duration or 3] + 48) * 3600 then keep[#keep + 1] = l end
        end
        keep[#keep + 1] = {item = p.key, name = p.name, count = p.n, unit = p.unit, deposit = p.deposit, duration = p.duration, at = t,
            auction = p.auction, char = G.charKey()}
        h.listings = keep
    end)
    local rk = HR.key(H.market, p.key)
    local r = U.copy(store():get('houseRecord', rk) or {})
    r.ask, r.at = p.unit, t
    r.refused, r.refusedWhy, r.underFloor = nil, nil, nil                   -- AH-21a, AH-12a: posted, the counts start again
    r.relist, r.bankTrip = nil, nil                                         -- AH-26: relisted; BANK-08: posted at last
    store():set('houseRecord', rk, r)
    local c = store():get('houseCheck', rk)
    if c then
        c = U.copy(c)
        c.mine = (c.mine or 0) + p.n
        store():set('houseCheck', rk, c)
    end
end

-- The house wants the listing confirmed: the next press confirms it (AH-22, Q-AH-24).
on('AUCTION_HOUSE_POST_WARNING', function()
    local b = NS.Exec.busy
    if b and b.def.name == 'house-post' then
        b.step.confirmNeeded = true
        b.step.actedAt = nil
        NS.Exec.cancel('the house asks to confirm')
    end
end)
-- Q-AH-23: "Internal Auction House Error" comes this way, not as a red line.
on('AUCTION_HOUSE_POST_ERROR', function()
    local b = NS.Exec.busy
    if b and b.def.name == 'house-post' then
        b.step.refusal = 'post error'
        b.step.failed = 'the house refused it'
        NS.Exec.cancel(b.step.failed)
    end
end)

---------------------------------------------------------------------------------------------------
-- Buying (AH-43..53, Q-AH-28..35).

-- What a buy row's press would do: {step = 'passed'|'search'|'pricing'|'quote'|'buy'|'bid'|'none'|
-- 'poor', key, name, need, n, total, unit, auction, limit, low, why}.
function H.buyPlan(row)
    local s = row.steps[1]
    local key = tostring(s.item)
    local need = 0
    for _, st in ipairs(row.steps) do need = need + (st.count or 0) end
    local out = {key = key, need = need, name = H.name(key), rule = s.rule}
    local p = H.isPassed('buy', key)
    if p then out.step, out.why = 'passed', p.why; return out end
    local ctx = H.ctx()
    local limit = HR.buyLimit(ctx, key, s.rule == 'PROF-01')                    -- AH-43b: a craft's part
    if NS.Earn and NS.Earn.buyLimit then limit = NS.Earn.buyLimit(row, limit) end   -- AH-58: a flip's own limit; AH-43
    out.limit, out.usual = limit, HR.buyBase(ctx, key)                       -- AH-43a: the price the 15% sits on
    if not limit then out.step, out.why = 'none', 'no usual price'; return out end
    local rows = H.rows[key]
    if not rows then out.step = 'search'; return out end                      -- AH-53
    local purse = G.call('GetMoney') or 0
    local low
    for _, r in ipairs(rows) do if not r.mine and (not low or r.price < low) then low = r.price end end
    out.low = low
    local check = ctx:houseCheck(key)
    if HR.commodity(ctx, key, check) then
        local q = H.quote
        if q and q.key == key then
            if q.total and clock() - q.at <= H.QUOTE_AGE then
                out.n, out.total, out.unit = q.qty, q.total, q.unit
                out.step = purse >= q.total and 'buy' or 'poor'
                return out
            end
            if not q.total and clock() - q.at <= H.QUOTE_WAIT then out.step = 'pricing'; return out end
        end
        local units, cost = 0, 0
        for _, r in ipairs(rows) do
            if not r.mine and r.price <= limit and units < need then
                local take = math.min(r.qty, need - units)
                local afford = math.floor((purse - cost) / r.price)
                if afford < take then take = math.max(0, afford) end
                units, cost = units + take, cost + take * r.price
            end
        end
        if units == 0 then
            if low and low <= limit then out.step = 'poor' else out.step, out.why = 'none', low and 'too dear' or 'none listed' end
            return out
        end
        out.step, out.n, out.total = 'quote', units, cost
        return out
    end
    -- One auction a bid, the cheapest at the limit; PlaceBid takes the whole auction (Q-AH-31).
    local best
    for _, r in ipairs(rows) do
        if not r.mine and r.auction and not H.dead[r.auction] and r.price <= limit and (not best or r.price < best.price) then best = r end
    end
    if not best then out.step, out.why = 'none', low and low > limit and 'too dear' or 'none listed'; return out end
    if best.total > need * limit then out.step, out.why = 'none', 'only bigger lots than you need'; return out end
    if best.total > purse then out.step = 'poor'; return out end
    out.step, out.n, out.total, out.unit, out.auction = 'bid', best.each and 1 or best.qty, best.total, best.price, best.auction
    return out
end

-- AH-44, AH-57: passed for this visit, with a chat line that says why.
function H.passBuy(b)
    local why
    if b.step == 'poor' then why = 'not enough gold'
    elseif b.why == 'too dear' and b.low and b.limit then
        why = 'too dear'
        local over = b.usual and b.usual > 0 and math.floor((b.low / b.usual - 1) * 100 + 0.5) or nil
        sayOnce('buy:' .. b.key, string.format('%s: too dear. Cheapest %s, usually %s, your limit %s%s. Next visit.', b.name,
            money(b.low), money(b.usual or 0), money(b.limit), over and string.format(' (%d%% over usual)', over) or ''),
            b.name .. ' (too dear)')
    else why = b.why or 'none at your price' end
    if H.pass('buy', b.key, why) and why ~= 'too dear' then
        sayOnce('buy:' .. b.key, string.format('%s: %s. Next visit.', b.name, why), string.format('%s (%s)', b.name, why))
    end
end

-- Ask the price of n (Q-AH-28, Q-AH-29: one request at a time, the old one cancelled first).
function H.requestQuote(key, n, how, limit)
    if not H.ready() then return false end
    if H.quote then safe('C_AuctionHouse.CancelCommoditiesPurchase') end
    local id = U.itemId(key)
    H.quote = {key = key, id = id, qty = n, at = clock(), how = how, limit = limit}
    local ok = safe('C_AuctionHouse.StartCommoditiesPurchase', id, n)
    if not ok then H.quote = nil; return false end
    return true
end

function H.quoteTick(t)
    local q = H.quote
    if q and not q.total and t - q.at >= H.QUOTE_WAIT then                  -- Q-AH-28: let go after 6 s
        H.quote = nil
        safe('C_AuctionHouse.CancelCommoditiesPurchase')
        if q.how == 'press' then
            H.noQuote[q.key] = (H.noQuote[q.key] or 0) + 1
            if H.noQuote[q.key] >= 3 then                                    -- AH-51
                H.pass('buy', q.key, 'the house never answered the price')
                sayOnce('buy:' .. q.key, H.name(q.key) .. ': the house never answered the price. Next visit.',
                    H.name(q.key) .. ' (no answer)')
            end
        end
    elseif q and q.total and t - q.at > H.QUOTE_AGE then
        H.quote = nil                                                        -- stale: asked again
        safe('C_AuctionHouse.CancelCommoditiesPurchase')
    end
end

-- AH-52: once the checks are done, the front buy is priced, so its button already says "Buy N for X".
function H.frontBuy()
    local e = NS.errands
    for _, r in ipairs(e and e.rows or {}) do
        if r.kind == 'house-buy' and not r.grey and r.steps and r.steps[1] and not H.isPassed('buy', r.steps[1].item) then return r end
    end
end

function H.autoQuote()
    if H.autoOff or H.quote then return end
    local row = H.frontBuy()
    if not row then return end
    local b = H.buyPlan(row)
    if b.step ~= 'quote' or clock() < (H.autoAt[b.key] or 0) then return end
    H.autoAt[b.key] = clock() + H.QUOTE_RETRY
    H.requestQuote(b.key, b.n, 'auto', b.limit)
end

-- Q-SEC-04 (11-19, Ashgrove at the Ironforge house: "had to press some buttons at the auction house a bunch of times",
-- each buy one press to ask its price and one to buy): the press that buys also asks the next buy's price, so every buy
-- after the first is one press. The bought one's price is let go without a Cancel (Q-AH-29: a Cancel then cancels the
-- purchase). Whether the house takes both calls on one press is unknown: a purchase failing within 3 s of a chained ask,
-- or the ask blocked, stops it for good (houseQuirks.noChain).
H.CHAIN_FAIL = 3
H.chainedAt = nil
local function setQuirk(k, v)
    local q = U.copy(store():get('houseQuirks', 'account') or {})
    if q[k] == v then return end
    q[k], q.at = v, now()
    store():set('houseQuirks', 'account', q)
end
function H.quoteNext(b)
    local quirks = store():get('houseQuirks', 'account')
    if type(quirks) == 'table' and quirks.noChain then return false end
    local e = NS.errands
    for _, r in ipairs(e and e.rows or {}) do
        local st = r.kind == 'house-buy' and not r.grey and r.steps and r.steps[1]
        local key = st and tostring(st.item)
        local recent = key and H.recent[key]
        if key and key ~= b.key and not H.isPassed('buy', key) and not (recent and (NS.planRev or -1) < recent.rev) then
            local nb = H.buyPlan(r)
            if nb.step ~= 'quote' then return false end                       -- the front one only
            if (nb.total or 0) > (G.call('GetMoney') or 0) - (b.total or 0) then return false end
            H.quote = nil                                                    -- Q-AH-29: never a Cancel here
            if not H.requestQuote(key, nb.n, 'chain', nb.limit) then return false end
            H.chainedAt = clock()
            return true
        end
    end
    return false
end
function H.chainFailed()
    if not (H.chainedAt and clock() - H.chainedAt <= H.CHAIN_FAIL) then return false end
    H.chainedAt = nil
    setQuirk('noChain', true)
    if H.quote and H.quote.how == 'chain' then
        H.quote = nil
        safe('C_AuctionHouse.CancelCommoditiesPurchase')
    end
    G.say('A purchase failed just after the next price was asked on the same press: one price a press from now on.')
    return true
end

on('COMMODITY_PRICE_UPDATED', function(_, unit, total)
    local q = H.quote
    if not q or q.total or not unit then return end
    local limit = q.limit or HR.buyLimit(H.ctx(), q.key)                    -- the row's own limit (a flip's)
    if limit and unit > limit then                                           -- AH-52: cancelled before anything is spent
        H.quote = nil
        safe('C_AuctionHouse.CancelCommoditiesPurchase')
        local dialog = AuctionHouseFrame and AuctionHouseFrame.BuyDialog
        if dialog and dialog.Hide then pcall(dialog.Hide, dialog) end
        local rk = HR.key(H.market, q.key)
        local c = store():get('houseCheck', rk)
        if c then                                                            -- Q-AH-30: what can be had
            c = U.copy(c)
            c.quoted = {unit = unit, qty = q.qty, at = now()}
            store():set('houseCheck', rk, c)
        end
        H.passBuy({step = 'none', why = 'too dear', key = q.key, name = H.name(q.key), low = unit, limit = limit,
            usual = H.ctx():usual(q.key)})
        return
    end
    q.unit, q.total, q.at = unit, total or unit * q.qty, clock()
end)

on('COMMODITY_PRICE_UNAVAILABLE', function()
    local q = H.quote
    H.quote = nil
    if not q then return end
    H.unavailable[q.key] = (H.unavailable[q.key] or 0) + 1
    H.rows[q.key] = nil                                                      -- searched again on the next press
    if H.unavailable[q.key] >= 2 then                                        -- Q-AH-30: never round and round
        H.pass('buy', q.key, 'the price shown is gone each time')
        sayOnce('buy:' .. q.key, H.name(q.key) .. ': the price shown is gone each time it is asked. Next visit.',
            H.name(q.key) .. ' (price gone)')
    end
end)

-- Q-SEC-02: Forever refuses a price asked from a timer (ADDON_ACTION_BLOCKED, naming "UNKNOWN()", seen
-- again 11-16), so the price is always asked by his press: the first press asks, the next one buys.
-- Never an automatic request: each one put a blocked-action error on his screen.
H.autoOff = true
on('ADDON_ACTION_BLOCKED', function(_, addon, fn)
    if tostring(addon) ~= ADDON then return end
    local f = tostring(fn)
    if f:find('CommoditiesPurchase', 1, true) or f:find('UNKNOWN', 1, true) then
        H.autoOff = true
        if H.quote and H.quote.how == 'auto' then H.quote = nil end
        if H.quote and H.quote.how == 'chain' then H.chainFailed() end          -- Q-SEC-04: the chained ask blocked
    end
end)

-- AH-48, Q-MAIL-21: a won auction is held at once, on its way by mail; so is a cancelled listing (AH-26,
-- Q-UNSURE-08: it comes back by mail, or into the bags at the house).
function H.toTransit(key, n, how)
    local me = G.charKey()
    local list = U.copy(store():get('transit', me) or {})
    H.seq = (H.seq or 0) + 1
    local id = string.format('house:%d:%d', now(), H.seq)
    list[#list + 1] = {item = key, count = n, from = 'house', how = how or 'bought', at = now(), id = id}
    store():set('transit', me, list)
    return id
end

function H.dropTransit(me, test)
    local list = store():get('transit', me)
    if not list then return 0 end
    local out, dropped = {}, 0
    for _, t in ipairs(list) do
        if (t.how == 'bought' or t.how == 'cancelled') and t.from == 'house' and test(t) then dropped = dropped + 1
        else out[#out + 1] = U.copy(t) end
    end
    if dropped > 0 then store():set('transit', me, out) end
    return dropped
end

-- A purchase answered: counted once, whichever signal came first (Q-AH-34).
function H.settle(b)
    if b.settled then return false end
    b.settled = true
    if b.auction then H.dead[b.auction] = true end                           -- Q-AH-32
    if H.quote and H.quote.key == b.key then H.quote = nil end
    H.chainedAt = nil                                                        -- Q-SEC-04: the chain held
    local id = H.toTransit(b.key, b.n)
    H.recent[b.key] = {at = clock(), rev = store():rev(), n = b.n, bags = b.bags, transit = id}   -- AH-49
    if NS.Act and NS.Act.boughtNow then NS.Act.boughtNow(b.key, b.rule, b.n) end    -- SELL-20, BAG-34a
    G.say(string.format('Bought %d %s for %s. It arrives by mail.', b.n, b.name, money(b.total)))
    return true
end

local function buyStep(b, extra)
    local _, bags = H.slots(b.key)
    -- CRATE-11a, BAG-34a (11-19): the rule it was bought for rides along, so the buy is recorded as that plan's
    local s = {key = b.key, id = U.itemId(b.key), n = b.n, total = b.total, unit = b.unit, name = b.name, bags = bags, rule = b.rule}
    for k, v in pairs(extra or {}) do s[k] = v end
    return s
end

NS.Exec.define{
    name = 'house-buy',
    events = {'COMMODITY_PURCHASE_SUCCEEDED', 'COMMODITY_PURCHASE_FAILED'},
    timeout = 10, retries = 1, press = true,
    check = function(b)
        if b.failed then return false, b.failed end
        if not H.open then return false, 'the house is closed' end
        if b.actedAt and clock() - b.actedAt >= 10 then b.failed = 'no answer from the house'; return false, b.failed end
        return true
    end,
    act = function(b)
        b.actedAt, b.at = clock(), clock()
        local ok = safe('C_AuctionHouse.ConfirmCommoditiesPurchase', b.id, b.n)
        if not ok and not b.settled then b.failed = 'the house refused the purchase'; NS.Exec.cancel(b.failed); return end
        H.quoteNext(b)                                                       -- Q-SEC-04: the next buy's price, same press
    end,
    confirm = function(b, event)
        if event == 'COMMODITY_PURCHASE_SUCCEEDED' then H.settle(b); return true end
        b.failed = 'the purchase failed (someone may have bought them first)'
        return false, b.failed
    end,
    after = function(b, result, why)
        if result == 'done' or b.settled then return end
        if H.quote and H.quote.key == b.key then H.quote = nil end
        H.chainFailed()                                                      -- Q-SEC-04
        H.rows[b.key] = nil                                                  -- looked at again on the next press
        H.refused[b.key] = (H.refused[b.key] or 0) + 1
        if H.refused[b.key] >= 2 then H.pass('buy', b.key, 'refused twice') end   -- AH-51
        note(string.format('%s: %s.', b.name, tostring(b.failed or why)), string.format('%s (%s)', b.name, tostring(b.failed or why)))
    end,
}

-- "You won an auction for %s" (ERR_AUCTION_WON_S): the item's name, or nil.
function H.wonName(msg)
    local s = type(ERR_AUCTION_WON_S) == 'string' and ERR_AUCTION_WON_S or 'You won an auction for %s'
    local pat = '^' .. s:gsub('([%(%)%.%+%-%*%?%[%]%^%$])', '%%%1'):gsub('%%s', '(.+)') .. '$'
    return tostring(msg or ''):match(pat)
end
-- The won name is the bid's item, its roll's name included ("Cutlass of the Bear").
function H.wonIs(msg, name)
    local won = H.wonName(msg)
    return won ~= nil and name ~= nil and (won == name or won:sub(1, #name + 1) == name .. ' ')
end

-- Q-AH-35: a bid's refusal: the house's error, or a red "Item not found" naming no auction.
local function bidError(text)
    local s = tostring(text or '')
    local low = s:lower()
    return (ERR_AUCTION_DATABASE_ERROR and s == ERR_AUCTION_DATABASE_ERROR) or (ERR_ITEM_NOT_FOUND and s == ERR_ITEM_NOT_FOUND)
        or low:find('auction', 1, true) ~= nil or low:find('not found', 1, true) ~= nil
end

NS.Exec.define{
    name = 'house-bid',
    events = {'AUCTION_HOUSE_PURCHASE_COMPLETED', 'CHAT_MSG_SYSTEM', 'AUCTION_HOUSE_SHOW_ERROR', 'UI_ERROR_MESSAGE'},
    timeout = H.BID_WAIT, retries = 1, press = true,
    check = function(b)
        if b.failed then return false, b.failed end
        if not H.open then return false, 'the house is closed' end
        if b.actedAt and clock() - b.actedAt >= H.BID_WAIT then b.failed = 'no answer from the house'; return false, b.failed end
        return true
    end,
    act = function(b)
        b.actedAt, b.at = clock(), clock()
        H.bids[#H.bids + 1] = b
        local ok = safe('C_AuctionHouse.PlaceBid', b.auction, b.total)
        if not ok and not b.settled then b.failed = 'the house refused the bid'; NS.Exec.cancel(b.failed) end
    end,
    confirm = function(b, event, a, c)
        if b.settled then return true end
        if event == 'AUCTION_HOUSE_PURCHASE_COMPLETED' then
            if a == b.auction then H.settle(b); return true end
            return
        end
        if event == 'CHAT_MSG_SYSTEM' then
            if H.wonIs(a, b.name) then H.settle(b); return true end
            return
        end
        if event == 'UI_ERROR_MESSAGE' and not bidError(type(c) == 'string' and c or a) then return end
        -- Q-AH-34: an error waits 3 s for its "You won" before the bid counts as refused
        if not b.errored then
            b.errored = clock()
            C_Timer.After(H.BID_ERROR_WAIT, function()
                local busy = NS.Exec.busy
                if busy and busy.step == b and not b.settled then
                    b.failed = 'the auction was gone'
                    NS.Exec.cancel(b.failed)
                end
            end)
        end
    end,
    after = function(b, result, why)
        if result == 'done' or b.settled then return end
        H.dead[b.auction] = true                                             -- Q-AH-32: never bid on twice
        H.refused[b.key] = (H.refused[b.key] or 0) + 1
        if H.refused[b.key] >= 2 then                                        -- AH-51
            H.pass('buy', b.key, 'refused twice')
            note(string.format('%s: the house refused the purchase twice. Next visit.', b.name), b.name .. ' (refused twice)')
        else
            note(string.format('%s: %s; looking at the next one.', b.name, tostring(b.failed or why)),
                string.format('%s (%s)', b.name, tostring(b.failed or why)))
        end
    end,
}

-- Late wins still count (Q-AH-33, Q-AH-34): these run before the action's own wiring.
on('AUCTION_HOUSE_PURCHASE_COMPLETED', function(_, auction)
    for i = #H.bids, 1, -1 do
        local b = H.bids[i]
        if b.auction == auction and not b.settled then H.settle(b); return end
    end
end)
on('CHAT_MSG_SYSTEM', function(_, msg)
    if not H.wonName(msg) then return end
    for i = #H.bids, 1, -1 do
        local b = H.bids[i]
        if not b.settled and H.wonIs(msg, b.name) and clock() - (b.at or 0) <= H.WON_SPAN then H.settle(b); return end
    end
end)

---------------------------------------------------------------------------------------------------
-- What came back by mail: returns and sales (AH-12..14), and bought items reaching the mailbox.

local function prefixOf(fmt, fallback)
    local s = type(fmt) == 'string' and fmt or fallback
    return (s:gsub('%%s', ''))
end
function H.mailKind(subject)
    subject = tostring(subject or '')
    for _, k in ipairs({{'expired', AUCTION_EXPIRED_MAIL_SUBJECT, 'Auction expired: %s'},
            {'sold', AUCTION_SOLD_MAIL_SUBJECT, 'Auction successful: %s'},
            {'cancelled', AUCTION_REMOVED_MAIL_SUBJECT, 'Auction cancelled: %s'},
            {'won', AUCTION_WON_MAIL_SUBJECT, 'Auction won: %s'}}) do
        local p = prefixOf(k[2], k[3])
        if p ~= '' and subject:sub(1, #p) == p then return k[1], subject:sub(#p + 1) end
    end
    return nil
end

-- Q-MAIL-17: Forever's house signs "Alliance Auction House".
function H.isHouseMail(sender)
    sender = tostring(sender or '')
    return sender:find('Auction House', 1, true) ~= nil or (AUCTION_HOUSE_MAIL_SENDER ~= nil and sender == AUCTION_HOUSE_MAIL_SENDER)
end

-- Q-AH-03: a return loses its deposit, booked at the formula rate (what the 1s minimum took over
-- it is the server's). A price that came back is never asked again (AH-14, AH-16).
function H.recordReturn(market, key, count)
    local listing = H.takeListing(market, function(l) return l.item == key end)
    local ctx = H.ctx()
    local formula = HR.depositFormula(ctx, key, count, listing and listing.duration or 3)
    local lost = listing and listing.deposit and math.min(listing.deposit, formula) or formula
    local rk = HR.key(market, key)
    local r = U.copy(store():get('houseRecord', rk) or {})
    r.streak = (r.streak or 0) + 1
    r.lost = (r.lost or 0) + lost
    local ask = listing and listing.unit or r.ask
    if ask then r.tried = math.min(r.tried or ask, ask) end
    r.at = now()
    store():set('houseRecord', rk, r)
end

function H.recordSale(market, name)
    local listing = H.takeListing(market, function(l) return l.name == name end)
    local key = listing and listing.item
    if not key then
        for id, rec in pairs(store().db.facts.iteminfo or {}) do
            if rec.v and rec.v.name == name then key = tostring(id); break end
        end
    end
    if not key then return end
    local rk = HR.key(market, key)
    local r = U.copy(store():get('houseRecord', rk) or {})
    r.streak, r.lost, r.tried = 0, 0, nil
    r.cancels, r.chainFirst, r.relist = nil, nil, nil                       -- AH-26: a sale ends the chain of cancels
    r.sold = (r.sold or 0) + 1
    r.at = now()
    store():set('houseRecord', rk, r)
end

function H.takeListing(market, test)
    local h = store():get('house', market)
    for i, l in ipairs(h and h.listings or {}) do
        if test(l) then
            local copy = U.copy(h)
            table.remove(copy.listings, i)
            store():set('house', market, copy)
            return l
        end
    end
end

-- Each house mail is counted once (Q-MAIL-18: a mail is known by what it says and its expiry
-- within a minute). The seen list is bookkeeping, not a fact: it never moves the plan.
local function seenList(me)
    local db = store().db
    db.houseMailSeen = db.houseMailSeen or {}
    db.houseMailSeen[me] = db.houseMailSeen[me] or {}
    return db.houseMailSeen[me]
end

function H.onMailbox()
    local me = G.charKey()
    local mb = store():get('mailbox', me)
    if not mb then return end
    local t = now()
    local market = G.market()
    local seen = seenList(me)
    local inMail = {}
    for _, m in ipairs(mb.mails or {}) do
        if H.isHouseMail(m.sender) then
            local kind, name = H.mailKind(m.subject)
            local parts = {tostring(m.sender), tostring(m.subject), tostring(m.money or 0)}
            for _, it in ipairs(m.items or {}) do parts[#parts + 1] = tostring(it.item) .. 'x' .. tostring(it.count or 1) end
            local sig = table.concat(parts, '|')
            local exp = t + (m.days or 0) * 86400
            local known = false
            for _, e in ipairs(seen) do if e.sig == sig and math.abs(e.exp - exp) <= 60 then known = true; break end end
            if not known then
                seen[#seen + 1] = {sig = sig, exp = exp}
                if kind == 'expired' then
                    local it = m.items and m.items[1]
                    if it then H.recordReturn(market, tostring(it.item), it.count or 1) end
                elseif kind == 'sold' then
                    H.recordSale(market, name)
                elseif kind == 'cancelled' then
                    store():observe('Q-UNSURE-08', 'mail')                   -- AH-26: a cancel came back by mail
                end
            end
            if kind ~= 'expired' and kind ~= 'cancelled' then
                for _, it in ipairs(m.items or {}) do inMail[tostring(it.item)] = true end
            end
        end
    end
    for i = #seen, 1, -1 do if seen[i].exp < t - 60 then table.remove(seen, i) end end
    -- Q-UNSURE-07's first look: a bought item came by mail. Its transit entry stays until the
    -- collect takes it (Game/Act.lua, A.transitTake: the house's mail takes 'bought' entries).
    for _, e in ipairs(store():get('transit', me) or {}) do
        if e.how == 'bought' and e.from == 'house' and inMail[e.item] then store():observe('Q-UNSURE-07', 'mail'); break end
    end
end

-- Q-UNSURE-07: a buy that lands in the bags at the house is no longer on its way.
function H.onBags()
    if not H.open then return end
    local me = G.charKey()
    for key, r in pairs(H.recent) do
        if r.transit and r.bags and clock() - r.at <= H.LAND_SPAN then
            local _, have = H.slots(key)
            if have >= r.bags + (r.n or 0) then
                if H.dropTransit(me, function(e) return e.id == r.transit end) > 0 then store():observe('Q-UNSURE-07', 'bags') end
                r.transit = nil
            end
        end
    end
    -- Q-UNSURE-08: a cancelled listing back in the bags at the house is no longer on its way
    for key, r in pairs(H.recentCancel) do
        if r.transit and clock() - r.at <= H.LAND_SPAN then
            local _, have = H.slots(key)
            if have >= r.bags + (r.n or 0) then
                if H.dropTransit(me, function(e) return e.id == r.transit end) > 0 then store():observe('Q-UNSURE-08', 'bags') end
                r.transit = nil
            end
        end
    end
end

---------------------------------------------------------------------------------------------------
-- Stuck listings (AH-26, with AH-15: Rules/House.lua's limits, never loosened). Our own auctions are read
-- when the house opens (Q-AH-27); each one past its first 6 h is searched live, behind any press (AH-41);
-- one the house's check finds stuck is offered as "Cancel X" once nothing else waits to sell, and is
-- cancelled only inside his press (Q-SEC-01, Q-SEC-02). It comes back by mail and the next visit relists
-- it at the price that clears in 8 h (HR.quote).

-- The house's conversation, for the debug report (Game/Debug.lua reads the 'house' log).
local function hlog(what, args)
    if store() then pcall(store().append, store(), 'house', {at = now(), clock = clock(), what = what, args = tostring(args or '')}) end
end

function H.askOwned()
    if not H.open or H.ownedOff() then return end
    H.ownedAskedAt = clock()
    H.askingOwned = true
    safe('C_AuctionHouse.QueryOwnedAuctions', {})                            -- Q-AH-27, Q-SEC-03: from the event, no press
    H.askingOwned = false
end

-- Q-SEC-02: should the game ever refuse the ask without his press, it is never made again (saved).
function H.ownedOff() return store() ~= nil and store().db.houseOwnedOff == true end

-- Q-AH-27: our auctions, as the house lists them: a time left over 4 is seconds at the reading, else a band.
function H.readOwned()
    if not H.open then return end
    local list = G.call('C_AuctionHouse.GetOwnedAuctions')
    if type(list) ~= 'table' then return end
    local out = {}
    for _, a in ipairs(list) do
        local id = type(a) == 'table' and a.itemKey and a.itemKey.itemID
        if id and a.auctionID then
            local key = (type(a.itemLink) == 'string' and U.itemKey(a.itemLink)) or tostring(id)
            local left
            local secs = tonumber(a.timeLeftSeconds)
            if secs then left = secs / 3600
            else
                local t = tonumber(a.timeLeft)
                if t then left = t > 4 and t / 3600 or H.BANDS[t] end
            end
            out[#out + 1] = {auction = a.auctionID, key = key, qty = a.quantity or 1, buyout = a.buyoutAmount,
                status = a.status, left = left}
        end
    end
    H.owned = {at = clock(), now = now(), list = out}
    H.cancelMemo = nil
    pcall(H.queueStuck)
end

-- The record of our own posting of an auction (Game/House.lua H.recordListing): by its auction id, else
-- this character's latest listing of the item at that price. None: posted by hand, left to run.
function H.listingOf(o)
    local h = store():get('house', H.market or G.market())
    local me, best = G.charKey(), nil
    for _, l in ipairs(h and h.listings or {}) do
        if l.auction and l.auction == o.auction then return l end
    end
    for _, l in ipairs(h and h.listings or {}) do
        local unit = l.unit or 0
        local price = o.buyout and (o.buyout == unit or o.buyout == unit * (o.qty or 1) or o.buyout == unit * (l.count or 1))
        if not l.auction and l.item == o.key and (not l.char or l.char == me) and (l.count or 0) >= (o.qty or 1) and price
                and (not best or (l.at or 0) > (best.at or 0)) then
            best = l
        end
    end
    return best
end

-- One of our auctions as Rules/House.lua's HR.stuck reads it, or nil when the addon did not post it.
function H.stuckListing(o)
    local l = H.listingOf(o)
    if not l then return nil end
    local t = now()
    local age = math.max(0, (t - (l.at or t)) / 3600)
    local left
    if o.left then left = math.max(0, o.left - (t - (H.owned and H.owned.now or t)) / 3600)
    else left = math.max(0, HR.HOURS[l.duration or 3] - age) end
    return {item = o.key, qty = o.qty, unit = l.unit, age = age, left = left, deposit = l.deposit, auction = o.auction}
end

-- Each listing past its first 6 h and inside AH-26's other limits gets a live search, behind any press
-- (AH-41): at most H.STUCK_CHECKS a visit, the most worth first. One the last day's check already saw
-- selling in time is left to run (ours).
function H.queueStuck()
    if not (H.open and H.owned) then return end
    local ctx = H.ctx()
    local inQueue = {}
    for _, e in ipairs(H.queue) do inQueue[e.key] = true end
    for _, e in ipairs(H.later) do inQueue[e.key] = true end
    local cands, seen = {}, {}
    for _, o in ipairs(H.owned.list) do
        if (o.status or 0) == 0 and not H.left[o.auction] and not H.stuckQueued[o.key] and not inQueue[o.key] and not seen[o.key]
                and not H.unanswered[o.key] then
            local l = H.stuckListing(o)
            if l and not ctx:houseCheck(o.key, HR.REUSE) and HR.stuck(ctx, l, nil).code == 'unchecked' then
                local old = ctx:houseCheck(o.key, HR.DAY)
                if not (old and HR.stuck(ctx, l, old).code == 'sells') then
                    seen[o.key] = true
                    cands[#cands + 1] = {key = o.key, worth = (l.unit or 0) * (l.qty or 1)}
                end
            end
        end
    end
    table.sort(cands, function(a, b)
        if a.worth ~= b.worth then return a.worth > b.worth end
        return a.key < b.key
    end)
    local n = 0
    for _ in pairs(H.stuckQueued) do n = n + 1 end
    for _, c in ipairs(cands) do
        if n >= H.STUCK_CHECKS then break end
        n = n + 1
        H.stuckQueued[c.key] = true
        H.later[#H.later + 1] = {key = c.key, kind = 'owned', tries = 0, why = 'Your listing: stuck behind cheaper ones?'}
    end
end

-- AH-26: the cancels the house's own checks call for, the most worth first, once nothing else waits to
-- sell (and no check runs). all: the ones he left to run too (greyed, rows never vanish on a click).
function H.cancelRows(all)
    if not (H.open and H.owned) or H.neutral or H.market ~= H.home then return {} end
    for _, e in ipairs(H.queue) do if e.kind ~= 'owned' then return {} end end   -- the visit's checks first
    local t = clock()
    local m = H.cancelMemo
    local rows
    if m and t - m.at < 0.5 then rows = m.rows
    else
        rows = {}
        H.cancelMemo = {at = t, rows = rows}                                 -- the sells' look below reads the bags
        if H.sellsWaiting() then return {} end
        local ctx = H.ctx()
        for _, o in ipairs(H.owned.list) do
            if (o.status or 0) == 0 and not H.cancelled[o.auction] then
                local l = H.stuckListing(o)
                local check = l and ctx:houseCheck(o.key, HR.REUSE)
                local d = check and HR.stuck(ctx, l, check)
                if d and d.action == 'cancel' then
                    local name = H.name(o.key)
                    rows[#rows + 1] = {id = 'cancel|' .. tostring(o.auction), kind = 'house-cancel', item = o.key, auction = o.auction,
                        title = 'Cancel ' .. name, why = d.why, rule = 'AH-26', worth = l.unit * l.qty,
                        steps = {{item = o.key, name = name, count = l.qty, auction = o.auction, unit = l.unit, target = d.target,
                            ahead = d.ahead, left = l.left, why = d.why, rule = 'AH-26'}}}
                end
            end
        end
        table.sort(rows, function(a, b)
            if a.worth ~= b.worth then return a.worth > b.worth end
            return tostring(a.auction) < tostring(b.auction)
        end)
    end
    local out = {}
    for _, r in ipairs(rows) do if all or not H.left[r.auction] then out[#out + 1] = r end end
    return out
end
function H.cancelWaits() return #H.cancelRows() > 0 end
function H.cancelRow(auction)
    for _, r in ipairs(H.cancelRows()) do if r.auction == auction then return r end end
end

-- A click on a cancel row leaves that listing to run this visit; a second click brings it back.
function H.leave(auction) H.left[auction] = true; H.waitMemo = nil end
function H.unleave(auction) H.left[auction] = nil; H.waitMemo = nil end
function H.isLeft(auction) return H.left[auction] == true end

-- ERR_AUCTION_REMOVED: "Auction cancelled."
function H.cancelSaid(msg)
    local s = tostring(msg or '')
    if type(ERR_AUCTION_REMOVED) == 'string' and s == ERR_AUCTION_REMOVED then return true end
    return s:lower():find('auction cancel', 1, true) ~= nil
end

NS.Exec.define{
    name = 'house-cancel',
    events = {'AUCTION_CANCELED', 'OWNED_AUCTIONS_UPDATED', 'CHAT_MSG_SYSTEM', 'UI_ERROR_MESSAGE', 'AUCTION_HOUSE_SHOW_ERROR'},
    -- never tried again on no answer: a late cancel plus a second one would cancel the relist (Q-SEC-01:
    -- each try is a press of his)
    timeout = H.CANCEL_WAIT, retries = 0, press = true,
    check = function(c)
        if c.failed then return false, c.failed end
        if not H.open then return false, 'the house is closed' end
        return true
    end,
    act = function(c)
        c.actedAt = clock()                                                  -- Q-AH-23: pending before the call
        hlog('call CancelAuction', c.auction)
        local ok = safe('C_AuctionHouse.CancelAuction', c.auction)          -- Q-SEC-01: inside his press
        if c.failed or not NS.Exec.busy then return end
        if not ok then c.failed = 'the house refused the cancel'; NS.Exec.cancel(c.failed); return end
        -- the list of our auctions is asked again, so its update shows the cancel (no press needed, Q-SEC-03)
        C_Timer.After(1, function()
            local b = NS.Exec.busy
            if b and b.step == c and H.open then safe('C_AuctionHouse.QueryOwnedAuctions', {}) end
        end)
    end,
    confirm = function(c, event, a, b)
        if event == 'AUCTION_CANCELED' then
            if a == nil or tonumber(a) == c.auction then return true end
            return
        end
        if event == 'OWNED_AUCTIONS_UPDATED' then
            local list = G.call('C_AuctionHouse.GetOwnedAuctions')
            if type(list) ~= 'table' then return end
            for _, x in ipairs(list) do if type(x) == 'table' and x.auctionID == c.auction then return end end
            return true                                                      -- gone from our auctions: cancelled
        end
        if event == 'CHAT_MSG_SYSTEM' then
            if H.cancelSaid(a) then return true end
            return
        end
        if event == 'UI_ERROR_MESSAGE' then
            if c.actedAt and clock() - c.actedAt <= H.ERROR_SPAN then
                c.failed = tostring(type(b) == 'string' and b or a)
                return false, c.failed
            end
            return
        end
        c.failed = 'the house refused it: ' .. H.errorName(a)
        return false, c.failed
    end,
    say = function(c, why)
        if c.failed then return string.format('%s: not cancelled (%s); left to run.', c.name, tostring(c.failed)) end
        return string.format('%s: the house did not answer the cancel; left to run.', c.name)
    end,
    after = function(c, result, why) H.afterCancel(c, result, why) end,
}

function H.afterCancel(c, result, why)
    H.cancelMemo, H.waitMemo = nil, nil
    local rk = HR.key(H.market, c.key)
    local r = U.copy(store():get('houseRecord', rk) or {})
    if result == 'done' then
        H.cancelled[c.auction] = true
        r.cancels = (r.cancels or 0) + 1
        r.chainFirst = r.chainFirst or c.unit
        r.cancelAt = now()
        r.relist = {stuck = c.unit, target = c.target, at = now()}
        r.at = now()
        store():set('houseRecord', rk, r)
        H.takeListing(H.market, function(l) return (l.auction and l.auction == c.auction) or (not l.auction and l.item == c.key and l.unit == c.unit) end)
        local _, bags = H.slots(c.key)
        local id = H.toTransit(c.key, c.qty, 'cancelled')
        H.recentCancel[c.key] = {at = clock(), bags = bags, n = c.qty, transit = id}
        if H.owned then
            for i, o in ipairs(H.owned.list) do if o.auction == c.auction then table.remove(H.owned.list, i); break end end
        end
        hlog('cancelled', string.format('%s x%d at %d: relist at %d', c.key, c.qty, c.unit, c.target or 0))
        G.say(string.format('Cancelled %d %s: it comes back by mail, and the next visit relists it at about %s each.',
            c.qty, c.name, money(c.target or c.unit)))
        return
    end
    H.left[c.auction] = true
    if result == 'gave up' and not c.failed then
        -- no answer: it may have gone through, so it counts as a cancel for the 24 h and the 2 in a row
        r.cancels = (r.cancels or 0) + 1
        r.chainFirst = r.chainFirst or c.unit
        r.cancelAt = now()
        r.at = now()
        store():set('houseRecord', rk, r)
        hlog('cancel unanswered', c.key)
        return
    end
    hlog('cancel refused', tostring(c.failed or why))
    if result ~= 'gave up' then                                              -- a give-up said so already
        note(string.format('%s: not cancelled (%s); left to run.', c.name, tostring(c.failed or why or 'refused')), c.name .. ' (not cancelled)')
    end
end

-- The big button's words and press for a cancel row (NS.Act hands 'house-cancel' rows here).
function H.cancelLabel(row)
    if not H.open then return row.title or '', 'grey' end
    if scanning() then return NS.Scan.BUSY_TEXT, 'busy' end
    local n = H.checksLeft()
    if n > 0 then return string.format('Checking prices at the house... %d left', n), 'busy' end
    local b = NS.Exec.busy
    if b and b.def.name == 'house-cancel' and not b.waitingPress then return 'Cancelling ' .. tostring(b.step.name) .. '...', 'busy' end
    if H.busy() then return H.waitingText(), 'busy' end
    local s = row.steps and row.steps[1]
    local r = s and H.cancelRow(s.auction)
    if not r then return (s and H.isLeft(s.auction)) and 'Left to run' or 'Sells in time now', 'grey' end
    local st = r.steps[1]
    return string.format('Cancel %d %s: stuck, relists at %s each', st.count, st.name, money(st.target)), 'ready'
end

function H.pressCancel(row)
    if not H.open then
        G.say('Go to the auction house first: the arrow points to it.')
        return 'away'
    end
    if H.market ~= H.home then return 'skip', "not your faction's house" end
    if scanning() then return 'busy', NS.Scan.STAY end                       -- AH-34
    if H.checksLeft() > 0 or H.busy() then return 'busy' end
    local s = row.steps and row.steps[1]
    local r = s and H.cancelRow(s.auction)
    if not r then return 'skip', 'it sells in time now: left to run' end
    local st = r.steps[1]
    return NS.Exec.press('house-cancel', {auction = st.auction, key = st.item, name = st.name, qty = st.count, unit = st.unit,
        target = st.target, ahead = st.ahead, left = st.left})
end

function H.registerKinds()
    if H.kindsDone or not (NS.Act and NS.Act.kind) then return end
    H.kindsDone = true
    NS.Act.kind('house-cancel', {defs = {'house-cancel'}, label = H.cancelLabel, press = H.pressCancel})
end

---------------------------------------------------------------------------------------------------
-- The big button: NS.Act hands the house rows here.

local function rowHas(row, stack)
    for _, s in ipairs(row.steps or {}) do if s.stack == stack then return true end end
    return false
end

-- A step the press cannot post (the house's price now says hold, or the purse cannot pay the
-- deposit) is left for this visit with its reason (AH-21, AH-25).
local function passSell(s, why)
    if H.pass('sell', s.item, why) then
        note(string.format('%s: %s; left for this visit.', H.name(s.item), why), string.format('%s (%s)', H.name(s.item), why))
    end
end

function H.sellLabel(row)
    local c = H.confirming
    if c and rowHas(row, c.stack) then return string.format('Confirm %d %s: %s each', c.n, c.name, money(c.unit)), 'ready' end
    local waiting = false
    for _, s in ipairs(row.steps or {}) do
        if H.openStep(s) then
            local p, why, kind = H.preparePost(s, true)
            if p then                                                          -- AH-24
                return string.format('Post %d %s: %s each, %s', p.n, p.name, money(p.unit), money(p.unit * p.n)), 'ready'
            end
            if kind == 'check' then return 'Check the price of ' .. H.name(s.item), 'ready' end
            if kind == 'pass' then passSell(s, why) end
            if kind == 'wait' then waiting = true end
        end
    end
    if waiting then return 'Take it from the bank first', 'grey' end
    return 'Nothing to post now', 'grey'
end

function H.buyLabel(row)
    local key = tostring(row.steps[1].item)
    local r = H.recent[key]
    if r and (NS.planRev or -1) < r.rev then return 'Bought: counting it...', 'grey' end   -- AH-49
    local b = H.buyPlan(row)
    if b.step == 'passed' then return (b.why or 'Passed') .. ': next visit', 'grey' end   -- AH-29, AH-57
    if b.step == 'search' then return 'Search ' .. b.name, 'ready' end                   -- AH-53
    if b.step == 'pricing' then return 'Getting the price...', 'busy' end
    if b.step == 'quote' then return string.format('Price %d %s', b.n, b.name), 'ready' end
    if b.step == 'buy' or b.step == 'bid' then                                             -- AH-52
        return string.format('Buy %d %s for %s', b.n, b.name, money(b.total)), 'ready'
    end
    -- short of gold it waits greyed: the sales come first (AH-04) and may pay for it
    if b.step == 'poor' then return 'Not enough gold yet', 'grey' end
    H.passBuy(b)                                                                           -- AH-44
    return (b.why == 'too dear' and 'Too dear' or 'None at your price') .. ': next visit', 'grey'
end

-- One house row as the House tab shows it, with no side effects (the button's words, H.label, may pass
-- a row; this only looks): {verb, n, unit, total, state = 'ready'|'busy'|'grey'|'next', note}.
function H.describe(row)
    if row.kind == 'house-cancel' then                                       -- AH-26: each is the relist's price
        local s = row.steps and row.steps[1] or {}
        local out = {state = 'ready', verb = 'Cancel', n = s.count or 0, unit = s.target,
            total = s.target and s.target * (s.count or 1) or nil, note = row.why}
        local b = NS.Exec.busy
        if H.isLeft(s.auction) then out.state, out.note = 'grey', 'left to run: click to cancel it after all'
        elseif b and b.def.name == 'house-cancel' and b.step.auction == s.auction then out.state, out.note = 'busy', 'cancelling'
        elseif not H.cancelRow(s.auction) then out.state, out.note = 'grey', 'sells in time now' end
        return out
    end
    local out = {state = 'ready', verb = row.kind == 'house-sell' and 'Post' or 'Buy', n = 0}
    local steps = row.steps or {}
    for _, st in ipairs(steps) do
        if row.kind ~= 'house-sell' or not H.done[st.stack] then out.n = out.n + (st.count or 0) end
    end
    local key = steps[1] and tostring(steps[1].item)
    if not key then out.state, out.note = 'grey', 'nothing here'; return out end
    local kind = row.kind == 'house-sell' and 'sell' or 'buy'
    local passed = H.isPassed(kind, key)
    if passed then out.state, out.note = 'grey', tostring(passed.why or 'passed') .. ': next visit'; return out end
    if not H.open then
        -- away: the next visit's work, on the last prices; the house checks each one first (CITY-20)
        out.state, out.note = 'next', 'checked at the house first'
        if row.kind == 'house-buy' then
            local cost = 0
            for _, st in ipairs(steps) do cost = cost + (st.cost or 0) end
            if cost > 0 then out.total = cost; out.unit = cost / math.max(1, out.n) end
        end
        return out
    end
    if row.grey then out.state, out.note = 'grey', tostring(row.grey); return out end
    if row.kind == 'house-sell' then
        local waiting = false
        for _, st in ipairs(steps) do
            if H.openStep(st) then
                local post, why, what = H.preparePost(st, true)
                if post then
                    out.unit, out.total = post.unit, post.unit * out.n
                    return out
                end
                if what == 'check' then out.state, out.note = 'busy', 'checking its price'; return out end
                if what == 'pass' then out.state, out.note = 'grey', tostring(why); return out end
                if what == 'wait' then waiting = true end
            end
        end
        out.state, out.note = 'grey', waiting and 'in the bank: take it out first' or 'posted'
        return out
    end
    local r = H.recent[key]
    if r and (NS.planRev or -1) < r.rev then out.state, out.note = 'grey', 'bought'; return out end
    local b = H.buyPlan(row)
    if b.step == 'search' then out.state, out.note = 'busy', 'checking its price'
    elseif b.step == 'pricing' then out.state, out.note = 'busy', 'getting the price'
    elseif b.step == 'quote' or b.step == 'buy' or b.step == 'bid' then
        out.n = b.n or out.n
        out.total = b.total
        out.unit = b.unit or (b.total and b.total / math.max(1, out.n)) or nil
    elseif b.step == 'poor' then out.state, out.note = 'grey', 'not enough gold yet'
    elseif b.step == 'passed' then out.state, out.note = 'grey', tostring(b.why or 'passed')
    else out.state, out.note = 'grey', b.why == 'too dear' and 'too dear' or 'none at your price' end
    return out
end

-- The button's words and state ('ready', 'busy' or 'grey') for a house row.
function H.label(row)
    if not row then return '', 'grey' end
    if not H.open then return row.title, 'ready' end
    if H.neutral or H.market ~= H.home then return "Not your faction's house", 'grey' end
    local n = H.checksLeft()
    if n > 0 then return string.format('Checking prices at the house... %d left', n), 'busy' end   -- AH-28
    if H.busy() then return H.waitingText(), 'busy' end                                -- AH-42
    if row.kind == 'house-sell' then return H.sellLabel(row) end
    if row.kind == 'house-buy' then return H.buyLabel(row) end
    return row.title, 'grey'
end

function H.pressSell(row)
    local c = H.confirming
    if c and rowHas(row, c.stack) then return NS.Exec.press('house-post', c) end
    for _, s in ipairs(row.steps or {}) do
        if H.openStep(s) then
            local p, why, kind = H.preparePost(s)
            if p then return NS.Exec.press('house-post', p) end
            if kind == 'check' then H.searchNow(s.item, 'sell'); return 'acting' end
            if kind == 'pass' then passSell(s, why) end
        end
    end
    return 'skip', 'nothing to post now'
end

function H.pressBuy(row)
    local key = tostring(row.steps[1].item)
    local r = H.recent[key]
    if r and (NS.planRev or -1) < r.rev then return 'busy' end
    local b = H.buyPlan(row)
    if b.step == 'search' then H.searchNow(key, 'buy'); return 'acting' end
    if b.step == 'pricing' then return 'busy' end
    if b.step == 'quote' then return H.requestQuote(key, b.n, 'press', b.limit) and 'acting' or 'busy' end
    if b.step == 'buy' then return NS.Exec.press('house-buy', buyStep(b)) end
    if b.step == 'bid' then return NS.Exec.press('house-bid', buyStep(b, {auction = b.auction})) end
    if b.step == 'passed' then return 'skip', b.why end
    H.passBuy(b)
    return 'skip', b.why or 'not enough gold'
end

-- One press, one action. Away from the house a press only says where to go.
function H.press(row)
    if not row then return 'skip', 'no row' end
    if not H.open then
        G.say('Go to the auction house first: the arrow points to it.')
        return 'away'
    end
    if H.market ~= H.home then return 'skip', "not your faction's house" end
    if scanning() then return 'busy', NS.Scan.STAY end                       -- AH-34, AH-37
    if H.checksLeft() > 0 or H.busy() then return 'busy' end                   -- AH-27: checks first
    if row.kind == 'house-sell' then return H.pressSell(row) end
    if row.kind == 'house-buy' then return H.pressBuy(row) end
    return 'skip', 'not a house row'
end

-- For the companion: whether the house is open and checking (AH-28).
function H.status()
    if scanning() and H.open then
        return {open = true, checking = math.max(H.checksLeft(), 1), text = NS.Scan.BUSY_TEXT, scanning = true}
    end
    local n = H.checksLeft()
    return {open = H.open, checking = n, text = n > 0 and string.format('Checking prices at the house... %d left', n) or nil}
end

---------------------------------------------------------------------------------------------------
-- Events.

-- AH-12a (11-17: "vendor after 3"): at each visit's end, every unbound item held whose house check says the
-- cheapest sits under its floor counts once for this visit (houseVisit.underFloor); one the house would take now
-- starts its count again. 3 visits running give the house up (Rules/House.lua HR.UNDER_FLOOR_GIVE_UP).
function H.noteUnderFloor()
    if not (H.open and H.market and store()) then return 0 end                -- never a neutral house (AH-63)
    local me = G.charKey()
    local v = U.copy(store():get('houseVisit', me) or {})
    v.underFloor = v.underFloor or {}
    local ctx, seen, n = H.ctx(), {}, 0
    for _, kind in ipairs({'bags', 'bank'}) do
        for _, bag in pairs(store():get(kind, me) or {}) do
            for _, it in pairs(type(bag) == 'table' and type(bag.items) == 'table' and bag.items or {}) do
                local key = type(it) == 'table' and it.item
                if key and not it.bound and not seen[key] and not v.underFloor[key] then
                    seen[key] = true
                    local ok, q = pcall(ctx.houseQuote, ctx, key, 1)
                    if ok and type(q) == 'table' then
                        local rk = HR.key(H.market, key)
                        local r = store():get('houseRecord', rk)
                        if q.action == 'hold' and q.code == 'below_floor' then
                            local nr = U.copy(r or {})
                            nr.underFloor = (nr.underFloor or 0) + 1
                            store():set('houseRecord', rk, nr)
                            v.underFloor[key] = true
                            n = n + 1
                        elseif q.action == 'post' and r and r.underFloor then
                            local nr = U.copy(r)
                            nr.underFloor = nil
                            store():set('houseRecord', rk, nr)
                        end
                    end
                end
            end
        end
    end
    if n > 0 then store():set('houseVisit', me, v) end
    return n
end

function H.close()
    H.open = false
    if H.quote then safe('C_AuctionHouse.CancelCommoditiesPurchase') end
    H.quote, H.query, H.queue, H.confirming = nil, nil, {}, nil
    H.rows, H.later, H.owned, H.cancelMemo, H.waitMemo = {}, {}, nil, nil, nil
    local b = NS.Exec.busy
    if b and H.ACTIONS[b.def.name] then NS.Exec.cancel('the house closed') end
end

-- A neutral house (AH-63): one of the neutral auctioneers, or one of the neutral places. Known by name
-- only: a guess from the NPC's faction could silence his own faction's house.
function H.isNeutral()
    local L = NS.Lib
    local name = G.call('UnitName', 'npc')
    if name and L.NEUTRAL_AUCTIONEERS[name] then return true end
    local sub, zone = G.call('GetSubZoneText') or '', G.call('GetZoneText') or ''
    return L.neutralPlace({sub = sub, zone = zone})
end

on('AUCTION_HOUSE_SHOW', function()
    H.visitNotes = {}                                                         -- AH-64: a visit's own
    -- AH-63: a neutral house is not tracked: no checks, no prices, no rows, nothing recorded
    if H.isNeutral() then
        H.neutral, H.open = true, false
        return
    end
    H.neutral = false
    H.open = true
    H.home = G.market()
    H.market, H.cut = H.whichMarket()
    H.rows, H.quote, H.query, H.queue, H.confirming = {}, nil, nil, {}, nil
    H.later, H.owned, H.cancelMemo, H.waitMemo = {}, nil, nil, nil
    C_Timer.After(H.SHOW_DELAY, function()
        if not H.open then return end
        H.buildQueue()
        pcall(H.askOwned)                                                    -- AH-26, Q-AH-27
    end)
end)
on('AUCTION_HOUSE_CLOSED', function()
    pcall(H.noteUnderFloor); H.close(); pcall(H.flushChecks)
    local line = H.notesLine()                                               -- AH-64: one line, at closing
    if line then G.say(line) end
    H.visitNotes = {}
end)
on('OWNED_AUCTIONS_UPDATED', function() pcall(H.readOwned) end)            -- Q-AH-27

-- Q-SEC-02: the own-auctions ask refused without a press (the game names it, or "UNKNOWN()" during the ask
-- or a second after it, before any full scan is asked, Game/Scan.lua): never asked again, and stuck
-- listings are left to run.
on('ADDON_ACTION_BLOCKED', function(_, addon, fn)
    if tostring(addon) ~= ADDON then return end
    local f = tostring(fn)
    local soon = H.askingOwned or (H.ownedAskedAt and clock() - H.ownedAskedAt <= H.OWNED_WAIT
        and not (NS.Scan and NS.Scan.state))
    local ours = f:find('OwnedAuctions', 1, true) or (f:find('UNKNOWN', 1, true) and soon)
    if ours and store() and not H.ownedOff() then
        store().db.houseOwnedOff = true
        G.say('The game refused the look at your own auctions: stuck listings are left to run their time.')
    end
end)

-- AH-33 (Game/Scan.lua asks it): the house's work is done once no check runs and nothing waits for his
-- press (a post, a buy, a stuck listing to cancel, AH-26), or after 90 s with no press.
function H.idle()
    local Sc = NS.Scan
    if Sc.houseWorking() then return false end
    local quiet = clock() - (Sc.activeAt or 0)
    if quiet >= Sc.QUIET then return true end
    if quiet < Sc.SETTLE then return false end
    if (NS.planRev or -1) < (Sc.workRev or 0) then return false end
    if Sc.waitingRows() then return false end
    return #H.later == 0 and not H.cancelWaits()
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function() H.registerKinds() end)
on('PLAYER_LOGOUT', function() pcall(H.flushChecks) end)                 -- DATA-02a: a reload with the house open

for _, e in ipairs({'COMMODITY_SEARCH_RESULTS_UPDATED', 'COMMODITY_SEARCH_RESULTS_ADDED'}) do
    on(e, function(_, id) H.answer(tonumber(id)) end)
end
for _, e in ipairs({'ITEM_SEARCH_RESULTS_UPDATED', 'ITEM_SEARCH_RESULTS_ADDED'}) do
    on(e, function(_, ik) H.answer(type(ik) == 'table' and ik.itemID or tonumber(ik)) end)
end
-- Q-AH-16: some answers name no item.
for _, e in ipairs({'AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED', 'AUCTION_HOUSE_BROWSE_RESULTS_UPDATED',
        'AUCTION_HOUSE_BROWSE_RESULTS_ADDED'}) do
    on(e, function() H.answer(nil) end)
end
on('AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED', function() if H.query then H.query.dropped = true end end)
on('BAG_UPDATE_DELAYED', function() pcall(H.onBags) end)

-- AH-40, Q-AH-36: his own use of the house window pauses the addon's requests for 8 s.
function H.fromAddon()
    if type(debugstack) ~= 'function' then return true end
    local ok, st = pcall(debugstack, 2, 12, 0)
    return not ok or type(st) ~= 'string' or st:find(ADDON, 1, true) ~= nil
end
function H.hook()
    if H.hooked or type(hooksecurefunc) ~= 'function' or type(C_AuctionHouse) ~= 'table' then return end
    H.hooked = true
    for _, name in ipairs(H.HOOKED) do
        if type(C_AuctionHouse[name]) == 'function' then
            pcall(hooksecurefunc, C_AuctionHouse, name, function()
                if not H.fromAddon() then H.manualUntil = clock() + H.MANUAL_PAUSE end
            end)
        end
    end
end

NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(s)
    s:onChange(function(kind)
        if kind == 'mailbox' then pcall(H.onMailbox) end
    end)
    NS.Sched.onVisitEnd(function() H.visitOver() end)                  -- CITY-08g
    NS.Sched.onVisitBound(function(v) H.bindVisit(v) end)
end)
on('PLAYER_LOGIN', function()
    H.hook()
    H.registerKinds()
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(0.25, function() pcall(H.tick) end) end
end)
if NS.Sched and NS.Sched.onPlan then NS.Sched.onPlan(function() H.done = {} end) end

-- AH-63: a neutral house recorded before (the old addon's places) is dropped at load, so it is never
-- a stop for this faction's selling or buying.
NS.onLoad = NS.onLoad or {}
table.insert(NS.onLoad, function(store)
    local list = store:get('place', 'house')
    if not list then return end
    local keep, dropped = {}, 0
    for _, p in ipairs(list) do
        if NS.Lib.neutralPlace(p) then dropped = dropped + 1 else keep[#keep + 1] = p end
    end
    if dropped > 0 then store:set('place', 'house', keep) end
end)
