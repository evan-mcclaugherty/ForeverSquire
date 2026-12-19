-- ForeverSquire service: Auction (squire/spec/gold.md; ArthasForever2's Game/Scan.lua, AH-32..AH-39 and their Q-AH
-- quirks). The full scan of the auction house, kept in the saved file for the desktop app in the shape it has always
-- imported ({v = 1, scans = {...}}, ArthasForever2DB.scans before), and dropped once the app lists it as imported. The
-- scan's own bookkeeping (when the house was asked, the last scan, how long it took) is kept beside it, and a visit's
-- item searches go with the scans as a check scan (DATA-02a). Selling and its item searches are Services/Selling.lua and
-- Services/HouseChecks.lua; buying, flips and the party's messages are not here yet.
local _, FS = ...
local A = FS.module('Auction', {
    job = 'Scans the whole auction house now and then, and keeps each scan for the desktop app until it has it.',
    saved = {version = 1, limit = 40000000},       -- Q-SV-10: a clean scan is 4.5 MB in the saved file; two a market
    settings = {
        {key = 'scanMinutes', default = 60, min = 15, max = 600, step = 15,
         words = 'Minutes between full scans of the house while it stays open (never under 15)'},
    },
})

A.INTERVAL = 60 * 60        -- AH-32: hourly while the house stays open (ours); the scanMinutes setting
A.FLOOR = 15 * 60           -- AH-32, Q-AH-05: the house answers one full scan in 15 minutes, whoever asked
A.QUIET = 90                -- AH-33: or 90 s with no press (ours)
A.OPEN_DELAY = 2            -- the house builds its checks a second after it opens (ArthasForever2's Game/House.lua)
A.SETTLE = 1                -- a beat after the house's last work
A.WAIT_LIMIT = 10 * 60      -- AH-39, Q-AH-06: a scan nobody answers stops after 10 min
A.RUN_LIMIT = 20 * 60       -- AH-39: a running one after 20 min, kept as far as it got
A.MAX_ROWS = 500000         -- Q-AH-07, Q-SV-10: past this it is the loop gone wrong, not a market
A.KEEP_PER_MARKET = 2       -- Q-SV-10: two full scans a market (the old addon kept four; ours)
A.KEEP_CHECKS = 20          -- DATA-02a: a visit's item searches, kept apart from the full scans
A.KEEP_DAYS = 7             -- Q-APP-10: the server refuses a scan a week old, so one never sent goes
A.PACK_CHARS = 16000        -- DATA-30: a saved scan's listings in strings of at most this (his game round-trips 18,226)
A.DEFAULT_SECS = 300        -- Q-AH-06: about five minutes until a scan's time is known
A.MANUAL_PAUSE = 8          -- AH-40, Q-AH-36: his own use of the house window
A.TICK = 1                  -- ArthasForever2's 1 s house tick, here only while the house is open
A.STAY = 'Stay to finish it, or go: it scans on a later visit'   -- AH-37
A.BUSY_TEXT = 'Scanning the house...'                            -- AH-28

-- AH-63, Q-AH-04: a neutral house is never scanned. Known by place and by auctioneer, by name only (a guess from the
-- NPC's faction could silence his own faction's house).
A.NEUTRAL_PLACES = {['Booty Bay'] = true, ['Gadgetzan'] = true, ['Everlook'] = true, ['Valanaar'] = true,
    ['Zephras Isle'] = true, ['Three Corners'] = true, ['Durotar Supply and Logistics'] = true}
A.NEUTRAL_AUCTIONEERS = {['Auctioneer Kresky'] = true, ['Auctioneer Graves'] = true, ["Auctioneer O'reely"] = true,
    ['Auctioneer Beardo'] = true, ['Auctioneer Grizzlin'] = true, ['Zelena Favorbreeze'] = true,
    ['Auctioneer Quickcoin'] = true}

local open, neutral, home = false, false, nil     -- Q-AH-04: open and closed from AUCTION_HOUSE_SHOW and _CLOSED
local state                 -- the scan running: {market, at, started, phase = 'waiting'|'reading', n, i, rows, ...}
local openedAt, activeAt, manualUntil = 0, 0, 0
local calling, prevAsked, ticking = false, nil, false
local scannedThisSession = {}   -- market -> at of a scan made since this load (AH-36: the next reload sends it)

local function now() return FS.game.now() end                -- the session's clock: waits and durations
local function server() return FS.game.serverTime() end      -- the realm's: a scan's time, the 15 minutes (Q-AH-05)
local function say(text) FS.game.say(text) end

------------------------------------------------------------------------------- the saved file and the bookkeeping
-- The scans waiting for the app, {v = 1, scans = {...}} (forever/sync.py squire_scans reads it).
function A.scans()
    local s = A:saved()
    if not s then return {v = 1, scans = {}} end
    if type(s.scans) ~= 'table' then s.scans = {v = 1, scans = {}} end
    if type(s.scans.scans) ~= 'table' then s.scans.scans = {} end
    return s.scans
end

-- DATA-30 (12-06, Party: "why did it have lenna sync for a new plan when i already had sync'd for a new plan?"): the game
-- loads no saved file past 262,143 distinct strings and numbers ("constant table overflow" in its Logs/FrameXML.log): it
-- hands the addon nothing and every module starts empty (his plan, his records: the measured play that made his copy
-- the one that asks for the plan for two, so hers asked). A full scan's 290,000 listings, one string each, were 154,000
-- of the 238,000 his file held at 15:18 before the reload that tipped it. So a saved scan's listings are packed: a line
-- break between them, in strings of at most A.PACK_CHARS (the longest string his game has written and read back is
-- 18,226 characters, RXPGuides'), about 650 strings a full scan; the app splits them again (forever/sync.py squire_scans).
function A.pack(rows)
    local out, buf, len = {}, {}, 0
    for _, r in ipairs(type(rows) == 'table' and rows or {}) do
        r = tostring(r)
        if #buf > 0 and len + 1 + #r > A.PACK_CHARS then
            out[#out + 1] = table.concat(buf, '\n')
            buf, len = {}, 0
        end
        buf[#buf + 1] = r
        len = len + (len > 0 and 1 or 0) + #r
    end
    if #buf > 0 then out[#out + 1] = table.concat(buf, '\n') end
    return out
end
-- A saved scan's listings one a row again (a packed one, or one from before DATA-30 as it is).
function A.unpack(rows)
    local out = {}
    for _, chunk in ipairs(type(rows) == 'table' and rows or {}) do
        for r in tostring(chunk):gmatch('[^\n]+') do out[#out + 1] = r end
    end
    return out
end
-- DATA-30: a scan saved before the packing, packed at the load (once: the file shrinks at the next write).
function A.packAll()
    local n = 0
    for _, scan in ipairs(A.scans().scans) do
        if type(scan) == 'table' and not scan.packed and type(scan.rows) == 'table' then
            scan.rows, scan.packed = A.pack(scan.rows), true
            n = n + 1
        end
    end
    return n
end

-- The scan's bookkeeping: asked (market -> when the house was last asked, Q-AH-05: kept across reloads), last (market
-- -> the last full scan), stats (market -> {n, ms, waited, at}), contributor, pressOnly (Q-SEC-02).
function A.book()
    local s = A:saved() or {}
    local b = s.scanState
    if type(b) ~= 'table' then b = {}; s.scanState = b end
    for _, k in ipairs({'asked', 'last', 'stats'}) do
        if type(b[k]) ~= 'table' then b[k] = {} end
    end
    return b
end

-- The install's token: who made a scan, never a character's name (the app does not send it on).
function A.contributor()
    local b = A.book()
    if type(b.contributor) ~= 'string' or b.contributor == '' then
        local hex, out = '0123456789abcdef', {}
        for i = 1, 16 do local n = math.random(1, 16); out[i] = hex:sub(n, n) end
        b.contributor = table.concat(out)
    end
    return b.contributor
end

-- The scans the app has imported (Data/FromApp.lua, forever/squire_link.py): {[id] = true}.
function A.importedIds()
    local app = type(FS.fromApp) == 'table' and FS.fromApp or {}
    local out = {}
    for _, id in ipairs(type(app.importedScans) == 'table' and app.importedScans or {}) do out[tostring(id)] = true end
    return out
end

-- At the load: scans the app has imported go, and so do run-away ones (Q-AH-07), ones too old for the server
-- (Q-APP-10), and more than a few a market (Q-SV-10). Newest kept first.
function A.prune(imported)
    local s = A.scans()
    local keep, by, dropped, runaway = {}, {}, 0, 0
    local t = server()
    local function at(x) return type(x) == 'table' and tonumber(x.at) or 0 end
    table.sort(s.scans, function(a, b) return at(a) > at(b) end)
    for _, scan in ipairs(s.scans) do
        local n = type(scan) == 'table' and math.max(tonumber(scan.n) or 0, type(scan.rows) == 'table' and #scan.rows or 0) or 0
        local m = type(scan) == 'table' and scan.market or nil
        -- DATA-02a: check scans counted apart, so a visit's searches never push out a full scan
        local slot = type(m) == 'string' and (scan.checks and (m .. '|checks') or m) or nil
        local cap = type(scan) == 'table' and scan.checks and A.KEEP_CHECKS or A.KEEP_PER_MARKET
        if type(scan) ~= 'table' or n > A.MAX_ROWS then
            dropped, runaway = dropped + 1, runaway + 1
        elseif type(m) ~= 'string' or (imported and imported[tostring(scan.id)]) or (by[slot] or 0) >= cap
                or t - (tonumber(scan.at) or 0) > A.KEEP_DAYS * 86400 then
            dropped = dropped + 1
        else
            keep[#keep + 1] = scan
            by[slot] = (by[slot] or 0) + 1
        end
    end
    s.scans = keep
    if runaway > 0 then
        FS.game.freeMemory()
        say(string.format('Dropped %d run-away scan%s from the saved file.', runaway, runaway == 1 and '' or 's'))
    end
    return dropped
end

------------------------------------------------------------------------------------------- the house and the market
function A.isNeutral()
    local npc, sub, zone = FS.game.houseWhere()
    if npc and A.NEUTRAL_AUCTIONEERS[npc] then return true end
    return (A.NEUTRAL_PLACES[sub or ''] or A.NEUTRAL_PLACES[zone or '']) and true or false
end

-- His faction's house, open (AH-63: a neutral house is never scanned).
function A.houseOpen() return open and not neutral end

function A.market() return home or FS.game.market() end

function A.interval()
    local m = tonumber(A:setting('scanMinutes'))
    return math.max(A.FLOOR, m and math.floor(m * 60) or A.INTERVAL)
end

-- The newest full scan another player made that the app's feed knows of (ArthasForever2's feed `newest`). The Prices
-- plug does not answer it yet, so until it does only our own scans count.
-- AH-36a (12-05: "you need to send a message faster for full scanning of the auction house because i started and finished
-- scanning i just haven't done the first reload yet and lenna had no idea i had already scanned the auction house"): a
-- full scan started or ended by his copy is told to the partner's copy at once over the party line, so it counts as the
-- house's newest scan there (no scan of hers, the house's 15 minutes kept); its prices still come through the reloads.
-- Kept in the account's book: partner[market] = {asked (a start), last (an end), by}.
function A.partnerScan(market)
    local b = A.book()
    local p = type(b.partner) == 'table' and b.partner[market or A.market()] or nil
    return type(p) == 'table' and p or nil
end
function A.othersNewest(market)
    local p = A.partnerScan(market)
    local best = math.max(tonumber((FS.ask('Prices', 'newest', market))) or 0, p and tonumber(p.last) or 0)
    return best > 0 and best or nil
end

-- The newest full scan of the market: ours, or another player's through the server.
function A.lastScanAt(market) return A.book().last[market or A.market()] end
function A.groupLastAt(market)
    market = market or A.market()
    local best = math.max(A.book().last[market] or 0, A.othersNewest(market) or 0)
    return best > 0 and best or nil
end
function A.lastBy(market)
    market = market or A.market()
    local mine, server_ = A.book().last[market] or 0, A.othersNewest(market) or 0
    local ps = A.partnerScan(market)                                             -- AH-36a
    if ps and ps.by and (tonumber(ps.last) or 0) >= server_ and server_ > mine then
        return tostring(ps.by) .. ', in your party'
    end
    if server_ > mine and server_ > 0 then return 'another player, through the server' end
    return 'you'
end

-- AH-32: due when the newest scan of the house is the interval old (an hour).
function A.due(market)
    local last = A.groupLastAt(market)
    return not last or server() - last >= A.interval()
end

-- Whether a scan may start now, and why not. how: 'auto' (the house tick) or 'press' (his click).
function A.canScan(how)
    if not A.houseOpen() then return false, 'The auction house is not open.' end
    if not FS.game.canReplicate() then return false, 'This client has no full scan.' end
    if state then return false, 'A scan is running.' end
    local market, t, b = A.market(), server(), A.book()
    local asked = b.asked[market]
    if asked and t - asked < A.FLOOR then                                   -- Q-AH-05: kept across reloads
        return false, string.format('The house answers one full scan in 15 minutes: the next can start in %d min.',
            math.max(1, math.ceil((A.FLOOR - (t - asked)) / 60)))
    end
    local ps = A.partnerScan(market)                                             -- AH-36a: his partner's, told
    local pAsked = ps and tonumber(ps.asked) or 0
    if pAsked > 0 and t - pAsked < A.FLOOR and (tonumber(ps.last) or 0) < pAsked then
        return false, string.format('%s is scanning this house (started %d min ago); the next can start in %d min.',
            tostring(ps.by or 'Your partner'), math.floor((t - pAsked) / 60), math.max(1, math.ceil((A.FLOOR - (t - pAsked)) / 60)))
    end
    local others = A.othersNewest(market) or 0
    if others > 0 and t - others < A.FLOOR then
        return false, string.format('This house was scanned %d min ago by another player; wait %d min.',
            math.floor((t - others) / 60), math.max(1, math.ceil((A.FLOOR - (t - others)) / 60)))
    end
    if b.pressOnly and how ~= 'press' then return false, 'The game wants your click to scan: press Scan.' end   -- Q-SEC-02
    return true
end

-- AH-33: what the house's other modules still do here. A module working at the house answers `houseWork`: 'busy'
-- while a search, price, post or buy of its is in flight (the quiet starts again), 'waiting' while one waits for his
-- press (the 90 s still run). AH-40: his own use of the house window is busy for 8 s.
function A.houseWork()
    if now() < manualUntil then return 'busy' end
    local waiting = false
    for _, name in ipairs(FS.answering('houseWork')) do
        local w = FS.ask(name, 'houseWork')
        if w == 'busy' then return 'busy' end
        if w then waiting = true end
    end
    return waiting and 'waiting' or nil
end

-- AH-33: the scan waits until the house work is done, or 90 s with no press. While it runs the client answers no search
-- or post for five minutes (Q-AH-11), so nothing of the visit may be left half done.
function A.houseIdle()
    local work = A.houseWork()
    if work == 'busy' then return false end
    local quiet = now() - activeAt
    if quiet >= A.QUIET then return true end
    if quiet < A.SETTLE then return false end
    return work == nil
end

------------------------------------------------------------------------------------------------ progress (AH-37)
-- Until the house's list comes, the time against how long the last scan took; then the listings read against the
-- house's count (or the last scan's), filling what the wait left.
function A.thousands(n)
    local s = tostring(math.floor(n or 0))
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    return (out:gsub('^,', ''))
end
function A.clockText(secs)
    secs = math.max(0, math.floor(secs or 0))
    return string.format('%d:%02d', math.floor(secs / 60), secs % 60)
end
local function waitShare(st)
    local expect = st.expectSecs or A.DEFAULT_SECS
    return math.min(0.9, (now() - st.started) / math.max(1, expect))
end

function A.progress()
    local st = state
    if not st then return nil end
    local secs = now() - st.started
    local expect = st.expectSecs or A.DEFAULT_SECS
    if st.phase ~= 'reading' then
        local text = secs <= expect and string.format('Scan: the house is sending its list, %s of about %s', A.clockText(secs), A.clockText(expect))
            or string.format('Scan: the house is sending its list, %s (longer than usual)', A.clockText(secs))
        return {frac = waitShare(st), phase = 'waiting', text = text}
    end
    local known = st.n or 0
    local rows = math.max(known, st.expectRows or 0)
    local read = rows > 0 and math.min(1, (st.i or 0) / rows) or 0
    local from = st.readFrom or 0
    local of = rows > known and ('about ' .. A.thousands(math.floor(rows / 1000 + 0.5) * 1000)) or A.thousands(known)
    return {frac = math.min(0.99, from + (1 - from) * read), phase = 'reading',
        text = string.format('Scan: reading %s of %s listings, %s', A.thousands(st.i or 0), of, A.clockText(secs))}
end

-- AH-37, AH-37a: while it runs the scan is a row that says to stay, with its numbers; Q-SEC-02: once the game wants his
-- click, a row to press.
local function showScan()
    if state then
        local p = A.progress()
        A:need('scan', {words = p.text, urgency = 'now', progress = p.frac,
            why = 'The full scan of the house. ' .. A.STAY .. '. Nothing is searched, posted or bought while it runs.'})
        return
    end
    if A.houseOpen() and A.book().pressOnly and A.due() and A.canScan('press') then
        if A.houseIdle() then
            A:need('scan', {words = 'Scan the house', urgency = 'now',
                why = 'The game wants your click to start the full scan (about five minutes).'})
        else
            A:need('scan', {words = 'Scan after the selling and buying here', urgency = 'now', wait = 'Then press Scan.',
                why = 'The full scan of the house starts when the selling and buying here are done, or after 90 s with no press: it stops every search and post for about five minutes.'})
        end
        return
    end
    A:drop('scan')
end

----------------------------------------------------------------------------------------------------------- the scan
-- AH-32: ask the house for its whole list. ReplicateItems is not protected on Forever (Q-AH-40: asked from a timer);
-- should the game ever block it (Q-SEC-02, ADDON_ACTION_BLOCKED during the call), the scan waits for his click.
function A.start(how)
    how = how or 'auto'
    local ok, why = A.canScan(how)
    if not ok then
        if how == 'press' then say(why) end
        return false, why
    end
    local market = A.market()
    local b = A.book()
    local stats = b.stats[market]
    state = {market = market, at = math.floor(server()), started = now(), phase = 'waiting', n = 0, i = 0, events = 0,
        how = how, rows = {}, items = {}, missing = {}, owners = {}, keyOf = {},
        expectRows = stats and tonumber(stats.n), expectSecs = stats and stats.ms and stats.ms / 1000 or nil}
    calling = true
    local called, blocked = FS.game.replicateItems()
    calling = false
    if not called or blocked then
        state = nil
        if blocked then A.onBlocked() else say('The scan call failed; the house is left for its selling and buying.') end
        showScan()
        return false, 'blocked'
    end
    prevAsked = b.asked[market]
    b.asked[market] = state.at                                               -- Q-AH-05: account-wide, saved
    local secs = state.expectSecs or A.DEFAULT_SECS
    say(string.format('Scanning the house: about %d min. %s.', math.max(1, math.floor(secs / 60 + 0.5)), A.STAY))
    showScan()
    A:announce('scanStarted', market, state.at)
    FS.ask('Party link', 'sendScan', market, state.at, 'start')                     -- AH-36a
    return true
end

-- Q-SEC-02: the game refused the request. From now on his press asks (kept in the saved file).
function A.onBlocked()
    A.book().pressOnly = true
    say('The game wants your click to scan the house: press "Scan the house" on To do.')
end

-- Q-AH-09: one row of the house's list, keyed by its link so each roll is its own good (AH-17).
-- Row: key,count,buyout,minBid,bidAmount,timeLeft,self (the app's v2 rows, forever/store.py parse_row).
local function readRow(st, itemID, count, minBid, buyout, bidAmount, owner, left, link)
    local key
    if type(link) == 'string' then
        key = st.keyOf[link]
        if not key then
            key = FS.game.itemKey(link) or tostring(itemID)
            st.keyOf[link] = key
        end
    else
        key = tostring(itemID)
    end
    local mine = 0
    if type(owner) == 'string' and owner ~= '' then
        local o = FS.game.plainName(owner)
        if o == st.me or o == st.first or owner == st.me then mine = 1 end
        local set = st.owners[key]
        if not set then set = {}; st.owners[key] = set end
        set[owner] = true
    end
    count = tonumber(count) or 1
    st.rows[#st.rows + 1] = key .. ',' .. count .. ',' .. (tonumber(buyout) or 0) .. ',' .. (tonumber(minBid) or 0) .. ','
        .. (tonumber(bidAmount) or 0) .. ',' .. (tonumber(left) or 0) .. ',' .. mine
    if st.items[key] == nil and not st.missing[key] then
        local meta = FS.game.itemMeta(type(link) == 'string' and link or key)
        if meta then st.items[key] = meta
        else
            st.missing[key] = {id = itemID, link = link}
            FS.game.requestItem(itemID)                                   -- asked as the row goes by, never waited for
        end
    end
end

-- Q-AH-08: a slice a frame, 10 ms of it as ArthasForever2 read it (its 263,000-row house took 52 s; the shared 4 ms
-- budget would take over two minutes). Each slice goes behind the frame's other work, so the rest of the addon runs
-- every other frame at worst.
A.READ_MS = 10
function A.step()
    local st = state
    if not st or st.phase ~= 'reading' then return nil end
    if now() - st.started > A.RUN_LIMIT then A.finish(true); return nil end          -- AH-39
    local stop = FS.game.ms() + A.READ_MS
    local read = st.read
    while st.i < st.n do
        local i = st.i
        local itemID, _, count, minBid, buyout, bidAmount, owner, left, link = read(i)
        if itemID then
            readRow(st, itemID, count, minBid, buyout, bidAmount, owner, left, link)
            if #st.rows >= A.MAX_ROWS then A.abandon(); return nil end
        end
        st.i = i + 1
        if FS.game.ms() > stop then
            if st.i < st.n then A:task(A.step, {label = 'scan read'}); return nil end
            break
        end
    end
    A.finish(false)
    return nil
end

-- Q-AH-07: the first list event starts the reading; a later one may only raise the count, never start it over (one
-- scan once grew to 37 million rows that way).
function A.onList()
    local st = state
    if not st then return end
    local n = FS.game.replicateCount()
    st.events = st.events + 1
    if st.phase == 'reading' then
        if n > st.n then st.n = n end
        return
    end
    if n <= 0 then return end                                                -- nothing yet: still waiting
    st.read = FS.game.replicateReader()
    if not st.read then
        state = nil
        say('This client cannot read the scan.')
        showScan()
        return
    end
    st.me, st.first = FS.game.name(), FS.game.firstName()
    st.waited = now() - st.started
    st.readFrom = waitShare(st)
    st.n, st.i, st.phase = n, 0, 'reading'
    A:task(A.step, {label = 'scan read'})
    showScan()
end

-- A list past the cap is not a market: nothing of it is kept.
function A.abandon()
    local st = state
    if not st then return end
    state = nil
    say(string.format('Scan abandoned: the list passed %d rows and never ended. Nothing was kept.', A.MAX_ROWS))
    showScan()
    A:announce('scanStopped', st.market, 'abandoned')
end

-- Done (or partial: the house closed, or it ran too long): saved for the app, the numbers kept for the next one.
function A.finish(partial)
    local st = state
    if not st then return end
    -- One more look for what the client had not loaded when its row went by: never a wait.
    for key, m in pairs(st.missing) do
        if not st.items[key] then st.items[key] = FS.game.itemMeta(type(m.link) == 'string' and m.link or key) end
    end
    -- Sellers per item travel with the scan (this client names no owners, Q-AH-10: then none).
    local sellers = {}
    for key, set in pairs(st.owners) do
        local n = 0
        for _ in pairs(set) do n = n + 1 end
        if n > 0 then sellers[key] = n end
    end
    local ms = math.floor((now() - st.started) * 1000)
    local scan = {v = 2, id = st.market .. ':' .. st.at, market = st.market, at = st.at, by = A.contributor(), n = #st.rows,
        rows = A.pack(st.rows), packed = true,                                                         -- DATA-30
        sellers = sellers, items = st.items, partial = partial or nil, ms = ms, build = FS.game.version()}
    local saved = A.scans()
    table.insert(saved.scans, scan)
    local b = A.book()
    if not partial then
        b.stats[st.market] = {n = scan.n, ms = ms, waited = st.waited and math.floor(st.waited * 1000) or nil, at = scan.at}
        b.last[st.market] = scan.at
    end
    scannedThisSession[st.market] = scan.at                                  -- AH-36: the next reload sends it
    A.clearChecksOf(scan)
    state = nil
    A.prune()
    say(string.format('Scan done: %s listings in %s%s.', A.thousands(scan.n), A.clockText(ms / 1000), partial and ' (partial)' or ''))
    showScan()
    A:announce('scanned', scan.market, scan.at, scan.n, partial and true or false)
    if not partial then FS.ask('Party link', 'sendScan', scan.market, scan.at, 'done') end          -- AH-36a
    -- AH-36: a full scan is sent at a reload and its prices come back at the next: the Sync (Reload 1 of 2)
    if not partial and FS.link and FS.link.request then FS.link.request('prices', 'load the prices of your new scan', 'Auction') end
    return scan
end

-- Q-AH-12: closing the house ends a scan: kept as far as it was read, dropped if still waiting.
function A.onClose()
    local st = state
    if not st then return end
    if st.phase == 'reading' then A.finish(true)
    else
        state = nil
        say('The scan stopped with the house closed; it scans on a later visit.')
        showScan()
        A:announce('scanStopped', st.market, 'closed')
    end
end

-- AH-39: a scan nobody answers stops after 10 minutes (the house goes back to its selling and buying), a running one
-- after 20, kept as far as it got.
function A.watch()
    local st = state
    if not st then return end
    local age = now() - st.started
    if st.phase ~= 'reading' and age > A.WAIT_LIMIT then
        state = nil
        local asked = A.book().asked[st.market] or server()
        say(string.format('The house sent no list in %d minutes, so the scan stopped; buying and selling go on. The next scan can start in %d min.',
            math.floor(A.WAIT_LIMIT / 60), math.max(1, math.ceil((A.FLOOR - (server() - asked)) / 60))))
        showScan()
        A:announce('scanStopped', st.market, 'unanswered')
    elseif st.phase == 'reading' and age > A.RUN_LIMIT then
        A.finish(true)
    end
end

-- The tick, once a second while the house is open: start a scan when one is due and the house is free for it.
function A.tick()
    A.watch()
    if not A.houseOpen() then return end
    if state then showScan(); return end
    if A.houseWork() == 'busy' then activeAt = now() end
    if now() - openedAt >= A.OPEN_DELAY and A.due() and A.canScan('auto') and A.houseIdle() then A.start('auto') end
    showScan()
end

-- One chain of one-shot timers, only while the house is open or a scan runs (nothing runs on a clock at rest). A chain
-- left by a switch-off is let go by its generation.
local tickGen = 0
local function tickLoop(gen)
    if gen ~= tickGen then return end
    if not (open or state) then ticking = false; return end
    A.tick()
    if open or state then A:after(A.TICK, function() tickLoop(gen) end, 'house tick') else ticking = false end
end
local function startTicking()
    if ticking then return end
    ticking, tickGen = true, tickGen + 1
    local gen = tickGen
    A:after(A.TICK, function() tickLoop(gen) end, 'house tick')
end

------------------------------------------------------------------------------------------- what the house shows
-- The few words for the house's status line, the full sentence for its tooltip (AH-38).
function A.shortWhy(why)
    why = tostring(why or '')
    local ago = why:match('scanned (%d+) min ago')
    if ago then return 'Scanned ' .. ago .. ' min ago by another player' end
    local mins = why:match('can start in (%d+) min')
    if mins then return 'Next scan in ' .. mins .. ' min' end
    if why:find('your click', 1, true) then return 'Press Scan' end
    if #why > 40 then return why:sub(1, 38) .. '..' end
    return why
end

-- Where the scan stands at the house, for a status line: nil when nothing, else {kind, text, tip, frac}; kind is
-- 'scanning', 'press', 'waiting' or 'info'. AH-37a: with a scan due, it says to stay.
function A.status()
    if state then
        local p = A.progress()
        return {kind = 'scanning', frac = p.frac, text = p.text,
            tip = 'The full scan of the house. ' .. A.STAY .. '. Nothing is searched, posted or bought while it runs.'}
    end
    if not A.houseOpen() then return nil end
    local market = A.market()
    if A.due(market) then
        local ok, why = A.canScan('auto')
        if ok then
            if not A.houseIdle() then
                return {kind = 'waiting', text = 'Scan after the selling and buying here',
                    tip = 'The full scan of the house starts when the selling and buying here are done, or after 90 s with no press: '
                        .. 'it stops every search and post for about five minutes.'}
            end
            return {kind = 'waiting', text = 'Starting the scan...', tip = 'The full scan of the house starts now.'}
        end
        if A.book().pressOnly and A.canScan('press') then
            if A.houseIdle() then
                return {kind = 'press', text = 'Scan the house', tip = 'The game wants your click to start the full scan (about five minutes).'}
            end
            return {kind = 'waiting', text = 'Scan after the selling and buying here', tip = 'Then press Scan.'}
        end
        return {kind = 'info', text = A.shortWhy(why), tip = why}
    end
    local last = A.groupLastAt(market)
    if not last then return nil end
    local mins = math.floor((server() - last) / 60)
    local nextIn = math.max(1, math.ceil((A.interval() - (server() - last)) / 60))
    return {kind = 'info', text = string.format('Scanned %d min ago; next in %d min', mins, nextIn),
        tip = string.format('The last full scan of this house was %d min ago, by %s. The next is due in %d min while the house is open.',
            mins, A.lastBy(market), nextIn)}
end

----------------------------------------------------------------------------------------------------------- events
-- AH-36a: his partner's scan, told over the party line (start: the house's 15 minutes; done: the newest scan)
A:listen('Party link.scan', function(market, at, how, by)
    at = tonumber(at)
    if not (market and at) then return end
    local b = A.book()
    b.partner = type(b.partner) == 'table' and b.partner or {}
    local p = b.partner[market] or {}
    if how == 'start' then p.asked = math.max(tonumber(p.asked) or 0, at)
    elseif how == 'done' then p.last = math.max(tonumber(p.last) or 0, at) end
    p.by = by
    b.partner[market] = p
    showScan()
end)
A:listen('AUCTION_HOUSE_SHOW', function()
    if A.isNeutral() then                                               -- AH-63: not tracked at all
        open, neutral = false, true
        return
    end
    open, neutral, home = true, false, FS.game.market()
    openedAt = now()
    activeAt = openedAt
    startTicking()
end)
A:listen('AUCTION_HOUSE_CLOSED', function()
    open, neutral = false, false
    A.onClose()
    A:drop('scan')
end)
A:listen('REPLICATE_ITEM_LIST_UPDATE', function() A.onList() end)

-- AH-33, AH-40: the house's work, seen as it happens: any search, price, post or buy, his or ours.
A:listen('Game.houseUsed', function(fromAddon)
    activeAt = now()
    if fromAddon == false then manualUntil = now() + A.MANUAL_PAUSE end
end)

-- Q-SEC-02: the game may name the refused call "UNKNOWN()", a moment after the request (one during it the adapter
-- reports itself).
A:listen('ADDON_ACTION_BLOCKED', function(addon, fn)
    if tostring(addon) ~= FS.name or calling then return end
    local st, f = state, tostring(fn)
    if st and st.phase == 'waiting' and now() - st.started <= 1 and (f:find('ReplicateItems', 1, true) or f:find('UNKNOWN', 1, true)) then
        state = nil
        A.book().asked[st.market] = prevAsked
        A.onBlocked()
        showScan()
    end
end)

A:listen('Director.pressed', function(owner, key)
    if owner ~= 'Auction' or key ~= 'scan' then return end
    if state then
        local p = A.progress()
        say(p.text .. '. ' .. A.STAY .. '.')
        return
    end
    A.start('press')
    showScan()
end)

------------------------------------------------------------------------------------- a visit's item searches (DATA-02a)
-- DATA-02a ("all scans are valuable and count", 11-17): a visit's item searches (House checks) go to the price server
-- like a scan, one partial check scan a visit in the scan's own rows. The server keeps one scan a contributor a minute
-- (ArthasForever2's Game/House.lua flushChecks): two visits a minute apart are one scan, and a check scan sits clear of a
-- full scan by over a minute.
A.SCAN_GAP = 61
local function nearScan(market, at, wantChecks)
    for _, sc in ipairs(A.scans().scans) do
        if type(sc) == 'table' and sc.market == market and (sc.checks and true or false) == wantChecks
                and math.abs((tonumber(sc.at) or 0) - at) < A.SCAN_GAP then return sc end
    end
end
function A.addChecks(market, at, rows, sellers, items, keys)
    if type(market) ~= 'string' or type(rows) ~= 'table' or #rows == 0 then return end
    local into = nearScan(market, at, true)
    if into then
        local fresh = {}
        for _, k in ipairs(keys or {}) do fresh[k] = true end
        local keep = {}
        for _, row in ipairs(A.unpack(into.rows)) do                                                   -- DATA-30
            if not fresh[tostring(row):match('^([^,]+),')] then keep[#keep + 1] = row end
        end
        for _, row in ipairs(rows) do keep[#keep + 1] = row end
        into.rows, into.n, into.packed = A.pack(keep), #keep, true
        into.sellers, into.items = into.sellers or {}, into.items or {}
        for k, v in pairs(sellers or {}) do into.sellers[k] = v end
        for k, v in pairs(items or {}) do into.items[k] = into.items[k] or v end
        return into
    end
    for _ = 1, 5 do
        local full = nearScan(market, at, false)
        if not full then break end
        at = (tonumber(full.at) or at) - A.SCAN_GAP
    end
    local scan = {v = 2, id = market .. ':' .. at .. ':checks', market = market, at = at, by = A.contributor(), n = #rows,
                  rows = A.pack(rows), packed = true,                                                  -- DATA-30
                  sellers = sellers or {}, items = items or {}, partial = true, checks = true, ms = 0,
                  build = FS.game.version()}
    table.insert(A.scans().scans, scan)
    return scan
end
-- A full scan saved: a check scan of the same market within a minute moves before it (the server would keep only the
-- first of the two it was sent, and the app sends the older first).
function A.clearChecksOf(full)
    local fat = tonumber(full and full.at)
    if not fat then return end
    for _, sc in ipairs(A.scans().scans) do
        if type(sc) == 'table' and sc.checks and sc.market == full.market and math.abs((tonumber(sc.at) or 0) - fat) < A.SCAN_GAP then
            sc.at = fat - A.SCAN_GAP
            sc.id = sc.market .. ':' .. sc.at .. ':checks'
        end
    end
end
A:listen('House checks.visit', function(market, at, rows, sellers, items, keys) A.addChecks(market, at, rows, sellers, items, keys) end)

-------------------------------------------------------------------------------------------------------------- asks
A:answer('scans', function() return A.scans().scans end)
A:answer('houseOpen', function() return A.houseOpen() end)                 -- his faction's house, open (AH-63)
A:answer('neutral', function(name) return A.NEUTRAL_AUCTIONEERS[name or ''] == true end)
-- ArthasForever2's house reads, carried over (houseRecord, houseQuirks, ...): for the modules that use them, read-only.
A:answer('carried', function()
    local s = A:saved()
    return s and s.carried or nil
end)
A:answer('scanning', function() return state ~= nil end)                -- AH-34: nothing searched, posted or bought
A:answer('progress', A.progress)
A:answer('status', A.status)
A:answer('debug', function()
    local st, b, market = state, A.book(), A.market()
    local ok, why = A.canScan('auto')
    local out = {market = market, open = A.houseOpen(), neutral = neutral, due = A.due(market), last = A.groupLastAt(market),
        by = A.lastBy(market), asked = b.asked[market], pressOnly = b.pressOnly, waiting = #A.scans().scans,
        activeAt = activeAt, manualUntil = manualUntil, clock = now(), can = ok, why = why,
        scannedThisSession = scannedThisSession[market]}
    if st then out.scan = {phase = st.phase, at = st.at, started = st.started, n = st.n, i = st.i, events = st.events, how = st.how} end
    return out
end)

------------------------------------------------------------------------------------------------- start and stop
A.def.init = function(m)
    local carried = m:imported()                        -- ArthasForever2's house reads, carried over (docs/history/REBUILD-DATA.md)
    if carried ~= nil then m:saved().carried = carried end
    -- ArthasForever2's scan bookkeeping: the same contributor token (the price server counts one install, not two) and
    -- when each house was last asked and scanned, so the 15-minute guard holds across the switch (Q-AH-05).
    local old = carried and carried.scanState
    if type(old) == 'table' then
        local b = A.book()
        if (type(b.contributor) ~= 'string' or b.contributor == '') and type(old.contributor) == 'string' then
            b.contributor = old.contributor
        end
        for _, k in ipairs({'asked', 'last'}) do
            for market, at in pairs(type(old[k]) == 'table' and old[k] or {}) do
                if tonumber(at) and tonumber(at) > (b[k][market] or 0) then b[k][market] = tonumber(at) end
            end
        end
        for market, st in pairs(type(old.stats) == 'table' and old.stats or {}) do
            if b.stats[market] == nil and type(st) == 'table' then b.stats[market] = st end
        end
    end
    A.prune(A.importedIds())                            -- what the app has imported goes; the file shrinks at the next write
    A.packAll()                                         -- DATA-30: one saved before the packing
    FS.game.watchHouse()
end

-- Switched off or stopped: the scan running is let go (the house still sends its list; nothing reads it).
A.def.off = function()
    state = nil
    ticking, tickGen = false, tickGen + 1
    A:drop('scan')
end
